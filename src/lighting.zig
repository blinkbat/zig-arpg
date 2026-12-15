const std = @import("std");
const frame_watch = @import("frame_watch.zig");
const rl = @import("raylib");
const art = @import("art.zig");
const ground_art = @import("ground_art.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const terrain = arena.terrain;
const OrthoProjection = render_target.OrthoProjection;
const retro = @import("retro.zig");
const game = @import("game.zig");
const wardrobe = @import("wardrobe.zig");
const weather = @import("weather.zig");
const paper = @import("paper.zig");
const chest_model = @import("chest.zig");
const crystal_model = @import("crystal.zig");
const fx = @import("fx.zig");
const firefly = @import("firefly.zig");
const Game = game.Game;
const vision = @import("vision.zig");
const world = @import("world.zig");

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
const fire_range = 7.5;
// Each fading foe takes two texture units in a compositing pass.
const max_layers = @min(game.foe_slots, 6);
comptime {
    std.debug.assert(fire_range <= lamp_far);
}

// The compositor reuses units 1.. after every scene draw; scene samplers are rebound after it.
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

// Project onto the active framebuffer in bottom-left OpenGL pixel coordinates.
const PixelRect = struct {
    x: i32,
    y: i32,
    width: i32,
    height: i32,

    fn init(x: i32, y: i32, width: i32, height: i32) PixelRect {
        return .{ .x = x, .y = y, .width = width, .height = height };
    }

    fn right(rect: PixelRect) i32 {
        return rect.x + rect.width;
    }

    fn top(rect: PixelRect) i32 {
        return rect.y + rect.height;
    }

    fn contains(rect: PixelRect, x: i32, y: i32) bool {
        return x >= rect.x and x < rect.right() and y >= rect.y and y < rect.top();
    }

    fn enclosing(a: PixelRect, b: PixelRect) PixelRect {
        const x = @min(a.x, b.x);
        const y = @min(a.y, b.y);
        return init(x, y, @max(a.right(), b.right()) - x, @max(a.top(), b.top()) - y);
    }

    fn area(rect: PixelRect) u64 {
        return @as(u64, @intCast(rect.width)) * @as(u64, @intCast(rect.height));
    }

    fn uniform(rect: PixelRect) [4]i32 {
        return .{ rect.x, rect.y, rect.right(), rect.top() };
    }

    fn edge(ndc: f32, size: i32, upper: bool) i32 {
        const extent: f32 = @floatFromInt(size);
        const pixel = (ndc + 1) * (extent * 0.5);
        const padded = if (upper) @ceil(pixel) + 1 else @floor(pixel) - 1;
        return @intFromFloat(std.math.clamp(padded, 0, extent));
    }

    fn forSphere(projection: OrthoProjection, center: V, radius: f32, width: i32, height: i32) ?PixelRect {
        return forExtents(projection.sphere(center, radius), width, height);
    }

    fn forExtents(b: OrthoProjection.Ellipse, width: i32, height: i32) ?PixelRect {
        return fromClipBounds(.init(b.x - b.rx, b.y - b.ry), .init(b.x + b.rx, b.y + b.ry), width, height);
    }

    fn fromClipBounds(low: rl.Vector2, high: rl.Vector2, width: i32, height: i32) ?PixelRect {
        const x = edge(low.x, width, false);
        const y = edge(low.y, height, false);
        const x1 = edge(high.x, width, true);
        const y1 = edge(high.y, height, true);
        if (x >= x1 or y >= y1) return null;
        return init(x, y, x1 - x, y1 - y);
    }

    fn overlaps(a: PixelRect, b: PixelRect) bool {
        return a.x < b.right() and b.x < a.right() and a.y < b.top() and b.y < a.top();
    }

    fn region(rect: PixelRect, projection: OrthoProjection, width: i32, height: i32) OrthoProjection {
        const w: f32 = @floatFromInt(width);
        const h: f32 = @floatFromInt(height);
        var clipped = projection;
        clipped.low = .init(2 * @as(f32, @floatFromInt(rect.x)) / w - 1, 2 * @as(f32, @floatFromInt(rect.y)) / h - 1);
        clipped.high = .init(2 * @as(f32, @floatFromInt(rect.right())) / w - 1, 2 * @as(f32, @floatFromInt(rect.top())) / h - 1);
        return clipped;
    }
};
const FadedFoes = struct {
    const Entry = struct {
        foe: usize,
        rect: PixelRect,
        region: ?OrthoProjection,
        depth: f32,

        fn farther(_: void, a: Entry, b: Entry) bool {
            return a.depth > b.depth;
        }
    };
    entries: std.BoundedArray(Entry, game.foe_slots) = .{},
    batch_ends: std.BoundedArray(usize, game.foe_slots) = .{},
    layers: usize = 0,

    fn project(actors: *const art.Actors, camera: rl.Camera3D, matrix: rl.Matrix, w: i32, h: i32) FadedFoes {
        var faded = FadedFoes{};
        const forward = render_target.cameraForward(camera);
        const projection = if (camera.projection == .orthographic) OrthoProjection.init(matrix) else null;
        for (actors.visibility, 0..) |opacity, i| {
            if (opacity <= 0 or opacity >= 1) continue;
            const bounds = actors.foes[i].?.bounds;
            const rect = if (projection) |ortho|
                PixelRect.forSphere(ortho, bounds.center, bounds.radius, w, h) orelse continue
            else
                PixelRect{ .x = 0, .y = 0, .width = w, .height = h };
            const region: ?OrthoProjection = if (projection) |ortho| rect.region(ortho, w, h) else null;
            faded.entries.appendAssumeCapacity(.{ .foe = i, .rect = rect, .region = region, .depth = rl.math.vector3DotProduct(bounds.center, forward) });
        }
        faded.arrangeBatches();
        return faded;
    }

    fn finishBatch(faded: *FadedFoes, end: usize) void {
        const start = if (faded.batch_ends.len == 0) 0 else faded.batch_ends.constSlice()[faded.batch_ends.len - 1];
        if (start == end) return;
        faded.batch_ends.appendAssumeCapacity(end);
        faded.layers = @max(faded.layers, end - start);
    }

    fn arrangeBatches(faded: *FadedFoes) void {
        const entries = faded.entries.slice();
        if (entries.len <= max_layers) return faded.finishBatch(entries.len);
        var batch_size: usize = 0;
        var first: usize = 0;
        while (first < entries.len) {
            var end = first + 1;
            var member = first;
            while (member < end) : (member += 1) {
                var next = end;
                while (next < entries.len) : (next += 1) {
                    if (!entries[member].rect.overlaps(entries[next].rect)) continue;
                    std.mem.swap(Entry, &entries[next], &entries[end]);
                    end += 1;
                }
            }
            var group_start = first;
            if (batch_size + end - first > max_layers) {
                faded.finishBatch(first);
                batch_size = 0;
            }
            if (end - first > max_layers) {
                std.mem.sort(Entry, entries[first..end], {}, Entry.farther);
                while (end - group_start > max_layers) {
                    group_start += max_layers;
                    faded.finishBatch(group_start);
                }
            }
            batch_size += end - group_start;
            first = end;
        }
        faded.finishBatch(entries.len);
    }
};

fn compositeRanks(rectangles: []const PixelRect) usize {
    if (rectangles.len < 2) return rectangles.len;
    var ranks: usize = 0;
    for (rectangles) |a| for (rectangles) |b| {
        const x = a.x;
        const y = b.y;
        if (!a.contains(x, y) or !b.contains(x, y)) continue;
        var sharing: usize = 0;
        for (rectangles) |rect| {
            sharing += @intFromBool(rect.contains(x, y));
        }
        if (sharing == rectangles.len) return sharing;
        ranks = @max(ranks, sharing);
    };
    return ranks;
}

fn splitFoeScissors(rectangles: []const PixelRect, bounds: PixelRect) bool {
    if (rectangles.len < 2) return false;
    const minimum_saved_per_draw = 8192;
    const total = bounds.area();
    var covered: u64 = 0;
    for (rectangles) |rect| covered += rect.area();
    return covered <= total / 2 and total - covered >= minimum_saved_per_draw * (rectangles.len - 1);
}

test "faded foe passes equal the largest number of rectangles sharing a pixel" {
    const rect = PixelRect.init(0, 0, 10, 10);
    const touching = PixelRect.init(10, 2, 10, 10);
    const away = PixelRect.init(0, 10, 10, 10);
    const small = PixelRect.init(8, 3, 2, 6);
    try std.testing.expectEqual(@as(usize, 1), compositeRanks(&.{ rect, touching, away }));
    try std.testing.expectEqual(@as(usize, 2), compositeRanks(&.{ rect, touching, small }));
    try std.testing.expectEqual(@as(usize, 3), compositeRanks(&.{ rect, PixelRect.init(9, 4, 3, 7), small }));
    try std.testing.expectEqual(@as(usize, 2), compositeRanks(&.{ rect, PixelRect.init(0, 0, 4, 4), PixelRect.init(6, 6, 4, 4) }));
    try std.testing.expectEqual(@as(usize, 3), compositeRanks(&.{ PixelRect.init(0, 3, 10, 4), PixelRect.init(3, 0, 4, 10), PixelRect.init(2, 2, 6, 6) }));
}

test "a disjoint faded foe pass splits only when it skips substantial empty area" {
    const first = PixelRect.init(0, 0, 160, 220);
    try std.testing.expect(splitFoeScissors(&.{ first, PixelRect.init(1760, 0, 160, 220) }, PixelRect.init(0, 0, 1920, 220)));
    try std.testing.expect(!splitFoeScissors(&.{ first, PixelRect.init(160, 0, 160, 220) }, PixelRect.init(0, 0, 320, 220)));
    try std.testing.expect(!splitFoeScissors(&.{ PixelRect.init(0, 0, 10, 10), PixelRect.init(160, 0, 10, 10) }, PixelRect.init(0, 0, 170, 10)));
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
const depthTarget = render_target.depthTarget;
const loadShader = render_target.loadShader;
const grove_mesh = @import("grove.zig");
const Grove = grove_mesh.Mesh;

// Snap in light space so static shadow edges hold still while the view pans.
// The coarse whole-texel step lets the cached static casters survive a short stretch of travel.
const sun_snap_texels = 89;
const sun_steps = 8192;
fn sunTarget(direction: V, focus: V) V {
    const frame = paper.basis(direction, v(0, 1, 0), null);
    const right = frame.x;
    const up = frame.y;
    const step: f32 = sun_snap_texels * sun_extent / @as(f32, sun_size);
    const x = @round(rl.math.vector3DotProduct(focus, right) / step) * step;
    const y = @round(rl.math.vector3DotProduct(focus, up) / step) * step;
    const depth = @round(rl.math.vector3DotProduct(focus, direction) / step) * step;
    return rl.math.vector3Add(rl.math.vector3Add(rl.math.vector3Scale(right, x), rl.math.vector3Scale(up, y)), rl.math.vector3Scale(direction, depth));
}

const Uniform = enum { sunlightVP, lightningVP, lightning, lightDirection, directColor, ambientColor, daylight, fogColor, lantern, lanternEnabled, itemCount, @"itemLights[0]", crystalCount, @"crystalLights[0]", fireflyCount, fireflyBounds, @"fireflyLights[0]", wakeCount, @"wakeRings[0]", sightCircle, solidFoe, premultiply, eye, viewSource, worldFromClip, terrainPass, figureMask, figureBounds, playView, groundFlat, groundLowest, groundExtent, visionScale, groundBlockCount, trunkCount, model, time, flamePass, rain, overcast, actorDither, boulderOpacity, submergedFish, debrisTime, liveDebrisAnchor, mirrorPass, waterPlane, waterLook, reflectionFadeHeight, sceneSize };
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

// The lantern shader finds a face by axis and sign, then projects onto that face's camera axes: x = direction × up.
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

const MapRow = enum(u8) { footprint, span, axis, sight_footprint, sight_axis, trunk, brazier };
const map_rows = @typeInfo(MapRow).@"enum".fields.len;

// Below the rows, each tile's run of stones, then its run of fires, then the runs themselves, so a pixel reads only what can reach it.
const bin_tile: f32 = 2;
const bin_tiles: usize = @intFromFloat(2 * terrain.half / bin_tile);
const run_texels = bin_tiles * bin_tiles / 2;
const BinTable = enum { stones, fires };
const bin_tables = @typeInfo(BinTable).@"enum".fields.len;
comptime {
    std.debug.assert(bin_tiles % 2 == 0);
}

fn binTable(binned: []f32, table: BinTable) []f32 {
    return binned[4 * run_texels * @as(usize, @intFromEnum(table)) ..][0 .. 4 * run_texels];
}

fn binEntries(binned: []f32) []f32 {
    return binned[4 * bin_tables * run_texels ..];
}
const min_map_width = 256;
const fire_bin_reach = @max(fire_range, vision.fire_reach);

const binTile = terrain.CenteredGrid(bin_tiles, bin_tile).clampedCoord;

const TileSpan = struct { x0: usize, x1: usize, z0: usize, z1: usize };

fn tileSpan(x: f32, z: f32, ex: f32, ez: f32) TileSpan {
    const margin = 0.01;
    return .{ .x0 = binTile(x - ex - margin), .x1 = binTile(x + ex + margin), .z0 = binTile(z - ez - margin), .z1 = binTile(z + ez + margin) };
}

fn blockSpan(box: arena.Block) TileSpan {
    return tileSpan(box.x, box.z, box.extentX(), box.extentZ());
}

fn fireSpan(fire: [4]f32) TileSpan {
    return tileSpan(fire[0], fire[2], fire_bin_reach, fire_bin_reach);
}

// Prefix sums of how many entries each tile lists.
const Bins = struct {
    runs: []u32,

    fn init(allocator: std.mem.Allocator, spans: []const TileSpan) !Bins {
        const runs = try allocator.alloc(u32, bin_tiles * bin_tiles + 1);
        @memset(runs, 0);
        for (spans) |span| for (span.z0..span.z1 + 1) |tz| for (span.x0..span.x1 + 1) |tx| {
            runs[tz * bin_tiles + tx + 1] += 1;
        };
        for (1..runs.len) |i| runs[i] += runs[i - 1];
        return .{ .runs = runs };
    }

    fn deinit(b: Bins, allocator: std.mem.Allocator) void {
        allocator.free(b.runs);
    }

    fn listed(b: Bins) u32 {
        return b.runs[b.runs.len - 1];
    }

    // `entries` is the shared list; this table's runs start at `base` in it.
    fn write(b: Bins, spans: []const TileSpan, table: []f32, entries: []f32, base: u32) void {
        for (table[0 .. 2 * bin_tiles * bin_tiles], 0..) |*value, i| value.* = @floatFromInt(if (i % 2 == 0) base + b.runs[i / 2] else b.runs[i / 2 + 1] - b.runs[i / 2]);
        const cursor = b.runs[0 .. b.runs.len - 1];
        for (spans, 0..) |span, i| for (span.z0..span.z1 + 1) |tz| for (span.x0..span.x1 + 1) |tx| {
            const tile = tz * bin_tiles + tx;
            entries[base + cursor[tile]] = @floatFromInt(i);
            cursor[tile] += 1;
        };
    }
};

fn mapRow(texels: [][4]f32, width: usize, row: MapRow) [][4]f32 {
    return texels[@as(usize, @intFromEnum(row)) * width ..][0..width];
}
// Below every ground level: marks a cell with no pond in the ground texture.
const dry_water: f32 = -1e6;

// The surface shader picks a cube face by the largest axis, which only matches a 90° face.
const lamp_fov = std.math.pi / 2.0;

fn lampProjection() rl.Matrix {
    return rl.math.matrixPerspective(lamp_fov, 1, lamp_near, lamp_far);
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
        \\ivec2 tileFires(vec2 p) {{ return tileRun({d}, binTileAt(p)); }}
        \\int binnedEntry(int k) {{ return int(texelFetch(mapData, binTexel({d} * runTexels + k / 4), 0)[k % 4]); }}
        \\
    , .{ map_count_names, @intFromEnum(MapRow.footprint), @intFromEnum(MapRow.span), @intFromEnum(MapRow.axis), @intFromEnum(MapRow.sight_footprint), @intFromEnum(MapRow.sight_axis), @intFromEnum(MapRow.trunk), @intFromEnum(MapRow.brazier), bin_tile, bin_tiles, run_texels, map_rows, @intFromEnum(BinTable.stones), @intFromEnum(BinTable.fires), bin_tables }) ++
        std.fmt.comptimePrint("const float sightSourceRadius = {d}, groundFeather = {d}, featherRatio = {d}, featherCap = {d}, dayReach = {d}, fireReach = {d}, falloffFraction = {d}, murkReach = {d};\n", .{
            arena.visibility.sight_source_radius, arena.visibility.ground_feather, arena.visibility.feather_ratio, arena.visibility.feather_cap, vision.day_radius, vision.fire_reach, vision.falloff_fraction, vision.murk_reach,
        });
    const deep_water = wardrobe.hexColor(ground_art.deep_water, 255);
    const layout = std.fmt.comptimePrint("#define ATLAS_COLUMNS {d}\nconst float floorY = {d}, groundTag = {d}, cliffTag = {d}, waterTag = {d}, murkwaterTag = {d}, landTagTolerance = {d};\n", .{
        atlas_columns, arena.floor_y, ground_art.ground_tag, ground_art.cliff_tag, ground_art.water_tag, ground_art.murkwater_tag, ground_art.land_tag_tolerance,
    }) ++ std.fmt.comptimePrint("const vec3 deepWater = vec3({d}, {d}, {d}), shallowWater = vec3({d}, {d}, {d}), foamColor = vec3({d}, {d}, {d});\n", .{
        calc.fromByte(deep_water.r),  calc.fromByte(deep_water.g),  calc.fromByte(deep_water.b),
        ground_art.shallow_water[0], ground_art.shallow_water[1], ground_art.shallow_water[2],
        ground_art.water_foam[0],                   ground_art.water_foam[1],                           ground_art.water_foam[2],
    }) ++ art.stone_uv_glsl ++ cube_glsl;
    const golden = calc.golden_angle;
    const shapes = std.fmt.comptimePrint("const float trunkCorner = {d}, diagonalScale = {d};\nconst mat2 goldenTurn = mat2({d}, {d}, {d}, {d});\n", .{
        @import("trunks.zig").corner, @import("trunks.zig").diagonal, @cos(golden), @sin(golden), -@sin(golden), @cos(golden),
    });
    const lighting_constants = std.fmt.comptimePrint("uniform vec4 itemLights[{d}];\nconst float itemReach = {d};\nconst vec3 itemColor = vec3({d}, {d}, {d});\n", .{ pickup_light_capacity, pickup_light_reach, pickup_light_color[0], pickup_light_color[1], pickup_light_color[2] }) ++ std.fmt.comptimePrint("uniform vec4 crystalLights[{d}];\nconst float crystalReach = {d}, crystalIdle = {d}, crystalPower = {d};\nconst vec3 crystalColor = vec3({d}, {d}, {d});\n", .{
        game.crystal_capacity + regal_light_capacity, crystal_model.light_reach, crystal_model.idle_light, crystal_model.light_power, crystal_model.light_color[0], crystal_model.light_color[1], crystal_model.light_color[2],
    }) ++ std.fmt.comptimePrint("uniform vec4 fireflyLights[{d}];\nconst float fireflyReach = {d}, fireflyPower = {d};\nconst vec3 fireflyColor = vec3({d}, {d}, {d});\n", .{
        firefly.capacity, firefly.light_radius, firefly.light_power, firefly.light_color[0], firefly.light_color[1], firefly.light_color[2],
    }) ++ std.fmt.comptimePrint("uniform vec4 wakeRings[{d}];\nconst int wakeStride = {d};\nconst float wakeSheet = {d};\nconst vec2 wakeLobes = vec2({d}, {d});\n", .{
        WakeRing.stride * fx.Effects.ripple_capacity, WakeRing.stride, wake_sheet, fx.Ripple.lobes[0], fx.Ripple.lobes[1],
    }) ++ render_target.glslChannels(WakeRing, "wake") ++ std.fmt.comptimePrint("const float sunDepthSpan = {d}, sunExtent = {d}, fireRange = {d}, visionSpan = {d};\nconst vec2 lanternClip = vec2({d}, {d});\n", .{
        sun_far - sun_near, sun_extent, fire_range, vision.span, lamp_near, lamp_far,
    });
    const ground_glsl = std.fmt.comptimePrint(
        \\uniform sampler2D groundData;
        \\uniform bool groundFlat;
        \\uniform float groundLowest;
        \\uniform vec2 groundExtent;
        \\const float groundCell = {d}, groundHalf = {d}, dryWater = {d}, groundStride = {d}, groundStep = {d}, pondDepth = {d};
        \\const int groundSide = {d}, shapePlane = {d}, coverPlane = {d}, coverRadius = {d};
        \\
    , .{ terrain.cell, terrain.half, dry_water, terrain.climb, terrain.step, terrain.step - terrain.water_drop, terrain.side, GroundPlane.shape.rowOffset(), GroundPlane.cover.rowOffset(), cover_radius }) ++ ground_texel_glsl;
    const banks = bank_table: {
        var turns: [terrain.turns.len][]const u8 = undefined;
        for (terrain.turns, &turns) |d, *turn| turn.* = std.fmt.comptimePrint("ivec2({d},{d})", .{ d[0], d[1] });
        var profiles: [terrain.profiles.len][]const u8 = undefined;
        for (terrain.profiles, &profiles) |p, *profile| profile.* = std.fmt.comptimePrint("vec4({d},{d},{d},{d})", .{ p.cut[0], p.cut[1], p.knee[0], p.knee[1] });
        const turn_list = turns;
        const profile_list = profiles;
        break :bank_table render_target.glslArray("ivec2", "turns", "", &turn_list) ++ render_target.glslArray("vec4", "bankProfiles", "", &profile_list);
    };
    break :blk render_target.glsl(layout ++ shapes ++ sight_geometry ++ ground_glsl ++ banks ++ lighting_constants ++ fog_glsl ++ dither_glsl ++ render_target.linear_depth_glsl ++ wardrobe.material_glsl ++ paper.anchor_glsl ++ water_look_glsl ++ rain_glsl ++ source);
};

const fog_glsl = sightGlsl("groundSight", vision.ground_channels) ++ sightGlsl("objectSight", vision.object_channels);

fn sightGlsl(comptime name: []const u8, comptime channels: vision.Channels) []const u8 {
    return "vec2 " ++ name ++ "(vec4 texel) { return texel." ++ channels.explored ++ channels.live ++ "; }\n";
}

// The ground texture stacks one side-square block of texels per plane: the cell's shape, then its cover.
const GroundPlane = enum {
    shape,
    cover,

    fn rowOffset(plane: GroundPlane) usize {
        return @as(usize, @intFromEnum(plane)) * terrain.side;
    }
};
const ground_planes = @typeInfo(GroundPlane).@"enum".fields.len;
const GroundRows = struct {
    first: usize,
    end: usize,

    fn withCoverNeighbors(rows: GroundRows) GroundRows {
        return .{ .first = rows.first -| cover_radius, .end = @min(terrain.side, rows.end + cover_radius) };
    }

    fn enclosing(a: ?GroundRows, b: ?GroundRows) ?GroundRows {
        const left = a orelse return b;
        const right = b orelse return a;
        return .{ .first = @min(left.first, right.first), .end = @max(left.end, right.end) };
    }
};

const ShapeTexel = extern struct {
    level: f32,
    x_or_corners: f32,
    z_or_corner_flag: f32,
    water: f32,
};

// Ramps slope on one axis, so two occupied slope channels mark a flat cell with rounded corners.
fn groundTexel(k: terrain.Cell, corners: u32) [4]f32 {
    return @bitCast(ShapeTexel{
        .level = k.y,
        .x_or_corners = if (corners == 0) k.gx else @floatFromInt(corners),
        .z_or_corner_flag = if (corners == 0) k.gz else 1,
        .water = if (k.wet) k.water else dry_water,
    });
}

fn shapeRows(g: *const terrain.Ground) ?GroundRows {
    const shape = (g.geometryWindow() orelse return null).grow(1);
    return .{ .first = shape.j0, .end = shape.j1 + 1 };
}

test "every nondefault shape texel lies inside the upload rows for terrain fixtures" {
    const ground = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(ground);
    const default_texel = groundTexel(.{}, 0);
    for ([_][]const u8{ world.terrain_fixture, world.cliffs_fixture, world.shore_fixture }) |fixture| {
        var map = try world.loadBundled(fixture);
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

// The surface shader blends each cell's cover with the cells this many steps around it.
const cover_radius = 1;

const CoverTexel = extern struct {
    material: f32,
    border: f32,
    settled: f32 = 0,
    unused: f32 = 0,

    fn fromCell(cell: *const terrain.Cell) CoverTexel {
        return .{ .material = @floatFromInt(@intFromEnum(cell.cover)), .border = @floatFromInt(@intFromEnum(cell.border)) };
    }
};

fn coverTexel(g: *const terrain.Ground, index: usize) [4]f32 {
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

fn coverUploadRows(g: *const terrain.Ground, version: u64) ?GroundRows {
    const rows = g.coverRowsSince(version) orelse return null;
    return (GroundRows{ .first = rows.first, .end = rows.end }).withCoverNeighbors();
}

fn coverRowChanged(g: *const terrain.Ground, mirror: *const [terrain.count][4]f32, row: usize) bool {
    const first = row * terrain.side;
    for (g.cells[first..][0..terrain.side], mirror[first..][0..terrain.side]) |*cell, *held| {
        const old: CoverTexel = @bitCast(held.*);
        const next = CoverTexel.fromCell(cell);
        if (old.material != next.material or old.border != next.border) return true;
    }
    return false;
}

fn coverRowsChanged(g: *const terrain.Ground, mirror: *const [terrain.count][4]f32, prior: terrain.CoverRows) ?GroundRows {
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

// Named as the surface shader's count uniforms, which are declared from these names.
const MapCounts = struct { groundBlockCount: i32, trunkCount: i32 };
const flat_sight_eye = arena.floor_y + terrain.eye_lift;
const map_count_names = blk: {
    var names: []const u8 = "";
    for (std.meta.fieldNames(MapCounts), 0..) |name, i| names = names ++ (if (i == 0) "" else ", ") ++ name;
    break :blk names;
};

const FireRow = std.BoundedArray([4]f32, arena.max_drawn_braziers);
const MapPacking = enum { play, editor };

fn fireRow(fires: []const arena.Brazier) FireRow {
    var row = FireRow{};
    for (fires) |fire| row.appendAssumeCapacity(.{ fire.pos.x, fire.pos.y, fire.pos.z, fire.fire().light });
    return row;
}

fn sameFireBins(a: []const [4]f32, b: []const [4]f32) bool {
    if (a.len != b.len) return false;
    for (a, b) |old, new| if (!std.meta.eql(fireSpan(old), fireSpan(new))) return false;
    return true;
}

// Stone footprints at body height, then each gate's lintel, whose span starts above the floor.
fn mapTexels(allocator: std.mem.Allocator, area: *arena.Arena, fires: *const FireRow, packing: MapPacking) !struct { texels: [][4]f32, width: usize, height: usize, counts: MapCounts } {
    const blocks = area.opaqueBlocks();
    const landed = area.landedBoulderBlocks();
    const gates = area.gates();
    const flat = area.groundMap().flat;
    const pack_trunks = packing == .play and flat;
    const trees = if (pack_trunks) area.trees() else &.{};
    const sight_blocks = switch (packing) {
        .editor => &.{},
        .play => if (flat) area.sightBlocksAt(flat_sight_eye, .observer) else blocks,
    };
    var lintels: std.BoundedArray(arena.Block, arena.max_gates) = .{};
    for (gates) |gate| if (gate.lintel()) |box| lintels.appendAssumeCapacity(box);
    const stones = blocks.len + landed.len + lintels.len;
    const width = @max(arena.max_drawn_braziers, stones, sight_blocks.len, trees.len, min_map_width);
    const boxes = try allocator.alloc(arena.Block, stones);
    defer allocator.free(boxes);
    @memcpy(boxes[0..blocks.len], blocks);
    @memcpy(boxes[blocks.len..][0..landed.len], landed);
    @memcpy(boxes[blocks.len + landed.len ..], lintels.constSlice());
    const stone_spans = try allocator.alloc(TileSpan, stones);
    defer allocator.free(stone_spans);
    for (boxes, stone_spans) |box, *span| span.* = blockSpan(box);
    var fire_spans: std.BoundedArray(TileSpan, arena.max_drawn_braziers) = .{};
    for (fires.constSlice()) |fire| fire_spans.appendAssumeCapacity(fireSpan(fire));
    const stone_bins = try Bins.init(allocator, stone_spans);
    defer stone_bins.deinit(allocator);
    const fire_bins = try Bins.init(allocator, fire_spans.constSlice());
    defer fire_bins.deinit(allocator);
    const stones_listed = stone_bins.listed();
    const listed = stones_listed + fire_bins.listed();
    const height = map_rows + (bin_tables * run_texels + (listed + 3) / 4 + width - 1) / width;
    const texels = try allocator.alloc([4]f32, width * height);
    @memset(texels, .{ 0, 0, 0, 0 });
    const binned = std.mem.bytesAsSlice(f32, std.mem.sliceAsBytes(texels[width * map_rows ..]));
    const entries = binEntries(binned)[0..listed];
    stone_bins.write(stone_spans, binTable(binned, .stones), entries, 0);
    fire_bins.write(fire_spans.constSlice(), binTable(binned, .fires), entries, stones_listed);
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
            const inset = art.stoneFogInset(box);
            at(t, w, .axis, i).* = .{ box.turn.c, box.turn.s, inset.x, inset.y };
        }
    }.write;
    for (boxes, 0..) |box, i| stone(texels, width, i, box);
    var block_count: usize = 0;
    for (sight_blocks) |box| {
        if (!arena.visibility.spansEye(box.bottom, box.top, flat_sight_eye)) continue;
        at(texels, width, .sight_footprint, block_count).* = footprint(box);
        at(texels, width, .sight_axis, block_count).* = .{ box.turn.c, box.turn.s, 0, 0 };
        block_count += 1;
    }
    var trunk_count: usize = 0;
    if (trees.len != 0) {
        for (trees, area.sight().trunk_tops) |tree, top| {
            if (!arena.visibility.spansEye(arena.floor_y + tree.lift, top, flat_sight_eye)) continue;
            at(texels, width, .trunk, trunk_count).* = .{ tree.x, tree.z, tree.footRadius(), 0 };
            trunk_count += 1;
        }
    }
    @memcpy(mapRow(texels, width, .brazier)[0..fires.len], fires.constSlice());
    return .{ .texels = texels, .width = width, .height = height, .counts = .{
        .groundBlockCount = @intCast(block_count),
        .trunkCount = @intCast(trunk_count),
    } };
}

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
const debris_motion = std.fmt.comptimePrint("const float debrisPitch = {d}, debrisBob = {d};\n", .{ grove_mesh.debris_pitch, grove_mesh.debris_bob }) ++ @embedFile("debris_motion.glsl");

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
        const camera = game.playCamera(contact, game.view_height);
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
    menu_icon: retro.Screen = .{},
    menu_title: retro.Screen = .{ .title = true },
    previous_actors: ?art.Actors = null,
    previous_light: V = v(0, 0, 0),
    debris_time: f32 = -1,
    sunlight_matrix: rl.Matrix = undefined,
    lightning_depth: ?rl.RenderTexture2D = null,
    grove: Grove,
    figures: art.Figures = .{},
    map_data: ?rl.Texture2D = null,
    ground_data: ?rl.Texture2D = null,
    ground_serial: u64 = 0,
    painted_cover_rows: terrain.CoverRows = .initEmpty(),
    shaped_rows: ?GroundRows = null,
    cover_version: u64 = 0,
    map_revision: arena.Arena.SightRevision = .{},
    map_packing: MapPacking = .play,
    uploaded_fires: FireRow = .{},
    // The editor's floor, props and live objects; null in play.
    scene: ?Scene = null,

    pub const Live = struct {
        pub const Pass = union(enum) { surface: struct { model: i32, debris_anchor: i32 }, shadow };
        ctx: *const anyopaque,
        draw: *const fn (ctx: *const anyopaque, shader: rl.Shader, pass: Pass) void,
    };

    pub const Scene = struct {
        props: art.Props,
        bridges: []const arena.bridge.Span = &.{},
        fireflies: []const arena.FireflyGroup = &.{},
        live: ?Live = null,
        overlay: ?struct { ctx: *const anyopaque, draw: *const fn (*const anyopaque) void } = null,
        moved: bool = false,
    };

    pub fn init(recipes: @import("generation.zig").Recipes, map: *const world.World, area: *arena.Arena) !Renderer {
        var grove = try Grove.init(map, recipes, area.cuts(), area.groundMap());
        errdefer grove.deinit();
        const sun = try depthTarget(sun_size, sun_size, false);
        errdefer rl.unloadRenderTexture(sun);
        const sun_static = try depthTarget(sun_size, sun_size, false);
        errdefer rl.unloadRenderTexture(sun_static);
        const lamp = try depthTarget(face_size * atlas_columns, face_size * atlas_rows, false);
        errdefer rl.unloadRenderTexture(lamp);
        const surface = try loadShader(render_target.glsl(paper.anchor_glsl ++ debris_motion ++ @embedFile("surface.vert")), surface_fragment, error.SurfaceShaderFailed);
        errdefer rl.unloadShader(surface);
        const shadow = try loadShader(render_target.glsl(paper.anchor_glsl ++ debris_motion ++ @embedFile("shadow.vert")), shadow_fragment, error.ShadowShaderFailed);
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
        const visibility = try rl.loadTextureFromImage(blank);
        errdefer rl.unloadTexture(visibility);
        rl.setTextureFilter(visibility, .bilinear);
        rl.setTextureWrap(visibility, .clamp);
        try render_target.bindSamplers(SceneSampler, surface);
        const uniforms = try render_target.requireLocations(Uniform, surface);
        uniforms.put(surface, .model, rl.math.matrixIdentity());
        uniforms.put(surface, .visionScale, rl.Vector2.init(1, 1));
        return .{ .visibility = visibility, .grove = grove, .sun = sun, .sun_static = sun_static, .lamp = lamp, .surface = surface, .paper = grain, .uniforms = uniforms, .materials = try .require(surface), .shadow = shadow, .shadow_uniforms = try render_target.requireLocations(art.ShadowUniform, shadow), .composite = composite, .layer_uniforms = try render_target.requireLocations(LayerUniform, composite) };
    }

    fn mapIsCurrent(r: *const Renderer, revision: arena.Arena.SightRevision, packing: MapPacking) bool {
        return r.map_data != null and r.map_packing == packing and r.map_revision.eql(revision);
    }

    pub fn keepMapUpload(r: *Renderer, before: arena.Arena.SightRevision, after: arena.Arena.SightRevision) void {
        if (r.mapIsCurrent(before, .editor)) r.map_revision = after;
    }

    fn uploadMap(r: *Renderer, area: *arena.Arena) !void {
        const fires = fireRow(r.props(area).braziers);
        const revision = area.sightRevision();
        const packing: MapPacking = if (r.scene == null) .play else .editor;
        const current = r.mapIsCurrent(revision, packing);
        if (current) {
            const old = r.uploaded_fires.constSlice();
            const next = fires.constSlice();
            if (std.mem.eql(u8, std.mem.sliceAsBytes(old), std.mem.sliceAsBytes(next))) return;
            if (sameFireBins(old, next)) {
                const rect = rl.Rectangle.init(0, @floatFromInt(@intFromEnum(MapRow.brazier)), @floatFromInt(next.len), 1);
                rl.updateTextureRec(r.map_data.?, rect, next.ptr);
                r.uploaded_fires = fires;
                return;
            }
        }
        const data = try mapTexels(std.heap.page_allocator, area, &fires, packing);
        defer std.heap.page_allocator.free(data.texels);
        try render_target.uploadFloat(&r.map_data, data.texels.ptr, @intCast(data.width), @intCast(data.height));
        r.uploaded_fires = fires;
        inline for (comptime std.meta.fieldNames(MapCounts)) |name| r.set(@field(Uniform, name), @field(data.counts, name));
        if (current) return;
        r.map_revision = revision;
        r.map_packing = packing;
        if (r.scene == null) r.dropCachedShadows();
    }

    var ground_texels: [ground_planes][terrain.count][4]f32 = undefined;
    // The renderer whose ground texture `ground_texels` holds, so a rebuild uploads only the rows that differ.
    var ground_texels_of: ?*const Renderer = null;

    // The drawn ground is the editor's while it is open, so this follows its build serial, not the map version.
    fn uploadGround(r: *Renderer, area: *arena.Arena) !void {
        const ground = r.props(area).ground;
        if (try ground_art.bakeGround(ground, area.caves())) r.dropCachedShadows();
        const cover = &ground_texels[@intFromEnum(GroundPlane.cover)];
        if (r.ground_data) |texture| if (r.ground_serial == ground.serial) {
            const rows = coverUploadRows(ground, r.cover_version) orelse return;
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
        const shaped = shapeRows(ground);
        const candidates = if (mirrored) GroundRows.enclosing(r.shaped_rows, shaped) else GroundRows{ .first = 0, .end = terrain.side };
        var changed: ?GroundRows = null;
        var line: [terrain.side][4]f32 = undefined;
        if (candidates) |rows| for (rows.first..rows.end) |j| {
            const start = j * terrain.side;
            for (&line, ground.cells[start..][0..terrain.side], ground.corners[start..][0..terrain.side]) |*texel, *k, corners| {
                texel.* = groundTexel(k.*, corners);
            }
            const held = shape[start..][0..terrain.side];
            if (mirrored and std.mem.eql(u8, std.mem.asBytes(held), std.mem.asBytes(&line))) continue;
            held.* = line;
            if (changed) |*dirty| {
                dirty.end = j + 1;
            } else {
                changed = .{ .first = j, .end = j + 1 };
            }
        };
        const cover_rows = if (mirrored) coverRowsChanged(ground, cover, r.painted_cover_rows) else GroundRows{ .first = 0, .end = terrain.side };
        if (cover_rows) |rows| refillCoverRows(ground, rows.first, rows.end);
        if (mirrored) {
            if (changed) |rows| uploadGroundRows(r.ground_data.?, .shape, rows.first, rows.end);
            if (cover_rows) |rows| uploadGroundRows(r.ground_data.?, .cover, rows.first, rows.end);
        } else try render_target.uploadFloat(&r.ground_data, &ground_texels, terrain.side, terrain.side * ground_planes);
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
        for (cover[first * terrain.side .. end * terrain.side], first * terrain.side..) |*c, i| c.* = coverTexel(ground, i);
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
        if (r.backdrop) |backdrop| backdrop.deinit();
        if (r.water_mirror) |mirror| rl.unloadRenderTexture(mirror);
        for (r.layers) |optional| if (optional) |layer| layer.deinit();
        rl.unloadShader(r.composite);

        rl.unloadShader(r.shadow);
        rl.unloadTexture(r.paper);
        r.terrain_fade.deinit();
        rl.unloadTexture(r.visibility);
        r.screen.deinit();
        r.menu_icon.deinit();
        r.menu_title.deinit();
        rl.unloadRenderTexture(r.sun);
        rl.unloadRenderTexture(r.sun_static);
        if (r.lightning_depth) |depth| rl.unloadRenderTexture(depth);
        rl.unloadRenderTexture(r.lamp);
        rl.unloadShader(r.surface);
        r.grove.deinit();
        r.figures.deinit();
        ground_art.releaseGround();
        art.releaseGateway();
    }

    // Ground and vegetation depth is cached; each actor change starts from a copy of it.
    fn sunlightMap(r: *Renderer, actors: *const art.Actors, direction: V, target: V, rebuild_static: bool, area: *arena.Arena) rl.Matrix {
        const camera = directionalShadowCamera(direction, target);
        if (rebuild_static) _ = r.drawDirectionalDepth(r.sun_static, camera, .baked, actors, area);
        render_target.blit(r.sun_static.id, r.sun.id, sun_size, sun_size, render_target.depth_buffer_bit);
        return r.drawDirectionalDepth(r.sun, camera, .moving, actors, area);
    }

    fn directionalShadowCamera(direction: V, target: V) rl.Camera3D {
        return .{ .position = paper.along(target, direction, sun_distance), .target = target, .up = v(0, 1, 0), .fovy = sun_extent, .projection = .orthographic };
    }

    fn lightningMap(r: *Renderer, actors: *const art.Actors, direction: V, focus: V, area: *arena.Arena) !rl.Matrix {
        if (r.lightning_depth == null) r.lightning_depth = try depthTarget(lightning_size, lightning_size, false);
        const pass = r.beginShadowPass();
        defer pass.end();
        return r.drawDirectionalDepth(r.lightning_depth.?, directionalShadowCamera(direction, sunTarget(direction, focus)), .both, actors, area);
    }

    const DirectionalCasters = enum { baked, moving, both };

    fn drawDirectionalDepth(r: *Renderer, target: rl.RenderTexture2D, camera: rl.Camera3D, comptime casters: DirectionalCasters, actors: *const art.Actors, area: *arena.Arena) rl.Matrix {
        rl.beginTextureMode(target);
        defer rl.endTextureMode();
        if (casters != .moving) rl.clearBackground(.white);
        gl.rlSetClipPlanes(sun_near, sun_far);
        rl.beginMode3D(camera);
        defer rl.endMode3D();
        if (casters != .moving) {
            const scene = r.props(area);
            art.world(&r.grove, art.passView(scene), .sun, r.shadow, scene);
        }
        if (casters != .baked) r.castMovingShadows(actors, area);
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
        r.shadow_uniforms.put(r.shadow, .debrisTime, r.debris_time);
        return pass;
    }

    fn castMovingShadows(r: *Renderer, actors: *const art.Actors, area: *arena.Arena) void {
        actors.castShadows(&r.figures, null, r.shadow, r.shadow_uniforms);
        const view = art.passView(r.props(area));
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

    fn props(r: *const Renderer, area: *arena.Arena) art.Props {
        return if (r.scene) |scene| scene.props else art.Props.loaded(area);
    }

    fn lanternMap(r: *Renderer, actors: *const art.Actors, pos: V, area: *arena.Arena) void {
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
            actors.castLamp(&r.grove, &r.figures, .{ .origin = pos, .direction = face.direction, .near = lamp_near, .far = lamp_far }, r.shadow, r.shadow_uniforms, r.props(area));
            r.drawLiveShadows();
            rl.endMode3D();
        }
    }

    fn shadowChanges(r: *const Renderer, actors: *const art.Actors, direction: V, target: V) struct { sun: bool, static_sun: bool, lamp: bool } {
        // The lamp is attached to the hero pose. Camera changes, flashes,
        // translucent particles and smoke do not move any shadow caster.
        const live_moved = if (r.scene) |scene| scene.moved else false;
        const moved = live_moved or (if (r.previous_actors) |*previous| !std.meta.eql(previous.*, actors.*) else true);
        const static_sun = r.static_target == null or !std.meta.eql(r.static_target.?, target) or !std.meta.eql(r.previous_light, direction);
        return .{ .lamp = moved, .static_sun = static_sun, .sun = moved or static_sun };
    }

    fn drawShadows(r: *Renderer, actors: *const art.Actors, direction: V, held: V, focus: V, debris_time: f32, area: *arena.Arena) rl.Matrix {
        const target = sunTarget(direction, focus);
        const changed = r.shadowChanges(actors, direction, target);
        var sun_dirty = changed.sun;
        var lamp_dirty = changed.lamp and actors.rig.lantern;
        if (r.debris_time != debris_time and (r.debris_time >= 0 or debris_time >= 0)) {
            const shadow_view = if (sun_dirty) null else OrthoProjection.init(r.sunlight_matrix);
            for (r.grove.floating.items) |item| {
                if (item.hidden or !item.animated) continue;
                if (!sun_dirty) sun_dirty = OrthoProjection.seesSphere(&shadow_view.?, item.center, item.radius);
                if (actors.rig.lantern and !lamp_dirty) {
                    const delta = item.center.subtract(held);
                    lamp_dirty = @max(@abs(delta.x), @abs(delta.y), @abs(delta.z)) <= lamp_far + item.radius;
                }
                if (sun_dirty and (lamp_dirty or !actors.rig.lantern)) break;
            }
        }
        r.debris_time = debris_time;
        if (!sun_dirty and !lamp_dirty) return r.sunlight_matrix;
        frame_watch.count(.sun_cache, @intFromBool(changed.static_sun));
        frame_watch.count(.lamp, @intFromBool(lamp_dirty));
        const pass = r.beginShadowPass();
        defer pass.end();
        if (sun_dirty) {
            r.sunlight_matrix = r.sunlightMap(actors, direction, target, changed.static_sun, area);
            r.static_target = target;
            r.previous_light = direction;
        }
        if (lamp_dirty) r.lanternMap(actors, held, area);
        if (changed.lamp) r.previous_actors = actors.*;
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

    pub fn dropCachedShadows(r: *Renderer) void {
        r.static_target = null;
        r.previous_actors = null;
    }

    pub fn foeVisibility(r: *const Renderer) *const [game.foe_slots]f32 {
        return &r.previous_actors.?.visibility;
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
        r.dropCachedShadows();
    }

    pub fn loadPlayableMap(r: ?*Renderer, map: *const world.World, options: arena.Arena.PlayableOptions, area: *arena.Arena) !arena.Arena.PlayableArrival {
        const recipes = options.recipes orelse area.trunk_recipes;
        const arrival = try area.loadPlayablePrepared(map, options, MapPreparation{ .renderer = r, .map = map, .recipes = recipes }, MapPreparation.run);
        if (r) |renderer| renderer.dropCachedShadows();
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

    fn drawScenery(r: *Renderer, scene: art.Props, view: grove_mesh.View, actors: *const art.Actors) void {
        art.world(&r.grove, view, .view, r.surface, scene);
        r.grove.drawBoulders(r.surface, view, actors.boulderPoses(), .{ .surface = .{ .model = r.uniforms.get(.model), .opacity = r.uniforms.get(.boulderOpacity) } });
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
        r.set(.terrainPass, false);
        r.set(.solidFoe, true);
        r.drawDithered(&r.figures.mouths.mesh);
        r.drawDithered(&r.figures.vines.mesh);
        r.set(.solidFoe, false);
        r.set(.terrainPass, true);
    }

    fn drawWater(r: *Renderer, scene: art.Props, actors: *const art.Actors, view: @import("grove.zig").View, water: ground_art.VisibleWater, camera: rl.Camera3D, view_source: rl.Vector4, width: i32, height: i32, reflecting: bool) void {
        if (!reflecting) return ground_art.water(scene.ground, view, r.surface, null);
        const framebuffer = gl.rlGetActiveFramebuffer();
        const modelview = gl.rlGetMatrixModelview();
        const mirror = r.water_mirror.?;
        const mirror_w = mirror.texture.width;
        const mirror_h = mirror.texture.height;
        const pad = rl.Vector2.init(2 * @as(f32, mirror_warp_pixels) / @as(f32, @floatFromInt(mirror_w)), 0);
        var planes = water.levels.iterator(.{});
        while (planes.next()) |index| {
            const coverage = if (water.bounds[index]) |bounds| PixelRect.fromClipBounds(bounds.low.subtract(pad), bounds.high.add(pad), mirror_w, mirror_h) else null;
            const crop = coverage != null and (coverage.?.width < mirror_w or coverage.?.height < mirror_h);
            const level = ground_art.waterHeight(index);
            r.set(.waterPlane, level);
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
            ground_art.water(scene.ground, view, r.surface, index);
        }
    }

    fn drawGelAndEffects(r: *Renderer, g: *const Game, actors: *const art.Actors, effects: *const art.EffectLayers, area: *arena.Arena, region: ?*const OrthoProjection) void {
        paper.translucent(drawOpaqueFoeMeshes, .{ r, actors, &r.figures.membranes, region });
        gl.rlColorMask(true, true, true, false);
        paper.translucent(art.EffectLayers.draw, .{ effects, g, area, region, actors });
        r.set(.solidFoe, false);
    }

    fn drawOpaqueFoeMeshes(r: *Renderer, actors: *const art.Actors, meshes: *const [game.foe_slots]paper.Mesh, region: ?*const OrthoProjection) void {
        var bound = false;
        defer if (bound) paper.endVertexArrays();
        for (&actors.visibility, meshes, &actors.foes) |opacity, *mesh, *actor| {
            if (opacity < 1 or mesh.uploaded == 0) continue;
            if (region) |clip| if (!art.reachesRegion(clip, actor.*.?.bounds)) continue;
            if (!bound) {
                _ = paper.beginVertexArrays(r.surface, r.paper.id);
                bound = true;
            }
            mesh.drawBound();
        }
    }

    fn screenRegion(camera: rl.Camera3D, view_projection: rl.Matrix) ?OrthoProjection {
        if (camera.projection != .orthographic) return null;
        return .init(view_projection);
    }

    fn drawFoesAndEffects(r: *Renderer, g: *const Game, actors: *const art.Actors, camera: rl.Camera3D, faded: *const FadedFoes, area: *arena.Arena, screen: ?*const OrthoProjection) void {
        r.set(.solidFoe, true);
        r.drawOpaqueFoeMeshes(actors, &r.figures.foes, screen);
        r.drawDithered(&r.figures.golem_eyes);
        var effects: art.EffectLayers = undefined;
        effects.prepare(g, camera, r.props(area).braziers, &actors.visibility, area, screen, actors.fade);
        r.drawGelAndEffects(g, actors, &effects, area, screen);
        if (faded.layers == 0) return;
        var first: usize = 0;
        for (faded.batch_ends.constSlice()) |end| {
            r.compositeFoes(g, actors, &effects, faded.entries.constSlice()[first..end], area);
            first = end;
        }
    }

    fn compositeFoes(r: *Renderer, g: *const Game, actors: *const art.Actors, effects: *const art.EffectLayers, batch: []const FadedFoes.Entry, area: *arena.Arena) void {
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
            // The isolated shell needs coverage and front-surface depth even where
            // the background shows through. Store premultiplied RGB and true alpha.
            gl.rlSetBlendFactorsSeparate(gl.rl_src_alpha, gl.rl_one_minus_src_alpha, gl.rl_one, gl.rl_one_minus_src_alpha, gl.rl_func_add, gl.rl_func_add);
            rl.beginBlendMode(.custom_separate);
            actors.drawMembrane(foe, &r.figures, r.surface, r.paper.id);
            rl.endBlendMode();
            // Foreground gel and effects belong in both the occupied and empty versions
            // of this pixel. The isolated foe depth rejects anything behind it, and the
            // premultiplied blend weights the rest by the layer's own coverage.
            r.set(.premultiply, true);
            gl.rlSetBlendFactorsSeparate(gl.rl_dst_alpha, gl.rl_one_minus_src_alpha, gl.rl_zero, gl.rl_one, gl.rl_func_add, gl.rl_func_add);
            rl.beginBlendMode(.custom_separate);
            gl.rlColorMask(true, true, true, false);
            r.drawGelAndEffects(g, actors, effects, area, if (entry.region) |*clip| clip else null);
            rl.endBlendMode();
            r.set(.premultiply, false);
        }
        gl.rlEnableFramebuffer(scene);
        gl.rlScissor(region.x, region.y, region.width, region.height);
        rl.beginShaderMode(r.composite);
        const active: i32 = @intCast(count);
        r.layer_uniforms.put(r.composite, .layerCount, active);
        r.layer_uniforms.putArray(r.composite, .@"opacity[0]", opacities[0..count]);
        r.layer_uniforms.putArray(r.composite, .@"bounds[0]", limits[0..count]);
        for (r.layers[0..count], 0..) |optional, i| {
            const layer = optional.?.target;
            bindLayer(i, layer.texture.id, layer.depth.id);
        }
        // Each rank still tests against opaque scene geometry. Foe layers
        // blend back-to-front in the order of their actual surfaces at this pixel.
        gl.rlDisableDepthMask();
        const ranks = compositeRanks(rectangles[0..count]);
        if (ranks == 1 and splitFoeScissors(rectangles[0..count], region)) {
            r.layer_uniforms.put(r.composite, .rank, @as(i32, 0));
            for (batch) |entry| {
                const rect = entry.rect;
                gl.rlScissor(rect.x, rect.y, rect.width, rect.height);
                drawCompositeTriangle();
            }
        } else for (0..ranks) |i| {
            r.layer_uniforms.put(r.composite, .rank, @as(i32, @intCast(i)));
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
            const next = try rl.loadTextureFromImage(.{
                .data = mask.pixels.ptr,
                .width = @intCast(width),
                .height = @intCast(height),
                .mipmaps = 1,
                .format = .uncompressed_r8g8b8a8,
            });
            rl.setTextureFilter(next, .bilinear);
            rl.setTextureWrap(next, .clamp);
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

    pub fn presentFrozen(r: *Renderer, settings: *const retro.Settings, fx_time: f32, desaturation: f32) !void {
        // A film-only edit can enable the post-processing shader on an existing raster.
        try r.screen.prepare(settings);
        try r.screen.presentScene(settings, fx_time, desaturation);
        frame_watch.lap(.film);
    }

    pub fn draw(r: *Renderer, g: *const Game, camera: rl.Camera3D, clock: f32, settings: *const retro.Settings, fx_time: f32, looks: wardrobe.Looks, area: *arena.Arena) !void {
        const phase = if (r.scene == null) @import("driver.zig").lightPhase(clock, area) else clock;
        // The editor rebakes changed recipes on its worker while the old meshes keep drawing.
        if (r.scene == null and try r.grove.apply(looks.generators, area.groundMap())) {
            area.applyTrunks(looks.generators);
            r.dropCachedShadows();
            frame_watch.count(.rebake, 1);
        }
        try r.uploadMap(area);
        try r.uploadGround(area);
        try r.materials.apply(r.surface, looks, area.cuts());
        const filtered = settings.active();
        try r.screen.prepare(settings);
        const outdoors = r.scene == null and !area.underground();
        const overcast = if (outdoors) g.weather.cloudCover() else 0;
        const air = environment(phase).underClouds(overcast);
        const fade = try r.updateVisibility(g, area);
        var actors: art.Actors = undefined;
        actors.prepare(g, fade, if (r.scene) |scene| .{ .bridges = scene.bridges, .gates = scene.props.gates } else null, area);
        try r.figures.build(&actors, g);
        try r.figures.buildGolemEyes(g, &actors, area);
        const w = if (filtered) r.screen.target.?.texture.width else rl.getRenderWidth();
        const h = if (filtered) r.screen.target.?.texture.height else rl.getRenderHeight();
        try r.prepareFigureMask(w, h);
        const held = actors.lantern();
        const rain: Rain = if (outdoors) g.weather.landing() else .{};
        const flash: weather.Lightning = if (outdoors) g.weather.lightning() else .{};
        gl.rlDisableBackfaceCulling();
        errdefer gl.rlEnableBackfaceCulling();
        const focus = v(camera.target.x, 0, camera.target.z);
        // Shading follows the clock continuously; the shadow map steps, so its static casters stay cached between steps.
        const shadow_direction = environment(@floor(phase * sun_steps) / sun_steps).direction;
        frame_watch.lap(.prep);
        const debris_time = if (r.scene == null) g.time else -1;
        const light_matrix = r.drawShadows(&actors, shadow_direction, held, focus, debris_time, area);
        if (flash.power > 0) r.set(.lightningVP, try r.lightningMap(&actors, flash.direction, focus, area));
        frame_watch.lap(.shadows);
        if (filtered) {
            r.screen.setFocus(camera, g.focusPoint());
            r.screen.begin(.black);
        }
        r.set(.sunlightVP, light_matrix);
        r.set(.lightDirection, air.direction);
        r.set(.lightning, rl.Vector4.init(flash.direction.x, flash.direction.y, flash.direction.z, flash.power));
        r.set(.directColor, air.direct);
        r.set(.rain, @as(rl.Vector3, @bitCast(rain)));
        r.set(.overcast, overcast);
        r.set(.ambientColor, air.ambient);
        r.set(.daylight, air.day);
        r.set(.fogColor, air.mist);
        r.set(.lantern, held);
        r.set(.lanternEnabled, @as(i32, @intFromBool(g.lantern)));
        var lights: std.BoundedArray(rl.Vector4, pickup_light_capacity) = .{};
        for (g.items.constSlice()) |pickup| if (pickupLight(g, pickup, fade, area)) |light| lights.appendAssumeCapacity(light);
        for (g.chests.constSlice()) |*chest| if (chestPickupLight(g, chest, fade, area)) |light| lights.appendAssumeCapacity(light);
        r.set(.itemCount, @as(i32, @intCast(lights.len)));
        r.uniforms.putArray(r.surface, .@"itemLights[0]", lights.constSlice());
        var crystals = art.shownCrystals(g, fade, area);
        var crystal_lights: [game.crystal_capacity + regal_light_capacity]rl.Vector4 = undefined;
        for (crystals.constSlice(), crystal_lights[0..crystals.len]) |*c, *light| {
            const at = c.pose.center;
            light.* = rl.Vector4.init(at.x, at.y, at.z, crystal_model.lightPower(c.glow, c.opacity));
        }
        var crystal_count: usize = crystals.len;
        for (&actors.foes, &actors.visibility) |*maybe, opacity| {
            if (crystal_count == crystal_lights.len) break;
            const foe = if (maybe.*) |*actor| actor.pose else continue;
            if (foe != .slime or !foe.slime.regal or foe.slime.crown_glow == 0) continue;
            const at = foe.slime.crownGlowCenter();
            crystal_lights[crystal_count] = rl.Vector4.init(at.x, at.y, at.z, regal_light_power * opacity * foe.slime.crown_glow);
            crystal_count += 1;
        }
        r.set(.crystalCount, @as(i32, @intCast(crystal_count)));
        r.uniforms.putArray(r.surface, .@"crystalLights[0]", crystal_lights[0..crystal_count]);
        const wakes = wakeRings(&g.fx, &g.vision, fade);
        r.set(.wakeCount, @as(i32, @intCast(wakes.len)));
        r.uniforms.putArray(r.surface, .@"wakeRings[0]", std.mem.bytesAsSlice(rl.Vector4, std.mem.sliceAsBytes(wakes.constSlice())));
        r.set(.eye, camera.position);
        r.set(.time, fx_time);
        r.set(.debrisTime, debris_time);
        const perspective = camera.projection == .perspective;
        const toward_eye = if (perspective) camera.position else rl.math.vector3Negate(render_target.cameraForward(camera));
        const view_source = rl.Vector4.init(toward_eye.x, toward_eye.y, toward_eye.z, @floatFromInt(@intFromBool(perspective)));
        r.set(.viewSource, view_source);
        r.set(.sightCircle, v(g.pos.x, g.pos.z, g.vision.reach));
        r.set(.playView, r.scene == null);
        rl.beginMode3D(camera);
        if (filtered) r.screen.matchWindowAspect();
        const view_projection = render_target.activeViewProjection();
        const faded = FadedFoes.project(&actors, camera, view_projection, w, h);
        if (frame_watch.on) {
            var shown: usize = 0;
            for (actors.visibility) |opacity| shown += @intFromBool(opacity > 0);
            frame_watch.count(.foes, shown);
            frame_watch.count(.faded, faded.layers);
        }
        const scene_props = r.props(area);
        const scene_view = art.passView(scene_props);
        const water = ground_art.waterInView(scene_props.ground, scene_view);
        const has_water = water.levels.count() != 0;
        const region = screenRegion(camera, view_projection);
        const screen = if (region) |*s| s else null;
        const fly_groups = if (r.scene) |scene| scene.fireflies else area.fireflies();
        const fireflies = firefly.gather(fly_groups, if (r.scene == null) g.pos else null, g.time, vision.hourOf(clock), area, screen);
        r.set(.fireflyCount, @as(i32, @intCast(fireflies.len)));
        if (firefly.lightBounds(fireflies.constSlice())) |bounds| {
            r.set(.fireflyBounds, bounds);
            r.uniforms.putArray(r.surface, .@"fireflyLights[0]", fireflies.constSlice());
        }
        const water_factors = looks.water.factors();
        const reflecting = water_factors.reflection > 0;
        {
            errdefer {
                rl.endMode3D();
                if (filtered) rl.endTextureMode();
            }
            try r.figures.buildFish(g, fade, screen);
            try r.prepareTargets(w, h, faded.layers, has_water, has_water and reflecting);
        }
        rl.beginShaderMode(r.surface);
        const figure_bounds: ?PixelRect = if (r.figures.hero_bounds) |bounds| blk: {
            if (perspective) break :blk .{ .x = 0, .y = 0, .width = w, .height = h };
            const projection = OrthoProjection.init(view_projection);
            break :blk PixelRect.forExtents(projection.box(bounds), w, h);
        } else null;
        r.drawFigureMask(figure_bounds);
        r.set(.terrainPass, true);
        r.drawScenery(scene_props, scene_view, &actors);
        r.set(.terrainPass, false);
        frame_watch.lap(.world);
        if (r.figures.fish.uploaded != 0) {
            r.set(.solidFoe, true);
            r.set(.submergedFish, true);
            r.drawDithered(&r.figures.fish);
            r.set(.submergedFish, false);
            r.set(.solidFoe, false);
        }
        r.set(.terrainPass, true);
        gl.rlColorMask(true, true, true, false);
        if (has_water) {
            r.backdrop.?.capture();
            r.set(.worldFromClip, rl.math.matrixInvert(view_projection));
            r.set(.sceneSize, rl.Vector2.init(@floatFromInt(w), @floatFromInt(h)));
            r.set(.waterLook, @as(rl.Vector4, @bitCast(water_factors)));
            r.set(.reflectionFadeHeight, looks.water.fade_height);
            r.drawWater(scene_props, &actors, scene_view, water, camera, view_source, w, h, reflecting);
        }
        r.set(.terrainPass, false);
        frame_watch.lap(.water);
        r.set(.solidFoe, true);
        r.drawDithered(&r.figures.hero);
        r.set(.solidFoe, false);
        r.drawDithered(&r.figures.birds.mesh);
        r.drawDithered(&r.figures.rats.mesh);
        r.drawDithered(&r.figures.flyers.mesh);
        const braziers = r.props(area).braziers;
        art.drawCoals(g.time, braziers, screen);
        gl.rlDrawRenderBatchActive();
        frame_watch.lap(.figures);
        r.set(.flamePass, true);
        r.set(.time, g.time);
        paper.translucent(art.drawFlames, .{ camera, braziers, screen });
        r.set(.flamePass, false);
        r.set(.time, fx_time);
        frame_watch.lap(.fires);
        r.drawFoesAndEffects(g, &actors, camera, &faded, area, screen);
        frame_watch.lap(.foes);
        gl.rlColorMask(true, true, true, true);
        rl.endShaderMode();
        if (crystals.len > 0) {
            paper.colorOnly(art.drawCrystalGems, .{ crystals.slice(), camera });
            paper.translucentColor(art.drawCrystalMotes, .{ crystals.constSlice(), g.time });
        }
        if (lights.len > 0) {
            paper.translucentColor(art.drawPickupGlows, .{ lights.constSlice(), g.time });
        }
        if (outdoors) {
            const fog = g.weather.fogCover(phase);
            if (fog > 0) @import("weather_fog.zig").draw(g.pos, camera, g.time, fog, air.mist, &g.vision, fade, area);
        }
        if (fireflies.len > 0) paper.translucentColor(firefly.draw, .{fireflies.constSlice()});
        if (outdoors) weather.draw(g.weather, g.pos, camera, flash.power, &g.vision, fade, air.direction, vision.sunElevation(phase), area);
        if (r.scene) |scene| if (scene.overlay) |overlay| overlay.draw(overlay.ctx);
        rl.endMode3D();
        gl.rlEnableBackfaceCulling();
        frame_watch.lap(.sky);
        if (filtered) rl.endTextureMode();
        const desaturation = g.fallProgress();
        if (filtered or desaturation > 0) {
            try r.screen.presentScene(settings, fx_time, desaturation);
            frame_watch.lap(.film);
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

pub fn checkFoeLayers(r: *Renderer, area: *arena.Arena) !void {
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
    // Isolate compositing from the change in illumination a fading caster produces.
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
    const at = area.braziers()[0].pos;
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
    const camera = game.playCamera(center, 2.8);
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
                const faded = FadedFoes.project(s.actors, s.camera, projection, side, side);
                const screen = Renderer.screenRegion(s.camera, projection);
                s.probe.drawFoesAndEffects(s.g, s.actors, s.camera, &faded, s.area, if (screen) |*clip| clip else null);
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
const regal_light_capacity = 4;
const regal_light_power: f32 = 0.55;
const pickup_light_reach: f32 = 1.85;
const pickup_light_color = [3]f32{ 0.67, 0.75, 0.84 };

const wake_sheet: f32 = 0.01;
const WakeRing = extern struct {
    x: f32,
    y: f32,
    z: f32,
    seed: f32,
    radius: f32,
    strength: f32,
    footstep: f32,
    pad1: f32 = 0,

    const stride = @divExact(@sizeOf(WakeRing), @sizeOf(rl.Vector4));
};
const Wakes = std.BoundedArray(WakeRing, fx.Effects.ripple_capacity);

fn wakeRings(effects: *const fx.Effects, sight: *const vision.Vision, fade: ?*const vision.TerrainFade) Wakes {
    var rings: Wakes = .{};
    for (&effects.ripples) |*r| {
        const strength = r.opacity() * sight.groundRenderOpacity(r.pos, fade);
        if (strength == 0) continue;
        rings.appendAssumeCapacity(.{
            .x = r.pos.x, .y = r.pos.y, .z = r.pos.z, .seed = r.seed,
            .radius = r.radius(), .strength = strength, .footstep = if (r.source == .footstep) 1 else 0,
        });
    }
    return rings;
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
    try std.testing.expectEqual(@as(usize, 0), wakeRings(&effects, &sight, null).len);
    effects.update(effects.ripples[0].span * 0.3, area);
    const rings = wakeRings(&effects, &sight, null);
    try std.testing.expectEqual(@as(usize, 1), rings.len);
    const near = effects.ripples[0];
    const seen = sight.groundRenderOpacity(near.pos, null);
    try std.testing.expect(seen > 0 and seen < 1);
    try std.testing.expectEqual(WakeRing{
        .x = near.pos.x,
        .y = near.pos.y,
        .z = near.pos.z,
        .seed = near.seed,
        .radius = near.radius(),
        .strength = near.opacity() * seen,
        .footstep = 1,
    }, rings.constSlice()[0]);
    effects.update(effects.ripples[0].span, area);
    try std.testing.expectEqual(@as(usize, 0), wakeRings(&effects, &sight, null).len);
}

fn pickupLight(g: *const Game, pickup: game.GroundPickup, fade: ?*const vision.TerrainFade, area: *arena.Arena) ?rl.Vector4 {
    const opacity = art.visibleOpacity(g, pickup.pos, pickup.opacity(g.time), fade, area);
    if (opacity == 0) return null;
    const center = art.crackedSoulCenter(pickup.pos);
    return rl.Vector4.init(center.x, center.y, center.z, opacity);
}

fn chestPickupLight(g: *const Game, chest: *const game.Chest, fade: ?*const vision.TerrainFade, area: *arena.Arena) ?rl.Vector4 {
    const foot = v(chest.at.x, chest.at.y, chest.at.z);
    const opacity = art.visibleOpacity(g, foot, chest.itemOpacity(g.time), fade, area);
    if (opacity == 0) return null;
    const inner = chest.at.turn.apply(0, -chest_model.half_depth / 3);
    const y = arena.floor_y + foot.y + chest_model.body_height - 0.035;
    return .init(foot.x + inner.x, y, foot.z + inner.y, opacity);
}

test "sword chests use the standard pickup glow through reveal and collection" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    var chest = game.Chest{ .at = arena.chestOf(.{ .kind = .chest, .x = g.pos.x, .z = g.pos.z, .yaw = 90, .loot = .one(.sword) }) };
    try std.testing.expect(chestPickupLight(&g, &chest, null, area) == null);
    chest.opened = g.time;
    g.time += chest_model.open_time * 0.75;
    const reveal = chestPickupLight(&g, &chest, null, area).?;
    try std.testing.expect(reveal.w > 0 and reveal.w < 1);
    var soul_chest = chest;
    soul_chest.at.loot = .default;
    try std.testing.expectEqual(reveal, chestPickupLight(&g, &soul_chest, null, area).?);
    g.time += chest_model.open_time;
    chest.collected = g.time;
    g.time += vision.TerrainFade.seconds / 2;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), chestPickupLight(&g, &chest, null, area).?.w, 0.0001);
    g.time += vision.TerrainFade.seconds;
    try std.testing.expect(chestPickupLight(&g, &chest, null, area) == null);
}

test "pickup and its ground light share partial sight and collection opacity" {
    var map = world.World{};
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.load(&map);
    var g = Game.fresh(area);
    g.vision.setPhase(vision.midnight, null);
    var pickup = game.GroundPickup{ .pos = g.pos };
    pickup.pos.x += g.vision.reach * 0.75;
    const partial = pickupLight(&g, pickup, null, area).?.w;
    try std.testing.expect(partial > 0 and partial < 1);
    pickup.collected = g.time;
    g.time += vision.TerrainFade.seconds / 2;
    try std.testing.expectApproxEqAbs(partial / 2, pickupLight(&g, pickup, null, area).?.w, 0.0001);
    pickup.pos.x += g.vision.reach;
    try std.testing.expect(pickupLight(&g, pickup, null, area) == null);
}

test "offscreen fades do not split visible foes across batches" {
    var actors: art.Actors = undefined;
    actors.visibility = @splat(0);
    const count = max_layers + 1;
    for (0..count) |i| {
        actors.visibility[i] = 0.5;
        const x: f32 = if (i == 0 or i == max_layers) 0 else 100;
        actors.foes[i] = .at(.{ .pib = .{ .pos = v(x, 0, @floatFromInt(i)), .face = v(0, 0, 1) } });
    }
    var camera = rl.Camera3D{ .position = v(0, 0, 15), .target = v(0, 0, 0), .up = v(0, 1, 0), .fovy = 10, .projection = .orthographic };
    const view = rl.math.matrixLookAt(camera.position, camera.target, camera.up);
    const matrix = rl.math.matrixMultiply(view, rl.math.matrixOrtho(-5, 5, -5, 5, 0.1, 50));
    const faded = FadedFoes.project(&actors, camera, matrix, 256, 256);
    try std.testing.expectEqual(@as(usize, 2), faded.entries.len);
    try std.testing.expectEqual(@as(usize, 2), faded.layers);
    try std.testing.expectEqual(@as(usize, 0), faded.entries.constSlice()[0].foe);
    try std.testing.expectEqual(max_layers, faded.entries.constSlice()[1].foe);
    try std.testing.expectEqual(faded.entries.constSlice()[0].rect, faded.entries.constSlice()[1].rect);
    actors.visibility[0] = 0;
    actors.visibility[max_layers] = 0;
    try std.testing.expectEqual(@as(usize, 0), FadedFoes.project(&actors, camera, matrix, 256, 256).layers);
    camera.projection = .perspective;
    try std.testing.expectEqual(max_layers - 1, FadedFoes.project(&actors, camera, matrix, 256, 256).layers);
}

test "visible foes that can overlap stay in the same compositing batch" {
    var faded = FadedFoes{};
    for (0..max_layers + 1) |i| {
        const x = if (i == max_layers) 2 else @as(i32, @intCast(i)) * 8;
        faded.entries.appendAssumeCapacity(.{
            .foe = i,
            .rect = .{ .x = x, .y = 0, .width = 4, .height = 4 },
            .region = null,
            .depth = @floatFromInt(max_layers - i),
        });
    }
    faded.arrangeBatches();
    try std.testing.expectEqualSlices(usize, &.{ max_layers, max_layers + 1 }, faded.batch_ends.constSlice());
    try std.testing.expectEqual(@as(usize, 0), faded.entries.constSlice()[0].foe);
    try std.testing.expectEqual(max_layers, faded.entries.constSlice()[1].foe);
}

test "the opaque membrane pass skips hidden, faded, empty and clipped meshes without GL" {
    var r: Renderer = undefined;
    r.figures.membranes = @splat(.{});
    var actors: art.Actors = undefined;
    actors.foes = @splat(null);
    actors.visibility = @splat(0);

    r.drawOpaqueFoeMeshes(&actors, &r.figures.membranes, null);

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
    const region = projection;
    try std.testing.expect(art.reachesRegion(&region, actors.foes[1].?.bounds));
    try std.testing.expect(!art.reachesRegion(&region, actors.foes[3].?.bounds));
    r.drawOpaqueFoeMeshes(&actors, &r.figures.membranes, &region);
}

test "fade layer clips orthographic silhouettes in framebuffer pixels" {
    const view = rl.math.matrixLookAt(v(1, 2, 3), v(1, 2, 0), v(0, 1, 0));
    const projection = rl.math.matrixOrtho(-4, 4, -2, 2, 0.1, 20);
    const m = OrthoProjection.init(rl.math.matrixMultiply(view, projection));
    inline for (.{ .{ 800, 400 }, .{ 320, 144 } }) |size| {
        const w, const h = size;
        const rect = PixelRect.forSphere(m, v(3, 1, 0), 0.5, w, h).?;
        try std.testing.expectEqual(PixelRect{
            .x = w * 11 / 16 - 1,
            .y = h / 8 - 1,
            .width = w / 8 + 2,
            .height = h / 4 + 2,
        }, rect);
        const corner = PixelRect.forSphere(m, v(-3, 4, 0), 0.5, w, h).?;
        try std.testing.expectEqual(@as(i32, 0), corner.x);
        try std.testing.expectEqual(@as(i32, h), corner.y + corner.height);
        try std.testing.expect(PixelRect.forSphere(m, v(7, 2, 0), 0.5, w, h) == null);
    }
}

test "a fade layer's region keeps exactly the effects whose pixels can reach its rectangle" {
    const view = rl.math.matrixLookAt(v(1, 2, 3), v(1, 2, 0), v(0, 1, 0));
    const m = OrthoProjection.init(rl.math.matrixMultiply(view, rl.math.matrixOrtho(-4, 4, -2, 2, 0.1, 20)));
    const w = 800;
    const h = 400;
    const rect = PixelRect.forSphere(m, v(3, 1, 0), 0.5, w, h).?;
    const region = rect.region(m, w, h);
    var kept: usize = 0;
    var culled: usize = 0;
    for (0..41) |i| for (0..21) |j| {
        const at = v(-3 + 0.2 * @as(f32, @floatFromInt(i)), 0.2 * @as(f32, @floatFromInt(j)), 0);
        const effect = paper.Bounds{ .center = at, .radius = 0.3 };
        const center = PixelRect.forSphere(m, at, 0, w, h).?;
        const inside = center.x >= rect.x and center.x + center.width <= rect.x + rect.width and center.y >= rect.y and center.y + center.height <= rect.y + rect.height;
        if (inside) {
            try std.testing.expect(art.reachesRegion(&region, effect));
            kept += 1;
        }
        const pixels = PixelRect.forSphere(m, at, effect.radius, w, h).?;
        if (pixels.x >= rect.x + rect.width or rect.x >= pixels.x + pixels.width or pixels.y >= rect.y + rect.height or rect.y >= pixels.y + pixels.height) {
            try std.testing.expect(!art.reachesRegion(&region, effect));
            culled += 1;
        }
    };
    try std.testing.expect(kept > 0 and culled > 0);
}

test "shadow maps follow weapon poses and light direction independently of cosmetic effects" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    // A pib holds still between frames; a slime's idle breathing is a real caster change.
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
    r.previous_actors = actors;
    g.time += 1;
    g.shake = 1;
    g.flash = 0.4;
    actors = art.Actors.init(&g, area);
    try std.testing.expect(!r.shadowChanges(&actors, sun, target).sun);
    const panned = r.shadowChanges(&actors, sun, v(target.x + 2, target.y, target.z));
    try std.testing.expect(panned.static_sun and panned.sun and !panned.lamp);
    r.scene = .{ .props = art.Props.loaded(area), .moved = true };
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
    r.previous_actors = art.Actors.init(&g, area);
    g.foes[0].timer -= 0.02;
    actors = art.Actors.init(&g, area);
    const tell = r.shadowChanges(&actors, sun, target);
    try std.testing.expect(tell.sun and tell.lamp);
    r.previous_actors = actors;
    g.foes[0].hp = 0;
    actors = art.Actors.init(&g, area);
    try std.testing.expect(r.shadowChanges(&actors, sun, target).lamp);

    var gate = arena.gateOf(.{ .kind = .iron_gate, .x = 0, .z = 1 });
    actors.prepare(&g, null, .{ .bridges = &.{}, .gates = &.{gate} }, area);
    r.previous_actors = actors;
    gate.x += 1;
    actors.prepare(&g, null, .{ .bridges = &.{}, .gates = &.{gate} }, area);
    const gate_move = r.shadowChanges(&actors, sun, target);
    try std.testing.expect(gate_move.sun and gate_move.lamp and !gate_move.static_sun);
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

test "flat floor sight passes below lifted masonry and trunks" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var w = world.World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .tree, .x = 3, .z = 1, .scale = world.min_scale, .lift = -world.max_lift });
    _ = try w.add(.{ .kind = .tree, .x = -3, .z = 1 });
    _ = try w.add(.{ .kind = .tree, .x = 0, .z = 1, .lift = world.max_lift });
    _ = try w.add(.{ .kind = .pier, .x = 6, .z = 1, .lift = world.max_lift, .shape = .{ .w = 0.7, .d = 0.5, .top = 2 } });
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
    p.lean = world.max_lean;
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
    try std.testing.expectEqual(MapCounts{ .groundBlockCount = 0, .trunkCount = 0 }, editor_data.counts);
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

fn binnedAt(texels: [][4]f32, width: usize, table: BinTable, tx: usize, tz: usize) []const f32 {
    const binned = std.mem.bytesAsSlice(f32, std.mem.sliceAsBytes(texels[width * map_rows ..]));
    const run = binTable(binned, table)[2 * (tz * bin_tiles + tx) ..];
    const start: usize = @intFromFloat(run[0]);
    const count: usize = @intFromFloat(run[1]);
    return binEntries(binned)[start..][0..count];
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
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.load(&map);
    const serial = area.groundMap().serial;

    try std.testing.expect(area.startBoulders(west_id));
    _ = area.advanceBoulders(null, arena.DropBoulder.fall_time);
    var r: Renderer = undefined;
    r.map_data = std.mem.zeroes(rl.Texture2D);
    r.map_packing = .play;
    r.map_revision = area.sightRevision();
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    try std.testing.expectEqual(@as(f32, -2), area.sightBlocksAt(flat_sight_eye, .observer)[0].x);

    area.resetBoulders();
    try std.testing.expect(area.startBoulders(east_id));
    _ = area.advanceBoulders(null, arena.DropBoulder.fall_time);
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    try std.testing.expectEqual(serial, area.groundMap().serial);
    try std.testing.expectEqual(@as(f32, 2), area.sightBlocksAt(flat_sight_eye, .observer)[0].x);
    try std.testing.expect(!r.mapIsCurrent(area.sightRevision(), .play));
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
    var props = art.Props.loaded(area);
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
