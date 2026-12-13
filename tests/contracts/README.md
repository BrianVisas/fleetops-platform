# Contract tests

Phase 5, package 2: a bake-off between two ways of testing the contract
between a consumer and a provider, on one boundary first, **vehicle-sim →
fleet-api**. The plan and the scoring criteria are in
[docs/PHASE5.md](../../docs/PHASE5.md); the result goes into ADR-0014.

| Candidate | Status | Where |
|-----------|--------|-------|
| Pact (consumer-driven) | package 2a | `services/vehicle-sim/contract_test.go`, `services/fleet-api/src/test/java/.../contract/ContractVerificationPact.java` |
| OpenAPI (provider-driven) | package 2b | not yet |

## How the Pact candidate works

```
vehicle-sim                             fleet-api
contract_test.go                        ContractVerificationPact
  real client code                        real application, random port,
  vs. Pact mock server                    Testcontainers Postgres
        │                                        ▲
        └── pacts/vehicle-sim-fleet-api.json ────┘
            (workflow artifact, same run)
```

1. **Consumer job.** vehicle-sim's own client functions (`register`,
   `assignedUpdate`, `reportResult`) run against a Pact mock server. Each
   interaction says what the client sends and which parts of the response it
   relies on. When the test passes, Pact writes those interactions to a pact
   file. Only what the client reads is in it: the registration response is
   `{"id": <uuid>}`, not the whole vehicle.
2. **Provider job.** fleet-api starts on a random port and Pact replays every
   interaction against it. Before each one, a `@State` handler sets the
   database up through fleet-api's own services (a vehicle, a published
   release, a running rollout), never through test-only endpoints.
3. **Mutant jobs.** See below.

The pact file is not committed. The consumer job makes it and the provider job
downloads it in the same run, so the two sides cannot check different versions
of the contract, and no Pact Broker is needed.

## Mutants

A contract test is only worth something if it fails when the contract breaks
and stays green when it does not. Each script in `mutants/` makes one
deliberate change to fleet-api's code and states the right answer:

```bash
# expect: break      the change breaks vehicle-sim; the test must fail
# expect: harmless   vehicle-sim does not notice; the test must pass
```

| Mutant | Change | Expect | Why |
|--------|--------|--------|-----|
| 01 | registration response: `id` renamed to `vehicleId` | break | vehicle-sim reads `id` |
| 02 | "no update" answered 200 instead of 204 | break | vehicle-sim switches on the status |
| 03 | result report gains a required field | break | vehicle-sim does not send it: 400 |
| 04 | assigned update gains a field | harmless | added fields are ignored |
| 05 | release response: `targetModel` renamed | harmless | vehicle-sim never calls the release endpoints |
| 06 | `sizeBytes` sent as a string | break | same name, wrong type |
| 07 | registration answers 200 instead of 201 | break | vehicle-sim insists on 201 |
| 08 | vehicle response drops `registeredAt` | harmless | vehicle-sim only reads `id` |

05 and 08 are the interesting ones: both break *someone* (the web UI reads
releases and vehicles), but not this consumer. A schema diff calls them
breaking; a consumer contract should not. 01, 02 and 03 are the three planted
breaks the plan asks for.

The workflow runs each mutant in its own job: apply the script, run only the
contract test, compare the result with the expectation. The job fails when
they disagree, and a summary table lists every verdict. Two results are
reported as inconclusive instead of being counted: no test report at all (the
mutated code did not compile), and errors rather than failures (a state handler
threw). Either would otherwise look like a detection.

A mutant whose target code has moved exits with code 2 instead of silently
doing nothing (`mutate` in `lib.sh` checks that the file changed), so a stale
mutant cannot pass as "harmless".

The mutants run when the contract tests or the mutants change, and on demand
(Actions → contracts → Run workflow). They are not run on every fleet-api pull
request: each one is a full fleet-api build.

## Running it locally

Consumer (needs the Pact FFI library once: `go install
github.com/pact-foundation/pact-go/v2@<version in go.mod>`, then
`sudo pact-go install`):

```bash
cd services/vehicle-sim
go test -tags=contract -count=1 -v -run TestFleetAPIContract .
```

Provider (needs Docker for Testcontainers):

```bash
mkdir -p services/fleet-api/target/pacts
cp services/vehicle-sim/pacts/*.json services/fleet-api/target/pacts/
cd services/fleet-api
./mvnw -B verify -Djacoco.skip=true -Dtest=none \
  -Dsurefire.failIfNoSpecifiedTests=false -Dit.test=ContractVerificationPact
```

One mutant, from the repository root (undo it with
`git checkout -- services/fleet-api/src/main`):

```bash
bash tests/contracts/mutants/01-rename-vehicle-id.sh
```
