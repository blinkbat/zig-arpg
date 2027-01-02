const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const map_items = @import("map_items.zig");
const map_names = @import("map_names.zig");
const placement = @import("placement.zig");
const builtin = @import("builtin");
const world = @import("world.zig");
const map_files = @import("map_files.zig");

const World = world.World;
const gpa = std.heap.page_allocator;
const name_capacity = map_names.name_capacity;
const bundled = map_bundle.bundled;
const validDestination = map_names.validDestination;
const shipping = map_bundle.shipping;
const Name = map_names.Name;
const field_names = placement.field_names;
const recordFields = map_format.recordFields;
const lootTag = map_items.lootTag;
const Placement = placement.Placement;
const sameLabel = map_names.sameLabel;
const parse = map_format.parse;
const app_name = map_names.app_name;
const loadBundled = map_bundle.loadBundled;
const fixtures = map_bundle.fixtures;
const Header = map_format.Header;
const Kind = placement.Kind;
const spacing = map_format.spacing;

const max_bytes = map_format.max_bytes;

pub fn isTestMap(path: []const u8) bool {
    return std.mem.startsWith(u8, std.fs.path.basename(path), map_files.fixture_prefix);
}

pub fn readFile(dir: std.fs.Dir, path: []const u8) !World {
    const data = try dir.readFileAlloc(gpa, path, max_bytes);
    defer gpa.free(data);
    return parse(data);
}

pub fn writeFile(w: *const World, dir: std.fs.Dir, path: []const u8) !void {
    try writeMap(w, dir, path, .replace);
}

pub const Publication = enum { create, replace };

fn writeMap(w: *const World, dir: std.fs.Dir, path: []const u8, publication: Publication) !void {
    if (builtin.is_test and !isTestMap(path)) return error.TestsWriteOnlyTestMaps;
    if (std.fs.path.dirname(path)) |parent| try dir.makePath(parent);
    try publishFile(dir, path, w, map_format.write, max_bytes, publication);
}

pub fn unreadableOnDisk(file_name: []const u8, err: anyerror) bool {
    if (err == error.FileNotFound) return false;
    std.log.warn("unreadable {s} ({s}); it will not be overwritten", .{ file_name, @errorName(err) });
    return true;
}

pub fn writeJsonAtomic(dir: std.fs.Dir, path: []const u8, value: anytype, limit: u64, publication: Publication) !void {
    try publishFile(dir, path, value, writeJson, limit, publication);
}

fn writeJson(value: anytype, out: anytype) !void {
    try std.json.stringify(value, .{ .whitespace = .indent_2 }, out);
    try out.writeByte('\n');
}

pub fn publishFile(dir: std.fs.Dir, path: []const u8, context: anytype, comptime fill: anytype, limit: u64, publication: Publication) !void {
    var file = try dir.atomicFile(path, .{});
    defer file.deinit();
    try fillAtomic(&file, file.file.writer(), context, fill, limit);
    try finishFile(&file, publication);
}

fn fillAtomic(file: *std.fs.AtomicFile, writer: anytype, context: anytype, comptime fill: anytype, limit: u64) !void {
    var buffered = std.io.bufferedWriter(writer);
    try fill(context, buffered.writer());
    try buffered.flush();
    if (try file.file.getEndPos() > limit) return error.FileTooBig;
}

const Hasher = std.crypto.hash.Blake3;
const Digest = [Hasher.digest_length]u8;

fn digest(bytes: []const u8) Digest {
    var result: Digest = undefined;
    Hasher.hash(bytes, &result, .{});
    return result;
}

fn stageFile(file: *std.fs.AtomicFile, context: anytype, comptime fill: anytype, limit: u64) !Digest {
    var hash = Hasher.init(.{});
    var output = std.io.multiWriter(.{ file.file.writer(), hash.writer() });
    try fillAtomic(file, output.writer(), context, fill, limit);
    var result: Digest = undefined;
    hash.final(&result);
    return result;
}

