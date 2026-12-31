const std = @import("std");
const rl = @import("raylib");
const lighting = @import("lighting.zig");
const lighting_model = @import("lighting_model.zig");
const lighting_lights = @import("lighting_lights.zig");
const lighting_map = @import("lighting_map.zig");
const ground_texels = @import("ground_texels.zig");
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
const CoverTexel = ground_texels.CoverTexel;
const MapRow = lighting_map.MapRow;
const Rain = weather.Weather.Landing;
const ShapeTexel = ground_texels.ShapeTexel;
const V = rl.Vector3;
const atlas_columns = lighting.atlas_columns;
const fire_range = lighting_map.fire_range;
const liquids = @import("liquids.zig");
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
pub const material_glsl = @import("material_texture.zig").material_glsl ++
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
        \\uniform int {[counts]s};
        \\vec4 mapAt(int row, int i) {{ return texelFetch(mapData, ivec2(i & {[wrap_mask]d}, row * rowLines + (i >> {[wrap_shift]d})), 0); }}
        \\vec4 stoneFootprint(int i) {{ return mapAt({[footprint]d}, i); }}
        \\vec2 stoneSpan(int i) {{ return mapAt({[span]d}, i).xy; }}
        \\mat2 blockFrame(vec2 a) {{ return mat2(a.x, a.y, -a.y, a.x); }}
        \\vec4 stoneAxisInset(int i) {{ return mapAt({[axis]d}, i); }}
        \\vec4 sightFootprint(int i) {{ return mapAt({[sight_footprint]d}, i); }}
        \\mat2 sightFrame(int i) {{ return blockFrame(mapAt({[sight_axis]d}, i).xy); }}
        \\vec3 trunkAt(int i) {{ return mapAt({[trunk]d}, i).xyz; }}
        \\vec4 brazierAt(int i) {{ return mapAt({[brazier]d}, i); }}
        \\const float binTile = {[tile]d};
        \\int runTexels() {{ return (binColumns * binRows + 1) / 2; }}
        \\ivec2 binTexel(int i) {{ int w = textureSize(mapData, 0).x; return ivec2(i % w, {[map_rows]d} * rowLines + i / w); }}
        \\ivec2 binTileAt(vec2 p) {{ return clamp(ivec2(floor(p / binTile)) - ivec2(binLeft, binTop), ivec2(0), ivec2(binColumns, binRows) - 1); }}
        \\ivec2 tileRun(int table, ivec2 t) {{ int i = t.y * binColumns + t.x; vec4 pair = texelFetch(mapData, binTexel(table * runTexels() + i / 2), 0); return ivec2(i % 2 == 0 ? pair.xy : pair.zw); }}
        \\ivec2 tileStones(ivec2 t) {{ return tileRun({[stones]d}, t); }}
        \\ivec2 tileFires(vec2 p) {{ if (brazierCount == 0) return ivec2(0); return tileRun({[fires]d}, binTileAt(p)); }}
        \\ivec2 tileShadows(ivec2 t) {{ return tileRun({[shadows]d}, t); }}
        \\int binnedEntry(int k) {{ return int(texelFetch(mapData, binTexel({[tables]d} * runTexels() + k / 4), 0)[k % 4]); }}
        \\
    , .{
        .counts = lighting_map.map_count_names,
        .footprint = @intFromEnum(MapRow.footprint),
        .span = @intFromEnum(MapRow.span),
        .axis = @intFromEnum(MapRow.axis),
        .sight_footprint = @intFromEnum(MapRow.sight_footprint),
        .sight_axis = @intFromEnum(MapRow.sight_axis),
        .trunk = @intFromEnum(MapRow.trunk),
        .brazier = @intFromEnum(MapRow.brazier),
        .tile = lighting_map.bin_tile,
        .map_rows = lighting_map.map_rows,
        .wrap_mask = lighting_map.map_wrap - 1,
        .wrap_shift = std.math.log2_int(u32, lighting_map.map_wrap),
        .stones = @intFromEnum(BinTable.stones),
        .fires = @intFromEnum(BinTable.fires),
        .shadows = @intFromEnum(BinTable.shadows),
        .tables = lighting_map.bin_tables,
    }) ++
        std.fmt.comptimePrint("const float sightSourceRadius = {d}, groundFeather = {d}, featherRatio = {d}, featherCap = {d}, dayReach = {d}, lanternReach = {d}, blindReach = {d}, fireReach = {d}, fullSightLight = {d}, falloffFraction = {d}, murkReach = {d}, wholeFloor = {d};\n", .{
            arena.visibility.sight_source_radius, arena.visibility.ground_feather, arena.visibility.feather_ratio, arena.visibility.feather_cap, vision.day_radius, vision.lantern_radius, vision.blind_radius, vision.fire_reach, arena.Brazier.full_sight_light, vision.falloff_fraction, vision.murk_reach, vision.whole_floor,
        });
    const layout = std.fmt.comptimePrint("#define ATLAS_COLUMNS {d}\nconst float floorY = {d}, {s};\n", .{ atlas_columns, arena.floor_y, @import("surface_tags.zig").tags_glsl }) ++ std.fmt.comptimePrint("const vec3 foamColor = {s};\n", .{render_target.glslVec(ground_art.water_foam)}) ++ stone_art.stone_uv_glsl ++ cube_glsl;
    const golden = calc.golden_angle;
    const shapes = std.fmt.comptimePrint("const float trunkCorner = {d}, diagonalScale = {d};\nconst mat2 goldenTurn = mat2({d}, {d}, {d}, {d});\n", .{
        @import("trunks.zig").corner, @import("trunks.zig").diagonal, @cos(golden), @sin(golden), -@sin(golden), @cos(golden),
    });
    const lighting_constants = std.fmt.comptimePrint(
        \\const int pickupLightRow = {[pickup_light]d}, crystalLightRow = {[crystal_light]d}, fireflyLightRow = {[firefly_light]d}, glowLightRow = {[glow_light]d}, wakeRow = {[wake]d};
        \\const int locationRow = {[location_light]d}, locationStride = {[location_stride]d}, locationBounds = {[location_bounds]d}, locationTint = {[location_tint]d}, locationShape = {[location_shape]d};
        \\const float itemReach = {[item_reach]d};
        \\const vec3 itemColor = {[item_color]s};
        \\const float crystalReach = {[crystal_reach]d}, crystalIdle = {[crystal_idle]d}, crystalPower = {[crystal_power]d};
        \\const vec3 crystalColor = {[crystal_color]s};
        \\const vec2 crystalBlocker = {[crystal_blocker]s};
        \\const float fireflyReach = {[firefly_reach]d}, fireflyPower = {[firefly_power]d};
        \\const vec3 fireflyColor = {[firefly_color]s};
        \\const int wakeStride = {[wake_stride]d};
        \\const int glowStride = {[glow_stride]d}, glowSource = {[glow_source]d}, glowTint = {[glow_tint]d};
        \\const float wakeSheet = {[wake_sheet]d}, rippleRing = {[ripple_ring]d};
        \\const vec2 wakeLobes = {[wake_lobes]s};
        \\const float sunDepthSpan = {[sun_depth_span]d}, sunExtent = {[sun_extent]d}, fireRange = {[fire_range]d};
        \\const vec2 lanternClip = {[lantern_clip]s};
        \\
    , .{
        .pickup_light = @intFromEnum(MapRow.pickup_light),
        .crystal_light = @intFromEnum(MapRow.crystal_light),
        .firefly_light = @intFromEnum(MapRow.firefly_light),
        .glow_light = @intFromEnum(MapRow.glow_light),
        .wake = @intFromEnum(MapRow.wake),
        .location_light = @intFromEnum(MapRow.location_light),
        .location_stride = lighting_lights.LocationLights.stride,
        .location_bounds = lighting_lights.texelOf(lighting_lights.LocationLights.Header, "bounds"),
        .location_tint = lighting_lights.texelOf(lighting_lights.LocationLights.Header, "tint"),
        .location_shape = lighting_lights.texelOf(lighting_lights.LocationLights.Header, "shape"),
        .item_reach = lighting_lights.pickup_light_reach,
        .item_color = render_target.glslVec(lighting_lights.pickup_light_color),
        .crystal_reach = crystal_model.light_reach,
        .crystal_idle = crystal_model.idle_light,
        .crystal_power = crystal_model.light_power,
        .crystal_color = render_target.glslVec(crystal_model.light_color),
        .crystal_blocker = render_target.glslVec([_]f32{ crystal_model.cluster_half + portrait_margin, crystal_model.height + portrait_margin }),
        .firefly_reach = firefly.light_radius,
        .firefly_power = firefly.light_power,
        .firefly_color = render_target.glslVec(firefly.light_color),
        .wake_stride = lighting_lights.WakeRing.stride,
        .glow_stride = lighting_lights.GlowLight.stride,
        .glow_source = lighting_lights.texelOf(lighting_lights.GlowLight, "at"),
        .glow_tint = lighting_lights.texelOf(lighting_lights.GlowLight, "tint"),
        .wake_sheet = lighting_lights.wake_sheet,
        .ripple_ring = lighting_lights.ripple_ring,
        .wake_lobes = render_target.glslVec(fx.Ripple.lobes),
        .sun_depth_span = sun_far - sun_near,
        .sun_extent = sun_extent,
        .fire_range = fire_range,
        .lantern_clip = render_target.glslVec([_]f32{ lamp_near, lamp_far }),
    }) ++ render_target.glslChannels(lighting_lights.WakeRing, "wake");
    const ground_glsl = std.fmt.comptimePrint(
        \\uniform bool groundFlat;
        \\uniform bool groundPouring;
        \\uniform float groundLowest;
        \\uniform float groundHighest;
        \\uniform vec2 groundExtent;
        \\const float groundCell = {[cell]d}, dryWater = {[dry_water]d}, groundStride = {[stride]d}, groundStep = {[step]d}, pondDepth = {[pond_depth]d}, torrentReach = {[torrent_reach]d}, standardGravity = {[gravity]d};
        \\const int coverRadius = {[cover_radius]d}, riseShift = {[rise_shift]d};
        \\int groundSide() {{ return textureSize(groundData, 0).x; }}
        \\ivec2 groundTexel(ivec2 c, int plane) {{ int side = groundSide(); return (c & (side - 1)) + ivec2(0, plane * side); }}
        \\
    , .{
        .cell = terrain.cell,
        .dry_water = ground_texels.dry_water,
        .stride = terrain.climb,
        .step = terrain.step,
        .pond_depth = terrain.step - terrain.water_drop,
        .torrent_reach = waterfall.reach,
        .gravity = waterfall.gravity,
        .cover_radius = ground_texels.cover_radius,
        .rise_shift = std.math.log2_int(usize, terrain.rise_tile),
    }) ++ ground_texels.cover_bend_glsl ++ ground_texel_glsl;
    const banks = bank_table: {
        var turns: [terrain.turns.len][]const u8 = undefined;
        for (terrain.turns, &turns) |d, *turn| turn.* = std.fmt.comptimePrint("ivec2({d},{d})", .{ d[0], d[1] });
        var profiles: [terrain.profiles.len][]const u8 = undefined;
        for (terrain.profiles, &profiles) |p, *profile| profile.* = render_target.glslVec([_]f32{ p.cut[0], p.cut[1], p.knee[0], p.knee[1] });
        const turn_list = turns;
        const profile_list = profiles;
        break :bank_table render_target.glslArray("ivec2", "turns", "", &turn_list) ++ render_target.glslArray("vec4", "bankProfiles", "", &profile_list);
    };
    break :blk render_target.glsl(layout ++ shapes ++ sight_geometry ++ relief_glsl ++ ground_glsl ++ banks ++ lighting_constants ++ fog_glsl ++ dither_glsl ++ material_glsl ++ paper.anchor_glsl ++ water_look_glsl ++ liquids.glsl ++ rain_glsl ++ source);
};

pub const relief_glsl = terrain.relief.glsl();

pub const fog_glsl = sightGlsl("groundSight", vision.ground_channels) ++ sightGlsl("objectSight", vision.object_channels);

pub fn sightGlsl(comptime name: []const u8, comptime channels: vision.Channels) []const u8 {
    return "vec2 " ++ name ++ "(vec4 texel) { return texel." ++ channels.explored ++ channels.live ++ "; }\n";
}

pub const rain_glsl = render_target.glslChannels(Rain, "rain") ++ std.fmt.comptimePrint("const float rippleMax = float({d});\n", .{weather.ripple_max});

pub const water_look_glsl = blk: {
    const Factors = wardrobe.WaterLook.Factors;
    break :blk std.fmt.comptimePrint(
        \\uniform vec3 waterLook;
        \\float waterReflection() {{ return waterLook[{d}]; }}
        \\float waterRefraction() {{ return waterLook[{d}]; }}
        \\float waterRipples() {{ return waterLook[{d}]; }}
        \\const float maxMirrorWarp = float({d});
        \\
    , .{
        texelChannel(Factors, "reflection"),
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
