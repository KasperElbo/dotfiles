#!/usr/bin/env bash
# Documentation architecture and drift gates (#159).
#
# Each negative case below builds a tree that is valid except for one defect,
# so a check that quietly stops working fails here rather than passing
# vacuously.
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/test.sh
source "$repo_root/tests/lib/test.sh"

test_install_cleanup_trap

validator="$repo_root/scripts/validate-docs.py"

# new_tree: a minimal documentation tree that passes every rule.
new_tree() {
  test_new_root
  tree="$TEST_ROOT/tree"
  mkdir -p "$tree/docs/reference" "$tree/docs/platforms" "$tree/config"
  git -C "$tree" init --quiet --initial-branch=main
  cat >"$tree/README.md" <<'EOF'
# Example

See [the index](docs/README.md).
EOF
  cat >"$tree/docs/README.md" <<'EOF'
# Documentation index

- [platforms/fedora.md](platforms/fedora.md)
- [reference/options.md](reference/options.md)
EOF
  cat >"$tree/docs/platforms/fedora.md" <<'EOF'
# Fedora

Install it:

```bash
./install.sh --platform fedora --kde --dry-run
```

See [the options](../reference/options.md#options).
EOF
  cat >"$tree/docs/reference/options.md" <<'EOF'
# Options

## Options

Nothing here yet.
EOF
  printf 'platform\toption\tkind\ton_flag\toff_flag\tdefault\tvalues\tcapability\tsummary\n' \
    >"$tree/config/install-options.tsv"
  printf 'fedora\tkde\tboolean\t--kde\t--no-kde\tfalse\t-\tkde\tKDE integration\n' \
    >>"$tree/config/install-options.tsv"
  printf 'macos\ttheme\tvalue\t--theme\t-\tmacchiato\tlatte|mocha\t-\tFlavour\n' \
    >>"$tree/config/install-options.tsv"
  git -C "$tree" add -A
}

# --- This repository passes ------------------------------------------------

run_capture python3 "$validator"
assert_success
printf 'PASS: this repository satisfies the documentation rules\n'

new_tree
run_capture python3 "$validator" --root "$tree"
assert_success
printf 'PASS: a clean fixture tree satisfies the documentation rules\n'

# --- Broken internal links -------------------------------------------------

new_tree
printf '\nSee [gone](../reference/missing.md).\n' >>"$tree/docs/platforms/fedora.md"
git -C "$tree" add -A
run_capture python3 "$validator" --root "$tree"
assert_failure
assert_contains "$TEST_OUTPUT" "broken link: ../reference/missing.md"
printf 'PASS: a broken internal documentation link fails\n'

new_tree
printf '\nSee [gone](../reference/options.md#no-such-heading).\n' >>"$tree/docs/platforms/fedora.md"
git -C "$tree" add -A
run_capture python3 "$validator" --root "$tree"
assert_failure
assert_contains "$TEST_OUTPUT" "link anchor does not exist"
printf 'PASS: a link to a heading that does not exist fails\n'

# --- Orphan documents ------------------------------------------------------

new_tree
printf '# Stranded\n\nNothing points here.\n' >"$tree/docs/platforms/stranded.md"
git -C "$tree" add -A
run_capture python3 "$validator" --root "$tree"
assert_failure
assert_contains "$TEST_OUTPUT" "links to this document"
printf 'PASS: a document nothing links to fails\n'

# The rule is reachability from an entry point, not "something links to me".
# Counting inbound links passes a pair of pages that link to each other with
# nothing pointing into the pair, which is what a documentation split leaves
# behind: a new sub-index, its children linking back, and the sub-index never
# added to docs/README.md.
new_tree
cat >"$tree/docs/platforms/island.md" <<'EOF'
# Island

See [the other side](other.md).
EOF
cat >"$tree/docs/platforms/other.md" <<'EOF'
# Other side

Back to [the island](island.md).
EOF
git -C "$tree" add -A
run_capture python3 "$validator" --root "$tree"
assert_failure
assert_contains "$TEST_OUTPUT" "island.md"
assert_contains "$TEST_OUTPUT" "other.md"
printf 'PASS: a mutually-linked cluster nothing points into fails\n'

# A page reached only through another page is not an orphan: the traversal has
# to follow links outward, not stop at the entry points.
new_tree
cat >"$tree/docs/platforms/deep.md" <<'EOF'
# Deep

A page the index reaches through Fedora.
EOF
printf '\nSee [the deep page](deep.md).\n' >>"$tree/docs/platforms/fedora.md"
git -C "$tree" add -A
run_capture python3 "$validator" --root "$tree"
assert_success
printf 'PASS: a page reached through another page is not an orphan\n'

# --- Stale issue claims ----------------------------------------------------

new_tree
printf '\nThis is waiting for #123 to land.\n' >>"$tree/docs/platforms/fedora.md"
git -C "$tree" add -A
run_capture python3 "$validator" --root "$tree"
assert_failure
assert_contains "$TEST_OUTPUT" "states a capability as pending"
printf 'PASS: a capability documented as waiting for an issue fails\n'

new_tree
printf '\nSupport is blocked on #99 for now.\n' >>"$tree/docs/reference/options.md"
git -C "$tree" add -A
run_capture python3 "$validator" --root "$tree"
assert_failure
assert_contains "$TEST_OUTPUT" "states a capability as pending"
printf 'PASS: a capability documented as blocked on an issue fails\n'

# --- Platform-support claims -----------------------------------------------

new_tree
# shellcheck disable=SC2016 # Literal Markdown fence, not a command substitution.
printf '\n```bash\n./install.sh --platform macos --kde\n```\n' >>"$tree/docs/platforms/fedora.md"
git -C "$tree" add -A
run_capture python3 "$validator" --root "$tree"
assert_failure
assert_contains "$TEST_OUTPUT" "\`--kde\` is not an option of --platform macos"
printf 'PASS: advertising another platform-only flag fails\n'

new_tree
# shellcheck disable=SC2016 # Literal Markdown fence, not a command substitution.
printf '\n```bash\n./install.sh --platform macos --theme mocha --dry-run\n```\n' >>"$tree/docs/platforms/fedora.md"
git -C "$tree" add -A
run_capture python3 "$validator" --root "$tree"
assert_success
printf 'PASS: a command using that platform own options is accepted\n'

# Transient execution controls are not universal. --dev-workflows is rejected
# by the CTF guest's own parser, and --smoke-test is a Fedora WSL spelling, so
# a document that advertises either against the wrong platform is as wrong as
# one advertising an option that does not exist.
new_tree
# shellcheck disable=SC2016 # Literal Markdown fence, not a command substitution.
printf '\n```bash\n./install.sh --platform fedora --kde --dev-workflows\n```\n' \
  >>"$tree/docs/platforms/fedora.md"
git -C "$tree" add -A
run_capture python3 "$validator" --root "$tree"
assert_success
printf 'PASS: a transient control the platform accepts is accepted\n'

new_tree
# shellcheck disable=SC2016 # Literal Markdown fence, not a command substitution.
printf '\n```bash\n./install.sh --platform macos --smoke-test\n```\n' \
  >>"$tree/docs/platforms/fedora.md"
git -C "$tree" add -A
run_capture python3 "$validator" --root "$tree"
assert_failure
assert_contains "$TEST_OUTPUT" "\`--smoke-test\` is not an option of --platform macos"
printf 'PASS: a transient control the platform rejects fails\n'

# An installer command line that names no platform used to be read by nothing,
# so a renamed flag in `./install.sh --flag` rotted silently (#539, V5-04).
# add_doc_line <text>: append one line to the fixture page and stage it.
add_doc_line() {
  printf '\n%s\n' "$1" >>"$tree/docs/platforms/fedora.md"
  git -C "$tree" add -A
}

# The obvious drift: a flag no platform declares, on the root installer.
new_tree
add_doc_line 'Run `./install.sh --nonexistent-flag` to enable widgets.'
run_capture python3 "$validator" --root "$tree"
assert_failure
assert_contains "$TEST_OUTPUT" '`--nonexistent-flag` is not an option of ./install.sh on any platform'
printf 'PASS: an undeclared flag on an installer line without --platform fails\n'

# The subtle one: a real flag, on the installer of a platform that does not
# declare it, and the root installer's --rerun passed to a platform directly.
new_tree
add_doc_line 'Or run `platforms/macos/install.sh --kde` directly.'
run_capture python3 "$validator" --root "$tree"
assert_failure
assert_contains "$TEST_OUTPUT" '`--kde` is not an option of platforms/macos/install.sh'
new_tree
add_doc_line 'Or run `./platforms/fedora/install.sh --rerun` directly.'
run_capture python3 "$validator" --root "$tree"
assert_failure
assert_contains "$TEST_OUTPUT" '`--rerun` is not an option of platforms/fedora/install.sh'
printf 'PASS: a flag on a platform installer that platform does not declare fails\n'

# What those entry points really accept passes, and a comment is not a flag.
new_tree
add_doc_line '`./install.sh --rerun --dry-run   # --anything in a comment is prose`'
add_doc_line '`./install.sh --kde --non-interactive` or `platforms/fedora/install.sh --no-kde --dry-run`'
run_capture python3 "$validator" --root "$tree"
assert_success
printf 'PASS: declared and transient flags on either entry point are accepted\n'

# A backticked word written as a capability must be one.
new_tree
printf 'capability\tplatform\nkde\tfedora\n' >"$tree/config/capabilities.tsv"
add_doc_line 'The `kde` capability is installed by default on Fedora.'
run_capture python3 "$validator" --root "$tree"
assert_success
add_doc_line 'The `widgets` capability is installed by default on Fedora.'
run_capture python3 "$validator" --root "$tree"
assert_failure
assert_contains "$TEST_OUTPUT" '`widgets` is written as a capability, but config/capabilities.tsv has no such capability'
printf 'PASS: a capability name the registry does not hold fails\n'

# --- Generated documentation must be current -------------------------------

matrix="$repo_root/docs/reference/capability-matrix.md"
options="$repo_root/docs/reference/installer-options.md"
verifiers="$repo_root/docs/reference/verifiers.md"

run_capture python3 "$repo_root/scripts/render-capability-matrix.py" --check
assert_success
run_capture python3 "$repo_root/scripts/render-installer-options.py" --check
assert_success
run_capture python3 "$repo_root/scripts/render-verifier-reference.py" --check
assert_success
printf 'PASS: generated normative documentation is current\n'

# A manifest change that is not regenerated must fail, and must not be
# repaired silently by the checker.
scratch="$TEST_ROOT/generated"
mkdir -p "$scratch"
cp "$matrix" "$scratch/capability-matrix.md"
cp "$options" "$scratch/installer-options.md"
cp "$verifiers" "$scratch/verifiers.md"
restore_generated() {
  cp "$scratch/capability-matrix.md" "$matrix"
  cp "$scratch/installer-options.md" "$options"
  cp "$scratch/verifiers.md" "$verifiers"
}
test_install_cleanup_trap restore_generated

printf '\nAn edit the manifest does not justify.\n' >>"$matrix"
run_capture python3 "$repo_root/scripts/render-capability-matrix.py" --check
assert_failure
assert_contains "$TEST_OUTPUT" "stale"
restore_generated

printf '\nAn edit the manifest does not justify.\n' >>"$options"
run_capture python3 "$repo_root/scripts/render-installer-options.py" --check
assert_failure
assert_contains "$TEST_OUTPUT" "stale"
restore_generated

printf '\nAn edit the manifest does not justify.\n' >>"$verifiers"
run_capture python3 "$repo_root/scripts/render-verifier-reference.py" --check
assert_failure
assert_contains "$TEST_OUTPUT" "stale"
restore_generated
printf 'PASS: a hand-edited generated document is rejected, not repaired\n'

# The real drift case: a manifest row changes and nothing is regenerated.
manifest_copy="$TEST_ROOT/install-options.tsv"
cp "$repo_root/config/install-options.tsv" "$manifest_copy"
restore_manifest() {
  cp "$manifest_copy" "$repo_root/config/install-options.tsv"
  restore_generated
}
test_install_cleanup_trap restore_manifest

printf 'fedora\tinvented\tboolean\t--invented\t--no-invented\tfalse\t-\t-\tAn option that was added without regenerating docs\n' \
  >>"$repo_root/config/install-options.tsv"
run_capture python3 "$repo_root/scripts/render-installer-options.py" --check
assert_failure
assert_contains "$TEST_OUTPUT" "stale"
restore_manifest
printf 'PASS: an installer-option manifest change that is not regenerated fails\n'

capabilities_copy="$TEST_ROOT/capabilities.tsv"
cp "$repo_root/config/capabilities.tsv" "$capabilities_copy"
restore_capabilities() {
  cp "$capabilities_copy" "$repo_root/config/capabilities.tsv"
  restore_manifest
}
test_install_cleanup_trap restore_capabilities

python3 - "$repo_root/config/capabilities.tsv" <<'PYTHON'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
lines = path.read_text(encoding="utf-8").splitlines()
for index, line in enumerate(lines):
    fields = line.split("\t")
    if fields[0] == "kde" and fields[1] == "fedora":
        fields[7] = "a-different-provider"
        lines[index] = "\t".join(fields)
        break
path.write_text("\n".join(lines) + "\n", encoding="utf-8")
PYTHON
run_capture python3 "$repo_root/scripts/render-capability-matrix.py" --check
assert_failure
assert_contains "$TEST_OUTPUT" "stale"
restore_capabilities
printf 'PASS: a provider change that is not regenerated fails\n'

python3 - "$repo_root/config/capabilities.tsv" <<'PYTHON'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
lines = path.read_text(encoding="utf-8").splitlines()
for index, line in enumerate(lines):
    fields = line.split("\t")
    if fields[0] == "kde" and fields[1] == "fedora":
        fields[10] = "platforms/fedora/scripts/verify-hardening.sh"
        lines[index] = "\t".join(fields)
        break
path.write_text("\n".join(lines) + "\n", encoding="utf-8")
PYTHON
run_capture python3 "$repo_root/scripts/render-verifier-reference.py" --check
assert_failure
assert_contains "$TEST_OUTPUT" "stale"
restore_capabilities
printf 'PASS: a verifier change that is not regenerated fails\n'

# --- Verification and troubleshooting cover the tools they hand people ------

assert_file_contains "$repo_root/docs/troubleshooting.md" "./doctor"
assert_file_contains "$repo_root/docs/troubleshooting.md" "Stow conflict"
assert_file_contains "$repo_root/docs/workflows/verification.md" "./doctor"
assert_file_contains "$repo_root/docs/workflows/verification.md" "reference/verifiers.md"
for flag in --codex --firstmate --gnhf --backpass; do
  assert_file_contains "$repo_root/docs/troubleshooting.md" "$flag"
done
printf 'PASS: troubleshooting and verification name doctor, Stow conflicts and every AI sub-flag\n'

# --- Every generated artifact is current and drift-proof --------------------

# The renderers that splice into a hand-written page. Each must agree with its
# manifest now, and must reject an edit made between its own markers: a page
# that is half prose and half generated is only safe if the generated half
# cannot be quietly rewritten by hand.
spliced_renderers=(
  "render-action-reference.py docs/reference/keybindings.md"
  "render-package-ownership.py docs/architecture/package-ownership.md"
  "render-install-flows.py docs/architecture/installation.md"
  "render-file-ownership.py docs/architecture/file-ownership.md"
)

spliced_scratch="$TEST_ROOT/spliced"
mkdir -p "$spliced_scratch"

for entry in "${spliced_renderers[@]}"; do
  read -r renderer target <<<"$entry"
  run_capture python3 "$repo_root/scripts/$renderer" --check
  assert_success
done
printf 'PASS: every spliced generated block is current\n'

for entry in "${spliced_renderers[@]}"; do
  read -r renderer target <<<"$entry"
  backup="$spliced_scratch/$(basename "$target")"
  cp "$repo_root/$target" "$backup"

  # Insert the edit immediately after the BEGIN marker, so it lands inside the
  # generated region rather than in the hand-written prose around it.
  python3 - "$repo_root/$target" <<'PYTHON'
import pathlib, sys

path = pathlib.Path(sys.argv[1])
lines = path.read_text(encoding="utf-8").splitlines(keepends=True)
for index, line in enumerate(lines):
    if line.startswith("<!-- BEGIN GENERATED"):
        lines.insert(index + 1, "An edit the manifest does not justify.\n")
        break
else:
    raise SystemExit(f"no BEGIN GENERATED marker in {path}")
path.write_text("".join(lines), encoding="utf-8")
PYTHON

  run_capture python3 "$repo_root/scripts/$renderer" --check
  cp "$backup" "$repo_root/$target"
  assert_failure
  assert_contains "$TEST_OUTPUT" "stale"
done
printf 'PASS: a hand edit inside a generated block is rejected\n'

# --- The gates compare bytes, not a normalised reading ----------------------

# Every gate read its target with pathlib.Path.read_text(), which is text mode
# with newline=None, so \r\n and a lone \r arrived as \n and the comparison was
# against a normalised view. A file whose committed bytes differ from a fresh
# render passed, and running the renderer then changed the file. A bare \r in
# the middle of a line is the sharp case: `git diff --check` does not flag it
# either, so nothing else in CI would have caught it.
line_ending_renderers=(
  "render-capability-matrix.py docs/reference/capability-matrix.md"
  "render-installer-options.py docs/reference/installer-options.md"
  "render-verifier-reference.py docs/reference/verifiers.md"
  "render-supply-chain.py docs/supply-chain-sources.md"
  "render-action-reference.py docs/reference/keybindings.md"
  "render-package-ownership.py docs/architecture/package-ownership.md"
  "render-install-flows.py docs/architecture/installation.md"
  "render-file-ownership.py docs/architecture/file-ownership.md"
)

endings_scratch="$TEST_ROOT/line-endings"
mkdir -p "$endings_scratch"

for mutation in bare-cr crlf; do
  for entry in "${line_ending_renderers[@]}"; do
    read -r renderer target <<<"$entry"
    backup="$endings_scratch/$(basename "$target")"
    cp "$repo_root/$target" "$backup"

    python3 - "$repo_root/$target" "$mutation" <<'PYTHON'
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
raw = path.read_bytes()
if sys.argv[2] == "crlf":
    path.write_bytes(raw.replace(b"\n", b"\r\n"))
else:
    # One newline replaced by a carriage return. Universal-newline decoding
    # turns it back into a newline; the bytes on disk are not what a fresh
    # render writes. It has to land inside the generated region, because that
    # is the only part of a spliced page a renderer rewrites -- a stray \r in
    # the hand-written prose is not drift the renderer could repair.
    marker = raw.find(b"<!-- BEGIN GENERATED")
    start = raw.index(b"\n", marker) + 1 if marker != -1 else len(raw) // 2
    index = raw.index(b"\n", start)
    path.write_bytes(raw[:index] + b"\r" + raw[index + 1:])
PYTHON

    run_capture python3 "$repo_root/scripts/$renderer" --check
    cp "$backup" "$repo_root/$target"
    assert_failure
    assert_contains "$TEST_OUTPUT" "stale"
  done
done
printf 'PASS: every render --check gate compares bytes, not normalised text\n'

# The four partial renderers splice a generated region into hand-written prose
# they read back from the committed page, so that prose is on both sides of the
# byte comparison and cannot differ. A carriage return in it passed every gate
# while the module claimed byte-exactness for the whole file (#508, V4-10). It
# is refused on its own terms now, and named by line: the obvious shape is a
# CRLF prose line, the subtle one a lone \r in the middle of one.
spliced_renderers=(
  "render-action-reference.py docs/reference/keybindings.md"
  "render-package-ownership.py docs/architecture/package-ownership.md"
  "render-install-flows.py docs/architecture/installation.md"
  "render-file-ownership.py docs/architecture/file-ownership.md"
)
for mutation in prose-crlf prose-bare-cr; do
  for entry in "${spliced_renderers[@]}"; do
    read -r renderer target <<<"$entry"
    backup="$endings_scratch/$(basename "$target")"
    cp "$repo_root/$target" "$backup"
    # Prints the line it changed, so the assertion can hold the gate to it.
    changed="$(python3 - "$repo_root/$target" "$mutation" <<'PYTHON'
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
raw = path.read_bytes()
marker = raw.find(b"<!-- BEGIN GENERATED")
if marker == -1:
    raise SystemExit(f"{path} has no generated region, so it is not spliced")
# The first line of prose under the page's title, above the region.
start = raw.index(b"\n") + 1
while raw[start : start + 1] == b"\n":
    start += 1
end = raw.index(b"\n", start)
if end >= marker:
    raise SystemExit(f"{path} has no prose above its generated region")
if sys.argv[2] == "prose-crlf":
    path.write_bytes(raw[:end] + b"\r" + raw[end:])
else:
    middle = raw.index(b" ", start)
    path.write_bytes(raw[:middle] + b"\r" + raw[middle + 1:])
print(raw.count(b"\n", 0, start) + 1)
PYTHON
)"
    run_capture python3 "$repo_root/scripts/$renderer" --check
    cp "$backup" "$repo_root/$target"
    assert_failure
    assert_contains "$TEST_OUTPUT" "$target:$changed contains a carriage return"
  done
