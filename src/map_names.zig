const std = @import("std");
const map_files = @import("map_files.zig");

pub const name_capacity = map_files.max_name;
pub const Name = std.BoundedArray(u8, name_capacity);
pub const no_name = Name{ .buffer = @splat(0) };

pub const Rename = struct {
    before: []const u8,
    after: []const u8,
    changed: bool = false,
    occupied: bool = false,

    pub fn follow(rename: *Rename, name: *Name) bool {
        const matched = map_files.follow(name, rename.before, rename.after);
        if (matched) rename.changed = true else if (map_files.sameName(name.constSlice(), rename.after)) rename.occupied = true;
        return matched;
    }
};

pub fn validMapNameByte(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_' or c == '-';
}

pub fn nameFits(name: Name) bool {
    return name.len <= name.capacity();
}

pub fn validName(name: Name) bool {
    return nameFits(name) and validDestination(name.constSlice());
}

pub fn validDestination(name: []const u8) bool {
    if (name.len == 0 or name.len > name_capacity) return false;
    for (name) |c| if (!validMapNameByte(c)) return false;
    return true;
}

pub const sameLabel = std.ascii.eqlIgnoreCase;

pub fn printable(point: u21) bool {
    return point >= ' ' and !(point >= 0x7f and point < 0xa0);
}

pub fn validTitle(text: []const u8) bool {
    if (text.len == 0 or text.len > name_capacity or std.mem.trim(u8, text, " ").len != text.len) return false;
    var chars = (std.unicode.Utf8View.init(text) catch return false).iterator();
    while (chars.nextCodepoint()) |point| if (!printable(point)) return false;
    return true;
}

pub fn titleName(text: []const u8) Name {
    return boundedName(std.mem.trim(u8, boundedName(text).constSlice(), " \t"));
}

pub fn boundedName(name: []const u8) Name {
    const end = @import("calc.zig").charStart(name, @min(name.len, name_capacity));
    var bounded = no_name;
    bounded.appendSliceAssumeCapacity(name[0..end]);
    return bounded;
}

pub const app_name = "Wanderer";
