import html
import json
import os
from typing import Any, Optional
from urllib.parse import urlsplit
from uuid import UUID

from core.database import get_db
from services import story_service

DEFAULT_PUBLIC_WEB_ORIGIN = "https://fable-api-cbo8.onrender.com"


def resolve_public_origin(request_base_url: str) -> str:
    configured = os.environ.get("FABLE_PUBLIC_WEB_ORIGIN", "").strip().rstrip("/")
    if configured:
        return configured
    cleaned = request_base_url.strip().rstrip("/")
    return cleaned or DEFAULT_PUBLIC_WEB_ORIGIN


def build_assetlinks_payload() -> list[dict[str, Any]]:
    raw_fingerprints = os.environ.get("FABLE_ANDROID_SHA256_CERT_FINGERPRINTS", "")
    fingerprints = [fp.strip().upper() for fp in raw_fingerprints.split(",") if fp.strip()]
    if not fingerprints:
        return []
    package_name = os.environ.get("FABLE_ANDROID_PACKAGE_NAME", "com.example.fable").strip() or "com.example.fable"
    return [
        {
            "relation": ["delegate_permission/common.handle_all_urls"],
            "target": {
                "namespace": "android_app",
                "package_name": package_name,
                "sha256_cert_fingerprints": fingerprints,
            },
        }
    ]


def build_robots_txt(origin: str) -> str:
    return "\n".join(
        [
            "User-agent: *",
            "Allow: /s/",
            "Allow: /u/",
            "Allow: /llms.txt",
            "Disallow: /api/v1/auth/",
            "Disallow: /api/v1/shelf/",
            f"Sitemap: {origin}/sitemap.xml",
            "",
        ]
    )


def build_llms_txt(origin: str) -> str:
    return "\n".join(
        [
            "# Fable Literary API",
            "",
            "> Offline-first literary, classic ebooks, and serialized reading platform.",
            "",
            "## Public Catalog & Reading Endpoints",
            f"- Stories catalog: `{origin}/api/v1/stories`",
            f"- Genres: `{origin}/api/v1/genres`",
            f"- Top authors: `{origin}/api/v1/authors/top`",
            f"- Project Gutenberg search: `{origin}/api/v1/public/gutenberg`",
            f"- Standard Ebooks search: `{origin}/api/v1/public/standard-ebooks`",
            f"- MangaDex metadata search: `{origin}/api/v1/public/manga`",
            "",
            "## Public Share Pages",
            f"- Story card: `{origin}/s/{{story_id}}`",
            f"- Author profile: `{origin}/u/{{handle}}`",
            "",
        ]
    )


def build_sitemap_xml(origin: str, limit: int = 100) -> str:
    with get_db() as conn:
        rows = conn.execute(
            "SELECT id, updated_at_utc FROM stories ORDER BY updated_at_utc DESC LIMIT ?",
            (max(1, min(limit, 500)),),
        ).fetchall()

    urls = []
    for row in rows:
        story_id = html.escape(str(row["id"]), quote=True)
        updated = str(row["updated_at_utc"] or "")[:10]
        lastmod_tag = f"<lastmod>{html.escape(updated)}</lastmod>" if updated else ""
        urls.append(f"  <url><loc>{html.escape(origin, quote=True)}/s/{story_id}</loc>{lastmod_tag}</url>")

    return "\n".join(
        [
            '<?xml version="1.0" encoding="UTF-8"?>',
            '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">',
            *urls,
            "</urlset>",
        ]
    )


def render_story_share_html(story_id_raw: str, origin: str) -> tuple[int, str]:
    try:
        story_uuid = UUID(story_id_raw)
    except ValueError:
        return 404, _render_not_found_html("Story not found", "The requested story link is invalid.", origin)

    try:
        story = story_service.get_story_by_id(story_uuid)
    except Exception:
        return 404, _render_not_found_html("Story not found", "This story could not be found on Fable.", origin)

    canonical = f"{origin}/s/{story.id}"
    description = (story.synopsis or f"Read {story.title} by {story.author} on Fable.").strip()[:280]
    safe_cover = _safe_http_url(story.cover_image_url)

    json_ld: dict[str, Any] = {
        "@context": "https://schema.org",
        "@type": "Book",
        "name": story.title,
        "author": {"@type": "Person", "name": story.author},
        "genre": story.genre,
        "description": description,
        "url": canonical,
    }
    if story.read_time_minutes > 0:
        json_ld["timeRequired"] = f"PT{story.read_time_minutes}M"
    if safe_cover:
        json_ld["image"] = safe_cover

    og_image_tag = f'<meta property="og:image" content="{html.escape(safe_cover, quote=True)}">' if safe_cover else ""
    cover_preview = (
        f'<img class="cover" src="{html.escape(safe_cover, quote=True)}" alt="{html.escape(story.title, quote=True)} cover">'
        if safe_cover
        else ""
    )

    body = f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>{html.escape(story.title)} — {html.escape(story.author)} | Fable</title>
  <meta name="description" content="{html.escape(description, quote=True)}">
  <link rel="canonical" href="{html.escape(canonical, quote=True)}">
  <meta property="og:type" content="book">
  <meta property="og:title" content="{html.escape(story.title, quote=True)}">
  <meta property="og:description" content="{html.escape(description, quote=True)}">
  <meta property="og:url" content="{html.escape(canonical, quote=True)}">
  <meta property="og:site_name" content="Fable">
  {og_image_tag}
  <script type="application/ld+json">{_safe_json_ld(json_ld)}</script>
  {_shared_card_styles()}
