const std = @import("std");
const rl = @import("raylib");
const hero = @import("hero.zig");
const stone_art = @import("stone_art.zig");
const figure_pose = @import("figure_pose.zig");
const effects_art = @import("effects_art.zig");
const hero_action = @import("hero_action.zig");
const Wake = @import("hero_motion.zig").Wake;
const driver = @import("driver.zig");
const golem_model = @import("golem.zig");
const imp = @import("fire_imp.zig");
const spitter_scale = @import("spine_spitter.zig").scale;
const sim = @import("game.zig");
const FoeFamily = @import("foe_kind.zig").Family;
const gen = @import("generation.zig");
const wardrobe = @import("wardrobe.zig");
const grove = @import("grove.zig");
const arena = @import("arena.zig");
const art = @import("art.zig");
const ground_art = @import("ground_art.zig");
const paper = @import("paper.zig");
const calc = @import("calc.zig");
const capture_image = @import("capture.zig");
const render_target = @import("render_target.zig");
const V = rl.Vector3.init;
const crystal_model = @import("crystal.zig");
const crystalline_bud = @import("crystalline_bud.zig");
const cave_model = @import("cave.zig");

pub const Framing = struct { target_y: f32, height: f32, width: f32, pitch: f32 = 0.12 };

const script = @import("map_script.zig");
const Portrait = script.Portrait;
const portrait_size = 256;

pub fn portraitModel(portrait: Portrait) ?wardrobe.Model {
    return switch (portrait) {
        .none => null,
        inline else => |kind| @field(wardrobe.Model, @tagName(kind)),
    };
}

pub fn framing(model: wardrobe.Model) Framing {
    return switch (model) {
        .hero => .{ .target_y = 0.99, .height = 2.64, .width = 3.12 },
        .slime => .{ .target_y = 0.32, .height = 1.3, .width = 1.9 },
        .regal_slime => .{ .target_y = 0.90, .height = 2.35, .width = 2.65 },
        .pib => .{ .target_y = 0.78, .height = 1.95, .width = 2.7 },
        .cracked_fragment => .{ .target_y = 0.55, .height = 1.8, .width = 2.1 },
        .chest => .{ .target_y = 0.42, .height = 1.5, .width = 1.9, .pitch = 0.32 },
        .corruptor => .{ .target_y = 1.62, .height = 4.3, .width = 4.5, .pitch = 0.38 },
        .mimic => .{ .target_y = 0.75, .height = 2.1, .width = 3.0, .pitch = 0.32 },
        .iron_gate => .{ .target_y = arena.Gate.iron_post_height / 2, .height = 5, .width = 3.6, .pitch = 0.19 },
        .fog_door => .{ .target_y = 1.4, .height = 3.8, .width = 4.5, .pitch = 0.21 },
        .crystal => .{ .target_y = 0.85 * crystal_model.size, .height = 2.1 * crystal_model.size, .width = 2.0 * crystal_model.size, .pitch = 0.27 },
        .crystalline_bud => .{ .target_y = 0.98, .height = 2.65, .width = 2.7, .pitch = 0.3 },
        .cave => .{ .target_y = 1, .height = 2.8, .width = 3.1, .pitch = 0.22 },
        .ladder => .{ .target_y = 1, .height = 2.6, .width = 2.7, .pitch = 0.2 },
        .bird => .{ .target_y = 0.34, .height = 1.22, .width = 1.65 },
        .rat => .{ .target_y = 0.09, .height = 0.45, .width = 0.85, .pitch = 0.32 },
        .fish => .{ .target_y = 0, .height = 0.7, .width = 0.9, .pitch = 0.7 },
        .fireflies => .{ .target_y = 0.55, .height = 1.65, .width = 2.5 },
        .bloat => .{ .target_y = 1.26, .height = 2.1, .width = 2.3 },
        .sporeling => .{ .target_y = 0.54, .height = 1.52, .width = 1.7 },
        .skeleton_warrior => .{ .target_y = 1.05, .height = 2.65, .width = 2.8 },
        .fire_imp => .{ .target_y = 0.76 * imp.scale, .height = framing(.hero).height, .width = 3.32 * imp.scale, .pitch = 0.23 },
        .golem => .{ .target_y = 1.2 * golem_model.scale, .height = 2.8 * golem_model.scale, .width = 3.3 * golem_model.scale },
        .spine_spitter => .{ .target_y = 0.98 * spitter_scale, .height = 2.65 * spitter_scale, .width = 3.55 * spitter_scale },
        .twinned_centipede => .{ .target_y = 0.29, .height = 2.9, .width = 4.8, .pitch = 0.70 },
        .mother_lantern => .{ .target_y = 2.9, .height = 8.6, .width = 9, .pitch = 0.3 },
        .great_twinned_toad => .{ .target_y = 2, .height = 7.2, .width = 13.8, .pitch = 0.46 },
        .larva => .{ .target_y = 0.34, .height = 1.35, .width = 1.9, .pitch = 0.5 },
        .tree => .{ .target_y = 1.8, .height = 5.3, .width = 7.3 },
        .snag => .{ .target_y = 1.8, .height = 4.8, .width = 5.8 },
        .rope_bridge, .wood_bridge => .{ .target_y = 0.24, .height = 3.2, .width = 5.4, .pitch = 0.6 },
        .trunk_bridge, .snag_bridge => .{ .target_y = -0.14, .height = 1.9, .width = 4.6, .pitch = 0.56 },
        .grass => .{ .target_y = 0.23, .height = 1.0, .width = 1.9, .pitch = 0.32 },
        .ruins => .{ .target_y = stone_art.preview_ruins[0].top / 2, .height = 4.8, .width = 8.8, .pitch = 0.27 },
        .brazier => .{ .target_y = 0.32, .height = 1.28, .width = 1.8, .pitch = 0.32 },
        .floor => .{ .target_y = 0, .height = 4.9, .width = 7.4, .pitch = 0.84 },
        .stalagmite => .{ .target_y = 1.07, .height = 2.95, .width = 2, .pitch = 0.28 },
        .rock_shelf => .{ .target_y = 0.47, .height = 1.85, .width = 2.7, .pitch = 0.38 },
        .basalt_columns => .{ .target_y = 0.93, .height = 2.8, .width = 2.6, .pitch = 0.39 },
        .crystal_growth => .{ .target_y = 0.46, .height = 1.45, .width = 1.75, .pitch = 0.33 },
        .floor_crystals => .{ .target_y = 0.07, .height = 0.95, .width = 1.85, .pitch = 0.79 },
        .wall_crystals => .{ .target_y = 0.95, .height = 1.3, .width = 1.85, .pitch = 0.18 },
        .rocks => .{ .target_y = 0.8, .height = 2.5, .width = 4.4, .pitch = 0.27 },
        .small_rocks => .{ .target_y = 0.1, .height = 0.8, .width = 1.4, .pitch = 0.42 },
        .stump => .{ .target_y = 0.38, .height = 1.3, .width = 1.7, .pitch = 0.32 },
        .tall_grass => .{ .target_y = 0.55, .height = 1.5, .width = 1.7, .pitch = 0.2 },
        .cattails => .{ .target_y = 0.75, .height = 1.9, .width = 1.6, .pitch = 0.2 },
        .flowers => .{ .target_y = 0.25, .height = 0.8, .width = 1.1, .pitch = 0.32 },
        .mushroom_cluster => .{ .target_y = 0.37, .height = 1.32, .width = 1.8, .pitch = 0.28 },
        .puffballs => .{ .target_y = 0.13, .height = 0.8, .width = 1.32, .pitch = 0.40 },
        .shelf_fungus => .{ .target_y = 0.38, .height = 1.15, .width = 1.4, .pitch = 0.25 },
        .broadcap => .{ .target_y = 0.9, .height = 2.65, .width = 2.8, .pitch = 0.24 },
        .bellcap => .{ .target_y = 1.5, .height = 4.1, .width = 2.7, .pitch = 0.23 },
        .tablecap => .{ .target_y = 0.76, .height = 2.45, .width = 3.65, .pitch = 0.24 },
        .shipwreck => .{ .target_y = 1.1, .height = 4.6, .width = 7.2, .pitch = 0.29 },
        .debris => .{ .target_y = 0.32, .height = 2.2, .width = 5.8, .pitch = 0.44 },
    };
}

