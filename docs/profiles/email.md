# Email profile

`--email` installs a mail client and keeps it in the Catppuccin flavour the
rest of the machine wears. You choose the client:

| Client | Fedora | macOS | Fedora WSL | Parrot CTF, Windows |
|---|---|---|---|---|
| [aerc](https://aerc-mail.org/), terminal (`--aerc`) | DNF | Homebrew formula | DNF | not offered |
| Thunderbird (`--thunderbird`) | DNF | Homebrew cask | refused: a graphical client belongs on the Windows host | not offered |

```bash
./install.sh --email --aerc                  # aerc alone
./install.sh --email --thunderbird           # Thunderbird alone
./install.sh --email --aerc --thunderbird    # both
```

The repository ships client configuration and theming only. **Mail accounts
are configured by hand on each machine**, and no account, address, password
or OAuth token is ever stored here: see [Adding your accounts](#adding-your-accounts).

## Flag rules

The client flags belong to `--email` the way `--codex` belongs to `--ai`:

- `--email` needs at least one client. `--email` alone is a usage error
  (exit 2) that names the client flags to add.
- `--aerc`, `--thunderbird` and their `--no-` forms need `--email`; without it
  each is a usage error, for example `--aerc requires --email`.
- `--no-email` turns the profile off on a rerun. `--no-aerc` and
  `--no-thunderbird` drop one client and keep the other: a client flag you
  leave out keeps what the last successful install selected, so
  `./install.sh --email --no-thunderbird` after `--email --aerc --thunderbird`
  keeps aerc. If that leaves no client at all, it is a usage error too.
- Turning a client or the profile off **uninstalls nothing**, like
  `--no-aerospace`; remove a client with your package manager if you want it
  gone.
- `./install.sh --rerun` replays the recorded selection, clients included.
- Fedora WSL refuses `--thunderbird` and `--no-thunderbird` as unsupported
  rather than ignoring them.

## How the flavour follows `theme`

Both clients are themed from pinned upstream Catppuccin files, fetched at one
reviewed commit and checked against recorded SHA-256 digests before use
(`catppuccin-aerc` and `catppuccin-thunderbird` in
[`config/network-sources.tsv`](../../config/network-sources.tsv); the pins are
in [`common/lib/email.sh`](../../common/lib/email.sh)). They land in
`~/.local/share/dotfiles/email/`. The installer applies the current flavour
(`~/.config/dotfiles/theme`) in its theme step, and every later
`theme <flavour>` restyles each installed client, like Ghostty, tmux and
delta.

### aerc

aerc has no include directive, so its derived state file is the styleset
itself. The tracked `aerc/.config/aerc/aerc.conf` names
`~/.config/dotfiles/aerc-styleset` as its styleset, and `theme` copies the
flavour's pinned [catppuccin/aerc](https://github.com/catppuccin/aerc)
styleset there, next to the other derived state files
(`common/lib/theme-shared-state.sh`). **A running aerc applies a switch on
`:reload`**; a new one starts in the new flavour.

On macOS aerc reads `~/Library/Preferences/aerc` unless `XDG_CONFIG_HOME` is
set, so the macOS shell defines `aerc` as a function that points it at
`~/.config/aerc` for its own process, rather than exporting `XDG_CONFIG_HOME`
to every program on the Mac.

### Thunderbird

The [catppuccin/thunderbird](https://github.com/catppuccin/thunderbird) themes
are add-ons (mauve accent), and Thunderbird gives a script no setting that
selects one: a theme add-on dropped into a profile is installed disabled, and
`extensions.activeThemeID` is overwritten rather than honoured. Both were
confirmed against Thunderbird 162 and its source.

What does select one without a click is an **enterprise policy**.
`Extensions.Install` installs the listed add-on at Thunderbird's next start and
enables it when it is a theme, and it runs again whenever the list changes, so
naming the current flavour's add-on is a flavour switch. It also themes a
profile that does not exist yet, so Thunderbird's first launch is already
themed. On a real Thunderbird 162 on macOS, a fresh profile came up in mocha
and then switched to latte, mocha and frappe in turn, one restart each.

**A running Thunderbird keeps its theme until you restart it**: policies are
read only at start. `theme` says so when Thunderbird is installed.

Where the policy lives depends on the platform:

- **macOS:** the per-user `org.mozilla.thunderbird` preferences, which
  Thunderbird reads as user policies:
  `EnterprisePoliciesEnabled = 1` and `Extensions = { Install = (<xpi>); }`.
  Nothing outside your account changes, the app bundle stays as signed, and no
  root is needed, ever.
- **Fedora:** Thunderbird reads policies only from a system path,
  `/etc/thunderbird/policies/policies.json`. The email installer creates it
  once, with sudo, as a root-owned symlink to
  `~/.config/dotfiles/thunderbird-policies.json`, a file in your account that
  `theme` rewrites, so a flavour switch needs no root.

#### The Fedora trade-off

That symlink is a **system-wide Thunderbird policy you can edit without
root**, and that has consequences you should accept knowingly:

- The path is shared by every account's Thunderbird on the machine. The file
  it points to is private to your account (mode 600 in a 700 directory), so
  another account's Thunderbird cannot read it; how Thunderbird reports an
  unreadable policy file there has not been tested. The profile is meant for a
  single-user workstation.
- `/etc/thunderbird/policies/policies.json` replaces, rather than merges with,
  any `policies.json` the distribution ships in Thunderbird's own
  `distribution/` directory.
- Anything that runs as you can change Thunderbird's enterprise policy, not
  just its theme. It could already change your Thunderbird profile, so this
  widens nothing for your own Thunderbird.

If `/etc/thunderbird/policies/policies.json` already exists and is not that
link, the installer stops rather than replace another policy; merge or remove
it, then rerun. To undo the link:

```bash
sudo rm /etc/thunderbird/policies/policies.json
```

## Adding your accounts

- **aerc:** start `aerc`; with no account configured it opens its new-account
  wizard, which writes `~/.config/aerc/accounts.conf` (mode 600) on this
  machine. Stow links `aerc.conf` file by file, so that file is never inside
  the checkout, and `.gitignore` keeps it out of Git should the directory ever
  be a link.
- **Thunderbird:** start Thunderbird and use its account setup. Accounts live
  in your Thunderbird profile, outside this repository.

## Verification

Each platform verifier runs [`common/verify-email.sh`](../../common/verify-email.sh)
through the optional-capability dispatch whenever the profile is selected or
its state (`~/.config/dotfiles/email.conf`) remains. For every client
`email.conf` names, it checks:

- the client is installed, and its stowed configuration or theme hook is the
  tracked one;
- the four pinned theme files match their digests;
- the client is themed with the flavour in `~/.config/dotfiles/theme`: aerc's
  derived styleset is that flavour's pinned styleset, and Thunderbird's policy
  selects that flavour's pinned add-on. Either check fails on any other
  flavour.

A Thunderbird profile that last ran with another theme is reported as a
warning, because the policy applies at its next start; a profile that has not
run since, or no profile yet, passes. Accounts are never checked.

`tests/test-email-profile.sh` covers the flag rules on every installer, each
client alone and both together, a rerun keeping the recorded selection, a
`theme` switch changing both clients' configuration, a client that fails to
restyle appearing in `theme`'s exit-3 summary, and the verifier failing on a
wrong flavour.
