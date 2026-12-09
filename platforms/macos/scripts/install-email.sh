#!/usr/bin/env bash
set -euo pipefail

# The macOS half of the optional email profile: the selected clients from
# Homebrew (aerc as a formula, Thunderbird as a cask), then the portable half
# (common/install-email.sh), which fetches their pinned Catppuccin themes and
# records the profile.

# shellcheck source=../../../common/lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../../common/lib/common.sh"
# shellcheck source=../lib/macos.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/macos.sh"

install_aerc=false
install_thunderbird=false
forwarded=()
while (($#)); do
  case "$1" in
  --aerc) install_aerc=true; forwarded+=(--aerc) ;;
  --thunderbird) install_thunderbird=true; forwarded+=(--thunderbird) ;;
  *) die_usage "Unknown option: $1" ;;
  esac
  shift
done
((${#forwarded[@]} > 0)) || die_usage 'Select at least one mail client: --aerc, --thunderbird, or both'

require_apple_silicon_macos
require_native_homebrew
activate_homebrew_path

if [[ "$install_aerc" == true ]]; then
  info "Installing the aerc terminal mail client"
  "$(homebrew_path)" install aerc
fi
if [[ "$install_thunderbird" == true ]]; then
  info "Installing the Thunderbird mail client"
  "$(homebrew_path)" install --cask thunderbird
fi

"$DOTFILES_ROOT/common/install-email.sh" "${forwarded[@]}"
