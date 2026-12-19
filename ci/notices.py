"""Create deterministic notices from the locked dependency graph for this target."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys

NOTICE = re.compile(r"^(?:LICEN[CS]ES?|COPYRIGHT|COPYING|NOTICE|UNLICENSE)(?:$|[._-])", re.I)


def texts(package):
    base = Path(package["manifest_path"]).parent.resolve()
    paths = [p for p in base.iterdir() if NOTICE.match(p.name)]
    if package["license_file"]:
        paths.append(Path(package["license_file"]))
    for path in paths.copy():
        if path.is_dir() and not path.is_symlink():
            paths.extend(path.glob("*"))
    for path in sorted(set(paths)):
        if (path.is_symlink() or not path.is_file() or base not in path.resolve().parents
                or path.suffix.lower() in (".png", ".jpg", ".svg", ".pdf")):
            continue
        content = path.read_text(encoding="utf-8", errors="replace").strip()
        if content and "\0" not in content:
            yield content


def notices(manifest):
    # Never include local path dependencies, registry cache locations or build paths.
    metadata = ["cargo", "metadata", "--locked", "--format-version", "1",
                "--manifest-path", str(manifest)]
    host = next(line.split(": ", 1)[1] for line in
                subprocess.check_output(["rustc", "-vV"]).decode().splitlines()
                if line.startswith("host: "))
    target = os.environ.get("TARGET") or host
    targets = [target]
    if target.endswith("-apple-darwin") and manifest.parent.name == "core":
        targets = ["aarch64-apple-darwin", "x86_64-apple-darwin"]
    for platform in targets:
        metadata.extend(["--filter-platform", platform])
    graph = json.loads(subprocess.check_output(metadata))
    deps = sorted([p for p in graph["packages"] if p["source"]],
                  key=lambda p: (p["name"].lower(), p["version"]))
    if not deps:
        raise ValueError("No third-party dependencies in Cargo graph")

    # Several workspaces ship the common LICENSE with only their primary crate.
    shared = {}
    by_id = {}
    for pkg in deps:
        docs = list(texts(pkg))
        by_id[pkg["id"]] = docs
        if docs and pkg["repository"] and pkg["license"]:
            shared.setdefault((pkg["repository"], pkg["license"]), docs)

    lines = ["TokenDragon — Third-party notices / 第三方声明", "",
             "Rust dependencies (including build tools). Terms apply to their respective components.",
             "Crate source archives: https://crates.io/crates/<name>/<version>",
             "License identifiers: https://spdx.org/licenses/",
             "MPL-covered source files are available in the linked versioned source archives.",
             "Mozilla Public License 2.0: https://www.mozilla.org/MPL/2.0/", ""]
    body = {}
    for pkg in deps:
        name, version = pkg["name"], pkg["version"]
        docs = by_id[pkg["id"]] or shared.get((pkg["repository"], pkg["license"]), [])
        refs = [body.setdefault(t, len(body) + 1) for t in docs]
        ids = ", ".join(f"[{i}]" for i in sorted(set(refs)))
        source = f"https://crates.io/crates/{name}/{version}"
        lines.append(f"{name} {version} | {pkg['license'] or 'See license file'} | {source} {ids}")
        if not docs:
            print(f"Check upstream license reference: {name} {version}", file=sys.stderr)

    for text, number in body.items():
        lines.extend(["", f"----- [{number}] -----", text])
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    destination = Path(sys.argv[2])
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(notices(Path(sys.argv[1]).resolve()).encode("utf-8"))
