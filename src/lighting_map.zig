const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const placement = @import("placement.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const vision = @import("vision.zig");
const world = @import("world.zig");
const stone_art = @import("stone_art.zig");
const calc = @import("calc.zig");

const terrain = arena.terrain;
const V = rl.Vector3;
const v = V.init;
pub const fire_range = 7.5;

pub const MapRow = enum(u8) { footprint, span, axis, sight_footprint, sight_axis, trunk, brazier, pickup_light, crystal_light, firefly_light, glow_light, wake, location_light };
pub const map_rows = @typeInfo(MapRow).@"enum".fields.len;

// Per-tile runs of stones, fires and floor blockers follow the map rows.
pub const bin_tile: f32 = 2;
pub const bin_tiles: usize = @intFromFloat(2 * terrain.half / bin_tile);
pub const run_texels = bin_tiles * bin_tiles / 2;
pub const BinTable = enum { stones, fires, shadows };
pub const bin_tables = @typeInfo(BinTable).@"enum".fields.len;

pub fn binTable(binned: []f32, table: BinTable) []f32 {
    return binned[4 * run_texels * @as(usize, @intFromEnum(table)) ..][0 .. 4 * run_texels];
}

pub fn binEntries(binned: []f32) []f32 {
    return binned[4 * bin_tables * run_texels ..];
}

pub fn binnedAt(texels: [][4]f32, width: usize, table: BinTable, tx: usize, tz: usize) []const f32 {
    const binned = binnedTexels(texels, width);
    const run = binTable(binned, table)[2 * BinGrid.index(tx, tz) ..];
    const start: usize = @intFromFloat(run[0]);
    const count: usize = @intFromFloat(run[1]);
    return binEntries(binned)[start..][0..count];
}
pub const min_map_width = 256;
pub const fire_bin_reach = @max(fire_range, vision.fire_reach);

const BinGrid = terrain.CenteredGrid(bin_tiles, bin_tile);
pub const binTile = BinGrid.clampedCoord;

const TileSpan = BinGrid.Span;

fn tileSpan(x: f32, z: f32, ex: f32, ez: f32) TileSpan {
    const margin = 0.01;
    return BinGrid.clampedSpan(terrain.Rect.around(x, z, ex, ez).padded(margin, margin));
}

fn blockSpan(box: arena.Block) TileSpan {
    return tileSpan(box.x, box.z, box.extentX(), box.extentZ());
}

fn fireSpan(fire: [4]f32) TileSpan {
    return tileSpan(fire[0], fire[2], fire_bin_reach, fire_bin_reach);
}

// A blocker shades a floor ray only within the sight source radius of it, along its own axes.
fn sightBlockSpan(box: arena.Block) TileSpan {
    const reach = arena.visibility.sight_source_radius * (@abs(box.turn.c) + @abs(box.turn.s));
    return tileSpan(box.x, box.z, box.extentX() + reach, box.extentZ() + reach);
}

fn trunkSpan(trunk: [4]f32) TileSpan {
    const reach = trunk[2] + arena.visibility.sight_source_radius;
    return tileSpan(trunk[0], trunk[1], reach, reach);
}

const Bins = struct {
    runs: *BinGrid.Runs,
    listed: u32,

    fn init(allocator: std.mem.Allocator, spans: []const TileSpan) !Bins {
        const runs = try allocator.create(BinGrid.Runs);
        @memset(runs, 0);
        for (spans) |span| BinGrid.countRun(runs, span);
        return .{ .runs = runs, .listed = BinGrid.closeRuns(runs) };
    }

    fn deinit(b: Bins, allocator: std.mem.Allocator) void {
        allocator.destroy(b.runs);
    }

    fn write(b: Bins, spans: []const TileSpan, table: []f32, entries: []f32, base: u32) void {
        var i = spans.len;
        while (i > 0) {
            i -= 1;
            BinGrid.listRun(b.runs, f32, entries[base..], spans[i], @floatFromInt(i));
        }
        for (table[0 .. 2 * bin_tiles * bin_tiles], 0..) |*value, t| value.* = @floatFromInt(if (t % 2 == 0) base + b.runs[t / 2] else b.runs[t / 2 + 1] - b.runs[t / 2]);
    }
};

pub fn mapRow(texels: [][4]f32, width: usize, row: MapRow) [][4]f32 {
    return texels[@as(usize, @intFromEnum(row)) * width ..][0..width];
}

pub fn binnedTexels(texels: [][4]f32, width: usize) []f32 {
    return std.mem.bytesAsSlice(f32, std.mem.sliceAsBytes(texels[width * map_rows ..]));
}
// Dry sentinel below every ground level.
pub const dry_water: f32 = -1e6;

// Stack square shape and cover planes in that order.
pub const GroundPlane = enum {
    shape,
    cover,

    pub fn rowOffset(plane: GroundPlane) usize {
        return @as(usize, @intFromEnum(plane)) * terrain.side;
    }
};
pub const ground_planes = @typeInfo(GroundPlane).@"enum".fields.len;
pub const rise_bound_rows = std.math.divCeil(usize, terrain.rise_tiles * terrain.rise_tiles, 4 * terrain.side) catch unreachable;
pub const relief_row = ground_planes * terrain.side + rise_bound_rows;
pub const ground_rows = relief_row + terrain.relief.nodes;
pub const ReliefRow = [terrain.side][4]f32;
pub const RiseBounds = [rise_bound_rows * terrain.side][4]f32;

pub fn packRiseBounds(texels: *RiseBounds, g: *const terrain.Ground) bool {
    const held = std.mem.bytesAsSlice(f32, std.mem.sliceAsBytes(texels))[0..g.rise_bounds.len];
    if (std.mem.eql(f32, held, &g.rise_bounds)) return false;
    @memcpy(held, &g.rise_bounds);
    return true;
}

pub fn packRelief(texels: *[terrain.relief.nodes]ReliefRow, g: *const terrain.Ground) ?GroundRows {
    var changed: ?GroundRows = null;
    for (texels, 0..) |*held, j| {
        var line: ReliefRow = @splat(@splat(0));
        for (line[0..terrain.relief.nodes], 0..) |*texel, i| texel.* = terrain.relief.texel(&g.relief_heights, i, j);
        if (std.mem.eql(u8, std.mem.asBytes(held), std.mem.asBytes(&line))) continue;
        held.* = line;
        changed = GroundRows.enclosing(changed, .{ .first = j, .end = j + 1 });
    }
    return changed;
}

pub const GroundRows = struct {
    first: usize,
    end: usize,

    fn withCoverNeighbors(rows: GroundRows) GroundRows {
        return .{ .first = rows.first -| cover_radius, .end = @min(terrain.side, rows.end + cover_radius) };
    }

    pub fn enclosing(a: ?GroundRows, b: ?GroundRows) ?GroundRows {
        const left = a orelse return b;
        const right = b orelse return a;
        return .{ .first = @min(left.first, right.first), .end = @max(left.end, right.end) };
    }
};

pub const ShapeTexel = extern struct {
    level: f32,
    x_or_corners: f32,
    z_or_corner_flag: f32,
    water: f32,
};

// Ramps slope on one axis. Two occupied channels encode rounded flat corners.
pub fn groundTexel(k: terrain.Cell, corners: u32) [4]f32 {
    return @bitCast(ShapeTexel{
        .level = k.y,
        .x_or_corners = if (corners == 0) k.gx else @floatFromInt(corners),
        .z_or_corner_flag = if (corners == 0) k.gz else 1,
        .water = if (k.wet) k.water else dry_water,
    });
}

pub fn shapeRows(g: *const terrain.Ground) ?GroundRows {
    const shape = (g.geometryWindow() orelse return null).grow(1);
    return .{ .first = shape.j0, .end = shape.j1 + 1 };
}

test "every nondefault shape texel lies inside the upload rows for terrain fixtures" {
    const ground = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(ground);
    const default_texel = groundTexel(.{}, 0);
    for ([_][]const u8{ map_bundle.terrain_fixture, map_bundle.cliffs_fixture, map_bundle.shore_fixture }) |fixture| {
        var map = try map_bundle.loadBundled(fixture);
        defer map.deinit();
        ground.buildSurface(&map);
        const rows = shapeRows(ground).?;
        try std.testing.expect(rows.end - rows.first < terrain.side);
        for (0..terrain.side) |j| {
            if (j >= rows.first and j < rows.end) continue;
            for (terrain.row(&ground.cells, j), terrain.row(&ground.corners, j)) |cell, corners| {
                try std.testing.expectEqual(default_texel, groundTexel(cell, corners));
            }
        }
        ground.buildSurface(&.{});
        try std.testing.expectEqual(@as(?GroundRows, null), shapeRows(ground));
        try std.testing.expectEqual(@as(?GroundRows, rows), GroundRows.enclosing(rows, shapeRows(ground)));
    }
}

pub const cover_radius = 1;

pub const CoverTexel = extern struct {
    material: f32,
    border: f32,
    settled: f32 = 0,
    unused: f32 = 0,

    fn fromCell(cell: *const terrain.Cell) CoverTexel {
        return .{ .material = @floatFromInt(@intFromEnum(cell.cover)), .border = @floatFromInt(@intFromEnum(cell.border)) };
    }
};

pub fn coverTexel(g: *const terrain.Ground, index: usize) [4]f32 {
    const k = &g.cells[index];
    const x, const y = terrain.coords(index);
    const uniform = uniform: {
        if (x < cover_radius or y < cover_radius or x + cover_radius >= terrain.side or y + cover_radius >= terrain.side) break :uniform false;
        for (y - cover_radius..y + cover_radius + 1) |row| {
            const first = terrain.index(x - cover_radius, row);
            for (g.cells[first..][0 .. 2 * cover_radius + 1]) |neighbor| if (neighbor.cover != k.cover) break :uniform false;
        }
        break :uniform true;
    };
    var texel = CoverTexel.fromCell(k);
    texel.settled = @floatFromInt(@intFromBool(uniform));
    return @bitCast(texel);
}

pub fn coverUploadRows(g: *const terrain.Ground, version: u64) ?GroundRows {
    const rows = g.coverRowsSince(version) orelse return null;
    return (GroundRows{ .first = rows.first, .end = rows.end }).withCoverNeighbors();
}

fn coverRowChanged(g: *const terrain.Ground, mirror: *const [terrain.count][4]f32, row: usize) bool {
    for (terrain.row(&g.cells, row), terrain.row(mirror, row)) |*cell, *held| {
        const old: CoverTexel = @bitCast(held.*);
        const next = CoverTexel.fromCell(cell);
        if (old.material != next.material or old.border != next.border) return true;
    }
    return false;
}

pub fn coverRowsChanged(g: *const terrain.Ground, mirror: *const [terrain.count][4]f32, prior: terrain.CoverRows) ?GroundRows {
    const candidates = g.painted_cover_rows.unionWith(prior);
    var front = candidates.iterator(.{});
    const first = while (front.next()) |row| {
        if (coverRowChanged(g, mirror, row)) break row;
    } else return null;
    var back = candidates.iterator(.{ .direction = .reverse });
    const end = while (back.next()) |row| {
        if (row <= first or coverRowChanged(g, mirror, row)) break row + 1;
    } else unreachable;
    return (GroundRows{ .first = first, .end = end }).withCoverNeighbors();
}

test "packed rise bounds follow each tile's highest ground and repeat packs report no change" {
    const ground = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(ground);
    const texels = try std.testing.allocator.create(RiseBounds);
    defer std.testing.allocator.destroy(texels);
    @memset(texels, @splat(0));
    var map = world.World{};
    defer map.deinit();
    terrain.paint(&map, 3, 6, 3, 6, 2);
    ground.buildSurface(&map);
    try std.testing.expect(packRiseBounds(texels, ground));
    try std.testing.expect(!packRiseBounds(texels, ground));
    for (0..terrain.count) |c| {
        const x, const y = terrain.coords(c);
        const tile = terrain.tileIndex(x / terrain.rise_tile, y / terrain.rise_tile);
        const at = terrain.center(c);
        if (@abs(at[0]) < ground.hx and @abs(at[1]) < ground.hz) try std.testing.expect(texels[tile / 4][tile % 4] >= ground.cells[c].y);
    }
}

test "rebaking ground height alone keeps the cover plane and cover changes include neighbors" {
    var map = world.World{};
    defer map.deinit();
    const ground = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(ground);
    ground.buildSurface(&map);
    const cover = try std.testing.allocator.create([terrain.count][4]f32);
    defer std.testing.allocator.destroy(cover);
    for (cover, 0..) |*texel, i| texel.* = coverTexel(ground, i);
    const original = ground.painted_cover_rows;

    terrain.paint(&map, -2, 2, -2, 2, 1);
    ground.buildSurface(&map);
    try std.testing.expect(coverRowsChanged(ground, cover, original) == null);

    const center = terrain.side / 2;
    ground.setCover(terrain.index(center, center), .moss, .tiled);
    ground.setCover(terrain.index(center, center + 1), .dirt, .inherit);
    const changed = GroundRows{ .first = center - cover_radius, .end = center + 2 + cover_radius };
    try std.testing.expectEqual(changed, coverRowsChanged(ground, cover, original).?);
    const painted = ground.painted_cover_rows;
    for (cover, 0..) |*texel, i| texel.* = coverTexel(ground, i);
    ground.buildSurface(&map);
    try std.testing.expectEqual(changed, coverRowsChanged(ground, cover, painted).?);
}

test "painting cover invalidates the surrounding uniform neighborhoods and undo restores them" {
    const g = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(g);
    g.buildSurface(&.{});
    const middle = terrain.side / 2;
    const center = terrain.index(middle, middle);
    try std.testing.expectEqual(@as(f32, 1), coverTexel(g, center)[2]);
    g.setCover(center, .dirt, .tiled);
    const rows = coverUploadRows(g, 0).?;
    try std.testing.expectEqual(@as(usize, middle - 1), rows.first);
    try std.testing.expectEqual(@as(usize, middle + 2), rows.end);
    const texel = coverTexel(g, center);
    try std.testing.expectEqual(@as(f32, @intFromEnum(terrain.Cover.dirt)), texel[0]);
    try std.testing.expectEqual(@as(f32, @intFromEnum(terrain.Border.tiled)), texel[1]);
    for (middle - 2..middle + 3) |y| for (middle - 2..middle + 3) |x| {
        const mixed = x >= middle - 1 and x <= middle + 1 and y >= middle - 1 and y <= middle + 1;
        try std.testing.expectEqual(!mixed, coverTexel(g, terrain.index(x, y))[2] == 1);
    };
    g.setCover(center, .moss, .tiled);
    for (middle - 1..middle + 2) |y| for (middle - 1..middle + 2) |x| {
        try std.testing.expectEqual(@as(f32, 1), coverTexel(g, terrain.index(x, y))[2]);
    };
    for ([_]usize{ 0, terrain.side - 1 }) |edge| {
        const version = g.cover_version;
        try std.testing.expectEqual(@as(f32, 0), coverTexel(g, terrain.index(edge, middle))[2]);
        try std.testing.expectEqual(@as(f32, 0), coverTexel(g, terrain.index(middle, edge))[2]);
        g.setCover(terrain.index(middle, edge), .sand, .inherit);
        const clipped = coverUploadRows(g, version).?;
        try std.testing.expectEqual(edge -| 1, clipped.first);
        try std.testing.expectEqual(@min(terrain.side, edge + 2), clipped.end);
    }
}

// Field names generate surface shader count uniforms.
pub const MapCounts = struct { groundBlockCount: i32, trunkCount: i32, brazierCount: i32 };
pub const flat_sight_eye = arena.floor_y + terrain.eye_lift;
pub const map_count_names = blk: {
    var names: []const u8 = "";
    for (std.meta.fieldNames(MapCounts), 0..) |name, i| names = names ++ (if (i == 0) "" else ", ") ++ name;
    break :blk names;
};

pub const FireRow = std.BoundedArray([4]f32, arena.max_drawn_braziers);
pub const MapPacking = enum { play, editor };

pub fn fireRow(fires: []const arena.Brazier) FireRow {
    var row = FireRow{};
    for (fires) |fire| row.appendAssumeCapacity(.{ fire.pos.x, fire.pos.y, fire.pos.z, if (fire.flames()) fire.fire().light else -fire.fire().light });
    return row;
}

pub fn sameFireBins(a: []const [4]f32, b: []const [4]f32) bool {
    if (a.len != b.len) return false;
    for (a, b) |old, new| if (!std.meta.eql(fireSpan(old), fireSpan(new))) return false;
    return true;
}

pub const Bounds = struct {
    const inf = std.math.inf(f32);
    rect: rl.Vector4 = .init(inf, inf, -inf, -inf),

    pub fn include(b: *Bounds, x: f32, z: f32, reach: f32) void {
        const r = reach + arena.touch_eps;
        b.rect.x = @min(b.rect.x, x - r);
        b.rect.y = @min(b.rect.y, z - r);
        b.rect.z = @max(b.rect.z, x + r);
        b.rect.w = @max(b.rect.w, z + r);
    }
};

const MapData = struct { texels: [][4]f32, width: usize, height: usize, counts: MapCounts };

fn trunkTexel(tree: arena.Tree) [4]f32 {
    return .{ tree.x, tree.z, tree.footRadius(), 0 };
}

pub fn mapTexels(allocator: std.mem.Allocator, area: *arena.Arena, fires: *const FireRow, packing: MapPacking) !MapData {
    return mapTexelsForLights(allocator, area, fires, packing, 0);
}

pub fn mapTexelsForLights(allocator: std.mem.Allocator, area: *arena.Arena, fires: *const FireRow, packing: MapPacking, light_width: usize) !MapData {
    const geometry = area.stoneGeometry();
    const groups = geometry.groups();
    const trees = if (packing == .play) area.trees() else &.{};
    const sight_blocks = if (packing == .play) area.sightBlocksAt(flat_sight_eye, .observer) else &.{};
    var stones: usize = 0;
    for (groups) |group| stones += group.len;
    const width = @max(arena.max_drawn_braziers, stones, sight_blocks.len, trees.len, min_map_width, light_width);
    const stone_spans = try allocator.alloc(TileSpan, stones);
    defer allocator.free(stone_spans);
    var stone_index: usize = 0;
    for (groups) |group| {
        for (group) |box| {
            stone_spans[stone_index] = blockSpan(box);
            stone_index += 1;
        }
    }
    var fire_spans: std.BoundedArray(TileSpan, arena.max_drawn_braziers) = .{};
    for (fires.constSlice()) |fire| fire_spans.appendAssumeCapacity(fireSpan(fire));
    const stone_bins = try Bins.init(allocator, stone_spans);
    defer stone_bins.deinit(allocator);
    const fire_bins = try Bins.init(allocator, fire_spans.constSlice());
    defer fire_bins.deinit(allocator);
    const floor_blocks_held = try allocator.alloc(arena.Block, sight_blocks.len);
    defer allocator.free(floor_blocks_held);
    var block_count: usize = 0;
    for (sight_blocks) |box| {
        if (!arena.visibility.spansEye(box.bottom, box.top, flat_sight_eye)) continue;
        floor_blocks_held[block_count] = box;
        block_count += 1;
    }
    const floor_blocks = floor_blocks_held[0..block_count];
    const floor_trunks_held = try allocator.alloc([4]f32, trees.len);
    defer allocator.free(floor_trunks_held);
    var trunk_count: usize = 0;
    if (trees.len != 0) {
        for (trees, area.sight().trunk_tops) |tree, top| {
            if (!arena.visibility.spansEye(arena.floor_y + tree.lift, top, flat_sight_eye)) continue;
            floor_trunks_held[trunk_count] = trunkTexel(tree);
            trunk_count += 1;
        }
    }
    const floor_trunks = floor_trunks_held[0..trunk_count];
    const shadowers = try allocator.alloc(TileSpan, block_count + trunk_count);
    defer allocator.free(shadowers);
    for (floor_blocks, shadowers[0..block_count]) |box, *span| span.* = sightBlockSpan(box);
    for (floor_trunks, shadowers[block_count..]) |trunk, *span| span.* = trunkSpan(trunk);
    const shadow_bins = try Bins.init(allocator, shadowers);
    defer shadow_bins.deinit(allocator);
    const stones_listed = stone_bins.listed;
    const fires_listed = stones_listed + fire_bins.listed;
    const listed = fires_listed + shadow_bins.listed;
    const height = map_rows + (bin_tables * run_texels + (listed + 3) / 4 + width - 1) / width;
    const texels = try allocator.alloc([4]f32, width * height);
    @memset(texels, .{ 0, 0, 0, 0 });
    const binned = binnedTexels(texels, width);
    const entries = binEntries(binned)[0..listed];
    stone_bins.write(stone_spans, binTable(binned, .stones), entries, 0);
    fire_bins.write(fire_spans.constSlice(), binTable(binned, .fires), entries, stones_listed);
    shadow_bins.write(shadowers, binTable(binned, .shadows), entries, fires_listed);
    const at = struct {
        fn cell(t: [][4]f32, w: usize, row: MapRow, i: usize) *[4]f32 {
            return &mapRow(t, w, row)[i];
        }
    }.cell;
    const footprint = struct {
        fn pack(box: arena.Block) [4]f32 {
            return .{ box.x, box.z, box.w, box.d };
        }
    }.pack;
    const stone = struct {
        fn write(t: [][4]f32, w: usize, i: usize, box: arena.Block) void {
            at(t, w, .footprint, i).* = footprint(box);
            at(t, w, .span, i).* = .{ box.top, box.bottom, 0, 0 };
            const inset = stone_art.stoneFogInset(box);
            at(t, w, .axis, i).* = .{ box.turn.c, box.turn.s, inset.x, inset.y };
        }
    }.write;
    stone_index = 0;
    for (groups) |group| {
        for (group) |box| {
            stone(texels, width, stone_index, box);
            stone_index += 1;
        }
    }
    for (floor_blocks, 0..) |box, i| {
        at(texels, width, .sight_footprint, i).* = footprint(box);
        at(texels, width, .sight_axis, i).* = .{ box.turn.c, box.turn.s, 0, 0 };
    }
    @memcpy(mapRow(texels, width, .trunk)[0..trunk_count], floor_trunks);
    @memcpy(mapRow(texels, width, .brazier)[0..fires.len], fires.constSlice());
    return .{ .texels = texels, .width = width, .height = height, .counts = .{
        .groundBlockCount = @intCast(block_count),
        .trunkCount = @intCast(trunk_count),
        .brazierCount = @intCast(fires.len),
    } };
}

test "flat floor sight passes below lifted masonry and trunks" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var w = world.World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .tree, .x = 3, .z = 1, .scale = placement.min_scale, .lift = -placement.max_lift });
    _ = try w.add(.{ .kind = .tree, .x = -3, .z = 1 });
    _ = try w.add(.{ .kind = .tree, .x = 0, .z = 1, .lift = placement.max_lift });
    _ = try w.add(.{ .kind = .pier, .x = 6, .z = 1, .lift = placement.max_lift, .shape = .{ .w = 0.7, .d = 0.5, .top = 2 } });
    _ = try w.add(.{ .kind = .pier, .x = 9, .z = 1, .shape = .{ .w = 0.7, .d = 0.5, .top = 2 } });
    try area.loadEditor(&w);
    for ([_]f32{ -3, 9, 0, 6 }, [_]f32{ 0, 0, 1, 1 }) |x, expected| {
        try std.testing.expectEqual(expected, area.sight().sightTransmission(v(x, 0, -1), v(x, 0, 3)).object);
    }
    const data = try mapTexels(std.testing.allocator, area, &fireRow(area.braziers()), .play);
    defer std.testing.allocator.free(data.texels);
    try std.testing.expectEqual(@as(i32, 1), data.counts.groundBlockCount);
    try std.testing.expectEqual(@as(f32, 9), mapRow(data.texels, data.width, .sight_footprint)[0][0]);
    try std.testing.expectEqual(@as(i32, 1), data.counts.trunkCount);
    try std.testing.expectEqual(@as(f32, -3), mapRow(data.texels, data.width, .trunk)[0][0]);
}

