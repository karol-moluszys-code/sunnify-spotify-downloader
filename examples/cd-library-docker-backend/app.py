import json
import os
import re
import subprocess
import threading
import time
from collections import deque
from queue import Queue
from urllib.parse import urlparse

from flask import Flask, jsonify, request

app = Flask(__name__)

DOWNLOAD_DIR = os.environ.get("DOWNLOAD_DIR", "/downloads")
SUNNIFY = os.environ.get("SUNNIFY_BIN", "/opt/sunnify-home/.local/bin/sunnify")

jobs = Queue()
lock = threading.Lock()
current = None
history = deque(maxlen=30)
queued = 0

_RELEASE_MBID_RE = re.compile(
    r"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-"
    r"[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
)


def valid_spotify_url(value: str) -> bool:
    value = value.strip()
    if value.startswith("spotify:"):
        return bool(re.fullmatch(r"spotify:(track|album|playlist):[A-Za-z0-9]+", value))
    try:
        parsed = urlparse(value)
        return (
            parsed.scheme == "https"
            and parsed.hostname in {"open.spotify.com", "www.spotify.com", "spotify.com"}
            and bool(re.match(r"^/(track|album|playlist)/[A-Za-z0-9]+", parsed.path))
        )
    except Exception:
        return False


def valid_release_mbid(value: str) -> bool:
    return bool(_RELEASE_MBID_RE.fullmatch(value.strip()))


def worker():
    global current, queued
    while True:
        job = jobs.get()
        with lock:
            queued = max(0, queued - 1)
            current = {
                "id": job["id"],
                "url": job.get("url"),
                "release_mbid": job.get("release_mbid"),
                "kind": job["kind"],
                "status": "running",
                "message": "Uruchamiam Sunnify…",
                "started": time.time(),
                "events": [],
                "landed": 0,
                "skipped": 0,
                "failed": 0,
            }

        if job["kind"] == "discogs_release":\n            command = [SUNNIFY, "download-discogs-release", job["discogs_release_id"], "--out", DOWNLOAD_DIR, "--format", "flac", "--title-only", "--no-lyrics", "--json"]\n        elif job["kind"] == "musicbrainz_release":
            command = [
                SUNNIFY, "download-release", job["release_mbid"],
                "--out", DOWNLOAD_DIR,
                "--format", "flac",
                "--title-only",
                "--no-lyrics",
                "--json",
            ]
        else:
            command = [
                SUNNIFY, "download", job["url"],
                "--out", DOWNLOAD_DIR,
                "--format", "flac",
                "--title-only",
                "--no-lyrics",
                "--json",
            ]

        try:
            proc = subprocess.Popen(
                command,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                bufsize=1,
                env={**os.environ, "HOME": os.environ.get("SUNNIFY_HOME", os.path.expanduser("~"))},
            )
            for line in proc.stdout:
                line = line.strip()
                if not line:
                    continue
                try:
                    event = json.loads(line)
                except json.JSONDecodeError:
                    event = {"event": "log", "message": line}
                with lock:
                    if current and current["id"] == job["id"]:
                        kind = event.get("event")
                        if kind == "track_done":
                            current["landed"] += 1
                            current["message"] = f"Pobrano: {event.get('title', 'utwór')}"
                        elif kind == "track_skipped":
                            current["skipped"] += 1
                            current["message"] = f"Pominięto: {event.get('title', 'utwór')}"
                        elif kind == "warning":
                            current["message"] = event.get("message", "Ostrzeżenie")
                        elif kind == "run_started":
                            current["message"] = "Pobieranie rozpoczęte"
                        elif kind == "run_summary":
                            current["landed"] = event.get("landed", current["landed"])
                            current["skipped"] = event.get("skipped", current["skipped"])
                            current["failed"] = event.get("failed", current["failed"])
                        elif kind == "error":
                            current["message"] = event.get("message", "Błąd Sunnify")
                        current["events"].append(event)
                        current["events"] = current["events"][-80:]

            return_code = proc.wait()
            with lock:
                if current and current["id"] == job["id"]:
                    current["status"] = "done" if return_code == 0 else "error"
                    current["message"] = (
                        "Zakończono pomyślnie" if return_code == 0
                        else f"Sunnify zakończył pracę z kodem {return_code}"
                    )
                    current["finished"] = time.time()
                    history.appendleft(dict(current))
                    current = None
        except Exception as exc:
            with lock:
                if current and current["id"] == job["id"]:
                    current["status"] = "error"
                    current["message"] = str(exc)
                    current["finished"] = time.time()
                    history.appendleft(dict(current))
                    current = None
        finally:
            jobs.task_done()