pub const Orbit = struct {
    yaw: f32 = -0.12,
    pitch: f32 = framing(.hero).pitch,

    pub fn turn(o: *Orbit, horizontal: f32, vertical: f32) void {
        o.yaw = @mod(o.yaw + horizontal, std.math.tau);
        o.pitch = std.math.clamp(o.pitch + vertical, -std.math.pi / 2.0, std.math.pi / 2.0);
    }

    fn camera(o: Orbit, model: wardrobe.Model, aspect: f32) rl.Camera3D {
        const view = calc.frame(o.yaw, o.pitch);
        const frame = framing(model);
        const target = V(0, frame.target_y, 0);
        return .{ .position = rl.math.vector3Add(target, rl.math.vector3Scale(view.forward, 5)), .target = target, .up = view.up, .projection = .orthographic, .fovy = @max(frame.height, frame.width / aspect) };
    }
};

const ClothUniform = enum { viewDir, lanternPos, lanternEnabled, heldFireScale, flamePass, keyLight, portraitMode, portraitLighting, time };
// The paper is unit 0; the viewer shows the models' own looks, never a map's cuts.
const ClothSampler = enum(i32) { materialData = 1 };
const no_cuts = wardrobe.Cuts{};

const Material = struct {
    texture: rl.Texture2D,
    cloth: rl.Shader,
    finishes: wardrobe.Finishes,
    uniforms: render_target.Locations(ClothUniform),

    fn init() !Material {
        const texture = try hero.loadPaper();
        errdefer rl.unloadTexture(texture);
        const cloth = try render_target.loadShader(render_target.glsl(paper.anchor_glsl ++ @import("great_twinned_toad.zig").motion_glsl ++ @embedFile("hero.vert")), render_target.glsl(@import("lighting_shaders.zig").material_glsl ++ @embedFile("hero.frag")), error.ModelShader);
        errdefer rl.unloadShader(cloth);
        try render_target.bindSamplers(ClothSampler, cloth);
        return .{ .texture = texture, .cloth = cloth, .finishes = try .require(cloth), .uniforms = try render_target.requireLocations(ClothUniform, cloth) };
    }
};

