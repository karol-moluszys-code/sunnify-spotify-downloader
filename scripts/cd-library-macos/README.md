# CD Library — lokalny backend na macOS Intel

Uruchomienie testowego backendu CD Library na Macu bez Dockera.

## Wymagania

- macOS na Intel (x86_64)
- Homebrew
- Python 3.11 lub nowszy
- FFmpeg (bootstrap instaluje brakujące Python/FFmpeg przez Homebrew)

## Instalacja

Z poziomu katalogu głównego repozytorium:

```bash
bash scripts/cd-library-macos/bootstrap.sh
```

Bootstrap tworzy `.venv-cdlibrary/`, instaluje bieżący checkout Sunnify w trybie editable oraz Flask. Dzięki temu kolejne zmiany w kodzie repozytorium są widoczne bez ponownej instalacji pakietu.

## Uruchamianie i zatrzymywanie

```bash
bash scripts/cd-library-macos/start.sh
bash scripts/cd-library-macos/stop.sh
```

Log backendu: `~/Library/Logs/CDLibraryBackend/backend.log`

Pobrane pliki domyślnie trafiają do `~/Music/CDLibrary`. Można zmienić katalog:

```bash
CDLIBRARY_DOWNLOAD_DIR="$HOME/Music/Test-CDs" bash scripts/cd-library-macos/start.sh
```

## Test z iPhone'a

Domyślnie backend nasłuchuje wyłącznie na `127.0.0.1`, więc jest dostępny tylko na Macu. Do testu z iPhone'a w tej samej, zaufanej sieci:

```bash
CDLIBRARY_HOST=0.0.0.0 bash scripts/cd-library-macos/start.sh
```

Następnie ustaw w aplikacji adres `http://ADRES-IP-MACA:8080`. Adres IP Maca sprawdzisz w Ustawienia systemowe → Sieć.

**Bezpieczeństwo:** przykładowy backend nie weryfikuje Bearer tokena. Nie przekierowuj portu na routerze ani nie wystawiaj go do Internetu. Do testu poza domową siecią najpierw dodamy prawdziwą autoryzację i odpowiednie ograniczenie interfejsu sieciowego.

## Sprawdzenie

```bash
.venv-cdlibrary/bin/sunnify download-release --help
curl http://127.0.0.1:8080/api/health
```

Backend używa CLI z tego samego checkoutu. Komenda `download-release` musi obsługiwać flagi przekazywane przez worker (`--out`, `--format flac`, `--title-only`, `--no-lyrics`, `--json`).

To lokalne środowisko testowe, nie produkcyjny serwer. Test end-to-end z fizycznym CD i rzeczywistym pobieraniem nadal jest wymagany.

## Discogs

Aby włączyć dodatkowe wyszukiwanie po EAN w Discogs, ustaw token w terminalu
przed uruchomieniem backendu:

```bash
export DISCOGS_TOKEN='TWÓJ_OSOBISTY_TOKEN'
bash scripts/cd-library-macos/start.sh
```

Token jest używany wyłącznie przez backend i nie powinien być commitowany.
