import asyncio
import ipaddress
import json
import re
import time
import urllib.parse
import weakref
from collections import OrderedDict
from datetime import datetime, timezone
from typing import Any, Optional
from uuid import UUID, uuid5
import httpx
from fastapi import HTTPException

from core.database import get_db
from schemas.schemas import ChapterDTO, StoryDTO
from services.story_service import row_to_story_dto

MANGA_NAMESPACE = UUID("e819b12e-84cb-4d9b-a359-52e8964e528b")
PROVIDER_HEADERS = {
    "User-Agent": "FableReader/1.0 (manga-ingestion-proxy; https://github.com/ur1el0/Fable-IOS)"
}

# In-memory TTL/LRU cache to protect upstream provider from rate limits.
_CACHE: OrderedDict[str, tuple[float, Any, int]] = OrderedDict()
CACHE_TTL_SECONDS = 600.0
CACHE_MAX_ENTRIES = 128
CACHE_MAX_BYTES = 16 * 1024 * 1024
MANGA_MAX_PROVIDER_RESPONSE_BYTES = 2 * 1024 * 1024
MANGA_MAX_CONCURRENT_UPSTREAM_REQUESTS = 5
_MANGA_ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$")
_LOOP_SEMAPHORES: "weakref.WeakKeyDictionary[asyncio.AbstractEventLoop, asyncio.Semaphore]" = weakref.WeakKeyDictionary()


def _get_upstream_semaphore() -> asyncio.Semaphore:
    loop = asyncio.get_running_loop()
    sem = _LOOP_SEMAPHORES.get(loop)
    if sem is None:
        sem = asyncio.Semaphore(MANGA_MAX_CONCURRENT_UPSTREAM_REQUESTS)
        _LOOP_SEMAPHORES[loop] = sem
    return sem


def _validate_manga_id(manga_id: str) -> str:
    cleaned = (manga_id or "").strip()
    if not _MANGA_ID_RE.fullmatch(cleaned):
        raise HTTPException(status_code=400, detail="Invalid manga identifier")
    return cleaned


def _validate_mangadex_base_url(raw_url: Any) -> Optional[str]:
    if not isinstance(raw_url, str) or not raw_url.strip():
        return None
    cleaned = raw_url.strip()
    parsed = urllib.parse.urlsplit(cleaned)
    host = (parsed.hostname or "").lower().rstrip(".")
    if (
        parsed.scheme != "https"
        or not host
        or host == "localhost"
        or host.endswith((".localhost", ".local", ".internal", ".arpa"))
        or parsed.username
        or parsed.password
        or parsed.query
        or parsed.fragment
    ):
        return None
    try:
        ip = ipaddress.ip_address(host)
        if ip.is_private or ip.is_loopback or ip.is_link_local or ip.is_reserved or ip.is_multicast:
            return None
    except ValueError:
        pass
    return cleaned.rstrip("/")


def _validate_external_https_url(raw_url: Any) -> Optional[str]:
    if not isinstance(raw_url, str):
        return None
    cleaned = raw_url.strip()
    if not cleaned or any(ch.isspace() for ch in cleaned):
        return None
    parsed = urllib.parse.urlsplit(cleaned)
    host = (parsed.hostname or "").lower().rstrip(".")
    if (
        parsed.scheme != "https"
        or not host
        or "." not in host
        or host == "localhost"
        or host.endswith((".localhost", ".local", ".internal", ".arpa"))
        or parsed.username
        or parsed.password
        or parsed.port not in (None, 443)
    ):
        return None
    try:
        ipaddress.ip_address(host)
        return None
    except ValueError:
        pass
    return cleaned


def _get_from_cache(key: str):
    cached = _CACHE.get(key)
    if cached is not None:
        timestamp, data, _ = cached
        if time.monotonic() - timestamp < CACHE_TTL_SECONDS:
            _CACHE.move_to_end(key)
            return data
        del _CACHE[key]
    return None


