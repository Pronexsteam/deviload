#!/usr/bin/env python3
"""Writes DevilMusic/Licenses/license-rust-crates.txt: the Rust crates linked into the iPhone core, with the licence each
one names and its licence texts, as they stand in the crates' own packages. Run it after Cargo.lock changes:

    python3 mobile/ios/scripts/crate-licenses.py

Needs cargo with the crates fetched. Where a crate offers a choice with MIT in it, its MIT text is the one used.
"""

import json
import pathlib
import subprocess

ios = pathlib.Path(__file__).resolve().parent.parent
core = ios.parent / "core"
target = ios / "DevilMusic" / "Licenses" / "license-rust-crates.txt"
PLATFORM = "aarch64-apple-ios"


def cargo(*arguments):
    return subprocess.run(["cargo", *arguments], cwd=core, check=True, capture_output=True, encoding="utf-8").stdout


def texts(package, siblings):
    """The licence files of a crate: all of them, or only the MIT ones when MIT is one of the choices."""
    folder = pathlib.Path(package["manifest_path"]).parent
    files = sorted(f for f in folder.iterdir() if f.is_file() and f.name.upper().startswith(("LICENSE", "LICENCE", "COPYING", "UNLICENSE")))
    expression = package["license"] or ""
    choice = " AND " not in expression and (" OR " in expression or "/" in expression)
    if choice:
        preferred = "MIT" if "MIT" in expression else "BOOST" if "BSL-1.0" in expression else ""
        chosen = [f for f in files if preferred and preferred in f.name.upper()]
        files = chosen or files
    files += sorted(folder.glob("third_party/*/LICENSE")) + sorted(folder.glob("src/polyfill/*/LICENSE-MIT"))
    if files:
        return [f.read_text(encoding="utf-8").strip() for f in files]
    # Some crates of one repository keep the text in only one of the packages.
    for other in siblings:
        if other["repository"] == package["repository"] and other["license"] == package["license"] and other["name"] != package["name"]:
            found = texts(other, [])
            if found:
                return found
    return []


metadata = json.loads(cargo("metadata", "--format-version", "1", "--locked", "--filter-platform", PLATFORM))
packages = {(p["name"], p["version"]): p for p in metadata["packages"]}
tree = cargo("tree", "--locked", "--target", PLATFORM, "-e", "normal,no-proc-macro", "--prefix", "none", "-f", "{p}")
linked = sorted({tuple(line.split()[:2]) for line in tree.splitlines() if line.strip()})
crates = [packages[(name, version.removeprefix("v"))] for name, version in linked]
crates = [p for p in crates if p["source"]]  # the app's own crates are under Deviload's licence

lines = [f"Rust crates in the music core of Devil Music for iPhone: {len(crates)}",
         "Written by mobile/ios/scripts/crate-licenses.py from Cargo.lock and the crates' own packages.", ""]
notices = {}
for package in crates:
    label = f"{package['name']} {package['version']}"
    lines.append(f"{label}: {package['license']}")
    if package["repository"]:
        lines.append(f"  {package['repository']}")
    found = texts(package, crates)
    if not found and package["license"] != "MPL-2.0":
        raise SystemExit(f"No licence text for {label}")
    for text in found:
        key = " ".join(text.split())
        notices.setdefault(key, (text, []))[1].append(label)
lines += ["", "The crates under MPL-2.0 (uniffi and its parts) are used unchanged. Their source is at the address above, and the",
          "text of the Mozilla Public License 2.0 is on its own page of this list.", "",
          "The Rust standard library is linked too: MIT OR Apache-2.0", "  https://github.com/rust-lang/rust", ""]
for text, users in notices.values():
    lines += ["-" * 60, ", ".join(users), "", text.replace("\r\n", "\n"), ""]
target.parent.mkdir(exist_ok=True)
target.write_text("\n".join(lines), encoding="utf-8", newline="\n")
print(f"{len(crates)} crates, {len(notices)} licence texts, {target.stat().st_size} bytes")
