# Kubernetes from the beginning — Appointment Booking hands-on course

**Reference environment:** macOS ARM64, Docker Desktop and Minikube. Historical validation: December 7, 2026.

This is a course, not merely a command reference. Work through one chapter at a time. Type commands yourself, predict what will happen, inspect the result, and explain it in your own words before moving on. You do not need to memorize everything or finish in one day.

## 0. Read this before practising

If an existing cluster is already working, reapplying a manifest is not a clean first installation. **Do not delete your existing profile, namespace, PVCs or Secrets to practise.** Use a separate disposable profile and a separate copy of the project for a genuine fresh installation. Alternatively, read the early chapters and use read-only commands on `local-k8s`, then repeat the lifecycle exercises there when convenient. The isolated profile is a proposed practice environment, not yet independently tested.

**Security:** Generate independent local credentials from the example template. Never commit or share the generated Secret, backups or tokens. Changing a PostgreSQL initialization password in Kubernetes does not rotate an existing database role.

**Configuration:** The final manifests use the same-origin image `1.0.0-k8s-ingress` and local port 3100. Port 8100 is optional for admin access and the historical rollback experiment.

### Suggested study schedule

| Session | Chapters | Learning goal |
|---|---|---|
| 1 | 1–3 | Docker vs Kubernetes, cluster, kubectl, YAML |
| 2 | 4–6 | Namespace, configuration, secrets, PostgreSQL |
| 3 | 7–9 | Mailpit, Django, Next.js, networking |
| 4 | 10–11 | Ingress and actual appointment workflow |
| 5 | 12–14 | Scaling, self-healing, rollback |
| 6 | 15–18 | Backups, persistence, cluster recovery, monitoring |
| 7 | 19–21 | Daily operation, troubleshooting, publication, review |

## 1. The mental model: why Kubernetes?

You already know Docker images and Docker Compose. An image packages an application; a container is a running instance. Compose describes several containers, networks and volumes on one Docker host. Kubernetes adds an API and controllers that continuously reconcile a declared desired state with the observed state. It can schedule Pods, replace missing Pods, update versions, expose stable service names and manage persistent storage. It is not simply another Docker command.

| Docker / Compose idea | Kubernetes counterpart | Important distinction |
|---|---|---|
| Image | Container image | Same OCI image can be reused |
| Container | Container inside Pod | Pod is scheduling unit; containers in it share network namespace |
| Compose service | Deployment or StatefulSet + Service | Workload management and networking are separate |
| Compose network name | Service DNS | Pod IPs are disposable |
| Environment variables | ConfigMap / Secret | Separate config from image |
| Named volume | PVC + PV | Claim requests storage; volume supplies it |
| Published port | Port-forward, Service, Ingress | Different purposes; none is identical to Compose ports |

A **cluster** contains nodes. A **node** runs Pods. The **control plane** includes the API server (accepts requests), etcd (stores cluster state), scheduler (assigns Pods), controller manager (reconciles objects). The node's kubelet works with its container runtime to run containers and check probes. Minikube runs a small local cluster; our Docker driver runs the node in a Docker container, with containerd inside it. Docker Desktop is not the same thing as Kubernetes, and its host image store is not necessarily the same as Minikube's image store.

### Final architecture

```mermaid
flowchart TD
  B[Mac browser localhost:3100] --> PF[Port-forward to Traefik]
  PF --> T[Traefik Ingress controller]
  T -->|/| F[Frontend Service 80]
  T -->|/api| A[Backend Service 8000]
  F --> FP[Next.js static files / Nginx Pod]
  A --> BP[Django DRF Pod]
  BP -->|db:5432| DB[PostgreSQL StatefulSet Pod]
  BP -->|mailpit:1025| MP[Mailpit Pod]
  DB --> P[postgres-data PVC / PV]
  MP --> V[mailpit-data PVC / PV]
  C[ConfigMap] --> BP
  S[Secret] --> BP
  S --> DB
```

The Service boxes represent logical routing/service discovery; Traefik may directly proxy to discovered Pod endpoints instead of sending packets through the Service virtual IP. Browser JavaScript uses a relative `/api/...` URL. Django uses internal DNS names `db` and `mailpit`, not Mac ports. Inside a Pod, `localhost` refers to that Pod's network namespace, not your Mac or another Pod.

| Local Mac port | Cluster destination | Why |
|---|---|---|
| 3100 | Traefik Service 80 → controller 8000 | Customer page and API, same origin |
| 8100 | backend Service 8000 | Optional Django admin, historical rollback test |
| 15432 | db Service 5432 | Optional local psql |
| 8055 | mailpit Service 8025 | Email inbox |
| 1055 | mailpit Service 1025 | Optional host SMTP test |

Your existing Compose ports 3000, 8000, 5432, 8035 and 1035 need not be stopped. Avoid binding the same host port twice.

## 2. Prepare a safe fresh practice environment

### 2.1 Prerequisites

Install Docker Desktop (or a compatible Docker engine), Minikube 1.39.0 or newer, Git and OpenSSL. Start Docker and verify `docker info` and `minikube version`. The reference run used Minikube 1.39.0, Kubernetes 1.37.0, ARM64 and containerd. Actual versions and capacity may differ.

### 2.2 Create an isolated practice copy

Clone the repository or extract its public ZIP into a new directory. In that directory:

```bash
cp -n mk.example.sh scripts/mk.sh
chmod +x scripts/mk.sh
export MINIKUBE_PROFILE=appointment-practice
alias mk='./scripts/mk.sh'
```

A custom existing Minikube installation can be selected with `export MINIKUBE_BIN="$HOME/Development/minikube-docker/mk"` if that executable exists. Standard installations need no override. Never copy a local Secret from another lab. Use the same profile in every terminal. Stop conflicting forwards from any other cluster; never delete an existing cluster merely to practise.

### 2.3 Understand the wrapper

```bash
#!/usr/bin/env bash
set -euo pipefail
MINIKUBE_PROFILE="${MINIKUBE_PROFILE:-local-k8s}"
# Optional: set MINIKUBE_BIN to an executable or custom wrapper.
MK_EXECUTABLE="${MINIKUBE_BIN:-minikube}"
if ! command -v "$MK_EXECUTABLE" >/dev/null 2>&1; then
    echo "Minikube not found. Install it or set MINIKUBE_BIN." >&2
    exit 1
fi
exec "$MK_EXECUTABLE" -p "$MINIKUBE_PROFILE" "$@"
```

`set -euo pipefail` reports failures; `exec` replaces the wrapper process; `"$@"` preserves arguments; `-p` selects a named cluster. `--driver=docker` selects the node environment. In every new terminal, enter the same repository directory, export the same profile (and optional binary override), and define `alias mk='./scripts/mk.sh'`. Scripts call the wrapper directly instead of relying on aliases.

### 2.4 Start and inspect the practice cluster

```bash
mk start --driver=docker --cpus=4 --memory=4096
mk status
mk kubectl -- config current-context
mk kubectl -- get nodes -o wide
mk kubectl -- get pods -A
mk kubectl -- get storageclass
```

`mk start` creates or starts the selected profile. CPU/memory flags request resources; actual reported node capacity and enforced Docker limits can differ. `mk kubectl --` runs the profile's kubectl; the separator passes remaining arguments to kubectl. `get` lists objects; `-o wide` adds fields; `-A` lists all namespaces. A Ready node and default StorageClass (normally `standard`) are expected. Confirm the context is your practice profile before any writes. If default storage is missing, inspect `mk addons list`, then enable `storage-provisioner` and `default-storageclass` only as needed.

```bash
mk addons list
mk addons enable metrics-server
mk addons enable dashboard
mk kubectl -- get pods -n kube-system
```

Metrics-server supplies recent CPU/memory measurements; dashboard is optional. Neither is needed to run the application. The Traefik addon will be enabled later, after the application works internally.

## 3. Learn kubectl and YAML before deploying

Kubernetes YAML describes API objects, not shell commands. `apiVersion` selects API group/version, `kind` identifies object type, `metadata` supplies name/namespace/labels, and `spec` describes desired state (ConfigMaps/Secrets instead have data fields). Spaces matter; never indent with tabs. A list begins with `-`. Quoted numbers in environment configuration are strings.

```bash
mk kubectl -- explain deployment.spec
mk kubectl -- explain deployment.spec.template.spec.containers
mk kubectl -- get namespaces
```