done
printf 'PASS: a carriage return in the hand-written half of a spliced page fails\n'

# And the write path must not introduce the endings it now rejects: a renderer
# that wrote through text mode would be rejected by its own gate on a platform
# whose text mode translates.
for entry in "${line_ending_renderers[@]}"; do
  read -r renderer target <<<"$entry"
  backup="$endings_scratch/$(basename "$target")"
  cp "$repo_root/$target" "$backup"
  run_capture python3 "$repo_root/scripts/$renderer"
  assert_success
  if python3 -c 'import pathlib, sys; sys.exit(0 if b"\r" in pathlib.Path(sys.argv[1]).read_bytes() else 1)' \
    "$repo_root/$target"; then
    cp "$backup" "$repo_root/$target"
    _test_die "$renderer wrote a carriage return into $target"
  fi
  run_capture python3 "$repo_root/scripts/$renderer" --check
  cp "$backup" "$repo_root/$target"
  assert_success
done
printf 'PASS: a fresh render writes only newlines\n'

# .gitattributes is what keeps the checkout from introducing them at all.
assert_file_contains "$repo_root/.gitattributes" 'text=auto eol=lf'
printf 'PASS: line endings are normalised at the checkout\n'
# --- A generated region says so on the rendered page ------------------------

# The BEGIN/END markers are HTML comments, and so was the "do not edit"
# sentence beside them, which every Markdown renderer strips. On the rendered
# page those four documents announced nothing: a section simply began, and a
# hand edit inside it was discarded by the next run without a word. The
# sentence has to survive comment stripping.
for entry in "${spliced_renderers[@]}"; do
  read -r renderer target <<<"$entry"
  python3 - "$repo_root/$target" "$renderer" <<'PYTHON'
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1])
renderer = sys.argv[2]
text = path.read_text(encoding="utf-8")
regions = re.findall(
    r"<!-- BEGIN GENERATED.*?-->(.*?)<!-- END GENERATED.*?-->", text, re.DOTALL
)
if not regions:
    raise SystemExit(f"{path}: no generated region found")
