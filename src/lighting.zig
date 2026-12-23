const std = @import("std");
const map_format = @import("map_format.zig");
const map_names = @import("map_names.zig");
const placement = @import("placement.zig");
const rl = @import("raylib");
const frame_watch = @import("frame_watch.zig");
const imp = @import("fire_imp.zig");
const art = @import("art.zig");
const ground_art = @import("ground_art.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const foe_layers = @import("foe_layers.zig");
const lighting_map = @import("lighting_map.zig");
const stone_art = @import("stone_art.zig");
const effects_art = @import("effects_art.zig");
const hazard_art = @import("lantern_hazard_art.zig");
const retro = @import("retro.zig");
const game = @import("game.zig");
const play_camera = @import("play_camera.zig");
const wardrobe = @import("wardrobe.zig");
const weather = @import("weather.zig");
const paper = @import("paper.zig");
const crystalline_bud = @import("crystalline_bud.zig");
const firefly = @import("firefly.zig");
const mother_lantern = @import("mother_lantern.zig");
const foliage = @import("foliage.zig");
const vision = @import("vision.zig");
const map_settings = @import("map_settings.zig");
const world = @import("world.zig");
const render_target = @import("render_target.zig");
const cavern = @import("cavern.zig");
const grove_mesh = @import("grove.zig");
const lighting_lights = @import("lighting_lights.zig");
const lighting_shaders = @import("lighting_shaders.zig");

const MapRow = lighting_map.MapRow;
const bin_tiles = lighting_map.bin_tiles;
const binTile = lighting_map.binTile;
const binnedAt = lighting_map.binnedAt;
const mapRow = lighting_map.mapRow;
const GroundPlane = lighting_map.GroundPlane;
const GroundRows = lighting_map.GroundRows;
const ShapeTexel = lighting_map.ShapeTexel;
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
pub const sun_near = 0.1;
const sun_distance = 40.0;
pub const sun_far = 2 * sun_distance;
pub const sun_extent = 46.0;
const lightning_size = 1024;
const face_size = 512;
pub const lamp_near = 0.24;
pub const lamp_far = 8.0;
const fire_range = lighting_map.fire_range;
comptime {
    std.debug.assert(fire_range <= lamp_far);
}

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

const depthTarget = render_target.depthTarget;
const loadShader = render_target.loadShader;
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

pub const Uniform = enum { sunlightVP, lightningVP, lightning, lightDirection, directColor, ambientColor, daylight, fogColor, lantern, lanternEnabled, itemCount, itemBounds, crystalCount, glowCount, glowBounds, fireflyCount, fireflyBounds, wakeCount, wakeBounds, locationCount, sightCircle, solidFoe, wallFog, premultiply, eye, viewSource, worldFromClip, terrainPass, figureMask, figureBounds, playView, portraitCrystal, groundFlat, groundLowest, groundExtent, visionScale, groundBlockCount, trunkCount, brazierCount, model, time, flamePass, rain, overcast, actorDither, boulderOpacity, submergedFish, sceneryTime, breeze, treadCount, treadArea, @"treads[0]", liveDebrisAnchor, mirrorPass, waterPlane, skyboxLook, waterLook, reflectionFadeHeight, sceneSize };
const SkyUniform = enum { forward, right, up, resolution, lightDirection, daylight, twilight, overcast, time, skyTint, cloudAndStar };
const Uniforms = render_target.Locations(Uniform);
const LayerUniform = enum { @"opacity[0]", @"bounds[0]", layerCount, rank };

pub const atlas_columns = 3;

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

fn lampReaches(lamp: V, pos: V, radius: f32) bool {
    const delta = pos.subtract(lamp);
    return @max(@abs(delta.x), @abs(delta.y), @abs(delta.z)) <= lamp_far + radius;
}

const Rain = weather.Weather.Landing;
pub const mirror_warp_pixels = 1;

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
    buds: art.Fixtures(crystalline_bud.Figure, lighting_lights.bud_light_capacity, crystalline_bud.Figure.append) = .{},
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
        const lamp = try depthTarget(face_size * atlas_columns, face_size * lighting_shaders.atlas_rows, false);
        errdefer rl.unloadRenderTexture(lamp);
        const surface = try loadShader(render_target.glsl(paper.anchor_glsl ++ lighting_shaders.scenery_time_glsl ++ foliage.glsl ++ lighting_shaders.debris_motion ++ @import("great_twinned_toad.zig").motion_glsl ++ @embedFile("surface.vert")), lighting_shaders.surface_fragment, error.SurfaceShaderFailed);
        errdefer rl.unloadShader(surface);
        const sky = try loadShader(null, render_target.glsl(@embedFile("crystal_sky.frag")), error.SkyShaderFailed);
        errdefer rl.unloadShader(sky);
        const sky_uniforms = try render_target.requireLocations(SkyUniform, sky);
        const shadow = try loadShader(render_target.glsl(paper.anchor_glsl ++ lighting_shaders.scenery_time_glsl ++ lighting_shaders.debris_motion ++ @embedFile("shadow.vert")), lighting_shaders.shadow_fragment, error.ShadowShaderFailed);
        errdefer rl.unloadShader(shadow);
        const composite = try loadShader(render_target.glsl(@embedFile("foe_layer.vert")), lighting_shaders.layer_fragment, error.LayerShaderFailed);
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
        comptime std.debug.assert(lighting_lights.texelStride(std.meta.Elem(@TypeOf(texels))) == 1);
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
        for (lighting_shaders.cube_faces, 0..) |face, i| {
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

    pub fn prepareLayers(r: *Renderer, width: i32, height: i32, needed: usize) !void {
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

    pub fn prepareTargets(r: *Renderer, width: i32, height: i32, layers: usize, needs_backdrop: bool, needs_mirror: bool) !void {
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

    pub fn set(r: *const Renderer, uniform: Uniform, value: anytype) void {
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

    pub fn bindSceneSamplers(r: *const Renderer) void {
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

    pub fn screenRegion(camera: rl.Camera3D, view_projection: rl.Matrix) grove_mesh.View {
        return .of(camera.projection == .orthographic, view_projection);
    }

    pub fn drawFoesAndEffects(r: *Renderer, g: *const Game, actors: *const art.Actors, camera: rl.Camera3D, faded: *const FadedFoes, hazard_visibility: hazard_art.Visibility, area: *arena.Arena, screen: *const grove_mesh.View) void {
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

    fn skyTint(look: map_settings.Skybox) V {
        return v(look.red, look.green, look.blue).scale(0.01);
    }

    const SkyPreview = struct {
        look: map_settings.Skybox,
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

    fn drawSky(r: *Renderer, camera: rl.Camera3D, w: i32, h: i32, aspect: f32, air: Air, overcast: f32, phase: f32, time: f32, look: map_settings.Skybox) void {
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
        var lights: lighting_lights.PlacedLights = undefined;
        lights.gather(g, actors, fade, &looks, area, portrait);
        try r.buds.build(&lights.buds);
        const locations = if (r.scene) |scene| scene.location_lights else area.locationLights();
        try r.uploadMap(area, lighting_lights.lightRowsWidth(lights.glows.len, locations));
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
                r.setPlacedLights(&lights, lighting_lights.wakeRings(&g.fx, &g.vision, fade));
                const pools = lighting_lights.LocationLights.gather(locations, vision.hourOf(clock), light_view);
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
        r.uniforms.putArray(r.surface, .@"treads[0]", lighting_lights.shaderPairs(treads.list.constSlice()));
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

    fn setPlacedLights(r: *Renderer, lights: *const lighting_lights.PlacedLights, wakes: lighting_lights.Wakes) void {
        r.set(.itemCount, lights.pickups.len);
        if (lighting_lights.lightBounds(lights.pickups.constSlice(), lighting_lights.pickup_light_reach)) |bounds| {
            r.set(.itemBounds, bounds);
            r.uploadMapRow(.pickup_light, lights.pickups.constSlice());
        }
        r.set(.crystalCount, lights.crystal_lights.len);
        r.uploadMapRow(.crystal_light, lights.crystal_lights.constSlice());
        r.set(.glowCount, lights.glows.len);
        if (lighting_lights.lightBounds(lights.glows.constSlice(), null)) |bounds| {
            r.set(.glowBounds, bounds);
            r.uploadMapRow(.glow_light, lighting_lights.shaderPairs(lights.glows.constSlice()));
        }
        r.set(.wakeCount, wakes.rings.len);
        if (wakes.rings.len > 0) {
            r.set(.wakeBounds, wakes.bounds.rect);
            r.uploadMapRow(.wake, lighting_lights.shaderPairs(wakes.rings.constSlice()));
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
        if (lighting_lights.lightBounds(fireflies.constSlice(), firefly.light_radius)) |bounds| {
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

    fn drawGlows(f: *const Frame, lights: *lighting_lights.PlacedLights) void {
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

test "the surface shader's uniforms leave room under NVIDIA's constant register limit" {
    const nvidia_constant_registers = 1024;
    try std.testing.expect(render_target.uniformRegisters(lighting_shaders.surface_fragment) <= nvidia_constant_registers * 3 / 4);
}

comptime {
    for (.{ "from", "to", "height", "reach", "from_press", "to_press" }, [_]usize{ 0, 2, 4, 5, 6, 7 }) |field, offset| {
        std.debug.assert(@offsetOf(foliage.Tread, field) == offset * @sizeOf(f32));
    }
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
    for (lighting_shaders.cube_faces) |face| {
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

test "Mother Lantern casts flash shadows from behind cover without revealing her body" {
    var map = try map_format.parse(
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
        var lights: lighting_lights.PlacedLights = undefined;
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
    var lights: lighting_lights.PlacedLights = undefined;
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
    var lights: lighting_lights.PlacedLights = undefined;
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
    var lights: lighting_lights.PlacedLights = undefined;
    lights.gather(&g, &actors, null, &.{}, area, false);
    try std.testing.expectEqual(count, lights.crystal_lights.len);
    const width = lights.glows.len * lighting_lights.GlowLight.stride;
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
    const original = placement.Placement{ .kind = .brazier, .x = 1, .z = 3 };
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
    try std.testing.expectEqual(play.constSlice()[0][0] + 2, row[0][0]);
    const ghost = live[live.len - 1].pos;
    try std.testing.expectEqual([4]f32{ ghost.x, ghost.y, ghost.z, live[live.len - 1].fire().light }, row[live.len - 1]);
    const ghost_tile = binnedAt(data.texels, data.width, .fires, binTile(ghost.x), binTile(ghost.z));
    try std.testing.expect(std.mem.indexOfScalar(f32, ghost_tile, @floatFromInt(live.len - 1)) != null);
    r.scene = null;
    try std.testing.expectEqualSlices([4]f32, play.constSlice(), fireRow(r.props(area).braziers).constSlice());
}
