# 05 — Validation record

**Project:** Appointment Booking — Kubernetes on Minikube  
**Validation date:** December 7, 2026 (America/Toronto, EST; terminal logs may use UTC)  
**Environment:** Local Apple Silicon Mac  
**Scope:** Development and QA deployment, not production certification.

This record documents the actual interactive deployment and tests performed on December 7, 2026, rather than the original scaffold's proposed checklist. Terminal excerpts below are selected and sanitized from the session; unneeded columns and identifiers are omitted where indicated. Results are based on the operator's terminal output, browser observations, supplied screenshots and calendar file, not an independent rerun. The final manifests were inspected to confirm the final configuration.

## 1. Environment and image inventory

| Component | Version / configuration observed |
|---|---|
| Minikube | v1.39.0 |
| Profile | `local-k8s` |
| Driver | Docker (Docker Desktop on macOS) |
| Kubernetes / kubelet | v1.37.0 |
| Node architecture | ARM64 (`aarch64` / `arm64`) |
| Node OS | Debian GNU/Linux 12 (bookworm) |
| Kubernetes container runtime | containerd 2.3.4 |
| Docker Desktop | 29.10.1 (recorded in the earlier local environment setup; not re-queried during final validation) |
| Traefik | v3.8.0; Helm chart 43.1.0, recorded during addon installation |
| IngressClass | `traefik`, default; controller `traefik.io/ingress-controller` |
| Metrics-server | v0.9.0 |
| PostgreSQL | 18.6 |
| Django | 6.1.3 (backend startup log) |
| Python | 3.13.18 (HTTP response server header) |
| Nginx | 1.31.10 (frontend HTTP response) |
| StorageClass | `standard`, Minikube hostPath provisioner |
| Namespace | `appointment-booking` |

| Workload | Image tag used | Notes |
|---|---|---|
| Backend | `huachenlihx/appointment_booking-backend:1.0.0` | Django / DRF, JWT authentication |
| Frontend, final | `huachenlihx/appointment_booking-frontend:1.0.0-k8s-ingress` | Static Next.js export served by Nginx; same-origin API |
| Frontend, earlier revision | `huachenlihx/appointment_booking-frontend:1.0.0-k8s` | Build-time API URL `http://localhost:8100`; used for rollback |
| PostgreSQL and backend init container | `postgres:18.6` | Database and `pg_isready` wait |
| Mailpit | `axllent/mailpit:latest` | Persistent SQLite mail store at `/data/mailpit.db` |

Both application images were built for Linux AMD64 and ARM64 in the project workflow; execution in this lab was on ARM64 only. Image digests and the exact Mailpit release were not captured. Tags alone are not immutable identifiers. Pin Mailpit to a verified version or digest before claiming reproducible deployments.

## 2. Final configuration validated

| Host access | Destination | Purpose |
|---|---|---|
| `localhost:3100` | Traefik Service port 80 | Customer frontend and `/api` routing |
| `localhost:8100` | Backend Service port 8000 | Optional Django Admin; required for old frontend rollback test |
| `localhost:15432` | Headless `db` Service port 5432 | Optional PostgreSQL client |
| `localhost:8055` | Mailpit Service port 8025 | Email web UI |
| `localhost:1055` | Mailpit Service port 1025 | Optional host SMTP test |

The final ConfigMap uses `http://localhost:3100` for `FRONTEND_URL`, `PUBLIC_API_URL` and `CSRF_TRUSTED_ORIGINS`. Internal database and email hosts are `db:5432` and `mailpit:1025`, respectively. The frontend image uses an empty build-time `NEXT_PUBLIC_API_BASE_URL` so browser API calls are relative to its origin. The backend runs Django's development server; TLS and production hardening are outside this lab's scope.

## 3. Deployment and readiness

