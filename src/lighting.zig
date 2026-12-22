const std = @import("std");
const frame_watch = @import("frame_watch.zig");
const imp = @import("fire_imp.zig");
const rl = @import("raylib");
const art = @import("art.zig");
const ground_art = @import("ground_art.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const foe_layers = @import("foe_layers.zig");
const lighting_map = @import("lighting_map.zig");
const stone_art = @import("stone_art.zig");
const effects_art = @import("effects_art.zig");
const hazard_art = @import("lantern_hazard_art.zig");
const loot_model = @import("loot.zig");
const retro = @import("retro.zig");
const game = @import("game.zig");
const play_camera = @import("play_camera.zig");
const wardrobe = @import("wardrobe.zig");
const weather = @import("weather.zig");
const paper = @import("paper.zig");
const chest_model = @import("chest.zig");
const crystal_model = @import("crystal.zig");
const crystalline_bud = @import("crystalline_bud.zig");
const fx = @import("fx.zig");
const firefly = @import("firefly.zig");
const mother_lantern = @import("mother_lantern.zig");
const foliage = @import("foliage.zig");
const vision = @import("vision.zig");
const world = @import("world.zig");

const MapRow = lighting_map.MapRow;
const bin_tiles = lighting_map.bin_tiles;
const BinTable = lighting_map.BinTable;
const binTile = lighting_map.binTile;
const binnedAt = lighting_map.binnedAt;
const mapRow = lighting_map.mapRow;
const GroundPlane = lighting_map.GroundPlane;
const GroundRows = lighting_map.GroundRows;
const ShapeTexel = lighting_map.ShapeTexel;
const CoverTexel = lighting_map.CoverTexel;
const MapPacking = lighting_map.MapPacking;
const fireRow = lighting_map.fireRow;
const mapTexels = lighting_map.mapTexels;
const max_layers = foe_layers.max_layers;
const PixelRect = foe_layers.PixelRect;
const FadedFoes = foe_layers.FadedFoes;
const terrain = arena.terrain;
const OrthoProjection = render_target.OrthoProjection;
const Game = game.Game;
const V = rl.Vector3;
const v = V.init;
const gl = rl.gl;

const sun_size = 2048;
const sun_near = 0.1;
const sun_distance = 40.0;
const sun_far = 2 * sun_distance;
const sun_extent = 46.0;
const lightning_size = 1024;
const face_size = 512;
const lamp_near = 0.24;
const lamp_far = 8.0;
const fire_range = lighting_map.fire_range;
comptime {
    std.debug.assert(fire_range <= lamp_far);
}

// The compositor reuses units 1 and up, so rebind scene samplers after each draw.
const SceneSampler = enum(i32) {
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

    fn slot(s: SceneSampler) i32 {
        return @intFromEnum(s);
    }
};

const texture_units = 16;

comptime {
    std.debug.assert(depthSlot(max_layers - 1) < texture_units);
    for (std.enums.values(SceneSampler)) |s| std.debug.assert(s.slot() < texture_units);
}

const Air = struct {
    direction: V,
    direct: V,
    ambient: V,
    mist: V,
    day: f32,

    fn underClouds(air: Air, cover: f32) Air {
        if (cover == 0) return air;
        const weight = cover * std.math.lerp(0.48, 1, air.day);
        const white = v(1, 1, 1);
        const lerp = rl.math.vector3Lerp;
        const multiply = rl.math.vector3Multiply;
        var shaded = air;
        shaded.direct = multiply(air.direct, lerp(white, v(0.25, 0.30, 0.40), weight));
        shaded.ambient = multiply(air.ambient, lerp(white, v(0.46, 0.56, 0.67), weight));
        shaded.mist = multiply(air.mist, lerp(white, v(0.54, 0.66, 0.79), weight));
        return shaded;
    }
};

fn environment(phase: f32) Air {
    const orbit = phase * std.math.tau;
    const elevation = vision.sunElevation(phase);
    const day = vision.daylight(elevation);
    const twilight = (1.0 - @abs(elevation)) * (1.0 - @abs(elevation));
    const evening = 0.5 - 0.5 * @cos(orbit);
    const above = if (elevation >= 0) @as(f32, 1) else -1;
    const horizon = std.math.clamp(@abs(elevation) * 5, 0, 1);
    const direction = rl.math.vector3Normalize(v(-0.86 * @cos(orbit - 0.74) * above, 0.18 + 0.60 * @abs(elevation), 0.46 * above));
    const low_sun = rl.math.vector3Lerp(v(1.28, 0.78, 0.36), v(1.04, 0.74, 1.12), evening);
    const key = rl.math.vector3Lerp(v(0.32, 0.42, 0.68), rl.math.vector3Lerp(v(1.28, 1.12, 0.90), low_sun, twilight), day);
    const air = rl.math.vector3Lerp(v(0.088, 0.129, 0.199), v(0.32, 0.39, 0.40), day);
    const haze = rl.math.vector3Lerp(v(0.46, 0.35, 0.26), v(0.39, 0.31, 0.46), evening);
    const ambient = rl.math.vector3Lerp(v(0.075, 0.115, 0.186), v(0.35, 0.42, 0.50), day);
    return .{
        .direction = direction,
        .direct = rl.math.vector3Scale(key, horizon * 1.24),
        .ambient = rl.math.vector3Lerp(ambient, haze, 0.14 * twilight),
        .mist = rl.math.vector3Lerp(air, haze, 0.62 * twilight),
        .day = day,
    };
}

const render_target = @import("render_target.zig");
const cavern = @import("cavern.zig");
const depthTarget = render_target.depthTarget;
const loadShader = render_target.loadShader;
const grove_mesh = @import("grove.zig");
const Grove = grove_mesh.Mesh;

// Snap to whole shadow texels to stabilize edges and reuse casters across short pans.
const sun_snap_texels = 89;
const sun_steps = 8192;
fn sunBasis(direction: V) paper.Basis {
    return paper.basis(direction, v(0, 1, 0), null);
}

fn sunTarget(direction: V, focus: V) V {
    const frame = sunBasis(direction);
    const right = frame.x;
    const up = frame.y;
    const step: f32 = sun_snap_texels * sun_extent / @as(f32, sun_size);
    const x = @round(rl.math.vector3DotProduct(focus, right) / step) * step;
    const y = @round(rl.math.vector3DotProduct(focus, up) / step) * step;
    const depth = @round(rl.math.vector3DotProduct(focus, direction) / step) * step;
    return rl.math.vector3Add(rl.math.vector3Add(rl.math.vector3Scale(right, x), rl.math.vector3Scale(up, y)), rl.math.vector3Scale(direction, depth));
}

const EditorCritterView = struct {
    center: V,
    right: V,
    half_width: f32,
    sun: V,
    sun_right: V,
    lamp: ?V,

    fn sees(view: *const EditorCritterView, pos: V, radius: f32) bool {
        if (@abs(rl.math.vector3DotProduct(pos.subtract(view.center), view.right)) <= view.half_width + radius) return true;
        if (@abs(rl.math.vector3DotProduct(pos.subtract(view.sun), view.sun_right)) <= sun_extent / 2 + radius) return true;
        const lamp = view.lamp orelse return false;
        return lampReaches(lamp, pos, radius);
    }

    fn trim(view: *const EditorCritterView, actors: *art.Actors) void {
        inline for (.{ &actors.birds, &actors.rats }) |poses| {
            for (poses) |*entry| {
                const pose = entry.* orelse continue;
                if (!view.sees(pose.pos, 3 * pose.scale)) entry.* = null;
            }
        }
        for (&actors.foes, &actors.visibility) |*entry, *opacity| {
            const actor = if (entry.*) |*a| a else continue;
            switch (actor.pose) {
                .skeleton_warrior, .bloat, .sporeling, .mimic, .corruptor, .spine_spitter, .pib, .golem => {},
                .slime => |slime| {
                    if (slime.heal_motes != 0) continue;
                    if (slime.crownHalo()) |halo| if (view.sees(halo.center, halo.height)) continue;
                },
                else => continue,
            }
            if (view.sees(actor.bounds.center, actor.bounds.radius)) continue;
            entry.* = null;
            opacity.* = 0;
        }
    }
};

test "editor critters can reach the mirror, sunlight or lantern outside the main view" {
    const view = EditorCritterView{
        .center = v(0, 0, 0),
        .right = v(1, 0, 0),
        .half_width = 10,
        .sun = v(0, 0, 0),
        .sun_right = v(0, 0, 1),
        .lamp = v(60, 1, 60),
    };
    try std.testing.expect(view.sees(v(11, 35, 60), 3));
    try std.testing.expect(view.sees(v(60, 0, 24), 3));
    try std.testing.expect(view.sees(v(60, 0, 69), 3));
    try std.testing.expect(!view.sees(v(40, 0, 40), 3));

    var actors: art.Actors = undefined;
    actors.birds = @splat(null);
    actors.rats = @splat(null);
    actors.foes = @splat(null);
    actors.visibility = @splat(0);
    const face = v(0, 0, 1);
    const far = v(40, 0, 40);
    actors.foes[0] = .at(.{ .bloat = .{ .pos = far } });
    actors.foes[1] = .at(.{ .spine_spitter = .{ .pos = far, .face = face } });
    actors.foes[2] = .at(.{ .bloat = .{ .pos = v(10.8, 0, 60) } });
    actors.foes[3] = .at(.{ .spine_spitter = .{ .pos = v(60, 0, 24), .face = face } });
    actors.foes[4] = .at(.{ .spine_spitter = .{ .pos = v(60, 0, 69), .face = face } });
    actors.foes[5] = .at(.{ .slime = .{ .pos = far, .face = face, .regal = true, .crown_glow = 1 } });
    actors.foes[6] = .at(.{ .pib = .{ .pos = far, .face = face } });
    actors.foes[7] = .at(.{ .golem = .{ .pos = far } });
    actors.foes[8] = .at(.{ .slime = .{ .pos = far, .face = face } });
    actors.foes[9] = .at(.{ .slime = .{ .pos = far, .face = face, .heal_motes = 1 } });
    actors.foes[10] = .at(.{ .slime = .{ .pos = v(10, 0, 40), .face = face, .regal = true, .crown_glow = 1 } });
    actors.foes[10].?.bounds.center = far;
    const kept = [_]bool{ false, false, true, true, true, false, false, false, false, true, true };
    @memset(actors.visibility[0..kept.len], 0.5);
    view.trim(&actors);
    for (actors.foes[0..kept.len], actors.visibility[0..kept.len], kept) |*actor, opacity, keep| {
        try std.testing.expectEqual(keep, actor.* != null);
        try std.testing.expectEqual(@as(f32, if (keep) 0.5 else 0), opacity);
    }
}

const Uniform = enum { sunlightVP, lightningVP, lightning, lightDirection, directColor, ambientColor, daylight, fogColor, lantern, lanternEnabled, itemCount, itemBounds, crystalCount, glowCount, glowBounds, fireflyCount, fireflyBounds, wakeCount, wakeBounds, locationCount, sightCircle, solidFoe, wallFog, premultiply, eye, viewSource, worldFromClip, terrainPass, figureMask, figureBounds, playView, portraitCrystal, groundFlat, groundLowest, groundExtent, visionScale, groundBlockCount, trunkCount, brazierCount, model, time, flamePass, rain, overcast, actorDither, boulderOpacity, submergedFish, sceneryTime, breeze, treadCount, treadArea, @"treads[0]", liveDebrisAnchor, mirrorPass, waterPlane, skyboxLook, waterLook, reflectionFadeHeight, sceneSize };
const SkyUniform = enum { forward, right, up, resolution, lightDirection, daylight, twilight, overcast, time, skyTint, cloudAndStar };
const Uniforms = render_target.Locations(Uniform);
const LayerUniform = enum { @"opacity[0]", @"bounds[0]", layerCount, rank };

const cube_faces = [_]struct { direction: V, up: V }{
    .{ .direction = v(1, 0, 0), .up = v(0, -1, 0) },
    .{ .direction = v(-1, 0, 0), .up = v(0, -1, 0) },
    .{ .direction = v(0, 1, 0), .up = v(0, 0, 1) },
    .{ .direction = v(0, -1, 0), .up = v(0, 0, -1) },
    .{ .direction = v(0, 0, 1), .up = v(0, -1, 0) },
    .{ .direction = v(0, 0, -1), .up = v(0, -1, 0) },
};
const atlas_columns = 3;
const atlas_rows = std.math.divCeil(usize, cube_faces.len, atlas_columns) catch unreachable;

// Shader face selection uses axis and sign. Camera X = direction × up.
const cube_glsl = blk: {
    const fmt = std.fmt.comptimePrint;
    var rights: [cube_faces.len][]const u8 = undefined;
    var ups: [cube_faces.len][]const u8 = undefined;
    var faces: [2][3]usize = undefined;
    for (cube_faces, 0..) |face, i| {
        const d = face.direction;
        const u = face.up;
        const axis: usize = if (d.x != 0) 0 else if (d.y != 0) 1 else 2;
        const sign = d.x + d.y + d.z;
        faces[@intFromBool(sign > 0)][axis] = i;
        rights[i] = fmt("vec3({d}, {d}, {d})", .{ d.y * u.z - d.z * u.y, d.z * u.x - d.x * u.z, d.x * u.y - d.y * u.x });
        ups[i] = fmt("vec3({d}, {d}, {d})", .{ u.x, u.y, u.z });
    }
    const size = fmt("{d}", .{cube_faces.len});
    const right_list = rights;
    const up_list = ups;
    break :blk render_target.glslArray("vec3", "faceRight", size, &right_list) ++ render_target.glslArray("vec3", "faceUp", size, &up_list) ++
        fmt("const ivec3 positiveFace = ivec3({d}, {d}, {d}), negativeFace = ivec3({d}, {d}, {d});\n", .{ faces[1][0], faces[1][1], faces[1][2], faces[0][0], faces[0][1], faces[0][2] });
};

// GLSL 330 requires constant indices when accessing sampler arrays.
const layer_fragment = blk: {
    const fmt = std.fmt.comptimePrint;
    var samples: []const u8 = "";
    for (0..max_layers) |i| samples = samples ++ fmt("readLayer({0d}, colors[{0d}], depths[{0d}]);\n", .{i});
    break :blk render_target.glsl(fmt("#define MAX_LAYERS {d}\n", .{max_layers}) ++
        @embedFile("foe_layer.frag") ++ "\nvoid main() {\n" ++ samples ++ "writeRank();\n}\n");
};

fn colorSlot(i: usize) i32 {
    return @intCast(1 + 2 * i);
}

fn depthSlot(i: usize) i32 {
    return colorSlot(i) + 1;
}

fn bindLayer(i: usize, color: ?u32, depth: ?u32) void {
    render_target.bindUnit(colorSlot(i), color);
    render_target.bindUnit(depthSlot(i), depth);
}
comptime {
    std.debug.assert(bin_tiles % 2 == 0);
}

// Largest-axis cube selection requires 90° faces.
const lamp_fov = std.math.pi / 2.0;

fn lampProjection() rl.Matrix {
    return rl.math.matrixPerspective(lamp_fov, 1, lamp_near, lamp_far);
}

fn hexRgb(hex: u24) [3]f32 {
    const color = wardrobe.hexColor(hex, 255);
    return .{ calc.fromByte(color.r), calc.fromByte(color.g), calc.fromByte(color.b) };
}

fn lampReaches(lamp: V, pos: V, radius: f32) bool {
    const delta = pos.subtract(lamp);
    return @max(@abs(delta.x), @abs(delta.y), @abs(delta.z)) <= lamp_far + radius;
}

const surface_fragment = blk: {
    const source = @embedFile("surface.frag");
    @setEvalBranchQuota(1_000_000);
    for (std.enums.values(terrain.Border)) |border| {
        if (std.mem.indexOf(u8, source, "border_" ++ @tagName(border)) == null) @compileError("surface.frag never draws border_" ++ @tagName(border));
    }
    const sight_geometry = std.fmt.comptimePrint(
        \\uniform sampler2D mapData;
        \\uniform int {s};
        \\vec4 stoneFootprint(int i) {{ return texelFetch(mapData, ivec2(i, {d}), 0); }}
        \\vec2 stoneSpan(int i) {{ return texelFetch(mapData, ivec2(i, {d}), 0).xy; }}
        \\mat2 blockFrame(vec2 a) {{ return mat2(a.x, a.y, -a.y, a.x); }}
        \\vec4 stoneAxisInset(int i) {{ return texelFetch(mapData, ivec2(i, {d}), 0); }}
        \\vec4 sightFootprint(int i) {{ return texelFetch(mapData, ivec2(i, {d}), 0); }}
        \\mat2 sightFrame(int i) {{ return blockFrame(texelFetch(mapData, ivec2(i, {d}), 0).xy); }}
        \\vec3 trunkAt(int i) {{ return texelFetch(mapData, ivec2(i, {d}), 0).xyz; }}
        \\vec4 brazierAt(int i) {{ return texelFetch(mapData, ivec2(i, {d}), 0); }}
        \\const float binTile = {d};
        \\const int binTiles = {d}, runTexels = {d};
        \\ivec2 binTexel(int i) {{ int w = textureSize(mapData, 0).x; return ivec2(i % w, {d} + i / w); }}
        \\ivec2 binTileAt(vec2 p) {{ return clamp(ivec2(floor(p / binTile)) + binTiles / 2, ivec2(0), ivec2(binTiles - 1)); }}
        \\ivec2 tileRun(int table, ivec2 t) {{ int i = t.y * binTiles + t.x; vec4 pair = texelFetch(mapData, binTexel(table * runTexels + i / 2), 0); return ivec2(i % 2 == 0 ? pair.xy : pair.zw); }}
        \\ivec2 tileStones(ivec2 t) {{ return tileRun({d}, t); }}
        \\ivec2 tileFires(vec2 p) {{ if (brazierCount == 0) return ivec2(0); return tileRun({d}, binTileAt(p)); }}
        \\ivec2 tileShadows(ivec2 t) {{ return tileRun({d}, t); }}
        \\int binnedEntry(int k) {{ return int(texelFetch(mapData, binTexel({d} * runTexels + k / 4), 0)[k % 4]); }}
        \\
    , .{ lighting_map.map_count_names, @intFromEnum(MapRow.footprint), @intFromEnum(MapRow.span), @intFromEnum(MapRow.axis), @intFromEnum(MapRow.sight_footprint), @intFromEnum(MapRow.sight_axis), @intFromEnum(MapRow.trunk), @intFromEnum(MapRow.brazier), lighting_map.bin_tile, bin_tiles, lighting_map.run_texels, lighting_map.map_rows, @intFromEnum(BinTable.stones), @intFromEnum(BinTable.fires), @intFromEnum(BinTable.shadows), lighting_map.bin_tables }) ++
        std.fmt.comptimePrint("const float sightSourceRadius = {d}, groundFeather = {d}, featherRatio = {d}, featherCap = {d}, dayReach = {d}, lanternReach = {d}, blindReach = {d}, fireReach = {d}, falloffFraction = {d}, murkReach = {d};\n", .{
            arena.visibility.sight_source_radius, arena.visibility.ground_feather, arena.visibility.feather_ratio, arena.visibility.feather_cap, vision.day_radius, vision.lantern_radius, vision.blind_radius, vision.fire_reach, vision.falloff_fraction, vision.murk_reach,
        });
    const layout = std.fmt.comptimePrint("#define ATLAS_COLUMNS {d}\nconst float floorY = {d}, {s};\n", .{ atlas_columns, arena.floor_y, ground_art.tags_glsl }) ++ std.fmt.comptimePrint("const vec3 deepWater = {s}, shallowWater = {s}, foamColor = {s};\n", .{
        render_target.glslVec(hexRgb(ground_art.deep_water)),
        render_target.glslVec(ground_art.shallow_water),
        render_target.glslVec(ground_art.water_foam),
    }) ++ stone_art.stone_uv_glsl ++ cube_glsl;
    const golden = calc.golden_angle;
    const shapes = std.fmt.comptimePrint("const float trunkCorner = {d}, diagonalScale = {d};\nconst mat2 goldenTurn = mat2({d}, {d}, {d}, {d});\n", .{
        @import("trunks.zig").corner, @import("trunks.zig").diagonal, @cos(golden), @sin(golden), -@sin(golden), @cos(golden),
    });
    const lighting_constants = std.fmt.comptimePrint(
        \\const int pickupLightRow = {d}, crystalLightRow = {d}, fireflyLightRow = {d}, glowLightRow = {d}, wakeRow = {d};
        \\const int locationRow = {d}, locationStride = {d}, locationBounds = {d}, locationTint = {d}, locationShape = {d};
        \\const float itemReach = {d};
        \\const vec3 itemColor = {s};
        \\const float crystalReach = {d}, crystalIdle = {d}, crystalPower = {d};
        \\const vec3 crystalColor = {s};
        \\const float fireflyReach = {d}, fireflyPower = {d};
        \\const vec3 fireflyColor = {s};
        \\const int wakeStride = {d};
        \\const int glowStride = {d}, glowSource = {d}, glowTint = {d};
        \\const float wakeSheet = {d}, rippleRing = {d};
        \\const vec2 wakeLobes = {s};
        \\const float sunDepthSpan = {d}, sunExtent = {d}, fireRange = {d}, visionSpan = {d};
        \\const vec2 lanternClip = vec2({d}, {d});
        \\
    , .{
        @intFromEnum(MapRow.pickup_light),                @intFromEnum(MapRow.crystal_light),        @intFromEnum(MapRow.firefly_light),       @intFromEnum(MapRow.glow_light),            @intFromEnum(MapRow.wake),
        @intFromEnum(MapRow.location_light),              LocationLights.stride,                     texelOf(LocationLights.Header, "bounds"), texelOf(LocationLights.Header, "tint"),     texelOf(LocationLights.Header, "shape"),
        pickup_light_reach,                               render_target.glslVec(pickup_light_color), crystal_model.light_reach,                crystal_model.idle_light,                   crystal_model.light_power,
        render_target.glslVec(crystal_model.light_color), firefly.light_radius,                      firefly.light_power,                      render_target.glslVec(firefly.light_color), WakeRing.stride,
        GlowLight.stride,                                 texelOf(GlowLight, "at"),                  texelOf(GlowLight, "tint"),               wake_sheet,                                 ripple_ring,
        render_target.glslVec(fx.Ripple.lobes),           sun_far - sun_near,                        sun_extent,                               fire_range,                                 vision.span,
        lamp_near,                                        lamp_far,
    }) ++ render_target.glslChannels(WakeRing, "wake");
    const ground_glsl = std.fmt.comptimePrint(
        \\uniform sampler2D groundData;
        \\uniform bool groundFlat;
        \\uniform float groundLowest;
        \\uniform vec2 groundExtent;
        \\const float groundCell = {d}, groundHalf = {d}, dryWater = {d}, groundStride = {d}, groundStep = {d}, pondDepth = {d};
        \\const int groundSide = {d}, shapePlane = {d}, coverPlane = {d}, coverRadius = {d};
        \\
    , .{ terrain.cell, terrain.half, lighting_map.dry_water, terrain.climb, terrain.step, terrain.step - terrain.water_drop, terrain.side, GroundPlane.shape.rowOffset(), GroundPlane.cover.rowOffset(), lighting_map.cover_radius }) ++ ground_texel_glsl;
    const banks = bank_table: {
        var turns: [terrain.turns.len][]const u8 = undefined;
        for (terrain.turns, &turns) |d, *turn| turn.* = std.fmt.comptimePrint("ivec2({d},{d})", .{ d[0], d[1] });
        var profiles: [terrain.profiles.len][]const u8 = undefined;
        for (terrain.profiles, &profiles) |p, *profile| profile.* = std.fmt.comptimePrint("vec4({d},{d},{d},{d})", .{ p.cut[0], p.cut[1], p.knee[0], p.knee[1] });
        const turn_list = turns;
        const profile_list = profiles;
        break :bank_table render_target.glslArray("ivec2", "turns", "", &turn_list) ++ render_target.glslArray("vec4", "bankProfiles", "", &profile_list);
    };
    break :blk render_target.glsl(layout ++ shapes ++ sight_geometry ++ ground_glsl ++ banks ++ lighting_constants ++ fog_glsl ++ dither_glsl ++ wardrobe.material_glsl ++ paper.anchor_glsl ++ water_look_glsl ++ rain_glsl ++ source);
};

const fog_glsl = sightGlsl("groundSight", vision.ground_channels) ++ sightGlsl("objectSight", vision.object_channels);

fn sightGlsl(comptime name: []const u8, comptime channels: vision.Channels) []const u8 {
    return "vec2 " ++ name ++ "(vec4 texel) { return texel." ++ channels.explored ++ channels.live ++ "; }\n";
}

const texelChannel = render_target.floatChannel;
const Rain = weather.Weather.Landing;
const rain_glsl = render_target.glslChannels(Rain, "rain");
const mirror_warp_pixels = 1;

const water_look_glsl = blk: {
    const Factors = wardrobe.WaterLook.Factors;
    break :blk std.fmt.comptimePrint(
        \\uniform vec4 waterLook;
        \\float waterReflection() {{ return waterLook[{d}]; }}
        \\float waterTransparency() {{ return waterLook[{d}]; }}
        \\float waterRefraction() {{ return waterLook[{d}]; }}
        \\float waterRipples() {{ return waterLook[{d}]; }}
        \\const float maxMirrorWarp = float({d});
        \\
    , .{
        texelChannel(Factors, "reflection"),
        texelChannel(Factors, "transparency"),
        texelChannel(Factors, "refraction"),
        texelChannel(Factors, "ripples"),
        mirror_warp_pixels,
    });
};

const ground_texel_glsl = blk: {
    std.debug.assert(terrain.corner_bits * terrain.turns.len <= std.math.floatMantissaBits(f32) + 1);
    break :blk std.fmt.comptimePrint(
        \\float cellLevel(vec4 k) {{ return k[{[level]d}]; }}
        \\vec4 withLevel(vec4 k, float level) {{ k[{[level]d}] = level; return k; }}
        \\vec2 cellSlope(vec4 k) {{ return vec2(k[{[slope_x]d}], k[{[slope_z]d}]); }}
        \\float cellWater(vec4 k) {{ return k[{[water]d}]; }}
        \\vec4 dryCell() {{ vec4 k = vec4(0.0); k[{[water]d}] = dryWater; return k; }}
        \\bool hasCorners(vec4 k) {{ return k[{[slope_x]d}] != 0.0 && k[{[slope_z]d}] != 0.0; }}
        \\int cornerProfile(vec4 k, int n) {{ return ((int(k[{[slope_x]d}]) >> ({[corner_bits]d} * n)) & {[corner_mask]d}) - 1; }}
        \\ivec2 cornerOutside(int profile, ivec2 turn) {{ return profile < {[z_profile_start]d} ? ivec2(turn.x, 0) : ivec2(0, turn.y); }}
        \\int coverMaterial(vec4 c) {{ return int(c[{[material]d}]); }}
        \\int coverBorder(vec4 c) {{ return int(c[{[border]d}]); }}
        \\bool coverSettled(vec4 c) {{ return c[{[settled]d}] > 0.5; }}
        \\
    , .{
        .level = texelChannel(ShapeTexel, "level"),
        .slope_x = texelChannel(ShapeTexel, "x_or_corners"),
        .slope_z = texelChannel(ShapeTexel, "z_or_corner_flag"),
        .water = texelChannel(ShapeTexel, "water"),
        .corner_bits = terrain.corner_bits,
        .corner_mask = terrain.corner_mask,
        .z_profile_start = terrain.z_profile_start,
        .material = texelChannel(CoverTexel, "material"),
        .border = texelChannel(CoverTexel, "border"),
        .settled = texelChannel(CoverTexel, "settled"),
    });
};

const dither_glsl =
    \\float screenDither(vec2 pixel) {
    \\    return fract(52.9829189 * fract(dot(floor(pixel), vec2(0.06711056, 0.00583715))));
    \\}
    \\void ditherCoverage(float coverage) {
    \\    if (coverage < 1.0 && screenDither(gl_FragCoord.xy) >= coverage) discard;
    \\}
    \\
;

const shadow_fragment = render_target.glsl(dither_glsl ++ @embedFile("shadow.frag"));
const scenery_time_glsl = "uniform float sceneryTime;\n";
const debris_motion = std.fmt.comptimePrint("const float debrisPitch = {d}, debrisBob = {d};\n", .{ grove_mesh.debris_pitch, grove_mesh.debris_bob }) ++ @embedFile("debris_motion.glsl");

fn loadVisionMask(image: rl.Image) !rl.Texture2D {
    const texture = try rl.loadTextureFromImage(image);
    rl.setTextureFilter(texture, .bilinear);
    rl.setTextureWrap(texture, .clamp);
    return texture;
}

fn waterReflection(level: f32) rl.Matrix {
    return rl.math.matrixMultiply(rl.math.matrixScale(1, -1, 1), rl.math.matrixTranslate(0, 2 * level, 0));
}

test "the water mirror fixes the waterline and places the reflected prop below it" {
    for ([_]f32{ -2.4, 0, 4.8 }) |height| {
        const mirror = waterReflection(height);
        const contact = v(2, height, -3);
        const barrel = v(2, height + 0.7, -3);
        try std.testing.expectEqual(contact, rl.math.vector3Transform(contact, mirror));
        const reflected = rl.math.vector3Transform(barrel, mirror);
        try std.testing.expectApproxEqAbs(@as(f32, 0.7), height - reflected.y, 0.00001);
        const camera = play_camera.at(contact, play_camera.height);
        const view = rl.getCameraMatrix(camera);
        const normal = rl.math.vector3Transform(barrel, view);
        const line = rl.math.vector3Transform(contact, view);
        const image = rl.math.vector3Transform(barrel, rl.math.matrixMultiply(mirror, view));
        try std.testing.expect(normal.y > line.y and image.y < line.y);
        try std.testing.expectApproxEqAbs(normal.y - line.y, line.y - image.y, 0.00001);
    }
}

pub const Renderer = struct {
    sun: rl.RenderTexture2D,
    sun_static: rl.RenderTexture2D,
    static_target: ?V = null,
    lamp: rl.RenderTexture2D,
    surface: rl.Shader,
    sky: rl.Shader,
    sky_preview: ?rl.RenderTexture2D = null,
    preview_key: ?SkyPreview = null,
    sky_uniforms: render_target.Locations(SkyUniform),
    shadow: rl.Shader,
    shadow_uniforms: art.ShadowUniforms,
    composite: rl.Shader,
    layer_uniforms: render_target.Locations(LayerUniform),
    layers: [max_layers]?render_target.DepthCopy = @splat(null),
    layer_source: ?render_target.DepthSource = null,
    figure_mask: ?rl.RenderTexture2D = null,
    backdrop: ?render_target.DepthCopy = null,
    water_mirror: ?rl.RenderTexture2D = null,
    paper: rl.Texture2D,
    visibility: rl.Texture2D,
    terrain_fade: vision.TerrainFade = .{},
    uniforms: Uniforms,
    materials: wardrobe.Finishes,
    screen: retro.Screen = .{},
    samples: render_target.SceneSamples = .{},
    passive_board: @import("passive_board.zig").Board = .{},
    menu_icon: retro.Screen = .{},
    menu_title: retro.Screen = .{ .title = true },
    death_title: retro.Screen = .{ .title = true },
    // Alternating buffers retain the last moved frame for shadow caching.
    actor_frames: *[2]art.Actors,
    previous_actors: ?*const art.Actors = null,
    previous_light: V = v(0, 0, 0),
    scenery_time: f32 = -1,
    sunlight_matrix: rl.Matrix = undefined,
    lightning_depth: ?rl.RenderTexture2D = null,
    grove: Grove,
    figures: art.Figures = .{},
    buds: art.Fixtures(crystalline_bud.Figure, bud_light_capacity, crystalline_bud.Figure.append) = .{},
    effects: *effects_art.EffectLayers,
    map_data: ?rl.Texture2D = null,
    ground_data: ?rl.Texture2D = null,
    ground_serial: u64 = 0,
    painted_cover_rows: terrain.CoverRows = .initEmpty(),
    shaped_rows: ?GroundRows = null,
    cover_version: u64 = 0,
    map_revision: arena.Arena.SightRevision = .{},
    map_packing: MapPacking = .play,
    uploaded_fires: lighting_map.FireRow = .{},
    // Null in play.
    scene: ?Scene = null,
    tracks: foliage.Tracks = .{},
    fx_time: f32 = 0,

    pub const Live = struct {
        pub const Pass = union(enum) { surface: struct { model: i32, debris_anchor: i32 }, shadow };
        ctx: *const anyopaque,
        draw: *const fn (ctx: *const anyopaque, shader: rl.Shader, pass: Pass) void,
    };

    pub const Scene = struct {
        props: stone_art.Props,
        bridges: []const arena.bridge.Span = &.{},
        fireflies: []const arena.FireflyGroup = &.{},
        location_lights: []const arena.LocationLight = &.{},
        live: ?Live = null,
        overlay: ?struct { ctx: *const anyopaque, draw: *const fn (*const anyopaque) void } = null,
        moved: bool = false,
    };

    pub fn init(recipes: Recipes, map: *const world.World, area: *arena.Arena) !Renderer {
        var grove = try Grove.init(map, recipes, area.cuts(), area.groundMap());
        errdefer grove.deinit();
        const sun = try depthTarget(sun_size, sun_size, false);
        errdefer rl.unloadRenderTexture(sun);
        const sun_static = try depthTarget(sun_size, sun_size, false);
        errdefer rl.unloadRenderTexture(sun_static);
        const lamp = try depthTarget(face_size * atlas_columns, face_size * atlas_rows, false);
        errdefer rl.unloadRenderTexture(lamp);
        const surface = try loadShader(render_target.glsl(paper.anchor_glsl ++ scenery_time_glsl ++ foliage.glsl ++ debris_motion ++ @import("great_twinned_toad.zig").motion_glsl ++ @embedFile("surface.vert")), surface_fragment, error.SurfaceShaderFailed);
        errdefer rl.unloadShader(surface);
        const sky = try loadShader(null, render_target.glsl(@embedFile("crystal_sky.frag")), error.SkyShaderFailed);
        errdefer rl.unloadShader(sky);
        const sky_uniforms = try render_target.requireLocations(SkyUniform, sky);
        const shadow = try loadShader(render_target.glsl(paper.anchor_glsl ++ scenery_time_glsl ++ debris_motion ++ @embedFile("shadow.vert")), shadow_fragment, error.ShadowShaderFailed);
        errdefer rl.unloadShader(shadow);
        const composite = try loadShader(render_target.glsl(@embedFile("foe_layer.vert")), layer_fragment, error.LayerShaderFailed);
        errdefer rl.unloadShader(composite);
        inline for (0..max_layers) |i| {
            const color = colorSlot(i);
            const depth = depthSlot(i);
            const color_at = try render_target.requireLocation(composite, std.fmt.comptimePrint("colors[{d}]", .{i}));
            const depth_at = try render_target.requireLocation(composite, std.fmt.comptimePrint("depths[{d}]", .{i}));
            rl.setShaderValue(composite, color_at, &color, .int);
            rl.setShaderValue(composite, depth_at, &depth, .int);
        }
        const grain = try @import("hero.zig").loadPaper();
        errdefer rl.unloadTexture(grain);
        const blank = rl.genImageColor(1, 1, .blank);
        defer rl.unloadImage(blank);
        const visibility = try loadVisionMask(blank);
        errdefer rl.unloadTexture(visibility);
        try render_target.bindSamplers(SceneSampler, surface);
        const uniforms = try render_target.requireLocations(Uniform, surface);
        uniforms.put(surface, .model, rl.math.matrixIdentity());
        uniforms.put(surface, .visionScale, rl.Vector2.init(1, 1));
        const effects = try std.heap.page_allocator.create(effects_art.EffectLayers);
        errdefer std.heap.page_allocator.destroy(effects);
        const actor_frames = try std.heap.page_allocator.create([2]art.Actors);
        errdefer std.heap.page_allocator.destroy(actor_frames);
        return .{ .actor_frames = actor_frames, .visibility = visibility, .grove = grove, .sun = sun, .sun_static = sun_static, .lamp = lamp, .surface = surface, .sky = sky, .sky_uniforms = sky_uniforms, .paper = grain, .uniforms = uniforms, .materials = try .require(surface), .shadow = shadow, .shadow_uniforms = try render_target.requireLocations(art.ShadowUniform, shadow), .composite = composite, .layer_uniforms = try render_target.requireLocations(LayerUniform, composite), .effects = effects };
    }

    fn mapIsCurrent(r: *const Renderer, revision: arena.Arena.SightRevision, packing: MapPacking) bool {
        return r.map_data != null and r.map_packing == packing and r.map_revision.eql(revision);
    }

    fn uploadMapRow(r: *const Renderer, row: MapRow, texels: anytype) void {
        comptime std.debug.assert(texelStride(std.meta.Elem(@TypeOf(texels))) == 1);
        if (texels.len == 0) return;
        const data = r.map_data.?;
        std.debug.assert(texels.len <= data.width);
        rl.updateTextureRec(data, .init(0, @floatFromInt(@intFromEnum(row)), @floatFromInt(texels.len), 1), texels.ptr);
    }

    pub fn keepMapUpload(r: *Renderer, before: arena.Arena.SightRevision, after: arena.Arena.SightRevision) void {
        if (r.mapIsCurrent(before, .editor)) r.map_revision = after;
    }

    fn uploadMap(r: *Renderer, area: *arena.Arena, light_width: usize) !void {
        const fires = fireRow(r.props(area).braziers);
        const revision = area.sightRevision();
        const packing: MapPacking = if (r.scene == null) .play else .editor;
        const current = r.mapIsCurrent(revision, packing);
        if (current and r.map_data.?.width >= light_width) {
            const old = r.uploaded_fires.constSlice();
            const next = fires.constSlice();
            if (std.mem.eql(u8, std.mem.sliceAsBytes(old), std.mem.sliceAsBytes(next))) return;
            if (lighting_map.sameFireBins(old, next)) {
                r.uploadMapRow(.brazier, next);
                r.uploaded_fires = fires;
                return;
            }
        }
        const width = if (light_width > lighting_map.min_map_width) std.math.ceilPowerOfTwoAssert(usize, light_width) else lighting_map.min_map_width;
        const data = try lighting_map.mapTexelsForLights(std.heap.page_allocator, area, &fires, packing, width);
        defer std.heap.page_allocator.free(data.texels);
        try render_target.uploadFloat(&r.map_data, data.texels.ptr, @intCast(data.width), @intCast(data.height));
        r.uploaded_fires = fires;
        inline for (comptime std.meta.fieldNames(lighting_map.MapCounts)) |name| r.set(@field(Uniform, name), @field(data.counts, name));
        if (current) return;
        r.map_revision = revision;
        r.map_packing = packing;
        if (r.scene == null) r.dropCachedShadows();
    }

    var ground_texels: [lighting_map.ground_planes][terrain.count][4]f32 = undefined;
    // Track texture ownership to upload only changed rows on rebuild.
    var ground_texels_of: ?*const Renderer = null;

    // Editor ground can change without a map version change. Track its build serial.
    fn uploadGround(r: *Renderer, area: *arena.Arena) !void {
        const ground = r.props(area).ground;
        if (try ground_art.bakeGround(ground, area.caves(), area.cuts())) r.dropCachedShadows();
        const cover = &ground_texels[@intFromEnum(GroundPlane.cover)];
        if (r.ground_data) |texture| if (r.ground_serial == ground.serial) {
            const rows = lighting_map.coverUploadRows(ground, r.cover_version) orelse return;
            if (ground_texels_of != r) ground_texels_of = null;
            refillCoverRows(ground, rows.first, rows.end);
            uploadGroundRows(texture, .cover, rows.first, rows.end);
            r.cover_version = ground.cover_version;
            r.painted_cover_rows = ground.painted_cover_rows;
            return;
        };
        const mirrored = r.ground_data != null and ground_texels_of == r;
        if (!mirrored) ground_texels_of = null;
        const shape = &ground_texels[@intFromEnum(GroundPlane.shape)];
        const shaped = lighting_map.shapeRows(ground);
        const candidates = if (mirrored) GroundRows.enclosing(r.shaped_rows, shaped) else GroundRows{ .first = 0, .end = terrain.side };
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
        const cover_rows = if (mirrored) lighting_map.coverRowsChanged(ground, cover, r.painted_cover_rows) else GroundRows{ .first = 0, .end = terrain.side };
        if (cover_rows) |rows| refillCoverRows(ground, rows.first, rows.end);
        if (mirrored) {
            if (changed) |rows| uploadGroundRows(r.ground_data.?, .shape, rows.first, rows.end);
            if (cover_rows) |rows| uploadGroundRows(r.ground_data.?, .cover, rows.first, rows.end);
        } else try render_target.uploadFloat(&r.ground_data, &ground_texels, terrain.side, terrain.side * lighting_map.ground_planes);
        ground_texels_of = r;
        r.ground_serial = ground.serial;
        r.shaped_rows = shaped;
        r.cover_version = ground.cover_version;
        r.painted_cover_rows = ground.painted_cover_rows;
        r.set(.groundFlat, ground.flat);
        r.set(.groundLowest, ground.lowest);
        r.set(.groundExtent, rl.Vector2.init(ground.hx, ground.hz));
    }

    fn refillCoverRows(ground: *const terrain.Ground, first: usize, end: usize) void {
        const cover = &ground_texels[@intFromEnum(GroundPlane.cover)];
        for (cover[first * terrain.side .. end * terrain.side], first * terrain.side..) |*c, i| c.* = lighting_map.coverTexel(ground, i);
    }

    fn uploadGroundRows(texture: rl.Texture2D, plane: GroundPlane, first: usize, end: usize) void {
        const y = plane.rowOffset() + first;
        rl.updateTextureRec(texture, .init(0, @floatFromInt(y), terrain.side, @floatFromInt(end - first)), &(&ground_texels)[@intFromEnum(plane)][first * terrain.side]);
    }

    pub fn checkUploadedWaterDepth(r: *Renderer, area: *arena.Arena, cell: usize, expected: f32) !void {
        try r.uploadGround(area);
        const texture = r.ground_data orelse return error.MissingGroundTexture;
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

    pub fn deinit(r: *Renderer) void {
        r.materials.deinit();
        if (r.map_data) |texture| rl.unloadTexture(texture);
        if (r.ground_data) |texture| rl.unloadTexture(texture);
        if (ground_texels_of == r) ground_texels_of = null;
        if (r.figure_mask) |mask| rl.unloadRenderTexture(mask);
        r.dropWaterTargets();
        for (r.layers) |optional| if (optional) |layer| layer.deinit();
        rl.unloadShader(r.composite);

        rl.unloadShader(r.shadow);
        rl.unloadTexture(r.paper);
        r.terrain_fade.deinit();
        rl.unloadTexture(r.visibility);
        r.samples.deinit();
        r.screen.deinit();
        r.passive_board.deinit();
        r.menu_icon.deinit();
        r.menu_title.deinit();
        r.death_title.deinit();
        rl.unloadRenderTexture(r.sun);
        rl.unloadRenderTexture(r.sun_static);
        if (r.lightning_depth) |depth| rl.unloadRenderTexture(depth);
        rl.unloadRenderTexture(r.lamp);
        rl.unloadShader(r.sky);
        if (r.sky_preview) |target| rl.unloadRenderTexture(target);
        rl.unloadShader(r.surface);
        r.grove.deinit();
        r.figures.deinit();
        r.buds.mesh.deinit();
        std.heap.page_allocator.destroy(r.effects);
        std.heap.page_allocator.destroy(r.actor_frames);
        ground_art.releaseGround();
        stone_art.releaseGateway();
    }

    fn sunlightMap(r: *Renderer, actors: *const art.Actors, direction: V, target: V, rebuild_static: bool, scene: stone_art.Props) rl.Matrix {
        const camera = directionalShadowCamera(direction, target);
        if (rebuild_static) _ = r.drawDirectionalDepth(r.sun_static, camera, .baked, actors, scene);
        render_target.blit(r.sun_static.id, r.sun.id, sun_size, sun_size, render_target.depth_buffer_bit);
        return r.drawDirectionalDepth(r.sun, camera, .moving, actors, scene);
    }

    fn directionalShadowCamera(direction: V, target: V) rl.Camera3D {
        return .{ .position = paper.along(target, direction, sun_distance), .target = target, .up = v(0, 1, 0), .fovy = sun_extent, .projection = .orthographic };
    }

    fn lightningMap(r: *Renderer, actors: *const art.Actors, direction: V, focus: V, scene: stone_art.Props) !rl.Matrix {
        if (r.lightning_depth == null) r.lightning_depth = try depthTarget(lightning_size, lightning_size, false);
        const pass = r.beginShadowPass();
        defer pass.end();
        return r.drawDirectionalDepth(r.lightning_depth.?, directionalShadowCamera(direction, sunTarget(direction, focus)), .both, actors, scene);
    }

    const DirectionalCasters = enum { baked, moving, both };

    fn drawDirectionalDepth(r: *Renderer, target: rl.RenderTexture2D, camera: rl.Camera3D, comptime casters: DirectionalCasters, actors: *const art.Actors, scene: stone_art.Props) rl.Matrix {
        rl.beginTextureMode(target);
        defer rl.endTextureMode();
        if (casters != .moving) rl.clearBackground(.white);
        gl.rlSetClipPlanes(sun_near, sun_far);
        rl.beginMode3D(camera);
        defer rl.endMode3D();
        if (casters != .moving) {
            art.world(&r.grove, art.passView(scene), .sun, r.shadow, scene);
        }
        if (casters != .baked) r.castMovingShadows(actors, scene);
        return render_target.activeViewProjection();
    }

    const ShadowPass = struct {
        near: f64,
        far: f64,

        fn end(pass: ShadowPass) void {
            rl.endShaderMode();
            gl.rlSetClipPlanes(pass.near, pass.far);
        }
    };

    fn beginShadowPass(r: *Renderer) ShadowPass {
        const pass = ShadowPass{ .near = gl.rlGetCullDistanceNear(), .far = gl.rlGetCullDistanceFar() };
        rl.beginShaderMode(r.shadow);
        r.solidShadows();
        r.shadow_uniforms.put(r.shadow, .sceneryTime, r.scenery_time);
        return pass;
    }

    fn castMovingShadows(r: *Renderer, actors: *const art.Actors, scene: stone_art.Props) void {
        const view = art.passView(scene);
        actors.castShadows(&r.figures, view, r.shadow, r.shadow_uniforms);
        r.grove.drawMovingShadows(r.shadow, view, actors.boulderPoses(), r.shadow_uniforms);
        r.drawLiveShadows();
    }

    fn drawLiveShadows(r: *Renderer) void {
        if (r.scene) |scene| if (scene.live) |live| {
            r.solidShadows();
            live.draw(live.ctx, r.shadow, .shadow);
        };
    }

    fn solidShadows(r: *const Renderer) void {
        art.solidShadows(r.shadow, r.shadow_uniforms);
    }

    fn props(r: *const Renderer, area: *arena.Arena) stone_art.Props {
        return if (r.scene) |scene| scene.props else stone_art.Props.loaded(area);
    }

    fn lanternMap(r: *Renderer, actors: *const art.Actors, pos: V, scene: stone_art.Props) void {
        rl.beginTextureMode(r.lamp);
        defer rl.endTextureMode();
        rl.clearBackground(.white);
        gl.rlSetClipPlanes(lamp_near, lamp_far);
        const projection = lampProjection();
        for (cube_faces, 0..) |face, i| {
            const camera = rl.Camera3D{ .position = pos, .target = rl.math.vector3Add(pos, face.direction), .up = face.up, .fovy = std.math.radiansToDegrees(lamp_fov), .projection = .perspective };
            rl.beginMode3D(camera);
            gl.rlSetMatrixProjection(projection);
            gl.rlViewport(@intCast(i % atlas_columns * face_size), @intCast(i / atlas_columns * face_size), face_size, face_size);
            actors.castLamp(&r.grove, &r.figures, .{ .origin = pos, .direction = face.direction, .near = lamp_near, .far = lamp_far }, r.shadow, r.shadow_uniforms, scene);
            r.drawLiveShadows();
            rl.endMode3D();
        }
    }

    fn shadowChanges(r: *const Renderer, actors: *const art.Actors, direction: V, target: V) struct { sun: bool, static_sun: bool, lamp: bool } {
        // Camera motion, flashes and particles must not invalidate pose-based lamp shadows.
        const live_moved = if (r.scene) |scene| scene.moved else false;
        const moved = live_moved or (if (r.previous_actors) |previous| !previous.sameCasters(actors) else true);
        const static_sun = r.static_target == null or !std.meta.eql(r.static_target.?, target) or !std.meta.eql(r.previous_light, direction);
        return .{ .lamp = moved, .static_sun = static_sun, .sun = moved or static_sun };
    }

    fn drawShadows(r: *Renderer, actors: *const art.Actors, direction: V, held: V, focus: V, scenery_time: f32, scene: stone_art.Props) rl.Matrix {
        const target = sunTarget(direction, focus);
        const changed = r.shadowChanges(actors, direction, target);
        var sun_dirty = changed.sun;
        var lamp_dirty = changed.lamp and actors.rig.lantern;
        if (r.scenery_time != scenery_time and (r.scenery_time >= 0 or scenery_time >= 0)) {
            const shadow_view = if (sun_dirty) null else OrthoProjection.init(r.sunlight_matrix);
            for (r.grove.floating.items) |item| {
                if (item.hidden or !item.animated) continue;
                if (!sun_dirty) sun_dirty = OrthoProjection.seesSphere(&shadow_view.?, item.center, item.radius);
                if (actors.rig.lantern and !lamp_dirty) lamp_dirty = lampReaches(held, item.center, item.radius);
                if (sun_dirty and (lamp_dirty or !actors.rig.lantern)) break;
            }
        }
        r.scenery_time = scenery_time;
        if (!sun_dirty and !lamp_dirty) return r.sunlight_matrix;
        frame_watch.count(.sun_cache, @intFromBool(changed.static_sun));
        frame_watch.count(.lamp, @intFromBool(lamp_dirty));
        const pass = r.beginShadowPass();
        defer pass.end();
        if (sun_dirty) {
            r.sunlight_matrix = r.sunlightMap(actors, direction, target, changed.static_sun, scene);
            r.static_target = target;
            r.previous_light = direction;
        }
        if (lamp_dirty) r.lanternMap(actors, held, scene);
        if (changed.lamp) r.previous_actors = actors;
        return r.sunlight_matrix;
    }

    fn prepareLayers(r: *Renderer, width: i32, height: i32, needed: usize) !void {
        if (needed == 0) return;
        const source = try render_target.DepthSource.read(r.layer_source);
        r.layer_source = source;
        for (r.layers[0..needed]) |*slot| try render_target.DepthCopy.ensure(slot, width, height, source, .point);
    }

    fn discardWrongExtent(target: rl.RenderTexture2D, width: i32, height: i32, framebuffer: *?u32) bool {
        if (render_target.matchesExtent(target, width, height)) return false;
        framebuffer.* = framebuffer.* orelse gl.rlGetActiveFramebuffer();
        rl.unloadRenderTexture(target);
        return true;
    }

    pub fn dropWaterTargets(r: *Renderer) void {
        if (r.backdrop) |backdrop| backdrop.deinit();
        if (r.water_mirror) |mirror| rl.unloadRenderTexture(mirror);
        r.backdrop = null;
        r.water_mirror = null;
    }

    fn prepareTargets(r: *Renderer, width: i32, height: i32, layers: usize, needs_backdrop: bool, needs_mirror: bool) !void {
        const mirror_w = @max(1, @divTrunc(width, 2));
        const mirror_h = @max(1, @divTrunc(height, 2));
        var framebuffer: ?u32 = null;
        for (r.layers[layers..]) |*slot| if (slot.*) |layer| {
            if (discardWrongExtent(layer.target, width, height, &framebuffer)) slot.* = null;
        };
        if (!needs_mirror) if (r.water_mirror) |mirror| {
            if (discardWrongExtent(mirror, mirror_w, mirror_h, &framebuffer)) r.water_mirror = null;
        };
        if (!needs_backdrop) if (r.backdrop) |backdrop| {
            if (discardWrongExtent(backdrop.target, width, height, &framebuffer)) r.backdrop = null;
        };
        if (framebuffer) |active| gl.rlEnableFramebuffer(active);
        try r.prepareLayers(width, height, layers);
        if (needs_backdrop) {
            const source = try render_target.DepthSource.read(if (r.backdrop) |old| old.source else null);
            try render_target.DepthCopy.ensure(&r.backdrop, width, height, source, .bilinear);
        }
        if (needs_mirror) _ = try render_target.ensure(&r.water_mirror, mirror_w, mirror_h, true);
    }

    fn prepareFigureMask(r: *Renderer, width: i32, height: i32) !void {
        _ = try render_target.ensure(&r.figure_mask, width, height, false);
    }

    fn nextActors(r: *Renderer) *art.Actors {
        const previous = r.previous_actors orelse return &r.actor_frames[0];
        return if (previous == &r.actor_frames[0]) &r.actor_frames[1] else &r.actor_frames[0];
    }

    pub fn dropCachedShadows(r: *Renderer) void {
        r.static_target = null;
        r.previous_actors = null;
    }

    pub fn resetMapEffects(r: *Renderer) void {
        r.dropCachedShadows();
        r.tracks = .{};
    }

    pub fn hudActors(r: *const Renderer) *const art.Actors {
        return r.previous_actors.?;
    }

    pub fn adoptTerrain(r: *Renderer, map: *const world.World) void {
        r.grove.adoptTerrain(map);
    }

    pub fn loadMap(r: *Renderer, map: *const world.World, area: *arena.Arena) !void {
        try r.loadMapWithRecipes(map, r.grove.recipes, area);
    }

    const Recipes = @import("generation.zig").Recipes;

    const MapPreparation = struct {
        renderer: ?*Renderer,
        map: *const world.World,
        recipes: Recipes,

        fn run(p: MapPreparation, staged: *const wardrobe.Cuts, ground: *const terrain.Ground) !void {
            if (p.renderer) |r| try r.grove.rebuildWithRecipes(p.map, p.recipes, staged, ground);
        }
    };

    pub fn loadMapWithRecipes(r: *Renderer, map: *const world.World, recipes: Recipes, area: *arena.Arena) !void {
        try area.loadPrepared(map, recipes, MapPreparation{ .renderer = r, .map = map, .recipes = recipes }, MapPreparation.run);
        r.resetMapEffects();
    }

    pub fn loadPlayableMap(r: ?*Renderer, map: *const world.World, options: arena.Arena.PlayableOptions, area: *arena.Arena) !arena.Arena.PlayableArrival {
        const recipes = options.recipes orelse area.trunk_recipes;
        const arrival = try area.loadPlayablePrepared(map, options, MapPreparation{ .renderer = r, .map = map, .recipes = recipes }, MapPreparation.run);
        if (r) |renderer| renderer.resetMapEffects();
        return arrival;
    }

    fn set(r: *const Renderer, uniform: Uniform, value: anytype) void {
        r.uniforms.put(r.surface, uniform, value);
    }

    fn drawDithered(r: *Renderer, mesh: *const paper.Mesh) void {
        if (mesh.uploaded == 0) return;
        r.set(.actorDither, true);
        mesh.draw(r.surface, r.paper.id);
        r.set(.actorDither, false);
    }

    fn samplerTexture(r: *const Renderer, sampler: SceneSampler) ?u32 {
        return switch (sampler) {
            .lightningDepth => if (r.lightning_depth) |depth| depth.depth.id else null,
            .visionMask => r.visibility.id,
            .sunlightDepth => r.sun.depth.id,
            .lanternDepth => r.lamp.depth.id,
            .materialData => if (r.materials.texture) |data| data.id else null,
            .figureDepth => if (r.figure_mask) |mask| mask.depth.id else null,
            .belowColor => if (r.backdrop) |backdrop| backdrop.target.texture.id else null,
            .belowDepth => if (r.backdrop) |backdrop| backdrop.target.depth.id else null,
            .mirrorColor => if (r.water_mirror) |mirror| mirror.texture.id else null,
            .mirrorDepth => if (r.water_mirror) |mirror| mirror.depth.id else null,
            .mapData => if (r.map_data) |data| data.id else null,
            .groundData => if (r.ground_data) |data| data.id else null,
        };
    }

    fn bindSceneSamplers(r: *const Renderer) void {
        for (std.enums.values(SceneSampler)) |sampler| {
            render_target.bindUnit(sampler.slot(), r.samplerTexture(sampler) orelse continue);
        }
    }

    fn sceneTextureAt(r: *const Renderer, slot: i32) ?u32 {
        return r.samplerTexture(std.meta.intToEnum(SceneSampler, slot) catch return null);
    }

    fn drawFigureMask(r: *Renderer, bounds: ?PixelRect) void {
        defer r.bindSceneSamplers();
        const rect = bounds orelse {
            r.set(.figureBounds, rl.Vector4.init(0, 0, 0, 0));
            return;
        };
        const mask = r.figure_mask orelse return;
        r.set(.figureBounds, rl.Vector4.init(@floatFromInt(rect.x), @floatFromInt(rect.y), @floatFromInt(rect.x + rect.width), @floatFromInt(rect.y + rect.height)));
        const scene = gl.rlGetActiveFramebuffer();
        render_target.bindUnit(SceneSampler.figureDepth.slot(), null);
        gl.rlEnableFramebuffer(mask.id);
        gl.rlEnableScissorTest();
        gl.rlScissor(rect.x, rect.y, rect.width, rect.height);
        rl.clearBackground(.blank);
        gl.rlColorMask(false, false, false, false);
        r.set(.figureMask, true);
        r.drawDithered(&r.figures.hero);
        gl.rlDrawRenderBatchActive();
        r.set(.figureMask, false);
        gl.rlColorMask(true, true, true, true);
        gl.rlDisableScissorTest();
        gl.rlEnableFramebuffer(scene);
    }

    fn drawScenery(r: *Renderer, scene: stone_art.Props, view: grove_mesh.View, actors: *const art.Actors) void {
        art.world(&r.grove, view, .view, r.surface, scene);
        r.grove.drawBoulders(r.surface, view, actors.boulderPoses(), .{ .surface = .{ .model = r.uniforms.get(.model), .opacity = r.uniforms.get(.boulderOpacity) } });
        ground_art.hangingLadders(&actors.ladders, view, r.surface, r.uniforms.get(.model));
        r.figures.chests.mesh.draw(r.surface, r.paper.id);
        r.drawDithered(&r.figures.bridges.mesh);
        r.drawDithered(&r.figures.iron_gates.mesh);
        if (r.scene) |edit| if (edit.live) |live| live.draw(live.ctx, r.surface, .{
            .surface = .{ .model = r.uniforms.get(.model), .debris_anchor = r.uniforms.get(.liveDebrisAnchor) },
        });
        gl.rlDrawRenderBatchActive();
        r.drawCaves();
    }

    fn drawCaves(r: *Renderer) void {
        if (r.figures.mouths.mesh.uploaded == 0 and r.figures.vines.mesh.uploaded == 0) return;
        r.set(.wallFog, true);
        r.drawDithered(&r.figures.mouths.mesh);
        r.drawDithered(&r.figures.vines.mesh);
        r.set(.wallFog, false);
    }

    fn drawWater(r: *Renderer, scene: stone_art.Props, actors: *const art.Actors, view: grove_mesh.View, reflections: ?*const ground_art.VisibleWater, camera: rl.Camera3D, view_source: rl.Vector4, width: i32, height: i32) void {
        const water = reflections orelse return ground_art.water(scene.ground, view, r.surface, null);
        const framebuffer = gl.rlGetActiveFramebuffer();
        const modelview = gl.rlGetMatrixModelview();
        var planes = water.levels.iterator(.{});
        while (planes.next()) |index| {
            const level = ground_art.waterHeight(index);
            r.set(.waterPlane, level);
            defer ground_art.water(scene.ground, view, r.surface, index);
            if (!water.reflective.isSet(index)) continue;
            const mirror = r.water_mirror.?;
            const mirror_w = mirror.texture.width;
            const mirror_h = mirror.texture.height;
            const pad = rl.Vector2.init(2 * @as(f32, mirror_warp_pixels) / @as(f32, @floatFromInt(mirror_w)), 0);
            const coverage = if (water.bounds[index]) |bounds| PixelRect.fromClipBounds(bounds.low.subtract(pad), bounds.high.add(pad), mirror_w, mirror_h) else null;
            const crop = coverage != null and (coverage.?.width < mirror_w or coverage.?.height < mirror_h);
            render_target.bindUnit(SceneSampler.mirrorColor.slot(), null);
            render_target.bindUnit(SceneSampler.mirrorDepth.slot(), null);
            gl.rlEnableFramebuffer(mirror.id);
            gl.rlViewport(0, 0, mirror_w, mirror_h);
            gl.rlColorMask(true, true, true, true);
            gl.rlDisableColorBlend();
            if (crop) {
                const rect = coverage.?;
                gl.rlEnableScissorTest();
                gl.rlScissor(rect.x, rect.y, rect.width, rect.height);
            }
            rl.clearBackground(.blank);
            const reflection = waterReflection(level);
            gl.rlSetMatrixModelview(rl.math.matrixMultiply(reflection, modelview));
            r.set(.mirrorPass, true);
            r.set(.eye, rl.math.vector3Transform(camera.position, reflection));
            r.set(.viewSource, rl.math.quaternionTransform(view_source, reflection));
            var mirror_view = art.passView(scene);
            if (crop and mirror_view == .ortho) {
                mirror_view.ortho = coverage.?.region(mirror_view.ortho, mirror_w, mirror_h);
            }
            r.drawScenery(scene, mirror_view, actors);
            if (r.figures.fog_doors.mesh.uploaded != 0) {
                r.set(.solidFoe, true);
                r.drawDithered(&r.figures.fog_doors.mesh);
                r.set(.solidFoe, false);
            }
            if (crop) gl.rlDisableScissorTest();
            r.set(.mirrorPass, false);
            r.set(.eye, camera.position);
            r.set(.viewSource, view_source);
            gl.rlSetMatrixModelview(modelview);
            gl.rlEnableFramebuffer(framebuffer);
            gl.rlViewport(0, 0, width, height);
            gl.rlEnableColorBlend();
            gl.rlColorMask(true, true, true, false);
            render_target.bindUnit(SceneSampler.mirrorColor.slot(), mirror.texture.id);
            render_target.bindUnit(SceneSampler.mirrorDepth.slot(), mirror.depth.id);
        }
    }

    fn drawTranslucentFoes(r: *Renderer, g: *const Game, actors: *const art.Actors, effects: *const effects_art.EffectLayers, area: *arena.Arena, region: ?*const grove_mesh.View) void {
        r.drawOpaqueFoeMeshes(actors, effects.visible_foes.constSlice(), &r.figures.membranes, region);
        gl.rlColorMask(true, true, true, false);
        effects.draw(g, area, region, actors);
    }

    fn drawGelAndEffects(r: *Renderer, g: *const Game, actors: *const art.Actors, effects: *const effects_art.EffectLayers, area: *arena.Arena, region: ?*const grove_mesh.View) void {
        paper.translucent(drawTranslucentFoes, .{ r, g, actors, effects, area, region });
        const imps = for (effects.visible_foes.constSlice()) |i| {
            if (impPose(actors, i) != null) break true;
        } else false;
        if (effects.cinders.len > 0 or actors.fireballs.len > 0 or imps) r.flamePass(g.time, drawFoeFire, .{ effects, actors, g, region });
        r.set(.solidFoe, false);
    }

    fn flamePass(r: *Renderer, flame_time: f32, comptime drawing: anytype, args: anytype) void {
        r.set(.time, flame_time);
        r.set(.flamePass, true);
        paper.translucent(drawing, args);
        r.set(.flamePass, false);
        r.set(.time, r.fx_time);
    }

    fn impPose(actors: *const art.Actors, i: usize) ?imp.Pose {
        const actor = if (actors.foes[i]) |*a| a else return null;
        return if (actor.pose == .fire_imp) actor.pose.fire_imp else null;
    }

    fn drawFoeFire(effects: *const effects_art.EffectLayers, actors: *const art.Actors, g: *const Game, region: ?*const grove_mesh.View) void {
        for (effects.visible_foes.constSlice()) |i| {
            const pose = impPose(actors, i) orelse continue;
            if (!effects_art.reachesRegion(region, pose.fireBounds())) continue;
            effects_art.drawImpFire(effects.camera, pose, actors.visibility[i]);
        }
        effects_art.drawFlyingFire(effects, actors.fireballs.constSlice(), g, region);
    }

    fn drawOpaqueFoeMeshes(r: *Renderer, actors: *const art.Actors, visible: []const usize, meshes: *const [game.foe_slots]paper.Mesh, region: ?*const grove_mesh.View) void {
        var bound = false;
        defer if (bound) paper.endVertexArrays();
        for (visible) |i| {
            const mesh = &meshes[i];
            if (actors.visibility[i] < 1 or mesh.uploaded == 0) continue;
            if (region) |clip| if (!effects_art.reachesRegion(clip, actors.foes[i].?.bounds)) continue;
            if (!bound) {
                _ = paper.beginVertexArrays(r.surface, r.paper.id);
                bound = true;
            }
            mesh.drawBound();
        }
    }

    fn screenRegion(camera: rl.Camera3D, view_projection: rl.Matrix) grove_mesh.View {
        return if (camera.projection == .orthographic) .{ .ortho = .init(view_projection) } else .{ .perspective = .init(view_projection) };
    }

    fn drawFoesAndEffects(r: *Renderer, g: *const Game, actors: *const art.Actors, camera: rl.Camera3D, faded: *const FadedFoes, hazard_visibility: hazard_art.Visibility, area: *arena.Arena, screen: *const grove_mesh.View) void {
        r.effects.prepare(g, camera, r.props(area).braziers, &actors.visibility, area, screen, actors.fade, hazard_visibility);
        r.set(.solidFoe, true);
        r.drawOpaqueFoeMeshes(actors, r.effects.visible_foes.constSlice(), &r.figures.foes, screen);
        r.drawDithered(&r.figures.golem_eyes);
        if (faded.layers != 0) r.effects.prepareSwarms(g, actors, area, screen);
        r.drawGelAndEffects(g, actors, r.effects, area, screen);
        if (faded.layers == 0) return;
        var first: usize = 0;
        for (faded.batch_ends.constSlice()) |end| {
            r.compositeFoes(g, actors, r.effects, faded.entries.constSlice()[first..end], area);
            first = end;
        }
    }

    fn compositeFoes(r: *Renderer, g: *const Game, actors: *const art.Actors, effects: *const effects_art.EffectLayers, batch: []const FadedFoes.Entry, area: *arena.Arena) void {
        const scene = gl.rlGetActiveFramebuffer();
        var rectangles: [max_layers]PixelRect = undefined;
        var limits: [max_layers][4]i32 = undefined;
        var opacities: [max_layers]f32 = undefined;
        const count = batch.len;
        var region = batch[0].rect;
        gl.rlEnableScissorTest();
        defer gl.rlDisableScissorTest();
        for (batch, 0..) |entry, index| {
            const rect = entry.rect;
            const foe = entry.foe;
            const layer = r.layers[index].?.target;
            rectangles[index] = rect;
            limits[index] = rect.uniform();
            opacities[index] = actors.visibility[foe];
            region = region.enclosing(rect);
            gl.rlScissor(rect.x, rect.y, rect.width, rect.height);
            gl.rlEnableFramebuffer(layer.id);
            gl.rlColorMask(true, true, true, true);
            rl.clearBackground(.blank);
            r.set(.solidFoe, true);
            actors.drawFoe(foe, &r.figures, r.surface, r.paper.id);
            gl.rlDrawRenderBatchActive();
            if (r.figures.membranes[foe].uploaded != 0) {
                // Preserve shell depth and coverage with premultiplied RGB and true alpha.
                gl.rlSetBlendFactorsSeparate(gl.rl_src_alpha, gl.rl_one_minus_src_alpha, gl.rl_one, gl.rl_one_minus_src_alpha, gl.rl_func_add, gl.rl_func_add);
                rl.beginBlendMode(.custom_separate);
                actors.drawMembrane(foe, &r.figures, r.surface, r.paper.id);
                rl.endBlendMode();
            }
            // Both images need foreground effects. Foe depth rejects occluded effects before blending.
            r.set(.premultiply, true);
            gl.rlSetBlendFactorsSeparate(gl.rl_dst_alpha, gl.rl_one_minus_src_alpha, gl.rl_zero, gl.rl_one, gl.rl_func_add, gl.rl_func_add);
            rl.beginBlendMode(.custom_separate);
            gl.rlColorMask(true, true, true, false);
            r.drawGelAndEffects(g, actors, effects, area, &entry.region);
            rl.endBlendMode();
            r.set(.premultiply, false);
        }
        gl.rlEnableFramebuffer(scene);
        gl.rlScissor(region.x, region.y, region.width, region.height);
        rl.beginShaderMode(r.composite);
        r.layer_uniforms.put(r.composite, .layerCount, count);
        r.layer_uniforms.putArray(r.composite, .@"opacity[0]", opacities[0..count]);
        r.layer_uniforms.putArray(r.composite, .@"bounds[0]", limits[0..count]);
        for (r.layers[0..count], 0..) |optional, i| {
            const layer = optional.?.target;
            bindLayer(i, layer.texture.id, layer.depth.id);
        }
        // Ranks still test opaque scene depth; foe layers blend back to front per pixel.
        gl.rlDisableDepthMask();
        const ranks = foe_layers.compositeRanks(rectangles[0..count]);
        if (ranks == 1 and foe_layers.splitFoeScissors(rectangles[0..count], region)) {
            r.layer_uniforms.put(r.composite, .rank, @as(i32, 0));
            for (batch) |entry| {
                const rect = entry.rect;
                gl.rlScissor(rect.x, rect.y, rect.width, rect.height);
                drawCompositeTriangle();
            }
        } else for (0..ranks) |i| {
            if (i == 1) {
                const clip = foe_layers.overlapBounds(rectangles[0..count]).?;
                gl.rlScissor(clip.x, clip.y, clip.width, clip.height);
            }
            r.layer_uniforms.put(r.composite, .rank, i);
            drawCompositeTriangle();
        }
        gl.rlEnableDepthMask();
        for (0..count) |i| bindLayer(i, r.sceneTextureAt(colorSlot(i)), r.sceneTextureAt(depthSlot(i)));
        rl.beginShaderMode(r.surface);
    }

    fn drawCompositeTriangle() void {
        rl.drawTriangle3D(v(-1, -1, 0), v(3, -1, 0), v(-1, 3, 0), .white);
        gl.rlDrawRenderBatchActive();
    }

    fn updateVisibility(r: *Renderer, g: *const Game, area: *arena.Arena) !?*const vision.TerrainFade {
        if (r.scene != null) return null;
        const ground = area.groundMap();
        const fades = !ground.flat;
        const dirty = r.terrain_fade.update(&g.vision, if (fades) g.time else 0, ground.serial);
        const mask = &r.terrain_fade;
        const bounds = mask.bounds;
        const width = bounds.width();
        const height = bounds.height();
        if (r.visibility.width != width or r.visibility.height != height) {
            const next = try loadVisionMask(.{
                .data = mask.pixels.ptr,
                .width = @intCast(width),
                .height = @intCast(height),
                .mipmaps = 1,
                .format = .uncompressed_r8g8b8a8,
            });
            rl.unloadTexture(r.visibility);
            r.visibility = next;
            r.set(.visionScale, rl.Vector2.init(@as(f32, vision.side) / @as(f32, @floatFromInt(width)), @as(f32, vision.side) / @as(f32, @floatFromInt(height))));
        } else if (dirty) |box| {
            const columns = box.x1 - box.x0;
            const rect = rl.Rectangle.init(@floatFromInt(box.x0 - bounds.x0), @floatFromInt(box.y0 - bounds.y0), @floatFromInt(columns), @floatFromInt(box.y1 - box.y0));
            if (columns != width) render_target.unpackRowLength(@intCast(width));
            defer if (columns != width) render_target.unpackRowLength(0);
            rl.updateTextureRec(r.visibility, rect, &mask.pixels[bounds.index(box.x0, box.y0)]);
        }
        return if (fades) mask else null;
    }

    fn sceneTone(g: *const Game) retro.SceneTone {
        return .init(g.fallProgress(), g.traveler.ailments.sightLoss());
    }

    pub fn presentFrozen(r: *Renderer, settings: *const retro.Settings, fx_time: f32, g: *const Game) !void {
        // A film-only edit can enable the post-processing shader on an existing raster.
        try r.screen.prepare(settings);
        try r.screen.presentScene(settings, fx_time, sceneTone(g));
        frame_watch.lap(.film);
    }

    fn skyTint(look: world.Skybox) V {
        return v(look.red, look.green, look.blue).scale(0.01);
    }

    const SkyPreview = struct {
        look: world.Skybox,
        covered: bool,
        night: bool,
        ground: u64,
    };

    pub fn previewSky(r: *Renderer, area: *const arena.Arena, night: bool) !rl.Texture2D {
        const ground = area.groundMap();
        const look = area.skybox();
        const covered = look.covered(area.underground());
        const key = SkyPreview{ .look = look, .covered = covered, .night = night, .ground = ground.serial };
        if (r.preview_key) |last| if (std.meta.eql(last, key)) return r.sky_preview.?.texture;
        const w = 480;
        const h = 300;
        _ = try render_target.ensure(&r.sky_preview, w, h, true);
        const target = r.sky_preview.?;
        const phase = if (night) vision.midnight else vision.early_afternoon;
        const eye = v(0, ground.highest + 2.3, 0);
        const camera = rl.Camera3D{
            .position = eye,
            .target = eye.add(v(0, if (covered) 0.49 else 0.18, -1)),
            .up = v(0, 1, 0),
            .projection = .perspective,
            .fovy = 46,
        };
        rl.beginTextureMode(target);
        defer rl.endTextureMode();
        rl.clearBackground(cavern.background(skyTint(look)));
        if (covered) {
            rl.beginMode3D(camera);
            defer rl.endMode3D();
            gl.rlDisableBackfaceCulling();
            defer gl.rlEnableBackfaceCulling();
            const region = screenRegion(camera, render_target.activeViewProjection());
            cavern.draw(camera, &region, ground, v(0, ground.highest, -10), look, skyTint(look));
        } else r.drawSky(camera, w, h, @as(f32, w) / h, environment(phase), 0, phase, 0, look);
        r.preview_key = key;
        return target.texture;
    }

    fn drawSky(r: *Renderer, camera: rl.Camera3D, w: i32, h: i32, aspect: f32, air: Air, overcast: f32, phase: f32, time: f32, look: world.Skybox) void {
        const basis = render_target.cameraBasis(camera);
        const half = @tan(std.math.degreesToRadians(camera.fovy) / 2);
        const u = r.sky_uniforms;
        u.put(r.sky, .forward, basis.forward);
        u.put(r.sky, .right, basis.right.scale(half * aspect));
        u.put(r.sky, .up, basis.up.scale(half));
        u.put(r.sky, .resolution, rl.Vector2.init(@floatFromInt(w), @floatFromInt(h)));
        u.put(r.sky, .lightDirection, air.direction);
        u.put(r.sky, .daylight, air.day);
        u.put(r.sky, .twilight, 1 - calc.ease(@abs(vision.sunElevation(phase)), 0, 0.42));
        u.put(r.sky, .overcast, overcast);
        u.put(r.sky, .time, time);
        u.put(r.sky, .skyTint, skyTint(look));
        u.put(r.sky, .cloudAndStar, rl.Vector2.init(look.clouds * 0.01, look.stars * 0.01));
        rl.beginShaderMode(r.sky);
        defer rl.endShaderMode();
        rl.drawRectangle(0, 0, w, h, .white);
    }

    pub fn draw(r: *Renderer, g: *const Game, camera: rl.Camera3D, clock: f32, settings: *const retro.Settings, fx_time: f32, looks: wardrobe.Looks, area: *arena.Arena) !void {
        const phase = if (r.scene == null) @import("driver.zig").lightPhase(clock, area) else clock;
        if (r.scene == null and try r.grove.apply(looks.generators, area.groundMap())) {
            area.applyTrunks(looks.generators);
            r.dropCachedShadows();
            frame_watch.count(.rebake, 1);
        }
        try r.uploadGround(area);
        try r.materials.apply(r.surface, looks, area.cuts());
        const filtered = settings.active();
        try r.screen.prepare(settings);
        const outdoors = r.scene == null and !area.underground();
        const skybox = area.skybox();
        const covered = skybox.covered(area.underground());
        const sky = g.local_weather.mix(g.weather);
        const overcast = if (outdoors) sky.cloudCover() else 0;
        const air = environment(phase).underClouds(overcast);
        const portrait = r.scene == null and camera.projection == .perspective and g.resting != null and g.resting.?.portrait != null;
        const fade = if (portrait) &vision.TerrainFade.unrestricted else try r.updateVisibility(g, area);
        const actors = r.nextActors();
        actors.prepare(g, fade, if (r.scene) |scene| .{ .bridges = scene.bridges, .gates = scene.props.gates, .ground = scene.props.ground } else null, area);
        actors.wear(&looks, area.cuts(), clock);
        var lights: PlacedLights = undefined;
        lights.gather(g, actors, fade, &looks, area, portrait);
        try r.buds.build(&lights.buds);
        const locations = if (r.scene) |scene| scene.location_lights else area.locationLights();
        try r.uploadMap(area, lightRowsWidth(lights.glows.len, locations));
        const w = if (filtered) r.screen.target.?.texture.width else rl.getRenderWidth();
        const h = if (filtered) r.screen.target.?.texture.height else rl.getRenderHeight();
        if (!filtered) r.samples.discardMismatched(w, h);
        if (camera.projection == .orthographic) lights.hazard_visibility.pixel = camera.fovy / @as(f32, @floatFromInt(h));
        try r.prepareFigureMask(w, h);
        const held = actors.lantern();
        const center = if (portrait) g.resting.?.portrait.?.target else camera.target;
        const focus = v(center.x, 0, center.z);
        const shadow_direction = environment(@floor(phase * sun_steps) / sun_steps).direction;
        try r.figures.buildGolemEyes(g, actors, area);
        if (r.scene != null and r.scene.?.props.cull and camera.projection == .orthographic and camera.up.x == 0 and camera.up.z == 0 and h > 0) {
            const view = EditorCritterView{
                .center = center,
                .right = render_target.cameraBasis(camera).right,
                .half_width = 0.5 * camera.fovy * render_target.windowAspect(),
                .sun = sunTarget(shadow_direction, focus),
                .sun_right = sunBasis(shadow_direction).x,
                .lamp = if (actors.rig.lantern) held else null,
            };
            view.trim(actors);
        }
        try r.figures.build(actors, g);
        const flash: weather.Lightning = if (outdoors) sky.lightning() else .{};
        {
            var texture_started = false;
            defer if (texture_started) r.samples.end(r.screen.target.?);
            {
                gl.rlDisableBackfaceCulling();
                defer gl.rlEnableBackfaceCulling();
                frame_watch.lap(.prep);
                const scenery_time = if (r.scene == null) g.time else -1;
                const scene_props = r.props(area).forFrame();
                const light_matrix = r.drawShadows(actors, shadow_direction, held, focus, scenery_time, scene_props);
                if (flash.power > 0) r.set(.lightningVP, try r.lightningMap(actors, flash.direction, focus, scene_props));
                frame_watch.lap(.shadows);
                if (filtered) {
                    r.screen.setFocus(camera, g.focusPoint());
                    r.samples.begin(r.screen.target.?, .black, settings.multisample);
                    texture_started = true;
                }
                if (portrait) {
                    if (covered) {
                        rl.clearBackground(cavern.background(skyTint(skybox)));
                    } else r.drawSky(camera, w, h, render_target.windowAspect(), air, overcast, phase, g.time, skybox);
                }
                r.set(.sunlightVP, light_matrix);
                r.setAtmosphere(air, flash, if (outdoors) sky.landing() else .{}, overcast);
                r.set(.lantern, held);
                r.set(.lanternEnabled, g.traveler.lantern);
                r.set(.eye, camera.position);
                r.fx_time = fx_time;
                r.set(.time, fx_time);
                r.set(.sceneryTime, scenery_time);
                r.setFoliage(g, actors, outdoors, overcast);
                const perspective = camera.projection == .perspective;
                const toward_eye = if (perspective) camera.position else rl.math.vector3Negate(render_target.cameraForward(camera));
                const view_source = rl.Vector4.init(toward_eye.x, toward_eye.y, toward_eye.z, @floatFromInt(@intFromBool(perspective)));
                r.set(.viewSource, view_source);
                r.set(.sightCircle, v(g.pos.x, g.pos.z, g.vision.reach));
                r.set(.playView, r.scene == null and !portrait);
                const crystal = if (portrait) g.crystals.constSlice()[g.resting.?.crystal].at.site().foot else game.zero;
                const portrait_crystal = rl.Vector4.init(crystal.x, crystal.y, crystal.z, @floatFromInt(@intFromBool(portrait)));
                r.set(.portraitCrystal, portrait_crystal);
                rl.beginMode3D(camera);
                defer rl.endMode3D();
                if (filtered) r.screen.matchWindowAspect();
                const view_projection = render_target.activeViewProjection();
                const region = screenRegion(camera, view_projection);
                if (portrait and covered) cavern.draw(camera, &region, area.groundMap(), crystal, skybox, skyTint(skybox));
                const faded = FadedFoes.project(actors, camera, &region, w, h);
                if (frame_watch.on) {
                    var shown: usize = 0;
                    for (actors.visibility) |opacity| shown += @intFromBool(opacity > 0);
                    frame_watch.count(.foes, shown);
                    frame_watch.count(.faded, faded.layers);
                }
                const f = Frame{
                    .g = g,
                    .actors = actors,
                    .fade = fade,
                    .area = area,
                    .looks = &looks,
                    .camera = camera,
                    .view_projection = view_projection,
                    .view_source = view_source,
                    .width = w,
                    .height = h,
                    .props = scene_props,
                    .view = if (scene_props.cull) region else .all,
                    .screen = &region,
                    .fx_time = fx_time,
                };
                const water = ShownWater.find(&f);
                var sway = lights.actor_sway;
                for (r.grove.batches()) |batch| sway = @max(sway, batch.max_sway);
                const light_view = ground_art.LightView{ .screen = f.screen, .reflections = if (water.reflections) |*seen| seen else null, .sway = sway };
                lights.cullPickups(light_view);
                lights.cullCrystals(light_view);
                lights.cullGlows(light_view);
                r.setPlacedLights(&lights, wakeRings(&g.fx, &g.vision, fade));
                const pools = LocationLights.gather(locations, vision.hourOf(clock), light_view);
                r.set(.locationCount, pools.count);
                r.uploadMapRow(.location_light, pools.data.constSlice());
                const fireflies = r.gatherFireflies(&f, vision.hourOf(clock), light_view);
                try r.figures.buildFish(g, fade, f.screen);
                try r.prepareTargets(w, h, faded.layers, water.liquids == .water, water.reflections != null);
                {
                    rl.beginShaderMode(r.surface);
                    defer rl.endShaderMode();
                    defer gl.rlColorMask(true, true, true, true);
                    r.drawWorld(&f);
                    r.drawWaterPass(&f, &water);
                    r.drawFigures(&f, portrait_crystal);
                    r.drawFoesAndEffects(g, actors, camera, &faded, lights.hazard_visibility, area, f.screen);
                    frame_watch.lap(.foes);
                }
                drawGlows(&f, &lights);
                if (outdoors) {
                    const fog = sky.fogCover(phase);
                    if (fog > 0) @import("weather_fog.zig").draw(g.pos, camera, g.time, fog, air.mist, &g.vision, fade, area);
                }
                if (fireflies.len > 0) paper.translucentColor(firefly.draw, .{fireflies.constSlice()});
                if (outdoors) weather.draw(&sky, g.pos, camera, flash.power, &g.vision, fade, air.direction, vision.sunElevation(phase), area);
                if (r.scene) |scene| if (scene.overlay) |overlay| overlay.draw(overlay.ctx);
            }
            frame_watch.lap(.sky);
        }
        const tone = sceneTone(g);
        if (filtered or tone.desaturation > 0) {
            try r.screen.presentScene(settings, fx_time, tone);
            frame_watch.lap(.film);
        }
    }

    const Frame = struct {
        g: *const Game,
        actors: *const art.Actors,
        fade: ?*const vision.TerrainFade,
        area: *arena.Arena,
        looks: *const wardrobe.Looks,
        camera: rl.Camera3D,
        view_projection: rl.Matrix,
        view_source: rl.Vector4,
        width: i32,
        height: i32,
        props: stone_art.Props,
        view: grove_mesh.View,
        screen: *const grove_mesh.View,
        fx_time: f32,
    };

    const ShownWater = struct {
        factors: @TypeOf((wardrobe.Looks{}).water.factors()),
        reflections: ?ground_art.VisibleWater,
        liquids: ground_art.LiquidView,

        fn find(f: *const Frame) ShownWater {
            var factors = f.looks.water.factors();
            if (factors.reflection <= 0) return .{ .factors = factors, .reflections = null, .liquids = ground_art.liquidsInView(f.props.ground, f.view) };
            const seen = ground_art.waterInView(f.props.ground, f.view);
            if (seen.reflective.count() != 0) return .{ .factors = factors, .reflections = seen, .liquids = .water };
            factors.reflection = 0;
            return .{ .factors = factors, .reflections = null, .liquids = if (seen.levels.count() == 0) .none else .lava_only };
        }
    };

    fn setFoliage(r: *Renderer, g: *const Game, actors: *const art.Actors, outdoors: bool, overcast: f32) void {
        const treads = if (r.scene == null) r.tracks.gather(g, actors) else foliage.Treads{};
        r.set(.breeze, foliage.breeze(outdoors, overcast));
        r.set(.treadCount, treads.list.len);
        r.set(.treadArea, treads.area());
        r.uniforms.putArray(r.surface, .@"treads[0]", shaderPairs(treads.list.constSlice()));
    }

    fn setAtmosphere(r: *Renderer, air: Air, flash: weather.Lightning, rain: Rain, overcast: f32) void {
        r.set(.lightDirection, air.direction);
        r.set(.lightning, rl.Vector4.init(flash.direction.x, flash.direction.y, flash.direction.z, flash.power));
        r.set(.directColor, air.direct);
        r.set(.rain, @as(rl.Vector3, @bitCast(rain)));
        r.set(.overcast, overcast);
        r.set(.ambientColor, air.ambient);
        r.set(.daylight, air.day);
        r.set(.fogColor, air.mist);
    }

    const PlacedLights = struct {
        pickups: std.BoundedArray(rl.Vector4, pickup_light_capacity) = .{},
        pickup_colors: [pickup_light_capacity]wardrobe.ColorLook = undefined,
        crystals: effects_art.ShownCrystals,
        hazard_visibility: hazard_art.Visibility = .{},
        crystal_lights: std.BoundedArray(rl.Vector4, crystal_light_capacity) = .{},
        glows: std.BoundedArray(GlowLight, glow_light_capacity) = .{},
        actor_sway: f32 = 0,
        buds: [bud_light_capacity]?crystalline_bud.Figure = @splat(null),

        fn addBud(lights: *PlacedLights, g: *const Game, pos: V, growth: f32, opacity: f32, fade: ?*const vision.TerrainFade, area: *arena.Arena, looks: *const wardrobe.Looks) void {
            const shown = effects_art.visibleOpacity(g, pos, opacity, fade, area);
            if (shown <= 0) return;
            const pose = crystalline_bud.Pose{ .foot = pos, .growth = growth, .opacity = shown };
            lights.actor_sway = @max(lights.actor_sway, crystalline_bud.reach);
            const look = crystalline_bud.Look.of(looks);
            for (&lights.buds) |*slot| {
                if (slot.* != null) continue;
                slot.* = .{ .pose = pose, .look = look };
                break;
            } else unreachable;
            lights.glows.appendAssumeCapacity(.of(.{
                .at = pose.center(),
                .color = wardrobe.hexOf(look.crystal.apply(wardrobe.hexColor(0x248aff, 255))),
                .power = 9 * crystalline_bud.pulse(g.time),
                .reach = 3.4,
                .halo = 0,
            }, shown));
        }

        fn gather(lights: *PlacedLights, g: *const Game, actors: *const art.Actors, fade: ?*const vision.TerrainFade, looks: *const wardrobe.Looks, area: *arena.Arena, portrait: bool) void {
            lights.* = .{ .crystals = effects_art.shownCrystals(g, fade, area, looks) };
            if (g.fading_bud) |gone| lights.addBud(g, gone.pos, gone.growth, gone.opacity(g.time), fade, area, looks);
            if (g.localBud()) |bud| {
                const growth = bud.growth(g.time);
                lights.addBud(g, bud.pos, growth, growth, fade, area, looks);
            }
            for (g.items.constSlice()) |pickup| if (pickupLight(g, pickup, fade, area)) |light| {
                lights.addPickup(light, area.cuts().colorLook(pickup.fitting, .pickup_glow, looks));
            };
            const chest_glow = wardrobe.ColorLook.of(.pickup_glow, looks.pickup_glow);
            for (g.chests.constSlice()) |*chest| if (chestPickupLight(g, chest, fade, area)) |light| lights.addPickup(light, chest_glow);
            for (lights.crystals.slice()) |*c| {
                if (portrait) {
                    c.glow *= 0.42;
                    for (&c.body.gain) |*gain| gain.* *= 0.84;
                    for (&c.light.gain) |*gain| gain.* *= 0.82;
                }
                const at = c.pose.center;
                lights.crystal_lights.appendAssumeCapacity(rl.Vector4.init(at.x, at.y, at.z, crystal_model.lightPower(c.glow, c.opacity)));
            }
            for (&actors.foes, &actors.visibility, &g.foes) |*maybe, opacity, *source| {
                if (source.kind == .mother_lantern) {
                    const swell = if (source.lantern_motion) |*m| m.rig.swell else 0;
                    const flash = if (swell > 0 and source.hp > 0) calc.ease(swell, 0, 0.25) * (1 - g.traveler.ailments.sightLoss()) else 0;
                    const pose = if (maybe.*) |*actor| actor.pose.mother_lantern else hidden: {
                        if (flash == 0) continue;
                        var pose = source.lanternPose();
                        pose.look = .of(looks, area.cuts(), pose.fitting);
                        break :hidden pose;
                    };
                    for (pose.glows()) |glow| {
                        const shown = if (glow.casts) @max(opacity, flash) else opacity;
                        if (glow.power * shown > 0) lights.glows.appendAssumeCapacity(.of(glow, shown));
                    }
                    continue;
                }
                const foe = if (maybe.*) |*actor| actor.pose else continue;
                if (foe == .corruptor) {
                    const p = foe.corruptor;
                    if (p.power() * opacity > 0) lights.glows.appendAssumeCapacity(.of(.{ .at = p.center(), .power = p.power(), .reach = 4.7, .color = p.bulbs, .halo = 0 }, opacity));
                    continue;
                }
                if (foe == .fire_imp) {
                    const p = foe.fire_imp;
                    const power = p.fireScale() * (1.44 + 1.15 * p.charge() + 0.08 * @sin(p.clock * 6.7));
                    if (power * opacity > 0) lights.glows.appendAssumeCapacity(.of(.{ .at = p.flameCenter(), .power = power, .reach = 2.28 + 0.74 * p.charge(), .color = orb_light, .halo = 0 }, opacity));
                    if (p.jet) |jet| {
                        const strength = 2.5 * calc.ease(jet.length, 0, 1.3) * (1 - jet.spent);
                        for (jet_samples) |t| lights.glows.appendAssumeCapacity(.of(.{ .at = jet.at(std.math.lerp(t, 1, jet.spent) * jet.length), .power = strength, .reach = 2.38, .color = 0xff7421, .halo = 0, .casts = true }, opacity));
                    }
                }
                if (foe == .great_twinned_toad) lights.actor_sway = @max(lights.actor_sway, maybe.*.?.bounds.radius);
                if (foe != .slime or !foe.slime.regal or foe.slime.crown_glow * opacity == 0) continue;
                const at = foe.slime.crownGlowCenter();
                lights.crystal_lights.appendAssumeCapacity(rl.Vector4.init(at.x, at.y, at.z, regal_light_power * opacity * foe.slime.crown_glow));
            }
            lights.hazard_visibility = .prepare(g, fade, area, looks);
            for (actors.fireballs.constSlice()) |fire| {
                const ball = g.fireballs.constSlice()[fire.index];
                lights.glows.appendAssumeCapacity(.of(.{ .at = ball.flight.tip, .power = 3.85 * ball.flare(), .reach = 3.25, .color = orb_light, .halo = 0, .casts = true }, fire.shown));
            }
            const goo = hazard_art.glows(g, &lights.hazard_visibility);
            for (goo.constSlice()) |glow| lights.glows.appendAssumeCapacity(.of(glow, 1));
        }

        fn keepSeen(items: anytype, partner: anytype, view: ground_art.LightView, comptime sees: anytype) usize {
            var kept: usize = 0;
            for (items, 0..) |*item, i| {
                if (!sees(view, item)) continue;
                if (i != kept) {
                    items[kept] = item.*;
                    if (@TypeOf(partner) != void) partner[kept] = partner[i];
                }
                kept += 1;
            }
            return kept;
        }

        fn glowSeen(view: ground_art.LightView, light: *const GlowLight) bool {
            return view.seesSphere(v(light.at.x, light.at.y, light.at.z), @abs(light.tint.w));
        }

        fn pickupSeen(view: ground_art.LightView, light: *const rl.Vector4) bool {
            return view.seesSphere(v(light.x, light.y, light.z), pickup_light_reach);
        }

        fn crystalLightSeen(view: ground_art.LightView, light: *const rl.Vector4) bool {
            return view.seesSphere(v(light.x, light.y, light.z), @max(fire_range, crystal_model.light_reach));
        }

        fn gemSeen(view: ground_art.LightView, gem: *const effects_art.ShownCrystal) bool {
            return view.screen.seesSphere(gem.pose.center, crystal_model.height);
        }

        fn cullGlows(lights: *PlacedLights, view: ground_art.LightView) void {
            lights.glows.len = keepSeen(lights.glows.slice(), {}, view, glowSeen);
        }

        fn cullPickups(lights: *PlacedLights, view: ground_art.LightView) void {
            lights.pickups.len = keepSeen(lights.pickups.slice(), lights.pickup_colors[0..lights.pickups.len], view, pickupSeen);
        }

        fn cullCrystals(lights: *PlacedLights, view: ground_art.LightView) void {
            lights.crystal_lights.len = keepSeen(lights.crystal_lights.slice(), {}, view, crystalLightSeen);
            lights.crystals.len = keepSeen(lights.crystals.slice(), {}, view, gemSeen);
        }

        fn addPickup(lights: *PlacedLights, light: rl.Vector4, color: wardrobe.ColorLook) void {
            lights.pickup_colors[lights.pickups.len] = color;
            lights.pickups.appendAssumeCapacity(light);
        }
    };

    fn setPlacedLights(r: *Renderer, lights: *const PlacedLights, wakes: Wakes) void {
        r.set(.itemCount, lights.pickups.len);
        if (lightBounds(lights.pickups.constSlice(), pickup_light_reach)) |bounds| {
            r.set(.itemBounds, bounds);
            r.uploadMapRow(.pickup_light, lights.pickups.constSlice());
        }
        r.set(.crystalCount, lights.crystal_lights.len);
        r.uploadMapRow(.crystal_light, lights.crystal_lights.constSlice());
        r.set(.glowCount, lights.glows.len);
        if (lightBounds(lights.glows.constSlice(), null)) |bounds| {
            r.set(.glowBounds, bounds);
            r.uploadMapRow(.glow_light, shaderPairs(lights.glows.constSlice()));
        }
        r.set(.wakeCount, wakes.rings.len);
        if (wakes.rings.len > 0) {
            r.set(.wakeBounds, wakes.bounds.rect);
            r.uploadMapRow(.wake, shaderPairs(wakes.rings.constSlice()));
        }
    }

    fn gatherFireflies(r: *Renderer, f: *const Frame, hour: f32, view: ground_art.LightView) firefly.Flies {
        const g = f.g;
        const groups = if (r.scene) |scene| scene.fireflies else f.area.fireflies();
        const observer: ?firefly.Observer = if (r.scene == null and groups.len != 0) .{
            .eye = V.init(g.pos.x, g.vision.eyeHeight(g.pos, f.area), g.pos.z),
            .blindness = g.vision.blindness,
        } else null;
        const fireflies = firefly.gather(groups, observer, g.time, hour, f.area, view);
        r.set(.fireflyCount, fireflies.len);
        if (lightBounds(fireflies.constSlice(), firefly.light_radius)) |bounds| {
            r.set(.fireflyBounds, bounds);
            r.uploadMapRow(.firefly_light, fireflies.constSlice());
        }
        return fireflies;
    }

    fn drawWorld(r: *Renderer, f: *const Frame) void {
        const figure_bounds: ?PixelRect = if (r.figures.hero_bounds) |bounds| blk: {
            if (f.camera.projection == .perspective) break :blk .{ .x = 0, .y = 0, .width = f.width, .height = f.height };
            const projection = OrthoProjection.init(f.view_projection);
            break :blk PixelRect.forExtents(projection.box(bounds), f.width, f.height);
        } else null;
        r.drawFigureMask(figure_bounds);
        r.set(.terrainPass, true);
        r.drawScenery(f.props, f.view, f.actors);
        r.set(.terrainPass, false);
        frame_watch.lap(.world);
        if (r.figures.fish.uploaded != 0) {
            r.set(.solidFoe, true);
            r.set(.submergedFish, true);
            r.drawDithered(&r.figures.fish);
            r.set(.submergedFish, false);
            r.set(.solidFoe, false);
        }
    }

    fn drawWaterPass(r: *Renderer, f: *const Frame, water: *const ShownWater) void {
        r.set(.terrainPass, true);
        gl.rlColorMask(true, true, true, false);
        if (water.liquids != .none) {
            if (water.liquids == .water) r.backdrop.?.capture();
            r.set(.worldFromClip, rl.math.matrixInvert(f.view_projection));
            r.set(.sceneSize, rl.Vector2.init(@floatFromInt(f.width), @floatFromInt(f.height)));
            r.set(.waterLook, @as(rl.Vector4, @bitCast(water.factors)));
            r.set(.reflectionFadeHeight, f.looks.water.fade_height);
            const skybox = f.area.skybox();
            const tint = skyTint(skybox);
            const roof = if (skybox.covered(f.area.underground())) skybox.roof(f.props.ground.highest) else 0;
            r.set(.skyboxLook, rl.Vector4.init(tint.x, tint.y, tint.z, roof));
            r.drawWater(f.props, f.actors, f.view, if (water.reflections) |*seen| seen else null, f.camera, f.view_source, f.width, f.height);
        }
        r.set(.terrainPass, false);
        frame_watch.lap(.water);
    }

    fn drawFigures(r: *Renderer, f: *const Frame, portrait_crystal: rl.Vector4) void {
        r.set(.solidFoe, true);
        if (portrait_crystal.w > 0) r.set(.portraitCrystal, rl.Vector4.init(0, 0, 0, 0));
        r.drawDithered(&r.figures.hero);
        r.drawDithered(&r.buds.mesh);
        if (r.figures.fog_doors.mesh.uploaded != 0) paper.translucentColor(paper.Mesh.draw, .{ &r.figures.fog_doors.mesh, r.surface, r.paper.id });
        if (portrait_crystal.w > 0) r.set(.portraitCrystal, portrait_crystal);
        r.set(.solidFoe, false);
        r.drawDithered(&r.figures.birds.mesh);
        r.drawDithered(&r.figures.rats.mesh);
        r.drawDithered(&r.figures.flyers.mesh);
        effects_art.drawCoals(f.g.time, f.props.braziers, f.screen);
        gl.rlDrawRenderBatchActive();
        frame_watch.lap(.figures);
        r.flamePass(f.g.time, effects_art.drawFlames, .{ f.camera, f.props.braziers, f.screen });
        frame_watch.lap(.fires);
    }

    fn drawGlows(f: *const Frame, lights: *PlacedLights) void {
        const g = f.g;
        if (lights.crystals.len > 0) {
            paper.colorOnly(effects_art.drawCrystalGems, .{ lights.crystals.slice(), f.camera });
            paper.translucentColor(effects_art.drawCrystalMotes, .{ lights.crystals.constSlice(), g.time });
        }
        for (&lights.buds) |*slot| if (slot.*) |*bud| {
            paper.translucentColor(crystalline_bud.Pose.drawGlow, .{ bud.pose, f.camera, g.time, bud.look });
        };
        if (g.fading_bud) |gone| {
            if (gone.recovered and g.time - gone.removed < crystalline_bud.recovery_time) {
                const sight = g.vision.renderOpacity(g.pos, gone.pos, f.fade, f.area);
                if (sight > 0) paper.translucentColor(crystalline_bud.drawRecovery, .{ gone, g.time, g.pos, sight, crystalline_bud.Look.of(f.looks).motes });
            }
        }
        if (lights.pickups.len > 0) {
            paper.translucentColor(effects_art.drawPickupGlows, .{ lights.pickups.constSlice(), lights.pickup_colors[0..lights.pickups.len], g.time });
        }
    }
};

pub fn checkActorFadeDepth(r: *Renderer) !void {
    const side = 96;
    const target = try rl.loadRenderTexture(side, side);
    defer rl.unloadRenderTexture(target);
    var fog = rl.Color.white;
    const mask = try rl.loadTextureFromImage(.{ .data = &fog, .width = 1, .height = 1, .mipmaps = 1, .format = .uncompressed_r8g8b8a8 });
    defer rl.unloadTexture(mask);
    const pigment_alpha = 128;
    const camera = rl.Camera3D{ .position = v(0, 3, 0), .target = v(0, 0, 0), .up = v(0, 0, -1), .fovy = 1, .projection = .orthographic };
    const Scene = struct {
        renderer: *Renderer,
        mask: u32,

        pub fn draw(s: @This()) void {
            const renderer = s.renderer;
            const size = rl.Vector2.init(2, 2);
            rl.beginShaderMode(renderer.surface);
            renderer.bindSceneSamplers();
            render_target.bindUnit(SceneSampler.visionMask.slot(), s.mask);
            renderer.set(.playView, true);
            renderer.set(.terrainPass, false);
            renderer.set(.solidFoe, false);
            renderer.set(.figureMask, false);
            renderer.set(.actorDither, true);
            gl.rlColorMask(false, false, false, true);
            gl.rlDisableColorBlend();
            rl.drawPlane(v(0, 1, 0), size, .init(255, 255, 255, pigment_alpha));
            gl.rlDrawRenderBatchActive();
            gl.rlEnableColorBlend();
            gl.rlColorMask(true, true, true, true);
            renderer.set(.actorDither, false);
            render_target.bindUnit(SceneSampler.visionMask.slot(), renderer.visibility.id);
            rl.endShaderMode();
            rl.drawPlane(v(0, 0, 0), size, .white);
        }
    };
    var samples: [5]usize = undefined;
    for ([_]u8{ 255, 128, 0, 128, 255 }, &samples) |sight, *sample| {
        fog.a = sight;
        rl.updateTexture(mask, &fog);
        const frame = try @import("capture.zig").renderTarget(target, camera, Scene{ .renderer = r, .mask = mask.id });
        defer rl.unloadImage(frame);
        const pixels = try rl.loadImageColors(frame);
        defer rl.unloadImageColors(pixels);
        sample.* = 0;
        for (pixels) |pixel| {
            if (pixel.a != 255) return error.ActorFadeAlphaMismatch;
            sample.* += @intFromBool(pixel.r == 0);
        }
        const expected = calc.fromByte(pigment_alpha) * calc.fromByte(sight);
        const coverage = @as(f32, @floatFromInt(sample.*)) / (side * side);
        if (@abs(coverage - expected) > 0.02) return error.ActorFadeDepthMismatch;
    }
    std.debug.print("Fading actor depth coverage: {any} of {d} pixels\n", .{ samples, side * side });
}

pub fn checkFoeLayers(r: *Renderer, area: *arena.Arena, at: V) !void {
    const side = 256;
    const probe_foes = 3;
    const target = try rl.loadRenderTexture(side, side);
    defer rl.unloadRenderTexture(target);
    {
        const previous = gl.rlGetActiveFramebuffer();
        gl.rlEnableFramebuffer(target.id);
        defer gl.rlEnableFramebuffer(previous);
        try r.prepareLayers(side, side, probe_foes);
        if (gl.rlGetActiveFramebuffer() != target.id) return error.FoeLayersLostFramebuffer;
        const original = r.layers[0].?.target.id;
        var other_source = r.layer_source.?;
        const depth16 = try render_target.DepthFormat.sized(16, 0, false);
        other_source.format = if (std.meta.eql(other_source.format, depth16)) try render_target.DepthFormat.sized(24, 0, false) else depth16;
        var alternate: ?render_target.DepthCopy = null;
        try render_target.DepthCopy.ensure(&alternate, side, side, other_source, .point);
        defer alternate.?.deinit();
        gl.rlEnableFramebuffer(alternate.?.target.id);
        try r.prepareLayers(side, side, probe_foes);
        if (r.layers[0].?.target.id == original or !std.meta.eql(r.layers[0].?.source.format, other_source.format)) return error.FoeLayerDepthMismatch;
        if (gl.rlGetActiveFramebuffer() != alternate.?.target.id) return error.FoeLayersLostFramebuffer;
        gl.rlEnableFramebuffer(target.id);
        try r.prepareLayers(side, side, probe_foes);
    }
    var probe = r.*;
    probe.figures = .{};
    defer probe.figures.deinit();
    // Isolate compositing from lighting changes as casters fade.
    probe.surface = try loadShader(null, render_target.glsl(
        \\in vec2 fragTexCoord;
        \\in vec4 fragColor;
        \\out vec4 finalColor;
        \\uniform sampler2D texture0;
        \\uniform bool premultiply;
        \\void main() {
        \\    finalColor = texture(texture0, fragTexCoord) * fragColor;
        \\    if (premultiply) finalColor.rgb *= finalColor.a;
        \\}
    ), error.FoeLayerProbeShader);
    defer rl.unloadShader(probe.surface);
    probe.uniforms = render_target.locations(Uniform, probe.surface);
    var g = Game.with(.{ .pos = v(at.x, 0, at.z + 2), .time = 1.4 }, area);
    g.clearFoes();
    g.foes[0] = .spawn(.pib, v(at.x - 0.20, 0, at.z + 0.03));
    g.foes[0].flash = 1;
    g.foes[1] = .spawn(.pib, v(at.x + 0.19, 0, at.z));
    g.foes[2] = .spawn(.pib, v(at.x + 0.30, 0, at.z + 0.28));
    g.foes[2].state = .windup;
    g.foes[2].timer = 0.29;
    g.fx.stains[0] = .{ .pos = v(at.x, 0, at.z - 0.4), .size = 0.8, .life = @import("fx.zig").Stain.lifetime / 2 };
    const center = v(at.x, 0.9, at.z);
    const camera = play_camera.at(center, 2.8);
    var actors = art.Actors.init(&g, area);
    try probe.figures.build(&actors, &g);
    const subsets = 1 << probe_foes;
    const mixed = subsets;
    const empty_unobstructed = mixed + 1;
    const full_unobstructed = mixed + 2;
    var frames: [full_unobstructed + 1][]rl.Color = undefined;
    var loaded: usize = 0;
    defer for (frames[0..loaded]) |pixels| rl.unloadImageColors(pixels);
    for (0..frames.len) |i| {
        const mask = if (i == full_unobstructed) subsets - 1 else if (i == empty_unobstructed) 0 else i;
        for (actors.visibility[0..probe_foes], 0..) |*opacity, foe| {
            opacity.* = if (i == mixed) 0.5 else @floatFromInt((mask >> @intCast(foe)) & 1);
        }
        const Scene = struct {
            probe: *Renderer,
            area: *arena.Arena,
            g: *const Game,
            actors: *const art.Actors,
            camera: rl.Camera3D,
            occluder: ?V,
            pub fn draw(s: @This()) void {
                if (s.occluder) |p| rl.drawCube(p, 0.20, 0.85, 0.18, .blue);
                rl.beginShaderMode(s.probe.surface);
                const projection = render_target.activeViewProjection();
                const screen = Renderer.screenRegion(s.camera, projection);
                const faded = FadedFoes.project(s.actors, s.camera, &screen, side, side);
                s.probe.drawFoesAndEffects(s.g, s.actors, s.camera, &faded, .prepare(s.g, s.actors.fade, s.area, &.{}), s.area, &screen);
                gl.rlColorMask(true, true, true, true);
                rl.endShaderMode();
            }
        };
        const occluder = if (i <= mixed) v(at.x + 0.30, 0.66, at.z + 0.50) else null;
        const frame = try @import("capture.zig").renderTarget(target, camera, Scene{ .probe = &probe, .area = area, .g = &g, .actors = &actors, .camera = camera, .occluder = occluder });
        defer rl.unloadImage(frame);
        frames[i] = try rl.loadImageColors(frame);
        loaded += 1;
    }
    // Independent 50% opacities give each opaque subset equal weight.
    var crossing: usize = 0;
    var triple: usize = 0;
    var occluded: usize = 0;
    var max_error: u32 = 0;
    var worst: usize = 0;
    var mismatches: usize = 0;
    for (frames[mixed], 0..) |pixel, i| {
        if (!std.meta.eql(frames[0][i], frames[1][i]) and !std.meta.eql(frames[0][i], frames[2][i])) {
            if (!std.meta.eql(frames[1][i], frames[2][i]) and std.meta.eql(frames[1][i], frames[3][i])) crossing += 1;
            if (!std.meta.eql(frames[0][i], frames[4][i])) triple += 1;
        }
        if (std.meta.eql(frames[0][i], frames[subsets - 1][i]) and
            !std.meta.eql(frames[empty_unobstructed][i], frames[full_unobstructed][i])) occluded += 1;
        inline for (.{ "r", "g", "b" }) |channel| {
            var sum: i32 = 0;
            for (frames[0..subsets]) |reference| sum += @field(reference[i], channel);
            const spread = @abs(subsets * @as(i32, @field(pixel, channel)) - sum);
            if (spread > max_error) {
                max_error = spread;
                worst = i;
            }
            mismatches += @intFromBool(spread > subsets * 2);
        }
    }
    if (mismatches > 0) {
        std.debug.print("Foe blend peak {d}/{d}, pixel ({d}, {d}), {d} channels beyond tolerance\n", .{ max_error, subsets, worst % side, worst / side, mismatches });
        for (frames, 0..) |frame, index| {
            const pixel = frame[worst];
            std.debug.print("frame {d}: RGB ({d}, {d}, {d})\n", .{ index, pixel.r, pixel.g, pixel.b });
        }
        return error.FoeBlendMismatch;
    }
    if (crossing == 0) return error.FoeLayerProbeMissedCrossing;
    if (triple == 0) return error.FoeLayerProbeMissedTripleOverlap;
    if (occluded == 0) return error.FoeLayerProbeMissedOccluder;
    const previous = gl.rlGetActiveFramebuffer();
    gl.rlEnableFramebuffer(target.id);
    defer gl.rlEnableFramebuffer(previous);
    try r.prepareTargets(side, side, 0, true, true);
    const layer = r.layers[0].?.target.id;
    const backdrop = r.backdrop.?.target.id;
    const mirror = r.water_mirror.?.id;
    try r.prepareTargets(side, side, 0, false, false);
    if (r.layers[0].?.target.id != layer or r.backdrop.?.target.id != backdrop or r.water_mirror.?.id != mirror) return error.UnusedTargetsReallocated;
    try r.prepareTargets(side / 2, side / 2, 0, false, false);
    for (r.layers) |slot| if (slot != null) return error.StaleFoeLayer;
    if (r.backdrop != null or r.water_mirror != null) return error.StaleWaterTarget;
    if (gl.rlGetActiveFramebuffer() != target.id) return error.ResizeLostFramebuffer;
}

const pickup_light_capacity = game.item_capacity + game.chest_capacity;
const regal_light_capacity = game.foe_slots;
const crystal_light_capacity = game.crystal_capacity + regal_light_capacity;
// The fading bud and the growing one.
const bud_light_capacity = 2;
const regal_light_power: f32 = 0.55;
const orb_light = 0xffd079;
fn texelStride(comptime T: type) comptime_int {
    return @divExact(@sizeOf(T), @sizeOf(rl.Vector4));
}

fn texelOf(comptime T: type, comptime field: []const u8) comptime_int {
    return @divExact(@offsetOf(T, field), @sizeOf(rl.Vector4));
}

fn shaderPairs(records: anytype) []const rl.Vector4 {
    comptime std.debug.assert(texelStride(std.meta.Elem(@TypeOf(records))) == 2);
    return std.mem.bytesAsSlice(rl.Vector4, std.mem.sliceAsBytes(records));
}

fn lightBounds(lights: anytype, comptime fixed_radius: ?f32) ?rl.Vector4 {
    if (lights.len == 0) return null;
    var bounds = lighting_map.Bounds{};
    for (lights) |light| {
        if (fixed_radius) |r| {
            bounds.include(light.x, light.z, r);
        } else {
            bounds.include(light.at.x, light.at.z, @abs(light.tint.w));
        }
    }
    return bounds.rect;
}

test "the surface shader's uniforms leave room under NVIDIA's constant register limit" {
    const nvidia_constant_registers = 1024;
    try std.testing.expect(render_target.uniformRegisters(surface_fragment) <= nvidia_constant_registers * 3 / 4);
}

test "surface light bounds enclose fixed, shadowed and unshadowed radii in world XZ" {
    const pickups = [_]rl.Vector4{.init(2, 4, -1, 0.5)};
    try std.testing.expect(lightBounds(pickups[0..0], pickup_light_reach) == null);
    const box = lightBounds(&pickups, pickup_light_reach).?;
    try std.testing.expect(box.x <= 2 - pickup_light_reach and box.z >= 2 + pickup_light_reach);
    try std.testing.expect(box.z - box.x < 4);
    const glows = [_]GlowLight{
        .of(.{ .at = v(-4, 1, 1), .reach = 5, .casts = true, .color = 0, .power = 1, .halo = 0 }, 1),
        .of(.{ .at = v(3, 2, -2), .reach = 3, .color = 0, .power = 1, .halo = 0 }, 1),
    };
    const union_box = lightBounds(&glows, null).?;
    try std.testing.expect(union_box.x <= -9 and union_box.y <= -5 and union_box.z >= 6 and union_box.w >= 6);
    try std.testing.expect(union_box.z - union_box.x < 16 and union_box.w - union_box.y < 12);
}

const LocationLights = struct {
    const Header = extern struct { bounds: rl.Vector4, tint: rl.Vector4, shape: rl.Vector4 };
    const stride = texelStride(Header);
    const max_pairs = (world.area_map.max_path_points + 1) / 2;
    data: std.BoundedArray(rl.Vector4, arena.PlacementCap.locations.drawn() * (stride + max_pairs)) = .{},
    count: usize = 0,

    fn width(locations: []const arena.LocationLight) usize {
        var size = locations.len * stride;
        for (locations) |*light| size += (light.path.len + 1) / 2;
        return size;
    }

    fn seesColumn(view: ground_art.LightView, light: *const arena.LocationLight) bool {
        const projection = switch (view.screen.*) {
            .ortho => |*p| p,
            else => return true,
        };
        const half = v(light.half_w + view.sway, 0, light.half_d + view.sway);
        var bounds = projection.box(.{ .min = light.pos.subtract(half), .max = light.pos.add(half) });
        if (projection.matrix.m4 != 0) bounds.rx = std.math.inf(f32);
        if (projection.matrix.m5 != 0) bounds.ry = std.math.inf(f32);
        return bounds.reaches(projection.low, projection.high);
    }

    fn gather(locations: []const arena.LocationLight, hour: f32, view: ground_art.LightView) LocationLights {
        var result = LocationLights{};
        for (locations) |*light| {
            const weight = if (light.night) world.SpawnTime.night.weight(hour) else 1;
            const strength = light.strength * weight;
            if (strength <= 0 or light.half_w <= 0 or light.half_d <= 0) continue;
            if (!seesColumn(view, light)) continue;
            const color = hexRgb(light.tint);
            const rgb = v(color[0], color[1], color[2]);
            const tint = rgb.multiply(rgb).scale(strength);
            const path = light.path.constSlice();
            const header = Header{
                .bounds = .init(light.pos.x, light.pos.z, 1 / light.half_w, 1 / light.half_d),
                .tint = .init(tint.x, tint.y, tint.z, light.fade),
                .shape = .init(light.roundness, @floatFromInt(path.len), if (light.extends_sight) weight else 0, 0),
            };
            result.data.appendSliceAssumeCapacity(std.mem.bytesAsSlice(rl.Vector4, std.mem.asBytes(&header)));
            var i: usize = 0;
            while (i < path.len) : (i += 2) {
                const a = path[i];
                const b = path[if (i + 1 < path.len) i + 1 else 0];
                result.data.appendAssumeCapacity(.init(a[0], a[1], b[0], b[1]));
            }
            result.count += 1;
        }
        return result;
    }
};

test "the Coast toad arena has light rain by day and blue polygon lighting with moonbeams by night" {
    var map = try world.loadBundled(world.intro_map);
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    const pos = for (map.placements.items) |*p| {
        if (p.kind == .great_twinned_toad) break v(p.x, 0, p.z);
    } else return error.NoToad;
    try std.testing.expectEqual(world.LocalWeather.light, area.weatherAt(pos, false));
    try std.testing.expectEqual(world.LocalWeather.moonbeams, area.weatherAt(pos, true));
    const light = for (area.locationLights()) |*l| {
        if (l.night and l.path.len > 0 and world.area_map.Polygon.containsPoints(l.path.constSlice(), .{ (pos.x - l.pos.x) / l.half_w, (pos.z - l.pos.z) / l.half_d })) break l;
    } else return error.MissingArenaLight;
    const pools = [_]arena.LocationLight{light.*};
    const day = LocationLights.gather(&pools, 12, .{});
    const night = LocationLights.gather(&pools, 0, .{});
    try std.testing.expect(day.count == 0 and night.count == 1);
    try std.testing.expectEqual(LocationLights.width(&pools), night.data.len);
    const data = night.data.constSlice();
    try std.testing.expect(data[1].z > data[1].y and data[1].y > data[1].x);
    try std.testing.expectEqual(@as(f32, @floatFromInt(light.path.len)), data[2].y);
    try std.testing.expect(light.extends_sight and data[2].z == 1);
    for (light.path.constSlice(), 0..) |point, i| {
        const pair = data[LocationLights.stride + i / 2];
        try std.testing.expectEqual(point, if (i % 2 == 0) world.area_map.Point{ pair.x, pair.y } else .{ pair.z, pair.w });
    }
}

test "location lights reach tall walls above the viewport floor but skip distant columns" {
    const camera = rl.math.matrixLookAt(v(0, 0, 50), v(0, 0, 0), v(0, 1, 0));
    const clip = rl.math.matrixOrtho(-5, 5, 12, 16, 0.1, 100);
    const screen = grove_mesh.View{ .ortho = .init(rl.math.matrixMultiply(camera, clip)) };
    const view = ground_art.LightView{ .screen = &screen };
    const light = arena.LocationLight.of(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 2, .d = 2 }, .light = 100 }).?;
    var distant = light;
    distant.pos.x = 10;
    try std.testing.expect(view.seesSphere(v(0, 15, 0), 0));
    try std.testing.expect(LocationLights.seesColumn(view, &light));
    try std.testing.expect(!LocationLights.seesColumn(view, &distant));
}