def _cache_value_size(data: Any) -> int:
    def serialize(value: Any):
        if hasattr(value, "model_dump"):
            return value.model_dump(mode="json")
        return str(value)

    return len(json.dumps(data, default=serialize, ensure_ascii=False).encode("utf-8"))


def _set_in_cache(key: str, data: Any) -> None:
    now = time.monotonic()
    size_bytes = _cache_value_size(data)
    if size_bytes > CACHE_MAX_BYTES:
        return

    for cached_key, (timestamp, _, _) in list(_CACHE.items()):
        if now - timestamp >= CACHE_TTL_SECONDS:
            del _CACHE[cached_key]

    _CACHE.pop(key, None)
    current_bytes = sum(size for _, _, size in _CACHE.values())
    while _CACHE and (
        len(_CACHE) >= CACHE_MAX_ENTRIES or current_bytes + size_bytes > CACHE_MAX_BYTES
    ):
        _, (_, _, evicted_bytes) = _CACHE.popitem(last=False)
        current_bytes -= evicted_bytes
    _CACHE[key] = (now, data, size_bytes)


async def _read_limited_response(response: httpx.Response) -> bytes:
    content_length = response.headers.get("content-length")
    if (
        content_length
        and content_length.isdigit()
        and int(content_length) > MANGA_MAX_PROVIDER_RESPONSE_BYTES
    ):
        raise HTTPException(
            status_code=502,
            detail="Manga provider response exceeds the supported size limit",
        )

    content = bytearray()
    async for chunk in response.aiter_bytes():
        if len(content) + len(chunk) > MANGA_MAX_PROVIDER_RESPONSE_BYTES:
            raise HTTPException(
                status_code=502,
                detail="Manga provider response exceeds the supported size limit",
            )
        content.extend(chunk)
    return bytes(content)


async def _read_limited_process_output(process: asyncio.subprocess.Process) -> bytes:
    if process.stdout is None:
        raise HTTPException(status_code=502, detail="Manga upstream service unavailable")

    content = bytearray()
    try:
        while chunk := await process.stdout.read(64 * 1024):
            if len(content) + len(chunk) > MANGA_MAX_PROVIDER_RESPONSE_BYTES:
                process.kill()
                await process.communicate()
                raise HTTPException(
                    status_code=502,
                    detail="Manga provider response exceeds the supported size limit",
                )
            content.extend(chunk)
        return_code = await process.wait()
    except BaseException:
        if process.returncode is None:
            process.kill()
            await process.communicate()
        raise
    if return_code != 0:
        raise HTTPException(status_code=502, detail="Manga upstream service unavailable")
    return bytes(content)


async def _fetch_json_with_fallback(url: str, params: Optional[list] = None) -> dict:
    """
    Attempts to fetch upstream JSON via HTTPX. If Python's TLS stack lacks modern
    handshake ciphers (e.g. LibreSSL on macOS), gracefully falls back to system curl.
    """
    async with _get_upstream_semaphore():
        try:
            async with httpx.AsyncClient(timeout=15.0) as client:
                async with client.stream("GET", url, params=params, headers=PROVIDER_HEADERS) as response:
                    if response.status_code == 200:
                        content = await _read_limited_response(response)
                        return json.loads(content.decode("utf-8"))
                    if response.status_code == 404:
                        return {}
        except HTTPException:
            raise
        except Exception:
            pass

        try:
            full_url = url
            if params:
                query_str = urllib.parse.urlencode(params)
                full_url = f"{url}?{query_str}"
            proc = await asyncio.create_subprocess_exec(
                "curl", "-s", "--max-time", "15", "--proto", "=https",
                "-H", f"User-Agent: {PROVIDER_HEADERS['User-Agent']}",
                "--", full_url,
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.DEVNULL,
            )
            stdout = await _read_limited_process_output(proc)
            if stdout:
                return json.loads(stdout.decode("utf-8"))
        except HTTPException:
            raise
        except Exception as err:
            raise HTTPException(status_code=502, detail="Manga upstream service unavailable") from err

    raise HTTPException(status_code=502, detail="Manga upstream service unavailable")


