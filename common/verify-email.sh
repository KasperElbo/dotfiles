#!/usr/bin/env bash
set -u

# Verify the optional email profile (issue #565): every client the last email
# install selected is installed, deployed and wearing the flavour recorded in
# $XDG_CONFIG_HOME/dotfiles/theme. Each platform verifier reaches this through
# verify_optional_capability, which decides from the install record and
# email.conf whether there is anything to verify; run directly, it verifies
# what email.conf records.
#
# Mail accounts are out of scope by design and are never checked: they are
# configured by hand and hold credentials this repository must not read.

# shellcheck source-path=SCRIPTDIR
# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"
# shellcheck source=lib/verify.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/verify.sh"
# shellcheck source=lib/profile-state.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/profile-state.sh"
# shellcheck source=lib/email.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/email.sh"

verify_reset

state_file="$XDG_CONFIG_HOME/dotfiles/email.conf"
theme_file="$XDG_CONFIG_HOME/dotfiles/theme"

[[ -f "$state_file" ]] || {
  printf 'Email profile state is missing: %s\n' "$state_file" >&2
  exit 1
}
profile_state_validate_file "$state_file" email || exit 1
clients="$(profile_state_read "$state_file" clients email)" || exit 1

section "Email profile"
flavour="$(tr -d '[:space:]' <"$theme_file" 2>/dev/null || true)"
if email_aerc_styleset_sha256 "$flavour" >/dev/null; then
  pass "Current Catppuccin flavour: $flavour"
else
  fail "No valid Catppuccin flavour is recorded in $theme_file, so no client's theme can be checked"
fi
selected_client() { [[ ",$clients," == *",$1,"* ]]; }
pass "Selected clients: $clients"

# --- aerc -----------------------------------------------------------------------

if selected_client aerc; then
  section "aerc"
  check_command aerc --probe
  check_symlink "$XDG_CONFIG_HOME/aerc/aerc.conf" "$DOTFILES_ROOT/aerc" \
    "$DOTFILES_ROOT/aerc/.config/aerc/aerc.conf"
  check_symlink "$XDG_CONFIG_HOME/dotfiles/theme-hooks.d/aerc.sh" "$DOTFILES_ROOT/aerc" \
    "$DOTFILES_ROOT/aerc/.config/dotfiles/theme-hooks.d/aerc.sh"

  aerc_pins_ok=true
  for candidate in latte frappe macchiato mocha; do
    styleset="$(email_aerc_styleset_path "$candidate")"
    if [[ ! -f "$styleset" || "$(fetch_sha256 "$styleset")" != "$(email_aerc_styleset_sha256 "$candidate")" ]]; then
      fail "Pinned Catppuccin $candidate aerc styleset is missing or does not match its digest: $styleset"
      aerc_pins_ok=false
    fi
  done
  [[ "$aerc_pins_ok" != true ]] ||
    pass "Pinned Catppuccin aerc stylesets match catppuccin/aerc@$EMAIL_AERC_THEME_COMMIT"

  if email_aerc_styleset_is_current "$flavour"; then
    pass "aerc is themed catppuccin-$flavour ($(email_aerc_derived_styleset))"
  else
    fail "aerc is not themed catppuccin-$flavour: $(email_aerc_derived_styleset) is missing or holds" \
      "another styleset; run theme $flavour"
  fi
fi

# --- Thunderbird ----------------------------------------------------------------

if selected_client thunderbird; then
  section "Thunderbird"
  if email_on_macos; then
    thunderbird_app="${DOTFILES_APPLICATIONS_DIR:-/Applications}/Thunderbird.app"
    if [[ -d "$thunderbird_app" ]]; then
      pass "Thunderbird application is installed: $thunderbird_app"
    else
      fail "Thunderbird application is missing: $thunderbird_app"
    fi
  else
    check_command thunderbird --probe
  fi
  check_symlink "$XDG_CONFIG_HOME/dotfiles/theme-hooks.d/thunderbird.sh" "$DOTFILES_ROOT/thunderbird" \
    "$DOTFILES_ROOT/thunderbird/.config/dotfiles/theme-hooks.d/thunderbird.sh"

  thunderbird_pins_ok=true
  for candidate in latte frappe macchiato mocha; do
    xpi="$(email_thunderbird_xpi_path "$candidate")"
    if [[ ! -f "$xpi" || "$(fetch_sha256 "$xpi")" != "$(email_thunderbird_xpi_sha256 "$candidate")" ]]; then
      fail "Pinned Catppuccin $candidate Thunderbird theme is missing or does not match its digest: $xpi"
      thunderbird_pins_ok=false
    fi
  done
  [[ "$thunderbird_pins_ok" != true ]] ||
    pass "Pinned Catppuccin Thunderbird themes match catppuccin/thunderbird@$EMAIL_THUNDERBIRD_THEME_COMMIT"

  if email_on_macos; then
    policy_where="the $EMAIL_THUNDERBIRD_DEFAULTS_DOMAIN user policy"
  else
    policy_where="$(email_thunderbird_system_policy) -> $(email_thunderbird_policy_file)"
  fi
  if email_thunderbird_theme_is_selected "$flavour"; then
    pass "Thunderbird is themed catppuccin-$flavour ($policy_where)"
  else
    fail "Thunderbird is not themed catppuccin-$flavour: $policy_where does not select its" \
      "pinned theme; run theme $flavour"
  fi

  # The policy applies at Thunderbird's next start, so a profile still wearing
  # the previous flavour is a restart away rather than a fault.
  expected_id="$(email_thunderbird_theme_id "$flavour" 2>/dev/null || true)"
  profiles_seen=0
  while IFS= read -r profile; do
    [[ -d "$profile" ]] || continue
    profiles_seen=$((profiles_seen + 1))
    active_id="$(email_thunderbird_profile_theme "$profile")"
    if [[ -z "$active_id" ]]; then
      pass "Thunderbird profile $profile has not run since the theme was selected; its next start applies it"
    elif [[ "$active_id" == "$expected_id" ]]; then
      pass "Thunderbird profile $profile wears catppuccin-$flavour"
    else
      warning "Thunderbird profile $profile last ran with theme $active_id; restart Thunderbird to apply catppuccin-$flavour"
    fi
  done < <(email_thunderbird_profiles)
  ((profiles_seen > 0)) ||
    pass "Thunderbird has no profile yet; its first start creates one wearing catppuccin-$flavour"
fi

finish_verification "Email verification"