for index, region in enumerate(regions, 1):
    # What a CommonMark renderer shows: the HTML comments are gone.
    rendered = re.sub(r"<!--.*?-->", "", region, flags=re.DOTALL)
    notice = [
        line
        for line in rendered.splitlines()
        if f"scripts/{renderer}" in line and "discarded" in line
    ]
    if not notice:
        raise SystemExit(
            f"{path}: generated region {index} carries no visible sentence naming "
            f"scripts/{renderer} and saying hand edits are discarded"
        )
PYTHON
done
printf 'PASS: every spliced region names its generator where a reader can see it\n'

# Drift the manifests the new renderers read, and confirm each one notices.
# These are the exact drifts the documentation audit found by hand.
cp "$repo_root/docs/architecture/package-ownership.md" "$spliced_scratch/package-ownership.md"
cp "$repo_root/nvim-lazyvim/.config/nvim/mason-packages.txt" "$spliced_scratch/mason-packages.txt"
restore_mason() {
  cp "$spliced_scratch/mason-packages.txt" \
    "$repo_root/nvim-lazyvim/.config/nvim/mason-packages.txt"
  cp "$spliced_scratch/package-ownership.md" \
    "$repo_root/docs/architecture/package-ownership.md"
  restore_capabilities
}
test_install_cleanup_trap restore_mason

