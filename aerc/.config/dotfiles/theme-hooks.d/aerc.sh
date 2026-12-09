# aerc integration for the portable theme command (email profile, --aerc).
#
# The command's shared-state step has already rewritten the derived styleset
# aerc.conf names (common/lib/theme-shared-state.sh), from the flavour's pinned
# upstream file. That step cannot fail on a machine without aerc, so it cannot
# say whether aerc was restyled either; this hook, which Stow deploys only with
# the aerc client, is where a missing or stale styleset becomes a named failure
# in the summary rather than a flavour nobody mentions. See
# docs/workflows/theming.md, "Writing a theme hook", for the contract.

# shellcheck source=/dev/null
source "$DOTFILES_ROOT/common/lib/email.sh"

# shellcheck disable=SC2154 # $flavour is set by the sourcing theme command.
case "$flavour" in
latte | frappe | macchiato | mocha) ;;
*)
  printf 'aerc: refusing invalid Catppuccin flavour: %s\n' "$flavour" >&2
  return 1
  ;;
esac

if ! command -v aerc >/dev/null 2>&1; then
  theme_action_skipped email:aerc 'aerc is not installed'
else
  check_aerc_styleset() {
    email_aerc_styleset_is_current "$flavour" || {
      printf 'aerc: %s does not hold the pinned catppuccin-%s styleset; rerun ./install.sh with --email --aerc.\n' \
        "$(email_aerc_derived_styleset)" "$flavour" >&2
      return 1
    }
  }
  theme_action email:aerc check_aerc_styleset
  echo "aerc: run :reload in a running aerc, or restart it, to apply catppuccin-$flavour."
fi
