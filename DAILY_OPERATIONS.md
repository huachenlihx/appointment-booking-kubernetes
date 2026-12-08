# Appointment Booking Kubernetes — Daily Operations

Reusable startup, shutdown, status, port-forwarding and PostgreSQL backup scripts for the local development cluster.

## 1. Environment

| Item | Value |
|---|---|
| Project directory | Repository root (any local path) |
| Minikube wrapper | Project-local `./scripts/mk.sh` |
| Minikube profile | Selected via `MINIKUBE_PROFILE` (default `local-k8s`) |
| Driver | Docker Desktop |
| Application namespace | `appointment-booking` |
| Ingress controller namespace | `kube-system` |
| Frontend image | `huachenlihx/appointment_booking-frontend:1.0.0-k8s-ingress` |
| Database | `appointment_booking` |
| Database user | `appointment` |

These scripts assume the cluster and application have already been deployed, and the existing executable `scripts/mk.sh` selects the correct profile and preserves the Minikube environment configuration. They do not install or redeploy the application. Docker Desktop must be running before startup.

## 2. Daily quick reference

### 2.1 Terminal allocation

**Use five terminals (or five tabs in one terminal window) for the full daily workflow.** Four are dedicated to port forwarding, and one remains available for commands. Only two terminals are needed for normal customer frontend/API access (`terminal_1` and `terminal_2`).

| Terminal | Responsibility | Local port(s) | Required? |
|---|---|---|---|
| `terminal_1` | Startup, status, health checks, logs, backups and shutdown | None | Yes |
| `terminal_2` | Traefik forwarding: customer frontend and API | 3100 | Yes |
| `terminal_3` | Django backend forwarding: Admin | 8100 | Optional |
| `terminal_4` | Mailpit forwarding: Web UI and SMTP | 8055, 1055 | Optional |
| `terminal_5` | PostgreSQL forwarding: local database clients | 15432 | Optional |

`terminal_1` is reused throughout the day; no sixth terminal is needed for status or backups. The other four terminals remain occupied by their foreground port-forward commands. The labels are descriptive names, not shell commands.

### 2.2 Prepare every terminal

The wrapper is `scripts/mk.sh`. If missing, create it from `mk.example.sh` once, without overwriting your existing wrapper.

In **each** terminal, enter the repository root and select the same deployed profile. Replace the example directory with your actual repository location.

```bash
cd /path/to/appointment-booking-kubernetes
export MINIKUBE_PROFILE=local-k8s
```

One-time setup from the repository root (only copies if missing):

```bash
cp -n mk.example.sh scripts/mk.sh
chmod +x scripts/*.sh
```

For the custom Minikube installation used on Hua Chen’s Mac, run in **each terminal** (use the existing wrapper, not a separate default Minikube installation):

```bash
export MINIKUBE_BIN="$HOME/Development/minikube-docker/mk"
./scripts/mk.sh version
./scripts/mk.sh status
```

A stopped cluster may return a nonzero status before startup. For standard Minikube installations on PATH, omit the `MINIKUBE_BIN` override. No alias is needed for the scripts. The custom wrapper must preserve the original MINIKUBE_HOME and KUBECONFIG settings.

### 2.3 Start the cluster — terminal_1

Start Docker Desktop first, then run:

```bash
./scripts/start.sh
```

Wait for successful workload readiness checks before starting the forwards. This command returns to the shell prompt; keep `terminal_1` available for subsequent commands.

### 2.4 Start port forwarding — terminal_2 through terminal_5

**terminal_2 — Traefik (required)**

```bash
./scripts/port-forward.sh traefik
```

**terminal_3 — Django Admin (optional)**

```bash
./scripts/port-forward.sh backend
```

**terminal_4 — Mailpit (optional; both ports in one terminal)**

```bash
./scripts/port-forward.sh mailpit
```

**terminal_5 — PostgreSQL (optional)**

```bash
./scripts/port-forward.sh postgres
```

Run each command in its assigned terminal. Keep the forwarding processes running while using the corresponding applications. Do not press Ctrl+C merely because the command has printed `Forwarding from ...`; it is supposed to remain active.

