#!/usr/bin/env bash
# expect: harmless
# boundary: vehicle-sim -> fleet-api
# The vehicle response stops including registeredAt. A field removed from a
# response is breaking in general, but vehicle-sim only reads id, so for this
# consumer it is not. A schema diff calls this breaking; a consumer contract
# should not.
set -euo pipefail
# shellcheck source=tests/contracts/mutants/lib.sh
. "$(dirname "$0")/lib.sh"

mutate "$API/vehicle/dto/VehicleResponse.java" \
  's/^        OffsetDateTime registeredAt\) \{$/        \@com.fasterxml.jackson.annotation.JsonIgnore\n        OffsetDateTime registeredAt) {/m'
