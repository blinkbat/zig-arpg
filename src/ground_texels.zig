const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const terrain = @import("terrain.zig");
const terrain_grid = @import("terrain_grid.zig");
const world = @import("world.zig");

const Window = terrain.Window;
const relief = terrain.relief;

// Dry sentinel below every ground level.
pub const dry_water: f32 = -1e6;
pub const default_side: usize = @intFromFloat(terrain_grid.whole_floor / terrain.cell);
const step = 16;
const tile_side = terrain.rise_tile;
pub const node_spare = step / relief.cells_per_node;
const node_middle = terrain.side / 2 / relief.cells_per_node;

comptime {
    std.debug.assert(std.math.isPowerOfTwo(default_side));
    std.debug.assert(step % tile_side == 0 and step % relief.cells_per_node == 0);
}

pub const Rows = struct {
    first: usize,
    end: usize,

    pub fn enclosing(a: ?Rows, b: ?Rows) ?Rows {
        const left = a orelse return b;
        const right = b orelse return a;
        return .{ .first = @min(left.first, right.first), .end = @max(left.end, right.end) };
    }

    fn withCoverNeighbors(rows: Rows) Rows {
        return .{ .first = rows.first -| cover_reach, .end = @min(terrain.side, rows.end + cover_reach) };
    }
};

pub const Plane = enum { shape, cover };
pub const planes = @typeInfo(Plane).@"enum".fields.len;

pub const Frame = struct {
    i0: usize,
    j0: usize,
    side: usize = default_side,

    pub fn over(g: *const terrain.Ground, focus: ?[2]f32) Frame {
        const on_floor = g.floorWindow();
        const across = @max(on_floor.i1 + 1 - on_floor.i0, on_floor.j1 + 1 - on_floor.j0);
        const side = if (focus == null) @max(default_side, std.math.ceilPowerOfTwoAssert(usize, across)) else default_side;
        const at = focus orelse .{ 0, 0 };
        return .{
            .i0 = terrain_grid.windowStart(on_floor.i0, on_floor.i1 + 1, terrain.lattice.clampedCoord(at[0]), side, step),
            .j0 = terrain_grid.windowStart(on_floor.j0, on_floor.j1 + 1, terrain.lattice.clampedCoord(at[1]), side, step),
            .side = side,
        };
    }

    fn nearly(a: Frame, b: Frame) bool {
        return a.side == b.side and apart(a.i0, b.i0) <= step and apart(a.j0, b.j0) <= step;
    }

    pub fn window(f: Frame) Window {
        return .{ .i0 = f.i0, .i1 = f.i0 + f.side - 1, .j0 = f.j0, .j1 = f.j0 + f.side - 1 };
    }

    pub fn origin(f: Frame) [2]i32 {
        return .{ @as(i32, @intCast(f.i0)) - terrain.side / 2, @as(i32, @intCast(f.j0)) - terrain.side / 2 };
    }

    pub fn planeRow(f: Frame, plane: Plane) usize {
        return @intFromEnum(plane) * f.side;
    }

    pub fn riseRow(f: Frame) usize {
        return planes * f.side;
    }

    fn riseTiles(f: Frame) usize {
        return f.side / tile_side;
    }

    fn riseRows(f: Frame) usize {
        return std.math.divCeil(usize, f.riseTiles() * f.riseTiles(), 4 * f.side) catch unreachable;
    }

    pub fn reliefRow(f: Frame) usize {
        return f.riseRow() + f.riseRows();
    }

    fn nodes(f: Frame) usize {
        return f.side / relief.cells_per_node + node_spare;
    }

    pub fn rows(f: Frame) usize {
        return f.reliefRow() + f.nodes();
    }

    pub fn cellTexel(f: Frame, plane: Plane, c: usize) usize {
        const i, const j = terrain.coords(c);
        return (f.planeRow(plane) + j % f.side) * f.side + i % f.side;
    }

    fn nodeSlot(f: Frame, n: usize) usize {
        return (n + node_wraps * f.nodes() - node_middle) % f.nodes();
    }
};
pub const node_wraps = 8;
comptime {
    std.debug.assert(node_wraps * (default_side / relief.cells_per_node + node_spare) >= node_middle);
}

