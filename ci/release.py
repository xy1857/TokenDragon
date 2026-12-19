"""Assemble a fixed set of packages and publish it as a single GitHub prerelease."""
import hashlib
import http.client
import json
import os
from pathlib import Path
import subprocess
import sys
import time
from urllib.error import URLError
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"
FILES = (
    "TokenDragon-Linux-arm64.AppImage",
    "TokenDragon-Linux-x64.AppImage",
    "TokenDragon-Windows-arm64.exe",
    "TokenDragon-Windows-x64.exe",
    "TokenDragon-macOS-Universal.dmg",
)
MANIFEST = "SHA256SUMS"
TAG = os.environ.get("PREVIEW_TAG")
REPO = "xy1857/TokenDragon"


def require(ok, reason):
    if not ok:
        raise RuntimeError(reason)


def digest(stream):
    sha = hashlib.sha256()
    size = 0
    while chunk := stream.read(1024 * 1024):
        sha.update(chunk)
        size += len(chunk)
    return size, sha.hexdigest()


def local_files(prepare):
    version = json.loads((ROOT / "desktop/src-tauri/tauri.conf.json").read_text())["version"]
    require(TAG == f"v{version}" and "-preview." in TAG, "Unexpected tag or app version")
    names = {p.name for p in DIST.iterdir()}
    require(names - {MANIFEST} == set(FILES), f"Incomplete or extra artifacts: {names}")
    # Check every byte before upload. Never flatten arbitrary filenames from artifacts.
    values = {}
    for name in FILES:
        path = DIST / name
        require(path.is_file() and not path.is_symlink(), name)
        with path.open("rb") as f:
            size, sha = digest(f)
        require(size > 0, f"Empty file: {name}")
        print(f"{name}  {size} bytes  SHA-256 {sha}", flush=True)
        values[name] = (size, sha)
    content = "".join(f"{sha}  {name}\n" for name, (_, sha) in values.items()).encode("ascii")
    path = DIST / MANIFEST
    require(not path.is_symlink(), MANIFEST)
    if prepare:
        path.write_bytes(content)
    require(path.read_bytes() == content, "Manifest differs from the five verified packages")
    values[MANIFEST] = (len(content), hashlib.sha256(content).hexdigest())
    return values


def api(method, suffix, data=None):
    args = ["gh", "api", "--method", method, f"repos/{REPO}/{suffix}"]
    if data is not None:
        args += ["--input", "-"]
    return json.loads(subprocess.check_output(args, input=json.dumps(data).encode() if data else None))


def upload(release_id, name, size):
    # Fixed upload host and no redirects. A failed transfer can be resumed by
    # re-running only the publish job, which always re-reads the draft first.
    host = http.client.HTTPSConnection("uploads.github.com", timeout=180)
    try:
        with (DIST / name).open("rb") as f:
            host.request("POST", f"/repos/{REPO}/releases/{release_id}/assets?name={name}", f,
                         {"Authorization": "Bearer " + os.environ["GH_TOKEN"],
                          "User-Agent": "TokenDragon-CI", "Content-Length": str(size),
                          "Content-Type": "application/octet-stream"})
            response = host.getresponse()
            require(response.status == 201, f"Upload of {name} returned HTTP {response.status}")
            response.read()
    finally:
        host.close()


def matches(asset, value):
    size, sha = value
    return (asset["state"] == "uploaded" and asset["size"] == size
            and asset.get("digest") == f"sha256:{sha}")


def check_assets(release, values):
    assets = {a["name"]: a for a in release["assets"]}
    return (len(release["assets"]) == len(values) and set(assets) == set(values)
            and all(matches(assets[n], v) for n, v in values.items()))


def publish(values):
    require(os.environ["GITHUB_REPOSITORY"] == REPO, "Unexpected repository")
    sha = os.environ["GITHUB_SHA"]
    # GitHub resolves both lightweight and annotated tags to the commit.
    refs = api("GET", f"git/matching-refs/tags/{TAG}")
    if any(r["ref"] == f"refs/tags/{TAG}" for r in refs):
        require(api("GET", f"commits/{TAG}")["sha"] == sha, "Tag points to another commit")
    marker = f"<!-- tokendragon-preview:{sha} -->"
    notes = (ROOT / "RELEASE.md").read_text().strip()
    require(notes, "Missing release notes")
    body = f"{notes}\n\n{marker}"
    matches_tag = [r for r in api("GET", "releases?per_page=100") if r["tag_name"] == TAG]
    require(len(matches_tag) <= 1, "Multiple releases for this tag")
    if not matches_tag:
        release = api("POST", "releases", {
            "name": f"TokenDragon {TAG}", "tag_name": TAG, "target_commitish": sha,
            "draft": True, "prerelease": True, "body": body,
        })
    else:
        release = matches_tag[0]
        require(marker in (release["body"] or "") and release["prerelease"],
                "Existing release was not staged by this commit")
        if not release["draft"]:
            require(check_assets(release, values), "Public release differs. Use a new tag.")
            print("Already published, rechecking the public downloads")
            return

    existing = {a["name"]: a for a in release["assets"]}
    require(set(existing) <= set(values), "Unexpected draft attachment")
    for name, value in values.items():
        if name in existing:
            if matches(existing[name], value):
                continue
            # Never overwrite a completed but different file.
            require(existing[name]["state"] == "starter" and existing[name]["size"] == 0,
                    f"Digest mismatch in draft: {name}. Inspect draft before retrying.")
            subprocess.run(["gh", "api", "--method", "DELETE",
                            f"repos/{REPO}/releases/assets/{existing[name]['id']}"], check=True)
        upload(release["id"], name, value[0])

    route = f"releases/{release['id']}"
    for delay in (0, 2, 5):
        time.sleep(delay)
        staged = api("GET", route)
        require(staged["draft"] and staged["tag_name"] == TAG and marker in staged["body"],
                "Draft changed during the upload")
        if check_assets(staged, values):
            break
    else:
        raise RuntimeError("Draft failed verification. No release published.")
    published = api("PATCH", route, {"draft": False, "prerelease": True, "make_latest": "false"})
    require(published["prerelease"] and not published["draft"], "Check public release state")
    print(published["html_url"])


def verify(values):
    # Run in a separate workflow step with no token, following public redirects only.
    for name, value in values.items():
        url = f"https://github.com/{REPO}/releases/download/{TAG}/{name}"
        for delay in (0, 5, 20):
            time.sleep(delay)
            try:
                with urlopen(url, timeout=120) as response:
                    actual = digest(response)
                require(actual == value, f"Public download differs: {name}")
                print(f"Verified {url} ({actual[0]} bytes)")
                break
            except (URLError, TimeoutError, http.client.IncompleteRead):
                if delay == 20:
                    raise


if __name__ == "__main__":
    mode = sys.argv[1]
    require(mode in ("prepare", "publish", "verify"), "Invalid operation")
    files = local_files(mode == "prepare")
    if mode == "publish":
        publish(files)
    elif mode == "verify":
        verify(files)