printf 'an-invented-language-server\n' \
  >>"$repo_root/nvim-lazyvim/.config/nvim/mason-packages.txt"
run_capture python3 "$repo_root/scripts/render-package-ownership.py" --check
assert_failure
assert_contains "$TEST_OUTPUT" "stale"
restore_mason
printf 'PASS: a Mason inventory change that is not regenerated fails\n'

cp "$repo_root/docs/architecture/file-ownership.md" "$spliced_scratch/file-ownership.md"
cp "$repo_root/platforms/macos/scripts/stow.sh" "$spliced_scratch/macos-stow.sh"
restore_stow() {
  cp "$spliced_scratch/macos-stow.sh" "$repo_root/platforms/macos/scripts/stow.sh"
  cp "$spliced_scratch/file-ownership.md" "$repo_root/docs/architecture/file-ownership.md"
  restore_mason
}
test_install_cleanup_trap restore_stow

python3 - "$repo_root/platforms/macos/scripts/stow.sh" <<'PYTHON'
import pathlib, sys

path = pathlib.Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
path.write_text(
    text.replace("packages=(zsh-platform", "packages=(an-invented-package zsh-platform", 1),
    encoding="utf-8",
)
PYTHON
run_capture python3 "$repo_root/scripts/render-file-ownership.py" --check
assert_failure
assert_contains "$TEST_OUTPUT" "stale"
restore_stow
printf 'PASS: a Stow package added without regenerating fails\n'

