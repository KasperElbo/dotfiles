#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=../common/lib/common.sh
source "$repo_root/common/lib/common.sh"
# shellcheck source=../common/lib/verify.sh
source "$repo_root/common/lib/verify.sh"

fail_test() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

root_path="$(resolve_existing_path /)" || fail_test "could not canonicalize /"
[[ "$root_path" == / ]] ||
  fail_test "root canonicalized to '$root_path'; expected '/'"

usr_path="$(resolve_existing_path /usr)" || fail_test "could not canonicalize /usr"
[[ "$usr_path" == /usr ]] ||
  fail_test "/usr canonicalized to '$usr_path'; expected '/usr'"

verify_path_is_within_root /usr/bin/opam "$usr_path" ||
  fail_test "/usr/bin/opam was not recognized as inside canonical /usr"

printf 'PASS: root-level canonical paths use a single leading slash\n'

# resolve_existing_path and canonical_path_spelling are compared against each
# other at runtime: resolved_link_matches puts one on each side of a string
# equality, and the Stow preflight compares a resolved link, a resolved source
# and a resolved DOTFILES_ROOT prefix. So the two must never be independently
# specified -- a divergence would surface as a correctly stowed link reading as
# owned by another checkout, in the verifier and the preflight rather than in
# whichever spelling rule changed (issue #384, NC-03).
assert_same_spelling() {
  local path="$1"
  local resolved spelled

  resolved="$(resolve_existing_path "$path")" ||
    fail_test "resolve_existing_path could not canonicalize $path"
  spelled="$(canonical_path_spelling "$path")" ||
    fail_test "canonical_path_spelling could not canonicalize $path"
  [[ "$resolved" == "$spelled" ]] ||
    fail_test "the two spelling rules disagree about $path:" \
      "resolve_existing_path said '$resolved', canonical_path_spelling said '$spelled'"
  printf '%s\n' "$resolved"
}

[[ "$(assert_same_spelling /)" == / ]] ||
  fail_test "both spelling rules must print '/' for the root directory"

[[ "$(assert_same_spelling /usr)" == /usr ]] ||
  fail_test "both spelling rules must print '/usr', not '//usr'"

printf 'PASS: both spelling rules agree at the filesystem root\n'

# A path whose parent is reached through a symlink: the case where a rule that
# canonicalized the directory differently from its twin would first show up.
scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT

mkdir -p "$scratch/physical"
printf 'managed\n' >"$scratch/physical/file"
ln -s physical "$scratch/logical"

through_link="$(assert_same_spelling "$scratch/logical/file")"
[[ "$through_link" == "$(resolve_existing_path "$scratch/physical/file")" ]] ||
  fail_test "a file reached through a symlinked parent canonicalized to" \
    "'$through_link', not to its physical spelling"

printf 'PASS: both spelling rules agree through a symlinked parent directory\n'

# resolve_path_allowing_missing is GNU `realpath -m` for hosts without it: the
# Fedora migration resolves Stow links into package directories that have
# since been removed, so the part that exists is followed physically and the
# part that does not is kept as the link wrote it.
physical_scratch="$(resolve_existing_path "$scratch")"
assert_resolves() {
  local path="$1" expected="$2" resolved
  resolved="$(resolve_path_allowing_missing "$path")" ||
    fail_test "resolve_path_allowing_missing failed on $path"
  [[ "$resolved" == "$expected" ]] ||
    fail_test "resolve_path_allowing_missing said '$resolved' for $path; expected '$expected'"
}
mkdir -p "$scratch/home/.config"
ln -s ../../retired/sway/config "$scratch/home/.config/dangling"
ln -s "$scratch/logical/gone/../file" "$scratch/home/absolute"
ln -s loop-b "$scratch/loop-a"
ln -s loop-a "$scratch/loop-b"

assert_resolves "$scratch/logical/file" "$physical_scratch/physical/file"
assert_resolves "$scratch/home/.config/dangling" "$physical_scratch/retired/sway/config"
assert_resolves "$scratch/home/absolute" "$physical_scratch/physical/file"
assert_resolves "$scratch/logical/missing/./deeper/../leaf" \
  "$physical_scratch/physical/missing/leaf"
if resolve_path_allowing_missing "$scratch/loop-a" >/dev/null; then
  fail_test 'resolve_path_allowing_missing followed a symlink loop instead of failing'
fi

printf 'PASS: a path that is partly missing resolves the way realpath -m resolves it\n'