**Result: PASS.** Namespace, ConfigMap, local Secret, PVCs, StatefulSet, Deployments, Services and Ingress were created in stages. Client-side and server-side dry runs were reported successful for the deployment steps. The database accepted authenticated connections, rejected an incorrect password in the internal connection test, and the backend init container waited for PostgreSQL. Django startup logs showed successful migrations and static collection (162 files). All four application Pods became Ready. No secret values are reproduced here.

Selected output from the pre-restart state (December 7):

```text
$ mk kubectl -- get all -n appointment-booking
# Selected workload rows; ages omitted
NAME                       READY   STATUS    RESTARTS
backend-64447c87d6-9p5wz   1/1     Running   0
frontend-68bd5d8d4-jrdvj   1/1     Running   0
mailpit-6679cb8697-f6ptl   1/1     Running   0
postgres-0                 1/1     Running   0

NAME                        READY
statefulset.apps/postgres   1/1
```

```text
$ mk kubectl -- get pvc -n appointment-booking
# Volume identifiers and age omitted
NAME            STATUS   CAPACITY   ACCESS MODES   STORAGECLASS
mailpit-data    Bound    1Gi        RWO            standard
postgres-data   Bound    2Gi        RWO            standard
```

PostgreSQL's volume is mounted at `/var/lib/postgresql` (PostgreSQL 18 data layout). Mailpit mounts `/data`. Both PVs have reclaim policy `Delete`; deleting claims or the cluster can destroy data. Never confuse persistent volumes with independent backups.

## 4. Ingress, routing and authentication

**Result: PASS.** Traefik was enabled and the Ingress routes `/api` to the backend and `/` to the frontend. A test with an invalid Host header returned 404. The final frontend was verified to log in through port 3100 even when direct backend port forwarding on 8100 was stopped. Customer registration, activation and login were exercised during the session. Django Admin login was also exercised earlier in the deployment.

Actual selected HTTP response headers after restart (22:41 UTC / 17:41 EST):

```text
$ curl -I http://localhost:3100/
HTTP/1.1 200 OK
Content-Type: text/html
Server: nginx/1.31.10

$ curl -i http://localhost:3100/api/health/
HTTP/1.1 200 OK
Content-Type: application/json
Server: WSGIServer/0.2 CPython/3.13.18

{"status": "ok"}
```

Browser Network panel, actual login Request URL:

```text
http://localhost:3100/api/auth/login/
```

Direct access through 8100 was also tested during rollback. A successful health response is not sufficient proof of a database-backed business operation; the ORM and appointment tests below provide stronger integration evidence.

## 5. Horizontal scaling, traffic distribution and self-healing

### 5.1 Scale up and load balance — PASS

Scaled the frontend from one to three replicas:

```bash
mk kubectl -- scale deployment/frontend --replicas=3 -n appointment-booking
mk kubectl -- rollout status deployment/frontend -n appointment-booking --timeout=180s
```

Actual ReplicaSet and EndpointSlice excerpt (22:01 UTC; ages omitted):

```text
NAME                  DESIRED   CURRENT   READY
frontend-659f8b966b   0         0         0
frontend-68bd5d8d4    3         3         3

NAME             ADDRESSTYPE   PORTS   ENDPOINTS
frontend-tf8th   IPv4          80      10.244.0.14,10.244.0.17,10.244.0.16
```

Sent 30 sequential HTTP requests with distinct `lb_test` parameters to `http://localhost:3100/`. All 30 returned HTTP 200. At 22:04:23 UTC, Nginx logs showed the following actual distribution:

```text
  10 [pod/frontend-68bd5d8d4-5jh2k/frontend]
  11 [pod/frontend-68bd5d8d4-82fc2/frontend]
   9 [pod/frontend-68bd5d8d4-pr2hm/frontend]
```

This proves traffic reached all three healthy replicas through the Ingress. It is not a throughput benchmark and does not prove a particular load-balancing algorithm.

### 5.2 Delete a frontend Pod — PASS for self-healing

Deleted `frontend-68bd5d8d4-82fc2` (IP `10.244.0.17`). The ReplicaSet created `frontend-68bd5d8d4-rgj8g` (IP `10.244.0.18`). The other two Pods remained; all three were Ready with zero container restarts. EndpointSlice updated automatically.