test "location lighting respects the night fade and keeps always-on pools at noon" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 10, .d = 8 } });
    _ = try map.add(.{ .kind = .location, .x = 1, .z = 2, .shape = .{ .w = 10, .d = 8 }, .light = 70, .light_tint = 1, .light_fade = 0, .light_sight = 1 });
    _ = try map.add(.{ .kind = .location, .x = 3, .z = 4, .shape = .{ .w = 10, .d = 8 }, .light = 100, .light_tint = 5, .light_night = 1 });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    const pools = area.locationLights();
    try std.testing.expect(pools.len == 2 and area.braziers().len == 0);
    const day = LocationLights.gather(pools, 12, .{});
    const dusk = LocationLights.gather(pools, 19.175, .{});
    const night = LocationLights.gather(pools, 0, .{});
    try std.testing.expect(day.data.len == 3 and night.data.len == 6);
    try std.testing.expectEqual(rl.Vector4.init(1, 2, 0.2, 0.25), day.data.constSlice()[0]);
    try std.testing.expectEqual(@as(f32, 0.01), day.data.constSlice()[1].w);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), pools[0].sightAt(v(5.975, 0, 2), 1), 0.001);
    try std.testing.expectEqualSlices(rl.Vector4, day.data.constSlice(), night.data.constSlice()[0..3]);
    const moon = night.data.constSlice()[4];
    try std.testing.expect(moon.z > moon.x and day.data.constSlice()[1].x > day.data.constSlice()[1].z);
    try std.testing.expectApproxEqAbs(moon.z * 0.5, dusk.data.constSlice()[4].z, 0.001);
}

