#!/usr/bin/env python3
"""Validate the authoritative capability/provider contract.

`config/capabilities.tsv` and `config/install-options.tsv` describe the same
CLI contract from two directions: the first says what a capability is and how
it defaults, the second says what the parser accepts and what a machine may
remember. They are checked against each other here, so a default can never be
changed in one manifest alone.

The manifest is also checked against the shell code that implements it: the
packages a row declares against the installers it names, and the Stow packages
it declares against the Stow scripts that deploy them. The installer argv
parsers are compared with `config/install-options.tsv` by
`scripts/validate-install-options.py`.
"""

from __future__ import annotations

import os
import pathlib
import re
import subprocess
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent / "lib"))
from shell import strip_noise  # noqa: E402
from manifests import (  # noqa: E402
    ManifestSchemaError,
    mise_tool_package,
    mise_tools,
    read_tsv,
    stow_packages,
)

ROOT = pathlib.Path(__file__).resolve().parents[1]
MANIFEST = pathlib.Path(os.environ.get("CAPABILITY_MANIFEST", ROOT / "config" / "capabilities.tsv"))
FIELDS = [
    "capability", "platform", "profile", "cli_flag", "default",
    "dependencies", "conflicts", "provider", "packages", "stow",
    "verifier", "state", "state_profile", "docs", "provenance", "status",
    "installers", "ci_scope",
]
# Every platform this repository installs, which is not the same list as the
# platforms `./install.sh --platform` accepts: the Windows host is installed by
# platforms/windows/install.ps1 and verified by platforms/windows/verify.ps1,
# so it answers to this registry like the four Bash platforms.
# tests/test-capabilities.sh derives the same list from the directories under
# platforms/ and fails if this one drifts from it.
PLATFORMS = {"fedora", "fedora-wsl", "macos", "parrot-ctf", "windows"}
# A platform verifier is the baseline capability from its first line, so
# requiring it to name "base" would only add noise. Every other capability a
# verifier is declared for must be findable in the file -- including the
# dedicated ones (verify-containers.sh, common/verify-ai.sh and the rest),
# which the rule used to skip entirely because it only applied to
# platforms/*/scripts/verify.sh. They all name their capability already, so
# holding them to it costs nothing and stops the next one from claiming a row
# it never checks.
VERIFIER_MENTION_EXEMPT = {"base"}

OPTION_MANIFEST = pathlib.Path(
    os.environ.get("INSTALL_OPTION_MANIFEST", ROOT / "config" / "install-options.tsv")
)
OPTION_FIELDS = [
    "platform", "option", "kind", "on_flag", "off_flag", "default",
    "values", "capability", "summary",
]

# Capabilities that own a CLI flag but deliberately have no persistent option
# row. `--dev-workflows` runs disposable smoke tests for one invocation; it is
# a transient execution control, so it belongs to no machine's remembered
# configuration and must not gain an install-options.tsv row.
TRANSIENT_CAPABILITIES = {"dev-workflows"}

# Platforms whose installer is not the portable Bash one.
# `config/install-options.tsv` is the contract of the
# `platforms/<platform>/install.sh` argv parsers and of the selection a machine
# remembers for `--rerun`. The Windows host is installed by PowerShell, which
# parses its own switches and records what was selected in
# `%LOCALAPPDATA%\dotfiles\windows-selection.json` -- the file its verifier
# reads. Its rows may therefore name the switch that selects them without an
# option row to agree with, and scripts/validate-install-options.py rejects an
# option row for a platform that has no install.sh at all.
SELF_RECORDING_PLATFORMS = {"windows"}

# How a capability default maps onto the persistent option's default, per
# option kind. A `value` option is "off" by declaring no default at all.
OPTION_DEFAULTS = {
    ("enabled", "boolean"): {"true"},
    ("enabled", "tristate"): {"true"},
    ("disabled", "boolean"): {"false"},
    ("disabled", "tristate"): {"inherit"},
    ("disabled", "value"): {"-"},
    ("auto", "boolean"): {"auto"},
    ("auto", "tristate"): {"auto"},
}

# One package normally has one owner per platform. The exception is a package
# that two independently selectable capabilities each install on their own:
# common/install-ai.sh installs lavish-axi for --firstmate *and* for
# --backpass, so backpass selected alone still brings it. Declaring a single
# owner would leave that install unowned; declaring it twice without this list
# would read as the ownership mistake the check exists to catch.
CO_OWNED_PACKAGES = {"lavish-axi": {"firstmate", "backpass"}}

# A row that declares packages names the files that request them in its
# `installers` column, and check_installer_packages() compares the two. A row
# whose packages are requested somewhere that column cannot point at -- a
# provider with no file in this repository -- has to be listed here with the
# place its packages are checked instead. An implemented row with packages, no
# installers and no entry here fails, so a missing mapping can never read as
# "nothing to check". Empty today: every package-declaring row names its
# installers.
PACKAGES_CHECKED_ELSEWHERE: dict[tuple[str, str], str] = {}

# Which capability each shell package array belongs to. `None` marks an array
# of packages this repository requests but does not own -- the platform image
# is expected to carry them, and the installer only fills a genuine gap.
# Every `*packages=(` array under platforms/ has to appear here, so a new one
# cannot quietly escape the comparison above.
ARRAY_OWNERS = {
    ("platforms/fedora/scripts/install-system.sh", "packages"): "base",
    ("platforms/fedora/scripts/install-terra.sh", "packages"): "base",
    ("platforms/fedora-wsl/scripts/install-system.sh", "packages"): "base",
    ("platforms/parrot-ctf/scripts/install-system.sh", "packages"): "base",
    ("platforms/fedora/scripts/install-latex.sh", "packages"): "latex",
    ("platforms/fedora/scripts/install-ocaml.sh", "workstation_packages"): "ocaml",
    ("platforms/fedora/scripts/install-ocaml.sh", "wsl_packages"): "ocaml",
    ("platforms/fedora/scripts/install-ocaml.sh", "packages"): None,
    ("platforms/fedora/scripts/install-sway.sh", "packages"): "sway",
    ("platforms/fedora/scripts/install-kde-theme.sh", "packages"): "kde",
    ("platforms/fedora/scripts/install-vm-host.sh", "vm_host_packages"): "vm-host",
    ("platforms/fedora/scripts/install-vm-guest.sh", "vm_guest_packages"): "vm-guest",
    ("platforms/fedora/scripts/install-asus-hardware.sh", "common_packages"): "hardware",
    ("platforms/fedora/scripts/install-asus-hardware.sh", "amd_packages"): "hardware",
    ("platforms/fedora/scripts/install-containers.sh", "container_packages"): "containers",
    # The Fedora KDE spin ships Gwenview, Okular and Ark; the profile reuses
    # them and installs one only when it is genuinely missing, so they belong
    # to the platform image rather than to any capability here.
    ("platforms/fedora/scripts/install-desktop-tools.sh", "baseline_packages"): None,
    ("platforms/fedora/scripts/install-desktop-tools.sh", "added_packages"): "desktop-tools",
    ("platforms/fedora/scripts/install-email.sh", "aerc_packages"): "aerc",
    ("platforms/fedora/scripts/install-email.sh", "thunderbird_packages"): "thunderbird",
    ("platforms/fedora/scripts/install-dictation.sh", "packages"): "dictation",
}

