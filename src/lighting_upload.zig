const lighting_lights = @import("lighting_lights.zig");
const MapPacking = lighting_map.MapPacking;
const GroundRows = lighting_map.GroundRows;
const GroundPlane = lighting_map.GroundPlane;
const ShapeTexel = lighting_map.ShapeTexel;
const std = @import("std");
const map_names = @import("map_names.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const foe_layers = @import("foe_layers.zig");
const lighting_map = @import("lighting_map.zig");
const world = @import("world.zig");
const render_target = @import("render_target.zig");
const MapRow = lighting_map.MapRow;
const bin_tiles = lighting_map.bin_tiles;
const mapRow = lighting_map.mapRow;
const fireRow = lighting_map.fireRow;
const mapTexels = lighting_map.mapTexels;
const max_layers = foe_layers.max_layers;
const terrain = arena.terrain;

// The compositor reuses units 1 and up, so rebind scene samplers after each draw.
pub const SceneSampler = enum(i32) {
    lightningDepth = 4,
    visionMask = 5,
    sunlightDepth = 6,
    lanternDepth = 7,
    materialData = 8,
    belowColor = 9,
    belowDepth = 10,
    mirrorColor = 11,
    mirrorDepth = 12,
    figureDepth = 13,
    mapData = 14,
    groundData = 15,

    pub fn slot(s: SceneSampler) i32 {
        return @intFromEnum(s);
    }
};

const texture_units = 16;

comptime {
    std.debug.assert(depthSlot(max_layers - 1) < texture_units);
    for (std.enums.values(SceneSampler)) |s| std.debug.assert(s.slot() < texture_units);
}

pub const Uniform = enum { sunlightVP, lightningVP, lightning, lightDirection, directColor, ambientColor, daylight, fogColor, lantern, lanternEnabled, itemCount, itemBounds, crystalCount, crystalBounds, glowCount, glowBounds, fireflyCount, fireflyBounds, wakeCount, wakeBounds, locationCount, sightCircle, solidFoe, wallFog, premultiply, eye, viewSource, worldFromClip, terrainPass, figureMask, figureBounds, playView, portraitCrystal, groundFlat, groundPouring, groundLowest, groundHighest, groundExtent, visionScale, groundBlockCount, trunkCount, brazierCount, model, time, flamePass, rain, overcast, actorDither, boulderOpacity, submergedFish, sceneryTime, breeze, treadCount, treadArea, @"treads[0]", liveDebrisAnchor, mirrorPass, waterPlane, skyboxLook, waterLook, @"liquidLook[0]", reflectionFadeHeight, sceneSize };
pub const LayerUniform = enum { @"opacity[0]", @"bounds[0]", layerCount, rank };

pub fn colorSlot(i: usize) i32 {
    return @intCast(1 + 2 * i);
}

pub fn depthSlot(i: usize) i32 {
    return colorSlot(i) + 1;
}

pub fn bindLayer(i: usize, color: ?u32, depth: ?u32) void {
    render_target.bindUnit(colorSlot(i), color);
    render_target.bindUnit(depthSlot(i), depth);
}
comptime {
    std.debug.assert(bin_tiles % 2 == 0);
}

pub const MapTexture = struct {
    data: ?rl.Texture2D = null,
    revision: arena.Arena.SightRevision = .{},
    packing: MapPacking = .play,
    fires: lighting_map.FireRow = .{},

    pub fn deinit(m: *MapTexture) void {
        if (m.data) |texture| rl.unloadTexture(texture);
    }

    fn isCurrent(m: *const MapTexture, revision: arena.Arena.SightRevision, packing: MapPacking) bool {
        return m.data != null and m.packing == packing and m.revision.eql(revision);
    }

    pub fn keep(m: *MapTexture, before: arena.Arena.SightRevision, after: arena.Arena.SightRevision) void {
        if (m.isCurrent(before, .editor)) m.revision = after;
    }

    pub fn uploadRow(m: *const MapTexture, row: MapRow, texels: anytype) void {
        comptime std.debug.assert(lighting_lights.texelStride(std.meta.Elem(@TypeOf(texels))) == 1);
        if (texels.len == 0) return;
        const data = m.data.?;
        std.debug.assert(texels.len <= data.width);
        rl.updateTextureRec(data, .init(0, @floatFromInt(@intFromEnum(row)), @floatFromInt(texels.len), 1), texels.ptr);
    }

    const Packed = struct { counts: lighting_map.MapCounts, moved: bool };

    pub fn upload(m: *MapTexture, area: *arena.Arena, fires: lighting_map.FireRow, packing: MapPacking, light_width: usize) !?Packed {
        const revision = area.sightRevision();
        const current = m.isCurrent(revision, packing);
        if (current and m.data.?.width >= light_width) {
            const old = m.fires.constSlice();
            const next = fires.constSlice();
            if (std.mem.eql(u8, std.mem.sliceAsBytes(old), std.mem.sliceAsBytes(next))) return null;
            if (lighting_map.sameFireBins(old, next)) {
                m.uploadRow(.brazier, next);
                m.fires = fires;
                return null;
            }
        }
        const width = if (light_width > lighting_map.min_map_width) std.math.ceilPowerOfTwoAssert(usize, light_width) else lighting_map.min_map_width;
        const data = try lighting_map.mapTexelsForLights(std.heap.page_allocator, area, &fires, packing, width);
        defer std.heap.page_allocator.free(data.texels);
        try render_target.uploadFloat(&m.data, data.texels.ptr, @intCast(data.width), @intCast(data.height));
        m.fires = fires;
        m.revision = revision;
        m.packing = packing;
        return .{ .counts = data.counts, .moved = !current };
    }
};

pub const GroundTexture = struct {
    data: ?rl.Texture2D = null,
    serial: u64 = 0,
    shape_serial: u64 = 0,
    painted_cover_rows: terrain.CoverRows = .initEmpty(),
    shaped_rows: ?GroundRows = null,
    cover_version: u64 = 0,

    const Texels = extern struct { planes: [lighting_map.ground_planes][terrain.count][4]f32, rise_bounds: lighting_map.RiseBounds, relief: [terrain.relief.nodes]lighting_map.ReliefRow };
    var ground_texels = std.mem.zeroes(Texels);
    // Track texture ownership to upload only changed rows on rebuild.
    var ground_texels_of: ?*const GroundTexture = null;

    pub fn upload(g: *GroundTexture, ground: *const terrain.Ground) !bool {
        const cover = &ground_texels.planes[@intFromEnum(GroundPlane.cover)];
        if (g.data) |texture| if (g.serial == ground.serial) {
            const rows = lighting_map.coverUploadRows(ground, g.cover_version) orelse return false;
            if (ground_texels_of != g) ground_texels_of = null;
            refillCoverRows(ground, rows.first, rows.end);
            uploadGroundRows(texture, .cover, rows.first, rows.end);
            g.cover_version = ground.cover_version;
            g.painted_cover_rows = ground.painted_cover_rows;
            return false;
        };
        const mirrored = g.data != null and ground_texels_of == g;
        if (!mirrored) ground_texels_of = null;
        const relief_rows = lighting_map.packRelief(&ground_texels.relief, ground);
        if (mirrored) {
            if (relief_rows) |rows| uploadRows(g.data.?, lighting_map.relief_row + rows.first, rows.end - rows.first, &ground_texels.relief[rows.first]);
            if (g.shape_serial == ground.shape_serial and g.cover_version == ground.cover_version) {
                g.serial = ground.serial;
                return true;
            }
        }
        const shape = &ground_texels.planes[@intFromEnum(GroundPlane.shape)];
        const shaped = lighting_map.shapeRows(ground);
        const candidates = if (mirrored) GroundRows.enclosing(g.shaped_rows, shaped) else GroundRows{ .first = 0, .end = terrain.side };
        var changed: ?GroundRows = null;
        var line: [terrain.side][4]f32 = undefined;
        if (candidates) |rows| for (rows.first..rows.end) |j| {
            for (&line, terrain.row(&ground.cells, j), terrain.row(&ground.corners, j)) |*texel, *k, corners| {
                texel.* = lighting_map.groundTexel(k.*, corners);
            }
            const held = terrain.row(shape, j);
            if (mirrored and std.mem.eql(u8, std.mem.asBytes(held), std.mem.asBytes(&line))) continue;
            held.* = line;
            if (changed) |*dirty| {
                dirty.end = j + 1;
            } else {
                changed = .{ .first = j, .end = j + 1 };
            }
        };
        const cover_rows = if (mirrored) lighting_map.coverRowsChanged(ground, cover, g.painted_cover_rows) else GroundRows{ .first = 0, .end = terrain.side };
        if (cover_rows) |rows| refillCoverRows(ground, rows.first, rows.end);
        const bounds_changed = lighting_map.packRiseBounds(&ground_texels.rise_bounds, ground);
        if (mirrored) {
            if (bounds_changed) uploadRows(g.data.?, lighting_map.ground_planes * terrain.side, lighting_map.rise_bound_rows, &ground_texels.rise_bounds);
            if (changed) |rows| uploadGroundRows(g.data.?, .shape, rows.first, rows.end);
            if (cover_rows) |rows| uploadGroundRows(g.data.?, .cover, rows.first, rows.end);
        } else try render_target.uploadFloat(&g.data, &ground_texels, terrain.side, lighting_map.ground_rows);
        ground_texels_of = g;
        g.serial = ground.serial;
        g.shape_serial = ground.shape_serial;
        g.shaped_rows = shaped;
        g.cover_version = ground.cover_version;
        g.painted_cover_rows = ground.painted_cover_rows;
        return true;
    }

    fn refillCoverRows(ground: *const terrain.Ground, first: usize, end: usize) void {
        const cover = &ground_texels.planes[@intFromEnum(GroundPlane.cover)];
        for (cover[first * terrain.side .. end * terrain.side], first * terrain.side..) |*c, i| c.* = lighting_map.coverTexel(ground, i);
    }

    fn uploadGroundRows(texture: rl.Texture2D, plane: GroundPlane, first: usize, end: usize) void {
        uploadRows(texture, plane.rowOffset() + first, end - first, &ground_texels.planes[@intFromEnum(plane)][first * terrain.side]);
    }

    fn uploadRows(texture: rl.Texture2D, first: usize, rows: usize, texels: *const anyopaque) void {
        rl.updateTextureRec(texture, .init(0, @floatFromInt(first), terrain.side, @floatFromInt(rows)), texels);
    }

    pub fn checkWaterDepth(g: *const GroundTexture, cell: usize, expected: f32) !void {
        const texture = g.data orelse return error.MissingGroundTexture;
        const image = try rl.loadImageFromTexture(texture);
        defer rl.unloadImage(image);
        if (image.format != .uncompressed_r32g32b32a32) return error.UnexpectedGroundTextureFormat;
        const texels: [*]const ShapeTexel = @ptrCast(@alignCast(image.data));
        const texel = texels[GroundPlane.shape.rowOffset() * terrain.side + cell];
        const depth = @max(0, texel.water - texel.level);
        if (@abs(depth - expected) > 0.00001) {
            std.debug.print("Uploaded water depth {d}, expected {d}\n", .{ depth, expected });
            return error.StaleGroundTexture;
        }
    }

    pub fn deinit(g: *GroundTexture) void {
        if (g.data) |texture| rl.unloadTexture(texture);
        if (ground_texels_of == g) ground_texels_of = null;
    }
};

test "relief texture edits update neighboring slopes and undo restores the packed rows" {
    var map = world.World{};
    defer map.deinit();
    const ground = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(ground);
    ground.buildEditorSurface(&map);
    const rows = try std.testing.allocator.create([terrain.relief.nodes]lighting_map.ReliefRow);
    defer std.testing.allocator.destroy(rows);
    @memset(rows, @splat(@splat(0)));
    _ = lighting_map.packRelief(rows, ground);
    const original = try std.testing.allocator.dupe(lighting_map.ReliefRow, rows);
    defer std.testing.allocator.free(original);
    const middle = terrain.side / 2;
    const node = middle / terrain.relief.cells_per_node;
    var changed = terrain.Window.empty;
    changed.include(middle, middle);
    for ([_]terrain.Relief{ .smooth, .natural }) |style| {
        map.terrain.relief[terrain.index(middle, middle)] = style;
        ground.refreshRelief(&map.terrain, changed);
        const dirty = lighting_map.packRelief(rows, ground).?;
        try std.testing.expectEqual(node - 1, dirty.first);
        try std.testing.expectEqual(node + 3, dirty.end);
        try std.testing.expect(lighting_map.packRelief(rows, ground) == null);
    }
    try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(original), std.mem.sliceAsBytes(rows));
}

