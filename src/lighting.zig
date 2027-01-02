const SceneView = @import("scene_view.zig").View;
const lighting_upload = @import("lighting_upload.zig");
const lighting_model = @import("lighting_model.zig");
const scamper = @import("scamper.zig");
const std = @import("std");
const placement = @import("placement.zig");
const rl = @import("raylib");
const frame_watch = @import("frame_watch.zig");
const imp = @import("fire_imp.zig");
const art = @import("art.zig");
const ground_art = @import("ground_art.zig");
const water_art = @import("water_art.zig");
const chunk_stream = @import("chunk_stream.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const foe_layers = @import("foe_layers.zig");
const lighting_map = @import("lighting_map.zig");
const minecart_art = @import("minecart_art.zig");
const LampFace = @import("scene_view.zig").LampFace;
const stone_art = @import("stone_art.zig");
const effect_layer = @import("effect_layer.zig");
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
const ambience = @import("ambience.zig");
const foliage_tracks = @import("foliage_tracks.zig");
const foliage = @import("foliage.zig");
const vision = @import("vision.zig");
const map_settings = @import("map_settings.zig");
const world = @import("world.zig");
const render_target = @import("render_target.zig");
const cavern = @import("cavern.zig");
const Grove = @import("grove_chunks.zig").Chunks;
const lighting_lights = @import("lighting_lights.zig");
const lighting_shaders = @import("lighting_shaders.zig");
const binnedAt = lighting_map.binnedAt;
const fireRow = lighting_map.fireRow;
const mapTexels = lighting_map.mapTexels;
const max_layers = foe_layers.max_layers;
const PixelRect = foe_layers.PixelRect;
const FadedFoes = foe_layers.FadedFoes;
const terrain = arena.terrain;
const OrthoProjection = render_target.OrthoProjection;
const Game = game.Game;
const V = rl.Vector3;
const gl = rl.gl;
const depthTarget = render_target.depthTarget;
const loadShader = render_target.loadShader;
const Rain = weather.Weather.Landing;

const v = V.init;
const lightning_size = 1024;
const face_size = 512;

const overview_zoom: f32 = 1.1;

fn overviewSettings(editing: bool, camera: rl.Camera3D, filter: *const retro.Settings) ?retro.Settings {
    if (!editing or camera.projection != .orthographic) return null;
    if (camera.fovy < overview_zoom * play_camera.height) return null;
    var settings = filter.*;
    settings.force_target = true;
    settings.multisample = false;
    return settings;
}

test "editor zoom keeps the same pixel density settings through the widest view" {
    const Orbit = @import("editor.zig").Orbit;
    const grid = @import("terrain_grid.zig");
    const floor = grid.Floor.of(grid.max_floor, grid.max_floor);
    for ([_]retro.Settings{ .{}, .fromPreset(.crt), .fromPreset(.pixel) }) |filter| {
        var orbit = Orbit{};
        const start = orbit.dist;
        try std.testing.expect(overviewSettings(true, orbit.camera(), &filter) == null);
        while (orbit.dist < Orbit.farthest(floor)) {
            orbit.zoom(-1, floor);
            const camera = orbit.camera();
            const wide = overviewSettings(true, camera, &filter).?;
            try std.testing.expect(wide.active() and !wide.multisample);
            try std.testing.expectEqual(filter.values, wide.values);
            try std.testing.expect(overviewSettings(false, camera, &filter) == null);
        }
        while (orbit.dist > start) orbit.zoom(1, floor);
        try std.testing.expect(overviewSettings(true, orbit.camera(), &filter) == null);
        try std.testing.expect(filter.multisample and !filter.force_target);
    }
}

const CritterView = struct {
    center: V,
    right: V,
    half_width: f32,
    sun: V,
    sun_right: V,
    lamp: ?V,
    lamp_reach: f32,
    overview: ?struct { up: V, half_height: f32 } = null,

    fn onScreen(view: *const CritterView, pos: V, radius: f32) bool {
        const offset = pos.subtract(view.center);
        if (@abs(rl.math.vector3DotProduct(offset, view.right)) > view.half_width + radius) return false;
        const overview = view.overview orelse return true;
        return @abs(rl.math.vector3DotProduct(offset, overview.up)) <= overview.half_height + radius + @import("relief.zig").highest;
    }

    fn trimPlay(view: *const CritterView, actors: *art.Actors) void {
        for (actors.campers) |*entry| if (entry.*) |*pose| {
            if (pose.shadow_opacity == 0 and !view.onScreen(pose.pos, 3 * pose.scale)) entry.* = null;
        };
        for (actors.chests) |*entry| if (entry.*) |*pose| {
            if (pose.shadow_opacity == 0 and !view.onScreen(pose.pos, 2 * @import("chest.zig").height)) entry.* = null;
        };
    }

    fn sees(view: *const CritterView, pos: V, radius: f32) bool {
        if (view.onScreen(pos, radius)) return true;
        if (view.overview != null) return false;
        if (@abs(rl.math.vector3DotProduct(pos.subtract(view.sun), view.sun_right)) <= lighting_model.sun_extent / 2 + radius) return true;
        const lamp = view.lamp orelse return false;
        return lighting_model.lampReaches(lamp, view.lamp_reach, pos, radius);
    }

    fn trim(view: *const CritterView, actors: *art.Actors) void {
        if (view.overview != null) {
            for (actors.chests) |*entry| if (entry.*) |*pose| {
                if (!view.onScreen(pose.pos, 2 * @import("chest.zig").height)) entry.* = null;
            };
        }
        inline for (.{"birds"} ++ scamper.packs ++ .{ "campers", "dragonflies" }) |name| {
            for (@field(actors, name)) |*entry| {
                const pose = entry.* orelse continue;
                if (!view.sees(pose.pos, 3 * pose.scale)) entry.* = null;
            }
        }
        for (actors.fog_doors) |*entry| {
            const door = if (entry.*) |*d| d else continue;
            const bounds = door.bounds();
            if (!view.sees(bounds.center, bounds.radius)) entry.* = null;
        }
        foes: for (actors.foes, actors.visibility) |*entry, *opacity| {
            const actor = if (entry.*) |*a| a else continue;
            if (view.sees(actor.bounds.center, actor.bounds.radius)) continue;
            switch (actor.pose) {
                .skeleton_warrior, .bloat, .sporeling, .mimic, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .spine_spitter, .pib, .golem, .fungal_shambler, .fungal_devourer, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => {},
                .larva => |larva| for (larva.glows()) |glow| {
                    if (glow.power > 0 and view.onScreen(glow.at, glow.halo)) continue :foes;
                },
                .split_morel => |morel| if (morel.wail) |wail| if (view.sees(morel.pos, wail.radius())) continue,
                .slime => |slime| {
                    if (slime.heal_motes != 0) continue;
                    if (slime.crownHalo()) |halo| if (view.sees(halo.center, halo.height)) continue;
                },
                .fire_imp => |pose| {
                    const b = pose.fireBounds();
                    if (view.onScreen(b.center, b.radius)) continue;
                },
                .twinned_centipede, .mother_lantern, .great_twinned_toad => continue,
            }
            entry.* = null;
            opacity.* = 0;
        }
    }
};

test "editor critters can reach the mirror, sunlight or lantern outside the main view" {
    const view = CritterView{
        .center = v(0, 0, 0),
        .right = v(1, 0, 0),
        .half_width = 10,
        .sun = v(0, 0, 0),
        .sun_right = v(0, 0, 1),
        .lamp = v(60, 1, 60),
        .lamp_reach = lighting_model.lampReach(1),
    };
    try std.testing.expect(view.sees(v(11, 35, 60), 3));
    try std.testing.expect(view.sees(v(60, 0, 24), 3));
    try std.testing.expect(view.sees(v(60, 0, 69), 3));
    try std.testing.expect(!view.sees(v(40, 0, 40), 3));

    var actors: art.Actors = .none;
    defer actors.deinit();
    inline for (.{ "chests", "campers", "fog_doors", "foes", "visibility" }) |name| actors.room(name, 17);
    const face = v(0, 0, 1);
    const far = v(40, 0, 40);
    actors.chests[0] = .{ .pos = far, .shadow_opacity = 0 };
    actors.chests[1] = .{ .pos = far, .shadow_opacity = 0.1 };
    actors.chests[2] = .{ .pos = v(10.3, 35, 60), .shadow_opacity = 0 };
    const camper = @import("camper.zig").Camper.spawn(.{ .kind = .luido, .x = 40, .z = 40 }, .{});
    actors.campers[0] = camper.pose(0);
    actors.campers[1] = actors.campers[0];
    actors.campers[0].?.shadow_opacity = 0;
    view.trimPlay(&actors);
    try std.testing.expect(actors.chests[0] == null and actors.chests[1] != null and actors.chests[2] != null);
    try std.testing.expect(actors.campers[0] == null and actors.campers[1] != null);
    actors.campers[1] = null;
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
    actors.foes[11] = .at(.{ .fungal_devourer = .{ .pos = far, .face = face } });
    actors.foes[12] = .at(.{ .fungal_devourer = .{ .pos = v(60, 0, 69), .face = face } });
    actors.foes[13] = .at(.{ .larva = .{ .pos = far, .face = face } });
    actors.foes[14] = .at(.{ .larva = .{ .pos = v(10, 0, 40), .face = face } });
    actors.foes[14].?.bounds.center = far;
    actors.foes[15] = .at(.{ .fire_imp = .{ .pos = far, .face = face, .clock = 0 } });
    const flank = v(14, 0, 40);
    const toward = v(-1, 0, 0);
    actors.foes[16] = .at(.{ .fire_imp = .{ .pos = flank, .face = toward, .clock = 0, .jet = .{ .start = flank, .dir = toward, .length = 6 } } });
    try std.testing.expect(!view.sees(actors.foes[16].?.bounds.center, actors.foes[16].?.bounds.radius));
    actors.fog_doors[0] = .{ .at = .{ .x = far.x, .z = far.z, .fog = .{ .half_width = 2, .height = 3 } }, .time = 0, .opacity = 1 };
    actors.fog_doors[1] = actors.fog_doors[0];
    actors.fog_doors[1].?.at.x = 12;
    const kept = [_]bool{ false, false, true, true, true, false, false, false, false, true, true, false, true, false, true, false, true };
    @memset(actors.visibility[0..kept.len], 0.5);
    view.trim(&actors);
    try std.testing.expect(actors.fog_doors[0] == null and actors.fog_doors[1] != null);
    for (actors.foes[0..kept.len], actors.visibility[0..kept.len], kept) |*actor, opacity, keep| {
        try std.testing.expectEqual(keep, actor.* != null);
        try std.testing.expectEqual(@as(f32, if (keep) 0.5 else 0), opacity);
    }

    var overview = view;
    overview.overview = .{ .up = v(0, 0, 1), .half_height = 8 };
    try std.testing.expect(overview.sees(v(11, 0, 9), 1));
    try std.testing.expect(!overview.sees(v(0, 0, 12), 1));
    actors.foes[0] = .at(.{ .bloat = .{ .pos = v(0, 0, 0) } });
    overview.trim(&actors);
    try std.testing.expect(actors.foes[0] != null and actors.chests[1] == null);
    for (2..5) |i| try std.testing.expect(actors.foes[i] == null and actors.visibility[i] == 0);
}

const SkyUniform = enum { forward, right, up, resolution, lightDirection, daylight, twilight, overcast, time, skyTint, cloudAndStar };
const Uniforms = render_target.Locations(lighting_upload.Uniform);

pub const atlas_columns = 3;
pub const mirror_warp_pixels = 1;

fn visionWindow(bounds: vision.Bounds) rl.Vector4 {
    const corner = bounds.corner();
    return .init(corner.x, corner.y, 1 / (@as(f32, @floatFromInt(bounds.width())) * vision.cell_size), 1 / (@as(f32, @floatFromInt(bounds.height())) * vision.cell_size));
}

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
    shadow_uniforms: render_target.ShadowUniforms,
    composite: rl.Shader,
    unlit: rl.Shader,
    unlit_window: i32,
    unlit_hidden: i32,
    layer_uniforms: render_target.Locations(lighting_upload.LayerUniform),
    layers: [max_layers]?render_target.DepthCopy = @splat(null),
    layer_source: ?render_target.DepthSource = null,
    figure_mask: ?rl.RenderTexture2D = null,
    backdrop: ?render_target.DepthCopy = null,
    water_mirror: ?rl.RenderTexture2D = null,
    paper: rl.Texture2D,
    visibility: rl.Texture2D,
    terrain_fade: vision.TerrainFade = .{},
    uniforms: Uniforms,
    materials: @import("material_texture.zig").Finishes,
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
    ride: minecart_art.Stage = .{},
    buds: art.Fixtures(crystalline_bud.Figure, crystalline_bud.Figure.append) = .{},
    effects: *effects_art.EffectLayers,
    lights: lighting_lights.PlacedLights = .{},
    pools: lighting_lights.LocationLights = .{},
    fireflies: firefly.Flock = .{},
    map_texture: lighting_upload.MapTexture = .{},
    ground_texture: lighting_upload.GroundTexture = .{},
    water: water_art.Water = .{},
    // Null in play.
    scene: ?Scene = null,
    tracks: foliage_tracks.Tracks = .{},
    fx_time: f32 = 0,
    stream: ?chunk_stream.Ring = null,
    upload_budget: chunk_stream.Budget = .frame(),

    pub const Live = struct {
        pub const Pass = union(enum) { surface: struct { model: i32, debris_anchor: i32 }, shadow };
        ctx: *const anyopaque,
        draw: *const fn (ctx: *const anyopaque, shader: rl.Shader, pass: Pass) void,
    };

    pub const Scene = struct {
        props: stone_art.Props,
        bridges: []const arena.bridge.Span = &.{},
        fireflies: []const arena.FireflyGroup = &.{},
        dragonflies: []const arena.Perch = &.{},
        location_lights: []const arena.LocationLight = &.{},
        live: ?Live = null,
        weather: bool = false,
        overlay: ?struct { ctx: *const anyopaque, draw: *const fn (*const anyopaque) void } = null,
        moved: bool = false,
    };

    pub fn init(recipes: Recipes, map: *const world.World, area: *arena.Arena) !Renderer {
        var grove = try Grove.init(map, recipes, area.cuts(), area.groundMap());
        errdefer grove.deinit();
        const sun = try depthTarget(lighting_model.sun_size, lighting_model.sun_size, false);
        errdefer rl.unloadRenderTexture(sun);
        const sun_static = try depthTarget(lighting_model.sun_size, lighting_model.sun_size, false);
        errdefer rl.unloadRenderTexture(sun_static);
        const lamp = try depthTarget(face_size * atlas_columns, face_size * lighting_shaders.atlas_rows, false);
        errdefer rl.unloadRenderTexture(lamp);
        const surface = try loadShader(render_target.glsl(paper.anchor_glsl ++ lighting_shaders.scenery_time_glsl ++ foliage.glsl ++ lighting_shaders.debris_motion ++ @import("great_twinned_toad.zig").motion_glsl ++ lighting_shaders.relief_glsl ++ @embedFile("surface.vert")), lighting_shaders.surface_fragment, error.SurfaceShaderFailed);
        errdefer rl.unloadShader(surface);
        const sky = try loadShader(null, render_target.glsl(@embedFile("crystal_sky.frag")), error.SkyShaderFailed);
        errdefer rl.unloadShader(sky);
        const sky_uniforms = try render_target.requireLocations(SkyUniform, sky);
        const shadow = try loadShader(render_target.glsl(paper.anchor_glsl ++ lighting_shaders.scenery_time_glsl ++ lighting_shaders.debris_motion ++ @embedFile("shadow.vert")), lighting_shaders.shadow_fragment, error.ShadowShaderFailed);
        errdefer rl.unloadShader(shadow);
        const composite = try loadShader(render_target.glsl(@embedFile("foe_layer.vert")), lighting_shaders.layer_fragment, error.LayerShaderFailed);
        errdefer rl.unloadShader(composite);
        inline for (0..max_layers) |i| {
            const color = lighting_upload.colorSlot(i);
            const depth = lighting_upload.depthSlot(i);
            const color_at = try render_target.requireLocation(composite, std.fmt.comptimePrint("colors[{d}]", .{i}));
            const depth_at = try render_target.requireLocation(composite, std.fmt.comptimePrint("depths[{d}]", .{i}));
            rl.setShaderValue(composite, color_at, &color, .int);
            rl.setShaderValue(composite, depth_at, &depth, .int);
        }
        const unlit = try loadShader(render_target.glsl(lighting_shaders.relief_glsl ++ @embedFile("unlit.vert")), null, error.UnlitShaderFailed);
        errdefer rl.unloadShader(unlit);
        rl.setShaderValue(unlit, try render_target.requireLocation(unlit, @tagName(lighting_upload.SceneSampler.groundData)), &lighting_upload.SceneSampler.groundData.slot(), .int);
        const grain = try @import("hero.zig").loadPaper();
        errdefer rl.unloadTexture(grain);
        const blank = rl.genImageColor(1, 1, .blank);
        defer rl.unloadImage(blank);
        const visibility = try loadVisionMask(blank);
        errdefer rl.unloadTexture(visibility);
        try render_target.bindSamplers(lighting_upload.SceneSampler, surface);
        const uniforms = try render_target.requireLocations(lighting_upload.Uniform, surface);
        uniforms.put(surface, .model, rl.math.matrixIdentity());
        uniforms.put(surface, .visionWindow, visionWindow(.{}));
        const effects = try std.heap.page_allocator.create(effects_art.EffectLayers);
        errdefer std.heap.page_allocator.destroy(effects);
        effects.* = .{};
        const actor_frames = try std.heap.page_allocator.create([2]art.Actors);
        errdefer std.heap.page_allocator.destroy(actor_frames);
        actor_frames.* = .{ .none, .none };
        return .{ .actor_frames = actor_frames, .visibility = visibility, .grove = grove, .sun = sun, .sun_static = sun_static, .lamp = lamp, .surface = surface, .sky = sky, .sky_uniforms = sky_uniforms, .paper = grain, .uniforms = uniforms, .materials = try .require(surface), .shadow = shadow, .shadow_uniforms = try render_target.requireLocations(render_target.ShadowUniform, shadow), .composite = composite, .unlit = unlit, .unlit_window = try render_target.requireLocation(unlit, @tagName(lighting_upload.Uniform.groundWindow)), .unlit_hidden = try render_target.requireLocation(unlit, @tagName(lighting_upload.Uniform.groundHidden)), .layer_uniforms = try render_target.requireLocations(lighting_upload.LayerUniform, composite), .effects = effects };
    }

    fn uploadMap(r: *Renderer, area: *arena.Arena, light_width: usize) !void {
        const packing: lighting_map.MapPacking = if (r.scene == null) .play else .editor;
        const packed_map = try r.map_texture.upload(area, r.props(area).braziers, packing, light_width) orelse return;
        inline for (comptime std.meta.fieldNames(lighting_map.MapCounts)) |name| r.set(@field(lighting_upload.Uniform, name), @field(packed_map.counts, name));
        if (packed_map.moved and r.scene == null) r.dropCachedShadows();
    }

    // Editor ground can change without a map version change. Track its build serial.
    fn uploadGround(r: *Renderer, area: *arena.Arena, focus: V) !void {
        const ground = r.props(area).ground;
        if (try ground_art.bakeGround(ground, area.caves(), area.cuts(), r.stream orelse .follow(null, focus, lighting_model.sun_reach), &r.upload_budget)) r.dropCachedShadows();
        try r.water.update(ground, r.stream, &r.upload_budget);
        if (!try r.ground_texture.upload(ground, if (r.scene == null) .{ focus.x, focus.z } else null)) return;
        const window = r.ground_texture.texels.frame.?.origin();
        r.set(.groundWindow, window);
        rl.setShaderValue(r.unlit, r.unlit_window, &window, .ivec2);
        r.set(.groundFlat, ground.flat);
        r.set(.groundPouring, ground.pouring());
        r.set(.groundLowest, ground.lowest);
        r.set(.groundHighest, ground.highest);
        r.set(.groundExtent, rl.Vector2.init(ground.hx, ground.hz));
    }

    pub fn checkUploadedWaterDepth(r: *Renderer, area: *arena.Arena, cell: usize, expected: f32) !void {
        const at = arena.terrain.center(cell);
        try r.uploadGround(area, v(at[0], 0, at[1]));
        try r.ground_texture.checkWaterDepth(cell, expected);
    }

    pub fn deinit(r: *Renderer) void {
        r.materials.deinit();
        r.map_texture.deinit();
        r.ground_texture.deinit();
        if (r.figure_mask) |mask| rl.unloadRenderTexture(mask);
        r.dropWaterTargets();
        for (r.layers) |optional| if (optional) |layer| layer.deinit();
        rl.unloadShader(r.composite);
        rl.unloadShader(r.unlit);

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
        r.ride.deinit();
        r.buds.deinit();
        r.effects.deinit();
        std.heap.page_allocator.destroy(r.effects);
        r.lights.deinit();
        r.pools.deinit();
        r.fireflies.deinit();
        r.tracks.deinit();
        for (r.actor_frames) |*frame| frame.deinit();
        std.heap.page_allocator.destroy(r.actor_frames);
        ground_art.releaseGround();
        r.water.deinit();
        stone_art.releaseGateway();
    }

    fn sunlightMap(r: *Renderer, actors: *const art.Actors, direction: V, target: V, rebuild_static: bool, scene: stone_art.Props) rl.Matrix {
        const camera = directionalShadowCamera(direction, target);
        if (r.ride.shown) return r.drawDirectionalDepth(r.sun, camera, .both, actors, scene);
        if (rebuild_static) _ = r.drawDirectionalDepth(r.sun_static, camera, .baked, actors, scene);
        render_target.blit(r.sun_static.id, r.sun.id, lighting_model.sun_size, lighting_model.sun_size, render_target.depth_buffer_bit);
        return r.drawDirectionalDepth(r.sun, camera, .moving, actors, scene);
    }

    fn directionalShadowCamera(direction: V, target: V) rl.Camera3D {
        return .{ .position = paper.along(target, direction, lighting_model.sun_distance), .target = target, .up = v(0, 1, 0), .fovy = lighting_model.sun_extent, .projection = .orthographic };
    }

    fn lightningMap(r: *Renderer, actors: *const art.Actors, direction: V, focus: V, scene: stone_art.Props) !rl.Matrix {
        if (r.lightning_depth == null) r.lightning_depth = try depthTarget(lightning_size, lightning_size, false);
        const pass = r.beginShadowPass();
        defer pass.end();
        return r.drawDirectionalDepth(r.lightning_depth.?, directionalShadowCamera(direction, lighting_model.sunTarget(direction, focus)), .both, actors, scene);
    }

    const DirectionalCasters = enum { baked, moving, both };

    fn drawDirectionalDepth(r: *Renderer, target: rl.RenderTexture2D, camera: rl.Camera3D, comptime casters: DirectionalCasters, actors: *const art.Actors, scene: stone_art.Props) rl.Matrix {
        rl.beginTextureMode(target);
        defer rl.endTextureMode();
        if (casters != .moving) rl.clearBackground(.white);
        gl.rlSetClipPlanes(lighting_model.sun_near, lighting_model.sun_far);
        rl.beginMode3D(camera);
        defer rl.endMode3D();
        if (casters != .moving and !r.ride.shown) {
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
        if (!r.ride.shown) r.grove.drawMovingShadows(r.shadow, view, actors.loosePoses(), r.shadow_uniforms);
        r.drawRideShadows(null);
        r.drawLiveShadows();
    }

    fn drawRideShadows(r: *Renderer, lit: ?LampFace) void {
        if (!r.ride.shown) return;
        r.shadow_uniforms.put(r.shadow, .vertexOpacity, true);
        defer r.shadow_uniforms.put(r.shadow, .vertexOpacity, false);
        r.ride.draw(r.shadow, r.paper.id, null, lit);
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
        gl.rlSetClipPlanes(lighting_model.lamp_near, lighting_model.lamp_far);
        const projection = lighting_model.lampProjection();
        for (lighting_shaders.cube_faces, 0..) |face, i| {
            const camera = rl.Camera3D{ .position = pos, .target = rl.math.vector3Add(pos, face.direction), .up = face.up, .fovy = std.math.radiansToDegrees(lighting_model.lamp_fov), .projection = .perspective };
            rl.beginMode3D(camera);
            gl.rlSetMatrixProjection(projection);
            gl.rlViewport(@intCast(i % atlas_columns * face_size), @intCast(i / atlas_columns * face_size), face_size, face_size);
            const lit: LampFace = .{ .origin = pos, .direction = face.direction, .near = lighting_model.lamp_near, .far = lighting_model.lampReach(actors.lantern_scale) };
            if (r.ride.shown) {
                actors.castShadows(&r.figures, .{ .lamp = lit }, r.shadow, r.shadow_uniforms);
                r.drawRideShadows(lit);
            } else actors.castLamp(&r.grove, &r.figures, lit, r.shadow, r.shadow_uniforms, scene);
            r.drawLiveShadows();
            rl.endMode3D();
        }
    }

    fn shadowChanges(r: *const Renderer, actors: *const art.Actors, direction: V, target: V) struct { sun: bool, static_sun: bool, lamp: bool } {
        // Camera motion, flashes and particles must not invalidate pose-based lamp shadows.
        const live_moved = if (r.scene) |scene| scene.moved else false;
        const moved = live_moved or r.ride.shown or (if (r.previous_actors) |previous| !previous.sameCasters(actors) else true);
        const static_sun = !r.ride.shown and (r.static_target == null or !std.meta.eql(r.static_target.?, target) or !std.meta.eql(r.previous_light, direction));
        return .{ .lamp = moved, .static_sun = static_sun, .sun = moved or static_sun };
    }

    fn drawShadows(r: *Renderer, actors: *const art.Actors, direction: V, held: V, focus: V, scenery_time: f32, scene: stone_art.Props) rl.Matrix {
        const target = lighting_model.sunTarget(direction, focus);
        const changed = r.shadowChanges(actors, direction, target);
        var sun_dirty = changed.sun;
        const lit = actors.castsLamp();
        var lamp_dirty = changed.lamp and lit;
        if (r.scenery_time != scenery_time and (r.scenery_time >= 0 or scenery_time >= 0)) {
            const shadow_view = if (sun_dirty) null else OrthoProjection.init(r.sunlight_matrix);
            var floating = r.grove.items(.floating);
            while (floating.next()) |item| {
                if (item.hidden or !item.animated) continue;
                if (!sun_dirty) sun_dirty = OrthoProjection.seesSphere(&shadow_view.?, item.center, item.radius);
                if (lit and !lamp_dirty) lamp_dirty = lighting_model.lampReaches(held, lighting_model.lampReach(actors.lantern_scale), item.center, item.radius);
                if (sun_dirty and (lamp_dirty or !lit)) break;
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
            r.static_target = if (r.ride.shown) null else target;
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

    pub fn prepareTargets(r: *Renderer, width: i32, height: i32, layers: usize, needs: struct { backdrop: bool = false, mirror: bool = false }) !void {
        const mirror_w = @max(1, @divTrunc(width, 2));
        const mirror_h = @max(1, @divTrunc(height, 2));
        var framebuffer: ?u32 = null;
        for (r.layers[layers..]) |*slot| if (slot.*) |layer| {
            if (discardWrongExtent(layer.target, width, height, &framebuffer)) slot.* = null;
        };
        if (!needs.mirror) if (r.water_mirror) |mirror| {
            if (discardWrongExtent(mirror, mirror_w, mirror_h, &framebuffer)) r.water_mirror = null;
        };
        if (!needs.backdrop) if (r.backdrop) |backdrop| {
            if (discardWrongExtent(backdrop.target, width, height, &framebuffer)) r.backdrop = null;
        };
        if (framebuffer) |active| gl.rlEnableFramebuffer(active);
        try r.prepareLayers(width, height, layers);
        if (needs.backdrop) {
            const source = try render_target.DepthSource.read(if (r.backdrop) |old| old.source else null);
            try render_target.DepthCopy.ensure(&r.backdrop, width, height, source, .bilinear);
        }
        if (needs.mirror) _ = try render_target.ensure(&r.water_mirror, mirror_w, mirror_h, true);
    }

    fn prepareFigureMask(r: *Renderer, width: i32, height: i32) !void {
        _ = try render_target.ensure(&r.figure_mask, width, height, false);
    }

    fn nextActors(r: *Renderer) *art.Actors {
        const previous = r.previous_actors orelse return &r.actor_frames[0];
        return if (previous == &r.actor_frames[0]) &r.actor_frames[1] else &r.actor_frames[0];
    }

    pub fn lateChunks(r: *const Renderer) usize {
        return r.grove.late + r.water.late + ground_art.lateChunks();
    }

    pub fn dropCachedShadows(r: *Renderer) void {
        r.static_target = null;
        r.previous_actors = null;
    }

    pub fn followView(r: *Renderer, camera: rl.Camera3D, ground: *const terrain.Ground) void {
        const seen = chunk_stream.viewReach(camera, render_target.windowAspect(), @floatCast(gl.rlGetCullDistanceFar()), ground_art.bottomOf(ground), camera.target);
        r.stream = .follow(r.stream, camera.target, @max(seen, lighting_model.sun_reach));
        r.upload_budget = .frame();
    }

    pub fn resetMapEffects(r: *Renderer) void {
        r.stream = null;
        r.dropCachedShadows();
        r.tracks.reset();
    }

    pub fn hudActors(r: *const Renderer) *const art.Actors {
        return r.previous_actors.?;
    }

    fn streamScenery(r: *Renderer, ground: *const terrain.Ground) !void {
        try r.grove.update(r.stream.?, ground, &r.upload_budget);
        for (r.grove.moved.items) |casters| if (r.shades(casters)) return r.dropCachedShadows();
    }

    fn shades(r: *const Renderer, bounds: paper.Bounds) bool {
        if (r.static_target != null and OrthoProjection.init(r.sunlight_matrix).seesSphere(bounds.center, bounds.radius)) return true;
        const cached = r.previous_actors orelse return false;
        return cached.castsLamp() and lighting_model.lampReaches(cached.lantern(), lighting_model.lampReach(cached.lantern_scale), bounds.center, bounds.radius);
    }

    pub fn loadMap(r: *Renderer, map: *const world.World, area: *arena.Arena) !void {
        // Zig passes the recipes by pointer, and loading frees the scenery that holds them.
        var recipes = r.grove.source.recipes;
        _ = &recipes;
        try r.loadMapWithRecipes(map, recipes, area);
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

    pub fn set(r: *const Renderer, uniform: lighting_upload.Uniform, value: anytype) void {
        r.uniforms.put(r.surface, uniform, value);
    }

    fn drawDithered(r: *Renderer, meshes: []const *const paper.Mesh) void {
        for (meshes) |mesh| {
            if (mesh.uploaded != 0) break;
        } else return;
        r.set(.actorDither, true);
        _ = paper.beginVertexArrays(r.surface, r.paper.id);
        for (meshes) |mesh| mesh.drawBound();
        paper.endVertexArrays();
        r.set(.actorDither, false);
    }

    fn samplerTexture(r: *const Renderer, sampler: lighting_upload.SceneSampler) ?u32 {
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
            .mapData => if (r.map_texture.data) |data| data.id else null,
            .groundData => if (r.ground_texture.data) |data| data.id else null,
        };
    }

    pub fn bindSceneSamplers(r: *const Renderer) void {
        for (std.enums.values(lighting_upload.SceneSampler)) |sampler| {
            render_target.bindUnit(sampler.slot(), r.samplerTexture(sampler) orelse continue);
        }
    }

    fn sceneTextureAt(r: *const Renderer, slot: i32) ?u32 {
        return r.samplerTexture(std.meta.intToEnum(lighting_upload.SceneSampler, slot) catch return null);
    }

    fn drawFigureMask(r: *Renderer, bounds: ?PixelRect) void {
        r.bindSceneSamplers();
        const rect = bounds orelse {
            r.set(.figureBounds, rl.Vector4.init(0, 0, 0, 0));
            return;
        };
        const mask = r.figure_mask orelse return;
        r.set(.figureBounds, rl.Vector4.init(@floatFromInt(rect.x), @floatFromInt(rect.y), @floatFromInt(rect.x + rect.width), @floatFromInt(rect.y + rect.height)));
        const scene = gl.rlGetActiveFramebuffer();
        render_target.bindUnit(lighting_upload.SceneSampler.figureDepth.slot(), null);
        defer render_target.bindUnit(lighting_upload.SceneSampler.figureDepth.slot(), mask.depth.id);
        gl.rlEnableFramebuffer(mask.id);
        gl.rlEnableScissorTest();
        gl.rlScissor(rect.x, rect.y, rect.width, rect.height);
        rl.clearBackground(.blank);
        gl.rlColorMask(false, false, false, false);
        r.set(.figureMask, true);
        r.drawDithered(&.{&r.figures.hero});
        gl.rlDrawRenderBatchActive();
        r.set(.figureMask, false);
        gl.rlColorMask(true, true, true, true);
        gl.rlDisableScissorTest();
        gl.rlEnableFramebuffer(scene);
    }

    fn drawScenery(r: *Renderer, scene: stone_art.Props, view: SceneView, actors: *const art.Actors) void {
        if (r.ride.shown) {
            r.set(.actorDither, true);
            r.ride.draw(r.surface, r.paper.id, r.uniforms.get(.model), null);
            r.set(.actorDither, false);
            return;
        }
        art.world(&r.grove, view, .view, r.surface, scene);
        r.grove.drawLoose(r.surface, view, actors.loosePoses(), .{ .surface = .{ .model = r.uniforms.get(.model), .opacity = r.uniforms.get(.boulderOpacity) } });
        ground_art.hangingLadders(&actors.ladders, view, r.surface, r.uniforms.get(.model));
        r.figures.chests.mesh.draw(r.surface, r.paper.id);
        r.drawDithered(&.{ &r.figures.campers.mesh, &r.figures.bridges.mesh, &r.figures.iron_gates.mesh });
        if (r.scene) |edit| if (edit.live) |live| live.draw(live.ctx, r.surface, .{
            .surface = .{ .model = r.uniforms.get(.model), .debris_anchor = r.uniforms.get(.liveDebrisAnchor) },
        });
        gl.rlDrawRenderBatchActive();
        r.drawCaves();
    }

    fn drawCaves(r: *Renderer) void {
        if (r.figures.mouths.mesh.uploaded == 0 and r.figures.vines.mesh.uploaded == 0) return;
        r.set(.wallFog, true);
        r.drawDithered(&.{ &r.figures.mouths.mesh, &r.figures.vines.mesh });
        r.set(.wallFog, false);
    }

    fn drawWater(r: *Renderer, scene: stone_art.Props, actors: *const art.Actors, view: SceneView, reflections: ?*const water_art.VisibleWater, camera: rl.Camera3D, view_source: rl.Vector4, width: i32, height: i32) void {
        const water = reflections orelse return r.water.draw(view, r.surface, null);
        const framebuffer = gl.rlGetActiveFramebuffer();
        const modelview = gl.rlGetMatrixModelview();
        var planes = water.levels.iterator(.{});
        while (planes.next()) |index| {
            const level = water_art.waterHeight(index);
            r.set(.waterPlane, level);
            defer r.water.draw(view, r.surface, index);
            if (!water.reflective.isSet(index)) continue;
            const mirror = r.water_mirror.?;
            const mirror_w = mirror.texture.width;
            const mirror_h = mirror.texture.height;
            const pad = rl.Vector2.init(2 * @as(f32, mirror_warp_pixels) / @as(f32, @floatFromInt(mirror_w)), 0);
            const coverage = if (water.bounds[index]) |bounds| PixelRect.fromClipBounds(bounds.low.subtract(pad), bounds.high.add(pad), mirror_w, mirror_h) else null;
            const crop = coverage != null and (coverage.?.width < mirror_w or coverage.?.height < mirror_h);
            render_target.bindUnit(lighting_upload.SceneSampler.mirrorColor.slot(), null);
            render_target.bindUnit(lighting_upload.SceneSampler.mirrorDepth.slot(), null);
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
                r.drawDithered(&.{&r.figures.fog_doors.mesh});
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
            render_target.bindUnit(lighting_upload.SceneSampler.mirrorColor.slot(), mirror.texture.id);
            render_target.bindUnit(lighting_upload.SceneSampler.mirrorDepth.slot(), mirror.depth.id);
        }
    }

    fn drawTranslucentFoes(r: *Renderer, g: *const Game, actors: *const art.Actors, effects: *const effects_art.EffectLayers, area: *arena.Arena, region: ?*const SceneView) void {
        r.drawOpaqueFoeMeshes(actors, effects.visible_foes.constSlice(), r.figures.membranes, region);
        gl.rlColorMask(true, true, true, false);
        effects.draw(g, area, region, actors);
    }

    fn drawGelAndEffects(r: *Renderer, g: *const Game, actors: *const art.Actors, effects: *const effects_art.EffectLayers, area: *arena.Arena, region: ?*const SceneView) void {
        paper.translucent(drawTranslucentFoes, .{ r, g, actors, effects, area, region });
        const imps = for (effects.visible_foes.constSlice()) |i| {
            if (impPose(actors, i) != null) break true;
        } else false;
        if (g.current.action == .cast or effects.firebolts.len > 0 or effects.cinders.len > 0 or actors.fireballs.len > 0 or actors.blasts.items.len > 0 or imps or effects.burningArrows(g)) r.flamePass(g.time, drawFoeFire, .{ effects, actors, g, region });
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

    fn drawFoeFire(effects: *const effects_art.EffectLayers, actors: *const art.Actors, g: *const Game, region: ?*const SceneView) void {
        for (effects.visible_foes.constSlice()) |i| {
            const pose = impPose(actors, i) orelse continue;
            if (!effect_layer.reachesRegion(region, pose.fireBounds())) continue;
            effects_art.drawImpFire(effects.camera, pose, actors.visibility[i]);
        }
        effects_art.drawFlyingFire(effects, actors, g, region);
        effects_art.drawBlasts(effects.camera, actors.blasts.items, region);
    }

    fn drawOpaqueFoeMeshes(r: *Renderer, actors: *const art.Actors, visible: []const usize, meshes: []const paper.Mesh, region: ?*const SceneView) void {
        var bound = false;
        defer if (bound) paper.endVertexArrays();
        for (visible) |i| {
            const mesh = &meshes[i];
            if (actors.visibility[i] < 1 or mesh.uploaded == 0) continue;
            if (region) |clip| if (!effect_layer.reachesRegion(clip, actors.foes[i].?.bounds)) continue;
            if (!bound) {
                _ = paper.beginVertexArrays(r.surface, r.paper.id);
                bound = true;
            }
            mesh.drawBound();
        }
    }

    pub fn screenRegion(camera: rl.Camera3D, view_projection: rl.Matrix) SceneView {
        return .of(camera.projection == .orthographic, view_projection);
    }

    pub fn drawFoesAndEffects(r: *Renderer, g: *const Game, actors: *const art.Actors, camera: rl.Camera3D, faded: *const FadedFoes, hazard_visibility: hazard_art.Visibility, dyes: *const @import("liquids.zig").Liquids, area: *arena.Arena, screen: *const SceneView) void {
        r.effects.prepare(g, camera, r.props(area).braziers, actors.visibility, area, screen, actors.fade, hazard_visibility, dyes);
        r.set(.solidFoe, true);
        r.drawOpaqueFoeMeshes(actors, r.effects.visible_foes.constSlice(), r.figures.foes, screen);
        r.drawDithered(&.{&r.figures.golem_eyes});
        if (faded.layers != 0) r.effects.prepareSwarms(g, actors, area, screen);
        r.drawGelAndEffects(g, actors, r.effects, area, screen);
        if (faded.layers == 0) return;
        var first: usize = 0;
        for (faded.batch_ends.constSlice()) |end| {
            r.compositeFoes(g, actors, r.effects, faded.entries.constSlice()[first..end], area, screen);
            first = end;
        }
    }

    fn compositeFoes(r: *Renderer, g: *const Game, actors: *const art.Actors, effects: *const effects_art.EffectLayers, batch: []const FadedFoes.Entry, area: *arena.Arena, screen: *const SceneView) void {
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
            const clip = entry.clip(screen, layer.texture.width, layer.texture.height);
            r.drawGelAndEffects(g, actors, effects, area, &clip);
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
            lighting_upload.bindLayer(i, layer.texture.id, layer.depth.id);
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
        for (0..count) |i| lighting_upload.bindLayer(i, r.sceneTextureAt(lighting_upload.colorSlot(i)), r.sceneTextureAt(lighting_upload.depthSlot(i)));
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
        if (dirty) |box| if (std.meta.eql(box, bounds)) r.set(.visionWindow, visionWindow(bounds));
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
            gl.rlDisableBackfaceCulling();
            defer gl.rlEnableBackfaceCulling();
            rl.beginMode3D(camera);
            defer rl.endMode3D();
            const region = screenRegion(camera, render_target.activeViewProjection());
            cavern.draw(camera, &region, ground, v(0, ground.highest, -10), look, skyTint(look));
        } else r.drawSky(camera, w, h, @as(f32, w) / h, lighting_model.environment(phase), 0, phase, 0, look);
        r.preview_key = key;
        return target.texture;
    }

    fn drawSky(r: *Renderer, camera: rl.Camera3D, w: i32, h: i32, aspect: f32, air: lighting_model.Air, overcast: f32, phase: f32, time: f32, look: map_settings.Skybox) void {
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

    pub const Seconds = struct { scene: f32, film: f32 };

    pub fn draw(r: *Renderer, g: *const Game, camera: rl.Camera3D, clock: f32, filter: *const retro.Settings, seconds: Seconds, looks: wardrobe.Looks, area: *arena.Arena) !void {
        const phase = if (r.scene == null) @import("driver.zig").lightPhase(clock, area) else clock;
        r.followView(camera, r.props(area).ground);
        if (r.scene == null and try r.grove.apply(looks.generators, area.groundMap())) {
            area.applyTrunks(looks.generators);
            r.dropCachedShadows();
            frame_watch.count(.rebake, 1);
        }
        try r.streamScenery(r.props(area).ground);
        try r.uploadGround(area, camera.target);
        try r.materials.apply(r.surface, looks, area.cuts());
        const wide = overviewSettings(r.scene != null, camera, filter);
        const overview = wide != null;
        const settings = if (wide) |*s| s else filter;
        const filtered = settings.active();
        try r.screen.prepare(settings);
        const outdoors = if (r.scene) |scene| scene.weather else !area.underground();
        const skybox = area.skybox();
        const covered = skybox.covered(area.underground());
        const sky = g.local_weather.mix(g.weather);
        const overcast = if (outdoors) sky.cloudCover() else 0;
        const air = lighting_model.environment(phase).underClouds(overcast);
        const portrait = r.scene == null and camera.projection == .perspective and g.resting != null and g.resting.?.portrait != null;
        const fade = if (portrait) &vision.TerrainFade.unrestricted else try r.updateVisibility(g, area);
        const actors = r.nextActors();
        actors.prepare(g, .{
            .fade = fade,
            .preview = if (r.scene) |scene| .{ .bridges = scene.bridges, .gates = scene.props.gates, .dragonflies = scene.dragonflies, .ground = scene.props.ground } else null,
            .looks = &looks,
            .phase = clock,
        }, area);
        const lights = &r.lights;
        lights.gather(g, actors, fade, &looks, area, portrait);
        const riding = r.ride.shown;
        try r.ride.prepare(if (r.scene == null and g.ride != null) &g.ride.? else null);
        if (riding != r.ride.shown) {
            r.dropCachedShadows();
            r.set(.groundHidden, r.ride.shown);
            rl.setShaderValue(r.unlit, r.unlit_hidden, &@as(i32, @intFromBool(r.ride.shown)), .int);
        }
        for (r.ride.lamps.constSlice()) |lamp| lights.addGlow(lamp.glow(g.time), lamp.opacity);
        try r.buds.build(&lights.buds);
        const locations = if (r.scene) |scene| scene.location_lights else area.locationLights();
        const groups = if (r.scene) |scene| scene.fireflies else area.fireflies();
        var counts = lights.counts();
        counts.locations = locations;
        counts.firefly_groups = groups.len;
        try r.uploadMap(area, counts.width());
        const w = if (filtered) r.screen.target.?.texture.width else rl.getRenderWidth();
        const h = if (filtered) r.screen.target.?.texture.height else rl.getRenderHeight();
        if (!filtered) r.samples.discardMismatched(w, h);
        if (camera.projection == .orthographic) lights.hazard_visibility.pixel = camera.fovy / @as(f32, @floatFromInt(h));
        try r.prepareFigureMask(w, h);
        const held = actors.lantern();
        const center = if (portrait) g.resting.?.portrait.?.target else camera.target;
        const focus = v(center.x, 0, center.z);
        const shadow_direction = lighting_model.environment(@floor(phase * lighting_model.sun_steps) / lighting_model.sun_steps).direction;
        try r.figures.buildGolemEyes(g, actors, area);
        if ((r.scene == null or r.scene.?.props.cull) and camera.projection == .orthographic and camera.up.x == 0 and camera.up.z == 0 and h > 0) {
            const basis = render_target.cameraBasis(camera);
            const view = CritterView{
                .center = center,
                .right = basis.right,
                .overview = if (overview) .{ .up = basis.up, .half_height = 0.5 * camera.fovy } else null,
                .half_width = 0.5 * camera.fovy * render_target.windowAspect(),
                .sun = lighting_model.sunTarget(shadow_direction, focus),
                .sun_right = lighting_model.sunBasis(shadow_direction).x,
                .lamp = if (actors.castsLamp()) held else null,
                .lamp_reach = lighting_model.lampReach(actors.lantern_scale),
            };
            if (r.scene == null) view.trimPlay(actors) else view.trim(actors);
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
                const light_matrix = if (overview) blk: {
                    r.dropCachedShadows();
                    break :blk rl.math.matrixIdentity();
                } else r.drawShadows(actors, shadow_direction, held, focus, scenery_time, scene_props);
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
                r.set(.skipShadows, overview);
                r.setAtmosphere(air, flash, if (outdoors) sky.landing() else .{}, overcast);
                r.set(.lantern, held);
                r.set(.lanternScale, actors.lantern_scale);
                r.set(.eye, camera.position);
                r.fx_time = seconds.scene;
                r.set(.time, seconds.scene);
                r.set(.sceneryTime, scenery_time);
                r.setFoliage(g, actors, outdoors, overcast);
                const perspective = camera.projection == .perspective;
                const toward_eye = if (perspective) camera.position else rl.math.vector3Negate(render_target.cameraForward(camera));
                const view_source = rl.Vector4.init(toward_eye.x, toward_eye.y, toward_eye.z, @floatFromInt(@intFromBool(perspective)));
                r.set(.viewSource, view_source);
                r.set(.sightCircle, v(g.pos.x, g.pos.z, g.vision.reach));
                r.set(.playView, r.scene == null and !portrait);
                const crystal = if (portrait) g.crystals.constSlice()[g.resting.?.crystal].at.site().foot else calc.zero;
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
                    .fx_time = seconds.scene,
                };
                const water = ShownWater.find(&r.water, &f, overview);
                const light_view = water_art.LightView{ .screen = f.screen, .reflections = if (water.reflections) |*seen| seen else null, .sway = @max(lights.actor_sway, r.grove.sway()) };
                lights.cullPickups(light_view);
                lights.cullCrystals(light_view);
                lights.cullGlows(light_view);
                r.setPlacedLights(lights, lighting_lights.wakeRings(&g.fx, &g.vision, fade));
                const pools = &r.pools;
                pools.collect(locations, vision.hourOf(clock), light_view);
                r.set(.locationCount, pools.count);
                r.map_texture.uploadRow(.location_light, pools.data.constSlice());
                const fireflies = r.gatherFireflies(&f, groups, vision.hourOf(clock), light_view);
                try r.figures.buildSwimmers(g, fade, f.screen);
                try r.prepareTargets(w, h, faded.layers, .{ .backdrop = water.needsBackdrop(&f), .mirror = water.reflections != null });
                {
                    rl.beginShaderMode(r.surface);
                    defer rl.endShaderMode();
                    defer gl.rlColorMask(true, true, true, true);
                    r.drawWorld(&f);
                    r.drawWaterPass(&f, &water);
                    r.drawFigures(&f, portrait_crystal);
                    r.drawFoesAndEffects(g, actors, camera, &faded, lights.hazard_visibility, &looks.liquids, area, f.screen);
                    frame_watch.lap(.foes);
                }
                rl.beginShaderMode(r.unlit);
                defer rl.endShaderMode();
                drawGlows(&f, lights);
                const weather_at = if (r.scene == null) g.pos else camera.target;
                if (outdoors) {
                    const fog = sky.fogCover(phase);
                    const rising = sky.risingMist();
                    if (fog > 0 or rising > 0) @import("weather_fog.zig").draw(weather_at, g.pos, camera, g.time, .{ .fog = fog, .murk = sky.standing(.murk), .rising = rising }, air.mist, &g.vision, fade, area.groundMap());
                }
                if (fireflies.len > 0) paper.translucentColor(firefly.draw, .{fireflies});
                if (outdoors) weather.draw(&sky, weather_at, camera, flash.power, &g.vision, fade, air.direction, vision.sunElevation(phase), area);
                if (r.scene == null and !portrait) {
                    const view = ambience.View{ .hero = g.pos, .camera = camera, .vision = &g.vision, .fade = fade, .screen = f.screen };
                    paper.translucentColor(ambience.draw, .{ &view, ambience.Air{
                        .time = g.time,
                        .sun = air.direction,
                        .elevation = vision.sunElevation(phase),
                        .sky = @floatFromInt(@intFromBool(!covered)),
                        .rain = if (outdoors) sky.landing().strength else 0,
                        .clouds = overcast,
                        .beams = if (outdoors) sky.standing(.sun) + sky.standing(.murk) else 0,
                    }, &looks, area });
                }
                if (r.scene) |scene| if (scene.overlay) |overlay| overlay.draw(overlay.ctx);
            }
            frame_watch.lap(.sky);
        }
        const tone = sceneTone(g);
        if (filtered or tone.desaturation > 0) {
            try r.screen.presentScene(settings, seconds.film, tone);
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
        view: SceneView,
        screen: *const SceneView,
        fx_time: f32,
    };

    const ShownWater = struct {
        factors: @TypeOf((wardrobe.Looks{}).water.factors()),
        reflections: ?water_art.VisibleWater,
        liquids: water_art.LiquidView,

        fn needsBackdrop(water: *const ShownWater, f: *const Frame) bool {
            return switch (water.liquids) {
                .none => false,
                .lava_only => f.looks.liquids.lavaTranslucent(),
                .water => true,
            };
        }

        fn find(water: *const water_art.Water, f: *const Frame, overview: bool) ShownWater {
            var factors = f.looks.water.factors();
            if (overview) factors.reflection = 0;
            if (factors.reflection <= 0) return .{ .factors = factors, .reflections = null, .liquids = water.liquids(f.view) };
            const seen = water.inView(f.view);
            if (seen.reflective.count() != 0) return .{ .factors = factors, .reflections = seen, .liquids = .water };
            factors.reflection = 0;
            return .{ .factors = factors, .reflections = null, .liquids = if (seen.levels.count() == 0) .none else .lava_only };
        }
    };

    fn setFoliage(r: *Renderer, g: *const Game, actors: *const art.Actors, outdoors: bool, overcast: f32) void {
        const treads = if (r.scene == null) r.tracks.gather(g, actors) else foliage_tracks.Treads{};
        r.set(.breeze, foliage.breeze(outdoors, overcast));
        r.set(.treadCount, treads.list.len);
        r.set(.treadArea, treads.area());
        r.uniforms.putArray(r.surface, .@"treads[0]", lighting_lights.shaderPairs(treads.list.constSlice()));
    }

    fn setAtmosphere(r: *Renderer, air: lighting_model.Air, flash: weather.Lightning, rain: Rain, overcast: f32) void {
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
            r.map_texture.uploadRow(.pickup_light, lights.pickups.constSlice());
        }
        r.set(.crystalCount, lights.crystal_lights.len);
        if (lighting_lights.lightBounds(lights.crystal_lights.constSlice(), lighting_lights.crystal_light_reach)) |bounds| {
            r.set(.crystalBounds, bounds);
            r.map_texture.uploadRow(.crystal_light, lights.crystal_lights.constSlice());
        }
        r.set(.glowCount, lights.glows.len);
        if (lighting_lights.lightBounds(lights.glows.constSlice(), null)) |bounds| {
            r.set(.glowBounds, bounds);
            r.map_texture.uploadRow(.glow_light, lighting_lights.shaderPairs(lights.glows.constSlice()));
        }
        r.set(.wakeCount, wakes.rings.len);
        if (wakes.rings.len > 0) {
            r.set(.wakeBounds, wakes.bounds.rect);
            r.map_texture.uploadRow(.wake, lighting_lights.shaderPairs(wakes.rings.constSlice()));
        }
    }

    fn gatherFireflies(r: *Renderer, f: *const Frame, groups: []const arena.FireflyGroup, hour: f32, view: water_art.LightView) []const rl.Vector4 {
        const g = f.g;
        const observer: ?firefly.Observer = if (r.scene == null and groups.len != 0) .{
            .eye = V.init(g.pos.x, g.vision.eyeHeight(g.pos, f.area), g.pos.z),
            .blindness = g.vision.blindness,
        } else null;
        const fireflies = firefly.gather(&r.fireflies, groups, observer, g.time, hour, f.area, view);
        r.set(.fireflyCount, fireflies.len);
        if (lighting_lights.lightBounds(fireflies, firefly.light_radius)) |bounds| {
            r.set(.fireflyBounds, bounds);
            r.map_texture.uploadRow(.firefly_light, fireflies);
        }
        return fireflies;
    }

    fn drawWorld(r: *Renderer, f: *const Frame) void {
        r.uniforms.putArray(r.surface, .@"liquidLook[0]", &f.looks.liquids.uniform());
        const figure_bounds: ?PixelRect = if (r.figures.hero_bounds) |bounds| blk: {
            if (f.camera.projection == .perspective) break :blk .{ .x = 0, .y = 0, .width = f.width, .height = f.height };
            const projection = OrthoProjection.init(f.view_projection);
            break :blk PixelRect.forActor(projection, projection.box(bounds), f.width, f.height);
        } else null;
        r.drawFigureMask(figure_bounds);
        r.set(.terrainPass, true);
        r.drawScenery(f.props, f.view, f.actors);
        r.set(.terrainPass, false);
        frame_watch.lap(.world);
        if (r.figures.swimmers.uploaded != 0) {
            r.set(.solidFoe, true);
            r.set(.submergedFish, true);
            r.drawDithered(&.{&r.figures.swimmers});
            r.set(.submergedFish, false);
            r.set(.solidFoe, false);
        }
    }

    fn drawWaterPass(r: *Renderer, f: *const Frame, water: *const ShownWater) void {
        r.set(.terrainPass, true);
        gl.rlColorMask(true, true, true, false);
        if (water.liquids != .none) {
            if (water.needsBackdrop(f)) r.backdrop.?.capture();
            r.set(.worldFromClip, rl.math.matrixInvert(f.view_projection));
            r.set(.sceneSize, rl.Vector2.init(@floatFromInt(f.width), @floatFromInt(f.height)));
            r.set(.waterLook, @as(rl.Vector3, @bitCast(water.factors)));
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
        r.drawDithered(&.{ &r.figures.hero, &r.buds.mesh, &r.figures.firebombs.mesh });
        if (r.figures.fog_doors.mesh.uploaded != 0) paper.translucentColor(paper.Mesh.draw, .{ &r.figures.fog_doors.mesh, r.surface, r.paper.id });
        if (portrait_crystal.w > 0) r.set(.portraitCrystal, portrait_crystal);
        r.set(.solidFoe, false);
        const scampering = comptime scamper.packs.len;
        var running: [scampering]*const paper.Mesh = undefined;
        inline for (scamper.packs, &running) |name, *mesh| mesh.* = &@field(r.figures, name).mesh;
        r.drawDithered(&running);
        r.drawDithered(&.{
            &r.figures.birds.mesh,
            &r.figures.shrooms.mesh,
            &r.figures.seeds.mesh,
            &r.figures.fissures.mesh,
            &r.figures.flyers.mesh,
            &r.figures.dragonflies.mesh,
        });
        effects_art.drawCoals(f.g.time, f.props.braziers, f.screen);
        gl.rlDrawRenderBatchActive();
        frame_watch.lap(.figures);
        if (f.props.braziers.len != 0) r.flamePass(f.g.time, effects_art.drawFlames, .{ f.camera, f.props.braziers, r.grove.source.recipes, f.screen });
        if (r.ride.shown) r.flamePass(f.g.time, effects_art.drawLanternFlames, .{ f.camera, r.ride.lamps.constSlice(), f.screen });
        frame_watch.lap(.fires);
    }

    fn drawGlows(f: *const Frame, lights: *lighting_lights.PlacedLights) void {
        const g = f.g;
        const glint = g.bowGlint();
        if (glint > 0) paper.translucentColor(effects_art.drawBowGlint, .{ glint, g, f.actors, render_target.cameraForward(f.camera), f.screen });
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
            paper.translucentColor(effects_art.drawPickupGlows, .{ lights.pickups.constSlice(), lights.pickup_colors.constSlice(), g.time });
        }
    }
};

test "the surface shader's uniforms leave room under NVIDIA's constant register limit" {
    const nvidia_constant_registers = 1024;
    try std.testing.expect(render_target.uniformRegisters(lighting_shaders.surface_fragment) <= nvidia_constant_registers * 3 / 4);
}

comptime {
    for (.{ "from", "to", "height", "reach", "from_press", "to_press" }, [_]usize{ 0, 2, 4, 5, 6, 7 }) |field, offset| {
        std.debug.assert(@offsetOf(foliage_tracks.Tread, field) == offset * @sizeOf(f32));
    }
}

test "a new map forgets grass tracks even when actors arrive near the old marks" {
    var renderer: Renderer = undefined;
    renderer.tracks = .{};
    const face = rl.Vector3.init(1, 0, 0);
    renderer.tracks.hero.follow(.init(0, 0, 0), face, 5);
    renderer.tracks.hold(1);
    defer renderer.tracks.deinit();
    renderer.tracks.foes[0].follow(.init(1, 0, 0), face, 5);
    renderer.resetMapEffects();
    renderer.tracks.hero.follow(.init(1, 0, 0), face, 7);
    try std.testing.expectEqual(@as(usize, 1), renderer.tracks.hero.marks.len);
    try std.testing.expectEqual(@as(usize, 0), renderer.tracks.foes[0].marks.len);
}

test "an empty dithered group skips GL setup" {
    var r: Renderer = undefined;
    const mesh = paper.Mesh{};
    r.drawDithered(&.{ &mesh, &mesh });
}

test "the opaque membrane pass skips hidden, faded, empty and clipped meshes without GL" {
    var r: Renderer = undefined;
    var membranes: [4]paper.Mesh = @splat(.{});
    r.figures.membranes = &membranes;
    var foes: [4]?art.Actors.Foe = @splat(null);
    var visibility: [4]f32 = @splat(0);
    var actors: art.Actors = .none;
    actors.foes = &foes;
    actors.visibility = &visibility;

    r.drawOpaqueFoeMeshes(&actors, &.{}, r.figures.membranes, null);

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
    const region = SceneView{ .ortho = projection };
    try std.testing.expect(effect_layer.reachesRegion(&region, actors.foes[1].?.bounds));
    try std.testing.expect(!effect_layer.reachesRegion(&region, actors.foes[3].?.bounds));
    const visible = &[_]usize{ 1, 2, 3 };
    r.drawOpaqueFoeMeshes(&actors, visible, r.figures.membranes, &region);
    const portrait = SceneView{ .perspective = .init(rl.math.matrixPerspective(std.math.pi / 2.0, 1, 0.1, 100)) };
    try std.testing.expect(!effect_layer.reachesRegion(&portrait, actors.foes[3].?.bounds));
    r.drawOpaqueFoeMeshes(&actors, visible, r.figures.membranes, &portrait);
}

test "streamed scenery drops the cached shadows only when it stands in their light" {
    var map = world.World{ .floor_w = 512, .floor_d = 512 };
    defer map.deinit();
    _ = try map.add(.{ .kind = .tree, .x = 0, .z = 0 });
    _ = try map.add(.{ .kind = .tree, .x = 140, .z = 0 });
    var r: Renderer = undefined;
    const ground = try @import("grove.zig").groundOf(&map);
    defer ground.destroy();
    r.grove = try Grove.init(&map, .{}, &.{}, ground);
    defer r.grove.deinit();
    r.upload_budget = .unlimited;
    r.previous_actors = null;
    r.static_target = null;
    const Step = struct {
        fn to(renderer: *Renderer, on: *const terrain.Ground, x: f32, moved: usize) !void {
            renderer.stream = .follow(null, v(x, 0, 0), 64);
            try renderer.streamScenery(on);
            try std.testing.expectEqual(moved, renderer.grove.moved.items.len);
        }
    };
    try Step.to(&r, ground, 0, 1);
    const direction = lighting_model.environment(vision.noon).direction;
    r.static_target = lighting_model.sunTarget(direction, .zero());
    const half = lighting_model.sun_extent / 2;
    r.sunlight_matrix = rl.math.matrixMultiply(rl.getCameraMatrix(Renderer.directionalShadowCamera(direction, r.static_target.?)), rl.math.matrixOrtho(-half, half, -half, half, lighting_model.sun_near, lighting_model.sun_far));
    try Step.to(&r, ground, 90, 1);
    try std.testing.expect(r.static_target != null);
    try Step.to(&r, ground, 200, 1);
    try std.testing.expect(r.static_target == null);
}

test "Glowcap casts lamp shadows without a belt lantern" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.traveler.lantern = false;
    var dark = art.Actors.init(&g, area);
    defer dark.deinit();
    var r: Renderer = undefined;
    r.static_target = null;
    r.previous_actors = &dark;
    const bounds = paper.Bounds{ .center = dark.lantern(), .radius = 1 };
    try std.testing.expect(!r.shades(bounds));
    g.traveler.buffs.glowcap = @import("consumables.zig").Buffs.full(.glowcap) / 2;
    var lit = art.Actors.init(&g, area);
    defer lit.deinit();
    try std.testing.expect(!lit.rig.lantern and lit.lantern_scale > 0);
    try std.testing.expect(!lit.sameCasters(&dark));
    r.previous_actors = &lit;
    try std.testing.expect(r.shades(bounds));
}

test "shadow maps follow weapon poses and light direction independently of cosmetic effects" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    for (g.foes) |*f| f.hp = 0;
    g.foes[0] = .spawn(.pib, v(-3.5, 0, -0.8));
    var actors = art.Actors.init(&g, area);
    defer actors.deinit();
    const sun = lighting_model.environment(vision.noon).direction;
    const target = lighting_model.sunTarget(sun, g.pos);
    var r: Renderer = undefined;
    r.scene = null;
    r.ride = .{};
    r.previous_actors = null;
    r.previous_light = sun;
    r.static_target = target;
    try std.testing.expect(r.shadowChanges(&actors, sun, target).lamp);
    var previous = art.Actors.init(&g, area);
    defer previous.deinit();
    r.previous_actors = &previous;
    g.feel.shake = 1;
    g.feel.flash = 0.4;
    g.hazards.pool(g.pos, 1, .{});
    g.hazards.puddles.slice()[0].age = 1;
    actors.prepare(&g, .{}, area);
    try std.testing.expect(!r.shadowChanges(&actors, sun, target).sun);
    g.time += 1;
    actors.prepare(&g, .{}, area);
    const idle = r.shadowChanges(&actors, sun, target);
    try std.testing.expect(idle.sun and idle.lamp);
    previous.prepare(&g, .{}, area);
    const panned = r.shadowChanges(&actors, sun, v(target.x + 2, target.y, target.z));
    try std.testing.expect(panned.static_sun and panned.sun and !panned.lamp);
    r.ride.shown = true;
    r.static_target = null;
    const riding = r.shadowChanges(&actors, sun, target);
    try std.testing.expect(riding.sun and riding.lamp and !riding.static_sun);
    r.ride.shown = false;
    try std.testing.expect(r.shadowChanges(&actors, sun, target).static_sun);
    r.static_target = target;
    r.scene = .{ .props = stone_art.Props.loaded(area), .moved = true };
    const edit = r.shadowChanges(&actors, sun, target);
    try std.testing.expect(edit.sun and edit.lamp);
    r.scene = null;
    const new_sun = r.shadowChanges(&actors, lighting_model.environment(vision.midnight).direction, target);
    try std.testing.expect(new_sun.sun and !new_sun.lamp);
    g.pos.x += 0.01;
    actors.prepare(&g, .{}, area);
    try std.testing.expect(r.shadowChanges(&actors, sun, target).lamp);
    g.foes[0].state = .windup;
    g.foes[0].timer = 0.4;
    previous.prepare(&g, .{}, area);
    g.foes[0].timer -= 0.02;
    actors.prepare(&g, .{}, area);
    const tell = r.shadowChanges(&actors, sun, target);
    try std.testing.expect(tell.sun and tell.lamp);
    previous.prepare(&g, .{}, area);
    g.foes[0].hp = 0;
    actors.prepare(&g, .{}, area);
    try std.testing.expect(r.shadowChanges(&actors, sun, target).lamp);

    var gate = arena.gateOf(.{ .kind = .iron_gate, .x = 0, .z = 1 });
    previous.prepare(&g, .{ .preview = .{ .bridges = &.{}, .gates = &.{gate} } }, area);
    gate.x += 1;
    actors.prepare(&g, .{ .preview = .{ .bridges = &.{}, .gates = &.{gate} } }, area);
    const gate_move = r.shadowChanges(&actors, sun, target);
    try std.testing.expect(gate_move.sun and gate_move.lamp and !gate_move.static_sun);
}

test "each frame prepares its actors outside the frame the shadow cache holds" {
    const frames = try std.testing.allocator.create([3]art.Actors);
    frames.* = @splat(.none);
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
    const row = data.row(.brazier);
    try std.testing.expectEqual(play.constSlice()[0][0] + 2, row[0][0]);
    const ghost = live[live.len - 1].pos;
    try std.testing.expectEqual([4]f32{ ghost.x, ghost.y, ghost.z, live[live.len - 1].fire().light }, row[live.len - 1]);
    const ghost_tile = binnedAt(&data, .fires, ghost.x, ghost.z);
    try std.testing.expect(std.mem.indexOfScalar(f32, ghost_tile, @floatFromInt(live.len - 1)) != null);
    r.scene = null;
    try std.testing.expectEqualSlices([4]f32, play.constSlice(), fireRow(r.props(area).braziers).constSlice());
}
