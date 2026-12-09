#!/usr/bin/env python3
"""Start a manual acceptance record with what this machine can say about itself.

A record's **Record** table is mostly facts a shell can read: the commit, the
date, the hardware model, firmware, operating system and kernel, the desktop
versions, and the options the last successful installation used. Copying them
by hand is where a short SHA, a wrong date or a forgotten option slips in, so
this reads them and prints a record built from `template.md`, with the named
checklist's results table already in **Results**.

It fills in only what it read, and only from sources that carry no identity.
On macOS that is `sw_vers`, the model name, model identifier, chip and system
firmware lines of `system_profiler SPHardwareDataType` (never its serial
number, hardware UUID or provisioning UDID), and `aerospace --version`. On
Linux it is `/etc/os-release`, `uname -r`, and the DMI vendor, product, board
and BIOS version files any user may read (never `product_serial` or
`product_uuid`, which need root for a reason), with `plasmashell --version`
and `sway --version`. The installer command and selected options are the
`rerun` and `selection` lines of the installation state `./doctor` reads. It
never reads the hostname, an account name, a network or anything about
Tailscale. The result then goes through the same personal-data check the lint
gate applies to records, and nothing is printed if any line fails it.

Every outcome is left blank and the **Commands**, **Peripherals** and **Known
exclusions** placeholders are left in place: those are for the person at the
machine. The lint gate fails the record until every item has an outcome, so an
unfinished record cannot be committed by accident.

The record goes to standard output; where to save it, and anything about the
checkout that makes it unfit to be the tested commit (uncommitted changes, an
installed revision that is not `HEAD`, an installation that did not finish),
go to standard error.

Usage:
    scripts/new-acceptance-record.py CHECKLIST [--checkout DIR]

CHECKLIST is a checklist file name in docs/testing/manual-acceptance/, such as
macos.md or fedora-asus.md. --checkout names the checkout the machine was
installed from, when it is not the one this script is in; the checklist and
template always come from this script's own tree, where the record will be
committed. The environment overrides XDG_STATE_HOME, DMI_ROOT and
OS_RELEASE_FILE are honoured, as they are by the installers.
"""

from __future__ import annotations

import argparse
import datetime
import importlib.util
import os
import pathlib
import re
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]


