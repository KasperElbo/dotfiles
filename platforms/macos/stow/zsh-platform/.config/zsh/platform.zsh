# aerc reads its configuration from ~/Library/Preferences/aerc on macOS unless
# XDG_CONFIG_HOME is set. The email profile's tracked aerc.conf, and the
# accounts.conf aerc's wizard writes beside it, live in ~/.config/aerc as on
# every other platform, so aerc alone is pointed there rather than exporting
# XDG_CONFIG_HOME to every program on the Mac.
aerc() { XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}" command aerc "$@"; }

# Homebrew-managed Zsh plugins. Syntax highlighting intentionally remains last.
#
# Guarded like every other platform: the base profile installs both formulae,
# but a machine that is mid-install, or one whose Homebrew prefix differs,
# must still reach a working prompt instead of two errors at every startup.
[[ ! -r /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh ]] ||
  source /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh
[[ ! -r /opt/homebrew/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh ]] ||
  source /opt/homebrew/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
