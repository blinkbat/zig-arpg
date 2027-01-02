import os
from pathlib import Path
import plistlib
import struct
import tarfile
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import playtest


class Playtest(unittest.TestCase):
    def test_build_labels(self):
        with patch.object(playtest, "output", return_value="0123456789abcdef"):
            with patch.dict(os.environ, GITHUB_ACTIONS="true", GITHUB_RUN_NUMBER="42", GITHUB_RUN_ATTEMPT="2"):
                base, number, label = playtest.version()
                self.assertEqual(number, "42")
                self.assertEqual(label, f"v{base}-build42.2-0123456789")
            with patch.dict(os.environ, GITHUB_ACTIONS="false"):
                self.assertRegex(playtest.version()[2], r"-local\d{14}-0123456789-dirty$")

    def test_archives(self):
        with tempfile.TemporaryDirectory(dir=playtest.ROOT) as tmp:
            folder = Path(tmp)
            outputs = folder / "outputs"

            def binary(target, prefix):
                path = folder / target
                cpu = playtest.MACHO_CPU[playtest.arch(target)]
                path.write_bytes(struct.pack("<4I", playtest.MACHO_MAGIC, cpu, 0, playtest.MACHO_EXECUTE) + target.encode())
                return path

            label = "v1.2.3-build42.2-0123456789"
            with patch.object(playtest, "OUT", folder), patch.object(playtest, "compile_game", binary), \
                    patch.dict(os.environ, GITHUB_OUTPUT=str(outputs)), patch.object(playtest.sys, "platform", "win32"):
                for system in playtest.TARGETS:
                    playtest.package(system, ("1.2.3", "42", label), None)

            files = dict(line.split("=", 1) for line in outputs.read_text(encoding="utf-8").splitlines())
            self.assertEqual(files.keys(), playtest.TARGETS.keys())
            for system, filename in files.items():
                path = playtest.ROOT / filename
                self.assertTrue(path.name.startswith(f"Reverie-{label}-{system}-"))
                root = path.name.split(".tar.gz")[0].removesuffix(".zip")
                expected = {f"{root}/{file}" for file in (*playtest.NOTICES, "Play.txt")}
                if system == "linux":
                    with tarfile.open(path) as tar:
                        self.assertEqual({m.name for m in tar if m.isfile()}, expected | {f"{root}/reverie"})
                        self.assertTrue(tar.getmember(f"{root}/reverie").mode & 0o111)
                        self.assertIn(b"Run ./reverie ", tar.extractfile(f"{root}/Play.txt").read())
                    continue
                with zipfile.ZipFile(path) as package:
                    self.assertIsNone(package.testzip())
                    if system == "windows":
                        self.assertEqual(set(package.namelist()), expected | {f"{root}/Reverie-{label}.exe"})
                        continue
                    app = f"{root}/Reverie-{label}.app/Contents"
                    plist = plistlib.loads(package.read(f"{app}/Info.plist"))
                    self.assertEqual(plist["CFBundleName"], "Reverie")
                    self.assertEqual(plist["CFBundleExecutable"], "Reverie")
                    self.assertEqual(plist["CFBundleIdentifier"], "com.blinkbat.reverie")
                    exe = f"{app}/MacOS/{plist['CFBundleExecutable']}"
                    self.assertEqual(set(package.namelist()), expected | {exe, f"{app}/Info.plist"})
                    self.assertTrue((package.getinfo(exe).external_attr >> 16) & 0o111)
                    data = package.read(exe)
                    targets = playtest.TARGETS["macos"]
                    self.assertEqual(struct.unpack_from(">II", data), (playtest.FAT_MAGIC, len(targets)))
                    for i, target in enumerate(targets):
                        cpu, _, start, size, align = struct.unpack_from(">5I", data, 8 + 20 * i)
                        self.assertEqual(cpu, playtest.MACHO_CPU[playtest.arch(target)])
                        self.assertEqual(start % (1 << align), 0)
                        self.assertEqual(data[start:start + size], (folder / target).read_bytes())


if __name__ == "__main__":
    unittest.main()
