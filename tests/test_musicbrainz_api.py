from __future__ import annotations

import pytest

from musicbrainz_api import MusicBrainzClient


class FakeResponse:
    def __init__(self, payload, status=200):
        self.payload = payload
        self.status_code = status

    def raise_for_status(self):
        if self.status_code >= 400:
            import requests

            raise requests.HTTPError(f"HTTP {self.status_code}")

    def json(self):
        return self.payload


class FakeSession:
    def __init__(self, responses):
        self.responses = list(responses)
        self.headers = {}

    def get(self, url, params=None, timeout=None):
        response = self.responses.pop(0)
        return response


def test_search_releases_by_barcode_parses_artist_credit(monkeypatch):
    monkeypatch.setattr(MusicBrainzClient, "_wait_for_slot", lambda: None)
    session = FakeSession(
        [
            FakeResponse(
                {
                    "releases": [
                        {
                            "id": "11111111-1111-4111-8111-111111111111",
                            "title": "Album",
                            "artist-credit": [
                                {"name": "Artist", "joinphrase": " & "},
                                {"name": "Guest"},
                            ],
                            "date": "2001",
                            "country": "GB",
                            "barcode": "1234567890123",
                            "track-count": 10,
                        }
                    ]
                }
            )
        ]
    )
    client = MusicBrainzClient(session=session)
    results = client.search_releases_by_barcode("1234567890123")
    assert results[0]["artist"] == "Artist & Guest"
    assert results[0]["track_count"] == 10
    assert session.headers["User-Agent"].startswith("Sunnify/")


@pytest.mark.parametrize("barcode", ["", "abc", "123", "123456789012345"])
def test_invalid_barcode_is_rejected_without_request(barcode):
    client = MusicBrainzClient(session=FakeSession([]))
    with pytest.raises(ValueError):
        client.search_releases_by_barcode(barcode)


def test_get_release_flattens_multiple_media_and_uses_release_track_ids(monkeypatch):
    monkeypatch.setattr(MusicBrainzClient, "_wait_for_slot", lambda: None)
    session = FakeSession(
        [
            FakeResponse(
                {
                    "id": "11111111-1111-4111-8111-111111111111",
                    "title": "Double Album",
                    "artist-credit": [{"name": "Artist"}],
                    "date": "1999-02-03",
                    "country": "US",
                    "barcode": "1234567890123",
                    "status": "Official",
                    "media": [
                        {
                            "position": 1,
                            "tracks": [
                                {
                                    "id": "22222222-2222-4222-8222-222222222222",
                                    "position": 1,
                                    "title": "First",
                                    "length": 180000,
                                    "recording": {
                                        "id": "33333333-3333-4333-8333-333333333333",
                                        "title": "First",
                                    },
                                }
                            ],
                        },
                        {
                            "position": 2,
                            "tracks": [
                                {
                                    "id": "44444444-4444-4444-8444-444444444444",
                                    "position": 1,
                                    "title": "Second",
                                    "recording": {
                                        "id": "55555555-5555-4555-8555-555555555555",
                                        "title": "Second",
                                        "length": 200000,
                                    },
                                }
                            ],
                        },
                    ],
                }
            ),
            FakeResponse({"images": []}),
        ]
    )
    release = MusicBrainzClient(session=session).get_release(
        "11111111-1111-4111-8111-111111111111"
    )
    assert release.title == "Double Album"
    assert [track.position for track in release.tracks] == [1, 2]
    assert release.tracks[0].id == "22222222-2222-4222-8222-222222222222"
    assert release.tracks[0].raw["recording_mbid"] == "33333333-3333-4333-8333-333333333333"
    assert release.tracks[1].duration_ms == 200000


def test_invalid_release_mbid_is_rejected():
    client = MusicBrainzClient(session=FakeSession([]))
    with pytest.raises(ValueError):
        client.get_release("not-an-mbid")
