#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MK="$SCRIPT_DIR/mk.sh"
if [[ ! -x "$MK" ]]; then
  printf 'Missing executable wrapper: %s\nFrom the repository root, run: cp -n mk.example.sh scripts/mk.sh && chmod +x scripts/mk.sh\n' "$MK" >&2
  exit 1
fi
NS=appointment-booking

docker info >/dev/null
"$MK" start
"$MK" status
"$MK" kubectl -- wait --for=condition=Ready nodes --all --timeout=180s
"$MK" kubectl -- rollout status deployment/coredns -n kube-system --timeout=180s
"$MK" kubectl -- rollout status statefulset/postgres -n "$NS" --timeout=360s
"$MK" kubectl -- rollout status deployment/backend -n "$NS" --timeout=360s
"$MK" kubectl -- rollout status deployment/frontend -n "$NS" --timeout=180s
"$MK" kubectl -- rollout status deployment/mailpit -n "$NS" --timeout=180s
"$MK" kubectl -- rollout status deployment/traefik -n kube-system --timeout=180s
"$MK" kubectl -- get pods -n "$NS" -o wide
"$MK" kubectl -- get pvc -n "$NS"
printf '\nWorkloads ready. Start scripts/port-forward.sh in another terminal.\n'
