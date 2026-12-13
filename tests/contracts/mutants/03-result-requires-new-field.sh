#!/usr/bin/env bash
# expect: break
# boundary: vehicle-sim -> fleet-api
# The result report gains a required field, installedBy, that vehicle-sim does
# not send, so every report is rejected with a 400.
set -euo pipefail
# shellcheck source=tests/contracts/mutants/lib.sh
. "$(dirname "$0")/lib.sh"

mutate "$API/rollout/dto/UpdateResultRequest.java" \
  's/^        boolean success\) \{$/        boolean success,\n\n        \@NotBlank\n        String installedBy) {/m'
