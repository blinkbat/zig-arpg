"""Build shareable Wanderer archives with the project's pinned Zig."""

import argparse
from datetime import datetime, timezone
import os
from pathlib import Path
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
import zipfile


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "zig-out" / "playtest"
TARGETS = {
    "windows": ("x86_64-windows-gnu",),
    "linux": ("x86_64-linux-gnu.2.31",),
    "macos": ("x86_64-macos.11.0", "aarch64-macos.11.0"),
}
NOTICES = ("LICENSE", "THIRD_PARTY_NOTICES.md", "src/assets/Balthazar-OFL.txt",
           "src/assets/SourceSans3-OFL.txt")
HIDDEN = getattr(subprocess, "CREATE_NO_WINDOW", 0)


def output(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True, creationflags=HIDDEN).strip()


def version():
    manifest = (ROOT / "build.zig.zon").read_text(encoding="utf-8")
    base = re.search(r'\.version\s*=\s*"(\d+\.\d+\.\d+)"', manifest)[1]
    commit = output("git", "rev-parse", "HEAD")[:10]
    if os.getenv("GITHUB_ACTIONS") == "true":
        number = os.environ["GITHUB_RUN_NUMBER"]
        build = f"build{number}.{os.environ['GITHUB_RUN_ATTEMPT']}"
    else:
        number = datetime.now(timezone.utc).strftime("%Y%m%d%H%M%S")
        build = f"local{number}"
        if output("git", "status", "--porcelain"):
            commit += "-dirty"
    return base, number, f"v{base}-{build}-{commit}"


def compile_game(target, linux_prefix):
    prefix = OUT / target.split(".")[0]
    args = [os.getenv("ZIG", "zig"), "build", "install", f"-Dtarget={target}",
            "-Dcpu=baseline", "-Doptimize=ReleaseFast", "-Dstrip=true", "--prefix", prefix]
    if "linux" in target:
        args.extend(["--search-prefix", linux_prefix])
    print(f"Building {target}", flush=True)
    subprocess.run(args, cwd=ROOT, creationflags=HIDDEN, check=True)
    return prefix / "bin" / ("wanderer.exe" if "windows" in target else "wanderer")


def universal_mac(binaries, dest):
    # A fat Mach-O header points to the two unchanged, 16 KiB-aligned executables.
    with dest.open("wb") as file:
        file.write(struct.pack(">II", 0xCAFEBABE, 2))
        offset = 1 << 14
        for i, (binary, expected) in enumerate(zip(binaries, (0x1000007, 0x100000C))):
            with binary.open("rb") as source:
                magic, cpu, subtype, kind = struct.unpack("<4I", source.read(16))
                if (magic, cpu, kind) != (0xFEEDFACF, expected, 2):
                    raise ValueError(f"Unexpected Mach-O executable: {binary}")
                file.seek(8 + i * 20)
                file.write(struct.pack(">5I", cpu, subtype, offset, binary.stat().st_size, 14))
                file.seek(offset)
                source.seek(0)
                shutil.copyfileobj(source, file)
                offset = (file.tell() + 16383) & ~16383
    dest.chmod(0o755)


def mac_app(app, binaries, base, number):
    contents = app / "Contents"
    (contents / "MacOS").mkdir(parents=True)
    binary = contents / "MacOS" / "Wanderer"
    universal_mac(binaries, binary)
    (contents / "Info.plist").write_bytes(plistlib.dumps({
        "CFBundleExecutable": binary.name,
        "CFBundleIdentifier": "com.blinkbat.wanderer",
        "CFBundleName": "Wanderer",
        "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": base,
        "CFBundleVersion": number,
        "LSMinimumSystemVersion": "11.0",
    }))
    if sys.platform == "darwin":
        subprocess.run(["lipo", binary, "-verify_arch", "x86_64", "arm64"], check=True)
        subprocess.run(["codesign", "--force", "--sign", "-", app], check=True)
        subprocess.run(["codesign", "--verify", "--strict", app], check=True)


