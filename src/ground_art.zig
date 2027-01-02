const SceneView = @import("scene_view.zig").View;
const World = @import("world.zig").World;
const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const terrain_grid = @import("terrain_grid.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const terrain = arena.terrain;
const grove_mesh = @import("grove.zig");
const canvas = @import("canvas.zig");
const cave = @import("cave.zig");
const chunk_stream = @import("chunk_stream.zig");
const At = chunk_stream.At;
const Budget = chunk_stream.Budget;
const Ring = chunk_stream.Ring;
const cliff_rim = @import("cliff_rim.zig");
const frame_watch = @import("frame_watch.zig");
const waterfall = @import("waterfall.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");
const workers = @import("workers.zig");
const Part = wardrobe.Part;
const StoneVertex = grove_mesh.Vertex;
const V = rl.Vector3;
const v = V.init;
const Color = rl.Color;
const rgb = canvas.rgb;
const height = canvas.height;
const tri = canvas.tri;
const texCoord = canvas.texCoord;
const quad = canvas.quad;
const faced = canvas.faced;
const facing = canvas.facing;

pub fn previewFloor(part: Part) void {
    const h = 1.5;
    const drop = terrain.step / 2;
    texCoord(part.texCoord(), 0);
    quad(v(-h, 0, -h), v(-h, 0, h), v(h, 0, h), v(h, 0, -h), part.color());
    texCoord(Part.cliff.texCoord(), 0);
    for ([_]f32{ -1, 1 }) |s| {
        facing(v(s * h, 0, -h), v(s * h, 0, h), v(s * h, -drop, h), v(s * h, -drop, -h), v(s, 0, 0), Part.cliff.color());
        facing(v(-h, 0, s * h), v(h, 0, s * h), v(h, -drop, s * h), v(-h, -drop, s * h), v(0, 0, s), Part.cliff.color());
    }
    texCoord(0, 0);
}

const Tag = @import("surface_tags.zig").Tag;

const Flow = enum { sheet, spill, torrent };

pub fn tagFor(kind: terrain.WaterKind, flow: Flow) f32 {
    const tags = std.EnumArray(terrain.WaterKind, std.EnumArray(Flow, Tag)).init(.{
        .clear = .init(.{ .sheet = .water, .spill = .spill, .torrent = .torrent }),
        .murkwater = .init(.{ .sheet = .murkwater, .spill = .murkSpill, .torrent = .murkTorrent }),
        .lava = .init(.{ .sheet = .lava, .spill = .lavaSpill, .torrent = .lavaTorrent }),
        .fungal_soup = .init(.{ .sheet = .soup, .spill = .soupSpill, .torrent = .soupTorrent }),
    });
    return tags.get(kind).get(flow).value();
}
const ground_color = 0xa5a99c;
const cliff_color = Part.cliff.pigment();
const deep_water = @import("liquids.zig").deep_water;
pub const water_foam = [3]f32{ 0.49, 0.59, 0.55 };
const ladder_color = Part.ladder_wood.pigment();
const ladder_iron = Part.ladder_iron.pigment();
const ladder_frame = 0x49545a;
const ladder_collar = 0x656b6b;
const base_y: f32 = -1.26;
pub const plinth_inset: f32 = 0.64;

pub fn bottomOf(g: *const terrain.Ground) f32 {
    return base_y + g.lowest;
}

fn levelQuad(x0: f32, x1: f32, z0: f32, z1: f32, y: f32, color: Color) void {
    quad(v(x0, y, z0), v(x0, y, z1), v(x1, y, z1), v(x1, y, z0), color);
}

fn slab(center: V, size: V, color: Color) void {
    const h = rl.math.vector3Scale(size, 0.5);
    for ([_]f32{ -1, 1 }) |s| {
        const x = center.x + s * h.x;
        facing(v(x, center.y - h.y, center.z - h.z), v(x, center.y + h.y, center.z - h.z), v(x, center.y + h.y, center.z + h.z), v(x, center.y - h.y, center.z + h.z), v(s, 0, 0), color);
        const y = center.y + s * h.y;
        facing(v(center.x - h.x, y, center.z - h.z), v(center.x + h.x, y, center.z - h.z), v(center.x + h.x, y, center.z + h.z), v(center.x - h.x, y, center.z + h.z), v(0, s, 0), color);
        const z = center.z + s * h.z;
        facing(v(center.x - h.x, center.y - h.y, z), v(center.x + h.x, center.y - h.y, z), v(center.x + h.x, center.y + h.y, z), v(center.x - h.x, center.y + h.y, z), v(0, 0, s), color);
    }
}

const cellEdge = terrain.cellEdge;

const Window = terrain.Window;

fn planePoint(p: terrain.Point, y: f32) V {
    return v(p[0], y, p[1]);
}

pub fn waterTag(k: terrain.Cell) f32 {
    return tagFor(k.water_kind, .sheet);
}

pub fn curvedCell(g: *const terrain.Ground, c: usize, sheet: enum { tops, water }) void {
    const m = terrain.center(c);
    const k = g.cells.at(c);
    const color = rgb(if (sheet == .water) deep_water else ground_color);
    const cy = arena.floor_y + (if (sheet == .water) k.water else k.y);
    var rim: [terrain.max_rim_points]V = undefined;
    var len: usize = 0;
    for (0..terrain.turns.len) |n| {
        const corner = planePoint(terrain.cornerOf(c, n), 0);
        const b = g.bend(c, n) orelse {
            rim[len] = corner;
            len += 1;
            continue;
        };
        const outer = g.cells.at(b.outside);
        const oy = arena.floor_y + (if (sheet == .water) outer.water else outer.y);
        for (b.points(n), 0..) |point, i| {
            const p = planePoint(point, 0);
            if (i != 0 and (sheet == .tops or outer.wet)) {
                if (sheet == .water) texCoord(0, waterTag(outer));
                tri(height(corner, oy), height(p, oy), height(rim[len - 1], oy), color);
            }
            rim[len] = p;
            len += 1;
        }
    }
    if (sheet == .tops or k.wet) {
        if (sheet == .water) texCoord(0, waterTag(k));
        for (rim[0..len], 0..) |p, i| {
            const q = rim[(i + 1) % len];
            if (p.x != q.x or p.z != q.z) tri(v(m[0], cy, m[1]), height(p, cy), height(q, cy), color);
        }
    }
}

// Squares follow the relief's nodes so tops, cliffs and scenery rise together.
const TopSquares = struct {
    const node = terrain.relief.cells_per_node;

    g: *const terrain.Ground,
    win: Window,
    shaped: Window,

    fn cells(s: TopSquares, i: usize, j: usize) Window {
        return (Window{ .i0 = i * node, .i1 = i * node + node - 1, .j0 = j * node, .j1 = j * node + node - 1 }).clip(s.win);
    }

    fn level(s: TopSquares, square: Window) ?f32 {
        if ((square.i1 - square.i0 + 1 != node or square.j1 - square.j0 + 1 != node) and !s.even(square.i0 / node, square.j0 / node)) return null;
        if (square.clip(s.shaped).isEmpty()) return 0;
        const first = terrain.index(square.i0, square.j0);
        const y = s.g.cells.at(first).y;
        var it = square.cells();
        while (it.next()) |c| if (s.g.corners.at(c) != 0 or s.g.cells.at(c).sloped() or s.g.cells.at(c).y != y) return null;
        return y;
    }

    fn even(s: TopSquares, i: usize, j: usize) bool {
        return terrain.relief.level(&s.g.relief_heights, i, j);
    }
};

fn emitTops(g: *const terrain.Ground, win: Window) void {
    const fy = arena.floor_y;
    const moss = rgb(ground_color);
    const squares = TopSquares{ .g = g, .win = win, .shaped = if (g.geometryWindow()) |shapes| shapes.grow(1).clip(win) else .empty };
    texCoord(0, Tag.ground.value());
    const node = TopSquares.node;
    for (win.j0 / node..win.j1 / node + 1) |j| {
        var i = win.i0 / node;
        while (i <= win.i1 / node) {
            const square = squares.cells(i, j);
            const start = i;
            i += 1;
            if (squares.level(square)) |y| {
                if (squares.even(start, j)) while (i <= win.i1 / node and squares.even(i, j) and squares.level(squares.cells(i, j)) == y) : (i += 1) {};
                const x0, const x1 = terrain.cellSpan(square.i0, squares.cells(i - 1, j).i1 + 1, g.hx);
                const z0, const z1 = terrain.cellSpan(square.j0, square.j1 + 1, g.hz);
                levelQuad(x0, x1, z0, z1, fy + y, moss);
                continue;
            }
            var it = square.cells();
            while (it.next()) |c| topCell(g, c, moss);
        }
    }
}

fn topCell(g: *const terrain.Ground, c: usize, color: Color) void {
    if (g.corners.at(c) != 0) return curvedCell(g, c, .tops);
    const k = g.cells.at(c);
    const fy = arena.floor_y;
    const i, const j = terrain.coords(c);
    const x0, const x1 = terrain.cellSpan(i, i + 1, g.hx);
    const z0, const z1 = terrain.cellSpan(j, j + 1, g.hz);
    facing(v(x0, fy + k.at(c, x0, z0), z0), v(x0, fy + k.at(c, x0, z1), z1), v(x1, fy + k.at(c, x1, z1), z1), v(x1, fy + k.at(c, x1, z0), z0), v(0, 1, 0), color);
}

fn emitSkirt(g: *const terrain.Ground, win: Window) void {
    const floor = g.floorWindow();
    const bottom = bottomOf(g);
    const cliff = rgb(cliff_color);
    texCoord(0, Tag.cliff.value());
    for ([_]f32{ -1, 1 }) |side| for (std.enums.values(terrain.Axis)) |axis| {
        const along_x = axis == .x;
        const first, const last = if (along_x) .{ win.i0, win.i1 } else .{ win.j0, win.j1 };
        const fixed = if (along_x) (if (side < 0) win.j0 else win.j1) else (if (side < 0) win.i0 else win.i1);
        if (fixed != if (along_x) (if (side < 0) floor.j0 else floor.j1) else (if (side < 0) floor.i0 else floor.i1)) continue;
        const outer = side * if (along_x) g.hz else g.hx;
        const inner = outer - side * plinth_inset;
        const extent = if (along_x) g.hx else g.hz;
        const inner_extent = extent - plinth_inset;
        const outward = if (along_x) v(0, 0, side) else v(side, 0, 0);
        var start = first;
        while (start <= last) {
            const c = if (along_x) terrain.index(start, fixed) else terrain.index(fixed, start);
            const cell = g.cells.at(c);
            var end = start + 1;
            if (!cell.sloped()) while (end <= last) : (end += 1) {
                const next = if (along_x) terrain.index(end, fixed) else terrain.index(fixed, end);
                if (g.cells.at(next).sloped() or g.cells.at(next).y != cell.y) break;
            };
            const a, const b = terrain.cellSpan(start, end, extent);
            const inner_a = std.math.clamp(a, -inner_extent, inner_extent);
            const inner_b = std.math.clamp(b, -inner_extent, inner_extent);
            if (along_x) {
                facing(v(a, arena.floor_y + cell.at(c, a, outer), outer), v(b, arena.floor_y + cell.at(c, b, outer), outer), v(inner_b, bottom, inner), v(inner_a, bottom, inner), outward, cliff);
            } else {
                facing(v(outer, arena.floor_y + cell.at(c, outer, a), a), v(outer, arena.floor_y + cell.at(c, outer, b), b), v(inner, bottom, inner_b), v(inner, bottom, inner_a), outward, cliff);
            }
            start = end;
        }
    };
}

const WallPainter = struct {
    g: *const terrain.Ground,
    openings: []const cave.OpeningCut,
    pouring: bool = false,

    fn wall(w: *WallPainter, a: usize, b: usize, ends: [2]terrain.Point, out: V) void {
        const ka = w.g.cells.ref(a);
        const kb = w.g.cells.ref(b);
        if (ka.pours(kb.*)) return w.sunken(kb, ends, out);
        if (kb.pours(ka.*)) return w.sunken(ka, ends, out.negate());
        cellWall(w.g, a, b, ends, out, rgb(cliff_color), w.openings);
    }

    fn sunken(w: *WallPainter, lower: *const terrain.Cell, ends: [2]terrain.Point, out: V) void {
        w.pouring = true;
        const pool = arena.floor_y + lower.water;
        const bed = arena.floor_y + lower.y;
        wallStrip(planePoint(ends[0], pool), planePoint(ends[1], pool), planePoint(ends[0], bed), planePoint(ends[1], bed), out, rgb(cliff_color), Tag.cliff.value(), w.openings);
    }
};

const FallGatherer = struct {
    // Two edges with both ends beveled and two halves of four corners.
    const cell_walls = 2 * 3 + 2 * terrain.turns.len;
    const span = ground_tile + 2;

    g: *const terrain.Ground,
    falls: std.BoundedArray(waterfall.Fall, span * span * cell_walls) = .{},

    fn wall(w: *FallGatherer, a: usize, b: usize, ends: [2]terrain.Point, out: V) void {
        const ka = w.g.cells.ref(a);
        const kb = w.g.cells.ref(b);
        const toward = terrain.Point{ out.x, out.z };
        if (ka.pours(kb.*)) {
            w.falls.appendAssumeCapacity(.between(ka.*, kb.*, ends, toward));
        } else if (kb.pours(ka.*)) w.falls.appendAssumeCapacity(.between(kb.*, ka.*, ends, -toward));
    }
};

pub fn emitWalls(g: *const terrain.Ground, tile: Window, openings: []const cave.OpeningCut) void {
    var painter = WallPainter{ .g = g, .openings = openings };
    walkWalls(g, tile, &painter);
    if (painter.pouring) emitFalls(g, tile, openings);
}

fn emitFalls(g: *const terrain.Ground, tile: Window, openings: []const cave.OpeningCut) void {
    var gatherer = FallGatherer{ .g = g };
    walkWalls(g, tile, &gatherer);
    const own = gatherer.falls.len;
    walkWallsAround(g, tile, &gatherer);
    const falls = gatherer.falls.constSlice();
    const color = rgb(cliff_color);
    for (falls[0..own]) |*fall| {
        const tag = tagFor(fall.kind, .torrent);
        texCoord(0, tag);
        if (openings.len != 0) {
            const top = [2]V{ planePoint(fall.ends[0], fall.lip), planePoint(fall.ends[1], fall.lip) };
            const foot = [2]V{ height(top[0], fall.pool), height(top[1], fall.pool) };
            const out = v(fall.out[0], 0, fall.out[1]);
            const face = faced(top[0], top[1], foot[1], foot[0], out);
            for (openings) |cut| {
                if (!meetsOpening(&face, out, cut)) continue;
                canvas.setAnchor(.{ fall.lip, fall.pool, 0 });
                wallStrip(top[0], top[1], foot[0], foot[1], out, color, tag, openings);
                canvas.setAnchor(.{ 0, 0, 0 });
                break;
            } else fall.draw(falls, color);
        } else fall.draw(falls, color);
    }
}

fn walkWallsAround(g: *const terrain.Ground, tile: Window, visitor: anytype) void {
    const around = tile.grow(1).clip(g.floorWindow());
    for (around.j0..around.j1 + 1) |j| for (around.i0..around.i1 + 1) |i| {
        if (i >= tile.i0 and i <= tile.i1 and j >= tile.j0 and j <= tile.j1) continue;
        walkWalls(g, .{ .i0 = i, .i1 = i, .j0 = j, .j1 = j }, visitor);
    };
}

fn emitRims(g: *const terrain.Ground, tile: Window, gatherer: *cliff_rim.Gatherer) !void {
    gatherer.edges.clearRetainingCapacity();
    walkWalls(g, tile, gatherer);
    const own = gatherer.edges.items.len;
    if (own != 0) walkWallsAround(g, tile, gatherer);
    if (gatherer.failed) return error.OutOfMemory;
    cliff_rim.emit(gatherer.edges.items, own);
}

pub fn walkWalls(g: *const terrain.Ground, tile: Window, visitor: anytype) void {
    const hx = g.hx;
    const hz = g.hz;
    const floor = g.floorWindow();
    for (tile.j0..tile.j1 + 1) |j| for (tile.i0..tile.i1 + 1) |i| {
        const a = terrain.index(i, j);
        const ka = g.cells.at(a);
        if (g.corners.at(a) != 0) for (0..terrain.turns.len) |corner| {
            const bend = g.bend(a, corner) orelse continue;
            const other = g.cells.at(bend.outside);
            if (ka.y == other.y) continue;
            const points = bend.points(corner);
            const toward = v(bend.sign[0], 0, bend.sign[1]);
            for (points[0..2], points[1..3]) |p, q| {
                visitor.wall(a, bend.outside, .{ p, q }, toward);
            }
        };
        for ([_]bool{ true, false }) |east| {
            if (if (east) i == floor.i1 else j == floor.j1) continue;
            const b = if (east) terrain.index(i + 1, j) else terrain.index(i, j + 1);
            const clipped = if (east) terrain.cellSpan(j, j + 1, hz) else terrain.cellSpan(i, i + 1, hx);
            var ends: [2][2]f32 = if (east)
                .{ .{ cellEdge(i + 1), clipped[0] }, .{ cellEdge(i + 1), clipped[1] } }
            else
                .{ .{ clipped[0], cellEdge(j + 1) }, .{ clipped[1], cellEdge(j + 1) } };
            const out = if (east) v(1, 0, 0) else v(0, 0, 1);
            const kb = g.cells.at(b);
            if (!ka.sloped() and !kb.sloped() and ka.y == kb.y) continue;
            const along: usize = if (east) 1 else 0;
            for (0..2) |end| {
                const s: isize = if (end == 0) -1 else 1;
                const ac = if (east) terrain.turnOf(1, s) else terrain.turnOf(s, 1);
                const bc = if (east) terrain.turnOf(-1, s) else terrain.turnOf(s, -1);
                const a_bend = g.bend(a, ac);
                const bend = a_bend orelse g.bend(b, bc) orelse continue;
                const corner = ends[end];
                ends[end][along] += if (end == 0) bend.profile.cut[along] else -bend.profile.cut[along];
                const left = if (a_bend != null) bend.outside else a;
                const right = if (a_bend != null) b else bend.outside;
                if (g.cells.at(left).y == g.cells.at(right).y and !g.cells.at(left).sloped() and !g.cells.at(right).sloped()) continue;
                const span: [2]terrain.Point = if (end == 0) .{ corner, ends[end] } else .{ ends[end], corner };
                visitor.wall(left, right, span, out);
            }
            if (ends[0][along] >= ends[1][along]) continue;
            visitor.wall(a, b, ends, out);
        }
    };
}

fn cellWall(g: *const terrain.Ground, a: usize, b: usize, ends: [2]terrain.Point, out: V, cliff: Color, openings: []const cave.OpeningCut) void {
    const ka = g.cells.at(a);
    const kb = g.cells.at(b);
    const p, const q = ends;
    const fy = arena.floor_y;
    const a0 = planePoint(p, fy + ka.at(a, p[0], p[1]));
    const a1 = planePoint(q, fy + ka.at(a, q[0], q[1]));
    const b0 = planePoint(p, fy + kb.at(b, p[0], p[1]));
    const b1 = planePoint(q, fy + kb.at(b, q[0], q[1]));
    if (ka.shallow and spillWall(ka, kb, b0, b1, out, openings)) return;
    if (kb.shallow and spillWall(kb, ka, a0, a1, out.negate(), openings)) return;
    wallStrip(a0, a1, b0, b1, out, cliff, faceTag(ka, kb, @max(@abs(a0.y - b0.y), @abs(a1.y - b1.y))), openings);
}

fn spillWall(source: terrain.Cell, lower: terrain.Cell, p: V, q: V, out: V, openings: []const cave.OpeningCut) bool {
    const lip = arena.floor_y + source.water;
    if (!source.wet or lower.water >= source.water or @min(p.y, q.y) >= lip) return false;
    const a, const b = if (p.y <= q.y) .{ p, q } else .{ q, p };
    const cliff = rgb(cliff_color);
    const pool = arena.floor_y + lower.water;
    const tag = tagFor(source.water_kind, .spill);
    var start = a;
    if (a.y < pool) {
        const end = if (b.y > pool) rl.math.vector3Lerp(a, b, (pool - a.y) / (b.y - a.y)) else b;
        wallStrip(height(a, pool), height(end, pool), a, end, out, cliff, Tag.cliff.value(), openings);
        wallStrip(height(a, lip), height(end, lip), height(a, pool), height(end, pool), out, cliff, tag, openings);
        if (b.y <= pool) return true;
        start = height(end, pool);
    }
    var end = b;
    if (b.y > lip) {
        end = rl.math.vector3Lerp(a, b, (lip - a.y) / (b.y - a.y));
        const bed = arena.floor_y + source.y;
        wallStrip(height(end, bed), height(b, bed), end, b, out, cliff, faceTag(source, lower, b.y - bed), openings);
    }
    wallStrip(height(start, lip), height(end, lip), start, end, out, cliff, tag, openings);
    return true;
}

fn faceTag(ka: terrain.Cell, kb: terrain.Cell, drop: f32) f32 {
    return if ((ka.shallow or kb.shallow) and drop <= terrain.climb) Tag.ground.value() else Tag.cliff.value();
}

test "a shallow bed's lip is ground and a taller drop stays cliff" {
    const shallow = terrain.Cell{ .y = -terrain.shallow_depth, .shallow = true };
    try std.testing.expectEqual(Tag.ground.value(), faceTag(shallow, .{}, terrain.shallow_depth));
    try std.testing.expectEqual(Tag.cliff.value(), faceTag(shallow, .{ .y = -terrain.step }, terrain.step - terrain.shallow_depth));
    try std.testing.expectEqual(Tag.cliff.value(), faceTag(.{}, .{ .y = -0.2 }, 0.2));
}

test "water and lava spills stop at the receiving waterline and leave submerged cliff below" {
    const fy = arena.floor_y;
    const p = v(0, fy - terrain.step, 0);
    const q = v(1, p.y, 0);
    const out = v(0, 0, 1);
    const pond = terrain.Cell{ .y = -terrain.step, .water = terrain.waterRise(0), .wet = true };
    for (std.enums.values(terrain.WaterKind), [_]f32{ Tag.spill.value(), Tag.murkSpill.value(), Tag.lavaSpill.value(), Tag.soupSpill.value() }) |kind, tag| {
        const source = terrain.Cell{ .y = -terrain.shallow_depth, .water = 0, .wet = true, .shallow = true, .water_kind = kind };
        var list = std.ArrayListUnmanaged(StoneVertex){};
        defer list.deinit(std.heap.page_allocator);
        const Draw = struct {
            fn bank(k: terrain.Cell, other: terrain.Cell, a: V, b: V, toward: V) !void {
                try std.testing.expect(spillWall(k, other, a, b, toward, &.{}));
            }
        };
        try canvas.record(&list, Draw.bank, .{ source, pond, p, q, out });
        try std.testing.expectEqual(12, list.items.len);
        for (list.items[0..6]) |vert| {
            try std.testing.expectEqual(Tag.cliff.value(), vert.uv.y);
            try std.testing.expectEqual([3]f32{ vert.p.x, vert.p.y, paper.material_anchor_offset + 1 }, vert.anchor);
            try std.testing.expect(vert.p.y <= fy + pond.water);
        }
        for (list.items[6..]) |vert| {
            try std.testing.expectEqual(tag, vert.uv.y);
            try std.testing.expectEqual([3]f32{ 0, 0, 0 }, vert.anchor);
            try std.testing.expect(vert.p.y == fy + pond.water or vert.p.y == fy);
        }
        list.clearRetainingCapacity();
        try canvas.record(&list, Draw.bank, .{ source, terrain.Cell{}, height(q, fy + terrain.step), p, out });
        try std.testing.expect(list.items.len > 0);
        for (list.items) |vert| {
            if (vert.uv.y == tag) {
                try std.testing.expect(vert.p.x <= 0.5 and vert.p.y <= fy + 0.0001);
            } else {
                try std.testing.expect(vert.p.x >= 0.5);
            }
        }
        try std.testing.expect(!spillWall(source, source, p, q, out, &.{}));
        try std.testing.expect(!spillWall(source, .{}, height(p, fy), height(q, fy), out, &.{}));
    }
}

test "deep water leaves its cliff as one torrent across mesh tiles in every liquid" {
    const g = try terrain.Ground.create();
    defer g.destroy();
    for (std.enums.values(terrain.WaterKind)) |kind| {
        var map = World{};
        defer map.deinit();
        terrain.paint(&map, -8, 8, -8, 0, 1);
        terrain.paint(&map, -6, 6, -4, 0, 0);
        terrain.paint(&map, -6, 6, 0, 4, -1);
        var painted = map.cells();
        while (painted.next()) |c| {
            const x, const z = terrain.center(c);
            if (@abs(x) < 6 and @abs(z) < 4) map.terrain.water.put(c, kind.store(map.terrain.levels.at(c) + 1));
        }
        g.buildEditorSurface(&map);
        try std.testing.expect(g.pouring() and !g.stranded_water);
        var list = std.ArrayListUnmanaged(StoneVertex){};
        defer list.deinit(gpa);
        var items = std.ArrayListUnmanaged(grove_mesh.Item){};
        defer items.deinit(gpa);
        const openings: []const cave.OpeningCut = &.{};
        try canvas.record(&list, emitTiles, .{ g, &list, &items, g.shape_window.?.grow(1), ground_tile, emitWalls, .{openings} });
        const pool = arena.floor_y + terrain.waterRise(0);
        var feet: usize = 0;
        for (list.items) |vertex| {
            try std.testing.expect(vertex.uv.y != tagFor(kind, .spill));
            if (vertex.uv.y != tagFor(kind, .torrent)) continue;
            try std.testing.expectEqual([3]f32{ arena.floor_y + terrain.waterRise(1), pool, 0 }, vertex.anchor);
            if (vertex.p.y >= pool or @abs(vertex.p.x) > 5) continue;
            try std.testing.expect(vertex.p.z > waterfall.reach / 2 and vertex.p.z <= waterfall.reach);
            feet += 1;
        }
        try std.testing.expect(feet > 0);
    }
}

const WallPolygon = std.BoundedArray(V, 4 + cave.OpeningCut.vertex_count);

fn splitWall(face: []const V, point: V, inward: V, inside: *WallPolygon, outside: *WallPolygon) void {
    var a = face[face.len - 1];
    var da = inward.dotProduct(a.subtract(point));
    for (face) |b| {
        const db = inward.dotProduct(b.subtract(point));
        if ((da < 0 and db > 0) or (da > 0 and db < 0)) {
            const edge = rl.math.vector3Lerp(a, b, da / (da - db));
            inside.appendAssumeCapacity(edge);
            outside.appendAssumeCapacity(edge);
        }
        if (db >= 0) inside.appendAssumeCapacity(b);
        if (db <= 0) outside.appendAssumeCapacity(b);
        a = b;
        da = db;
    }
}

fn meetsOpening(face: []const V, toward: V, cut: cave.OpeningCut) bool {
    if (toward.dotProduct(cut.into) != -1 or toward.dotProduct(face[0].subtract(cut.foot)) != 0) return false;
    const across = calc.rightXZ(cut.into);
    var left = std.math.inf(f32);
    var right = -left;
    var bottom = left;
    var top = right;
    for (face) |p| {
        const local = p.subtract(cut.foot);
        const x = local.dotProduct(across);
        left = @min(left, x);
        right = @max(right, x);
        bottom = @min(bottom, local.y);
        top = @max(top, local.y);
    }
    return left < cut.half and right > -cut.half and bottom < arena.floor_y + cave.height and top > arena.floor_y;
}

fn wallAroundOpenings(pen: canvas.Pen, face: []const V, toward: V, openings: []const cave.OpeningCut, color: Color) void {
    for (openings, 0..) |cut, i| {
        if (!meetsOpening(face, toward, cut)) continue;
        const rim = cut.rim(0);
        var remaining: WallPolygon = .{};
        remaining.appendSliceAssumeCapacity(face);
        for (rim, 0..) |a, j| {
            const b = rim[(j + 1) % rim.len];
            const inward = toward.crossProduct(b.subtract(a));
            var inside: WallPolygon = .{};
            var outside: WallPolygon = .{};
            splitWall(remaining.constSlice(), a, inward, &inside, &outside);
            const fragment = outside.constSlice();
            if (fragment.len >= 3) {
                for (fragment[1 .. fragment.len - 1], fragment[2..]) |p, q| {
                    wallAroundOpenings(pen, &.{ fragment[0], p, q }, toward, openings[i + 1 ..], color);
                }
            }
            if (inside.len < 3) break;
            remaining = inside;
        }
        return;
    }
    for (face[1 .. face.len - 1], face[2..]) |p, q| pen.tri(face[0], p, q, color);
}

fn wallStrip(a0: V, a1: V, b0: V, b1: V, out: V, color: Color, tag: f32, openings: []const cave.OpeningCut) void {
    const d0 = a0.y - b0.y;
    const d1 = a1.y - b1.y;
    if (@max(@abs(d0), @abs(d1)) <= 0.0001) return;
    texCoord(0, tag);
    const along_z = @abs(a1.z - a0.z) > @abs(a1.x - a0.x) + terrain.touch_eps;
    const pen = canvas.Pen{ .projection = if (tag != Tag.cliff.value()) .none else if (along_z) .zy else .xy };
    if (d0 * d1 < 0) {
        const middle = rl.math.vector3Lerp(a0, a1, d0 / (d0 - d1));
        const toward = if (d0 > 0) out else out.negate();
        if (paper.triNormal(a0, middle, b0).dotProduct(toward) >= 0) {
            pen.tri(a0, middle, b0, color);
            pen.tri(a1, b1, middle, color);
        } else {
            pen.tri(b0, middle, a0, color);
            pen.tri(middle, b1, a1, color);
        }
        return;
    }
    const toward = if (d0 + d1 > 0) out else out.negate();
    const face = faced(a0, a1, b1, b0, toward);
    if (openings.len == 0) {
        paper.quad(pen, face[0], face[1], face[2], face[3], color);
    } else wallAroundOpenings(pen, &face, toward, openings, color);
}

test "diagonal cliff strips keep one texture projection across both triangles" {
    var list = std.ArrayListUnmanaged(StoneVertex){};
    defer list.deinit(std.heap.page_allocator);
    const openings: []const cave.OpeningCut = &.{};
    const a = v(94, 3, -72);
    for ([_]V{ v(94.125, 2, -72.125), v(94.0625, 2, -71.875) }, 0..) |b, i| {
        list.clearRetainingCapacity();
        try canvas.record(&list, wallStrip, .{ a, b, height(a, 0), height(b, 0), v(1, 0, 1), rgb(cliff_color), Tag.cliff.value(), openings });
        try std.testing.expectEqual(6, list.items.len);
        for (list.items) |vertex| {
            const u = if (i == 0) vertex.p.x else vertex.p.z;
            try std.testing.expectEqual([3]f32{ u, vertex.p.y, paper.material_anchor_offset + 1 }, vertex.anchor);
            try std.testing.expectEqual(rl.Vector2.init(0, Tag.cliff.value()), vertex.uv);
        }
    }
}

test "crossing wall heights meet at a shared point with opposite faces" {
    var list = std.ArrayListUnmanaged(StoneVertex){};
    defer list.deinit(std.heap.page_allocator);
    const openings: []const cave.OpeningCut = &.{};
    try canvas.record(&list, wallStrip, .{ v(0, 0, 0), v(1, 3, 0), v(0, 1, 0), v(1, 1, 0), v(0, 0, 1), rgb(cliff_color), Tag.cliff.value(), openings });
    try std.testing.expectEqual(6, list.items.len);
    const faces = std.mem.bytesAsSlice([3]StoneVertex, std.mem.sliceAsBytes(list.items));
    for (faces, 0..) |face, i| {
        const normal = paper.triNormal(face[0].p, face[1].p, face[2].p);
        try std.testing.expect(if (i == 0) normal.z < 0 else normal.z > 0);
        for (face) |p| {
            if (p.p.x != 0 and p.p.x != 1) {
                try std.testing.expectApproxEqAbs(@as(f32, 1.0 / 3.0), p.p.x, 1e-6);
                try std.testing.expectApproxEqAbs(@as(f32, 1), p.p.y, 1e-6);
            }
        }
    }
    list.clearRetainingCapacity();
    try canvas.record(&list, wallStrip, .{ v(0, 1, 0), v(1, 0, 0), v(0, 0, 0), v(1, 0, 0), v(0, 0, 1), rgb(cliff_color), Tag.cliff.value(), openings });
    const tip = std.mem.bytesAsSlice([3]StoneVertex, std.mem.sliceAsBytes(list.items));
    var nonzero: usize = 0;
    for (tip) |face| {
        const normal = paper.triNormal(face[0].p, face[1].p, face[2].p);
        try std.testing.expect(normal.z >= 0);
        nonzero += @intFromBool(normal.z > 0);
    }
    try std.testing.expectEqual(1, nonzero);
}

fn emitLadder(l: terrain.Ladder, band: wardrobe.Band) void {
    const Ladder = terrain.Ladder;
    const f = LadderFrame{ .ladder = l };
    const wood = rgb(ladder_color);
    texCoord(wardrobe.bandOffset(band), 0.2);
    const high = @max(l.high, l.low + 0.6) + Ladder.lip_rise;
    const half = Ladder.rail_half_span;
    const out = Ladder.rail_inset;
    for ([_]f32{ -half, half }) |s| f.box(v(s, (l.low + high) / 2, out), v(0.06, high - l.low, 0.06), wood);
    var y = l.low + Ladder.first_rung;
    while (y < high - 0.1) : (y += Ladder.rung_spacing) f.box(v(0, y, out), v(2 * half, Ladder.rung_thickness, 0.04), wood);
}

const LadderFrame = struct {
    ladder: terrain.Ladder,

    fn at(f: LadderFrame, across: f32, y: f32, out: f32) V {
        const l = f.ladder;
        const p = l.back(out);
        return v(p[0] - l.dz * across, arena.floor_y + y, p[1] + l.dx * across);
    }

    fn box(f: LadderFrame, center: V, size: V, color: Color) void {
        const l = f.ladder;
        slab(f.at(center.x, center.y, center.z), v(@abs(l.dz) * size.x + @abs(l.dx) * size.z, size.y, @abs(l.dx) * size.x + @abs(l.dz) * size.z), color);
    }

    fn wheel(f: LadderFrame, center: V, radius: f32, thickness: f32, color: Color) void {
        const sides = 8;
        const near = center.x - thickness / 2;
        const far = center.x + thickness / 2;
        const axis = f.at(1, 0, 0).subtract(f.at(0, 0, 0));
        for (0..sides) |i| {
            const a = calc.Turn.of(360 * calc.number(i) / sides);
            const b = calc.Turn.of(360 * calc.number(i + 1) / sides);
            const ay = center.y + a.s * radius;
            const az = center.z + a.c * radius;
            const by = center.y + b.s * radius;
            const bz = center.z + b.c * radius;
            const rim = f.at(center.x, (ay + by) / 2, (az + bz) / 2).subtract(f.at(center.x, center.y, center.z));
            facing(f.at(near, ay, az), f.at(far, ay, az), f.at(far, by, bz), f.at(near, by, bz), rim, color);
            for ([_]f32{ near, far }, [_]f32{ -1, 1 }) |x, side| {
                const hub = f.at(x, center.y, center.z);
                facing(hub, f.at(x, ay, az), f.at(x, by, bz), hub, axis.scale(side), color);
            }
        }
    }
};

fn emitTelescopic(l: terrain.Ladder, section: usize, band: wardrobe.Band) void {
    const Ladder = terrain.Ladder;
    const stack = l.stack();
    const movers = stack.sections() - 1;
    const f = LadderFrame{ .ladder = l };
    const iron = rgb(ladder_iron);
    const frame = rgb(ladder_frame);
    const collar = rgb(ladder_collar);
    texCoord(wardrobe.bandOffset(band), 0.2);

    const fixed = section == 0;
    const swell = if (movers == 0) 1 else 1 - calc.number(section) / calc.number(movers);
    const thick = 0.05 + 0.04 * swell;
    const rung_swell = 0.012 * swell;
    const sleeve = thick + 0.03;
    const low = stack.foot(section);
    const high = if (fixed) l.high + Ladder.lip_rise else stack.foot(section - 1);
    const rail_top = if (fixed) high else high + 0.1;
    const half = Ladder.rail_half_span;
    const out = Ladder.rail_inset;

    for ([_]f32{ -half, half }) |side| {
        f.box(v(side, (low + rail_top) / 2, out), v(thick, rail_top - low, thick), if (section % 2 == 0) frame else iron);
        f.box(v(side, low + 0.045, out), v(sleeve, 0.09, sleeve), collar);
    }
    const first: usize = @intFromFloat(@round((low - l.low) / Ladder.rung_spacing));
    var i = first;
    while (true) : (i += 1) {
        const y = l.low + Ladder.first_rung + calc.number(i) * Ladder.rung_spacing;
        if (y >= high - if (fixed) @as(f32, 0.1) else 0) break;
        f.box(v(0, y, out), v(2 * half, Ladder.rung_thickness + rung_swell, 0.04 + rung_swell), iron);
    }
    if (!fixed) return;

    const landing = -0.34;
    for ([_]f32{ -half, half }) |side| {
        f.box(v(side, high, (out + landing) / 2), v(thick, thick, out - landing + thick), frame);
        f.box(v(side, (l.high + high) / 2, landing), v(thick, high - l.high, thick), frame);
        f.box(v(side, l.high + 0.02, landing), v(0.2, 0.04, 0.2), collar);
    }
    const drum = v(half + 0.16, high - 0.06, -0.12);
    f.box(v(drum.x, (l.high + drum.y) / 2, drum.z), v(0.05, drum.y - l.high, 0.09), frame);
    f.box(v(half + 0.08, drum.y, drum.z), v(0.2, 0.05, 0.05), frame);
    f.wheel(v(drum.x + 0.05, drum.y, drum.z), 0.17, 0.05, iron);
    f.wheel(v(drum.x + 0.09, drum.y, drum.z), 0.06, 0.05, collar);
    f.box(v(drum.x + 0.13, drum.y + 0.17, drum.z), v(0.035, 0.38, 0.05), frame);
    f.box(v(drum.x + 0.17, drum.y + 0.35, drum.z), v(0.14, 0.05, 0.05), collar);
}

pub fn previewLadder(part: Part) void {
    const raised = part == .ladder_iron;
    const l = terrain.Ladder{ .x = 0, .z = 0, .dx = 0, .dz = -1, .low = -arena.floor_y, .high = 1.75 - arena.floor_y, .foot = 0, .top = 0, .raised = raised };
    if (raised) {
        for (0..l.stack().sections()) |section| emitTelescopic(l, section, l.part().band());
    } else emitLadder(l, l.part().band());
    texCoord(0, 0);
}

const SectionId = packed struct(u32) { ladder: u16, section: u16 };

const top_tile = terrain_grid.chunk_cells;
pub const ground_tile = 8;

const Openings = std.BoundedArray(cave.OpeningCut, arena.PlacementCap.caves.limit());
const LadderBands = struct {
    version: ?u64 = null,
    bands: [terrain.max_ladders]wardrobe.Band = @splat(Part.ladder_wood.band()),

    fn update(cache: *LadderBands, g: *const terrain.Ground, cuts: *const wardrobe.Cuts) ChunkSheets {
        var changed = ChunkSheets.initEmpty();
        cache.version = g.ladder_version;
        for (g.ladders.constSlice(), 0..) |*ladder, i| {
            const band = cuts.bandFor(ladder.part(), ladder.look);
            if (!ladder.look.empty() and band == ladder.part().band()) cache.version = null;
            if (cache.bands[i] != band) changed.insert(if (ladder.raised) .hanging else .ladders);
            cache.bands[i] = band;
        }
        return changed;
    }
};

const GroundMesh = struct {
    serial: u64 = 0,
    shape_serial: u64 = 0,
    cover_version: u64 = 0,
    ladders: LadderBands = .{},
    openings: Openings = .{},
};

const ChunkSheet = enum { skirt, walls, ladders, tops, rims, hanging };
const ChunkSheets = std.EnumSet(ChunkSheet);
const Piece = struct {
    key: ?u64 = null,
    batch: grove_mesh.Batch = .{},
    bounds: ?paper.Bounds = null,

    fn tileBounds(items: []const grove_mesh.Item) ?paper.Bounds {
        return if (items.len < 2) null else grove_mesh.tileBounds(items);
    }

    fn visible(piece: *const Piece, view: SceneView) bool {
        const b = piece.bounds orelse return piece.batch.items.len != 0;
        const sway = if (view == .ortho or view == .perspective) piece.batch.max_sway else 0;
        return view.seesRaised(b.center, b.radius + sway);
    }
};

const Chunk = struct {
    pieces: std.EnumArray(ChunkSheet, Piece) = .initFill(.{}),

    fn complete(chunk: *const Chunk) bool {
        for (&chunk.pieces.values) |*piece| if (!piece.batch.complete()) return false;
        return true;
    }

    fn bytes(chunk: *const Chunk) usize {
        var sum: usize = 0;
        for (&chunk.pieces.values) |*piece| sum += piece.batch.bytes() + std.mem.sliceAsBytes(piece.batch.items).len;
        return sum;
    }

    fn deinit(chunk: *Chunk) void {
        for (&chunk.pieces.values) |*piece| piece.batch.deinit();
        chunk.* = .{};
    }
};

const Rung = struct { index: u16, ladder: terrain.Ladder, band: wardrobe.Band };

const Inputs = struct {
    ground: *const terrain.Ground,
    openings: []const cave.OpeningCut = &.{},
    bands: []const wardrobe.Band,

    const reach = 2;

    fn window(from: Inputs, at: At) Window {
        return at.window().clip(from.ground.floorWindow());
    }

    fn cuts(cut: cave.OpeningCut, win: Window) bool {
        const radius = cut.half + terrain.cell;
        return !Window.around(cut.foot.x, cut.foot.z, radius, radius).clip(win).isEmpty();
    }

    fn clears(ladder: *const terrain.Ladder, win: Window) bool {
        const radius = cliff_rim.ladder_clearance + terrain.cell;
        return !Window.around(ladder.x, ladder.z, radius, radius).clip(win.grow(1)).isEmpty();
    }

    fn key(from: Inputs, sheet: ChunkSheet, at: At) u64 {
        const Source = extern struct { y: f32, slope: [2]f32, corners: u32, water: f32, cover: i8, wet: bool, even: bool, kind: u8 };
        const g = from.ground;
        const win = from.window(at);
        const floor = g.floorWindow();
        const near = win.grow(reach);
        const edge = near.i0 <= floor.i0 or near.i1 >= floor.i1 or near.j0 <= floor.j0 or near.j1 >= floor.j1;
        var hash = std.hash.Wyhash.init(0);
        if (edge) hash.update(std.mem.asBytes(&[2]f32{ g.hx, g.hz }));
        switch (sheet) {
            .skirt => {
                if (!edge) return hash.final();
                hash.update(std.mem.asBytes(&g.lowest));
            },
            .walls => for (from.openings) |cut| {
                if (cuts(cut, win)) hash.update(std.mem.asBytes(&cut));
            },
            .rims => for (g.ladders.constSlice()) |*ladder| {
                if (clears(ladder, win)) hash.update(std.mem.asBytes(&[3]f32{ ladder.x, ladder.z, ladder.high }));
            },
            .ladders, .hanging => {
                for (g.ladders.constSlice(), 0..) |*ladder, i| {
                    if (ladder.raised != (sheet == .hanging) or !std.meta.eql(At.of(ladder.x, ladder.z), at)) continue;
                    hash.update(std.mem.asBytes(&[_]f32{ ladder.x, ladder.z, ladder.dx, ladder.dz, ladder.low, ladder.high }));
                    hash.update(std.mem.asBytes(&from.bands[i]));
                    if (sheet == .hanging) hash.update(std.mem.asBytes(&i));
                }
                return hash.final();
            },
            .tops => {},
        }
        var line: [top_tile + 2 * reach]Source = undefined;
        for (near.j0..near.j1 + 1) |j| {
            for (line[0..near.columns()], near.i0..) |*source, i| {
                const c = terrain.index(i, j);
                const k = g.cells.ref(c);
                source.* = .{
                    .y = k.y,
                    .slope = .{ k.gx, k.gz },
                    .corners = g.corners.at(c),
                    .water = if (sheet == .walls) k.water else 0,
                    .kind = if (sheet == .walls) @as(u8, @intFromEnum(k.water_kind)) * 2 + @as(u8, @intFromBool(k.shallow)) else 0,
                    .cover = if (sheet == .rims) @intFromEnum(k.cover) else 0,
                    .wet = k.wet,
                    .even = sheet == .tops and terrain.relief.level(&g.relief_heights, i / TopSquares.node, j / TopSquares.node),
                };
            }
            hash.update(std.mem.sliceAsBytes(line[0..near.columns()]));
        }
        return hash.final();
    }
};

const gpa = std.heap.page_allocator;

// Holds copies of all it reads, so it can run on any thread while the map changes.
const Bake = struct {
    at: At,
    window: Window,
    ground: *terrain.Ground,
    openings: std.ArrayListUnmanaged(cave.OpeningCut) = .{},
    rungs: std.ArrayListUnmanaged(Rung) = .{},
    keys: std.EnumArray(ChunkSheet, ?u64),
    chunk: Chunk = .{},
    edits: u64,

    const Keys = @FieldType(Bake, "keys");

    fn keysOf(from: Inputs, at: At, sheets: ChunkSheets) Keys {
        var keys = Keys.initFill(null);
        var it = sheets.iterator();
        while (it.next()) |sheet| keys.set(sheet, from.key(sheet, at));
        return keys;
    }

    fn create(from: Inputs, at: At, keys: Keys, edits: u64) !*Bake {
        const window = from.window(at);
        const b = try gpa.create(Bake);
        errdefer gpa.destroy(b);
        b.* = .{ .at = at, .window = window, .ground = try from.ground.excerpt(window.grow(Inputs.reach)), .keys = keys, .edits = edits };
        errdefer b.release();
        for (from.openings) |cut| if (Inputs.cuts(cut, window)) try b.openings.append(gpa, cut);
        for (from.ground.ladders.constSlice(), 0..) |*ladder, i| {
            if (std.meta.eql(At.of(ladder.x, ladder.z), at)) try b.rungs.append(gpa, .{ .index = @intCast(i), .ladder = ladder.*, .band = from.bands[i] });
            if (Inputs.clears(ladder, window)) b.ground.ladders.appendAssumeCapacity(ladder.*);
        }
        return b;
    }

    fn release(b: *Bake) void {
        b.chunk.deinit();
        b.openings.deinit(gpa);
        b.rungs.deinit(gpa);
        b.ground.destroy();
    }

    fn destroy(b: *Bake) void {
        b.release();
        gpa.destroy(b);
    }

    fn run(b: *Bake) !void {
        for (std.enums.values(ChunkSheet)) |sheet| {
            const key = b.keys.get(sheet) orelse continue;
            var list = std.ArrayListUnmanaged(StoneVertex){};
            defer list.deinit(gpa);
            var items = std.ArrayListUnmanaged(grove_mesh.Item){};
            defer items.deinit(gpa);
            try canvas.record(&list, emitPiece, .{ b, sheet, &list, &items });
            const batch = try grove_mesh.Batch.take(&list, &items);
            b.chunk.pieces.set(sheet, .{ .key = key, .batch = batch, .bounds = Piece.tileBounds(batch.items) });
        }
    }

    fn load(b: ?*Bake, _: At) anyerror!*Bake {
        errdefer b.?.destroy();
        try b.?.run();
        return b.?;
    }

    fn discard(b: **Bake) void {
        b.*.destroy();
    }

    fn emitPiece(b: *const Bake, sheet: ChunkSheet, list: *std.ArrayListUnmanaged(StoneVertex), items: *std.ArrayListUnmanaged(grove_mesh.Item)) !void {
        const g = b.ground;
        switch (sheet) {
            .skirt => try emitTiles(g, list, items, b.window, top_tile, emitSkirt, .{}),
            .walls => if (g.shape_window) |shape| try emitTiles(g, list, items, b.window.clip(shape.grow(1)), ground_tile, emitWalls, .{b.openings.items}),
            .tops => try emitTiles(g, list, items, b.window, top_tile, emitTops, .{}),
            .rims => if (g.shape_window) |shape| {
                var gatherer = cliff_rim.Gatherer{ .g = g };
                defer gatherer.edges.deinit(gpa);
                try emitTiles(g, list, items, b.window.clip(shape.grow(1)), ground_tile, emitRims, .{&gatherer});
            },
            .ladders => for (b.rungs.items) |*rung| {
                if (rung.ladder.raised) continue;
                const first = list.items.len;
                emitLadder(rung.ladder, rung.band);
                try grove_mesh.appendItem(items, list.items, first);
            },
            .hanging => for (b.rungs.items) |*rung| {
                if (!rung.ladder.raised) continue;
                for (0..rung.ladder.stack().sections()) |section| {
                    const first = list.items.len;
                    emitTelescopic(rung.ladder, section, rung.band);
                    var item = grove_mesh.itemFrom(list.items, first) orelse continue;
                    item.id = @bitCast(SectionId{ .ladder = rung.index, .section = @intCast(section) });
                    try items.append(gpa, item);
                }
            },
        }
    }
};

const ChunkStream = struct {
    held: std.AutoArrayHashMapUnmanaged(At, Chunk) = .{},
    loader: chunk_stream.Loader(?*Bake, *Bake, Bake.load, Bake.discard) = .{},
    wanted: std.ArrayListUnmanaged(At) = .{},
    urgent: std.ArrayListUnmanaged(At) = .{},
    drawn: std.ArrayListUnmanaged(*const grove_mesh.Batch) = .{},
    edits: u64 = 0,
    late: usize = 0,

    pub fn has(s: *const ChunkStream, at: At) bool {
        return s.held.contains(at);
    }

    fn update(s: *ChunkStream, from: Inputs, sheets: ChunkSheets, rim_rows: ?[2]usize, ring: Ring, budget: *Budget) !bool {
        const area = chunk_stream.Area.ofFloor(from.ground.hx, from.ground.hz);
        s.trim(area, ring);
        const refreshed = try s.refresh(from, sheets, rim_rows);
        return try s.follow(from, area, ring, budget) or refreshed;
    }

    fn trim(s: *ChunkStream, area: chunk_stream.Area, ring: Ring) void {
        var i = s.held.count();
        while (i > 0) {
            i -= 1;
            const at = s.held.keys()[i];
            if (area.index(at) != null and (area.whole() or ring.keeps(at))) continue;
            s.held.values()[i].deinit();
            s.held.swapRemoveAt(i);
        }
    }

    fn refresh(s: *ChunkStream, from: Inputs, sheets: ChunkSheets, rim_rows: ?[2]usize) !bool {
        if (sheets.count() == 0) return false;
        s.edits += 1;
        var bakes = std.ArrayListUnmanaged(*Bake){};
        defer {
            for (bakes.items) |b| b.destroy();
            bakes.deinit(gpa);
        }
        const Compare = struct {
            from: Inputs,
            sheets: ChunkSheets,
            rim_rows: ?[2]usize,
            held: *const @FieldType(ChunkStream, "held"),
            changed: []Bake.Keys,

            fn run(job: @This(), i: usize) void {
                const at = job.held.keys()[i];
                var moved = job.sheets;
                if (job.rim_rows) |rows| {
                    const window = job.from.window(at);
                    if (rows[0] > window.j1 + 1 or rows[1] + 1 < window.j0) moved.remove(.rims);
                }
                const keys = &job.changed[i];
                keys.* = Bake.keysOf(job.from, at, moved);
                for (std.enums.values(ChunkSheet)) |sheet| {
                    if (keys.get(sheet) == job.held.values()[i].pieces.getPtrConst(sheet).key) keys.set(sheet, null);
                }
            }
        };
        const changed = try gpa.alloc(Bake.Keys, s.held.count());
        defer gpa.free(changed);
        workers.each(changed.len, Compare{ .from = from, .sheets = sheets, .rim_rows = rim_rows, .held = &s.held, .changed = changed }, Compare.run);
        for (s.held.keys(), changed) |at, keys| {
            if (std.meta.eql(keys, .initFill(null))) continue;
            try bakes.ensureUnusedCapacity(gpa, 1);
            bakes.appendAssumeCapacity(try .create(from, at, keys, s.edits));
        }
        try s.install(bakes.items);
        return bakes.items.len != 0;
    }

    fn follow(s: *ChunkStream, from: Inputs, area: chunk_stream.Area, ring: Ring, budget: *Budget) !bool {
        if (area.whole()) {
            s.loader.cancel();
            var changed = s.held.count() != area.count();
            if (changed) {
                s.wanted.clearRetainingCapacity();
                for (0..area.count()) |i| if (!s.has(area.chunk(i))) try s.wanted.append(gpa, area.chunk(i));
                try s.build(from, s.wanted.items);
            }
            for (s.held.values()) |*chunk| {
                if (chunk.complete()) continue;
                try finish(chunk);
                changed = true;
            }
            return changed;
        }
        while (s.loader.take()) |built| {
            const b = built.result catch |err| {
                std.log.err("Ground chunk failed: {s}", .{@errorName(err)});
                continue;
            };
            defer b.destroy();
            if (b.edits == s.edits and ring.keeps(b.at) and !s.has(b.at)) try s.put(b);
        }
        try ring.missing(area, s, &s.wanted, gpa);
        const shown = try s.complete(from, ring);
        if (shown != 0) budget.left = 0;
        if (ring.arrived) return shown != 0;
        s.late += shown;
        frame_watch.count(.late_chunks, shown);
        for (s.wanted.items) |at| {
            if (s.has(at) or s.loader.building(at)) continue;
            if (!s.loader.idle()) break;
            s.loader.request(try Bake.create(from, at, Bake.keysOf(from, at, .initFull()), s.edits), &.{at});
        }
        while (budget.left > 0) if (!try grove_mesh.uploadPieces(&(s.nextUpload(ring) orelse break).pieces.values, budget)) break;
        return shown != 0;
    }

    fn complete(s: *ChunkStream, from: Inputs, ring: Ring) !usize {
        var shown: usize = 0;
        for (s.held.keys(), s.held.values()) |at, *chunk| {
            if (chunk.complete() or !(ring.arrived or ring.needs(at))) continue;
            shown += @intFromBool(ring.needs(at));
            try finish(chunk);
        }
        s.urgent.clearRetainingCapacity();
        for (s.wanted.items) |at| {
            if (!ring.arrived and !ring.needs(at)) continue;
            shown += @intFromBool(ring.needs(at));
            try s.urgent.append(gpa, at);
        }
        try s.build(from, s.urgent.items);
        return shown;
    }

    fn nextUpload(s: *ChunkStream, ring: Ring) ?*Chunk {
        var first: ?*Chunk = null;
        var least = std.math.inf(f32);
        for (s.held.keys(), s.held.values()) |at, *chunk| {
            if (chunk.complete() or ring.rank(at) >= least) continue;
            least = ring.rank(at);
            first = chunk;
        }
        return first;
    }

    fn build(s: *ChunkStream, from: Inputs, chunks: []const At) !void {
        var bakes = std.ArrayListUnmanaged(*Bake){};
        defer {
            for (bakes.items) |b| b.destroy();
            bakes.deinit(gpa);
        }
        try bakes.ensureTotalCapacity(gpa, chunks.len);
        for (chunks) |at| {
            if (s.loader.building(at)) {
                const b = try s.loader.now(null, at);
                defer b.destroy();
                if (b.edits == s.edits) {
                    try s.put(b);
                    try finish(s.held.getPtr(at).?);
                    continue;
                }
            }
            bakes.appendAssumeCapacity(try .create(from, at, Bake.keysOf(from, at, .initFull()), s.edits));
        }
        try s.install(bakes.items);
    }

    fn install(s: *ChunkStream, bakes: []const *Bake) !void {
        const Jobs = struct {
            bakes: []const *Bake,
            results: []anyerror!void,

            fn run(jobs: @This(), i: usize) void {
                jobs.results[i] = jobs.bakes[i].run();
            }
        };
        const results = try gpa.alloc(anyerror!void, bakes.len);
        defer gpa.free(results);
        workers.each(bakes.len, Jobs{ .bakes = bakes, .results = results }, Jobs.run);
        for (bakes, results) |b, result| {
            try result;
            try s.put(b);
            try finish(s.held.getPtr(b.at).?);
        }
    }

    fn put(s: *ChunkStream, b: *Bake) !void {
        try s.drawn.ensureTotalCapacity(gpa, (s.held.count() + 1) * b.chunk.pieces.values.len);
        const slot = try s.held.getOrPutValue(gpa, b.at, .{});
        for (&slot.value_ptr.pieces.values, &b.chunk.pieces.values) |*piece, *built| {
            if (built.key == null) continue;
            piece.batch.deinit();
            piece.* = built.*;
            built.* = .{};
        }
    }

    fn finish(chunk: *Chunk) !void {
        var all = Budget.unlimited;
        _ = try grove_mesh.uploadPieces(&chunk.pieces.values, &all);
    }

    fn see(s: *ChunkStream, sheet: ChunkSheet, view: SceneView) void {
        for (s.held.values()) |*chunk| {
            const piece = chunk.pieces.getPtrConst(sheet);
            // A stowed ladder hangs outside the bounds it bakes with.
            const shown = if (sheet == .hanging) piece.batch.items.len != 0 else piece.visible(view);
            if (shown and chunk.complete()) s.drawn.appendAssumeCapacity(&piece.batch);
        }
    }

    fn residentBytes(s: *const ChunkStream) usize {
        var sum: usize = 0;
        for (s.held.values()) |*chunk| sum += chunk.bytes();
        return sum;
    }

    fn deinit(s: *ChunkStream) void {
        s.loader.cancel();
        for (s.held.values()) |*chunk| chunk.deinit();
        s.held.deinit(gpa);
        s.wanted.deinit(gpa);
        s.urgent.deinit(gpa);
        s.drawn.deinit(gpa);
        s.* = .{};
    }
};

var ground_mesh: GroundMesh = .{};
var ground_chunks: ChunkStream = .{};

pub fn releaseGround() void {
    ground_mesh = .{};
    ground_chunks.deinit();
}

pub fn draws(at: At) bool {
    const chunk = ground_chunks.held.getPtr(at) orelse return false;
    return chunk.complete();
}

pub fn lateChunks() usize {
    return ground_chunks.late;
}

pub fn residentBytes() usize {
    return ground_chunks.residentBytes();
}

fn emitTiles(g: *const terrain.Ground, list: *std.ArrayListUnmanaged(StoneVertex), items: *std.ArrayListUnmanaged(grove_mesh.Item), active: Window, comptime tile_side: usize, comptime emit: anytype, args: anytype) !void {
    const floor = g.floorWindow();
    const draw = active.clip(floor);
    if (draw.isEmpty()) return;
    var j = draw.j0 - draw.j0 % tile_side;
    while (j <= draw.j1) : (j += tile_side) {
        var i = draw.i0 - draw.i0 % tile_side;
        while (i <= draw.i1) : (i += tile_side) {
            const first = list.items.len;
            const tile = (Window{ .i0 = i, .i1 = i + tile_side - 1, .j0 = j, .j1 = j + tile_side - 1 }).clip(floor);
            const emitted = @call(.auto, emit, .{ g, tile } ++ args);
            if (@TypeOf(emitted) != void) try emitted;
            try grove_mesh.appendItem(items, list.items, first);
        }
    }
}

pub fn bakeGround(g: *const terrain.Ground, sites: []const cave.Site, cuts: *const wardrobe.Cuts, ring: Ring, budget: *Budget) !bool {
    var openings: Openings = .{};
    for (sites) |site| if (site.hasMouth()) {
        openings.appendAssumeCapacity(site.openingCut());
    };
    const reshaped = ground_mesh.shape_serial != g.shape_serial;
    const rebuilt = ground_mesh.serial != g.serial;
    const moved = !calc.sameItems(cave.OpeningCut, ground_mesh.openings.constSlice(), openings.constSlice());
    var changed = if (reshaped) ChunkSheets.initFull() else ChunkSheets.initEmpty();
    if (rebuilt) changed.insert(.tops);
    if (moved) changed.insert(.walls);
    var ladders = ground_mesh.ladders;
    if (reshaped or ladders.version != g.ladder_version) changed.setUnion(ladders.update(g, cuts));
    const painted = g.coverRowsSince(ground_mesh.cover_version);
    if (painted != null) changed.insert(.rims);
    const rim_rows: ?[2]usize = if (reshaped) null else if (painted) |rows| .{ rows.first, rows.end } else null;
    const from = Inputs{ .ground = g, .openings = openings.constSlice(), .bands = &ladders.bands };
    const redrawn = try ground_chunks.update(from, changed, rim_rows, ring, budget);
    ground_mesh.serial = g.serial;
    ground_mesh.shape_serial = g.shape_serial;
    ground_mesh.cover_version = g.cover_version;
    ground_mesh.openings = openings;
    ground_mesh.ladders = ladders;
    return rebuilt or moved or redrawn;
}

fn groundMesh(g: *const terrain.Ground) ?*const GroundMesh {
    return if (ground_mesh.serial == g.serial) &ground_mesh else null;
}

// Only walls and ladders cast lamp shadows. Tops would self-shadow.
pub fn ground(g: *const terrain.Ground, view: SceneView, shader: rl.Shader) void {
    if (groundMesh(g) == null) return;
    const s = &ground_chunks;
    s.drawn.clearRetainingCapacity();
    for ([_]ChunkSheet{ .skirt, .walls, .ladders, .tops, .rims }) |sheet| {
        if (view != .lamp or sheet == .walls or sheet == .ladders) s.see(sheet, view);
    }
    if (s.drawn.items.len == 0) return;
    switch (view) {
        .all => grove_mesh.drawBatches(shader, null, s.drawn.items, {}),
        .ortho, .perspective, .lamp => grove_mesh.drawBatches(shader, view, s.drawn.items, {}),
    }
}

pub const Hanging = struct {
    serial: u64 = 0,
    stacks: []const terrain.Ladder.Stack = &.{},

    pub fn of(g: *const terrain.Ground, memory: std.mem.Allocator) Hanging {
        const stacks = memory.alloc(terrain.Ladder.Stack, g.ladders.len) catch @panic("Out of memory for ladder poses");
        for (g.ladders.constSlice(), stacks) |l, *stack| stack.* = l.stack();
        return .{ .serial = g.serial, .stacks = stacks };
    }

    pub fn same(a: Hanging, b: Hanging) bool {
        return a.serial == b.serial and calc.sameItems(terrain.Ladder.Stack, a.stacks, b.stacks);
    }

    fn lift(hanging: *const Hanging, item: *const grove_mesh.Item) f32 {
        const id: SectionId = @bitCast(item.id);
        return hanging.stacks[id.ladder].lift(id.section);
    }
};

// Each section bakes where it lands and slides down through the model transform.
pub fn hangingLadders(hanging: *const Hanging, view: SceneView, shader: rl.Shader, model: ?i32) void {
    if (ground_mesh.serial != hanging.serial) return;
    const s = &ground_chunks;
    s.drawn.clearRetainingCapacity();
    s.see(.hanging, view);
    if (s.drawn.items.len == 0) return;
    const projection = paper.beginVertexArrays(shader, rl.gl.rlGetTextureIdDefault());
    defer paper.endVertexArrays();
    const transform = paper.ModelUniform.init(shader, projection, model);
    defer transform.reset();
    for (s.drawn.items) |batch| {
        const array = batch.array orelse continue;
        var runs = LiftedRuns{ .items = batch.items, .hanging = hanging, .view = view };
        while (runs.next()) |lifted| {
            transform.put(rl.math.matrixTranslate(0, lifted.lift, 0));
            var once = paper.Run.Once{ .run = lifted.run };
            array.drawRuns(&once);
        }
    }
}

const LiftedRuns = struct {
    items: []const grove_mesh.Item,
    hanging: *const Hanging,
    view: SceneView,
    index: usize = 0,

    fn next(r: *LiftedRuns) ?struct { run: paper.Run, lift: f32 } {
        var run: ?paper.Run = null;
        var shared: f32 = 0;
        while (r.index < r.items.len) : (r.index += 1) {
            const item = &r.items[r.index];
            const lift = r.hanging.lift(item);
            var lifted = item.*;
            lifted.center.y += lift;
            const seen = lifted.inView(r.view);
            if (run) |*open| {
                if (!seen or lift != shared or open.first + open.count != item.first) break;
                open.count += item.count;
            } else if (seen) {
                run = .{ .first = item.first, .count = item.count };
                shared = lift;
            }
        }
        return .{ .run = run orelse return null, .lift = shared };
    }
};

test "the skirt merges flat edges into trapezoids and keeps raised edge runs separate" {
    var map = World{ .floor_w = terrain_grid.max_floor, .floor_d = terrain_grid.max_floor };
    defer map.deinit();
    const g = try terrain.Ground.create();
    defer g.destroy();
    var vertices = std.ArrayListUnmanaged(StoneVertex){};
    defer vertices.deinit(std.heap.page_allocator);
    g.buildEditorSurface(&map);
    try canvas.record(&vertices, emitSkirt, .{ g, g.floorWindow() });
    try std.testing.expectEqual(@as(usize, 24), vertices.items.len);
    var surface: f32 = 0;
    const triangles = std.mem.bytesAsSlice([3]StoneVertex, std.mem.sliceAsBytes(vertices.items));
    for (triangles) |t| {
        const normal = paper.triNormal(t[0].p, t[1].p, t[2].p);
        const length = normal.length();
        try std.testing.expectApproxEqAbs(@as(f32, 0), @min(@abs(normal.x), @abs(normal.z)) / length, 0.00001);
        try std.testing.expect(normal.x * t[0].p.x + normal.z * t[0].p.z > 0);
        surface += 0.5 * length;
    }
    const drop = arena.floor_y - base_y;
    const slant = @sqrt(drop * drop + plinth_inset * plinth_inset);
    try std.testing.expectApproxEqRel(4 * (map.floor_w - plinth_inset) * slant, surface, 0.00001);

    map.terrain.levels.put(terrain.index(terrain.side / 2, g.floorWindow().j0), 1);
    g.buildEditorSurface(&map);
    vertices.clearRetainingCapacity();
    try canvas.record(&vertices, emitSkirt, .{ g, g.floorWindow() });
    try std.testing.expectEqual(@as(usize, 36), vertices.items.len);
    var raised: usize = 0;
    for (vertices.items) |vertex| if (vertex.p.y == arena.floor_y + terrain.step) {
        try std.testing.expect(vertex.p.z == -g.hz and vertex.p.x >= 0 and vertex.p.x <= terrain.cell);
        raised += 1;
    };
    try std.testing.expect(raised > 0);
}

test "bounded wall tiles emit the same vertices and draw items as a full floor" {
    const g = try terrain.Ground.create();
    defer g.destroy();
    for ([_][]const u8{ map_bundle.terrain_fixture, map_bundle.cliffs_fixture }) |name| {
        var map = try map_bundle.loadBundled(name);
        defer map.deinit();
        g.buildEditorSurface(&map);
        var full = std.ArrayListUnmanaged(StoneVertex){};
        defer full.deinit(gpa);
        var bounded = std.ArrayListUnmanaged(StoneVertex){};
        defer bounded.deinit(gpa);
        var full_items = std.ArrayListUnmanaged(grove_mesh.Item){};
        defer full_items.deinit(gpa);
        var bounded_items = std.ArrayListUnmanaged(grove_mesh.Item){};
        defer bounded_items.deinit(gpa);
        const openings: []const cave.OpeningCut = &.{};
        try canvas.record(&full, emitTiles, .{ g, &full, &full_items, g.floorWindow(), ground_tile, emitWalls, .{openings} });
        try canvas.record(&bounded, emitTiles, .{ g, &bounded, &bounded_items, g.shape_window.?.grow(1), ground_tile, emitWalls, .{openings} });
        try std.testing.expect(full.items.len != 0);
        try std.testing.expectEqualDeep(full.items, bounded.items);
        try std.testing.expectEqualDeep(full_items.items, bounded_items.items);
    }
}

fn testPlayView(start: V) SceneView {
    const play_camera = @import("play_camera.zig");
    const aspect: f32 = 16.0 / 9.0;
    const camera = play_camera.at(start.add(v(0, play_camera.focus_y, 0)), play_camera.viewHeight(aspect));
    const half_h = camera.fovy / 2;
    const half_w = half_h * aspect;
    const matrix = rl.math.matrixMultiply(rl.math.matrixLookAt(camera.position, camera.target, camera.up), rl.math.matrixOrtho(-half_w, half_w, -half_h, half_h, 0.1, 1000));
    return .of(true, matrix);
}

test "swaying rim tiles reach into a cropped reflection past the resting chunk bounds" {
    var items = [_]grove_mesh.Item{
        .{ .center = v(4.6, 0, -1), .radius = 0.5, .sway = 0.2, .first = 0, .count = 3 },
        .{ .center = v(6, 0, -1), .radius = 0.5, .first = 3, .count = 3 },
    };
    var view = SceneView.of(true, rl.math.matrixOrtho(-8, 8, -8, 8, 0.1, 100));
    view.ortho.high.x = 0.5;
    const bounds = Piece.tileBounds(&items).?;
    const chunk = Piece{ .batch = .{ .items = &items, .max_sway = items[0].sway }, .bounds = bounds };
    try std.testing.expect(!view.seesRaised(bounds.center, bounds.radius));
    try std.testing.expect(items[0].inView(view));
    try std.testing.expect(chunk.visible(view));
}

test "chunked start-map walls preserve every tile of the full bake" {
    const light = @import("lighting_model.zig");
    const faces = @import("lighting_shaders.zig").cube_faces;
    const Tile = struct {
        fn less(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    };
    const tests = std.testing.allocator;
    const g = try terrain.Ground.create();
    defer g.destroy();
    var map = try map_bundle.loadBundled(map_bundle.intro_map);
    defer map.deinit();
    g.buildEditorSurface(&map);
    var vertices = [2]std.ArrayListUnmanaged(StoneVertex){ .{}, .{} };
    defer for (&vertices) |*list| list.deinit(std.heap.page_allocator);
    var tiles: [2][][]const u8 = undefined;
    var count: usize = 0;
    var checked: usize = 0;
    const play = testPlayView(g.startPosition(map.start));
    var play_checked: usize = 0;
    defer for (tiles[0..count]) |rows| tests.free(rows);
    const openings: []const cave.OpeningCut = &.{};
    for (&vertices, &tiles, 0..) |*list, *rows, i| {
        var items = std.ArrayListUnmanaged(grove_mesh.Item){};
        defer items.deinit(std.heap.page_allocator);
        if (i == 0) {
            try canvas.record(list, emitTiles, .{ g, list, &items, g.floorWindow(), ground_tile, emitWalls, .{openings} });
        } else for (0..chunk_stream.Area.ofFloor(g.hx, g.hz).count()) |n| {
            const b = try testBake(.{ .ground = g, .bands = &test_bands }, chunk_stream.Area.ofFloor(g.hx, g.hz).chunk(n));
            defer b.destroy();
            const first = items.items.len;
            try canvas.record(list, Bake.emitPiece, .{ b, .walls, list, &items });
            const group = items.items[first..];
            const chunk = Piece{ .batch = .{ .items = group }, .bounds = Piece.tileBounds(group) };
            if (chunk.visible(play)) {
                play_checked += group.len;
            } else for (group) |*item| try std.testing.expect(!item.inView(play));
            for (faces) |face| {
                const view = SceneView{ .lamp = .{ .origin = g.startPosition(map.start), .direction = face.direction, .near = light.lamp_near, .far = light.lamp_far } };
                if (chunk.visible(view)) {
                    checked += group.len;
                } else for (group) |*item| try std.testing.expect(!item.inView(view));
            }
            if (chunk.bounds) |bounds| for (group) |*item| {
                try std.testing.expect(bounds.center.distance(item.center) + item.radius <= bounds.radius);
            };
        }
        rows.* = try tests.alloc([]const u8, items.items.len);
        count += 1;
        for (rows.*, items.items) |*row, item| row.* = std.mem.sliceAsBytes(list.items[item.first..][0..item.count]);
        std.mem.sortUnstable([]const u8, rows.*, {}, Tile.less);
    }
    try std.testing.expect(tiles[0].len > 0);
    try std.testing.expectEqual(tiles[0].len, tiles[1].len);
    const full_checks = tiles[1].len * faces.len;
    try std.testing.expect(play_checked > 0 and play_checked < tiles[1].len);
    std.debug.print("Play camera wall tiles checked {d} of {d}\n", .{ play_checked, tiles[1].len });
    try std.testing.expect(checked > 0 and checked < full_checks);
    std.debug.print("Lamp wall tiles checked {d} of {d}\n", .{ checked, full_checks });
    for (tiles[0], tiles[1]) |a, b| try std.testing.expectEqualSlices(u8, a, b);
}

test "a ladder material only rebakes the affected sheet when its texture band changes" {
    var map = World{};
    defer map.deinit();
    const foot = try @import("game_fixture.zig").ladderCliff(&map, false);
    const raised = try map.add(.{ .kind = .ladder, .x = -0.25, .z = 2.25, .yaw = 90, .raised = true });
    const g = try terrain.Ground.create();
    defer g.destroy();
    g.buildEditorSurface(&map);
    var bands = LadderBands{};
    var cuts = wardrobe.Cuts{};
    _ = bands.update(g, &cuts);
    try std.testing.expectEqual(@as(usize, 0), bands.update(g, &cuts).count());
    for ([_]u32{ foot, raised }, [_]ChunkSheet{ .ladders, .hanging }, 0..) |id, sheet, i| {
        const p = map.get(id).?;
        const material = p.tailoring.at(terrain.Ladder.partOf(p.raised));
        material.set.insert(.red);
        material.values.red = @intCast(50 + i);
        g.recolorLadder(p);
        _ = bands.update(g, &cuts);
        try std.testing.expect(bands.version == null);
        try cuts.sync(map.placements.items);
        const changed = bands.update(g, &cuts);
        try std.testing.expect(bands.version == g.ladder_version);
        try std.testing.expect(changed.count() == 1 and changed.contains(sheet));
        material.values.red += 10;
        g.recolorLadder(p);
        try cuts.sync(map.placements.items);
        try std.testing.expectEqual(@as(usize, 0), bands.update(g, &cuts).count());
    }
}

test "a raised ladder bakes each section where it lands and lifts them to the lip" {
    var map = World{};
    defer map.deinit();
    _ = try @import("game_fixture.zig").ladderCliff(&map, false);
    _ = try map.add(.{ .kind = .ladder, .x = -0.25, .z = 2.25, .yaw = 90, .raised = true });
    const g = try terrain.Ground.create();
    defer g.destroy();
    g.buildEditorSurface(&map);
    var sheets: std.EnumArray(ChunkSheet, std.ArrayListUnmanaged(StoneVertex)) = .initFill(.{});
    var items: std.EnumArray(ChunkSheet, std.ArrayListUnmanaged(grove_mesh.Item)) = .initFill(.{});
    defer for (&sheets.values, &items.values) |*list, *item_list| {
        list.deinit(gpa);
        item_list.deinit(gpa);
    };
    const bands = [_]wardrobe.Band{ Part.ladder_wood.band(), Part.ladder_iron.band() };
    const area = chunk_stream.Area.ofFloor(g.hx, g.hz);
    for ([_]ChunkSheet{ .ladders, .hanging }) |sheet| for (0..area.count()) |n| {
        const b = try testBake(.{ .ground = g, .bands = &bands }, area.chunk(n));
        defer b.destroy();
        try canvas.record(sheets.getPtr(sheet), Bake.emitPiece, .{ b, sheet, sheets.getPtr(sheet), items.getPtr(sheet) });
    };
    const raised = g.ladders.constSlice()[1];
    const sections = items.get(.hanging).items;
    try std.testing.expectEqual(raised.stack().sections(), sections.len);
    for (sheets.get(.hanging).items) |vertex| try std.testing.expectEqual(Part.ladder_iron.band(), wardrobe.bandAt(vertex.uv.x));
    for (sheets.get(.ladders).items) |vertex| try std.testing.expect(vertex.uv.y < 0 or wardrobe.bandAt(vertex.uv.x) != Part.ladder_iron.band());

    var memory = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer memory.deinit();
    var hanging = Hanging.of(g, memory.allocator());
    try std.testing.expectEqual(g.ladders.len, hanging.stacks.len);
    const original = Hanging.of(g, memory.allocator());
    try std.testing.expect(hanging.same(original));
    for (sections, 0..) |*item, i| {
        try std.testing.expectEqual(SectionId{ .ladder = 1, .section = @intCast(i) }, @as(SectionId, @bitCast(item.id)));
        var low = std.math.inf(f32);
        for (sheets.get(.hanging).items[item.first..][0..item.count]) |vertex| low = @min(low, vertex.p.y);
        try std.testing.expectApproxEqAbs(arena.floor_y + raised.stack().foot(i), low, 1e-4);
        try std.testing.expectApproxEqAbs(raised.hang(), low + hanging.lift(item) - arena.floor_y - raised.low, 1e-4);
    }
    var stowed = LiftedRuns{ .items = sections, .hanging = &hanging, .view = .all };
    for (sections) |*item| {
        const run = stowed.next().?;
        try std.testing.expectEqual(paper.Run{ .first = item.first, .count = item.count }, run.run);
        try std.testing.expectEqual(hanging.lift(item), run.lift);
    }
    try std.testing.expect(stowed.next() == null);
    g.ladders.slice()[1].drop = 1;
    hanging = .of(g, memory.allocator());
    try std.testing.expect(!hanging.same(original));
    var landed = LiftedRuns{ .items = sections, .hanging = &hanging, .view = .all };
    const whole = landed.next().?;
    try std.testing.expectEqual(sheets.get(.hanging).items.len, whole.run.count);
    try std.testing.expectEqual(@as(f32, 0), whole.lift);
    try std.testing.expect(landed.next() == null);
}

test "every top follows one plane of the relief so tops, cliffs and scenery share their height" {
    var map = World{ .floor_w = 41, .floor_d = 40 };
    defer map.deinit();
    terrain.paint(&map, -8, 4, -6, 5, 1);
    var painted = map.cells();
    while (painted.next()) |c| {
        const x, const z = terrain.center(c);
        map.terrain.relief.put(c, if (x > 5) .rumpled else if (z > 6) .smooth else if (x < -9) .rolling else .natural);
    }
    const g = try terrain.Ground.create();
    defer g.destroy();
    g.buildEditorSurface(&map);
    var list = std.ArrayListUnmanaged(StoneVertex){};
    defer list.deinit(gpa);
    var items = std.ArrayListUnmanaged(grove_mesh.Item){};
    defer items.deinit(gpa);
    try canvas.record(&list, emitTiles, .{ g, &list, &items, g.floorWindow(), top_tile, emitTops, .{} });
    var raised: usize = 0;
    var area: f32 = 0;
    for (std.mem.bytesAsSlice([3]StoneVertex, std.mem.sliceAsBytes(list.items))) |t| {
        const m = paper.triCenter(t[0].p, t[1].p, t[2].p);
        area += 0.5 * paper.triNormal(t[0].p, t[1].p, t[2].p).y;
        const c = terrain.cellAt(m.x, m.z).?;
        if (g.corners.at(c) != 0) continue;
        var sum: f32 = 0;
        for (t) |vertex| sum += g.reliefAt(vertex.p.x, vertex.p.z);
        const drawn = g.reliefAt(m.x, m.z);
        try std.testing.expectApproxEqAbs(drawn, sum / 3, 1e-4);
        raised += @intFromBool(drawn != 0);
    }
    try std.testing.expect(raised > 1000);
    try std.testing.expectApproxEqRel(map.floor_w * map.floor_d, area, 1e-4);
}

const test_bands: [terrain.max_ladders]wardrobe.Band = @splat(Part.ladder_wood.band());

const TestSheets = struct {
    lists: std.EnumArray(ChunkSheet, std.ArrayListUnmanaged(StoneVertex)) = .initFill(.{}),

    fn deinit(s: *TestSheets) void {
        for (&s.lists.values) |*list| list.deinit(gpa);
    }

    fn add(s: *TestSheets, b: *const Bake) !void {
        for (&s.lists.values, &b.chunk.pieces.values) |*list, *piece| try list.appendSlice(gpa, piece.batch.vertices);
    }

    fn chunked(from: Inputs) !TestSheets {
        var s = TestSheets{};
        const area = chunk_stream.Area.ofFloor(from.ground.hx, from.ground.hz);
        for (0..area.count()) |i| {
            const b = try testBake(from, area.chunk(i));
            defer b.destroy();
            try b.run();
            try s.add(b);
        }
        return s;
    }

    fn whole(from: Inputs) !TestSheets {
        var s = TestSheets{};
        const g = from.ground;
        var items = std.ArrayListUnmanaged(grove_mesh.Item){};
        defer items.deinit(gpa);
        const floor = g.floorWindow();
        var gatherer = cliff_rim.Gatherer{ .g = g };
        defer gatherer.edges.deinit(gpa);
        const skirt = s.lists.getPtr(.skirt);
        try canvas.record(skirt, emitTiles, .{ g, skirt, &items, floor, top_tile, emitSkirt, .{} });
        const tops = s.lists.getPtr(.tops);
        try canvas.record(tops, emitTiles, .{ g, tops, &items, floor, top_tile, emitTops, .{} });
        try canvas.record(s.lists.getPtr(.walls), emitWalls, .{ g, floor, from.openings });
        try canvas.record(s.lists.getPtr(.rims), emitRims, .{ g, floor, &gatherer });
        for (g.ladders.constSlice(), from.bands[0..g.ladders.len]) |ladder, band| {
            if (ladder.raised) {
                for (0..ladder.stack().sections()) |section| try canvas.record(s.lists.getPtr(.hanging), emitTelescopic, .{ ladder, section, band });
            } else try canvas.record(s.lists.getPtr(.ladders), emitLadder, .{ ladder, band });
        }
        return s;
    }

    fn triangles(s: *const TestSheets, sheet: ChunkSheet) ![]u64 {
        const rows = std.mem.bytesAsSlice([3 * @sizeOf(StoneVertex)]u8, std.mem.sliceAsBytes(s.lists.getPtrConst(sheet).items));
        const hashes = try std.testing.allocator.alloc(u64, rows.len);
        for (rows, hashes) |*row, *hash| hash.* = std.hash.Wyhash.hash(0, row);
        std.mem.sortUnstable(u64, hashes, {}, std.sort.asc(u64));
        return hashes;
    }
};

fn testBake(from: Inputs, at: At) !*Bake {
    return .create(from, at, Bake.keysOf(from, at, .initFull()), 0);
}

fn expectChunksMatchWhole(from: Inputs, present: ChunkSheets) !void {
    var chunked = try TestSheets.chunked(from);
    defer chunked.deinit();
    var whole = try TestSheets.whole(from);
    defer whole.deinit();
    for (std.enums.values(ChunkSheet)) |sheet| {
        errdefer std.debug.print("ground sheet {s}\n", .{@tagName(sheet)});
        const a = try whole.triangles(sheet);
        defer std.testing.allocator.free(a);
        const b = try chunked.triangles(sheet);
        defer std.testing.allocator.free(b);
        if (present.contains(sheet)) try std.testing.expect(a.len != 0);
        try std.testing.expectEqualSlices(u64, a, b);
    }
    var skirt = std.ArrayListUnmanaged(StoneVertex){};
    defer skirt.deinit(gpa);
    try canvas.record(&skirt, emitSkirt, .{ from.ground, from.ground.floorWindow() });
    try std.testing.expectApproxEqRel(surfaceArea(skirt.items), surfaceArea(chunked.lists.get(.skirt).items), 1e-4);
}

fn surfaceArea(vertices: []const StoneVertex) f32 {
    var sum: f32 = 0;
    for (0..vertices.len / 3) |i| sum += 0.5 * paper.triNormal(vertices[3 * i].p, vertices[3 * i + 1].p, vertices[3 * i + 2].p).length();
    return sum;
}

test "ground chunks draw exactly the triangles of the whole map" {
    const g = try terrain.Ground.create();
    defer g.destroy();
    for ([_][]const u8{ map_bundle.intro_map, map_bundle.terrain_fixture, map_bundle.cliffs_fixture, map_bundle.shore_fixture, map_bundle.cave_fixture }) |name| {
        errdefer std.debug.print("map {s}\n", .{name});
        var map = try map_bundle.loadBundled(name);
        defer map.deinit();
        g.buildSurface(&map);
        var openings: Openings = .{};
        for (map.placements.items) |p| if (cave.site(p, g)) |site| if (site.hasMouth()) try openings.append(site.openingCut());
        try expectChunksMatchWhole(.{ .ground = g, .openings = openings.constSlice(), .bands = &test_bands }, .initMany(&.{ .skirt, .tops, .walls }));
    }
}

// Cliffs, a stream and ladders cross every chunk edge near the origin and repeat along x.
fn testBands(map: *World, half_width: f32, half_depth: f32) !void {
    var x = -half_width;
    var n: usize = 0;
    while (x < half_width) : (x += 16) {
        terrain.paint(map, x, x + 7, -half_depth, half_depth, @intCast(1 + n % 3));
        terrain.paint(map, x + 9, x + 12, -half_depth, half_depth, -1);
        n += 1;
    }
    var cells = Window.around(0, 0, half_width, half_depth).cells();
    while (cells.next()) |c| {
        const px, const pz = terrain.center(c);
        if (map.terrain.levels.at(c) == -1) map.terrain.water.put(c, terrain.WaterKind.clear.store(0));
        map.terrain.cover.put(c, if (@mod(px + pz, 24) < 12) .light_grass else .river_gravel);
    }
}

test "cliffs, rims, ladders and the skirt meet across chunk edges on a floor of any size" {
    const g = try terrain.Ground.create();
    defer g.destroy();
    for ([_][2]f32{ .{ 96, 72 }, .{ 81, 65 }, .{ 65.5, 40 } }) |size| {
        var map = World{ .floor_w = size[0], .floor_d = size[1] };
        defer map.deinit();
        try testBands(&map, size[0] / 2, size[1] / 2);
        terrain.paint(&map, 24, 32, -20, 20, 1);
        terrain.paint(&map, 32, 40, -20, 20, 0);
        for ([_]f32{ -0.25, 0.25, 6.25 }, 0..) |z, i| _ = try map.add(.{ .kind = .ladder, .x = 32.25, .z = z, .yaw = 270, .raised = i == 2 });
        g.buildEditorSurface(&map);
        try std.testing.expect(g.ladders.len != 0);
        var present = ChunkSheets.initMany(&.{ .skirt, .tops, .walls, .rims });
        for (g.ladders.constSlice()) |*ladder| present.insert(if (ladder.raised) .hanging else .ladders);
        try std.testing.expectEqual(ChunkSheets.initFull(), present);
        try expectChunksMatchWhole(.{ .ground = g, .bands = &test_bands }, present);
    }
}

test "an edit rebakes only the chunks around it and paint alone leaves the tops" {
    const g = try terrain.Ground.create();
    defer g.destroy();
    var map = World{ .floor_w = 320, .floor_d = 320 };
    defer map.deinit();
    terrain.paint(&map, -4, 4, -4, 4, 1);
    g.buildEditorSurface(&map);
    const from = Inputs{ .ground = g, .bands = &test_bands };
    const Keys = std.ArrayListUnmanaged(Bake.Keys);
    const keysOf = struct {
        fn of(inputs: Inputs) !Keys {
            var keys = Keys{};
            const area = chunk_stream.Area.ofFloor(160, 160);
            for (0..area.count()) |i| try keys.append(gpa, Bake.keysOf(inputs, area.chunk(i), .initFull()));
            return keys;
        }
        fn expectChanged(a: *const Keys, b: *const Keys, tops: usize, walls: usize, rims: usize) !void {
            const expected = std.EnumArray(ChunkSheet, usize).init(.{ .skirt = 0, .walls = walls, .ladders = 0, .tops = tops, .rims = rims, .hanging = 0 });
            for (std.enums.values(ChunkSheet)) |sheet| {
                var count: usize = 0;
                for (a.items, b.items) |x, y| count += @intFromBool(x.get(sheet).? != y.get(sheet).?);
                try std.testing.expectEqual(expected.get(sheet), count);
            }
        }
    };
    var before = try keysOf.of(from);
    defer before.deinit(gpa);
    g.buildEditorSurface(&map);
    var again = try keysOf.of(from);
    defer again.deinit(gpa);
    try keysOf.expectChanged(&before, &again, 0, 0, 0);

    const at = terrain.cellAt(20, 20).?;
    g.setCover(at, .sand, .inherit);
    var painted = try keysOf.of(from);
    defer painted.deinit(gpa);
    try keysOf.expectChanged(&before, &painted, 0, 0, 1);

    map.terrain.levels.put(at, 1);
    g.buildEditorSurface(&map);
    var raised = try keysOf.of(from);
    defer raised.deinit(gpa);
    try keysOf.expectChanged(&before, &raised, 1, 1, 1);

    map.terrain.levels.put(terrain.cellAt(32.25, 64.25).?, 1);
    g.buildEditorSurface(&map);
    var corner = try keysOf.of(from);
    defer corner.deinit(gpa);
    try keysOf.expectChanged(&raised, &corner, 4, 4, 4);

    map.floor_w = 316;
    g.buildEditorSurface(&map);
    const kept = At.of(1, 1);
    try std.testing.expectEqual(corner.items[chunk_stream.Area.ofFloor(160, 160).index(kept).?], Bake.keysOf(from, kept, .initFull()));
}

test "background threads bake the chunks the main thread would, even while the map is repainted" {
    const g = try terrain.Ground.create();
    defer g.destroy();
    var map = World{ .floor_w = 320, .floor_d = 320 };
    defer map.deinit();
    try testBands(&map, 60, 60);
    g.buildEditorSurface(&map);
    const from = Inputs{ .ground = g, .bands = &test_bands };
    var serial = TestSheets{};
    defer serial.deinit();
    var threaded = TestSheets{};
    defer threaded.deinit();
    var stream = ChunkStream{};
    defer stream.deinit();
    const chunks = [_]At{ .{ .x = 0, .z = 0 }, .{ .x = -1, .z = 0 }, .{ .x = 1, .z = -1 }, .{ .x = -2, .z = -2 } };
    for (chunks) |at| {
        const b = try testBake(from, at);
        defer b.destroy();
        try b.run();
        try serial.add(b);
    }
    for (chunks) |at| stream.loader.request(try testBake(from, at), &.{at});
    map.fill(.cover, .sand);
    terrain.paint(&map, -60, 60, -60, 60, 2);
    g.buildEditorSurface(&map);
    for (chunks) |at| {
        const b = try stream.loader.now(null, at);
        defer b.destroy();
        try threaded.add(b);
    }
    for (std.enums.values(ChunkSheet)) |sheet| {
        try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(serial.lists.get(sheet).items), std.mem.sliceAsBytes(threaded.lists.get(sheet).items));
    }
    try std.testing.expect(serial.lists.get(.rims).items.len != 0 and serial.lists.get(.walls).items.len != 0);
}

const TestWalk = struct {
    map: World,
    ground: *terrain.Ground,
    stream: ChunkStream = .{},
    ring: ?Ring = null,

    const sight = 52;
    const pace = @import("hero_motion.zig").sprint_speed / @as(f32, @import("driver.zig").frames_per_second);

    fn init(side: f32) !TestWalk {
        var map = World{ .floor_w = side, .floor_d = side };
        errdefer map.deinit();
        try testBands(&map, side / 2, 24);
        const ground_ = try terrain.Ground.create();
        ground_.buildEditorSurface(&map);
        return .{ .map = map, .ground = ground_ };
    }

    fn deinit(w: *TestWalk) void {
        w.stream.deinit();
        w.ground.destroy();
        w.map.deinit();
    }

    fn step(w: *TestWalk, pos: V) !bool {
        const from = Inputs{ .ground = w.ground, .bands = &test_bands };
        const ring = Ring.follow(w.ring, pos, sight);
        w.ring = ring;
        const late = w.stream.late;
        const missing = w.countUnready(ring);
        var budget = Budget.frame();
        const changed = try w.stream.update(from, .initEmpty(), null, ring, &budget);
        try std.testing.expectEqual(0, w.countUnready(ring));
        try std.testing.expect(w.stream.late - late <= missing);
        if (ring.arrived) {
            try std.testing.expectEqual(late, w.stream.late);
            try w.stream.wanted.ensureTotalCapacity(gpa, 1);
            try ring.missing(w.area(), &w.stream, &w.stream.wanted, gpa);
            try std.testing.expectEqual(0, w.stream.wanted.items.len);
            for (w.stream.held.values()) |*chunk| try std.testing.expect(chunk.complete());
        } else try std.testing.expectEqual(changed, w.stream.late != late);
        return changed;
    }

    fn area(w: *const TestWalk) chunk_stream.Area {
        return .ofFloor(w.ground.hx, w.ground.hz);
    }

    fn countUnready(w: *const TestWalk, ring: Ring) usize {
        var count: usize = 0;
        for (0..w.area().count()) |i| {
            const at = w.area().chunk(i);
            if (!ring.needs(at)) continue;
            const chunk = w.stream.held.getPtr(at) orelse {
                count += 1;
                continue;
            };
            count += @intFromBool(!chunk.complete());
        }
        return count;
    }

    fn settle(w: *TestWalk) void {
        for (&w.stream.loader.slots) |*slot| if (slot.state == .busy) slot.done.wait();
    }
};

test "a sprint across a kilometer never reaches a chunk before it loads" {
    var walk = try TestWalk.init(1024);
    defer walk.deinit();
    var x: f32 = -500;
    try std.testing.expect(try walk.step(v(x, 0, 0)));
    var frames: usize = 0;
    var most: usize = 0;
    while (x < 500) : (x += TestWalk.pace) {
        if (frames % @import("driver.zig").frames_per_second == 0) walk.settle();
        try std.testing.expect(!try walk.step(v(x, 0, 0)));
        for (walk.stream.held.keys()) |at| try std.testing.expect(walk.ring.?.keeps(at));
        most = @max(most, walk.stream.residentBytes());
        frames += 1;
    }
    try std.testing.expectEqual(0, walk.stream.late);
    std.debug.print("Ground kept near a sprint: {d} KiB at most in {d} chunks\n", .{ most / 1024, walk.stream.held.count() });
}

test "a chunk that loads too late is built at once and counted" {
    var walk = try TestWalk.init(1024);
    defer walk.deinit();
    _ = try walk.step(v(-400, 0, 0));
    for (1..12) |i| _ = try walk.step(v(-400 + 47 * @as(f32, @floatFromInt(i)), 0, 0));
    try std.testing.expect(walk.stream.late != 0);
    const late = walk.stream.late;
    try std.testing.expect(try walk.step(v(400, 0, 0)));
    try std.testing.expect(walk.ring.?.arrived);
    try std.testing.expectEqual(late, walk.stream.late);
}

test "a larger map keeps no more ground loaded, and an edit there reaches the chunks held" {
    var bytes: [2]usize = undefined;
    var walks = [2]TestWalk{ try .init(512), try .init(1024) };
    defer for (&walks) |*walk| walk.deinit();
    for (&walks, &bytes) |*walk, *held| {
        for ([_]f32{ 0, 40, 80, 40, 0 }) |x| {
            _ = try walk.step(v(x, 0, 0));
            walk.settle();
        }
        _ = try walk.step(v(0, 0, 0));
        held.* = walk.stream.residentBytes();
    }
    try std.testing.expect(bytes[0] != 0);
    try std.testing.expectEqual(bytes[0], bytes[1]);

    const walk = &walks[1];
    const from = Inputs{ .ground = walk.ground, .bands = &test_bands };
    terrain.paint(&walk.map, -30, 30, -30, 30, 2);
    walk.ground.buildEditorSurface(&walk.map);
    try std.testing.expect(try walk.stream.refresh(from, .initFull(), null));
    try std.testing.expect(!try walk.stream.refresh(from, .initFull(), null));
    for (walk.stream.held.keys(), walk.stream.held.values()) |at, *chunk| {
        const keys = Bake.keysOf(from, at, .initFull());
        for (std.enums.values(ChunkSheet)) |sheet| try std.testing.expectEqual(keys.get(sheet), chunk.pieces.getPtrConst(sheet).key);
    }
}

test "a chunk with a stowed ladder stays drawn when only the ladder's resting place is out of view" {
    var stream = ChunkStream{};
    defer stream.deinit();
    const slot = try stream.held.getOrPutValue(gpa, .{ .x = 0, .z = 0 }, .{});
    for ([_]ChunkSheet{ .ladders, .hanging }) |sheet| {
        const items = try gpa.alloc(grove_mesh.Item, 2);
        for (items, 0..) |*item, i| item.* = .{ .center = v(0, 0, -1), .radius = 0.5, .first = @intCast(3 * i), .count = 3 };
        slot.value_ptr.pieces.set(sheet, .{ .key = 0, .batch = .{ .items = items }, .bounds = Piece.tileBounds(items) });
    }
    try stream.drawn.ensureTotalCapacity(gpa, 2);
    var view = SceneView.of(true, rl.math.matrixOrtho(-8, 8, -8, 8, 0.1, 100));
    view.ortho.low.y = 0.5;
    stream.see(.ladders, view);
    try std.testing.expectEqual(0, stream.drawn.items.len);
    stream.see(.hanging, view);
    try std.testing.expectEqual(1, stream.drawn.items.len);
}

test "a floor of up to 256 meters loads every chunk at once and keeps it" {
    const g = try terrain.Ground.create();
    defer g.destroy();
    var map = World{ .floor_w = 256, .floor_d = 90 };
    defer map.deinit();
    try testBands(&map, 128, 45);
    g.buildEditorSurface(&map);
    var stream = ChunkStream{};
    defer stream.deinit();
    const from = Inputs{ .ground = g, .bands = &test_bands };
    var ring = Ring.follow(null, v(-120, 0, 0), 30);
    var budget = Budget.frame();
    try std.testing.expect(try stream.update(from, .initEmpty(), null, ring, &budget));
    try std.testing.expectEqual(chunk_stream.Area.ofFloor(128, 45).count(), stream.held.count());
    for (stream.held.values()) |*chunk| try std.testing.expect(chunk.complete());
    ring = .follow(ring, v(120, 0, 0), 30);
    try std.testing.expect(!try stream.update(from, .initEmpty(), null, ring, &budget));
    try std.testing.expectEqual(chunk_stream.Area.ofFloor(128, 45).count(), stream.held.count());
    const pending = &stream.held.values()[0].pieces.values[0].batch;
    pending.vertices = try gpa.alloc(grove_mesh.Vertex, 3);
    pending.sent = 0;
    try std.testing.expect(try stream.update(from, .initEmpty(), null, ring, &budget));
    try std.testing.expect(pending.complete());
    try std.testing.expectEqual(0, stream.late);
}

test "skipping flat cells outside the terrain window preserves top runs" {
    var map = World{};
    defer map.deinit();
    terrain.paint(&map, -8, 4, -6, 5, 2);
    terrain.paint(&map, 2, 10, -3, 8, -1);
    const g = try terrain.Ground.create();
    defer g.destroy();
    g.buildEditorSurface(&map);
    const floor = g.floorWindow();
    const shaped = g.geometryWindow().?.grow(1).clip(floor);
    const skip_rows = floor.j1 - floor.j0 - (shaped.j1 - shaped.j0);
    try std.testing.expect(skip_rows > 0);
    std.debug.print("Terrain top cells skipped: {d}\n", .{skip_rows * floor.columns()});
    var bounded = std.ArrayListUnmanaged(StoneVertex){};
    defer bounded.deinit(gpa);
    var full = std.ArrayListUnmanaged(StoneVertex){};
    defer full.deinit(gpa);
    try canvas.record(&bounded, emitTops, .{ g, floor });
    g.shape_window = floor;
    try canvas.record(&full, emitTops, .{ g, floor });
    try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(full.items), std.mem.sliceAsBytes(bounded.items));
}