# A literal package array, however it is declared. The anchor used to be a
# line start and nothing else, so `local -a packages=()` -- a shape this tree
# already writes -- was invisible, and an installer could install packages no
# capability row owns, a verifier keep its own hardcoded list, and a Stow
# package be deployed unowned. A declaration may also share a line with
# another, as in `local selected=() packages=()`.
DECLARATION = r"(?:local|declare|typeset|readonly|export)\s+(?:-\w+\s+)*"
PACKAGE_ARRAY = re.compile(
    r"(?:^|[;\s])(?:" + DECLARATION + r")?(\w*packages)=\(([^)]*)\)", re.M
)
# Every way a package array can be opened, read without any of the structure
# above it. `package_arrays` compares the two counts so an array shape the
# parser cannot read is an error rather than an invisible install: a silently
# unread array is exactly how the anchored pattern failed.
ANY_PACKAGE_ARRAY = re.compile(r"\w*packages\+?=\(")

COMMON_STOW = pathlib.Path("common") / "stow.sh"
# How a platform Stow script runs the portable one, and which of the portable
# script's own flags switch a `packages+=(…)` branch off.
COMMON_STOW_CALL = re.compile(r'"\$DOTFILES_ROOT/common/stow\.sh"(?P<flags>(?:[ \t]+--[\w-]+)*)')
STOW_FLAG = re.compile(r'^\s*(?P<flag>--[\w-]+)\)\s*(?P<variable>\w+)="true"', re.M)
STOW_GUARDED_APPEND = re.compile(
    r'if \[\[ "\$(?P<variable>\w+)" == "false" \]\]; then\s*'
    r"packages\+=\((?P<names>[^)]*)\)"
)


def split(value: str) -> list[str]:
    return [] if value == "-" else value.split(",")


def fail(message: str) -> None:
    print(f"capability manifest: {message}", file=sys.stderr)


def fail_options(message: str) -> None:
    print(f"installer option manifest: {message}", file=sys.stderr)


def markdown_anchors(path: pathlib.Path) -> set[str]:
    anchors: set[str] = set()
    for line in path.read_text(encoding="utf-8").splitlines():
        match = re.match(r"^#{1,6}\s+(.+?)\s*#*$", line)
        if not match:
            continue
        anchor = match.group(1).strip().lower()
        anchor = re.sub(r"[^\w\- ]", "", anchor)
        anchors.add(anchor.replace(" ", "-"))
    return anchors


# The `state` column names a machine-local file; `state_profile` names the
# versioned schema that file's `profile=` key must declare. They are two
# different names on purpose. A state id is per capability and platform -- the
# macOS container profile lives in `macos-containers.conf` beside the Fedora
# one -- while the schema is the record's shape, and macOS records a Podman
# machine where Fedora records a container runtime. Reading the schema out of
# the file, which scripts/doctor.sh used to do, proves the file agrees with
# itself and nothing more: a valid `ocaml` record dropped into
# `containers.conf` passed. The expected schema has to come from the registry,
# so it is written here per row.
#
# One state id may legitimately accept more than one schema.
# `platforms/fedora/scripts/install-asus-hardware.sh` writes the selected model
# as the profile, and the model is detected from DMI at install time rather
# than recorded in the lifecycle state, so `hardware.conf` is either of the two
# supported models. Narrowing that further is
# `platforms/fedora/scripts/verify-asus-hardware.sh`'s job: it compares the
# recorded model with the machine's own DMI identity.
PROFILE_STATE_LIBRARY = ROOT / "common" / "lib" / "profile-state.sh"


def known_state_profiles(names: set[str]) -> tuple[set[str], int]:
    """Which of `names` common/lib/profile-state.sh declares a schema for.

    Asked of the library itself, by running it, rather than by matching the
    text of its `case` arms: a profile is known exactly when
    profile_state_allowed_keys accepts it, which is the same test
    profile_state_validate_file applies to a real state file.
    """
    if not names:
        return set(), 0
    script = (
        'set -euo pipefail\n'
        'source "$1"\n'
        'shift\n'
        'for profile in "$@"; do\n'
        '  if profile_state_allowed_keys "$profile" >/dev/null; then\n'
        '    printf \'%s\\n\' "$profile"\n'
        '  fi\n'
        'done\n'
    )
    result = subprocess.run(
        ["bash", "-c", script, "bash", str(PROFILE_STATE_LIBRARY), *sorted(names)],
        capture_output=True, text=True, check=False,
    )
    if result.returncode != 0:
        fail(f"could not read the state schemas from {PROFILE_STATE_LIBRARY}: "
             f"{result.stderr.strip() or 'bash exited ' + str(result.returncode)}")
        return set(), 1
    return {line for line in result.stdout.split("\n") if line}, 0


def check_state_profiles(rows: list[dict[str, str]]) -> int:
    """`state_profile` names a real schema, and one state file has one schema.

    scripts/doctor.sh reads this column for the capabilities a machine recorded
    as installed, so an entry that names a schema profile-state.sh does not
    have would make doctor reject a state file every machine writes correctly,
    and two rows disagreeing about one file would make doctor's verdict depend
    on which capability it reached first.
    """
    errors = 0
    declared: dict[str, tuple[str, str]] = {}
    wanted: set[str] = set()
    for line, row in enumerate(rows, 2):
        state, profiles = row["state"], row["state_profile"]
        where = f"line {line}: {row['platform']}/{row['capability']}"
        if (state == "-") != (profiles == "-"):
            fail(f"{where}: state {state!r} and state_profile {profiles!r} must "
                 f"either both be '-' or both name something")
            errors += 1
            continue
        if state == "-":
            continue
        previous = declared.get(state)
        if previous is None:
            declared[state] = (profiles, where)
        elif previous[0] != profiles:
            fail(f"{where}: state file {state!r} is declared with schema "
                 f"{profiles!r} here and {previous[0]!r} at {previous[1]}; one "
                 f"state file has one schema")
            errors += 1
        wanted.update(split(profiles))

    known, probe_errors = known_state_profiles(wanted)
    errors += probe_errors
    if probe_errors:
        return errors
    for state, (profiles, where) in sorted(declared.items()):
        for profile in split(profiles):
            if profile not in known:
                fail(f"{where}: state_profile {profile!r} is not a schema "
                     f"common/lib/profile-state.sh declares")
                errors += 1
    return errors