def archive(folder, dest, name):
    if dest.suffix == ".gz":
        def linux_mode(entry):
            entry.mode = 0o755 if entry.isdir() or entry.name.endswith("/wanderer") else 0o644
            entry.uid = entry.gid = 0
            entry.uname = entry.gname = ""
            return entry

        with tarfile.open(dest, "w:gz") as tar:
            tar.add(folder, arcname=name, filter=linux_mode)
    else:
        with zipfile.ZipFile(dest, "w", zipfile.ZIP_DEFLATED) as package:
            for path in folder.rglob("*"):
                if path.is_file():
                    entry = zipfile.ZipInfo.from_file(path, Path(name) / path.relative_to(folder))
                    entry.create_system = 3
                    entry.compress_type = zipfile.ZIP_DEFLATED
                    executable = path.parent.name == "MacOS" or path.suffix == ".exe"
                    entry.external_attr = (0o100755 if executable else 0o100644) << 16
                    with path.open("rb") as src, package.open(entry, "w") as dst:
                        shutil.copyfileobj(src, dst)


def package(system, version_info, linux_prefix):
    base, number, label = version_info
    arch = "universal" if system == "macos" else "x86_64"
    name = f"Wanderer-{label}-{system}-{arch}"
    binaries = [compile_game(target, linux_prefix) for target in TARGETS[system]]
    with tempfile.TemporaryDirectory(dir=OUT) as tmp:
        folder = Path(tmp) / "game"
        for notice in NOTICES:
            (folder / notice).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / notice, folder / notice)
        if system == "macos":
            mac_app(folder / f"Wanderer-{label}.app", binaries, base, number)
            launch = "Open the Wanderer app. This playtest build is not notarized."
        elif system == "linux":
            binary = folder / "wanderer"
            shutil.copyfile(binaries[0], binary)
            launch = "Run ./wanderer in this folder. Requires glibc 2.31+ and X11 or XWayland."
        else:
            exe = f"Wanderer-{label}.exe"
            shutil.copyfile(binaries[0], folder / exe)
            launch = f"Open {exe}."
        (folder / "Play.txt").write_text(
            f"{name}\n\n{launch}\nRequires OpenGL 3.3. Press F1 for controls.\n"
            "Please include the build name above in bug reports.\n", encoding="utf-8")
        path = Path(tmp) / (name + (".tar.gz" if system == "linux" else ".zip"))
        archive(folder, path, name)
        final = path.replace(OUT / path.name)
    print(final, flush=True)
    if os.getenv("GITHUB_OUTPUT"):
        with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as stream:
            print(f"{system}={final.relative_to(ROOT).as_posix()}", file=stream)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("platform", choices=["all", *TARGETS], nargs="?", default="all")
    parser.add_argument("--linux-prefix", type=Path,
                        help="Linux x86_64 prefix containing include/X11 and lib/libGLX.so")
    args = parser.parse_args()
    systems = TARGETS if args.platform == "all" else [args.platform]
    if output(os.getenv("ZIG", "zig"), "version") != "0.14.1":
        parser.error("Use Zig 0.14.1")
    version_info = version()
    with tempfile.TemporaryDirectory() as tmp:
        linux = (args.linux_prefix or ROOT.parent / ".zigtoolchain" / "linux-x86_64").resolve()
        if "linux" in systems and sys.platform == "linux" and not args.linux_prefix:
            linux = Path(tmp)
            (linux / "include").mkdir()
            for name in ("GL", "KHR", "X11", "xcb"):
                (linux / "include" / name).symlink_to(Path("/usr/include") / name)
            (linux / "lib").symlink_to("/usr/lib/x86_64-linux-gnu")
        if "linux" in systems and not (linux / "lib/libGLX.so").is_file():
            parser.error("Install the Linux build dependencies or use --linux-prefix. See docs/VERIFY.md.")
        for system in systems:
            package(system, version_info, linux)


if __name__ == "__main__":
    main()