test "the start-map camera submits only nearby top tiles" {
    var map = try map_bundle.loadBundled(map_bundle.startingName().?);
    defer map.deinit();
    const g = try terrain.Ground.create();
    defer g.destroy();
    g.buildEditorSurface(&map);

    var whole = std.ArrayListUnmanaged(StoneVertex){};
    defer whole.deinit(gpa);
    const floor = g.floorWindow();
    try canvas.record(&whole, emitTops, .{ g, floor });
    var tiled = std.ArrayListUnmanaged(StoneVertex){};
    defer tiled.deinit(gpa);
    var items = std.ArrayListUnmanaged(grove_mesh.Item){};
    defer items.deinit(gpa);
    try canvas.record(&tiled, emitTiles, .{ g, &tiled, &items, floor, top_tile, emitTops, .{} });

    const view = testPlayView(g.startPosition(map.start));
    var visible: usize = 0;
    for (items.items) |item| if (item.inView(view)) {
        visible += item.count;
    };
    try std.testing.expect(visible > 0 and visible * 3 < whole.items.len);
    std.debug.print("Start-map top vertices submitted: {d} of {d} with tiling ({d} untiled)\n", .{ visible, tiled.items.len, whole.items.len });
}

test "the fixture pond and its bed meet all four faceted banks" {
    var w = try map_bundle.loadBundled(map_bundle.terrain_fixture);
    defer w.deinit();
    const g = try terrain.Ground.create();
    defer g.destroy();
    g.build(&w);
    var wet_area: f32 = 0;
    for (g.cells.items) |k| {
        if (k.wet) wet_area += terrain.cell * terrain.cell;
    }
    var pond_area = wet_area;
    var bends: usize = 0;
    var cells = g.floorWindow().cells();
    while (cells.next()) |c| {
        if (!g.cells.at(c).wet) continue;
        for (0..terrain.turns.len) |n| if (g.bend(c, n)) |b| {
            const p = b.profile;
            pond_area -= 0.5 * (p.cut[0] * p.knee[1] + p.cut[1] * p.knee[0]);
            bends += 1;
        };
    }
    try std.testing.expectEqual(@as(usize, 4), bends);
    try std.testing.expect(wet_area > 0);
    for ([_]enum { tops, water }{ .tops, .water }) |sheet| {
        var list = std.ArrayListUnmanaged(StoneVertex){};
        defer list.deinit(gpa);
        if (sheet == .tops) try canvas.record(&list, emitTops, .{ g, g.floorWindow() }) else try canvas.record(&list, @import("water_art.zig").emitWater, .{ g, g.floorWindow() });
        var area: f32 = 0;
        for (std.mem.bytesAsSlice([3]StoneVertex, std.mem.sliceAsBytes(list.items))) |t| {
            const c = paper.triCenter(t[0].p, t[1].p, t[2].p);
            if (sheet == .water) {
                try std.testing.expect(g.wet(c.x, c.z));
                try std.testing.expectApproxEqAbs(g.surfaceY(c.x, c.z), c.y, 0.0001);
                try std.testing.expectEqual(Tag.water.value(), t[0].uv.y);
            } else if (t[0].uv.y == Tag.ground.value()) {
                try std.testing.expectApproxEqAbs(arena.floor_y + g.rise(c.x, c.z), c.y, 0.0001);
                if (!g.wet(c.x, c.z)) continue;
            } else continue;
            const normal = paper.triNormal(t[0].p, t[1].p, t[2].p);
            try std.testing.expect(normal.y > 0);
            area += 0.5 * normal.y;
        }
        try std.testing.expectApproxEqAbs(pond_area, area, 0.001);
    }
}