fn segmentMeetsTile(a: V, b: V, tile: usize) bool {
    const tx, const tz = BinGrid.coords(tile);
    const low = [2]f32{ BinGrid.edge(tx), BinGrid.edge(tz) };
    const from = [2]f32{ a.x, a.z };
    const delta = [2]f32{ b.x - a.x, b.z - a.z };
    var enter: f32 = 0;
    var exit: f32 = 1;
    for (0..2) |axis| {
        if (delta[axis] == 0) {
            if (from[axis] < low[axis] or from[axis] > low[axis] + bin_tile) return false;
            continue;
        }
        const t0 = (low[axis] - from[axis]) / delta[axis];
        const t1 = (low[axis] + bin_tile - from[axis]) / delta[axis];
        enter = @max(enter, @min(t0, t1));
        exit = @min(exit, @max(t0, t1));
    }
    return enter <= exit;
}

test "every blocker and trunk that shades a floor ray is listed in a tile the ray crosses" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var prng = std.Random.DefaultPrng.init(11);
    const random = prng.random();
    var shaded: usize = 0;
    for ([_]placement.Kind{ .pier, .tree }) |kind| for (0..6) |turn| {
        var map = world.World{};
        defer map.deinit();
        _ = try map.add(.{ .kind = kind, .x = 0.3, .z = -0.2, .yaw = @as(f32, @floatFromInt(turn)) * 17, .shape = if (kind == .pier) .{ .w = 0.9, .d = 0.35, .top = 2 } else .{} });
        try area.loadEditor(&map);
        const data = try mapTexels(std.testing.allocator, area, &.{}, .play);
        defer std.testing.allocator.free(data.texels);
        try std.testing.expectEqual(@as(i32, 1), data.counts.groundBlockCount + data.counts.trunkCount);
        for (0..400) |_| {
            const a = v(random.float(f32) * 20 - 10, 0, random.float(f32) * 20 - 10);
            const angle = random.float(f32) * std.math.tau;
            const length = random.float(f32) * vision.day_radius;
            const b = a.add(v(@cos(angle) * length, 0, @sin(angle) * length));
            if (area.sight().sightTransmission(a, b).ground >= 1) continue;
            shaded += 1;
            const listed = tiles: for (0..bin_tiles * bin_tiles) |tile| {
                const tx, const tz = BinGrid.coords(tile);
                for (binnedAt(data.texels, data.width, .shadows, tx, tz)) |entry| {
                    if (entry == 0 and segmentMeetsTile(a, b, tile)) break :tiles true;
                }
            } else false;
            try std.testing.expect(listed);
        }
    };
    try std.testing.expect(shaded > 100);
}