pub const Clip = enum {
    idle,
    walk,
    run,
    strafe,
    guard,
    block,
    parry,
    slash,
    heavy,
    roll,
    stagger,
    fallen,
    wake,
    pub fn name(clip: Clip) [:0]const u8 {
        return switch (clip) {
            .idle => "Idle",
            .walk => "Walk",
            .run => "Run",
            .strafe => "Strafe",
            .guard => "Guard",
            .block => "Block",
            .parry => "Parry",
            .slash => "Slash",
            .heavy => "Heavy attack",
            .roll => "Dodge roll",
            .stagger => "Stagger",
            .fallen => "Fallen",
            .wake => "Wake up",
        };
    }
};

const preview_origin = V(0, 0, 0);
const preview_loop_ticks = 168;
fn mannequin() sim.Game {
    return .{ .pos = preview_origin, .face = V(0, 0, 1) };
}

fn previewArena() *arena.Arena {
    const Preview = struct {
        var floor: arena.Arena = .{};
    };
    if (Preview.floor.version() == 0) {
        Preview.floor.init();
        Preview.floor.loadEditor(&.{}) catch unreachable;
    }
    return &Preview.floor;
}

pub const Viewer = struct {
    material: ?Material = null,
    plant: ?grove.Specimen = null,
    ruin: ?paper.VertexArray = null,
    scenery: ?paper.VertexArray = null,
    scenery_model: ?wardrobe.Model = null,
    figure: paper.Mesh = .{},
    shell: paper.Mesh = .{},
    figure_model: ?wardrobe.Model = null,
    fog_sealed: bool = false,
    bud_look: ?crystalline_bud.Look = null,
    game: sim.Game = mannequin(),
    clip: Clip = .idle,
    ticks: usize = 0,
    lag: f32 = 0,
    golem_time: f32 = 0,
    portrait_target: ?rl.RenderTexture2D = null,
    portrait_model: ?wardrobe.Model = null,
    portrait_looks: wardrobe.Looks = .{},
    portrait_style: script.PortraitStyle = .{},

    pub fn reset(viewer: *Viewer, clip: Clip) void {
        viewer.clip = clip;
        viewer.ticks = 0;
        viewer.lag = 0;
        viewer.game = mannequin();
        if (clip == .wake) {
            driver.restoreStartingCharacter(&viewer.game, .new_game);
            viewer.game.script.wake = .{};
        }
    }

    pub fn animate(viewer: *Viewer, model: wardrobe.Model, clip: Clip, dt: f32) void {
        switch (model) {
            .hero => viewer.advance(clip, dt),
            .golem => viewer.golem_time += dt,
            else => {},
        }
    }

    pub fn advance(viewer: *Viewer, clip: Clip, dt: f32) void {
        const area = previewArena();
        if (clip != viewer.clip) viewer.reset(clip);
        viewer.lag += dt;
        while (viewer.lag >= sim.tick) {
            viewer.lag -= sim.tick;
            const g = &viewer.game;
            if (clip == .wake) {
                const phase = viewer.ticks % sim.ticksOf(Wake.rise_time + 0.95);
                if (phase == 0) g.script.wake = .{};
                _ = driver.advanceWake(g, sim.tick, phase == sim.ticksOf(0.38));
                viewer.ticks += 1;
                continue;
            }
            const phase = viewer.ticks % preview_loop_ticks;
            const cue = phase == 15;
            var input = hero_action.Input{ .aim = V(0, 0, 1) };
            switch (clip) {
                .idle => {},
                .walk, .run => {
                    input.move = V(0, 0, 1);
                    input.run = clip == .run;
                },
                .strafe => {
                    input.guard = true;
                    input.move = V(1, 0, 0);
                },
                .guard => input.guard = true,
                .block, .parry => {
                    input.guard = clip == .block and phase >= 8 and phase < 122;
                    input.parry = clip == .parry and phase == 34;
                    if (phase == 44) {
                        g.foes[0] = .spawn(.pib, V(0, 0, 1.30));
                        g.foes[0].face = V(0, 0, -1);
                        g.foes[0].state = .windup;
                        g.foes[0].timer = sim.tick;
                    }
                },
                .slash => input.attack = cue,
                .heavy => input.heavy = cue,
                .roll => input.roll = cue,
                .stagger => if (cue) g.start(.stagger),
                .fallen => g.state = .dead,
                .wake => unreachable,
            }
            g.traveler.stamina = g.traveler.stats.maxStamina();
            g.update(input, area);
            if (clip == .block or clip == .parry) g.foes[0].hp = 0;
            g.pos = preview_origin;
            viewer.ticks += 1;
        }
    }

    pub fn deinit(viewer: *Viewer) void {
        if (viewer.portrait_target) |target| rl.unloadRenderTexture(target);
        viewer.figure.deinit();
        viewer.shell.deinit();
        if (viewer.plant) |p| p.deinit();
        if (viewer.ruin) |ruin| ruin.deinit();
        if (viewer.scenery) |mesh| mesh.deinit();
        if (viewer.material) |*m| {
            m.finishes.deinit();
            rl.unloadShader(m.cloth);
            rl.unloadTexture(m.texture);
        }
    }

    pub fn draw(viewer: *Viewer, model: wardrobe.Model, part: wardrobe.Part, orbit: Orbit, looks: wardrobe.Looks, shoot_detail: bool) !void {
        try viewer.drawAt(model, part, orbit, looks, shoot_detail, rl.getTime());
    }

    pub fn drawAt(viewer: *Viewer, model: wardrobe.Model, part: wardrobe.Part, orbit: Orbit, looks: wardrobe.Looks, shoot_detail: bool, clock: f64) !void {
        try viewer.drawModel(model, part, orbit, looks, shoot_detail, null, .{}, clock);
    }

    pub fn portrait(viewer: *Viewer, which: Portrait, looks: wardrobe.Looks, style: script.PortraitStyle) !?rl.Texture2D {
        const model = portraitModel(which) orelse return null;
        if (viewer.portrait_target == null) viewer.portrait_target = try rl.loadRenderTexture(portrait_size, portrait_size);
        const target = viewer.portrait_target.?;
        if (viewer.portrait_model != model or !std.meta.eql(viewer.portrait_looks, looks) or !std.meta.eql(viewer.portrait_style, style)) {
            viewer.portrait_model = null;
            rl.beginTextureMode(target);
            defer rl.endTextureMode();
            const close: Framing = switch (which) {
                .none => unreachable,
                .hero => .{ .target_y = 1.4, .height = 0.73, .width = 0.73 },
                .pib => .{ .target_y = 1.12, .height = 0.92, .width = 0.92 },
                .golem => .{ .target_y = 1.96 * golem_model.scale, .height = 1.52 * golem_model.scale, .width = 1.52 * golem_model.scale },
                .bloat => .{ .target_y = 1.55, .height = 1.45, .width = 1.45 },
                .spine_spitter => .{ .target_y = 1.05 * spitter_scale, .height = 1.6 * spitter_scale, .width = 1.6 * spitter_scale },
                .slime, .regal_slime, .bird, .rat => close_up: {
                    var frame = framing(model);
                    frame.height *= 0.8;
                    frame.width *= 0.8;
                    break :close_up frame;
                },
            };
            try viewer.drawModel(model, undefined, .{ .yaw = 0.23, .pitch = 0.06 }, looks, false, close, style, rl.getTime());
            viewer.portrait_model = model;
            viewer.portrait_looks = looks;
            viewer.portrait_style = style;
        }
        return target.texture;
    }

    fn drawModel(viewer: *Viewer, model: wardrobe.Model, part: wardrobe.Part, orbit: Orbit, looks: wardrobe.Looks, shoot_detail: bool, close: ?Framing, style: script.PortraitStyle, clock: f64) !void {
        const time: f32 = @floatCast(clock);
        if (viewer.material == null) viewer.material = try Material.init();
        const m = &viewer.material.?;
        const window = if (close != null) rl.Vector2.init(portrait_size, portrait_size) else render_target.windowPixels();
        const width = window.x;
        const height = window.y;
        var camera = orbit.camera(model, render_target.windowAspect());
        if (close) |frame| {
            const delta = V(if (model == .golem) -0.33 * golem_model.scale else 0, frame.target_y - camera.target.y, 0);
            camera.position = rl.math.vector3Add(camera.position, delta);
            camera.target = rl.math.vector3Add(camera.target, delta);
            camera.fovy = @max(frame.height, frame.width);
        }
        const inspecting = shoot_detail and model == .tree;
        if (model.generator()) |kind| if (gen.specimen(kind)) {
            if (viewer.plant == null or viewer.plant.?.kind != kind or !viewer.plant.?.recipes.matches(looks.generators, kind)) {
                var next = try grove.Specimen.init(kind, looks.generators);
                errdefer next.deinit();
                try next.upload();
                if (viewer.plant) |p| p.deinit();
                viewer.plant = next;
            }
            if (inspecting or kind == .great_twinned_toad or !looks.generators.matches(.{}, kind)) {
                const plant = viewer.plant.?;
                const bounds = if (inspecting) plant.shoot.? else plant.bounds;
                const offset = rl.math.vector3Subtract(camera.position, camera.target);
                camera.target = bounds.center;
                camera.position = rl.math.vector3Add(camera.target, offset);
                camera.fovy = bounds.radius * @max(2.16, 3.8 * height / width);
            }
        };
        if (model == .ruins and viewer.ruin == null) viewer.ruin = try stone_art.previewRuin();
        if (model.generator() == null and model.scenery() and viewer.scenery_model != model) {
            const next = try grove.sceneryPreview(model);
            if (viewer.scenery) |mesh| mesh.deinit();
            viewer.scenery = next;
            viewer.scenery_model = model;
        }
        if (model == .hero and close == null) switch (viewer.clip) {
            .slash, .heavy, .roll => camera.fovy *= 1.39,
            else => {},
        };
        const canvas = rl.Rectangle.init(0, 0, width, height);
        if (close != null) {
            const top = @import("wardrobe.zig").hexColor(style.background_top, 255);
            const bottom = @import("wardrobe.zig").hexColor(style.background_bottom, 255);
            const middle = rl.colorLerp(top, bottom, 0.55);
            rl.clearBackground(bottom);
            rl.drawRectangleGradientEx(canvas, top, bottom, bottom, middle);
            rl.drawCircleGradient(portrait_size * 13 / 32, portrait_size * 9 / 32, portrait_size * 9 / 16, rl.colorLerp(top, rl.Color.white, 0.24).fade(0.5), top.fade(0));
        } else {
            rl.clearBackground(rl.Color.init(225, 215, 193, 255));
            rl.drawTexturePro(m.texture, canvas, canvas, rl.Vector2.init(0, 0), 0, rl.Color.init(200, 187, 164, 100));
        }
        try m.finishes.apply(m.cloth, looks, &no_cuts);
        rl.beginMode3D(camera);
        defer rl.endMode3D();
        rl.gl.rlDisableBackfaceCulling();
        defer rl.gl.rlEnableBackfaceCulling();
        const key = if (close != null)
            calc.Rotation.of(orbit.yaw + std.math.degreesToRadians(@as(f32, @floatFromInt(style.key_angle)))).yaw(V(0, 0.56, 0.83))
        else
            calc.Rotation.of(orbit.yaw).yaw(V(-0.58, 0.67, 0.46));
        m.uniforms.put(m.cloth, .viewDir, rl.math.vector3Negate(render_target.cameraForward(camera)));
        m.uniforms.put(m.cloth, .keyLight, key);
        m.uniforms.put(m.cloth, .time, time);
        m.uniforms.put(m.cloth, .portraitMode, close != null);
        m.uniforms.put(m.cloth, .portraitLighting, V(@floatFromInt(style.key), @floatFromInt(style.fill), @floatFromInt(style.rim)).scale(0.01));
        {
            rl.beginShaderMode(m.cloth);
            defer rl.endShaderMode();
            render_target.bindUnit(@intFromEnum(ClothSampler.materialData), m.finishes.texture.?.id);
            if (model != .hero) m.uniforms.put(m.cloth, .lanternEnabled, false);
            m.uniforms.put(m.cloth, .heldFireScale, if (model == .fire_imp) imp.scale else 0);
            const facing = V(0, 0, 1);
            switch (model) {
                .hero => {
                    viewer.figure_model = null;
                    const rig = figure_pose.heroRig(if (close != null) &portrait_pose else &viewer.game, previewArena());
                    m.uniforms.put(m.cloth, .lanternPos, rig.lampCenter());
                    m.uniforms.put(m.cloth, .lanternEnabled, rig.lantern);
                    try hero.build(&rig, false, &viewer.figure);
                    viewer.drawFigure(m, false);
                },
                .cracked_fragment, .crystal, .fireflies => {},
                .fire_imp => {
                    const pose = imp.Pose{ .pos = preview_origin, .face = facing, .clock = time };
                    viewer.figure_model = null;
                    const fire = pose.flameCenter();
                    m.uniforms.put(m.cloth, .lanternPos, fire);
                    m.uniforms.put(m.cloth, .lanternEnabled, true);
                    imp.dress(pose, false, &viewer.figure);
                    try viewer.figure.upload();
                    viewer.drawFigure(m, false);
                    m.uniforms.put(m.cloth, .flamePass, true);
                    paper.translucent(effects_art.drawImpFire, .{ camera, pose, 1 });
                    m.uniforms.put(m.cloth, .flamePass, false);
                },
                .crystalline_bud => {
                    const look = crystalline_bud.Look.of(&looks);
                    if (viewer.bud_look == null or !std.meta.eql(viewer.bud_look.?, look)) viewer.figure_model = null;
                    viewer.bud_look = look;
                    try viewer.drawStill(m, model, crystalline_bud.Figure{ .pose = preview_bud, .look = look }, crystalline_bud.Figure.append);
                },
                .ladder => ground_art.previewLadder(),
                .cave => try viewer.drawStill(m, model, cave_model.Pose{
                    .at = .{ .kind = .vine_cave, .foot = V(0, -arena.floor_y, 0), .into = V(0, 0, -1), .half = cave_model.half_width, .seed = 7 },
                    .opacity = 255,
                }, cave_model.preview),
                .iron_gate => try viewer.drawStill(m, model, art.IronGate{ .at = .{ .x = 0, .y = -arena.floor_y, .z = 0, .iron = true }, .opacity = 1 }, art.IronGate.append),
                .fog_door => {
                    var at = arena.gateOf(.{ .kind = .fog_door, .x = 0, .z = 0, .shape = @import("jitter.zig").defaultShape(.fog_door) });
                    at.y = -arena.floor_y;
                    const sealed = part == .fog_sealed;
                    if (viewer.fog_sealed != sealed) viewer.figure_model = null;
                    viewer.fog_sealed = sealed;
                    at.fog.?.mist.warmth = if (sealed) 1 else 0;
                    try viewer.drawStill(m, model, art.FogDoor{ .at = at, .opacity = 1, .time = 0 }, art.FogDoor.append);
                },
                .chest => {
                    viewer.figure_model = null;
                    const swing: f32 = @floatCast(0.5 - 0.5 * @cos(clock * 1.6));
                    const pose = @import("chest.zig").Pose{ .pos = preview_origin, .turn = .of(-30), .open = swing };
                    pose.append(viewer.figure.start());
                    try viewer.figure.upload();
                    viewer.drawFigure(m, false);
                },
                inline .bird, .rat => |critter| {
                    const Pose = if (critter == .bird) @import("bird.zig").Pose else @import("rat.zig").Pose;
                    try viewer.drawStill(m, model, Pose{ .pos = preview_origin, .yaw = 0.8 }, Pose.append);
                },
                .fish => try viewer.drawStill(m, model, preview_origin, @import("fish.zig").appendPreview),
                .trunk_bridge, .snag_bridge, .rope_bridge, .wood_bridge => {
                    const built = model == .rope_bridge or model == .wood_bridge;
                    const run: f32 = if (built) 4.2 else 3.6;
                    const turn = arena.masonry.Turn.of(67);
                    const half = turn.apply(0, run / 2);
                    const span = arena.bridge.Span{
                        .root = V(-half.x, -arena.floor_y, -half.y),
                        .tip = V(half.x, -arena.floor_y, half.y),
                        .turn = turn,
                        .run = run,
                        .half_width = if (built) 0.78 else 0.4,
                        .planks = if (built) .{ .rope = model == .rope_bridge, .wear = 0.45, .sag = if (model == .rope_bridge) 0.15 else 0 } else null,
                        .snag = model == .snag_bridge,
                        .sample = wardrobe.neutral_sample,
                        .fitting = .{},
                    };
                    const Pose = arena.bridge.Pose;
                    try viewer.drawStill(m, model, Pose.of(span, 1), Pose.append);
                },
                .ruins => viewer.ruin.?.drawRange(m.cloth, rl.gl.rlGetTextureIdDefault(), 0, viewer.ruin.?.count),
                .brazier => stone_art.brazier(V(0, arena.brazier_y, 0)),
                .floor => ground_art.previewFloor(part),
                inline else => |kind| {
                    if (comptime kind == .great_twinned_toad) {
                        viewer.plant.?.draw(m.cloth, inspecting);
                    } else if (comptime kind.foeKind()) |foe| {
                        const family = comptime FoeFamily.of(foe);
                        var pose = if (family == .slime)
                            figure_pose.FoePose{ .slime = .{ .pos = preview_origin, .face = facing, .regal = foe == .regal_slime, .size = sim.tuning(foe).size } }
                        else
                            @unionInit(figure_pose.FoePose, @tagName(family), .{ .pos = preview_origin, .face = facing });
                        var animated = true;
                        switch (family) {
                            .golem => pose.golem.wave = viewer.golem_time * golem_model.wave_rate,
                            .mother_lantern => {
                                pose.mother_lantern.look = .of(&looks, &.{}, .{});
                                pose.mother_lantern.clock = time;
                            },
                            .larva => {
                                pose.larva.eyes = wardrobe.Cuts.dyed(&.{}, .{}, .larva_eyes, &looks);
                                pose.larva.clock = time;
                            },
                            .sporeling => pose.sporeling.clock = time,
                            .mimic => pose.mimic.clock = time,
                            .corruptor => {
                                pose.corruptor.preview(time);
                                pose.corruptor.bulbs = wardrobe.Cuts.dyed(&.{}, .{}, .corruptor_bulbs, &looks);
                            },
                            .skeleton_warrior => pose.skeleton_warrior.idle(time),
                            else => animated = false,
                        }
                        if (viewer.figure_model != model or animated) {
                            viewer.figure_model = null;
                            try pose.build(false, false, &viewer.figure, &viewer.shell);
                            viewer.figure_model = model;
                        }
                        viewer.drawFigure(m, viewer.shell.uploaded != 0);
                    } else if (comptime kind.generator() != null) {
                        viewer.plant.?.draw(m.cloth, inspecting);
                    } else if (comptime kind.scenery()) {
                        const mesh = viewer.scenery.?;
                        mesh.drawRange(m.cloth, rl.gl.rlGetTextureIdDefault(), 0, mesh.count);
                    } else @compileError("missing preview for " ++ @tagName(kind));
                },
            }
        }
        if (model == .cracked_fragment) paper.translucent(effects_art.drawCrackedFragment, .{ effects_art.crackedFragmentCenter(preview_origin), time, @as(f32, 1), wardrobe.ColorLook.of(.pickup_glow, looks.pickup_glow) });
        if (model == .crystalline_bud) paper.translucent(crystalline_bud.Pose.drawGlow, .{ preview_bud, camera, time, viewer.bud_look.? });
        if (model == .fireflies) paper.translucent(@import("firefly.zig").preview, .{time});
        if (model == .hero and close == null) paper.translucent(effects_art.previewSwoosh, .{ &viewer.game, camera });
        if (model == .crystal) {
            const glow = 0.5 - 0.5 * @cos(time * 0.7);
            const pose = preview_crystal.pose(time);
            const light = wardrobe.ColorLook.of(.rest_glow, looks.rest_glow);
            crystal_model.drawGem(&pose, glow, 1, camera.position, .of(.rest_crystal, looks.rest_crystal), light);
            paper.translucent(crystal_model.drawMotes, .{ &pose, time, glow, @as(f32, 1), light });
        }
    }

    const preview_bud = crystalline_bud.Pose{ .foot = preview_origin, .growth = 1, .opacity = 1 };
    const preview_crystal = crystal_model.Site{ .foot = preview_origin, .turn = .of(-30), .seed = 7 };
    const portrait_pose = mannequin();

    fn drawStill(viewer: *Viewer, m: *const Material, model: wardrobe.Model, subject: anytype, comptime append: fn (@TypeOf(subject), *paper.Mesh) void) !void {
        if (viewer.figure_model != model) {
            viewer.figure_model = null;
            const mesh = viewer.figure.start();
            append(subject, mesh);
            try mesh.upload();
            viewer.figure_model = model;
        }
        if (model == .fog_door) return paper.translucent(paper.Mesh.draw, .{ &viewer.figure, m.cloth, m.texture.id });
        viewer.drawFigure(m, false);
    }

    fn drawFigure(viewer: *const Viewer, m: *const Material, membrane: bool) void {
        viewer.figure.draw(m.cloth, m.texture.id);
        if (membrane) paper.translucent(paper.Mesh.draw, .{ &viewer.shell, m.cloth, m.texture.id });
    }

    pub fn captureMotion(viewer: *Viewer, font: rl.Font, looks: wardrobe.Looks) !void {
        const studies = [std.meta.fields(Clip).len]struct { clip: Clip, yaw: f32, peak: usize }{
            .{ .clip = .walk, .yaw = -1.18, .peak = 9 },
            .{ .clip = .run, .yaw = 2.41, .peak = 6 },
            .{ .clip = .strafe, .yaw = 0.48, .peak = 9 },
            .{ .clip = .slash, .yaw = -0.42, .peak = 5 },
            .{ .clip = .heavy, .yaw = -1.24, .peak = 9 },
            .{ .clip = .roll, .yaw = -1.36, .peak = 4 },
            .{ .clip = .guard, .yaw = 0.55, .peak = 12 },
            .{ .clip = .block, .yaw = -0.85, .peak = 8 },
            .{ .clip = .parry, .yaw = 0.69, .peak = 8 },
            .{ .clip = .idle, .yaw = -0.65, .peak = 2 },
            .{ .clip = .stagger, .yaw = -0.9, .peak = 6 },
            .{ .clip = .fallen, .yaw = -1.12, .peak = 24 },
            .{ .clip = .wake, .yaw = -1.29, .peak = 10 },
        };
        comptime {
            var seen = std.EnumSet(Clip).initEmpty();
            for (studies) |study| {
                if (seen.contains(study.clip)) @compileError("duplicate capture study for " ++ @tagName(study.clip));
                seen.insert(study.clip);
            }
        }
        const square = capture_image.squareView();
        const side: i32 = @intFromFloat(square.width);
        const tile = 288;
        const frames = 28;
        var film = capture_image.Sheet.init(studies.len * frames, studies.len, tile, tile);
        defer film.deinit();
        var poses = capture_image.Sheet.init(studies.len, 4, side, side);
        defer poses.deinit();
        for (studies, 0..) |study, col| {
            const clip = study.clip;
            viewer.reset(clip);
            for (0..frames) |frame| {
                const ticks: usize = switch (clip) {
                    .fallen, .wake => 16,
                    else => @divExact(preview_loop_ticks, frames),
                };
                for (0..ticks) |_| viewer.advance(clip, sim.tick);
                rl.beginDrawing();
                defer rl.endDrawing();
                try viewer.draw(.hero, .coat, .{ .yaw = study.yaw }, looks, false);
                captionSquare(font, clip.name(), square, 30);
                const image = try capture_image.readScreen();
                defer rl.unloadImage(image);
                if (frame == study.peak) poses.addImage(image, square, col);
                film.addImage(image, square, frame * studies.len + col);
            }
        }
        try poses.save("hero-actions.png");
        try film.save("hero-motion-strip.png");
    }

    pub fn captureSheet(viewer: *Viewer, font: rl.Font, looks: wardrobe.Looks) !void {
        const half_pi: f32 = std.math.pi / 2.0;
        const views = [_]struct { [:0]const u8, Orbit }{
            .{ "Front", .{ .yaw = 0, .pitch = 0.07 } },
            .{ "Back", .{ .yaw = std.math.pi, .pitch = 0.07 } },
            .{ "Sword side", .{ .yaw = -half_pi, .pitch = 0.03 } },
            .{ "Shield side", .{ .yaw = half_pi, .pitch = 0.03 } },
            .{ "Above", .{ .yaw = 0, .pitch = half_pi } },
            .{ "Below", .{ .yaw = 0, .pitch = -half_pi } },
        };
        const square = capture_image.squareView();
        const side: i32 = @intFromFloat(square.width);
        var sheet = capture_image.Sheet.init(views.len, 3, side, side);
        defer sheet.deinit();
        viewer.reset(.idle);
        for (views, 0..) |sample, i| {
            rl.beginDrawing();
            defer rl.endDrawing();
            try viewer.draw(.hero, .coat, sample[1], looks, false);
            captionSquare(font, sample[0], square, 25);
            try sheet.addScreen(square, i);
        }
        try sheet.save("hero-turnaround.png");
    }

    pub fn captureWake(viewer: *Viewer, font: rl.Font, looks: wardrobe.Looks) !void {
        const square = capture_image.squareView();
        const yaws = [_]f32{ 0.37, -std.math.pi / 2.0, 2.50 };
        const ages = [_]f32{ 0, 0.48, 0.91, 1.34, 1.73, 2.03, 2.45, Wake.rise_time };
        var sheet = capture_image.Sheet.init(yaws.len * ages.len, ages.len, 248, 248);
        defer sheet.deinit();
        viewer.reset(.wake);
        for (ages, 0..) |age, column| {
            viewer.game.script.wake = .{ .elapsed = age, .rise = age };
            for (yaws, 0..) |yaw, row| {
                rl.beginDrawing();
                defer rl.endDrawing();
                try viewer.draw(.hero, .coat, .{ .yaw = yaw, .pitch = 0.25 }, looks, false);
                var label: [20]u8 = undefined;
                captionSquare(font, try std.fmt.bufPrintZ(&label, "{d:.2} s", .{age}), square, 42);
                try sheet.addScreen(square, row * ages.len + column);
            }
        }
        try sheet.save("hero-wake.png");
    }
};

