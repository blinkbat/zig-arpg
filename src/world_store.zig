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

// Refuse saves over unreadable files.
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
    try fillAtomic(&file, context, fill, limit);
    try finishFile(&file, publication);
}

fn fillAtomic(file: *std.fs.AtomicFile, context: anytype, comptime fill: anytype, limit: u64) !void {
    var buffered = std.io.bufferedWriter(file.file.writer());
    try fill(context, buffered.writer());
    try buffered.flush();
    if (try file.file.getEndPos() > limit) return error.FileTooBig;
}

fn finishFile(file: *std.fs.AtomicFile, publication: Publication) !void {
    if (publication == .replace) return file.finish();
    file.file.close();
    file.file_open = false;
    if (builtin.os.tag == .windows) {
        const windows = std.os.windows;
        const source = try windows.sliceToPrefixedFileW(file.dir.fd, &file.tmp_path_buf);
        const dest = try windows.sliceToPrefixedFileW(file.dir.fd, file.dest_basename);
        try std.posix.renameatW(file.dir.fd, source.span(), file.dir.fd, dest.span(), windows.FALSE);
        file.file_exists = false;
    } else {
        try std.posix.linkat(file.dir.fd, &file.tmp_path_buf, file.dir.fd, file.dest_basename, 0);
    }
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
    const path = try std.fs.getAppDataDir(gpa, app_name);
    defer gpa.free(path);
    if (create) try std.fs.cwd().makePath(path);
    return std.fs.openDirAbsolute(path, .{});
}

pub const FileUpdate = struct {
    path: []const u8,
    before: ?std.fs.AtomicFile,
    after: std.fs.AtomicFile,

    pub fn json(dir: std.fs.Dir, path: []const u8, original: []const u8, value: anytype, limit: u64) !FileUpdate {
        return stage(dir, path, original, value, writeJson, limit);
    }

    fn stage(dir: std.fs.Dir, path: []const u8, original: ?[]const u8, value: anytype, comptime fill: anytype, limit: u64) !FileUpdate {
        const owned = try gpa.dupe(u8, path);
        errdefer gpa.free(owned);
        var after = try dir.atomicFile(owned, .{});
        errdefer after.deinit();
        try fillAtomic(&after, value, fill, limit);
        var before: ?std.fs.AtomicFile = null;
        errdefer if (before) |*backup| backup.deinit();
        if (original) |bytes| {
            before = try dir.atomicFile(owned, .{});
            try before.?.file.writeAll(bytes);
        }
        return .{ .path = owned, .before = before, .after = after };
    }

    pub fn deinit(update: *FileUpdate) void {
        if (update.before) |*backup| backup.deinit();
        update.after.deinit();
        gpa.free(update.path);
    }

    pub fn publish(update: *FileUpdate) !void {
        const backup = if (update.before) |*file| file else return finishFile(&update.after, .create);
        {
            const original = try backup.dir.openFile(&backup.tmp_path_buf, .{});
            defer original.close();
            const current = try backup.dir.openFile(backup.dest_basename, .{});
            defer current.close();
            var a: [16384]u8 = undefined;
            var b: [a.len]u8 = undefined;
            while (true) {
                const n = try original.readAll(&a);
                if (n != try current.readAll(&b) or !std.mem.eql(u8, a[0..n], b[0..n])) return error.LinkedFileChanged;
                if (n < a.len) break;
            }
        }
        try update.after.finish();
    }

    pub fn restore(update: *FileUpdate) !void {
        if (update.before) |*backup| {
            backup.finish() catch |err| {
                std.log.warn("Cannot restore {s} ({s}). Original kept beside it as {s}", .{ update.path, @errorName(err), &backup.tmp_path_buf });
                backup.file_exists = false;
                return err;
            };
        } else try update.after.dir.deleteFile(update.after.dest_basename);
    }
};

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
        if (renamed != null) {
            if (try s.contains(dest)) return error.MapNameInUse;
            dir.access(source_path, .{}) catch |err| switch (err) {
                error.FileNotFound => return error.MapFileMissing,
                else => return err,
            };
        }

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
        try fillAtomic(&saved, w, map_format.write, max_bytes);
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
            break :blk if (renamed != null) dir.deleteFile(source_path) else saved.finish();
        };
        result catch |err| {
            var rollback_failed = false;
            var i: usize = batches.len;
            while (i > 0) {
                i -= 1;
                var undo = std.mem.reverseIterator(batches[i][0..published[i]]);
                while (undo.nextPtr()) |update| update.restore() catch {
                    rollback_failed = true;
                };
            }
            if (renamed != null and !rollback_failed) dir.deleteFile(dest_path) catch {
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
