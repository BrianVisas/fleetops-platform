# Runbook

How to run FleetOps on the local cluster: bring it up, deploy, promote, roll
back, and what to do when something fails. Every command runs from the root of
the repository. The why behind each part is in the ADRs named next to it; what
went wrong on the way is in `docs/engineering-log.md`.

## What runs where

| Environment | Where | How it changes | URL |
|-------------|-------|----------------|-----|
| `dev` | the kind cluster on the Mac, run by Argo CD | every merge to `main`, by CI (ADR-0011) | http://dev.fleetops.localhost:8000 |
| `staging` | in git only, `deploy/gitops/envs/staging`; a cluster of its own in Phase 6 (EL-033) | promotion pull requests | none yet |
| Argo CD | the same cluster, namespace `argocd` | pull requests to `deploy/gitops/argocd` | http://argocd.fleetops.localhost:8000 |

Argo CD's user is `admin`; the password is in the cluster:

```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
```

## Is everything fine?

```bash
make gitops-status
```

Healthy is every application `Synced`, `Healthy`, with its last OPERATION
`Succeeded`, 11 of them. `fleetops-dev-smoke`'s OPERATION is the one that says
whether the running version works: its sync ends with the smoke test (ADR-0012).
`Failed` there, while everything is `Synced` and `Healthy`, is a failed smoke
test; see "The smoke test failed" below.

## Bring a cluster up

Once per Mac, Colima gets 4 CPUs and 5 GiB (EL-028), and the Compose stack must
be stopped while the cluster runs, since the two do not fit in 8 GiB together:

```bash
colima stop && colima start --cpu 4 --memory 5
make down
```

Then, for a new cluster:

```bash
caffeinate -i sh -c 'make cluster-up && make gitops-bootstrap'
```

`make gitops-bootstrap` installs Argo CD, puts the two credentials into the
cluster (see "Credentials"), applies the root application, and waits until the
11 applications are synced and healthy, dev's first smoke test has passed, and
dev and Argo CD answer through the gateway. On 2026-12-13 that took about
7 minutes from an empty cluster.

The same three commands rebuild the cluster from git at any time:
`make cluster-down` first. Nothing in the cluster needs to be kept: the
database of `dev` holds test data only.

After the Mac slept or restarted, Colima may be stopped. `kubectl` then answers
"connection refused":

```bash
colima status || colima start
make gitops-status
```

The cluster comes back with Colima; give it a few minutes before reading the
status.

## Deploy to dev

Merge to `main`. Nothing else is needed:

1. CI builds, tests and publishes the images of the merge commit.
2. Its `deploy to dev` job pins `envs/dev/images/*.yaml` to them by digest
   and commits `chore(dev): deploy sha-<commit>` (ADR-0011).
3. Argo CD notices within three minutes and syncs every application of dev.
4. `fleetops-dev-smoke` runs its Job: it waits until every service runs the
   new images and has finished rolling out, then runs the `@smoke` scenarios.

To follow it:

```bash
git pull --ff-only && git --no-pager log --oneline -2       # the deploy commit
make gitops-status
kubectl logs -n fleetops-dev job/fleetops-smoke | head -5   # what it waited for
kubectl logs -n fleetops-dev job/fleetops-smoke | tail -2   # the verdict
```

