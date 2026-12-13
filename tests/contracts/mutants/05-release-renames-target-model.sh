#!/usr/bin/env bash
# expect: harmless
# boundary: vehicle-sim -> fleet-api
# The release response renames targetModel to model. That breaks whoever reads
# releases (the web UI), but vehicle-sim never calls the release endpoints, so
# this boundary must not flag it.
set -euo pipefail
# shellcheck source=tests/contracts/mutants/lib.sh
. "$(dirname "$0")/lib.sh"

mutate "$API/release/dto/ReleaseResponse.java" \
  's/^        String targetModel,$/        \@com.fasterxml.jackson.annotation.JsonProperty("model")\n        String targetModel,/m'
