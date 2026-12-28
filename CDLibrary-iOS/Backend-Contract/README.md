# Kontrakt backendu Sunnify

Aplikacja komunikuje się z backendem Flask osiągalnym przez Tailscale.

## POST `/api/download-release`

Żądanie:

```json
{"release_mbid":"11111111-1111-4111-8111-111111111111"}
```

Odpowiedź HTTP 202:

```json
{"ok":true,"id":"job-id"}
```

Backend dodaje wybrane wydanie MusicBrainz do kolejki. Worker uruchamia:

```bash
sunnify download-release <release-mbid>
```

Aplikacja wyszukuje wydania bezpośrednio w MusicBrainz po kodzie kreskowym i wysyła wyłącznie ręcznie wybrane release MBID, nie recording MBID.

## Opcjonalna ścieżka Spotify

`POST /api/download`:

```json
{"url":"https://open.spotify.com/album/ALBUM_ID"}
```

Odpowiedź jest taka sama jak dla MusicBrainz.

## Pozostałe endpointy

- `GET /api/state` — bieżące zadanie, historia i liczba oczekujących.
- `GET /api/health` — healthcheck.

## Sieć i autoryzacja

- Ustaw adres hosta Sunnify osiągalny przez Tailscale.
- Nie wystawiaj Flaska publicznie.
- Aplikacja wysyła nagłówek Bearer, jeśli skonfigurowano token. Backend musi samodzielnie zweryfikować ten nagłówek — samo wysyłanie tokena nie zapewnia ochrony.
- Preferuj HTTPS przez Tailscale Serve, jeśli konfiguracja na to pozwala.


## Discogs fallback

Backend udostępnia `GET /api/search-discogs?barcode=<EAN>` oraz
`POST /api/download-discogs-release` z polem `discogs_release_id`.
Aplikacja iOS nie przechowuje tokena Discogs. Ustaw `DISCOGS_TOKEN`
w środowisku procesu backendu. MusicBrainz nadal działa niezależnie.
