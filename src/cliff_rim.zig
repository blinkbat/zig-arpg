const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const canvas = @import("canvas.zig");
const paper = @import("paper.zig");
const terrain = arena.terrain;
const Tag = @import("surface_tags.zig").Tag;
const relief = terrain.relief;
const Point = terrain.Point;
const V = rl.Vector3;
const v = V.init;

const least_drop = terrain.step / 2;
const seam_eps = 0.002;
pub const ladder_clearance: f32 = 1;

const Lip = struct {
    reach: f32,
    hang: f32,
    detail: enum { none, grass, pebble } = .none,

    fn of(cover: terrain.Cover) Lip {
        return switch (cover) {
            .moss => .{ .reach = 0.078, .hang = 0.145 },
            .light_grass, .dry_grass => .{ .reach = 0.055, .hang = 0.09, .detail = .grass },
            .pine_duff => .{ .reach = 0.055, .hang = 0.09 },
            .loam, .dirt, .dark_dirt, .fungal_dirt, .dark_fungal_dirt => .{ .reach = 0.043, .hang = 0.085 },
            .sand => .{ .reach = 0.045, .hang = 0.13 },
            .river_gravel => .{ .reach = 0.032, .hang = 0.06, .detail = .pebble },
            .red_clay, .lichen => .{ .reach = 0.032, .hang = 0.06 },
        };
    }
};

const Edge = struct {
    ends: [2]Point,
    out: Point,
    top: [2]f32,
    foot: [2]f32,
    upper: usize,
    lip: Lip,
};

pub const Gatherer = struct {
    g: *const terrain.Ground,
    edges: std.ArrayListUnmanaged(Edge) = .{},
    failed: bool = false,

    pub fn wall(w: *Gatherer, a: usize, b: usize, ends: [2]Point, _: V) void {
        const cells = [2]*const terrain.Cell{ w.g.cells.ref(a), w.g.cells.ref(b) };
        const index = [2]usize{ a, b };
        var y: [2][2]f32 = undefined;
        for (cells, index, &y) |cell, c, *side| for (ends, side) |p, *height| {
            height.* = cell.at(c, p[0], p[1]);
        };
        const up: usize = if (y[0][0] + y[0][1] > y[1][0] + y[1][1]) 0 else 1;
        const down = 1 - up;
        if (cells[up].wet or @max(y[up][0] - y[down][0], y[up][1] - y[down][1]) < least_drop) return;
        const span = ends[1] - ends[0];
        const length = @sqrt(@reduce(.Add, span * span));
        if (length < seam_eps) return;
        const middle = (ends[0] + ends[1]) * @as(Point, @splat(0.5));
        for (w.g.ladders.constSlice()) |ladder| {
            if (@abs(ladder.x - middle[0]) + @abs(ladder.z - middle[1]) < ladder_clearance and @abs(ladder.high - y[up][0]) < terrain.climb) return;
        }
        var out = Point{ span[1] / length, -span[0] / length };
        const inward = terrain.center(index[up]) - middle;
        const beyond = terrain.center(index[down]) - middle;
        if (@reduce(.Add, out * (beyond - inward)) < 0) out = -out;
        w.edges.append(std.heap.page_allocator, .{
            .ends = ends,
            .out = out,
            .top = y[up],
            .foot = y[down],
            .upper = index[up],
            .lip = .of(cells[up].cover),
        }) catch {
            w.failed = true;
        };
    }
};

const Section = struct {
    top: V,
    bend: V,
    base: V,
};

fn section(edges: []const Edge, e: *const Edge, end: usize) Section {
    const at = e.ends[end];
    const top = v(at[0], arena.floor_y + e.top[end], at[1]);
    const flush = Section{ .top = top, .bend = top, .base = top };
    var normal = Point{ 0, 0 };
    var reach: f32 = 0;
    var hang: f32 = 0;
    var drop: f32 = least_drop;
    var count: usize = 0;
    for (edges) |*other| for (other.ends, 0..) |p, i| {
        if (@reduce(.Max, @abs(p - at)) > seam_eps or @abs(other.top[i] - e.top[end]) > seam_eps) continue;
        normal += other.out;
        reach += other.lip.reach;
        hang += other.lip.hang;
        drop = @min(drop, other.top[i] - other.foot[i]);
        count += 1;
    };
    const turn = @sqrt(@reduce(.Add, normal * normal));
    if (count != 2 or turn < 0.1 or drop <= 0) return flush;
    const fullness = (1 + 0.24 * relief.noise(at[0] / 1.6 + 5, at[1] / 1.6 - 9)) * (drop / least_drop);
    const width = 0.5 * reach * fullness * @min(1.3, 2 / turn);
    const depth = 0.5 * hang * fullness;
    const shift = normal * @as(Point, @splat(width / turn));
    return .{
        .top = top,
        .bend = top.add(v(shift[0], -0.22 * depth, shift[1])),
        .base = top.subtract(v(0, depth, 0)),
    };
}

