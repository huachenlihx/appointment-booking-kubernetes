#!/usr/bin/env bash

set -euo pipefail

MINIKUBE_PROFILE="${MINIKUBE_PROFILE:-local-k8s}"
# Optional: set MINIKUBE_BIN to an executable or custom wrapper.
MK_EXECUTABLE="${MINIKUBE_BIN:-$HOME/Development/minikube-docker/mk}"

if ! command -v "$MK_EXECUTABLE" >/dev/null 2>&1; then
    echo "Minikube not found. Install it or set MINIKUBE_BIN." >&2
    exit 1
fi

exec "$MK_EXECUTABLE" -p "$MINIKUBE_PROFILE" "$@"
