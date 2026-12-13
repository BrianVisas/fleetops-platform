#!/usr/bin/env bash
# expect: break
# boundary: vehicle-sim -> fleet-api
# The registration response renames id to vehicleId. vehicle-sim reads id, so
# every simulated vehicle would fail to register.
set -euo pipefail
# shellcheck source=tests/contracts/mutants/lib.sh
. "$(dirname "$0")/lib.sh"

mutate "$API/vehicle/dto/VehicleResponse.java" \
  's/^        UUID id,$/        \@com.fasterxml.jackson.annotation.JsonProperty("vehicleId")\n        UUID id,/m'
