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

fn heldLen(comptime T: type, items: []const T, empty: T) usize {
    var end = items.len;
    while (end > 0 and std.meta.eql(items[end - 1], empty)) end -= 1;
    return end;
}

// Saves only the leading held entries, so a raised capacity still reads every earlier file.
pub fn Slots(comptime T: type, comptime capacity: usize, comptime empty: T) type {
    return struct {
        const Self = @This();

        items: [capacity]T = @splat(empty),

        pub fn held(s: *const Self) []const T {
            return s.items[0..heldLen(T, &s.items, empty)];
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

// Holds as many entries as a map needs. The owner frees it with the allocator that filled it.
pub fn MapSlots(comptime T: type, comptime limit: usize, comptime empty: T) type {
    return struct {
        const Self = @This();

        items: []T = &.{},

        pub fn put(s: *Self, allocator: std.mem.Allocator, i: usize, item: T) !void {
            if (i >= s.items.len) {
                const held_before = s.items.len;
                s.items = try allocator.realloc(s.items, @max(i + 1, held_before + held_before / 2));
                @memset(s.items[held_before..], empty);
            }
            s.items[i] = item;
        }

        pub fn get(s: *const Self, i: usize) T {
            return if (i < s.items.len) s.items[i] else empty;
        }

        pub fn deinit(s: *const Self, allocator: std.mem.Allocator) void {
            allocator.free(s.items);
        }

        pub fn dupe(s: *const Self, allocator: std.mem.Allocator) !Self {
            return .{ .items = try allocator.dupe(T, s.held()) };
        }

        pub fn held(s: *const Self) []T {
            return s.items[0..heldLen(T, s.items, empty)];
        }

        pub fn jsonStringify(s: Self, jw: anytype) !void {
            try jw.write(s.held());
        }

        pub fn jsonParse(allocator: std.mem.Allocator, source: anytype, options: std.json.ParseOptions) !Self {
            if (try source.next() != .array_begin) return error.UnexpectedToken;
            var items = std.ArrayListUnmanaged(T){};
            while (try source.peekNextTokenType() != .array_end) {
                if (items.items.len == limit) return error.LengthMismatch;
                try items.append(allocator, try std.json.innerParse(T, allocator, source, options));
            }
            _ = try source.next();
            return .{ .items = items.items };
        }
    };
}

test "map slots grow with gaps and read back only what they hold" {
    const allocator = std.testing.allocator;
    const Small = MapSlots(?u8, 4, null);
    var s = Small{};
    defer s.deinit(allocator);
    try s.put(allocator, 2, 9);
    try s.put(allocator, 1, 7);
    try std.testing.expectEqual(null, s.get(0));
    try std.testing.expectEqual(null, s.get(99));
    const json = try std.json.stringifyAlloc(allocator, s, .{});
    defer allocator.free(json);
    try std.testing.expectEqualStrings("[null,7,9]", json);
    const parsed = try std.json.parseFromSlice(Small, allocator, "[null,7,9,null]", .{});
    defer parsed.deinit();
    const copy = try parsed.value.dupe(allocator);
    defer copy.deinit(allocator);
    try std.testing.expectEqualSlices(?u8, s.held(), copy.items);
    try std.testing.expectError(error.LengthMismatch, std.json.parseFromSlice(Small, allocator, "[1,2,3,4,5]", .{}));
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