def _story_from_mangadex_item(item: dict) -> Optional[StoryDTO]:
    manga_id = item.get("id")
    attrs = item.get("attributes", {})
    if not manga_id or not attrs:
        return None

    title_dict = attrs.get("title", {})
    title = title_dict.get("en")
    if not title:
        for alt in attrs.get("altTitles", []):
            if "en" in alt:
                title = alt["en"]
                break
    if not title:
        title = next(iter(title_dict.values())) if title_dict else "Untitled Manga"

    desc_dict = attrs.get("description", {})
    synopsis = desc_dict.get("en", "")

    cover_file_name = None
    author_name = "Manga Artist"
    for rel in item.get("relationships", []):
        rel_type = rel.get("type")
        rel_attrs = rel.get("attributes") or {}
        if rel_type == "cover_art" and "fileName" in rel_attrs:
            cover_file_name = rel_attrs["fileName"]
        elif rel_type == "author" and "name" in rel_attrs:
            if rel_attrs["name"].strip():
                author_name = rel_attrs["name"].strip()

    raw_lang = attrs.get("originalLanguage")
    original_language = raw_lang.strip().lower()[:12] if isinstance(raw_lang, str) and raw_lang.strip() else None

    if original_language in {"ko", "ko-ro"}:
        badge_text = "MANHWA"
    elif original_language in {"zh", "zh-hk", "zh-ro"}:
        badge_text = "WEBTOON"
    else:
        badge_text = "MANGA"

    cover_url = (
        f"https://uploads.mangadex.org/covers/{urllib.parse.quote(str(manga_id), safe='')}/{urllib.parse.quote(str(cover_file_name), safe='')}.256.jpg"
        if cover_file_name
        else None
    )

    story_uuid = uuid5(MANGA_NAMESPACE, f"mangadex:{manga_id}")
    now = datetime.now(timezone.utc)

    return StoryDTO(
        id=story_uuid,
        title=title[:120],
        author=author_name[:80],
        genre="Manga",
        chapter="Chapter 1",
        synopsis=synopsis,
        content="",
        read_time_minutes=15,
        created_at_utc=now,
        updated_at_utc=now,
        cover_image_url=cover_url,
        badge_text=badge_text,
        total_chapters=1,
        content_format="MANGA",
        source_provider="MANGADEX",
        provider_id=manga_id,
        original_language=original_language,
        is_curator_spotlight=False,
        is_recent_submission=True,
    )


async def _probe_direct_chapters(manga_id: str) -> bool:
    cache_key = f"manga_has_direct:{manga_id}"
    cached = _get_from_cache(cache_key)
    if cached is not None:
        return cached

    # 1. First check whether the database contains ingested chapters with page_urls
    try:
        conn = get_db()
        try:
            row = conn.execute(
                """
                SELECT c.id
                FROM chapters c
                JOIN stories s ON c.story_id = s.id
                WHERE s.source_provider = 'MANGADEX' AND s.provider_id = ?
                  AND c.page_urls IS NOT NULL AND c.page_urls != '[]' AND c.page_urls != ''
                LIMIT 1
                """,
                (manga_id,)
            ).fetchone()
            if row:
                _set_in_cache(cache_key, True)
                return True
        finally:
            conn.close()
    except Exception:
        pass

    # 2. Check upstream English direct chapters
    safe_manga_id = urllib.parse.quote(_validate_manga_id(manga_id), safe="")
    url = f"https://api.mangadex.org/manga/{safe_manga_id}/feed"
    params = [
        ("translatedLanguage[]", "en"),
        ("includeExternalUrl", "0"),
        ("limit", "5"),
    ]
    try:
        data = await _fetch_json_with_fallback(url, params=params)
        feed_items = data.get("data", [])
        has_direct = any(
            not (item.get("attributes") or {}).get("externalUrl")
            and int((item.get("attributes") or {}).get("pages", 1) or 0) > 0
            for item in feed_items
        )
    except Exception:
        has_direct = False

    _set_in_cache(cache_key, has_direct)
    return has_direct