cp "$repo_root/docs/architecture/installation.md" "$spliced_scratch/installation.md"
cp "$repo_root/platforms/parrot-ctf/install.sh" "$spliced_scratch/parrot-install.sh"
restore_installer() {
  cp "$spliced_scratch/parrot-install.sh" "$repo_root/platforms/parrot-ctf/install.sh"
  cp "$spliced_scratch/installation.md" "$repo_root/docs/architecture/installation.md"
  restore_stow
}
test_install_cleanup_trap restore_installer

python3 - "$repo_root/platforms/parrot-ctf/install.sh" <<'PYTHON'
import pathlib, sys

path = pathlib.Path(sys.argv[1])
lines = path.read_text(encoding="utf-8").splitlines(keepends=True)
for index, line in enumerate(lines):
    if line.startswith("plan_add verify "):
        lines.insert(index, "plan_add invented 'An unplanned step' apply : apply_invented '' ''\n")
        break
else:
    raise SystemExit("no verify step in the Parrot installer")
path.write_text("".join(lines), encoding="utf-8")
PYTHON
run_capture python3 "$repo_root/scripts/render-install-flows.py" --check
assert_failure
assert_contains "$TEST_OUTPUT" "stale"
restore_installer
printf 'PASS: an install step added without regenerating fails\n'

# --- The generated-artifact list is complete --------------------------------

# One list, not three. Every renderer lint runs must appear in it, so adding a
# generator without documenting it fails here rather than going unnoticed.
conventions="$repo_root/docs/architecture/repository-conventions.md"
assert_file_contains "$conventions" "## Generated artifacts"
while read -r renderer; do
  assert_file_contains "$conventions" "scripts/$renderer"
done < <(code_grep -o 'scripts/render-[a-z-]*\.py' "$repo_root/scripts/lint.sh" |
  sed 's|scripts/||' | sort -u)
assert_file_contains "$conventions" "scripts/update-starship-themes.sh"
printf 'PASS: every generator lint runs is in the generated-artifact list\n'

# --- The theme-hook extension contract is written down ----------------------

# The one genuinely reusable extension surface in the theme subsystem. Before
# this section, writing a hook meant reading the command's source and copying
# an existing hook, and the two things easiest to get wrong -- that a hook is
# sourced inside a subshell under errexit, and which boundary function to use
# -- were written down nowhere. Each name below is part of the contract, so
# removing one from the page is a change the author has to make deliberately.
theming="$repo_root/docs/workflows/theming.md"
assert_file_contains "$theming" "## Writing a theme hook"
for boundary in theme_action theme_action_required theme_action_skipped \
  theme_capability_permits theme_capability_known_absent \
  theme_note_ghostty_handled; do
  assert_file_contains "$theming" "$boundary"
done
for scoped in flavour preserve_wallpaper DOTFILES_ROOT; do
  assert_file_contains "$theming" "$scoped"
done
assert_file_contains "$theming" "errexit"
assert_file_contains "$theming" "theme-hooks.d"
printf 'PASS: the theme-hook contract states its scope, ordering and boundaries\n'

# --- Document roles are stated ---------------------------------------------

assert_file_contains "$repo_root/docs/README.md" "## Document roles"
assert_file_contains "$repo_root/docs/README.md" "reference/capability-matrix.md"
assert_file_contains "$repo_root/docs/README.md" "cheatsheets/"
printf 'PASS: the documentation index states the document roles\n'

