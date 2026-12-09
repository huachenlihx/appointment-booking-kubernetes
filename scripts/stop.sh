#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MK="$SCRIPT_DIR/mk.sh"
if [[ ! -x "$MK" ]]; then
  printf 'Missing executable wrapper: %s\nFrom the repository root, run: cp -n mk.example.sh scripts/mk.sh && chmod +x scripts/mk.sh\n' "$MK" >&2
  exit 1
fi

printf 'Stop active port-forwarding terminals with Ctrl+C before continuing.\n'
if ! read -r -p "Stop ${MINIKUBE_PROFILE:-local-k8s} now? [y/N] " answer; then
  printf '\nShutdown cancelled (no input).\n'
  exit 0
fi
case "$answer" in
  [yY]|[yY][eE][sS]) ;;
  *) printf 'Shutdown cancelled.\n'; exit 0 ;;
esac
"$MK" stop
# A stopped cluster can return a nonzero status; display it without treating it as a failed stop.
"$MK" status || true
