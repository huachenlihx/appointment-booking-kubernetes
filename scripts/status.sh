#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MK="$SCRIPT_DIR/mk.sh"
if [[ ! -x "$MK" ]]; then
  printf 'Missing executable wrapper: %s\nFrom the repository root, run: cp -n mk.example.sh scripts/mk.sh && chmod +x scripts/mk.sh\n' "$MK" >&2
  exit 1
fi
NS="${APP_NAMESPACE:-appointment-booking}"

"$MK" status
"$MK" kubectl -- get nodes
"$MK" kubectl -- get pods,deployments,statefulsets,services,ingress,pvc -n "$NS"
"$MK" kubectl -- get deployment traefik -n kube-system
"$MK" kubectl -- get pv
"$MK" kubectl -- top nodes || printf 'Node metrics not ready.\n' >&2
"$MK" kubectl -- top pods -n "$NS" || printf 'Pod metrics not ready.\n' >&2

printf '\nLocal listeners (if any):\n'
if command -v lsof >/dev/null 2>&1; then
  for port in 3100 8100 8055 1055 15432; do
    printf 'Port %s:\n' "$port"
    lsof -nP -iTCP:"$port" -sTCP:LISTEN || true
  done
else
  printf 'lsof not installed; skipping local listener check.\n' >&2
fi
