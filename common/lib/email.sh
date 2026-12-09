#!/usr/bin/env bash

# The optional email profile (issue #565): which mail clients a run selects,
# the pinned upstream Catppuccin themes they are styled with, and where those
# land on a machine. The platform installers, the email installer, the theme
# command, the client theme hooks and the verifier all read it, so they agree
# on one set of names, paths and digests.
#
# Mail accounts are deliberately absent. Addresses, passwords and OAuth tokens
# are configured by hand on each machine and never land in this repository;
# what it ships is client configuration and theming.
#
# This library deliberately does not select shell options. It needs die_usage
# from lib/common.sh and fetch_sha256 from lib/fetch.sh, and sources both
# itself.
# email_resolve_selection also reads the option manifest and the install
# lifecycle record, so a caller of that function sources
# lib/install-lifecycle.sh first, as every platform installer already does.

if [[ -z "${DOTFILES_COMMON_LOADED:-}" ]]; then
  # shellcheck source=common.sh
  source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
fi
# shellcheck source=fetch.sh
source "$(dirname "${BASH_SOURCE[0]}")/fetch.sh"

# --- Selection ----------------------------------------------------------------
#
# --email is the profile and --aerc/--thunderbird are its clients, the way
# --ai owns --codex and --firstmate. Unlike the AI subcomponents, an email run
# has to know which clients it installs before it starts: the plan, the
# packages and the verifier all depend on it. So an omitted client flag is
# resolved here, against the last successful install, rather than handed on as
# "inherit" for a component installer to work out.

# Results of email_resolve_selection: true or false for a client the run
# selects or does not, and inherit when --email is off, which is how the
# selection record says "not asked" so ./install.sh --rerun replays a bare
# --no-email rather than client flags that would require --email.
# shellcheck disable=SC2034
EMAIL_AERC=inherit
# shellcheck disable=SC2034
EMAIL_THUNDERBIRD=inherit

# email_clients <platform>: the clients a platform offers, one per line. The
# option manifest is the authority, so a client a platform does not declare --
# Thunderbird on Fedora WSL -- is not one it can resolve.
email_clients() {
  local platform="$1" client
  for client in aerc thunderbird; do
    install_option_exists "$platform" "$client" && printf '%s\n' "$client"
  done
  return 0
}

# The client flags of a platform, spelled for an error message:
# "--aerc, --thunderbird, or both" or just "--aerc".
email_client_flag_list() {
  local platform="$1" client
  local -a flags=()
  while IFS= read -r client; do flags+=("--$client"); done < <(email_clients "$platform")
  if ((${#flags[@]} == 1)); then
    printf '%s\n' "${flags[0]}"
  else
    printf '%sor both\n' "$(printf '%s, ' "${flags[@]}")"
  fi
}

# email_resolve_selection <platform> <email> <aerc-flag> <thunderbird-flag>
#
# <email> is true or false; each client flag is true (--<client>), false
# (--no-<client>) or empty (not given). Sets EMAIL_AERC and EMAIL_THUNDERBIRD,
# or stops with a usage error (status 2):
#
#   * a client flag, either spelling, without --email;
#   * --email with no client flag at all;
#   * --email whose clients all resolve to off.
#
# A client flag that was not given keeps what the last successful install on
# this platform selected, so --no-thunderbird drops Thunderbird and keeps aerc.
# Turning a client off uninstalls nothing, like --no-aerospace.
email_resolve_selection() {
  local platform="$1" email="$2"
  local -A given=([aerc]="$3" [thunderbird]="$4")
  local -A resolved=([aerc]=inherit [thunderbird]=inherit)
  local client any_given=false any_selected=false remembered

  for client in aerc thunderbird; do
    [[ -n "${given[$client]}" ]] || continue
    any_given=true
    if [[ "$email" != true ]]; then
      if [[ "${given[$client]}" == true ]]; then
        die_usage "--$client requires --email"
      fi
      die_usage "--no-$client requires --email"
    fi
  done

  if [[ "$email" == true ]]; then
    [[ "$any_given" == true ]] ||
      die_usage "--email needs a mail client: add $(email_client_flag_list "$platform")"
    while IFS= read -r client; do
      resolved[$client]=false
      if [[ -n "${given[$client]}" ]]; then
        resolved[$client]="${given[$client]}"
      elif [[ "$(install_lifecycle_remembered_option "$platform" email 2>/dev/null)" == true ]] &&
        remembered="$(install_lifecycle_remembered_option "$platform" "$client")" &&
        [[ "$remembered" == true ]]; then
        resolved[$client]=true
      fi
      [[ "${resolved[$client]}" != true ]] || any_selected=true
    done < <(email_clients "$platform")
    [[ "$any_selected" == true ]] ||
      die_usage "--email selects no mail client: the last install kept none to inherit, so add $(email_client_flag_list "$platform")"
  fi

  # shellcheck disable=SC2034
  EMAIL_AERC="${resolved[aerc]}"
  # shellcheck disable=SC2034
  EMAIL_THUNDERBIRD="${resolved[thunderbird]}"
}

# --- Pinned upstream themes ---------------------------------------------------
#
# Every file below is fetched at one reviewed upstream commit and checked
# against its recorded digest before it is used (config/network-sources.tsv:
# catppuccin-aerc). Bumping one means changing the commit and all four digests
# together.

# The data directory the fetched themes live in.
email_theme_dir() {
  printf '%s/dotfiles/email\n' "${XDG_DATA_HOME:-$HOME/.local/share}"
}

# catppuccin/aerc: one styleset per flavour under dist/, MIT licensed.
# shellcheck disable=SC2034
EMAIL_AERC_THEME_COMMIT="3580c723ee071e512d5e41bf88cea837b4f23746"

email_aerc_styleset_sha256() {
  case "$1" in
  latte) printf '%s\n' 0bda05b4a14dcf378985238561adff5ddccb32292f7550b9811b0b9dcd3d9269 ;;
  frappe) printf '%s\n' d7349080ac55c84d7ae106f8732bdfab74117dfb9eabf44a2a6c5bb5e40d830f ;;
  macchiato) printf '%s\n' a1ffb97021e63401ed4ccfa0379707124c25d25a24eca18225cdf07bd5865a3d ;;
  mocha) printf '%s\n' 0705d0cd2449a1e113b821129803e4dd66f094491f5baa69da00e54e53ce2829 ;;
  *) return 1 ;;
  esac
}

