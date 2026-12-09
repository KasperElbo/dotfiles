# Apple Silicon macOS workstation

This is the clean-machine path for the 16-inch MacBook Pro with M5 Pro. It
targets native `arm64`, the current macOS release, and the same keyboard-first
working model as the Fedora/Sway setup. It does not install Rosetta, disable
SIP, replace Gatekeeper, or commit machine-local identity and authentication.

The guide was checked against macOS Tahoe 26.6.2, Apple's current release on
2026-09-08. Check [Apple's release list](https://support.apple.com/en-us/100100)
and finish Software Update before a fresh installation.

Status labels in this guide mean:

- **Automated** — performed by the installer and safe to repeat.
- **Manual required** — GUI-, permission-, security-, or identity-dependent.
- **Optional** — installed only through an explicit flag or choice.

## 1. Fresh macOS and command-line prerequisites

1. **Manual required:** Complete Setup Assistant, install all macOS updates,
   and log in as the normal workstation user.
2. **Manual required:** Open Terminal and install Apple's Command Line Tools:

   ```bash
   xcode-select --install
   ```

   Finish the GUI installer before continuing. Homebrew requires the Command
   Line Tools. The dotfiles installer will stop if they are absent.
3. Clone the repository. The initial `git` command can also prompt for the
   Command Line Tools on a completely fresh Mac:

   ```bash
   mkdir -p ~/src
   git clone https://github.com/KasperElbo/dotfiles.git ~/src/dotfiles
   cd ~/src/dotfiles
   ```

## 2. Inspect and run the bootstrap

### System-Bash compatibility boundary

`install.sh` is deliberately a small Bash 3.2-compatible entry point. It reads
only `--platform` and `--rerun` (and, for a `--rerun` that names no platform,
the recorded platform from `install.conf`) while retaining the original
`"$@"` vector. For the macOS
profile it explicitly asks native Homebrew for the installed `bash` formula
prefix, then re-executes `scripts/install-main.sh` with Bash 4.4 or newer and
the original arguments. The real dispatcher keeps that interpreter when it
starts `platforms/macos/install.sh`; all capability, preflight, execution
plan, lifecycle-state, apply, and verification behavior remains on the modern
side of this boundary.

If native Homebrew or its Bash formula is absent, an applying run uses
Homebrew's supported installer and installs the `bash` formula before the
normal lifecycle can begin. This small, explicitly reported bootstrap mutation
cannot be represented as an ordinary execution-plan step because the plan
requires modern Bash. A bootstrap failure therefore writes no misleading
lifecycle success state. `--help` and `--dry-run` never perform this bootstrap
mutation; without modern Bash, dry-run reports the prerequisite bootstrap plan
and explains that rerunning it after the interpreter exists will show the full
resolved plan. `./install.sh --help` (or `-h`) needs no `--platform` on a Mac:
help that names no platform is answered with this platform's help, through the
same read-only bootstrap.

Apple's Bash 3.2 is supported for `install.sh` and
`scripts/bootstrap-macos.sh`. The real installer and direct platform entry
point continue to require Bash 4.4 or newer.

The stowed commands are a second execution surface with the same boundary, and
a different one from the installer's: they are launched from a login shell, a
key binding or automation, with whatever PATH that environment has, so `env
bash` may well resolve to Apple's. Each command macOS puts on `PATH` is
therefore one of two things, and `tests/test-macos-command-surface.sh` enforces
which:

- **Safe under Apple's Bash as it stands** — it loads no shared library and
  stays inside the 3.2 dialect. `aerospace-workspace-grid` is this.
- **Modern-Bash-only, behind the boundary** — it sources
  `common/lib/modern-bash.sh` and re-executes under a supported Bash before
  loading anything that needs one. `theme` is this, because it reaches
  `install-selection.sh`, whose `declare -A` fails at source time under 3.2.

The command list comes from the macOS stow packages in
`config/capabilities.tsv`, so a new package is audited as soon as it is
declared. Making every shared script 3.2-compatible is not the goal; the
repository's Bash 4.4+ baseline is unchanged.

The portable entry points are a third surface with the same problem: `./doctor`
is `#!/usr/bin/env bash`, which resolves to Apple's Bash whenever Homebrew is
not ahead of `/bin` on `PATH` — precisely the broken `PATH` that
[troubleshooting](../troubleshooting.md) sends you to `./doctor` to diagnose.
`scripts/doctor.sh`, `scripts/lint.sh` and `scripts/test.sh` therefore select a
supported Bash the way `theme` does, and the same audit covers them and the
scripts each entry point `exec`s. It admits one further answer there:
`scripts/install-main.sh` neither stays in the 3.2 dialect nor re-executes, it
**refuses** before loading anything modern and names the bootstrap that fixes
it — installing an interpreter is the bootstrap's job, with your consent, not a
side effect of a health report. That input set is read from the "Portable entry
point" row of
[repository conventions](../architecture/repository-conventions.md) and from
the root-level `public-entrypoint` rows of `config/shell-file-roles.tsv`, so a
new entry point is audited when it is given its role.

Because `doctor` is a subcommand and not a platform option, `./doctor`,
`./install.sh doctor` and `./install.sh --platform macos doctor` all reach that
report, and none of them runs the Homebrew bootstrap.

**Automated:** Preview the exact plan without changing the machine:

```bash
./install.sh --platform macos --dry-run
```

Install the default profile:

```bash
./install.sh --platform macos
```

The installer:

1. refuses non-macOS, non-`arm64`, and Rosetta-translated shells;
2. installs native Homebrew at `/opt/homebrew` if needed;
3. installs the Homebrew-owned tools in `platforms/macos/Brewfile` and
   Ghostty;
4. reuses the common Zsh, Starship, Git, Ghostty, Neovim/LazyVim, tmux, fzf,
   bat, eza, ripgrep, fd, zoxide, mise, and Catppuccin packages through Stow;
5. installs the existing mise-owned .NET, Node/JS, Python, and portable CLI
   inventory;
6. sets a registered Zsh as the account login shell when the account does not
   already use one;
7. applies the small reversible defaults set below; and
8. installs and launches AeroSpace, unless `--no-aerospace` was given (see
   below), and runs architecture/configuration verification.

AeroSpace is its own selectable capability, the way Sway is on Fedora. It is
selected by default, so a plain install or rerun keeps it; pass
`--no-aerospace` for a Mac without a tiling window manager. That skips the
AeroSpace cask, its Stow package and its launch, and the verifier skips its
checks. It removes nothing an earlier install left behind: the verifier keeps
checking a stowed AeroSpace configuration until it is removed with the
commands in section 9, "Verification and rollback".

Any Zsh listed in `/etc/shells` is supported, so Apple's `/bin/zsh` and a
deliberately selected Homebrew Zsh are both left alone. The shell is changed
only when the current one is not a registered Zsh, using `chsh` through `sudo`,
and the change is verified afterwards. Root invocations refuse to touch it. Open
a new terminal session after a change before expecting Zsh.

Homebrew's path is placed before Apple's system paths. The GNU coreutils
`gnubin` path is also added because the shared LazyVim bootstrap uses GNU
`timeout`. macOS's native `open`, `pbcopy`, and `pbpaste` remain the integration
surface; the profile adds no Linux-shaped wrappers.

For an unattended run after reviewing the plan:

```bash
sudo -v
./install.sh --platform macos --non-interactive
```

The preflight establishes the `sudo` authorization the run will need before
the first step, so `--non-interactive` never stops on a password prompt: this
profile needs `sudo` when Homebrew has to be installed and when the account's
login shell has to be moved to a registered Zsh, and either one makes the
cached authorization above a precondition. A Mac that already has Homebrew and
a registered Zsh login shell needs no `sudo` at all.

Use `--no-defaults` to deploy tools and configuration without changing macOS
preferences. Use `--dev-workflows` to also run the network-dependent
disposable .NET, Angular, Python and JSON workflows described below.
`--workflows`/`--no-workflows` are deprecated spellings that still resolve to
identical behaviour and warn.

## 3. Package ownership

Do not install a second copy of anything through another manager. Which owner
installs which package, on macOS as on every platform, is in
[package ownership](../architecture/package-ownership.md#package-inventory);
the ownership rules themselves, and why Homebrew is confined to native machine
tools, are in the same document.

Two macOS-specific consequences: `/usr/local/bin/brew` is treated as an
accidental Intel Homebrew install and fails verification, and Rosetta is never
installed to make an x86-only package work. EasyDotnet's pinned companion tool
bundles the native `osx-arm64` `netcoredbg` that the C# DAP configuration
launches, so the macOS verifier rejects a Mason-owned or `osx-x64` debugger
path while the CI probe records legacy Intel behavior without installing
Rosetta.

## Terminal

The terminal is **Ghostty**, installed from the Brewfile as part of the
baseline and configured by the portable `ghostty` Stow package plus the
macOS-only `ghostty-macos` package below. Like the rest of the baseline it is
not optional and has no flag; Terminal.app and iTerm are left untouched.

### Left Option is Alt

The shared shell workflow binds `Alt-C` to fzf's directory picker, alongside
`Ctrl-R` and `Ctrl-T`. A Mac has no Alt key, and Ghostty does not send Option
as Meta unless it is told to, so on a Danish layout `Option+C` would type a
character instead of reaching the widget.

The `ghostty-macos` Stow package sets `macos-option-as-alt = left`, loaded
through the portable config's `config-file = ?macos.conf`, which resolves to
nothing on the platforms that do not stow it. **Left Option** therefore reaches
the shell as Alt/Meta, and **Right Option** is deliberately left alone so it
still types the symbols a Danish layout puts behind it.

`ghostty +show-config` prints what the installed terminal actually resolved,
which is what the verifier checks. The
[keybindings reference](../reference/keybindings.md) and the macOS cheat sheet
record the physical-key mapping.

## 4. Development workflows

The .NET, Angular, Python, JSON and Markdown workflows are shared across
platforms and documented in
[the development guide](../workflows/development.md). macOS runs the same
disposable fixtures:

```bash
./install.sh --platform macos --dev-workflows
```

```bash
./scripts/test-dev-workflows.sh --dotnet
./scripts/test-dev-workflows.sh --angular
./scripts/test-dev-workflows.sh --python
./scripts/test-dev-workflows.sh --json
```

`--latex` is deliberately absent from that list: this installer provisions no
TeX distribution on macOS. See the next section before running it.

Interactive breakpoints and editor navigation still require a real Neovim UI:
open each fixture or a normal project, run `:checkhealth`, use definition and
references, and place one breakpoint. The automated fixture verifies the
underlying build/debug shapes but cannot assert a human editor interaction.

### LaTeX is externally managed on macOS

This installer does not own a TeX distribution on macOS, and `--latex` is not a
macOS installer flag — passing it fails with that message rather than silently
doing nothing. macOS bootstrap is not "LaTeX-complete": nothing here installs
`latexmk`, `pdflatex`, `biber`, or `latexindent`. `config/capabilities.tsv`
records this as `latex`/`macos` with the provider `user-managed`, so the
generated support matrix shows the absence and its owner rather than implying
parity with Fedora.

The editor configuration is kept anyway, as dormant compatibility
configuration. Install MacTeX or BasicTeX yourself and the same VimTeX/TexLab
workflow documented in [the LaTeX guide](../workflows/latex.md) works
unchanged.

| Component | Owner on macOS | Provisioned by `install.sh`? |
| --- | --- | --- |
| TeX distribution, `latexmk`, `pdflatex`, `biber`, `latexindent` | You — MacTeX or BasicTeX, installed and updated outside this repository | No |
| `texlab` (LSP) | Mason, from the shared `nvim-lazyvim/.config/nvim/mason-packages.txt` inventory | Yes, as part of the base capability |
| VimTeX editor plugin | LazyVim, from the shared TeX extra | Yes, as part of the base capability |
| PDF viewer | macOS itself, through `open` | No — `platforms/macos/stow/nvim-macos` only points VimTeX at it |

Once TeX is installed, the disposable smoke test works:

```bash
./scripts/test-dev-workflows.sh --latex
```

Without a TeX installation it reports `SKIP` and names the missing tools and
who owns them. It never reports a repository defect for a prerequisite this
platform was never asked to install.

`platforms/macos/stow/nvim-macos` exists because the shared VimTeX fallback
reaches only Okular or `xdg-open`, neither of which exists on macOS. It
overrides `vimtex_view_general_viewer` to `open` before that fallback runs, the
same pattern `platforms/fedora-wsl/stow/nvim-wsl` uses for `wsl-open`. `open`
has no SyncTeX forward-search support of its own, matching the trade-off
already accepted for Fedora WSL.

### Optional OCaml

```bash
./install.sh --platform macos --ocaml
./scripts/test-dev-workflows.sh --ocaml
```

Homebrew owns only `opam` and native build prerequisites. The shared opam
installer creates the same pinned switch and editor workflow used on Fedora,
the macOS verifier runs the same shared `common/verify-ocaml.sh`, and the
workflow itself is documented in
[the development guide](../workflows/development.md). There is no second macOS
OCaml environment and no macOS-only OCaml check.

The one macOS-specific assertion the shared verifier makes is that `opam`
resolves inside the Homebrew prefix rather than merely answering on `PATH`.

### Optional containers

```bash
./install.sh --platform macos --containers
```

macOS cannot run Linux containers directly, so this profile installs Podman and
`podman-compose`, creates the normal rootless Podman machine VM, and checks an
ARM64 Alpine container. It deliberately does not run Fedora's systemd, SELinux,
or subuid scripts and does not install Docker Desktop or a `docker` alias.
Podman's upstream macOS documentation prefers its signed installer over
Homebrew for supportability; this profile deliberately accepts the Homebrew
formula to keep machine-package ownership declarative. If that trade-off causes
a real stability issue, remove the formula and use the upstream installer
rather than keeping two copies.

This profile is the one macOS capability no CI job installs, and
`config/capabilities.tsv` records that in the row's `ci_scope` column. A
hosted macOS runner is itself a virtual machine, so `vfkit` has no nested
virtualisation to build the Podman machine on: `podman machine init` writes
the VM and `podman machine start` then fails with `Error: vfkit exited
unexpectedly with exit code 1`. Nothing in this repository changes that, so
the real-install workflow does not select `--containers` on macOS.

Check it by hand on a real Mac instead, after an install that selected it:

```bash
podman machine list          # one machine, Running
podman info                  # rootless: true
podman run --rm docker.io/library/alpine:latest uname -m   # aarch64
podman-compose version
```

Note that the third command is the one thing in verification that can change
this machine, which is why `./platforms/macos/scripts/verify.sh --containers`
does not run it that way. It records the image state first: an image already in
local storage is run with `--pull=never`, so the probe reaches neither the
network nor image storage and your tag keeps naming the image it named before;
one that is absent is pulled and then removed again, on success, on failure and
on an interrupted run alike. Verification therefore leaves container storage as
it found it, and if a removal ever fails it says so and names the image. Run the
command above yourself and the image stays, as it should.

See [the containers profile guide](../profiles/containers.md) for day-to-day
use. Rollback:

```bash
podman machine stop
podman machine rm
brew uninstall podman-compose podman
rm ~/.config/dotfiles/macos-containers.conf
```

`podman machine rm` deletes that VM and its container/image/volume storage, so
export anything needed before running it.

### AI-assisted development toolchain

```bash
./install.sh --platform macos --ai
./install.sh --platform macos --ai --codex --firstmate
./install.sh --platform macos --ai --gnhf --backpass
```

macOS uses the shared `common/install-ai.sh` and `common/verify-ai.sh`. What
each component is, which flag selects it, and which ones need manual setup
afterwards are in [the AI profile guide](../profiles/ai.md); the additive
sub-flag semantics are identical here, so omitting `--codex` leaves an
already-installed Codex alone and only `--no-codex` removes it.

There is no macOS-specific AI installer, and nothing here is installed through
Homebrew or a global npm prefix: the AI step runs after the mise environment is
active, and mise owns every command. The step is planned after `mise` for
exactly that reason.

Every component is supported on Apple Silicon, meaning it was installed and
executed on a real Apple Silicon runner by the `macos` job in
`.github/workflows/real-install.yml`, not that a mocked test passed.
`config/capabilities.tsv` is the authority: if a component is demoted to
`unsupported` there, the macOS installer rejects that one sub-flag with an
actionable message and leaves the rest of the profile installable. Losing one
optional component never disables `--ai`.

macOS verification adds two checks the shared verifier cannot make: every
advertised command must be arm64-native or a script running under the arm64
Node runtime — an Intel-only binary that would need Rosetta fails — and none of
them may resolve to a Homebrew path or appear in a global npm prefix.

Where a component's binary ends up is the upstream installer's choice, and on
darwin/arm64 the two staged installers disagree: Treehouse writes its binary
to `~/.local/bin/treehouse`, while No Mistakes installs
`~/.no-mistakes/bin/no-mistakes` and leaves a launcher symlink at
`~/.local/bin/no-mistakes`. Both are accepted. What the installer requires is
that the command path resolves to a regular file you own, that executes; the
file it resolves to is what gets recorded with its digest, and what a later
`--no-firstmate` deletes, together with the launcher and the directory the
upstream created for it.

### Optional Tailscale

```bash
./install.sh --platform macos --tailscale
```

macOS installs Tailscale as the **Standalone** macOS app
(`brew install --cask tailscale-app`), the sandboxed Network-Extension-based
variant Tailscale documents for a normal Mac with a display, not the headless
`brew install tailscale` daemon formula this repo does not use. There is no
`launchd`/systemd-style service this profile manages directly: the app's own
Network Extension process is what `tailscaled` is on Fedora, and macOS's
sandboxing keeps it running once approved. This deliberately does not reuse any
Fedora `tailscaled`/systemd assumption.

The installer opens the app once (so macOS can prompt for the Network Extension
permission) and then stops: authentication is interactive by design, matching
the cross-platform profile's boundary and this repository's existing "no
automated login" stance for every other identity/authentication step (Git, SSH,
`gh auth login`).

Its closing summary reports what the machine actually looks like rather than
assuming a fresh install. It looks for the CLI both on `PATH` and inside the app
bundle, reads the connection state once with a bounded, read-only
`tailscale status --json`, and prints only the steps still outstanding: a
machine that is already connected with the CLI enabled is told nothing is left
to set up. If the state cannot be read (no CLI anywhere, no `jq`, a probe that
fails or does not answer, or an unrecognized state), the step still succeeds and
prints the full sign-in guidance. The summary never signs in, connects, or
installs the CLI for you.

The Tailscale CLI is optional on macOS and is not installed by this profile.
Enable it yourself from the app's Settings (CLI section, "Install Now"; asks for
your admin password once) to get a plain `tailscale` command at
`/usr/local/bin/tailscale`, or use the app bundle path directly:

```bash
/Applications/Tailscale.app/Contents/MacOS/Tailscale status
```

Rollback:

```bash
tailscale logout   # or use the app's menu; only if you signed in
brew uninstall --cask tailscale-app
rm ~/.config/dotfiles/macos-tailscale.conf
```

See [the Tailscale profile guide](../profiles/tailscale.md) for package
ownership, the full list of what is intentionally never automated (ACLs, exit
nodes, subnet routes, Tailscale SSH, `--accept-routes`/`--accept-dns`), and
normal day-to-day commands. None of that is Fedora-specific; it applies here
unchanged.

### Optional dictation

```bash
./install.sh --platform macos --dictation
```

Local, offline voice dictation: Ghost Pepper, a menu-bar application installed
from a pinned upstream disk image because no Homebrew cask exists for it. It is
the one macOS application this installer places in `/Applications` itself, so
the release tag and its SHA-256 are pinned in
`platforms/macos/lib/dictation.sh` and bumped by hand.

It needs Microphone and Accessibility approval, both granted by you after the
install; Accessibility is what makes the global hotkey and the paste work at
all. Nothing here scripts a privacy prompt, and nothing here touches Gatekeeper
or SIP: the application is Developer ID signed and Apple-notarized, and the
verifier asserts that Gatekeeper accepts it as shipped.

