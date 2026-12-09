#!/usr/bin/env bash
# The optional email profile (issue #565).
#
# The installers are exercised through --dry-run, so nothing is installed: the
# flag rules, what a run selects and what it records for ./install.sh --rerun
# are what the first half is about. The second half drives the stowed client
# configuration through the real `theme` command and the real verifier, with
# the pinned upstream theme files staged from fixtures of the same digests, so
# a flavour switch and a verifier failure on the wrong flavour are both
# observed rather than assumed.
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/test.sh
source "$repo_root/tests/lib/test.sh"

test_install_cleanup_trap

new_machine() {
  test_new_root
  machine="$TEST_ROOT"
  mkdir -p "$machine/config/dotfiles" "$machine/state/dotfiles"
}

dry_run() {
  local platform="$1"
  shift
  run_capture env \
    HOME="$machine/home" \
    XDG_CONFIG_HOME="$machine/config" \
    XDG_DATA_HOME="$machine/data" \
    XDG_STATE_HOME="$machine/state" \
    XDG_CACHE_HOME="$machine/cache" \
    bash "$repo_root/platforms/$platform/install.sh" --dry-run "$@"
}

# A usage error is status 2 and names the rule it broke.
assert_usage_error() {
  local expected="$1"
  assert_status 2
  assert_contains "$TEST_OUTPUT" "$expected"
  assert_not_contains "$TEST_OUTPUT" 'installation plan'
}

# Record a successful install whose remembered selection is the manifest's
# defaults with the given option:value pairs in place of theirs.
record_remembered() {
  local platform="$1" selection="" option value pair
  shift
  while IFS= read -r option; do
    value="$(awk -F '\t' -v p="$platform" -v o="$option" \
      'NR > 1 && $1 == p && $2 == o { print $6; exit }' \
      "$repo_root/config/install-options.tsv")"
    [[ "$value" != auto ]] || value=false
    for pair in "$@"; do
      [[ "${pair%%:*}" != "$option" ]] || value="${pair#*:}"
    done
    selection+="${selection:+,}$option:$value"
  done < <(awk -F '\t' -v p="$platform" 'NR > 1 && $1 == p { print $2 }' \
    "$repo_root/config/install-options.tsv")

  cat >"$machine/state/dotfiles/install.conf" <<EOF
schema_version=2
profile=install
status=installed
platform=$platform
requested_capabilities=base
observed_capabilities=base
external_assurance=not-recorded
repository=local-checkout
revision=testrevision
provenance=capability-manifest@testrevision
selection=$selection
last_successful_selection=$selection
last_successful_platform=$platform
last_successful_at=2026-01-01T00:00:00Z
selection_schema=1
EOF
}

# --- Flag rules, on every installer that offers the profile ---------------------

for platform in fedora macos; do
  new_machine
  dry_run "$platform" --email
  assert_usage_error '--email needs a mail client: add --aerc, --thunderbird, or both'
  for flag in --aerc --no-aerc --thunderbird --no-thunderbird; do
    dry_run "$platform" "$flag"
    assert_usage_error "$flag requires --email"
    dry_run "$platform" --no-email "$flag"
    assert_usage_error "$flag requires --email"
  done
  # Turning the only possible client off leaves nothing to install.
  dry_run "$platform" --email --no-aerc --no-thunderbird
  assert_usage_error '--email selects no mail client'
done

new_machine
dry_run fedora-wsl --email
assert_usage_error '--email needs a mail client: add --aerc'
assert_not_contains "$TEST_OUTPUT" 'thunderbird'
for flag in --aerc --no-aerc; do
  dry_run fedora-wsl "$flag"
  assert_usage_error "$flag requires --email"
done
# Thunderbird is refused as unsupported on Fedora WSL, not silently ignored,
# with or without --email, and in either spelling.
for args in '--thunderbird' '--no-thunderbird' '--email --aerc --thunderbird'; do
  # shellcheck disable=SC2086 # Each case is a list of separate flags.
  dry_run fedora-wsl $args
  assert_usage_error 'is not supported on Fedora WSL'
done
printf 'PASS: every installer enforces the email flag rules with a usage error\n'