const GlowLight = extern struct {
    at: rl.Vector4,
    tint: rl.Vector4,

    const stride = texelStride(GlowLight);

    fn of(glow: mother_lantern.Glow, opacity: f32) GlowLight {
        const color = hexRgb(glow.color);
        return .{
            .at = .init(glow.at.x, glow.at.y, glow.at.z, glow.power * opacity),
            .tint = .init(color[0], color[1], color[2], if (glow.casts) -glow.reach else glow.reach),
        };
    }
};
const jet_samples = [_]f32{ 0.29, 0.78 };
const foe_glow_capacity = game.foe_slots * @as(usize, @max(mother_lantern.glow_count, 1 + jet_samples.len));
const glow_light_capacity = foe_glow_capacity + game.fireball_slots + hazard_art.max_glows + bud_light_capacity;
const pickup_light_reach: f32 = 1.85;
const pickup_light_color = [3]f32{ 0.67, 0.75, 0.84 };

const wake_sheet: f32 = 0.01;
const ripple_ring: f32 = 0.06;
const WakeRing = extern struct {
    x: f32,
    y: f32,
    z: f32,
    bound_sq: f32,
    seed: f32,
    strength: f32,
    footstep: f32,
    radius: f32,

    const stride = texelStride(WakeRing);
    comptime {
        for (.{ "x", "y", "z", "bound_sq" }) |field| {
            if (@offsetOf(WakeRing, field) >= @sizeOf(rl.Vector4)) @compileError("wake bounds must fit in the first texel");
        }
        for (.{ "seed", "strength", "footstep", "radius" }) |field| {
            if (@offsetOf(WakeRing, field) / @sizeOf(rl.Vector4) != 1) @compileError("wake details must fit in the second texel");
        }
    }
};
const Wakes = struct {
    rings: std.BoundedArray(WakeRing, fx.Effects.ripple_capacity) = .{},
    bounds: lighting_map.Bounds = .{},
};

