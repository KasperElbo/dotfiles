#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../../../common/lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../../common/lib/common.sh"
# shellcheck source=../../../common/lib/preflight.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../../common/lib/preflight.sh"

# Stow is given one target, $HOME. An XDG root pointing anywhere else would
# have it link configuration where nothing later reads it, so that is refused
# before a single link is made -- and before the prerequisite check below, so
# the answer does not depend on whether Stow happens to be installed.
preflight_xdg_layout || die "Refusing to stow; nothing in $HOME was changed."

require_command stow

install_aerospace="false"
install_aerc="false"
install_thunderbird="false"

while (($#)); do
  case "$1" in
  --aerospace)
    install_aerospace="true"
    ;;
  --aerc)
    install_aerc="true"
    ;;
  --thunderbird)
    install_thunderbird="true"
    ;;
  *)
    die "Unknown option: $1"
    ;;
  esac
  shift
done

# theme-assets is at the top of the checkout rather than under
# platforms/macos/stow: the wallpapers are one set of images shared with
# Fedora, not a second copy cropped for this platform. Each package's root is
# therefore resolved rather than assumed, through the same helper the
# installer's preflight uses, so the two cannot disagree about which copy a
# machine gets.
packages=(zsh-platform nvim-macos ghostty-macos theme-hooks theme-assets)

if [[ "$install_aerospace" == "true" ]]; then
  packages+=(aerospace)
fi

# The email clients' configuration and theme hooks are shared with the other
# platforms, so they sit at the top of the checkout like theme-assets.
if [[ "$install_aerc" == "true" ]]; then
  packages+=(aerc)
fi
if [[ "$install_thunderbird" == "true" ]]; then
  packages+=(thunderbird)
fi

# Checked before common/stow.sh links anything, which checks its own packages
# the same way, so no conflict is found after part of HOME is already stowed.
specs=()
for package in "${packages[@]}"; do
  specs+=("$(capability_stow_package_root macos "$package")::$package")
done
preflight_stow_packages "${specs[@]}" || die "Refusing to stow; nothing in $HOME was changed."

"$DOTFILES_ROOT/common/stow.sh"

info "Stowing macOS user integration into $HOME"
for package in "${packages[@]}"; do
  package_dir="$(capability_stow_package_root macos "$package")/$package"
  [[ -d "$package_dir" ]] || die "Missing Stow package: $package"
  stow \
    --dir="$(dirname "$package_dir")" \
    --target="$HOME" \
    --restow \
    --no-folding \
    "$package"
done

success "macOS user integration stowed"
