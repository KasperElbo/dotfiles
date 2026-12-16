#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/test.sh
source "$repo_root/tests/lib/test.sh"
test_install_cleanup_trap
test_new_root
test_root="$TEST_ROOT"

home="$test_root/home"
config="$home/.config"
data="$home/.local/share"
local_bin="$home/.local/bin"
mock_bin="$test_root/bin"
channels="$test_root/virtio-ports"
nvim_install="$data/mise/installs/nvim/0.12.5/bin/nvim"

# The pinned font version is read from the installer rather than repeated here,
# so bumping the pin cannot leave this suite building its fixture under the
# previous version's directory while the verifier looks under the new one.
font_pin="$(sed -n 's/^font_version="\([0-9][0-9.]*\)"$/\1/p' \
  "$repo_root/platforms/parrot-ctf/scripts/install-terminal.sh")"
[[ -n "$font_pin" ]] || {
  printf 'could not read the Hack Nerd Font pin from the Parrot terminal installer\n' >&2
  exit 1
}

mkdir -p \
  "$config/dotfiles" \
  "$config/mise" \
  "$config/nvim/profiles/parrot-ctf" \
  "$config/starship" \
  "$config/bat/themes" \
  "$data/fonts/HackNerdFont/$font_pin" \
  "$data/konsole" \
  "$data/mise/shims" \
  "$data/nvim/mason/packages" \
  "$local_bin" \
  "$mock_bin" \
  "$channels" \
  "$(dirname "$nvim_install")"

printf 'ID=parrot\n' >"$test_root/os-release"
touch "$channels/org.qemu.guest_agent.0" "$channels/com.redhat.spice.0"

cat >"$nvim_install" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == --version ]]; then
  printf 'NVIM v0.12.5\n'
fi
exit 0
EOF
chmod +x "$nvim_install"
ln -s "$nvim_install" "$data/mise/shims/nvim"

cat >"$local_bin/mise" <<'EOF'
#!/usr/bin/env bash
# An unsupported call is refused with status 96 and a line saying what it was.
# It used to exit 1, which is also this stub's honest answer for `which` on a
# tool it does not have, so a mise call added to the verifier read as an
# ordinary negative rather than as a fixture that had never been taught it.
reject() {
  printf 'strict mise fixture rejected unsupported argv:' >&2
  printf ' %q' "$@" >&2
  printf '\n' >&2
  exit 96
}

case "${1:-}" in
  which)
    [[ "$2" == nvim ]] || exit 1
    printf '%s\n' "$MOCK_NVIM"
    ;;
  exec)
    shift
    [[ "$1" == -- ]] && shift
    if [[ "$1" == uv ]]; then
      printf 'uv 0.9.0\n'
      exit 0
    fi
    # This verifier bounds its Neovim start by running timeout *inside* mise
    # exec, so the command is `timeout <options> <duration> nvim ...`. The
    # stub used to hand everything after the first word to MOCK_NVIM, so the
    # timeout options arrived as Neovim's own arguments and the fixture
    # answered for a command line nobody had asked for. Keep the bound and
    # substitute only the Neovim executable; anything that is not Neovim is a
    # tool this stub does not model.
    bound=()
    if [[ "$1" == timeout ]]; then
      bound=("$1")
      shift
      while [[ "${1:-}" == -* ]]; do
        bound+=("$1")
        shift
      done
      bound+=("${1:?the timeout form needs a duration}")
      shift
    fi
    [[ "${1:-}" == nvim ]] || reject exec -- ${bound[@]+"${bound[@]}"} "$@"
    shift
    exec ${bound[@]+"${bound[@]}"} "$MOCK_NVIM" "$@"
    ;;
  *) reject "$@" ;;
esac
EOF
chmod +x "$local_bin/mise"

cat >"$mock_bin/dpkg-query" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  -W) printf 'install ok installed' ;;
  -S) printf 'parrot-mock: %s\n' "${2:-/usr/bin/mock}" ;;
  *) exit 1 ;;
esac
EOF
cat >"$mock_bin/systemd-detect-virt" <<'EOF'
#!/usr/bin/env bash
printf 'kvm\n'
EOF
cat >"$mock_bin/systemctl" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat >"$mock_bin/starship" <<'EOF'
#!/usr/bin/env bash
[[ "${1:-}" == prompt || "${1:-}" == --version ]]
EOF
cat >"$mock_bin/id" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  -un) printf 'parrot-test\n' ;;
  *) /usr/bin/id "$@" ;;
esac
EOF
cat >"$mock_bin/getent" <<'EOF'
#!/usr/bin/env bash
printf 'parrot-test:x:1000:1000:Parrot Test:%s:%s\n' "$HOME" "$MOCK_ZSH"
EOF
cat >"$mock_bin/fc-match" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  *family*) printf 'Hack Nerd Font Mono\n' ;;
  *file*) printf '%s\n' "$MOCK_FONT" ;;
esac
EOF
# fontconfig's %{charset}, which the verifier now reads as numbers. How it
# splits its ranges is a property of the font and of fontconfig, not of
# coverage, so the cases below vary exactly that (issue #390, GAP-23).
cat >"$mock_bin/fc-query" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${MOCK_FONT_CHARSET-20-7e e0b0-e0c8 f000-f381 f0001-f1af0}"
EOF
cat >"$mock_bin/bat" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == --list-themes ]]; then
  printf 'Catppuccin Latte\nCatppuccin Frappe\nCatppuccin Macchiato\nCatppuccin Mocha\n'