`explain` reads API schema. Use it when you forget fields. Typical workflow for every manifest (replace FILE with the actual path):

```bash
mk kubectl -- apply --dry-run=client -f FILE
mk kubectl -- apply --dry-run=server -f FILE
mk kubectl -- apply -f FILE
```

Client dry-run prepares/validates locally without persisting; server dry-run submits to API validation/admission without storing; actual apply persists and controllers act asynchronously. Neither dry-run proves images pull, storage binds or app starts. Server dry-run needs a running API and prerequisites such as the namespace. `-f` means file; `apply` declares configuration (created/configured/unchanged). Do not blindly apply the whole directory while learning. `get` summarizes; `describe` gives details/events; `logs` gives container stdout/stderr; `exec` runs a process inside a container; `rollout status` waits for workload availability, not business success.

## 4. Namespace — first real resource

File `k8s/00-namespace.yaml`:

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: appointment-booking
```

A namespace groups namespaced API objects and helps avoid naming collisions. It is not a complete security or network boundary by itself. Nodes and PVs are cluster-scoped. Namespace deletion is destructive, including claims.

```bash
mk kubectl -- apply --dry-run=client -f k8s/00-namespace.yaml
mk kubectl -- apply --dry-run=server -f k8s/00-namespace.yaml
mk kubectl -- apply -f k8s/00-namespace.yaml
mk kubectl -- get namespace appointment-booking
mk kubectl -- get pods -n appointment-booking
```

Expect Active and no Pods yet. `-n` selects namespace; later manifests already contain namespace, but query commands need it. For convenience after learning the full syntax you may define `a() { mk kubectl -- -n appointment-booking "$@"; }` (in an interactive shell with alias defined first). This guide retains explicit commands to reinforce understanding.

## 5. Configuration and secrets

### 5.1 ConfigMap

A ConfigMap stores non-sensitive strings. The backend reads them as environment variables through `envFrom`. PostgreSQL reads specific values through `configMapKeyRef`. ConfigMap changes do not automatically replace environment variables in already running processes.


File `k8s/01-configmap.yaml` (from the repository):

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: appointment-config
  namespace: appointment-booking
data:
  APP_ENV: development
  DJANGO_DEBUG: "1"
  # Include backend for optional internal requests; probes use localhost.
  DJANGO_ALLOWED_HOSTS: localhost,127.0.0.1,backend
  DB_ENGINE: postgresql
  PGDATABASE: appointment_booking
  PGUSER: appointment
  PGHOST: db
  PGPORT: "5432"
  CUSTOM_TIME_ZONE: America/Toronto
  REQUIRE_EMAIL_ACTIVATION: "1"
  SUPPORT_EMAIL: ""
  MAX_APPOINTMENTS_PER_SLOT: "1"
  APPOINTMENT_RESCHEDULING_ENABLED: "1"
  APPOINTMENT_CHANGE_MIN_BUSINESS_DAYS: "2"
  CSRF_TRUSTED_ORIGINS: http://localhost:3100
  FRONTEND_URL: http://localhost:3100
  PUBLIC_API_URL: http://localhost:3100
  SITE_NAME: Appointment Booking
  APPOINTMENT_LOCATION: 123 Main St, London, ON
  EMAIL_TO_CONSOLE: "0"
  EMAIL_HOST: mailpit
  EMAIL_PORT: "1025"
  EMAIL_USE_SSL: "0"
  EMAIL_USE_TLS: "0"
  EMAIL_USERNAME: ""
  EMAIL_PASSWORD: ""
  DEFAULT_FROM_EMAIL: notifications@mailpit.local
  SEND_WELCOME_EMAIL: "0"
  SESSION_COOKIE_SECURE: "0"
  CSRF_COOKIE_SECURE: "0"
  SECURE_SSL_REDIRECT: "0"
  COOKIE_SAMESITE: Lax
  APPOINTMENT_MANAGE_LINK_MAX_AGE_DAYS: "365"
  SEED_DEMO: "0"
```

| Settings | Why they exist |
|---|---|
| PGDATABASE, PGUSER | Database and role names, shared by Django and PostgreSQL initialization |
| PGHOST=db, PGPORT=5432 | Kubernetes internal Service DNS and port |
| FRONTEND_URL, PUBLIC_API_URL | Browser-facing links in emails and calendar generation |
| DJANGO_ALLOWED_HOSTS | Allowed HTTP Host names; not the same as CORS |
| CSRF_TRUSTED_ORIGINS | Trusted origins for Django CSRF checks; includes scheme and port |
| CUSTOM_TIME_ZONE | Toronto display time; database timestamps can remain UTC |
| EMAIL_HOST, EMAIL_PORT | Internal SMTP Service, not localhost:1055 |
| REQUIRE_EMAIL_ACTIVATION | Require activation email in local lab |
| APPOINTMENT_CHANGE_MIN_BUSINESS_DAYS | Booking changes subject to two-business-day rule |
| SEED_DEMO=0 | Avoid automatic demo seeding |
| Debug, secure cookie and SSL flags | Local HTTP only, unsafe as production defaults |

```bash
mk kubectl -- apply --dry-run=client -f k8s/01-configmap.yaml
mk kubectl -- apply --dry-run=server -f k8s/01-configmap.yaml
mk kubectl -- apply -f k8s/01-configmap.yaml
mk kubectl -- get configmap appointment-config -n appointment-booking
mk kubectl -- describe configmap appointment-config -n appointment-booking
```

### 5.2 Secret

The example is a template, not usable credentials. Generate independently random values once per fresh lab. `stringData` accepts plain strings; Kubernetes converts them to base64 in `data`, which is encoding, not encryption. Do not print the Secret. Keep stable keys across normal restarts.

```bash
if [ -e k8s/02-secret.local.yaml ]; then
  echo 'Secret already exists; keeping it.'
else
  (umask 077; cat > k8s/02-secret.local.yaml <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: appointment-secret
  namespace: appointment-booking
type: Opaque
stringData:
  PGPASSWORD: "$(openssl rand -hex 32)"
  DJANGO_SECRET_KEY: "$(openssl rand -hex 48)"
  JWT_SIGNING_KEY: "$(openssl rand -hex 48)"
YAML
  )
fi
chmod 600 k8s/02-secret.local.yaml
mk kubectl -- apply --dry-run=client -f k8s/02-secret.local.yaml
mk kubectl -- apply --dry-run=server -f k8s/02-secret.local.yaml
mk kubectl -- apply -f k8s/02-secret.local.yaml
mk kubectl -- get secret appointment-secret -n appointment-booking
```

`openssl rand -hex 32` produces 32 random bytes represented as 64 hex characters. `umask 077` restricts new files; `chmod 600` permits only owner read/write. The Secret stores three keys: database password, Django signing key and JWT signing key. Do not show `get secret -o yaml`, `printenv` or shell tracing in shared logs. If Git is initialized, `git check-ignore k8s/02-secret.local.yaml` should report the path; ignored files already tracked require separate remediation.

## 6. PostgreSQL: storage, StatefulSet and headless Service

A database cannot rely on disposable container files. A PVC requests storage, a PV represents provisioned storage, and a StorageClass describes provisioning policy. Minikube's standard hostpath provisioner creates storage inside its node. This is local storage, not redundant cloud storage. RWO means read-write mounting by one node, not necessarily one Pod. Our single replica is intentional; scaling this StatefulSet is not database replication and would share one claim unsafely.

File `k8s/03-postgres-pvc.yaml`:

```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: postgres-data
  namespace: appointment-booking
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 2Gi
```

File `k8s/05-postgres-service.yaml`:

```yaml
apiVersion: v1
kind: Service
metadata:
  name: db
  namespace: appointment-booking
spec:
  # Headless governing Service for a single PostgreSQL StatefulSet replica.
  clusterIP: None
  selector:
    app: postgres
  ports:
    - name: postgres
      port: 5432
      targetPort: postgres
```

File `k8s/04-postgres-statefulset.yaml`:

```yaml
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: postgres
  namespace: appointment-booking
spec:
  serviceName: db
  replicas: 1
  selector:
    matchLabels:
      app: postgres
  template:
    metadata:
      labels:
        app: postgres
    spec:
      containers:
        - name: postgres
          image: postgres:18.6
          imagePullPolicy: IfNotPresent
          ports:
            - name: postgres
              containerPort: 5432
          env:
            - name: POSTGRES_DB
              valueFrom:
                configMapKeyRef:
                  name: appointment-config
                  key: PGDATABASE
            - name: POSTGRES_USER
              valueFrom:
                configMapKeyRef:
                  name: appointment-config
                  key: PGUSER
            - name: POSTGRES_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: appointment-secret
                  key: PGPASSWORD
          volumeMounts:
            - name: postgres-data
              mountPath: /var/lib/postgresql
          startupProbe:
            exec:
              command: ["sh", "-c", "pg_isready -h 127.0.0.1 -U \"$POSTGRES_USER\" -d \"$POSTGRES_DB\""]
            periodSeconds: 5
            failureThreshold: 60
          readinessProbe:
            exec:
              command: ["sh", "-c", "pg_isready -h 127.0.0.1 -U \"$POSTGRES_USER\" -d \"$POSTGRES_DB\""]
            periodSeconds: 5
          resources:
            requests:
              cpu: 100m
              memory: 128Mi
            limits:
              memory: 512Mi
      volumes:
        - name: postgres-data
          persistentVolumeClaim:
            claimName: postgres-data
```

### Why these fields?

- `resources.requests.storage: 2Gi` requests 2 GiB storage; not memory. The default StorageClass dynamically provisions a PV. A claim can remain Pending until a consumer exists on some classes.
- `clusterIP: None` makes `db` headless: DNS returns Pod addresses instead of a virtual Service IP. `serviceName: db` governs StatefulSet network identity. A regular ClusterIP Service would provide a virtual IP instead.
- `selector.matchLabels` must match `template.metadata.labels`; the controller uses labels to identify its Pods. The Service selector also matches those labels. `targetPort: postgres` refers to the named container port. `containerPort` documents the intended listening port; it does not publish it on the Mac.
- StatefulSet gives stable ordinal name `postgres-0`; the Pod UID and IP can change. `env.valueFrom` maps selected keys into the official PostgreSQL image's initialization variables. They apply at first initialization of a fresh database directory.
- `volumeMounts` attaches the named volume at `/var/lib/postgresql` (PostgreSQL 18 layout); `volumes` connects it to the PVC. This project uses an explicitly created claim, not `volumeClaimTemplates`.
- `pg_isready` checks if the server accepts connections; it does not prove correct credentials or successful SQL. Startup probe delays readiness/liveness until startup succeeds; 60 failures at five-second intervals gives roughly five minutes. Readiness controls traffic eligibility.
- `IfNotPresent` uses a cached image if available. CPU request 100m = 0.1 CPU; memory request 128Mi, limit 512Mi. Requests inform scheduling, limits constrain consumption.

### Apply in dependency order

```bash
for f in k8s/03-postgres-pvc.yaml k8s/05-postgres-service.yaml k8s/04-postgres-statefulset.yaml; do
  mk kubectl -- apply --dry-run=client -f "$f" &&
  mk kubectl -- apply --dry-run=server -f "$f" &&
  mk kubectl -- apply -f "$f" || break
done
mk kubectl -- rollout status statefulset/postgres -n appointment-booking --timeout=360s
mk kubectl -- get pvc -n appointment-booking
mk kubectl -- get pv
mk kubectl -- get pods -n appointment-booking -o wide
mk kubectl -- describe pvc postgres-data -n appointment-booking
mk kubectl -- logs postgres-0 -n appointment-booking --tail=50
mk kubectl -- get endpointslices -n appointment-booking -l kubernetes.io/service-name=db
```

The loop stops on failure; investigate before proceeding. Expect Bound claim, one Ready Pod, an endpoint on 5432. `-l` filters by label; EndpointSlice lists discovered backends. `describe` includes events and `Used By`. Logs for first initialization differ from subsequent startups. On the original cluster, reclaim policy was Delete: deleting PVC can remove underlying storage. Never use that as a test.

### Verify database with real SQL

```bash
mk kubectl -- exec -it postgres-0 -n appointment-booking -- psql -U appointment -d appointment_booking -W
```

`exec` runs psql inside the Pod; `-i` passes stdin, `-t` allocates terminal, `--` separates remote command. `-U` role, `-d` database, `-W` prompts for password. Local Unix socket authentication can permit a connection without actually validating the password; test TCP separately. At the psql prompt:

```sql
SELECT version();
SELECT current_database();
SELECT current_user;
\dt
\q
```

`current_user` is SQL syntax without parentheses. `\dt` lists tables, `\q` exits. Django tables do not exist until backend migrations. Verify network password authentication with a temporary Pod:

```bash
mk kubectl -- run pg-client --rm -it --restart=Never -n appointment-booking --image=postgres:18.6 --command -- psql -h db -p 5432 -U appointment -d appointment_booking -W -c 'SELECT current_database(), current_user;'
```

Enter the correct password privately; repeat with an intentionally wrong password and expect authentication failure. `run` creates a temporary standalone Pod, `--restart=Never` prevents restarting it, `--rm` removes it on exit. If interrupted check and delete only this test Pod. This tests Service DNS, TCP and database authentication.

Optional Mac connection (in its own terminal):

```bash
mk kubectl -- port-forward service/db 15432:5432 -n appointment-booking
```

In another terminal with psql installed:

```bash
psql -h 127.0.0.1 -p 15432 -U appointment -d appointment_booking -W
```

Port-forward maps local 15432 to the selected Pod's target port. It is a foreground process; keep it alive. It is not normal Service virtual-IP load balancing.

## 7. Mailpit: local email and a second persistent workload

Mailpit is an SMTP capture server, not real email delivery. Django sends messages to mailpit:1025; the web UI runs on 8025. A Deployment is appropriate for a replaceable service instance; its stored inbox still needs persistence. `Recreate` avoids overlapping instances writing to the same database during updates.

File `k8s/06-mailpit-pvc.yaml`:

```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: mailpit-data
  namespace: appointment-booking
spec:
  accessModes: [ReadWriteOnce]
  resources:
    requests:
      storage: 1Gi
```

File `k8s/08-mailpit-service.yaml`:

```yaml
apiVersion: v1
kind: Service
metadata:
  name: mailpit
  namespace: appointment-booking
spec:
  type: ClusterIP
  selector:
    app: mailpit
  ports:
    - name: smtp
      port: 1025
      targetPort: smtp
    - name: web
      port: 8025
      targetPort: web
```

File `k8s/07-mailpit-deployment.yaml`:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: mailpit
  namespace: appointment-booking
spec:
  replicas: 1
  strategy:
    type: Recreate
  selector:
    matchLabels:
      app: mailpit
  template:
    metadata:
      labels:
        app: mailpit
    spec:
      containers:
        - name: mailpit
          image: axllent/mailpit:latest
          imagePullPolicy: IfNotPresent
          env:
            - name: MP_DATABASE
              value: /data/mailpit.db
          ports:
            - name: smtp
              containerPort: 1025
            - name: web
              containerPort: 8025
          readinessProbe:
            tcpSocket:
              port: smtp
            periodSeconds: 5
          livenessProbe:
            tcpSocket:
              port: web
            initialDelaySeconds: 10
            periodSeconds: 15
          volumeMounts:
            - name: data
              mountPath: /data
          resources:
            requests:
              cpu: 25m
              memory: 32Mi
            limits:
              memory: 256Mi
      volumes:
        - name: data
          persistentVolumeClaim:
            claimName: mailpit-data
```

The 1Gi PVC stores `/data/mailpit.db` through `MP_DATABASE`. The Service has two named ports. TCP readiness checks SMTP, TCP liveness checks web; neither verifies actual message delivery. `latest` is mutable, so pin a verified version/digest in future reproducible releases.

```bash
for f in k8s/06-mailpit-pvc.yaml k8s/08-mailpit-service.yaml k8s/07-mailpit-deployment.yaml; do
  mk kubectl -- apply --dry-run=client -f "$f" &&
  mk kubectl -- apply --dry-run=server -f "$f" &&
  mk kubectl -- apply -f "$f" || break