def load_validator():
    # Importing it must not leave a __pycache__ behind: that would make the
    # tested checkout look modified to the clean-tree check below.
    sys.dont_write_bytecode = True
    path = ROOT / "scripts" / "validate-acceptance-records.py"
    spec = importlib.util.spec_from_file_location("validate_acceptance_records", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


records = load_validator()
ACCEPTANCE = ROOT / records.ACCEPTANCE_DIR

# The kernel each checklist's machine runs, as `uname -s` names it. A checklist
# not listed here is filled in by hand; windows-host.md is one, because its
# machine has no POSIX shell to run this from.
CHECKLIST_KERNELS = {"macos.md": "Darwin", "fedora-asus.md": "Linux"}


def run(*command: str) -> str | None:
    """The command's standard output, stripped, or None if it cannot answer."""
    if shutil.which(command[0]) is None:
        return None
    try:
        result = subprocess.run(command, capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired):
        return None
    if result.returncode != 0:
        return None
    return result.stdout.strip() or None


def read_text(path: pathlib.Path) -> str | None:
    try:
        return path.read_text(encoding="utf-8", errors="replace").strip() or None
    except OSError:
        return None


def read_conf(path: pathlib.Path) -> dict[str, str]:
    """A key=value file such as install.conf, without evaluating it."""
    values: dict[str, str] = {}
    text = read_text(path) or ""
    for line in text.splitlines():
        key, separator, value = line.partition("=")
        if separator and re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", key):
            values[key] = value.strip().strip('"')
    return values


def joined(*parts: str | None, separator: str = " ") -> str | None:
    present = [part for part in parts if part]
    return separator.join(present) if present else None


# --- What the machine says about itself -----------------------------------


def macos_facts() -> dict[str, str | None]:
    hardware: dict[str, str] = {}
    # Only these keys are read. The same report prints the serial number, the
    # hardware UUID and the provisioning UDID, which must never reach a record.
    wanted = {"Model Name", "Model Identifier", "Chip", "System Firmware Version"}
    for line in (run("system_profiler", "SPHardwareDataType") or "").splitlines():
        key, separator, value = line.strip().partition(":")
        if separator and key in wanted:
            hardware[key] = value.strip()
    model = hardware.get("Model Name")
    if model and hardware.get("Model Identifier"):
        model = f"{model} ({hardware['Model Identifier']})"
    aerospace = run("aerospace", "--version")
    if aerospace:
        match = re.search(r"version:?\s+(\S+)", aerospace.splitlines()[0])
        aerospace = f"AeroSpace {match.group(1)}" if match else None
    return {
        "Hardware": joined(model, hardware.get("Chip"), separator=", "),
        "Firmware": joined("System firmware", hardware.get("System Firmware Version"))
        if hardware.get("System Firmware Version") else None,
        "Operating system": joined(
            run("sw_vers", "-productName"),
            run("sw_vers", "-productVersion"),
            f"({build})" if (build := run("sw_vers", "-buildVersion")) else None,
        ),
        "Kernel version": None,
        "Desktop versions": aerospace,
    }


def linux_facts() -> dict[str, str | None]:
    dmi = pathlib.Path(os.environ.get("DMI_ROOT", "/sys/class/dmi/id"))
    # Only these files are read; product_serial, board_serial and product_uuid
    # identify the one machine and stay out of a record.
    vendor = read_text(dmi / "sys_vendor")
    product = read_text(dmi / "product_name")
    board = read_text(dmi / "board_name")
    bios = read_text(dmi / "bios_version")
    release = read_conf(pathlib.Path(os.environ.get("OS_RELEASE_FILE", "/etc/os-release")))
    desktops = []
    plasma = run("plasmashell", "--version")
    if plasma:
        desktops.append(f"Plasma {plasma.split()[-1]}")
    sway = run("sway", "--version")
    if sway:
        match = re.search(r"version\s+(\S+)", sway)
        if match:
            desktops.append(f"Sway {match.group(1)}")
    return {
        "Hardware": joined(vendor, product, f"(board {board})" if board else None),
        "Firmware": f"BIOS {bios}" if bios else None,
        "Operating system": release.get("PRETTY_NAME"),
        "Kernel version": run("uname", "-r"),
        "Desktop versions": ", ".join(desktops) or None,
    }


def checkout_facts(checkout: pathlib.Path, warnings: list[str]) -> dict[str, str | None]:
    commit = run("git", "-C", str(checkout), "rev-parse", "HEAD")
    status = run("git", "-C", str(checkout), "status", "--porcelain")
    if commit is None:
        warnings.append(f"{checkout} is not a Git checkout; fill in Commit by hand")
    if status:
        warnings.append(
            "the checkout has uncommitted changes, so it is not exactly the commit "
            "named; the README asks for a clean tree, or say so in Known exclusions"
        )

    state_home = os.environ.get("XDG_STATE_HOME") or str(pathlib.Path.home() / ".local" / "state")
    state = read_conf(pathlib.Path(state_home) / "dotfiles" / "install.conf")
    if not state:
        warnings.append("no installation state was found; fill in the installer command and options by hand")
    else:
        if state.get("status") != "installed":
            warnings.append(f"the last installation's status is {state.get('status') or 'unknown'}, not installed")
        if commit and state.get("revision") and state["revision"] != commit:
            warnings.append(
                f"the installed revision is {state['revision']}, not HEAD; the record must "
                "name the installed commit, so test that checkout or install HEAD first"
            )
    return {
        "Commit": f"`{commit}`" if commit else None,
        # What --rerun would replay. When the machine was installed with a
        # command line spelled differently, the person writes that one instead.
        "Installer command": f"`{state['rerun']}`" if state.get("rerun") else None,
        "Selected options": state.get("selection"),
    }


# --- Building the record --------------------------------------------------


def checklist_rows(checklist: pathlib.Path) -> list[str]:
    problems = records.Problems()
    result = records.read_checklist(checklist, problems)
    if result is None:
        raise SystemExit("\n".join(problems) or f"{checklist} is not a valid checklist")
    _prefix, ids, _applies = result
    return [f"| {item} | | |" for item in ids]


def checklist_title(checklist: pathlib.Path) -> str:
    for line in checklist.read_text(encoding="utf-8").splitlines():
        if line.startswith("# "):
            return re.sub(r"\s+checklist$", "", line[2:].strip(), flags=re.IGNORECASE)
    return checklist.stem


def render(checklist: pathlib.Path, values: dict[str, str | None], date: str) -> list[str]:
    """template.md with its guidance removed and the known values filled in."""
    template = (ACCEPTANCE / "template.md").read_text(encoding="utf-8").splitlines()
    out: list[str] = []
    # A paragraph addressed to whoever fills the template in is dropped: the
    # one after the title, and every *Guidance* paragraph. `dropping` is "next"
    # until the paragraph starts and "in" until the blank line that ends it.
    dropping = None
    section = None
    for index, line in enumerate(template):
        if index == 0:
            out.append(f"# Manual acceptance record: {checklist_title(checklist)}, {date}")
            dropping = "next"
            continue
        if line.startswith("*Guidance:*"):
            dropping = "in"
            continue
        if dropping == "next":
            if line.strip():
                dropping = "in"
            else:
                out.append(line)
            continue
        if dropping == "in":
            if not line.strip():
                dropping = None
            continue
        heading = records.SECTION.match(line)
        if heading:
            section = heading.group("title")
        cells = records.table_cells(line)
        if section == "Record" and cells and len(cells) == 2 and cells[0] in values:
            value = values[cells[0]]
            if cells[0] == "Kernel version" and value is None and sys_kernel() == "Darwin":
                continue  # The template says to leave it out on macOS.
            if value:
                line = f"| {cells[0]} | {value} |"
        out.append(line)
        if section == "Results" and cells and records.is_separator(cells):
            out.extend(checklist_rows(checklist))
    while out and not out[-1].strip():
        out.pop()
    return out


def sys_kernel() -> str:
    return run("uname", "-s") or ""


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("checklist", help="checklist file name, such as macos.md")
    parser.add_argument("--checkout", type=pathlib.Path, default=ROOT)
    arguments = parser.parse_args()

    name = arguments.checklist if arguments.checklist.endswith(".md") else f"{arguments.checklist}.md"
    checklist = ACCEPTANCE / name
    if name in records.NOT_CHECKLISTS or not checklist.is_file():
        known = sorted(p.name for p in ACCEPTANCE.glob("*.md") if p.name not in records.NOT_CHECKLISTS)
        print(f"{name} is not a checklist (known: {', '.join(known)})", file=sys.stderr)
        return 2
    kernel = sys_kernel()
    expected = CHECKLIST_KERNELS.get(name)
    if expected is None:
        print(f"{name} is filled in by hand: its machine has no shell this can read", file=sys.stderr)
        return 2
    if kernel != expected:
        print(f"{name} describes a {expected} machine, but this one runs {kernel or 'an unknown kernel'}", file=sys.stderr)
        return 2

    warnings: list[str] = []
    date = datetime.date.today().isoformat()
    values: dict[str, str | None] = {
        "Checklist": f"`{name}`",
        "Date": f"`{date}`",
        **(macos_facts() if kernel == "Darwin" else linux_facts()),
        **checkout_facts(arguments.checkout.resolve(), warnings),
    }
    lines = render(checklist, values, date)

    problems = records.Problems()
    records.check_privacy(pathlib.Path("<record>"), lines, problems)
    if problems:
        for problem in problems:
            print(problem, file=sys.stderr)
        print("Nothing was printed: a value read from this machine looks like personal data.", file=sys.stderr)
        return 1

    print("\n".join(lines))
    commit = (values["Commit"] or "").strip("`")
    target = records.ACCEPTANCE_DIR / records.RECORDS / f"{date}-{checklist.stem}-{commit[:7] or '<short-sha>'}.md"
    for warning in warnings:
        print(f"WARNING: {warning}", file=sys.stderr)
    print(f"Save this as {target}, then fill in every outcome, Commands, Peripherals and Known exclusions.", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