Rollback:

```bash
rm -rf /Applications/GhostPepper.app
rm ~/.config/dotfiles/macos-dictation.conf
```

See [the dictation profile guide](../profiles/dictation.md#macos) for the
decision record, the pin's maintenance cost, the shortcut constraints, where
models and history live, and what verification proves.

### Optional email clients

```bash
./install.sh --platform macos --email --aerc --thunderbird
```

aerc (Homebrew formula) and Thunderbird (Homebrew cask), either or both, in
the machine's Catppuccin flavour, following every later `theme <flavour>`.
`--email` needs at least one client flag and each client flag needs `--email`
(exit 2 otherwise); a client flag left out keeps what the last install
selected, and turning one off uninstalls nothing. The full rules are in
[the email profile](../profiles/email.md).

- **aerc** reads `~/.config/aerc` here too: the macOS shell's `aerc` function
  sets `XDG_CONFIG_HOME` for aerc alone, since aerc otherwise reads
  `~/Library/Preferences/aerc`. Its styleset is
  `~/.config/dotfiles/aerc-styleset`, which `theme` rewrites; a running aerc
  applies a switch on `:reload`.
- **Thunderbird** is themed through a per-user enterprise policy in the
  `org.mozilla.thunderbird` preferences, which `theme` rewrites to name the
  flavour's pinned Catppuccin add-on. No root, and the app bundle stays as
  signed. **Quit and reopen Thunderbird to apply a switch**: it reads policies
  only at start.

**Accounts are a manual step.** Add them in each client on first start; this
repository never stores an account, address or credential.

Rollback: `brew uninstall aerc`, `brew uninstall --cask thunderbird`, and
`defaults delete org.mozilla.thunderbird` to drop the theme policy.

## Desktop wallpaper

`theme <flavour>` sets the desktop wallpaper to the matching Catppuccin image,
through the macOS theme hook. The images are the tracked ones in the shared
`theme-assets` package, linked into `~/.local/share/wallpapers`, so switching
a theme downloads nothing.

**The interface.** `osascript` telling System Events to set the picture of
every desktop. That is the one documented automation surface Apple offers for
this. Writing `~/Library/Application Support/com.apple.wallpaper/Store/Index.plist`
or the older `desktoppicture.db` was rejected: both are undocumented system
databases a macOS release may change without notice, and both fail silently
rather than loudly.

**What it depends on**, so a future macOS breaking it is diagnosable rather
than mysterious:

- Apple Events automation permission. The program running `theme` must be
  allowed to control System Events, in System Settings > Privacy & Security >
  Automation. The first run prompts for it; a denied or unapproved caller
  gets osascript error `-1743`, which the hook reports as that permission
  rather than as a generic failure.
- System Events, and the `picture` property of its `desktop` objects. That
  property is what a macOS release would remove.
- The image being readable at `~/.local/share/wallpapers/catppuccin-<flavour>.webp`,
  which is the stowed link. A missing one is refused before osascript is
  invoked, so an unstowed machine gets an answer rather than an AppleScript
  error.

**Multi-display and Spaces.** `every desktop` is every attached display, so
all displays change together; per-display wallpapers are not offered, because
this repository applies one flavour to the whole desktop. AppleScript exposes
one desktop object per display and none per Space, so the change lands on
each display's current Space. A Space that carries its own wallpaper keeps
it, and a Space created afterwards takes whatever macOS gives a new Space.

**Failure is isolated.** The wallpaper is a named action inside the hook's
error boundary, so a Mac that refuses the permission still gets its terminal,
editor and CLI theming, and `theme` reports a partial application with
`macos:wallpaper` named rather than claiming success.

**Manual acceptance check**, which no CI runner can perform, because none has
a desktop session:

1. Set a wallpaper of your own in System Settings.
2. Run `theme latte`, and confirm the desktop shows the Latte image on every
   display.
3. Run `theme mocha`, and confirm it changes again.
4. Set a wallpaper of your own again.
5. Run `theme frappe --preserve-wallpaper`, and confirm the desktop is
   untouched while the terminal and editor follow Frappé.

`tests/test-theme-hooks.sh` covers the rest with a stubbed `osascript`: that
each flavour selects its own asset and invokes the interface once with that
path, that `--preserve-wallpaper` invokes it not at all, and that a refused
call is reported. The stub proves the hook's selection and invocation, not
that macOS accepted the change.

## Lock screen

**macOS does not get a flavour-matched lock screen, and that is a decision
rather than an omission.** What it gets instead is the desktop wallpaper,
because that is what the lock screen shows.

**What macOS actually does.** Locking a logged-in session, with Control +
Command + Q or the Apple menu's Lock Screen, displays the current desktop
wallpaper. There is no System Settings control that separates the two, and no
documented user-level interface that sets one without the other. So `theme
<flavour>` already changes the lock screen: it is the same image, applied by
the same call described under "Desktop wallpaper" above. Nothing further is
implemented, because there is nothing further to call.

**What was rejected.** A login window background distinct from the desktop is
reachable only by writing `lockscreen.png` into
`/Library/Caches/Desktop Pictures/<user UUID>/`. That is a root-owned system
cache, its layout is a private implementation detail rather than a documented
interface, and making it writable means loosening permissions on a directory
macOS maintains. It is also fragile in ways that matter on a real machine:
reports have it failing outright with FileVault enabled and with more than one
account on the Mac. This repository keeps SIP and Gatekeeper on as a stated
position, and the AeroSpace decision below was taken on the same grounds, so
buying visual parity with Fedora by editing a system cache would contradict a
choice already made deliberately. The FileVault pre-boot screen and the
firmware startup screen are not user-configurable at all.

**Why the `-lock.webp` assets exist anyway.** The shared `theme-assets`
package tracks a blurred, darkened `-lock` derivative of each flavour. Those
are Swaylock's, on Fedora, where the lock screen is a separate program with
its own configuration. macOS has no consumer for them and will not grow one
while the above holds. `tests/test-macos.sh` fails if the macOS tree starts
referring to them or to the login-window caches, so the decision is enforced
rather than merely recorded.

**Manual acceptance check**, which no CI runner can perform:

1. Run `theme mocha`, and confirm the desktop changes.
2. Press Control + Command + Q.
3. Confirm the lock screen shows the Mocha wallpaper, not the previous one.
4. Log back in, run `theme latte`, and lock again to confirm it follows.

If a future macOS separates the two, this section is the place to revisit:
the test named above will still pass, because it forbids the unsupported
route rather than requiring the absence of a supported one.

## 5. AeroSpace decision record

The mandatory comparison was completed before implementation, and AeroSpace
was explicitly selected to minimize relearning between Sway and macOS.

| Concern | AeroSpace (selected) | yabai |
|---|---|---|
| Model | i3-like normalized tree; tiles and accordion | BSP tree around native windows |
| Workspaces | Fast emulated workspaces, independent of native Spaces | Normally drives native Spaces |
| Sway similarity | High: modes, directional tree navigation, named workspaces | Moderate: directional commands, but Space/BSP behavior differs |
| SIP | No SIP change | Basic features work with SIP; several advanced Space/window operations require a scripting addition and partially disabled SIP |
| Permissions | Accessibility | Accessibility; Screen Recording may be relevant for some integrations |
| Updates/maintenance | Public beta; simple TOML v2, active project | Mature and powerful, but private macOS APIs and scripting addition increase OS-update sensitivity |
| Rollback | Quit/uninstall; AeroSpace returns hidden windows on normal exit | Stop services, remove yabai/skhd and any scripting-addition/security changes |

AeroSpace gains deterministic i3-style workspaces, binding modes, and a close
match to Sway without weakening SIP. It gives up true native Spaces: Mission
Control represents hidden windows imperfectly, native full-screen creates a
separate Space, and a badly terminated process can leave a one-pixel edge of a
hidden window until it is recovered. It is also still explicitly a public
beta. yabai would gain deeper native Space control and mature BSP automation,
but the most capable configuration carries more security and macOS-update
coupling than this workstation accepts.

`platforms/macos/scripts/install-aerospace.sh` installs it from upstream's
tap when the `aerospace` capability is selected, through its own
`platforms/macos/aerospace/Brewfile` rather than the baseline one.
The Homebrew AeroSpace cask is the upstream-preferred install path, but the app
is not notarized; the cask removes its quarantine attribute. Review the
[AeroSpace repository](https://github.com/nikitabobko/AeroSpace) and release
before upgrades. SIP and Gatekeeper remain enabled system-wide.

## 6. AeroSpace permissions and keyboard model

**Manual required:** On first launch, open **System Settings → Privacy &
Security → Accessibility** and enable AeroSpace. Do not grant Full Disk Access
or Screen Recording; this profile does not need them. AeroSpace starts at login
from its own tracked setting.

The Mac modifier is `Control+Option`. This preserves normal Command shortcuts
and plain Option symbol/Danish character entry while still feeling like one
dedicated Sway modifier, so every AeroSpace binding is `Control+Option` plus
the key the equivalent Sway binding uses. The bindings themselves are
registered in `config/actions.tsv` and listed, with their Sway equivalents, in
[the keyboard reference](../reference/keybindings.md) under Apple Silicon
macOS; the printable [macOS cheat sheet](../cheatsheets/README.md) is the
curated subset.

The configuration intentionally has no hardcoded monitor serial, name, or
workspace assignment. Workspaces form one pool; each has an assigned display,
and different displays show different workspaces. Moving an empty workspace to
a display once establishes its normal ownership until topology changes.

### Multi-monitor and Mission Control

**Manual required:** In **System Settings → Displays → Arrange**, arrange
displays so each one has a free lower-left or lower-right corner. AeroSpace
hides inactive workspace windows just beyond those corners; an overlapping
arrangement can expose slivers on another display.

**Recommended manual choice:** In **System Settings → Desktop & Dock → Mission
Control**, disable **Displays have separate Spaces**, then log out and back in.
This is AeroSpace upstream's more stable focus/performance path. The trade-off
is that macOS native full-screen on one display blacks out the other display;
use AeroSpace `Control+Option+f` instead. If independent native full-screen is
more important, leave the setting enabled and accept possible cross-display
focus issues.

Keep one native macOS Space per display and use AeroSpace workspaces 1–9.
Attach/detach monitors, then use the three display bindings above to place
windows/workspaces; the config does not assume a desk topology. Mission Control
can render hidden AeroSpace windows too small. Optionally enable **Group windows
by application** in Desktop & Dock if that is useful; it is deliberately not
scripted.

## 7. Deliberate macOS defaults

**Automated:** The default install applies only these stable settings:

| Setting | Managed value and purpose | Rollback |
|---|---|---|
| Dock | bottom, 40 px, auto-hide, no recent-app section | Delete managed Dock keys |
| Workspace ordering | disable automatic recent-use reordering | Delete `mru-spaces` |
| Finder | extensions and hidden files visible; path/status bars shown | Delete managed Finder/global keys |
| Screenshots | PNG in `~/Pictures/Screenshots` | Delete screenshot keys |
| Keyboard | repeat `2`, initial delay `15` | Delete repeat keys |

Run the complete rollback, which deletes only keys owned by the script and
allows macOS defaults to take over again:

```bash
platforms/macos/scripts/apply-defaults.sh --restore
```

Preview either operation with `--dry-run`. The rollback does not reconstruct a
custom value that predated this repository; it returns the key to system
default ownership.

**Manual required:** Review these subjective or GUI-sensitive settings without
automation:

- Desktop & Dock: menu-bar contents, desktop icons, hot corners, Dock animation,
  Stage Manager, and **Group windows by application**.
- Keyboard: function keys versus media keys and keyboard navigation/focus.
- Trackpad: natural scrolling, gestures, tracking speed, tap-to-click.
- Displays: scaling, refresh rate, HDR, main display, and physical arrangement.
- Privacy & Security: FileVault, Touch ID for password/sudo approval as desired,
  application permissions, and software-update policy.

No undocumented preference key is used for these choices.

## 8. Identity, authentication, and native integration

**Manual required:** Keep values and credentials outside Git:

```bash
$EDITOR ~/.config/git/local
$EDITOR ~/.config/git/drdk  # only for a separate work identity
gh auth login
```

Configure an OpenSSH or 1Password SSH agent and Git signing only on the machine.
Do not commit keys, agent sockets, tokens, cookies, or AI sessions.

Validate native integration interactively:

```bash
printf 'clipboard-check' | pbcopy
pbpaste
open https://github.com
open README.md
gh auth status
gh repo view --web
```

The first two should round-trip text, the two `open` commands should use the
default browser/application, and `gh repo view --web` should use the browser
after authentication. These actions are manual because an installer should not
overwrite the clipboard or launch arbitrary UI during verification.

### SFTP client

Command-line SFTP needs no Homebrew package: `ssh`, `scp`, and `sftp` are part
of Apple's own OpenSSH build under `/usr/bin`, present on every clean macOS
install, and they behave exactly as documented in
[the first-run SFTP section](../workflows/first-run.md#6-sftp-client).

The macOS-specific part is what is *not* here. Finder has no built-in `sftp://`
location support, unlike Dolphin/KIO on the Fedora KDE profile, and no
dedicated GUI SFTP client is installed either: the CLI `sftp`/`scp` workflow is
the supported path, and adding a client such as FileZilla for this alone was
not judged a large enough gap to justify a second application.

### Reapplying this machine's configuration

```bash
./install.sh --rerun --dry-run
./install.sh --rerun
```

`--rerun` reapplies the configuration of this machine's last *successful*
install, `--defaults` and the AI subcomponents included. The contract is shared
across platforms and documented in [the rerun guide](../workflows/rerun.md).

## 9. Verification and rollback

```bash
platforms/macos/scripts/verify.sh --defaults
./scripts/lint.sh
./scripts/test.sh
git diff --check
```

Add `--containers`, `--tailscale`, `--dictation` and/or `--aerospace` to
verification when those optional profiles are installed. AeroSpace is also
verified whenever the installation record selects it or its configuration is
stowed. The verifier checks arm64, `/opt/homebrew`, the
absence of Intel Homebrew, SIP, Gatekeeper, shared/macOS Stow links,
tools (each run as well as found), mise ownership of the managed runtimes,
the applied theme, the Mason inventory, the Catppuccin tmux plugin, apps,
defaults, the Podman machine, and Tailscale (app presence, CLI version, and
connection state via `tailscale status --json`) when selected. An ungranted AeroSpace Accessibility permission and a
not-yet-installed Tailscale CLI are both reported as warnings with their
manual remedy, not hard failures, since both are optional interactive steps.

To remove only AeroSpace from a Mac that now installs with `--no-aerospace`:

```bash
pkill AeroSpace || true
brew uninstall --cask nikitabobko/tap/aerospace
stow --dir=platforms/macos/stow --target="$HOME" --delete aerospace
```

To remove only the Mac desktop layer while leaving common dotfiles intact:

```bash
pkill AeroSpace || true
brew uninstall --cask nikitabobko/tap/aerospace ghostty
stow --dir=platforms/macos/stow --target="$HOME" --delete aerospace zsh-platform nvim-macos ghostty-macos theme-hooks
platforms/macos/scripts/apply-defaults.sh --restore
```

To remove all Homebrew packages declared here, inspect before executing:

```bash
brew bundle cleanup --file=platforms/macos/Brewfile
```

That cleanup can remove packages used outside this repository; do not run it
without reviewing Homebrew's proposed changes. Removing Stow links never
removes local Git identity/authentication files.

## Upstream references

- [Homebrew installation](https://docs.brew.sh/Installation)
- [Ghostty macOS installation](https://ghostty.org/docs/install/binary)
- [AeroSpace guide](https://nikitabobko.github.io/AeroSpace/guide)
- [AeroSpace commands](https://nikitabobko.github.io/AeroSpace/commands)
- [Podman macOS installation](https://podman.io/docs/installation)
- [Podman machine](https://docs.podman.io/en/latest/markdown/podman-machine-init.1.html)
- [Tailscale on macOS: the three variants](https://tailscale.com/docs/concepts/macos-variants)
- [Tailscale CLI reference](https://tailscale.com/docs/reference/tailscale-cli)