test "editor map packing skips sight and keeps stone and fire data" {
    var map = world.World{};
    defer map.deinit();
    const tree = try map.add(.{ .kind = .tree, .x = -3, .z = 0 });
    _ = try map.add(.{ .kind = .pier, .x = 2, .z = 0, .shape = .{ .w = 0.5, .d = 0.5, .top = 3 } });
    _ = try map.add(.{ .kind = .brazier, .x = 3, .z = 2 });
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadEditor(&map);
    const fires = fireRow(area.braziers());
    const editor_data = try mapTexels(std.testing.allocator, area, &fires, .editor);
    defer std.testing.allocator.free(editor_data.texels);
    try std.testing.expect(!area.trunks_ready);
    try std.testing.expectEqual(lighting_map.MapCounts{ .groundBlockCount = 0, .trunkCount = 0, .brazierCount = 1 }, editor_data.counts);
    var map_texture = MapTexture{};
    map_texture.data = std.mem.zeroes(rl.Texture2D);
    map_texture.packing = .editor;
    const before = area.sightRevision();
    map_texture.revision = before;
    map.get(tree).?.x += 0.5;
    try std.testing.expect(try area.refreshEditorLayout(&map, .sync));
    map_texture.keep(before, area.sightRevision());
    try std.testing.expect(map_texture.isCurrent(area.sightRevision(), .editor));
    try std.testing.expect(!map_texture.isCurrent(area.sightRevision(), .play));

    const play_data = try mapTexels(std.testing.allocator, area, &fires, .play);
    defer std.testing.allocator.free(play_data.texels);
    try std.testing.expect(area.trunks_ready);
    try std.testing.expect(play_data.counts.groundBlockCount > 0 and play_data.counts.trunkCount > 0);
    for ([_]MapRow{ .footprint, .span, .axis, .brazier }) |row| {
        const width = @min(editor_data.width, play_data.width);
        try std.testing.expectEqualSlices([4]f32, mapRow(play_data.texels, play_data.width, row)[0..width], mapRow(editor_data.texels, editor_data.width, row)[0..width]);
    }
}

