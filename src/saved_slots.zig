const std = @import("std");

pub fn readArray(comptime T: type, dest: []T, allocator: std.mem.Allocator, source: anytype, options: std.json.ParseOptions) !usize {
    if (try source.next() != .array_begin) return error.UnexpectedToken;
    var n: usize = 0;
    while (try source.peekNextTokenType() != .array_end) : (n += 1) {
        if (n == dest.len) return error.LengthMismatch;
        dest[n] = try std.json.innerParse(T, allocator, source, options);
    }
    _ = try source.next();
    return n;
}

// Saves only the leading held entries, so a raised capacity still reads every earlier file.
pub fn Slots(comptime T: type, comptime capacity: usize, comptime empty: T) type {
    return struct {
        const Self = @This();

        items: [capacity]T = @splat(empty),

        pub fn held(s: *const Self) []const T {
            var end: usize = capacity;
            while (end > 0 and std.meta.eql(s.items[end - 1], empty)) end -= 1;
            return s.items[0..end];
        }

        pub fn jsonStringify(s: Self, jw: anytype) !void {
            try jw.write(s.held());
        }

        pub fn jsonParse(allocator: std.mem.Allocator, source: anytype, options: std.json.ParseOptions) !Self {
            var s = Self{};
            _ = try readArray(T, &s.items, allocator, source, options);
            return s;
        }
    };
}

test "slots write only held entries and read shorter or older full-length lists" {
    const Small = Slots(?u8, 4, null);
    var s = Small{};
    s.items[1] = 7;
    const allocator = std.testing.allocator;
    const json = try std.json.stringifyAlloc(allocator, s, .{});
    defer allocator.free(json);
    try std.testing.expectEqualStrings("[null,7]", json);
    const parsed = try std.json.parseFromSlice(Small, allocator, json, .{});
    defer parsed.deinit();
    try std.testing.expectEqualSlices(?u8, &s.items, &parsed.value.items);
    const old = try std.json.parseFromSlice(Slots(?u8, 8, null), allocator, "[null,7,null,null]", .{});
    defer old.deinit();
    try std.testing.expectEqual(@as(?u8, 7), old.value.items[1]);
    try std.testing.expectEqual(@as(?u8, null), old.value.items[7]);
    try std.testing.expectError(error.LengthMismatch, std.json.parseFromSlice(Small, allocator, "[1,2,3,4,5]", .{}));
    try std.testing.expectError(error.LengthMismatch, std.json.parseFromSlice(Small, allocator, "[1,2,3,4,{}]", .{}));
    const Ids = Slots(u32, 3, 0xffff_ffff);
    const ids = try std.json.parseFromSlice(Ids, allocator, "[4]", .{});
    defer ids.deinit();
    try std.testing.expectEqualSlices(u32, &.{ 4, 0xffff_ffff, 0xffff_ffff }, &ids.value.items);
}