# --- The Windows coverage table names every gate (#539, V5-02) --------------
#
# Most gates cover the four Bash platforms and not the Windows host, on
# purpose. docs/testing.md states that per gate; a gate added without a row
# would put the decision back into one file nobody reads for it.
windows_coverage() {
  python3 - "$1" "$2" <<'PY_COVERAGE'
import pathlib
import re
import sys

page, scripts = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
lines = page.read_text(encoding="utf-8").splitlines()
try:
    start = lines.index("### What the gates cover on Windows")
except ValueError:
    raise SystemExit(f"{page}: no 'What the gates cover on Windows' section")
rows = {}
for line in lines[start + 1:]:
    if line.startswith("#"):
        break
    match = re.match(r"^\| `scripts/([a-z-]+\.py)` \| ([^|]+?) \|", line)
    if match:
        rows[match.group(1)] = match.group(2)
problems = []
gates = sorted(path.name for pattern in ("validate-*.py", "render-*.py") for path in scripts.glob(pattern))
for gate in gates:
    if gate not in rows:
        problems.append(f"scripts/{gate} has no row in the Windows coverage table")
for gate, answer in rows.items():
    if gate not in gates:
        problems.append(f"the Windows coverage table lists scripts/{gate}, which is not a gate")
    if answer not in {"Yes", "No", "Partly", "Not applicable"}:
        problems.append(f"scripts/{gate}: {answer!r} is not Yes, No, Partly or Not applicable")
print("\n".join(problems))
raise SystemExit(1 if problems else 0)
PY_COVERAGE
}
run_capture windows_coverage "$repo_root/docs/testing.md" "$repo_root/scripts"
assert_success
coverage_scratch="$TEST_ROOT/windows-coverage"
mkdir -p "$coverage_scratch/scripts"
cp "$repo_root"/scripts/validate-*.py "$repo_root"/scripts/render-*.py "$coverage_scratch/scripts/"
# The obvious drift: a new gate with no row. Its name is composed, because the
# hygiene gate refuses a tracked file naming a repository path that does not
# exist.
new_gate="validate-new-gate"
: >"$coverage_scratch/scripts/$new_gate.py"
run_capture windows_coverage "$repo_root/docs/testing.md" "$coverage_scratch/scripts"
assert_failure
assert_contains "$TEST_OUTPUT" "scripts/$new_gate.py has no row in the Windows coverage table"
rm -f -- "$coverage_scratch/scripts/$new_gate.py"
# The subtle one: the row is there, and answers nothing.
sed 's/^| `scripts\/validate-actions.py` | No |/| `scripts\/validate-actions.py` | Unclear |/' \
  "$repo_root/docs/testing.md" >"$coverage_scratch/testing.md"
run_capture windows_coverage "$coverage_scratch/testing.md" "$coverage_scratch/scripts"
assert_failure
assert_contains "$TEST_OUTPUT" "scripts/validate-actions.py: 'Unclear' is not Yes, No, Partly or Not applicable"
printf 'PASS: every gate states whether the Windows host is inside it\n'

# --- The README is an entry point, not the manual --------------------------

readme_lines="$(wc -l <"$repo_root/README.md")"
if ((readme_lines > 400)); then
  _test_die "README.md is $readme_lines lines; it is an entry point, not the operating manual"
fi
assert_file_contains "$repo_root/README.md" "docs/README.md"
printf 'PASS: the README stays an entry point (%s lines)\n' "$readme_lines"


# --- A platform that ships a wallpaper hook is not described as lacking one ---
#
# The prose naming which platforms theme the desktop is the one thing no drift
# gate reads, and it fell a release behind when macOS gained a hook: four pages
# still said macOS had none while the hook was replacing the wallpaper on every
# display. Tie the claim to the artifact, so the next platform to gain a hook
# cannot leave the prose behind.
python3 - "$repo_root" <<'PY_WALLPAPER'
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1])

# The display name each platform goes by in prose. A hook whose platform is not
# listed here is a new platform: fail rather than skip, so this check cannot be
# silently outgrown.
DISPLAY = {"fedora": "Fedora", "fedora-wsl": "Fedora WSL", "macos": "macOS"}

hooks = sorted(
    root.glob("platforms/*/stow/theme-hooks/.config/dotfiles/theme-hooks.d/*.sh")
)
if not hooks:
    sys.exit("no theme hooks found; the glob in tests/test-documentation.sh is stale")

unknown = [h.stem for h in hooks if h.stem not in DISPLAY]
if unknown:
    sys.exit(
        "theme hook for an unknown platform: "
        + ", ".join(unknown)
        + "; add its prose name to DISPLAY in tests/test-documentation.sh"
    )

hooked = [h.stem for h in hooks]
wallpaper = [h.stem for h in hooks if "wallpaper" in h.read_text(encoding="utf-8")]
if sorted(wallpaper) != ["fedora", "macos"]:
    sys.exit(
        "expected exactly the Fedora and macOS hooks to set a wallpaper, found: "
        + ", ".join(sorted(wallpaper) or ["none"])
    )

# "no <platform> theme hook" in any casing.
def denies_hook(text: str, name: str) -> bool:
    return re.search(rf"\bno {re.escape(name)} theme hook\b", text, re.IGNORECASE) is not None

# A sentence saying some list of platforms has no repository-managed wallpaper.
# The name has to appear as its own item, so "Fedora WSL" in that list does not
# count as a claim about "Fedora".
DENIAL = re.compile(r"[^.]*\bno\b[^.]*repository-managed wallpaper[^.]*\.", re.IGNORECASE)

def denies_wallpaper(text: str, name: str) -> bool:
    for sentence in DENIAL.findall(text):
        flat = " ".join(sentence.split())
        for match in re.finditer(rf"\b{re.escape(name)}\b", flat, re.IGNORECASE):
            trailing = flat[match.end():]
            if name == "Fedora" and re.match(r"\s+WSL\b", trailing):
                continue
            return True
    return False

pages = sorted(root.joinpath("docs").rglob("*.md")) + [root / "README.md"]
problems = []
for page in pages:
    text = page.read_text(encoding="utf-8")
    where = page.relative_to(root)
    for platform in hooked:
        if denies_hook(text, DISPLAY[platform]):
            problems.append(f"{where}: says there is no {DISPLAY[platform]} theme hook, but {platform} ships one")
    for platform in wallpaper:
        if denies_wallpaper(text, DISPLAY[platform]):
            problems.append(
                f"{where}: says {DISPLAY[platform]} has no repository-managed wallpaper, "
                f"but its theme hook sets one"
            )

