#!/usr/bin/env bash
# Run this script, do not source it. Compatible with macOS Bash 3.2.
set -eo pipefail

NS="${APP_NAMESPACE:-appointment-booking}"
CONTEXT="${KUBE_CONTEXT:-${MINIKUBE_PROFILE:-local-k8s}}"
TIMEOUT="${READY_TIMEOUT:-180s}"
mode="${1:-traefik}"

case "$mode" in
  traefik|backend|mailpit|postgres|all) ;;
  *) printf 'Usage: %s [traefik|backend|mailpit|postgres|all]\n' "$0" >&2; exit 2 ;;
esac

if [[ -z "${KUBECONFIG:-}" && -f "$HOME/Development/minikube-docker/data/kubeconfig" ]]; then
  export KUBECONFIG="$HOME/Development/minikube-docker/data/kubeconfig"
fi

# Prefer a real kubectl executable, not a minikube alias/wrapper.
if [[ -n "${KUBECTL_BIN:-}" ]]; then
  KUBECTL="$(type -P "$KUBECTL_BIN" || true)"
else
  KUBECTL="$(type -P kubectl || true)"
  if [[ -z "$KUBECTL" ]]; then
    os="$(uname -s | tr '[:upper:]' '[:lower:]')"
    arch="$(uname -m)"
    case "$arch" in arm64|aarch64) arch=arm64 ;; x86_64|amd64) arch=amd64 ;; esac
    version="${KUBERNETES_VERSION:-v1.37.0}"
    for base in "${MINIKUBE_HOME:-$HOME/.minikube}" "$HOME/Development/minikube-docker/data"; do
      for cache in "$base/cache" "$base/.minikube/cache"; do
        candidate="$cache/$os/$arch/$version/kubectl"
        if [[ -x "$candidate" ]]; then KUBECTL="$candidate"; break 2; fi
      done
    done
  fi
fi
if [[ -z "$KUBECTL" || ! -x "$KUBECTL" ]]; then
  printf 'kubectl not found. Install kubectl or set KUBECTL_BIN to the cached kubectl executable.\n' >&2
  exit 1
fi
if [[ "$KUBECTL" -ef "$(dirname "$KUBECTL")/minikube" ]]; then
  printf 'kubectl resolves to minikube. Set KUBECTL_BIN to a real kubectl executable.\n' >&2
  exit 1
fi
K=("$KUBECTL" --context "$CONTEXT")

configure_target() {
  case "$1" in
    traefik) namespace=kube-system; service=traefik; workload=deployment/traefik; ports=(3100:80) ;;
    backend) namespace="$NS"; service=backend; workload=deployment/backend; ports=(8100:8000) ;;
    mailpit) namespace="$NS"; service=mailpit; workload=deployment/mailpit; ports=(8055:8025 1055:1025) ;;
    postgres) namespace="$NS"; service=db; workload=statefulset/postgres; ports=(15432:5432) ;;
  esac
}

check_ready() {
  configure_target "$1"
  printf '[%s] Checking workload and Pod readiness...\n' "$1"
  "${K[@]}" -n "$namespace" rollout status "$workload" --timeout="$TIMEOUT"
  selector="$("${K[@]}" -n "$namespace" get "service/$service" \
    -o 'go-template={{range $k, $v := .spec.selector}}{{printf "%s=%s," $k $v}}{{end}}')"
  selector="${selector%,}"
  if [[ -z "$selector" ]]; then
    printf '[%s] Service %s has no Pod selector.\n' "$1" "$service" >&2
    return 1
  fi
  "${K[@]}" -n "$namespace" wait --for=condition=Ready pod -l "$selector" --timeout="$TIMEOUT"
}

printf 'Using kubectl: %s (context: %s)\n' "$KUBECTL" "$CONTEXT"
if [[ "$mode" != all ]]; then
  check_ready "$mode"
  exec "${K[@]}" -n "$namespace" port-forward --address=localhost "service/$service" "${ports[@]}"
fi

targets=(traefik backend mailpit postgres)
pids=()
cleanup() {
  for pid in "${pids[@]}"; do kill -TERM "$pid" 2>/dev/null || true; done
  for pid in "${pids[@]}"; do wait "$pid" 2>/dev/null || true; done
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Validate all workloads before launching any long-running process.
for target in "${targets[@]}"; do check_ready "$target"; done
printf 'Starting all forwards. Press Ctrl+C to stop them.\n'
for target in "${targets[@]}"; do
  configure_target "$target"
  printf '[%s] Forwarding service/%s: %s\n' "$target" "$service" "${ports[*]}"
  # Launch kubectl directly so each recorded PID belongs to kubectl itself.
  "${K[@]}" -n "$namespace" port-forward --address=localhost "service/$service" "${ports[@]}" &
  pids+=("$!")
done

while :; do
  for i in "${!pids[@]}"; do
    pid="${pids[$i]}"
    if ! kill -0 "$pid" 2>/dev/null; then
      status=0
      wait "$pid" || status=$?
      printf '[%s] Port-forward exited (status %s). Stopping all forwards.\n' "${targets[$i]}" "$status" >&2
      exit 1
    fi
  done
  sleep 1
done
