const std = @import("std");
const world = @import("world.zig");

pub const cell: f32 = 4;
const side: usize = @as(usize, @intFromFloat(@ceil(world.max_floor / cell))) + 2;
const cells = side * side;
const origin: f32 = -cell * @as(f32, @floatFromInt(side)) / 2;

pub const Rect = struct { x0: f32, z0: f32, x1: f32, z1: f32 };

const listed = 96;

// Candidate indices in ascending order, or every index below `all` when too many cells answer.
pub const Near = struct {
    ids: [listed]u16 = undefined,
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

    pub fn skipBelow(n: *Near, end: usize) void {
        n.from = @max(n.from, end);
    }

    fn contains(n: *const Near, i: usize) bool {
        if (n.all) |count| return i >= n.from and i < count;
        return i >= n.from and std.mem.indexOfScalar(u16, n.ids[0..n.len], @intCast(i)) != null;
    }
};

fn column(at: f32) usize {
    const k = @floor((at - origin) / cell);
    if (!(k > 0)) return 0;
    return @min(side - 1, @as(usize, @intFromFloat(@min(k, @as(f32, @floatFromInt(side - 1))))));
}

// The items whose rectangles reach each cell; any rectangle that overlaps a query's lands in a cell the query visits.
pub fn Buckets(comptime capacity: usize) type {
    return struct {
        const Self = @This();
        const entry_capacity = 8 * capacity;
        const Coordinate = std.math.IntFittingRange(0, side - 1);
        comptime {
            std.debug.assert(capacity <= std.math.maxInt(u16) + 1);
        }

        built: bool = false,
        starts: [cells + 1]u32 = undefined,
        entries: [entry_capacity]u16 = undefined,
        first_cell: [capacity]struct { x: Coordinate, z: Coordinate } = undefined,

        pub fn build(b: *Self, items: anytype, comptime rectOf: fn (@TypeOf(items[0])) Rect) void {
            b.built = false;
            @memset(&b.starts, 0);
            var total: usize = 0;
            for (items, 0..) |item, i| {
                const r = rectOf(item);
                const cx0, const cx1, const cz0, const cz1 = .{ column(r.x0), column(r.x1), column(r.z0), column(r.z1) };
                b.first_cell[i] = .{ .x = @intCast(cx0), .z = @intCast(cz0) };
                for (cz0..cz1 + 1) |cz| for (cx0..cx1 + 1) |cx| {
                    b.starts[cz * side + cx] += 1;
                };
                total += (cx1 - cx0 + 1) * (cz1 - cz0 + 1);
            }
            if (total > entry_capacity) return;
            var running: u32 = 0;
            for (b.starts[0..cells]) |*s| {
                running += s.*;
                s.* = running;
            }
            b.starts[cells] = running;
            var i = items.len;
            while (i > 0) {
                i -= 1;
                const r = rectOf(items[i]);
                for (column(r.z0)..column(r.z1) + 1) |cz| for (column(r.x0)..column(r.x1) + 1) |cx| {
                    const s = &b.starts[cz * side + cx];
                    s.* -= 1;
                    b.entries[s.*] = @intCast(i);
                };
            }
            b.built = true;
        }

        pub fn near(b: *const Self, x0: f32, z0: f32, x1: f32, z1: f32, pad: f32, count: usize) Near {
            var found = Near{};
            if (!b.built) {
                found.all = count;
                return found;
            }
            const margin = pad + slack;
            const cx0 = column(x0 - margin);
            const cz0 = column(z0 - margin);
            for (cz0..column(z1 + margin) + 1) |cz| for (cx0..column(x1 + margin) + 1) |cx| {
                const c = cz * side + cx;
                for (b.entries[b.starts[c]..b.starts[c + 1]]) |e| {
                    const first = b.first_cell[e];
                    if (cx != @max(cx0, first.x) or cz != @max(cz0, first.z)) continue;
                    if (found.len == listed) {
                        found.all = count;
                        return found;
                    }
                    found.ids[found.len] = e;
                    found.len += 1;
                }
            };
            std.sort.insertion(u16, found.ids[0..found.len], {}, std.sort.asc(u16));
            return found;
        }
    };
}

// Rounding in the callers' own nearness tests never reaches this far.
const slack: f32 = 1e-3;

test "repeated bucket entries do not exhaust the local candidate list" {
    var grid: Buckets(256) = .{};
    var rects: [256]Rect = @splat(.{ .x0 = 60, .x1 = 60.25, .z0 = 60, .z1 = 60.25 });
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
}

test "a near query finds every rectangle that overlaps it, built or not" {
    const Grid = Buckets(64);
    var grid: Grid = .{};
    var prng = std.Random.DefaultPrng.init(5);
    const random = prng.random();
    var rects: [64]Rect = undefined;
    for (&rects) |*r| {
        const x = (random.float(f32) * 2 - 1) * world.max_floor * 0.6;
        const z = (random.float(f32) * 2 - 1) * world.max_floor * 0.6;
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
        const x = (random.float(f32) * 2 - 1) * world.max_floor * 0.6;
        const z = (random.float(f32) * 2 - 1) * world.max_floor * 0.6;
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