done
mk kubectl -- rollout status deployment/mailpit -n appointment-booking --timeout=180s
mk kubectl -- get pods,svc,pvc -n appointment-booking
mk kubectl -- describe service mailpit -n appointment-booking
```

Dedicated terminal:

```bash
mk kubectl -- port-forward service/mailpit 8055:8025 1055:1025 -n appointment-booking
```

Open http://localhost:8055. To test from Mac (Python 3 required):

```bash
python3 - <<'PY'
import smtplib
from email.message import EmailMessage
msg = EmailMessage()
msg['From'] = 'sender@example.com'
msg['To'] = 'recipient@example.com'
msg['Subject'] = 'Kubernetes Mailpit Test'
msg.set_content('Sent from the Mac through port forwarding.')
with smtplib.SMTP('127.0.0.1', 1055, timeout=10) as smtp:
    smtp.send_message(msg)
PY
```

Test internal DNS and SMTP independently:

```bash
mk kubectl -- run smtp-test --rm -i --restart=Never -n appointment-booking --image=python:3.13-slim --command -- python - <<'PY'
import smtplib
from email.message import EmailMessage
msg = EmailMessage()
msg['From'] = 'internal@example.com'
msg['To'] = 'recipient@example.com'
msg['Subject'] = 'Kubernetes Internal SMTP Test'
msg.set_content('Sent from a temporary Pod through Service DNS.')
with smtplib.SMTP('mailpit', 1025, timeout=10) as smtp:
    smtp.send_message(msg)
PY
```

Open both messages. Record the PV name; restart Mailpit:

```bash
mk kubectl -- rollout restart deployment/mailpit -n appointment-booking
mk kubectl -- rollout status deployment/mailpit -n appointment-booking --timeout=180s
mk kubectl -- get pods,pvc -n appointment-booking
```

`rollout restart` changes Pod-template annotation and triggers replacement, unlike restarting a host process. The old port-forward may terminate; restart it. Verify the two original messages remain. This proves inbox persistence rather than merely observing a Bound claim.

## 8. Django backend

The published backend image contains Django/DRF and startup logic. In the logs recorded on December 7, 2026 it applied migrations, collected static files and started Django's development server on port 8000. This server is for the lab, not production. The image does not need a source checkout for deployment.

### Pull images: optional but useful to understand

```bash
docker pull huachenlihx/appointment_booking-backend:1.0.0
docker pull huachenlihx/appointment_booking-frontend:1.0.0-k8s-ingress
docker image inspect huachenlihx/appointment_booking-backend:1.0.0 --format '{{.Os}}/{{.Architecture}}'
mk image load huachenlihx/appointment_booking-backend:1.0.0
mk image load huachenlihx/appointment_booking-frontend:1.0.0-k8s-ingress
mk image ls | grep appointment_booking
```

`docker pull` gets an image into Docker Desktop, `mk image load` makes it available to the selected cluster's runtime. If registry images are accessible, kubelet can pull directly and these steps are optional. Private images require authorized registry access; host `docker login` alone does not automatically authenticate kubelet. Load locally or configure protected imagePullSecrets. Never commit registry credentials. Verify the image architecture matches the node. These tags were used successfully in the December 7, 2026 cluster; their current availability is not independently verified here.

File `k8s/10-backend-service.yaml`:

```yaml
apiVersion: v1
kind: Service
metadata:
  name: backend
  namespace: appointment-booking
spec:
  type: ClusterIP
  selector:
    app: backend
  ports:
    - name: http
      port: 8000
      targetPort: http
```

File `k8s/09-backend-deployment.yaml`:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: backend
  namespace: appointment-booking
spec:
  replicas: 1
  # Existing image runs migrations at startup; avoid overlapping instances.
  strategy:
    type: Recreate
  selector:
    matchLabels:
      app: backend
  template:
    metadata:
      labels:
        app: backend
    spec:
      initContainers:
        - name: wait-for-postgres
          image: postgres:18.6
          imagePullPolicy: IfNotPresent
          envFrom:
            - configMapRef:
                name: appointment-config
          command: ["sh", "-c"]
          args:
            - |
              until pg_isready -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$PGDATABASE"; do
                echo "Waiting for PostgreSQL"; sleep 3;
              done
          resources:
            requests:
              cpu: 10m
              memory: 32Mi
            limits:
              memory: 128Mi
      containers:
        - name: backend
          image: huachenlihx/appointment_booking-backend:1.0.0
          imagePullPolicy: IfNotPresent
          ports:
            - name: http
              containerPort: 8000
          envFrom:
            - configMapRef:
                name: appointment-config
            - secretRef:
                name: appointment-secret
          # Match the published Compose health check and Django allowed hosts.
          startupProbe:
            exec:
              command: ["python", "-c", "import urllib.request; urllib.request.urlopen('http://localhost:8000/api/health/', timeout=3)"]
            periodSeconds: 5
            timeoutSeconds: 5
            failureThreshold: 60
          readinessProbe:
            exec:
              command: ["python", "-c", "import urllib.request; urllib.request.urlopen('http://localhost:8000/api/health/', timeout=3)"]
            periodSeconds: 10
            timeoutSeconds: 5
            failureThreshold: 3
          # TCP liveness avoids restarts merely because the database is unavailable.
          livenessProbe:
            tcpSocket:
              port: http
            periodSeconds: 15
            failureThreshold: 3
          resources:
            requests:
              cpu: 100m
              memory: 256Mi
            limits:
              memory: 768Mi
```

### Read the Deployment carefully

- Deployment manages ReplicaSets, which manage interchangeable Pods. `replicas: 1` is desired count, not an instruction to create one more each time.
- `strategy: Recreate` stops old Pods before creating new ones on template updates. This avoids overlapping normal rollout migrations, but gives downtime and does not by itself prevent every concurrency scenario.
- The init container loops on `pg_isready` every three seconds; main container starts only after init succeeds. `sh -c` executes shell logic. This is readiness ordering, not a credential test or a permanent database dependency manager.
- `envFrom` injects all ConfigMap/Secret keys into the process environment. Secrets should not be logged. Main backend process gets credentials; init does not need them for pg_isready.
- Startup and readiness run Python urllib against local `/api/health/`. An HTTP response verifies the endpoint; do not assume it tests database queries. Liveness is TCP so a temporary database outage does not automatically cause restarts. A failing readiness probe does not restart a container; liveness failure can.
- CPU request 100m, memory request 256Mi, limit 768Mi. Init has separate requirements; scheduling accounts for effective init/main requests, not simply adding all sequential containers.

```bash
for f in k8s/10-backend-service.yaml k8s/09-backend-deployment.yaml; do
  mk kubectl -- apply --dry-run=client -f "$f" &&
  mk kubectl -- apply --dry-run=server -f "$f" &&
  mk kubectl -- apply -f "$f" || break
done
mk kubectl -- rollout status deployment/backend -n appointment-booking --timeout=360s
mk kubectl -- get pods -n appointment-booking -l app=backend -o wide
mk kubectl -- logs deployment/backend -n appointment-booking -c wait-for-postgres
mk kubectl -- logs deployment/backend -n appointment-booking -c backend --tail=100
mk kubectl -- exec deployment/backend -n appointment-booking -c backend -- python manage.py check
mk kubectl -- exec deployment/backend -n appointment-booking -c backend -- python -c "import urllib.request; print(urllib.request.urlopen('http://localhost:8000/api/health/').read().decode())"
```

`-c` chooses a container. `logs deployment/backend` resolves a Pod; `--tail` limits output. Expect init reports DB accepts connections, main migrations/static collection, Ready and health `{"status":"ok"}`. If stuck in Init, inspect database Service and logs rather than restarting blindly. If migrations fail, inspect the cause rather than running duplicate migrations.

### Verify Django's actual database and email connections

```bash
mk kubectl -- exec deployment/backend -n appointment-booking -c backend -- python manage.py shell -c "from django.contrib.auth import get_user_model; from appointments.models import Appointment, Service; print('Users:', get_user_model().objects.count()); print('Appointments:', Appointment.objects.count()); print('Services:', Service.objects.count())"
mk kubectl -- exec deployment/backend -n appointment-booking -c backend -- python manage.py shell -c "from django.core.mail import send_mail; print('Emails sent:', send_mail('Django Kubernetes Integration Test','Django to Mailpit','notifications@mailpit.local',['recipient@example.com']))"
```

The ORM query proves Django can execute SQL; the mail test should return 1 and appear in Mailpit. Fresh counts may be zero. Create a superuser once, using a unique password:

```bash
mk kubectl -- exec -it deployment/backend -n appointment-booking -c backend -- python manage.py createsuperuser
```

Do not seed the existing database repeatedly. The final ConfigMap intentionally disables demo seeding. Configure synthetic staff/services/origins manually in admin; exact UI details depend on the image. In a dedicated terminal:

```bash
mk kubectl -- port-forward service/backend 8100:8000 -n appointment-booking
```

Visit http://localhost:8100/admin/ and verify login. `curl -i http://localhost:8100/api/health/` should be 200. Admin is intentionally not routed through the current Ingress; its assets and paths need additional rules if that changes.

## 9. Next.js frontend

The frontend image serves a static Next.js export using Nginx on container port 80, not a Node server on 3000. A static browser bundle gets `NEXT_PUBLIC_*` values at build time. Injecting a new Pod environment variable cannot change already compiled JavaScript.

File `k8s/12-frontend-service.yaml`:

```yaml
apiVersion: v1
kind: Service
metadata:
  name: frontend
  namespace: appointment-booking
spec:
  type: ClusterIP
  selector:
    app: frontend
  ports:
    - name: http
      port: 80
      targetPort: http
```

File `k8s/11-frontend-deployment.yaml`:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: frontend
  namespace: appointment-booking
spec:
  replicas: 1
  selector:
    matchLabels:
      app: frontend
  template:
    metadata:
      labels:
        app: frontend
    spec:
      containers:
        - name: frontend
          image: huachenlihx/appointment_booking-frontend:1.0.0-k8s-ingress
          imagePullPolicy: IfNotPresent
          ports:
            - name: http
              containerPort: 80
          readinessProbe:
            httpGet:
              path: /
              port: http
            periodSeconds: 5
          livenessProbe:
            tcpSocket:
              port: http
            initialDelaySeconds: 10
            periodSeconds: 15
          resources:
            requests:
              cpu: 50m
              memory: 32Mi
            limits:
              memory: 256Mi
```

The frontend uses the default RollingUpdate strategy (not Recreate), a readiness HTTP GET on `/`, TCP liveness and small resource requests. A Service selector matches every ready frontend replica; Pod IPs change but Service identity remains stable.

```bash
for f in k8s/12-frontend-service.yaml k8s/11-frontend-deployment.yaml; do
  mk kubectl -- apply --dry-run=client -f "$f" &&
  mk kubectl -- apply --dry-run=server -f "$f" &&
  mk kubectl -- apply -f "$f" || break
done
mk kubectl -- rollout status deployment/frontend -n appointment-booking --timeout=180s
mk kubectl -- get deployment,replicaset,pods,svc -n appointment-booking
mk kubectl -- get endpointslices -n appointment-booking -l kubernetes.io/service-name=frontend
```

For a frontend-only check, use a temporary direct port-forward (stop it before Traefik uses 3100):

```bash
mk kubectl -- port-forward service/frontend 3100:80 -n appointment-booking
```

From another terminal `curl -I http://localhost:3100/` should return 200. The final image's API calls will not work through this direct forward because Nginx serves static files and Traefik routing is not yet in place. This is intentionally a frontend-only diagnostic. Stop this forward with Ctrl+C before the next chapter.

## 10. Traefik Ingress and same-origin API routing

An Ingress is HTTP routing configuration; a controller implements it. A Service provides stable network discovery for Pods; Ingress selects Services using HTTP host/path rules. Traefik is the controller in this lab. Check addon state and avoid enabling conflicting controllers on the same node ports.

```bash
mk addons list
mk addons enable traefik
mk kubectl -- rollout status deployment/traefik -n kube-system --timeout=180s
mk kubectl -- get ingressclass
mk kubectl -- get service traefik -n kube-system
```

Expect class `traefik` and HTTP Service port 80. If the addon is already enabled and healthy, skip enabling. A LoadBalancer external IP Pending is acceptable here because we use port-forwarding instead of a public load balancer. On macOS Docker driver, node IP is not necessarily reachable directly.

File `k8s/13-ingress.yaml`:

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: appointment
  namespace: appointment-booking
spec:
  ingressClassName: traefik
  rules:
    - host: localhost
      http:
        paths:
          # Demonstrate API path routing without changing the frontend build.
          - path: /api
            pathType: Prefix
            backend:
              service:
                name: backend
                port:
                  number: 8000
          - path: /
            pathType: Prefix
            backend:
              service:
                name: frontend
                port:
                  number: 80
```

`ingressClassName` selects controller; `host: localhost` matches Host header; `pathType: Prefix` matches path elements. `/api` is more specific than `/` so API calls route to Django, and other paths to Nginx. No rewrite: backend expects `/api/...`. The Service port is 8000 or 80, not the Mac port. The comment about not changing frontend build is historical; the final image was rebuilt to use same-origin requests.

```bash
mk kubectl -- apply --dry-run=client -f k8s/13-ingress.yaml
mk kubectl -- apply --dry-run=server -f k8s/13-ingress.yaml
mk kubectl -- apply -f k8s/13-ingress.yaml
mk kubectl -- describe ingress appointment -n appointment-booking
mk kubectl -- get ingress -n appointment-booking
```

Dedicated terminal (after stopping direct frontend forward):

```bash
mk kubectl -- port-forward service/traefik 3100:80 -n kube-system
```

Another terminal:

```bash
curl -I http://localhost:3100/
curl -i http://localhost:3100/api/health/
curl -I http://localhost:3100/register
curl -i -H 'Host: invalid.example' http://127.0.0.1:3100/api/health/
```

Expected 200, 200 JSON, 200, and normally 404 for unmatched host (other routes could affect last result). `-I` HEAD, `-i` includes headers, `-H` changes request header. This tests actual routing, not just Pod readiness.

### Reconstruct the December 7, 2026 original frontend upgrade (optional source-owner exercise)

The reference deployment first used tag `1.0.0-k8s`, built with API base `http://localhost:8100`. The final image uses empty base so Axios requests `/api/...` resolve against current browser origin. Source code observed earlier:

```typescript
export const BASE_URL = (process.env.NEXT_PUBLIC_API_BASE_URL ?? "http://localhost:8000").replace(/\/$/, "");
```

`??` falls back only on null/undefined, not empty string. Do not use `/api` as base if callers already include `/api` (would duplicate path). Source-owner only: from original application repository root, not this Kubernetes repo:

```bash
docker buildx build --platform linux/amd64,linux/arm64 \
  --build-arg NEXT_PUBLIC_API_BASE_URL=http://localhost:8100 \
  -t huachenlihx/appointment_booking-frontend:1.0.0-k8s --push ./appointment_web

docker buildx build --platform linux/amd64,linux/arm64 \
  --build-arg NEXT_PUBLIC_API_BASE_URL="" \
  -t huachenlihx/appointment_booking-frontend:1.0.0-k8s-ingress --push ./appointment_web
```

These illustrate the December 7, 2026 historical builds; **do not rerun/push existing release tags merely for practice**. Use new tags and a test repository for new builds. `--platform` creates multi-architecture output, `--build-arg` supplies Dockerfile ARG, `-t` names image/tag, `--push` publishes, final path is build context. No application source is included in the public Kubernetes repository, so code/build details are from the historical source-owner build notes, not independently revalidated here. Already-published images suffice.

Browser origin consists of scheme, host and port. `localhost:3100` and `localhost:8100` are different origins. Same-origin eliminates cross-origin browser CORS for normal API calls; it does not remove JWT authentication or all CSRF concerns. Cookies are not isolated by port; use separate browser profiles if concurrent lab/admin cookies conflict. Verify in Chrome DevTools Network with cache disabled: login URL `http://localhost:3100/api/auth/login/`. Stop backend forward temporarily and verify customer login still works. ConfigMap URL settings must be 3100 for generated emails/calendar links. If changing configuration, apply ConfigMap then restart backend and wait for rollout; this is necessary for envFrom changes.

## 11. End-to-end business verification

Health checks alone are not enough. Use synthetic customer data. Open admin (forward 8100 if needed), configure active frontend origin `http://localhost:3100` where the origin-management app requires it, a service and a staff assignment/availability. Exact admin labels may differ; inspect actual UI. Register a customer at 3100, activate through Mailpit, log in, select a future slot more than two business days ahead so rescheduling/cancellation can be tested. Verify booking appears in admin and email inbox. Download `.ics` before cancelling, check UTC timestamps, 30-minute duration, `STATUS:CONFIRMED`, `VALARM` and `TRIGGER:-P1D`. Verify the actual link starts with 3100 and import into a test calendar if desired. Reschedule then cancel, verify emails and DB status.

