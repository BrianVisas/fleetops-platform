# shellcheck shell=bash
# Sourced by every mutant script. Not a mutant itself: the workflow only runs
# files whose names start with a digit.

# Where fleet-api's production code lives, relative to the repository root.
export API=services/fleet-api/src/main/java/com/fleetops/fleetapi

# mutate FILE PERL_SUBSTITUTION
#
# Applies one perl substitution to the whole file (-0777 reads it as a single
# string, so a pattern can span lines). If the file is unchanged afterwards the
# code the mutant targets has moved, and the mutant exits 2 instead of letting
# the unmutated code pass as "harmless".
mutate() {
  local file=$1 expression=$2 before after
  if [ ! -f "$file" ]; then
    echo "mutant target $file does not exist" >&2
    exit 2
  fi
  before=$(cksum < "$file")
  perl -0777 -pi -e "$expression" "$file"
  after=$(cksum < "$file")
  if [ "$before" = "$after" ]; then
    echo "mutant did not change $file: the code it targets has moved" >&2
    exit 2
  fi
}
