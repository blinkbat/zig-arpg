const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const canvas = @import("canvas.zig");
const paper = @import("paper.zig");
const terrain = arena.terrain;
const Point = terrain.Point;
const V = rl.Vector3;
const v = V.init;

// The farthest a fall lands from its cliff. Mitered corners reach the square root of two farther, still inside one cell.
pub const reach: f32 = 0.3;
const launch: f32 = 0.42;
pub const gravity: f32 = 9.81;
const crest_drops = [_]f32{ 0, 0.05, 0.17, 0.42 };
const row_drop: f32 = 0.6;
const column_width: f32 = 0.25;
const slimmest: f32 = 0.78;
// An inner corner may close in by this share of the shorter fall meeting there.
const closest: f32 = 0.45;
// Carry the sheet just under the receiving surface so refraction cannot show its hem.
const sink: f32 = 0.12;
const max_rows = crest_drops.len + 1 + @as(usize, @intFromFloat(@ceil(@as(comptime_float, terrain.level_count) * terrain.step / row_drop)));

pub const Fall = struct {
    ends: [2]Point,
    out: Point,
    lip: f32,
    pool: f32,
    bed: f32,
    kind: terrain.WaterKind,

    pub fn between(upper: terrain.Cell, lower: terrain.Cell, ends: [2]Point, toward: Point) Fall {
        const along = ends[1] - ends[0];
        const across = Point{ -along[1], along[0] } / @as(Point, @splat(length(along)));
        return .{
            .ends = ends,
            .out = if (dot(across, toward) >= 0) across else -across,
            .lip = arena.floor_y + upper.water,
            .pool = arena.floor_y + lower.water,
            .bed = arena.floor_y + lower.y,
            .kind = upper.water_kind,
        };
    }

    // The miter where exactly one other fall continues from this end. A loose end stays against the cliff.
    fn miter(f: *const Fall, falls: []const Fall, end: usize) ?Point {
        var next: ?*const Fall = null;
        for (falls) |*other| {
            if (other == f or other.lip != f.lip) continue;
            if (!meets(other.ends[0], f.ends[end]) and !meets(other.ends[1], f.ends[end])) continue;
            if (next != null) return null;
            next = other;
        }
        const other = next orelse return null;
        const share = 1 + dot(f.out, other.out);
        if (share < 0.5) return null;
        const corner = (f.out + other.out) / @as(Point, @splat(share));
        const inward = dot(corner, f.ends[1 - end] - f.ends[end]) / f.run();
        const room = closest * @min(f.run(), other.run());
        return if (inward * reach <= room) corner else corner * @as(Point, @splat(room / (inward * reach)));
    }

    fn run(f: *const Fall) f32 {
        return length(f.ends[1] - f.ends[0]);
    }

    fn rows(f: *const Fall) std.BoundedArray(f32, max_rows) {
        const total = f.lip - @max(f.pool - sink, f.bed);
        var drops: std.BoundedArray(f32, max_rows) = .{};
        for (crest_drops) |drop| drops.appendAssumeCapacity(drop);
        var drop = crest_drops[crest_drops.len - 1] + row_drop;
        while (drop < total - row_drop / 2) : (drop += row_drop) drops.appendAssumeCapacity(drop);
        drops.appendAssumeCapacity(total);
        return drops;
    }

    pub fn draw(f: *const Fall, falls: []const Fall, color: rl.Color) void {
        const drops = f.rows();
        const span = f.ends[1] - f.ends[0];
        const columns: usize = @max(1, @as(usize, @intFromFloat(@round(f.run() / column_width))));
        const miters = [2]?Point{ f.miter(falls, 0), f.miter(falls, 1) };
        const toward = v(f.out[0], 0.5, f.out[1]);
        canvas.setAnchor(.{ f.lip, f.pool, 0 });
        defer canvas.setAnchor(.{ 0, 0, 0 });
        var previous: [max_rows]V = undefined;
        for (0..columns + 1) |column| {
            const t = calc.number(column) / calc.number(columns);
            const top = if (column == columns) f.ends[1] else f.ends[0] + span * @as(Point, @splat(t));
            const heading = if (column == 0)
                miters[0] orelse Point{ 0, 0 }
            else if (column == columns)
                miters[1] orelse Point{ 0, 0 }
            else
                f.out + f.slant(miters[0], 1 - t) + f.slant(miters[1], t);
            var line: [max_rows]V = undefined;
            for (drops.constSlice(), line[0..drops.len], 0..) |drop, *point, row| {
                const thrown = throw(drop) * std.math.lerp(slimmest, 1, grain(top, row));
                const at = top + heading * @as(Point, @splat(thrown));
                point.* = v(at[0], f.lip - drop, at[1]);
            }
            if (column != 0) for (0..drops.len - 1) |row| {
                canvas.facing(previous[row], line[row], line[row + 1], previous[row + 1], toward, color);
            };
            previous = line;
        }
    }

    fn slant(f: *const Fall, corner: ?Point, share: f32) Point {
        return ((corner orelse return .{ 0, 0 }) - f.out) * @as(Point, @splat(share));
    }
};