```bash
mk kubectl -- exec postgres-0 -n appointment-booking -- psql -U appointment -d appointment_booking -c 'SELECT id, status, start_at, rescheduled_from_id FROM appointments_appointment ORDER BY id DESC LIMIT 10;'
```

`-c` executes SQL noninteractively. Original confirmed record later had status cancelled, same ID. Avoid sharing calendar UID/token, customer details or real emails. In the December 7, 2026 validation, booking/cancellation, rescheduling (user reported), notification capture and calendar file contents were verified; rescheduling emails, exact download URL and external calendar import not separately confirmed. In your new practice lab, verify those explicitly.

## 12. Horizontal scaling and real load balancing

A Deployment owns a ReplicaSet that maintains desired count. Scaling changes count, not Pod template or Deployment revision. The file still says 1 unless edited. Live imperative changes may be undone by declarative apply.

```bash
mk kubectl -- top nodes
mk kubectl -- top pods -n appointment-booking
mk kubectl -- get deployment frontend -n appointment-booking
mk kubectl -- scale deployment/frontend --replicas=3 -n appointment-booking
mk kubectl -- rollout status deployment/frontend -n appointment-booking --timeout=180s
mk kubectl -- get pods -n appointment-booking -l app=frontend -o wide
mk kubectl -- get replicasets -n appointment-booking -l app=frontend
mk kubectl -- get endpointslices -n appointment-booking -l kubernetes.io/service-name=frontend
mk kubectl -- describe service frontend -n appointment-booking
mk kubectl -- describe ingress appointment -n appointment-booking
```

Expect 3/3 ready and three distinct endpoints. Repeating `--replicas=3` does not add three more. Send identifiable HTTP requests through Traefik and count actual Nginx logs:

```bash
RUN_ID=$(date +%s)
for i in $(seq 1 30); do
  curl -sS --max-time 5 -o /dev/null -w "Request $i: HTTP %{http_code}\n" "http://localhost:3100/?lb_test=${RUN_ID}_$i"
done
mk kubectl -- logs -n appointment-booking -l app=frontend --prefix=true --since=5m --tail=-1 | grep "lb_test=${RUN_ID}_"
mk kubectl -- logs -n appointment-booking -l app=frontend --prefix=true --since=5m --tail=-1 | grep "lb_test=${RUN_ID}_" | awk '{print $1}' | sort | uniq -c
```

`-o /dev/null` discards body, `-w` reports status, unique query distinguishes this run from probes/older runs. `--prefix` identifies Pod/container. `grep` filters, `awk` selects first field, `sort | uniq -c` counts matching prefixes. In the December 7, 2026 validation, 30/30 HTTP 200, Pods handled 10/11/9. Do not expect identical distribution or infer exact algorithm. Keep three replicas for next chapter.

## 13. Self-healing and scale down

Watch in terminal A:

```bash
mk kubectl -- get pods -n appointment-booking -l app=frontend -w
```

`-w` watches changes. In terminal B start continuous requests (keep Traefik forward running):

```bash
for i in $(seq 1 60); do
  curl -sS --max-time 3 -o /dev/null -w "Request $i: HTTP %{http_code}\n" "http://localhost:3100/?healing_test=$i"
  sleep 1
done
```

In terminal C list actual Pods and choose one of the three, then substitute its name (do not paste the December 7, 2026 old names):

```bash
mk kubectl -- get pods -n appointment-booking -l app=frontend -o wide
# Replace POD_NAME with one current frontend Pod name.
mk kubectl -- delete pod POD_NAME -n appointment-booking
mk kubectl -- rollout status deployment/frontend -n appointment-booking --timeout=180s
mk kubectl -- get pods -n appointment-booking -l app=frontend -o wide
mk kubectl -- get endpointslices -n appointment-booking -l kubernetes.io/service-name=frontend
mk kubectl -- get events -n appointment-booking --sort-by=.metadata.creationTimestamp | tail -30
```

Delete actual state, not desired state: ReplicaSet creates replacement, scheduler assigns node, kubelet starts container, readiness gates traffic. Expect two surviving originals plus one replacement. Startup readiness connection-refused warning can be temporary if it later becomes Ready with zero restarts; investigate persistent failures. Review all 60 status codes; occasional failures are possible and the December 7, 2026 continuous test was not supplied, so uninterrupted availability was not proven. Stop watch with Ctrl+C. Now scale down:

```bash
mk kubectl -- scale deployment/frontend --replicas=1 -n appointment-booking
mk kubectl -- rollout status deployment/frontend -n appointment-booking --timeout=180s
mk kubectl -- get deployment,replicaset,pods -n appointment-booking
mk kubectl -- get endpointslices -n appointment-booking -l kubernetes.io/service-name=frontend
curl -I http://localhost:3100/
mk kubectl -- top pods -n appointment-booking
```

Scaling down changes desired state; removed Pods are not replaced. Which survives is not guaranteed. In the December 7, 2026 validation, frontend memory was 16Mi → 40Mi → 16Mi across scaling; snapshots, not benchmarks.

## 14. Deployment rollout, rollback and restoration

A fresh lab starts with only the final image, unlike the December 7, 2026 existing history. Create a previous-version experiment explicitly so you can learn both directions. Keep admin/backend port forwarding on 8100 and ensure the allowed origin is 3100; old image sends cross-origin requests to 8100. Do not change source or build tags. Record history before and after every operation.

```bash
mk kubectl -- rollout history deployment/frontend -n appointment-booking
mk kubectl -- set image deployment/frontend frontend=huachenlihx/appointment_booking-frontend:1.0.0-k8s -n appointment-booking
mk kubectl -- rollout status deployment/frontend -n appointment-booking --timeout=180s
mk kubectl -- rollout history deployment/frontend -n appointment-booking
```

`set image` changes the named container's Pod template, triggering a new revision. If the older tag cannot be pulled, investigate or skip this historical exercise; do not use a fabricated image. Check `curl -i http://localhost:8100/api/health/` and browser login URL on 8100. Then restore the final image declaratively:

```bash
mk kubectl -- apply -f k8s/11-frontend-deployment.yaml
mk kubectl -- rollout status deployment/frontend -n appointment-booking --timeout=180s
mk kubectl -- rollout history deployment/frontend -n appointment-booking
```

Verify active image and browser URL on 3100. Now practice `rollout undo`: inspect history, identify the revision containing the old tag using `rollout history deployment/frontend --revision=N -n appointment-booking` (replace N). Then:

```bash
# Replace OLD_REVISION with the actual revision number.
mk kubectl -- rollout undo deployment/frontend --to-revision=OLD_REVISION -n appointment-booking
mk kubectl -- rollout status deployment/frontend -n appointment-booking --timeout=180s
mk kubectl -- get replicasets -n appointment-booking -l app=frontend
mk kubectl -- rollout history deployment/frontend -n appointment-booking
mk kubectl -- get deployment frontend -n appointment-booking -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
```

`jsonpath` selects a field rather than dumping the whole object. Rollback restores an earlier Pod template, reuses a matching ReplicaSet and typically increments revision; it does not restore database, ConfigMap or files. In the December 7, 2026 validation, revision 1 old → 2 ingress → 3 old → 4 ingress; original ReplicaSet reused. History may no longer show revision 1 because ReplicaSet annotation updated. The fresh lab's sequence can differ.

Restore final YAML again, verify image and rollout. If apply does not restore due to configuration drift, explicitly `set image deployment/frontend frontend=huachenlihx/appointment_booking-frontend:1.0.0-k8s-ingress -n appointment-booking` using the same mk kubectl prefix, then reapply and verify. The warning about last-applied annotation is expected when undo follows apply; imperative rollback does not update declarative last-applied configuration. Hard-refresh browser; login request must return to 3100. Stop optional 8100 forward and retest customer login.

If 8100 already in use or empty reply: `lsof -nP -iTCP:8100 -sTCP:LISTEN`, then `ps -ww -p PID -o pid,ppid,command` with actual PID. Stop only confirmed stale forwarding process via Ctrl+C or `kill PID`, restart correct forward. No output from lsof suggests no visible listener at that moment. The earlier December 7, 2026 failed session check was resolved by restarting backend forwarding. Do not mistake a healthy page for a healthy API.

