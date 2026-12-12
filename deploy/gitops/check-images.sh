#!/usr/bin/env sh
# Every environment pins every service and the smoke test image by digest, and
# all of an environment's images come from one commit (ADR-0011, ADR-0012). cluster.yml runs this, so a missing
# file or a mistyped digest fails the pull request instead of a sync.
set -eu
cd "$(dirname "$0")/../.."
status=0
fail() { echo "BAD: $*" >&2; status=1; }

for envdir in deploy/gitops/envs/*/; do
  env=$(basename "$envdir")
  tags=""
  services=$(for values in deploy/charts/fleetops-service/values-*.yaml; do
    service=$(basename "$values" .yaml)
    echo "${service#values-}"
  done)
  for service in $services smoke; do
    file=${envdir}images/$service.yaml
    if [ ! -f "$file" ]; then
      fail "$file is missing"
      continue
    fi
    tag=$(yq e '.image.tag' "$file")
    digest=$(yq e '.image.digest' "$file")
    echo "$tag" | grep -qE '^sha-[0-9a-f]{7}$' || fail "$file: tag '$tag' is not sha-<7 hex digits>"
    echo "$digest" | grep -qE '^sha256:[0-9a-f]{64}$' || fail "$file: digest '$digest' is not sha256:<64 hex digits>"
    tags="$tags$tag
"
  done
  distinct=$(printf '%s' "$tags" | sort -u)
  if [ -z "$distinct" ]; then
    continue
  elif [ "$(printf '%s\n' "$distinct" | wc -l)" -gt 1 ]; then
    fail "$env mixes images from several commits: $(echo "$distinct" | tr '\n' ' ')"
  else
    echo "ok: $env runs $distinct"
  fi
done
exit $status
