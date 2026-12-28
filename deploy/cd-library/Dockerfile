FROM debian:trixie-slim

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONUNBUFFERED=1 \
    HOME=/config \
    PATH="/opt/venv/bin:${PATH}"

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
       ca-certificates \
       ffmpeg \
       python3 \
       python3-pip \
       python3-venv \
       libglib2.0-0 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /src

# Install the CLI from this checkout, so the image always contains the same
# MusicBrainz/Discogs implementation as the source revision being deployed.
COPY pyproject.toml README.md ./
COPY Spotify_Downloader.py spotifydown_api.py musicbrainz_api.py discogs_api.py sunnify_cli.py Template.py lyrics.py sunnify_ui.py ./

RUN python3 -m venv /opt/venv \
    && /opt/venv/bin/pip install --no-cache-dir --upgrade pip \
    && /opt/venv/bin/pip install --no-cache-dir .

WORKDIR /app
COPY examples/cd-library-docker-backend/app.py /app/app.py

ENV SUNNIFY_BIN=/opt/venv/bin/sunnify

EXPOSE 8080
CMD ["python", "/app/app.py"]
