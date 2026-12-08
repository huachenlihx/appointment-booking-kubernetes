# 01 — Detailed setup and running guide

> **Before running commands in any terminal:** enter the repository root, ensure `./scripts/mk.sh` exists and is executable, and export the same `MINIKUBE_PROFILE` used for deployment (and `MINIKUBE_BIN` if required by a custom installation). See Section 2 below (create the wrapper there if needed). Commands use the full wrapper syntax; no `k`, `a` or `mk` shell function is required.

## 1. Prerequisites and project location

Install Docker Desktop (or compatible Docker engine), Git, OpenSSL and Minikube 1.39.0 or newer. Start Docker. Clone or extract this repository into a new directory; do not overwrite a working deployment or its local Secret.

## 2. Select a Minikube profile

From the repository root, create a local wrapper once:

```bash
cp -n mk.example.sh scripts/mk.sh
chmod +x scripts/mk.sh
```

Use a dedicated profile for a fresh lab. Set the profile in each new terminal from the same repository root (Bash or Zsh):

```bash
export MINIKUBE_PROFILE=appointment-practice
# Optional custom installation: export MINIKUBE_BIN="$HOME/Development/minikube-docker/mk"
```

For an existing lab, deliberately select its actual profile instead. Do not delete existing workloads or storage.

```bash
docker info
./scripts/mk.sh version
./scripts/mk.sh status
./scripts/mk.sh start --driver=docker --cpus=4 --memory=4096
./scripts/mk.sh kubectl -- get nodes -o wide
./scripts/mk.sh kubectl -- get storageclass
./scripts/mk.sh addons list
./scripts/mk.sh kubectl -- get pods -A
```

If the existing profile is already running, the start command is unnecessary. Verify a Ready node and a default StorageClass (usually standard). If no default provisioner exists, inspect the Minikube `storage-provisioner` and `default-storageclass` addons; enable them only if needed. If resource capacity is insufficient, stop the profile and adjust memory allocation using your wrapper and Docker Desktop settings; do not reset the cluster. `./scripts/mk.sh kubectl --` invokes the Minikube-managed kubectl; `-n appointment-booking` selects this project's namespace.

Check host ports; stop only the specific conflicting application you own (for example the Compose distribution with `docker compose stop` from its directory).

```bash
for port in 3100 8100 8055 1055 15432; do lsof -nP -iTCP:$port -sTCP:LISTEN; done
```

No output for an unused port is normal. Use localhost consistently in browser URLs.

## 3. Enable the Ingress controller

An Ingress object is just routing configuration until a controller implements it. Traefik is used because the legacy ingress-nginx addon is unmaintained. Check whether the legacy addon is enabled and whether other apps depend on it. Do **not** disable it blindly. If it is enabled, either migrate those apps first or use a separate lab profile and select that profile in each terminal. The two addons cannot coexist on the same Minikube node ports.

```bash
./scripts/mk.sh addons enable traefik
./scripts/mk.sh addons enable metrics-server
./scripts/mk.sh kubectl -- get ingressclass
./scripts/mk.sh kubectl -- -n kube-system get pods -l app.kubernetes.io/name=traefik
./scripts/mk.sh kubectl -- -n kube-system get svc traefik
```

Wait until Traefik is Running/Ready and the `traefik` IngressClass exists. Verify the service exposes HTTP port 80. If not, inspect `./scripts/mk.sh kubectl -- -n kube-system get svc` and adjust the port-forward later to the actual service and port. On macOS Docker driver, do not assume `minikube ip` is reachable directly from the Mac. This guide uses a loopback port-forward to the controller, avoiding host DNS changes, root privileges and tunnel dependency. A pending LoadBalancer external IP is not an obstacle for port-forwarding.

## 4. Check images and local architecture

```bash
docker pull huachenlihx/appointment_booking-frontend:1.0.0-k8s-ingress
docker pull huachenlihx/appointment_booking-backend:1.0.0
docker image inspect huachenlihx/appointment_booking-frontend:1.0.0-k8s-ingress --format '{{.Os}}/{{.Architecture}}'
docker image inspect huachenlihx/appointment_booking-backend:1.0.0 --format '{{.Os}}/{{.Architecture}}'
./scripts/mk.sh kubectl -- get nodes -L kubernetes.io/arch
```