comptime {
    for (.{ "from", "to", "height", "reach", "from_press", "to_press" }, [_]usize{ 0, 2, 4, 5, 6, 7 }) |field, offset| {
        std.debug.assert(@offsetOf(foliage.Tread, field) == offset * @sizeOf(f32));
    }
}
fn lightRowsWidth(glows: usize, locations: []const arena.LocationLight) usize {
    var width: usize = 0;
    for (std.enums.values(MapRow)) |row| width = @max(width, switch (row) {
        .footprint, .span, .axis, .sight_footprint, .sight_axis, .trunk, .brazier => 0,
        .pickup_light => pickup_light_capacity,
        .crystal_light => crystal_light_capacity,
        .firefly_light => firefly.capacity,
        .wake => WakeRing.stride * fx.Effects.ripple_capacity,
        .glow_light => glows * GlowLight.stride,
        .location_light => LocationLights.width(locations),
    });
    return width;
}

fn wakeRings(effects: *const fx.Effects, sight: *const vision.Vision, fade: ?*const vision.TerrainFade) Wakes {
    var wakes: Wakes = .{};
    for (&effects.ripples) |*r| {
        const opacity = r.opacity();
        if (opacity == 0) continue;
        const strength = opacity * sight.groundRenderOpacity(r.pos, fade);
        if (strength == 0) continue;
        const radius = r.radius();
        const bound = radius * (1 + fx.Ripple.lobes[0] + fx.Ripple.lobes[1]) + 3 * ripple_ring;
        wakes.bounds.include(r.pos.x, r.pos.z, bound);
        wakes.rings.appendAssumeCapacity(.{
            .x = r.pos.x,
            .y = r.pos.y,
            .z = r.pos.z,
            .bound_sq = bound * bound,
            .seed = r.seed,
            .radius = radius,
            .strength = strength,
            .footstep = if (r.source == .footstep) 1 else 0,
        });
    }
    return wakes;
}