def check_option_manifest(rows: list[dict[str, str]]) -> int:
    """Every flagged capability must have exactly one option row that agrees with it.

    The two manifests are joined on the flag: a capability row's `cli_flag` is
    an option row's `on_flag`. Agreeing on the flag is not enough, though. The
    option's `capability` cell is what the installer wiring gates in
    `scripts/validate-install-options.py` key on -- "lists it among the
    selected capabilities", "has a plan_add step" -- and those gates skip a
    row whose cell is `-`, because a handful of rows (the theme, the charge
    limit and the other plain settings) legitimately select no capability. A
    `-` written into the row of a real capability would therefore switch its
    gates off there, and nothing in that file can tell the difference: only
    this registry knows that `--sway` is a capability. So the loop is closed
    from this side, in both directions:

    - a flagged capability is selected by exactly one option row on its
      platform, whose `on_flag` is the flag *and* whose `capability` cell names
      the capability -- a matching flag whose cell is `-` or names another
      capability fails, naming both;
    - an option row whose `capability` cell is `-` has no capability row on
      its platform claiming its `on_flag`;
    - an option row that names a capability carries that capability's flag,
      and no two option rows on a platform share an `on_flag` or name the same
      capability. Duplicates are reported rather than collapsed, because a
      lookup keyed on the flag would keep one of them and hide the other.
    """
    errors = 0
    try:
        options = read_tsv(OPTION_MANIFEST, OPTION_FIELDS)
    except ManifestSchemaError as error:
        for message in error.messages:
            fail_options(message)
        return 1

    implemented = {
        (row["platform"], row["capability"])
        for row in rows
        if row["status"] == "implemented"
    }
    for option in options:
        if option["capability"] in {"", "-"}:
            continue
        if (option["platform"], option["capability"]) not in implemented:
            fail_options(
                f"{option['platform']}/{option['option']}: selects capability "
                f"{option['capability']}, which has no implemented "
                f"{option['platform']} row in the capability manifest"
            )
            errors += 1

    # Every option row per flag and per selected capability, kept as lists so
    # a second row is reported instead of silently replacing the first.
    by_flag: dict[tuple[str, str], list[dict[str, str]]] = {}
    by_capability: dict[tuple[str, str], list[dict[str, str]]] = {}
    for option in options:
        if option["on_flag"] not in {"", "-"}:
            by_flag.setdefault((option["platform"], option["on_flag"]), []).append(option)
        if option["capability"] not in {"", "-"}:
            by_capability.setdefault(
                (option["platform"], option["capability"]), []
            ).append(option)
    for (platform, flag), matches in by_flag.items():
        if len(matches) > 1:
            fail_options(
                f"{platform}: {flag} is the on_flag of more than one option "
                f"({', '.join(option['option'] for option in matches)})"
            )
            errors += 1
    for (platform, capability), matches in by_capability.items():
        if len(matches) > 1:
            fail_options(
                f"{platform}: capability {capability} is selected by more than one "
                f"option ({', '.join(option['option'] for option in matches)})"
            )
            errors += 1

    # The flag each capability row claims, whatever its status: a row that is
    # not implemented yet but names a flag still says what that flag means, so
    # an option row answering to it cannot select nothing.
    claims: dict[tuple[str, str], list[dict[str, str]]] = {}
    for row in rows:
        if row["cli_flag"] in {"", "-"} or row["platform"] in SELF_RECORDING_PLATFORMS:
            continue
        claims.setdefault((row["platform"], row["cli_flag"]), []).append(row)
    flag_of = {
        (row["platform"], row["capability"]): row["cli_flag"]
        for row in rows
        if row["status"] == "implemented"
    }
    for option in options:
        where = f"{option['platform']}/{option['option']}"
        if option["capability"] in {"", "-"}:
            claimants = claims.get((option["platform"], option["on_flag"]), [])
            if claimants:
                named = ", ".join(row["capability"] for row in claimants)
                fail_options(
                    f"{where}: {option['on_flag']} selects capability {named} in the "
                    f"capability manifest, but the option's capability cell is "
                    f"{option['capability']!r}, which turns its installer wiring "
                    "checks off"
                )
                errors += 1
            continue
        declared = flag_of.get((option["platform"], option["capability"]))
        if declared is not None and declared != option["on_flag"]:
            fail_options(
                f"{where}: selects capability {option['capability']} with "
                f"{option['on_flag']}, but the capability manifest gives "
                f"{option['capability']} the flag {declared!r} on {option['platform']}"
            )
            errors += 1

    for row in rows:
        if row["status"] != "implemented" or row["cli_flag"] in {"", "-"}:
            continue
        if row["platform"] in SELF_RECORDING_PLATFORMS:
            continue
        where = f"{row['platform']}/{row['capability']}"
        matches = by_flag.get((row["platform"], row["cli_flag"]), [])
        if row["capability"] in TRANSIENT_CAPABILITIES:
            if matches:
                fail_options(
                    f"{where}: {row['cli_flag']} is a transient control and must not "
                    "be a persistent option"
                )
                errors += 1
            continue
        if not matches:
            fail_options(
                f"{where}: no persistent option declares {row['cli_flag']} on "
                f"{row['platform']}"
            )
            errors += 1
            continue
        if len(matches) > 1:
            # Reported above; which of the rows is meant cannot be told.
            continue
        option = matches[0]
        if option["capability"] in {"", "-"}:
            # Reported above from the option's side, naming this capability.
            continue
        if option["capability"] != row["capability"]:
            fail_options(
                f"{row['platform']}/{option['option']}: {row['cli_flag']} selects "
                f"capability {row['capability']} in the capability manifest, but "
                f"the option's capability cell names {option['capability']}"
            )
            errors += 1
            continue
        expected = OPTION_DEFAULTS.get((row["default"], option["kind"]))
        if expected is None:
            fail_options(
                f"{row['platform']}/{option['option']}: capability default "
                f"{row['default']!r} has no meaning for a {option['kind']} option"
            )
            errors += 1
        elif option["default"] not in expected:
            fail_options(
                f"{row['platform']}/{option['option']}: option default "
                f"{option['default']!r} disagrees with capability "
                f"{row['capability']} default {row['default']!r} "
                f"(expected {' or '.join(sorted(expected))})"
            )
            errors += 1
    return errors


class UnreadablePackageArray(Exception):
    """A package array this check cannot read, which installs packages anyway."""


# A line that tells the operator something. The repository's reporting helpers
# are named alongside `echo`, because a package named in `info "Installing
# kio-extras"` is a sentence about an install, not an install.
#
# `printf` and `cat` are deliberately absent: this repository writes real
# content with them -- `printf 'herdr = "latest"\n'` is how a mise tool list is
# composed -- so a line that redirects or pipes its output is kept too, since
# it is producing something rather than reporting.
MESSAGE_COMMAND = re.compile(
    r"^\s*(?:echo|info|note|notice|warn|warning|error|die(?:_usage)?|fail|pass|skip|step|"
    r"log|say|summary|usage)\b(?![^\n]*[|>])"
)
# The word that opens a heredoc, whose body is data rather than commands.
HEREDOC = re.compile(r"<<-?\s*(?P<delimiter>[\"\']?[A-Za-z_][\w]*[\"\']?)")


def package_arrays(path: pathlib.Path) -> dict[str, list[str]]:
    """Every `<name>packages=(...)` literal array in a shell file.

    Read through `code_text()`, because a commented-out entry is not installed:
    matching the raw file would let `# ripgrep` keep satisfying a row that
    claims the package while dnf no longer installs it.

    An array the pattern cannot read raises rather than being left out. Every
    caller of this function reads it as the complete set -- what an installer
    installs, what a verifier hardcodes, what a Stow script deploys -- so an
    array missing from the answer is an install nothing here checks.
    """
    found: dict[str, list[str]] = {}
    text = code_text(path)
    matches = list(PACKAGE_ARRAY.finditer(text))
    opened = len(ANY_PACKAGE_ARRAY.findall(text))
    if opened > len(matches):
        raise UnreadablePackageArray(
            f"{path}: {opened} package arrays are opened and {len(matches)} could "
            f"be read; an array this check cannot read is an install nothing "
            f"compares against the registry"
        )
    for match in matches:
        entries = [
            word for word in match.group(2).split()
            if not word.startswith("#") and not word.startswith("$")
        ]
        found.setdefault(match.group(1), []).extend(entries)
    return found


def without_heredocs(text: str) -> str:
    """The same text with the body of every heredoc removed.

    A heredoc body is data the script writes somewhere -- a summary, a unit
    file, a message -- not a command it runs, and `kio-extras` named in one is
    not an installation of kio-extras.
    """
    kept: list[str] = []
    closing: str | None = None
    for line in text.splitlines():
        if closing is not None:
            if line.strip() == closing:
                closing = None
            continue
        kept.append(line)
        opener = HEREDOC.search(line)
        if opener is not None:
            closing = opener.group("delimiter").strip("'\"")
    return "\n".join(kept)