test "the island, inlet and narrow channel have a wall precisely between wet and dry ground" {
    var w = try map_bundle.loadBundled(map_bundle.shore_fixture);
    defer w.deinit();
    const g = try terrain.Ground.create();
    defer g.destroy();
    g.build(&w);
    var list = std.ArrayListUnmanaged(StoneVertex){};
    defer list.deinit(std.heap.page_allocator);
    try canvas.record(&list, emitWalls, .{ g, g.floorWindow(), @as([]const cave.OpeningCut, &.{}) });
    var diagonal_faces: usize = 0;
    for (std.mem.bytesAsSlice([3]StoneVertex, std.mem.sliceAsBytes(list.items))) |t| {
        const a = t[0].p;
        const b = t[1].p;
        const c = t[2].p;
        const normal = rl.math.vector3Normalize(paper.triNormal(a, b, c));
        const p = paper.triCenter(a, b, c);
        try std.testing.expect(g.wet(p.x + 0.002 * normal.x, p.z + 0.002 * normal.z));
        try std.testing.expect(!g.wet(p.x - 0.002 * normal.x, p.z - 0.002 * normal.z));
        if (@abs(normal.x) > 0.2 and @abs(normal.z) > 0.2) diagonal_faces += 1;
    }
    try std.testing.expect(diagonal_faces > 30);
}