fn apart(a: usize, b: usize) usize {
    return @max(a, b) - @min(a, b);
}

pub const ShapeTexel = extern struct {
    level: f32,
    x_or_corners: f32,
    z_or_corner_flag: f32,
    water: f32,
};

// Ramps slope on one axis. Two occupied channels encode rounded flat corners.
pub fn shapeTexel(k: terrain.Cell, corners: u32) [4]f32 {
    return @bitCast(ShapeTexel{
        .level = k.y,
        .x_or_corners = if (corners == 0) k.gx else @floatFromInt(corners),
        .z_or_corner_flag = if (corners == 0) k.gz else 1,
        .water = if (k.wet) k.water else dry_water,
    });
}

pub fn shapeRows(g: *const terrain.Ground) ?Rows {
    const shape = (g.geometryWindow() orelse return null).grow(1);
    return .{ .first = shape.j0, .end = shape.j1 + 1 };
}

pub const cover_radius = 1;
const cover_bend = .{ .bend = 0.44, .fray = 0.7, .jag = 0.65, .scallop = 0.36, .speckle = 1.05 };
pub const cover_bend_glsl = std.fmt.comptimePrint("const float edgeBend = float({d}), edgeFray = float({d}), edgeJag = float({d}), edgeScallop = float({d}), edgeSpeckle = float({d});\n", cover_bend);
// Every bend but the scallop's cosine swings half its size to either side.
const cover_offset = cover_bend.bend / 2.0 + @max(cover_bend.scallop, @max(cover_bend.fray, cover_bend.jag, cover_bend.speckle) / 2.0);
const cover_reach = cover_radius + @as(comptime_int, @intFromFloat(@ceil(cover_offset)));

pub const CoverTexel = extern struct {
    material: f32,
    border: f32,
    settled: f32 = 0,
    unused: f32 = 0,

    fn fromCell(cell: *const terrain.Cell) CoverTexel {
        return .{ .material = @floatFromInt(@intFromEnum(cell.cover)), .border = @floatFromInt(@intFromEnum(cell.border)) };
    }
};

pub fn coverTexel(g: *const terrain.Ground, c: usize) [4]f32 {
    const k = g.cells.ref(c);
    const x, const y = terrain.coords(c);
    const uniform = uniform: {
        if (x < cover_reach or y < cover_reach or x + cover_reach >= terrain.side or y + cover_reach >= terrain.side) break :uniform false;
        for (y - cover_reach..y + cover_reach + 1) |row| {
            const first = terrain.index(x - cover_reach, row);
            for (first..first + 2 * cover_reach + 1) |n| if (g.cells.ref(n).cover != k.cover) break :uniform false;
        }
        break :uniform true;
    };
    var texel = CoverTexel.fromCell(k);
    texel.settled = @floatFromInt(@intFromBool(uniform));
    return @bitCast(texel);
}

fn coverUploadRows(g: *const terrain.Ground, version: u64) ?Rows {
    const rows = g.coverRowsSince(version) orelse return null;
    return (Rows{ .first = rows.first, .end = rows.end }).withCoverNeighbors();
}

pub const Rect = struct {
    x: usize,
    y: usize,
    w: usize,
    h: usize,

    fn enclosing(a: Rect, b: Rect) Rect {
        const x = @min(a.x, b.x);
        const y = @min(a.y, b.y);
        return .{ .x = x, .y = y, .w = @max(a.x + a.w, b.x + b.w) - x, .h = @max(a.y + a.h, b.y + b.h) - y };
    }
};
pub const Dirty = union(enum) { all, some: std.BoundedArray(Rect, 48) };