def requested_packages(path: pathlib.Path) -> set[str]:
    """The package names an installer file can be said to request.

    A mise configuration is parsed, so a package must be a tool it declares.
    Any other file is searched for the name as a whole word, in the lines that
    ask for something rather than in the whole file. Three kinds of line are
    left out:

    * a comment, which is documentation rather than an install;
    * a heredoc body, which is text the script writes somewhere;
    * a line that only reports, because what a script says it is doing is not
      what it does.

    That last one is the finding. It used to be every line that was not a
    comment, so dropping `kio-extras` from the KDE installer's dnf array and
    naming it in an `info "..."` line left the row still claiming to own it --
    Dolphin's sftp:// support -- while nothing installed it, and the whole of
    lint stayed green. The same was true of a name in a heredoc body.

    Words are split two ways, with and without `@` and `/` as word characters,
    so a scoped npm package such as `@openai/codex` is found as well as a
    plain name.
    """
    if path.suffix == ".toml":
        return {mise_tool_package(spec) for spec in mise_tools(path)}
    text = "\n".join(
        line
        for line in without_heredocs(code_text(path)).splitlines()
        if not MESSAGE_COMMAND.match(line)
    )
    return set(re.split(r"[^\w.+-]+", text)) | set(re.split(r"[^\w.+@/-]+", text))


def check_installer_packages(rows: list[dict[str, str]]) -> int:
    """Compare each row's package list with the files that install them.

    Two directions, because the manifest can drift either way. A package the
    row claims but no installer names is a promise nothing keeps; a package an
    installer array requests but no row on that platform owns is an install
    nobody is accountable for.
    """
    errors = 0
    owners: dict[str, set[str]] = {}
    for row in rows:
        if row["status"] != "implemented":
            continue
        for package in split(row["packages"]):
            owners.setdefault(row["platform"], set()).add(package)

    for row in rows:
        where = f"{row['platform']}/{row['capability']}"
        key = (row["capability"], row["platform"])
        installers = split(row["installers"])
        packages = split(row["packages"])
        if row["status"] != "implemented":
            if installers:
                fail(f"{where}: an unsupported row names installers")
                errors += 1
            continue
        if key in PACKAGES_CHECKED_ELSEWHERE and (installers or not packages):
            fail(f"{where}: listed in PACKAGES_CHECKED_ELSEWHERE, but it "
                 f"{'names installers' if installers else 'declares no packages'}; "
                 f"remove the stale entry")
            errors += 1
        if not packages:
            if installers:
                fail(f"{where}: names installers but declares no packages")
                errors += 1
            continue
        if not installers:
            if key not in PACKAGES_CHECKED_ELSEWHERE:
                fail(f"{where}: declares packages ({', '.join(packages)}) but "
                     f"names no installers, so nothing checks they are installed")
                errors += 1
            continue
        requested: set[str] = set()
        for installer in installers:
            path = ROOT / installer
            if not path.is_file():
                fail(f"{where}: declared installer does not exist: {installer}")
                errors += 1
                continue
            requested |= requested_packages(path)
        for package in packages:
            if package not in requested:
                fail(f"{where}: package {package!r} is declared but is not "
                     f"requested by {', '.join(installers)}")
                errors += 1

    # Only the installers: a Stow package list and a verifier's expectation
    # list are different columns of the manifest, checked elsewhere.
    for path in sorted(ROOT.glob("platforms/*/scripts/install-*.sh")):
        relative = path.relative_to(ROOT).as_posix()
        platform = path.relative_to(ROOT).parts[1]
        try:
            arrays = package_arrays(path)
        except UnreadablePackageArray as unreadable:
            fail(str(unreadable))
            errors += 1
            continue
        for name, entries in arrays.items():
            if (relative, name) not in ARRAY_OWNERS:
                fail(f"{relative}: package array {name!r} is not declared in "
                     f"ARRAY_OWNERS, so nothing checks what it installs")
                errors += 1
                continue
            if ARRAY_OWNERS[(relative, name)] is None:
                continue
            for package in entries:
                if package not in owners.get(platform, set()):
                    fail(f"{relative}: {name} installs {package!r}, which no "
                         f"{platform} capability owns")
                    errors += 1
    return errors


def scripted_stow_packages(platform: str) -> tuple[set[str], int]:
    """Every Stow package a platform's scripts can deploy, and an error count.

    The platform script's own packages count whether or not they sit behind a
    condition, because the manifest records that condition by putting the
    package on the optional capability's row (`sway: sway,waybar`). The
    portable script's packages count too, less any branch the platform switches
    off when it runs it (`--headless` drops Ghostty).
    """
    script = ROOT / "platforms" / platform / "scripts" / "stow.sh"
    relative = script.relative_to(ROOT).as_posix()
    if not script.is_file():
        fail(f"{platform}: Stow script does not exist: {relative}")
        return set(), 1
    names = set(stow_packages(script))
    call = COMMON_STOW_CALL.search(script.read_text(encoding="utf-8"))
    if call is None:
        return names, 0

    errors = 0
    common_text = (ROOT / COMMON_STOW).read_text(encoding="utf-8")
    variables = {m.group("flag"): m.group("variable") for m in STOW_FLAG.finditer(common_text)}
    switched_off: set[str] = set()
    for flag in call.group("flags").split():
        if flag not in variables:
            fail(f"{relative}: runs {COMMON_STOW.as_posix()} with {flag}, which "
                 f"that script does not accept")
            errors += 1
            continue
        switched_off.add(variables[flag])
    omitted: set[str] = set()
    for match in STOW_GUARDED_APPEND.finditer(common_text):
        if match.group("variable") in switched_off:
            omitted |= set(match.group("names").split())
    return names | (set(stow_packages(ROOT / COMMON_STOW)) - omitted), errors


def check_stow_ownership(rows: list[dict[str, str]]) -> int:
    """Compare each platform's `stow` cells with what its Stow scripts deploy.

    The column drives preflight conflict detection, so a package the scripts
    deploy but no row declares is a dotfile conflict preflight never looks for;
    a package a row declares but no script deploys is a promise nothing keeps.
    """
    errors = 0
    declared: dict[str, set[str]] = {}
    for row in rows:
        if row["platform"] not in PLATFORMS:
            continue
        cell = split(row["stow"]) if row["status"] == "implemented" else []
        declared.setdefault(row["platform"], set()).update(cell)

    for platform in sorted(declared):
        # A platform with no Stow tree declares no Stow packages and has no
        # Stow script to compare them with: the Windows host is configured by
        # copies install.ps1 writes under %LOCALAPPDATA%, not by symlinks into
        # a checkout. Declaring a package there still fails below, and a
        # stow.sh appearing later puts the platform back under this check.
        if not declared[platform] and not (
            ROOT / "platforms" / platform / "scripts" / "stow.sh"
        ).is_file():
            continue
        scripted, script_errors = scripted_stow_packages(platform)
        errors += script_errors
        for package in sorted(declared[platform] - scripted):
            fail(f"{platform}: Stow package {package!r} is declared in the stow "
                 f"column but no Stow script deploys it on {platform}")
            errors += 1
        for package in sorted(scripted - declared[platform]):
            fail(f"{platform}: Stow package {package!r} is deployed by the Stow "
                 f"scripts but no {platform} capability declares it in the stow "
                 f"column, so preflight never checks it for conflicts")
            errors += 1
    return errors


def verifier_mentions(path: pathlib.Path, capability: str) -> bool:
    """Does this verifier check `capability`, in code or by an explicit marker?

    Two spellings, read in two places, because they are two different claims.
    A section that names the capability in the lines that run something is a
    check; where the name does not appear naturally, the section carries a
    one-line `# verifies: <capability>` marker (see docs/capabilities.md),
    which is the one thing a comment may say here.

    The whole file used to be searched raw, comments included, so deleting a
    verifier's entire LaTeX block and leaving `# TODO: the latex checks were
    removed` behind passed the check that exists to notice exactly that. A
    comment is now evidence only when it is the marker.

    Within each, separators are normalized, so `dotnet-debug` is found in
    `check_easy_dotnet_debugger`, and a trailing suffix is allowed while a
    leading one is not, so `latex` is not satisfied by an unrelated `foolatex`.
    """
    name = re.escape(capability.lower())
    code = re.sub(r"[^a-z0-9]+", "-", code_text(path).lower())
    if re.search(rf"(?:^|-){name}", code) is not None:
        return True
    marker = re.compile(
        rf"^[ \t]*#\s*verifies:[^\n]*(?:^|[^a-z0-9]){name}(?![a-z0-9])",
        re.IGNORECASE | re.MULTILINE,
    )
    return marker.search(path.read_text(encoding="utf-8")) is not None


