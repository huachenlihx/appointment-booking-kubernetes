# 04 — Learning exercises and GitHub publication

> **Before running commands in any terminal:** enter the repository root, ensure `./scripts/mk.sh` exists and is executable, and export the same `MINIKUBE_PROFILE` used for deployment (and `MINIKUBE_BIN` if required by a custom installation). See [profile setup](01-setup-and-run.md#2-select-a-minikube-profile). Commands use the full wrapper syntax; no `k`, `a` or `mk` shell function is required.

Do each task yourself. Save sanitized command outputs and screenshots only after completing them. Keep a record of what failed and how you fixed it. The supplied files are reference solutions; don't describe them as independently authored until you have actually recreated or modified them yourself and understand them.

## Exercise 1 — Recreate a Deployment and Service

Without copying the YAML, write a frontend Deployment and matching ClusterIP Service in a scratch folder. Explain selector vs template labels and Service port vs targetPort. Compare to the reference, then use server dry run and apply the corrected version. Delete one Pod using its actual name (`./scripts/mk.sh kubectl -- -n appointment-booking get pods -l app=frontend`, then `./scripts/mk.sh kubectl -- -n appointment-booking delete pod POD_NAME`). Observe the replacement and check HTTP. Do not delete the Deployment. Confirm the replacement has a different Pod name; restart forwarding if needed.

## Exercise 2 — Scale and inspect

```bash
./scripts/mk.sh kubectl -- -n appointment-booking scale deployment/frontend --replicas=2
./scripts/mk.sh kubectl -- -n appointment-booking rollout status deployment/frontend --timeout=180s
./scripts/mk.sh kubectl -- -n appointment-booking get pods -l app=frontend -o wide
./scripts/mk.sh kubectl -- -n appointment-booking get endpointslices -l kubernetes.io/service-name=frontend
./scripts/mk.sh kubectl -- -n appointment-booking scale deployment/frontend --replicas=1
./scripts/mk.sh kubectl -- -n appointment-booking rollout status deployment/frontend --timeout=180s
```

Explain why only frontend is scaled. A kubectl Service forward connects to one selected Pod; it does not demonstrate load balancing. Traefik can use the ready endpoints; observe both EndpointSlice entries while two are Ready. The reference validation measured 30 requests distributed 10/11/9; reproduce this using the main tutorial.

## Exercise 3 — Rolling update and rollback

Use only the frontend, which is stateless. Simulate a broken release by specifying an intentionally nonexistent local image tag. Existing Ready Pods should remain available with the default RollingUpdate behavior, subject to cluster health/capacity.

```bash
./scripts/mk.sh kubectl -- -n appointment-booking rollout history deployment/frontend
./scripts/mk.sh kubectl -- -n appointment-booking set image deployment/frontend frontend=huachenlihx/appointment_booking-frontend:invalid-learning-tag
./scripts/mk.sh kubectl -- -n appointment-booking rollout status deployment/frontend --timeout=45s
# Expected timeout; inspect rather than treating it as success.
./scripts/mk.sh kubectl -- -n appointment-booking get pods -l app=frontend
./scripts/mk.sh kubectl -- -n appointment-booking describe deployment frontend
./scripts/mk.sh kubectl -- -n appointment-booking rollout undo deployment/frontend
./scripts/mk.sh kubectl -- -n appointment-booking rollout status deployment/frontend --timeout=180s
./scripts/mk.sh kubectl -- -n appointment-booking get pods -l app=frontend
./scripts/mk.sh kubectl -- -n appointment-booking apply -f k8s/11-frontend-deployment.yaml
```

Verify the final `1.0.0-k8s-ingress` image and browser availability afterward. This simulates a failed rollout and rollback, not deploying a new valid release. To test a successful image upgrade, publish a real new frontend tag with the compatible API URL and architecture, pull/load it, update the manifest, apply and validate. A `rollout restart` recreates Pods without changing the image tag.

## Exercise 4 — ConfigMap behavior

Change only a harmless non-secret value, for example `SITE_NAME`, in a local copy of `01-configmap.yaml`. Apply the edited file and check that the existing backend Pod retains the previous environment until restarted. Use `./scripts/mk.sh kubectl -- -n appointment-booking exec deployment/backend -- printenv SITE_NAME` (do not dump the whole environment). Run `./scripts/mk.sh kubectl -- -n appointment-booking rollout restart deployment/backend` and wait. Verify changed value, restore the original ConfigMap and restart again. Expect downtime with Recreate; this is intentional. Restart backend port-forward if needed.

## Exercise 5 — Persistence

Create a synthetic booking, take a note of its ID privately, create and inspect a database backup, then restart PostgreSQL with `./scripts/mk.sh kubectl -- -n appointment-booking delete pod postgres-0`. Wait `./scripts/mk.sh kubectl -- -n appointment-booking rollout status statefulset/postgres --timeout=300s` and verify `./scripts/mk.sh kubectl -- -n appointment-booking get pvc`. After the database and backend recover, confirm the booking remains. Restart Mailpit (`./scripts/mk.sh kubectl -- -n appointment-booking rollout restart deployment/mailpit`) and check a previously received local message still exists. Neither test is a backup or high availability test.

## Exercise 6 — Ingress

Explain `IngressClass`, controller, host, Prefix path and destination port. Test frontend `/` and backend `/api/health/` via the Traefik forward. Compare direct API health. Inspect an intentionally incorrect host request (no changes required). Explain why the historical image used port 8100 and why the final same-origin image no longer requires it.

## Exercise 7 — Optional real Job

The main backend image already runs migrations at startup. Do not run separate migration Jobs concurrently. If you want a new practice resource, create an independent Job using an image you already own (`huachenlihx/hello-ts:1.0.0`, load it first if necessary). Set `apiVersion: batch/v1`, `kind: Job`, a Pod template with `restartPolicy: Never`, and `backoffLimit: 1`. Apply it, wait for completion and read logs, then delete only that Job. This exercise is optional and not a dependency of the booking app.

## Publish to GitHub after validation

Suggested public repo name: `appointment-booking-kubernetes`. Create an empty repo manually on GitHub (no initial README, license or gitignore unless you plan to merge). Do not claim it has been published before the push succeeds. The kit includes only deployment files and documentation, not private source. Public users still need authorized access to private images, if applicable.

```bash
# Run from the repository root.
git init -b main
git check-ignore k8s/02-secret.local.yaml
git status --short --ignored
# Explicitly stage public files only.
git add README.md .gitignore mk.example.sh DAILY_OPERATIONS.md KUBERNETES_TUTORIAL.md scripts docs templates k8s/00-namespace.yaml k8s/01-configmap.yaml k8s/0[3-9]-*.yaml k8s/1[0-3]-*.yaml
git diff --cached --name-only
git diff --cached --check
# Inspect staged content locally for credentials before committing.
git diff --cached
git commit -m "Add Minikube deployment manifests for appointment booking"
git remote add origin https://github.com/huachenlihx/appointment-booking-kubernetes.git
git push -u origin main
```

Check staged files do not contain real secrets, tokens, passwords, customer details or screenshots with private information. If a secret was previously committed, `.gitignore` alone cannot remove history; rotate exposed credentials. Review README and update deployment status based on actual results. Replace `latest` Mailpit with a verified tag/digest for a reproducible published release. Add actual sanitized screenshots and an architecture diagram only when available. No license is selected here; choose one only if you want to grant reuse rights for your files.

## Interview talking points (after completion)

- What differs between Docker Compose and Kubernetes? Why is an Ingress controller needed?
- Explain Pod labels and Service selectors, ClusterIP vs headless Service, and PVC retention.
- How did you diagnose an image pull or unhealthy Pod? How did you check readiness and logs?
- Why do you keep PostgreSQL and the migration-running backend single-replica in this lab?
- How did you prevent credentials from entering GitHub? Why isn't Base64 encryption?
- Why does the final static Next.js image use a relative API URL?

Possible resume bullet **only after you personally complete and verify it**: Deployed a multi-service Next.js/TypeScript, Django REST, PostgreSQL and Mailpit application to a self-managed Minikube cluster; configured Kubernetes Deployments, Services, ConfigMaps, Secrets, StatefulSet, PVCs and Ingress and validated service connectivity and persistence. Add scaling and rollback only once actually tested; mention authored manifests only if you personally wrote/recreated them. Link the public repository only after it exists.
