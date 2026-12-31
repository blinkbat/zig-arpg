const std = @import("std");
const List = @import("list.zig").List;

pub fn Ledger(comptime Piece: type) type {
    return struct {
        const Self = @This();
        // Null marks a placement that reads more of the map than the ground beside it, so every edit makes it again.
        const Entry = struct { id: u32, into: ?Piece };

        entries: List(Entry) = .{},

        pub fn deinit(l: *Self) void {
            l.entries.deinit();
        }

        pub fn clear(l: *Self) void {
            l.entries.clear();
        }

        pub fn isEmpty(l: *const Self) bool {
            return l.entries.len == 0;
        }

        pub fn note(l: *Self, id: u32, into: ?Piece) void {
            l.entries.add(.{ .id = id, .into = into });
        }

        // Keeps each item whose placement is not among the sorted `changed`, and makes those placements again in order.
        pub fn replay(l: *const Self, changed: []const u32, to: anytype) !void {
            const entries = l.entries.constSlice();
            var read = std.EnumArray(Piece, usize).initFill(0);
            var i: usize = 0;
            var next: usize = 0;
            while (i < entries.len) {
                const id = entries[i].id;
                while (next < changed.len and changed[next] < id) : (next += 1) try to.make(changed[next]);
                const edited = next < changed.len and changed[next] == id;
                const again = edited or entries[i].into == null;
                while (i < entries.len and entries[i].id == id) : (i += 1) switch (entries[i].into orelse continue) {
                    inline else => |piece| {
                        const from = read.getPtr(piece);
                        if (!again) to.keep(id, piece, from.*);
                        from.* += 1;
                    },
                };
                if (again) try to.make(id);
                if (edited) next += 1;
            }
            for (changed[next..]) |id| try to.make(id);
        }
    };
}

test "a replay keeps what no edit touched and makes the rest again in placement order" {
    const Piece = enum { odd, all };
    const Book = Ledger(Piece);
    const Side = struct {
        const Self = @This();
        book: Book = .{},
        lists: std.EnumArray(Piece, List([2]u32)) = .initFill(.{}),
        from: ?*const Self = null,
        // Null once removed.
        values: []const ?u32,
        made: usize = 0,

        fn put(s: *Self, id: u32, piece: Piece, item: [2]u32) void {
            s.book.note(id, piece);
            s.lists.getPtr(piece).add(item);
        }

        pub fn keep(s: *Self, id: u32, comptime piece: Piece, at: usize) void {
            s.put(id, piece, s.from.?.lists.getPtrConst(piece).constSlice()[at]);
        }

        pub fn make(s: *Self, id: u32) !void {
            const value = s.values[id] orelse return;
            s.made += 1;
            if (value % 5 == 0) s.book.note(id, null);
            if (value % 2 == 1) s.put(id, .odd, .{ id, value });
            s.put(id, .all, .{ id, value });
        }

        fn deinit(s: *Self) void {
            s.book.deinit();
            for (&s.lists.values) |*list| list.deinit();
        }
    };
    var prng = std.Random.DefaultPrng.init(5);
    const random = prng.random();
    for (0..40) |_| {
        var before: [60]?u32 = undefined;
        for (&before) |*value| value.* = if (random.boolean()) random.uintLessThan(u32, 99) else null;
        var after = before;
        var changed = std.BoundedArray(u32, before.len){};
        for (&after, 0..) |*value, id| if (random.uintLessThan(u8, 6) == 0) {
            value.* = if (random.boolean()) random.uintLessThan(u32, 99) else null;
            changed.appendAssumeCapacity(@intCast(id));
        };
        var old = Side{ .values = &before };
        defer old.deinit();
        for (0..before.len) |id| try old.make(@intCast(id));
        var whole = Side{ .values = &after };
        defer whole.deinit();
        for (0..after.len) |id| try whole.make(@intCast(id));
        var next = Side{ .values = &after, .from = &old };
        defer next.deinit();
        try old.book.replay(changed.constSlice(), &next);
        try std.testing.expectEqualDeep(whole.book.entries.constSlice(), next.book.entries.constSlice());
        for (std.enums.values(Piece)) |piece| try std.testing.expectEqualDeep(whole.lists.get(piece).constSlice(), next.lists.get(piece).constSlice());
        var far: usize = 0;
        for (before) |value| far += @intFromBool(value != null and value.? % 5 == 0);
        try std.testing.expect(next.made <= changed.len + far);
    }
}
