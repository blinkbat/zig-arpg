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
const cliff_rim = @import("cliff_rim.zig");
const waterfall = @import("waterfall.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");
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

fn tagFor(kind: terrain.WaterKind, flow: Flow) f32 {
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
const plinth_inset: f32 = 0.64;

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

fn waterTag(k: terrain.Cell) f32 {
    return tagFor(k.water_kind, .sheet);
}

fn curvedCell(g: *const terrain.Ground, c: usize, sheet: enum { tops, water }) void {
    const m = terrain.center(c);
    const k = g.cells[c];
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
        const outer = g.cells[b.outside];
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

const WaterRuns = struct {
    g: *const terrain.Ground,
    j: usize,
    i: usize,
    last: usize,

    fn next(r: *WaterRuns) ?[2]usize {
        while (r.i <= r.last) {
            const first = r.i;
            const c = terrain.index(first, r.j);
            const k = r.g.cells[c];
            r.i += 1;
            if (r.g.corners[c] != 0) {
                curvedCell(r.g, c, .water);
                continue;
            }
            if (!k.wet) continue;
            while (r.i <= r.last) : (r.i += 1) {
                const n = terrain.index(r.i, r.j);
                if (r.g.corners[n] != 0 or !joins(k, r.g.cells[n])) break;
            }
            return .{ first, r.i - 1 };
        }
        return null;
    }

    fn joins(k: terrain.Cell, n: terrain.Cell) bool {
        return n.wet and n.water == k.water and n.water_kind == k.water_kind;
    }
};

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
        const y = s.g.cells[first].y;
        var it = square.cells();
        while (it.next()) |c| if (s.g.corners[c] != 0 or s.g.cells[c].sloped() or s.g.cells[c].y != y) return null;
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
    if (g.corners[c] != 0) return curvedCell(g, c, .tops);
    const k = g.cells[c];
    const fy = arena.floor_y;
    const i, const j = terrain.coords(c);
    const x0, const x1 = terrain.cellSpan(i, i + 1, g.hx);
    const z0, const z1 = terrain.cellSpan(j, j + 1, g.hz);
    facing(v(x0, fy + k.at(c, x0, z0), z0), v(x0, fy + k.at(c, x0, z1), z1), v(x1, fy + k.at(c, x1, z1), z1), v(x1, fy + k.at(c, x1, z0), z0), v(0, 1, 0), color);
}

fn emitSkirt(g: *const terrain.Ground, win: Window) void {
    const bottom = base_y + g.lowest;
    const cliff = rgb(cliff_color);
    texCoord(0, Tag.cliff.value());
    for ([_]f32{ -1, 1 }) |side| for (std.enums.values(terrain.Axis)) |axis| {
        const along_x = axis == .x;
        const first, const last = if (along_x) .{ win.i0, win.i1 } else .{ win.j0, win.j1 };
        const fixed = if (along_x) (if (side < 0) win.j0 else win.j1) else (if (side < 0) win.i0 else win.i1);
        const outer = side * if (along_x) g.hz else g.hx;
        const inner = outer - side * plinth_inset;
        const extent = if (along_x) g.hx else g.hz;
        const inner_extent = extent - plinth_inset;
        const outward = if (along_x) v(0, 0, side) else v(side, 0, 0);
        var start = first;
        while (start <= last) {
            const c = if (along_x) terrain.index(start, fixed) else terrain.index(fixed, start);
            const cell = g.cells[c];
            var end = start + 1;
            if (!cell.sloped()) while (end <= last) : (end += 1) {
                const next = if (along_x) terrain.index(end, fixed) else terrain.index(fixed, end);
                if (g.cells[next].sloped() or g.cells[next].y != cell.y) break;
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

// Draw level runs of wet cells after opaque ground.
fn emitWater(g: *const terrain.Ground, win: Window) void {
    if (g.flat) return;
    const fy = arena.floor_y;
    const color = rgb(deep_water);
    for (win.j0..win.j1 + 1) |j| {
        const z0, const z1 = terrain.cellSpan(j, j + 1, g.hz);
        var runs = WaterRuns{ .g = g, .j = j, .i = win.i0, .last = win.i1 };
        while (runs.next()) |run| {
            const x0, const x1 = terrain.cellSpan(run[0], run[1] + 1, g.hx);
            const first = terrain.index(run[0], j);
            texCoord(0, waterTag(g.cells[first]));
            levelQuad(x0, x1, z0, z1, fy + g.cells[first].water, color);
        }
    }
}

const WallPainter = struct {
    g: *const terrain.Ground,
    openings: []const cave.OpeningCut,
    pouring: bool = false,

    fn wall(w: *WallPainter, a: usize, b: usize, ends: [2]terrain.Point, out: V) void {
        const ka = &w.g.cells[a];
        const kb = &w.g.cells[b];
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
        const ka = &w.g.cells[a];
        const kb = &w.g.cells[b];
        const toward = terrain.Point{ out.x, out.z };
        if (ka.pours(kb.*)) {
            w.falls.appendAssumeCapacity(.between(ka.*, kb.*, ends, toward));
        } else if (kb.pours(ka.*)) w.falls.appendAssumeCapacity(.between(kb.*, ka.*, ends, -toward));
    }
};

fn emitWalls(g: *const terrain.Ground, tile: Window, openings: []const cave.OpeningCut) void {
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

fn emitRims(g: *const terrain.Ground, tile: Window) !void {
    var gatherer = cliff_rim.Gatherer{ .g = g };
    defer gatherer.edges.deinit(std.heap.page_allocator);
    walkWalls(g, tile, &gatherer);
    const own = gatherer.edges.items.len;
    if (own != 0) walkWallsAround(g, tile, &gatherer);
    if (gatherer.failed) return error.OutOfMemory;
    cliff_rim.emit(gatherer.edges.items, own);
}

pub fn walkWalls(g: *const terrain.Ground, tile: Window, visitor: anytype) void {
    const hx = g.hx;
    const hz = g.hz;
    const floor = g.floorWindow();
    for (tile.j0..tile.j1 + 1) |j| for (tile.i0..tile.i1 + 1) |i| {
        const a = terrain.index(i, j);
        const ka = g.cells[a];
        if (g.corners[a] != 0) for (0..terrain.turns.len) |corner| {
            const bend = g.bend(a, corner) orelse continue;
            const other = g.cells[bend.outside];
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
            const kb = g.cells[b];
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
                if (g.cells[left].y == g.cells[right].y and !g.cells[left].sloped() and !g.cells[right].sloped()) continue;
                const span: [2]terrain.Point = if (end == 0) .{ corner, ends[end] } else .{ ends[end], corner };
                visitor.wall(left, right, span, out);
            }
            if (ends[0][along] >= ends[1][along]) continue;
            visitor.wall(a, b, ends, out);
        }
    };
}

fn cellWall(g: *const terrain.Ground, a: usize, b: usize, ends: [2]terrain.Point, out: V, cliff: Color, openings: []const cave.OpeningCut) void {
    const ka = g.cells[a];
    const kb = g.cells[b];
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
    const gpa = std.heap.page_allocator;
    const g = try gpa.create(terrain.Ground);
    defer gpa.destroy(g);
    for (std.enums.values(terrain.WaterKind)) |kind| {
        var map = World{};
        defer map.deinit();
        terrain.paint(&map, -8, 8, -8, 0, 1);
        terrain.paint(&map, -6, 6, -4, 0, 0);
        terrain.paint(&map, -6, 6, 0, 4, -1);
        for (&map.terrain.levels, &map.terrain.water, 0..) |level, *stored, c| {
            const x, const z = terrain.center(c);
            if (@abs(x) < 6 and @abs(z) < 4) stored.* = kind.store(level + 1);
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
    const fy = arena.floor_y;
    const wood = rgb(ladder_color);
    texCoord(wardrobe.bandOffset(band), 0.2);
    const across = v(-l.dz, 0, l.dx);
    const at = l.back(terrain.Ladder.rail_inset);
    const low = fy + l.low;
    const high = fy + @max(l.high, l.low + 0.6) + terrain.Ladder.lip_rise;
    const rail = v(@abs(across.x) * 0.06 + @abs(l.dx) * 0.06, high - low, @abs(across.z) * 0.06 + @abs(l.dz) * 0.06);
    const half = terrain.Ladder.rail_half_span;
    for ([_]f32{ -half, half }) |s| slab(v(at[0] + across.x * s, (low + high) / 2, at[1] + across.z * s), rail, wood);
    var y = low + terrain.Ladder.first_rung;
    while (y < high - 0.1) : (y += terrain.Ladder.rung_spacing) slab(v(at[0], y, at[1]), v(@abs(across.x) * 2 * half + @abs(l.dx) * 0.04, terrain.Ladder.rung_thickness, @abs(across.z) * 2 * half + @abs(l.dz) * 0.04), wood);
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

const top_tile = 64;
const ground_tile = 8;

const Sheet = enum { skirt, ladders, water, hanging };
const Openings = std.BoundedArray(cave.OpeningCut, arena.PlacementCap.caves.limit());
const water_plane_count = 2 * terrain.level_count;
pub const WaterLevels = std.StaticBitSet(water_plane_count);

const WaterTile = struct {
    levels: WaterLevels = .initEmpty(),
    reflective: WaterLevels = .initEmpty(),

    fn fromVertices(vertices: []const StoneVertex) WaterTile {
        var tile = WaterTile{};
        for (vertices) |*vertex| {
            const rise = vertex.p.y - arena.floor_y;
            const level: i8 = @intFromFloat(@round(rise / terrain.step));
            const plane = waterPlane(level, @abs(rise - terrain.levelRise(level)) < terrain.water_drop / 2);
            tile.levels.set(plane);
            if (vertex.uv.y != Tag.lava.value()) tile.reflective.set(plane);
        }
        return tile;
    }
};

const LadderBands = struct {
    version: ?u64 = null,
    bands: [terrain.max_ladders]wardrobe.Band = @splat(Part.ladder_wood.band()),

    fn update(cache: *LadderBands, g: *const terrain.Ground, cuts: *const wardrobe.Cuts) std.EnumSet(Sheet) {
        var changed = std.EnumSet(Sheet).initEmpty();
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
    water_key: ?u64 = null,
    cover_version: u64 = 0,
    ladders: LadderBands = .{},
    openings: Openings = .{},
    sheets: std.EnumArray(Sheet, grove_mesh.Batch) = .initFill(.{ .vertices = &.{}, .items = &.{} }),
    water_tiles: []WaterTile = &.{},

    fn sheet(m: *const GroundMesh, s: Sheet) *const grove_mesh.Batch {
        return m.sheets.getPtrConst(s);
    }

    fn release(m: *GroundMesh) void {
        for (&m.sheets.values) |batch| batch.deinit();
        std.heap.page_allocator.free(m.water_tiles);
        m.* = .{};
    }
};

const ChunkSheet = enum { walls, tops, rims };
const chunks_across = terrain.side / top_tile;
const chunk_count = chunks_across * chunks_across;
const Chunk = struct { key: ?u64 = null, batch: grove_mesh.Batch = .{} };
const Chunks = std.EnumArray(ChunkSheet, [chunk_count]Chunk);

fn chunkWindow(floor: Window, n: usize) ?Window {
    const i = floor.i0 + n % chunks_across * top_tile;
    const j = floor.j0 + n / chunks_across * top_tile;
    if (i > floor.i1 or j > floor.j1) return null;
    return (Window{ .i0 = i, .i1 = i + top_tile - 1, .j0 = j, .j1 = j + top_tile - 1 }).clip(floor);
}

fn chunkKey(g: *const terrain.Ground, sheet: ChunkSheet, window: Window, openings: []const cave.OpeningCut) u64 {
    const Source = extern struct { y: f32, slope: [2]f32, corners: u32, water: f32, cover: i8, wet: bool, even: bool, kind: u8 };
    const reach = 2;
    var hash = std.hash.Wyhash.init(0);
    hash.update(std.mem.asBytes(&[2]f32{ g.hx, g.hz }));
    if (sheet == .walls) hash.update(std.mem.sliceAsBytes(openings));
    if (sheet == .rims) for (g.ladders.constSlice()) |*ladder| hash.update(std.mem.asBytes(&[3]f32{ ladder.x, ladder.z, ladder.high }));
    const near = window.grow(reach);
    var line: [top_tile + 2 * reach]Source = undefined;
    for (near.j0..near.j1 + 1) |j| {
        for (line[0..near.columns()], near.i0..) |*source, i| {
            const c = terrain.index(i, j);
            const k = &g.cells[c];
            source.* = .{
                .y = k.y,
                .slope = .{ k.gx, k.gz },
                .corners = g.corners[c],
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

fn emitChunk(g: *const terrain.Ground, sheet: ChunkSheet, window: Window, list: *std.ArrayListUnmanaged(StoneVertex), items: *std.ArrayListUnmanaged(grove_mesh.Item), openings: []const cave.OpeningCut) !void {
    switch (sheet) {
        .walls => if (g.shape_window) |shape| try emitTiles(g, list, items, window.clip(shape.grow(1)), ground_tile, emitWalls, .{openings}),
        .tops => try emitTiles(g, list, items, window, top_tile, emitTops, .{}),
        .rims => if (g.shape_window) |shape| try emitTiles(g, list, items, window.clip(shape.grow(1)), ground_tile, emitRims, .{}),
    }
}

fn bakeChunks(g: *const terrain.Ground, sheet: ChunkSheet, openings: []const cave.OpeningCut, rows: ?[2]usize) !bool {
    const chunks = ground_chunks.getPtr(sheet);
    const gpa = std.heap.page_allocator;
    var changed = false;
    var list = std.ArrayListUnmanaged(StoneVertex){};
    defer list.deinit(gpa);
    for (chunks, 0..) |*chunk, n| {
        const window = chunkWindow(g.floorWindow(), n);
        if (window != null and rows != null and (rows.?[0] > window.?.j1 + 1 or rows.?[1] + 1 < window.?.j0)) continue;
        const key = if (window) |w| chunkKey(g, sheet, w, openings) else null;
        if (key == chunk.key) continue;
        var items = std.ArrayListUnmanaged(grove_mesh.Item){};
        defer items.deinit(gpa);
        list.clearRetainingCapacity();
        if (window) |w| try canvas.record(&list, emitChunk, .{ g, sheet, w, &list, &items, openings });
        const batch = try grove_mesh.Batch.load(list.items, &items);
        chunk.batch.deinit();
        chunk.* = .{ .key = key, .batch = batch };
        changed = true;
    }
    return changed;
}

var ground_mesh: GroundMesh = .{};
var ground_chunks: Chunks = .initFill(@splat(.{}));

pub fn releaseGround() void {
    ground_mesh.release();
    for (&ground_chunks.values) |*chunks| for (chunks) |*chunk| {
        chunk.batch.deinit();
        chunk.* = .{};
    };
}

fn emitTiles(g: *const terrain.Ground, list: *std.ArrayListUnmanaged(StoneVertex), items: *std.ArrayListUnmanaged(grove_mesh.Item), active: Window, comptime tile_side: usize, comptime emit: anytype, args: anytype) !void {
    const floor = g.floorWindow();
    const draw = active.clip(floor);
    if (draw.isEmpty()) return;
    var j = draw.j0 - (draw.j0 - floor.j0) % tile_side;
    while (j <= draw.j1) : (j += tile_side) {
        var i = draw.i0 - (draw.i0 - floor.i0) % tile_side;
        while (i <= draw.i1) : (i += tile_side) {
            const first = list.items.len;
            const tile = Window{ .i0 = i, .i1 = @min(i + tile_side - 1, floor.i1), .j0 = j, .j1 = @min(j + tile_side - 1, floor.j1) };
            const emitted = @call(.auto, emit, .{ g, tile } ++ args);
            if (@TypeOf(emitted) != void) try emitted;
            try grove_mesh.appendItem(items, list.items, first);
        }
    }
}

fn emitWaterTiles(g: *const terrain.Ground, list: *std.ArrayListUnmanaged(StoneVertex), items: *std.ArrayListUnmanaged(grove_mesh.Item)) !void {
    const wet = g.water_window orelse return;
    try emitTiles(g, list, items, wet.grow(1), ground_tile, emitWater, .{});
}

fn waterKey(g: *const terrain.Ground) ?u64 {
    const wet = g.water_window orelse return null;
    if (g.flat) return null;
    var hash = std.hash.Wyhash.init(0);
    hash.update(std.mem.asBytes(&[2]f32{ g.hx, g.hz }));
    var cells = wet.grow(1).cells();
    while (cells.next()) |c| {
        const k = &g.cells[c];
        if (!k.wet) {
            if (g.corners[c] == 0) continue;
            for (0..terrain.turns.len) |n| {
                const bend = g.bend(c, n) orelse continue;
                if (g.cells[bend.outside].wet) break;
            } else continue;
        }
        const surface = if (k.wet) k.water else -std.math.inf(f32);
        hash.update(std.mem.asBytes(&[4]u32{ @intCast(c), g.corners[c], @bitCast(surface), @intFromEnum(k.water_kind) }));
    }
    return hash.final();
}

fn emitSheet(g: *const terrain.Ground, sheet: Sheet, list: *std.ArrayListUnmanaged(StoneVertex), items: *std.ArrayListUnmanaged(grove_mesh.Item), cuts: *const wardrobe.Cuts) !void {
    switch (sheet) {
        .skirt => {
            emitSkirt(g, g.floorWindow());
            try grove_mesh.appendItem(items, list.items, 0);
        },
        .water => if (!g.flat) try emitWaterTiles(g, list, items),
        .ladders => {
            for (g.ladders.constSlice()) |l| {
                if (l.raised) continue;
                const first = list.items.len;
                emitLadder(l, cuts.bandFor(.ladder_wood, l.look));
                try grove_mesh.appendItem(items, list.items, first);
            }
        },
        .hanging => for (g.ladders.constSlice(), 0..) |l, i| {
            if (!l.raised) continue;
            const band = cuts.bandFor(l.part(), l.look);
            for (0..l.stack().sections()) |section| {
                const first = list.items.len;
                emitTelescopic(l, section, band);
                var item = grove_mesh.itemFrom(list.items, first) orelse continue;
                item.id = @bitCast(SectionId{ .ladder = @intCast(i), .section = @intCast(section) });
                try items.append(std.heap.page_allocator, item);
            }
        },
    }
}

fn bakeBatch(g: *const terrain.Ground, sheet: Sheet, water_tiles: *[]WaterTile, cuts: *const wardrobe.Cuts) !grove_mesh.Batch {
    const gpa = std.heap.page_allocator;
    var list = std.ArrayListUnmanaged(StoneVertex){};
    defer list.deinit(gpa);
    if (ground_mesh.sheet(sheet).array) |previous| try list.ensureTotalCapacity(gpa, previous.count);
    var items = std.ArrayListUnmanaged(grove_mesh.Item){};
    defer items.deinit(gpa);
    try canvas.record(&list, emitSheet, .{ g, sheet, &list, &items, cuts });
    var batch = try grove_mesh.Batch.take(&list, &items);
    errdefer batch.deinit();
    if (sheet == .water) {
        const tiles = try gpa.alloc(WaterTile, batch.items.len);
        errdefer gpa.free(tiles);
        for (batch.items, tiles) |item, *tile| tile.* = .fromVertices(batch.vertices[item.first..][0..item.count]);
        try batch.upload();
        water_tiles.* = tiles;
        return batch;
    }
    try batch.upload();
    return batch;
}

pub fn bakeGround(g: *const terrain.Ground, sites: []const cave.Site, cuts: *const wardrobe.Cuts) !bool {
    var openings: Openings = .{};
    for (sites) |site| if (site.hasMouth()) {
        openings.appendAssumeCapacity(site.openingCut());
    };
    if (ground_mesh.shape_serial == g.shape_serial) {
        const refreshed = ground_mesh.serial != g.serial;
        const moved = !calc.sameItems(cave.OpeningCut, ground_mesh.openings.constSlice(), openings.constSlice());
        if (refreshed) _ = try bakeChunks(g, .tops, &.{}, null);
        if (moved) _ = try bakeChunks(g, .walls, openings.constSlice(), null);
        const repainted = if (g.coverRowsSince(ground_mesh.cover_version)) |rows| try bakeChunks(g, .rims, &.{}, .{ rows.first, rows.end }) else false;
        ground_mesh.cover_version = g.cover_version;
        if (!refreshed and !moved and ground_mesh.ladders.version == g.ladder_version) return repainted;
        var ladders = ground_mesh.ladders;
        const changed = ladders.update(g, cuts);
        var pending = GroundMesh{};
        errdefer pending.release();
        var it = changed.iterator();
        while (it.next()) |sheet| pending.sheets.set(sheet, try bakeBatch(g, sheet, &pending.water_tiles, cuts));
        it = changed.iterator();
        while (it.next()) |sheet| {
            ground_mesh.sheets.getPtr(sheet).deinit();
            ground_mesh.sheets.set(sheet, pending.sheets.get(sheet));
        }
        ground_mesh.ladders = ladders;
        ground_mesh.serial = g.serial;
        ground_mesh.openings = openings;
        return refreshed or moved or repainted or changed.count() != 0;
    }
    var next = GroundMesh{ .serial = g.serial, .shape_serial = g.shape_serial, .cover_version = g.cover_version, .openings = openings, .water_key = waterKey(g) };
    _ = next.ladders.update(g, cuts);
    errdefer next.release();
    const keep_water = next.water_key == ground_mesh.water_key;
    for (std.enums.values(Sheet)) |sheet| {
        if (sheet == .water and keep_water) continue;
        next.sheets.set(sheet, try bakeBatch(g, sheet, &next.water_tiles, cuts));
    }
    for (std.enums.values(ChunkSheet)) |sheet| _ = try bakeChunks(g, sheet, openings.constSlice(), null);
    if (keep_water) {
        std.mem.swap(grove_mesh.Batch, next.sheets.getPtr(.water), ground_mesh.sheets.getPtr(.water));
        std.mem.swap([]WaterTile, &next.water_tiles, &ground_mesh.water_tiles);
    }
    ground_mesh.release();
    ground_mesh = next;
    return true;
}

fn groundMesh(g: *const terrain.Ground) ?*const GroundMesh {
    return if (ground_mesh.serial == g.serial) &ground_mesh else null;
}

// Only walls and ladders cast lamp shadows. Tops would self-shadow.
pub fn ground(g: *const terrain.Ground, view: SceneView, shader: rl.Shader) void {
    const mesh = groundMesh(g) orelse return;
    var batches = std.BoundedArray(*const grove_mesh.Batch, 2 + ground_chunks.values.len * chunk_count){};
    if (view != .lamp) batches.appendAssumeCapacity(mesh.sheet(.skirt));
    for (ground_chunks.getPtr(.walls)) |*chunk| {
        if (chunk.batch.items.len != 0) batches.appendAssumeCapacity(&chunk.batch);
    }
    if (mesh.sheet(.ladders).items.len != 0) batches.appendAssumeCapacity(mesh.sheet(.ladders));
    if (view != .lamp) for ([_]ChunkSheet{ .tops, .rims }) |sheet| {
        for (ground_chunks.getPtr(sheet)) |*chunk| {
            if (chunk.batch.items.len != 0) batches.appendAssumeCapacity(&chunk.batch);
        }
    };
    if (batches.len == 0) return;
    switch (view) {
        .all => grove_mesh.drawBatches(shader, null, batches.constSlice(), {}),
        .ortho, .perspective, .lamp => grove_mesh.drawBatches(shader, view, batches.constSlice(), {}),
    }
}

pub const Hanging = struct {
    serial: u64 = 0,
    stacks: [terrain.max_ladders]terrain.Ladder.Stack = @splat(.{}),

    pub fn of(g: *const terrain.Ground) Hanging {
        var hanging = Hanging{ .serial = g.serial };
        for (g.ladders.constSlice(), hanging.stacks[0..g.ladders.len]) |l, *stack| stack.* = l.stack();
        return hanging;
    }

    fn lift(hanging: *const Hanging, item: *const grove_mesh.Item) f32 {
        const id: SectionId = @bitCast(item.id);
        return hanging.stacks[id.ladder].lift(id.section);
    }
};

// Each section bakes where it lands and slides down through the model transform.
pub fn hangingLadders(hanging: *const Hanging, view: SceneView, shader: rl.Shader, model: ?i32) void {
    if (ground_mesh.serial != hanging.serial) return;
    const batch = ground_mesh.sheet(.hanging);
    const array = batch.array orelse return;
    var runs = LiftedRuns{ .items = batch.items, .hanging = hanging, .view = view };
    var lifted = runs.next() orelse return;
    const projection = paper.beginVertexArrays(shader, rl.gl.rlGetTextureIdDefault());
    defer paper.endVertexArrays();
    const transform = paper.ModelUniform.init(shader, projection, model);
    defer transform.reset();
    while (true) {
        transform.put(rl.math.matrixTranslate(0, lifted.lift, 0));
        var once = paper.Run.Once{ .run = lifted.run };
        array.drawRuns(&once);
        lifted = runs.next() orelse break;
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

fn waterSheet(g: *const terrain.Ground) ?*const grove_mesh.Batch {
    if (g.flat) return null;
    const sheet = (groundMesh(g) orelse return null).sheet(.water);
    return if (sheet.items.len == 0) null else sheet;
}

pub const VisibleWater = struct {
    const ClipBounds = struct { low: rl.Vector2, high: rl.Vector2 };

    levels: WaterLevels = .initEmpty(),
    reflective: WaterLevels = .initEmpty(),
    bounds: [water_plane_count]?ClipBounds = @splat(null),

    fn include(seen: *VisibleWater, levels: WaterLevels, clip: ClipBounds) void {
        var wet = levels.iterator(.{});
        while (wet.next()) |index| {
            if (seen.bounds[index]) |*visible| {
                visible.low = .init(@min(visible.low.x, clip.low.x), @min(visible.low.y, clip.low.y));
                visible.high = .init(@max(visible.high.x, clip.high.x), @max(visible.high.y, clip.high.y));
            } else seen.bounds[index] = clip;
        }
    }
};

pub fn waterInView(g: *const terrain.Ground, view: SceneView) VisibleWater {
    const sheet = waterSheet(g) orelse return .{};
    return visibleTiles(sheet.items, ground_mesh.water_tiles, view);
}

pub const LiquidView = enum { none, lava_only, water };

pub fn liquidsInView(g: *const terrain.Ground, view: SceneView) LiquidView {
    const sheet = waterSheet(g) orelse return .none;
    return visibleLiquids(sheet.items, ground_mesh.water_tiles, view);
}

fn visibleLiquids(items: []const grove_mesh.Item, tiles: []const WaterTile, view: SceneView) LiquidView {
    var result: LiquidView = .none;
    for (items, tiles) |item, tile| {
        if (tile.levels.count() == 0 or !item.inView(view)) continue;
        if (tile.reflective.count() != 0) return .water;
        result = .lava_only;
    }
    return result;
}

fn visibleTiles(items: []const grove_mesh.Item, tiles: []const WaterTile, view: SceneView) VisibleWater {
    var seen = VisibleWater{};
    for (items, tiles) |item, tile| {
        if (view == .ortho) {
            const bounds = view.ortho.sphere(item.center, item.radius);
            if (!bounds.reaches(view.ortho.low, view.ortho.high)) continue;
            seen.include(tile.reflective, .{
                .low = .init(bounds.x - bounds.rx, bounds.y - bounds.ry),
                .high = .init(bounds.x + bounds.rx, bounds.y + bounds.ry),
            });
        } else if (!item.inView(view)) continue;
        seen.levels.setUnion(tile.levels);
        seen.reflective.setUnion(tile.reflective);
    }
    return seen;
}

pub fn waterPlane(level: i8, shallow: bool) usize {
    return terrain.levelIndex(level) + if (shallow) @as(usize, terrain.level_count) else 0;
}

pub fn waterHeight(index: usize) f32 {
    const level = terrain.levelOfIndex(index % terrain.level_count);
    return arena.floor_y + if (index < terrain.level_count) terrain.waterRise(level) else terrain.levelRise(level);
}

pub const LightView = struct {
    screen: *const SceneView = &.all,
    reflections: ?*const VisibleWater = null,
    sway: f32 = 0,

    pub fn seesSphere(view: LightView, at: V, radius: f32) bool {
        const reach = radius + view.sway;
        if (view.screen.seesRaised(at, reach)) return true;
        const reflected_water = view.reflections orelse return false;
        var planes = reflected_water.reflective.iterator(.{});
        while (planes.next()) |index| {
            const reflected = v(at.x, 2 * waterHeight(index) - at.y, at.z);
            if (view.screen.seesRaised(reflected, reach)) return true;
        }
        return false;
    }
};

const WaterPlane = struct {
    tiles: []const WaterTile,
    index: usize,

    pub fn includes(plane: WaterPlane, item: usize) bool {
        return plane.tiles[item].levels.isSet(plane.index);
    }
};

pub fn water(g: *const terrain.Ground, view: SceneView, shader: rl.Shader, plane: ?usize) void {
    const sheet = waterSheet(g) orelse return;
    const index = plane orelse return grove_mesh.drawBatches(shader, view, &.{sheet}, {});
    grove_mesh.drawBatches(shader, view, &.{sheet}, WaterPlane{ .tiles = ground_mesh.water_tiles, .index = index });
}

test "mirror crops union only the tiles belonging to each water level" {
    var visible = VisibleWater{};
    const left = VisibleWater.ClipBounds{ .low = .init(-0.9, -0.5), .high = .init(-0.4, 0) };
    const right = VisibleWater.ClipBounds{ .low = .init(0.4, 0), .high = .init(0.9, 0.5) };
    var mixed = WaterLevels.initEmpty();
    mixed.set(0);
    mixed.set(1);
    visible.include(mixed, left);
    mixed.unset(1);
    mixed.set(2);
    visible.include(mixed, right);
    try std.testing.expectEqual(left.low, visible.bounds[0].?.low);
    try std.testing.expectEqual(right.high, visible.bounds[0].?.high);
    try std.testing.expectEqual(left, visible.bounds[1].?);
    try std.testing.expectEqual(right, visible.bounds[2].?);
}

test "only visible water tiles report their levels" {
    const murk = StoneVertex{ .p = v(0, waterHeight(waterPlane(0, false)), 0), .c = .white, .uv = .init(0, Tag.murkwater.value()) };
    var shallow = murk;
    shallow.p.y = waterHeight(waterPlane(0, true));
    const tiles = [_]WaterTile{ .fromVertices(&.{murk}), .fromVertices(&.{shallow}) };
    const items = [_]grove_mesh.Item{
        .{ .center = v(0, 0, -1), .radius = 1, .first = 0, .count = 1 },
        .{ .center = v(20, 0, -1), .radius = 1, .first = 1, .count = 2 },
    };
    const projection = rl.math.matrixOrtho(-8, 8, -8, 8, 0.1, 100);
    const near = visibleTiles(&items, &tiles, .{ .ortho = .init(projection) });
    try std.testing.expectEqual(@as(usize, 1), near.levels.count());
    try std.testing.expect(near.levels.isSet(waterPlane(0, false)));
    try std.testing.expectEqual(LiquidView.water, visibleLiquids(&items, &tiles, .{ .ortho = .init(projection) }));
    try std.testing.expectEqual(LiquidView.none, visibleLiquids(items[1..], tiles[1..], .{ .ortho = .init(projection) }));
    try std.testing.expectEqual(@as(usize, 2), visibleTiles(&items, &tiles, .all).levels.count());
}

test "lava sheets stay visible but only water at the same height needs a mirror" {
    const deep = waterPlane(0, false);
    const shallow = waterPlane(0, true);
    const lava = StoneVertex{ .p = v(0, waterHeight(deep), 0), .c = .white, .uv = .init(0, Tag.lava.value()) };
    var lip = lava;
    lip.p.y = waterHeight(shallow);
    const items = [_]grove_mesh.Item{.{ .center = v(0, 0, -1), .radius = 1, .first = 0, .count = 3 }};
    const view = SceneView{ .ortho = .init(rl.math.matrixOrtho(-8, 8, -8, 8, 0.1, 100)) };
    const molten = visibleTiles(&items, &.{.fromVertices(&.{ lava, lip })}, view);
    try std.testing.expectEqual(LiquidView.lava_only, visibleLiquids(&items, &.{.fromVertices(&.{ lava, lip })}, view));
    try std.testing.expectEqual(@as(usize, 2), molten.levels.count());
    try std.testing.expectEqual(@as(usize, 0), molten.reflective.count());
    for ([_]Tag{ .water, .murkwater, .soup }) |kind| {
        var pond = lava;
        pond.uv.y = kind.value();
        const mixed = visibleTiles(&items, &.{.fromVertices(&.{ pond, lava, lip })}, view);
        try std.testing.expectEqual(molten.levels, mixed.levels);
        try std.testing.expect(mixed.reflective.isSet(deep) and mixed.bounds[deep] != null);
        try std.testing.expect(!mixed.reflective.isSet(shallow) and mixed.bounds[shallow] == null);
    }
}

test "reflection runs submit only matching water tiles and keep mixed tiles" {
    var tiles: [4]WaterTile = @splat(.{});
    tiles[0].levels.set(0);
    tiles[1].levels.set(0);
    tiles[1].levels.set(1);
    tiles[2].levels.set(1);
    tiles[3].levels.set(2);
    var items: [tiles.len]grove_mesh.Item = undefined;
    for (&items, 0..) |*item, i| item.* = .{ .center = v(0, 0, 0), .radius = 1, .first = @intCast(i * 6), .count = 6 };
    for ([_]paper.Run{ .{ .first = 0, .count = 12 }, .{ .first = 6, .count = 12 }, .{ .first = 18, .count = 6 } }, 0..) |expected, i| {
        var runs = grove_mesh.SeenRuns(WaterPlane){ .items = &items, .view = .all, .selection = .{ .tiles = &tiles, .index = i } };
        try std.testing.expectEqual(expected, runs.next().?);
        try std.testing.expectEqual(@as(?paper.Run, null), runs.next());
    }
}

test "the skirt merges flat edges into trapezoids and keeps raised edge runs separate" {
    var map = World{ .floor_w = terrain_grid.max_floor, .floor_d = terrain_grid.max_floor };
    defer map.deinit();
    const g = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(g);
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
    try std.testing.expectApproxEqAbs(4 * (map.floor_w - plinth_inset) * slant, surface, 0.001);

    map.terrain.levels[terrain.index(terrain.side / 2, 0)] = 1;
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
    const gpa = std.heap.page_allocator;
    const g = try gpa.create(terrain.Ground);
    defer gpa.destroy(g);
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

test "chunked start-map walls preserve every tile of the full bake" {
    const Tile = struct {
        fn less(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    };
    const gpa = std.testing.allocator;
    const g = try gpa.create(terrain.Ground);
    defer gpa.destroy(g);
    var map = try map_bundle.loadBundled(map_bundle.intro_map);
    defer map.deinit();
    g.buildEditorSurface(&map);
    var vertices = [2]std.ArrayListUnmanaged(StoneVertex){ .{}, .{} };
    defer for (&vertices) |*list| list.deinit(std.heap.page_allocator);
    var tiles: [2][][]const u8 = undefined;
    var count: usize = 0;
    defer for (tiles[0..count]) |rows| gpa.free(rows);
    const openings: []const cave.OpeningCut = &.{};
    for (&vertices, &tiles, 0..) |*list, *rows, i| {
        var items = std.ArrayListUnmanaged(grove_mesh.Item){};
        defer items.deinit(std.heap.page_allocator);
        if (i == 0) {
            try canvas.record(list, emitTiles, .{ g, list, &items, g.floorWindow(), ground_tile, emitWalls, .{openings} });
        } else for (0..chunk_count) |n| {
            const w = chunkWindow(g.floorWindow(), n) orelse continue;
            try canvas.record(list, emitChunk, .{ g, .walls, w, list, &items, openings });
        }
        rows.* = try gpa.alloc([]const u8, items.items.len);
        count += 1;
        for (rows.*, items.items) |*row, item| row.* = std.mem.sliceAsBytes(list.items[item.first..][0..item.count]);
        std.mem.sortUnstable([]const u8, rows.*, {}, Tile.less);
    }
    try std.testing.expect(tiles[0].len > 0);
    try std.testing.expectEqual(tiles[0].len, tiles[1].len);
    for (tiles[0], tiles[1]) |a, b| try std.testing.expectEqualSlices(u8, a, b);
}

test "a ladder material only rebakes the affected sheet when its texture band changes" {
    var map = World{};
    defer map.deinit();
    const foot = try @import("game_fixture.zig").ladderCliff(&map, false);
    const raised = try map.add(.{ .kind = .ladder, .x = -0.25, .z = 2.25, .yaw = 90, .raised = true });
    const g = try std.heap.page_allocator.create(terrain.Ground);
    defer std.heap.page_allocator.destroy(g);
    g.buildEditorSurface(&map);
    var bands = LadderBands{};
    var cuts = wardrobe.Cuts{};
    _ = bands.update(g, &cuts);
    try std.testing.expectEqual(@as(usize, 0), bands.update(g, &cuts).count());
    for ([_]u32{ foot, raised }, [_]Sheet{ .ladders, .hanging }, 0..) |id, sheet, i| {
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
    const gpa = std.heap.page_allocator;
    var map = World{};
    defer map.deinit();
    _ = try @import("game_fixture.zig").ladderCliff(&map, false);
    _ = try map.add(.{ .kind = .ladder, .x = -0.25, .z = 2.25, .yaw = 90, .raised = true });
    const g = try gpa.create(terrain.Ground);
    defer gpa.destroy(g);
    g.buildEditorSurface(&map);
    const cuts = wardrobe.Cuts{};
    var sheets: std.EnumArray(Sheet, std.ArrayListUnmanaged(StoneVertex)) = .initFill(.{});
    var items: std.EnumArray(Sheet, std.ArrayListUnmanaged(grove_mesh.Item)) = .initFill(.{});
    defer for (&sheets.values, &items.values) |*list, *item_list| {
        list.deinit(gpa);
        item_list.deinit(gpa);
    };
    for ([_]Sheet{ .ladders, .hanging }) |sheet| try canvas.record(sheets.getPtr(sheet), emitSheet, .{ g, sheet, sheets.getPtr(sheet), items.getPtr(sheet), &cuts });
    const raised = g.ladders.get(1);
    const sections = items.get(.hanging).items;
    try std.testing.expectEqual(raised.stack().sections(), sections.len);
    for (sheets.get(.hanging).items) |vertex| try std.testing.expectEqual(Part.ladder_iron.band(), wardrobe.bandAt(vertex.uv.x));
    for (sheets.get(.ladders).items) |vertex| try std.testing.expect(vertex.uv.y < 0 or wardrobe.bandAt(vertex.uv.x) != Part.ladder_iron.band());

    var hanging = Hanging.of(g);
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
    hanging = .of(g);
    var landed = LiftedRuns{ .items = sections, .hanging = &hanging, .view = .all };
    const whole = landed.next().?;
    try std.testing.expectEqual(sheets.get(.hanging).items.len, whole.run.count);
    try std.testing.expectEqual(@as(f32, 0), whole.lift);
    try std.testing.expect(landed.next() == null);
}

test "every top follows one plane of the relief so tops, cliffs and scenery share their height" {
    const gpa = std.heap.page_allocator;
    var map = World{ .floor_w = 41, .floor_d = 40 };
    defer map.deinit();
    terrain.paint(&map, -8, 4, -6, 5, 1);
    for (&map.terrain.relief, 0..) |*relief, c| {
        const x, const z = terrain.center(c);
        relief.* = if (x > 5) .rumpled else if (z > 6) .smooth else if (x < -9) .rolling else .natural;
    }
    const g = try gpa.create(terrain.Ground);
    defer gpa.destroy(g);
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
        if (g.corners[c] != 0) continue;
        var sum: f32 = 0;
        for (t) |vertex| sum += g.reliefAt(vertex.p.x, vertex.p.z);
        const drawn = g.reliefAt(m.x, m.z);
        try std.testing.expectApproxEqAbs(drawn, sum / 3, 1e-4);
        raised += @intFromBool(drawn != 0);
    }
    try std.testing.expect(raised > 1000);
    try std.testing.expectApproxEqRel(map.floor_w * map.floor_d, area, 1e-4);
}

test "an edit rebakes only the chunks around it and paint alone leaves the tops" {
    const g = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(g);
    var map = World{ .floor_w = terrain_grid.max_floor, .floor_d = terrain_grid.max_floor };
    defer map.deinit();
    terrain.paint(&map, -4, 4, -4, 4, 1);
    g.buildEditorSurface(&map);
    const Keys = std.EnumArray(ChunkSheet, [chunk_count]?u64);
    const keysOf = struct {
        fn of(ground_: *const terrain.Ground) Keys {
            var keys: Keys = undefined;
            for (std.enums.values(ChunkSheet)) |sheet| for (keys.getPtr(sheet), 0..) |*key, n| {
                key.* = if (chunkWindow(ground_.floorWindow(), n)) |window| chunkKey(ground_, sheet, window, &.{}) else null;
            };
            return keys;
        }
        fn changed(a: *const Keys, b: *const Keys, sheet: ChunkSheet) usize {
            var count: usize = 0;
            for (a.getPtrConst(sheet), b.getPtrConst(sheet)) |x, y| count += @intFromBool(x.? != y.?);
            return count;
        }
    };
    const before = keysOf.of(g);
    g.buildEditorSurface(&map);
    const again = keysOf.of(g);
    try std.testing.expectEqual(0, keysOf.changed(&before, &again, .tops) + keysOf.changed(&before, &again, .rims));

    const at = terrain.cellAt(20, 20).?;
    g.setCover(at, .sand, .inherit);
    const painted = keysOf.of(g);
    try std.testing.expectEqual(0, keysOf.changed(&before, &painted, .tops));
    try std.testing.expectEqual(1, keysOf.changed(&before, &painted, .rims));
    try std.testing.expectEqual(0, keysOf.changed(&before, &painted, .walls));

    map.terrain.levels[at] = 1;
    g.buildEditorSurface(&map);
    const raised = keysOf.of(g);
    try std.testing.expectEqual(1, keysOf.changed(&before, &raised, .tops));
    try std.testing.expectEqual(1, keysOf.changed(&before, &raised, .rims));
    try std.testing.expectEqual(1, keysOf.changed(&before, &raised, .walls));
}

test "water reuse follows resolved wet cells and curves but ignores distant dry edits" {
    const g = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(g);
    var map = World{ .floor_w = 32, .floor_d = 32 };
    defer map.deinit();
    const mid = terrain.side / 2;
    const center = terrain.index(mid, mid);
    for (mid - 2..mid + 3) |j| for (mid - 2..mid + 3) |i| {
        const c = terrain.index(i, j);
        map.terrain.levels[c] = -2;
        map.terrain.water[c] = terrain.WaterKind.clear.store(0);
    };
    map.terrain.levels[center] = -1;
    g.buildEditorSurface(&map);
    const wet = waterKey(g).?;
    const corners = g.corners[center];
    try std.testing.expect(g.cells[center].wet and corners != 0);
    map.terrain.levels[terrain.cellAt(9, 9).?] = 1;
    g.buildEditorSurface(&map);
    try std.testing.expectEqual(wet, waterKey(g).?);
    map.terrain.levels[center] = 0;
    g.buildEditorSurface(&map);
    try std.testing.expect(!g.cells[center].wet and g.stranded_water);
    try std.testing.expectEqual(corners, g.corners[center]);
    try std.testing.expect(wet != waterKey(g).?);
    map.terrain.levels[center] = -1;
    map.terrain.water[center] = terrain.WaterKind.lava.store(0);
    g.buildEditorSurface(&map);
    try std.testing.expect(wet != waterKey(g).?);
}

test "skipping flat cells outside the terrain window preserves top runs" {
    const gpa = std.heap.page_allocator;
    var map = World{};
    defer map.deinit();
    terrain.paint(&map, -8, 4, -6, 5, 2);
    terrain.paint(&map, 2, 10, -3, 8, -1);
    const g = try gpa.create(terrain.Ground);
    defer gpa.destroy(g);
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
    const play_camera = @import("play_camera.zig");
    const OrthoProjection = @import("render_target.zig").OrthoProjection;
    const gpa = std.heap.page_allocator;
    var map = try map_bundle.loadBundled(map_bundle.startingName().?);
    defer map.deinit();
    const g = try gpa.create(terrain.Ground);
    defer gpa.destroy(g);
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

    const aspect: f32 = 16.0 / 9.0;
    const camera = play_camera.at(g.startPosition(map.start).add(v(0, play_camera.focus_y, 0)), play_camera.viewHeight(aspect));
    const half_h = camera.fovy / 2;
    const half_w = half_h * aspect;
    const matrix = rl.math.matrixMultiply(rl.math.matrixLookAt(camera.position, camera.target, camera.up), rl.math.matrixOrtho(-half_w, half_w, -half_h, half_h, 0.1, 1000));
    const view = SceneView{ .ortho = OrthoProjection.init(matrix) };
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
    const g = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(g);
    g.build(&w);
    const gpa = std.heap.page_allocator;
    var wet_area: f32 = 0;
    for (g.cells) |k| {
        if (k.wet) wet_area += terrain.cell * terrain.cell;
    }
    var pond_area = wet_area;
    var bends: usize = 0;
    for (g.cells, 0..) |k, c| {
        if (!k.wet) continue;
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
        if (sheet == .tops) try canvas.record(&list, emitTops, .{ g, g.floorWindow() }) else try canvas.record(&list, emitWater, .{ g, g.floorWindow() });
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
    const g = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(g);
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
    w.terrain.levels[terrain.cellAt(0.25, 0.25).?] = 3;
    w.terrain.levels[terrain.cellAt(0.25, -0.25).?] = 2;
    const g = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(g);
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

test "ponds baked tile by tile cover exactly the water one pass over the whole floor emits" {
    var w = try map_bundle.loadBundled(map_bundle.shore_fixture);
    defer w.deinit();
    const g = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(g);
    g.build(&w);
    const gpa = std.heap.page_allocator;
    var whole = std.ArrayListUnmanaged(StoneVertex){};
    defer whole.deinit(gpa);
    try canvas.record(&whole, emitWater, .{ g, g.floorWindow() });
    var tiled = std.ArrayListUnmanaged(StoneVertex){};
    defer tiled.deinit(gpa);
    var items = std.ArrayListUnmanaged(grove_mesh.Item){};
    defer items.deinit(gpa);
    try canvas.record(&tiled, emitWaterTiles, .{ g, &tiled, &items });
    try std.testing.expect(items.items.len > 1);
    var areas: [2]f64 = .{ 0, 0 };
    for ([_][]const StoneVertex{ whole.items, tiled.items }, &areas) |list, *area| {
        for (std.mem.bytesAsSlice([3]StoneVertex, std.mem.sliceAsBytes(list))) |tri3| {
            const c = paper.triCenter(tri3[0].p, tri3[1].p, tri3[2].p);
            try std.testing.expect(g.wet(c.x, c.z));
            const normal = paper.triNormal(tri3[0].p, tri3[1].p, tri3[2].p);
            try std.testing.expect(normal.y > 0);
            area.* += 0.5 * normal.y;
        }
    }
    try std.testing.expect(areas[0] > 0);
    try std.testing.expectApproxEqRel(areas[0], areas[1], 1e-5);
    whole.clearRetainingCapacity();
    var full_items = std.ArrayListUnmanaged(grove_mesh.Item){};
    defer full_items.deinit(gpa);
    try canvas.record(&whole, emitTiles, .{ g, &whole, &full_items, g.floorWindow(), ground_tile, emitWater, .{} });
    try std.testing.expectEqualSlices(StoneVertex, whole.items, tiled.items);
    try std.testing.expectEqualSlices(grove_mesh.Item, full_items.items, items.items);
    for (items.items) |item| {
        for (tiled.items[item.first..][0..item.count]) |vertex| try std.testing.expect(rl.math.vector3Distance(vertex.p, item.center) <= item.radius + 1e-4);
    }
}

test "walls baked tile by tile are the faces one pass over the whole floor emits" {
    var w = try map_bundle.loadBundled(map_bundle.terrain_fixture);
    defer w.deinit();
    const g = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(g);
    g.build(&w);
    const gpa = std.heap.page_allocator;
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
    const g = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(g);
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