fi
EOF
cat >"$mock_bin/batcat" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == --list-themes ]]; then
  printf 'Catppuccin Latte\nCatppuccin Frappe\nCatppuccin Macchiato\nCatppuccin Mocha\n'
fi
EOF
cat >"$mock_bin/ip" <<'EOF'
#!/usr/bin/env bash
printf 'default via 192.0.2.1 dev enp1s0\n'
EOF
cat >"$mock_bin/findmnt" <<'EOF'
#!/usr/bin/env bash
printf 'ext4 / /dev/vda2\n'
EOF
chmod +x \
  "$mock_bin/dpkg-query" \
  "$mock_bin/bat" \
  "$mock_bin/batcat" \
  "$mock_bin/fc-match" \
  "$mock_bin/fc-query" \
  "$mock_bin/getent" \
  "$mock_bin/id" \
  "$mock_bin/ip" \
  "$mock_bin/findmnt" \
  "$mock_bin/systemd-detect-virt" \
  "$mock_bin/systemctl" \
  "$mock_bin/starship"

# The commands the verifier only resolves or asks for a version. They were
# links to the host's /usr/bin/true, which answers every argv with success, so
# a probe the verifier had got wrong passed here as readily as the right one.
# Each is now a link to one strict fixture that answers only the argv written
# to taught/<name> -- the probe check_command sends -- and refuses anything else
# with status 96 and the argv. A command taught nothing is only ever resolved,
# so running it at all is refused.
command_stub="$test_root/command-stub"
mkdir -p "$test_root/taught"
{
  printf '#!/usr/bin/env bash\ntaught_dir=%q\n' "$test_root/taught"
  cat <<'EOF'
name="${0##*/}"
if [[ -f "$taught_dir/$name" && "$*" == "$(<"$taught_dir/$name")" ]]; then
  printf '%s (Parrot fixture)\n' "$name"
  exit 0
fi
printf 'strict %s fixture rejected unsupported argv:' "$name" >&2
printf ' %q' "$@" >&2
printf '\n' >&2
exit 96
EOF
} >"$command_stub"
chmod +x "$command_stub"

probed_commands=(eza fd fdfind fzf gh lazygit pipx python python3 rg sqlite3 stow zoxide)
resolved_commands=(apt-get xclip xxd nmap hashcat john sqlmap gobuster ffuf hydra)
for command_name in "${probed_commands[@]}"; do
  printf -- '--version\n' >"$test_root/taught/$command_name"
done
printf -- '-V\n' >"$test_root/taught/tmux"
for command_name in "${probed_commands[@]}" tmux "${resolved_commands[@]}"; do
  ln -s "$command_stub" "$mock_bin/$command_name"
done
ln -s /usr/bin/jq "$mock_bin/jq"

# A fresh Zsh login, reduced to the one thing the verifier asks it: the PATH
# the deployed platform-env.zsh leaves it with. It used to be /usr/bin/true,
# which was enough while the verifier checked the PATH it had just appended to
# itself (issue #398, GAP-20). MOCK_LOGIN_PATH is what that login answers, and
# MOCK_LOGIN_PATH_SILENT models a login that answers nothing at all.
cat >"$mock_bin/zsh" <<'EOF'
#!/usr/bin/env bash
case "$*" in
*__DOTFILES_VERIFY_PATH__*)
  [[ "${MOCK_LOGIN_PATH_SILENT:-false}" != true ]] || exit 0
  printf '\n__DOTFILES_VERIFY_PATH__%s\n' "${MOCK_LOGIN_PATH:-}"
  ;;
'+m -lic exit 0') ;;
--version) printf 'zsh 5.9 (x86_64-debian-linux-gnu)\n' ;;
*)
  printf 'strict zsh fixture rejected unsupported argv:' >&2
  printf ' %q' "$@" >&2
  printf '\n' >&2
  exit 96
  ;;
esac
EOF
chmod +x "$mock_bin/zsh"

cat >"$mock_bin/git" <<'EOF'
#!/usr/bin/env bash
# The Catppuccin tmux checkout and the Lazy plugin checkouts are both real
# repositories, so every question the verifier asks about a checkout is
# answered by Git reading the fixture. A mock that answered rev-parse from the
# lock file would agree with the lock file by construction: the healthy case
# would pass on a machine with no plugins at all, and the damage case below
# could not fail.
if [[ "${1:-}" == -C && "${2:-}" == "$MOCK_TMUX_PLUGIN" ]]; then
  exec /usr/bin/git "$@"
