// Shared by build.zig, which embeds the maps, and the game, which loads and saves them.
const std = @import("std");

pub const dir_name = "worlds";
pub const fixture_dir = dir_name ++ "/test";
pub const extension = ".world";
pub const fixture_prefix = "test_";
pub const max_name = 64;
pub const file_format = "{s}" ++ extension;
pub const path_format = "{s}/" ++ file_format;

pub fn directoryFor(os: std.Target.Os.Tag, name: []const u8) []const u8 {
    return if (isFixtureFor(os, name)) fixture_dir else dir_name;
}

pub fn mapName(file_name: []const u8) ?[]const u8 {
    if (file_name.len <= extension.len) return null;
    const stem_end = file_name.len - extension.len;
    if (!sameName(file_name[stem_end..], extension)) return null;
    return file_name[0..stem_end];
}

pub fn isFixture(name: []const u8) bool {
    return isFixtureFor(@import("builtin").os.tag, name);
}

pub fn isFixtureFor(os: std.Target.Os.Tag, name: []const u8) bool {
    return name.len >= fixture_prefix.len and nameOrder(os, name[0..fixture_prefix.len], fixture_prefix) == .eq;
}

pub fn sameName(a: []const u8, b: []const u8) bool {
    return nameOrder(@import("builtin").os.tag, a, b) == .eq;
}

pub fn follow(name: anytype, before: []const u8, after: []const u8) bool {
    if (!sameName(name.constSlice(), before)) return false;
    if (after.len > name.buffer.len) return false;
    // Saves and placement comparisons read the whole buffer.
    name.* = .{ .buffer = @splat(0) };
    name.appendSliceAssumeCapacity(after);
    return true;
}

test "a renamed map name keeps nothing of the old one past its end" {
    const Name = std.BoundedArray(u8, 12);
    var name = Name{ .buffer = @splat(0) };
    name.appendSliceAssumeCapacity("old_harbour");
    try std.testing.expect(!follow(&name, "other", "isle"));
    try std.testing.expect(!follow(&name, "old_harbour", "a_name_too_long"));
    try std.testing.expectEqualStrings("old_harbour", name.constSlice());
    try std.testing.expect(follow(&name, "old_harbour", "isle"));
    try std.testing.expectEqualStrings("isle", name.constSlice());
    try std.testing.expect(std.mem.allEqual(u8, name.buffer[name.len..], 0));
}

pub fn caseInsensitive(os: std.Target.Os.Tag) bool {
    return os == .windows;
}

fn nameOrder(os: std.Target.Os.Tag, a: []const u8, b: []const u8) std.math.Order {
    return if (caseInsensitive(os)) std.ascii.orderIgnoreCase(a, b) else std.mem.order(u8, a, b);
}

pub fn storedNameLess(os: std.Target.Os.Tag, a: []const u8, b: []const u8) bool {
    const order = nameOrder(os, a, b);
    return if (order == .eq) std.mem.lessThan(u8, a, b) else order == .lt;
}

pub fn appendNames(root: std.fs.Dir, allocator: std.mem.Allocator, names: *std.ArrayList([]const u8), max_len: usize, os: std.Target.Os.Tag) !void {
    for ([_]bool{ false, true }) |fixtures| try appendFolder(root, allocator, names, max_len, os, fixtures);
}

fn appendFolder(root: std.fs.Dir, allocator: std.mem.Allocator, names: *std.ArrayList([]const u8), max_len: usize, os: std.Target.Os.Tag, fixtures: bool) !void {
    var dir = root.openDir(if (fixtures) fixture_dir else dir_name, .{ .iterate = true }) catch |err| {
        if (err == error.FileNotFound) return;
        return err;
    };
    defer dir.close();
    var it = dir.iterate();
    while (try it.next()) |entry| {
        if (entry.kind != .file) continue;
        const name = mapName(entry.name) orelse continue;
        if (name.len > max_len or isFixtureFor(os, name) != fixtures) continue;
        try names.ensureUnusedCapacity(1);
        names.appendAssumeCapacity(try allocator.dupe(u8, name));
    }
}

pub fn freeNames(allocator: std.mem.Allocator, names: [][]const u8) void {
    for (names) |name| allocator.free(name);
    allocator.free(names);
}

pub fn sortNames(names: [][]const u8) void {
    std.mem.sort([]const u8, names, {}, struct {
        fn less(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    }.less);
}
