#!/usr/bin/env bash
# The helper that starts a manual acceptance record.
#
# It runs in a fixture repository holding the real template, checklists and
# validator, against fake macOS and Linux machines. Each fake probe also
# prints, or sits beside, the identifiers a record must never carry -- a serial
# number and a hardware UUID -- so a reader that takes one line too many fails
# here rather than in a public record.
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/test.sh
source "$repo_root/tests/lib/test.sh"

test_install_cleanup_trap
test_isolate_path git python3

acceptance_rel="docs/testing/manual-acceptance"
serial="C02FAKESERIAL"
hardware_uuid="00000000-1111-2222-3333-444444444444"

test_new_root
suite_root="$TEST_ROOT"
: >"$suite_root/gitconfig"
export HOME="$suite_root/home"
export GIT_CONFIG_GLOBAL="$suite_root/gitconfig"
export GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=fixture@example.invalid
export GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=fixture@example.invalid
export GIT_AUTHOR_DATE=2026-01-15T12:00:00+00:00
export GIT_COMMITTER_DATE=2026-01-15T12:00:00+00:00
base_path="$PATH"

# fake_machine KERNEL: put fake probes for a Darwin or Linux machine first on
# PATH, and point DMI_ROOT and OS_RELEASE_FILE at fake files.
fake_machine() {
  local kernel="$1" fake="$TEST_ROOT/fake-bin"
  mkdir -p "$fake"
  cat >"$fake/uname" <<EOF
#!/bin/sh
case "\$1" in
  -s) echo $kernel ;;
  -r) echo 7.1.4-200.fc44.x86_64 ;;
esac
EOF
  if [[ "$kernel" == Darwin ]]; then
    cat >"$fake/system_profiler" <<EOF
#!/bin/sh
cat <<'OUT'
Hardware:

    Hardware Overview:

      Model Name: MacBook Pro
      Model Identifier: Mac17,8
      Chip: Apple M5 Pro
      System Firmware Version: 20457.1.29
      OS Loader Version: 20457.1.29
      Serial Number (system): $serial
      Hardware UUID: $hardware_uuid
      Provisioning UDID: 00008132-000A1B2C3D4E5F60
OUT
EOF
    cat >"$fake/sw_vers" <<'EOF'
#!/bin/sh
case "$1" in
  -productName) echo macOS ;;
  -productVersion) echo 27.0.1 ;;
  -buildVersion) echo 26A434 ;;
esac
EOF
    cat >"$fake/aerospace" <<'EOF'