const Split = struct {
    at: [2]usize,
    first: [2]usize,
    len: [2]usize,

    fn of(first: usize, end: usize, slot: usize, around: usize) Split {
        const before = @min(end - first, around - slot);
        return .{ .at = .{ slot, 0 }, .first = .{ first, first + before }, .len = .{ before, end - first - before } };
    }
};

pub const Texels = struct {
    frame: ?Frame = null,
    items: [][4]f32 = &.{},
    serial: u64 = 0,
    tiles: terrain.Ground.Moment = .{},
    shape_serial: u64 = 0,
    cover_version: u64 = 0,
    shaped_rows: ?Rows = null,
    painted_cover_rows: terrain.CoverRows = .initEmpty(),

    const gpa = std.heap.page_allocator;

    pub fn deinit(t: *Texels) void {
        gpa.free(t.items);
        t.* = .{};
    }

    pub fn update(t: *Texels, g: *const terrain.Ground, focus: ?[2]f32) !Dirty {
        var next = Frame.over(g, focus);
        const rebuilt = t.frame == null or t.serial != g.serial;
        const edited = rebuilt and g.tiles.continues(t.tiles) and g.tiles.clock > t.tiles.clock;
        if (t.frame) |held| if (!rebuilt and held.nearly(next)) {
            next = held;
        };
        const overlap = if (t.frame) |held| held.side == next.side and !held.window().clip(next.window()).isEmpty() else false;
        defer {
            t.serial = g.serial;
            t.tiles = g.tiles.moment();
            t.shape_serial = g.shape_serial;
            t.cover_version = g.cover_version;
            t.shaped_rows = shapeRows(g);
            t.painted_cover_rows = g.painted_cover_rows;
        }
        if (!overlap) {
            if (t.items.len != next.side * next.rows()) {
                gpa.free(t.items);
                t.items = &.{};
                t.frame = null;
                t.items = try gpa.alloc([4]f32, next.side * next.rows());
            }
            @memset(t.items, @splat(0));
            t.frame = next;
            var ignored = Dirty{ .some = .{} };
            t.fillCells(&ignored, g, .shape, next.window());
            t.fillCells(&ignored, g, .cover, next.window());
            t.fillRise(&ignored, g);
            t.fillRelief(&ignored, g, next.window());
            return .all;
        }
        var dirty = Dirty{ .some = .{} };
        const held = t.frame.?;
        t.frame = next;
        if (!std.meta.eql(held, next)) {
            for (entering(held.window(), next.window())) |strip| {
                if (strip.isEmpty()) continue;
                for (std.enums.values(Plane)) |plane| t.fillCells(&dirty, g, plane, strip);
                if (!rebuilt or edited) t.fillRelief(&dirty, g, strip);
            }
            t.fillRise(&dirty, g);
        }
        if (!rebuilt) {
            if (coverUploadRows(g, t.cover_version)) |rows| t.fillCells(&dirty, g, .cover, t.across(rows));
            return dirty;
        }
        if (edited) {
            var tiles = g.tiles.changedSince(t.tiles.clock);
            while (tiles.next()) |tile| {
                const near = tile.grow(@max(cover_reach, relief.cells_per_node)).clip(next.window());
                if (near.isEmpty()) continue;
                for (std.enums.values(Plane)) |plane| t.fillCells(&dirty, g, plane, near);
                t.fillRelief(&dirty, g, near);
            }
            t.fillRise(&dirty, g);
            return dirty;
        }
        t.fillRelief(&dirty, g, next.window());
        if (t.shape_serial == g.shape_serial and t.cover_version == g.cover_version) return dirty;
        if (Rows.enclosing(t.shaped_rows, shapeRows(g))) |rows| t.fillCells(&dirty, g, .shape, t.across(rows));
        t.fillRise(&dirty, g);
        if (t.repaintedRows(g)) |rows| t.fillCells(&dirty, g, .cover, t.across(rows));
        const shared = held.window().clip(next.window());
        const inner = Window{ .i0 = shared.i0 + cover_reach, .i1 = shared.i1 - cover_reach, .j0 = shared.j0 + cover_reach, .j1 = shared.j1 - cover_reach };
        for (entering(inner, shared)) |edge| t.fillCells(&dirty, g, .cover, edge);
        return dirty;
    }

    fn across(t: *const Texels, rows: Rows) Window {
        const all = t.frame.?.window();
        return (Window{ .i0 = all.i0, .i1 = all.i1, .j0 = rows.first, .j1 = rows.end - 1 }).clip(all);
    }

    fn entering(old: Window, new: Window) [4]Window {
        const shared = old.clip(new);
        return .{
            .{ .i0 = new.i0, .i1 = new.i1, .j0 = new.j0, .j1 = shared.j0 -| 1 },
            .{ .i0 = new.i0, .i1 = new.i1, .j0 = shared.j1 + 1, .j1 = new.j1 },
            .{ .i0 = new.i0, .i1 = shared.i0 -| 1, .j0 = shared.j0, .j1 = shared.j1 },
            .{ .i0 = shared.i1 + 1, .i1 = new.i1, .j0 = shared.j0, .j1 = shared.j1 },
        };
    }

    fn repaintedRows(t: *const Texels, g: *const terrain.Ground) ?Rows {
        const candidates = g.painted_cover_rows.unionWith(t.painted_cover_rows);
        var found: ?Rows = null;
        var rows = candidates.iterator(.{});
        while (rows.next()) |j| if (t.coverRowChanged(g, j)) {
            found = Rows.enclosing(found, .{ .first = j, .end = j + 1 });
        };
        return (found orelse return null).withCoverNeighbors();
    }

    fn coverRowChanged(t: *const Texels, g: *const terrain.Ground, j: usize) bool {
        const f = t.frame.?;
        const all = f.window();
        if (j < all.j0 or j > all.j1) return false;
        for (all.i0..all.i1 + 1) |i| {
            const c = terrain.index(i, j);
            const old: CoverTexel = @bitCast(t.items[f.cellTexel(.cover, c)]);
            const next = CoverTexel.fromCell(g.cells.ref(c));
            if (old.material != next.material or old.border != next.border) return true;
        }
        return false;
    }

    fn fillCells(t: *Texels, dirty: *Dirty, g: *const terrain.Ground, plane: Plane, cells: Window) void {
        const Source = struct {
            g: *const terrain.Ground,
            plane: Plane,
            fn at(s: @This(), i: usize, j: usize) [4]f32 {
                const c = terrain.index(i, j);
                return switch (s.plane) {
                    .shape => shapeTexel(s.g.cells.at(c), s.g.corners.at(c)),
                    .cover => coverTexel(s.g, c),
                };
            }
        };
        if (cells.isEmpty()) return;
        const f = t.frame.?;
        t.fill(dirty, f.planeRow(plane), .of(cells.i0, cells.i1 + 1, cells.i0 % f.side, f.side), .of(cells.j0, cells.j1 + 1, cells.j0 % f.side, f.side), Source{ .g = g, .plane = plane });
    }

    fn fillRelief(t: *Texels, dirty: *Dirty, g: *const terrain.Ground, cells: Window) void {
        const Source = struct {
            heights: *const relief.Heights,
            fn at(s: @This(), i: usize, j: usize) [4]f32 {
                return relief.texel(s.heights, i, j);
            }
        };
        const f = t.frame.?;
        const per = relief.cells_per_node;
        const columns = Split.of(cells.i0 / per, cells.i1 / per + 2, f.nodeSlot(cells.i0 / per), f.nodes());
        const rows = Split.of(cells.j0 / per, cells.j1 / per + 2, f.nodeSlot(cells.j0 / per), f.nodes());
        t.fill(dirty, f.reliefRow(), columns, rows, Source{ .heights = &g.relief_heights });
    }

    fn fillRise(t: *Texels, dirty: *Dirty, g: *const terrain.Ground) void {
        const f = t.frame.?;
        const tiles = f.riseTiles();
        const first_row = f.riseRow();
        const held = std.mem.bytesAsSlice(f32, std.mem.sliceAsBytes(t.items[first_row * f.side ..][0 .. f.riseRows() * f.side]));
        var changed = false;
        for (f.j0 / tile_side..f.j0 / tile_side + tiles) |tj| for (f.i0 / tile_side..f.i0 / tile_side + tiles) |ti| {
            const slot = &held[tj % tiles * tiles + ti % tiles];
            const bound = g.rise_bounds.at(ti, tj);
            changed = changed or slot.* != bound;
            slot.* = bound;
        };
        if (changed) mark(dirty, .{ .x = 0, .y = first_row, .w = f.side, .h = f.riseRows() });
    }

    fn fill(t: *Texels, dirty: *Dirty, first_row: usize, columns: Split, rows: Split, source: anytype) void {
        const width = t.frame.?.side;
        for (0..2) |r| for (0..2) |c| {
            if (columns.len[c] == 0) continue;
            var changed: ?Rows = null;
            for (0..rows.len[r]) |n| {
                const held = t.items[(first_row + rows.at[r] + n) * width + columns.at[c] ..][0..columns.len[c]];
                var differs = false;
                for (held, columns.first[c]..) |*texel, i| {
                    const next = source.at(i, rows.first[r] + n);
                    differs = differs or !std.mem.eql(u8, std.mem.asBytes(texel), std.mem.asBytes(&next));
                    texel.* = next;
                }
                if (differs) changed = Rows.enclosing(changed, .{ .first = n, .end = n + 1 });
            }
            const span = changed orelse continue;
            mark(dirty, .{ .x = columns.at[c], .y = first_row + rows.at[r] + span.first, .w = columns.len[c], .h = span.end - span.first });
        };
    }

    fn mark(dirty: *Dirty, rect: Rect) void {
        switch (dirty.*) {
            .all => {},
            .some => |*list| {
                var least: usize = std.math.maxInt(usize);
                var best: *Rect = undefined;
                for (list.slice()) |*old| {
                    const both = old.enclosing(rect);
                    const extra = both.w * both.h - old.w * old.h;
                    if (extra <= rect.w * rect.h) {
                        old.* = both;
                        return;
                    }
                    if (extra < least) {
                        best = old;
                        least = extra;
                    }
                }
                list.append(rect) catch {
                    best.* = best.enclosing(rect);
                };
            },
        }
    }

    pub fn shapeAt(t: *const Texels, c: usize) [4]f32 {
        return t.items[t.frame.?.cellTexel(.shape, c)];
    }

    pub fn coverAt(t: *const Texels, c: usize) [4]f32 {
        return t.items[t.frame.?.cellTexel(.cover, c)];
    }
};