test "a new map forgets grass tracks even when actors arrive near the old marks" {
    var renderer: Renderer = undefined;
    renderer.tracks = .{};
    const face = rl.Vector3.init(1, 0, 0);
    renderer.tracks.hero.follow(.init(0, 0, 0), face, 5);
    renderer.tracks.foes[0].follow(.init(1, 0, 0), face, 5);
    renderer.resetMapEffects();
    renderer.tracks.hero.follow(.init(1, 0, 0), face, 7);
    try std.testing.expectEqual(@as(usize, 1), renderer.tracks.hero.marks.len);
    try std.testing.expectEqual(@as(usize, 0), renderer.tracks.foes[0].marks.len);
}

test "only wading rings in sight reach the water shader" {
    const area = try arena.testArena();
    defer area.destroy();
    var sight = vision.Vision{};
    defer sight.deinit();
    sight.setPhase(vision.midnight, null);
    sight.reveal(v(0, 0, 0), area);
    var effects = fx.Effects{};
    effects.ripple(v(sight.reach * 0.8, 0, 0), 0.6, .footstep);
    effects.ripple(v(sight.reach + 0.5, 0, 0), 0.6, .bubble);
    try std.testing.expectEqual(@as(usize, 0), wakeRings(&effects, &sight, null).rings.len);
    effects.update(effects.ripples[0].span * 0.3, area);
    const wakes = wakeRings(&effects, &sight, null);
    const rings = wakes.rings.constSlice();
    try std.testing.expectEqual(@as(usize, 1), rings.len);
    const near = effects.ripples[0];
    const seen = sight.groundRenderOpacity(near.pos, null);
    try std.testing.expect(seen > 0 and seen < 1);
    const ring = rings[0];
    try std.testing.expectEqual(near.pos, v(ring.x, ring.y, ring.z));
    try std.testing.expectEqual(near.seed, ring.seed);
    try std.testing.expectEqual(near.radius(), ring.radius);
    try std.testing.expectEqual(near.opacity() * seen, ring.strength);
    try std.testing.expectEqual(@as(f32, 1), ring.footstep);
    try std.testing.expect(wakes.bounds.rect.z < effects.ripples[1].pos.x);
    effects.update(effects.ripples[0].span, area);
    try std.testing.expectEqual(@as(usize, 0), wakeRings(&effects, &sight, null).rings.len);
}

