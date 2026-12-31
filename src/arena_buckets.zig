const std = @import("std");
const terrain_grid = @import("terrain_grid.zig");
const terrain = @import("terrain.zig");

pub const cell: f32 = 4;
const Runs = terrain_grid.TileRuns(cell);
const Span = Runs.Span;

pub const Rect = terrain.Rect;

const listed = 256;

// Candidate indices in ascending order, or every index below `all` when too many cells answer.
pub const Near = struct {
    ids: [listed]u32 = undefined,
    len: usize = 0,
    at: usize = 0,
    all: ?usize = null,
    from: usize = 0,

    pub fn next(n: *Near) ?usize {
        if (n.all) |count| {
            if (n.from >= count) return null;
            n.from += 1;
            return n.from - 1;
        }
        while (n.at < n.len) {
            const i = n.ids[n.at];
            n.at += 1;
            if (i >= n.from) return i;
        }
        return null;
    }

    pub fn add(n: *Near, i: usize) bool {
        if (n.len == listed) return true;
        n.ids[n.len] = @intCast(i);
        n.len += 1;
        return false;
    }

    pub fn order(n: *Near) void {
        std.sort.pdq(u32, n.ids[0..n.len], {}, std.sort.asc(u32));
    }

    pub fn skipBelow(n: *Near, end: usize) void {
        n.from = @max(n.from, end);
    }

    fn contains(n: *const Near, i: usize) bool {
        if (n.all) |count| return i >= n.from and i < count;
        return i >= n.from and std.mem.indexOfScalar(u32, n.ids[0..n.len], @intCast(i)) != null;
    }
};

pub const Buckets = struct {
    const Self = @This();
    const allocator = std.heap.page_allocator;

    built: bool = false,
    runs: Runs = .{},
    entries: std.ArrayListUnmanaged(u32) = .{},
    spans: std.ArrayListUnmanaged(Span) = .{},

    pub fn clear(b: *Self) void {
        b.built = false;
    }

    pub fn deinit(b: *Self) void {
        b.runs.deinit(allocator);
        b.entries.deinit(allocator);
        b.spans.deinit(allocator);
        b.* = .{};
    }

    pub fn build(b: *Self, items: anytype, comptime rectOf: fn (@TypeOf(items[0])) Rect) void {
        b.built = false;
        b.fill(items, rectOf) catch return;
        b.built = true;
    }

    fn fill(b: *Self, items: anytype, comptime rectOf: fn (@TypeOf(items[0])) Rect) !void {
        b.spans.clearRetainingCapacity();
        try b.spans.ensureTotalCapacity(allocator, items.len);
        var over: ?Span = null;
        for (items) |item| {
            const s = Runs.tiles.clampedSpan(rectOf(item));
            b.spans.appendAssumeCapacity(s);
            over = if (over) |all| all.covering(s) else s;
        }
        try b.runs.begin(allocator, over orelse Runs.tiles.clampedSpan(.around(0, 0, 0, 0)));
        for (b.spans.items) |s| b.runs.count(s);
        b.runs.close();
        try b.entries.resize(allocator, b.runs.listed());
        var i = items.len;
        while (i > 0) {
            i -= 1;
            b.runs.list(u32, b.entries.items, b.spans.items[i], @intCast(i));
        }
    }

    pub fn near(b: *const Self, x0: f32, z0: f32, x1: f32, z1: f32, pad: f32, count: usize) Near {
        if (!b.built) return .{ .all = count };
        var found = Near{};
        const bounds = Rect{ .x0 = x0, .z0 = z0, .x1 = x1, .z1 = z1 };
        if (b.visitNear(bounds, pad, &found, Near.add)) {
            found.all = count;
        } else {
            found.order();
        }
        return found;
    }

    pub fn anyNear(b: *const Self, bounds: Rect, pad: f32, count: usize, context: anytype, comptime hit: fn (@TypeOf(context), usize) bool) bool {
        if (b.built) return b.visitNear(bounds, pad, context, hit);
        for (0..count) |i| if (hit(context, i)) return true;
        return false;
    }

    inline fn visitNear(b: *const Self, bounds: Rect, pad: f32, context: anytype, comptime stopAt: fn (@TypeOf(context), usize) bool) bool {
        const margin = pad + slack;
        const s = b.runs.area.clamp(Runs.tiles.clampedSpan(bounds.padded(margin, margin)));
        for (s.z0..s.z1 + 1) |cz| for (s.x0..s.x1 + 1) |cx| {
            const run = b.runs.run(cx, cz);
            for (b.entries.items[run[0]..run[1]]) |e| {
                const first = &b.spans.items[e];
                if (cx != @max(s.x0, first.x0) or cz != @max(s.z0, first.z0)) continue;
                if (stopAt(context, e)) return true;
            }
        };
        return false;
    }
};

