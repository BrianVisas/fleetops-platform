#!/usr/bin/env bash
# expect: break
# boundary: vehicle-sim -> fleet-api
# sizeBytes is sent as a JSON string ("1048576") instead of a number. Same name,
# same value, wrong type: vehicle-sim decodes it into an int64 and fails.
set -euo pipefail
# shellcheck source=tests/contracts/mutants/lib.sh
. "$(dirname "$0")/lib.sh"

mutate "$API/rollout/dto/AssignedUpdateResponse.java" \
  's/^        long sizeBytes\) \{$/        \@com.fasterxml.jackson.annotation.JsonFormat(shape = com.fasterxml.jackson.annotation.JsonFormat.Shape.STRING)\n        long sizeBytes) {/m'