Selected event messages:

```text
Normal   Killing            Stopping container frontend
Normal   SuccessfulCreate   Created pod: frontend-68bd5d8d4-rgj8g
Normal   Scheduled          Successfully assigned ... to local-k8s
Normal   Started            Container started
Warning  Unhealthy          Readiness probe failed: ... connect: connection refused
```

The readiness warning was transient; the replacement became Ready. HTTP checks after recovery returned 200. The continuous 60-request test during deletion was not supplied, so uninterrupted availability is **not verified**.

### 5.3 Scale down — PASS

Scaled back to one replica. Deployment returned `READY 1/1`, `UP-TO-DATE 1`, `AVAILABLE 1`; one Service endpoint remained. Frontend and API returned HTTP 200 before and after scaling. The live replica count again matched `11-frontend-deployment.yaml`.

## 6. Deployment rollback and restoration

**Result: PASS.** This was a deliberate rollback between two known application versions, not a deliberately broken image rollout.

| Revision during session | Image suffix | Browser login API port | Outcome |
|---|---|---|---|
| 1 | `1.0.0-k8s` | 8100 | Initial deployment |
| 2 | `1.0.0-k8s-ingress` | 3100 | Ingress upgrade |
| 3 | `1.0.0-k8s` | 8100 | Rollback; login worked after port-forward recovery |
| 4 | `1.0.0-k8s-ingress` | 3100 | Restored using manifest; login URL verified |

```bash
mk kubectl -- rollout undo deployment/frontend -n appointment-booking --to-revision=1
mk kubectl -- apply -f k8s/11-frontend-deployment.yaml
```

Actual final output:

```text
deployment.apps/frontend configured
deployment "frontend" successfully rolled out
huachenlihx/appointment_booking-frontend:1.0.0-k8s-ingress

REVISION  CHANGE-CAUSE
3         <none>
4         <none>
```

Kubernetes reused existing ReplicaSets and updated their revision annotations. Rollback warned that the last-applied configuration annotation was not updated; applying the desired manifest restored alignment. The older frontend initially failed its session check because direct backend port 8100 was unavailable. A fresh port-forward resolved it; the underlying cause of the original listener conflict was not conclusively identified.

## 7. PostgreSQL backup and persistence

### 7.1 Backup — PASS for archive creation and catalog inspection

At approximately 17:25 EST, created a custom-format dump outside the repository, using `kubectl exec` and `pg_dump --format=custom` with binary stdout redirected to a Mac file. Actual file: `appointment_booking_20261207_172540.dump` (79K as displayed by `ls -lh`). `pg_restore --list` returned:

```text
; Archive created at 2026-12-07 22:25:55 UTC
; dbname: appointment_booking
; TOC Entries: 193
; Compression: gzip
; Format: CUSTOM
; Dumped from database version: 18.6
; Dumped by pg_dump version: 18.6
# Selected catalog entries (object IDs omitted)
TABLE public accounts_user appointment
TABLE DATA public accounts_user appointment
TABLE public k8s_persistence_test appointment
TABLE DATA public k8s_persistence_test appointment
```

The catalog contained table definitions/data entries, sequences, constraints and indexes. A full restore into a separate database was **not** performed; catalog readability alone is not a complete restore test. The backup predates the later appointment booking tests. Keep backups private, use `chmod 600` and keep them outside Git.

### 7.2 Delete PostgreSQL Pod — PASS

Created a dedicated test table and inserted one row before deleting only `postgres-0`. At 22:28 UTC the StatefulSet recreated it with the same name, different UID and IP. The original PVC and PV remained bound.

| Property | Before | After |
|---|---|---|
| Pod name | `postgres-0` | `postgres-0` |
| UID (shortened) | `507668cc…` | `27fcc510…` |
| IP | `10.244.0.7` | `10.244.0.21` |
| PVC/PV | `postgres-data` / `pvc-0f623a28…` | Same |
| Users | 2 | 2 |
| Appointments (at time of test) | 0 | 0 |