@app.get("/")
def index():
    return jsonify({"service": "CD Library Sunnify backend", "ok": True})


@app.get("/api/state")
def state():
    with lock:
        return jsonify({
            "current": current,
            "history": list(history),
            "queued": queued,
        })


@app.post("/api/download")
def download():
    global queued
    payload = request.get_json(silent=True) or {}
    url = str(payload.get("url", "")).strip()
    if not valid_spotify_url(url):
        return jsonify({"error": "Wklej prawidłowy link Spotify do utworu, albumu lub playlisty."}), 400

    job = {"id": f"{time.time_ns()}", "kind": "spotify", "url": url}
    with lock:
        queued += 1
    jobs.put(job)
    return jsonify({"ok": True, "id": job["id"]}), 202


@app.post("/api/download-release")
def download_release():
    global queued
    payload = request.get_json(silent=True) or {}
    mbid = str(payload.get("release_mbid", "")).strip()
    if not valid_release_mbid(mbid):
        return jsonify({"error": "Wymagany jest prawidłowy MusicBrainz release MBID."}), 400

    job = {
        "id": f"{time.time_ns()}",
        "kind": "musicbrainz_release",
        "release_mbid": mbid.lower(),
    }
    with lock:
        queued += 1
    jobs.put(job)
    return jsonify({"ok": True, "id": job["id"]}), 202




@app.get("/api/search-discogs")
def search_discogs():
    barcode = str(request.args.get("barcode", "")).strip()
    if not re.fullmatch(r"[0-9]{8,14}", barcode):
        return jsonify({"error": "Kod kreskowy musi zawierać od 8 do 14 cyfr."}), 400
    if not os.environ.get("DISCOGS_TOKEN", "").strip():
        return jsonify({"error": "Backend nie ma skonfigurowanego DISCOGS_TOKEN."}), 503
    try:
        from discogs_api import DiscogsClient, DiscogsError
        results = DiscogsClient().search_releases_by_barcode(barcode)
        return jsonify({"results": results})
    except DiscogsError as exc:
        return jsonify({"error": str(exc)}), 502


@app.post("/api/download-discogs-release")
def download_discogs_release():
    global queued
    payload = request.get_json(silent=True) or {}
    release_id = str(payload.get("discogs_release_id", "")).strip()
    if not re.fullmatch(r"[0-9]{1,12}", release_id):
        return jsonify({"error": "Wymagany jest numeryczny Discogs release ID."}), 400
    if not os.environ.get("DISCOGS_TOKEN", "").strip():
        return jsonify({"error": "Backend nie ma skonfigurowanego DISCOGS_TOKEN."}), 503
    job = {"id": f"{time.time_ns()}", "kind": "discogs_release", "discogs_release_id": release_id}
    with lock:
        queued += 1
    jobs.put(job)
    return jsonify({"ok": True, "id": job["id"]}), 202

@app.get("/api/health")
def health():
    return jsonify({"ok": True})


threading.Thread(target=worker, daemon=True).start()

if __name__ == "__main__":
    os.makedirs(DOWNLOAD_DIR, exist_ok=True)
    app.run(host=os.environ.get("HOST", "127.0.0.1"), port=int(os.environ.get("PORT", "8080")))