test "the map texture cache distinguishes arenas and changed trunk recipes" {
    const first = try arena.Arena.create();
    defer first.destroy();
    const second = try arena.Arena.create();
    defer second.destroy();
    try first.loadEditor(&.{});
    try second.loadEditor(&.{});
    try std.testing.expectEqual(first.version(), second.version());
    var map_texture = MapTexture{};
    map_texture.data = std.mem.zeroes(rl.Texture2D);
    map_texture.packing = .play;
    for ([_]*arena.Arena{ first, second }) |cached| {
        map_texture.revision = cached.sightRevision();
        try std.testing.expect(map_texture.isCurrent(cached.sightRevision(), .play));
        try std.testing.expect(!map_texture.isCurrent(cached.sightRevision(), .editor));
        const other = if (cached == first) second else first;
        try std.testing.expect(!map_texture.isCurrent(other.sightRevision(), .play));
    }
    second.applyTrunks(.{ .tree = .{ .seed_variation = 19 } });
    try std.testing.expect(!map_texture.isCurrent(second.sightRevision(), .play));
}

test "raised ground edits reuse stone texels until the stone geometry moves" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = world.World{};
    defer map.deinit();
    arena.terrain.paint(&map, -4, -1, -3, 3, 1);
    const tree = try map.add(.{ .kind = .tree, .x = -3, .z = 0 });
    const pier = try map.add(.{ .kind = .pier, .x = -2, .z = 2, .shape = .{ .w = 0.5, .d = 0.5, .top = 3 } });
    try area.loadEditor(&map);
    var map_texture = MapTexture{};
    map_texture.data = std.mem.zeroes(rl.Texture2D);
    const before = area.sightRevision();
    map_texture.revision = before;
    map_texture.packing = .editor;
    const old = try mapTexels(std.testing.allocator, area, &.{}, .editor);
    defer std.testing.allocator.free(old.texels);
    const loaded_layout = area.loaded_layout;
    map.get(tree).?.x += 0.5;
    try std.testing.expect(try area.refreshEditorLayout(&map, .sync));
    try std.testing.expect(area.loaded_layout != loaded_layout);
    try std.testing.expect(!before.eql(area.sightRevision()));
    map_texture.keep(before, area.sightRevision());
    try std.testing.expect(map_texture.isCurrent(area.sightRevision(), .editor));
    const new = try mapTexels(std.testing.allocator, area, &.{}, .editor);
    defer std.testing.allocator.free(new.texels);
    try std.testing.expectEqual(old.counts, new.counts);
    try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(old.texels), std.mem.sliceAsBytes(new.texels));

    const sculpted = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(sculpted);
    arena.terrain.paint(&map, 8, 9, 8, 9, 1);
    sculpted.buildEditorSurface(&map);
    const before_sculpt = area.sightRevision();
    try std.testing.expect(try area.loadEditorOn(&map, sculpted, .sync));
    try std.testing.expectEqual(loaded_layout, area.loaded_layout);
    try std.testing.expect(before_sculpt.ground_serial != area.sightRevision().ground_serial);
    map_texture.keep(before_sculpt, area.sightRevision());
    try std.testing.expect(map_texture.isCurrent(area.sightRevision(), .editor));
    const sculpted_texels = try mapTexels(std.testing.allocator, area, &.{}, .editor);
    defer std.testing.allocator.free(sculpted_texels.texels);
    try std.testing.expectEqual(old.counts, sculpted_texels.counts);
    try std.testing.expectEqualSlices([4]f32, old.texels, sculpted_texels.texels);

    map.get(pier).?.z += 1;
    try std.testing.expect(!try area.refreshEditorLayout(&map, .sync));
    try std.testing.expect(!map_texture.isCurrent(area.sightRevision(), .editor));
    const moved = try mapTexels(std.testing.allocator, area, &.{}, .editor);
    defer std.testing.allocator.free(moved.texels);
    @memset(&map.terrain.levels, 0);
    sculpted.buildEditorSurface(&map);
    try std.testing.expect(try area.loadEditorOn(&map, sculpted, .sync));
    const flat = try mapTexels(std.testing.allocator, area, &.{}, .editor);
    defer std.testing.allocator.free(flat.texels);
    try std.testing.expectEqualSlices([4]f32, moved.texels, flat.texels);
}