# --- What a run selects and records ---------------------------------------------

stow_command() {
  case "$1" in
  fedora) printf 'platforms/fedora/scripts/stow.sh' ;;
  fedora-wsl) printf 'platforms/fedora-wsl/scripts/stow.sh' ;;
  macos) printf 'platforms/macos/scripts/stow.sh --aerospace' ;;
  esac
}
email_command() {
  case "$1" in
  fedora | fedora-wsl) printf 'platforms/fedora/scripts/install-email.sh' ;;
  macos) printf 'platforms/macos/scripts/install-email.sh' ;;
  esac
}

for platform in fedora macos; do
  new_machine
  dry_run "$platform"
  assert_success
  assert_contains "$TEST_OUTPUT" 'email:false,aerc:inherit,thunderbird:inherit'
  assert_not_contains "$TEST_OUTPUT" '[email]'

  dry_run "$platform" --email --aerc
  assert_success
  assert_contains "$TEST_OUTPUT" 'email:true,aerc:true,thunderbird:false'
  assert_contains "$TEST_OUTPUT" "$(email_command "$platform") --aerc;"
  assert_contains "$TEST_OUTPUT" "$(stow_command "$platform") --aerc"$'\n'
  assert_contains "$TEST_OUTPUT" '--email --aerc --no-thunderbird'

  dry_run "$platform" --email --thunderbird
  assert_success
  assert_contains "$TEST_OUTPUT" 'email:true,aerc:false,thunderbird:true'
  assert_contains "$TEST_OUTPUT" "$(email_command "$platform") --thunderbird;"
  assert_contains "$TEST_OUTPUT" "$(stow_command "$platform") --thunderbird"$'\n'

  dry_run "$platform" --email --aerc --thunderbird
  assert_success
  assert_contains "$TEST_OUTPUT" 'email:true,aerc:true,thunderbird:true'
  assert_contains "$TEST_OUTPUT" "$(email_command "$platform") --aerc --thunderbird;"
  assert_contains "$TEST_OUTPUT" "$(stow_command "$platform") --aerc --thunderbird"$'\n'
  assert_contains "$TEST_OUTPUT" 'Email client: Thunderbird:'
done

new_machine
dry_run fedora-wsl --email --aerc
assert_success
assert_contains "$TEST_OUTPUT" 'email:true,aerc:true'
assert_not_contains "$TEST_OUTPUT" 'thunderbird'
assert_contains "$TEST_OUTPUT" 'platforms/fedora/scripts/install-email.sh --aerc;'
assert_contains "$TEST_OUTPUT" 'platforms/fedora-wsl/scripts/stow.sh --aerc'
printf 'PASS: each client alone and both together select, stow and record what was asked\n'

# --- A rerun keeps the recorded selection ---------------------------------------
#
# ./install.sh --rerun replays the recorded selection as flags, so a recorded
# email selection has to come back as flags the parser accepts -- including a
# recorded "off", which must not turn into client flags that require --email.

for platform in fedora macos; do
  new_machine
  record_remembered "$platform" email:true aerc:true thunderbird:true
  run_capture env HOME="$machine/home" XDG_CONFIG_HOME="$machine/config" \
    XDG_DATA_HOME="$machine/data" XDG_STATE_HOME="$machine/state" \
    XDG_CACHE_HOME="$machine/cache" \
    bash "$repo_root/install.sh" --platform "$platform" --rerun --dry-run
  assert_success
  assert_contains "$TEST_OUTPUT" 'email:true,aerc:true,thunderbird:true'
  assert_contains "$TEST_OUTPUT" "$(email_command "$platform") --aerc --thunderbird;"

  # A client flag left out keeps the recorded client: --no-thunderbird drops
  # Thunderbird and keeps aerc, and uninstalls nothing.
  dry_run "$platform" --email --no-thunderbird
  assert_success
  assert_contains "$TEST_OUTPUT" 'email:true,aerc:true,thunderbird:false'
  assert_contains "$TEST_OUTPUT" "$(email_command "$platform") --aerc;"

  dry_run "$platform" --email --no-aerc
  assert_success
  assert_contains "$TEST_OUTPUT" 'email:true,aerc:false,thunderbird:true'

  # --no-email turns the whole choice off, and its record replays.
  dry_run "$platform" --no-email
  assert_success
  assert_contains "$TEST_OUTPUT" 'email:false,aerc:inherit,thunderbird:inherit'
  assert_not_contains "$TEST_OUTPUT" '[email]'
  record_remembered "$platform" email:false aerc:inherit thunderbird:inherit
  run_capture env HOME="$machine/home" XDG_CONFIG_HOME="$machine/config" \
    XDG_DATA_HOME="$machine/data" XDG_STATE_HOME="$machine/state" \
    XDG_CACHE_HOME="$machine/cache" \
    bash "$repo_root/install.sh" --platform "$platform" --rerun --dry-run
  assert_success
  assert_contains "$TEST_OUTPUT" 'email:false,aerc:inherit,thunderbird:inherit'
  # Nothing recorded to keep: --email with only an off flag selects nothing.
  dry_run "$platform" --email --no-thunderbird
  assert_usage_error '--email selects no mail client'
