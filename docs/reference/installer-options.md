# Installer options

Generated from `config/install-options.tsv`; do not edit these tables by
hand. Run `./scripts/render-installer-options.py` after changing the manifest.

That manifest is the single source for every option this machine can
*remember*: the installer's parser, the `--rerun` selection record and these
tables all read it. An option missing from a platform's table below is one
that platform's installer rejects rather than silently ignores.

`Default` is what the option resolves to when it is not given. `auto` means
the installer detects or asks; see the platform guide for which.

## Fedora workstation (`--platform fedora`, the default)

Platform guide: [../platforms/fedora.md](../platforms/fedora.md)

| Option | Enable | Disable | Default | Values | Summary | Capability | Documented in |
|---|---|---|---|---|---|---|---|
| `theme` | `--theme` | — | `macchiato` | `latte\|frappe\|macchiato\|mocha` | Catppuccin flavour | — | — |
| `kde` | `--kde` | `--no-kde` | `auto` | — | KDE integration | `kde` | [docs/platforms/fedora.md](../platforms/fedora.md#defaults-that-resolve-themselves) |
| `latex` | `--latex` | `--no-latex` | `auto` | — | LaTeX toolchain | `latex` | [docs/platforms/fedora.md](../platforms/fedora.md#defaults-that-resolve-themselves) |
| `ocaml` | `--ocaml` | `--no-ocaml` | `false` | — | OCaml profile | `ocaml` | [docs/workflows/development.md](../workflows/development.md#ocaml-development) |
| `sway` | `--sway` | `--no-sway` | `false` | — | Sway session | `sway` | [docs/platforms/fedora.md](../platforms/fedora.md#optional-sway-session) |
| `vm-host` | `--vm-host` | — | `false` | — | KVM/QEMU + libvirt host profile | `vm-host` | [docs/profiles/vm-host.md](../profiles/vm-host.md) |
| `vm-guest` | `--vm-guest` | — | `false` | — | Explicit KVM/QEMU guest profile | `vm-guest` | [docs/profiles/vm-guest.md](../profiles/vm-guest.md) |
| `hardening` | `--hardening` | `--no-hardening` | `false` | — | Security-hardening profile | `hardening` | [docs/profiles/hardening.md](../profiles/hardening.md) |
| `desktop-tools` | `--desktop-tools` | `--no-desktop-tools` | `false` | — | Desktop application profile | `desktop-tools` | [docs/profiles/desktop-tools.md](../profiles/desktop-tools.md) |
| `desktop-tools-force-defaults` | `--desktop-tools-force-defaults` | — | `false` | — | Override existing application defaults | — | — |
| `dictation` | `--dictation` | `--no-dictation` | `false` | — | Voice dictation profile (Handy), bound to Super+O by Sway | `dictation` | [docs/profiles/dictation.md](../profiles/dictation.md) |
| `containers` | `--containers` | `--no-containers` | `false` | — | Rootless Podman profile | `containers` | [docs/profiles/containers.md](../profiles/containers.md) |
| `containers-api-socket` | `--containers-api-socket` | — | `false` | — | Rootless Podman API socket | — | — |
| `tailscale` | `--tailscale` | `--no-tailscale` | `false` | — | Tailscale networking profile | `tailscale` | [docs/profiles/tailscale.md](../profiles/tailscale.md) |
| `ai` | `--ai` | `--no-ai` | `false` | — | AI-assisted development profile (Claude Code and Herdr) | `ai` | [docs/profiles/ai.md](../profiles/ai.md) |
| `codex` | `--codex` | `--no-codex` | `inherit` | — | AI subcomponent: Codex CLI | `codex` | [docs/profiles/ai.md](../profiles/ai.md) |
| `firstmate` | `--firstmate` | `--no-firstmate` | `inherit` | — | AI subcomponent: FirstMate toolchain | `firstmate` | [docs/profiles/ai.md](../profiles/ai.md) |
| `gnhf` | `--gnhf` | `--no-gnhf` | `inherit` | — | AI subcomponent: GNHF | `gnhf` | [docs/profiles/ai.md](../profiles/ai.md) |
| `backpass` | `--backpass` | `--no-backpass` | `inherit` | — | AI subcomponent: backpass | `backpass` | [docs/profiles/ai.md](../profiles/ai.md) |
| `hardware` | `--hardware` | — | — | `ga402xz\|ga402rk` | ASUS hardware model | `hardware` | [docs/platforms/fedora.md](../platforms/fedora.md#asus-laptop-hardware) |
| `secure-boot` | `--secure-boot` | — | `false` | — | Require Secure Boot for the selected hardware | — | — |
| `charge-limit` | `--charge-limit` | — | — | `40..100` | ASUS battery charge limit | — | — |
| `email` | `--email` | `--no-email` | `false` | — | Email profile: a mail client themed with the current flavour | `email` | [docs/platforms/fedora.md](../platforms/fedora.md#optional-email-clients) |
| `aerc` | `--aerc` | `--no-aerc` | `inherit` | — | Email client: aerc (terminal) | `aerc` | [docs/platforms/fedora.md](../platforms/fedora.md#optional-email-clients) |
| `thunderbird` | `--thunderbird` | `--no-thunderbird` | `inherit` | — | Email client: Thunderbird | `thunderbird` | [docs/platforms/fedora.md](../platforms/fedora.md#optional-email-clients) |

## Fedora on WSL (`--platform fedora-wsl`)

Platform guide: [../platforms/fedora-wsl.md](../platforms/fedora-wsl.md)

| Option | Enable | Disable | Default | Values | Summary | Capability | Documented in |
|---|---|---|---|---|---|---|---|
| `theme` | `--theme` | — | `macchiato` | `latte\|frappe\|macchiato\|mocha` | Catppuccin flavour | — | — |
| `ocaml` | `--ocaml` | `--no-ocaml` | `false` | — | OCaml profile | `ocaml` | [docs/workflows/development.md](../workflows/development.md#ocaml-development) |
| `latex` | `--latex` | `--no-latex` | `false` | — | LaTeX toolchain | `latex` | [docs/workflows/latex.md](../workflows/latex.md#latex-editing-workflow) |
| `containers` | `--containers` | `--no-containers` | `false` | — | Rootless Podman profile | `containers` | [docs/profiles/containers.md](../profiles/containers.md) |
| `containers-api-socket` | `--containers-api-socket` | — | `false` | — | Rootless Podman API socket | — | — |
| `ai` | `--ai` | `--no-ai` | `false` | — | AI-assisted development profile (Claude Code and Herdr) | `ai` | [docs/profiles/ai.md](../profiles/ai.md) |
| `codex` | `--codex` | `--no-codex` | `inherit` | — | AI subcomponent: Codex CLI | `codex` | [docs/profiles/ai.md](../profiles/ai.md) |
| `firstmate` | `--firstmate` | `--no-firstmate` | `inherit` | — | AI subcomponent: FirstMate toolchain | `firstmate` | [docs/profiles/ai.md](../profiles/ai.md) |
| `gnhf` | `--gnhf` | `--no-gnhf` | `inherit` | — | AI subcomponent: GNHF | `gnhf` | [docs/profiles/ai.md](../profiles/ai.md) |
| `backpass` | `--backpass` | `--no-backpass` | `inherit` | — | AI subcomponent: backpass | `backpass` | [docs/profiles/ai.md](../profiles/ai.md) |
| `email` | `--email` | `--no-email` | `false` | — | Email profile: a mail client themed with the current flavour | `email` | [docs/platforms/fedora-wsl.md](../platforms/fedora-wsl.md#optional-email-client) |
| `aerc` | `--aerc` | `--no-aerc` | `inherit` | — | Email client: aerc (terminal) | `aerc` | [docs/platforms/fedora-wsl.md](../platforms/fedora-wsl.md#optional-email-client) |

## Apple Silicon macOS (`--platform macos`)

Platform guide: [../platforms/macos.md](../platforms/macos.md)

| Option | Enable | Disable | Default | Values | Summary | Capability | Documented in |
|---|---|---|---|---|---|---|---|
| `theme` | `--theme` | — | `macchiato` | `latte\|frappe\|macchiato\|mocha` | Catppuccin flavour | — | — |
| `ocaml` | `--ocaml` | `--no-ocaml` | `false` | — | OCaml profile | `ocaml` | [docs/workflows/development.md](../workflows/development.md#ocaml-development) |
| `containers` | `--containers` | `--no-containers` | `false` | — | Podman machine profile | `containers` | [docs/profiles/containers.md](../profiles/containers.md) |
| `tailscale` | `--tailscale` | `--no-tailscale` | `false` | — | Tailscale networking profile | `tailscale` | [docs/profiles/tailscale.md](../profiles/tailscale.md) |
| `dictation` | `--dictation` | `--no-dictation` | `false` | — | Local voice dictation profile | `dictation` | [docs/profiles/dictation.md](../profiles/dictation.md#macos) |
| `defaults` | `--defaults` | `--no-defaults` | `true` | — | Reversible macOS defaults | — | — |
| `ai` | `--ai` | `--no-ai` | `false` | — | AI-assisted development profile (Claude Code and Herdr) | `ai` | [docs/profiles/ai.md](../profiles/ai.md) |
| `codex` | `--codex` | `--no-codex` | `inherit` | — | AI subcomponent: Codex CLI | `codex` | [docs/profiles/ai.md](../profiles/ai.md) |
| `firstmate` | `--firstmate` | `--no-firstmate` | `inherit` | — | AI subcomponent: FirstMate toolchain | `firstmate` | [docs/profiles/ai.md](../profiles/ai.md) |
| `gnhf` | `--gnhf` | `--no-gnhf` | `inherit` | — | AI subcomponent: GNHF | `gnhf` | [docs/profiles/ai.md](../profiles/ai.md) |
| `backpass` | `--backpass` | `--no-backpass` | `inherit` | — | AI subcomponent: backpass | `backpass` | [docs/profiles/ai.md](../profiles/ai.md) |
| `aerospace` | `--aerospace` | `--no-aerospace` | `true` | — | AeroSpace tiling window manager | `aerospace` | [docs/platforms/macos.md](../platforms/macos.md#5-aerospace-decision-record) |
| `email` | `--email` | `--no-email` | `false` | — | Email profile: a mail client themed with the current flavour | `email` | [docs/platforms/macos.md](../platforms/macos.md#optional-email-clients) |
| `aerc` | `--aerc` | `--no-aerc` | `inherit` | — | Email client: aerc (terminal) | `aerc` | [docs/platforms/macos.md](../platforms/macos.md#optional-email-clients) |
| `thunderbird` | `--thunderbird` | `--no-thunderbird` | `inherit` | — | Email client: Thunderbird | `thunderbird` | [docs/platforms/macos.md](../platforms/macos.md#optional-email-clients) |

## Parrot Security Edition CTF guest (`--platform parrot-ctf`)

Platform guide: [../platforms/parrot-ctf.md](../platforms/parrot-ctf.md)

| Option | Enable | Disable | Default | Values | Summary | Capability | Documented in |
|---|---|---|---|---|---|---|---|
| `theme` | `--theme` | — | `macchiato` | `latte\|frappe\|macchiato\|mocha` | Catppuccin flavour | — | — |

## Execution controls

These control one invocation and are never part of the remembered
configuration, so they have no manifest row. `./install.sh --help` prints the
authoritative list for this checkout.

| Control | Platforms | Meaning |
|---|---|---|
| `--platform PLATFORM` | all | Select the platform installer: `fedora` (default), `fedora-wsl`, `macos`, `parrot-ctf`. Selects which `platforms/NAME/install.sh` runs. |
| `--rerun` | all | Reapply this machine's last successful configuration. See [rerun.md](../workflows/rerun.md). |
| `--dry-run` | all | Resolve and print the plan; change nothing. |
| `--non-interactive` | all | Never prompt; resolve every choice from the given options and their defaults. Requires cached sudo (run `sudo -v` first) where the run needs it. |
| `--dev-workflows` | `fedora`, `fedora-wsl`, `macos` | Run the disposable development-workflow smoke tests after installing. |
| `-h`, `--help` | all | Print the platform installer's own help, which is authoritative for this checkout. |
