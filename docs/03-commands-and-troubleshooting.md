# 03 — Commands and troubleshooting

> **Before running commands in any terminal:** enter the repository root, ensure `./scripts/mk.sh` exists and is executable, and export the same `MINIKUBE_PROFILE` used for deployment (and `MINIKUBE_BIN` if required by a custom installation). See [profile setup](01-setup-and-run.md#2-select-a-minikube-profile). Commands use the full wrapper syntax; no `k`, `a` or `mk` shell function is required.

A service port-forward selects a Pod and may terminate when that Pod is replaced; restart the forward when needed.

## Command reference

```bash
./scripts/mk.sh status
./scripts/mk.sh kubectl -- get nodes -o wide
./scripts/mk.sh kubectl -- get namespaces
./scripts/mk.sh kubectl -- get storageclass
./scripts/mk.sh kubectl -- get ingressclass
./scripts/mk.sh kubectl -- top nodes
./scripts/mk.sh kubectl -- -n appointment-booking get all
./scripts/mk.sh kubectl -- -n appointment-booking get pvc,configmap,secret,ingress
./scripts/mk.sh kubectl -- -n appointment-booking get pods -o wide -w
./scripts/mk.sh kubectl -- -n appointment-booking get endpointslices
./scripts/mk.sh kubectl -- -n appointment-booking get events --sort-by=.lastTimestamp
./scripts/mk.sh kubectl -- -n appointment-booking describe deployment backend
./scripts/mk.sh kubectl -- -n appointment-booking describe pod POD_NAME
./scripts/mk.sh kubectl -- -n appointment-booking logs deployment/backend --tail=100
./scripts/mk.sh kubectl -- -n appointment-booking logs -f deployment/backend
./scripts/mk.sh kubectl -- -n appointment-booking logs POD_NAME -c wait-for-postgres
./scripts/mk.sh kubectl -- -n appointment-booking logs POD_NAME -c backend --previous
./scripts/mk.sh kubectl -- -n appointment-booking exec -it deployment/backend -- sh
./scripts/mk.sh kubectl -- -n appointment-booking exec deployment/backend -- python manage.py check
./scripts/mk.sh kubectl -- -n appointment-booking exec -it postgres-0 -- psql -U appointment -d appointment_booking
./scripts/mk.sh kubectl -- -n appointment-booking top pods
```

Replace POD_NAME with the actual Pod name. `--previous` needs a previously terminated container. `./scripts/mk.sh kubectl -- -n appointment-booking top pods` requires metrics-server and available metrics; the reference Minikube environment had this addon enabled. Exit psql with `\q` and shell with `exit`. SQL examples (read only): `SELECT current_database(), current_user;`, `\dt`.

## Validate changes before applying

```bash
./scripts/mk.sh kubectl -- -n appointment-booking explain deployment.spec.template.spec.containers
./scripts/mk.sh kubectl -- -n appointment-booking explain ingress.spec.rules.http.paths
# Run only after namespace exists and cluster is reachable.
./scripts/mk.sh kubectl -- -n appointment-booking apply --dry-run=server -f k8s/11-frontend-deployment.yaml
./scripts/mk.sh kubectl -- -n appointment-booking diff -f k8s/11-frontend-deployment.yaml
# diff exit code 1 means differences, not failure.
./scripts/mk.sh kubectl -- -n appointment-booking apply -f k8s/11-frontend-deployment.yaml
./scripts/mk.sh kubectl -- -n appointment-booking rollout status deployment/frontend --timeout=180s
```

Repeat for each non-secret file individually; never include the Secret in a shared diff or log. Server-side dry run is stronger than checking YAML syntax; it still doesn't prove workload health. Avoid `kubectl apply -f k8s/` for first deployment because explicit ordering and local credentials matter.

## Common failures

| Symptom | Investigation and remedy |
|---|---|
| Minikube not running | Open Docker Desktop, `./scripts/mk.sh status`, `./scripts/mk.sh start`. Confirm wrapper paths/profile. |
| Traefik addon not found | `./scripts/mk.sh version`, `./scripts/mk.sh addons list`; addon requires 1.39.0+. Upgrade existing wrapper safely or use a compatible lab cluster. |
| Port already in use | `lsof -nP -iTCP:3100 -sTCP:LISTEN`; repeat 8100/8055; stop the relevant Compose service or old port-forward. Do not kill unrelated processes. |
| ImagePullBackOff | `./scripts/mk.sh kubectl -- -n appointment-booking describe pod POD_NAME`; verify image name/tag, architecture, permissions; `docker login`, pull and `./scripts/mk.sh image load`. Inspect node runtime image cache. |
| Pending PVC | `./scripts/mk.sh kubectl -- -n appointment-booking describe pvc postgres-data`, `./scripts/mk.sh kubectl -- get storageclass`, `./scripts/mk.sh kubectl -- -n appointment-booking get events`; check default provisioner and available disk. |
| Pending Pod | `./scripts/mk.sh kubectl -- -n appointment-booking describe pod POD_NAME` for resource constraints, PVC binding or scheduling failures. |
| CreateContainerConfigError | Check that ConfigMap and local Secret exist and have correct key names (do not print secret values). |
| Backend stuck in Init | `./scripts/mk.sh kubectl -- -n appointment-booking logs POD_NAME -c wait-for-postgres`; confirm postgres-0 Ready, db Service and EndpointSlices. |
| CrashLoopBackOff | `./scripts/mk.sh kubectl -- -n appointment-booking logs POD_NAME -c backend --previous`; inspect migrations, credentials, volume permissions, OOMKilled and startup probes. |
| Backend health 400 | Check actual Host and DJANGO_ALLOWED_HOSTS. Probes use localhost. |
| Backend database auth error | Ensure original Secret and DB initialization password agree; changing a Secret alone does not change existing DB credentials. |
| Ingress 404 | Check `./scripts/mk.sh kubectl -- get ingressclass`, `./scripts/mk.sh kubectl -- -n appointment-booking describe ingress appointment`; use Host localhost and forward Traefik web port. |
| Ingress 502/503 | Check Service selector, EndpointSlices, readiness and target ports. Try direct Service forwarding to isolate controller issues. |
| Frontend loads but API fails | Verify Traefik API routing on 3100, DevTools network, exact localhost origin, allowed origin record, CSRF/cookie settings and backend logs. |
| Activation emails missing | Check Mailpit UI on 8055, backend SMTP config, activation setting and logs. SMTP uses internal `mailpit:1025`. |
| Mailpit DB permission error | Inspect image user and PVC permissions before adjusting securityContext; do not make storage world-writable indiscriminately. |
| Port-forward suddenly stops | Pod replaced during rollout or cluster stopped; recreate the forward. |

## Internal DNS/connectivity diagnosis

```bash
./scripts/mk.sh kubectl -- -n appointment-booking exec deployment/backend -- python -c "import socket; print(socket.getaddrinfo('db',5432))"
./scripts/mk.sh kubectl -- -n appointment-booking exec deployment/backend -- python -c "import socket; socket.create_connection(('mailpit',1025),3).close(); print('SMTP TCP OK')"
./scripts/mk.sh kubectl -- -n appointment-booking exec deployment/backend -- python -c "import urllib.request; print(urllib.request.urlopen('http://localhost:8000/api/health/',timeout=3).status)"
```

These use Python already present in the backend instead of assuming curl/dig are installed. The health check does not guarantee a working booking or mail workflow.

## Backup before reset

From the project directory, with PostgreSQL running and using disposable lab data:

```bash
mkdir -p backups
(umask 077; ./scripts/mk.sh kubectl -- -n appointment-booking exec postgres-0 -- pg_dump -U appointment -d appointment_booking -Fc > "backups/appointment_$(date +%Y%m%d_%H%M%S).dump")
ls -lh backups/
```

Do not pass `-t` when redirecting binary output. Confirm command succeeded and file is nonempty; validate using `pg_restore --list` with a compatible PostgreSQL client (18 or newer compatible version) before trusting it. Never publish backup files, customer details or secret material. Store protected copies of local credentials and any required Mailpit data separately. A restore into a separate disposable database should be tested before relying on a backup; this guide does not automatically restore or overwrite any database.