done

new_machine
record_remembered fedora-wsl email:true aerc:true
run_capture env HOME="$machine/home" XDG_CONFIG_HOME="$machine/config" \
  XDG_DATA_HOME="$machine/data" XDG_STATE_HOME="$machine/state" \
  XDG_CACHE_HOME="$machine/cache" \
  bash "$repo_root/install.sh" --platform fedora-wsl --rerun --dry-run
assert_success
assert_contains "$TEST_OUTPUT" 'email:true,aerc:true'
assert_contains "$TEST_OUTPUT" 'platforms/fedora/scripts/install-email.sh --aerc;'
printf 'PASS: a rerun keeps the recorded email selection, and an omitted client flag keeps its client\n'

# --- The theme command restyles each installed client ---------------------------

theme_command="$repo_root/bin/.local/bin/theme"
fixtures="$repo_root/tests/fixtures/email"

# A machine with the email profile installed as the installer leaves it: the
# client packages stowed the way platforms/*/scripts/stow.sh links them, the
# pinned upstream themes in the data directory, and email.conf naming the
# clients. The clients themselves are stubs that answer their version probe.
email_machine() {
  local client package_root relative
  new_machine
  mock_bin="$machine/mock-bin"
  mkdir -p "$mock_bin"
  for client in "$@"; do
    package_root="$repo_root/$client"
    while IFS= read -r relative; do
      mkdir -p "$machine/home/$(dirname "$relative")"
      ln -s "$package_root/$relative" "$machine/home/$relative"
    done < <(cd "$package_root" && find . -type f | sed 's#^\./##')
    printf '#!/bin/sh\necho "%s 1.0"\n' "$client" >"$mock_bin/$client"
    chmod +x "$mock_bin/$client"
  done
  # Stow targets $HOME; this suite's XDG_CONFIG_HOME is $HOME/.config.
  rm -rf "$machine/config"
  ln -s "$machine/home/.config" "$machine/config"
  mkdir -p "$machine/home/.config/dotfiles"
  if [[ " $* " == *" aerc "* ]]; then
    mkdir -p "$machine/data/dotfiles/email/aerc"
    cp "$fixtures"/catppuccin-aerc/catppuccin-* "$machine/data/dotfiles/email/aerc/"
  fi
  if [[ " $* " == *" thunderbird "* ]]; then
    local xpi_dir="$machine/data/dotfiles/email/thunderbird/$thunderbird_commit" flavour
    mkdir -p "$xpi_dir" "$machine/Applications/Thunderbird.app" "$machine/etc/thunderbird/policies"
    for flavour in latte frappe macchiato mocha; do
      cp "$fixtures/catppuccin-thunderbird/$flavour-mauve.xpi" "$xpi_dir/catppuccin-$flavour-mauve.xpi"
    done
    # What platforms/fedora/scripts/install-email.sh links once, with sudo.
    ln -s "$machine/home/.config/dotfiles/thunderbird-policies.json" \
      "$machine/etc/thunderbird/policies/policies.json"
  fi
  # The platform the client hooks see, and a macOS preferences store: one
  # file per key, so both Thunderbird routes run on any host.
  mkdir -p "$machine/defaults"
  cat >"$mock_bin/uname" <<'STUB'
#!/bin/sh
[ "$1" = -s ] && { echo "${MOCK_UNAME:-Linux}"; exit 0; }
exec /usr/bin/uname "$@"
STUB
  cat >"$mock_bin/defaults" <<'STUB'
#!/bin/sh
case "$1" in
write) [ "$4" = -bool ] && value=1 || value="$4"; printf '%s\n' "$value" >"$MOCK_DEFAULTS/$3" ;;
read) cat "$MOCK_DEFAULTS/$3" 2>/dev/null ;;
*) exit 1 ;;
esac
STUB
  chmod +x "$mock_bin/uname" "$mock_bin/defaults"
  printf 'schema_version=2\nprofile=email\nstatus=installed\nclients=%s\n' \
    "$(IFS=,; printf '%s' "$*")" >"$machine/home/.config/dotfiles/email.conf"
}