# ---------------------------------------------------------------------------
# The verify direction
#
# The checks above prove the manifest against the installers and the
# documentation. These prove it against the verifiers: that a declared
# verifier checks what its row installs, reads the registry instead of a copy
# of it, reports through the shared library, and is actually run by CI -- and
# then, separately, that the capability the verifier is declared for is one CI
# actually selects, which is not the same claim.
# ---------------------------------------------------------------------------

VERIFY_LIBRARY = ROOT / "common" / "lib" / "verify.sh"
REAL_INSTALL_WORKFLOW = ROOT / ".github" / "workflows" / "real-install.yml"
TEST_RUNNER = ROOT / "scripts" / "test.sh"

# Stow packages whose assets only work once something outside the package is
# in place, and the reference a verifier must contain to show it checks that
# thing: the machine-local theme state that selects the Catppuccin flavour
# files, the tracked Mason inventory LazyVim's tools are installed from, and
# the pinned plugin checkout .tmux.conf runs.
STOW_COMPONENT_EVIDENCE = {
    "starship": ("theme", "dotfiles/theme"),
    "nvim-lazyvim": ("Mason", "mason-packages.txt"),
    "tmux": ("Catppuccin tmux", "check_catppuccin_tmux"),
}

# Verifiers of profiles that no job in real-install.yml installs, and the
# default fast suite that runs each one against a mocked machine instead. That
# suite is their CI evidence, so it has to exist and run the verifier. Every
# other declared verifier must be run by real-install.yml against a real
# installation, directly or through a script the workflow runs.
MOCKED_VERIFIERS = {
    "platforms/fedora/scripts/verify-asus-hardware.sh": "tests/test-asus-verification.sh",
    "platforms/fedora/scripts/verify-containers.sh": "tests/test-containers.sh",
    "platforms/fedora/scripts/verify-desktop-tools.sh": "tests/test-desktop-tools.sh",
    "platforms/fedora/scripts/verify-dictation.sh": "tests/test-dictation-fedora.sh",
    "platforms/fedora/scripts/verify-hardening.sh": "tests/test-hardening.sh",
    "platforms/fedora/scripts/verify-tailscale.sh": "tests/test-tailscale.sh",
    "platforms/fedora/scripts/verify-vm-guest.sh": "tests/test-vm-guest.sh",
    "platforms/fedora/scripts/verify-vm-host.sh": "tests/test-vm-host.sh",
    "platforms/fedora-wsl/scripts/verify-containers.sh": "tests/test-containers-wsl.sh",
}

# A `run:` key, and the block scalar indicators its body may open with. The
# key may start a step (`- run: |`) or follow one of its siblings; either way
# `lead` is everything before `run`, so its length is the column the body must
# be indented past.
RUN_KEY = re.compile(r"^(?P<lead>\s*(?:-\s+)?)run:(?P<inline>.*)$")
BLOCK_SCALAR = re.compile(r"[|>][-+]?\d*")

VERIFIER_REFERENCE = re.compile(
    r"(?<![\w-])((?:common|scripts|platforms/[\w-]+/scripts)/verify[\w-]*\.sh)(?![\w-])"
)
# The CI sequences a real-install step runs. Only these are followed: a
# verifier or installer the workflow runs may name another script behind an
# option the workflow never passes, which is not evidence that it runs.
INTEGRATION_SCRIPT = re.compile(r"(?<![\w-])(tests/integration/[\w.-]+\.sh)(?![\w-])")
# The Windows boundary job runs PowerShell suites directly rather than a Bash
# sequence, so those count as steps of the workflow too. They spell repository
# paths with backslashes, which real_install_text() normalizes before the
# search: `platforms\windows\verify.ps1` there is the same evidence as the
# forward-slashed path a manifest row declares.
WINDOWS_SUITE = re.compile(r"(?<![\w-])(tests/[\w.-]+\.ps1)(?![\w-])")

# The one value of `ci_scope` that says something: this capability is
# deliberately never selected by the real-install tier, and the rest of the
# value is why. `-` is the other value, and means the row makes no claim --
# it must then actually be selected. See docs/capabilities.md.
CI_EXCLUDED = "excluded:"
INSTALL_ENTRY_POINT = "./install.sh"
CAPABILITY_FLAG = re.compile(r"(?<![\w-])--[\w-]+")
# Flags that say the invocation carrying them installs nothing, whatever else
# it selects. They need no annotation because the invocation declares it
# itself: a dry run resolves the plan and stops, and -h/--help prints usage and
# exits before any step runs.
#
# Matched against the invocation's own text rather than against the flags
# CAPABILITY_FLAG found, because that pattern only reads long options: `-h` put
# in a set beside them would have been a fence that could never fire.
NON_INSTALLING = re.compile(r"(?<![\w-])(?:--dry-run|--help|-h)(?![\w-])")
# The annotation that fences an invocation whose *failure* is what CI asserts.
# `claim` is the vocabulary and `why` is required, like ci_scope's
# `excluded:<why>`: a fence with no reason is a fence nobody can review.
SELECTION_ANNOTATION = re.compile(
    r"#\s*ci-selection:\s*(?P<claim>[\w-]+)\s*(?P<why>.*?)\s*$"
)
SELECTION_NOT_INSTALLED = "not-an-installation"
# How far above a construct an annotation may sit, and what ends the walk. A
# blank line does not: a comment block separated from its construct by one is
# still that construct's. The first line of *code* does, because an annotation
# belongs to the construct it introduces and not to whatever follows that one
# -- the same rule `# network-source:` follows, for the same reason.
SELECTION_LOOKBACK = 6
SELECTION_COMMENT = re.compile(r"^\s*#")
SELECTION_CONTINUED = re.compile(r"(?:\\|&&|\|\|)$")
# Which platform an invocation installs, which is the platform its flags are
# evidence for.
SELECTED_PLATFORM = re.compile(r"--platform[= ]+(?P<platform>[\w-]+)")
SOURCE_LINE = re.compile(r'^\s*(?:source|\.)\s+"(.+)"\s*$')
SOURCE_PREFIXES = ('$(dirname "${BASH_SOURCE[0]}")/', "$DOTFILES_ROOT/")


def code_text(path: pathlib.Path, keep_annotations: bool = False) -> str:
    """A shell or YAML file with its comments dropped, code and strings kept.

    A name in a comment is prose, not an invocation; only what the file runs
    counts as evidence. A comment that follows code on the same line is a
    comment too, and `strip_noise` is what finds where it starts, because a
    `#` inside quotes opens none. Its blanking of quoted text is wrong here --
    a verifier names the thing it checks in the message it prints -- so the
    comment's position is taken from the blanked line and the code is read out
    of the original.
    """
    return drop_comments(
        path.read_text(encoding="utf-8").splitlines(), keep_annotations
    )