test "relief elsewhere on the map keeps the trees and loose rocks that shade light" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .tree, .x = -3, .z = 1 });
    _ = try map.add(.{ .kind = .boulder, .x = 3, .z = 1, .brittle = 1 });
    for ([_]bool{ false, true }) |raised| {
        if (raised) terrain.paint(&map, 12, 16, 12, 16, 1);
        try area.load(&map);
        try std.testing.expectEqual(!raised, area.groundMap().flat);
        const data = try mapTexels(std.testing.allocator, area, &.{}, .play);
        defer std.testing.allocator.free(data.texels);
        try std.testing.expectEqual(@as(i32, 1), data.counts.trunkCount);
        try std.testing.expectEqual(@as(i32, 1), data.counts.groundBlockCount);
    }
}

test "the flat-floor sight texture uses the eye section of a leaned boulder" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = world.World{};
    defer map.deinit();
    const id = try map.add(.{ .kind = .boulder, .x = 0, .z = 0 });
    try area.loadEditor(&map);
    const upright = area.sightBlocksAt(flat_sight_eye, .observer)[0];
    const p = map.get(id).?;
    p.yaw = 33;
    p.lean = placement.max_lean;
    p.lean_dir = 90;
    try std.testing.expect(!try area.refreshEditorLayout(&map, .sync));
    const posed = area.sightBlocksAt(flat_sight_eye, .observer)[0];
    try std.testing.expect(posed.x > upright.x);
    try std.testing.expect(posed.turn.s != upright.turn.s);
    const data = try mapTexels(std.testing.allocator, area, &.{}, .play);
    defer std.testing.allocator.free(data.texels);
    try std.testing.expectEqual(@as(i32, 1), data.counts.groundBlockCount);
    try std.testing.expectEqual([4]f32{ posed.x, posed.z, posed.w, posed.d }, mapRow(data.texels, data.width, .sight_footprint)[0]);
    try std.testing.expectEqual([4]f32{ posed.turn.c, posed.turn.s, 0, 0 }, mapRow(data.texels, data.width, .sight_axis)[0]);
}