If the images are private, first `docker login` with an authorized account or access token. Never add registry credentials to a public repository. Transfer the two pulled images to Minikube's separate container runtime:

```bash
./scripts/mk.sh image load huachenlihx/appointment_booking-frontend:1.0.0-k8s-ingress
./scripts/mk.sh image load huachenlihx/appointment_booking-backend:1.0.0
./scripts/mk.sh image ls | grep appointment_booking
```

The manifests use `IfNotPresent` so these local images can be reused. Loading images is optional for public images if the cluster can pull them. Local images must match the node architecture. PostgreSQL and Mailpit are pulled by Kubernetes automatically; if image pull fails, inspect events, pull the exact tags on the host and load them using the same approach. For multi-user clusters use properly managed imagePullSecrets instead of relying on local cache.

## 5. Namespace, ConfigMap and Secret

```bash
./scripts/mk.sh kubectl -- apply -f k8s/00-namespace.yaml
./scripts/mk.sh kubectl -- -n appointment-booking apply -f k8s/01-configmap.yaml
```

Create the Secret locally **once**, using the example as a reference. Generate three distinct random values without printing them or including them in shell history. The following block refuses to overwrite an existing file. Run from the project root.

```bash
if [ -e k8s/02-secret.local.yaml ]; then
  echo 'Local Secret already exists; keep it.'
else
  (umask 077; cat > k8s/02-secret.local.yaml <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: appointment-secret
  namespace: appointment-booking
type: Opaque
stringData:
  PGPASSWORD: "$(openssl rand -hex 24)"
  DJANGO_SECRET_KEY: "$(openssl rand -hex 32)"
  JWT_SIGNING_KEY: "$(openssl rand -hex 32)"
YAML
  )
fi
chmod 600 k8s/02-secret.local.yaml
./scripts/mk.sh kubectl -- -n appointment-booking apply -f k8s/02-secret.local.yaml
./scripts/mk.sh kubectl -- -n appointment-booking get configmap appointment-config
./scripts/mk.sh kubectl -- -n appointment-booking get secret appointment-secret
```

Do not run `./scripts/mk.sh kubectl -- -n appointment-booking get secret -o yaml` in screenshots or shared logs. Keep the local Secret stable, and store a protected backup separately. Replacing the PostgreSQL password here will not change an existing database user's password. Kubernetes Secret values are not encrypted merely because the API encodes them. `stringData` accepts plaintext input; Kubernetes encodes it on submission. This is a local learning setup only.

## 6. PostgreSQL and Mailpit

Apply the claims and Services before their workloads. `db` is a headless Service; it resolves to the ready PostgreSQL Pod rather than a virtual IP. The single StatefulSet Pod uses a separately managed claim; do not scale PostgreSQL in this lab.

```bash
./scripts/mk.sh kubectl -- -n appointment-booking apply -f k8s/03-postgres-pvc.yaml
./scripts/mk.sh kubectl -- -n appointment-booking apply -f k8s/05-postgres-service.yaml
./scripts/mk.sh kubectl -- -n appointment-booking apply -f k8s/04-postgres-statefulset.yaml
./scripts/mk.sh kubectl -- -n appointment-booking apply -f k8s/06-mailpit-pvc.yaml
./scripts/mk.sh kubectl -- -n appointment-booking apply -f k8s/08-mailpit-service.yaml
./scripts/mk.sh kubectl -- -n appointment-booking apply -f k8s/07-mailpit-deployment.yaml
./scripts/mk.sh kubectl -- -n appointment-booking rollout status statefulset/postgres --timeout=300s
./scripts/mk.sh kubectl -- -n appointment-booking rollout status deployment/mailpit --timeout=300s
./scripts/mk.sh kubectl -- -n appointment-booking get pvc,pods,svc
./scripts/mk.sh kubectl -- -n appointment-booking exec postgres-0 -- pg_isready -h 127.0.0.1 -U appointment -d appointment_booking
```