def drop_comments(lines: list[str], keep_annotations: bool = False) -> str:
    """The code half of each line, keeping the strings, dropping the comments.

    `keep_annotations` keeps whole-line `# ci-selection:` comments and nothing
    else, for the one caller that has to read them. A trailing comment is still
    cut from a code line, and every other comment line is still dropped, so the
    guarantee the rest of this file relies on is unchanged: a path or a flag
    written in prose is not something the file runs.

    The selection walk needs no comment-skip of its own for the lines this
    keeps. An annotation is a fence, and a fence covers the line it is written
    on, so an annotation that quotes an invocation fences that invocation out
    by the same rule that fences the real one below it. Widening what this
    keeps would break that, which is why it keeps one vocabulary and not
    comments in general.
    """
    kept = []
    for line in lines:
        if line.lstrip().startswith("#"):
            if keep_annotations and SELECTION_ANNOTATION.search(line):
                kept.append(line)
            continue
        kept.append(line[: len(strip_noise(line))])
    return "\n".join(kept)


def mentions_path(text: str, path: str) -> bool:
    return re.search(rf"(?<![\w-]){re.escape(path)}(?![\w-])", text) is not None


def declared_verifiers(rows: list[dict[str, str]]) -> dict[str, set[str]]:
    """Every distinct verifier path, with the capabilities that declare it."""
    verifiers: dict[str, set[str]] = {}
    for row in rows:
        if row["status"] == "implemented" and row["verifier"] not in {"", "-", "none"}:
            verifiers.setdefault(row["verifier"], set()).add(row["capability"])
    return verifiers


def check_verifier_components(rows: list[dict[str, str]]) -> int:
    """A verifier must check the components its row's Stow packages rely on."""
    errors = 0
    for row in rows:
        if row["status"] != "implemented" or not (ROOT / row["verifier"]).is_file():
            continue
        text = code_text(ROOT / row["verifier"])
        for package in split(row["stow"]):
            if package not in STOW_COMPONENT_EVIDENCE:
                continue
            component, evidence = STOW_COMPONENT_EVIDENCE[package]
            if evidence not in text:
                fail(
                    f"{row['platform']}/{row['capability']}: Stow package {package!r} "
                    f"relies on {component}, but {row['verifier']} never checks it "
                    f"(expected a check referencing {evidence!r})"
                )
                errors += 1
    return errors


def check_verifier_package_arrays(verifiers: dict[str, set[str]]) -> int:
    """A verifier reads declared packages from the manifest, never a copy."""
    errors = 0
    for verifier in sorted(verifiers):
        path = ROOT / verifier
        if not path.is_file():
            continue
        try:
            arrays = package_arrays(path)
        except UnreadablePackageArray as unreadable:
            fail(str(unreadable))
            errors += 1
            continue
        for name, entries in arrays.items():
            if entries:
                fail(
                    f"{verifier}: verifier keeps its own {name}=(...) list "
                    f"({' '.join(entries)}); read the row with capability_packages "
                    f"from common/lib/capabilities.sh instead"
                )
                errors += 1
    return errors


def sources_verify_library(path: pathlib.Path) -> bool:
    for line in code_text(path).splitlines():
        match = SOURCE_LINE.match(line)
        if not match:
            continue
        target = match.group(1)
        for prefix in SOURCE_PREFIXES:
            if target.startswith(prefix):
                base = path.parent if prefix != "$DOTFILES_ROOT/" else ROOT
                if (base / target[len(prefix):]).resolve() == VERIFY_LIBRARY:
                    return True
    return False


def check_verifier_library(verifiers: dict[str, set[str]]) -> int:
    """Declared verifiers, and the verifiers they run, source the library.

    One pass/fail/warning contract is what makes every summary count the same
    things, and it is what gives a verifier the shared ownership checks.
    """
    errors = 0
    pending = sorted(verifiers)
    seen: set[str] = set()
    while pending:
        verifier = pending.pop(0)
        if verifier in seen:
            continue
        seen.add(verifier)
        path = ROOT / verifier
        if not path.is_file():
            continue
        # The Windows host is verified by PowerShell, which cannot source a
        # Bash library. platforms/windows/verify.ps1 carries the same contract
        # in its own dialect -- [PASS]/[FAIL]/Write-Warning, a counted summary
        # and a non-zero exit on failure -- and tests/test-windows-verifier.ps1
        # is what holds it to that. The rule below is about the Bash library,
        # so it has nothing to say about a verifier that is not Bash.
        if path.suffix != ".sh":
            continue
        if not sources_verify_library(path):
            fail(
                f"{verifier}: verifier does not source common/lib/verify.sh; "
                f"report through the shared pass/fail/warning contract"
            )
            errors += 1
        for referenced in VERIFIER_REFERENCE.findall(code_text(path)):
            if referenced not in seen and (ROOT / referenced).is_file():
                pending.append(referenced)
    return errors


def default_test_suites() -> set[str]:
    match = re.search(r"^default_tests=\((.*?)^\)", TEST_RUNNER.read_text(encoding="utf-8"),
                      re.M | re.S)
    return set(match.group(1).split()) if match else set()


class UnreadableWorkflow(Exception):
    """A workflow whose `run:` blocks could not be read."""


def workflow_shell(path: pathlib.Path, keep_annotations: bool = False) -> str:
    """The shell a workflow runs, without the YAML that surrounds it.

    A workflow is not a script, and searching the whole file for a path finds
    it wherever it is written -- in a step's `name:`, in an `if:`, in a
    message a step echoes. None of those run anything, so none of them is
    evidence that CI runs the thing they name. Only the body of a `run:` key
    is, so only that is returned.

    The three shapes the workflow writes are all read: the inline scalar
    (`run: ./x.sh`), the literal block (`run: |`) and the folded block
    (`run: >-`). A block's body is the lines indented past its key, which is
    also what ends it -- the next key of the same step, or the next step.
    """
    lines = path.read_text(encoding="utf-8").splitlines()
    shell: list[str] = []
    found = False
    index = 0
    while index < len(lines):
        key = RUN_KEY.match(lines[index])
        if key is None:
            index += 1
            continue
        found = True
        margin = len(key["lead"])
        inline = key["inline"].strip()
        index += 1
        if not BLOCK_SCALAR.fullmatch(inline):
            shell.append(inline)
            continue
        while index < len(lines):
            line = lines[index]
            if line.strip() and len(line) - len(line.lstrip()) <= margin:
                break
            shell.append(line)
            index += 1
    if not found:
        raise UnreadableWorkflow(
            f"{path.relative_to(ROOT)}: no `run:` step could be read, so the "
            f"check that CI runs each verifier would pass for want of evidence"
        )
    return drop_comments(shell, keep_annotations)


# The commands that report rather than run. `MESSAGE_COMMAND` above answers a
# different question -- whether an installer asked for a package -- and there a
# redirection makes the output content, so `printf` composing a tool list
# counts. Here nothing a reporting command prints runs, redirected or not, so
# the word list is the same but the carve-out is the opposite and `printf`
# joins it.
REPORTING_COMMAND = re.compile(
    r"^(?P<indent>\s*)(?:echo|printf|info|note|notice|warn|warning|error|die|"
    r"fail|pass|skip|step|log|say|summary|usage)\b(?P<rest>.*)$"
)
# Where a reporting command ends and a real one begins on the same line. It is
# looked for in a noise-stripped copy, so an operator the message merely prints
# does not end it: `echo "a && ./verify.sh"` runs no verifier, and taking the
# operator as spelled would reopen the hole this closes one character further
# along. `strip_noise` blanks quoted text in place, so a match in the copy is
# at the same offset in the line.
CONTROL_OPERATOR = re.compile(r"(?:&&|\|\||;)")