async def search_manga(
    query: Optional[str] = None,
    limit: int = 20,
    offset: int = 0
) -> list[StoryDTO]:
    cache_key = f"manga_search:{query or ''}:{limit}:{offset}"
    cached = _get_from_cache(cache_key)
    if cached is not None:
        return cached

    url = "https://api.mangadex.org/manga"
    params = [
        ("limit", str(min(max(limit * 2, 30), 50))),
        ("offset", str(offset)),
        ("includes[]", "cover_art"),
        ("includes[]", "author"),
        ("availableTranslatedLanguage[]", "en"),
        ("contentRating[]", "safe"),
        ("contentRating[]", "suggestive"),
    ]

    if query and query.strip():
        params.append(("title", query.strip()))
        params.append(("order[relevance]", "desc"))
    else:
        params.append(("order[followedCount]", "desc"))

    data = await _fetch_json_with_fallback(url, params=params)
    items = data.get("data", [])
    raw_results: list[StoryDTO] = []
    for item in items:
        dto = _story_from_mangadex_item(item)
        if dto:
            raw_results.append(dto)

    # Probe direct panel availability concurrently and exclude titles without readable panels
    probe_semaphore = asyncio.Semaphore(MANGA_MAX_CONCURRENT_UPSTREAM_REQUESTS)

    async def _bounded_probe(story: StoryDTO):
        async with probe_semaphore:
            return await _probe_direct_chapters(str(story.provider_id))

    probe_tasks = [_bounded_probe(story) for story in raw_results]
    probe_results = await asyncio.gather(*probe_tasks, return_exceptions=True)

    direct_list: list[StoryDTO] = []
    for dto, has_direct in zip(raw_results, probe_results):
        if has_direct is True:
            dto.badge_text = "DIRECT PANELS"
            direct_list.append(dto)

    results = direct_list[:limit]
    _set_in_cache(cache_key, results)
    return results


async def get_manga_by_id(manga_id: str) -> StoryDTO:
    manga_id = _validate_manga_id(manga_id)
    cache_key = f"manga_detail:{manga_id}"
    cached = _get_from_cache(cache_key)
    if cached is not None:
        return cached

    safe_manga_id = urllib.parse.quote(manga_id, safe="")
    url = f"https://api.mangadex.org/manga/{safe_manga_id}"
    params = [
        ("includes[]", "cover_art"),
        ("includes[]", "author"),
    ]

    data = await _fetch_json_with_fallback(url, params=params)
    item = data.get("data", {})
    dto = _story_from_mangadex_item(item)
    if not dto:
        raise HTTPException(status_code=404, detail="Manga title not found")

    has_direct = await _probe_direct_chapters(manga_id)
    dto.badge_text = "DIRECT PANELS" if has_direct else "OFFICIAL LINK"

    _set_in_cache(cache_key, dto)
    return dto


