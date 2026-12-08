#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MK="$SCRIPT_DIR/mk.sh"
if [[ ! -x "$MK" ]]; then
  printf 'Missing executable wrapper: %s\nFrom the repository root, run: cp -n mk.example.sh scripts/mk.sh && chmod +x scripts/mk.sh\n' "$MK" >&2
  exit 1
fi
NS=appointment-booking
mode=${1:-traefik}

case "$mode" in
  traefik)
    exec "$MK" kubectl -- port-forward --address=localhost service/traefik 3100:80 -n kube-system ;;
  backend)
    exec "$MK" kubectl -- port-forward --address=localhost service/backend 8100:8000 -n "$NS" ;;
  mailpit)
    exec "$MK" kubectl -- port-forward --address=localhost service/mailpit 8055:8025 1055:1025 -n "$NS" ;;
  postgres)
    exec "$MK" kubectl -- port-forward --address=localhost service/db 15432:5432 -n "$NS" ;;
  all)
    printf 'Starting all forwards. Press Ctrl+C to stop them.\n'
    # Each child uses exec to avoid an extra shell around the wrapper.
    # Keep the complete foreground job in this terminal; Ctrl+C signals its process group.
    pids=()
    cleanup() {
      for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done
      for pid in "${pids[@]}"; do wait "$pid" 2>/dev/null || true; done
    }
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    # Use the wrapper for every forward; see wrapper requirement below.
    for target in traefik backend mailpit postgres; do
      bash "$SCRIPT_DIR/port-forward.sh" "$target" &
      pids+=("$!")
    done
    while :; do
      for pid in "${pids[@]}"; do
        if ! kill -0 "$pid" 2>/dev/null; then
          printf 'A port-forward exited. Check output and restart forwarding.\n' >&2
          exit 1
        fi
      done
      sleep 1
    done ;;
  *) printf 'Usage: %s [traefik|backend|mailpit|postgres|all]\n' "$0" >&2; exit 2 ;;
esac
