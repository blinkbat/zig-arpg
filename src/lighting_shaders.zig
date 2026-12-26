const std = @import("std");
const rl = @import("raylib");
const lighting = @import("lighting.zig");
const lighting_model = @import("lighting_model.zig");
const lighting_lights = @import("lighting_lights.zig");
const lighting_map = @import("lighting_map.zig");
const weather = @import("weather.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const crystal_model = @import("crystal.zig");
const firefly = @import("firefly.zig");
const fx = @import("fx.zig");
const ground_art = @import("ground_art.zig");
const grove_mesh = @import("grove.zig");
const foe_layers = @import("foe_layers.zig");
const paper = @import("paper.zig");
const render_target = @import("render_target.zig");
const stone_art = @import("stone_art.zig");
const vision = @import("vision.zig");
const wardrobe = @import("wardrobe.zig");

const BinTable = lighting_map.BinTable;
const CoverTexel = lighting_map.CoverTexel;
const GroundPlane = lighting_map.GroundPlane;
const MapRow = lighting_map.MapRow;
const Rain = weather.Weather.Landing;
const ShapeTexel = lighting_map.ShapeTexel;
const V = rl.Vector3;
const atlas_columns = lighting.atlas_columns;
const bin_tiles = lighting_map.bin_tiles;
const fire_range = lighting_map.fire_range;
const hexRgb = lighting_lights.hexRgb;
const lamp_far = lighting_model.lamp_far;
const lamp_near = lighting_model.lamp_near;
const max_layers = foe_layers.max_layers;
const mirror_warp_pixels = lighting.mirror_warp_pixels;
const sun_extent = lighting_model.sun_extent;
const sun_far = lighting_model.sun_far;
const sun_near = lighting_model.sun_near;
const portrait_margin: f32 = 0.12;
const terrain = arena.terrain;
const waterfall = @import("waterfall.zig");
const Jet = @import("fire_imp.zig").Jet;
pub const material_glsl = wardrobe.material_glsl ++
    render_target.glslEnum(wardrobe.FlameMode, "flame") ++
    "const float jetStartRadius = " ++ render_target.glslFloat(Jet.radius(0)) ++
    ", jetSpread = " ++ render_target.glslFloat(Jet.spread) ++ ";\n" ++
    @embedFile("flame.glsl");

const texelChannel = render_target.floatChannel;
const v = V.init;

pub const cube_faces = [_]struct { direction: V, up: V }{
    .{ .direction = v(1, 0, 0), .up = v(0, -1, 0) },
    .{ .direction = v(-1, 0, 0), .up = v(0, -1, 0) },
    .{ .direction = v(0, 1, 0), .up = v(0, 0, 1) },
    .{ .direction = v(0, -1, 0), .up = v(0, 0, -1) },
    .{ .direction = v(0, 0, 1), .up = v(0, -1, 0) },
    .{ .direction = v(0, 0, -1), .up = v(0, -1, 0) },
};

pub const atlas_rows = std.math.divCeil(usize, cube_faces.len, atlas_columns) catch unreachable;

// Shader face selection uses axis and sign. Camera X = direction × up.
pub const cube_glsl = blk: {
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
        rights[i] = render_target.glslVec([_]f32{ d.y * u.z - d.z * u.y, d.z * u.x - d.x * u.z, d.x * u.y - d.y * u.x });
        ups[i] = render_target.glslVec([_]f32{ u.x, u.y, u.z });
    }
    const size = fmt("{d}", .{cube_faces.len});
    const right_list = rights;
    const up_list = ups;
    break :blk render_target.glslArray("vec3", "faceRight", size, &right_list) ++ render_target.glslArray("vec3", "faceUp", size, &up_list) ++
        fmt("const ivec3 positiveFace = ivec3({d}, {d}, {d}), negativeFace = ivec3({d}, {d}, {d});\n", .{ faces[1][0], faces[1][1], faces[1][2], faces[0][0], faces[0][1], faces[0][2] });
};

// GLSL 330 requires constant indices when accessing sampler arrays.
pub const layer_fragment = blk: {
    const fmt = std.fmt.comptimePrint;
    var samples: []const u8 = "";
    for (0..max_layers) |i| samples = samples ++ fmt("readLayer({0d}, colors[{0d}], depths[{0d}]);\n", .{i});
    break :blk render_target.glsl(fmt("#define MAX_LAYERS {d}\n", .{max_layers}) ++
        @embedFile("foe_layer.frag") ++ "\nvoid main() {\n" ++ samples ++ "writeRank();\n}\n");
};