async def get_manga_chapters(manga_id: str, limit: int = 20) -> list[ChapterDTO]:
    manga_id = _validate_manga_id(manga_id)
    cache_key = f"manga_chapters:{manga_id}:{limit}"
    cached = _get_from_cache(cache_key)
    if cached is not None:
        return cached

    # 1. Check whether the database contains ingested chapters with page_urls
    try:
        conn = get_db()
        try:
            rows = conn.execute(
                """
                SELECT c.id, c.story_id, c.chapter_number, c.title, c.content, c.word_count, c.created_at_utc, c.page_urls
                FROM chapters c
                JOIN stories s ON c.story_id = s.id
                WHERE s.source_provider = 'MANGADEX' AND s.provider_id = ?
                ORDER BY c.chapter_number ASC
                LIMIT ?
                """,
                (manga_id, limit)
            ).fetchall()
            if rows:
                stored_chapters = []
                for r in rows:
                    p_urls = []
                    if r["page_urls"]:
                        try:
                            p_urls = json.loads(r["page_urls"])
                        except Exception:
                            p_urls = []
                    stored_chapters.append(
                        ChapterDTO(
                            id=UUID(r["id"]),
                            story_id=UUID(r["story_id"]),
                            chapter_number=r["chapter_number"],
                            title=r["title"],
                            content=r["content"] or "",
                            word_count=r["word_count"] or 0,
                            created_at_utc=datetime.fromisoformat(r["created_at_utc"]),
                            page_urls=p_urls,
                            data_saver_urls=p_urls,
                            full_res_urls=[],
                            external_url=_validate_external_https_url(r["content"]),
                        )
                    )
                if any(ch.page_urls for ch in stored_chapters):
                    _set_in_cache(cache_key, stored_chapters)
                    return stored_chapters
        finally:
            conn.close()
    except Exception:
        pass

    safe_manga_id = urllib.parse.quote(manga_id, safe="")
    url = f"https://api.mangadex.org/manga/{safe_manga_id}/feed"
    params = [
        ("translatedLanguage[]", "en"),
        ("order[chapter]", "asc"),
        ("includeExternalUrl", "0"),
        ("limit", str(min(max(limit * 2, 50), 100))),
    ]

    feed_json = await _fetch_json_with_fallback(url, params=params)
    feed_data = feed_json.get("data", [])

    story_uuid = uuid5(MANGA_NAMESPACE, f"mangadex:{manga_id}")
    now = datetime.now(timezone.utc)
    chapters: list[ChapterDTO] = []

    # Deduplicate chapters by chapter number, selecting release with highest page count
    candidates_by_num: dict[int, tuple[dict, int, str]] = {}
    for idx, ch in enumerate(feed_data):
        ch_id = ch.get("id")
        attrs = ch.get("attributes", {})
        if not ch_id or not attrs or attrs.get("externalUrl"):
            continue

        ch_num_str = attrs.get("chapter") or f"{idx + 1}"
        try:
            ch_num = max(0, int(float(ch_num_str)))
        except (ValueError, TypeError):
            ch_num = idx + 1

        pages = attrs.get("pages", 0)
        existing = candidates_by_num.get(ch_num)
        if existing is None:
            candidates_by_num[ch_num] = (ch, ch_num, ch_num_str)
        else:
            prev_pages = existing[0].get("attributes", {}).get("pages", 0)
            if pages > prev_pages:
                candidates_by_num[ch_num] = (ch, ch_num, ch_num_str)

    # Sort deduplicated chapters by chapter number and limit
    sorted_candidates = [
        candidates_by_num[k] for k in sorted(candidates_by_num.keys())
    ][:limit]

    for ch, ch_num, ch_num_str in sorted_candidates:
        ch_id = ch.get("id")
        attrs = ch.get("attributes", {})
        raw_title = attrs.get("title") or ""
        display_title = raw_title if raw_title.strip() else f"Chapter {ch_num_str}"

        page_urls: list[str] = []
        data_saver_urls: list[str] = []
        full_res_urls: list[str] = []
        external_url = _validate_external_https_url(attrs.get("externalUrl"))
        try:
            safe_ch_id = urllib.parse.quote(_validate_manga_id(str(ch_id)), safe="")
            ah_url = f"https://api.mangadex.org/at-home/server/{safe_ch_id}"
            ah_data = await _fetch_json_with_fallback(ah_url)
            base_url = _validate_mangadex_base_url(ah_data.get("baseUrl"))
            chapter_obj = ah_data.get("chapter", {})
            hash_val = chapter_obj.get("hash")
            saver_files = chapter_obj.get("dataSaver") or []
            full_files = chapter_obj.get("data") or []
            if base_url and hash_val:
                quoted_hash = urllib.parse.quote(str(hash_val), safe="")
                if saver_files:
                    data_saver_urls = [
                        f"{base_url}/data-saver/{quoted_hash}/{urllib.parse.quote(str(file_name), safe='')}"
                        for file_name in saver_files
                    ]
                if full_files:
                    full_res_urls = [
                        f"{base_url}/data/{quoted_hash}/{urllib.parse.quote(str(file_name), safe='')}"
                        for file_name in full_files
                    ]
                page_urls = data_saver_urls or full_res_urls
        except Exception:
            page_urls = []
            data_saver_urls = []
            full_res_urls = []

        if not page_urls:
            continue

        chapter_dto = ChapterDTO(
            id=uuid5(MANGA_NAMESPACE, f"mangadex_chapter:{ch_id}"),
            story_id=story_uuid,
            chapter_number=ch_num,
            title=display_title,
            content=external_url or "",
            word_count=0,
            created_at_utc=now,
            page_urls=page_urls,
            data_saver_urls=data_saver_urls,
            full_res_urls=full_res_urls,
            external_url=external_url,
        )
        chapters.append(chapter_dto)

    _set_in_cache(cache_key, chapters)
    return chapters


