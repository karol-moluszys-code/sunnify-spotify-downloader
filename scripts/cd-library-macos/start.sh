#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
VENV="$ROOT/.venv-cdlibrary"
BACKEND="$ROOT/examples/cd-library-docker-backend/app.py"
STATE_DIR="$HOME/Library/Application Support/CDLibraryBackend"
LOG_DIR="$HOME/Library/Logs/CDLibraryBackend"
PID_FILE="$STATE_DIR/backend.pid"
LOG_FILE="$LOG_DIR/backend.log"

[[ -x "$VENV/bin/python" ]] || { echo "Brak środowiska. Najpierw uruchom: bash $SCRIPT_DIR/bootstrap.sh" >&2; exit 1; }
[[ -f "$BACKEND" ]] || { echo "Nie znaleziono backendu: $BACKEND" >&2; exit 1; }

mkdir -p "$STATE_DIR" "$LOG_DIR" "${CDLIBRARY_DOWNLOAD_DIR:-$HOME/Music/CDLibrary}"

if [[ -f "$PID_FILE" ]]; then
  old_pid="$(cat "$PID_FILE" 2>/dev/null || true)"
  if [[ -n "$old_pid" ]] && kill -0 "$old_pid" 2>/dev/null; then
    echo "Backend już działa (PID $old_pid). Log: $LOG_FILE"
    exit 0
  fi
  rm -f "$PID_FILE"
fi

export SUNNIFY_BIN="$VENV/bin/sunnify"
export DOWNLOAD_DIR="${CDLIBRARY_DOWNLOAD_DIR:-$HOME/Music/CDLibrary}"
export SUNNIFY_HOME="$HOME"
export HOST="${CDLIBRARY_HOST:-127.0.0.1}"
export PORT="${CDLIBRARY_PORT:-8080}"

nohup "$VENV/bin/python" "$BACKEND" >>"$LOG_FILE" 2>&1 &
pid=$!
echo "$pid" > "$PID_FILE"

for _ in {1..30}; do
  if curl --silent --fail "http://127.0.0.1:$PORT/api/health" >/dev/null; then
    echo "CD Library backend działa (PID $pid)."
    echo "Adres lokalny: http://127.0.0.1:$PORT"
    echo "Log: $LOG_FILE"
    exit 0
  fi
  if ! kill -0 "$pid" 2>/dev/null; then
    rm -f "$PID_FILE"
    echo "Backend zakończył pracę. Ostatnie logi:" >&2
    tail -n 60 "$LOG_FILE" >&2 || true
    exit 1
  fi
  sleep 1
done

echo "Backend wystartował, ale healthcheck nie odpowiedział. Sprawdź: $LOG_FILE" >&2
exit 1
