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
        comptime {
            std.debug.assert(capacity <= std.math.maxInt(u16) + 1);
        }

        built: bool = false,
        starts: [cells + 1]u32 = undefined,
        entries: [entry_capacity]u16 = undefined,

        pub fn build(b: *Self, items: anytype, comptime rectOf: fn (@TypeOf(items[0])) Rect) void {
            b.built = false;
            @memset(&b.starts, 0);
            var total: usize = 0;
            for (items) |item| {
                const r = rectOf(item);
                const cx0, const cx1, const cz0, const cz1 = .{ column(r.x0), column(r.x1), column(r.z0), column(r.z1) };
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
            for (column(z0 - margin)..column(z1 + margin) + 1) |cz| for (column(x0 - margin)..column(x1 + margin) + 1) |cx| {
                const c = cz * side + cx;
                for (b.entries[b.starts[c]..b.starts[c + 1]]) |e| {
                    if (found.len == listed) {
                        found.all = count;
                        return found;
                    }
                    found.ids[found.len] = e;
                    found.len += 1;
                }
            };
            const ids = found.ids[0..found.len];
            std.sort.insertion(u16, ids, {}, std.sort.asc(u16));
            var unique: usize = 0;
            for (ids) |id| {
                if (unique > 0 and ids[unique - 1] == id) continue;
                ids[unique] = id;
                unique += 1;
            }
            found.len = unique;
            return found;
        }
    };
}

// Rounding in the callers' own nearness tests never reaches this far.
const slack: f32 = 1e-3;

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