fn expectFresh(t: *const Texels, g: *const terrain.Ground) !void {
    var fresh = Texels{};
    defer fresh.deinit();
    _ = try fresh.update(g, null);
    const f = t.frame.?;
    var cells = f.window().cells();
    while (cells.next()) |c| {
        try std.testing.expectEqual(shapeTexel(g.cells.at(c), g.corners.at(c)), t.shapeAt(c));
        try std.testing.expectEqual(coverTexel(g, c), t.coverAt(c));
    }
    const nodes = f.side / relief.cells_per_node;
    for (0..nodes + 1) |dj| for (0..nodes + 1) |di| {
        const i = f.i0 / relief.cells_per_node + di;
        const j = f.j0 / relief.cells_per_node + dj;
        try std.testing.expectEqual(relief.texel(&g.relief_heights, i, j), t.items[(f.reliefRow() + f.nodeSlot(j)) * f.side + f.nodeSlot(i)]);
    };
    const held = std.mem.bytesAsSlice(f32, std.mem.sliceAsBytes(t.items[f.riseRow() * f.side ..]));
    const tiles = f.riseTiles();
    for (f.j0 / tile_side..f.j0 / tile_side + tiles) |tj| for (f.i0 / tile_side..f.i0 / tile_side + tiles) |ti| {
        try std.testing.expectEqual(g.rise_bounds.at(ti, tj), held[tj % tiles * tiles + ti % tiles]);
    };
    if (std.meta.eql(f, fresh.frame.?)) try std.testing.expectEqualSlices([4]f32, fresh.items, t.items);
}