Actual PostgreSQL startup evidence:

```text
PostgreSQL Database directory appears to contain a database; Skipping initialization
2026-12-07 22:28:38.820 UTC [1] LOG: database system is ready to accept connections
```

Actual query after replacement (also matched the pre-deletion query):

```text
 id |                message                 |          created_at
----+----------------------------------------+-------------------------------
  1 | PostgreSQL Kubernetes persistence test | 2026-12-07 22:23:32.808217+00
(1 row)
```

Django ORM returned `Users: 2` and `Appointments: 0` without changing the backend configuration or manually restarting it. The `db` EndpointSlice updated to `10.244.0.21:5432`. This verifies the original test row, account count and database connectivity, not failover to another database replica or preservation of appointments that had not yet been created.

### 7.3 Mailpit persistence — PASS

Host SMTP and in-cluster SMTP test messages were sent successfully, followed by a Django `send_mail` integration test. After Mailpit Deployment restart, the same 1Gi PVC remained attached and the three original emails were visible in Mailpit. The later browser screenshot also showed these original messages after Minikube stop/start. Email delivery here means capture by local Mailpit, not delivery to external mailboxes.

## 8. Minikube stop/start recovery

**Result: PASS for cluster, workloads, tested data and HTTP routes.** Stopped and restarted the existing `local-k8s` profile with `mk stop` / `mk start`. No manifests were reapplied for recovery. The Docker node container was reused. All four application Pods retained their names and each had one container restart; Pod IPs changed. The backend briefly reported `Unknown` and then recovered.

Selected actual status after restart:

```text
local-k8s
host: Running
kubelet: Running
apiserver: Running
kubeconfig: Configured

NAME        STATUS   ROLES           VERSION
local-k8s   Ready    control-plane   v1.37.0
```

```text
# Selected workload rows; ages omitted
NAME                       READY   STATUS    RESTARTS   IP
backend-64447c87d6-9p5wz   1/1     Running   1          10.244.0.11
frontend-68bd5d8d4-jrdvj   1/1     Running   1          10.244.0.9
mailpit-6679cb8697-f6ptl   1/1     Running   1          10.244.0.3
postgres-0                 1/1     Running   1          10.244.0.5
```

All workload rollout checks, including Traefik, succeeded. Both PVCs remained bound to their original PVs. After re-establishing port forwards, PostgreSQL returned the same test row and timestamp, and Django returned the same two users and zero appointments. Frontend, API and Mailpit UI responded with HTTP 200. The later appointment and Mailpit tests demonstrated recovery of customer functionality and retained messages.

A startup callback attempted a Traefik Helm operation before the API endpoint was reachable and reported `connect: connection refused` for `https://localhost:8443/version`. The timing explanation is plausible, not a proven root cause. Subsequent checks showed the addon enabled, Deployment `1/1`, IngressClass present and working HTTP routing. No reinstallation was needed. The LoadBalancer's external IP remained pending, which did not affect loopback port forwarding.

## 9. Resource monitoring

**Result: PASS.** Metrics-server became Ready and `kubectl top nodes`, `top pods`, `top pods --containers` and `top pods -A` returned data. Actual node capacity and allocatable resources were 16 CPUs, 8,123,676 KiB (~7.75 GiB) memory, and 110 Pods. There was no memory, disk or PID pressure; node Ready was True. This node-reported capacity differs from the initial 4 CPU / 4096 MB start arguments; Docker cgroup limits were not subsequently verified.

Actual light-workload snapshot (approximately 17:42 EST):

```text
NAME        CPU(cores)   CPU(%)   MEMORY(bytes)   MEMORY(%)
local-k8s   196m         1%       1195Mi          15%

NAME                       CPU(cores)   MEMORY(bytes)
backend-64447c87d6-9p5wz   17m          57Mi
frontend-68bd5d8d4-jrdvj   1m           13Mi
mailpit-6679cb8697-f6ptl   1m           13Mi
postgres-0                 7m           25Mi
```