## 15. PostgreSQL backup and persistence test

Do not delete PVC/PV. PostgreSQL has one replica, so Pod deletion causes a temporary outage. Back up first; keep archive outside Git. Test on disposable data. The following uses local socket authentication as in the December 7, 2026 successful command; if it requires credentials, stop and use a protected authentication method rather than paste password into commands.

```bash
mk kubectl -- get pod postgres-0 -n appointment-booking -o wide
mk kubectl -- get pod postgres-0 -n appointment-booking -o jsonpath='{.metadata.uid}{"\n"}'
mk kubectl -- get pvc postgres-data -n appointment-booking
mk kubectl -- exec postgres-0 -n appointment-booking -- psql -U appointment -d appointment_booking -c 'CREATE TABLE IF NOT EXISTS k8s_persistence_test (id INTEGER PRIMARY KEY, message TEXT NOT NULL, created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP);'
mk kubectl -- exec postgres-0 -n appointment-booking -- psql -U appointment -d appointment_booking -c "INSERT INTO k8s_persistence_test (id,message) VALUES (1,'PostgreSQL Kubernetes persistence test') ON CONFLICT (id) DO NOTHING;"
mk kubectl -- exec postgres-0 -n appointment-booking -- psql -U appointment -d appointment_booking -c 'SELECT * FROM k8s_persistence_test;'
```

Record the original UID, IP, PV, record timestamp and Django ORM counts (chapter 8). UID identifies an object instance; same name alone cannot prove replacement. `ON CONFLICT DO NOTHING` allows repeating without replacing original marker.

```bash
mkdir -p "$HOME/Downloads/appointment-booking-kubernetes/backups"
BACKUP_FILE="$HOME/Downloads/appointment-booking-kubernetes/backups/appointment_practice_$(date +%Y%m%d_%H%M%S).dump"
(umask 077; mk kubectl -- exec postgres-0 -n appointment-booking -- pg_dump -U appointment -d appointment_booking --format=custom > "$BACKUP_FILE")
# Continue only if previous command succeeded.
ls -lh "$BACKUP_FILE"
mk kubectl -- exec -i postgres-0 -n appointment-booking -- pg_restore --list < "$BACKUP_FILE"
```

`pg_dump` creates a logical archive of one database, not cluster-wide roles or Kubernetes resources. `>` redirects stdout to Mac file, `--format=custom` supports pg_restore, no TTY for binary data. `-i` sends file stdin to pg_restore. Check archive list contains table and table-data entries. Protect file with `chmod 600 "$BACKUP_FILE"` if needed. Listing validates catalog readability, not full restoration. In the December 7, 2026 validation, archive 79K/193 TOC entries; actual new size varies.

**Optional stronger backup check**, only in disposable practice cluster: create a separate new database (ensure name does not already exist and role has permission) and restore there, never into live appointment_booking:

```bash
mk kubectl -- exec postgres-0 -n appointment-booking -- createdb -U appointment appointment_restore_check
# Continue ONLY if createdb succeeded; otherwise choose another unused database name.
mk kubectl -- exec -i postgres-0 -n appointment-booking -- pg_restore -U appointment -d appointment_restore_check --exit-on-error < "$BACKUP_FILE"
mk kubectl -- exec postgres-0 -n appointment-booking -- psql -U appointment -d appointment_restore_check -c 'SELECT * FROM k8s_persistence_test;'
```

Leave the separate test database until you intentionally remove it; no destructive cleanup needed. A full restore was not tested during the December 7, 2026 validation.

### Replace database Pod only after backup validation

```bash
mk kubectl -- delete pod postgres-0 -n appointment-booking
mk kubectl -- rollout status statefulset/postgres -n appointment-booking --timeout=360s
mk kubectl -- get pod postgres-0 -n appointment-booking -o wide
mk kubectl -- get pod postgres-0 -n appointment-booking -o jsonpath='{.metadata.uid}{"\n"}'
mk kubectl -- describe pvc postgres-data -n appointment-booking
mk kubectl -- logs postgres-0 -n appointment-booking --tail=50
mk kubectl -- get endpointslices -n appointment-booking -l kubernetes.io/service-name=db
mk kubectl -- exec postgres-0 -n appointment-booking -- psql -U appointment -d appointment_booking -c 'SELECT * FROM k8s_persistence_test;'
```

Expect same name, different UID, possibly different IP, same PV, marker timestamp unchanged. Logs should show skipping initialization and ready to accept connections. Repeat Django ORM counts and browser login. Reopen any PostgreSQL forward terminated by Pod deletion. In the December 7, 2026 validation, UID changed, IP .7→.21, marker timestamp unchanged, users 2 and appointments 0 at that point. This proves tested persistence, not high availability or disaster recovery. Keep backups separately.

## 16. Stop and start the cluster

Record `mk status`, `mk kubectl -- get all -n appointment-booking`, `mk kubectl -- get pvc -n appointment-booking`, `mk kubectl -- get pv`, and `mk kubectl -- get ingress -n appointment-booking`. Stop all forwarding terminals with Ctrl+C. Confirm correct profile, then:

```bash
mk stop
mk status
mk start
mk status
mk kubectl -- get nodes
mk kubectl -- get pods -A
```

`stop` preserves the node container and cluster state; `start` resumes it; **delete destroys the profile and can lose storage**. Do not use delete. Initial Unknown or not-ready Pods may recover. Wait for workloads:

```bash
mk kubectl -- rollout status statefulset/postgres -n appointment-booking --timeout=360s
mk kubectl -- rollout status deployment/backend -n appointment-booking --timeout=360s
mk kubectl -- rollout status deployment/frontend -n appointment-booking --timeout=180s
mk kubectl -- rollout status deployment/mailpit -n appointment-booking --timeout=180s
mk kubectl -- rollout status deployment/traefik -n kube-system --timeout=180s
mk kubectl -- get pods,pvc -n appointment-booking -o wide
mk kubectl -- get pv
```

Restart forwards from chapter 19. Verify marker and original emails, customer login, admin, frontend and API. Pod IPs may change even with same names; restart counts may increase. In the December 7, 2026 validation, original volumes retained, all workloads recovered, marker and emails preserved. Traefik addon callback initially failed connecting to localhost:8443, but installed Deployment remained healthy and addon enabled. Check `mk addons list`, Traefik rollout and Service/Ingress before reinstalling. Exact cause of earlier callback failure was not proven.

## 17. Resource monitoring and interpretation

```bash
mk kubectl -- rollout status deployment/metrics-server -n kube-system --timeout=180s
mk kubectl -- top nodes
mk kubectl -- top pods -n appointment-booking
mk kubectl -- top pods -n appointment-booking --containers
mk kubectl -- top pods -A
mk kubectl -- describe node
```

`top` recent usage, not lifetime peak or historical monitoring. Metrics may be unavailable just after restart. `describe node` shows capacity, allocatable, conditions, scheduled requests/limits. CPU 1000m = 1 CPU; Mi = 2^20 bytes, Gi = 2^30. CPU request affects scheduling and relative allocation under contention; CPU limit throttles. Memory request affects scheduling; memory limit can trigger OOM kill. No explicit CPU limit does not mean no node constraints.

| Component | CPU request | Memory request | Memory limit | December 7, 2026 post-restart CPU / memory |
|---|---:|---:|---:|---:|
| Backend | 100m | 256Mi | 768Mi | 17m / 57Mi |
| Frontend | 50m | 32Mi | 256Mi | 1m / 13Mi |
| Mailpit | 25m | 32Mi | 256Mi | 1m / 13Mi |
| PostgreSQL | 100m | 128Mi | 512Mi | 7m / 25Mi |
| Total | 275m | 448Mi | 1792Mi | 26m / 108Mi |

Original node reported 16 CPU and 8123676Ki (~7.75GiB), usage 196m/1195Mi, 17 non-terminated Pods, no memory/disk/PID pressure. This differed from initial startup flags; don't assume flags equal node reported capacity. Inspect Docker limits using correct node container name, e.g. `docker inspect local-k8s --format 'NanoCPUs={{.HostConfig.NanoCpus}} Memory={{.HostConfig.Memory}} CpuQuota={{.HostConfig.CpuQuota}} CpuPeriod={{.HostConfig.CpuPeriod}}'` on original cluster. Do not reduce requests/limits based solely on idle metrics.