fn copyOf(t: *const Texels) ![][4]f32 {
    return std.testing.allocator.dupe([4]f32, t.items);
}

fn expectReported(before: [][4]f32, t: *const Texels, dirty: Dirty) !void {
    switch (dirty) {
        .all => return,
        .some => |list| for (list.constSlice()) |rect| for (rect.y..rect.y + rect.h) |y| {
            const first = y * t.frame.?.side + rect.x;
            @memcpy(before[first..][0..rect.w], t.items[first..][0..rect.w]);
        },
    }
    try std.testing.expect(std.mem.eql(u8, std.mem.sliceAsBytes(before), std.mem.sliceAsBytes(t.items)));
}

test "every nondefault shape texel lies inside the shape rows for terrain fixtures" {
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    const plain = shapeTexel(.{}, 0);
    for ([_][]const u8{ map_bundle.terrain_fixture, map_bundle.cliffs_fixture, map_bundle.shore_fixture }) |fixture| {
        var map = try map_bundle.loadBundled(fixture);
        defer map.deinit();
        ground.buildSurface(&map);
        const rows = shapeRows(ground).?;
        var cells = ground.extent().window().cells();
        while (cells.next()) |c| {
            const j = terrain.coords(c)[1];
            if (j < rows.first or j >= rows.end) try std.testing.expectEqual(plain, shapeTexel(ground.cells.at(c), ground.corners.at(c)));
        }
        ground.buildSurface(&.{});
        try std.testing.expectEqual(@as(?Rows, null), shapeRows(ground));
    }
}