### 2.5 Daily checks and backup — terminal_1

```bash
./scripts/status.sh
curl -fsS -o /dev/null -w 'Frontend: %{http_code}\n' http://localhost:3100/
curl -fsS http://localhost:3100/api/health/
```

If `terminal_4` is running, optionally check Mailpit:

```bash
curl -fsS -o /dev/null -w 'Mailpit: %{http_code}\n' http://localhost:8055/
```

Create a backup when needed (no PostgreSQL port forwarding required):

```bash
./scripts/backup-postgres.sh
```

### 2.6 Shutdown — terminal_2 through terminal_5, then terminal_1

1. Finish any active application work and backup in `terminal_1`.
2. Press Ctrl+C in each active forwarding terminal (`terminal_2`, `terminal_3`, `terminal_4`, `terminal_5`). Skip any optional terminals that were not opened.
3. In `terminal_1`, run the shutdown script and confirm with `y`:

```bash
./scripts/stop.sh
```

4. Once shutdown is complete, close the terminal tabs if desired. Docker Desktop can remain running for other projects.

### 2.7 Application access

| Access | Address |
|---|---|
| Customer frontend | http://localhost:3100/ |
| API health | http://localhost:3100/api/health/ |
| Django Admin | http://localhost:8100/admin/ |
| Mailpit Web UI | http://localhost:8055/ |
| Mailpit SMTP | `localhost:1055` |
| PostgreSQL | `localhost:15432` |

Only Traefik forwarding (3100) is required for normal customer frontend and API access. Internal Django-to-PostgreSQL and Django-to-Mailpit connections do not require host port forwarding.

## 3. One-time script setup

Perform this one-time setup in `terminal_1`. Create the directory if needed:

```bash
# Run from the repository root.
mkdir -p scripts
```

The following scripts are included in `scripts/`. The code blocks are retained for explanation and reference. The scripts use Bash (including macOS Bash 3.2) and call the existing wrapper directly, so no `alias mk` is needed. Each script locates `mk.sh` in its own directory, independently of the current working directory.

### `scripts/start.sh`

```bash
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
```

This checks workload readiness, not every business feature. It does not enable addons again or apply YAML automatically. If startup fails, investigate before continuing.

### `scripts/port-forward.sh`

```bash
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
```

**Wrapper requirement:** for reliable cleanup in `all` mode, `mk.sh` and any wrapper it calls should use `exec` for their final command (rather than leaving an intermediate shell waiting for a child). If this has not been verified, use the individual modes in separate terminals instead. This is the simplest and most reliable daily option. The script does not kill unrelated processes or automatically reconnect after a Pod replacement.

Individual modes (recommended five-terminal layout):

| Terminal | Command |
|---|---|
| `terminal_2` | `./scripts/port-forward.sh traefik` |
| `terminal_3` | `./scripts/port-forward.sh backend` |
| `terminal_4` | `./scripts/port-forward.sh mailpit` |
| `terminal_5` | `./scripts/port-forward.sh postgres` |

Run these in their assigned terminals, not sequentially in one terminal. Use `terminal_1` for verification:

```bash
curl -fsS -o /dev/null -w 'Frontend: %{http_code}\n' http://localhost:3100/
curl -fsS http://localhost:3100/api/health/
# Only if terminal_4 is active:
curl -fsS -o /dev/null -w 'Mailpit: %{http_code}\n' http://localhost:8055/
```

**Alternative two-terminal layout (all ports):** if wrapper cleanup has been verified, run `./scripts/port-forward.sh all` in `terminal_2`, and use `terminal_1` for everything else. Do not also run the individual forwarding commands in `terminal_3` through `terminal_5`, because the ports would conflict. Stop the combined forward with Ctrl+C in `terminal_2` before shutting down from `terminal_1`.

### `scripts/status.sh`

