import os
from pathlib import Path
import stat
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import build_cache


class BuildCache(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.objects = self.root / ".zig-cache" / "o"

    def old(self, name, *outputs):
        folder = self.objects / name
        folder.mkdir(parents=True)
        for output in outputs:
            path = folder / output
            path.write_bytes(b"test")
            os.utime(path, (1, 1))
        os.utime(folder, (1, 1))
        return folder

    def test_only_old_known_outputs(self):
        stale = self.old("a" * 32, "test.exe", "test.pdb", "test.exe.obj")
        keep = [
            self.old("b" * 32, "test.exe", "saved.world"),
            self.old("c" * 32, "test.exe", "test.pdb"),
            self.old("d" * 32, "build.exe"),
            self.old("watch", "reverie.exe"),
            self.old("e" * 32, "reverie.exe"),
        ]
        (keep[1] / "test.pdb").touch()
        os.link(keep[-1] / "reverie.exe", self.root / "kept.exe")
        self.assertEqual(build_cache.clean(self.root), (1, 12))
        self.assertEqual(build_cache.clean(self.root, True, [stale.name]), (0, 0))
        self.assertTrue(stale.exists())
        self.assertEqual(build_cache.clean(self.root, True), (1, 12))
        self.assertFalse(stale.exists())
        self.assertTrue(all(p.exists() for p in keep))
        self.assertEqual(build_cache.clean(self.root), (0, 0))

    def test_game_outputs_before_and_after_rename(self):
        self.old("a" * 32, "wanderer.exe", "wanderer.pdb")
        self.old("b" * 32, "reverie.exe", "reverie.pdb")
        self.assertEqual(build_cache.clean(self.root, True), (2, 16))

    def manifest(self, name, source):
        path = self.root / ".zig-cache" / "h" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(f"0\n4 1 1 {'a' * 32} 0 {source}\n4 1 1 {'b' * 32} 1 std\\std.zig\n")
        return path

    def test_prune_forgets_game_builds_only(self):
        game = [self.manifest("a.txt", "src\\main.zig"), self.manifest("b.txt", "src/main.zig")]
        other = self.manifest("c.txt", "src\\domain.zig")
        build_cache.clean(self.root)
        self.assertTrue(all(p.exists() for p in game))
        build_cache.clean(self.root, True)
        self.assertFalse(any(p.exists() for p in game))
        self.assertTrue(other.exists())

    def test_locked_manifest_keeps_outputs(self):
        folder = self.old("a" * 32, "test.exe")
        self.manifest("a.txt", "src\\main.zig")
        with patch.object(Path, "read_bytes", side_effect=PermissionError), self.assertRaises(PermissionError):
            build_cache.clean(self.root, True)
        self.assertTrue((folder / "test.exe").exists())

    def test_redirected_cache(self):
        self.objects.mkdir(parents=True)
        junction = SimpleNamespace(st_mode=stat.S_IFDIR, st_file_attributes=stat.FILE_ATTRIBUTE_REPARSE_POINT)
        self.assertTrue(build_cache.redirected(junction))
        self.assertTrue(build_cache.redirected(SimpleNamespace(st_mode=stat.S_IFLNK)))
        with patch.object(Path, "lstat", return_value=junction), self.assertRaises(ValueError):
            build_cache.clean(self.root, True)

    def test_locked_executable_protects_its_siblings(self):
        folder = self.old("f" * 32, "test.exe", "test.exe.obj", "test.pdb")
        with patch.object(Path, "unlink", side_effect=PermissionError) as unlink, patch("sys.stderr"):
            self.assertEqual(build_cache.clean(self.root, True), (0, 0))
            unlink.assert_called_once()
        self.assertEqual(len(list(folder.iterdir())), 3)

    def test_late_lock_counts_only_removed_bytes(self):
        folder = self.old("a" * 32, "test.exe", "test.pdb")
        unlink = Path.unlink

        def locked_symbols(path):
            if path.suffix == ".pdb":
                raise PermissionError
            unlink(path)

        with patch.object(Path, "unlink", locked_symbols), patch("sys.stderr"):
            self.assertEqual(build_cache.clean(self.root, True), (0, 4))
        self.assertEqual(list(folder.iterdir()), [folder / "test.pdb"])
