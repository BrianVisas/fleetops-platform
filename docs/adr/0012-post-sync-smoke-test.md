# ADR-0012: A smoke test runs in each environment after every sync

- Status: accepted
- Date: 2026-12-11

## Context

Since ADR-0011, every merge to `main` ends with new images in `dev`, and Argo
CD reports each service as Synced and Healthy. Healthy means the probes pass:
the process is up and answers `/healthz`. It does not mean the system works. A
service can be healthy while it cannot reach the database, while nginx proxies
`/api` to nowhere, or while two services disagree about an API. EL-036 showed
an even plainer case: `dev` ran Phase 3's images, and every service was
Healthy.

Phase 4's goal asks for the new version running in `dev` "proven by a smoke
test". The acceptance suites already prove the system from the outside (ADR-0006),
but only in CI, against Compose and a kind cluster that exist for one run.
Nothing tests the environment that is actually running.

What the smoke test needs:

- it runs where the system runs, inside the environment, after every change;
- it fails the deployment visibly when it fails;
- it tests the version that was just deployed, not a mix of old and new;
- it reuses the acceptance scenarios instead of being a second test suite.

## Options considered

1. **A step in CI after the deploy commit.** CI cannot reach the laptop's
   cluster (ADR-0010: nothing on GitHub reaches the laptop), and it would test
   the environment from outside its network.
2. **A PostSync hook in each service's application.** Argo CD runs it after
   that one application is synced and healthy. Each service is its own
   application, so the hook of the first service to finish would test while
   the others are still rolling, and it would run four times per deploy.
3. **One application per environment for the smoke test, whose Job waits for
   the rollout before it tests.** The Job is a PostSync hook of its own
   application. It first waits until every deployment in the namespace runs
   the expected image and has finished rolling out, then tests.
4. **Merge the services into one application per environment**, so that one
   PostSync hook runs after all of them. This needs an umbrella chart and
   changes how every service is deployed, which is a large change for one
   test, and it would make every service's sync wait for every other.

## Decision

Option 3.

- **The image:** `fleetops-smoke`, built from `tests/acceptance` like a
  service image and published with them (ADR-0009). It holds the pytest-bdd
  suite, the shared feature files and `smoke/smoke.py`.
- **What it tests**, in order, and the first failure ends the run:
  1. every deployment runs the expected tag and has finished its rollout:
     no old pods left, all replicas updated, ready and available;
  2. the dashboard loads, and its nginx proxies `/api` to fleet-api;
  3. the acceptance scenarios tagged `@smoke`. These are registering and
     reading a vehicle (fleet-api and the database) and a vehicle sending a
     reading (telemetry-ingest). They are few on purpose: the smoke test is
     broad and shallow, and the full suites run in CI.
- **The chart:** `deploy/charts/fleetops-smoke`. The Job is a PostSync hook
  with `BeforeHookCreation`, so the last run and its log stay until the next
  one. It has no retries, in line with the no-retry rule in
  `docs/TEST_STRATEGY.md`. Its service account may only `get` deployments in
  its own namespace.
- **The trigger:** Argo CD leaves hook resources out of its comparison, so an
  application that holds only a hook never goes out of sync and never runs it.
  The chart therefore also holds a ConfigMap with the expected tag and the
  image. It changes with every deploy, so every deploy syncs the application
  and runs the hook.
- **The image is pinned like the services'** (ADR-0011): `pin-images.sh`
  writes `envs/<env>/images/smoke.yaml`, and `make promote` copies it.
- **CI runs the same image and chart on kind** for every pull request: once
  against the images the services run, where it must pass, and once against
  a tag that no service runs, where it must fail.

It lands in two pull requests, by the rule in `docs/WORKFLOW.md`. The first
builds and publishes the image and tests it in CI. Its merge is the first one
whose `deploy to dev` pins `smoke.yaml`, because only then does the image
exist. The second adds the Argo CD application and makes the image file
required.

## Consequences

- A deploy to `dev` is finished when the smoke application's sync has
  succeeded, not when the services are Healthy. A failed smoke test shows as
  a failed sync of `fleetops-<env>-smoke`.
- Each run creates a few vehicles and readings with random names in the
  environment's database, as the acceptance scenarios already do. That is
  acceptable in `dev` and `staging`; `prod` (Phase 6) needs a decision on test
  data before the smoke test runs there.
- The smoke test does not roll anything back. Rolling back stays a revert in
  git (ADR-0011), done by a person who has read the failure.
- The image is one more build per commit, of about a minute, and one more
  scan.