test "edits report every changed texel and undo restores the first texture" {
    var map = world.World{};
    defer map.deinit();
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    ground.buildEditorSurface(&map);
    var texels = Texels{};
    defer texels.deinit();
    try std.testing.expectEqual(Dirty.all, try texels.update(ground, null));
    const original = try copyOf(&texels);
    defer std.testing.allocator.free(original);
    const center = terrain.cellAt(0, 0).?;
    const Edit = enum { relief, relief_undo, raise, lower, paint, paint_undo };
    for (std.enums.values(Edit)) |edit| {
        const before = try copyOf(&texels);
        defer std.testing.allocator.free(before);
        switch (edit) {
            .relief, .relief_undo => {
                map.terrain.relief.put(center, if (edit == .relief) .smooth else .natural);
                var changed = Window.empty;
                changed.include(terrain.coords(center)[0], terrain.coords(center)[1]);
                ground.refreshRelief(&map.terrain, changed);
            },
            .raise, .lower => {
                terrain.paint(&map, 3, 6, 3, 6, if (edit == .raise) 2 else 0);
                ground.buildEditorSurface(&map);
            },
            .paint, .paint_undo => ground.setCover(center, if (edit == .paint) .dirt else terrain.Cover.base, if (edit == .paint) .tiled else .inherit),
        }
        const dirty = try texels.update(ground, null);
        try std.testing.expect(dirty.some.len > 0);
        try expectReported(before, &texels, dirty);
        try expectFresh(&texels, ground);
        try std.testing.expectEqual(0, (try texels.update(ground, null)).some.len);
    }
    try std.testing.expectEqualSlices([4]f32, original, texels.items);
}

test "rebaking ground height alone leaves the cover plane alone" {
    var map = world.World{};
    defer map.deinit();
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    ground.buildSurface(&map);
    var texels = Texels{};
    defer texels.deinit();
    _ = try texels.update(ground, null);
    terrain.paint(&map, -2, 2, -2, 2, 1);
    ground.buildSurface(&map);
    const dirty = try texels.update(ground, null);
    const cover = texels.frame.?.planeRow(.cover);
    for (dirty.some.constSlice()) |rect| try std.testing.expect(rect.y + rect.h <= cover or rect.y >= cover + texels.frame.?.side);
}