fn throw(drop: f32) f32 {
    return @min(reach, launch * @sqrt(2 * drop / gravity));
}

fn dot(a: Point, b: Point) f32 {
    return @reduce(.Add, a * b);
}

fn length(a: Point) f32 {
    return @sqrt(dot(a, a));
}

fn meets(a: Point, b: Point) bool {
    return @reduce(.And, @abs(a - b) < @as(Point, @splat(0.001)));
}

fn grain(at: Point, row: usize) f32 {
    const x: i32 = @intFromFloat(@round(at[0] * 64));
    const z: i32 = @intFromFloat(@round(at[1] * 64));
    return calc.scatter(@intCast(@mod(x * 73 + z * 151 + @as(i32, @intCast(row)) * 389, 8191)));
}

test "falls around the short bevels of an inner corner never fold through each other" {
    const upper = terrain.Cell{ .y = 0, .water = terrain.waterRise(1), .wet = true };
    const lower = terrain.Cell{ .y = -terrain.step, .water = terrain.waterRise(0), .wet = true };
    const falls = [_]Fall{
        .between(upper, lower, .{ .{ -0.5, 0 }, .{ -0.12, 0 } }, .{ 0, 1 }),
        .between(upper, lower, .{ .{ -0.12, 0 }, .{ -0.03, 0.03 } }, .{ -1, 1 }),
        .between(upper, lower, .{ .{ -0.03, 0.03 }, .{ 0, 0.12 } }, .{ -1, 1 }),
        .between(upper, lower, .{ .{ 0, 0.12 }, .{ 0, 0.5 } }, .{ -1, 0 }),
    };
    for (&falls) |*fall| {
        const along = (fall.ends[1] - fall.ends[0]) / @as(Point, @splat(fall.run()));
        const from = (fall.miter(&falls, 0) orelse Point{ 0, 0 }) * @as(Point, @splat(reach));
        const to = (fall.miter(&falls, 1) orelse Point{ 0, 0 }) * @as(Point, @splat(reach));
        try std.testing.expect(fall.run() + dot(to - from, along) > 0.05 * fall.run());
    }
}

test "a fall leaves its lip level, arcs clear of the cliff and closes where nothing continues it" {
    const upper = terrain.Cell{ .y = 0, .water = terrain.waterRise(1), .wet = true };
    const lower = terrain.Cell{ .y = -2 * terrain.step, .water = terrain.waterRise(-1), .wet = true };
    const falls = [_]Fall{
        .between(upper, lower, .{ .{ 0, 0 }, .{ 0.5, 0 } }, .{ 0, 1 }),
        .between(upper, lower, .{ .{ 0.5, 0 }, .{ 0.5, -0.5 } }, .{ 1, 0 }),
    };
    var sheets: [falls.len]std.ArrayListUnmanaged(paper.Vertex) = @splat(.{});
    defer for (&sheets) |*sheet| sheet.deinit(std.heap.page_allocator);
    for (&falls, &sheets) |*fall, *sheet| {
        try canvas.record(sheet, Fall.draw, .{ fall, &falls, rl.Color.white });
        var farthest: f32 = 0;
        for (sheet.items) |vertex| {
            const from = Point{ vertex.p.x, vertex.p.z } - fall.ends[0];
            const out = dot(from, fall.out);
            farthest = @max(farthest, out);
            try std.testing.expectEqual([3]f32{ fall.lip, fall.pool, 0 }, vertex.anchor);
            try std.testing.expect(out > -0.0001 and out <= reach + 0.0001);
            try std.testing.expect(vertex.p.y <= fall.lip and vertex.p.y >= fall.pool - sink - 0.0001);
            if (vertex.p.y == fall.lip) try std.testing.expectApproxEqAbs(0, out, 0.0001);
        }
        try std.testing.expect(farthest > slimmest * reach * 0.9);
        const triangles = std.mem.bytesAsSlice([3]paper.Vertex, std.mem.sliceAsBytes(sheet.items));
        for (triangles) |t| {
            const normal = paper.triNormal(t[0].p, t[1].p, t[2].p);
            try std.testing.expect(normal.x * fall.out[0] + normal.y * 0.5 + normal.z * fall.out[1] > 0);
        }
    }
    var shared: usize = 0;
    var loose: usize = 0;
    for (sheets[0].items) |a| {
        if (a.p.x == 0) {
            loose += 1;
            try std.testing.expectEqual(@as(f32, 0), a.p.z);
        }
        if (a.p.x <= 0.5) continue;
        for (sheets[1].items) |b| {
            if (@abs(a.p.x - b.p.x) + @abs(a.p.y - b.p.y) + @abs(a.p.z - b.p.z) < 0.0001) break;
        } else return error.OpenMiter;
        shared += 1;
    }
    try std.testing.expect(shared > 0 and loose > 0);
}