```bash
#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MK="$SCRIPT_DIR/mk.sh"
if [[ ! -x "$MK" ]]; then
  printf 'Missing executable wrapper: %s\nFrom the repository root, run: cp -n mk.example.sh scripts/mk.sh && chmod +x scripts/mk.sh\n' "$MK" >&2
  exit 1
fi
NS=appointment-booking

"$MK" status
"$MK" kubectl -- get nodes
"$MK" kubectl -- get pods,deployments,statefulsets,services,ingress,pvc -n "$NS"
"$MK" kubectl -- get deployment traefik -n kube-system
"$MK" kubectl -- get pv
"$MK" kubectl -- top nodes || printf 'Node metrics not ready.\n' >&2
"$MK" kubectl -- top pods -n "$NS" || printf 'Pod metrics not ready.\n' >&2

printf '\nLocal listeners (if any):\n'
for port in 3100 8100 8055 1055 15432; do
  lsof -nP -iTCP:"$port" -sTCP:LISTEN || true
done
```

A listening port does not prove the application is healthy; use the HTTP checks above. Metrics may take time to become available after startup.

### `scripts/backup-postgres.sh`

```bash
#!/usr/bin/env bash
set -euo pipefail
umask 077
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MK="$SCRIPT_DIR/mk.sh"
if [[ ! -x "$MK" ]]; then
  printf 'Missing executable wrapper: %s\nFrom the repository root, run: cp -n mk.example.sh scripts/mk.sh && chmod +x scripts/mk.sh\n' "$MK" >&2
  exit 1
fi
NS=appointment-booking
BACKUP_DIR="$HOME/Downloads/appointment-booking-kubernetes/backups"
mkdir -p "$BACKUP_DIR"
BACKUP_FILE="$BACKUP_DIR/appointment_booking_$(date +%Y%m%d_%H%M%S).dump"
TMP_FILE=$(mktemp "$BACKUP_DIR/.appointment_booking.XXXXXX")
trap 'rm -f "$TMP_FILE"' EXIT

"$MK" kubectl -- exec postgres-0 -n "$NS" -- \
  pg_dump -w -U appointment -d appointment_booking --format=custom > "$TMP_FILE"

test -s "$TMP_FILE"
"$MK" kubectl -- exec -i postgres-0 -n "$NS" -- \
  pg_restore --list < "$TMP_FILE" > /dev/null

# Do not overwrite an existing backup, even if two runs use the same timestamp.
ln "$TMP_FILE" "$BACKUP_FILE"
rm -f "$TMP_FILE"
chmod 600 "$BACKUP_FILE"
ls -lh "$BACKUP_FILE"
printf 'Backup created; archive catalog readable. Full restore not tested.\n'
```

The backup uses the same local PostgreSQL authentication that worked in the reference `pg_dump` test. `-w` prevents password prompts; if authentication changes, the script fails rather than embedding a password. The backup excludes cluster-wide roles and does not back up Mailpit, Kubernetes Secrets or manifests. A readable catalog is not proof of a complete successful restore; periodically test restoration into a separate database. Keep backups private and outside Git. No automatic backup deletion is performed.

### `scripts/stop.sh`

```bash
#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MK="$SCRIPT_DIR/mk.sh"
if [[ ! -x "$MK" ]]; then
  printf 'Missing executable wrapper: %s\nFrom the repository root, run: cp -n mk.example.sh scripts/mk.sh && chmod +x scripts/mk.sh\n' "$MK" >&2
  exit 1
fi

printf 'Stop active port-forwarding terminals with Ctrl+C before continuing.\n'
read -r -p "Stop ${MINIKUBE_PROFILE:-local-k8s} now? [y/N] " answer
case "$answer" in
  y|Y|yes|YES) ;;
  *) printf 'Shutdown cancelled.\n'; exit 0 ;;
esac
"$MK" stop
# A stopped cluster can return a nonzero status; display it without treating it as a failed stop.
"$MK" status || true
```

This stops the existing cluster, not Docker Desktop or unrelated containers. It never deletes the cluster or volumes.

### Make the scripts executable

```bash
chmod +x scripts/*.sh
```

Optional syntax checks before first use:

```bash
for script in scripts/*.sh; do bash -n "$script" || break; done
```

## 4. Manual command reference (without scripts)

Use the same five-terminal allocation as Section 2. Prepare each terminal with the repository directory and profile environment variables, then define the alias in each terminal where manual commands are used:

```bash
alias mk='./scripts/mk.sh'
```

### terminal_1 — Startup and readiness

```bash
mk start
mk status
mk kubectl -- wait --for=condition=Ready nodes --all --timeout=180s
mk kubectl -- rollout status deployment/coredns -n kube-system --timeout=180s
mk kubectl -- rollout status statefulset/postgres -n appointment-booking --timeout=360s
mk kubectl -- rollout status deployment/backend -n appointment-booking --timeout=360s
mk kubectl -- rollout status deployment/frontend -n appointment-booking --timeout=180s
mk kubectl -- rollout status deployment/mailpit -n appointment-booking --timeout=180s
mk kubectl -- rollout status deployment/traefik -n kube-system --timeout=180s
mk kubectl -- get pods -n appointment-booking
mk kubectl -- get pvc -n appointment-booking
```

### terminal_2 — Traefik

```bash
mk kubectl -- port-forward service/traefik 3100:80 -n kube-system
```

### terminal_3 — Django Admin (optional)

```bash
mk kubectl -- port-forward service/backend 8100:8000 -n appointment-booking
```

### terminal_4 — Mailpit (optional)

```bash
mk kubectl -- port-forward service/mailpit 8055:8025 1055:1025 -n appointment-booking
```

### terminal_5 — PostgreSQL (optional)

```bash
mk kubectl -- port-forward service/db 15432:5432 -n appointment-booking
```

### terminal_1 — Daily monitoring

```bash
mk kubectl -- get pods -n appointment-booking
mk kubectl -- top nodes
mk kubectl -- top pods -n appointment-booking
curl -i http://localhost:3100/api/health/
```

### Shutdown — terminal_2 through terminal_5, then terminal_1

Press Ctrl+C in each active forwarding terminal. Then, in `terminal_1`:

```bash
mk stop
mk status
```

## 5. Troubleshooting

Run diagnostic commands in `terminal_1`, and restart failed forwards in their assigned terminals.

| Symptom | Action |
|---|---|
| Missing wrapper | Run `cp -n mk.example.sh scripts/mk.sh` and `chmod +x scripts/mk.sh` from the repository root. |
| Wrong Minikube cluster | Verify `MINIKUBE_PROFILE` and `MINIKUBE_BIN` in each terminal before starting. |
| Docker daemon unavailable | Start Docker Desktop and run `docker info`. |
| `address already in use` | Run `lsof -nP -iTCP:8100 -sTCP:LISTEN` (substitute the affected port). Inspect the PID using `ps -ww -p PID -o pid,ppid,command`. Stop only a confirmed obsolete forwarding process. |
| Forwarding ends after Pod replacement | Restart the appropriate forwarding command. |
| Traefik addon callback reports API connection refused | Check `mk addons list`, Traefik Deployment readiness, IngressClass and HTTP access. The reference restart produced this warning but Traefik recovered. Do not reinstall a healthy addon. |
| Metrics unavailable | Check `mk kubectl -- rollout status deployment/metrics-server -n kube-system --timeout=180s`. |
| Workload fails readiness | Inspect `mk kubectl -- get pods -n appointment-booking`, `describe pod`, and `logs`. |
| Customer session check fails | Verify the API health endpoint and browser Network tab. The current same-origin image should use port 3100, not 8100. |
| PostgreSQL backup fails | Check database readiness, authentication and available local disk space. Do not treat a failed dump as a usable backup. |

## 6. Safety and daily operating rules

- Normal daily operations require no Docker rebuild, YAML reapply, database migration or superuser recreation.
- Never use `mk delete`, delete the namespace, PVC or PV for routine shutdown. The current PV reclaim policy is `Delete`.
- Keep `scripts/mk.sh` and local Secret configuration according to the project's existing Git ignore policy; never commit credentials or database dumps.
- Keep the current Docker Desktop port assignments unchanged. The Kubernetes forwarded ports were chosen to avoid the existing Docker application ports.
- Port forwarding binds to localhost and is intended for local development, not public production hosting.
- Normal `stop`/`start` persistence was verified in the reference validation; the corrected scripts were syntax-checked and exercised with mocked commands, not against a live cluster.