| Application container | CPU request | Memory request | Memory limit | Observed memory |
|---|---:|---:|---:|---:|
| Backend | 100m | 256Mi | 768Mi | 57Mi |
| Frontend | 50m | 32Mi | 256Mi | 13Mi |
| Mailpit | 25m | 32Mi | 256Mi | 13Mi |
| PostgreSQL | 100m | 128Mi | 512Mi | 25Mi |
| Total | 275m | 448Mi | 1792Mi | 108Mi |

Observed total application CPU was 26m. No explicit CPU limits were configured for these application containers. Node-wide requested resources were 1225m CPU and 868Mi memory; explicitly configured limits summed to 100m CPU and 2012Mi memory. Missing CPU limits do not impose a zero CPU limit.

Earlier scaling snapshots: frontend memory was 16Mi at one replica, 40Mi at three, and 16Mi after scaling back down. Node memory was 1537Mi, 1595Mi, and 1541Mi respectively. These are point-in-time measurements, not a controlled benchmark, capacity test or basis for production sizing.

## 10. Business workflow and email integration

**Result: PASS for tested operations.** Following cluster recovery, the operator configured a service and created a booking. Django ORM counts changed from 2 users / 0 appointments / 0 services to 2 users / 1 appointment / 1 service. The actual database query verified the booking and later cancellation:

```sql
SELECT id, status, start_at
FROM appointments_appointment
ORDER BY id DESC LIMIT 10;
```

```text
# After booking
 id |  status   |        start_at
----+-----------+------------------------
  1 | confirmed | 2026-12-24 20:30:00+00
(1 row)

# After cancellation
 id |  status   |        start_at
----+-----------+------------------------
  1 | cancelled | 2026-12-24 20:30:00+00
(1 row)
```

The same row remained after cancellation, demonstrating a status update rather than deletion. The appointment time corresponds to 15:30 EST on December 24. These are the actual test values, not a suggestion to book that date.

| Test | Evidence / outcome |
|---|---|
| Customer registration, activation and login | Browser observations during deployment; PASS |
| Admin login | Browser observation earlier in deployment; PASS |
| Appointment booking | ORM and SQL output; PASS |
| Appointment cancellation | SQL status transition; PASS |
| Appointment rescheduling | Operator confirmed it worked; PASS at reported functional level; no separate final SQL linkage output supplied |
| Confirmation and staff new appointment notifications | Mailpit screenshot; PASS |
| Customer and staff cancellation notifications | Mailpit screenshot; PASS |
| Mailpit retention after restart | Original three test messages visible in screenshot; PASS |
| Rescheduling email delivery | Not separately confirmed |
| Calendar file generation/download | Operator supplied `appointment.ics`; PASS for file obtained and inspected |
| Calendar import and reminder behavior in external client | Not tested |

### Sanitized calendar evidence

The supplied calendar file describes a separate confirmed General Service appointment (not the cancelled record above). Personal email, token-bearing UID, and location have been omitted from this excerpt. The actual file contained:

```ics
BEGIN:VCALENDAR
VERSION:2.0
CALSCALE:GREGORIAN
METHOD:PUBLISH
BEGIN:VEVENT
SUMMARY:General Service appointment
DTSTART:20261224T170000Z
DTEND:20261224T173000Z
STATUS:CONFIRMED
BEGIN:VALARM
ACTION:DISPLAY
TRIGGER:-P1D
END:VALARM
END:VEVENT
END:VCALENDAR
```

This is a selected excerpt, not a standalone importable calendar file. The original had a UID, DTSTAMP, description, location and alarm description. The start/end correspond to noon–12:30 EST, with a reminder one day before. No token-bearing calendar URL is included. Runtime `PUBLIC_API_URL` was verified as `http://localhost:3100`; the supplied file confirms calendar generation/download but the exact download request URL was not separately captured in the validation evidence.

## 11. Troubleshooting record