async def ingest_manga_story(manga_id: str) -> StoryDTO:
    manga_id = _validate_manga_id(manga_id)
    story = await get_manga_by_id(manga_id)
    chapters = await get_manga_chapters(manga_id, limit=20)

    now_iso = datetime.now(timezone.utc).isoformat()
    story_id_value = str(story.id)

    conn = get_db()
    try:
        with conn:
            existing = conn.execute(
                "SELECT id, created_at_utc FROM stories WHERE source_provider = ? AND provider_id = ?",
                ("MANGADEX", manga_id),
            ).fetchone()

            if existing:
                story_id_value = existing["id"]
                created_at = existing["created_at_utc"]
                conn.execute(
                    """
                    UPDATE stories SET
                        title = ?, author = ?, genre = ?, chapter = ?, synopsis = ?, content = ?,
                        read_time_minutes = ?, updated_at_utc = ?, cover_image_url = ?,
                        total_chapters = ?, content_format = ?, source_provider = ?, provider_id = ?
                    WHERE id = ?
                    """,
                    (
                        story.title[:120], story.author[:80], "Manga",
                        chapters[0].title if chapters else "Chapter 1",
                        story.synopsis, "", story.read_time_minutes, now_iso,
                        story.cover_image_url, len(chapters), "MANGA", "MANGADEX",
                        manga_id, story_id_value,
                    ),
                )
            else:
                created_at = now_iso
                conn.execute(
                    """
                    INSERT INTO stories (
                        id, title, author, genre, chapter, synopsis, content,
                        read_time_minutes, created_at_utc, updated_at_utc, cover_image_url,
                        is_recent_submission, total_chapters, content_format, source_provider,
                        provider_id
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        story_id_value, story.title[:120], story.author[:80], "Manga",
                        chapters[0].title if chapters else "Chapter 1",
                        story.synopsis, "", story.read_time_minutes, created_at, now_iso,
                        story.cover_image_url, 1, len(chapters), "MANGA", "MANGADEX",
                        manga_id,
                    ),
                )

            for ch in chapters:
                ch_id_str = str(ch.id)
                page_urls_json = json.dumps(ch.page_urls)
                conn.execute(
                    """
                    INSERT INTO chapters (
                        id, story_id, chapter_number, title, content, word_count, created_at_utc, page_urls
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        title = excluded.title,
                        content = excluded.content,
                        page_urls = excluded.page_urls,
                        created_at_utc = excluded.created_at_utc
                    """,
                    (
                        ch_id_str, story_id_value, ch.chapter_number, ch.title,
                        ch.content or "", ch.word_count, now_iso, page_urls_json,
                    ),
                )

        row = conn.execute("SELECT * FROM stories WHERE id = ?", (story_id_value,)).fetchone()
        return row_to_story_dto(row, include_chapters=True, conn=conn)
    finally:
        conn.close()