test "rounded terrace tops and walls cover the change between all three levels" {
    var w = World{ .floor_w = 8, .floor_d = 8 };
    defer w.deinit();
    w.terrain.levels.put(terrain.cellAt(0.25, 0.25).?, 3);
    w.terrain.levels.put(terrain.cellAt(0.25, -0.25).?, 2);
    const g = try terrain.Ground.create();
    defer g.destroy();
    g.buildEditorSurface(&w);
    var list = std.ArrayListUnmanaged(StoneVertex){};
    defer list.deinit(std.heap.page_allocator);
    try canvas.record(&list, emitTops, .{ g, g.floorWindow() });
    var area: f32 = 0;
    for (std.mem.bytesAsSlice([3]StoneVertex, std.mem.sliceAsBytes(list.items))) |t| {
        if (t[0].uv.y != Tag.ground.value()) continue;
        const a, const b, const c = .{ t[0].p, t[1].p, t[2].p };
        const p = paper.triCenter(a, b, c);
        try std.testing.expectApproxEqAbs(arena.floor_y + g.rise(p.x, p.z), p.y, 0.0001);
        area += 0.5 * paper.triNormal(a, b, c).y;
    }
    try std.testing.expectApproxEqAbs(w.floor_w * w.floor_d, area, 0.0001);

    list.clearRetainingCapacity();
    try canvas.record(&list, emitWalls, .{ g, g.floorWindow(), @as([]const cave.OpeningCut, &.{}) });
    var seam_area: f32 = 0;
    for (std.mem.bytesAsSlice([3]StoneVertex, std.mem.sliceAsBytes(list.items))) |t| {
        const a, const b, const c = .{ t[0].p, t[1].p, t[2].p };
        const p = paper.triCenter(a, b, c);
        const facing_normal = paper.triNormal(a, b, c);
        for (t) |vertex| {
            try std.testing.expectEqual(paper.material_anchor_offset + 1, vertex.anchor[2]);
            try std.testing.expectEqual(vertex.p.y, vertex.anchor[1]);
        }
        const normal = rl.math.vector3Normalize(facing_normal);
        const high = g.rise(p.x - 0.002 * normal.x, p.z - 0.002 * normal.z);
        const low = g.rise(p.x + 0.002 * normal.x, p.z + 0.002 * normal.z);
        try std.testing.expect(p.y > arena.floor_y + low and p.y < arena.floor_y + high);
        if (p.x == 0 and p.z > 0 and high == 2 * terrain.step) seam_area += 0.5 * facing_normal.length();
    }
    const bend_ = g.bend(terrain.cellAt(0.25, 0.25).?, 0).?;
    try std.testing.expectApproxEqAbs(bend_.profile.cut[1] * 2 * terrain.step, seam_area, 0.0001);
}