fi
if [[ "${1:-}" == -C && "${2:-}" == "$MOCK_LAZY_ROOT"/* ]]; then
  exec /usr/bin/git "$@"
fi
if [[ "$*" == --version ]]; then
  printf 'git version 2.47.0\n'
  exit 0
fi
printf 'strict git fixture rejected unsupported argv:' >&2
printf ' %q' "$@" >&2
printf '\n' >&2
exit 96
EOF
chmod +x "$mock_bin/git"

# Every link the verifier's Stow section checks, as <link under $HOME> <source
# in the checkout>, written out rather than derived for the reason the verifier
# gives. The table is what the no-Stow case below withdraws and then restores.
parrot_stow_links="\
.zshenv zsh/.zshenv
.config/zsh/.zshrc zsh/.config/zsh/.zshrc
.config/zsh/.zprofile zsh/.config/zsh/.zprofile
.config/zsh/platform-env.zsh platforms/parrot-ctf/stow/zsh-platform/.config/zsh/platform-env.zsh
.config/zsh/platform.zsh platforms/parrot-ctf/stow/zsh-platform/.config/zsh/platform.zsh
.config/git/config git/.config/git/config
.config/mise/config.toml platforms/parrot-ctf/stow/mise-ctf/.config/mise/config.toml
.config/nvim/init.lua nvim-lazyvim/.config/nvim/init.lua
.config/dotfiles/neovim-profile platforms/parrot-ctf/stow/neovim-profile/.config/dotfiles/neovim-profile
.tmux.conf tmux/.tmux.conf
.local/bin/bat platforms/parrot-ctf/stow/command-shims/.local/bin/bat
.local/bin/fd platforms/parrot-ctf/stow/command-shims/.local/bin/fd"
deploy_stow_links() {
  local link source
  while read -r link source; do
    mkdir -p "$(dirname "$home/$link")"
    ln -sfn "$repo_root/$source" "$home/$link"
  done <<<"$parrot_stow_links"
}
deploy_stow_links

ln -s "$repo_root/nvim-lazyvim/.config/nvim/profiles/parrot-ctf/mason-packages.txt" \
  "$config/nvim/profiles/parrot-ctf/mason-packages.txt"
ln -s "$repo_root/nvim-lazyvim/.config/nvim/profiles/parrot-ctf/lazy-lock.json" \
  "$config/nvim/profiles/parrot-ctf/lazy-lock.json"
ln -s "$repo_root/starship/.config/starship/catppuccin-macchiato.toml" \
  "$config/starship/catppuccin-macchiato.toml"
printf 'macchiato\n' >"$config/dotfiles/theme"
cat >"$config/dotfiles/parrot-ctf.conf" <<'EOF'
profile=parrot-ctf
hypervisor=kvm
network=host-managed-default-nat
guest_agent=qemu-guest-agent
host_secrets=not-shared
security_tools=parrot-apt-owned
EOF

printf 'font fixture\n' >"$data/fonts/HackNerdFont/$font_pin/HackNerdFontMono-Regular.ttf"
cat >"$data/konsole/Dotfiles-Parrot-CTF.profile" <<'EOF'
[General]
Name=Dotfiles Parrot CTF
Parent=FALLBACK/
[Appearance]
Font=Hack Nerd Font Mono,10,-1,5,50,0,0,0,0,0
EOF
printf '[Desktop Entry]\nDefaultProfile=Dotfiles-Parrot-CTF.profile\n' >"$config/konsolerc"

# A package directory is not an installation: Mason promotes the staged files,
# links the executables and writes mason-receipt.json last, so a directory is
# evidence that an install was started and never that one finished. The fixture
# leaves behind what a finished install leaves, and the cases further down
# damage it one way at a time.
mason_mock_install="$repo_root/tests/support/mason-mock-install.sh"
parrot_mason_root="$data/nvim/mason"
mapfile -t parrot_mason_packages < <(
  sed -e '/^[[:space:]]*#/d' -e '/^[[:space:]]*$/d' \
    "$repo_root/nvim-lazyvim/.config/nvim/profiles/parrot-ctf/mason-packages.txt"
)
((${#parrot_mason_packages[@]} > 0)) || {
  printf 'The reduced Parrot Mason inventory is empty, so these cases prove nothing\n' >&2
  exit 1
}
"$mason_mock_install" --pins "$repo_root/common/mason-package-versions.txt" \
  "$parrot_mason_root" "${parrot_mason_packages[@]}"

parrot_lazy_lock="$repo_root/nvim-lazyvim/.config/nvim/profiles/parrot-ctf/lazy-lock.json"

# A plugin directory is not a checkout either: an interrupted clone leaves one
# behind. The fixture leaves what a finished Lazy install leaves, taking the
# commits from the profile's own lock file so a bumped pin cannot leave this
# suite describing a machine no lock file describes.
"$repo_root/tests/support/lazy-mock-install.sh" \
  "$parrot_lazy_lock" "$data"

# The pinned Catppuccin tmux checkout, as common/install-tmux-theme.sh leaves it.
tmux_plugin="$data/tmux/plugins/catppuccin"
tmux_pin="$(sed -n 's/^version="\(v[0-9][0-9.]*\)"$/\1/p' "$repo_root/common/install-tmux-theme.sh")"
mkdir -p "$tmux_plugin"
/usr/bin/git -C "$tmux_plugin" init -q
printf '# theme\n' >"$tmux_plugin/catppuccin.tmux"
/usr/bin/git -C "$tmux_plugin" add catppuccin.tmux
/usr/bin/git -C "$tmux_plugin" -c user.name=Test -c user.email=test@example.invalid \
  commit -qm theme
/usr/bin/git -C "$tmux_plugin" tag "$tmux_pin"

# Install-time state the verifier reads and never writes (issue #345).
parrot_mise_context="$home/.local/state/dotfiles/mise-context"
mkdir -p "$parrot_mise_context"

# The PATH the deployed platform-env.zsh leaves a login with: Parrot's standard
# directories appended to what the session inherited, and /snap/bin only on a
# machine that has Snap, which is the decision that file makes. The fixture
# models the hook because the verifier is no longer allowed to be the hook.
# The suite's own Bash is `bash` on that fixed PATH, as test_isolate_path
# arranges elsewhere: on a Mac /bin/bash is Apple's 3.2, which the
# verifier's `declare -A` and `mapfile` do not survive. timeout, which the
# headless Neovim check runs under, is the Homebrew coreutils one there, outside
# /usr/bin and /bin.
ln -sf -- "$BASH" "$mock_bin/bash"
ln -sf -- "$(type -P timeout)" "$mock_bin/timeout"
parrot_login_path="$mock_bin:/usr/bin:/bin:/usr/local/sbin:/usr/sbin:/sbin"
[[ ! -d /snap/bin ]] || parrot_login_path="$parrot_login_path:/snap/bin"

verify_environment=(
  env
  "MOCK_LOGIN_PATH=$parrot_login_path"
  "HOME=$home"
  "XDG_CONFIG_HOME=$config"
  "XDG_DATA_HOME=$data"
  "XDG_STATE_HOME=$home/.local/state"
  "PATH=$mock_bin:/usr/bin:/bin"
  "MISE_DATA_DIR=$data/mise"
  "MOCK_NVIM=$nvim_install"
  "MOCK_LAZY_ROOT=$data/nvim/lazy"
  "MOCK_TMUX_PLUGIN=$tmux_plugin"
  "MOCK_ZSH=$mock_bin/zsh"
  "MOCK_FONT=$data/fonts/HackNerdFont/$font_pin/HackNerdFontMono-Regular.ttf"
  "SHELL=$mock_bin/zsh"
  "OS_RELEASE_FILE=$test_root/os-release"
  "QEMU_AGENT_CHANNEL=$channels/org.qemu.guest_agent.0"
  "SPICE_AGENT_CHANNEL=$channels/com.redhat.spice.0"
)

# The healthy fixture must verify with nothing failing, and this is where that
# is decided. Capturing the run in a bare assignment let errexit end the suite
# the instant one check failed, with the verifier's own output still inside the
# substitution and not a line printed: a check that failed on every run showed
# up here as a bare exit 1 and said nothing about itself. Keep the status and
# print what the run reported.
set +e
verification_output="$(
  "${verify_environment[@]}" \
    "$repo_root/platforms/parrot-ctf/scripts/verify.sh" 2>&1
)"
verification_status=$?
set -e
if ((verification_status != 0)); then
  printf 'The healthy Parrot fixture failed verification (exit %d):\n' "$verification_status" >&2
  printf '%s\n' "$verification_output" >&2
  exit 1
fi
# The healthy fixture reports manual assurances and unobserved checks, and the
# summary now says so. It used to print four "NOT OBSERVED:" lines and two
# manual assurances through uncounted printfs and still end on the unqualified
# "Parrot CTF verification passed.", which finish_verification reserves for a
# run with none of them (issue #396, GAP-21).
verification_plain="$(sed $'s/\033\\[[0-9;]*m//g' <<<"$verification_output")"
grep -Eq 'Parrot CTF verification completed with warnings and unobserved checks: [0-9]+ warning\(s\), [0-9]+ unobserved check\(s\)' \
  <<<"$verification_plain" || {
  printf 'A run reporting manual assurances and unobserved checks did not say so in its summary:\n' >&2
  printf '%s\n' "$verification_output" >&2
  exit 1
}
if grep -Fq 'Parrot CTF verification passed.' <<<"$verification_output"; then
  printf 'A run reporting manual assurances and unobserved checks claimed an unqualified pass.\n' >&2
  exit 1
fi
printf 'PASS: a run with degraded outcomes does not report an unqualified pass\n'
grep -Fq "Catppuccin tmux is at the pinned $tmux_pin" <<<"$verification_output"
# Every Stow link resolves to the exact repository file, not merely to
# something under the package root (issue #369).
for stow_link in \
  "$home/.zshenv -> $repo_root/zsh/.zshenv" \
  "$config/zsh/platform.zsh -> $repo_root/platforms/parrot-ctf/stow/zsh-platform/.config/zsh/platform.zsh" \
  "$config/mise/config.toml -> $repo_root/platforms/parrot-ctf/stow/mise-ctf/.config/mise/config.toml" \
  "$local_bin/bat -> $repo_root/platforms/parrot-ctf/stow/command-shims/.local/bin/bat"; do
  grep -Fq "$stow_link" <<<"$verification_output" || {
    printf 'A healthy fixture did not report the expected Stow source: %s\n' "$stow_link" >&2
    printf '%s\n' "$verification_output" >&2
    exit 1
  }
done
printf 'PASS: a healthy fixture reports the exact Stow source of every link\n'

# The APT packages the verifier checks are exactly the Parrot base and
# vm-guest rows of the manifest, minus mise, the one declared package an
# upstream installer rather than APT provides.
expected_apt_packages() {
  awk -F '\t' '$2 == "parrot-ctf" && ($1 == "base" || $1 == "vm-guest") { print $9 }' "$1" |
    tr ',' '\n' | grep -vx -e mise -e - | sort -u
}
checked_apt_packages() {
  sed -n 's/^.* \([^ ]*\) is APT-owned$/\1/p' <<<"$1" | sort -u
}
compare_apt_packages() {
  local expected="$1" checked="$2" unchecked undeclared
  unchecked="$(comm -23 <(printf '%s\n' "$expected") <(printf '%s\n' "$checked"))"
  undeclared="$(comm -13 <(printf '%s\n' "$expected") <(printf '%s\n' "$checked"))"
  [[ -n "$unchecked$undeclared" ]] || return 0
  printf 'Parrot verifier packages differ from config/capabilities.tsv; unchecked: %s; undeclared: %s\n' \
    "${unchecked//$'\n'/ }" "${undeclared//$'\n'/ }" >&2
  return 1
}

registry_packages="$(expected_apt_packages "$repo_root/config/capabilities.tsv")"
[[ "$registry_packages" == *build-essential* && "$registry_packages" == *qemu-guest-agent* ]]
compare_apt_packages "$registry_packages" "$(checked_apt_packages "$verification_output")"

# Negative control: the verifier really reads the row. Drop one package from a
# scratch copy of the manifest and the checked set no longer matches the
# registry, naming the package that went unchecked.
scratch_manifest="$test_root/capabilities.tsv"
awk -F '\t' -v OFS='\t' '$1 == "base" && $2 == "parrot-ctf" { sub(/(^|,)curl,/, ",", $9); sub(/^,/, "", $9) } { print }' \
  "$repo_root/config/capabilities.tsv" >"$scratch_manifest"
scratch_output="$(
  "${verify_environment[@]}" "CAPABILITY_MANIFEST=$scratch_manifest" \
    "$repo_root/platforms/parrot-ctf/scripts/verify.sh" 2>&1
)" || true
if compare_apt_packages "$registry_packages" "$(checked_apt_packages "$scratch_output")" \
  2>"$test_root/package-drift.log"; then
  printf 'A package removed from the manifest row was still checked by the verifier.\n' >&2
  exit 1
fi
grep -Fq 'unchecked: curl;' "$test_root/package-drift.log"
printf 'PASS: the Parrot verifier checks exactly the registry package rows\n'
grep -Fq 'python3 remains Parrot/APT-owned' <<<"$verification_output"
grep -Fq 'Neovim 0.12.5 satisfies the >= 0.12 baseline' <<<"$verification_output"
grep -Fq 'Mason inventory exactly matches the reduced Parrot profile' <<<"$verification_output"
grep -Fq 'Lazy plugins match ' <<<"$verification_output"
grep -Fq 'Markdown preview server: ' <<<"$verification_output"
grep -Fq 'VERIFIED: default route/interface observed' <<<"$verification_output"
grep -Fq 'NOT OBSERVED: mounted 9p or virtiofs host filesystem' <<<"$verification_output"
grep -Fq 'MANUAL ASSURANCE REQUIRED:' <<<"$verification_output"

# Negative control for the plugin check: it is the reason the start above is
# run in verify mode, so it has to be able to fail. A plugin the lock file
# names and the tree does not is what a repairing start used to erase.
missing_plugin="$(jq -r 'keys[0]' "$parrot_lazy_lock")"
mv "$data/nvim/lazy/$missing_plugin" "$test_root/withheld-plugin"
if "${verify_environment[@]}" \
  "$repo_root/platforms/parrot-ctf/scripts/verify.sh" \
  >"$test_root/missing-plugin.log" 2>&1; then
  printf 'Parrot verification accepted a lockfile plugin that is not installed.\n' >&2
  exit 1
fi
grep -Fq "Lazy plugin not installed: $missing_plugin" "$test_root/missing-plugin.log"
mv "$test_root/withheld-plugin" "$data/nvim/lazy/$missing_plugin"
printf 'PASS: a locked plugin missing from the tree is reported, not installed\n'

# Writeups need the preview, and a checkout at the locked commit with no server
# is what a headless install whose build never finished left behind.
parrot_preview_server="$data/nvim/lazy/markdown-preview.nvim/app/bin/$(bash -c 'source "$1/common/lib/markdown-preview.sh" && markdown_preview_server_name' _ "$repo_root")"
mv "$parrot_preview_server" "$test_root/withheld-preview-server"
if "${verify_environment[@]}" \
  "$repo_root/platforms/parrot-ctf/scripts/verify.sh" \
  >"$test_root/missing-preview-server.log" 2>&1; then
  printf 'Parrot verification accepted a Markdown preview with no server.\n' >&2
  exit 1
fi
grep -Fq 'Markdown preview server absent: ' "$test_root/missing-preview-server.log"
mv "$test_root/withheld-preview-server" "$parrot_preview_server"
printf 'PASS: a Markdown preview with no server is reported\n'

mkdir -p "$data/nvim/mason/packages/roslyn"
if "${verify_environment[@]}" \
  "$repo_root/platforms/parrot-ctf/scripts/verify.sh" \
  >"$test_root/unexpected-mason.log" 2>&1; then
  printf 'Parrot verification accepted an unexpected Mason package.\n' >&2
  exit 1
fi
grep -Fq 'Mason inventory mismatch' "$test_root/unexpected-mason.log"
grep -Fq 'roslyn' "$test_root/unexpected-mason.log"
rmdir "$data/nvim/mason/packages/roslyn"
printf 'PASS: an unlisted Mason package is a failure, not a warning, on this profile\n'

# The reduced profile is a set *and* a claim that each member is installed.
# Comparing directory names alone let an empty or interrupted package satisfy
# it (#366), which is the same defect #346 fixed in the shared verifier. Each
# case damages one package; the five beside it must keep passing, so a check
# that had started failing everything would be caught here too.
mason_damaged_package="ruff"
mason_healthy_package="stylua"
mason_inventory_text="$(printf '%s\n' "${parrot_mason_packages[@]}")"
for mason_package in "$mason_damaged_package" "$mason_healthy_package"; do
  grep -Fxq "$mason_package" <<<"$mason_inventory_text" || {
    printf 'The reduced profile no longer lists %s, so these cases prove nothing\n' \
      "$mason_package" >&2
    exit 1
  }
done

mason_damage_case() {
  local case_name="$1"
  local expected="$2"
  local log="$test_root/mason-$case_name.log"

  if "${verify_environment[@]}" \
    "$repo_root/platforms/parrot-ctf/scripts/verify.sh" >"$log" 2>&1; then
    printf 'Parrot verification accepted a Mason package left %s.\n' "$case_name" >&2
    exit 1
  fi
  grep -Fq "$expected" "$log" || {
    printf 'The "left %s" case was not reported clearly:\n' "$case_name" >&2
    cat "$log" >&2
    exit 1
  }
  # The set is still exactly right, so this is the identity check speaking and
  # not the name comparison finding a package gone.
  if grep -Fq 'Mason inventory mismatch' "$log"; then
    printf 'The "left %s" case changed the package set; it must not.\n' "$case_name" >&2
    exit 1
  fi
  grep -Fq "Mason: $mason_healthy_package" "$log" || {
    printf 'The undamaged package stopped passing in the "left %s" case.\n' "$case_name" >&2
    exit 1
  }
  printf 'PASS: Parrot verification rejects a Mason package left %s\n' "$case_name"
}

mason_restore_damaged() {
  rm -rf -- "$parrot_mason_root/packages/$mason_damaged_package"
  "$mason_mock_install" --pins "$repo_root/common/mason-package-versions.txt" \
    "$parrot_mason_root" "$mason_damaged_package"
}

# The reproduction: a directory and nothing in it.
rm -rf -- "$parrot_mason_root/packages/$mason_damaged_package"
mkdir -p "$parrot_mason_root/packages/$mason_damaged_package"
mason_damage_case empty \
  "Mason package $mason_damaged_package is not completely installed"
mason_restore_damaged

# An install interrupted after its files were promoted and linked, before the
# receipt was written.
rm -f -- "$parrot_mason_root/packages/$mason_damaged_package/mason-receipt.json"
mason_damage_case interrupted \
  "Mason package $mason_damaged_package is not completely installed"
mason_restore_damaged

# The executable the receipt claims, gone from Mason's bin directory.
rm -f -- "$parrot_mason_root/bin/$mason_damaged_package"
mason_damage_case unlinked \
  "$parrot_mason_root/bin/$mason_damaged_package, which is missing or not executable"
mason_restore_damaged

# ...and the repaired profile passes again, unchanged by being verified.
mason_tree_before="$(find "$parrot_mason_root" -type f -exec sha256sum {} + | sort)"
[[ -n "$mason_tree_before" ]] || {
  printf 'The Mason fixture wrote no files, so the untouched check proves nothing\n' >&2
  exit 1
}
if ! "${verify_environment[@]}" \
  "$repo_root/platforms/parrot-ctf/scripts/verify.sh" \
  >"$test_root/mason-healthy.log" 2>&1; then
  printf 'Parrot verification failed a complete reduced Mason profile:\n' >&2
  cat "$test_root/mason-healthy.log" >&2
  exit 1
fi
for mason_package in "${parrot_mason_packages[@]}"; do
  grep -Fq "Mason: $mason_package" "$test_root/mason-healthy.log" || {
    printf 'A complete Mason package was not reported as installed: %s\n' \
      "$mason_package" >&2
    exit 1
  }
done
[[ "$mason_tree_before" == \
  "$(find "$parrot_mason_root" -type f -exec sha256sum {} + | sort)" ]] || {
  printf 'Verifying a complete Mason installation changed it\n' >&2
  exit 1
}
printf 'PASS: a complete reduced Mason profile passes and is left untouched\n'

# A link that resolves inside the package it is supposed to come from, at a
# file that is not the one Stow deploys there. The zsh-platform package holds
# platform.zsh and platform-env.zsh side by side, so before the call sites
# passed the expected source this redirect satisfied "resolves somewhere below
# .../stow/zsh-platform" and was reported as owned and green (issue #369).
ln -sfn "$repo_root/platforms/parrot-ctf/stow/zsh-platform/.config/zsh/platform-env.zsh" \
  "$config/zsh/platform.zsh"
if "${verify_environment[@]}" \
  "$repo_root/platforms/parrot-ctf/scripts/verify.sh" \
  >"$test_root/mislinked-stow.log" 2>&1; then
  printf 'Parrot verification accepted a link to another file in the same Stow package.\n' >&2
  cat "$test_root/mislinked-stow.log" >&2
  exit 1
fi
grep -Fq "$config/zsh/platform.zsh is owned by $repo_root/platforms/parrot-ctf/stow/zsh-platform but is not the file Stow should have linked" \
  "$test_root/mislinked-stow.log" || {
  printf 'The mislinked Stow file was not named as the reason:\n' >&2
  cat "$test_root/mislinked-stow.log" >&2
  exit 1
}
printf 'PASS: a link to another file in the same Stow package fails verification\n'
ln -sfn "$repo_root/platforms/parrot-ctf/stow/zsh-platform/.config/zsh/platform.zsh" \
  "$config/zsh/platform.zsh"

# --- A guest Stow never ran on, with two tools that do not work --------------
#
# The Stow links and the command checks had only ever passed here, so nothing
# showed that any of them could fail. One run answers for all of them rather
# than one run per check, and the failures are named exactly, so none can hide
# behind another.
#
# The links fail three ways: most are absent, the mise manifest is a copy
# rather than a link (a hand-copied config, which also leaves the manifest
# check a file to read), and the fd shim points into a checkout that moved.
#
# rg resolves and cannot start, as a binary whose shared library is gone does,
# so the probed form fails on running rather than on resolving. The plain form
# can only fail on absence, and absence is the one thing this fixture cannot
# promise: the verifier appends the host's sbin directories to PATH, and on
# Fedora those are /usr/bin itself. So the missing tool is whichever of xclip
# and xxd the host lacks there, and a host with both is told so, not passed.
missing_command=""
for candidate in xclip xxd; do
  if ! (PATH=/usr/bin:/bin:/usr/local/sbin:/usr/sbin:/sbin:/snap/bin && command -v "$candidate" >/dev/null); then
    missing_command="$candidate"
    break
  fi
done
[[ -n "$missing_command" ]] ||
  _test_die 'this host provides xclip and xxd on the PATH the Parrot verifier searches, so no fixture here can model a missing command'

broken_rg="$test_root/broken-rg"
cat >"$broken_rg" <<'EOF'
#!/usr/bin/env bash
# A binary whose shared library is gone fails before it reads an argument, but
# this fixture is taught only the probe, so another call is refused as such.
if [[ "$*" == --version ]]; then
  printf 'rg: error while loading shared libraries: libpcre2-8.so.0: cannot open shared object file\n' >&2
  exit 127
fi
printf 'strict rg fixture rejected unsupported argv:' >&2
printf ' %q' "$@" >&2
printf '\n' >&2
exit 96
EOF
chmod +x "$broken_rg"
ln -sfn "$broken_rg" "$mock_bin/rg"
rm -f -- "$mock_bin/$missing_command"

no_stow_failures=()
while read -r link source; do
  rm -f -- "$home/$link"
  case "$link" in
  .config/mise/config.toml)
    cp -- "$repo_root/$source" "$home/$link"
    no_stow_failures+=("$home/$link is not a symlink; ")
    ;;
  .local/bin/fd)
    ln -s -- "$test_root/moved-checkout/$source" "$home/$link"
    no_stow_failures+=("$home/$link is a dangling symlink; ")
    ;;
  *) no_stow_failures+=("$home/$link is missing; ") ;;
  esac
done <<<"$parrot_stow_links"

run_capture "${verify_environment[@]}" "$repo_root/platforms/parrot-ctf/scripts/verify.sh"
assert_failure
assert_verifier_failures "$TEST_OUTPUT" "${no_stow_failures[@]}" \
  "rg resolves to $mock_bin/rg but does not run: 'rg --version' exited 127 (rg: error while loading shared libraries" \
  "$missing_command not found"
printf 'PASS: absent Stow links, a tool that cannot start and a missing tool are each reported\n'
ln -sfn "$command_stub" "$mock_bin/rg"
ln -s "$command_stub" "$mock_bin/$missing_command"
deploy_stow_links

ln -s "$command_stub" "$local_bin/nmap"
if "${verify_environment[@]}" \
  "$repo_root/platforms/parrot-ctf/scripts/verify.sh" \
  >"$test_root/shadowed-tool.log" 2>&1; then
  printf 'Parrot verification accepted a user security-tool shim.\n' >&2
  exit 1
fi
grep -Fq 'Protected security-tool shim present: nmap' "$test_root/shadowed-tool.log"
grep -Fq 'command -v:' "$test_root/shadowed-tool.log"

unlink "$local_bin/nmap"
unlink "$mock_bin/john"
if "${verify_environment[@]}" \
  "$repo_root/platforms/parrot-ctf/scripts/verify.sh" \
  >"$test_root/missing-tool.log" 2>&1; then
  printf 'Parrot verification accepted an installed but unresolvable john executable.\n' >&2
  exit 1
fi
grep -Fq 'john is installed by Parrot but is not resolvable' "$test_root/missing-tool.log"

# The Parrot verifier reaches mise too, and is read-only about the context it
# resolves from (issue #345).
printf '[tools]\nstray = "1"\n' >"$parrot_mise_context/.mise.toml"
stray_digest="$(sha256sum <"$parrot_mise_context/.mise.toml" | cut -d ' ' -f 1)"
if "${verify_environment[@]}" \
  "$repo_root/platforms/parrot-ctf/scripts/verify.sh" \
  >"$test_root/stray-context.log" 2>&1; then
  printf 'Parrot verification accepted a contaminated mise context.\n' >&2
  exit 1
fi
grep -Fq 'mise resolution is not deterministic' "$test_root/stray-context.log"
grep -Fq '.mise.toml' "$test_root/stray-context.log"
# ...and nothing in that run claims an answer it got through the contaminated
# context. The headless Neovim start called mise directly while the version
# read two lines above it went through run_mise, so this one run printed both
# "Neovim unknown does not satisfy the >= 0.12 baseline" and "Reduced LazyVim
# profile starts headlessly": a green tick earned in a context the verifier
# had just declared non-deterministic.
if grep -Fq 'Reduced LazyVim profile starts headlessly' "$test_root/stray-context.log"; then
  printf 'The headless Neovim check passed using a contaminated mise context.\n' >&2
  cat "$test_root/stray-context.log" >&2
  exit 1
fi
grep -Fq 'Refusing to run mise' "$test_root/stray-context.log" || {
  printf 'The headless Neovim check did not report why it could not run mise:\n' >&2
  cat "$test_root/stray-context.log" >&2
  exit 1
}
printf 'PASS: no check claims an answer obtained through a contaminated mise context\n'
if [[ ! -f "$parrot_mise_context/.mise.toml" ]]; then
  printf 'Parrot verification deleted the stray declaration it was meant to report.\n' >&2
  exit 1
fi
if [[ "$stray_digest" != "$(sha256sum <"$parrot_mise_context/.mise.toml" | cut -d ' ' -f 1)" ]]; then
  printf 'Parrot verification rewrote the stray declaration in the mise context.\n' >&2
  exit 1
fi
rm -f "$parrot_mise_context/.mise.toml"
printf 'PASS: the Parrot verifier reports a contaminated mise context and leaves it in place\n'

# An earlier case left john unresolvable and nmap shadowed. Restore both, so
# each run below fails on the one fact it changes rather than on a standing
# failure that would satisfy any exit-status check.
ln -s "$command_stub" "$mock_bin/john"

# --- The login PATH is read from the login, not from this verifier's own -----
#
# establish_parrot_command_environment appends /usr/local/sbin, /usr/sbin,
# /sbin and, when it exists, /snap/bin before these checks run, using a helper
# that also strips prior duplicates of the entry it adds. Asserting $PATH
# afterwards asserted what this script had just done: a login that really lost
# /usr/sbin passed, and a duplicate of it was silently repaired before the
# duplicate scan could see it (issue #398, GAP-20).

login_path_case() {
  local description="$1"
  local expected="$2"
  local log="$test_root/login-path.log"
  shift 2

  if "${verify_environment[@]}" "$@" \
    "$repo_root/platforms/parrot-ctf/scripts/verify.sh" >"$log" 2>&1; then
    printf 'Parrot verification accepted %s.\n' "$description" >&2
    exit 1
  fi
  grep -Fq "$expected" "$log" || {
    printf 'The "%s" case was not reported clearly:\n' "$description" >&2
    cat "$log" >&2
    exit 1
  }
  printf 'PASS: Parrot verification rejects %s\n' "$description"
}

login_path_case 'a login PATH that lost /usr/sbin' \
  'The Zsh login PATH is missing standard Parrot directory: /usr/sbin' \
  "MOCK_LOGIN_PATH=${parrot_login_path/:\/usr\/sbin/}"

login_path_case 'a login PATH carrying a duplicate this verifier would have repaired' \
  'The Zsh login PATH contains duplicate entries: /usr/sbin' \
  "MOCK_LOGIN_PATH=$parrot_login_path:/usr/sbin"

login_path_case 'a Zsh login that reports no PATH at all' \
  'A fresh Zsh login did not report a PATH' \
  MOCK_LOGIN_PATH_SILENT=true

# --- Font coverage is a numeric question, not a substring one ----------------
#
# The old predicates reduced to "does the charset text contain e0b0" and
# "...contain f000", so the answer turned on how fontconfig split its ranges.
# Each case below is one of the splits that gave a wrong answer (issue #390,
# GAP-23).

font_charset_case() {
  local description="$1"
  local charset="$2"
  local expected="$3"
  local log="$test_root/font-charset.log"

  "${verify_environment[@]}" "MOCK_FONT_CHARSET=$charset" \
    "$repo_root/platforms/parrot-ctf/scripts/verify.sh" >"$log" 2>&1 || true
  grep -Fq "$expected" "$log" || {
    printf 'The "%s" case was not reported clearly:\n' "$description" >&2
    cat "$log" >&2
    exit 1
  }
  printf 'PASS: %s\n' "$description"
}

# A range that contains U+E0B0 without spelling it. The old check failed this
# font, which covers the glyph.
font_charset_case 'a range containing U+E0B0 without spelling it is coverage' \
  '20-7e e0a0-e0d4 f000-f381' \
  'Terminal font covers representative Starship Powerline and Nerd Font glyphs'

# f0001-f1af0 is a range Nerd Font charsets genuinely carry, and it does not
# contain U+F000. The old check read the digits and passed it.
font_charset_case 'a Nerd Font range that starts past U+F000 is not coverage' \
  '20-7e e0b0-e0c8 f0001-f1af0' \
  'Terminal font does not cover U+F000'

# 1e0b0-1e0b5 covers none of the Powerline block.
font_charset_case 'a range whose digits merely contain e0b0 is not coverage' \
  '20-7e 1e0b0-1e0b5 f000-f381' \
  'Terminal font does not cover U+E0B0'

font_charset_case 'a font fontconfig reports no character set for is a failure' \
  '' \
  'fontconfig reported no character set'

printf 'Parrot clean-install and PATH ownership verification tests passed.\n'