run_in_machine() {
  run_capture env \
    HOME="$machine/home" \
    XDG_CONFIG_HOME="$machine/home/.config" \
    XDG_DATA_HOME="$machine/data" \
    XDG_STATE_HOME="$machine/state" \
    XDG_CACHE_HOME="$machine/cache" \
    PATH="$mock_bin:$PATH" \
    MOCK_UNAME="${MOCK_UNAME:-Linux}" \
    MOCK_DEFAULTS="$machine/defaults" \
    DOTFILES_APPLICATIONS_DIR="$machine/Applications" \
    DOTFILES_THUNDERBIRD_SYSTEM_POLICY="$machine/etc/thunderbird/policies/policies.json" \
    "$@"
}

thunderbird_commit="$(sed -n 's/^EMAIL_THUNDERBIRD_THEME_COMMIT="\(.*\)"$/\1/p' "$repo_root/common/lib/email.sh")"

aerc_derived="dotfiles/aerc-styleset"

email_machine aerc
run_in_machine "$theme_command" mocha
assert_success
assert_files_identical "$machine/home/.config/$aerc_derived" "$fixtures/catppuccin-aerc/catppuccin-mocha"
assert_contains "$TEST_OUTPUT" 'aerc: run :reload in a running aerc'
run_in_machine "$theme_command" latte
assert_success
assert_files_identical "$machine/home/.config/$aerc_derived" "$fixtures/catppuccin-aerc/catppuccin-latte"
# aerc.conf really names the derived file, so this is the styleset aerc loads.
assert_file_line "$repo_root/aerc/.config/aerc/aerc.conf" 'stylesets-dirs=~/.config/dotfiles'
assert_file_line "$repo_root/aerc/.config/aerc/aerc.conf" 'styleset-name=aerc-styleset'
printf 'PASS: theme rewrites the styleset aerc reads for every flavour switch\n'

# A selected client whose theme cannot be applied is a failed hook in the exit-3
# summary, not a silent stale flavour.
rm "$machine/data/dotfiles/email/aerc/catppuccin-mocha"
run_in_machine "$theme_command" mocha
assert_status 3
assert_contains "$TEST_OUTPUT" 'email:aerc'
# A machine without the client does not fail theme, even with the hook stowed.
rm "$mock_bin/aerc"
run_in_machine "$theme_command" latte
assert_success
assert_contains "$TEST_OUTPUT" 'aerc is not installed'
# And one without the email profile at all is untouched.
new_machine
mkdir -p "$machine/home/.config/dotfiles"
run_capture env HOME="$machine/home" XDG_CONFIG_HOME="$machine/home/.config" \
  XDG_DATA_HOME="$machine/data" XDG_STATE_HOME="$machine/state" \
  "$theme_command" frappe
assert_success
assert_path_missing "$machine/home/.config/$aerc_derived"
printf 'PASS: a client that fails to restyle is reported, and a machine without one is not failed\n'

# --- The verifier checks the current flavour, and can fail --------------------

email_machine aerc
run_in_machine "$theme_command" macchiato
assert_success
run_in_machine "$repo_root/common/verify-email.sh"
assert_success
assert_contains "$TEST_OUTPUT" 'aerc is themed catppuccin-macchiato'

