#!/usr/bin/env sh
# The repository's rulesets, from the files next to this script (ADR-0011):
#
#   make github-rulesets
#
# ruleset-main.json forbids deleting main and force-pushing to it. It does not
# require pull requests: deploy-dev in release.yml commits to main directly.
# Run it again after changing the file; a ruleset that already exists under the
# same name is updated, not duplicated.
set -eu
cd "$(dirname "$0")"
for file in ruleset-*.json; do
  name=$(sed -n 's/^  "name": "\([^"]*\)".*/\1/p' "$file")
  id=$(gh api "repos/{owner}/{repo}/rulesets" --jq ".[] | select(.name == \"$name\") | .id")
  if [ -n "$id" ]; then
    gh api -X PUT "repos/{owner}/{repo}/rulesets/$id" --input "$file" --jq '"updated: \(.name) (\(.id)), \(.enforcement)"'
  else
    gh api -X POST "repos/{owner}/{repo}/rulesets" --input "$file" --jq '"created: \(.name) (\(.id)), \(.enforcement)"'
  fi
done
