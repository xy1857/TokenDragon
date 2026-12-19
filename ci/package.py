"""Validate the actual installation, never just an executable in target/release."""
import os
from pathlib import Path
import platform
import shutil
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory
import time

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "dist"
MAC = OUT / "TokenDragon-macOS-Universal.dmg"


def run(*args, timeout=120, **kwargs):
    print("+", *args, flush=True)
    subprocess.run(args, check=True, timeout=timeout, **kwargs)


def check_license(resources):
    expected = (ROOT / "LICENSE").read_bytes()
    if not expected or not any(f.read_bytes() == expected for f in resources.rglob("LICENSE.txt")):
        raise ValueError(f"Missing or altered TokenDragon license in {resources}")
    if not any(b"https://crates.io/crates/" in f.read_bytes() for f in resources.rglob("THIRD-PARTY.txt")):
        raise ValueError(f"Missing dependency notices in {resources}")
    bridge = (ROOT / "Scripts/meter_bridge.py").read_bytes()
    if not any(f.read_bytes() == bridge for f in resources.rglob("meter_bridge.py")):
        raise ValueError(f"Missing or altered optional status-line script in {resources}")


def mac(arch, temp):
    # The Intel job receives the exact image built on Apple Silicon.
    if arch == "arm64":
        image = temp / "image"
        image.mkdir()
        run("ditto", ROOT / "TokenDragon.app", image / "TokenDragon.app")
        (image / "Applications").symlink_to("/Applications")
        shutil.copyfile(ROOT / "LICENSE", image / "LICENSE.txt")
        run("hdiutil", "create", "-ov", "-format", "UDZO", "-volname", "TokenDragon",
            "-fs", "HFS+", "-srcfolder", image, MAC)
    run("hdiutil", "verify", MAC)
    mount = temp / "mounted"
    mount.mkdir()
    run("hdiutil", "attach", "-readonly", "-nobrowse", "-mountpoint", mount, MAC)
    try:
        app = temp / "TokenDragon.app"
        run("ditto", mount / "TokenDragon.app", app)
    finally:
        run("hdiutil", "detach", mount)
    binary = app / "Contents/MacOS/TokenDragon"
    for cpu in ["arm64", "x86_64"]:
        run("lipo", binary, "-verify_arch", cpu)
    run("codesign", "--verify", "--deep", "--strict", "--verbose=2", app)
    check_license(app / "Contents/Resources")
    run(binary, "--self-test", cwd=temp)


def windows(installer, arch, temp):
    folder = temp / "installed"
    # NSIS requires /D to come last, with no quotes around the destination.
    subprocess.run(f'"{installer}" /S /D={folder}', check=True, timeout=240)
    binary = folder / "tokendragon.exe"
    # NSIS may itself be x86 even for ARM. Check the installed PE, not the installer.
    with binary.open("rb") as f:
        f.seek(0x3C)
        f.seek(struct.unpack("<I", f.read(4))[0])
        if f.read(4) != b"PE\0\0" or struct.unpack("<H", f.read(2))[0] != {
            "x64": 0x8664, "arm64": 0xAA64
        }[arch]:
            raise ValueError("Installed application has wrong PE machine type")
    check_license(folder)
    run(binary, "--self-test", cwd=temp)
    run(folder / "uninstall.exe", "/S", cwd=temp)
    for _ in range(60):
        if not binary.exists():
            return
        time.sleep(1)
    raise RuntimeError("NSIS uninstall did not remove the application")


def linux(appimage, arch, temp):
    appimage.chmod(0o755)
    run(appimage, "--appimage-extract", cwd=temp, stdout=subprocess.DEVNULL)
    extracted = temp / "squashfs-root"
    binary = extracted / "usr/bin/tokendragon"
    with binary.open("rb") as f:
        header = f.read(20)
        if header[:6] != b"\x7fELF\x02\x01" or int.from_bytes(header[18:], "little") != {
            "x64": 62, "arm64": 183
        }[arch]:
            raise ValueError("AppImage has wrong ELF architecture")
    check_license(extracted / "usr")
    # Exercise AppRun via the public package entry point, even on hosts without FUSE.
    run("xvfb-run", "-a", appimage, "--appimage-extract-and-run", "--self-test", cwd=temp)


def main(fmt, arch, target=None):
    machine = {"x64": "x64", "amd64": "x64", "x86_64": "x64", "arm64": "arm64", "aarch64": "arm64"}
    host = os.environ.get("RUNNER_ARCH", platform.machine())
    if machine.get(host.lower()) != arch:
        raise RuntimeError(f"Expected native {arch} runner, found {host}")
    OUT.mkdir(exist_ok=True)
    with TemporaryDirectory() as tmp:
        temp = Path(tmp)
        if fmt == "mac":
            mac(arch, temp)
            return
        name, extension, test = {
            "nsis": ("Windows", "exe", windows), "appimage": ("Linux", "AppImage", linux)
        }[fmt]
        bundle = ROOT / "desktop/src-tauri/target" / target / "release/bundle" / fmt
        candidates = list(bundle.glob(f"*.{extension}"))
        if len(candidates) != 1:
            raise RuntimeError(f"Expected one installer under {bundle}, found {candidates}")
        package = OUT / f"TokenDragon-{name}-{arch}.{extension}"
        shutil.copy2(candidates[0], package)
        test(package, arch, temp)


if __name__ == "__main__":
    main(*sys.argv[1:])
