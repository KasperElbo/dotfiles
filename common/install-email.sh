#!/usr/bin/env bash
set -euo pipefail

# The portable half of the optional email profile (issue #565). The platform's
# own install-email.sh installs the clients with its package manager and then
# runs this, which fetches each selected client's pinned upstream Catppuccin
# theme and records the profile. The flavour itself is applied by the theme
# step that follows in the installer's plan, through the same `theme` command
# every later switch runs.
#
# Mail accounts are never configured here: addresses, passwords and OAuth
# tokens are added by hand in each client and never land in this repository.

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"
# shellcheck source=lib/profile-state.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/profile-state.sh"
# shellcheck source=lib/email.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/email.sh"

usage() {
  cat <<'EOF'
Usage: common/install-email.sh [--aerc] [--thunderbird]

Fetch the pinned Catppuccin theme of each selected mail client and record the
email profile in $XDG_CONFIG_HOME/dotfiles/email.conf. Run by
platforms/<platform>/scripts/install-email.sh after the clients are installed;
the installer's theme step then selects the current flavour in each client.
EOF
}

install_aerc=false
install_thunderbird=false
while (($#)); do
  case "$1" in
  --aerc) install_aerc=true ;;
  --thunderbird) install_thunderbird=true ;;
  -h | --help) usage; exit 0 ;;
  *) die_usage "Unknown option: $1" ;;
  esac
  shift
done
[[ "$install_aerc" == true || "$install_thunderbird" == true ]] ||
  die_usage 'Select at least one mail client: --aerc, --thunderbird, or both'

# Fetch one pinned file into place unless the copy already there has its
# digest. The download lands in a private temporary file beside the target and
# is renamed into place only once its digest matches, so an interrupted or
# tampered transfer never replaces a good file.
email_fetch_pinned() {
  local url="$1" destination="$2" expected="$3" label="$4" temporary
  if [[ -f "$destination" && "$(fetch_sha256 "$destination")" == "$expected" ]]; then
    return 0
  fi
  ensure_dir "$(dirname "$destination")"
  temporary="$(mktemp "$destination.XXXXXX")"
  # network-source: caller-provided
  fetch_to_file "$url" "$temporary" "$label"
  fetch_verify_sha256 "$temporary" "$expected" "$label"
  chmod 0644 "$temporary"
  mv -- "$temporary" "$destination"
}

clients=()

if [[ "$install_aerc" == true ]]; then
  require_command aerc
  info "Fetching the pinned Catppuccin aerc stylesets ($EMAIL_AERC_THEME_COMMIT)"
  for flavour in latte frappe macchiato mocha; do
    # network-source: catppuccin-aerc
    email_fetch_pinned \
      "$(email_aerc_styleset_url "$flavour")" \
      "$(email_aerc_styleset_path "$flavour")" \
      "$(email_aerc_styleset_sha256 "$flavour")" \
      "the Catppuccin $flavour aerc styleset"
  done
  clients+=(aerc)
fi

if [[ "$install_thunderbird" == true ]]; then
  info "Fetching the pinned Catppuccin Thunderbird themes ($EMAIL_THUNDERBIRD_THEME_COMMIT)"
  for flavour in latte frappe macchiato mocha; do
    # network-source: catppuccin-thunderbird
    email_fetch_pinned \
      "$(email_thunderbird_xpi_url "$flavour")" \
      "$(email_thunderbird_xpi_path "$flavour")" \
      "$(email_thunderbird_xpi_sha256 "$flavour")" \
      "the Catppuccin $flavour Thunderbird theme"
  done
  clients+=(thunderbird)
fi

state_file="$XDG_CONFIG_HOME/dotfiles/email.conf"
ensure_dir "$(dirname "$state_file")"
{
  printf 'profile=email\n'
  printf 'clients=%s\n' "$(IFS=,; printf '%s' "${clients[*]}")"
  [[ "$install_aerc" != true ]] || printf 'aerc_theme_commit=%s\n' "$EMAIL_AERC_THEME_COMMIT"
  [[ "$install_thunderbird" != true ]] || printf 'thunderbird_theme_commit=%s\n' "$EMAIL_THUNDERBIRD_THEME_COMMIT"
} | profile_state_write_content "$state_file" email

success "Email profile installed: ${clients[*]}"
printf 'Add your mail accounts by hand in each client; nothing here stores them.\n'
