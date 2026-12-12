# Acceptance tests

Black-box tests of the whole system, written from the customer's side. They run
against a stack that is already up (Compose locally and in CI, the kind cluster
from Phase 4) and talk to it only over HTTP. Nothing here imports service code.

Every scenario is tagged with the customer issue it proves (`@issue-1`), so each
issue can be traced to the tests that cover it.

## Three suites, one specification

The same scenarios run in three tools (ADR-0006):

| Suite | Language | Scenarios written in | HTTP client |
|-------|----------|----------------------|-------------|
| `cucumber/` | Java 25 runtime (Java 21 bytecode) | `features/*.feature` (Gherkin) | REST Assured |
| `pytest-bdd/` | Python 3 | the same `features/*.feature` | requests |
| `robot/` | Robot Framework | `*.robot` (keyword-driven Given/When/Then) | RequestsLibrary |

Cucumber and pytest-bdd read the same feature files: the Gherkin is the
specification, and each suite only supplies the glue code behind it. Robot
Framework has its own syntax, so its tests repeat the scenarios with the same
names and tags.

The three were scored against criteria fixed before the results; the scores,
the decision and the rules that keep the suites in step are in ADR-0006.

## Traceability

`check_traceability.py` runs in CI next to the suites. It reads the customer
issues from GitHub, the scenarios from `features/` and `robot/`, and the
browser tests of the Playwright suites in `tests/e2e`, prints a matrix of
issue against tests to the job summary, and fails when:

- a customer issue is not covered and is not listed in
  `coverage-exceptions.txt` with a reason. An issue is covered by the
  acceptance suites (a Gherkin scenario and a Robot test) or by the browser
  suites (a test in TypeScript and in Java, ADR-0007);
- an issue in that list is covered now (the list only ever shrinks);
- a test is tagged with an issue that is not a customer issue, or with none;
- a scenario exists in the Gherkin files but not in Robot, or the other way round;
- a test is missing from one of the Playwright suites.

The check reads the issues live, but the exceptions from the commit it runs on.
So a new customer issue turns every pull request red until its tests or its
exception line reach `main`. Open a customer issue only when the pull request
that adds its tests or its exception line is ready, and merge that pull request
next (EL-022).

To run it locally:

```bash
gh api "repos/BrianVisas/fleetops-platform/issues?labels=customer&state=all" > /tmp/issues.json
python3 tests/acceptance/check_traceability.py --issues /tmp/issues.json
```

## Adding a scenario

1. Write it in Gherkin, in the feature file for its issue, under that issue's
   `@issue-N` tag.
2. Add any new steps to the Cucumber step classes and to the pytest-bdd test
   module for that feature. Steps used by several features live in one place
   per suite:

   | Suite | Shared steps |
   |-------|--------------|
   | Cucumber | `VehicleSteps`, `RolloutSteps` (state shared through `World`) |
   | pytest-bdd | `conftest.py`, `rollout_steps.py` |
   | Robot | `common_steps.resource`, `rollout_steps.resource` |

3. Add a Robot test with exactly the same name to the matching `.robot` file.
4. If the issue was in `coverage-exceptions.txt`, remove it.

A failing step prints the full request and response in all three reports.

## The smoke test

A few scenarios also carry `@smoke`. After every Argo CD sync, an environment
runs them against itself, from inside the cluster, with the pytest-bdd suite
packaged as an image (ADR-0012):

- `Dockerfile` builds that image from this directory: `features/`,
  `pytest-bdd/` and `smoke/`.
- `smoke/smoke.py` waits until every deployment runs the expected images and
  has finished rolling out, checks that the dashboard loads and proxies the
  API, and then runs `pytest -m smoke`.
- `deploy/charts/fleetops-smoke` runs it as a Job.

Keep `@smoke` to a handful of scenarios that touch every service and the
database: the smoke test should be broad and shallow, and the full suites run
in CI. Cucumber and Robot ignore the tag.

To run the smoke scenarios locally against a running stack:

```bash
tests/acceptance/pytest-bdd/run.sh -m smoke
```

## Running locally

Start the stack first, from the repository root:

```bash
make up
```

Then run any suite. Each one writes its reports to `reports/` in its own
directory:

```bash
tests/acceptance/cucumber/run.sh
tests/acceptance/pytest-bdd/run.sh
tests/acceptance/robot/run.sh
```

`FLEET_API_URL` and `TELEMETRY_URL` point the suites at another fleet-api and
telemetry-ingest (defaults `http://localhost:8080` and `http://localhost:8081`).

The scenarios do not reset the database. Each one creates its own vehicles with
random VINs and model names, so they can run in any order, against a database
that already holds data, and more than once.
