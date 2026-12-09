# Thunderbird integration for the portable theme command (email profile,
# --thunderbird). Stow deploys it only with the Thunderbird client.
#
# Thunderbird selects an add-on theme only through an enterprise policy, which
# common/lib/email.sh points at the flavour's pinned Catppuccin theme: a
# per-user preference on macOS, and on Linux the file the system policy links
# to. Thunderbird reads policies at start, so a running one needs a restart.
# See docs/workflows/theming.md, "Writing a theme hook", for the contract.

# shellcheck source=/dev/null
source "$DOTFILES_ROOT/common/lib/email.sh"

# shellcheck disable=SC2154 # $flavour is set by the sourcing theme command.
case "$flavour" in
latte | frappe | macchiato | mocha) ;;
*)
  printf 'Thunderbird: refusing invalid Catppuccin flavour: %s\n' "$flavour" >&2
  return 1
  ;;
esac

if ! email_thunderbird_installed; then
  theme_action_skipped email:thunderbird 'Thunderbird is not installed'
else
  theme_action email:thunderbird email_thunderbird_select_theme "$flavour"
  echo "Thunderbird: restart it to apply catppuccin-$flavour; a running Thunderbird keeps its theme until then."
fi