The deploy is done when the Job's log ends in `SMOKE TEST PASSED` for the new
tag. On 2026-12-12 (#81) the Job started while the services still ran the old
images, waited 1 minute 47 seconds for their rollout, and then passed.

## Promote to staging

On `main`, up to date and clean:

```bash
make promote FROM=dev TO=staging
TAG=$(sed -n 's/^  tag: //p' deploy/gitops/envs/dev/images/fleet-api.yaml)
sleep 20; caffeinate -i gh pr checks "promote/staging-$TAG" --watch &&
  gh pr merge "promote/staging-$TAG" --squash --delete-branch --body "" && git pull --ff-only
```

`make promote` copies dev's image files, digests and all, and opens a pull
request listing each image and the commits it brings. `promote.sh` switches
back to `main` afterwards, so its pull request is named by its branch.

Promote what dev has run: a promotion of a deploy whose smoke test has not
passed in dev skips the only test of that deploy as deployed.

## Roll back

A rollback is a revert in git, as a pull request (ADR-0011).

**staging:** revert the promotion.

```bash
PROMO=$(git log --format=%h --grep="chore(staging): promote sha-<tag>" -1)
git switch -c revert/staging-sha-<tag> && git revert --no-edit "$PROMO"
git push -u origin revert/staging-sha-<tag>
gh pr create --title "revert: chore(staging): promote sha-<tag> from dev" --body "Why it is rolled back."
```

Drilled on 2026-12-13: #84 promoted `sha-ae36378`, #85 reverted it, and staging
was back on `sha-b74456e`.

A revert only works between deploys with the same image files. Reverting the
promotion that first added `smoke.yaml` (#79) would remove that file, and
`check-images.sh` fails such a pull request, as it should. To go back further
than one promotion, pin the older images instead:

```bash
git switch -c rollback/staging-sha-<old> &&
deploy/gitops/pin-images.sh staging sha-<old>    # reads the digests from GHCR
```

then commit and open the pull request as above.

**dev:** dev follows `main`, so the next merge moves it forward again. To
fix dev, revert the change that broke it on `main`, as a pull request; its
merge deploys the result like any other. Reverting only the
`chore(dev): deploy` commit holds until the next merge and is the wrong tool
for anything but minutes.

## When something fails

Read the failure before changing anything. A rerun is for causes outside the
repository, once (EL-037); never retry harder against a rate limit.

### The smoke test failed

`fleetops-dev-smoke` shows OPERATION `Failed`. The log of the last run stays
until the next one:

```bash
kubectl logs -n fleetops-dev job/fleetops-smoke
```

It ends with `SMOKE TEST FAILED in <step>`:

| Step | Means | Look at |
|------|-------|---------|
| `wait_for_rollout` | after 10 minutes, a service still ran other images or had not finished rolling out | the lines it printed per service; `kubectl get pods -n fleetops-dev`; the other applications in `make gitops-status` |
| `check_dashboard` | web-ui does not serve the page, or its nginx cannot reach fleet-api | `kubectl logs -n fleetops-dev deploy/web-ui`; fleet-api's pods |
| `run_scenarios` | a scenario failed against the running system | the failed scenario and its last request and response, printed above the verdict |

The smoke test does not retry and does not roll back. Fix forward with a pull
request, or roll back as above; either is a new deploy and runs the smoke test
again. To rerun it on the same deploy, press Sync on `fleetops-dev-smoke` in
the Argo CD UI.

### An application is `Unknown`, `OutOfSync` or `Degraded`

```bash
kubectl get application <name> -n argocd -o jsonpath='{.status.conditions}'; echo
kubectl get pods -n argocd
```

- **Many applications `Unknown` at once:** Argo CD cannot render. Check the
  repo server: if it restarts, the node is probably out of CPU (EL-036, see
  "The node is overloaded").
- **A render error `image.digest is not set`:** the service has no image file
  in `envs/<env>/images`, or its application does not read it. By design it
  fails instead of running the chart's default release (EL-036).
- **`OutOfSync` that stays:** something in the cluster was changed by hand.
  Self-heal undoes it at the next sync; if not, the condition says why.

### A pod does not start

```bash
kubectl get pods -n fleetops-dev
kubectl describe pod <pod> -n fleetops-dev | tail -20
kubectl logs <pod> -n fleetops-dev --previous
```

- **`ImagePullBackOff`:** the node cannot read GHCR. The usual cause is the
  GHCR token: expired, revoked or with the wrong scope. See "Credentials".
- **`CrashLoopBackOff` in fleet-api:** its log says why: no database, or a
  Flyway migration. `kubectl get cluster.postgresql.cnpg.io -n fleetops-dev`
  shows the database.
- **Restarts with probe failures in the events:** a slow start on a busy node;
  see the next section.

### The node is overloaded

```bash
docker stats --no-stream --format '{{.Name}} {{.CPUPerc}} {{.MemUsage}}' | grep control
memory_pressure | tail -1
kubectl get pods -A --sort-by='.status.containerStatuses[0].restartCount' | tail -6
```

The node has 4 CPUs and 4.8 GiB. A deploy rolls all four services at once and
peaks near 400% CPU for under a minute (EL-036); that is normal. It is a
problem when it stays there, or when the control plane (kube-scheduler,
kube-controller-manager) and Argo CD's repo server keep restarting:

- Stop the Compose stack (`make down`) and anything else using Docker.
- Memory: the Mac swapping or the node above 4 GiB means too much runs at once
  (EL-028, EL-033).
- If it does not settle, rebuild from git; it takes about 7 minutes.

### `deploy to dev` failed

The CI job after the images are published. Its log says which step:

- **`Pin dev to this commit's images`:** GHCR did not answer or has no image
  for the commit. Read the curl error above the message.
- **`Commit and push`:** `main` moved three times while it tried to push. Rerun
  the job once.

dev stays on its last deploy meanwhile; nothing is half-deployed.

### CI is red

Read the failed step's log first (`gh run view <id> --log-failed`). The nightly
run opens the issue "Nightly CI is failing" when it fails (EL-034).
`docs/TEST_STRATEGY.md` has what each check proves.

## Credentials

Two, outside git, in `~/.config/fleetops` and in the cluster
(`make gitops-bootstrap` puts them there):

| File | What it is | Renew |
|------|------------|-------|
| `argocd-deploy-key` | an SSH key Argo CD reads this repository with, added as a read-only deploy key | delete the file and its deploy key on GitHub, then `make gitops-bootstrap` |
| `ghcr-read-token` | a classic GitHub token with only `read:packages`, for pulling images | below |

Renewing the GHCR token, before it expires:

1. Create a classic token with only `read:packages`:
   https://github.com/settings/tokens/new?scopes=read:packages&description=fleetops-ghcr-pull
2. Save it at a hidden prompt, so it never lands in the shell history or in the
   file by mistake (EL-032):

   ```bash
   (umask 077; printf 'GHCR token: '; read -rs t; printf '%s' "$t" > ~/.config/fleetops/ghcr-read-token; echo)
   ```

3. `make gitops-bootstrap`. It checks the token's scope, replaces the pull
   secret in the cluster, and changes nothing else.
4. Delete the old token on GitHub.

## Release a version

At the end of a phase, release-please's pull request holds the changelog since
the last version. It never has checks (`docs/WORKFLOW.md`, step 6):

```bash
gh pr diff <number> --name-only     # CHANGELOG.md and .release-please-manifest.json only
gh pr merge <number> --squash --delete-branch --body "" && git pull --ff-only
RUN=$(gh run list --workflow ci.yml --branch main --event push -L 1 --json databaseId -q '.[0].databaseId')
caffeinate -i gh run watch "$RUN" --exit-status > /dev/null && gh release view v<version>
```

The run on `main` tests the merge like any other, and only then creates the tag,
the GitHub release, and the images tagged with the version. v0.4.0 went out
this way on 2026-12-13.

## Repository settings

`main` has a ruleset: no deletion, no force-push (`infra/github`). After a
change to `infra/github/ruleset-*.json`, apply it with `make github-rulesets`.

Merges are squash-only and wait for the checks:

```bash
sleep 20; gh pr checks <number> --watch && gh pr merge <number> --squash --delete-branch --body ""
```