test "a fire can move within its tile span with only the fire row changing" {
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadEditor(&.{});
    const old = try FireRow.fromSlice(&.{.{ 0.25, 0, 0.25, 1 }});
    var moved = old;
    moved.slice()[0][0] += 0.05;
    moved.slice()[0][1] += 0.5;
    try std.testing.expect(sameFireBins(old.constSlice(), moved.constSlice()));
    const before = try mapTexels(std.testing.allocator, area, &old, .play);
    defer std.testing.allocator.free(before.texels);
    const after = try mapTexels(std.testing.allocator, area, &moved, .play);
    defer std.testing.allocator.free(after.texels);
    try std.testing.expectEqual(before.width, after.width);
    try std.testing.expectEqual(before.height, after.height);
    try std.testing.expectEqual(before.counts, after.counts);
    @memcpy(mapRow(before.texels, before.width, .brazier)[0..moved.len], moved.constSlice());
    try std.testing.expectEqualSlices([4]f32, before.texels, after.texels);
    moved.slice()[0][0] += bin_tile;
    try std.testing.expect(!sameFireBins(old.constSlice(), moved.constSlice()));
}

test "every stone a plant's trace crosses is binned in a tile the trace covers" {
    var w = world.World{};
    defer w.deinit();
    var random = std.Random.DefaultPrng.init(5);
    const r = random.random();
    for (0..40) |_| _ = try w.add(.{ .kind = .pier, .x = calc.between(r, -20, 20), .z = calc.between(r, -20, 20), .yaw = calc.between(r, 0, 360), .shape = .{ .w = calc.between(r, 0.3, 3), .d = calc.between(r, 0.3, 1), .top = 2 } });
    _ = try w.add(.{ .kind = .gate, .x = 4, .z = -6 });
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadEditor(&w);
    const data = try mapTexels(std.testing.allocator, area, &fireRow(area.braziers()), .play);
    defer std.testing.allocator.free(data.texels);
    const stones = area.opaqueBlocks().len + area.gates().len;
    try std.testing.expect(stones > 40);
    for (0..200) |_| {
        const from = [2]f32{ calc.between(r, -22, 22), calc.between(r, -22, 22) };
        const to = [2]f32{ from[0] + calc.between(r, -5, 5), from[1] + calc.between(r, -5, 5) };
        var listed = std.StaticBitSet(arena.max_blocks + arena.PlacementCap.limit(.gates)).initEmpty();
        for (binTile(@min(from[1], to[1]))..binTile(@max(from[1], to[1])) + 1) |tz| for (binTile(@min(from[0], to[0]))..binTile(@max(from[0], to[0])) + 1) |tx| {
            for (binnedAt(data.texels, data.width, .stones, tx, tz)) |i| listed.set(@intFromFloat(i));
        };
        for (0..stones) |i| {
            const box = mapRow(data.texels, data.width, .footprint)[i];
            const axis = mapRow(data.texels, data.width, .axis)[i];
            for (0..65) |step| {
                const t = @as(f32, @floatFromInt(step)) / 64;
                const dx = from[0] + (to[0] - from[0]) * t - box[0];
                const dz = from[1] + (to[1] - from[1]) * t - box[1];
                if (@abs(axis[0] * dx - axis[1] * dz) <= box[2] and @abs(axis[1] * dx + axis[0] * dz) <= box[3]) {
                    try std.testing.expect(listed.isSet(i));
                    break;
                }
            }
        }
    }
}

