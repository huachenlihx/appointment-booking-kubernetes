# 02 — Understanding every manifest

Read each file before applying it. For the strongest learning experience, recreate it in a scratch directory from memory, compare it with the reference, and explain every field. These are starter manifests, not evidence that you authored or deployed them independently.

## Core vocabulary

A Pod is the smallest scheduled unit. A Deployment reconciles interchangeable Pods through ReplicaSets; a StatefulSet provides stable Pod identities. A Service provides a stable networking abstraction. Ingress defines HTTP routing and requires a controller. A PVC requests storage from a provisioner. ConfigMaps and Secrets supply configuration. The API server stores desired state; controllers reconcile it and the scheduler chooses a node. YAML is a representation of Kubernetes API objects, not a shell script.

All application resources use namespace `appointment-booking`. `apiVersion` selects the API group/version; `kind` selects a resource type; `metadata` identifies it; `spec` defines desired state (ConfigMap and Secret use `data`/`stringData`). Kubernetes writes `status`; normally do not put it in your manifests. A selector must match the Pod template's labels, including capitalization.

| Manifest | Kind | Key fields and reason |
|---|---|---|
| 00-namespace | Namespace | `metadata.name` isolates names and supports scoped cleanup. |
| 01-configmap | ConfigMap | `data` stores non-secret strings; quote numbers/boolean-like values. |
| 02-secret.local (from template) | Secret | `stringData` holds passwords/keys supplied privately; never commit. |
| 03-postgres-pvc | PVC | `ReadWriteOnce`, 2Gi, default StorageClass; persists data beyond Pod replacement. |
| 04-postgres-statefulset | StatefulSet | `serviceName: db`, one replica, stable postgres-0, named volume, probes, Secret references. |
| 05-postgres-service | Service | `clusterIP: None` makes a headless governing Service. DNS `db` resolves ready Pod IP. |
| 06-mailpit-pvc | PVC | 1Gi, retains local email inbox. |
| 07-mailpit-deployment | Deployment | `Recreate`, one replica, two named ports, database file on PVC. |
| 08-mailpit-service | Service | Internal SMTP 1025 and web 8025; target named container ports. |
| 09-backend-deployment | Deployment | Init container waits on DB; envFrom; startup/readiness/liveness probes; single replica and Recreate for migrations. |
| 10-backend-service | Service | ClusterIP and port 8000; selects `app: backend`. |
| 11-frontend-deployment | Deployment | One replica, rollout default RollingUpdate; image port 80, probes and resource requirements. |
| 12-frontend-service | Service | Internal port 80; selects `app: frontend`. |
| 13-ingress | Ingress | `networking.k8s.io/v1`, Traefik class, host localhost, longest matching prefix; uses named Services and service ports. |

## Example: trace frontend traffic

1. Browser requests localhost:3100; kubectl forwards it to the Traefik Service port 80.
2. Traefik reads the Ingress host and path, then sends `/` requests to frontend Service endpoints.
3. The frontend Service selects Pods with `app: frontend`; its named target port `http` maps to container port 80.
4. Browser JavaScript makes same-origin API requests to localhost:3100; Traefik routes `/api` to the backend Service. Port 8100 is optional for direct Django Admin access.
5. Django resolves `db` and `mailpit` through cluster DNS, not host localhost. Browser localhost and Pod localhost are different network namespaces.

## Configuration and credentials

The backend gets every non-secret variable via `envFrom.configMapRef`, and secret variables via `envFrom.secretRef`. PostgreSQL explicitly maps `PGDATABASE`, `PGUSER`, `PGPASSWORD` into the official image's `POSTGRES_*` variables. Its init container checks readiness without needing a password; `pg_isready` confirms a server is accepting connections, not that credentials are correct. Backend startup/migrations check actual connectivity.

The frontend image is a prebuilt artifact: don't assume changing a runtime environment variable affects its compiled Next.js JavaScript. When changing ConfigMaps or Secrets supplied as environment variables, restart affected workloads to load new values. Database credential changes also require a coordinated SQL password change, not merely restarting. Do not modify the original credential for the exercises.

## Probes and resource controls

- Startup probe allows slow migrations and initialization before other probes begin.
- Readiness probe controls whether a Pod is eligible for Service traffic; it does not restart containers.
- Liveness probe detects stuck listeners; failure triggers a container restart. The backend uses TCP for liveness to avoid restarting during a database outage; HTTP readiness checks the documented app endpoint. TCP is a limited health signal, not proof that the app works.
- CPU requests affect scheduling (100m = 0.1 CPU). Memory requests reserve scheduling capacity; memory limits can cause OOMKilled if exceeded. Requests/limits are initial estimates for this lab, not benchmarked sizing. CPU limits are intentionally omitted to avoid unnecessary throttling in this lab.
- StatefulSet is not replication: one PostgreSQL instance and one PVC provide no high availability. The manually created PVC survives workload deletion but may be destroyed by namespace deletion. Do not scale this StatefulSet beyond one. Mailpit also shares a single local database file, so keep one replica. Backend startup migration behavior makes single replica safest until refactored.

## Compare with Docker Compose

| Compose | Kubernetes |
|---|---|
| service image | Pod container image in a controller |
| env_file | ConfigMap and Secret |
| internal service DNS | Kubernetes Service DNS |
| depends_on | init container, retry logic, readiness |
| healthcheck | startup/readiness/liveness probes |
| named volume | PVC, PV and provisioner |
| ports | Service, Ingress, local port-forward |
| compose up | kubectl apply |
| compose ps | kubectl get pods, deployments, services |
| compose logs | kubectl logs |
| compose exec | kubectl exec |

Official references: [Deployments](https://kubernetes.io/docs/concepts/workloads/controllers/deployment/), [StatefulSets](https://kubernetes.io/docs/concepts/workloads/controllers/statefulset/), [Services](https://kubernetes.io/docs/concepts/services-networking/service/), [Ingress](https://kubernetes.io/docs/concepts/services-networking/ingress/), [ConfigMaps](https://kubernetes.io/docs/concepts/configuration/configmap/), [Secrets](https://kubernetes.io/docs/concepts/configuration/secret/), [probes](https://kubernetes.io/docs/concepts/configuration/liveness-readiness-startup-probes/), [persistent volumes](https://kubernetes.io/docs/concepts/storage/persistent-volumes/).
