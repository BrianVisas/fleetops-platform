# GitOps

What Argo CD runs on the local cluster (ADR-0010). After a one-time
`make gitops-bootstrap`, everything on the cluster comes from this directory on
`main`, and a change to it is a pull request.

| Path | What it is |
|------|------------|
| `root.yaml` | the root application, applied once by `gitops-bootstrap.sh`; it syncs `apps/` |
| `apps/projects.yaml` | the `platform` and `fleetops` AppProjects: what each kind of application may change |
| `apps/argocd.yaml` | Argo CD, managing its own release |
| `apps/envoy-gateway.yaml`, `apps/cloudnative-pg.yaml` | the platform charts, the same releases `cluster-up.sh` installs |
| `apps/platform-config.yaml` | `infra/local/gateway.yaml` and `infra/local/namespaces.yaml` |
| `apps/fleetops.yaml` | ApplicationSets: one application per environment and component, and one for the environment's smoke test (ADR-0012) |
| `argocd/values.yaml` | the Argo CD chart's values, used by the bootstrap and by `apps/argocd.yaml` |
| `envs/<env>/values.yaml` | what every service in that environment gets: hostname, pull secret. `dev` runs on the local cluster; `staging` is recorded here and runs from Phase 6 (EL-033) |
| `envs/<env>/images/<service>.yaml` | the image that service runs there, as a commit tag and a digest (ADR-0011) |
| `pin-images.sh` | writes an environment's image files for a commit tag, with the digests from GHCR; `release.yml` runs it for `dev` after every merge |
| `promote.sh` | `make promote FROM=dev TO=staging`: the pull request that copies `dev`'s image files to `staging` |
| `check-images.sh` | CI: every service is pinned by digest, and an environment's images come from one commit |
| `check-versions.sh` | CI: the platform versions here match `infra/local/versions.env` |

## Sync order

The root application applies `apps/` in waves, and each wave waits for the one
before to be healthy:

| Wave | Applications |
|------|--------------|
| -2 | the AppProjects |
| -1 | `argocd` |
| 0 | `envoy-gateway`, `cloudnative-pg` |
| 1 | `platform-config` |
| 2 | `fleetops-<env>-postgres`, `fleetops-<env>-<service>` |
| 3 | `fleetops-<env>-smoke`, the smoke test, after the services |

## Common changes

- **A new version in `dev`:** merge to `main`. Once CI has published the
  images, its `deploy to dev` job pins `envs/dev/images` to them and commits
  `chore(dev): deploy sha-<commit>`; Argo CD syncs within three minutes.
  The deploy is done when `fleetops-dev-smoke`'s last operation is
  `Succeeded`: its PostSync Job waited for the rollout and then tested the
  environment (ADR-0012). `make gitops-status` shows it in the OPERATION
  column, and `kubectl logs -n fleetops-dev job/fleetops-smoke` the log of the
  last run.
- **Promote to `staging`:** `make promote FROM=dev TO=staging` on an
  up-to-date `main`, then review and merge the pull request it opens.
- **Roll back:** revert the commit that moved the environment
  (`git revert <commit>`, as a pull request). For `dev`, the next merge to
  `main` moves it forward again.
- **Repair an environment by hand:** `deploy/gitops/pin-images.sh <env>
  sha-<commit>` writes its image files from GHCR, using the read token in
  `~/.config/fleetops`; commit the result as a pull request.
- **Add a service to an environment:** an element in the `fleetops-services`
  list in `apps/fleetops.yaml`.
- **Upgrade a platform chart:** the version in `infra/local/versions.env` and in
  the application, together; `check-versions.sh` fails CI otherwise.

## Looking at it

```bash
make gitops-status
```

`docs/RUNBOOK.md` has what to do when something there is not `Synced`,
`Healthy` and `Succeeded`.

The UI is at http://argocd.fleetops.localhost:8000, user `admin`; the
bootstrap prints how to read the password.
