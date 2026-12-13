#!/usr/bin/env bash
# expect: break
# boundary: vehicle-sim -> fleet-api
# "No update for you" becomes 200 with an empty body instead of 204. vehicle-sim
# would try to decode the empty body as an update and log an error every poll.
set -euo pipefail
# shellcheck source=tests/contracts/mutants/lib.sh
. "$(dirname "$0")/lib.sh"

mutate "$API/rollout/VehicleUpdateController.java" \
  's/ResponseEntity\.noContent\(\)\.build\(\)/ResponseEntity.ok().build()/'
