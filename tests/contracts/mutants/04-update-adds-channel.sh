#!/usr/bin/env bash
# expect: harmless
# boundary: vehicle-sim -> fleet-api
# The assigned update gains a field, channel. Adding a field is backwards
# compatible: vehicle-sim ignores fields it does not know.
set -euo pipefail
# shellcheck source=tests/contracts/mutants/lib.sh
. "$(dirname "$0")/lib.sh"

file="$API/rollout/dto/AssignedUpdateResponse.java"
mutate "$file" 's/^        long sizeBytes\) \{$/        long sizeBytes,\n        String channel) {/m'
mutate "$file" 's/release\.getSizeBytes\(\)\);/release.getSizeBytes(), "stable");/'
