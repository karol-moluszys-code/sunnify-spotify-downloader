#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
VENV="$ROOT/.venv-cdlibrary"
DOWNLOAD_DIR="${CDLIBRARY_DOWNLOAD_DIR:-$HOME/Music/CDLibrary}"

fail() { printf 'BŁĄD: %s\n' "$*" >&2; exit 1; }
info() { printf '\n==> %s\n' "$*"; }

[[ "$(uname -s)" == "Darwin" ]] || fail "Ten bootstrap jest przeznaczony dla macOS."
[[ "$(uname -m)" == "x86_64" ]] || fail "Ten wariant jest przygotowany dla Maców Intel (x86_64)."

command -v brew >/dev/null 2>&1 || fail "Brak Homebrew. Zainstaluj Homebrew z https://brew.sh i uruchom skrypt ponownie."

PYTHON=""
for candidate in python3.12 python3.11 python3; do
  if command -v "$candidate" >/dev/null 2>&1; then
    version="$("$candidate" -c 'import sys; print("%d.%d" % sys.version_info[:2])')"
    major="${version%%.*}"
    minor="${version#*.}"
    if (( major > 3 || (major == 3 && minor >= 11) )); then
      PYTHON="$(command -v "$candidate")"
      break
    fi
  fi
done

if [[ -z "$PYTHON" ]]; then
  info "Instaluję Python 3.12 przez Homebrew"
  brew install python@3.12
  PYTHON="$(brew --prefix python@3.12)/bin/python3.12"
fi

if ! command -v ffmpeg >/dev/null 2>&1; then
  info "Instaluję FFmpeg przez Homebrew"
  brew install ffmpeg
fi

info "Tworzę środowisko Python: $VENV"
if [[ ! -x "$VENV/bin/python" ]]; then
  "$PYTHON" -m venv "$VENV"
fi

info "Instaluję Sunnify z bieżącego checkoutu repozytorium i Flask"
"$VENV/bin/python" -m pip install --upgrade pip setuptools wheel
"$VENV/bin/python" -m pip install -e "$ROOT" "Flask>=3.0,<4"

mkdir -p "$DOWNLOAD_DIR" "$HOME/Library/Logs/CDLibraryBackend" "$HOME/Library/Application Support/CDLibraryBackend"

info "Sprawdzam wymagane komendy"
"$VENV/bin/sunnify" --version
"$VENV/bin/sunnify" download-release --help >/dev/null
ffmpeg -version | head -n 1

cat <<EOF

Gotowe.

Repozytorium: $ROOT
Python:       $PYTHON
Sunnify CLI:  $VENV/bin/sunnify
Pobrane pliki: $DOWNLOAD_DIR

Uruchom backend:
  bash "$SCRIPT_DIR/start.sh"

Domyślnie backend nasłuchuje tylko na tym Macu (127.0.0.1).
Aby połączyć iPhone'a w zaufanej sieci lokalnej, uruchom:
  CDLIBRARY_HOST=0.0.0.0 bash "$SCRIPT_DIR/start.sh"

Wtedy ustaw w aplikacji adres http://ADRES-IP-MACA:8080.
Nie wystawiaj portu do Internetu. Przed dostępem spoza localhost dodaj autoryzację po stronie backendu.
EOF