## 18. Configuration change experiment (optional)

Only in the practice copy, change a harmless ConfigMap value such as SITE_NAME in the file. Apply client/server dry runs and actual apply. Check only that specific setting inside Django (do not print all environment variables):

```bash
mk kubectl -- exec deployment/backend -n appointment-booking -c backend -- python -c "import os; print(os.environ.get('SITE_NAME'))"
mk kubectl -- rollout restart deployment/backend -n appointment-booking
mk kubectl -- rollout status deployment/backend -n appointment-booking --timeout=360s
mk kubectl -- exec deployment/backend -n appointment-booking -c backend -- python -c "import os; print(os.environ.get('SITE_NAME'))"
```

Observe old value before restart and new after. Restore original YAML value, apply and restart again. This demonstrates envFrom is sampled at container startup. Recreate backend rollout briefly interrupts API and ends direct backend port-forward; reconnect it. Do not experiment by changing database passwords or JWT signing keys.

## 19. Daily commands — not a full redeployment

In each terminal set the correct project directory, profile and alias as chapter 2. Start Docker Desktop, then `mk start`, `mk status`, `mk kubectl -- get pods -n appointment-booking`, wait for rollout as chapter 16. No routine rebuild, re-seed or Secret regeneration.

Separate terminals:

```bash
# Required customer access
mk kubectl -- port-forward service/traefik 3100:80 -n kube-system
# Optional admin (run separately)
mk kubectl -- port-forward service/backend 8100:8000 -n appointment-booking
# Optional Mailpit (run separately)
mk kubectl -- port-forward service/mailpit 8055:8025 1055:1025 -n appointment-booking
# Optional database (run separately)
mk kubectl -- port-forward service/db 15432:5432 -n appointment-booking
```

These default to localhost bind; never use `--address 0.0.0.0` for this insecure lab. Verify curl and browser. Shutdown by Ctrl+C in forwarding terminals, then `mk stop`, `mk status`. Quit Docker Desktop only if other projects don't need it. Your separate `DAILY_OPERATIONS.md` contains corrected automation scripts; syntax and mocked command execution checked, not yet executed on Mac. Use manual steps first. Keep `scripts/mk.sh` local and preserve profile selection in scripts; no automatic deletion.

## 20. Troubleshooting: work from the failing layer

| Symptom | Check first | Likely action |
|---|---|---|
| kubectl connection refused | mk status, context | Start correct cluster |
| Pending PVC/Pod | describe PVC/Pod, StorageClass, events | Fix provisioner or scheduling resources |
| ImagePullBackOff | describe Pod, exact tag, architecture, auth | Fix access or load image into correct profile |
| Init:0/1 | logs -c wait-for-postgres, db endpoints | Fix DB readiness/DNS |
| CrashLoopBackOff | logs --previous (specific container), describe Pod | Fix startup/config; don't blindly restart |
| 0/1 Ready | describe Pod, probe details | Distinguish startup delay vs persistent error |
| 3100 address in use | lsof, ps | Stop confirmed conflicting forward only |
| curl empty reply | forwarding terminal, selected Pod | Restart stale forward |
| 404 via Traefik | Host header, path, ingress class | Verify rules/controller |
| 502/503 via Traefik | endpoints, readiness, target ports | Repair upstream |
| Page works but session fails | Chrome Network URL/status/CORS | Verify image's baked API URL, actual route |
| DB authentication failure | Secret vs initialized role | Correct credentials; don't delete data |
| Email missing | Django logs, internal SMTP test, Mailpit inbox | Verify EMAIL_HOST/PORT and delivery |
| top unavailable | metrics-server rollout | Wait for samples, inspect errors |

Useful diagnostic commands (replace POD_NAME with current name):

```bash
mk kubectl -- describe pod POD_NAME -n appointment-booking
mk kubectl -- logs POD_NAME -n appointment-booking --tail=100
mk kubectl -- logs POD_NAME -n appointment-booking --previous --tail=100
mk kubectl -- get events -n appointment-booking --sort-by=.metadata.creationTimestamp | tail -30
mk kubectl -- get endpointslices -n appointment-booking
```

`--previous` needs a prior terminated container instance. Don't share logs containing tokens or customer data. Work from node → workload → Service → Ingress → browser → database/email. Fix one issue at a time, then repeat the failing test.

## 21. Publication and learning review

This course is based on the repository manifests and recorded validation results; it does not claim production readiness. Before publishing, review the public manifests, wrapper example and documentation; exclude scratch output and local Secrets from shared archives. Inspect `git status --short`, `git ls-files`, `git check-ignore k8s/02-secret.local.yaml`, `git diff --cached --stat` before committing. `.gitignore` is not protection for files already tracked, nor does it exclude ZIP contents automatically. Never publish actual Secrets, backups, calendar tokens, screenshots with private details or customer data. Private application source can remain private; check Docker image distribution rights/access. Images contain runnable app artifacts, not necessarily source secrecy (frontend bundles and backend image contents can be inspected).

Production differences: HTTPS, managed secret storage, restricted RBAC/network policies, pinned images, proper production WSGI/ASGI server, database backup/restore drills, redundant database/storage, controlled migrations, observability, ingress security and real mail service. Local single-node hostpath is not HA. Avoid simply scaling the backend or PostgreSQL without addressing their state and startup behavior.

### Active recall questions (answer without looking, then review chapter)

1. Why can Pod IP change without changing Django PGHOST? (6, 15)
2. Why are Deployment and Service separate objects? (8–10)
3. What does `replicas: 3` mean when applied twice? (12)
4. Why does deleting a Pod differ from scaling to zero? (13)
5. What do readiness, startup and liveness each check? (6–9)
6. Why do we need a PVC even with StatefulSet? (6)
7. What is the difference between PVC deletion and Pod deletion? (15)
8. Why use 3100 instead of 8100 for normal browser API requests? (10)
9. Why does changing a ConfigMap not update existing process environment? (5, 18)
10. Why does rollback produce a new revision? What does it NOT restore? (14)
11. Why does pg_restore --list not prove full recovery? (15)
12. Why restart port-forward after Pod replacement? (7, 15, 19)
13. What does 100m CPU request mean? What happens at memory limit? (17)
14. Why can every Pod be Ready but booking still fail? (11, 20)

### Evidence worksheet

Record date, profile, exact image tags, expected result, actual result, and what you learned for each chapter. The December 7, 2026 historical evidence is a reference, not proof of your new lab.

| Exercise | December 7 observation | Your new run |
|---|---|---|
| Setup / ConfigMap / Secret | Namespace/config and Secret created | |
| PostgreSQL / Mailpit | Bound claims and ready workloads | |
| Backend / frontend / Ingress | 200 health/page, login via 3100 | |
| Scaling | 1→3→1 | |
| Load balancing | 30/30, 10/11/9 | |
| Self-healing | New Pod; endpoint updated; continuous availability not recorded | |
| Rollback | Revision 4 restored, login 3100 | |
| PostgreSQL persistence | UID changed, same PV/marker timestamp | |
| Backup | 79K, readable 193-entry catalog; full restore not tested | |
| Mailpit persistence | Original test emails retained | |
| Cluster restart | All workloads recovered, data retained | |
| Resource monitoring | 108Mi application memory snapshot | |
| Business workflow | Booking, cancellation, rescheduling reported, confirmation/cancellation emails, ICS contents | |
| Daily scripts | Documented, runtime verification pending | |

### Further reading (official documentation)

- Kubernetes concepts: https://kubernetes.io/docs/concepts/
- kubectl reference: https://kubernetes.io/docs/reference/kubectl/
- Minikube: https://minikube.sigs.k8s.io/docs/
- PostgreSQL backup: https://www.postgresql.org/docs/current/backup-dump.html
- Next.js environment variables: https://nextjs.org/docs/app/guides/environment-variables

These are reference pointers for continued study; this tutorial was grounded in repository manifests and historical lab observations, not independently live-tested or web-verified during authoring.

**End of course.** For a first study session, consider chapters 1–4. Explain the difference between image, container, Pod, node, cluster, Deployment, and Service in your own words before proceeding. Keep your successful original environment intact.
