# CD Library — Docker deployment

This is the reproducible Docker deployment for the native iOS CD Library backend.
It is separate from the existing Sunnify Web application and must not replace
`web-app/sunnify-backend/` or the web application's Compose project.

The image installs the Sunnify CLI from the **same repository checkout** used
to build the image. This keeps the CLI's MusicBrainz and Discogs code aligned
with the backend source.

## Requirements

- Debian or another Linux host with Docker Engine and Docker Compose v2.
- A checkout of this repository.
- Tailscale on the host if the service should be reachable remotely.
- A Discogs personal access token for Discogs search and release downloads.
  MusicBrainz and Spotify endpoints do not require this token.

## Deploy

From the repository root, copy the example environment file:

```bash
cp deploy/cd-library/.env.example deploy/cd-library/.env
chmod 600 deploy/cd-library/.env
```

Edit `deploy/cd-library/.env` and replace the placeholder
`DISCOGS_TOKEN` with your own token. Never commit `.env` or paste the token
into issue reports or chat. The repository's root `.gitignore` excludes
`.env` files.

Create the configuration directory and ensure the runtime UID/GID can write to
it. The defaults are UID/GID 1000:

```bash
mkdir -p deploy/cd-library/config /mnt/data/share/videos/music
sudo chown -R 1000:1000 deploy/cd-library/config
```

Build and start:

```bash
docker compose -f deploy/cd-library/compose.yaml up -d --build
```

Check status and logs:

```bash
docker compose -f deploy/cd-library/compose.yaml ps
docker compose -f deploy/cd-library/compose.yaml logs --tail=100
curl -fsS http://127.0.0.1:8089/api/health
```

The backend binds to host loopback on port 8089 by default. This is
intentional: use Tailscale Serve rather than exposing the Flask port directly.

## Tailscale Serve

Add a dedicated HTTPS listener without changing existing Serve entries:

```bash
sudo tailscale serve --bg --https=8444 http://127.0.0.1:8089
sudo tailscale serve status
```

Set the iOS app's server address to:

```text
https://YOUR-TAILSCALE-MACHINE-NAME.ts.net:8444
```

Keep the node tailnet-only. Do not use Funnel or expose port 8089 publicly.
The backend currently does not validate Bearer tokens; network restriction via
Tailscale is therefore an important part of the deployment boundary.

## Configuration

| Variable | Default | Purpose |
|---|---|---|
| `DISCOGS_TOKEN` | empty | Discogs personal access token |
| `HOST_PORT` | `8089` | Host loopback port proxied by Tailscale Serve |
| `MUSIC_DIR` | `/mnt/data/share/videos/music` | Host directory for downloaded music |
| `CONFIG_DIR` | `./config` | Persistent Sunnify configuration directory |
| `PUID` / `PGID` | `1000` | Container process UID/GID |

The container paths `/downloads` and `/config` are fixed. Do not remove
either volume: the first contains downloaded music and the second persists
Sunnify configuration.

## Update

Pull the desired repository revision, then rebuild and recreate only this
service:

```bash
docker compose -f deploy/cd-library/compose.yaml up -d --build --force-recreate
```

This does not touch the separate Sunnify Web Compose project. Avoid removing
the music or config bind-mounted directories when replacing the container.

## API smoke tests

```bash
curl -fsS http://127.0.0.1:8089/api/health
curl -fsS 'http://127.0.0.1:8089/api/search-discogs?barcode=YOUR_EAN'
```

The second command requires `DISCOGS_TOKEN`. Do not use a real download
endpoint as a connectivity test: it queues an actual download.

## Operational notes

- The example backend uses an in-memory queue and in-memory job history.
  Pending jobs and history are lost if the container restarts.
- The Flask development server is used by this small home-server example.
  For an internet-facing deployment, add a production WSGI server and proper
  authentication first. Do not expose this service publicly as-is.
- The service writes downloaded audio to the shared music directory. Keep
  backups of that directory independently of the container image.
