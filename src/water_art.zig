const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const canvas = @import("canvas.zig");
const chunk_stream = @import("chunk_stream.zig");
const ground_art = @import("ground_art.zig");
const grove = @import("grove.zig");
const map_bundle = @import("map_bundle.zig");
const paper = @import("paper.zig");
const workers = @import("workers.zig");
const SceneView = @import("scene_view.zig").View;
const World = @import("world.zig").World;
const Tag = @import("surface_tags.zig").Tag;
const terrain = arena.terrain;
const At = chunk_stream.At;
const Area = chunk_stream.Area;
const Budget = chunk_stream.Budget;
const Ground = terrain.Ground;
const Ring = chunk_stream.Ring;
const Vertex = grove.Vertex;
const Window = terrain.Window;
const V = rl.Vector3;
const v = V.init;
const gpa = std.heap.page_allocator;
const tile_side = ground_art.ground_tile;

const plane_count = 2 * terrain.level_count;
pub const Levels = std.StaticBitSet(plane_count);

const Runs = struct {
    g: *const Ground,
    j: usize,
    i: usize,
    last: usize,

    fn next(r: *Runs) ?[2]usize {
        while (r.i <= r.last) {
            const first = r.i;
            const c = terrain.index(first, r.j);
            const k = r.g.cells.at(c);
            r.i += 1;
            if (r.g.corners.at(c) != 0) {
                ground_art.curvedCell(r.g, c, .water);
                continue;
            }
            if (!k.wet) continue;
            while (r.i <= r.last) : (r.i += 1) {
                const n = terrain.index(r.i, r.j);
                if (r.g.corners.at(n) != 0 or !joins(k, r.g.cells.at(n))) break;
            }
            return .{ first, r.i - 1 };
        }
        return null;
    }

    fn joins(k: terrain.Cell, n: terrain.Cell) bool {
        return n.wet and n.water == k.water and n.water_kind == k.water_kind;
    }
};

// Drawn after opaque ground.
pub fn emitWater(g: *const Ground, win: Window) void {
    const color = canvas.rgb(@import("liquids.zig").deep_water);
    for (win.j0..win.j1 + 1) |j| {
        const z0, const z1 = terrain.cellSpan(j, j + 1, g.hz);
        var runs = Runs{ .g = g, .j = j, .i = win.i0, .last = win.i1 };
        while (runs.next()) |run| {
            const x0, const x1 = terrain.cellSpan(run[0], run[1] + 1, g.hx);
            const k = g.cells.at(terrain.index(run[0], j));
            const y = arena.floor_y + k.water;
            canvas.texCoord(0, ground_art.waterTag(k));
            canvas.quad(v(x0, y, z0), v(x0, y, z1), v(x1, y, z1), v(x1, y, z0), color);
        }
    }
}

