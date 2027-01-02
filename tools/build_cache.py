"""Report or prune old Windows binaries in Reverie's local Zig cache."""

import argparse
import os
from pathlib import Path
import re
import stat
import sys
import time


ROOT = Path(__file__).resolve().parents[1]
RETENTION = 48 * 60 * 60
OUTPUTS = tuple(
    {name + suffix for suffix in (".exe", ".exe.obj", ".pdb")}
    for name in ("reverie", "wanderer", "test")
)
ROOT_SOURCE = re.compile(rb" src[/\\]main\.zig\r?$", re.MULTILINE)


def redirected(info):
    return stat.S_ISLNK(info.st_mode) or bool(
        getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT
    )


def cache_directory(root, name):
    cache = root / ".zig-cache"
    for base in (cache, cache / name):
        if not base.exists():
            return None
        if redirected(base.lstat()) or base.resolve() != base:
            raise ValueError(f"Refusing redirected cache directory {base}")
    return base


# Zig 0.14.1 trusts a manifest without checking that its output still exists.
def forget_builds(root):
    manifests = cache_directory(root, "h")
    if manifests is None:
        return
    for path in manifests.glob("*.txt"):
        if ROOT_SOURCE.search(path.read_bytes()):
            path.unlink()


def candidates(root, cutoff):
    objects = cache_directory(root, "o")
    if objects is None:
        return
    for folder in objects.iterdir():
        if not re.fullmatch("[0-9a-f]{32}", folder.name):
            continue
        info = folder.lstat()
        if redirected(info) or not stat.S_ISDIR(info.st_mode) or info.st_mtime >= cutoff:
            continue
        names = set(os.listdir(folder))
        if not names or not any(names <= allowed for allowed in OUTPUTS):
            continue
        files = [(folder / name, (folder / name).lstat()) for name in sorted(names)]
        if all(stat.S_ISREG(s.st_mode) and not redirected(s) and s.st_nlink == 1
               and s.st_mtime < cutoff for _, s in files):
            yield folder, files


def clean(root, prune=False, keep=()):
    root = root.resolve()
    count = size = 0
    if prune:
        forget_builds(root)
    for folder, files in candidates(root, time.time() - RETENTION):
        if folder.name in keep:
            continue
        if prune:
            removed = 0
            try:
                for path, info in files:
                    path.unlink()
                    removed += info.st_size
                folder.rmdir()
            except PermissionError as err:
                status = "Partially removed" if removed else "Skipped"
                print(f"{status} locked build {folder.name}: {err}", file=sys.stderr)
                continue
            finally:
                size += removed
        else:
            size += sum(info.st_size for _, info in files)
        count += 1
    return count, size


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prune", action="store_true", help="Remove listed outputs when builds are idle")
    parser.add_argument("--keep", action="append", default=[], help="Preserve a specific cache directory by hash")
    args = parser.parse_args()
    try:
        count, size = clean(ROOT, args.prune, args.keep)
    except PermissionError as err:
        sys.exit(f"Nothing pruned because a build is using the cache: {err}")
    print(f"{'Removed' if args.prune else 'Found'} {count} old builds ({size / 2**30:.2f} GiB)")