def without_messages(text: str) -> str:
    """The same shell with what a reporting command prints taken out.

    `echo "skipping ./platforms/macos/scripts/verify.sh for now"` is shell in
    command position, and it runs nothing. Only the words a reporting command
    prints are dropped, not the line: `echo done && ./verify.sh` still runs the
    verifier, and a path inside a string after some other command may be a real
    invocation -- `bash -lc "cd ... && ./verify.sh"` is how the WSL job runs
    its verifier.

    A substitution a message expands does run (`echo "$(./verify.sh)"`), and
    goes with the message here. That is the direction this errs in on purpose:
    evidence dropped turns the gate red and someone looks, while evidence
    invented is the silence GAP-18 is about.
    """
    kept = []
    for line in text.splitlines():
        message = REPORTING_COMMAND.match(line)
        if message is None:
            kept.append(line)
            continue
        operator = CONTROL_OPERATOR.search(strip_noise(message["rest"]))
        kept.append(
            message["indent"] + message["rest"][operator.end():]
            if operator
            else message["indent"]
        )
    return "\n".join(kept)


def real_install_text(keep_annotations: bool = False) -> str:
    """The shell real-install.yml runs, plus every sequence or suite it runs.

    `keep_annotations` carries the `# ci-selection:` comments through, for the
    selection walk that has to read them. Every other caller asks a question
    about what CI runs, where a comment is prose. A reporting command is
    stripped either way, and never takes an annotation with it: an annotation
    line is a comment, which is not a command in reporting position.
    """
    workflow = without_messages(
        workflow_shell(REAL_INSTALL_WORKFLOW, keep_annotations)
    )
    texts = [workflow]
    scripts = set(INTEGRATION_SCRIPT.findall(workflow)) | set(
        WINDOWS_SUITE.findall(workflow)
    )
    for script in sorted(scripts):
        if (ROOT / script).is_file():
            texts.append(
                without_messages(
                    code_text(ROOT / script, keep_annotations)
                ).replace("\\", "/")
            )
    return "\n".join(texts)


def install_selections(text: str) -> dict[str, set[str]]:
    """The flags each platform's `./install.sh` invocations pass, per platform.

    Per platform, because a flag is evidence for the row of the platform it was
    passed on and no other. One flat set said `--ocaml` on the macOS job proved
    the Fedora and Fedora WSL rows too, and twelve rows claimed a real
    installation that had never happened.

    An invocation with no `--platform` contributes to no platform: `--rerun`
    replays a selection made by an earlier invocation, which is where those
    flags are already counted.

    The arguments of one invocation are not one line. A YAML folded scalar
    (`run: >-`) and a Bash backslash continuation both spread them over
    several, and in both shapes a continued line begins with the next flag, so
    that is what the walk follows. It stops at the first line that is not a
    flag -- the next command, the next YAML key, the blank line after the step
    -- which is where the invocation has ended.

    Reading the flags rather than searching the file for them is what makes
    this a check about *selection*: `--kde` written in a comment, in a step
    name or in an unrelated command is not a machine that installed KDE.

    An invocation that installs nothing is not selection evidence either, and
    that is a different question from which flags it passes. Two shapes of it
    run in this workflow today:

    - A **dry run** resolves the plan and stops. Its own `--dry-run` says so,
      so it is fenced out mechanically and needs no annotation.
    - An **expect-failure run** is one whose non-zero exit is the assertion --
      the Fedora sequence proves an invalid package aborts the installer, and
      the Parrot job proves a non-QEMU container is refused. Nothing in the
      invocation itself distinguishes that from a real one, so it carries a
      `# ci-selection: not-an-installation <why>` annotation and the walk
      skips it.

    Both were counted before, and each alone was enough to satisfy a row: the
    Fedora negative run carries `--kde --sway`, so dropping `--kde` from the
    positive sequence left `fedora/kde` still claiming a real installation
    that no successful run performed.
    """
    flags: dict[str, set[str]] = {}
    lines = text.splitlines()
    for index, line in enumerate(lines):
        _, separator, arguments = line.partition(INSTALL_ENTRY_POINT)
        if not separator:
            continue
        invocation = [arguments]
        cursor = index
        while cursor + 1 < len(lines):
            following = lines[cursor + 1]
            if not (
                invocation[-1].rstrip().endswith("\\")
                or following.lstrip().startswith("--")
            ):
                break
            if not following.strip():
                break
            invocation.append(following)
            cursor += 1
        joined = " ".join(invocation)
        platform = SELECTED_PLATFORM.search(joined)
        if platform is None:
            continue
        if NON_INSTALLING.search(joined):
            continue
        if selection_fence(lines, index) is not None:
            continue
        flags.setdefault(platform.group("platform"), set()).update(
            CAPABILITY_FLAG.findall(joined)
        )
    return flags


def selection_fence(lines: list[str], index: int) -> re.Match[str] | None:
    """The `# ci-selection:` annotation attached to the invocation at `index`.

    Attached means the construct's own lines, or the comment block above the
    first of them. An invocation is often a continuation of a line further up
    -- inside a `$(docker run ... \\` capture, say -- and the annotation
    belongs above the whole construct, so the walk finds that first line before
    it starts reading comments.
    """
    start = index
    while start > 0 and SELECTION_CONTINUED.search(lines[start - 1].rstrip()):
        start -= 1
    candidates = list(lines[start:index + 1])
    for cursor in range(start - 1, max(-1, start - 1 - SELECTION_LOOKBACK), -1):
        previous = lines[cursor]
        if previous.strip() and not SELECTION_COMMENT.match(previous):
            break
        candidates.append(previous)
    for candidate in candidates:
        found = SELECTION_ANNOTATION.search(candidate)
        if found:
            return found
    return None


def check_selection_annotations(text: str) -> int:
    """Every `# ci-selection:` annotation is one this file knows and can act on.

    A fence is a claim that an invocation installs nothing, and it removes that
    invocation's flags from the evidence a capability row leans on. A
    misspelled claim that silently did nothing would leave the row resting on a
    run whose failure is asserted, which is the defect the fence exists to
    stop, so an annotation this walk cannot act on is a build error rather than
    a comment to skip.
    """
    errors = 0
    # The annotation is quoted rather than located. This text is the workflow
    # and every script it runs joined together, so a line number in it names a
    # line in no file; the comment's own words are what a reader can search
    # for.
    for line in text.splitlines():
        found = SELECTION_ANNOTATION.search(line)
        if found is None:
            continue
        if found["claim"] != SELECTION_NOT_INSTALLED:
            fail(
                f"unknown ci-selection claim {found['claim']!r} in "
                f"{line.strip()!r}; the only one is "
                f"{SELECTION_NOT_INSTALLED!r}"
            )
            errors += 1
        elif not found["why"]:
            fail(
                f"{line.strip()!r}: a '# ci-selection: "
                f"{SELECTION_NOT_INSTALLED}' annotation must say why this "
                f"invocation installs nothing"
            )
            errors += 1
    return errors


