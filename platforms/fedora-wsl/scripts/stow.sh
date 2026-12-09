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

install_aerc="false"
while (($#)); do
  case "$1" in
  --aerc) install_aerc="true" ;;
  *) die "Unknown option: $1" ;;
  esac
  shift
done

packages=(interop nvim-wsl theme-hooks zsh-platform)

# aerc's configuration and theme hook are shared with the other platforms, so
# that package sits at the top of the checkout rather than under this
# platform's stow directory; each package's root is resolved, not assumed.
if [[ "$install_aerc" == "true" ]]; then
  packages+=(aerc)
fi

# Checked before common/stow.sh links anything, which checks its own packages
# the same way, so no conflict is found after part of HOME is already stowed.
specs=()
for package in "${packages[@]}"; do
  specs+=("$(capability_stow_package_root fedora-wsl "$package")::$package")
done
preflight_stow_packages "${specs[@]}" || die "Refusing to stow; nothing in $HOME was changed."

"$DOTFILES_ROOT/common/stow.sh" --headless

info "Stowing Fedora WSL integration into $HOME"

for package in "${packages[@]}"; do
  package_dir="$(capability_stow_package_root fedora-wsl "$package")/$package"
  [[ -d "$package_dir" ]] || die "Missing Fedora WSL Stow package: $package"

  info "Stowing Fedora WSL package $package"
  stow \
    --dir="$(dirname "$package_dir")" \
    --target="$HOME" \
    --restow \
    --no-folding \
    "$package"
done

success "Fedora WSL integration stowed"