test "wake bounds enclose the full lobe and ring margin on every water sheet" {
    var effects = fx.Effects{};
    effects.ripples[0] = .{ .pos = v(-10, 2, 8), .reach = 0.6, .life = 0.6, .source = .footstep };
    effects.ripples[1] = .{ .pos = v(6, -3, -5), .reach = 2.4, .life = 0.3, .source = .bubble };
    effects.ripples[2] = .{ .pos = v(50, 0, 50), .reach = 1, .life = 0 };
    const wakes = wakeRings(&effects, &.{ .everything = true }, null);
    try std.testing.expectEqual(@as(usize, 2), wakes.rings.len);
    const box = wakes.bounds.rect;
    for (wakes.rings.constSlice()) |ring| {
        const outer = ring.radius + ring.radius * fx.Ripple.lobes[0] + ring.radius * fx.Ripple.lobes[1] + 3 * ripple_ring;
        try std.testing.expectApproxEqAbs(outer, @sqrt(ring.bound_sq), arena.touch_eps);
        try std.testing.expect(box.x <= ring.x - outer and box.z >= ring.x + outer);
        try std.testing.expect(box.y <= ring.z - outer and box.w >= ring.z + outer);
    }
    try std.testing.expect(box.z < 10 and box.w < 10);
}

fn pickupLight(g: *const Game, pickup: loot_model.GroundPickup, fade: ?*const vision.TerrainFade, area: *arena.Arena) ?rl.Vector4 {
    const opacity = effects_art.visibleOpacity(g, pickup.pos, pickup.opacity(g.time), fade, area);
    if (opacity == 0) return null;
    const center = effects_art.crackedFragmentCenter(pickup.pos);
    return rl.Vector4.init(center.x, center.y, center.z, opacity);
}