# Where the pinned styleset of a flavour is fetched from.
email_aerc_styleset_url() {
  # network-source: catppuccin-aerc
  printf 'https://raw.githubusercontent.com/catppuccin/aerc/%s/dist/catppuccin-%s\n' \
    "$EMAIL_AERC_THEME_COMMIT" "$1"
}

# Where the pinned styleset of a flavour is kept once fetched.
email_aerc_styleset_path() {
  printf '%s/aerc/catppuccin-%s\n' "$(email_theme_dir)" "$1"
}

# The derived state file aerc reads its styles from. The tracked aerc.conf
# names it as its styleset (stylesets-dirs ~/.config/dotfiles, styleset-name
# aerc-styleset), and `theme` rewrites it with the current flavour's pinned
# styleset, so aerc follows a switch on its next start or :reload.
email_aerc_derived_styleset() {
  printf '%s/dotfiles/aerc-styleset\n' "${XDG_CONFIG_HOME:-$HOME/.config}"
}

# Whether the derived styleset holds exactly the pinned styleset of FLAVOUR.
# The digest is the comparison, so a stale flavour, a hand edit and a file the
# pin no longer matches all read as "not current".
email_aerc_styleset_is_current() {
  local flavour="$1" expected derived
  expected="$(email_aerc_styleset_sha256 "$flavour")" || return 1
  derived="$(email_aerc_derived_styleset)"
  [[ -f "$derived" ]] || return 1
  [[ "$(fetch_sha256 "$derived")" == "$expected" ]]
}

# catppuccin/thunderbird: one theme add-on per flavour and accent under
# themes/<flavour>/, MIT licensed. Mauve is the accent used here, as it is for
# the KDE global theme. Every add-on is version 1.0.0, so it is the path, not
# the version, that tells Thunderbird a bumped pin is a new add-on: the commit
# is part of it.
# shellcheck disable=SC2034
EMAIL_THUNDERBIRD_THEME_COMMIT="575ab278460137dba10c1a23d00af0bc583fe509"

email_thunderbird_xpi_sha256() {
  case "$1" in
  latte) printf '%s\n' a7668c36fbb6e994eda708bb349e75a4d757aa13ada80595120441d9b7237acb ;;
  frappe) printf '%s\n' 0dcbe056d63b4e74f3282c1f5a3bc76f3cf1c0ca2ea42255dd864b3ac684f1e2 ;;
  macchiato) printf '%s\n' 2b3612d2cdd1a59ee7be1ea4a61dd89dcd0fae821c47cdaccbae1cab1bb01f01 ;;
  mocha) printf '%s\n' b77debccc657b13dde01ca7c0683770d57197bed92a400262f77da2d8d4f18fb ;;
  *) return 1 ;;
  esac
}