#!/bin/sh
echo 'aerospace CLI client version: 0.21.3-Beta d56e1637c3a1ed660d0cadd7534e94fb3218d1c3'
echo 'AeroSpace.app server version: 0.21.3-Beta d56e1637c3a1ed660d0cadd7534e94fb3218d1c3'
EOF
  else
    export DMI_ROOT="$TEST_ROOT/dmi"
    mkdir -p "$DMI_ROOT"
    printf 'ASUSTeK COMPUTER INC.\n' >"$DMI_ROOT/sys_vendor"
    printf 'ROG Zephyrus G14 GA402XZ_GA402XZ\n' >"$DMI_ROOT/product_name"
    printf 'GA402XZ\n' >"$DMI_ROOT/board_name"
    printf 'GA402XZ.318\n' >"$DMI_ROOT/bios_version"
    printf '%s\n' "$serial" >"$DMI_ROOT/product_serial"
    printf '%s\n' "$hardware_uuid" >"$DMI_ROOT/product_uuid"
    export OS_RELEASE_FILE="$TEST_ROOT/os-release"
    printf 'NAME="Fedora Linux"\nPRETTY_NAME="Fedora Linux 44 (KDE Plasma Desktop Edition)"\n' >"$OS_RELEASE_FILE"
    printf '#!/bin/sh\necho "plasmashell 6.4.5"\n' >"$fake/plasmashell"
    printf '#!/bin/sh\necho "sway version 1.11"\n' >"$fake/sway"
  fi
  chmod +x "$fake"/*
  export PATH="$fake:$base_path"
}

# new_tree KERNEL PLATFORM SELECTION: a fixture repository with the real
# helper, validator, template and checklists, installed at its only commit
# with SELECTION. Sets $tree, $sha, $helper and XDG_STATE_HOME.
new_tree() {
  local kernel="$1" platform="$2" selection="$3"
  test_new_root
  unset DMI_ROOT OS_RELEASE_FILE
  tree="$TEST_ROOT/tree"
  mkdir -p "$tree/scripts" "$tree/$acceptance_rel"
  cp "$repo_root/scripts/new-acceptance-record.py" "$repo_root/scripts/validate-acceptance-records.py" "$tree/scripts/"
  cp "$repo_root/$acceptance_rel"/{README.md,template.md,macos.md,fedora-asus.md,windows-host.md} "$tree/$acceptance_rel/"
  git -C "$tree" init --quiet --initial-branch=main
  git -C "$tree" add -A
  git -C "$tree" commit --quiet -m "Add the acceptance records"
  sha="$(git -C "$tree" rev-parse HEAD)"
  helper="$tree/scripts/new-acceptance-record.py"

  export XDG_STATE_HOME="$TEST_ROOT/state"
  mkdir -p "$XDG_STATE_HOME/dotfiles"
  local rerun="./install.sh --platform $platform"
  local pair
  IFS=, read -ra pairs <<<"$selection"
  for pair in "${pairs[@]}"; do
    if [[ "${pair#*:}" == true ]]; then rerun+=" --${pair%%:*}"; fi
  done
  cat >"$XDG_STATE_HOME/dotfiles/install.conf" <<EOF
schema_version=2
status=installed
platform=$platform
revision=$sha
rerun=$rerun --non-interactive
selection=$selection
EOF
  fake_machine "$kernel"
}

# helper_run ARGS...: run the helper, keeping its standard output in $stdout
# and its standard error in $stderr.
helper_run() {
  status=0
  stdout="$(python3 "$helper" "$@" 2>"$TEST_ROOT/stderr")" || status=$?
  stderr="$(cat "$TEST_ROOT/stderr")"
}

today="$(date +%F)"

# --- macOS ---------------------------------------------------------------

new_tree Darwin macos "theme:mocha,containers:true,tailscale:true,dictation:true"
helper_run macos.md
assert_eq "$status" 0
assert_contains "$stdout" "| Commit | \`$sha\` |"
assert_contains "$stdout" "| Date | \`$today\` |"
assert_contains "$stdout" "| Hardware | MacBook Pro (Mac17,8), Apple M5 Pro |"
assert_contains "$stdout" "| Firmware | System firmware 20457.1.29 |"
assert_contains "$stdout" "| Operating system | macOS 27.0.1 (26A434) |"
assert_contains "$stdout" "| Desktop versions | AeroSpace 0.21.3-Beta |"
assert_contains "$stdout" "| Installer command | \`./install.sh --platform macos --containers --tailscale --dictation --non-interactive\` |"
assert_contains "$stdout" "| Selected options | theme:mocha,containers:true,tailscale:true,dictation:true |"
assert_contains "$stdout" "| MAC-01 | | |"
assert_contains "$stdout" "| MAC-12 | | |"
assert_not_contains "$stdout" "Kernel version"
assert_not_contains "$stdout" "Guidance"
assert_not_contains "$stdout" "Copy this file"
assert_contains "$stderr" "Save this as $acceptance_rel/records/$today-macos-${sha:0:7}.md"
assert_not_contains "$stderr" "WARNING"
printf 'PASS: a macOS record is pre-filled from the machine and its installation state\n'

for leaked in "$serial" "$hardware_uuid" "00008132" "Serial" "UUID" "UDID"; do
  assert_not_contains "$stdout" "$leaked"
  assert_not_contains "$stderr" "$leaked"
done
printf 'PASS: the serial number, hardware UUID and provisioning UDID System Information prints stay out\n'

# The record it prints fails the gate until every item has an outcome, and
# passes once they do: the Record table it filled in is complete.
record="$tree/$acceptance_rel/records/$today-macos-${sha:0:7}.md"
mkdir -p "$(dirname -- "$record")"
printf '%s\n' "$stdout" >"$record"
run_capture python3 "$tree/scripts/validate-acceptance-records.py" --root "$tree"
assert_failure
assert_contains "$TEST_OUTPUT" "MAC-01: outcome must be one of"
python3 - "$record" <<'PY'
import pathlib, re, sys
path = pathlib.Path(sys.argv[1])
text = re.sub(r"^\| (MAC-\d\d) \| \| \|$", r"| \1 | not observed | fixture |", path.read_text(), flags=re.M)
path.write_text(text)
PY
run_capture python3 "$tree/scripts/validate-acceptance-records.py" --root "$tree"
assert_success
printf 'PASS: the printed record fails the gate until every outcome is filled in, then passes\n'

# --- Linux ---------------------------------------------------------------

new_tree Linux fedora "theme:mocha,hardware:ga402xz,secure-boot:true,sway:true"
helper_run fedora-asus
assert_eq "$status" 0
assert_contains "$stdout" "| Checklist | \`fedora-asus.md\` |"
assert_contains "$stdout" "| Hardware | ASUSTeK COMPUTER INC. ROG Zephyrus G14 GA402XZ_GA402XZ (board GA402XZ) |"
assert_contains "$stdout" "| Firmware | BIOS GA402XZ.318 |"
assert_contains "$stdout" "| Operating system | Fedora Linux 44 (KDE Plasma Desktop Edition) |"
assert_contains "$stdout" "| Kernel version | 7.1.4-200.fc44.x86_64 |"
assert_contains "$stdout" "| Desktop versions | Plasma 6.4.5, Sway 1.11 |"
assert_contains "$stdout" "| FED-01 | | |"
assert_not_contains "$stdout" "$serial"
assert_not_contains "$stdout" "$hardware_uuid"
printf 'PASS: a Fedora record is pre-filled from DMI, os-release and the desktops, without the serial or UUID files\n'

# --- What it refuses, and what it warns about ------------------------------

new_tree Linux fedora "theme:mocha"
helper_run macos.md
assert_eq "$status" 2
assert_eq "$stdout" ""
assert_contains "$stderr" "macos.md describes a Darwin machine, but this one runs Linux"
printf 'PASS: a checklist for another kind of machine is refused\n'

helper_run windows-host.md
assert_eq "$status" 2
assert_contains "$stderr" "windows-host.md is filled in by hand"
helper_run template.md
assert_eq "$status" 2
assert_contains "$stderr" "template.md is not a checklist"
printf 'PASS: the Windows host checklist and non-checklists are refused\n'

new_tree Darwin macos "theme:mocha"
printf 'local\n' >"$tree/untracked.txt"
sed -i.bak "s/^revision=.*/revision=0123456789abcdef0123456789abcdef01234567/" "$XDG_STATE_HOME/dotfiles/install.conf"
helper_run macos.md
assert_eq "$status" 0
assert_contains "$stderr" "WARNING: the checkout has uncommitted changes"
assert_contains "$stderr" "WARNING: the installed revision is 0123456789abcdef0123456789abcdef01234567, not HEAD"
printf 'PASS: an unclean checkout and an installed revision other than HEAD are warned about\n'

new_tree Darwin macos "theme:mocha"
rm -- "$XDG_STATE_HOME/dotfiles/install.conf"
helper_run macos.md
assert_eq "$status" 0
assert_contains "$stderr" "WARNING: no installation state was found"
assert_contains "$stdout" "| Installer command | \`<the exact install command line"
printf 'PASS: without installation state the installer fields keep their placeholders\n'

# A value that looks like personal data is never printed, even when it came
# from a source that should not carry any.
new_tree Darwin macos "theme:mocha"
sed -i.bak "s/Chip: Apple M5 Pro/Chip: someone@example.org/" "$TEST_ROOT/fake-bin/system_profiler"
helper_run macos.md
assert_eq "$status" 1
assert_eq "$stdout" ""
assert_contains "$stderr" "an email address"
assert_not_contains "$stderr" "someone@example.org"
printf 'PASS: a record that would fail the personal-data check is not printed\n'