fn chestPickupLight(g: *const Game, chest: *const loot_model.Chest, fade: ?*const vision.TerrainFade, area: *arena.Arena) ?rl.Vector4 {
    const foot = v(chest.at.x, chest.at.y, chest.at.z);
    const opacity = effects_art.visibleOpacity(g, foot, chest.itemOpacity(g.time), fade, area);
    if (opacity == 0) return null;
    const inner = chest.at.turn.apply(0, -chest_model.half_depth / 3);
    const y = arena.floor_y + foot.y + chest_model.body_height - 0.035;
    return .init(foot.x + inner.x, y, foot.z + inner.y, opacity);
}

test "sword chests use the standard pickup glow through reveal and collection" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    var chest = loot_model.Chest{ .at = arena.chestOf(.{ .kind = .chest, .x = g.pos.x, .z = g.pos.z, .yaw = 90, .loot = .one(.sword) }) };
    try std.testing.expect(chestPickupLight(&g, &chest, null, area) == null);
    chest.opened = g.time;
    g.time += chest_model.open_time * 0.75;
    const reveal = chestPickupLight(&g, &chest, null, area).?;
    try std.testing.expect(reveal.w > 0 and reveal.w < 1);
    var fragment_chest = chest;
    fragment_chest.at.loot = .default;
    try std.testing.expectEqual(reveal, chestPickupLight(&g, &fragment_chest, null, area).?);
    g.time += chest_model.open_time;
    chest.collected = g.time;
    g.time += vision.TerrainFade.seconds / 2;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), chestPickupLight(&g, &chest, null, area).?.w, 0.0001);
    g.time += vision.TerrainFade.seconds;
    try std.testing.expect(chestPickupLight(&g, &chest, null, area) == null);
}

test "bud light follows the growing crystal and fades with sight and recovery" {
    var map = world.World{};
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.vision.setPhase(vision.midnight, null);
    const at = g.pos.add(v(g.vision.reach * 0.75, 0, 0));
    const sight = g.vision.renderOpacity(g.pos, at, null, area);
    try std.testing.expect(sight > 0 and sight < 1);
    const actors = art.Actors.init(&g, area);
    const bud = crystalline_bud.Bud{ .pos = at, .fragments = 10 };
    g.traveler.bud = bud;
    g.time = crystalline_bud.grow_time / 2;
    var lights: Renderer.PlacedLights = undefined;
    lights.gather(&g, &actors, null, &.{}, area, false);
    const pose = lights.buds[0].?.pose;
    const light = lights.glows.constSlice()[0].at;
    try std.testing.expectEqual(pose.center(), v(light.x, light.y, light.z));
    try std.testing.expectApproxEqAbs(sight / 2, pose.opacity, 0.001);
    g.fading_bud = .start(bud, g.time, true);
    g.traveler.bud = null;
    g.time += 0.12;
    lights.gather(&g, &actors, null, &.{}, area, false);
    const dimmed = lights.glows.constSlice()[0].at;
    try std.testing.expectEqual(light.y, dimmed.y);
    try std.testing.expect(dimmed.w > 0 and dimmed.w < light.w);
    g.time += 1;
    lights.gather(&g, &actors, null, &.{}, area, false);
    try std.testing.expect(lights.glows.len == 0);
    for (lights.buds) |slot| try std.testing.expect(slot == null);
}

test "pickup and its ground light share partial sight and collection opacity" {
    var map = world.World{};
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    g.vision.setPhase(vision.midnight, null);
    var pickup = loot_model.GroundPickup{ .pos = g.pos };
    pickup.pos.x += g.vision.reach * 0.75;
    const partial = pickupLight(&g, pickup, null, area).?.w;
    try std.testing.expect(partial > 0 and partial < 1);
    pickup.collected = g.time;
    g.time += vision.TerrainFade.seconds / 2;
    try std.testing.expectApproxEqAbs(partial / 2, pickupLight(&g, pickup, null, area).?.w, 0.0001);
    pickup.pos.x += g.vision.reach;
    try std.testing.expect(pickupLight(&g, pickup, null, area) == null);
}

test "the opaque membrane pass skips hidden, faded, empty and clipped meshes without GL" {
    var r: Renderer = undefined;
    r.figures.membranes = @splat(.{});
    var actors: art.Actors = undefined;
    actors.foes = @splat(null);
    actors.visibility = @splat(0);

    r.drawOpaqueFoeMeshes(&actors, &.{}, &r.figures.membranes, null);

    r.figures.membranes[0].uploaded = 3;
    r.figures.membranes[1].uploaded = 3;
    r.figures.membranes[3].uploaded = 3;
    actors.foes[1] = .at(.{ .slime = .{ .pos = v(0, 0, 0), .face = v(0, 0, 1) } });
    actors.foes[2] = actors.foes[1];
    actors.foes[3] = .at(.{ .slime = .{ .pos = v(100, 0, 0), .face = v(0, 0, 1) } });
    actors.visibility[1] = 0.5;
    actors.visibility[2] = 1;
    actors.visibility[3] = 1;
    const projection = OrthoProjection.init(rl.math.matrixOrtho(-5, 5, -5, 5, -5, 5));
    const region = grove_mesh.View{ .ortho = projection };
    try std.testing.expect(effects_art.reachesRegion(&region, actors.foes[1].?.bounds));
    try std.testing.expect(!effects_art.reachesRegion(&region, actors.foes[3].?.bounds));
    const visible = &[_]usize{ 1, 2, 3 };
    r.drawOpaqueFoeMeshes(&actors, visible, &r.figures.membranes, &region);
    const portrait = grove_mesh.View{ .perspective = .init(rl.math.matrixPerspective(std.math.pi / 2.0, 1, 0.1, 100)) };
    try std.testing.expect(!effects_art.reachesRegion(&portrait, actors.foes[3].?.bounds));
    r.drawOpaqueFoeMeshes(&actors, visible, &r.figures.membranes, &portrait);
}

test "shadow maps follow weapon poses and light direction independently of cosmetic effects" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    for (&g.foes) |*f| f.hp = 0;
    g.foes[0] = .spawn(.pib, v(-3.5, 0, -0.8));
    var actors = art.Actors.init(&g, area);
    const sun = environment(vision.noon).direction;
    const target = sunTarget(sun, g.pos);
    var r: Renderer = undefined;
    r.scene = null;
    r.previous_actors = null;
    r.previous_light = sun;
    r.static_target = target;
    try std.testing.expect(r.shadowChanges(&actors, sun, target).lamp);
    var previous = actors;
    r.previous_actors = &previous;
    g.feel.shake = 1;
    g.feel.flash = 0.4;
    g.hazards.pool(g.pos, 1, .{});
    g.hazards.puddles.slice()[0].age = 1;
    actors = art.Actors.init(&g, area);
    try std.testing.expect(!r.shadowChanges(&actors, sun, target).sun);
    g.time += 1;
    actors = art.Actors.init(&g, area);
    const idle = r.shadowChanges(&actors, sun, target);
    try std.testing.expect(idle.sun and idle.lamp);
    previous = actors;
    const panned = r.shadowChanges(&actors, sun, v(target.x + 2, target.y, target.z));
    try std.testing.expect(panned.static_sun and panned.sun and !panned.lamp);
    r.scene = .{ .props = stone_art.Props.loaded(area), .moved = true };
    const edit = r.shadowChanges(&actors, sun, target);
    try std.testing.expect(edit.sun and edit.lamp);
    r.scene = null;
    const new_sun = r.shadowChanges(&actors, environment(vision.midnight).direction, target);
    try std.testing.expect(new_sun.sun and !new_sun.lamp);
    g.pos.x += 0.01;
    actors = art.Actors.init(&g, area);
    try std.testing.expect(r.shadowChanges(&actors, sun, target).lamp);
    g.foes[0].state = .windup;
    g.foes[0].timer = 0.4;
    previous = art.Actors.init(&g, area);
    g.foes[0].timer -= 0.02;
    actors = art.Actors.init(&g, area);
    const tell = r.shadowChanges(&actors, sun, target);
    try std.testing.expect(tell.sun and tell.lamp);
    previous = actors;
    g.foes[0].hp = 0;
    actors = art.Actors.init(&g, area);
    try std.testing.expect(r.shadowChanges(&actors, sun, target).lamp);

    var gate = arena.gateOf(.{ .kind = .iron_gate, .x = 0, .z = 1 });
    actors.prepare(&g, null, .{ .bridges = &.{}, .gates = &.{gate} }, area);
    previous = actors;
    gate.x += 1;
    actors.prepare(&g, null, .{ .bridges = &.{}, .gates = &.{gate} }, area);
    const gate_move = r.shadowChanges(&actors, sun, target);
    try std.testing.expect(gate_move.sun and gate_move.lamp and !gate_move.static_sun);
}

test "each frame prepares its actors outside the frame the shadow cache holds" {
    const frames = try std.testing.allocator.create([3]art.Actors);
    defer std.testing.allocator.destroy(frames);
    var r: Renderer = undefined;
    r.actor_frames = frames[0..2];
    r.previous_actors = null;
    try std.testing.expectEqual(&frames[0], r.nextActors());
    for (0..4) |_| {
        const next = r.nextActors();
        if (r.previous_actors) |previous| try std.testing.expect(next != previous);
        r.previous_actors = next;
        try std.testing.expect(r.nextActors() != next);
    }
    r.previous_actors = &frames[2];
    try std.testing.expectEqual(&frames[0], r.nextActors());
    r.dropCachedShadows();
    try std.testing.expectEqual(&frames[0], r.nextActors());
}