test "equal numbers of landed boulders with different footprints invalidate the map texture" {
    var map = world.World{};
    defer map.deinit();
    const west = map_names.boundedName("west");
    const east = map_names.boundedName("east");
    const west_id = try map.add(.{ .kind = .location, .x = -4, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = west });
    const east_id = try map.add(.{ .kind = .location, .x = 4, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = east });
    _ = try map.add(.{ .kind = .boulder, .x = -2, .z = 0, .location_name = west });
    _ = try map.add(.{ .kind = .boulder, .x = 2, .z = 0, .location_name = east });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    const serial = area.groundMap().serial;

    try std.testing.expect(area.startBoulders(west_id));
    _ = area.advanceBoulders(null, arena.DropBoulder.fall_time);
    var map_texture = MapTexture{};
    map_texture.data = std.mem.zeroes(rl.Texture2D);
    map_texture.packing = .play;
    map_texture.revision = area.sightRevision();
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    try std.testing.expectEqual(@as(f32, -2), area.sightBlocksAt(lighting_map.flat_sight_eye, .observer)[0].x);

    area.resetBoulders();
    try std.testing.expect(area.startBoulders(east_id));
    _ = area.advanceBoulders(null, arena.DropBoulder.fall_time);
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    try std.testing.expectEqual(serial, area.groundMap().serial);
    try std.testing.expectEqual(@as(f32, 2), area.sightBlocksAt(lighting_map.flat_sight_eye, .observer)[0].x);
    try std.testing.expect(!map_texture.isCurrent(area.sightRevision(), .play));
}
