# Appointment Booking — Kubernetes on Minikube

A local Kubernetes deployment of a Next.js appointment booking frontend, Django REST API, PostgreSQL and Mailpit. The project uses published container images and demonstrates service discovery, Ingress routing, persistent storage and workload lifecycle management. Application source code is not included.

## Architecture

```mermaid
flowchart TD
    B[Browser localhost:3100] --> T[Traefik Ingress via port-forward]
    T -->|/| F[Frontend Service :80]
    T -->|/api| A[Backend Service :8000]
    F --> N[Next.js static export / Nginx]
    A --> D[Django REST API]
    D -->|db:5432| P[PostgreSQL StatefulSet]
    D -->|mailpit:1025| M[Mailpit Deployment]
    P --> PV[PostgreSQL PVC 2Gi]
    M --> MV[Mailpit PVC 1Gi]
    C[ConfigMap] --> D
    S[Local Secret] --> D
    S --> P
```

Frontend and API requests share the same browser origin. PostgreSQL and Mailpit use internal Services and persistent volume claims. The backend uses a database readiness init container and runs with one replica in this lab.

## Quick start

Prerequisites: Docker running, Minikube 1.39.0 or newer, Bash and OpenSSL. Use a fresh profile or an explicitly selected existing lab. The application images must be accessible from Docker Hub; authenticated access may be required if their visibility changes.

From the repository root:

```bash
cp -n mk.example.sh scripts/mk.sh
chmod +x scripts/mk.sh
export MINIKUBE_PROFILE=appointment-practice
./scripts/mk.sh start --driver=docker --cpus=4 --memory=4096
./scripts/mk.sh addons enable traefik
./scripts/mk.sh addons enable metrics-server
```

Follow [Setup and running guide](docs/01-setup-and-run.md) to generate the local Secret and deploy the manifests in order. Start with sections 3–4 to verify Traefik readiness and image access, then continue with section 5. Configure a superuser, service and staff availability before booking appointments.

After deployment, start the frontend/API forward:

```bash
./scripts/port-forward.sh traefik
```

Keep it running. In separate terminals, select the same `MINIKUBE_PROFILE` before starting optional forwards.

| Access | Local address | Script mode |
|---|---|---|
| Customer frontend | http://localhost:3100/ | `traefik` |
| API health | http://localhost:3100/api/health/ | `traefik` |
| Django Admin | http://localhost:8100/admin/ | `backend` |
| Mailpit inbox | http://localhost:8055/ | `mailpit` |
| Mailpit SMTP | `localhost:1055` | `mailpit` |
| PostgreSQL | `localhost:15432` | `postgres` |

Only the Traefik forward is required for normal customer and API access. For subsequent sessions, see [Daily operations](DAILY_OPERATIONS.md).

## Validation

The reference deployment was tested on December 7, 2026 using ARM64 macOS, Minikube 1.39.0 and Kubernetes 1.37.0.

- Frontend scaling from one to three replicas and back; 30/30 HTTP requests succeeded, distributed 10/11/9 across the three Pods.
- Automatic Pod replacement, Deployment rollback and restoration to revision 4.
- PostgreSQL and Mailpit persistence across workload replacement and Minikube stop/start; PostgreSQL backup catalog inspection.
- Customer authentication, appointment booking and cancellation, reported successful rescheduling, confirmation/cancellation emails and calendar file generation.
- CPU and memory monitoring through metrics-server.

See the [validation record](docs/05-validation.md) for versions, image tags, sanitized evidence and outstanding tests. Full database restore, fresh-profile reproduction and execution of the packaged daily scripts remain unverified.

## Documentation

- [Detailed Kubernetes tutorial](KUBERNETES_TUTORIAL.md) — concepts, YAML, commands and hands-on exercises from the beginning.
- [Setup and running](docs/01-setup-and-run.md) · [Manifest walkthrough](docs/02-manifest-walkthrough.md) · [Commands and troubleshooting](docs/03-commands-and-troubleshooting.md)
- [Learning exercises](docs/04-learning-and-publishing.md) · [Validation](docs/05-validation.md) · [Daily operations](DAILY_OPERATIONS.md)

## Scope and security

This is a local development and QA lab, not a production deployment. HTTP, Django debug/development server, single-node hostPath storage and a mutable Mailpit image tag are intentional lab limitations. Generate your own Secret; never commit local credentials, database backups or token-bearing links. Use `stop`, not `delete`, for routine shutdown.

Related project: [Appointment Booking Docker Compose](https://github.com/huachenlihx/appointment-booking-docker) · [Docker Hub](https://hub.docker.com/u/huachenlihx).

Maintained by [Hua Chen](https://github.com/huachenlihx).
