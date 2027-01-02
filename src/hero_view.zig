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
const brawler = @import("fungal_brawler.zig");
const bandit = @import("bandit.zig");
const imp = @import("fire_imp.zig");
const spitter_scale = @import("spine_spitter.zig").scale;
const warrior_size = @import("skeleton_warrior.zig").size;
const sim = @import("game.zig");
const FoeFamily = @import("foe_kind.zig").Family;
const gen = @import("generation.zig");
const wardrobe = @import("wardrobe.zig");
const placement = @import("placement.zig");
const percent = placement.percent;
const grove = @import("grove.zig");
const arena = @import("arena.zig");
const art = @import("art.zig");
const ground_art = @import("ground_art.zig");
const paper = @import("paper.zig");
const calc = @import("calc.zig");
const capture_image = @import("capture.zig");
const render_target = @import("render_target.zig");
const sim_time = @import("sim_time.zig");
const foe_model = @import("foe.zig");
const combat = @import("combat.zig");
const V = rl.Vector3.init;
const crystal_model = @import("crystal.zig");
const crystalline_bud = @import("crystalline_bud.zig");
const cave_model = @import("cave.zig");
const minecart_art = @import("minecart_art.zig");

pub const Framing = struct { target_y: f32, height: f32, width: f32, pitch: f32 = 0.12 };

const script = @import("map_script.zig");
const portraits = @import("portraits.zig");
const retro = @import("retro.zig");
const portrait_size = 512;

const CloseUp = struct { pivot: rl.Vector3, height: f32 };

fn closeUp(figure: portraits.Figure) CloseUp {
    return switch (figure) {
        .none => unreachable,
        .hero => .{ .pivot = V(0, 1.4, 0), .height = 0.73 },
        .pib => .{ .pivot = V(0, 1.12, 0), .height = 0.92 },
        .luido => .{ .pivot = V(0, 1.05, 0), .height = 1.0 },
        .wunda => .{ .pivot = V(0, 1.55, 0), .height = 1.05 },
        .wolf => .{ .pivot = V(0, 1.2, 0.7), .height = 1.15 },
        .bandit_lord => close: {
            const build = bandit.physique(.bandit_lord);
            break :close .{ .pivot = V(0, 0.81 * build.top * build.scale, 0), .height = 0.44 * build.top * build.scale };
        },
        .golem => .{ .pivot = V(-0.33, 1.96, 0).scale(golem_model.scale), .height = 1.52 * golem_model.scale },
        .bloat => .{ .pivot = V(0, 1.55, 0), .height = 1.45 },
        .spine_spitter => .{ .pivot = V(0, 1.05 * spitter_scale, 0), .height = 1.6 * spitter_scale },
        .slime, .regal_slime, .bird, .rat => close: {
            const frame = framing(portraits.modelOf(figure).?);
            break :close .{ .pivot = V(0, frame.target_y, 0), .height = 0.8 * @max(frame.height, frame.width) };
        },
    };
}

const Sitting = struct {
    figure: portraits.Figure,
    style: *const portraits.Style,
    side: f32 = portrait_size,

    fn orbit(s: Sitting) Orbit {
        return .{ .yaw = 0.23 + radians(s.style.turn), .pitch = 0.06 + radians(s.style.tilt) };
    }

    fn camera(s: Sitting) rl.Camera3D {
        const close = closeUp(s.figure);
        const view = calc.frame(s.orbit().yaw, s.orbit().pitch);
        const height = close.height * 100 / @as(f32, @floatFromInt(s.style.zoom));
        var out = rl.Camera3D{ .position = close.pivot.add(view.forward.scale(5)), .target = close.pivot, .up = view.up, .projection = .orthographic, .fovy = height };
        const basis = render_target.cameraBasis(out);
        const slide = basis.right.scale(percent(s.style.across) * height).add(basis.up.scale(percent(s.style.up) * height));
        out.position = out.position.subtract(slide);
        out.target = out.target.subtract(slide);
        return out;
    }

    fn keyLight(s: Sitting) rl.Vector3 {
        const height = radians(s.style.key_height);
        return calc.Rotation.of(s.orbit().yaw + radians(s.style.key_angle)).yaw(V(0, @sin(height), @cos(height)));
    }

    fn drawBackdrop(s: Sitting) void {
        const top = wardrobe.hexColor(s.style.background_top, 255);
        const bottom = wardrobe.hexColor(s.style.background_bottom, 255);
        rl.clearBackground(bottom);
        rl.drawRectangleGradientEx(.init(0, 0, s.side, s.side), top, bottom, bottom, rl.colorLerp(top, bottom, 0.55));
        const glow = rl.Vector2.init(s.side * 13 / 32, s.side * 9 / 32);
        rl.drawCircleGradient(@intFromFloat(glow.x), @intFromFloat(glow.y), s.side * 9 / 16, rl.colorLerp(top, rl.Color.white, 0.24).fade(0.5), top.fade(0));
    }

    fn radians(degrees: i16) f32 {
        return std.math.degreesToRadians(@as(f32, @floatFromInt(degrees)));
    }
};