fn finishFile(file: *std.fs.AtomicFile, publication: Publication) !void {
    if (publication == .replace) return file.finish();
    if (file.file_open) {
        file.file.close();
        file.file_open = false;
    }
    return publishNew(file);
}

fn publishNew(file: *std.fs.AtomicFile) !void {
    if (builtin.os.tag == .windows) {
        const windows = std.os.windows;
        const source = try windows.sliceToPrefixedFileW(file.dir.fd, &file.tmp_path_buf);
        const dest = try windows.sliceToPrefixedFileW(file.dir.fd, file.dest_basename);
        try std.posix.renameatW(file.dir.fd, source.span(), file.dir.fd, dest.span(), windows.FALSE);
        file.file_exists = false;
    } else {
        try std.posix.linkat(file.dir.fd, &file.tmp_path_buf, file.dir.fd, file.dest_basename, 0);
        file.dir.deleteFile(&file.tmp_path_buf) catch return;
        file.file_exists = false;
    }
}

fn retireFile(dir: std.fs.Dir, path: []const u8, original: Digest) !void {
    var old = try stageRemoval(dir, path);
    defer old.deinit();
    try finishChange(&old, path, original, null);
}

pub fn stageRemoval(dir: std.fs.Dir, path: []const u8) !std.fs.AtomicFile {
    var old = try dir.atomicFile(path, .{});
    errdefer old.deinit();
    try moveAside(&old);
    return old;
}

fn moveAside(old: *std.fs.AtomicFile) !void {
    old.file.close();
    old.file_open = false;
    if (builtin.os.tag != .windows) {
        const probe = old.tmp_path_buf ++ ".link".*;
        try std.posix.linkat(old.dir.fd, &old.tmp_path_buf, old.dir.fd, &probe, 0);
        try old.dir.deleteFile(&probe);
    }
    try old.dir.rename(old.dest_basename, &old.tmp_path_buf);
}

fn retainBackup(backup: *std.fs.AtomicFile, path: []const u8, err: anyerror) void {
    backup.file_exists = false;
    std.log.warn("Cannot restore {s} ({s}). Original kept beside it as {s}", .{ path, @errorName(err), &backup.tmp_path_buf });
}

pub fn restoreRemoval(old: *std.fs.AtomicFile, path: []const u8) !void {
    publishNew(old) catch |err| {
        retainBackup(old, path, err);
        return error.LinkRollbackFailed;
    };
}

fn finishChange(old: *std.fs.AtomicFile, path: []const u8, original: Digest, replacement: ?*std.fs.AtomicFile) !void {
    changeUnmodified(old, original, replacement) catch |err| {
        try restoreRemoval(old, path);
        return err;
    };
}

fn fileDigest(dir: std.fs.Dir, path: []const u8) !Digest {
    var file = try dir.openFile(path, .{});
    defer file.close();
    var hash = Hasher.init(.{});
    var buffer: [16384]u8 = undefined;
    while (true) {
        const n = try file.read(&buffer);
        if (n == 0) break;
        hash.update(buffer[0..n]);
    }
    var result: Digest = undefined;
    hash.final(&result);
    return result;
}

fn changeUnmodified(old: *std.fs.AtomicFile, original: Digest, replacement: ?*std.fs.AtomicFile) !void {
    const current = try fileDigest(old.dir, &old.tmp_path_buf);
    if (!std.mem.eql(u8, &original, &current)) return error.LinkedFileChanged;
    if (replacement) |file| return finishFile(file, .create);
    try old.dir.deleteFile(&old.tmp_path_buf);
    old.file_exists = false;
}

test "a map edited during rename survives retirement" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = "test_source.world";
    try tmp.dir.writeFile(.{ .sub_path = path, .data = "outside edit" });
    try std.testing.expectError(error.LinkedFileChanged, retireFile(tmp.dir, path, digest("original")));
    var bytes: [32]u8 = undefined;
    try std.testing.expectEqualStrings("outside edit", try tmp.dir.readFile(path, &bytes));
}