# The recorded flavour moves on without the client following it.
printf 'mocha\n' >"$machine/home/.config/dotfiles/theme"
run_in_machine "$repo_root/common/verify-email.sh"
assert_failure
assert_contains "$TEST_OUTPUT" 'aerc is not themed catppuccin-mocha'

# A pinned file that no longer matches its digest fails on its own.
run_in_machine "$theme_command" mocha
assert_success
printf 'tampered\n' >>"$machine/data/dotfiles/email/aerc/catppuccin-frappe"
run_in_machine "$repo_root/common/verify-email.sh"
assert_failure
assert_contains "$TEST_OUTPUT" 'Pinned Catppuccin frappe aerc styleset is missing or does not match its digest'
printf 'PASS: the verifier checks aerc wears the current flavour and fails on the wrong one\n'

# --- Thunderbird: the policy that selects its theme follows every switch ---------

thunderbird_xpi() { printf '%s/dotfiles/email/thunderbird/%s/catppuccin-%s-mauve.xpi' "$machine/data" "$thunderbird_commit" "$1"; }
thunderbird_policy="dotfiles/thunderbird-policies.json"

# Linux: the user-owned file the system policy links to.
email_machine thunderbird
run_in_machine "$theme_command" mocha
assert_success
assert_contains "$TEST_OUTPUT" 'Thunderbird: restart it to apply catppuccin-mocha'
assert_file_line "$machine/home/.config/$thunderbird_policy" \
  "{\"policies\":{\"Extensions\":{\"Install\":[\"$(thunderbird_xpi mocha)\"]}}}"
run_in_machine "$theme_command" frappe
assert_success
assert_file_line "$machine/home/.config/$thunderbird_policy" \
  "{\"policies\":{\"Extensions\":{\"Install\":[\"$(thunderbird_xpi frappe)\"]}}}"

# macOS: the per-user org.mozilla.thunderbird policy preferences.
MOCK_UNAME=Darwin run_in_machine "$theme_command" latte
assert_success
assert_file_line "$machine/defaults/EnterprisePoliciesEnabled" 1
assert_file_line "$machine/defaults/Extensions" "{ Install = (\"$(thunderbird_xpi latte)\"); }"
MOCK_UNAME=Darwin run_in_machine "$theme_command" macchiato
assert_success
assert_file_line "$machine/defaults/Extensions" "{ Install = (\"$(thunderbird_xpi macchiato)\"); }"
printf 'PASS: theme selects the matching Catppuccin Thunderbird theme on both policy routes\n'

# Both clients at once: one switch restyles each of them.
email_machine aerc thunderbird
run_in_machine "$theme_command" latte
assert_success
aerc_before="$(cat "$machine/home/.config/$aerc_derived")"
thunderbird_before="$(cat "$machine/home/.config/$thunderbird_policy")"
run_in_machine "$theme_command" mocha
assert_success
[[ "$(cat "$machine/home/.config/$aerc_derived")" != "$aerc_before" ]] ||
  _test_die 'the aerc styleset did not change on a flavour switch'
[[ "$(cat "$machine/home/.config/$thunderbird_policy")" != "$thunderbird_before" ]] ||
  _test_die 'the Thunderbird policy did not change on a flavour switch'
assert_files_identical "$machine/home/.config/$aerc_derived" "$fixtures/catppuccin-aerc/catppuccin-mocha"
assert_file_contains "$machine/home/.config/$thunderbird_policy" "catppuccin-mocha-mauve.xpi"
run_in_machine "$repo_root/common/verify-email.sh"
assert_success
assert_contains "$TEST_OUTPUT" 'aerc is themed catppuccin-mocha'
assert_contains "$TEST_OUTPUT" 'Thunderbird is themed catppuccin-mocha'
assert_contains "$TEST_OUTPUT" 'Thunderbird has no profile yet'
printf "PASS: a flavour switch changes both clients' theme configuration\n"