Expected: both PVCs Bound, postgres-0 and Mailpit Ready. Some storage classes wait for a consuming Pod before binding. PostgreSQL 18 uses `/var/lib/postgresql` as the volume mount (not the pre-18 `/var/lib/postgresql/data` convention). Fresh claims are independent from Docker Compose volumes. The existing application's original PostgreSQL version and mount are intentionally preserved.

## 7. Deploy the Django backend

```bash
./scripts/mk.sh kubectl -- -n appointment-booking apply -f k8s/10-backend-service.yaml
./scripts/mk.sh kubectl -- -n appointment-booking apply -f k8s/09-backend-deployment.yaml
./scripts/mk.sh kubectl -- -n appointment-booking rollout status deployment/backend --timeout=300s
./scripts/mk.sh kubectl -- -n appointment-booking get pods
./scripts/mk.sh kubectl -- -n appointment-booking logs deployment/backend --tail=100
./scripts/mk.sh kubectl -- -n appointment-booking exec deployment/backend -- python manage.py check
```

The init container waits for the database; the published backend image is documented to migrate and collect static files automatically on startup. Verify those messages; do not blindly run duplicate migrations if startup is failing. The startup and readiness probes call the same local health endpoint as Compose. `Recreate` avoids concurrent startup migrations; it is intentionally single-replica. If initial rollout times out, investigate before continuing.

For the documented manual setup, create a superuser on a fresh database. Configure roles, service, staff and allowed customer origin `http://localhost:3100` in Django Admin. Optional demo seeding is only for disposable databases; check the resulting origin and accounts before use:

```bash
./scripts/mk.sh kubectl -- -n appointment-booking exec -it deployment/backend -- python manage.py createsuperuser
```

Use a unique admin password and synthetic customer data only. Register a customer through the frontend and activate the account via Mailpit. Optional `seed_demo` may create known-password accounts; never use those accounts outside an isolated lab.

## 8. Deploy frontend and Ingress

```bash
./scripts/mk.sh kubectl -- -n appointment-booking apply -f k8s/12-frontend-service.yaml
./scripts/mk.sh kubectl -- -n appointment-booking apply -f k8s/11-frontend-deployment.yaml
./scripts/mk.sh kubectl -- -n appointment-booking rollout status deployment/frontend --timeout=180s
./scripts/mk.sh kubectl -- -n appointment-booking apply -f k8s/13-ingress.yaml
./scripts/mk.sh kubectl -- -n appointment-booking get deployment,statefulset,svc,pods,pvc,ingress
./scripts/mk.sh kubectl -- -n appointment-booking describe ingress appointment
./scripts/mk.sh kubectl -- -n appointment-booking get endpointslices
```

The Ingress has two Prefix rules for host `localhost`: `/api` routes to backend; `/` routes to frontend. Kubernetes/Traefik choose the more specific API path. No rewrite is needed. Services select Pod labels, not container names. A blank Ingress ADDRESS is not necessarily a failure when using a local forward.

## 9. Access the application (three additional terminals)

In **each** terminal, enter the repository root and export the same profile (and optional binary override) as in step 2. Keep these foreground processes running. `--address 127.0.0.1` prevents LAN exposure. `localhost` is retained in browser URLs to match the frontend and backend settings; the browser normally falls back to IPv4 if needed.

Terminal A — frontend via actual Ingress controller:

```bash
./scripts/mk.sh kubectl -- -n kube-system port-forward --address 127.0.0.1 svc/traefik 3100:80
```

Terminal B — optional Django Admin through backend Service:

```bash
./scripts/mk.sh kubectl -- -n appointment-booking port-forward --address 127.0.0.1 svc/backend 8100:8000
```

Terminal C — Mailpit web inbox and optional SMTP:

```bash
./scripts/mk.sh kubectl -- -n appointment-booking port-forward --address 127.0.0.1 svc/mailpit 8055:8025 1055:1025
```

| Application | URL |
|---|---|
| Customer via Ingress | http://localhost:3100/ |
| Health via Ingress | http://localhost:3100/api/health/ |
| Health via direct API forward | http://localhost:8100/api/health/ |
| Django admin | http://localhost:8100/admin/ |
| Mailpit | http://localhost:8055/ |

