"""Discogs API client for barcode-based CD release imports.

The personal Discogs token is read from DISCOGS_TOKEN and is never persisted
in the repository or sent to the iOS client.
"""
from __future__ import annotations

import os
import re
import threading
import time
from dataclasses import dataclass
from typing import Any
from urllib.parse import quote

import requests

API_ROOT = "https://api.discogs.com"
_BARCODE_RE = re.compile(r"^[0-9]{8,14}$")
_RELEASE_ID_RE = re.compile(r"^[0-9]{1,12}$")
_USER_AGENT = "CDLibrarySunnify/1.0"


class DiscogsError(RuntimeError):
    """Discogs request failed or returned unusable release metadata."""


@dataclass
class DiscogsTrack:
    id: str
    title: str
    artists: str
    album: str
    release_date: str
    cover_url: str | None
    duration_ms: int | None
    preview_url: str | None = None
    raw: dict[str, Any] | None = None
    position: int | None = None
    cover_sizes: dict[int, str] | None = None


@dataclass
class DiscogsRelease:
    id: str
    title: str
    artists: str
    date: str
    country: str
    barcode: str
    status: str
    track_count: int
    cover_url: str | None
    tracks: list[DiscogsTrack]
    raw: dict[str, Any]


class DiscogsClient:
    """Small authenticated Discogs client with conservative request pacing."""

    _rate_lock = threading.Lock()
    _next_request_at = 0.0

    def __init__(self, token: str | None = None, session: requests.Session | None = None):
        self.token = (token or os.environ.get("DISCOGS_TOKEN", "")).strip()
        if not self.token:
            raise DiscogsError("Discogs token is missing. Set DISCOGS_TOKEN on the backend.")
        self.session = session or requests.Session()
        self.session.headers.update({
            "User-Agent": _USER_AGENT,
            "Authorization": f"Discogs token={self.token}",
            "Accept": "application/json",
        })

    @classmethod
    def _wait_for_slot(cls) -> None:
        with cls._rate_lock:
            now = time.monotonic()
            slot = max(now, cls._next_request_at)
            cls._next_request_at = slot + 1.05
        delay = slot - now
        if delay > 0:
            time.sleep(delay)

    def _get_json(self, path: str, params: dict | None = None) -> dict:
        self._wait_for_slot()
        try:
            response = self.session.get(f"{API_ROOT}{path}", params=params, timeout=25)
            if response.status_code == 429:
                raise DiscogsError("Discogs rate limit reached. Try again shortly.")
            response.raise_for_status()
            payload = response.json()
        except DiscogsError:
            raise
        except (requests.RequestException, ValueError) as exc:
            raise DiscogsError(f"Discogs request failed: {exc}") from exc
        if not isinstance(payload, dict):
            raise DiscogsError("Discogs returned an unexpected response.")
        return payload

    def search_releases_by_barcode(self, barcode: str, limit: int = 20) -> list[dict]:
        barcode = str(barcode).strip()
        if not _BARCODE_RE.fullmatch(barcode):
            raise ValueError("Barcode must contain 8 to 14 digits.")
        payload = self._get_json("/database/search", {
            "barcode": barcode, "type": "release", "per_page": min(max(limit, 1), 50),
        })
        results = []
        for item in payload.get("results") or []:
            if not isinstance(item, dict) or not item.get("id"):
                continue
            results.append({
                "id": str(item["id"]),
                "title": str(item.get("title") or "Unknown release"),
                "artist": str(item.get("artist") or "Unknown Artist"),
                "date": str(item.get("year") or ""),
                "country": str(item.get("country") or ""),
                "barcode": barcode,
                "track_count": None,
                "format": ", ".join(item.get("format") or []),
                "label": ", ".join(item.get("label") or []),
                "thumb": item.get("thumb") or "",
            })
        return results

    def get_release(self, release_id: str | int) -> DiscogsRelease:
        release_id = str(release_id).strip()
        if not _RELEASE_ID_RE.fullmatch(release_id):
            raise ValueError("A valid numeric Discogs release ID is required.")
        payload = self._get_json(f"/releases/{quote(release_id)}")
        title = str(payload.get("title") or "").strip()
        if not title:
            raise DiscogsError("Discogs release has no title.")
        artists = ", ".join(
            str(item.get("name") or "") for item in payload.get("artists") or []
            if isinstance(item, dict) and item.get("name")
        ) or "Unknown Artist"
        images = payload.get("images") or []
        cover_url = next(
            (image.get("uri150") or image.get("uri") for image in images
             if isinstance(image, dict) and image.get("type") == "primary"),
            None,
        )
        date = str(payload.get("released") or payload.get("year") or "")
        barcode = next(iter(payload.get("identifiers") or []), {}).get("value", "")
        tracks = []
        for position, item in enumerate(payload.get("tracklist") or [], start=1):
            if not isinstance(item, dict) or item.get("type_") == "heading":
                continue
            track_title = str(item.get("title") or "").strip()
            if not track_title:
                continue
            duration = item.get("duration") or ""
            duration_ms = None
            match = re.fullmatch(r"(\d{1,3}):(\d{2})", duration)
            if match:
                duration_ms = (int(match.group(1)) * 60 + int(match.group(2))) * 1000
            track_artists = ", ".join(
                str(artist.get("name") or "") for artist in item.get("artists") or []
                if isinstance(artist, dict) and artist.get("name")
            ) or artists
            tracks.append(DiscogsTrack(
                id=f"discogs:{release_id}:{position}",
                title=track_title,
                artists=track_artists,
                album=title,
                release_date=date,
                cover_url=cover_url,
                duration_ms=duration_ms,
                raw={"discogs_release_id": release_id, "position": position},
                position=position,
            ))
        if not tracks:
            raise DiscogsError("This Discogs release has no usable track listing.")
        return DiscogsRelease(
            id=release_id, title=title, artists=artists, date=date,
            country=str(payload.get("country") or ""), barcode=str(barcode),
            status=str(payload.get("status") or ""), track_count=len(tracks),
            cover_url=cover_url, tracks=tracks, raw=payload,
        )