test "a failed rename rollback keeps both the competing file and the backup" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = "test_conflict.world";
    var old = try tmp.dir.atomicFile(path, .{});
    const backup = old.tmp_path_buf;
    {
        defer old.deinit();
        try old.file.writeAll("outside edit");
        old.file.close();
        old.file_open = false;
        try tmp.dir.writeFile(.{ .sub_path = path, .data = "competing map" });
        try std.testing.expectError(error.LinkRollbackFailed, finishChange(&old, path, digest("original"), null));
    }
    var bytes: [32]u8 = undefined;
    try std.testing.expectEqualStrings("outside edit", try tmp.dir.readFile(&backup, &bytes));
    try std.testing.expectEqualStrings("competing map", try tmp.dir.readFile(path, &bytes));
}

pub fn storeDir(root: ?std.fs.Dir, sub: []const u8, create: bool) !std.fs.Dir {
    const r = root orelse return appDataDir(create);
    if (create) try r.makePath(sub);
    return r.openDir(sub, .{});
}

pub fn storeRoot(root: ?std.fs.Dir, create: bool) !std.fs.Dir {
    return storeDir(root, ".", create);
}

fn appDataDir(create: bool) !std.fs.Dir {
    const path = try std.fs.getAppDataDir(gpa, "");
    defer gpa.free(path);
    var parent = if (create) try std.fs.cwd().makeOpenPath(path, .{}) else try std.fs.openDirAbsolute(path, .{});
    defer parent.close();
    return gameDataDir(parent, create);
}

fn gameDataDir(parent: std.fs.Dir, create: bool) !std.fs.Dir {
    for ([_][]const u8{ app_name, "Wanderer" }) |name| {
        return parent.openDir(name, .{}) catch |err| switch (err) {
            error.FileNotFound => continue,
            else => return err,
        };
    }
    if (!create) return error.FileNotFound;
    return parent.makeOpenPath(app_name, .{});
}

test "fresh installs create Reverie data only on write" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try std.testing.expectError(error.FileNotFound, gameDataDir(tmp.dir, false));
    try std.testing.expectError(error.FileNotFound, tmp.dir.access("Reverie", .{}));
    var dir = try gameDataDir(tmp.dir, true);
    defer dir.close();
    try tmp.dir.access("Reverie", .{});
}

test "Reverie keeps existing saves and writes together and prefers its own folder when both exist" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.makeDir("Wanderer");
    try tmp.dir.writeFile(.{ .sub_path = "Wanderer/save-1.json", .data = "old" });
    var buf: [8]u8 = undefined;
    for ([_]bool{ false, true }) |create| {
        var dir = try gameDataDir(tmp.dir, create);
        defer dir.close();
        try std.testing.expectEqualStrings("old", try dir.readFile("save-1.json", &buf));
        if (create) try dir.makeDir("sounds");
    }
    try tmp.dir.access("Wanderer/sounds", .{});
    try tmp.dir.makeDir("Reverie");
    try tmp.dir.writeFile(.{ .sub_path = "Reverie/save-1.json", .data = "new" });
    var dir = try gameDataDir(tmp.dir, true);
    defer dir.close();
    try std.testing.expectEqualStrings("new", try dir.readFile("save-1.json", &buf));
    try std.testing.expectEqualStrings("old", try tmp.dir.readFile("Wanderer/save-1.json", &buf));
}

