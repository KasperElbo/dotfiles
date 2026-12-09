#!/usr/bin/env bash

# The portable half of applying a theme: the derived state files every
# platform reads. Sourced by setup-local.sh and by the user-facing theme
# command. The Fedora desktop half lives in platforms/fedora/lib/theme-desktop.sh.
#
# It needs ensure_dir and atomic_write_file from lib/common.sh, and the email
# profile's paths from lib/email.sh, and sources both itself, so it is correct
# sourced standalone.

if [[ -z "${DOTFILES_COMMON_LOADED:-}" ]]; then
  # shellcheck source=common.sh
  source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
fi
# shellcheck source=email.sh
source "$(dirname "${BASH_SOURCE[0]}")/email.sh"

write_theme_state() {
  local flavour="$1"
  local state_dir="${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles"

  ensure_dir "$state_dir"

  printf '%s\n' "$flavour" | atomic_write_file "$state_dir/theme"
  printf 'theme = catppuccin-%s.conf\n' "$flavour" \
    | atomic_write_file "$state_dir/ghostty.conf"
  printf '[delta]\n    features = catppuccin-%s\n' "$flavour" \
    | atomic_write_file "$state_dir/git-theme"
  printf 'set -g @catppuccin_flavor "%s"\n' "$flavour" \
    | atomic_write_file "$state_dir/tmux-theme.conf"

  # aerc has no include directive, so its derived state is the styleset
  # itself: the flavour's pinned upstream file, copied to the name aerc.conf
  # gives as its styleset. The email profile fetches those files; a machine
  # without aerc has none and gets no derived styleset, and the aerc theme
  # hook, deployed only with the client, reports one that is missing.
  local aerc_styleset
  aerc_styleset="$(email_aerc_styleset_path "$flavour")"
  if [[ -f "$aerc_styleset" ]]; then
    atomic_write_file "$(email_aerc_derived_styleset)" <"$aerc_styleset"
  fi
}