pub fn framing(model: wardrobe.Model) Framing {
    return switch (model) {
        .hero => .{ .target_y = 0.99, .height = 2.64, .width = 3.12 },
        .slime => .{ .target_y = 0.32, .height = 1.3, .width = 1.9 },
        .regal_slime => .{ .target_y = 0.90, .height = 2.35, .width = 2.65 },
        .pib => .{ .target_y = 0.78, .height = 1.95, .width = 2.7 },
        .cracked_fragment => .{ .target_y = 0.55, .height = 1.8, .width = 2.1 },
        .chest => .{ .target_y = 0.42, .height = 1.5, .width = 1.9, .pitch = 0.32 },
        .fungal_warden => .{ .target_y = 5.1, .height = 11.8, .width = 7.4, .pitch = 0.16 },
        .fungal_oaf, .fungal_ravager => blk: {
            const scale = brawler.physique(brawler.Breed.of(model).?).scale;
            break :blk .{ .target_y = 1.35 * scale, .height = 3.4 * scale, .width = 3.0 * scale, .pitch = 0.2 };
        },
        .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => blk: {
            const build = bandit.physique(bandit.Breed.of(model).?);
            const tall = build.top * build.scale;
            break :blk .{ .target_y = 0.52 * tall, .height = 1.36 * tall, .width = 1.5 * tall, .pitch = 0.16 };
        },
        .fungal_devourer => .{ .target_y = 1.28, .height = 3.4, .width = 3.8, .pitch = 0.31 },
        .split_morel => .{ .target_y = 1.23, .height = 3.28, .width = 3.8, .pitch = 0.32 },
        .corruptor => .{ .target_y = 1.62, .height = 4.3, .width = 4.5, .pitch = 0.38 },
        .mimic => .{ .target_y = 0.75, .height = 2.1, .width = 3.0, .pitch = 0.32 },
        .quayside_scavenger => .{ .target_y = 1.45, .height = 3.9, .width = 4.2, .pitch = 0.2 },
        .iron_gate => .{ .target_y = arena.Gate.iron_post_height / 2, .height = 5, .width = 3.6, .pitch = 0.19 },
        .fog_door => .{ .target_y = 1.4, .height = 3.8, .width = 4.5, .pitch = 0.21 },
        .crystal => .{ .target_y = 0.85 * crystal_model.size, .height = 2.1 * crystal_model.size, .width = 2.0 * crystal_model.size, .pitch = 0.27 },
        .crystalline_bud => .{ .target_y = 0.98, .height = 2.65, .width = 2.7, .pitch = 0.3 },
        .cave => .{ .target_y = 1, .height = 2.8, .width = 3.1, .pitch = 0.22 },
        .ladder => .{ .target_y = 1.15, .height = 2.9, .width = 2.7, .pitch = 0.2 },
        .bird => .{ .target_y = 0.34, .height = 1.22, .width = 1.65 },
        .dragonfly => .{ .target_y = 0.06, .height = 0.62, .width = 0.93, .pitch = 0.55 },
        .rat => .{ .target_y = 0.09, .height = 0.45, .width = 0.85, .pitch = 0.32 },
        .fish => .{ .target_y = 0, .height = 0.7, .width = 0.9, .pitch = 0.7 },
        .jellyfish => .{ .target_y = -0.13, .height = 1.0, .width = 1.1, .pitch = 0.35 },
        .squirrel => .{ .target_y = 0.19, .height = 0.62, .width = 0.85, .pitch = 0.28 },
        .crab => .{ .target_y = 0.08, .height = 0.5, .width = 0.85, .pitch = 0.5 },
        .fireflies => .{ .target_y = 0.55, .height = 1.65, .width = 2.5 },
        .bloat => .{ .target_y = 1.26, .height = 2.1, .width = 2.3 },
        .sporeling => .{ .target_y = 0.54, .height = 1.52, .width = 1.7 },
        .skeleton_warrior => .{ .target_y = 0.97 * warrior_size, .height = 2.45 * warrior_size, .width = 2.6 * warrior_size },
        .fungal_shambler => .{ .target_y = 1.85, .height = 4.7, .width = 3.9, .pitch = 0.18 },
        .fire_imp => .{ .target_y = 0.76 * imp.scale, .height = framing(.hero).height, .width = 3.32 * imp.scale, .pitch = 0.23 },
        .golem => .{ .target_y = 1.2 * golem_model.scale, .height = 2.8 * golem_model.scale, .width = 3.3 * golem_model.scale },
        .spine_spitter => .{ .target_y = 0.98 * spitter_scale, .height = 2.65 * spitter_scale, .width = 3.55 * spitter_scale },
        .twinned_centipede => .{ .target_y = 0.29, .height = 2.9, .width = 4.8, .pitch = 0.70 },
        .mother_lantern => .{ .target_y = 2.9, .height = 8.6, .width = 9, .pitch = 0.3 },
        .great_twinned_toad => .{ .target_y = 2, .height = 7.2, .width = 13.8, .pitch = 0.46 },
        .larva => .{ .target_y = 0.34, .height = 1.35, .width = 1.9, .pitch = 0.5 },
        .tree => .{ .target_y = 1.8, .height = 5.3, .width = 7.3 },
        .bush => .{ .target_y = 0.55, .height = 1.9, .width = 2.6 },
        .snag, .fungal_snag => .{ .target_y = 1.8, .height = 4.8, .width = 5.8 },
        .rope_bridge, .wood_bridge => .{ .target_y = 0.24, .height = 3.2, .width = 5.4, .pitch = 0.6 },
        .drawbridge => .{ .target_y = 0.5, .height = 3.4, .width = 5.8, .pitch = 0.5 },
        .minecart => .{ .target_y = 0.62, .height = 2.5, .width = 3, .pitch = 0.42 },
        .track_switch => .{ .target_y = 0.85, .height = 2.5, .width = 2.6, .pitch = 0.3 },
        .track_barrier => .{ .target_y = 0.55, .height = 2, .width = 2.9, .pitch = 0.32 },
        .rockfall => .{ .target_y = 0.45, .height = 2.1, .width = 2.9, .pitch = 0.42 },
        .mine_track => .{ .target_y = 0.25, .height = 3.9, .width = 5.8, .pitch = 0.6 },
        .mine_cavern => .{ .target_y = 1.1, .height = 6.4, .width = 6.4, .pitch = 0.4 },
        .trunk_bridge, .snag_bridge => .{ .target_y = -0.14, .height = 1.9, .width = 4.6, .pitch = 0.56 },
        .grass => .{ .target_y = 0.23, .height = 1.0, .width = 1.9, .pitch = 0.32 },
        .arch => .{ .target_y = 1.5, .height = 4.4, .width = 4.8, .pitch = 0.27 },
        .pier => .{ .target_y = 1.2, .height = 3.4, .width = 2.6, .pitch = 0.27 },
        .wall => .{ .target_y = 1, .height = 3, .width = 4.3, .pitch = 0.27 },
        .gate => .{ .target_y = 1.5, .height = 4.6, .width = 4.8, .pitch = 0.23 },
        .brazier => .{ .target_y = 0.32, .height = 1.28, .width = 1.8, .pitch = 0.32 },
        .standing_torch => .{ .target_y = 0.62, .height = 1.7, .width = 1.2, .pitch = 0.28 },
        .wall_torch => .{ .target_y = 1.2, .height = 1.3, .width = 1.2, .pitch = 0.28 },
        .frost_bowl => .{ .target_y = 0.4, .height = 1.45, .width = 1.8, .pitch = 0.32 },
        .cliff_vines => .{ .target_y = 1.25, .height = 1.8, .width = 1.7, .pitch = 0.18 },
        .floor => .{ .target_y = 0, .height = 4.9, .width = 7.4, .pitch = 0.84 },
        .stalagmite => .{ .target_y = 1.07, .height = 2.95, .width = 2, .pitch = 0.28 },
        .rock_shelf => .{ .target_y = 0.47, .height = 1.85, .width = 2.7, .pitch = 0.38 },
        .basalt_columns => .{ .target_y = 0.95, .height = 3.2, .width = 2.9, .pitch = 0.32 },
        .basalt_column => .{ .target_y = 0.82, .height = 2.5, .width = 2.1, .pitch = 0.3 },
        .basalt_row => .{ .target_y = 0.75, .height = 2.5, .width = 3.2, .pitch = 0.32 },
        .basalt_trio => .{ .target_y = 0.75, .height = 2.5, .width = 2.4, .pitch = 0.32 },
        .basalt_stubs => .{ .target_y = 0.24, .height = 1.4, .width = 2.7, .pitch = 0.42 },
        .crystal_spire => .{ .target_y = 1.5, .height = 4.1, .width = 2.7, .pitch = 0.28 },
        .crystal_crown => .{ .target_y = 1, .height = 3.2, .width = 3.1, .pitch = 0.3 },
        .crystal_cluster => .{ .target_y = 0.55, .height = 2, .width = 2.3, .pitch = 0.32 },
        .crystal_ridge => .{ .target_y = 0.72, .height = 2.7, .width = 3.9, .pitch = 0.32 },
        .crystal_growth => .{ .target_y = 0.46, .height = 1.45, .width = 1.75, .pitch = 0.33 },
        .floor_crystals => .{ .target_y = 0.07, .height = 0.95, .width = 1.85, .pitch = 0.79 },
        .wall_crystals => .{ .target_y = 0.95, .height = 1.3, .width = 1.85, .pitch = 0.18 },
        .boulder => .{ .target_y = 0.8, .height = 2.5, .width = 2.9, .pitch = 0.27 },
        .rock => .{ .target_y = 0.48, .height = 1.6, .width = 1.9, .pitch = 0.28 },
        .small_rocks => .{ .target_y = 0.1, .height = 0.8, .width = 1.4, .pitch = 0.42 },
        .stump => .{ .target_y = 0.38, .height = 1.3, .width = 1.7, .pitch = 0.32 },
        .tall_grass => .{ .target_y = 0.55, .height = 1.5, .width = 1.7, .pitch = 0.2 },
        .cattails => .{ .target_y = 0.75, .height = 1.9, .width = 1.6, .pitch = 0.2 },
        .flowers => .{ .target_y = 0.25, .height = 0.8, .width = 1.1, .pitch = 0.32 },
        .mushroom_cluster => .{ .target_y = 0.37, .height = 1.32, .width = 1.8, .pitch = 0.28 },
        .puffballs => .{ .target_y = 0.13, .height = 0.8, .width = 1.32, .pitch = 0.40 },
        .broadcap => .{ .target_y = 0.9, .height = 2.65, .width = 2.8, .pitch = 0.24 },
        .bellcap => .{ .target_y = 1.5, .height = 4.1, .width = 2.7, .pitch = 0.23 },
        .tablecap => .{ .target_y = 0.76, .height = 2.45, .width = 3.65, .pitch = 0.24 },
        .shipwreck => .{ .target_y = 1.1, .height = 4.6, .width = 7.2, .pitch = 0.29 },
        .luido => .{ .target_y = 0.7, .height = 1.9, .width = 1.9, .pitch = 0.2 },
        .wunda => .{ .target_y = 1.12, .height = 2.7, .width = 2, .pitch = 0.18 },
        .wolf => .{ .target_y = 0.85, .height = 2.4, .width = 3.1, .pitch = 0.2 },
        .wagon => .{ .target_y = 1.1, .height = 3.2, .width = 4.4, .pitch = 0.27 },
        .tent => .{ .target_y = 0.85, .height = 3.1, .width = 4.6, .pitch = 0.32 },
        .campfire => .{ .target_y = 0.65, .height = 2, .width = 1.9, .pitch = 0.32 },
        .smoldering_campfire => .{ .target_y = 0.15, .height = 1.15, .width = 1.8, .pitch = 0.6 },
        .lantern_post => .{ .target_y = 0.92, .height = 2.2, .width = 1.5, .pitch = 0.18 },
        .log_seat => .{ .target_y = 0.2, .height = 0.9, .width = 1.1, .pitch = 0.36 },
        .sack => .{ .target_y = 0.3, .height = 1.05, .width = 1.5, .pitch = 0.3 },
        .weapon_rack => .{ .target_y = 0.85, .height = 2.3, .width = 2.4, .pitch = 0.2 },
        .goods_table => .{ .target_y = 0.55, .height = 1.8, .width = 2.3, .pitch = 0.32 },
        .hook_pole => .{ .target_y = 0.9, .height = 2.2, .width = 1.5, .pitch = 0.24 },
        .small_snag => .{ .target_y = 0.72, .height = 2.1, .width = 1.9, .pitch = 0.24 },
        .large_tombstone => .{ .target_y = 0.7, .height = 2, .width = 1.6, .pitch = 0.24 },
        .small_tombstone => .{ .target_y = 0.36, .height = 1.15, .width = 1.1, .pitch = 0.26 },
        .crumbled_tombstone => .{ .target_y = 0.24, .height = 1.15, .width = 1.75, .pitch = 0.42 },
        .broken_wagon => .{ .target_y = 0.62, .height = 2.6, .width = 3.6, .pitch = 0.42 },
        .candles => .{ .target_y = 0.24, .height = 0.9, .width = 1.05, .pitch = 0.34 },
        .melting_candles => .{ .target_y = 0.12, .height = 0.65, .width = 1, .pitch = 0.44 },
        .candelabra => .{ .target_y = 0.72, .height = 1.95, .width = 1.4, .pitch = 0.2 },
        .ritual_stand => .{ .target_y = 0.52, .height = 1.6, .width = 1.8, .pitch = 0.42 },
        .huddled_corpse, .huddled_skeleton => .{ .target_y = 0.42, .height = 1.35, .width = 1.3, .pitch = 0.4 },
        .lying_corpse, .lying_skeleton, .pointing_corpse, .pointing_skeleton => .{ .target_y = 0.15, .height = 1.75, .width = 2.65, .pitch = 0.7 },
        .bedroll => .{ .target_y = 0.1, .height = 1.3, .width = 2.1, .pitch = 0.55 },
        .ricochet_stone => .{ .target_y = 0.86, .height = 2.2, .width = 2.1, .pitch = 0.2 },
        .crate, .floating_crate => .{ .target_y = 0.33, .height = 1.2, .width = 1.6, .pitch = 0.32 },
        .barrel, .explosive_barrel, .floating_barrel => .{ .target_y = 0.36, .height = 1.2, .width = 1.4, .pitch = 0.3 },
        .plank, .floating_plank => .{ .target_y = 0.07, .height = 1.1, .width = 2.3, .pitch = 0.5 },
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

fn fitsSpecimen(inspecting: bool, kind: gen.Kind, recipes: gen.Recipes) bool {
    return inspecting or kind == .great_twinned_toad or !recipes.matches(.{}, kind);
}

const ClothUniform = enum { viewDir, lanternPos, lanternEnabled, heldFireScale, flamePass, keyLight, portraitMode, portraitLighting, time };
// The paper is unit 0; the viewer shows the models' own looks, never a map's cuts.
const ClothSampler = enum(i32) { materialData = 1 };
const no_cuts = wardrobe.Cuts{};

const Material = struct {
    texture: rl.Texture2D,
    cloth: rl.Shader,
    finishes: @import("material_texture.zig").Finishes,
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
        Preview.floor.loadEditor(&.{}) catch |err| std.debug.panic("The preview floor did not load: {s}", .{@errorName(err)});
    }
    return &Preview.floor;
}

pub const Viewer = struct {
    material: ?Material = null,
    plant: ?grove.Specimen = null,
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
    portrait_film: retro.Screen = .{},
    portrait_figure: ?portraits.Figure = null,
    portrait_looks: wardrobe.Looks = .{},
    portrait_style: portraits.Style = .{},
    library: *const portraits.Library = &portraits.plain,

    pub fn reset(viewer: *Viewer, clip: Clip) void {
        viewer.clip = clip;
        viewer.ticks = 0;
        viewer.lag = 0;
        viewer.game.deinit();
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
        while (viewer.lag >= sim_time.tick) {
            viewer.lag -= sim_time.tick;
            const g = &viewer.game;
            if (clip == .wake) {
                const phase = viewer.ticks % sim_time.ticksOf(Wake.rise_time + 0.95);
                if (phase == 0) g.script.wake = .{};
                _ = driver.advanceWake(g, sim_time.tick, phase == sim_time.ticksOf(0.38));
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
                        g.holdFoes(1);
                        g.foes[0] = .spawn(.pib, V(0, 0, 1.30));
                        g.foes[0].face = V(0, 0, -1);
                        g.foes[0].state = .windup;
                        g.foes[0].timer = sim_time.tick;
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
            for (g.foes) |*foe| foe.hp = 0;
            g.pos = preview_origin;
            viewer.ticks += 1;
        }
    }

    pub fn deinit(viewer: *Viewer) void {
        if (viewer.portrait_target) |target| rl.unloadRenderTexture(target);
        viewer.portrait_film.deinit();
        viewer.game.deinit();
        viewer.figure.deinit();
        viewer.shell.deinit();
        if (viewer.plant) |p| p.deinit();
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
        try viewer.drawModel(model, part, orbit, looks, shoot_detail, null, clock);
    }

    pub fn linePortrait(viewer: *Viewer, line: *const script.Line, looks: wardrobe.Looks) !?rl.Texture2D {
        return viewer.savedPortrait(viewer.library.cast(line).portrait, looks);
    }

    pub fn savedPortrait(viewer: *Viewer, ref: portraits.Ref, looks: wardrobe.Looks) !?rl.Texture2D {
        const style = viewer.library.style(ref);
        return viewer.portrait(ref.figure, looks, &style);
    }

    pub fn portrait(viewer: *Viewer, figure: portraits.Figure, looks: wardrobe.Looks, style: *const portraits.Style) !?rl.Texture2D {
        const model = portraits.modelOf(figure) orelse return null;
        if (viewer.portrait_target == null) viewer.portrait_target = try rl.loadRenderTexture(portrait_size, portrait_size);
        const target = &viewer.portrait_target.?;
        if (viewer.portrait_figure == figure and std.meta.eql(viewer.portrait_looks, looks) and std.meta.eql(viewer.portrait_style, style.*)) return target.texture;
        viewer.portrait_figure = null;
        // The posed face must not linger in the mesh the model previews reuse.
        viewer.figure_model = null;
        defer viewer.figure_model = null;
        const film = portraits.filmOf(style.filter);
        const filtered = film.active();
        var sitting = Sitting{ .figure = figure, .style = style };
        if (filtered) {
            sitting.side = try viewer.portrait_film.prepareSquare(&film, portrait_size);
            viewer.portrait_film.begin(.white);
        } else rl.beginTextureMode(target.*);
        {
            defer rl.endTextureMode();
            try viewer.drawModel(model, undefined, sitting.orbit(), looks, false, sitting, rl.getTime());
        }
        if (filtered) {
            rl.beginTextureMode(target.*);
            defer rl.endTextureMode();
            rl.clearBackground(wardrobe.hexColor(style.background_bottom, 255));
            viewer.portrait_film.presentGraphic(&film, 0, .init(0, 0, portrait_size, portrait_size), 1);
        }
        rl.genTextureMipmaps(&target.texture);
        rl.setTextureFilter(target.texture, .trilinear);
        viewer.portrait_figure = figure;
        viewer.portrait_looks = looks;
        viewer.portrait_style = style.*;
        return target.texture;
    }

    fn drawTraveler(viewer: *Viewer, m: *const Material, looks: *const wardrobe.Looks, sitting: Sitting) !void {
        const camp = @import("camp.zig");
        const recipes = &looks.generators;
        const mesh = &viewer.figure;
        const mood = sitting.style.face();
        switch (sitting.figure) {
            inline .luido, .wunda => |kind| {
                const recipe = @field(recipes, @tagName(kind));
                const Pose = if (kind == .luido) @import("luido.zig").Pose else @import("wunda.zig").Pose;
                var pose = Pose.of(recipe, camp.saltOf(grove.preview_seed, recipe));
                pose.mood = mood;
                pose.dress(mesh);
            },
            .wolf => @import("wolf.zig").Pose.of(recipes.wolf, camp.saltOf(grove.preview_seed, recipes.wolf)).dress(mesh),
            else => unreachable,
        }
        @import("camper.zig").dressMaterials(mesh.vertices.items, grove.preview_seed, 1);
        try mesh.upload();
        viewer.drawFigure(m, false);
    }

    fn drawModel(viewer: *Viewer, model: wardrobe.Model, part: wardrobe.Part, orbit: Orbit, looks: wardrobe.Looks, shoot_detail: bool, sitting: ?Sitting, clock: f64) !void {
        const time: f32 = @floatCast(clock);
        if (viewer.material == null) viewer.material = try Material.init();
        const m = &viewer.material.?;
        const window = if (sitting) |s| rl.Vector2.init(s.side, s.side) else render_target.windowPixels();
        const width = window.x;
        const height = window.y;
        var camera = if (sitting) |s| s.camera() else orbit.camera(model, render_target.windowAspect());
        const inspecting = shoot_detail and model.leafy();
        if (sitting == null) if (model.generator()) |kind| if (gen.specimen(kind)) {
            const stool_out = part.stool();
            if (viewer.plant == null or viewer.plant.?.kind != kind or viewer.plant.?.stool_out != stool_out or !viewer.plant.?.recipes.matches(looks.generators, kind)) {
                var next = try grove.Specimen.initShowing(kind, looks.generators, stool_out);
                errdefer next.deinit();
                try next.upload();
                if (viewer.plant) |p| p.deinit();
                viewer.plant = next;
            }
            if (fitsSpecimen(inspecting, kind, looks.generators)) {
                const plant = viewer.plant.?;
                const bounds = if (inspecting) plant.shoot.? else plant.bounds;
                const offset = rl.math.vector3Subtract(camera.position, camera.target);
                camera.target = bounds.center;
                camera.position = rl.math.vector3Add(camera.target, offset);
                camera.fovy = bounds.radius * @max(2.16, 3.8 * height / width);
            }
        };
        if (model.generator() == null and (model.scenery() or model.ruin()) and viewer.scenery_model != model) {
            const next = if (model.ruin()) try stone_art.previewRuin(placement.sameTag(placement.Kind, model).?) else try grove.sceneryPreview(model);
            if (viewer.scenery) |mesh| mesh.deinit();
            viewer.scenery = next;
            viewer.scenery_model = model;
        }
        if (model == .hero and sitting == null) switch (viewer.clip) {
            .slash, .heavy, .roll => camera.fovy *= 1.39,
            else => {},
        };
        const canvas = rl.Rectangle.init(0, 0, width, height);
        if (sitting) |s| {
            s.drawBackdrop();
        } else {
            rl.clearBackground(rl.Color.init(225, 215, 193, 255));
            rl.drawTexturePro(m.texture, canvas, canvas, rl.Vector2.init(0, 0), 0, rl.Color.init(200, 187, 164, 100));
        }
        try m.finishes.apply(m.cloth, looks, &no_cuts);
        rl.beginMode3D(camera);
        defer rl.endMode3D();
        rl.gl.rlDisableBackfaceCulling();
        defer rl.gl.rlEnableBackfaceCulling();
        const key = if (sitting) |s| s.keyLight() else calc.Rotation.of(orbit.yaw).yaw(V(-0.58, 0.67, 0.46));
        m.uniforms.put(m.cloth, .viewDir, rl.math.vector3Negate(render_target.cameraForward(camera)));
        m.uniforms.put(m.cloth, .keyLight, key);
        m.uniforms.put(m.cloth, .time, time);
        m.uniforms.put(m.cloth, .portraitMode, sitting != null);
        if (sitting) |s| m.uniforms.put(m.cloth, .portraitLighting, V(@floatFromInt(s.style.key), @floatFromInt(s.style.fill), @floatFromInt(s.style.rim)).scale(0.01));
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
                    var rig = figure_pose.heroRig(if (sitting != null) &portrait_pose else &viewer.game, previewArena());
                    if (sitting) |s| rig.mood = s.style.face();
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
                .ladder => ground_art.previewLadder(part),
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
                .jellyfish => {
                    viewer.figure_model = null;
                    @import("jellyfish.zig").Pose.preview(preview_origin, time).append(viewer.figure.start());
                    try viewer.figure.upload();
                    viewer.drawFigure(m, false);
                },
                .squirrel => try viewer.drawStill(m, model, @import("squirrel.zig").Pose{ .pos = preview_origin, .yaw = 0.8, .sit = 1 }, @import("squirrel.zig").Pose.append),
                .crab => try viewer.drawStill(m, model, @import("crab.zig").Pose{ .pos = preview_origin, .yaw = 0.5 }, @import("crab.zig").Pose.append),
                .dragonfly => {
                    viewer.figure_model = null;
                    const Pose = @import("dragonfly.zig").Pose;
                    paper.appendCrowd(Pose, &.{Pose.preview(preview_origin, time)}, null, viewer.figure.start());
                    try viewer.figure.upload();
                    viewer.drawFigure(m, false);
                },
                inline .bird, .rat => |critter| {
                    const Pose = if (critter == .bird) @import("bird.zig").Pose else @import("rat.zig").Pose;
                    try viewer.drawStill(m, model, Pose{ .pos = preview_origin, .yaw = 0.8 }, Pose.append);
                },
                .fish => try viewer.drawStill(m, model, preview_origin, @import("fish.zig").appendPreview),
                .trunk_bridge, .snag_bridge, .rope_bridge, .wood_bridge, .drawbridge => {
                    const built = model != .trunk_bridge and model != .snag_bridge;
                    const run: f32 = if (built) 4.2 else 3.6;
                    const turn = arena.masonry.Turn.of(67);
                    const half = turn.apply(0, run / 2);
                    const span = arena.bridge.Span{
                        .root = V(-half.x, -arena.floor_y, -half.y),
                        .tip = V(half.x, -arena.floor_y, half.y),
                        .turn = turn,
                        .run = run,
                        .half_width = if (built) 0.78 else 0.4,
                        .form = switch (model) {
                            .trunk_bridge => .trunk,
                            .snag_bridge => .snag,
                            .drawbridge => .{ .draw = .{} },
                            else => .{ .planks = .{ .rope = model == .rope_bridge, .wear = 0.45, .sag = if (model == .rope_bridge) 0.15 else 0 } },
                        },
                        .sample = wardrobe.neutral_sample,
                        .fitting = .{},
                    };
                    const Pose = arena.bridge.Pose;
                    try viewer.drawStill(m, model, Pose.of(span, 1), Pose.append);
                },
                inline .brazier, .standing_torch, .wall_torch, .frost_bowl => |kind| stone_art.previewFire(@field(placement.Kind, @tagName(kind))),
                .cliff_vines => try viewer.drawStill(m, model, cave_model.Pose{
                    .at = .{ .kind = .cliff_vines, .foot = V(0, -arena.floor_y, 0), .into = V(0, 0, -1), .half = cave_model.half_width, .seed = 7 },
                    .opacity = 255,
                }, cave_model.preview),
                .floor => ground_art.previewFloor(part),
                inline else => |kind| {
                    if (comptime @hasDecl(minecart_art.preview, @tagName(kind))) {
                        try viewer.drawStill(m, model, preview_origin, @field(minecart_art.preview, @tagName(kind)));
                    } else if (comptime kind == .great_twinned_toad) {
                        viewer.plant.?.draw(m.cloth, inspecting);
                    } else if (comptime kind.foeKind()) |foe| {
                        const family = comptime FoeFamily.of(foe);
                        var pose = if (family == .slime)
                            figure_pose.FoePose{ .slime = .{ .pos = preview_origin, .face = facing, .regal = foe == .regal_slime, .size = foe_model.tuning(foe).size } }
                        else if (comptime brawler.Breed.of(foe)) |breed|
                            @unionInit(figure_pose.FoePose, @tagName(family), .{ .pos = preview_origin, .face = facing, .breed = breed })
                        else if (comptime bandit.Breed.of(foe)) |breed|
                            @unionInit(figure_pose.FoePose, @tagName(family), bandit.Pose.resting(breed, preview_origin, facing, .{}, time))
                        else
                            @unionInit(figure_pose.FoePose, @tagName(family), .{ .pos = preview_origin, .face = facing });
                        var animated = true;
                        switch (family) {
                            .pib => {
                                animated = sitting != null;
                                if (sitting) |s| pose.pib.mood = s.style.face();
                            },
                            .golem => pose.golem.wave = viewer.golem_time * golem_model.wave_rate,
                            .mother_lantern => pose.mother_lantern.clock = time,
                            .larva => pose.larva.clock = time,
                            .sporeling => pose.sporeling.clock = time,
                            .mimic => pose.mimic.clock = time,
                            .quayside_scavenger => pose.quayside_scavenger.preview(time),
                            .fungal_devourer => pose.fungal_devourer.clock = time,
                            .split_morel => pose.split_morel.clock = time,
                            .corruptor => pose.corruptor.preview(time),
                            .fungal_warden => pose.fungal_warden.preview(time),
                            .fungal_oaf, .fungal_ravager => @field(pose, @tagName(kind)).preview(time),
                            .skeleton_warrior => pose.skeleton_warrior.idle(time),
                            .fungal_shambler => pose.fungal_shambler.preview(time),
                            .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => {},
                            else => animated = false,
                        }
                        if (viewer.figure_model != model or animated) {
                            pose.wear(&looks, &no_cuts);
                            viewer.figure_model = null;
                            try pose.build(.{}, &viewer.figure, &viewer.shell);
                            viewer.figure_model = model;
                        }
                        viewer.drawFigure(m, viewer.shell.uploaded != 0);
                    } else if (comptime kind == .luido or kind == .wunda or kind == .wolf) {
                        if (sitting) |s| try viewer.drawTraveler(m, &looks, s) else viewer.plant.?.draw(m.cloth, inspecting);
                    } else if (comptime kind.generator() != null) {
                        viewer.plant.?.draw(m.cloth, inspecting);
                    } else if (comptime kind.scenery() or kind.ruin()) {
                        const mesh = viewer.scenery.?;
                        mesh.drawRange(m.cloth, rl.gl.rlGetTextureIdDefault(), 0, mesh.count);
                    } else @compileError("missing preview for " ++ @tagName(kind));
                },
            }
        }
        if (sitting == null and part == .neruj_spores) {
            var pose = @import("fungal_warden.zig").Pose{ .pos = preview_origin, .face = V(0, 0, 1) };
            pose.preview(time);
            pose.wear(&.{}, &looks);
            paper.translucent(@import("fungal_hazard_art.zig").previewBall, .{ pose.muzzle().add(calc.rightXZ(pose.face).scale(1.3)), wardrobe.Cuts.dyed(&.{}, .{}, .neruj_spores, &looks), camera });
        }
        if (sitting == null and part == .morel_shrooms) {
            viewer.figure_model = null;
            const shroom = @import("fungal_hazard_art.zig").ShroomPose.preview(.split_morel, preview_origin.add(V(1.15, 0, 0.55)), wardrobe.Cuts.dyed(&.{}, .{}, .morel_shrooms, &looks), time);
            shroom.append(viewer.figure.start());
            try viewer.figure.upload();
            viewer.drawFigure(m, false);
        }
        if (sitting == null and part == .shambler_spores) {
            var pose = @import("fungal_shambler.zig").Pose{ .pos = preview_origin, .face = V(0, 0, 1) };
            pose.preview(time);
            paper.translucent(@import("volatile_spore_art.zig").previewPod, .{ pose.capHeart().add(calc.rightXZ(pose.face).scale(-1.35)), wardrobe.Cuts.dyed(&.{}, .{}, .shambler_spores, &looks), camera });
        }
        if (model == .cracked_fragment) paper.translucent(effects_art.drawCrackedFragment, .{ effects_art.crackedFragmentCenter(preview_origin), time, @as(f32, 1), wardrobe.ColorLook.of(.pickup_glow, looks.pickup_glow) });
        if (model == .crystalline_bud) paper.translucent(crystalline_bud.Pose.drawGlow, .{ preview_bud, camera, time, viewer.bud_look.? });
        if (model == .fireflies) paper.translucent(@import("firefly.zig").preview, .{time});
        if (model == .hero and sitting == null) paper.translucent(effects_art.previewSwoosh, .{ &viewer.game, camera });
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
                for (0..ticks) |_| viewer.advance(clip, sim_time.tick);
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
    a.advance(.run, 24 * sim_time.tick);
    for (0..24) |_| b.advance(.run, sim_time.tick);
    try std.testing.expectApproxEqAbs(a.game.motion.gait, b.game.motion.gait, 0.03);
    const folds = b.game.motion.folds();
    try std.testing.expect(folds[1][3].z < folds[0][3].z and folds[0][3].z < 0);
    try std.testing.expectEqual(preview_origin, b.game.pos);
    for (0..35) |_| b.advance(.heavy, sim_time.tick);
    try std.testing.expectEqual(.heavy, b.game.current.action);
    b.reset(.idle);
    try std.testing.expectEqual(@as(f32, 0), b.game.motion.moving);
}

test "a portrait turns, zooms and slides around its figure without losing it" {
    const styles = [_]portraits.Style{ .{}, .{ .turn = 140, .tilt = 50 }, .{ .turn = -90, .tilt = -40, .zoom = 250 } };
    for (std.enums.values(portraits.Figure)) |figure| {
        if (figure == .none) continue;
        const pivot = closeUp(figure).pivot;
        for (styles) |centered| {
            const still = (Sitting{ .figure = figure, .style = &centered }).camera();
            try std.testing.expectApproxEqAbs(@as(f32, 0), still.target.distance(pivot), 0.0001);
            var moved = centered;
            moved.across = 20;
            moved.up = -10;
            const camera = (Sitting{ .figure = figure, .style = &moved }).camera();
            const basis = render_target.cameraBasis(camera);
            const offset = pivot.subtract(camera.target);
            try std.testing.expectApproxEqAbs(0.2 * camera.fovy, offset.dotProduct(basis.right), 0.001);
            try std.testing.expectApproxEqAbs(-0.1 * camera.fovy, offset.dotProduct(basis.up), 0.001);
            try std.testing.expectApproxEqAbs(closeUp(figure).height * 100 / @as(f32, @floatFromInt(centered.zoom)), camera.fovy, 0.001);
        }
    }
}

test "the portrait's key light stays put for the viewer while the figure turns" {
    for ([_]i16{ -120, 0, 75 }) |turn| {
        const style = portraits.Style{ .turn = turn };
        const sitting = Sitting{ .figure = .pib, .style = &style };
        const right = render_target.cameraBasis(sitting.camera()).right;
        const still = Sitting{ .figure = .pib, .style = &.{} };
        try std.testing.expectApproxEqAbs(still.keyLight().dotProduct(render_target.cameraBasis(still.camera()).right), sitting.keyLight().dotProduct(right), 0.0001);
    }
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
    raised.fill(.levels, 1);
    _ = try raised.add(.{ .kind = .pier, .x = 0, .z = 0.65, .shape = .{ .w = 0.5, .d = 0.4, .top = 2.0 } });
    try area.loadEditor(&raised);
    const raised_ground = area.groundMap();
    for ([_]Clip{ .block, .parry }) |clip| {
        var viewer = Viewer{};
        for (0..54) |_| viewer.advance(clip, sim_time.tick);
        try std.testing.expectEqual(if (clip == .block) combat.Feedback.block else combat.Feedback.parry, viewer.game.feel.feedback);
        try std.testing.expectEqual(clip == .block, viewer.game.guard);
        try std.testing.expectEqual(raised_ground, area.groundMap());
        try std.testing.expect(area.blocks().len > 0);
    }
}

test "running keeps the gaze within six degrees of horizontal" {
    var viewer = Viewer{};
    for (0..180) |_| {
        viewer.advance(.run, sim_time.tick);
        var actors = art.Actors.init(&viewer.game, previewArena());
        defer actors.deinit();
        const r = figure_pose.heroRig(&viewer.game, previewArena());
        try std.testing.expectEqualDeep(actors.rig, r);
        const pitch = actors.hero.body.tilt + r.bend.radians() + r.head.radians();
        try std.testing.expect(@abs(pitch) < std.math.degreesToRadians(@as(f32, 6)));
    }
    try std.testing.expect(viewer.game.motion.run() > 0.99);
}