pub const FileUpdate = struct {
    path: []const u8,
    before: ?struct { file: std.fs.AtomicFile, original: Digest },
    after: std.fs.AtomicFile,
    published: Digest,

    pub fn json(dir: std.fs.Dir, path: []const u8, original: []const u8, value: anytype, limit: u64) !FileUpdate {
        return stage(dir, path, original, value, writeJson, limit);
    }

    fn stage(dir: std.fs.Dir, path: []const u8, original: ?[]const u8, value: anytype, comptime fill: anytype, limit: u64) !FileUpdate {
        const owned = try gpa.dupe(u8, path);
        errdefer gpa.free(owned);
        var after = try dir.atomicFile(owned, .{});
        errdefer after.deinit();
        const published = try stageFile(&after, value, fill, limit);
        return .{
            .path = owned,
            .before = if (original) |bytes| .{ .file = try dir.atomicFile(owned, .{}), .original = digest(bytes) } else null,
            .after = after,
            .published = published,
        };
    }

    pub fn deinit(update: *FileUpdate) void {
        if (update.before) |*backup| backup.file.deinit();
        update.after.deinit();
        gpa.free(update.path);
    }

    pub fn publish(update: *FileUpdate) !void {
        const backup = if (update.before) |*old| old else return finishFile(&update.after, .create);
        try moveAside(&backup.file);
        try finishChange(&backup.file, update.path, backup.original, &update.after);
    }

    pub fn restore(update: *FileUpdate) !void {
        errdefer |err| if (update.before) |*backup| retainBackup(&backup.file, update.path, err);
        try retireFile(update.after.dir, update.after.dest_basename, update.published);
        if (update.before) |*backup| try finishFile(&backup.file, .create);
    }
};

test "rollback leaves a concurrent edit in place and retains any original backup" {
    for ([_]?[]const u8{ null, "original" }) |original| {
        var tmp = std.testing.tmpDir(.{});
        defer tmp.cleanup();
        const path = "test_link.json";
        if (original) |bytes| try tmp.dir.writeFile(.{ .sub_path = path, .data = bytes });
        var update = try FileUpdate.stage(tmp.dir, path, original, .{ .new = true }, writeJson, 256);
        const backup = if (update.before) |old| old.file.tmp_path_buf else null;
        {
            defer update.deinit();
            try update.publish();
            try tmp.dir.writeFile(.{ .sub_path = path, .data = "outside edit" });
            try std.testing.expectError(error.LinkedFileChanged, update.restore());
        }
        var bytes: [32]u8 = undefined;
        try std.testing.expectEqualStrings("outside edit", try tmp.dir.readFile(path, &bytes));
        if (backup) |name| try std.testing.expectEqualStrings(original.?, try tmp.dir.readFile(&name, &bytes));
    }
}