# The add-on ID each theme declares in its manifest, which is what a profile
# records as its active theme (extensions.activeThemeID in prefs.js).
email_thunderbird_theme_id() {
  case "$1" in
  latte) printf '%s\n' '{b41e412b-27d7-58b4-a7d0-9fb65cf1a4f1}' ;;
  frappe) printf '%s\n' '{1bde1542-400c-5084-b5e1-e1767ed19c1f}' ;;
  macchiato) printf '%s\n' '{353b22c0-f6d4-5913-ae10-87bbcd9abdd4}' ;;
  mocha) printf '%s\n' '{47f5c9df-1d03-5424-ae9e-0613b69a9d2f}' ;;
  *) return 1 ;;
  esac
}

email_thunderbird_xpi_url() {
  # network-source: catppuccin-thunderbird
  printf 'https://raw.githubusercontent.com/catppuccin/thunderbird/%s/themes/%s/%s-mauve.xpi\n' \
    "$EMAIL_THUNDERBIRD_THEME_COMMIT" "$1" "$1"
}

email_thunderbird_xpi_path() {
  printf '%s/thunderbird/%s/catppuccin-%s-mauve.xpi\n' \
    "$(email_theme_dir)" "$EMAIL_THUNDERBIRD_THEME_COMMIT" "$1"
}

# --- Selecting the Thunderbird theme ---------------------------------------------
#
# Thunderbird has no setting that selects an add-on theme from outside: a theme
# dropped into a profile is installed disabled, and extensions.activeThemeID is
# overwritten rather than honoured. What does select one, without a click, is
# an enterprise policy. Extensions.Install installs the listed add-on at the
# next start and enables it when it is a theme; it runs again whenever the list
# changes, so naming the current flavour's add-on is a flavour switch. It also
# themes a profile that does not exist yet, so a first launch is already
# themed. A running Thunderbird reads policies only at start: it needs a
# restart to pick up a switch.
#
# Where the policy lives differs per platform:
#
#   Linux  /etc/thunderbird/policies/policies.json, a root-owned symlink the
#          email installer creates once to the user-owned file below, which
#          `theme` rewrites. It is system-wide: it applies to every user's
#          Thunderbird on the machine, and it replaces any policies.json the
#          distribution ships in Thunderbird's own distribution/ directory.
#   macOS  the per-user org.mozilla.thunderbird preferences, which Thunderbird
#          reads as user policies; nothing outside this account changes.

email_thunderbird_policy_file() {
  printf '%s/dotfiles/thunderbird-policies.json\n' "${XDG_CONFIG_HOME:-$HOME/.config}"
}

# The system policy path Thunderbird reads on Linux. DOTFILES_THUNDERBIRD_SYSTEM_POLICY
# exists so the test suite can point it into a scratch root.
email_thunderbird_system_policy() {
  printf '%s\n' "${DOTFILES_THUNDERBIRD_SYSTEM_POLICY:-/etc/thunderbird/policies/policies.json}"
}

EMAIL_THUNDERBIRD_DEFAULTS_DOMAIN=org.mozilla.thunderbird

email_on_macos() { [[ "$(uname -s)" == Darwin ]]; }

# The policy document that selects FLAVOUR's theme. The path is the one this
# library fetched to, which never holds a quote or a backslash.
email_thunderbird_policy_json() {
  printf '{"policies":{"Extensions":{"Install":["%s"]}}}\n' "$(email_thunderbird_xpi_path "$1")"
}

# Whether Thunderbird is installed: the cask's application bundle on macOS,
# the command anywhere else.
email_thunderbird_installed() {
  if email_on_macos; then
    [[ -d "${DOTFILES_APPLICATIONS_DIR:-/Applications}/Thunderbird.app" ]]
  else
    command -v thunderbird >/dev/null 2>&1
  fi
}

