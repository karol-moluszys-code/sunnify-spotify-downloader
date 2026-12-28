# CD Library Docker backend example

Ten katalog zawiera wariant Flaska przeznaczony dla natywnej aplikacji CD Library i domowego wdrożenia Sunnify przez Docker/Tailscale.

To **nie jest** backend istniejącej aplikacji webowej w `web-app/sunnify-backend/`. Nie kopiuj tego pliku nad tamten `app.py`.

## Endpointy

- `POST /api/download-release` — przyjmuje JSON `{"release_mbid":"<MusicBrainz release MBID>"}` i dodaje wydanie do kolejki.\n- `GET /api/search-discogs?barcode=<EAN>` — wyszukuje wydania w Discogs po kodzie kreskowym.\n- `POST /api/download-discogs-release` — przyjmuje JSON `{"discogs_release_id":"<numeric ID>"}` i dodaje wydanie Discogs do kolejki.
- `POST /api/download` — opcjonalna ścieżka dla linków Spotify.
- `GET /api/state` — stan zadania, historia i liczba oczekujących.
- `GET /api/health` — healthcheck.

## Konfiguracja

Zmienne środowiskowe:
- `DOWNLOAD_DIR` — katalog docelowy, domyślnie `/downloads`.
- `SUNNIFY_BIN` — ścieżka do wykonywalnego CLI Sunnify.\n- `DISCOGS_TOKEN` — osobisty token Discogs wymagany do wyszukiwania i pobierania metadanych. Ustaw go w środowisku backendu; nie wpisuj go do repozytorium ani aplikacji iOS.
- `PORT` — port HTTP, domyślnie `8080`.

Wymagany jest Flask oraz instalacja Sunnify CLI z komendą `download-release`. Backend uruchamia worker w osobnym wątku.

## Ważne przed wdrożeniem

- Aplikacja iOS wysyła opcjonalny nagłówek Bearer, ale ten przykład nie weryfikuje tokena. Nie traktuj go jako zabezpieczonego przed nieautoryzowanym dostępem. Ogranicz dostęp sieciowo przez Tailscale i dodaj walidację tokena po stronie serwera przed udostępnieniem endpointów.
- Funkcja `/` renderuje `templates/index.html`; ten przykład zawiera wyłącznie plik API. Jeśli nie dostarczysz szablonu, korzystaj z endpointów `/api/*` albo dodaj własny szablon.
- Worker przekazuje do CLI opcje `--format`, `--title-only` i `--no-lyrics`. Komenda Discogs wymaga `DISCOGS_TOKEN` w środowisku procesu backendu.
- To przykład integracyjny; nie został jeszcze przetestowany end-to-end z Twoim kontenerem.
