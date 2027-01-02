const lighting_lights = @import("lighting_lights.zig");
const MapPacking = lighting_map.MapPacking;
const ground_texels = @import("ground_texels.zig");
const ShapeTexel = ground_texels.ShapeTexel;
const std = @import("std");
const map_names = @import("map_names.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const foe_layers = @import("foe_layers.zig");
const lighting_map = @import("lighting_map.zig");
const world = @import("world.zig");
const render_target = @import("render_target.zig");
const MapRow = lighting_map.MapRow;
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

pub const Uniform = enum { sunlightVP, skipShadows, lightningVP, lightning, lightDirection, directColor, ambientColor, daylight, fogColor, lantern, lanternScale, itemCount, itemBounds, crystalCount, crystalBounds, glowCount, glowBounds, fireflyCount, fireflyBounds, wakeCount, wakeBounds, locationCount, sightCircle, solidFoe, wallFog, premultiply, eye, viewSource, worldFromClip, terrainPass, figureMask, figureBounds, playView, portraitCrystal, groundFlat, groundPouring, groundLowest, groundHighest, groundExtent, groundHidden, visionWindow, groundBlockCount, trunkCount, brazierCount, binLeft, binTop, binColumns, binRows, rowLines, groundWindow, model, time, flamePass, rain, overcast, actorDither, boulderOpacity, submergedFish, sceneryTime, breeze, treadCount, treadArea, @"treads[0]", liveDebrisAnchor, mirrorPass, waterPlane, skyboxLook, waterLook, @"liquidLook[0]", reflectionFadeHeight, sceneSize };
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

pub const MapTexture = struct {
    data: ?rl.Texture2D = null,
    lines: usize = 1,
    revision: arena.Arena.SightRevision = .{},
    packing: MapPacking = .play,
    fires: lighting_map.FireRow = .{},
    fire_version: u64 = 0,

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
        const width: usize = @intCast(data.width);
        std.debug.assert(texels.len <= width * m.lines);
        var line = @as(usize, @intFromEnum(row)) * m.lines;
        var rest = texels;
        while (rest.len > 0) : (line += 1) {
            const run = rest[0..@min(width, rest.len)];
            rl.updateTextureRec(data, .init(0, @floatFromInt(line), @floatFromInt(run.len), 1), run.ptr);
            rest = rest[run.len..];
        }
    }

    const Packed = struct { counts: lighting_map.MapCounts, moved: bool };

    pub fn upload(m: *MapTexture, area: *arena.Arena, braziers: []const arena.Brazier, packing: MapPacking, light_width: usize) !?Packed {
        const revision = area.sightRevision();
        const current = m.isCurrent(revision, packing);
        const fits = current and @as(usize, @intCast(m.data.?.width)) * m.lines >= light_width;
        if (fits and packing == .play and m.fire_version == area.fire_version) return null;
        const fires = fireRow(braziers);
        if (fits) {
            const old = m.fires.constSlice();
            const next = fires.constSlice();
            if (std.mem.eql(u8, std.mem.sliceAsBytes(old), std.mem.sliceAsBytes(next))) {
                m.fire_version = area.fire_version;
                return null;
            }
            if (lighting_map.sameFireBins(old, next)) {
                m.uploadRow(.brazier, next);
                m.fire_version = area.fire_version;
                m.fires = fires;
                return null;
            }
        }
        const width = if (light_width > lighting_map.min_map_width) std.math.ceilPowerOfTwoAssert(usize, light_width) else lighting_map.min_map_width;
        const data = try lighting_map.mapTexelsForLights(std.heap.page_allocator, area, &fires, packing, width);
        defer std.heap.page_allocator.free(data.texels);
        try render_target.uploadFloat(&m.data, data.texels.ptr, @intCast(data.width), @intCast(data.height));
        m.lines = data.lines;
        m.fire_version = area.fire_version;
        m.fires = fires;
        m.revision = revision;
        m.packing = packing;
        return .{ .counts = data.counts, .moved = !current };
    }
};

pub const GroundTexture = struct {
    data: ?rl.Texture2D = null,
    serial: u64 = 0,
    texels: ground_texels.Texels = .{},

    pub fn upload(g: *GroundTexture, ground: *const terrain.Ground, focus: ?[2]f32) !bool {
        const held = g.texels.frame;
        errdefer g.texels.deinit();
        const dirty = try g.texels.update(ground, focus);
        const frame = g.texels.frame.?;
        const width: i32 = @intCast(frame.side);
        const height: i32 = @intCast(frame.rows());
        if (g.data == null or dirty == .all) {
            try render_target.uploadFloat(&g.data, g.texels.items.ptr, width, height);
        } else {
            render_target.unpackRowLength(width);
            defer render_target.unpackRowLength(0);
            for (dirty.some.constSlice()) |rect| {
                rl.updateTextureRec(g.data.?, .init(@floatFromInt(rect.x), @floatFromInt(rect.y), @floatFromInt(rect.w), @floatFromInt(rect.h)), &g.texels.items[rect.y * frame.side + rect.x]);
            }
        }
        defer g.serial = ground.serial;
        return g.serial != ground.serial or !std.meta.eql(held, @as(?ground_texels.Frame, frame));
    }

    pub fn checkWaterDepth(g: *const GroundTexture, cell: usize, expected: f32) !void {
        const texture = g.data orelse return error.MissingGroundTexture;
        const image = try rl.loadImageFromTexture(texture);
        defer rl.unloadImage(image);
        if (image.format != .uncompressed_r32g32b32a32) return error.UnexpectedGroundTextureFormat;
        const texels: [*]const ShapeTexel = @ptrCast(@alignCast(image.data));
        const texel = texels[g.texels.frame.?.cellTexel(.shape, cell)];
        const depth = @max(0, texel.water - texel.level);
        if (@abs(depth - expected) > 0.00001) {
            std.debug.print("Uploaded water depth {d}, expected {d}\n", .{ depth, expected });
            return error.StaleGroundTexture;
        }
    }

    pub fn deinit(g: *GroundTexture) void {
        if (g.data) |texture| rl.unloadTexture(texture);
        g.texels.deinit();
    }
};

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
    try std.testing.expectEqual(0, editor_data.counts.groundBlockCount);
    try std.testing.expectEqual(0, editor_data.counts.trunkCount);
    try std.testing.expectEqual(1, editor_data.counts.brazierCount);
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
        try std.testing.expectEqualSlices([4]f32, play_data.row(row)[0..width], editor_data.row(row)[0..width]);
    }
}

test "play can reuse the packed fires until their heat changes" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .brazier, .x = 0, .z = 0 });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var cached = MapTexture{ .data = std.mem.zeroes(rl.Texture2D), .revision = area.sightRevision(), .fires = fireRow(area.braziers()), .fire_version = area.fire_version };
    cached.data.?.width = 10;
    try std.testing.expect(try cached.upload(area, area.braziers(), .play, 10) == null);
    area.setBurning(0, false);
    area.advanceFires(1);
    try std.testing.expect(cached.fire_version != area.fire_version);
    cached.fires = fireRow(area.braziers());
    try std.testing.expect(try cached.upload(area, area.braziers(), .play, 10) == null);
    try std.testing.expectEqual(area.fire_version, cached.fire_version);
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

    const sculpted = try terrain.Ground.create();
    defer sculpted.destroy();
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
    map.fill(.levels, 0);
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