const Tile = struct {
    levels: Levels = .initEmpty(),
    reflective: Levels = .initEmpty(),

    fn fromVertices(vertices: []const Vertex) Tile {
        var tile = Tile{};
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

// Tiles line up with the floor's corner, so a chunk holds each tile that starts in it.
fn tilesOf(g: *const Ground, at: At) Window {
    const floor = g.floorWindow();
    const own = at.window().clip(floor);
    if (own.isEmpty()) return .empty;
    const left = std.mem.alignForward(usize, own.i0 - floor.i0, tile_side) + floor.i0;
    const top = std.mem.alignForward(usize, own.j0 - floor.j0, tile_side) + floor.j0;
    if (left > own.i1 or top > own.j1) return .empty;
    const right = left + std.mem.alignForward(usize, own.i1 + 1 - left, tile_side) - 1;
    const bottom = top + std.mem.alignForward(usize, own.j1 + 1 - top, tile_side) - 1;
    return (Window{ .i0 = left, .i1 = right, .j0 = top, .j1 = bottom }).clip(floor);
}

fn emitTiles(g: *const Ground, tiles: Window, list: *std.ArrayListUnmanaged(Vertex), items: *std.ArrayListUnmanaged(grove.Item)) !void {
    var j = tiles.j0;
    while (j <= tiles.j1) : (j += tile_side) {
        var i = tiles.i0;
        while (i <= tiles.i1) : (i += tile_side) {
            const first = list.items.len;
            emitWater(g, (Window{ .i0 = i, .i1 = i + tile_side - 1, .j0 = j, .j1 = j + tile_side - 1 }).clip(tiles));
            try grove.appendItem(items, list.items, first);
        }
    }
}

fn sourceCells(g: *const Ground, at: At) ?Window {
    const tiles = tilesOf(g, at);
    return if (tiles.isEmpty()) null else tiles.grow(1);
}

fn keyOf(g: *const Ground, at: At) ?u64 {
    var hash = std.hash.Wyhash.init(0);
    const around = sourceCells(g, at) orelse return null;
    const tiles = tilesOf(g, at);
    hash.update(std.mem.asBytes(&[4][2]f32{
        .{ @floatFromInt(tiles.i0), @floatFromInt(tiles.j0) },
        .{ @floatFromInt(tiles.i1), @floatFromInt(tiles.j1) },
        terrain.cellSpan(tiles.i0, tiles.i1 + 1, g.hx),
        terrain.cellSpan(tiles.j0, tiles.j1 + 1, g.hz),
    }));
    var wet = false;
    for (around.j0..around.j1 + 1) |j| for (around.i0..around.i1 + 1) |i| {
        const c = terrain.index(i, j);
        const k = g.cells.ref(c);
        const corners = if (tiles.containsCell(c)) g.corners.at(c) else 0;
        if (!k.wet) {
            if (corners == 0) continue;
            for (0..terrain.turns.len) |n| {
                const bend = g.bend(c, n) orelse continue;
                if (g.cells.ref(bend.outside).wet) break;
            } else continue;
        }
        wet = true;
        const surface = if (k.wet) k.water else -std.math.inf(f32);
        hash.update(std.mem.asBytes(&[4]u32{ @intCast(c), corners, @bitCast(surface), @intFromEnum(k.water_kind) }));
    };
    return if (wet) hash.final() else null;
}

// The cells one chunk reads, so a background build never touches ground the main thread changes or frees.
fn excerpt(g: *const Ground, at: At) !*Ground {
    return g.cellExcerpt(sourceCells(g, at));
}

const Chunk = struct {
    key: ?u64 = null,
    batch: grove.Batch = .{},
    tiles: []Tile = &.{},
    levels: Levels = .initEmpty(),
    bounds: paper.Bounds = .{ .center = .{ .x = 0, .y = 0, .z = 0 }, .radius = 0 },

    fn build(g: *const Ground, at: At) anyerror!Chunk {
        const key = keyOf(g, at) orelse return .{};
        var list = std.ArrayListUnmanaged(Vertex){};
        defer list.deinit(gpa);
        var items = std.ArrayListUnmanaged(grove.Item){};
        defer items.deinit(gpa);
        try canvas.record(&list, emitTiles, .{ g, tilesOf(g, at), &list, &items });
        if (list.items.len == 0) return .{ .key = key };
        var chunk = Chunk{ .key = key, .batch = try .take(&list, &items) };
        errdefer chunk.release();
        chunk.tiles = try gpa.alloc(Tile, chunk.batch.items.len);
        for (chunk.batch.items, chunk.tiles) |item, *tile| {
            tile.* = .fromVertices(chunk.batch.vertices[item.first..][0..item.count]);
            chunk.levels.setUnion(tile.levels);
        }
        chunk.bounds = grove.tileBounds(chunk.batch.items);
        return chunk;
    }

    fn buildOwned(part: *Ground, at: At) anyerror!Chunk {
        defer part.destroy();
        return build(part, at);
    }

    fn release(chunk: *Chunk) void {
        chunk.batch.deinit();
        gpa.free(chunk.tiles);
        chunk.* = .{};
    }

    fn uploadRest(chunk: *Chunk) !void {
        var budget = Budget.unlimited;
        _ = try chunk.batch.uploadSome(&budget);
    }

    fn inView(chunk: *const Chunk, view: SceneView) bool {
        return chunk.tiles.len != 0 and view.seesRaised(chunk.bounds.center, chunk.bounds.radius);
    }

    fn residentBytes(chunk: *const Chunk) usize {
        return chunk.batch.bytes() + std.mem.sliceAsBytes(chunk.batch.items).len + std.mem.sliceAsBytes(chunk.tiles).len;
    }
};

const Placed = struct {
    at: At,
    chunk: *const Chunk,

    fn before(ahead: [2]f32, a: Placed, b: Placed) bool {
        return a.reach(ahead) > b.reach(ahead);
    }

    fn reach(p: Placed, ahead: [2]f32) f32 {
        return @as(f32, @floatFromInt(p.at.x)) * ahead[0] + @as(f32, @floatFromInt(p.at.z)) * ahead[1];
    }
};

pub const Water = struct {
    const Loader = chunk_stream.Loader(*Ground, Chunk, Chunk.buildOwned, Chunk.release);

    held: std.AutoArrayHashMapUnmanaged(At, Chunk) = .{},
    loader: Loader = .{},
    wanted: std.ArrayListUnmanaged(At) = .{},
    order: std.ArrayListUnmanaged(Placed) = .{},
    shape_serial: u64 = 0,
    tiles: Ground.Moment = .{},
    ring: ?Ring = null,
    late: usize = 0,

    pub fn has(w: *const Water, at: At) bool {
        return w.held.contains(at);
    }

    pub fn draws(w: *const Water, at: At) bool {
        const chunk = w.held.getPtr(at) orelse return false;
        return chunk.batch.complete();
    }

    pub fn update(w: *Water, g: *const Ground, near_hero: ?Ring, budget: *Budget) !void {
        const area = Area.ofFloor(g.hx, g.hz);
        const ring = if (area.whole()) null else near_hero;
        const reshaped = w.shape_serial != g.shape_serial;
        const arrived = reshaped or ring == null or w.ring == null or ring.?.arrived;
        if (reshaped) w.loader.cancel();
        w.dropFar(area, ring);
        if (reshaped) {
            w.refresh(g) catch |err| {
                w.tiles = .{};
                return err;
            };
            w.tiles = g.tiles.moment();
        }
        w.shape_serial = g.shape_serial;
        w.ring = ring;
        if (arrived) return w.finish(g);
        while (w.loader.take()) |built| {
            var chunk = try built.result;
            if (w.has(built.at) or !ring.?.keeps(built.at)) chunk.release() else try w.put(built.at, chunk);
        }
        try ring.?.missing(area, w, &w.wanted, gpa);
        for (w.wanted.items) |at| {
            if (ring.?.needs(at)) {
                try w.put(at, if (w.loader.building(at)) try w.loader.now(undefined, at) else try .build(g, at));
            } else if (!w.loader.building(at) and w.loader.idle()) w.loader.request(try excerpt(g, at), &.{at});
        }
        for (w.held.keys(), w.held.values()) |at, *chunk| {
            if (chunk.batch.complete()) continue;
            if (!ring.?.needs(at)) {
                _ = try chunk.batch.uploadSome(budget);
                continue;
            }
            try chunk.uploadRest();
            w.late += 1;
            @import("frame_watch.zig").count(.late_chunks, 1);
        }
    }

    // A fade or an edit covers the wait.
    pub fn finish(w: *Water, g: *const Ground) !void {
        const area = Area.ofFloor(g.hx, g.hz);
        if (w.ring) |ring| {
            try ring.missing(area, w, &w.wanted, gpa);
        } else {
            w.wanted.clearRetainingCapacity();
            if (w.held.count() != area.count()) for (0..area.count()) |i| {
                if (!w.has(area.chunk(i))) try w.wanted.append(gpa, area.chunk(i));
            };
        }
        if (w.wanted.items.len != 0) {
            w.loader.cancel();
            try w.build(g, w.wanted.items);
        }
        for (w.held.values()) |*chunk| try chunk.uploadRest();
    }

    fn put(w: *Water, at: At, chunk: Chunk) !void {
        var owned = chunk;
        errdefer owned.release();
        try w.order.ensureTotalCapacity(gpa, w.held.count() + 1);
        try w.held.putNoClobber(gpa, at, owned);
    }

    fn dropFar(w: *Water, area: Area, ring: ?Ring) void {
        var i = w.held.count();
        while (i > 0) {
            i -= 1;
            const at = w.held.keys()[i];
            if (area.index(at) != null and (ring == null or ring.?.keeps(at))) continue;
            w.held.values()[i].release();
            w.held.swapRemoveAt(i);
        }
    }

    const Job = struct {
        g: *const Ground,
        chunks: []const At,
        results: []anyerror!Chunk,

        fn run(job: Job, i: usize) void {
            job.results[i] = Chunk.build(job.g, job.chunks[i]);
        }
    };

    fn build(w: *Water, g: *const Ground, chunks: []const At) !void {
        const results = try gpa.alloc(anyerror!Chunk, chunks.len);
        defer gpa.free(results);
        workers.each(chunks.len, Job{ .g = g, .chunks = chunks, .results = results }, Job.run);
        var failed: ?anyerror = null;
        for (chunks, results) |at, result| {
            w.replace(at, result catch |err| {
                failed = err;
                continue;
            }) catch |err| {
                failed = err;
            };
        }
        if (failed) |err| return err;
    }

    fn replace(w: *Water, at: At, chunk: Chunk) !void {
        const slot = w.held.getPtr(at) orelse return w.put(at, chunk);
        slot.release();
        slot.* = chunk;
    }

    const Keys = struct {
        g: *const Ground,
        chunks: []const At,
        keys: []?u64,

        fn run(job: Keys, i: usize) void {
            job.keys[i] = keyOf(job.g, job.chunks[i]);
        }
    };

    fn candidates(w: *Water, g: *const Ground) !void {
        w.wanted.clearRetainingCapacity();
        if (!g.tiles.continues(w.tiles) or g.tiles.clock <= w.tiles.clock) {
            return w.wanted.appendSlice(gpa, w.held.keys());
        }
        const near = g.tiles.changedAround(w.tiles.clock);
        for (w.held.keys()) |at| {
            const window = at.window();
            if (near.isSet(terrain.tileOf(window.i0, window.j0))) try w.wanted.append(gpa, at);
        }
    }

    fn refresh(w: *Water, g: *const Ground) !void {
        try w.candidates(g);
        const chunks = w.wanted.items;
        const keys = try gpa.alloc(?u64, chunks.len);
        defer gpa.free(keys);
        workers.each(keys.len, Keys{ .g = g, .chunks = chunks, .keys = keys }, Keys.run);
        var n: usize = 0;
        for (chunks, keys) |at, key| {
            if (w.held.getPtr(at).?.key == key) continue;
            chunks[n] = at;
            n += 1;
        }
        try w.build(g, chunks[0..n]);
    }

    pub fn deinit(w: *Water) void {
        w.loader.cancel();
        for (w.held.values()) |*chunk| chunk.release();
        w.held.deinit(gpa);
        w.wanted.deinit(gpa);
        w.order.deinit(gpa);
        w.* = .{};
    }

    pub fn residentBytes(w: *const Water) usize {
        var total: usize = 0;
        for (w.held.values()) |*chunk| total += chunk.residentBytes();
        return total;
    }

    pub fn inView(w: *const Water, view: SceneView) VisibleWater {
        var seen = VisibleWater{};
        for (w.held.values()) |*chunk| if (chunk.inView(view)) seen.includeTiles(chunk.batch.items, chunk.tiles, view);
        return seen;
    }

    pub fn liquids(w: *const Water, view: SceneView) LiquidView {
        var result: LiquidView = .none;
        for (w.held.values()) |*chunk| {
            if (!chunk.inView(view)) continue;
            switch (visibleLiquids(chunk.batch.items, chunk.tiles, view)) {
                .none => {},
                .lava_only => result = .lava_only,
                .water => return .water,
            }
        }
        return result;
    }

    // Far chunks first, so a pond on a terrace blends over the water below it.
    fn arrange(w: *Water, view: SceneView, plane: ?usize, ahead: [2]f32) []const Placed {
        w.order.clearRetainingCapacity();
        for (w.held.keys(), w.held.values()) |at, *chunk| {
            if (plane) |index| if (!chunk.levels.isSet(index)) continue;
            if (chunk.inView(view)) w.order.appendAssumeCapacity(.{ .at = at, .chunk = chunk });
        }
        std.mem.sort(Placed, w.order.items, ahead, Placed.before);
        return w.order.items;
    }

    pub fn draw(w: *Water, view: SceneView, shader: rl.Shader, plane: ?usize) void {
        const eye = rl.gl.rlGetMatrixModelview();
        const chunks = w.arrange(view, plane, .{ -eye.m2, -eye.m10 });
        if (chunks.len == 0) return;
        _ = paper.beginVertexArrays(shader, rl.gl.rlGetTextureIdDefault());
        defer paper.endVertexArrays();
        for (chunks) |placed| {
            const chunk = placed.chunk;
            const array = chunk.batch.array orelse continue;
            if (plane) |index| {
                var runs = grove.SeenRuns(Plane){ .items = chunk.batch.items, .view = view, .selection = .{ .tiles = chunk.tiles, .index = index } };
                array.drawRuns(&runs);
            } else {
                var runs = grove.SeenRuns(void){ .items = chunk.batch.items, .view = view, .selection = {} };
                array.drawRuns(&runs);
            }
        }
    }
};

pub const VisibleWater = struct {
    const ClipBounds = struct { low: rl.Vector2, high: rl.Vector2 };

    levels: Levels = .initEmpty(),
    reflective: Levels = .initEmpty(),
    bounds: [plane_count]?ClipBounds = @splat(null),

    fn include(seen: *VisibleWater, levels: Levels, clip: ClipBounds) void {
        var wet = levels.iterator(.{});
        while (wet.next()) |index| {
            if (seen.bounds[index]) |*visible| {
                visible.low = .init(@min(visible.low.x, clip.low.x), @min(visible.low.y, clip.low.y));
                visible.high = .init(@max(visible.high.x, clip.high.x), @max(visible.high.y, clip.high.y));
            } else seen.bounds[index] = clip;
        }
    }

    fn includeTiles(seen: *VisibleWater, items: []const grove.Item, tiles: []const Tile, view: SceneView) void {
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
    }
};

pub const LiquidView = enum { none, lava_only, water };

fn visibleLiquids(items: []const grove.Item, tiles: []const Tile, view: SceneView) LiquidView {
    var result: LiquidView = .none;
    for (items, tiles) |item, tile| {
        if (tile.levels.count() == 0 or !item.inView(view)) continue;
        if (tile.reflective.count() != 0) return .water;
        result = .lava_only;
    }
    return result;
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

const Plane = struct {
    tiles: []const Tile,
    index: usize,

    pub fn includes(plane: Plane, item: usize) bool {
        return plane.tiles[item].levels.isSet(plane.index);
    }
};

test "mirror crops union only the tiles belonging to each water level" {
    var visible = VisibleWater{};
    const left = VisibleWater.ClipBounds{ .low = .init(-0.9, -0.5), .high = .init(-0.4, 0) };
    const right = VisibleWater.ClipBounds{ .low = .init(0.4, 0), .high = .init(0.9, 0.5) };
    var mixed = Levels.initEmpty();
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

fn visibleTiles(items: []const grove.Item, tiles: []const Tile, view: SceneView) VisibleWater {
    var seen = VisibleWater{};
    seen.includeTiles(items, tiles, view);
    return seen;
}

test "only visible water tiles report their levels" {
    const murk = Vertex{ .p = v(0, waterHeight(waterPlane(0, false)), 0), .c = .white, .uv = .init(0, Tag.murkwater.value()) };
    var shallow = murk;
    shallow.p.y = waterHeight(waterPlane(0, true));
    const tiles = [_]Tile{ .fromVertices(&.{murk}), .fromVertices(&.{shallow}) };
    const items = [_]grove.Item{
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
    const lava = Vertex{ .p = v(0, waterHeight(deep), 0), .c = .white, .uv = .init(0, Tag.lava.value()) };
    var lip = lava;
    lip.p.y = waterHeight(shallow);
    const items = [_]grove.Item{.{ .center = v(0, 0, -1), .radius = 1, .first = 0, .count = 3 }};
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
    var tiles: [4]Tile = @splat(.{});
    tiles[0].levels.set(0);
    tiles[1].levels.set(0);
    tiles[1].levels.set(1);
    tiles[2].levels.set(1);
    tiles[3].levels.set(2);
    var items: [tiles.len]grove.Item = undefined;
    for (&items, 0..) |*item, i| item.* = .{ .center = v(0, 0, 0), .radius = 1, .first = @intCast(i * 6), .count = 6 };
    for ([_]paper.Run{ .{ .first = 0, .count = 12 }, .{ .first = 6, .count = 12 }, .{ .first = 18, .count = 6 } }, 0..) |expected, i| {
        var runs = grove.SeenRuns(Plane){ .items = &items, .view = .all, .selection = .{ .tiles = &tiles, .index = i } };
        try std.testing.expectEqual(expected, runs.next().?);
        try std.testing.expectEqual(@as(?paper.Run, null), runs.next());
    }
}

const Triangle = [3]Vertex;

fn sortedTriangles(vertices: []Vertex) []Triangle {
    const triangles: []Triangle = @ptrCast(vertices);
    std.mem.sortUnstable(Triangle, triangles, {}, struct {
        fn before(_: void, a: Triangle, b: Triangle) bool {
            return std.mem.order(u8, std.mem.asBytes(&a), std.mem.asBytes(&b)) == .lt;
        }
    }.before);
    return triangles;
}

fn testGround(map: *const World) !*Ground {
    const g = try Ground.create();
    g.buildEditorSurface(map);
    return g;
}

test "chunked water is the same triangles and tiles as one pass over the whole floor" {
    const names = [_][]const u8{ map_bundle.startingName().?, map_bundle.shore_fixture, map_bundle.lava_fixture, map_bundle.terrain_fixture };
    for (names) |name| {
        var map = try map_bundle.loadBundled(name);
        defer map.deinit();
        const g = try testGround(&map);
        defer g.destroy();
        var whole = std.ArrayListUnmanaged(Vertex){};
        defer whole.deinit(gpa);
        var whole_items = std.ArrayListUnmanaged(grove.Item){};
        defer whole_items.deinit(gpa);
        try canvas.record(&whole, emitTiles, .{ g, g.floorWindow(), &whole, &whole_items });
        var chunked = std.ArrayListUnmanaged(Vertex){};
        defer chunked.deinit(gpa);
        var tiles: usize = 0;
        const area = Area.ofFloor(g.hx, g.hz);
        for (0..area.count()) |i| {
            var chunk = try Chunk.build(g, area.chunk(i));
            defer chunk.release();
            try chunked.appendSlice(gpa, chunk.batch.vertices);
            tiles += chunk.tiles.len;
            for (chunk.batch.items) |item| {
                try std.testing.expect(chunk.bounds.center.distance(item.center) + item.radius <= chunk.bounds.radius + 1e-3);
                for (chunk.batch.vertices[item.first..][0..item.count]) |vertex| try std.testing.expect(vertex.p.distance(item.center) <= item.radius + 1e-4);
            }
        }
        try std.testing.expect(whole.items.len > 0);
        try std.testing.expectEqual(whole_items.items.len, tiles);
        try std.testing.expectEqual(whole.items.len, chunked.items.len);
        const a = sortedTriangles(whole.items);
        const b = sortedTriangles(chunked.items);
        try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(a), std.mem.sliceAsBytes(b));
        var covered: f64 = 0;
        for (b) |t| {
            const c = paper.triCenter(t[0].p, t[1].p, t[2].p);
            const normal = paper.triNormal(t[0].p, t[1].p, t[2].p);
            try std.testing.expect(g.wet(c.x, c.z) and normal.y > 0);
            covered += 0.5 * normal.y;
        }
        var untiled = std.ArrayListUnmanaged(Vertex){};
        defer untiled.deinit(gpa);
        try canvas.record(&untiled, emitWater, .{ g, g.floorWindow() });
        var expected: f64 = 0;
        for (sortedTriangles(untiled.items)) |t| expected += 0.5 * paper.triNormal(t[0].p, t[1].p, t[2].p).y;
        try std.testing.expectApproxEqRel(expected, covered, 1e-4);
    }
}

const seam = chunk_stream.chunk_size;

fn seamMap(side: f32) World {
    var map = World{ .floor_w = side, .floor_d = side };
    terrain.paint(&map, seam - 12, seam + 12, seam - 12, seam + 4, 1);
    terrain.paint(&map, seam - 9, seam + 9, seam - 9, seam + 4, 0);
    terrain.paint(&map, seam - 9, seam + 9, seam + 4, seam + 9, -1);
    var cells = map.cells();
    while (cells.next()) |c| {
        const x, const z = terrain.center(c);
        if (@abs(x - seam) < 9 and @abs(z - seam) < 9) map.terrain.water.put(c, terrain.WaterKind.murkwater.store(if (z < seam + 4) 1 else 0));
        if (@abs(z - seam - 14) < 2 and @abs(x - seam) < 14) map.terrain.water.put(c, terrain.WaterKind.fungal_soup.storeShallow());
    }
    return map;
}

const Seam = std.AutoArrayHashMap([@sizeOf(Vertex)]u8, void);

fn seamOf(vertices: []const Vertex, comptime axis: []const u8) !Seam {
    var found = Seam.init(std.testing.allocator);
    errdefer found.deinit();
    for (vertices) |vertex| if (@field(vertex.p, axis) == seam) try found.put(std.mem.toBytes(vertex), {});
    return found;
}

fn expectSameSeam(a: *const Seam, b: *const Seam) !void {
    try std.testing.expect(a.count() > 0);
    try std.testing.expectEqual(a.count(), b.count());
    for (a.keys()) |vertex| try std.testing.expect(b.contains(vertex));
}

test "both sides of a chunk edge share every water vertex and value" {
    var map = seamMap(128);
    defer map.deinit();
    const g = try testGround(&map);
    defer g.destroy();
    try std.testing.expect(!g.stranded_water and g.pouring());
    const pairs = .{ .{ "x", At{ .x = 0, .z = 0 }, At{ .x = 1, .z = 0 } }, .{ "x", At{ .x = 0, .z = 1 }, At{ .x = 1, .z = 1 } }, .{ "z", At{ .x = 0, .z = 0 }, At{ .x = 0, .z = 1 } } };
    inline for (pairs) |pair| {
        var sides: [2]Seam = undefined;
        for ([_]At{ pair[1], pair[2] }, &sides) |at, *found| {
            var chunk = try Chunk.build(g, at);
            defer chunk.release();
            found.* = try seamOf(chunk.batch.vertices, pair[0]);
        }
        defer for (&sides) |*found| found.deinit();
        try expectSameSeam(&sides[0], &sides[1]);
    }
}

test "a waterfall and a thin spill close across a chunk edge" {
    var map = seamMap(128);
    defer map.deinit();
    terrain.paint(&map, seam - 14, seam + 14, seam + 16, seam + 20, -1);
    const g = try testGround(&map);
    defer g.destroy();
    const edge = terrain.coords(terrain.cellAt(seam + 0.1, seam + 0.1).?);
    for ([_]Tag{ .murkTorrent, .soupSpill }) |tag| {
        var sides: [2]Seam = undefined;
        for ([_]usize{ edge[0] - tile_side, edge[0] }, &sides) |left, *found| {
            var list = std.ArrayListUnmanaged(Vertex){};
            defer list.deinit(gpa);
            for (0..4) |n| {
                const top = edge[1] + n * tile_side;
                try canvas.record(&list, ground_art.emitWalls, .{ g, Window{ .i0 = left, .i1 = left + tile_side - 1, .j0 = top, .j1 = top + tile_side - 1 }, &.{} });
            }
            var tagged = std.ArrayListUnmanaged(Vertex){};
            defer tagged.deinit(gpa);
            for (list.items) |vertex| if (vertex.uv.y == tag.value()) try tagged.append(gpa, vertex);
            found.* = try seamOf(tagged.items, "x");
        }
        defer for (&sides) |*found| found.deinit();
        try expectSameSeam(&sides[0], &sides[1]);
    }
}

test "tracked water edits check the seam and skip distant chunks" {
    var map = seamMap(chunk_stream.whole_floor);
    defer map.deinit();
    const g = try testGround(&map);
    defer g.destroy();
    g.track(&map);
    var water = Water{};
    defer water.deinit();
    var budget = Budget{ .left = 0 };
    try water.update(g, null, &budget);
    const at = terrain.cellAt(seam + 0.25, seam - 5).?;
    map.terrain.levels.put(at, 1);
    map.terrain.water.put(at, terrain.dry);
    var dirty = terrain.Dirty{};
    defer dirty.deinit();
    const i, const j = terrain.coords(at);
    dirty.include(i, j);
    try std.testing.expect(g.refresh(&map, null, &dirty));
    try water.candidates(g);
    try std.testing.expect(water.wanted.items.len < water.held.count());
    for ([_]At{ .{ .x = 0, .z = 0 }, .{ .x = 1, .z = 0 } }) |chunk| {
        try std.testing.expect(water.held.getPtr(chunk).?.key != keyOf(g, chunk));
    }
    try water.update(g, null, &budget);
    for (water.held.keys(), water.held.values()) |chunk, *held| try std.testing.expectEqual(keyOf(g, chunk), held.key);
}

test "a floor that fits keeps every chunk and an edit rebuilds only the water it touches" {
    var map = seamMap(chunk_stream.whole_floor);
    defer map.deinit();
    const g = try testGround(&map);
    defer g.destroy();
    var water = Water{};
    defer water.deinit();
    var budget = Budget{ .left = 0 };
    try water.update(g, null, &budget);
    const area = Area.ofFloor(g.hx, g.hz);
    try std.testing.expectEqual(area.count(), water.held.count());
    for (water.held.values()) |*chunk| try std.testing.expect(chunk.batch.complete());

    const near_edge = [_]At{ .{ .x = 0, .z = 0 }, .{ .x = 1, .z = 0 }, .{ .x = 0, .z = 1 }, .{ .x = 1, .z = 1 } };
    const Edit = struct { x: f32, z: f32, level: i8, water: i8, touched: []const At };
    for ([_]Edit{
        .{ .x = 80, .z = 80, .level = 2, .water = terrain.dry, .touched = &.{} },
        .{ .x = seam + 3, .z = seam - 5, .level = 1, .water = terrain.dry, .touched = near_edge[1..2] },
        .{ .x = seam + 0.25, .z = seam - 5, .level = 1, .water = terrain.dry, .touched = near_edge[0..2] },
        .{ .x = seam + 5, .z = seam + 6, .level = -1, .water = terrain.WaterKind.lava.store(0), .touched = near_edge[3..4] },
    }) |edit| {
        const Kept = struct { key: ?u64, tiles: [*]Tile };
        var before: [near_edge.len]Kept = undefined;
        for (near_edge, &before) |at, *kept| {
            const chunk = water.held.getPtr(at).?;
            kept.* = .{ .key = chunk.key, .tiles = chunk.tiles.ptr };
        }
        const c = terrain.cellAt(edit.x, edit.z).?;
        map.terrain.levels.put(c, edit.level);
        map.terrain.water.put(c, edit.water);
        g.buildEditorSurface(&map);
        try water.update(g, null, &budget);
        for (near_edge, before) |at, kept| {
            const touched = for (edit.touched) |t| {
                if (std.meta.eql(t, at)) break true;
            } else false;
            const chunk = water.held.getPtr(at).?;
            try std.testing.expect(chunk.batch.complete());
            try std.testing.expectEqual(touched, chunk.key != kept.key);
            if (!touched) try std.testing.expectEqual(kept.tiles, chunk.tiles.ptr);
            var fresh = try Chunk.build(g, at);
            defer fresh.release();
            try std.testing.expectEqual(fresh.key, chunk.key);
            try std.testing.expectEqualDeep(fresh.batch.items, chunk.batch.items);
        }
    }
}

test "background chunks match the ones built at once" {
    var map = seamMap(512);
    defer map.deinit();
    const g = try testGround(&map);
    defer g.destroy();
    var loader = Water.Loader{};
    defer loader.cancel();
    const wanted = [_]At{ .{ .x = 0, .z = 0 }, .{ .x = 1, .z = 0 }, .{ .x = 0, .z = 1 }, .{ .x = 1, .z = 1 } };
    for (wanted) |at| {
        try std.testing.expect(loader.idle());
        loader.request(try excerpt(g, at), &.{at});
    }
    for (wanted) |at| {
        var threaded = try loader.now(undefined, at);
        defer threaded.release();
        var serial = try Chunk.build(g, at);
        defer serial.release();
        try std.testing.expect(serial.batch.vertices.len > 0);
        try std.testing.expectEqual(serial.key, threaded.key);
        try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(serial.batch.vertices), std.mem.sliceAsBytes(threaded.batch.vertices));
        try std.testing.expectEqualSlices(Tile, serial.tiles, threaded.tiles);
        try std.testing.expectEqualDeep(serial.batch.items, threaded.batch.items);
    }
}

const test_sight: f32 = 24;

test "walking a large map loads water ahead within the budget and holds the same bytes on a larger one" {
    var source = World{ .floor_w = 32, .floor_d = 32 };
    defer source.deinit();
    terrain.paint(&source, -10, 10, -10, 10, -1);
    var cells = source.cells();
    while (cells.next()) |c| if (source.terrain.levels.at(c) == -1) source.terrain.water.put(c, terrain.WaterKind.clear.store(0));
    var held: [2]usize = undefined;
    for ([_]f32{ 512, 1024 }, &held) |side, *bytes| {
        var map = try @import("large_worlds.zig").surround(&source, side, .filled);
        defer map.deinit();
        const g = try testGround(&map);
        defer g.destroy();
        var water = Water{};
        defer water.deinit();
        var ring: ?Ring = null;
        var none = Budget{ .left = 0 };
        var x: f32 = -80;
        while (x <= 80) : (x += 0.5) {
            const at = v(x, 0, x / 2);
            const moved = Ring.follow(ring, at, test_sight);
            var budget = Budget.frame();
            try water.update(g, moved, if (ring == null) &none else &budget);
            ring = moved;
            for (&water.loader.slots) |*slot| if (slot.state == .busy) slot.done.wait();
        }
        try std.testing.expectEqual(0, water.late);
        for (0..8) |_| {
            var budget = Budget.frame();
            for (&water.loader.slots) |*slot| if (slot.state == .busy) slot.done.wait();
            try water.update(g, ring, &budget);
        }
        const area = Area.ofFloor(g.hx, g.hz);
        for (0..area.count()) |i| if (ring.?.needs(area.chunk(i))) try std.testing.expect(water.held.getPtr(area.chunk(i)).?.batch.complete());
        bytes.* = water.residentBytes();
        try std.testing.expect(bytes.* > 0 and water.held.count() < area.count() / 4);
    }
    try std.testing.expectEqual(held[0], held[1]);
}

test "water needed before it loads is built at once and counted, and a jump to it is not late" {
    var map = seamMap(512);
    defer map.deinit();
    const g = try testGround(&map);
    defer g.destroy();
    var water = Water{};
    defer water.deinit();
    var none = Budget{ .left = 0 };
    const far = Ring.follow(null, v(-200, 0, -200), test_sight);
    const pond = Ring.follow(null, v(seam, 0, seam), test_sight);
    try water.update(g, far, &none);
    try std.testing.expect(!water.has(.{ .x = 0, .z = 0 }));
    try water.update(g, pond, &none);
    try std.testing.expectEqual(0, water.late);
    try std.testing.expect(water.inView(.all).levels.count() > 0);
    try water.update(g, far, &none);
    try std.testing.expect(!water.has(.{ .x = 0, .z = 0 }));
    var hurried = pond;
    hurried.arrived = false;
    try water.update(g, hurried, &none);
    try std.testing.expectEqual(4, water.late);
    for ([_]At{ .{ .x = 0, .z = 0 }, .{ .x = 1, .z = 1 } }) |at| try std.testing.expect(water.held.getPtr(at).?.batch.complete());
    try water.update(g, hurried, &none);
    try std.testing.expectEqual(4, water.late);
}

test "chunks draw from the far edge of the view to the near one" {
    var map = seamMap(128);
    defer map.deinit();
    const g = try testGround(&map);
    defer g.destroy();
    var water = Water{};
    defer water.deinit();
    var budget = Budget{ .left = 0 };
    try water.update(g, null, &budget);
    for ([_][2]f32{ .{ 0, -1 }, .{ 0.7, -0.7 }, .{ -1, 0 }, .{ 0.2, 0.9 } }) |ahead| {
        const placed = water.arrange(.all, null, ahead);
        try std.testing.expectEqual(4, placed.len);
        for (placed[0 .. placed.len - 1], placed[1..]) |a, b| try std.testing.expect(a.reach(ahead) >= b.reach(ahead));
    }
    const deep = waterPlane(1, false);
    const upper = water.arrange(.all, deep, .{ 0, -1 });
    try std.testing.expect(upper.len == 4);
    for (upper) |placed| try std.testing.expect(placed.chunk.levels.isSet(deep));
}

test "water reuse follows resolved wet cells and curves but ignores distant dry edits" {
    const g = try Ground.create();
    defer g.destroy();
    var map = World{ .floor_w = 32, .floor_d = 32 };
    defer map.deinit();
    const mid = terrain.side / 2 + 8;
    const center = terrain.index(mid, mid);
    for (mid - 2..mid + 3) |j| for (mid - 2..mid + 3) |i| {
        const c = terrain.index(i, j);
        map.terrain.levels.put(c, -2);
        map.terrain.water.put(c, terrain.WaterKind.clear.store(0));
    };
    map.terrain.levels.put(center, -1);
    g.buildEditorSurface(&map);
    const at = At{ .x = 0, .z = 0 };
    const wet = keyOf(g, at).?;
    try std.testing.expectEqual(null, keyOf(g, .{ .x = -1, .z = 0 }));
    const corners = g.corners.at(center);
    try std.testing.expect(g.cells.at(center).wet and corners != 0);
    map.terrain.levels.put(terrain.cellAt(12, 12).?, 1);
    g.buildEditorSurface(&map);
    try std.testing.expectEqual(wet, keyOf(g, at).?);
    map.terrain.levels.put(center, 0);
    g.buildEditorSurface(&map);
    try std.testing.expect(!g.cells.at(center).wet and g.stranded_water);
    try std.testing.expectEqual(corners, g.corners.at(center));
    try std.testing.expect(wet != keyOf(g, at).?);
    map.terrain.levels.put(center, -1);
    map.terrain.water.put(center, terrain.WaterKind.lava.store(0));
    g.buildEditorSurface(&map);
    try std.testing.expect(wet != keyOf(g, at).?);
}
