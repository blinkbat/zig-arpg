// Shared by build.zig, which embeds the maps, and the game, which loads and saves them.
const std = @import("std");

pub const dir_name = "worlds";
pub const extension = ".world";
pub const fixture_prefix = "test_";
pub const max_name = 64;
pub const file_format = "{s}" ++ extension;
pub const path_format = dir_name ++ "/" ++ file_format;

pub fn mapName(file_name: []const u8) ?[]const u8 {
    if (file_name.len < extension.len) return null;
    const stem_end = file_name.len - extension.len;
    if (!sameName(file_name[stem_end..], extension)) return null;
    return file_name[0..stem_end];
}

pub fn isFixture(name: []const u8) bool {
    return std.mem.startsWith(u8, name, fixture_prefix);
}

pub fn sameName(a: []const u8, b: []const u8) bool {
    return nameOrder(a, b) == .eq;
}

fn nameOrder(a: []const u8, b: []const u8) std.math.Order {
    return if (@import("builtin").os.tag == .windows) std.ascii.orderIgnoreCase(a, b) else std.mem.order(u8, a, b);
}

pub fn storedNameLess(_: void, a: []const u8, b: []const u8) bool {
    const order = nameOrder(a, b);
    return if (order == .eq) std.mem.lessThan(u8, a, b) else order == .lt;
}

pub fn appendNames(root: std.fs.Dir, allocator: std.mem.Allocator, names: *std.ArrayList([]const u8), max_len: usize) !void {
    var dir = root.openDir(dir_name, .{ .iterate = true }) catch |err| {
        if (err == error.FileNotFound) return;
        return err;
    };
    defer dir.close();
    var it = dir.iterate();
    while (try it.next()) |entry| {
        if (entry.kind != .file) continue;
        const name = mapName(entry.name) orelse continue;
        if (name.len > max_len) continue;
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