pub const Store = struct {
    root: ?std.fs.Dir,

    fn base(s: *const Store, create: bool) !std.fs.Dir {
        return storeRoot(s.root, create);
    }

    pub const Path = [std.fmt.count(map_files.path_format, .{ map_files.fixture_dir, "" }) + name_capacity]u8;

    pub fn relative(buffer: *Path, name: []const u8) ![]const u8 {
        if (name.len > name_capacity) return error.NoSpaceLeft;
        if (std.mem.indexOfAny(u8, name, "/\\") != null) return error.InvalidMapName;
        return std.fmt.bufPrint(buffer, map_files.path_format, .{ map_files.directoryFor(builtin.os.tag, name), name });
    }

    pub fn nameOf(s: *const Store, path: []const u8) ?[]const u8 {
        const name = std.fs.path.stem(path);
        var buffer: Path = undefined;
        const own = relative(&buffer, name) catch return null;
        var dir = s.base(false) catch return null;
        defer dir.close();
        var a: [std.fs.max_path_bytes]u8 = undefined;
        var b: [std.fs.max_path_bytes]u8 = undefined;
        const want = dir.realpath(own, &a) catch return null;
        const got = std.fs.cwd().realpath(path, &b) catch return null;
        return if (std.mem.eql(u8, want, got)) name else null;
    }

    pub fn load(s: *const Store, name: []const u8) !World {
        var buffer: Path = undefined;
        const path = try relative(&buffer, name);
        if (s.base(false)) |opened| {
            var dir = opened;
            defer dir.close();
            // Falling back on read errors would let the next save overwrite the disk map.
            if (readFile(dir, path)) |w| return w else |err| if (err != error.FileNotFound) return err;
        } else |err| if (err != error.FileNotFound) return err;
        return loadBundled(name);
    }

    pub fn contains(s: *const Store, name: []const u8) !bool {
        if (bundled(name) != null) return true;
        return s.containsFile(name);
    }

    pub fn containsFile(s: *const Store, name: []const u8) !bool {
        var buffer: Path = undefined;
        const path = try relative(&buffer, name);
        var dir = s.base(false) catch |err| switch (err) {
            error.FileNotFound => return false,
            else => return err,
        };
        defer dir.close();
        dir.access(path, .{}) catch |err| switch (err) {
            error.FileNotFound => return false,
            else => return err,
        };
        return true;
    }

    pub fn list(s: *const Store, allocator: std.mem.Allocator) ![][]const u8 {
        return s.listMatching(allocator, null, null);
    }

    pub fn listFolder(s: *const Store, allocator: std.mem.Allocator, tests: bool) ![][]const u8 {
        return s.listMatching(allocator, tests, null);
    }

    pub fn listDestinations(s: *const Store, allocator: std.mem.Allocator, include_tests: bool) ![][]const u8 {
        return s.listMatching(allocator, if (include_tests) null else false, validDestination);
    }

    fn listMatching(s: *const Store, allocator: std.mem.Allocator, tests: ?bool, comptime accept: ?fn ([]const u8) bool) ![][]const u8 {
        var names = std.ArrayList([]const u8).init(allocator);
        errdefer {
            for (names.items) |n| allocator.free(n);
            names.deinit();
        }
        for (shipping ++ fixtures) |map| {
            try names.ensureUnusedCapacity(1);
            names.appendAssumeCapacity(try allocator.dupe(u8, map.name));
        }
        if (s.base(false)) |opened| {
            var root = opened;
            defer root.close();
            try map_files.appendNames(root, allocator, &names, name_capacity, builtin.os.tag);
        } else |err| if (err != error.FileNotFound) return err;
        std.mem.sort([]const u8, names.items, builtin.os.tag, map_files.storedNameLess);
        var unique: usize = 0;
        for (names.items) |n| {
            if ((tests != null and map_files.isFixture(n) != tests.?) or
                (accept != null and !accept.?(n)) or
                (unique > 0 and map_files.sameName(names.items[unique - 1], n)))
            {
                allocator.free(n);
                continue;
            }
            names.items[unique] = n;
            unique += 1;
        }
        names.shrinkRetainingCapacity(unique);
        return names.toOwnedSlice();
    }

    pub fn save(s: *const Store, w: *const World, name: []const u8) !void {
        try s.write(w, name, .replace);
    }

    pub fn saveNew(s: *const Store, w: *const World, name: []const u8) !void {
        if (try s.contains(name)) return error.MapNameInUse;
        s.write(w, name, .create) catch |err| switch (err) {
            error.PathAlreadyExists => return error.MapNameInUse,
            else => return err,
        };
    }

    pub const DoorRename = struct { before: Name, after: Name };

    pub fn saveLinked(s: *const Store, w: *const World, source: []const u8, renamed: ?[]const u8, doors: []const DoorRename) !void {
        return s.saveLinkedWithSlots(w, source, renamed, doors, &.{});
    }

    pub fn saveLinkedWithSlots(s: *const Store, w: *const World, source: []const u8, renamed: ?[]const u8, doors: []const DoorRename, slots: []FileUpdate) !void {
        const dest = renamed orelse source;
        const names = try s.list(gpa);
        defer map_files.freeNames(gpa, names);
        var dir = try s.base(true);
        defer dir.close();
        var source_buf: Path = undefined;
        const source_path = try relative(&source_buf, source);
        var dest_buf: Path = undefined;
        const dest_path = try relative(&dest_buf, dest);
        if (builtin.is_test and (!isTestMap(source_path) or !isTestMap(dest_path))) return error.TestsWriteOnlyTestMaps;
        const original = if (renamed != null) blk: {
            if (try s.contains(dest)) return error.MapNameInUse;
            const bytes = dir.readFileAlloc(gpa, source_path, max_bytes) catch |err| switch (err) {
                error.FileNotFound => return error.MapFileMissing,
                else => return err,
            };
            defer gpa.free(bytes);
            break :blk digest(bytes);
        } else null;

        var updates: std.ArrayListUnmanaged(FileUpdate) = .{};
        defer {
            for (updates.items) |*update| update.deinit();
            updates.deinit(gpa);
        }
        for (names) |name| {
            if (map_files.sameName(name, source) or map_files.sameName(name, dest)) continue;
            var path_buf: Path = undefined;
            const path = try relative(&path_buf, name);
            try updates.ensureUnusedCapacity(gpa, 1);
            if (try LinkUpdate.stage(dir, path, name, source, renamed, doors)) |update| updates.appendAssumeCapacity(update);
        }

        var saved = try dir.atomicFile(dest_path, .{ .make_path = true });
        defer saved.deinit();
        const published_map = try stageFile(&saved, w, map_format.write, max_bytes);
        if (renamed != null) finishFile(&saved, .create) catch |err| switch (err) {
            error.PathAlreadyExists => return error.MapNameInUse,
            else => return err,
        };
        const batches = [_][]FileUpdate{ updates.items, slots };
        var published = [_]usize{0} ** batches.len;
        const result = blk: {
            for (batches, &published) |batch, *done| for (batch) |*update| {
                update.publish() catch |err| break :blk err;
                done.* += 1;
            };
            break :blk if (original) |expected| retireFile(dir, source_path, expected) else saved.finish();
        };
        result catch |err| {
            var rollback_failed = err == error.LinkRollbackFailed;
            var i: usize = batches.len;
            while (i > 0) {
                i -= 1;
                var undo = std.mem.reverseIterator(batches[i][0..published[i]]);
                while (undo.nextPtr()) |update| update.restore() catch {
                    rollback_failed = true;
                };
            }
            if (renamed != null and !rollback_failed) retireFile(dir, dest_path, published_map) catch {
                rollback_failed = true;
            };
            return if (rollback_failed) error.LinkRollbackFailed else err;
        };
    }

    const LinkUpdate = struct {
        const destination_field = field_names.get(.destination) ++ "=";
        const target_field = field_names.get(.target_door) ++ "=";

        fn placementTokens(line: []const u8) ?std.mem.TokenIterator(u8, .any) {
            const record = (recordFields(line) catch return null) orelse return null;
            if (!std.mem.eql(u8, record.key, @tagName(Header.at))) return null;
            return std.mem.tokenizeAny(u8, record.value, spacing);
        }

        fn mayEdit(data: []const u8, source: []const u8, renamed: ?[]const u8, doors: []const DoorRename) bool {
            var lines = std.mem.splitScalar(u8, data, '\n');
            while (lines.next()) |line| {
                var tokens = placementTokens(line) orelse continue;
                const kind = lootTag(Kind, tokens.next() orelse continue) orelse continue;
                if (!kind.has(.destination)) continue;
                var destination: []const u8 = "";
                var target: []const u8 = "";
                while (tokens.next()) |token| {
                    if (std.mem.startsWith(u8, token, destination_field)) destination = token[destination_field.len..];
                    if (std.mem.startsWith(u8, token, target_field)) target = token[target_field.len..];
                }
                if (LinkEdit.resolve(destination, target, source, renamed, doors).needed()) return true;
            }
            return false;
        }

        const LinkEdit = struct {
            destination: ?[]const u8,
            target: ?[]const u8,

            fn needed(edit: LinkEdit) bool {
                return edit.destination != null or edit.target != null;
            }

            fn of(p: *const Placement, source: []const u8, renamed: ?[]const u8, doors: []const DoorRename) LinkEdit {
                if (!p.kind.has(.destination)) return .{ .destination = null, .target = null };
                return resolve(p.destination.constSlice(), p.target_door.constSlice(), source, renamed, doors);
            }

            fn resolve(destination: []const u8, target: []const u8, source: []const u8, renamed: ?[]const u8, doors: []const DoorRename) LinkEdit {
                if (!map_files.sameName(destination, source)) return .{ .destination = null, .target = null };
                for (doors) |*door| {
                    if (!sameLabel(target, door.before.constSlice())) continue;
                    return .{ .destination = if (door.after.len == 0) "" else renamed, .target = door.after.constSlice() };
                }
                return .{ .destination = renamed, .target = null };
            }

            fn write(edit: LinkEdit, line: []const u8, tokens: *std.mem.TokenIterator(u8, .any), out: anytype) !void {
                if (!edit.needed()) return out.writeAll(line);
                var written: usize = 0;
                while (tokens.next()) |token| {
                    const field, const edited = if (std.mem.startsWith(u8, token, destination_field))
                        .{ destination_field, edit.destination }
                    else if (std.mem.startsWith(u8, token, target_field))
                        .{ target_field, edit.target }
                    else
                        continue;
                    const value = edited orelse continue;
                    const start = @intFromPtr(token.ptr) - @intFromPtr(line.ptr);
                    try out.writeAll(line[written..start]);
                    if (value.len != 0) try out.print("{s}{s}", .{ field, value });
                    written = start + token.len;
                }
                try out.writeAll(line[written..]);
            }
        };

        const Rewrite = struct {
            data: []const u8,
            placements: []const Placement,
            source: []const u8,
            renamed: ?[]const u8,
            doors: []const DoorRename,

            fn write(r: Rewrite, out: anytype) !void {
                var next: usize = 0;
                var lines = std.mem.splitScalar(u8, r.data, '\n');
                while (lines.next()) |line| {
                    if (placementTokens(line)) |fields| {
                        var tokens = fields;
                        const edit = LinkEdit.of(&r.placements[next], r.source, r.renamed, r.doors);
                        try edit.write(line, &tokens, out);
                        next += 1;
                    } else try out.writeAll(line);
                    if (lines.index != null) try out.writeByte('\n');
                }
            }
        };

        fn stage(dir: std.fs.Dir, path: []const u8, name: []const u8, source: []const u8, renamed: ?[]const u8, doors: []const DoorRename) !?FileUpdate {
            const disk = dir.readFileAlloc(gpa, path, max_bytes) catch |err| switch (err) {
                error.FileNotFound => null,
                else => return err,
            };
            defer if (disk) |data| gpa.free(data);
            const data = disk orelse bundled(name) orelse return error.FileNotFound;
            if (!mayEdit(data, source, renamed, doors)) return null;
            var map = try parse(data);
            defer map.deinit();
            const changed = for (map.placements.items) |*p| {
                const edit = LinkEdit.of(p, source, renamed, doors);
                if (edit.needed()) break true;
            } else false;
            if (!changed) return null;
            if (builtin.is_test and !isTestMap(path)) return error.TestsWriteOnlyTestMaps;
            const rewrite = Rewrite{ .data = data, .placements = map.placements.items, .source = source, .renamed = renamed, .doors = doors };
            if (disk == null) try dir.makePath(std.fs.path.dirname(path).?);
            return try FileUpdate.stage(dir, path, disk, rewrite, Rewrite.write, max_bytes);
        }
    };

    fn write(s: *const Store, w: *const World, name: []const u8, publication: Publication) !void {
        var buffer: Path = undefined;
        const path = try relative(&buffer, name);
        var dir = try s.base(true);
        defer dir.close();
        try writeMap(w, dir, path, publication);
    }
};
