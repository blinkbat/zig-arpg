const std = @import("std");
const list = @import("list.zig");
const placement = @import("placement.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const vision = @import("vision.zig");
const world = @import("world.zig");
const stone_art = @import("stone_art.zig");
const calc = @import("calc.zig");

const terrain = arena.terrain;
const terrain_grid = @import("terrain_grid.zig");
const V = rl.Vector3;
const v = V.init;
pub const fire_range = 7.5;

pub const MapRow = enum(u8) { footprint, span, axis, sight_footprint, sight_axis, trunk, brazier, pickup_light, crystal_light, firefly_light, glow_light, wake, location_light };
pub const map_rows = @typeInfo(MapRow).@"enum".fields.len;

// Per-tile runs of stones, fires and floor blockers follow the map rows.
pub const bin_tile: f32 = 2;
pub const BinTable = enum { stones, fires, shadows };
pub const bin_tables = @typeInfo(BinTable).@"enum".fields.len;

const Tiles = terrain_grid.TileRuns(bin_tile);

pub fn binnedAt(data: *const MapData, table: BinTable, x: f32, z: f32) []const f32 {
    const binned = binnedTexels(data);
    const run = data.binTable(binned, table)[2 * data.bins.at(x, z) ..];
    const start: usize = @intFromFloat(run[0]);
    const count: usize = @intFromFloat(run[1]);
    return data.binEntries(binned)[start..][0..count];
}
pub const min_map_width = 1024;
// Rows longer than this fold onto the texture lines below.
pub const map_wrap = 4096;
comptime {
    std.debug.assert(std.math.isPowerOfTwo(@as(usize, map_wrap)));
}
pub const fire_bin_reach = @max(fire_range, vision.fire_reach);

const TileSpan = Tiles.Span;

fn tileSpan(x: f32, z: f32, ex: f32, ez: f32) TileSpan {
    const margin = 0.01;
    return Tiles.tiles.clampedSpan(terrain.Rect.around(x, z, ex, ez).padded(margin, margin));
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
    grid: Tiles,

    fn init(allocator: std.mem.Allocator, over: TileSpan, spans: []const TileSpan) !Bins {
        var grid = Tiles{};
        try grid.begin(allocator, over);
        for (spans) |span| grid.count(span);
        grid.close();
        return .{ .grid = grid };
    }

    fn write(b: *Bins, spans: []const TileSpan, table: []f32, entries: []f32, base: u32) void {
        var i = spans.len;
        while (i > 0) {
            i -= 1;
            b.grid.list(f32, entries[base..], spans[i], @floatFromInt(i));
        }
        const starts = b.grid.starts.items;
        for (table[0 .. 2 * (starts.len - 1)], 0..) |*value, t| value.* = @floatFromInt(if (t % 2 == 0) base + starts[t / 2] else starts[t / 2 + 1] - starts[t / 2]);
    }
};

pub fn binnedTexels(data: *const MapData) []f32 {
    return std.mem.bytesAsSlice(f32, std.mem.sliceAsBytes(data.texels[data.width * data.lines * map_rows ..]));
}
// Field names generate surface shader count uniforms.
pub const MapCounts = struct { groundBlockCount: i32, trunkCount: i32, brazierCount: i32, binLeft: i32, binTop: i32, binColumns: i32, binRows: i32, rowLines: i32 };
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
    for (fires) |fire| row.appendAssumeCapacity(.{ fire.pos.x, fire.pos.y, fire.pos.z, if (fire.kind == .frost_bowl) -fire.fire().light else fire.fire().light });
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

pub const MapData = struct {
    texels: [][4]f32,
    width: usize,
    height: usize,
    lines: usize,
    counts: MapCounts,
    bins: Tiles.Area,

    pub fn row(data: *const MapData, at: MapRow) [][4]f32 {
        const span = data.width * data.lines;
        return data.texels[@as(usize, @intFromEnum(at)) * span ..][0..span];
    }

    fn binTable(data: *const MapData, binned: []f32, table: BinTable) []f32 {
        const floats = 4 * runTexels(data.bins);
        return binned[floats * @as(usize, @intFromEnum(table)) ..][0..floats];
    }

    fn binEntries(data: *const MapData, binned: []f32) []f32 {
        return binned[4 * bin_tables * runTexels(data.bins) ..];
    }
};

fn runTexels(bins: Tiles.Area) usize {
    return (bins.count() + 1) / 2;
}

fn trunkTexel(tree: arena.Tree) [4]f32 {
    return .{ tree.x, tree.z, tree.footRadius(), 0 };
}

pub fn mapTexels(allocator: std.mem.Allocator, area: *arena.Arena, fires: *const FireRow, packing: MapPacking) !MapData {
    return mapTexelsForLights(allocator, area, fires, packing, 0);
}

pub fn mapTexelsForLights(allocator: std.mem.Allocator, area: *arena.Arena, fires: *const FireRow, packing: MapPacking, light_width: usize) !MapData {
    const geometry = area.stoneGeometry();
    const trees = if (packing == .play) area.trees() else &.{};
    const sight_blocks = if (packing == .play) area.sightBlocksAt(flat_sight_eye, .observer) else &.{};
    var stones = list.List(arena.Block){};
    defer stones.deinit();
    stones.appendSlice(geometry.opaque_blocks);
    stones.appendSlice(geometry.landed);
    var lintels = geometry.lintels();
    while (lintels.next()) |box| stones.add(box);
    const longest = @max(fires.len, stones.len, sight_blocks.len, trees.len, min_map_width, light_width);
    const width = @min(longest, map_wrap);
    const lines = std.math.divCeil(usize, longest, width) catch unreachable;
    const stone_spans = try allocator.alloc(TileSpan, stones.len);
    defer allocator.free(stone_spans);
    for (stones.constSlice(), stone_spans) |box, *span| span.* = blockSpan(box);
    const fire_spans = try allocator.alloc(TileSpan, fires.len);
    defer allocator.free(fire_spans);
    for (fires.constSlice(), fire_spans) |fire, *span| span.* = fireSpan(fire);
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
    var over: ?TileSpan = null;
    for ([_][]const TileSpan{ stone_spans, fire_spans, shadowers }) |spans| for (spans) |span| {
        over = if (over) |all| all.covering(span) else span;
    };
    const bins_over = over orelse Tiles.tiles.clampedSpan(.around(0, 0, 0, 0));
    var stone_bins = try Bins.init(allocator, bins_over, stone_spans);
    defer stone_bins.grid.deinit(allocator);
    var fire_bins = try Bins.init(allocator, bins_over, fire_spans);
    defer fire_bins.grid.deinit(allocator);
    var shadow_bins = try Bins.init(allocator, bins_over, shadowers);
    defer shadow_bins.grid.deinit(allocator);
    const area_bins = stone_bins.grid.area;
    const stones_listed = stone_bins.grid.listed();
    const fires_listed = stones_listed + fire_bins.grid.listed();
    const listed = fires_listed + shadow_bins.grid.listed();
    const height = map_rows * lines + (bin_tables * runTexels(area_bins) + (listed + 3) / 4 + width - 1) / width;
    const texels = try allocator.alloc([4]f32, width * height);
    @memset(texels, .{ 0, 0, 0, 0 });
    const left, const top = area_bins.origin();
    const data = MapData{ .texels = texels, .width = width, .height = height, .lines = lines, .bins = area_bins, .counts = .{
        .groundBlockCount = @intCast(block_count),
        .trunkCount = @intCast(trunk_count),
        .brazierCount = @intCast(fires.len),
        .binLeft = left,
        .binTop = top,
        .binColumns = @intCast(area_bins.columns),
        .binRows = @intCast(area_bins.rows),
        .rowLines = @intCast(lines),
    } };
    const binned = binnedTexels(&data);
    const entries = data.binEntries(binned)[0..listed];
    stone_bins.write(stone_spans, data.binTable(binned, .stones), entries, 0);
    fire_bins.write(fire_spans, data.binTable(binned, .fires), entries, stones_listed);
    shadow_bins.write(shadowers, data.binTable(binned, .shadows), entries, fires_listed);
    const footprint = struct {
        fn pack(box: arena.Block) [4]f32 {
            return .{ box.x, box.z, box.w, box.d };
        }
    }.pack;
    for (stones.constSlice(), data.row(.footprint)[0..stones.len], data.row(.span)[0..stones.len], data.row(.axis)[0..stones.len]) |box, *base, *span, *axis| {
        const inset = stone_art.stoneFogInset(box);
        base.* = footprint(box);
        span.* = .{ box.top, box.bottom, 0, 0 };
        axis.* = .{ box.turn.c, box.turn.s, inset.x, inset.y };
    }
    for (floor_blocks, data.row(.sight_footprint)[0..block_count], data.row(.sight_axis)[0..block_count]) |box, *base, *axis| {
        base.* = footprint(box);
        axis.* = .{ box.turn.c, box.turn.s, 0, 0 };
    }
    @memcpy(data.row(.trunk)[0..trunk_count], floor_trunks);
    @memcpy(data.row(.brazier)[0..fires.len], fires.constSlice());
    return data;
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
    try std.testing.expectEqual(@as(f32, 9), data.row(.sight_footprint)[0][0]);
    try std.testing.expectEqual(@as(i32, 1), data.counts.trunkCount);
    try std.testing.expectEqual(@as(f32, -3), data.row(.trunk)[0][0]);
}

fn segmentMeetsTile(a: V, b: V, tx: usize, tz: usize) bool {
    const low = [2]f32{ Tiles.tiles.edge(tx), Tiles.tiles.edge(tz) };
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
            const listed = tiles: for (data.bins.z0..data.bins.z0 + data.bins.rows) |tz| {
                for (data.bins.x0..data.bins.x0 + data.bins.columns) |tx| {
                    for (binnedAt(&data, .shadows, Tiles.tiles.center(tx), Tiles.tiles.center(tz))) |entry| {
                        if (entry == 0 and segmentMeetsTile(a, b, tx, tz)) break :tiles true;
                    }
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
    try std.testing.expectEqual([4]f32{ posed.x, posed.z, posed.w, posed.d }, data.row(.sight_footprint)[0]);
    try std.testing.expectEqual([4]f32{ posed.turn.c, posed.turn.s, 0, 0 }, data.row(.sight_axis)[0]);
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
    @memcpy(before.row(.brazier)[0..moved.len], moved.constSlice());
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
        var listed = list.Flags{};
        defer listed.deinit();
        const crossed = Tiles.tiles.clampedSpan(.{ .x0 = @min(from[0], to[0]), .x1 = @max(from[0], to[0]), .z0 = @min(from[1], to[1]), .z1 = @max(from[1], to[1]) });
        for (crossed.z0..crossed.z1 + 1) |tz| for (crossed.x0..crossed.x1 + 1) |tx| {
            for (binnedAt(&data, .stones, Tiles.tiles.center(tx), Tiles.tiles.center(tz))) |i| listed.set(@intFromFloat(i));
        };
        for (0..stones) |i| {
            const box = data.row(.footprint)[i];
            const axis = data.row(.axis)[i];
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
    const row = data.row(.brazier);
    var reached: usize = 0;
    for (0..4000) |_| {
        const p = [2]f32{ calc.between(r, -40, 40), calc.between(r, -40, 40) };
        var listed = std.StaticBitSet(arena.max_drawn_braziers).initEmpty();
        for (binnedAt(&data, .fires, p[0], p[1])) |i| listed.set(@intFromFloat(i));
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
    const outside = binnedAt(&data, .fires, terrain.half + 3, row[rim][2]);
    try std.testing.expect(std.mem.indexOfScalar(f32, outside, @floatFromInt(rim)) != null);
}