if problems:
    sys.exit("\n".join(problems))

print(f"PASS: no page denies a theme hook a platform ships ({', '.join(hooked)})")
PY_WALLPAPER

# --- The FocusGained promise has a transport ---------------------------------
#
# Two pages tell the user that refocusing the Neovim window picks up a new
# flavour, and the autocmd that does it is registered in the shared colorscheme
# fragment. Neither is worth anything inside tmux unless tmux forwards focus:
# the option defaults to off, and with it off tmux does not even ask the
# terminal for focus reporting. The promise, the consumer and the transport are
# three files that have to agree, so assert all three together.
focus_promises=(docs/troubleshooting.md docs/workflows/theming.md)
for page in "${focus_promises[@]}"; do
  assert_file_contains "$repo_root/$page" 'FocusGained'
done
assert_file_contains \
  "$repo_root/nvim-lazyvim/.config/nvim/lua/plugins/colorscheme.lua" \
  'FocusGained'
if ! grep -Eq '^set -g focus-events on$' "$repo_root/tmux/.tmux.conf"; then
  _test_die "docs promise a FocusGained reload, but tmux/.tmux.conf does not set focus-events on, so the event never reaches a pane"
fi
printf 'PASS: the documented FocusGained reload has a tmux transport\n'

# --- Counted claims are checked against the artifacts, not restated ----------
#
# Four prose claims name a number or a list that the tree already decides: the
# generators that read config/capabilities.tsv, the manifests under config/,
# the installed theme hooks, and whether a GitHub plugin exists to back the
# Octo mappings. Each was wrong on main at some point (#316), and each is wrong
# again the moment a file is added or removed, so assert them against the file
# set rather than against a remembered number.

claim_checks="$TEST_ROOT/claim-checks.py"
cat >"$claim_checks" <<'PY_CLAIMS'
"""Check the documented counts and lists against the real file set."""

import json
import pathlib
import re
import sys

WORDS = {
    "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6,
    "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11,
    "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15,
}


def spelled(page, text, pattern, what, problems):
    """The single spelled-out number in `pattern`, or None with a problem logged."""
    found = re.findall(pattern, text, re.IGNORECASE)
    if len(found) != 1:
        problems.append(
            f"{page}: expected exactly one sentence stating {what}, found {len(found)}"
        )
        return None
    word = found[0].lower()
    if word not in WORDS:
        problems.append(f"{page}: cannot read {word!r} as a number in the {what}")
        return None
    return WORDS[word]


def generators(root, problems):
    page = "docs/capabilities.md"
    text = (root / page).read_text(encoding="utf-8")
    reading = sorted(
        path.name
        for path in (root / "scripts").glob("render-*.py")
        if "capabilities.tsv" in path.read_text(encoding="utf-8")
    )
    named = sorted(set(re.findall(r"scripts/(render-[a-z-]+\.py)", text)))
    for name in sorted(set(reading) - set(named)):
        problems.append(
            f"{page}: scripts/{name} reads config/capabilities.tsv but the page "
            f"does not tell a contributor to regenerate it"
        )
    for name in sorted(set(named) - set(reading)):
        problems.append(
            f"{page}: names scripts/{name}, which does not read config/capabilities.tsv"
        )
    stated = spelled(
        page, text, r"\b([A-Za-z]+) generators read `config/capabilities\.tsv`",
        "how many generators read config/capabilities.tsv", problems,
    )
    if stated is not None and stated != len(reading):
        problems.append(
            f"{page}: says {stated} generators read config/capabilities.tsv, "
            f"but {len(reading)} do: {', '.join(reading)}"
        )


def manifests(root, problems):
    page = "README.md"
    text = (root / page).read_text(encoding="utf-8")
    present = sorted(path.name for path in (root / "config").glob("*.tsv"))
    stated = spelled(
        page, text, r"\b([A-Za-z]+) manifests under `config/`",
        "how many manifests config/ holds", problems,
    )
    if stated is not None and stated != len(present):
        problems.append(
            f"{page}: says {stated} manifests under config/, but it holds "
            f"{len(present)}: {', '.join(present)}"
        )
    tabled = sorted(set(re.findall(r"^\| `config/([a-z-]+\.tsv)` \|", text, re.M)))
    for name in sorted(set(present) - set(tabled)):
        problems.append(f"{page}: the manifest table does not list config/{name}")
    for name in sorted(set(tabled) - set(present)):
        problems.append(f"{page}: the manifest table lists config/{name}, which does not exist")


def hooks(root, problems):
    page = "docs/workflows/theming.md"
    text = (root / page).read_text(encoding="utf-8")
    shipped = sorted(
        path.stem
        for path in root.glob(
            "platforms/*/stow/theme-hooks/.config/dotfiles/theme-hooks.d/*.sh"
        )
    )
    stated = spelled(
        page, text, r"\ball ([A-Za-z]+) existing hooks\b",
        "how many theme hooks exist", problems,
    )
    if stated is not None and stated != len(shipped):
        problems.append(
            f"{page}: says all {stated} existing hooks, but platforms/ ships "
            f"{len(shipped)}: {', '.join(shipped)}"
        )


def octo(root, problems):
    page = "docs/workflows/git.md"
    text = (root / page).read_text(encoding="utf-8")
    locks = sorted(root.glob("nvim-lazyvim/.config/nvim/**/lazy-lock.json"))
    if not locks:
        problems.append("no lazy-lock.json found; the Octo check would pass vacuously")
        return
    installed = sorted(
        {
            name
            for lock in locks
            for name in json.loads(lock.read_text(encoding="utf-8"))
            if "octo" in name.lower()
        }
    )
    documented = sorted({b for b in ("<leader>gp", "<leader>gi") if b in text})
    if not installed and documented:
        problems.append(
            f"{page}: documents {', '.join(documented)}, which only octo.nvim "
            f"provides, but no lazy-lock.json installs it"
        )
    if installed and re.search(r"Octo[^.]*not installed", text):
        problems.append(
            f"{page}: says Octo is not installed, but a lockfile pins "
            f"{', '.join(installed)}"
        )


