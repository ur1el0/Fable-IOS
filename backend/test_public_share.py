import os
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient

os.environ.setdefault("FABLE_DB_PATH", "test_fable.sqlite3")
os.environ.setdefault("FABLE_ENV", "test")
os.environ.setdefault("FABLE_RATE_LIMIT_ENABLED", "false")

from main import app, init_db  # noqa: E402


@pytest.fixture(autouse=True)
def setup_teardown_db():
    init_db()
    yield


client = TestClient(app)


def test_assetlinks_returns_empty_array_by_default(monkeypatch):
    monkeypatch.delenv("FABLE_ANDROID_SHA256_CERT_FINGERPRINTS", raising=False)
    response = client.get("/.well-known/assetlinks.json")
    assert response.status_code == 200
    assert response.json() == []


def test_assetlinks_returns_configured_android_target(monkeypatch):
    monkeypatch.setenv("FABLE_ANDROID_SHA256_CERT_FINGERPRINTS", "aa:bb:cc")
    monkeypatch.setenv("FABLE_ANDROID_PACKAGE_NAME", "com.example.fable")
    response = client.get("/.well-known/assetlinks.json")
    assert response.status_code == 200
    payload = response.json()
    assert len(payload) == 1
    assert payload[0]["target"]["package_name"] == "com.example.fable"
    assert payload[0]["target"]["sha256_cert_fingerprints"] == ["AA:BB:CC"]


def test_robots_llms_and_sitemap_endpoints():
    robots = client.get("/robots.txt")
    assert robots.status_code == 200
    assert "Allow: /s/" in robots.text
    assert "Disallow: /api/v1/auth/" in robots.text

    llms = client.get("/llms.txt")
    assert llms.status_code == 200
    assert "Fable Literary API" in llms.text
    assert "/api/v1/stories" in llms.text

    sitemap = client.get("/sitemap.xml")
    assert sitemap.status_code == 200
    assert "<urlset" in sitemap.text


def test_story_share_page_escapes_html_and_emits_schema_book():
    handle = f"share_{uuid4().hex[:8]}"
    reg = client.post(
        "/api/v1/auth/register",
        json={
            "email": f"{handle}@example.com",
            "password": "StrongPassword123!",
            "name": "Share Author <script>",
            "handle": handle,
        },
    )
    assert reg.status_code == 201
    token = reg.json()["accessToken"]

    created = client.post(
        "/api/v1/stories",
        headers={"Authorization": f"Bearer {token}"},
        json={
            "title": "Ink & <script>alert(1)</script>",
            "genre": "Fantasy",
            "synopsis": "A tale of safe HTML escaping.",
            "content": "Once upon a time in Fable.",
            "readTimeMinutes": 3,
        },
    )
    assert created.status_code == 201
    story_id = created.json()["id"]

    page = client.get(f"/s/{story_id}")
    assert page.status_code == 200
    assert "text/html" in page.headers["content-type"]
    assert 'property="og:type" content="book"' in page.text
    assert '"@type": "Book"' in page.text
    assert "<script>alert(1)</script>" not in page.text
    assert "&lt;script&gt;alert(1)&lt;/script&gt;" in page.text

    profile = client.get(f"/u/{handle}")
    assert profile.status_code == 200
    assert 'property="og:type" content="profile"' in profile.text
    assert '"@type": "Person"' in profile.text
    assert f"/s/{story_id}" in profile.text


def test_unknown_share_targets_return_404():
    assert client.get("/s/not-a-uuid").status_code == 404
    assert client.get("/s/00000000-0000-0000-0000-000000000000").status_code == 404
    assert client.get("/u/nonexistent_user_xyz_123").status_code == 404
