#!/usr/bin/env bash
# expect: break
# boundary: vehicle-sim -> fleet-api
# Registration answers 200 instead of 201, with the same body. vehicle-sim
# insists on 201, so every registration is treated as a failure.
set -euo pipefail
# shellcheck source=tests/contracts/mutants/lib.sh
. "$(dirname "$0")/lib.sh"

mutate "$API/vehicle/VehicleController.java" \
  's/ResponseEntity\.created\(location\)\.body/ResponseEntity.ok().location(location).body/'