fn captionSquare(font: rl.Font, text: [:0]const u8, square: rl.Rectangle, size: f32) void {
    rl.drawTextEx(font, text, rl.Vector2.init(square.x + 20, square.y + square.height - 48), size, 0.4, rl.Color.init(74, 61, 54, 255));
}

test "viewer plays live game actions and advances cloth independently of render rate" {
    var a = Viewer{};
    var b = Viewer{};
    a.advance(.run, 24 * sim.tick);
    for (0..24) |_| b.advance(.run, sim.tick);
    try std.testing.expectApproxEqAbs(a.game.motion.gait, b.game.motion.gait, 0.03);
    const folds = b.game.motion.folds();
    try std.testing.expect(folds[1][3].z < folds[0][3].z and folds[0][3].z < 0);
    try std.testing.expectEqual(preview_origin, b.game.pos);
    for (0..35) |_| b.advance(.heavy, sim.tick);
    try std.testing.expectEqual(.heavy, b.game.current.action);
    b.reset(.idle);
    try std.testing.expectEqual(@as(f32, 0), b.game.motion.moving);
}

test "camera remains upright and points at the hero at either orbital pole" {
    var orbit = Orbit{};
    for ([_]f32{ -5, 10 }) |tilt| {
        orbit.turn(1.23, tilt);
        const camera = orbit.camera(.hero, 1);
        const direction = render_target.cameraForward(camera);
        try std.testing.expectApproxEqAbs(@as(f32, 0), rl.math.vector3DotProduct(camera.up, direction), 0.00001);
        try std.testing.expectApproxEqAbs(@as(f32, 1), rl.math.vector3Length(camera.up), 0.00001);
    }
}