pub fn emit(edges: []const Edge, own: usize) void {
    canvas.texCoord(0, Tag.rim.value());
    defer canvas.setAnchor(.{ 0, 0, 0 });
    for (edges[0..own]) |*e| {
        const a = section(edges, e, 0);
        const b = section(edges, e, 1);
        const middle = (e.ends[0] + e.ends[1]) * @as(Point, @splat(0.5));
        const held = middle + (terrain.center(e.upper) - middle) * @as(Point, @splat(0.4));
        canvas.setAnchor(.{ held[0], held[1], 0 });
        const outward = v(e.out[0], 0, e.out[1]);
        const up = v(e.out[0], 1, e.out[1]);
        if (a.base.y < a.top.y) {
            facet(a.top, b.top, a.bend, up);
            facet(a.bend, b.bend, a.base, outward);
        }
        if (b.base.y < b.top.y) {
            facet(b.top, b.bend, a.bend, up);
            facet(b.bend, b.base, a.base, outward);
        }
        if (a.base.y < a.top.y and b.base.y < b.top.y and a.top.y == b.top.y)
            scatter(e.lip, a.top, b.top, outward);
    }
}

const detail_spacing = 2.4;

fn scatter(lip: Lip, a: V, b: V, outward: V) void {
    if (lip.detail == .none) return;
    const length = a.distance(b);
    if (length < 0.16) return;
    const mid = a.add(b).scale(0.5);
    const x: i32 = @intFromFloat(@round(mid.x * 128));
    const z: i32 = @intFromFloat(@round(mid.z * 128));
    if (0.5 + 0.5 * relief.lattice(x, z) >= length / detail_spacing) return;
    const size = 1 + 0.2 * relief.lattice(x + 23, z);
    const turn = relief.lattice(x, z + 71);
    const root = mid.subtract(outward.scale(0.045));
    if (lip.detail == .pebble) {
        const ring = paper.ringFrom(5, root, 0.069 * size, 0.05 * size, turn);
        paper.fanReversed(canvas.pen, root.add(v(0.014 * turn, 0.038 * size, 0)), &ring, .white);
        paper.fan(canvas.pen, root.subtract(v(0, 0.035 * size, 0)), &ring, .white);
        return;
    }
    const side = calc.leftXZ(outward);
    defer canvas.setRoot(null);
    for ([_]f32{ -1, 0, 1 }) |fan| {
        const reach = size * (0.25 - 0.065 * @abs(fan) + 0.028 * turn * fan);
        const lean = outward.scale(reach).add(side.scale((fan + 0.42 * turn) * 0.13 * size));
        const bend = root.add(lean.scale(0.44)).add(v(0, reach * 0.32, 0));
        const tip = root.add(lean).subtract(v(0, reach * (0.24 + 0.13 * fan), 0));
        const wide = side.scale(0.023 * size);
        const base = root.add(side.scale(fan * 0.038 * size));
        canvas.setRoot(base);
        canvas.tri(base, bend.add(wide), bend.subtract(wide), .white);
        canvas.tri(bend.subtract(wide), bend.add(wide), tip, .white);
    }
}

fn facet(a: V, b: V, c: V, toward: V) void {
    if (paper.triNormal(a, b, c).dotProduct(toward) >= 0) canvas.tri(a, b, c, .white) else canvas.tri(c, b, a, .white);
}

fn testCliffs(ground: *terrain.Ground, cover: terrain.Cover) !void {
    const world = @import("world.zig");
    var map = world.World{ .floor_w = 24, .floor_d = 24 };
    defer map.deinit();
    map.fill(.cover, cover);
    var painted = map.cells();
    while (painted.next()) |c| {
        const x, const z = terrain.center(c);
        if (z < 2 * @sin(x)) map.terrain.levels.put(c, 1);
    }
    ground.buildEditorSurface(&map);
}