| Observation | Resolution / lesson |
|---|---|
| Host port conflict on 3100 during transition to Ingress | Identified old frontend port-forward listener, released it, forwarded Traefik instead. |
| Old frontend needed direct API access on 8100 | Rebuilt static frontend with empty API base URL for same-origin routing; updated ConfigMap public URLs and restarted backend. |
| Port 8100 already in use; curl returned empty reply during rollback | Later `lsof` showed no listener. Started a fresh backend forward; old frontend worked again. Exact original listener cause not proven. |
| Frontend readiness probe initially reported connection refused | Waited for Nginx to become ready; Pods recovered without restarts. Readiness gates traffic, unlike liveness. |
| Rollback warning about last-applied configuration | Restored intended manifest using `kubectl apply`; revision 4 and correct image confirmed. |
| Backend temporarily Unknown following Minikube restart | Waited for rollout; it recovered without manual redeployment. |
| Traefik addon startup callback could not reach API | Verified existing addon and HTTP routing after cluster became Ready; no reinstall required. |
| LoadBalancer external IP pending | Expected for this local access method; used loopback port forwarding. |

## 12. Final checklist and outstanding work

- [x] Node Ready, storage available, workload resource metrics collected.
- [x] Traefik Ready, IngressClass and both HTTP routes working.
- [x] Application images run on ARM64; recorded image tags.
- [x] Local Secret generated; `.gitignore` excludes local Secret (actual Git tracking status not independently audited).
- [x] Staged manifest dry-run and actual deployment exercised.
- [x] PostgreSQL and Mailpit PVCs Bound; original storage retained.
- [x] Backend migrations, readiness, frontend and backend Service discovery verified.
- [x] Frontend and API at port 3100; direct backend access at 8100 verified during rollback.
- [x] Admin login, customer registration, activation and login exercised.
- [x] Booking and cancellation verified in PostgreSQL; rescheduling reported working.
- [x] Mailpit confirmation and cancellation messages and retained test emails verified.
- [x] Frontend scaled 1 → 3 → 1; all 30 load-balancing requests successful.
- [x] Frontend Pod self-healing verified; original endpoint replaced.
- [x] Known-version rollback and declarative restoration verified (revision 4).
- [x] PostgreSQL Pod replacement and original test record verified.
- [x] ConfigMap URL update and backend restart verified; not a separate change-and-revert drill.
- [x] PostgreSQL backup created and catalog read successfully.
- [x] Minikube stop/start recovery and data persistence verified.
- [x] Calendar file obtained and inspected.
- [ ] Verify continuous availability during frontend Pod deletion (60-request output not supplied).
- [ ] Test deliberate failed rollout and recovery, if desired; not the same as known-version rollback.
- [ ] Complete separate database restore test and verify records.
- [ ] Capture exact Mailpit version and image digests; test AMD64 if claiming runtime compatibility.
- [ ] Verify rescheduling email, final rescheduling SQL linkage and external calendar import/reminders.
- [ ] Execute and validate reusable daily operation scripts (documented, intentionally deferred).
- [ ] Reproduce fresh installation in separate practice profile.
- [ ] Review Git tracking and repository contents for sensitive files; publish and verify GitHub push.

## 13. Publication and reproducibility notes

The public distribution excludes `k8s/02-secret.local.yaml`, database backups, scratch output and personal screenshots. Generate a fresh local Secret for each independent database. If credentials have been exposed or committed, rotate them. Sanitized excerpts are retained as historical evidence. The README and setup guides use the final 3100/8100 routing configuration. The public packaging and wrapper changes have not been deployed in a fresh cluster; the results above describe the December 7 reference run.

**Conclusion:** The local ARM64 Minikube deployment demonstrated working full-stack integration, scaling, load balancing, reconciliation, rollback, persistent storage, normal cluster restart recovery, and the tested appointment workflow on December 7, 2026. This does not establish production readiness, high availability of the single-node cluster or database, disaster recovery, performance at scale, or reproducibility on every platform.