def check_capability_ci_selection(rows: list[dict[str, str]]) -> int:
    """A capability CI proves for real must actually be selected there.

    check_verifier_ci() above asks whether a *verifier* is run. That is not the
    same question as whether a *capability* is installed: six capabilities
    declared the shared platform verifier, which every job runs, while no job
    ever passed their flag. Their verifier ran; they did not. This asks the
    second question, and a row that answers neither -- not selected, and no
    `ci_scope` exclusion saying why -- fails.

    Capabilities whose evidence is a mocked machine (MOCKED_VERIFIERS) are not
    real-install evidence at all and are checked there instead. A transient
    control installs nothing, so running its verifier is the whole capability.
    """
    errors = 0
    annotated = real_install_text(keep_annotations=True)
    errors += check_selection_annotations(annotated)
    selections = install_selections(annotated)
    for row in rows:
        where = f"{row['platform']}/{row['capability']}"
        selected = selections.get(row["platform"], set())
        scope = row["ci_scope"]
        flag = row["cli_flag"]
        selectable = (
            row["status"] == "implemented"
            and flag.startswith("--")
            and row["capability"] not in TRANSIENT_CAPABILITIES
            and row["verifier"] not in MOCKED_VERIFIERS
        )

        if scope != "-":
            if not scope.startswith(CI_EXCLUDED) or not scope[len(CI_EXCLUDED):].strip():
                fail(f"{where}: ci_scope must be '-' or "
                     f"'{CI_EXCLUDED}<why>'; got {scope!r}")
                errors += 1
                continue
            if not selectable:
                fail(f"{where}: ci_scope records a CI exclusion, but this row is "
                     f"not one the real-install tier could select anyway")
                errors += 1
            elif flag in selected:
                fail(f"{where}: ci_scope excludes it from CI, but "
                     f".github/workflows/real-install.yml selects {flag}; "
                     f"delete the exclusion rather than leaving a stale reason")
                errors += 1
            continue

        if selectable and flag not in selected:
            fail(
                f"{where}: no ./install.sh invocation in "
                f".github/workflows/real-install.yml, or in a script it runs, "
                f"passes {flag}, so no real installation ever installs or "
                f"verifies it; select it there, or record why not in the "
                f"ci_scope column ('{CI_EXCLUDED}<why>')"
            )
            errors += 1
    return errors


def check_verifier_ci(verifiers: dict[str, set[str]]) -> int:
    """Every declared verifier is run by the CI tier that can run it."""
    errors = 0
    real_install = real_install_text()
    suites = default_test_suites()
    for verifier, capabilities in sorted(verifiers.items()):
        names = ", ".join(sorted(capabilities))
        suite = MOCKED_VERIFIERS.get(verifier)
        if suite is None:
            if not mentions_path(real_install, verifier):
                fail(
                    f"{names}: verifier {verifier} is not run by "
                    f".github/workflows/real-install.yml or any script it runs, so "
                    f"no real installation ever proves it"
                )
                errors += 1
        elif suite not in suites:
            fail(f"{names}: {verifier} relies on {suite} for CI evidence, but "
                 f"scripts/test.sh does not run that suite by default")
            errors += 1
        elif not (ROOT / suite).is_file() or not mentions_path(code_text(ROOT / suite), verifier):
            fail(f"{names}: {suite} is recorded as the CI evidence for {verifier} "
                 f"but never runs it")
            errors += 1
    for verifier in sorted(set(MOCKED_VERIFIERS) - set(verifiers)):
        fail(f"MOCKED_VERIFIERS names {verifier}, which no capability declares")
        errors += 1
    return errors


def main() -> int:
    errors = 0
    try:
        rows = read_tsv(MANIFEST, FIELDS)
    except ManifestSchemaError as error:
        for message in error.messages:
            fail(message)
        return 1

    keys: set[tuple[str, str, str]] = set()
    rows_by_platform: dict[str, list[dict[str, str]]] = {}
    for line, row in enumerate(rows, 2):
        key = (row["capability"], row["platform"], row["profile"])
        if key in keys:
            fail(f"line {line}: duplicate provider ownership for {key}")
            errors += 1
        keys.add(key)
        rows_by_platform.setdefault(row["platform"], []).append(row)
        if row["platform"] not in PLATFORMS:
            fail(f"line {line}: unknown platform {row['platform']!r}")
            errors += 1
        if row["default"] not in {"auto", "enabled", "disabled"}:
            fail(f"line {line}: invalid default {row['default']!r}")
            errors += 1
        if row["status"] not in {"implemented", "unsupported"}:
            fail(f"line {line}: invalid status {row['status']!r}")
            errors += 1
        if row["status"] == "implemented":
            for column in ("provider", "verifier", "docs", "provenance"):
                if row[column] in {"", "-", "none", "unsupported"}:
                    fail(f"line {line}: implemented {key} lacks {column}")
                    errors += 1
            if not (ROOT / row["verifier"]).is_file():
                fail(f"line {line}: verifier does not exist: {row['verifier']}")
                errors += 1
            elif (
                row["capability"] not in VERIFIER_MENTION_EXEMPT
                and not verifier_mentions(ROOT / row["verifier"], row["capability"])
            ):
                fail(
                    f"line {line}: verifier {row['verifier']} never mentions "
                    f"{row['capability']}, the capability it is declared for; "
                    f"add the check, or mark the section that performs it with "
                    f"'# verifies: {row['capability']}'"
                )
                errors += 1
            for package in split(row["stow"]):
                portable = ROOT / package
                platform_package = ROOT / "platforms" / row["platform"] / "stow" / package
                if not portable.is_dir() and not platform_package.is_dir():
                    fail(f"line {line}: Stow package does not exist: {package}")
                    errors += 1
            docs_path, _, docs_anchor = row["docs"].partition("#")
            full_docs_path = ROOT / docs_path
            if not full_docs_path.is_file():
                fail(f"line {line}: documentation does not exist: {row['docs']}")
                errors += 1
            elif docs_anchor and docs_anchor not in markdown_anchors(full_docs_path):
                fail(f"line {line}: documentation anchor does not exist: {row['docs']}")
                errors += 1
        elif row["provider"] not in {"unsupported", "windows-host", "user-managed"}:
            fail(f"line {line}: unsupported {key} needs an explicit absence owner")
            errors += 1

    for platform, platform_rows in rows_by_platform.items():
        available = {row["capability"] for row in platform_rows if row["status"] == "implemented"}
        by_capability = {row["capability"]: row for row in platform_rows}
        package_owners: dict[str, str] = {}
        for row in platform_rows:
            if row["status"] != "implemented":
                continue
            for dependency in split(row["dependencies"]):
                if dependency not in available:
                    fail(f"{platform}/{row['capability']}: missing dependency provider {dependency}")
                    errors += 1
            # A conflict is a property of a pair, and common/lib/capabilities.sh
            # reads only the row it is validating. Declared on one side alone it
            # fires or not depending on which capability the selection is
            # checked from, so both rows have to say it. Naming an unsupported
            # capability is allowed -- it can never be selected, so the entry is
            # a statement of intent rather than a rule that fires.
            for conflict in split(row["conflicts"]):
                other = by_capability.get(conflict)
                if other is None:
                    fail(f"{platform}/{row['capability']}: conflicts with {conflict}, "
                         f"which has no row on {platform}")
                    errors += 1
                elif other["status"] == "implemented" and \
                        row["capability"] not in split(other["conflicts"]):
                    fail(f"{platform}: {row['capability']} conflicts with {conflict}, "
                         f"but {conflict} does not conflict with {row['capability']}")
                    errors += 1
            for package in split(row["packages"]):
                previous = package_owners.get(package)
                shared = CO_OWNED_PACKAGES.get(package, set())
                if previous and previous != row["capability"] and not (
                    {previous, row["capability"]} <= shared
                ):
                    fail(f"{platform}: package {package!r} owned by both {previous} and {row['capability']}")
                    errors += 1
                package_owners[package] = row["capability"]

    if PLATFORMS - set(rows_by_platform):
        fail(f"platforms missing from manifest: {', '.join(sorted(PLATFORMS - set(rows_by_platform)))}")
        errors += 1

    errors += check_option_manifest(rows)
    errors += check_installer_packages(rows)
    errors += check_stow_ownership(rows)
    verifiers = declared_verifiers(rows)
    errors += check_verifier_components(rows)
    errors += check_verifier_package_arrays(verifiers)
    errors += check_verifier_library(verifiers)
    errors += check_verifier_ci(verifiers)
    errors += check_capability_ci_selection(rows)
    errors += check_state_profiles(rows)
    return 1 if errors else 0


if __name__ == "__main__":
    raise SystemExit(main())