From your main terminal:

```bash
curl -fsS http://localhost:3100/ >/dev/null && echo 'Frontend HTTP OK'
curl -fsS http://localhost:3100/api/health/
curl -fsS http://localhost:8100/api/health/
```

The first two requests traverse Traefik; the third uses direct forwarding. For a negative routing test, `curl -i -H 'Host: wrong.invalid' http://127.0.0.1:3100/` should not select this project's host rule (other cluster rules may respond). If Ingress fails, temporarily stop terminal A and forward `./scripts/mk.sh kubectl -- -n appointment-booking port-forward --address 127.0.0.1 svc/frontend 3100:80` to isolate the issue; that fallback is not an Ingress success. Restore the Traefik forward and retest.

The final frontend image uses a relative API base URL, so browser requests go to `http://localhost:3100/api/...` through Traefik. Port 8100 is optional for direct Django Admin access and historical rollback testing; it is not needed for ordinary customer requests. Run direct health checks only when that forward is active. Runtime environment variables cannot change a compiled static frontend API URL. See the tutorial for the historical image transition.

Optional PostgreSQL client access, in another terminal:

```bash
./scripts/mk.sh kubectl -- -n appointment-booking port-forward --address 127.0.0.1 svc/db 15432:5432
```

## 10. End-to-end test

1. Log into admin and verify the active customer origin and available service/staff schedules.
2. Open the customer frontend in a browser. Register a synthetic customer account (or use an existing disposable demo account). If email activation is required, inspect Mailpit and follow the local activation link.
3. Create a booking for an available future time. Confirm it appears in admin; verify confirmation mail in Mailpit when configured by the app.
4. Check browser DevTools Network: API calls should go to localhost:3100, not a Kubernetes service DNS name or production server.
5. Delete a frontend Pod, wait for replacement, then verify the frontend. Back up the database before restarting PostgreSQL; restart the backend and PostgreSQL one at a time; verify the same test booking remains after recovery. See learning exercises.
6. Record actual results in `05-validation.md`. Do not mark untested steps passed.

## 11. Daily start, stop and cleanup

Stop each port-forward with Ctrl+C. Stop the cluster when finished, preserving cluster state and claims:

```bash
./scripts/mk.sh stop
# Next day:
./scripts/mk.sh start  # wrapper uses the selected profile
```

Verify `./scripts/mk.sh kubectl -- -n appointment-booking get pods`, wait for readiness, and restart the required port-forwards. Do not re-seed or regenerate keys.

To stop only this app while keeping data and cluster available:

```bash
./scripts/mk.sh kubectl -- -n appointment-booking scale deployment frontend backend mailpit --replicas=0
./scripts/mk.sh kubectl -- -n appointment-booking scale statefulset postgres --replicas=0
```

To resume, scale PostgreSQL and Mailpit to one and wait for readiness, then backend to one and wait, then frontend to one. Alternatively reapply the individual workload manifests in that order. Stop all forwards before scaling to zero; re-open them after recovery.

To remove app resources **but retain data**, delete Ingress, deployments, StatefulSet and Services by name, leaving claims, namespace and config/Secret intact:

```bash
./scripts/mk.sh kubectl -- -n appointment-booking delete ingress appointment
./scripts/mk.sh kubectl -- -n appointment-booking delete deployment frontend backend mailpit
./scripts/mk.sh kubectl -- -n appointment-booking delete statefulset postgres
./scripts/mk.sh kubectl -- -n appointment-booking delete svc frontend backend mailpit db
./scripts/mk.sh kubectl -- -n appointment-booking get pvc
```

To fully reset this lab only, first back up and confirm data may be destroyed. `./scripts/mk.sh kubectl -- delete namespace appointment-booking` deletes everything in this namespace, including claims, secrets and possibly backing storage. Do not run `./scripts/mk.sh delete` or delete other namespaces. Traefik is a cluster addon; leave it installed if other projects use it. After a full reset, apply the guide from step 5, retaining the local Secret if desired.