</head>
<body>
  <main class="card">
    <p class="kicker">Fable Literary · {html.escape(story.genre)}</p>
    {cover_preview}
    <h1>{html.escape(story.title)}</h1>
    <p class="byline">By {html.escape(story.author)} · {max(1, story.read_time_minutes)} min read</p>
    <p class="synopsis">{html.escape(description)}</p>
    <a class="cta" href="{html.escape(canonical, quote=True)}">Open in Fable</a>
  </main>
</body>
</html>"""
    return 200, body


def render_profile_share_html(handle_raw: str, origin: str) -> tuple[int, str]:
    cleaned = handle_raw.strip().lstrip("@")
    if not cleaned:
        return 404, _render_not_found_html("Author not found", "No handle was provided.", origin)

    normalized_handle = f"@{cleaned}"
    with get_db() as conn:
        user_row = conn.execute(
            "SELECT id, name, handle, bio FROM users WHERE LOWER(handle) = LOWER(?) LIMIT 1",
            (normalized_handle,),
        ).fetchone()

    if not user_row:
        return 404, _render_not_found_html("Author not found", f"No Fable profile matches @{cleaned}.", origin)

    display_name = str(user_row["name"] or normalized_handle)
    handle_label = str(user_row["handle"] or normalized_handle)
    bio = str(user_row["bio"] or f"{display_name} writes on Fable.").strip()[:280]
    canonical = f"{origin}/u/{handle_label.lstrip('@')}"
    stories = story_service.get_user_stories(UUID(str(user_row["id"])))

    json_ld = {
        "@context": "https://schema.org",
        "@type": "Person",
        "name": display_name,
        "alternateName": handle_label,
        "description": bio,
        "url": canonical,
    }

    story_items = "".join(
        f'<li><a href="{html.escape(origin, quote=True)}/s/{html.escape(str(item.id), quote=True)}">'
        f"{html.escape(item.title)}</a> <span>({html.escape(item.genre)})</span></li>"
        for item in stories[:12]
    )
    stories_html = f"<h2>Published stories</h2><ul>{story_items}</ul>" if story_items else "<p class=\"byline\">No published stories yet.</p>"

    body = f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>{html.escape(display_name)} ({html.escape(handle_label)}) | Fable</title>
  <meta name="description" content="{html.escape(bio, quote=True)}">
  <link rel="canonical" href="{html.escape(canonical, quote=True)}">
  <meta property="og:type" content="profile">
  <meta property="og:title" content="{html.escape(display_name, quote=True)} ({html.escape(handle_label, quote=True)})">
  <meta property="og:description" content="{html.escape(bio, quote=True)}">
  <meta property="og:url" content="{html.escape(canonical, quote=True)}">
  <meta property="og:site_name" content="Fable">
  <script type="application/ld+json">{_safe_json_ld(json_ld)}</script>
  {_shared_card_styles()}
</head>
<body>
  <main class="card">
    <p class="kicker">Fable Author Profile</p>
    <h1>{html.escape(display_name)}</h1>
    <p class="byline">{html.escape(handle_label)}</p>
    <p class="synopsis">{html.escape(bio)}</p>
    {stories_html}
  </main>
</body>
</html>"""
    return 200, body


def _render_not_found_html(title: str, message: str, origin: str) -> str:
    return f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>{html.escape(title)} | Fable</title>
  {_shared_card_styles()}
</head>
<body>
  <main class="card">
    <h1>{html.escape(title)}</h1>
    <p class="synopsis">{html.escape(message)}</p>
    <a class="cta" href="{html.escape(origin, quote=True)}/llms.txt">Explore Fable API</a>
  </main>
</body>
</html>"""


def _safe_http_url(value: Optional[str]) -> Optional[str]:
    if not value:
        return None
    trimmed = value.strip()
    try:
        parsed = urlsplit(trimmed)
    except ValueError:
        return None
    if parsed.scheme.lower() in {"http", "https"} and parsed.netloc:
        return trimmed
    return None


def _safe_json_ld(payload: dict[str, Any]) -> str:
    return json.dumps(payload, ensure_ascii=True).replace("</", "<\\/")


def _shared_card_styles() -> str:
    return """<style>
    body { margin: 0; padding: 24px; background: #F7F5F0; color: #1A1816; font-family: Georgia, serif; }
    .card { max-width: 640px; margin: 24px auto; padding: 28px; background: #FFFDF9; border: 1px solid #E3DCD5; border-radius: 16px; }
    .kicker { font-family: system-ui, sans-serif; font-size: 12px; color: #5A534D; margin: 0 0 8px; }
    h1 { margin: 0 0 8px; font-size: 28px; line-height: 1.2; }
    h2 { margin: 24px 0 10px; font-size: 18px; }
    .byline { font-family: system-ui, sans-serif; font-size: 14px; color: #5A534D; margin: 0 0 16px; }
    .synopsis { font-size: 16px; line-height: 1.6; margin: 0 0 20px; }
    .cover { width: 100%; max-height: 260px; object-fit: cover; border-radius: 12px; margin-bottom: 16px; }
    .cta { display: inline-block; font-family: system-ui, sans-serif; font-weight: 600; text-decoration: none; background: #1F2D27; color: #FFFDF9; padding: 10px 18px; border-radius: 999px; }
    ul { padding-left: 18px; line-height: 1.7; }
    li span { font-family: system-ui, sans-serif; font-size: 13px; color: #5A534D; }
  </style>"""