test "shield studies receive the same hit as a held or timed gameplay guard" {
    const area = try arena.testArena();
    defer area.destroy();
    const maps = @import("world.zig");
    var raised = maps.World{};
    defer raised.deinit();
    @memset(&raised.terrain.levels, 1);
    _ = try raised.add(.{ .kind = .pier, .x = 0, .z = 0.65, .shape = .{ .w = 0.5, .d = 0.4, .top = 2.0 } });
    try area.loadEditor(&raised);
    const raised_ground = area.groundMap();
    for ([_]Clip{ .block, .parry }) |clip| {
        var viewer = Viewer{};
        for (0..54) |_| viewer.advance(clip, sim.tick);
        try std.testing.expectEqual(if (clip == .block) sim.Feedback.block else sim.Feedback.parry, viewer.game.feel.feedback);
        try std.testing.expectEqual(clip == .block, viewer.game.guard);
        try std.testing.expectEqual(raised_ground, area.groundMap());
        try std.testing.expect(area.blocks().len > 0);
    }
}

test "running keeps the gaze within six degrees of horizontal" {
    var viewer = Viewer{};
    for (0..180) |_| {
        viewer.advance(.run, sim.tick);
        const actors = art.Actors.init(&viewer.game, previewArena());
        const r = figure_pose.heroRig(&viewer.game, previewArena());
        try std.testing.expectEqualDeep(actors.rig, r);
        const pitch = actors.hero.body.tilt + r.bend.radians() + r.head.radians();
        try std.testing.expect(@abs(pitch) < std.math.degreesToRadians(@as(f32, 6)));
    }
    try std.testing.expect(viewer.game.motion.run() > 0.99);
}