pub const surface_fragment = blk: {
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
        std.fmt.comptimePrint("const float sightSourceRadius = {d}, groundFeather = {d}, featherRatio = {d}, featherCap = {d}, dayReach = {d}, lanternReach = {d}, blindReach = {d}, fireReach = {d}, dimmestFire = {d}, falloffFraction = {d}, murkReach = {d};\n", .{
            arena.visibility.sight_source_radius, arena.visibility.ground_feather, arena.visibility.feather_ratio, arena.visibility.feather_cap, vision.day_radius, vision.lantern_radius, vision.blind_radius, vision.fire_reach, arena.Brazier.dimmest_light, vision.falloff_fraction, vision.murk_reach,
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
        \\const vec2 crystalBlocker = {s};
        \\const float fireflyReach = {d}, fireflyPower = {d};
        \\const vec3 fireflyColor = {s};
        \\const int wakeStride = {d};
        \\const int glowStride = {d}, glowSource = {d}, glowTint = {d};
        \\const float wakeSheet = {d}, rippleRing = {d};
        \\const vec2 wakeLobes = {s};
        \\const float sunDepthSpan = {d}, sunExtent = {d}, fireRange = {d}, visionSpan = {d};
        \\const vec2 lanternClip = {s};
        \\
    , .{
        @intFromEnum(MapRow.pickup_light),                @intFromEnum(MapRow.crystal_light),                                                                                    @intFromEnum(MapRow.firefly_light),                                       @intFromEnum(MapRow.glow_light),                                        @intFromEnum(MapRow.wake),
        @intFromEnum(MapRow.location_light),              lighting_lights.LocationLights.stride,                                                                                 lighting_lights.texelOf(lighting_lights.LocationLights.Header, "bounds"), lighting_lights.texelOf(lighting_lights.LocationLights.Header, "tint"), lighting_lights.texelOf(lighting_lights.LocationLights.Header, "shape"),
        lighting_lights.pickup_light_reach,               render_target.glslVec(lighting_lights.pickup_light_color),                                                             crystal_model.light_reach,                                                crystal_model.idle_light,                                               crystal_model.light_power,
        render_target.glslVec(crystal_model.light_color), render_target.glslVec([_]f32{ crystal_model.cluster_half + portrait_margin, crystal_model.height + portrait_margin }), firefly.light_radius,                                                     firefly.light_power,                                                    render_target.glslVec(firefly.light_color),
        lighting_lights.WakeRing.stride,                  lighting_lights.GlowLight.stride,                                                                                      lighting_lights.texelOf(lighting_lights.GlowLight, "at"),                 lighting_lights.texelOf(lighting_lights.GlowLight, "tint"),             lighting_lights.wake_sheet,
        lighting_lights.ripple_ring,                      render_target.glslVec(fx.Ripple.lobes),                                                                                sun_far - sun_near,                                                       sun_extent,                                                             fire_range,
        vision.span,                                      render_target.glslVec([_]f32{ lamp_near, lamp_far }),
    }) ++ render_target.glslChannels(lighting_lights.WakeRing, "wake");
    const ground_glsl = std.fmt.comptimePrint(
        \\uniform sampler2D groundData;
        \\uniform bool groundFlat;
        \\uniform bool groundPouring;
        \\uniform float groundLowest;
        \\uniform vec2 groundExtent;
        \\const float groundCell = {d}, groundHalf = {d}, dryWater = {d}, groundStride = {d}, groundStep = {d}, pondDepth = {d}, torrentReach = {d}, standardGravity = {d};
        \\const int groundSide = {d}, shapePlane = {d}, coverPlane = {d}, coverRadius = {d};
        \\
    , .{ terrain.cell, terrain.half, lighting_map.dry_water, terrain.climb, terrain.step, terrain.step - terrain.water_drop, waterfall.reach, waterfall.gravity, terrain.side, GroundPlane.shape.rowOffset(), GroundPlane.cover.rowOffset(), lighting_map.cover_radius }) ++ ground_texel_glsl;
    const banks = bank_table: {
        var turns: [terrain.turns.len][]const u8 = undefined;
        for (terrain.turns, &turns) |d, *turn| turn.* = std.fmt.comptimePrint("ivec2({d},{d})", .{ d[0], d[1] });
        var profiles: [terrain.profiles.len][]const u8 = undefined;
        for (terrain.profiles, &profiles) |p, *profile| profile.* = render_target.glslVec([_]f32{ p.cut[0], p.cut[1], p.knee[0], p.knee[1] });
        const turn_list = turns;
        const profile_list = profiles;
        break :bank_table render_target.glslArray("ivec2", "turns", "", &turn_list) ++ render_target.glslArray("vec4", "bankProfiles", "", &profile_list);
    };
    break :blk render_target.glsl(layout ++ shapes ++ sight_geometry ++ ground_glsl ++ banks ++ lighting_constants ++ fog_glsl ++ dither_glsl ++ material_glsl ++ paper.anchor_glsl ++ water_look_glsl ++ rain_glsl ++ source);
};

pub const fog_glsl = sightGlsl("groundSight", vision.ground_channels) ++ sightGlsl("objectSight", vision.object_channels);

pub fn sightGlsl(comptime name: []const u8, comptime channels: vision.Channels) []const u8 {
    return "vec2 " ++ name ++ "(vec4 texel) { return texel." ++ channels.explored ++ channels.live ++ "; }\n";
}

pub const rain_glsl = render_target.glslChannels(Rain, "rain");

pub const water_look_glsl = blk: {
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

pub const ground_texel_glsl = blk: {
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

pub const dither_glsl =
    \\float screenDither(vec2 pixel) {
    \\    return fract(52.9829189 * fract(dot(floor(pixel), vec2(0.06711056, 0.00583715))));
    \\}
    \\void ditherCoverage(float coverage) {
    \\    if (coverage < 1.0 && screenDither(gl_FragCoord.xy) >= coverage) discard;
    \\}
    \\
;

pub const shadow_fragment = render_target.glsl(dither_glsl ++ @embedFile("shadow.frag"));

pub const scenery_time_glsl = "uniform float sceneryTime;\n";

pub const debris_motion = std.fmt.comptimePrint("const float debrisPitch = {d}, debrisBob = {d};\n", .{ grove_mesh.debris_pitch, grove_mesh.debris_bob }) ++ @embedFile("debris_motion.glsl");
