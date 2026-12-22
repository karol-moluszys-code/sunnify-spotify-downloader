"""MusicBrainz release metadata client for barcode-based CD imports.

MusicBrainz is the source of release/track metadata. Spotify workflows remain
implemented by spotifydown_api and are intentionally independent.
"""
from __future__ import annotations

import re
import threading
import time
from dataclasses import dataclass, field
from typing import Any
from urllib.parse import quote

import requests

API_ROOT = "https://musicbrainz.org/ws/2"
CAA_ROOT = "https://coverartarchive.org"
_USER_AGENT = "Sunnify/2.10.1 (https://github.com/sunnypatell/sunnify-spotify-downloader)"
_MBID_RE = re.compile(
    r"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
)
_BARCODE_RE = re.compile(r"^[0-9]{8,14}$")


class MusicBrainzError(RuntimeError):
    """MusicBrainz returned invalid data or could not be reached."""


@dataclass
class MusicBrainzTrack:
    id: str
    title: str
    artists: str
    album: str
    release_date: str
    cover_url: str | None
    duration_ms: int | None
    preview_url: str | None = None
    raw: dict[str, Any] = field(default_factory=dict)
    position: int | None = None
    cover_sizes: dict[int, str] = field(default_factory=dict)


@dataclass
class MusicBrainzRelease:
    id: str
    title: str
    artists: str
    date: str
    country: str
    barcode: str
    status: str
    track_count: int
    cover_url: str | None
    tracks: list[MusicBrainzTrack]
    raw: dict[str, Any] = field(default_factory=dict)


def _artist_credit(credit: Any) -> str:
    if isinstance(credit, str):
        return credit
    if not isinstance(credit, list):
        return ""
    parts = []
    for item in credit:
        if isinstance(item, str):
            parts.append(item)
            continue
        if not isinstance(item, dict):
            continue
        artist = item.get("artist") or {}
        name = item.get("name") or artist.get("name") or artist.get("sort-name") or ""
        parts.append(str(name) + str(item.get("joinphrase") or ""))
    return "".join(parts).strip()


class MusicBrainzClient:
    """Small MusicBrainz WS/2 client honoring its one-request-per-second limit."""

    _rate_lock = threading.Lock()
    _last_request = 0.0

    def __init__(self, session: requests.Session | None = None, timeout: float = 20.0):
        self.session = session or requests.Session()
        self.timeout = timeout
        self.session.headers.update({"User-Agent": _USER_AGENT, "Accept": "application/json"})

    @classmethod
    def _wait_for_slot(cls) -> None:
        with cls._rate_lock:
            now = time.monotonic()
            wait = 1.0 - (now - cls._last_request)
            if wait > 0:
                time.sleep(wait)
            cls._last_request = time.monotonic()

    def _get_json(self, url: str, params: dict | None = None) -> dict:
        self._wait_for_slot()
        try:
            response = self.session.get(url, params=params, timeout=self.timeout)
            response.raise_for_status()
            payload = response.json()
        except (requests.RequestException, ValueError) as exc:
            raise MusicBrainzError(f"MusicBrainz request failed: {exc}") from exc
        if not isinstance(payload, dict):
            raise MusicBrainzError("MusicBrainz returned an unexpected response.")
        return payload

    def search_releases_by_barcode(self, barcode: str, limit: int = 10) -> list[dict]:
        barcode = str(barcode).strip()
        if not _BARCODE_RE.fullmatch(barcode):
            raise ValueError("Barcode must contain 8 to 14 digits.")
        payload = self._get_json(
            f"{API_ROOT}/release/",
            {"query": f"barcode:{barcode}", "fmt": "json", "limit": min(max(limit, 1), 25)},
        )
        releases = payload.get("releases") or []
        return [
            {
                "id": item.get("id", ""),
                "title": item.get("title", ""),
                "artist": _artist_credit(item.get("artist-credit")),
                "date": item.get("date", ""),
                "country": item.get("country", ""),
                "status": item.get("status", ""),
                "barcode": item.get("barcode", barcode),
                "track_count": item.get("track-count", 0),
                "packaging": item.get("packaging", ""),
            }
            for item in releases
            if isinstance(item, dict) and item.get("id")
        ]

    def _cover_art(self, mbid: str) -> str | None:
        try:
            payload = self._get_json(f"{CAA_ROOT}/release/{quote(mbid)}")
        except MusicBrainzError:
            return None
        for image in payload.get("images") or []:
            if image.get("front"):
                thumbnails = image.get("thumbnails") or {}
                return thumbnails.get("500") or thumbnails.get("large") or image.get("image")
        return None

    def get_release(self, mbid: str) -> MusicBrainzRelease:
        mbid = str(mbid).strip()
        if not _MBID_RE.fullmatch(mbid):
            raise ValueError("A valid MusicBrainz release MBID is required.")
        payload = self._get_json(
            f"{API_ROOT}/release/{quote(mbid)}",
            {"inc": "recordings+artists+labels", "fmt": "json"},
        )
        title = str(payload.get("title") or "").strip()
        if not title:
            raise MusicBrainzError("MusicBrainz release has no title.")
        artist = _artist_credit(payload.get("artist-credit")) or "Unknown Artist"
        date = str(payload.get("date") or "")
        cover_url = self._cover_art(mbid)
        tracks: list[MusicBrainzTrack] = []
        ordinal = 0
        for medium in payload.get("media") or []:
            for item in medium.get("tracks") or []:
                recording = item.get("recording") or {}
                track_title = str(item.get("title") or recording.get("title") or "").strip()
                track_id = item.get("id") or recording.get("id")
                if not track_title or not track_id:
                    continue
                ordinal += 1
                duration = item.get("length") or recording.get("length")
                try:
                    duration_ms = int(duration) if duration is not None else None
                except (TypeError, ValueError):
                    duration_ms = None
                tracks.append(
                    MusicBrainzTrack(
                        id=str(track_id),
                        title=track_title,
                        artists=_artist_credit(item.get("artist-credit"))
                        or _artist_credit(recording.get("artist-credit"))
                        or artist,
                        album=title,
                        release_date=date,
                        cover_url=cover_url,
                        duration_ms=duration_ms,
                        raw={
                            "release_mbid": mbid,
                            "recording_mbid": recording.get("id"),
                            "medium_position": medium.get("position"),
                            "track_position": item.get("position"),
                            "disc_title": medium.get("title", ""),
                        },
                        position=ordinal,
                    )
                )
        if not tracks:
            raise MusicBrainzError("This MusicBrainz release has no usable track listing.")
        return MusicBrainzRelease(
            id=mbid,
            title=title,
            artists=artist,
            date=date,
            country=str(payload.get("country") or ""),
            barcode=str(payload.get("barcode") or ""),
            status=str(payload.get("status") or ""),
            track_count=len(tracks),
            cover_url=cover_url,
            tracks=tracks,
            raw=payload,
        )
