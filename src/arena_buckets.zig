const std = @import("std");
const terrain_grid = @import("terrain_grid.zig");
const terrain = @import("terrain.zig");

pub const cell: f32 = 4;
const side = terrain.cellsAcrossFloor(cell);
const lattice = terrain.CenteredGrid(side, cell);

pub const Rect = terrain.Rect;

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

pub fn Buckets(comptime capacity: usize) type {
    return struct {
        const Self = @This();
        const entry_capacity = 8 * capacity;
        const Coordinate = std.math.IntFittingRange(0, side - 1);
        comptime {
            std.debug.assert(capacity <= std.math.maxInt(u16) + 1);
        }

        built: bool = false,
        starts: lattice.Runs = undefined,
        entries: [entry_capacity]u16 = undefined,
        first_cell: [capacity]struct { x: Coordinate, z: Coordinate } = undefined,

        pub fn clear(b: *Self) void {
            b.built = false;
        }

        pub fn build(b: *Self, items: anytype, comptime rectOf: fn (@TypeOf(items[0])) Rect) void {
            b.built = false;
            @memset(&b.starts, 0);
            for (items, 0..) |item, i| {
                const s = lattice.clampedSpan(rectOf(item));
                b.first_cell[i] = .{ .x = @intCast(s.x0), .z = @intCast(s.z0) };
                lattice.countRun(&b.starts, s);
            }
            if (lattice.closeRuns(&b.starts) > entry_capacity) return;
            var i = items.len;
            while (i > 0) {
                i -= 1;
                lattice.listRun(&b.starts, u16, &b.entries, lattice.clampedSpan(rectOf(items[i])), @intCast(i));
            }
            b.built = true;
        }

        pub fn near(b: *const Self, x0: f32, z0: f32, x1: f32, z1: f32, pad: f32, count: usize) Near {
            if (!b.built) return .{ .all = count };
            const Collect = struct {
                fn add(found: *Near, index: usize) bool {
                    if (found.len == listed) return true;
                    found.ids[found.len] = @intCast(index);
                    found.len += 1;
                    return false;
                }
            };
            var found = Near{};
            const bounds = Rect{ .x0 = x0, .z0 = z0, .x1 = x1, .z1 = z1 };
            if (b.visitNear(bounds, pad, &found, Collect.add)) {
                found.all = count;
            } else {
                std.sort.insertion(u16, found.ids[0..found.len], {}, std.sort.asc(u16));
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
            const s = lattice.clampedSpan(bounds.padded(margin, margin));
            for (s.z0..s.z1 + 1) |cz| for (s.x0..s.x1 + 1) |cx| {
                const c = lattice.index(cx, cz);
                for (b.entries[b.starts[c]..b.starts[c + 1]]) |e| {
                    const first = b.first_cell[e];
                    if (cx != @max(s.x0, first.x) or cz != @max(s.z0, first.z)) continue;
                    if (stopAt(context, e)) return true;
                }
            };
            return false;
        }
    };
}

// Rounding in the callers' own nearness tests never reaches this far.
const slack: f32 = 1e-3;

test "repeated bucket entries do not exhaust the local candidate list" {
    const count = 256;
    var grid: Buckets(count) = .{};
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
    const Grid = Buckets(64);
    var grid: Grid = .{};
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
