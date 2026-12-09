#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MK="$SCRIPT_DIR/mk.sh"
if [[ ! -x "$MK" ]]; then
  printf 'Missing executable wrapper: %s\nFrom the repository root, run: cp -n mk.example.sh scripts/mk.sh && chmod +x scripts/mk.sh\n' "$MK" >&2
  exit 1
fi
NS="${APP_NAMESPACE:-appointment-booking}"

docker info >/dev/null
# The local shared mk wrapper handles Traefik recovery after cluster startup.
# On standard Minikube, Traefik must already be configured for this project.
"$MK" start
"$MK" status
"$MK" kubectl -- wait --for=condition=Ready nodes --all --timeout=180s
"$MK" kubectl -- rollout status deployment/coredns -n kube-system --timeout=180s
"$MK" kubectl -- rollout status statefulset/postgres -n "$NS" --timeout=360s
"$MK" kubectl -- rollout status deployment/backend -n "$NS" --timeout=360s
"$MK" kubectl -- rollout status deployment/frontend -n "$NS" --timeout=180s
"$MK" kubectl -- rollout status deployment/mailpit -n "$NS" --timeout=180s
"$MK" kubectl -- rollout status deployment/traefik -n kube-system --timeout=180s
# Rollout status alone can briefly reflect stale controller status after a restart.
# Check actual Pod readiness using each workload's label selector.
wait_for_workload_pods() {
  local namespace="$1" workload="$2" timeout="$3" selector expressions
  expressions="$("$MK" kubectl -- get "$workload" -n "$namespace" \
    -o 'go-template={{with .spec.selector.matchExpressions}}{{len .}}{{else}}0{{end}}')"
  if [[ "$expressions" != 0 ]]; then
    printf 'Unsupported matchExpressions selector on %s in %s; cannot verify Pod readiness.\n' "$workload" "$namespace" >&2
    return 1
  fi
  selector="$("$MK" kubectl -- get "$workload" -n "$namespace" \
    -o 'go-template={{range $k, $v := .spec.selector.matchLabels}}{{printf "%s=%s," $k $v}}{{end}}')"
  selector="${selector%,}"
  if [[ -z "$selector" ]]; then
    printf 'No Pod selector found for %s in %s.\n' "$workload" "$namespace" >&2
    return 1
  fi
  "$MK" kubectl -- wait --for=condition=Ready pod -n "$namespace" -l "$selector" --timeout="$timeout"
}
wait_for_workload_pods kube-system deployment/coredns 180s
wait_for_workload_pods "$NS" statefulset/postgres 360s
wait_for_workload_pods "$NS" deployment/backend 360s
wait_for_workload_pods "$NS" deployment/frontend 180s
wait_for_workload_pods "$NS" deployment/mailpit 180s
wait_for_workload_pods kube-system deployment/traefik 180s
"$MK" kubectl -- get pods -n "$NS" -o wide
"$MK" kubectl -- get pvc -n "$NS"
printf '\nWorkloads ready. Start scripts/port-forward.sh all in another terminal.\n'