test "every fire that can light or reveal a point is binned in that point's tile" {
    var w = world.World{};
    defer w.deinit();
    var random = std.Random.DefaultPrng.init(9);
    const r = random.random();
    const kinds = [_]placement.Kind{ .brazier, .standing_torch };
    for (0..24) |i| _ = try w.add(.{ .kind = kinds[i % kinds.len], .x = calc.between(r, -30, 30), .z = calc.between(r, -30, 30), .yaw = calc.between(r, 0, 360) });
    _ = try w.add(.{ .kind = .brazier, .x = terrain.half - 1, .z = 0 });
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadEditor(&w);
    const fires = fireRow(area.braziers());
    try std.testing.expect(fires.len > 20);
    const data = try mapTexels(std.testing.allocator, area, &fires, .play);
    defer std.testing.allocator.free(data.texels);
    const row = mapRow(data.texels, data.width, .brazier);
    var reached: usize = 0;
    for (0..4000) |_| {
        const p = [2]f32{ calc.between(r, -40, 40), calc.between(r, -40, 40) };
        var listed = std.StaticBitSet(arena.max_drawn_braziers).initEmpty();
        for (binnedAt(data.texels, data.width, .fires, binTile(p[0]), binTile(p[1]))) |i| listed.set(@intFromFloat(i));
        for (row[0..fires.len], 0..) |fire, i| {
            const dx = p[0] - fire[0];
            const dz = p[1] - fire[2];
            if (dx * dx + dz * dz >= fire_bin_reach * fire_bin_reach) continue;
            reached += 1;
            try std.testing.expect(listed.isSet(i));
        }
    }
    try std.testing.expect(reached > 100);
    const rim = for (row[0..fires.len], 0..) |fire, i| {
        if (fire[0] > terrain.half - 2) break i;
    } else return error.TestUnexpectedResult;
    const outside = binnedAt(data.texels, data.width, .fires, binTile(terrain.half + 3), binTile(row[rim][2]));
    try std.testing.expect(std.mem.indexOfScalar(f32, outside, @floatFromInt(rim)) != null);
}