test "day and night wrap at dawn and the horizon handoff fades the directional source" {
    const day = environment(vision.noon);
    const night = environment(vision.midnight);
    try std.testing.expect(day.direct.x > night.direct.x and day.ambient.x > night.ambient.x);
    try std.testing.expect(day.direction.y > 0 and night.direction.y > 0);
    try std.testing.expect(environment(0).direct.x == 0);
    try std.testing.expectApproxEqAbs(environment(0).mist.y, environment(1).mist.y, 0.0001);
}

test "horizon mist shifts from amber at sunrise to violet at sunset" {
    const sunrise = environment(0).mist;
    const sunset = environment(0.5).mist;
    try std.testing.expect(sunrise.x > sunrise.y and sunrise.y > sunrise.z);
    try std.testing.expect(sunset.z > sunset.x and sunset.x > sunset.y);
}

test "each lantern atlas view maps receiver distance to the depth used for comparison" {
    const projection = lampProjection();
    const center = v(3.1, 1.26, -2.7);
    for (cube_faces) |face| {
        const view = rl.math.matrixLookAt(center, rl.math.vector3Add(center, face.direction), face.up);
        const vp = rl.math.matrixMultiply(view, projection);
        for ([_]f32{ 0.26, 1.0, 7.5 }) |distance| {
            const p = paper.along(center, face.direction, distance);
            const clip = rl.math.quaternionTransform(.{ .x = p.x, .y = p.y, .z = p.z, .w = 1.0 }, vp);
            try std.testing.expectApproxEqAbs(@as(f32, 0), clip.x / clip.w, 0.00001);
            try std.testing.expectApproxEqAbs(@as(f32, 0), clip.y / clip.w, 0.00001);
            const depth = lamp_far / (lamp_far - lamp_near) * (1.0 - lamp_near / distance);
            try std.testing.expectApproxEqAbs(depth, 0.5 * (clip.z / clip.w + 1), 0.00001);
        }
    }
}

test "portrait lights retain edge spill and reflected sources but skip lights behind the camera" {
    const screen = grove_mesh.View{ .perspective = .init(rl.math.matrixPerspective(std.math.pi / 2.0, 1, 0.1, 100)) };
    var water = ground_art.VisibleWater{};
    water.reflective.set(0);
    const view = ground_art.LightView{ .screen = &screen, .reflections = &water };
    const reflected = v(0, 2 * ground_art.waterHeight(0), -3);
    try std.testing.expect(!screen.seesSphere(reflected, pickup_light_reach));
    try std.testing.expect(view.seesSphere(reflected, pickup_light_reach));
    try std.testing.expect(view.seesSphere(v(4, 0, -3), pickup_light_reach));
    try std.testing.expect(!view.seesSphere(v(0, 0, 5), pickup_light_reach));
}

test "light culling covers displaced receivers and excludes distant lights" {
    const screen = grove_mesh.View{ .ortho = .init(rl.math.matrixOrtho(-5, 5, -5, 5, -5, 5)) };
    var view = ground_art.LightView{ .screen = &screen };
    const point = v(5.2 + pickup_light_reach, 0, 0);
    try std.testing.expect(!view.seesSphere(point, pickup_light_reach));
    view.sway = 0.3;
    try std.testing.expect(view.seesSphere(point, pickup_light_reach));
    try std.testing.expect(!view.seesSphere(v(55, 0, 0), 1));
}

test "glow culling keeps signed reaches, swaying edges and reflected light in order" {
    const screen = grove_mesh.View{ .ortho = .init(rl.math.matrixOrtho(-5, 5, -5, 5, -5, 5)) };
    var lights = Renderer.PlacedLights{ .crystals = .{} };
    const far = GlowLight{ .at = .init(12, 0, 0, 1), .tint = .init(1, 0, 0, 1) };
    const edge = GlowLight{ .at = .init(6.5, 0, 0, 1), .tint = .init(0, 1, 0, -1) };
    const mirror = GlowLight{ .at = .init(0, 2 * ground_art.waterHeight(0), 0, 1), .tint = .init(0, 0, 1, 1) };
    lights.glows.appendSliceAssumeCapacity(&.{ far, edge, far, mirror });
    var water = ground_art.VisibleWater{};
    water.reflective.set(0);
    lights.cullGlows(.{ .screen = &screen, .reflections = &water, .sway = 0.6 });
    try std.testing.expectEqualSlices(GlowLight, &.{ edge, mirror }, lights.glows.constSlice());
    lights.cullGlows(.{ .screen = &screen });
    try std.testing.expectEqual(@as(usize, 0), lights.glows.len);
}

test "editor pickup culling keeps light spill, mirror coverage and the matching colors" {
    const screen = grove_mesh.View{ .ortho = .init(rl.math.matrixOrtho(-5, 5, -5, 5, -5, 5)) };
    var lights = Renderer.PlacedLights{ .crystals = .{} };
    var dye = (wardrobe.Looks{}).pickup_glow;
    const first = wardrobe.ColorLook.of(.pickup_glow, dye);
    dye.red = 7;
    const second = wardrobe.ColorLook.of(.pickup_glow, dye);
    lights.addPickup(.init(12, 0, 0, 1), first);
    lights.addPickup(.init(6, 0, 0, 1), second);
    lights.addPickup(.init(0, 2 * ground_art.waterHeight(0), 0, 1), first);
    var water = ground_art.VisibleWater{};
    water.reflective.set(0);
    lights.cullPickups(.{ .screen = &screen, .reflections = &water });
    try std.testing.expectEqual(@as(usize, 2), lights.pickups.len);
    try std.testing.expectEqual(second, lights.pickup_colors[0]);
    try std.testing.expectEqual(first, lights.pickup_colors[1]);
    lights.cullPickups(.{ .screen = &screen });
    try std.testing.expectEqual(@as(usize, 1), lights.pickups.len);
}

test "editor crystals keep light spill, reflections and nearby crowns independently of their gems" {
    const area = try arena.Arena.loaded(&.{});
    defer area.destroy();
    var g = Game{};
    defer g.deinit();
    g.vision.everything = true;
    g.crystals.appendAssumeCapacity(.{ .at = .{ .x = 40, .z = 0 } });
    g.crystals.appendAssumeCapacity(.{ .at = .{ .x = 14, .z = 0 }, .glow = 1 });
    g.crystals.appendAssumeCapacity(.{ .at = .{ .x = 0, .z = 0, .y = 12 } });
    g.crystals.appendAssumeCapacity(.{ .at = .{ .x = 3, .z = 0 } });
    g.foes[0] = .spawn(.regal_slime, v(-40, 0, 0));
    g.foes[1] = .spawn(.regal_slime, v(-11, 0, 0));
    for (g.foes[0..2]) |*foe| foe.heal_glow = 1;
    const actors = art.Actors.init(&g, area);
    var lights: Renderer.PlacedLights = undefined;
    lights.gather(&g, &actors, null, &.{}, area, false);
    const all = lights.crystal_lights.constSlice();
    try std.testing.expectEqual(@as(usize, 6), all.len);
    for (all) |light| try std.testing.expect(light.w > 0 and light.w <= 1);
    const kept = [_]rl.Vector4{ all[1], all[2], all[3], all[5] };
    const screen = grove_mesh.View{ .ortho = .init(rl.math.matrixOrtho(-5, 5, -16, 3, -16, 16)) };
    var water = ground_art.VisibleWater{};
    water.reflective.set(ground_art.waterPlane(0, true));
    lights.cullCrystals(.{ .screen = &screen, .reflections = &water });
    try std.testing.expectEqualSlices(rl.Vector4, &kept, lights.crystal_lights.constSlice());
    try std.testing.expectEqual(@as(usize, 1), lights.crystals.len);
    try std.testing.expectEqual(@as(f32, 3), lights.crystals.constSlice()[0].pose.center.x);
    lights.cullCrystals(.{ .screen = &screen });
    try std.testing.expectEqualSlices(rl.Vector4, &.{ kept[0], kept[2], kept[3] }, lights.crystal_lights.constSlice());
}

test "Mother Lantern casts flash shadows from behind cover without revealing her body" {
    var map = try world.parse(
        \\version: 5
        \\floor: 36 36
        \\start: 0 10
        \\at: mother_lantern 0 0
        \\at: boulder 0 5 0 1.2
    );
    defer map.deinit();
    const area = try @import("game_fixture.zig").loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.vision.setPhase(vision.midnight, null);
    const f = &g.foes[0];
    try std.testing.expectEqual(@as(f32, 0), g.beacon(f, area));
    f.windUpMove(mother_lantern.Move, .flash);
    var peak: f32 = 0;
    var previous: f32 = 0;
    var fading = false;
    for (0..game.ticksOf(f.attack().tell + 1)) |_| {
        g.advanceFoe(f, area);
        const actors = art.Actors.init(&g, area);
        try std.testing.expect(actors.foes[0] == null);
        var lights: Renderer.PlacedLights = undefined;
        lights.gather(&g, &actors, null, &.{}, area, false);
        var power: f32 = 0;
        for (lights.glows.constSlice()) |glow| {
            try std.testing.expect(glow.tint.w < 0);
            power += glow.at.w;
        }
        if (power > 0 and power < previous) fading = true;
        peak = @max(peak, power);
        previous = power;
    }
    try std.testing.expect(peak > 180 and fading);
    try std.testing.expectEqual(@as(f32, 0), previous);
    try std.testing.expect(!g.traveler.ailments.blinded.active());
}

test "corruptor bulb light follows the body through both directions of sight fade" {
    const area = try arena.Arena.loaded(&.{});
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const foe = &g.foes[0];
    foe.* = .spawn(.corruptor, v(0, 0, -2));
    foe.windUp(0);
    foe.setWindupProgress(1);
    var fade = vision.TerrainFade{};
    defer fade.deinit();
    var actors: art.Actors = undefined;
    var lights: Renderer.PlacedLights = undefined;
    const peak = @import("corruptor.zig").Pose.of(foe, 0, false).power();
    for ([_]f32{ 0, 0.5, 1, 0.5, 0 }, 0..) |shown, i| {
        g.vision.fillRows(0, vision.side, if (i == 1 or i == 2) .white else .blank);
        _ = fade.update(&g.vision, @as(f32, @floatFromInt(i)) * vision.TerrainFade.seconds * 0.5, 1);
        actors.prepare(&g, &fade, null, area);
        lights.gather(&g, &actors, &fade, &.{}, area, false);
        try std.testing.expectApproxEqAbs(shown, actors.visibility[0], 0.005);
        if (shown == 0) {
            try std.testing.expect(actors.foes[0] == null and lights.glows.len == 0);
        } else {
            try std.testing.expectEqual(1, lights.glows.len);
            try std.testing.expectApproxEqAbs(shown * peak, lights.glows.constSlice()[0].at.w, 0.025);
        }
    }
}

test "fireballs and their lights share visibility from launch to full capacity" {
    var map = world.World{};
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.vision.revealAll();
    const at = g.pos.add(v(0, 1, 0));
    const dir = v(0, 0, 1);
    try g.fireballs.append(.{ .flight = .{ .tip = at, .dir = dir } });
    try g.fireballs.append(.{ .flight = .{ .tip = at, .dir = dir, .distance = 0.15 } });
    const actors = art.Actors.init(&g, area);
    var lights: Renderer.PlacedLights = undefined;
    lights.gather(&g, &actors, null, &.{}, area, false);
    try std.testing.expectEqual(1, actors.fireballs.len);
    try std.testing.expectEqual(1, lights.glows.len);
    const fire = actors.fireballs.constSlice()[0];
    try std.testing.expectEqual(1, fire.index);
    try std.testing.expect(fire.shown > 0 and fire.shown < 1);
    const dim = lights.glows.constSlice()[0].at.w;

    g.fireballs.len = 0;
    while (g.fireballs.len < game.fireball_slots) try g.fireballs.append(.{ .flight = .{ .tip = at, .dir = dir, .distance = 1 } });
    const full = art.Actors.init(&g, area);
    try std.testing.expect(actors.sameCasters(&full));
    lights.gather(&g, &full, null, &.{}, area, false);
    try std.testing.expectEqual(game.fireball_slots, full.fireballs.len);
    try std.testing.expectEqual(game.fireball_slots, lights.glows.len);
    try std.testing.expect(dim > 0 and dim < lights.glows.constSlice()[0].at.w);
}

test "crowded scenes keep every crown and lantern light in the map texture" {
    var map = world.World{};
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.vision.revealAll();
    const count = arena.max_spawns / 2;
    for (g.foes[0..count]) |*foe| {
        foe.* = .spawn(.regal_slime, g.pos);
        foe.heal_glow = 1;
    }
    for (g.foes[count..][0..count]) |*foe| {
        foe.* = .spawn(.mother_lantern, g.pos);
        foe.lantern_motion = .init(foe);
    }
    const actors = art.Actors.init(&g, area);
    var lights: Renderer.PlacedLights = undefined;
    lights.gather(&g, &actors, null, &.{}, area, false);
    try std.testing.expectEqual(count, lights.crystal_lights.len);
    const width = lights.glows.len * GlowLight.stride;
    try std.testing.expect(width > lighting_map.min_map_width);
    const data = try lighting_map.mapTexelsForLights(std.testing.allocator, area, &.{}, .play, width);
    defer std.testing.allocator.free(data.texels);
    try std.testing.expect(data.width >= width);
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
    var r: Renderer = undefined;
    r.map_data = std.mem.zeroes(rl.Texture2D);
    r.map_packing = .editor;
    const before = area.sightRevision();
    r.map_revision = before;
    map.get(tree).?.x += 0.5;
    try std.testing.expect(try area.refreshEditorLayout(&map, .sync));
    r.keepMapUpload(before, area.sightRevision());
    try std.testing.expect(r.mapIsCurrent(area.sightRevision(), .editor));
    try std.testing.expect(!r.mapIsCurrent(area.sightRevision(), .play));

    const play_data = try mapTexels(std.testing.allocator, area, &fires, .play);
    defer std.testing.allocator.free(play_data.texels);
    try std.testing.expect(area.trunks_ready);
    try std.testing.expect(play_data.counts.groundBlockCount > 0 and play_data.counts.trunkCount > 0);
    for ([_]MapRow{ .footprint, .span, .axis, .brazier }) |row| {
        const width = @min(editor_data.width, play_data.width);
        try std.testing.expectEqualSlices([4]f32, mapRow(play_data.texels, play_data.width, row)[0..width], mapRow(editor_data.texels, editor_data.width, row)[0..width]);
    }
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
    const kinds = [_]world.Kind{ .brazier, .standing_torch };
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
            if (dx * dx + dz * dz >= lighting_map.fire_bin_reach * lighting_map.fire_bin_reach) continue;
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

test "the map texture cache distinguishes arenas and changed trunk recipes" {
    const first = try arena.Arena.create();
    defer first.destroy();
    const second = try arena.Arena.create();
    defer second.destroy();
    try first.loadEditor(&.{});
    try second.loadEditor(&.{});
    try std.testing.expectEqual(first.version(), second.version());
    var r: Renderer = undefined;
    r.map_data = std.mem.zeroes(rl.Texture2D);
    r.map_packing = .play;
    for ([_]*arena.Arena{ first, second }) |cached| {
        r.map_revision = cached.sightRevision();
        try std.testing.expect(r.mapIsCurrent(cached.sightRevision(), .play));
        try std.testing.expect(!r.mapIsCurrent(cached.sightRevision(), .editor));
        const other = if (cached == first) second else first;
        try std.testing.expect(!r.mapIsCurrent(other.sightRevision(), .play));
    }
    second.applyTrunks(.{ .tree = .{ .seed_variation = 19 } });
    try std.testing.expect(!r.mapIsCurrent(second.sightRevision(), .play));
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
    var r: Renderer = undefined;
    r.map_data = std.mem.zeroes(rl.Texture2D);
    const before = area.sightRevision();
    r.map_revision = before;
    r.map_packing = .editor;
    const old = try mapTexels(std.testing.allocator, area, &.{}, .editor);
    defer std.testing.allocator.free(old.texels);
    const loaded_layout = area.loaded_layout;
    map.get(tree).?.x += 0.5;
    try std.testing.expect(try area.refreshEditorLayout(&map, .sync));
    try std.testing.expect(area.loaded_layout != loaded_layout);
    try std.testing.expect(!before.eql(area.sightRevision()));
    r.keepMapUpload(before, area.sightRevision());
    try std.testing.expect(r.mapIsCurrent(area.sightRevision(), .editor));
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
    r.keepMapUpload(before_sculpt, area.sightRevision());
    try std.testing.expect(r.mapIsCurrent(area.sightRevision(), .editor));
    const sculpted_texels = try mapTexels(std.testing.allocator, area, &.{}, .editor);
    defer std.testing.allocator.free(sculpted_texels.texels);
    try std.testing.expectEqual(old.counts, sculpted_texels.counts);
    try std.testing.expectEqualSlices([4]f32, old.texels, sculpted_texels.texels);

    map.get(pier).?.z += 1;
    try std.testing.expect(!try area.refreshEditorLayout(&map, .sync));
    try std.testing.expect(!r.mapIsCurrent(area.sightRevision(), .editor));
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
    const west = world.boundedName("west");
    const east = world.boundedName("east");
    const west_id = try map.add(.{ .kind = .location, .x = -4, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = west });
    const east_id = try map.add(.{ .kind = .location, .x = 4, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = east });
    _ = try map.add(.{ .kind = .boulder, .x = -2, .z = 0, .location_name = west });
    _ = try map.add(.{ .kind = .boulder, .x = 2, .z = 0, .location_name = east });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    const serial = area.groundMap().serial;

    try std.testing.expect(area.startBoulders(west_id));
    _ = area.advanceBoulders(null, arena.DropBoulder.fall_time);
    var r: Renderer = undefined;
    r.map_data = std.mem.zeroes(rl.Texture2D);
    r.map_packing = .play;
    r.map_revision = area.sightRevision();
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    try std.testing.expectEqual(@as(f32, -2), area.sightBlocksAt(lighting_map.flat_sight_eye, .observer)[0].x);

    area.resetBoulders();
    try std.testing.expect(area.startBoulders(east_id));
    _ = area.advanceBoulders(null, arena.DropBoulder.fall_time);
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    try std.testing.expectEqual(serial, area.groundMap().serial);
    try std.testing.expectEqual(@as(f32, 2), area.sightBlocksAt(lighting_map.flat_sight_eye, .observer)[0].x);
    try std.testing.expect(!r.mapIsCurrent(area.sightRevision(), .play));
}

test "map light texels follow a moved editor fixture and the extra ghost, then return to play" {
    var w = world.World{};
    defer w.deinit();
    const original = world.Placement{ .kind = .brazier, .x = 1, .z = 3 };
    _ = try w.add(original);
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadEditor(&w);
    var r: Renderer = undefined;
    r.scene = null;
    const play = fireRow(r.props(area).braziers);
    var live: [arena.max_drawn_braziers]arena.Brazier = @splat(arena.brazierOf(original));
    live[0].pos.x += 2;
    live[live.len - 1] = arena.brazierOf(.{ .kind = .wall_torch, .x = -4, .z = 3, .lift = 1 });
    var props = stone_art.Props.loaded(area);
    props.braziers = &live;
    r.scene = .{ .props = props };
    const editor_fires = fireRow(r.props(area).braziers);
    const data = try mapTexels(std.testing.allocator, area, &editor_fires, .editor);
    defer std.testing.allocator.free(data.texels);
    const row = mapRow(data.texels, data.width, .brazier);
    try std.testing.expectEqual(play.get(0)[0] + 2, row[0][0]);
    const ghost = live[live.len - 1].pos;
    try std.testing.expectEqual([4]f32{ ghost.x, ghost.y, ghost.z, live[live.len - 1].fire().light }, row[live.len - 1]);
    const ghost_tile = binnedAt(data.texels, data.width, .fires, binTile(ghost.x), binTile(ghost.z));
    try std.testing.expect(std.mem.indexOfScalar(f32, ghost_tile, @floatFromInt(live.len - 1)) != null);
    r.scene = null;
    try std.testing.expectEqualSlices([4]f32, play.constSlice(), fireRow(r.props(area).braziers).constSlice());
}