test "walls baked tile by tile are the faces one pass over the whole floor emits" {
    var w = try map_bundle.loadBundled(map_bundle.terrain_fixture);
    defer w.deinit();
    const g = try terrain.Ground.create();
    defer g.destroy();
    g.build(&w);
    var whole = std.ArrayListUnmanaged(StoneVertex){};
    defer whole.deinit(gpa);
    const openings: []const cave.OpeningCut = &.{};
    try canvas.record(&whole, emitWalls, .{ g, g.floorWindow(), openings });
    var tiled = std.ArrayListUnmanaged(StoneVertex){};
    defer tiled.deinit(gpa);
    var items = std.ArrayListUnmanaged(grove_mesh.Item){};
    defer items.deinit(gpa);
    try canvas.record(&tiled, emitTiles, .{ g, &tiled, &items, g.floorWindow(), ground_tile, emitWalls, .{openings} });
    try std.testing.expect(items.items.len > 1);
    try std.testing.expect(whole.items.len > 0);
    const Order = struct {
        fn less(_: void, a: [3]StoneVertex, b: [3]StoneVertex) bool {
            return std.mem.order(u8, std.mem.asBytes(&a), std.mem.asBytes(&b)) == .lt;
        }
    };
    const a = std.mem.bytesAsSlice([3]StoneVertex, std.mem.sliceAsBytes(whole.items));
    const b = std.mem.bytesAsSlice([3]StoneVertex, std.mem.sliceAsBytes(tiled.items));
    std.mem.sort([3]StoneVertex, @constCast(a), {}, Order.less);
    std.mem.sort([3]StoneVertex, @constCast(b), {}, Order.less);
    try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(a), std.mem.sliceAsBytes(b));
}

