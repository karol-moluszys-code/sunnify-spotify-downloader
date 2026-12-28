from __future__ import annotations

import pytest

from discogs_api import DiscogsClient, DiscogsError


class FakeResponse:
    status_code = 200

    def __init__(self, payload):
        self.payload = payload

    def raise_for_status(self):
        return None

    def json(self):
        return self.payload


class FakeSession:
    def __init__(self, payloads):
        self.payloads = list(payloads)
        self.headers = {}

    def get(self, url, params=None, timeout=None):
        return FakeResponse(self.payloads.pop(0))


def test_search_by_barcode_parses_discogs_release(monkeypatch):
    monkeypatch.setattr(DiscogsClient, "_wait_for_slot", lambda: None)
    session = FakeSession([{"results": [{
        "id": 1234, "title": "Artist - Album", "artist": "Artist", "year": "1998",
        "country": "UK", "format": ["CD", "Album"], "label": ["Example"],
    }]}])
    client = DiscogsClient(token="test-token", session=session)
    results = client.search_releases_by_barcode("1234567890123")
    assert results[0]["id"] == "1234"
    assert results[0]["artist"] == "Artist"
    assert results[0]["format"] == "CD, Album"
    assert session.headers["Authorization"] == "Discogs token=test-token"


@pytest.mark.parametrize("barcode", ["", "abc", "123", "123456789012345"])
def test_invalid_barcode_is_rejected(barcode):
    client = DiscogsClient(token="test-token", session=FakeSession([]))
    with pytest.raises(ValueError):
        client.search_releases_by_barcode(barcode)


def test_get_release_maps_tracklist_and_duration(monkeypatch):
    monkeypatch.setattr(DiscogsClient, "_wait_for_slot", lambda: None)
    session = FakeSession([{
        "id": 1234, "title": "Album", "artists": [{"name": "Artist"}],
        "released": "1998", "country": "UK",
        "images": [{"type": "primary", "uri": "https://example.test/cover.jpg",
                    "uri150": "https://example.test/cover-small.jpg"}],
        "tracklist": [
            {"position": "1", "title": "First", "duration": "3:45"},
            {"position": "2", "title": "Second", "duration": "4:02"},
        ],
    }])
    release = DiscogsClient(token="test-token", session=session).get_release("1234")
    assert release.title == "Album"
    assert release.track_count == 2
    assert release.tracks[0].id == "discogs:1234:1"
    assert release.tracks[0].duration_ms == 225000
    assert release.tracks[1].position == 2
    assert release.cover_url == "https://example.test/cover-small.jpg"


def test_discogs_token_is_required(monkeypatch):
    monkeypatch.delenv("DISCOGS_TOKEN", raising=False)
    with pytest.raises(DiscogsError, match="DISCOGS_TOKEN"):
        DiscogsClient(session=FakeSession([]))