test "a texture that follows the hero across a wide map holds the same ground as a whole one" {
    var map = world.World{ .floor_w = 700, .floor_d = 500 };
    defer map.deinit();
    var prng = std.Random.DefaultPrng.init(3);
    const r = prng.random();
    for (0..60) |_| {
        const x = r.float(f32) * 600 - 300;
        const z = r.float(f32) * 400 - 200;
        terrain.paint(&map, x, x + 12, z, z + 9, r.intRangeAtMost(i8, -1, 2));
    }
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    ground.buildSurface(&map);
    for (0..40) |_| ground.setCover(terrain.cellAt(r.float(f32) * 600 - 300, r.float(f32) * 400 - 200).?, .dirt, .tiled);
    var texels = Texels{};
    defer texels.deinit();
    _ = try texels.update(ground, .{ -300, -200 });
    const stops = [_][2]f32{ .{ -290, -200 }, .{ -260, -180 }, .{ -200, -100 }, .{ -190, -108 }, .{ 0, 0 }, .{ 40, -30 }, .{ 340, 240 } };
    for (stops) |stop| {
        const before = try copyOf(&texels);
        defer std.testing.allocator.free(before);
        try expectReported(before, &texels, try texels.update(ground, stop));
        try std.testing.expect(texels.frame.?.window().containsCell(terrain.cellAt(stop[0], stop[1]).?));
        try expectFresh(&texels, ground);
    }
}

test "many separate terrain patches stay inside the edited part of the texture" {
    var dirty = Dirty{ .some = .{} };
    for (0..8) |j| for (0..8) |i| {
        Texels.mark(&dirty, .{ .x = 4 * i, .y = 4 * j, .w = 2, .h = 2 });
    };
    try std.testing.expect(dirty == .some);
    var uploaded: usize = 0;
    for (dirty.some.constSlice()) |rect| uploaded += rect.w * rect.h;
    try std.testing.expect(uploaded <= 32 * 32);
    for (0..8) |j| for (0..8) |i| {
        for (dirty.some.constSlice()) |rect| {
            if (rect.x <= 4 * i and rect.y <= 4 * j and rect.x + rect.w >= 4 * i + 2 and rect.y + rect.h >= 4 * j + 2) break;
        } else return error.MissedPatch;
    };
}

test "edits that follow one build refill only their tiles and match a fresh texture" {
    for ([_]?[2]f32{ null, .{ 0, 0 } }) |focus| {
        var map = world.World{ .floor_w = 384, .floor_d = 320 };
        defer map.deinit();
        var prng = std.Random.DefaultPrng.init(9);
        const r = prng.random();
        const ground = try terrain.Ground.create();
        defer ground.destroy();
        ground.buildEditorSurface(&map);
        ground.track(&map);
        var texels = Texels{};
        defer texels.deinit();
        _ = try texels.update(ground, focus);
        const reach = if (focus == null) [2]f32{ 185, 155 } else [2]f32{ 136, 136 };
        var changed = terrain.Dirty{};
        defer changed.deinit();
        for (0..12) |n| {
            const c = terrain.cellAt((2 * r.float(f32) - 1) * reach[0], (2 * r.float(f32) - 1) * reach[1]).?;
            const i, const j = terrain.coords(c);
            const window = (Window{ .i0 = i, .i1 = i, .j0 = j, .j1 = j }).grow(r.uintAtMost(usize, 3));
            var cells = window.clip(ground.floorWindow()).cells();
            while (cells.next()) |cell| switch (n % 3) {
                0 => map.terrain.set(.levels, cell, r.intRangeAtMost(i8, -2, 2)),
                1 => map.terrain.cover.put(cell, .dirt),
                else => map.terrain.relief.put(cell, .smooth),
            };
            changed.add(window);
            const before = try copyOf(&texels);
            defer std.testing.allocator.free(before);
            try std.testing.expect(ground.refresh(&map, null, &changed));
            changed.clear();
            const dirty = try texels.update(ground, focus);
            try expectReported(before, &texels, dirty);
            const f = texels.frame.?;
            for (dirty.some.constSlice()) |rect| {
                if (rect.y != f.riseRow()) try std.testing.expect(rect.w < f.side);
            }
            if (n == 4) ground.setCover(terrain.cellAt(1, 1).?, .dirt, .inherit);
            if (n == 5) try expectFresh(&texels, ground);
        }
        if (focus != null) {
            const edge = texels.frame.?.window().i1;
            const middle = terrain.lattice.clampedCoord(0);
            const strip = Window{ .i0 = edge - 1, .i1 = edge + 1, .j0 = middle, .j1 = middle + 1 };
            var cells = strip.cells();
            while (cells.next()) |c| map.terrain.set(.levels, c, 2);
            changed.add(strip);
            const before = try copyOf(&texels);
            defer std.testing.allocator.free(before);
            try std.testing.expect(ground.refresh(&map, null, &changed));
            try expectReported(before, &texels, try texels.update(ground, .{ 40, 0 }));
            try std.testing.expect(texels.frame.?.window().i1 > edge);
        }
        try expectFresh(&texels, ground);
    }
}

