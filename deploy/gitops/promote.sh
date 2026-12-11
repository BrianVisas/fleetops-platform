#!/usr/bin/env sh
# Opens the pull request that promotes one environment's images to the next
# (ADR-0011):
#
#   make promote FROM=dev TO=staging
#
# It copies envs/<FROM>/images to envs/<TO>/images on a new branch, digests and
# all, and opens a pull request that lists each service's image and the commits
# the promotion brings. Merging it is the promotion; reverting it is the
# rollback. Nothing is rebuilt and nothing is looked up again: TO gets exactly
# the images FROM is running.
set -eu
cd "$(dirname "$0")/../.."

from=${1:-} to=${2:-}
if [ -z "$from" ] || [ -z "$to" ] || [ "$from" = "$to" ]; then
  echo "usage: $0 <from-env> <to-env>, e.g. $0 dev staging" >&2
  exit 2
fi
src=deploy/gitops/envs/$from/images
dst=deploy/gitops/envs/$to/images
for d in "$src" "$dst"; do
  [ -d "$d" ] || { echo "no such directory: $d" >&2; exit 1; }
done

# From main as it is on GitHub, with nothing uncommitted, so that the pull
# request holds the promotion and nothing else.
[ -z "$(git status --porcelain)" ] || { echo "the working tree has changes: commit or stash them first" >&2; exit 1; }
git fetch -q origin main
if [ "$(git rev-parse HEAD)" != "$(git rev-parse origin/main)" ]; then
  echo "run this on main at origin/main: git switch main && git pull --ff-only" >&2
  exit 1
fi

# check-images.sh makes sure all of an environment's images share one tag.
tag_of() { sed -n 's/^  tag: //p' "$1/fleet-api.yaml"; }
new=$(tag_of "$src")
old=$(tag_of "$dst")
if diff -q "$src" "$dst" >/dev/null; then
  echo "$to already runs what $from runs ($new)"
  exit 0
fi

title="chore($to): promote $new from $from"
branch=promote/$to-$new
body=$(mktemp)
trap 'rm -f "$body"' EXIT

git switch -q -c "$branch"
cp "$src"/*.yaml "$dst"/
git add "$dst"
git commit -q -m "$title"

{
  echo "Moves \`$to\` from \`$old\` to \`$new\`, the images \`$from\` runs now (ADR-0011)."
  echo
  echo "| Service | Image |"
  echo "|---------|-------|"
  for file in "$dst"/*.yaml; do
    echo "| $(basename "$file" .yaml) | \`$(sed -n 's/^  digest: //p' "$file")\` |"
  done
  echo
  echo "Commits on main between the two:"
  echo
  git log --oneline --no-merges "${old#sha-}..${new#sha-}" 2>/dev/null | sed 's/^/- /'
  echo
  echo "Merging this pull request is the promotion; reverting it rolls \`$to\` back."
} > "$body"

git push -q -u origin "$branch"
gh pr create --title "$title" --body-file "$body"
git switch -q main
