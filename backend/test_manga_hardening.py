import os
import sys
from pathlib import Path
from uuid import uuid5

import pytest
from fastapi import HTTPException
from fastapi.testclient import TestClient

os.environ.setdefault("FABLE_DB_PATH", "test_fable.sqlite3")
os.environ.setdefault("FABLE_ENV", "test")
os.environ.setdefault("FABLE_RATE_LIMIT_ENABLED", "false")

REPO_ROOT = Path(__file__).resolve().parent.parent
BACKEND_DIR = Path(__file__).resolve().parent
for directory in (str(REPO_ROOT), str(BACKEND_DIR)):
    if directory not in sys.path:
        sys.path.insert(0, directory)

from main import app  # noqa: E402
from services import manga as manga_service  # noqa: E402


client = TestClient(app)


@pytest.mark.parametrize(
    "bad_url",
    [
        "",
        None,
        "http://uploads.mangadex.org",
        "https://localhost",
        "https://127.0.0.1",
        "https://127.0.0.2",
        "https://10.0.0.1",
        "https://172.16.0.1",
        "https://192.168.1.10",
        "https://169.254.169.254",
        "https://[::1]",
        "https://user:pass@cdn.mangadex.org",
        "https://cdn.mangadex.org?evil=1",
        "https://cdn.mangadex.org#frag",
        "https://service.internal",
    ],
)
def test_validate_mangadex_base_url_blocks_unsafe_urls(bad_url):
    assert manga_service._validate_mangadex_base_url(bad_url) is None


def test_validate_mangadex_base_url_accepts_public_https():
    assert (
        manga_service._validate_mangadex_base_url("https://uploads.mangadex.org/ ")
        == "https://uploads.mangadex.org"
    )


@pytest.mark.parametrize(
    "bad_id",
    ["../secret", "abc def", "-leading", "a" * 65, "id?x=1", "id/sub"],
)
def test_manga_id_validation_rejects_malformed_ids(bad_id):
    with pytest.raises(HTTPException) as exc:
        manga_service._validate_manga_id(bad_id)
    assert exc.value.status_code == 400


def test_manga_endpoint_rejects_invalid_manga_id():
    assert client.get("/api/v1/public/manga/-bad").status_code == 422
    assert client.get("/api/v1/public/manga/-bad/chapters").status_code == 422


def test_story_from_mangadex_item_preserves_original_language_and_quotes_cover():
    ja_item = {
        "id": "manga-ja-1",
        "attributes": {
            "title": {"en": "Sample Manga"},
            "description": {"en": "JP series"},
            "originalLanguage": "ja",
        },
        "relationships": [
            {"type": "author", "attributes": {"name": "Author JP"}},
            {"type": "cover_art", "attributes": {"fileName": "cover name.jpg"}},
        ],
    }
    ko_item = {
        "id": "manga-ko-1",
        "attributes": {
            "title": {"en": "Sample Manhwa"},
            "originalLanguage": "ko",
        },
        "relationships": [],
    }
    zh_item = {
        "id": "manga-zh-1",
        "attributes": {
            "title": {"en": "Sample Webtoon"},
            "originalLanguage": "zh-hk",
        },
        "relationships": [],
    }

    ja_dto = manga_service._story_from_mangadex_item(ja_item)
    ko_dto = manga_service._story_from_mangadex_item(ko_item)
    zh_dto = manga_service._story_from_mangadex_item(zh_item)

    assert ja_dto is not None and ja_dto.original_language == "ja"
    assert ja_dto.badge_text == "MANGA"
    assert ja_dto.cover_image_url == (
        "https://uploads.mangadex.org/covers/manga-ja-1/cover%20name.jpg.256.jpg"
    )
    assert ja_dto.id == uuid5(manga_service.MANGA_NAMESPACE, "mangadex:manga-ja-1")

    assert ko_dto is not None and ko_dto.original_language == "ko"
    assert ko_dto.badge_text == "MANHWA"

    assert zh_dto is not None and zh_dto.original_language == "zh-hk"
    assert zh_dto.badge_text == "WEBTOON"


@pytest.mark.anyio
async def test_get_manga_chapters_returns_data_saver_and_full_res_quoted_urls(monkeypatch):
    manga_service._CACHE.clear()

    async def fake_fetch(url, params=None):
        if url.endswith("/feed"):
            return {
                "data": [
                    {
                        "id": "ch-1",
                        "attributes": {"chapter": "1", "title": "Start", "pages": 2},
                    },
                    {
                        "id": "ch-4",
                        "attributes": {"chapter": "4", "title": "Jump", "pages": 1},
                    },
                ]
            }
        if url.endswith("/at-home/server/ch-1"):
            return {
                "baseUrl": "https://cdn.mangadex.org",
                "chapter": {
                    "hash": "hash/one",
                    "dataSaver": ["page 1.jpg", "page#2.jpg"],
                    "data": ["full 1.png", "full#2.png"],
                },
            }
        if url.endswith("/at-home/server/ch-4"):
            # Unsafe SSRF baseUrl must be rejected cleanly
            return {
                "baseUrl": "https://127.0.0.1",
                "chapter": {
                    "hash": "bad",
                    "dataSaver": ["p1.jpg"],
                    "data": ["f1.png"],
                },
            }
        return {}

    monkeypatch.setattr(manga_service, "_fetch_json_with_fallback", fake_fetch)
    chapters = await manga_service.get_manga_chapters("series-123", limit=10)

    assert len(chapters) == 1
    ch = chapters[0]
    assert ch.chapter_number == 1
    assert ch.data_saver_urls == [
        "https://cdn.mangadex.org/data-saver/hash%2Fone/page%201.jpg",
        "https://cdn.mangadex.org/data-saver/hash%2Fone/page%232.jpg",
    ]
    assert ch.full_res_urls == [
        "https://cdn.mangadex.org/data/hash%2Fone/full%201.png",
        "https://cdn.mangadex.org/data/hash%2Fone/full%232.png",
    ]
    assert ch.page_urls == ch.data_saver_urls
    assert ch.external_url is None


@pytest.mark.anyio
async def test_get_upstream_semaphore_is_scoped_per_event_loop():
    sem1 = manga_service._get_upstream_semaphore()
    sem2 = manga_service._get_upstream_semaphore()
    assert sem1 is sem2


@pytest.mark.anyio
async def test_curl_fallback_uses_proto_https_and_end_of_options(monkeypatch):
    captured = {}

    class FakeProc:
        returncode = 0
        stdout = None

        async def wait(self):
            return 0

        def kill(self):
            pass

        async def communicate(self):
            return (b"", b"")

    def fake_stream(*args, **kwargs):
        raise RuntimeError("TLS failure")

    async def fake_exec(*cmd, **kwargs):
        captured["cmd"] = cmd
        return FakeProc()

    async def fake_read(_proc):
        return b'{"ok": true}'

    monkeypatch.setattr(manga_service.httpx.AsyncClient, "stream", fake_stream)
    monkeypatch.setattr(manga_service.asyncio, "create_subprocess_exec", fake_exec)
    monkeypatch.setattr(manga_service, "_read_limited_process_output", fake_read)

    result = await manga_service._fetch_json_with_fallback("https://api.mangadex.org/manga")
    assert result == {"ok": True}
    cmd = captured["cmd"]
    assert cmd[0] == "curl"
    assert "--proto" in cmd and "=https" in cmd
    assert "--" in cmd
    assert cmd[-1] == "https://api.mangadex.org/manga"
    assert cmd[-2] == "--"