# A system policy that does not lead to this profile's file selects nothing:
# a failed hook in theme's exit-3 summary, and a verifier failure.
email_machine thunderbird
rm "$machine/etc/thunderbird/policies/policies.json"
run_in_machine "$theme_command" mocha
assert_status 3
assert_contains "$TEST_OUTPUT" 'email:thunderbird'
assert_contains "$TEST_OUTPUT" 'does not link to'
run_in_machine "$repo_root/common/verify-email.sh"
assert_failure
assert_contains "$TEST_OUTPUT" 'Thunderbird is not themed catppuccin-mocha'
# Without Thunderbird installed, theme does not fail.
rm "$mock_bin/thunderbird"
run_in_machine "$theme_command" mocha
assert_success
assert_contains "$TEST_OUTPUT" 'Thunderbird is not installed'
printf 'PASS: a Thunderbird policy that is not read is reported, and a machine without it is not failed\n'

# The verifier: the current flavour passes, a wrong one fails, on both routes,
# and a profile still wearing the old theme is a restart away, not a failure.
for uname_value in Linux Darwin; do
  email_machine thunderbird
  MOCK_UNAME="$uname_value" run_in_machine "$theme_command" frappe
  assert_success
  MOCK_UNAME="$uname_value" run_in_machine "$repo_root/common/verify-email.sh"
  assert_success
  assert_contains "$TEST_OUTPUT" 'Thunderbird is themed catppuccin-frappe'
  printf 'latte\n' >"$machine/home/.config/dotfiles/theme"
  MOCK_UNAME="$uname_value" run_in_machine "$repo_root/common/verify-email.sh"
  assert_failure
  assert_contains "$TEST_OUTPUT" 'Thunderbird is not themed catppuccin-latte'
done

profile_root="$machine/home/.thunderbird"
mkdir -p "$profile_root/abc.default-release"
printf '[Profile0]\nPath=abc.default-release\nIsRelative=1\nName=default-release\n' >"$profile_root/profiles.ini"
printf 'user_pref("extensions.activeThemeID", "{1bde1542-400c-5084-b5e1-e1767ed19c1f}");\n' \
  >"$profile_root/abc.default-release/prefs.js"
run_in_machine "$theme_command" latte
assert_success
run_in_machine "$repo_root/common/verify-email.sh"
assert_success
assert_contains "$TEST_OUTPUT" 'restart Thunderbird to apply catppuccin-latte'
printf 'user_pref("extensions.activeThemeID", "{b41e412b-27d7-58b4-a7d0-9fb65cf1a4f1}");\n' \
  >"$profile_root/abc.default-release/prefs.js"
run_in_machine "$repo_root/common/verify-email.sh"
assert_success
assert_contains "$TEST_OUTPUT" "Thunderbird profile $profile_root/abc.default-release wears catppuccin-latte"
printf 'PASS: the verifier checks Thunderbird is themed with the current flavour and fails on the wrong one\n'

# --- Every installation check can fail -------------------------------------------
#
# A machine whose clients are gone and whose stowed configuration was replaced
# or removed by hand: each check that proves one of those things fails, so none
# of them passes whatever the machine looks like.
email_machine aerc thunderbird
run_in_machine "$theme_command" mocha
assert_success
rm "$mock_bin/aerc" "$mock_bin/thunderbird"
aerc_conf="$machine/home/.config/aerc/aerc.conf"
aerc_conf_source="$(readlink "$aerc_conf")"
rm "$aerc_conf"
cp "$aerc_conf_source" "$aerc_conf"
rm "$machine/home/.config/dotfiles/theme-hooks.d/aerc.sh" \
  "$machine/home/.config/dotfiles/theme-hooks.d/thunderbird.sh"
run_in_machine "$repo_root/common/verify-email.sh"
assert_failure
assert_contains "$TEST_OUTPUT" 'aerc'
for broken in "$aerc_conf" "$machine/home/.config/dotfiles/theme-hooks.d/aerc.sh" \
  "$machine/home/.config/dotfiles/theme-hooks.d/thunderbird.sh"; do
  assert_contains "$TEST_OUTPUT" "$broken"
done
[[ ! -L "$aerc_conf" ]] || _test_die 'the fixture meant to replace aerc.conf left the link in place'
printf 'PASS: a missing client, a hand-replaced aerc.conf and a missing theme hook each fail verification\n'