def main():
    root = pathlib.Path(sys.argv[1])
    which = sys.argv[2]
    problems = []
    {"generators": generators, "manifests": manifests, "hooks": hooks, "octo": octo}[
        which
    ](root, problems)
    if problems:
        print("\n".join(problems))
        return 1
    print(f"PASS: the documented {which} match the tree")
    return 0


raise SystemExit(main())
PY_CLAIMS

for claim in generators manifests hooks octo; do
  run_capture python3 "$claim_checks" "$repo_root" "$claim"
  assert_success
done
printf 'PASS: every counted documentation claim matches the tree\n'

# Negative controls. Each doctors one page, or the tree the page describes, and
# requires the check to name the drift.
claim_scratch="$TEST_ROOT/claims"
mkdir -p "$claim_scratch"

# sed_in_place <script> <file>: an in-place sed edit that BSD and GNU sed both
# read the same way. Their -i disagree on the backup suffix -- GNU takes it
# attached and optional, BSD requires one as the next argument -- so BSD reads
# `sed -i 's/.../' page` as a suffix and a script named after the page, and the
# page is never doctored. The Octo case inserts with the POSIX `i\` rather than
# a `\n` in the replacement, which only GNU turns into a newline.
sed_in_place() {
  sed "$1" "$2" >"$claim_scratch/sed-in-place" &&
    cat "$claim_scratch/sed-in-place" >"$2"
}

claim_negative() {
  local claim="$1" page="$2" needle="$3" backup
  shift 3
  backup="$claim_scratch/$(basename "$page").$claim"
  cp "$repo_root/$page" "$backup"
  "$@"
  run_capture python3 "$claim_checks" "$repo_root" "$claim"
  cp "$backup" "$repo_root/$page"
  assert_failure
  assert_contains "$TEST_OUTPUT" "$needle"
}

# One generator dropped from the list step 4 hands a contributor.
claim_negative generators docs/capabilities.md \
  'scripts/render-file-ownership.py reads config/capabilities.tsv but the page does not tell a contributor to regenerate it' \
  sed_in_place '/render-file-ownership\.py/d' "$repo_root/docs/capabilities.md"

# The generator count left behind after a seventh generator is added.
claim_negative generators docs/capabilities.md \
  'says 7 generators read config/capabilities.tsv, but 6 do' \
  sed_in_place 's/^   Six generators read/   Seven generators read/' \
  "$repo_root/docs/capabilities.md"

# The manifest count the README carried while config/ already held one more.
claim_negative manifests README.md \
  'says 11 manifests under config/, but it holds 12' \
  sed_in_place 's/^Twelve manifests under/Eleven manifests under/' "$repo_root/README.md"

# A manifest that exists but never made it into the table.
claim_negative manifests README.md \
  'the manifest table does not list config/tool-floors.tsv' \
  sed_in_place '/^| `config\/tool-floors\.tsv` |/d' "$repo_root/README.md"

# The hook count left behind when the third hook was added.
claim_negative hooks docs/workflows/theming.md \
  'says all 2 existing hooks, but platforms/ ships 3: fedora, fedora-wsl, macos' \
  sed_in_place 's/as all three existing hooks/as all two existing hooks/' \
  "$repo_root/docs/workflows/theming.md"

# The Octo mappings, restored to a page whose lockfiles install no Octo.
claim_negative octo docs/workflows/git.md \
  'documents <leader>gi, <leader>gp, which only octo.nvim provides, but no lazy-lock.json installs it' \
  sed_in_place '/^<leader>gB    open current file\/line on GitHub$/i\
<leader>gp    GitHub pull requests\
<leader>gi    GitHub issues' \
  "$repo_root/docs/workflows/git.md"

printf 'PASS: each counted-claim check fails on its own drift\n'

# --- The gitleaks allowlist rationale states no commit count (#539, V5-28) ---
#
# .gitleaks.toml justified its empty allowlist with "all 604 commits of history
# scan clean" while the scanner reported 659 and the branch held 1035: a count
# of a history that grows with every merge, which nothing re-derived. The
# claim is that the history scans clean, and ./scripts/scan-secrets.sh is what
# proves it on every run, so the file states no number at all.
commit_count_claims() {
  python3 - "$1" <<'PY_COMMITS'
import pathlib
import re
import sys

text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
counted = re.compile(
    r"\b(?:\d[\d,]*|(?:[a-z]+[ -])*(?:hundred|thousand))\s+(?:\w+\s+){0,2}commits\b",
    re.IGNORECASE,
)
for number, line in enumerate(text.splitlines(), 1):
    if counted.search(line):
        print(f"{sys.argv[1]}:{number}: states a count of commits: {line.strip()}")
PY_COMMITS
}
run_capture commit_count_claims "$repo_root/.gitleaks.toml"
assert_success
assert_eq '' "$TEST_OUTPUT" '.gitleaks.toml states no count of commits'

commit_scratch="$TEST_ROOT/gitleaks-claims"
mkdir -p "$commit_scratch"
# The obvious drift: the number the file carried, put back.
sed 's/the working tree and its whole history scan/the working tree and all 604 commits of history scan/' \
  "$repo_root/.gitleaks.toml" >"$commit_scratch/digits.toml"
run_capture commit_count_claims "$commit_scratch/digits.toml"
assert_contains "$TEST_OUTPUT" 'states a count of commits'
# The subtle drift: the same claim spelled out, with a word between.
sed 's/the working tree and its whole history scan/the working tree and six hundred reachable commits scan/' \
  "$repo_root/.gitleaks.toml" >"$commit_scratch/words.toml"
run_capture commit_count_claims "$commit_scratch/words.toml"
assert_contains "$TEST_OUTPUT" 'states a count of commits'
printf 'PASS: the gitleaks allowlist rationale states no commit count\n'

printf '\nAll documentation checks passed.\n'