// Rounding in the callers' own nearness tests never reaches this far.
const slack: f32 = 1e-3;

test "repeated bucket entries do not exhaust the local candidate list" {
    const count = 2 * listed;
    var grid = Buckets{};
    defer grid.deinit();
    var rects: [count]Rect = @splat(.{ .x0 = 60, .x1 = 60.25, .z0 = 60, .z1 = 60.25 });
    for (rects[0..25], 0..) |*rect, i| {
        const x = @as(f32, @floatFromInt(i % 5)) * cell - 2 * cell;
        const z = @as(f32, @floatFromInt(i / 5)) * cell - 2 * cell;
        rect.* = .{ .x0 = x - 0.5, .x1 = x + 0.5, .z0 = z - 0.5, .z1 = z + 0.5 };
    }
    grid.build(&rects, struct {
        fn of(rect: Rect) Rect {
            return rect;
        }
    }.of);
    var found = grid.near(-9, -9, 9, 9, 0, rects.len);
    try std.testing.expectEqual(@as(?usize, null), found.all);
    for (0..25) |i| try std.testing.expectEqual(@as(?usize, i), found.next());
    try std.testing.expectEqual(@as(?usize, null), found.next());
    try std.testing.expectEqual(@as(?usize, rects.len), grid.near(-65, -65, 65, 65, 0, rects.len).all);
    const Visit = struct {
        fn mark(hits: *[count]u8, i: usize) bool {
            hits[i] += 1;
            return false;
        }
    };
    var hits: [count]u8 = @splat(0);
    const bounds = Rect{ .x0 = -65, .z0 = -65, .x1 = 65, .z1 = 65 };
    try std.testing.expect(!grid.anyNear(bounds, 0, rects.len, &hits, Visit.mark));
    for (hits) |visits| try std.testing.expectEqual(@as(u8, 1), visits);
}

test "a near query finds every rectangle that overlaps it, built or not" {
    var grid = Buckets{};
    defer grid.deinit();
    var prng = std.Random.DefaultPrng.init(5);
    const random = prng.random();
    var rects: [64]Rect = undefined;
    for (&rects) |*r| {
        const x = (random.float(f32) * 2 - 1) * terrain_grid.max_floor * 0.6;
        const z = (random.float(f32) * 2 - 1) * terrain_grid.max_floor * 0.6;
        const h = random.float(f32) * 6;
        r.* = .{ .x0 = x - h, .z0 = z - h, .x1 = x + h, .z1 = z + h };
    }
    const Same = struct {
        fn of(r: Rect) Rect {
            return r;
        }
    };
    const unbuilt = grid.near(0, 0, 0, 0, 0, rects.len);
    for (0..rects.len) |i| try std.testing.expect(unbuilt.contains(i));
    grid.build(&rects, Same.of);
    try std.testing.expect(grid.built);
    for (0..500) |_| {
        const x = (random.float(f32) * 2 - 1) * terrain_grid.max_floor * 0.6;
        const z = (random.float(f32) * 2 - 1) * terrain_grid.max_floor * 0.6;
        const w = random.float(f32) * 20;
        const pad = random.float(f32);
        const found = grid.near(x, z, x + w, z + w, pad, rects.len);
        for (rects, 0..) |r, i| {
            const overlaps = r.x0 <= x + w + pad and r.x1 >= x - pad and r.z0 <= z + w + pad and r.z1 >= z - pad;
            if (overlaps) try std.testing.expect(found.contains(i));
        }
        var walk = found;
        var previous: ?usize = null;
        while (walk.next()) |i| {
            if (previous) |p| try std.testing.expect(i > p);
            previous = i;
        }
    }
}
