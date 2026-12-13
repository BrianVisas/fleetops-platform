# Phase 5 — Contract and performance tests

Goal: two kinds of test the suites from Phase 3 cannot give. **Contract
tests** prove, at each API boundary, that a provider still gives its consumers
what they use, without starting the whole system. A **load test** proves
customer issue #7: the system keeps up with the whole fleet reporting at once.
Release `v0.5.0`.

## The boundaries

Three places where one FleetOps component calls another over HTTP:

| Consumer | Provider | What the consumer uses |
|----------|----------|------------------------|
| web-ui (JavaScript, in the browser) | fleet-api (Java) | the vehicle, release and rollout endpoints the dashboard calls |
| vehicle-sim (Go) | fleet-api | the endpoints the simulator calls, such as polling for an update and reporting its result |
| vehicle-sim | telemetry-ingest (Go) | sending readings |

The acceptance and browser suites already cross all three, but only with
everything running, and a failure there says that something broke, not which
side of which boundary. A contract test fails in the provider's own build, and
names the consumer and the interaction it broke.

## Work packages

| # | Branch | Delivers |
|---|--------|----------|
| 1 | `docs/1-phase5-plan` | this plan; Phase 4's leftovers: the v0.4.0 tick, the release pull request's exception written down, `make gitops-status` for OCI revisions |
| 2 | `test/2-contract-bakeoff` | both contract approaches on one boundary, vehicle-sim → fleet-api, each with a deliberately broken provider change it must catch; scored against the criteria below; ADR-0014 |
| 3 | `test/3-contracts` | the chosen approach on all three boundaries, run on every pull request |
| 4 | `test/4-load-test` | a k6 script for #7, run against the Compose stack in CI on a schedule and on demand; ADR-0015 on where and when it runs; #7 leaves `coverage-exceptions.txt` |
| 5 | `fix/5-load-findings` | whatever the load test finds, each fix with an EL entry and a load test run that shows it |
| 6 | `docs/6-phase5-done` | TEST_STRATEGY.md with the two new layers, the runbook, the release of `v0.5.0` |

## Decisions to make on the way

- **How contracts are tested (ADR-0014, package 2): by a bake-off.** Two
  candidates, both free:
  - **Pact**, consumer-driven: each consumer's tests record the requests it
    makes and the responses it relies on, as a pact file; the provider's build
    replays them against itself. No broker is needed (PactFlow is paid; a
    self-hosted broker is one more server): in this monorepo the consumer job
    hands the pact file to the provider job as an artifact of the same run.
    *Changed in package 2:* the plan was to commit the pact files, but a
    committed copy can fall behind the consumer code that produces it, and
    then the provider is checked against a contract nobody makes any more.
  - **OpenAPI**, provider-driven: fleet-api publishes its API as an OpenAPI
    document generated from the code (springdoc); Schemathesis tests the running
    API against it, and each consumer's requests are validated against the same
    document.

  Scored, as in Phase 3, against criteria fixed before the first run:

  1. **It catches the planted breaks**: a renamed field in a response that
     vehicle-sim reads, a changed status code that it checks, and a new
     required field in a request it sends. Each must turn the provider's build
     red. *Changed in package 2:* the breaks are mutant scripts in
     `tests/contracts/mutants`, applied one per CI job, instead of one branch
     each: both candidates run against the same mutants, and every later
     change to the contract tests is checked against them again.
  2. **It does not flag what no consumer uses.** A new optional field, or a
     change to an endpoint no consumer calls, must stay green.
  3. **The failure says who and what:** the consumer, the request, and the
     difference, readable without opening a debugger.
  4. **Cost in the repository:** lines of test code and configuration per
     boundary, and how much of it each new interaction adds.
  5. **CI time** added to a pull request.
  6. **Fit with the languages here:** Go, Java and browser JavaScript.
  7. **Where it is used:** how often the job market asks for it, by a count of
     postings, done once and written into the ADR.

  Criteria 1 and 2 are pass or fail; the others decide between two that pass.
  The ADR may keep both if they prove different things.
- **Where the load test runs (ADR-0015, package 4).** #7 asks for 500 requests
  a second for 10 minutes. The Mac's cluster is the wrong place: the node has
  4 CPUs, a deploy already takes it to its limit (EL-036), and the load
  generator would share the machine with what it measures. A GitHub runner
  with the Compose stack has the same problem on a smaller scale, but every
  run is the same machine, which makes runs comparable. Decided on numbers
  from both, with the generator's own CPU recorded next to the result.
- **When the load test runs.** Ten minutes plus the stack is too long for every
  pull request. Nightly and on demand are the candidates, with an issue opened
  when it fails, the way the nightly CI does (EL-034).

## Constraints

- **#7's numbers are the customer's**, not ours to tune: p95 ingest latency
  under 200 ms, errors under 1 %, and every reading sent is stored. A run that
  misses one is a finding for package 5, not a reason to change the threshold.
- **Free tools only**, and nothing that needs a server of its own.
- **Load test data stays apart:** its vehicles carry a model name of their own,
  so the count of stored readings is the count for this run, in a database
  that already holds data.
- **No change in behaviour for the contracts' sake.** If a contract test needs
  a provider state (a vehicle that exists, a rollout that is running), the
  provider's test sets it up through its own code, not through test-only
  endpoints in production.

## Done when

- [ ] Every boundary in the table above has a contract test that runs on every
      pull request, in the provider's build
- [ ] A planted breaking change at each boundary turns the provider's build red
      and names the consumer
- [ ] The k6 script for #7 runs in CI on a schedule and on demand, and its last
      run meets all three of #7's numbers
- [ ] #7 is covered by the load test in the traceability check, and is out of
      `coverage-exceptions.txt`
- [ ] ADR-0014 and ADR-0015 record the decisions
- [ ] `docs/TEST_STRATEGY.md` describes the contract and load test layers
- [ ] Tag `v0.5.0` via release-please
