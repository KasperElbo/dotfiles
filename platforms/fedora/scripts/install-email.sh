#!/usr/bin/env bash
set -euo pipefail

# The Fedora half of the optional email profile, run by the Fedora and Fedora
# WSL installers' email step: the selected clients from Fedora's own
# repositories, then the portable half (common/install-email.sh), which fetches
# their pinned Catppuccin themes and records the profile. Fedora WSL selects
# only aerc; its installer refuses --thunderbird before this runs.

# shellcheck source-path=SCRIPTDIR
# shellcheck source=../../../common/lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../../common/lib/common.sh"
# shellcheck source=../../../common/lib/email.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../../common/lib/email.sh"

command_exists dnf || die "The email profile installs its clients with DNF; this is not a Fedora system."

aerc_packages=(aerc)
thunderbird_packages=(thunderbird)

selected=()
forwarded=()
install_thunderbird=false
while (($#)); do
  case "$1" in
  --aerc) selected+=("${aerc_packages[@]}"); forwarded+=(--aerc) ;;
  --thunderbird) selected+=("${thunderbird_packages[@]}"); forwarded+=(--thunderbird); install_thunderbird=true ;;
  *) die_usage "Unknown option: $1" ;;
  esac
  shift
done
((${#selected[@]} > 0)) || die_usage 'Select at least one mail client: --aerc, --thunderbird, or both'

info "Installing email clients: ${selected[*]}"
sudo dnf install -y "${selected[@]}"

"$DOTFILES_ROOT/common/install-email.sh" "${forwarded[@]}"

# Thunderbird reads its enterprise policy, the one thing that selects a theme
# add-on without a click, only from a system path. The installer links that
# path once to a file in this account that `theme` rewrites, so a flavour
# switch needs no root. This is a system-wide policy: it applies to every
# user's Thunderbird on this machine, and it replaces any policies.json Fedora
# ships in Thunderbird's distribution/ directory. One that is not this link is
# somebody else's policy and is left alone; see docs/platforms/fedora.md.
if [[ "$install_thunderbird" == true ]]; then
  system_policy="$(email_thunderbird_system_policy)"
  user_policy="$(email_thunderbird_policy_file)"
  if [[ -L "$system_policy" && "$(readlink "$system_policy")" == "$user_policy" ]]; then
    info "Thunderbird's policy already links to $user_policy"
  elif sudo test -e "$system_policy" || sudo test -L "$system_policy"; then
    die "$system_policy already exists and is not this profile's link to $user_policy. It is another Thunderbird policy; merge or remove it, then rerun with --email --thunderbird."
  else
    info "Linking Thunderbird's system policy to $user_policy"
    sudo mkdir -p "$(dirname "$system_policy")"
    sudo ln -s "$user_policy" "$system_policy"
  fi
fi