# Point Thunderbird's policy at FLAVOUR's pinned theme. Fails, saying why, when
# the pinned add-on is missing or altered or, on Linux, when the system policy
# does not lead to the file written here, because then nothing selects it.
email_thunderbird_select_theme() {
  local flavour="$1" xpi expected policy system
  xpi="$(email_thunderbird_xpi_path "$flavour")"
  expected="$(email_thunderbird_xpi_sha256 "$flavour")" || return 1
  if [[ ! -f "$xpi" || "$(fetch_sha256 "$xpi")" != "$expected" ]]; then
    printf 'Thunderbird: the pinned catppuccin-%s theme is missing or altered (%s); rerun ./install.sh with --email --thunderbird.\n' \
      "$flavour" "$xpi" >&2
    return 1
  fi

  if email_on_macos; then
    defaults write "$EMAIL_THUNDERBIRD_DEFAULTS_DOMAIN" EnterprisePoliciesEnabled -bool true &&
      defaults write "$EMAIL_THUNDERBIRD_DEFAULTS_DOMAIN" Extensions "{ Install = (\"$xpi\"); }"
    return
  fi

  policy="$(email_thunderbird_policy_file)"
  # Private to this account like every other derived state file: Thunderbird
  # runs as this user, and another account's Thunderbird cannot read it.
  email_thunderbird_policy_json "$flavour" | atomic_write_file "$policy" || return 1
  system="$(email_thunderbird_system_policy)"
  [[ -L "$system" && "$(readlink "$system")" == "$policy" ]] || {
    printf 'Thunderbird: %s does not link to %s, so the policy that selects the theme is not read; rerun ./install.sh with --email --thunderbird.\n' \
      "$system" "$policy" >&2
    return 1
  }
}

# Whether Thunderbird's policy currently selects FLAVOUR's pinned theme.
email_thunderbird_theme_is_selected() {
  local flavour="$1" xpi policy system
  xpi="$(email_thunderbird_xpi_path "$flavour")"
  if email_on_macos; then
    [[ "$(defaults read "$EMAIL_THUNDERBIRD_DEFAULTS_DOMAIN" EnterprisePoliciesEnabled 2>/dev/null)" == 1 ]] &&
      [[ "$(defaults read "$EMAIL_THUNDERBIRD_DEFAULTS_DOMAIN" Extensions 2>/dev/null)" == *"\"$xpi\""* ]]
    return
  fi
  policy="$(email_thunderbird_policy_file)"
  system="$(email_thunderbird_system_policy)"
  [[ -L "$system" && "$(readlink "$system")" == "$policy" && -f "$policy" ]] &&
    [[ "$(<"$policy")" == "$(email_thunderbird_policy_json "$flavour")" ]]
}

# The Thunderbird profile directories this account has, one per line: every
# Path= in profiles.ini, resolved against it when relative. Linux keeps them in
# ~/.thunderbird, or ~/.config/thunderbird on releases that follow XDG; macOS
# in ~/Library/Thunderbird.
email_thunderbird_profiles() {
  local root ini line path relative
  for root in "$HOME/Library/Thunderbird" "$HOME/.thunderbird" "${XDG_CONFIG_HOME:-$HOME/.config}/thunderbird"; do
    ini="$root/profiles.ini"
    [[ -r "$ini" ]] || continue
    path=''
    relative=1
    # A section's keys come in any order, so a profile is emitted when the
    # section that describes it ends.
    while IFS= read -r line || [[ -n "$line" ]]; do
      line="${line%$'\r'}"
      case "$line" in
      '['*)
        email_thunderbird_emit_profile "$root" "$path" "$relative"
        path=''
        relative=1
        ;;
      IsRelative=0) relative=0 ;;
      Path=*) path="${line#Path=}" ;;
      esac
    done <"$ini"
    email_thunderbird_emit_profile "$root" "$path" "$relative"
  done
}

email_thunderbird_emit_profile() {
  local root="$1" path="$2" relative="$3"
  [[ -n "$path" ]] || return 0
  if [[ "$relative" == 0 ]]; then
    printf '%s\n' "$path"
  else
    printf '%s/%s\n' "$root" "$path"
  fi
}

# The theme a profile last ran with, from its prefs.js; empty if none is known.
email_thunderbird_profile_theme() {
  local prefs="$1/prefs.js" line prefix
  prefix='user_pref("extensions.activeThemeID", "'
  [[ -r "$prefs" ]] || return 0
  while IFS= read -r line; do
    [[ "$line" == "$prefix"* ]] || continue
    line="${line#"$prefix"}"
    printf '%s\n' "${line%%\"*}"
    return 0
  done <"$prefs"
}