test "a cave door cuts its opening across the cliff wall strips" {
    var map = try map_bundle.loadBundled(map_bundle.cave_fixture);
    defer map.deinit();
    const g = try terrain.Ground.create();
    defer g.destroy();
    g.buildSurface(&map);
    const site = cave.site(map.placements.items[0], g).?;
    const cut = site.openingCut();
    const openings: []const cave.OpeningCut = &.{cut};
    const whole: []const cave.OpeningCut = &.{};
    var wall = std.ArrayListUnmanaged(StoneVertex){};
    defer wall.deinit(std.heap.page_allocator);
    const area = struct {
        fn of(vertices: []const StoneVertex) f32 {
            var sum: f32 = 0;
            for (0..vertices.len / 3) |i| {
                const a, const b, const c = vertices[3 * i ..][0..3].*;
                sum += b.p.subtract(a.p).crossProduct(c.p.subtract(a.p)).length() / 2;
            }
            return sum;
        }
    }.of;
    try canvas.record(&wall, emitWalls, .{ g, g.floorWindow(), whole });
    const intact_area = area(wall.items);
    wall.clearRetainingCapacity();
    try canvas.record(&wall, emitWalls, .{ g, g.floorWindow(), openings });
    const rim = cut.rim(0);
    var opening_area: f32 = 0;
    for (rim[1 .. rim.len - 1], rim[2..]) |a, b| {
        opening_area += a.subtract(rim[0]).crossProduct(b.subtract(rim[0])).length() / 2;
    }
    try std.testing.expectApproxEqAbs(opening_area, intact_area - area(wall.items), 0.001);
}