test "neighboring edges meet at one lip shape and a loose end tapers to the cliff" {
    const g = try terrain.Ground.create();
    defer g.destroy();
    try testCliffs(g, .moss);
    var gatherer = Gatherer{ .g = g };
    defer gatherer.edges.deinit(std.heap.page_allocator);
    @import("ground_art.zig").walkWalls(g, g.floorWindow(), &gatherer);
    const edges = gatherer.edges.items;
    var joined: usize = 0;
    var loose: usize = 0;
    for (edges) |*e| for (e.ends, 0..) |p, end| {
        const own = section(edges, e, end);
        const mate = for (edges) |*other| {
            if (other == e) continue;
            const i: usize = if (@reduce(.Max, @abs(p - other.ends[0])) <= seam_eps) 0 else if (@reduce(.Max, @abs(p - other.ends[1])) <= seam_eps) 1 else continue;
            break section(edges, other, i);
        } else {
            try std.testing.expectEqual(own.top, own.bend);
            try std.testing.expectEqual(own.top, own.base);
            loose += 1;
            continue;
        };
        joined += 1;
        try std.testing.expectEqual(own, mate);
    };
    try std.testing.expect(joined > 50 and loose > 0);
}

test "every cover follows the cliff top with two slim facets and sparse detail" {
    const g = try terrain.Ground.create();
    defer g.destroy();
    var list = std.ArrayListUnmanaged(paper.Vertex){};
    defer list.deinit(std.heap.page_allocator);
    for (std.enums.values(terrain.Cover)) |cover| {
        try testCliffs(g, cover);
        var gatherer = Gatherer{ .g = g };
        defer gatherer.edges.deinit(std.heap.page_allocator);
        @import("ground_art.zig").walkWalls(g, g.floorWindow(), &gatherer);
        const edges = gatherer.edges.items;
        list.clearRetainingCapacity();
        try canvas.record(&list, emit, .{ edges, edges.len });
        var rim_vertices: usize = 0;
        var length: f32 = 0;
        var swaying: usize = 0;
        for (list.items) |*vertex| {
            try std.testing.expectEqual(Tag.rim.value(), vertex.uv.y);
            try std.testing.expectEqual(terrain.step, g.rise(vertex.anchor[0], vertex.anchor[1]));
            const depth = arena.floor_y + terrain.step - vertex.p.y;
            try std.testing.expect(depth > -0.1 and depth < 0.19);
            swaying += @intFromBool(vertex.arm > 0);
        }
        for (edges) |*e| {
            const span = e.ends[1] - e.ends[0];
            length += @sqrt(@reduce(.Add, span * span));
        }
        for (edges) |*e| for (e.ends, 0..) |p, i| {
            const s = section(edges, e, i);
            if (s.base.y < s.top.y) rim_vertices += 6;
            try std.testing.expectEqual(v(p[0], arena.floor_y + terrain.step, p[1]), s.top);
            try std.testing.expect(s.top.distance(s.bend) < 0.14);
            try std.testing.expectEqual(s.top.x, s.base.x);
            try std.testing.expectEqual(s.top.z, s.base.z);
        };
        try std.testing.expect(rim_vertices > 0);
        const extra = list.items.len - rim_vertices;
        const grass = cover == .light_grass or cover == .dry_grass;
        try std.testing.expectEqual(grass, swaying > 0);
        try std.testing.expectEqual(grass or cover == .river_gravel, extra > 0);
        const group: usize = if (grass) 18 else 30;
        try std.testing.expectEqual(0, extra % group);
        try std.testing.expect(@as(f32, @floatFromInt(extra / group)) < length / 1.5);
    }
}

test "water pouring over an edge and a low lip carry no rim" {
    const world = @import("world.zig");
    const g = try terrain.Ground.create();
    defer g.destroy();
    var map = world.World{ .floor_w = 24, .floor_d = 24 };
    defer map.deinit();
    var painted = map.cells();
    while (painted.next()) |c| {
        if (terrain.center(c)[1] < 0) map.terrain.water.put(c, terrain.WaterKind.clear.storeShallow());
    }
    g.buildEditorSurface(&map);
    var gatherer = Gatherer{ .g = g };
    defer gatherer.edges.deinit(std.heap.page_allocator);
    @import("ground_art.zig").walkWalls(g, g.floorWindow(), &gatherer);
    try std.testing.expectEqual(0, gatherer.edges.items.len);
    painted = map.cells();
    while (painted.next()) |c| {
        if (terrain.center(c)[1] < 0) map.terrain.levels.put(c, 1);
    }
    g.buildEditorSurface(&map);
    @import("ground_art.zig").walkWalls(g, g.floorWindow(), &gatherer);
    try std.testing.expectEqual(0, gatherer.edges.items.len);
}
