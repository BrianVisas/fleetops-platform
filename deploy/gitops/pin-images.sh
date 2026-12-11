#!/usr/bin/env sh
# Pins every FleetOps service in one environment to the images GHCR has under a
# commit tag, by digest (ADR-0011):
#
#   deploy/gitops/pin-images.sh <env> <sha-tag>     e.g. dev sha-801b026
#
# It writes deploy/gitops/envs/<env>/images/<service>.yaml, which Argo CD reads
# after the service's and the environment's values. release.yml runs it for dev
# after every publish from main. By hand it is only needed to repair an
# environment; staging moves by `make promote`, which copies dev's files.
#
# A tag can be moved to another image; a digest names one image for good. The
# digest is the image index's, the list of the amd64 and arm64 images, so each
# node still pulls its own architecture.
#
# It asks the registry API directly, with curl, so it needs no Docker: a pull
# token first, then a HEAD request for the manifest, whose digest the registry
# returns in the Docker-Content-Digest header. Credentials come from GHCR_USER
# and GHCR_TOKEN; on the Mac, GHCR_TOKEN defaults to the read-only token that
# gitops-bootstrap.sh uses.
set -eu
cd "$(dirname "$0")/../.."

[ $# -eq 2 ] || { echo "usage: $0 <env> <sha-tag>, e.g. $0 dev sha-801b026" >&2; exit 2; }
env=$1 tag=$2
dir=deploy/gitops/envs/$env/images
[ -d "$dir" ] || { echo "no environment '$env': $dir does not exist" >&2; exit 1; }
echo "$tag" | grep -qE '^sha-[0-9a-f]{7}$' || { echo "not a commit tag: $tag (expected sha-<7 hex digits>)" >&2; exit 1; }

registry=${REGISTRY:-https://ghcr.io}
owner=${OWNER:-brianvisas}
user=${GHCR_USER:-fleetops}
token_file=$HOME/.config/fleetops/ghcr-read-token
if [ -z "${GHCR_TOKEN:-}" ] && [ -f "$token_file" ]; then
  GHCR_TOKEN=$(cat "$token_file")
fi
[ -n "${GHCR_TOKEN:-}" ] || { echo "set GHCR_TOKEN, or save the read token in $token_file" >&2; exit 1; }

# Prints the digest of <repository>:$tag, or nothing if there is none. The
# credentials reach curl on stdin (-K -), not on its command line, where any
# other process on the machine could read them.
digest_of() {
  repository=$1
  bearer=$(printf 'user = "%s:%s"\n' "$user" "$GHCR_TOKEN" |
    curl -fsS -K - "$registry/token?scope=repository:$repository:pull" |
    sed -n 's/.*"token" *: *"\([^"]*\)".*/\1/p')
  [ -n "$bearer" ] || return 0
  printf 'header = "Authorization: Bearer %s"\n' "$bearer" |
    curl -fsS -I -K - \
      -H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json' \
      "$registry/v2/$repository/manifests/$tag" |
    tr -d '\r' | awk 'tolower($1) == "docker-content-digest:" { print $2 }'
}

# The services, one per values file of the service chart, and the smoke test
# image, which is pinned the same way (ADR-0012).
services=$(for values in deploy/charts/fleetops-service/values-*.yaml; do
  service=$(basename "$values" .yaml)
  echo "${service#values-}"
done)

# Every digest first, then the files: a service without an image leaves the
# environment as it was.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for service in $services smoke; do
  digest=$(digest_of "$owner/fleetops-$service")
  if ! echo "$digest" | grep -qE '^sha256:[0-9a-f]{64}$'; then
    echo "could not get the digest of $owner/fleetops-$service:$tag from $registry (curl's error, if any, is above)" >&2
    exit 1
  fi
  {
    echo "# Written by deploy/gitops/pin-images.sh (ADR-0011). The digest decides"
    echo "# what runs; the tag says which commit on main it was built from."
    echo "image:"
    echo "  tag: $tag"
    echo "  digest: $digest"
  } > "$tmp/$service.yaml"
  echo "$service: $tag@$digest"
done
cp "$tmp"/*.yaml "$dir"/