test "a map swap settles the edge of the window by the new map's cover beyond it" {
    var map = world.World{ .floor_w = 700, .floor_d = 700 };
    defer map.deinit();
    const plain = try terrain.Ground.create();
    defer plain.destroy();
    plain.buildSurface(&map);
    const painted = try terrain.Ground.create();
    defer painted.destroy();
    for ([_][2]f32{ .{ -40, -40 }, .{ 0, 0 }, .{ 40, 40 } }) |arrival| {
        var texels = Texels{};
        defer texels.deinit();
        _ = try texels.update(plain, .{ 0, 0 });
        const edge = texels.frame.?.window();
        const middle = edge.i0 + default_side / 2;
        painted.buildSurface(&map);
        for ([_][2]usize{ .{ edge.i0 - 1, middle }, .{ edge.i1 + 1, middle }, .{ middle, edge.j0 - 1 }, .{ middle, edge.j1 + 1 } }) |at| painted.setCover(terrain.index(at[0], at[1]), .dirt, .tiled);
        const before = try copyOf(&texels);
        defer std.testing.allocator.free(before);
        try expectReported(before, &texels, try texels.update(painted, arrival));
        try expectFresh(&texels, painted);
    }
}

test "painting cover unsettles the surrounding cells and undo settles them" {
    const g = try terrain.Ground.create();
    defer g.destroy();
    g.buildSurface(&.{});
    const middle = terrain.side / 2;
    const center = terrain.index(middle, middle);
    try std.testing.expectEqual(@as(f32, 1), coverTexel(g, center)[2]);
    g.setCover(center, .dirt, .tiled);
    try std.testing.expectEqual(Rows{ .first = middle - cover_reach, .end = middle + cover_reach + 1 }, coverUploadRows(g, 0).?);
    const texel = coverTexel(g, center);
    try std.testing.expectEqual(@as(f32, @intFromEnum(terrain.Cover.dirt)), texel[0]);
    try std.testing.expectEqual(@as(f32, @intFromEnum(terrain.Border.tiled)), texel[1]);
    for (middle - cover_reach - 1..middle + cover_reach + 2) |y| for (middle - cover_reach - 1..middle + cover_reach + 2) |x| {
        const mixed = x >= middle - cover_reach and x <= middle + cover_reach and y >= middle - cover_reach and y <= middle + cover_reach;
        try std.testing.expectEqual(!mixed, coverTexel(g, terrain.index(x, y))[2] == 1);
    };
    g.setCover(center, .moss, .tiled);
    for (middle - cover_reach..middle + cover_reach + 1) |y| for (middle - cover_reach..middle + cover_reach + 1) |x| {
        try std.testing.expectEqual(@as(f32, 1), coverTexel(g, terrain.index(x, y))[2]);
    };
}
