const std = @import("std");
const list = @import("list.zig");
const rl = @import("raylib");
const game = @import("game.zig");
const hero_action = @import("hero_action.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const minecart_art = @import("minecart_art.zig");
const bow = @import("bow.zig");
const hookshot = @import("hookshot.zig");
const paper = @import("paper.zig");
const render_target = @import("render_target.zig");
const slime = @import("slime.zig");
const bloat_model = @import("bloat.zig");
const centipede = @import("twinned_centipede.zig");
const mother_lantern = @import("mother_lantern.zig");
const hazard_art = @import("lantern_hazard_art.zig");
const fungal_art = @import("fungal_hazard_art.zig");
const pod_art = @import("volatile_spore_art.zig");
const stone_art = @import("stone_art.zig");
const figure_pose = @import("figure_pose.zig");
const wardrobe = @import("wardrobe.zig");
const canvas = @import("canvas.zig");
const crystal_model = @import("crystal.zig");
const art = @import("art.zig");
const ailment_model = @import("ailments.zig");
const imp = @import("fire_imp.zig");
const morel = @import("split_morel.zig");
const foe_model = @import("foe.zig");
const projectiles = @import("projectile.zig");
const V = rl.Vector3;
const v = V.init;
const Color = rl.Color;
const fx = @import("fx.zig");
const vision = @import("vision.zig");
const TerrainFade = vision.TerrainFade;
const toad = @import("great_twinned_toad.zig");
const camp = @import("camp.zig");
const candles = @import("candles.zig");
const gen = @import("generation.zig");
const particleColor = fx.particleColor;
const rgb = canvas.rgb;
pub const height = canvas.height;
const tri = canvas.tri;
const texCoord = canvas.texCoord;
const quad = canvas.quad;
const tint = paper.tint;
const f = calc.number;
const tau: f32 = std.math.tau;
const Actors = art.Actors;

const effect_layer = @import("effect_layer.zig");
const liquids = @import("liquids.zig");
const Region = effect_layer.Region;
const reachesRegion = effect_layer.reachesRegion;
const Layer = effect_layer.Layer;
const Wisp = effect_layer.Wisp;
const deeperFirst = effect_layer.deeperFirst;
const facing = effect_layer.facing;
const paintHalo = effect_layer.paintHalo;
const paintLayers = effect_layer.paintLayers;
const cornerBounds = effect_layer.cornerBounds;
const dropletReach = effect_layer.dropletReach;
const paintDroplet = effect_layer.paintDroplet;
const swipe_trail = @import("swipe_trail.zig");
const trail_segments = swipe_trail.trail_segments;
const max_foe_trails = swipe_trail.max_foe_trails;
const appendSwoosh = swipe_trail.appendSwoosh;
const appendFoeSwooshes = swipe_trail.appendFoeSwooshes;
const effect_visibility = @import("effect_visibility.zig");
const visibleOpacity = effect_visibility.visibleOpacity;

fn fireClock(time: f32, bowl: arena.Brazier) f32 {
    return time + f(bowl.seed % 8191) * 0.007 + @mod(bowl.foot.x * 0.73 + bowl.foot.z * 0.47, tau);
}

const coal_bed_drop: f32 = 0.09;
const ash = rgb(0x35343a);

const CoalBed = struct {
    center: V,
    count: usize = 10,
    spread: f32 = 0.09,

    fn of(kind: arena.FireKind) ?CoalBed {
        return switch (kind) {
            .brazier => .{ .center = v(0, arena.brazier_lip_y - coal_bed_drop, 0) },
            .campfire => .{ .center = v(0, camp.hearth_y - 0.045, 0), .count = 14, .spread = 0.07 },
            .standing_torch, .wall_torch, .lantern_post, .wagon, .wunda, .frost_bowl, .smoldering_campfire, .candles, .melting_candles, .candelabra, .ritual_stand => null,
        };
    }

    fn reach(bed: CoalBed) f32 {
        return bed.spread * @sqrt(f(bed.count - 1)) + 0.1;
    }
};

pub fn coalBounds(bowl: arena.Brazier) paper.Bounds {
    const bed = CoalBed.of(bowl.kind).?;
    return .{ .center = bowl.world(bed.center), .radius = bed.reach() * bowl.scale };
}

pub fn drawCoals(time: f32, braziers: []const arena.Brazier, region: ?*const Region) void {
    for (braziers) |bowl| {
        const bed = CoalBed.of(bowl.kind) orelse continue;
        if (!reachesRegion(region, coalBounds(bowl))) continue;
        const clock = fireClock(time, bowl);
        for (0..bed.count) |i| {
            const angle = f(i) * calc.golden_angle;
            const center = paper.circlePoint(bed.center, bed.spread * @sqrt(f(i)), angle);
            const coal = stone_art.posedRing(5, bowl, center, 0.078 + 0.018 * @sin(angle));
            const peak = bowl.world(v(center.x + 0.024 * @cos(angle), center.y + 0.037, center.z));
            for (coal, 0..) |p, j| {
                const ember = 0.5 + 0.5 * @sin(clock * 2.3 + angle + f(j) * 0.7);
                const hot = if (j == i % coal.len) tint(rgb(0xef6324), 0.7 + 0.3 * ember) else tint(rgb(0x573328), 0.65 + 0.45 * ember);
                tri(p, peak, coal[(j + 1) % coal.len], rl.colorLerp(tint(ash, 0.8 + 0.09 * f(j)), hot, bowl.heat));
            }
        }
    }
}

pub const FireMote = struct {
    pub const count = 5;
    const curl_width: f32 = 0.08;
    const drift_x: f32 = 0.25;
    const drift_z: f32 = 0.13;
    const base_height: f32 = 0.13;
    const rise: f32 = 0.58;
    const rise_variation: f32 = 0.18;
    const width: f32 = 0.009;
    const tall_base: f32 = 1.35;
    const tall_gain: f32 = 1.1;
    const highest = rise + rise_variation;
    const half_x = drift_x / 2 + curl_width;
    const half_z = drift_z / 2 + curl_width;
    const radius = @sqrt(half_x * half_x + highest * highest / 4 + half_z * half_z) + width * @sqrt(2 + (tall_base + tall_gain) * (tall_base + tall_gain));
    const midpoint = v(drift_x / 2, base_height + highest / 2, -drift_z / 2);

    point: V,
    size: V,
    progress: f32,

    pub fn at(bowl: arena.Brazier, clock: f32, j: usize) FireMote {
        const a = f(j) * calc.golden_angle;
        const t = @mod(clock * (0.53 + 0.12 * @cos(a)) + f(j) / count, 1);
        const curl = a + t * 5;
        const offset = v(drift_x * t * t + curl_width * @sin(curl), base_height + (rise + rise_variation * @cos(a)) * t, -drift_z * t + curl_width * @cos(curl));
        const size = bowl.scale * (width + width * (1 - t));
        return .{ .point = paper.along(bowl.pos, offset, bowl.scale), .size = v(size, size * (tall_base + tall_gain * t), size), .progress = t };
    }

    pub fn bounds(bowl: arena.Brazier) paper.Bounds {
        return .{ .center = paper.along(bowl.pos, midpoint, bowl.scale), .radius = radius * bowl.scale };
    }
};

const FireMotes = struct {
    bounds: paper.Bounds,
    cubes: [FireMote.count]struct { bounds: paper.Bounds, size: V, color: Color },

    fn prepare(bowl: arena.Brazier, time: f32, sight: f32, bounds: paper.Bounds) FireMotes {
        var motes = FireMotes{ .bounds = bounds, .cubes = undefined };
        const clock = fireClock(time, bowl);
        const tones: [2]u24 = if (bowl.flames()) .{ 0xff8939, 0xffce62 } else .{ 0x9fd0ec, 0xe2f5ff };
        for (&motes.cubes, 0..) |*cube, j| {
            const mote = FireMote.at(bowl, clock, j);
            var color = particleColor(rgb(tones[@intFromBool(j % 3 == 0)]), calc.arch(mote.progress));
            color.a = calc.fadeByte(color.a, sight * bowl.heat);
            cube.* = .{
                .bounds = cubeBounds(mote.point, mote.size),
                .size = mote.size,
                .color = color,
            };
        }
        return motes;
    }

    fn draw(motes: *const FireMotes, region: ?*const Region) void {
        if (!reachesRegion(region, motes.bounds)) return;
        for (&motes.cubes) |*cube| {
            if (reachesRegion(region, cube.bounds)) rl.drawCubeV(cube.bounds.center, cube.size, cube.color);
        }
    }
};

pub fn cubeBounds(center: V, size: V) paper.Bounds {
    return .{ .center = center, .radius = 0.5 * rl.math.vector3Length(size) };
}

pub fn previewSwoosh(g: *const game.Game, camera: rl.Camera3D) void {
    var buffer: [trail_segments]Layer = undefined;
    var layers = std.ArrayListUnmanaged(Layer).initBuffer(&buffer);
    const forward = render_target.cameraForward(camera);
    appendSwoosh(g, forward, &layers, .preview);
    std.sort.block(Layer, layers.items, {}, deeperFirst(Layer));
    paintLayers(layers.items, forward, null);
}

const VisibleProjectile = struct {
    index: usize,
    bounds: paper.Bounds,
    opacity: f32,

    fn List(comptime field: []const u8) type {
        const empty: @FieldType(game.Game, field) = .{};
        return std.BoundedArray(VisibleProjectile, empty.capacity());
    }

    fn prepare(out: anytype, shots: anytype, comptime shape: enum { spine, arrow, quarrel, firebolt }, g: *const game.Game, area: *arena.Arena, region: ?*const Region, fade: ?*const TerrainFade) void {
        out.len = 0;
        for (shots, 0..) |*shot, i| {
            const tip = if (shape == .firebolt) shot.center() else shot.flight.tip;
            const bounds = switch (shape) {
                .spine => paper.Bounds{ .center = tip, .radius = spine_streak_length },
                .arrow => paper.Bounds{ .center = tip, .radius = if (shot.burning()) burning_arrow_reach else bow.arrow_length },
                .quarrel => paper.Bounds{ .center = tip, .radius = projectiles.Quarrel.length },
                .firebolt => cylinderBounds(tip, shot.trailPoint(1), if (shot.struck) 1.94 else 1.04),
            };
            if (!reachesRegion(region, bounds)) continue;
            const opacity = visibleOpacity(g, tip, shot.opacity(), fade, area);
            if (opacity > 0) out.appendAssumeCapacity(.{ .index = i, .bounds = bounds, .opacity = opacity });
        }
    }
};

const Vapor = struct {
    peak: f32,
    rise: f32,
    fade_fraction: f32 = 0.78,
    shades: [3]u24,
};

const DropStyle = struct {
    pigment: u24,
    radius: f32 = 0.55,
    streak: f32 = 0,
    fade: enum { immediate, splash, brief } = .immediate,

    fn color(style: DropStyle, p: *const fx.Particle) Color {
        return rgb(switch (p.kind) {
            .spore => if (@mod(p.life * 9 + p.pos.x * 3, 2) < 1) style.pigment else wardrobe.Part.veins.pigment(),
            .violet_spore => if (p.seed < 3) style.pigment else 0xdec1ff,
            else => style.pigment,
        });
    }
};

fn liquidPlace(kind: arena.terrain.WaterKind, at: V, area: *arena.Arena) liquids.Place {
    return .{ .kind = kind, .depth = if (area.groundMap().shallowsAt(at.x, at.z) != null) .shallows else .deep };
}

fn dyed(color: Color, p: *const fx.Particle, area: *arena.Arena, dyes: *const liquids.Liquids) Color {
    const kind = fx.Effects.dyedLiquid(p.kind) orelse return color;
    return liquidPlace(kind, p.source, area).look(dyes).dyeColor(color);
}

const crystal_tone = wardrobe.Part.neruj_crystal.pigment();

const ParticleArt = union(enum) { vapor: Vapor, drop: DropStyle, cinder };
const particle_art = std.EnumArray(fx.Kind, ParticleArt).init(.{
    .bone = .{ .drop = .{ .pigment = 0xc7b89a, .radius = 1, .fade = .brief } },
    .skull = .{ .drop = .{ .pigment = 0xcebd9f, .radius = 1, .fade = .brief } },
    .board = .{ .drop = .{ .pigment = 0xa56a3e, .radius = 1, .fade = .brief } },
    .hoop = .{ .drop = .{ .pigment = 0x647080, .radius = 1, .fade = .brief } },
    .blade = .{ .drop = .{ .pigment = 0x9daaba, .radius = 1, .fade = .brief } },
    .ware = .{ .drop = .{ .pigment = 0xd59c53, .fade = .brief } },
    .cloth = .{ .drop = .{ .pigment = 0xc09f69, .fade = .brief } },
    .leaf = .{ .drop = .{ .pigment = 0x77a33e, .fade = .brief } },
    .dust_haze = .{ .vapor = .{ .peak = 0.4, .rise = 0.08, .shades = .{ dust_pigment, 0x8c7c69, 0xa08e79 } } },
    .cave_smoke = .{ .vapor = .{ .peak = 0.42, .rise = 0.14, .shades = .{ 0xa89a89, 0x786f65, 0x978271 } } },
    .murk_gas = .{ .vapor = .{ .peak = 0.34, .rise = 0.09, .fade_fraction = 0.37, .shades = .{ 0xc6cc87, 0x9da765, 0xb1bd73 } } },
    .soup_gas = .{ .vapor = .{ .peak = 0.52, .rise = 0.09, .fade_fraction = 0.37, .shades = .{ 0xcab089, 0xa98a63, 0xbb9e76 } } },
    .blood = .{ .drop = .{ .pigment = blood_color, .radius = 0.42 } },
    .bleed = .{ .drop = .{ .pigment = 0xc41e2c, .radius = 0.6, .streak = 0.03 } },
    .toad_blood = .{ .drop = .{ .pigment = 0x11564c, .radius = 0.42 } },
    .toad_bleed = .{ .drop = .{ .pigment = 0x146255, .radius = 0.6, .streak = 0.03 } },
    .spark = .{ .drop = .{ .pigment = 0xffc563, .streak = 0.025 } },
    .dust = .{ .drop = .{ .pigment = dust_pigment } },
    .landing_dust = .{ .drop = .{ .pigment = dust_pigment, .fade = .brief } },
    .ember = .{ .drop = .{ .pigment = 0xff8f3b } },
    .cinder = .cinder,
    .heal = .{ .drop = .{ .pigment = 0xb7e2a8 } },
    .goo = .{ .drop = .{ .pigment = 0x7fcdb1, .radius = 0.6 } },
    .ichor = .{ .drop = .{ .pigment = 0xd397c4, .radius = 1, .streak = 0.035 } },
    .hemolymph = .{ .drop = .{ .pigment = 0xc4e6a6, .radius = 0.6 } },
    .luminous = .{ .drop = .{ .pigment = 0xe4f58c, .radius = 0.6, .streak = 0.03 } },
    .membrane = .{ .drop = .{ .pigment = 0xb87da2, .radius = 1 } },
    .mud = .{ .drop = .{ .pigment = 0x6b5641, .radius = 0.6 } },
    .spore = .{ .drop = .{ .pigment = 0xd6a4c6 } },
    .violet_spore = .{ .drop = .{ .pigment = 0x968cff, .fade = .brief } },
    .volatile_spore = .{ .drop = .{ .pigment = 0xff7d98, .fade = .brief } },
    .volatile_smoke = .{ .vapor = .{ .peak = 0.66, .rise = 0.05, .shades = .{ 0xc98a92, 0x96606f, 0xb17582 } } },
    .splash = .{ .drop = .{ .pigment = 0xc8e8eb, .radius = 0.6, .fade = .splash } },
    .lava_splash = .{ .drop = .{ .pigment = 0xd8733f, .radius = 0.51, .fade = .splash } },
    .murk_splash = .{ .drop = .{ .pigment = 0xa3b972, .radius = 0.6, .fade = .splash } },
    .soup_splash = .{ .drop = .{ .pigment = 0xb8925f, .radius = 0.6, .fade = .splash } },
    .scorch = .{ .vapor = .{ .peak = 0.62, .rise = 0.22, .shades = .{ 0xb9ac97, 0x8d8680, 0xa59a8e } } },
    .crystal_smoke = .{ .vapor = .{ .peak = 0.86, .rise = 0.04, .shades = .{ 0x8ba3c6, 0x566b91, 0x7088ad } } },
    .frost_mist = .{ .vapor = .{ .peak = 0.5, .rise = 0.08, .shades = .{ 0xd3e9f6, 0xa6c6df, 0xbddaec } } },
    .fall_mist = .{ .vapor = .{ .peak = 0.3, .rise = 0.1, .fade_fraction = 0.37, .shades = .{ 0xc3d6d2, 0x9db8b8, 0xb1c8c5 } } },
    .rime = .{ .drop = .{ .pigment = 0xd9f1ff, .radius = 0.8, .fade = .brief } },
    .crystal_mote = .{ .drop = .{ .pigment = crystal_tone, .fade = .brief } },
    .crystal_chip = .{ .drop = .{ .pigment = crystal_tone, .radius = 1, .fade = .brief } },
    .stone_chip = .{ .drop = .{ .pigment = 0x776958, .radius = 1, .fade = .brief } },
    .clod = .{ .drop = .{ .pigment = 0x583a29, .radius = 1, .fade = .brief } },
    .splinter = .{ .drop = .{ .pigment = 0xbc7f49, .radius = 0.67, .streak = 0.041, .fade = .brief } },
});

const ShownFire = effect_visibility.ShownFire;
const ShownBlast = effect_visibility.ShownBlast;

const BlastSprite = struct {
    const tongues = 7;
    const span = blk: {
        var widest = core(1).reach();
        for (0..tongues) |i| widest = @max(widest, tongue(i, 1).reach());
        break :blk widest;
    };

    out: f32 = 0,
    rise: f32,
    radius: f32,

    fn core(grown: f32) BlastSprite {
        return .{ .rise = 0.3 * grown, .radius = 0.45 + 0.75 * grown };
    }

    fn tongue(i: usize, grown: f32) BlastSprite {
        const lift = f(i) / tongues;
        const out = 0.95 * grown;
        return .{ .out = out, .rise = out * (0.25 + 0.85 * lift), .radius = (0.3 + 0.42 * grown) * (1.12 - 0.42 * lift) };
    }

    fn reach(s: BlastSprite) f32 {
        return @sqrt(s.out * s.out + s.rise * s.rise) + fire_corona * s.radius;
    }

    // Slides a puff toward the eye until its lower edge clears the ground, so the ground never slices it.
    fn clear(b: ShownBlast, at: V, radius: f32, view: anytype) V {
        const low = at.y - fire_corona * radius * view.up.y;
        return if (low >= b.ground or view.forward.y >= 0) at else at.add(view.forward.scale((b.ground - low) / view.forward.y));
    }

    fn draw(s: BlastSprite, b: ShownBlast, turn: f32, spent: f32, opacity: f32, view: anytype) void {
        const at = b.at.add(v(s.out * @cos(turn), s.rise, s.out * @sin(turn)));
        fireSprite(clear(b, at, s.radius, view), view.right.scale(s.radius), view.up.scale(s.radius), spent, opacity);
    }
};

test "a blast's culling sphere includes every glow as it grows" {
    for (0..11) |step| {
        const grown = f(step) / 10;
        try std.testing.expect(BlastSprite.core(grown).reach() <= BlastSprite.span);
        for (0..BlastSprite.tongues) |i| try std.testing.expect(BlastSprite.tongue(i, grown).reach() <= BlastSprite.span);
    }
}

pub fn drawBlasts(camera: rl.Camera3D, blasts: []const ShownBlast, region: ?*const Region) void {
    if (blasts.len == 0) return;
    const view = render_target.cameraBasis(camera);
    rl.gl.rlBegin(rl.gl.rl_quads);
    for (blasts) |blast| {
        if (!reachesRegion(region, .{ .center = blast.at, .radius = BlastSprite.span })) continue;
        const opacity = blast.shown * calc.ramp(blast.spent, 0, ShownBlast.rise);
        const grown = calc.ease(blast.spent, 0, 0.4);
        const phase = f(blast.seed % 97);
        for (0..BlastSprite.tongues) |i| {
            const spent = calc.ramp(blast.spent, 0.06 * f(i % 3), 1);
            BlastSprite.tongue(i, grown).draw(blast, calc.goldenTurn(phase, i), spent, opacity, view);
        }
        BlastSprite.core(grown).draw(blast, 0, blast.spent, opacity, view);
    }
    rl.gl.rlEnd();
    texCoord(0, 0);
}

pub const EffectLayers = struct {
    const Effects = fx.Effects;
    pub const puffs_per_fire = 6;
    pub const wisps = 45;
    layers: std.ArrayListUnmanaged(Layer) = .{},
    fire_motes: list.List(FireMotes) = .{},
    visible_foes: list.List(usize) = .{},
    particles: std.BoundedArray(VisibleParticle, Effects.particle_capacity) = .{},
    stains: std.BoundedArray(usize, Effects.stain_capacity) = .{},
    pitch: std.BoundedArray(VisiblePitch, (VisiblePitch.Patch.List{}).capacity()) = .{},
    spines: VisibleProjectile.List("spines") = .{},
    arrows: VisibleProjectile.List("shots") = .{},
    quarrels: VisibleProjectile.List("quarrels") = .{},
    firebolts: VisibleProjectile.List("firebolts") = .{},
    course: std.BoundedArray(CourseMote, course_capacity) = .{},
    hook: ?VisibleHook = null,
    hazard_visibility: hazard_art.Visibility = .{},
    forward: V = v(0, 0, 1),
    camera: rl.Camera3D = undefined,
    cinders: std.BoundedArray(ShownFire, Effects.particle_capacity) = .{},
    swarms: std.BoundedArray(Swarm, cached_swarms) = .{},

    const cached_swarms = 2;
    const course_capacity = (projectiles.Arrow.Course{}).motes.capacity();
    const CourseMote = struct { at: V, opacity: f32 };

    pub fn deinit(effects: *EffectLayers) void {
        effects.layers.deinit(list.allocator);
        effects.fire_motes.deinit();
        effects.visible_foes.deinit();
    }

    fn prepareCourse(effects: *EffectLayers, g: *const game.Game, area: *arena.Arena, region: ?*const Region, fade: ?*const TerrainFade) void {
        effects.course.len = 0;
        if (g.course_shown == 0) return;
        const course = @import("game_projectiles.zig").chargedCourse(g, area);
        for (course.motes.constSlice()) |mote| {
            if (!reachesRegion(region, .{ .center = mote.at, .radius = course_mote })) continue;
            const opacity = visibleOpacity(g, mote.at, course_opacity * g.course_shown * (1 - 0.6 * mote.along), fade, area);
            if (opacity > 0) effects.course.appendAssumeCapacity(.{ .at = mote.at, .opacity = opacity });
        }
    }

    pub fn prepareSwarms(effects: *EffectLayers, g: *const game.Game, actors: *const Actors, area: *arena.Arena, region: ?*const Region) void {
        for (effects.visible_foes.constSlice()) |slot| {
            if (effects.swarms.len == cached_swarms) return;
            if (!swarming(g, actors, slot)) continue;
            const swarm = effects.swarms.addOneAssumeCapacity();
            swarm.* = .{ .slot = slot };
            buildSwarm(g, actors, slot, area, effects.forward, region, swarm);
        }
    }

    pub fn burningArrows(effects: *const EffectLayers, g: *const game.Game) bool {
        for (effects.arrows.constSlice()) |shot| if (g.shots.constSlice()[shot.index].burning()) return true;
        return false;
    }

    pub fn swarmOf(effects: *const EffectLayers, slot: usize) ?*const Swarm {
        for (effects.swarms.constSlice()) |*swarm| if (swarm.slot == slot) return swarm;
        return null;
    }

    pub fn gasHeight(kind: ailment_model.GasCloud.Kind) f32 {
        return switch (kind) {
            .poison => bloat_model.burst_height,
            .spores => 0.34,
            .vial => 0.2,
            .smoke => 0.9,
        };
    }

    fn gasLoft(kind: ailment_model.GasCloud.Kind) f32 {
        return switch (kind) {
            .poison, .spores, .vial => 1,
            .smoke => 1.9,
        };
    }

    pub fn gasBounds(pos: V, spread: f32, kind: ailment_model.GasCloud.Kind) paper.Bounds {
        const release = gasHeight(kind);
        const loft = gasLoft(kind);
        const low = @min(Wisp.lowest * loft, release);
        const high = @max(Wisp.highest * loft, release);
        const half = (high - low) * 0.5;
        const reach = Wisp.farthest * spread;
        const width = Wisp.widest * spread;
        return .{ .center = pos.add(v(0, low + half, 0)), .radius = @sqrt(reach * reach + half * half) + width };
    }

    pub fn prepare(effects: *EffectLayers, g: *const game.Game, camera: rl.Camera3D, braziers: []const arena.Brazier, foe_visibility: []const f32, area: *arena.Arena, region: ?*const Region, fade: ?*const TerrainFade, hazard_visibility: hazard_art.Visibility, dyes: *const liquids.Liquids) void {
        effects.hazard_visibility = hazard_visibility;
        effects.camera = camera;
        effects.cinders.len = 0;
        effects.swarms.len = 0;
        effects.fire_motes.clear();
        effects.visible_foes.clear();
        for (foe_visibility, 0..) |opacity, i| {
            if (opacity > 0) effects.visible_foes.add(i);
        }
        const layers = &effects.layers;
        layers.clearRetainingCapacity();
        const trails = (1 + effects.visible_foes.len * max_foe_trails) * trail_segments;
        const remaining_layers = braziers.len * puffs_per_fire + trails + Effects.particle_capacity;
        layers.ensureTotalCapacity(list.allocator, remaining_layers + Effects.belch_capacity) catch @panic("Out of memory for effect layers");
        effects.particles.len = 0;
        effects.stains.len = 0;
        effects.pitch.len = 0;
        for (g.pitch.constSlice()) |patch| {
            effects.pitch.appendAssumeCapacity(VisiblePitch.prepare(patch, g, area, region, fade) orelse continue);
        }
        VisibleProjectile.prepare(&effects.spines, g.spines.constSlice(), .spine, g, area, region, fade);
        effects.prepareCourse(g, area, region, fade);
        VisibleProjectile.prepare(&effects.arrows, g.shots.constSlice(), .arrow, g, area, region, fade);
        VisibleProjectile.prepare(&effects.quarrels, g.quarrels.constSlice(), .quarrel, g, area, region, fade);
        VisibleProjectile.prepare(&effects.firebolts, g.firebolts.constSlice(), .firebolt, g, area, region, fade);
        effects.hook = VisibleHook.init(g, area, fade);
        for (&g.fx.stains, 0..) |*stain, i| {
            if (stain.life <= 0) continue;
            effects.stains.appendAssumeCapacity(i);
        }
        const view = render_target.cameraBasis(camera);
        const forward = view.forward;
        const right = view.right;
        const up = view.up;
        for (&g.fx.belches) |*b| {
            if (b.life <= 0) continue;
            const progress = b.progress();
            const size = b.size * std.math.lerp(0.18, 1, calc.ease(progress, 0, 1));
            if (!reachesRegion(region, .{ .center = b.pos, .radius = size })) continue;
            const visible = visibleOpacity(g, b.pos, calc.ease(progress, 0, 0.22), fade, area);
            const color = Color.init(255, 255, 255, calc.toByte(visible));
            if (color.a != 0) layers.appendAssumeCapacity(Layer.init(.{ .bubble = .{ .dome = .{ .center = b.pos, .radii = v(size, size * 0.73, size * 0.92), .turn = b.pos.x + b.pos.z }, .film = .of(b.liquid, liquidPlace(b.liquid.kind(), b.pos, area).look(dyes)) } }, color, forward));
        }
        for (&g.gas) |*cloud| {
            if (cloud.remaining == 0) continue;
            const age = cloud.age();
            const spread = cloud.radius();
            const release = gasHeight(cloud.kind);
            if (region != null and !reachesRegion(region, gasBounds(cloud.pos, spread, cloud.kind))) continue;
            layers.ensureUnusedCapacity(list.allocator, wisps + remaining_layers) catch @panic("Out of memory for effect layers");
            const settle = 1 / (1 + age * age * 3);
            const remaining = cloud.timeLeft();
            const loft = gasLoft(cloud.kind);
            const smoke = cloud.kind == .smoke;
            const lingers = smoke or cloud.kind == .spores;
            const shades: [3]u24 = switch (cloud.kind) {
                .spores => .{ 0x4556ad, 0x758be9, 0xbfd4f8 },
                .poison => .{ 0x75465f, 0xb77caa, 0xcfa7ba },
                .vial => .{ 0x416e48, 0x86b956, 0xc5dc86 },
                .smoke => .{ 0x77707c, 0x9c95a0, 0xc2bcc2 },
            };
            const bloom = if (cloud.kind == .poison) 1 else calc.ease(age, 0, 0.16);
            var prng = std.Random.DefaultPrng.init(cloud.seed);
            const rng = prng.random();
            var density_prng = std.Random.DefaultPrng.init(~cloud.seed);
            const densities = density_prng.random();
            for (0..wisps) |i| {
                const wisp = Wisp.sample(rng, i, wisps, age, spread);
                const fade_time = if (lingers) remaining * 5 else remaining;
                const dissipate = bloom * std.math.clamp((fade_time - 1.2 * rng.float(f32)) / (1.6 + 2.4 * rng.float(f32)), 0, 1);
                const density = calc.between(densities, if (smoke) 0.62 else 0.16, if (smoke) 0.98 else 0.90);
                if (dissipate == 0) continue;
                const p = cloud.pos.add(v(wisp.at.x, std.math.lerp(wisp.at.y * loft, release, settle), wisp.at.z));
                const shade = i % 5;
                var color = rgb(shades[if (shade == 4) 2 else shade % 2]);
                const opacity = density * wisp.thickness();
                const sight = g.vision.renderOpacity(g.pos, p, fade, area);
                color.a = calc.toByte(opacity * dissipate * sight);
                if (color.a == 0) continue;
                layers.appendAssumeCapacity(wisp.layer(p, settle, color, view));
            }
        }
        for (&g.fx.particles, 0..) |*p, i| {
            if (p.life <= 0) continue;
            const vapor = switch (particle_art.getPtrConst(p.kind).*) {
                .cinder => {
                    if (!reachesRegion(region, cinderBounds(p))) continue;
                    const shown = visibleOpacity(g, p.pos, cinderOpacity(p), fade, area);
                    if (shown > 0) effects.cinders.appendAssumeCapacity(.{ .index = i, .shown = shown });
                    continue;
                },
                .vapor => |vapor| vapor,
                .drop => |style| {
                    if (VisibleParticle.prepare(g, i, style, fade, area, region, dyes)) |visible| effects.particles.appendAssumeCapacity(visible);
                    continue;
                },
            };
            const age = p.max_life - p.life;
            const progress = age / p.max_life;
            const size = p.size * (0.52 + 1.26 * progress);
            const bounds = paper.Bounds{ .center = p.pos, .radius = size };
            if (!reachesRegion(region, bounds)) continue;
            const sight = g.vision.renderOpacity(g.pos, p.pos, fade, area);
            const opacity = vapor.peak * calc.ease(age, 0, vapor.rise) * calc.ease(1 - progress, 0, vapor.fade_fraction) * sight;
            var color = dyed(rgb(vapor.shades[if (p.seed < 2.2) 0 else if (p.seed < 4.4) 1 else 2]), p, area, dyes);
            color.a = calc.toByte(opacity);
            if (color.a == 0) continue;
            const dx = right.scale(size);
            const dy = up.scale(size * (0.66 + 0.12 * @sin(p.seed)));
            layers.appendAssumeCapacity(Layer.vapor(p.pos, dx, dy, color, forward));
        }
        for (braziers) |bowl| {
            if (bowl.heat == 0) continue;
            const fire = bowl.fire();
            if (fire.smoke == 0 and bowl.kind != .frost_bowl) continue;
            const smoke = fire.smoke > 0 and (region == null or reachesRegion(region, smokeBounds(bowl)));
            const bounds = FireMote.bounds(bowl);
            const motes = fire.flame_rise > 0 and reachesRegion(region, bounds);
            if (!smoke and !motes) continue;
            const sight = g.vision.renderOpacity(g.pos, bowl.pos, fade, area);
            if (sight == 0) continue;
            if (smoke) appendSmoke(bowl, g.time, sight, forward, layers);
            if (motes) effects.fire_motes.add(.prepare(bowl, g.time, sight, bounds));
        }
        appendSwoosh(g, forward, layers, .world);
        appendFoeSwooshes(g, effects.visible_foes.constSlice(), foe_visibility, forward, layers, area);
        std.sort.block(Layer, layers.items, {}, deeperFirst(Layer));
        effects.forward = forward;
    }

    pub fn draw(effects: *const EffectLayers, g: *const game.Game, area: *arena.Arena, region: ?*const Region, actors: *const Actors) void {
        const fade = actors.fade;
        drawStains(g, effects.stains.constSlice(), region, fade);
        for (effects.pitch.constSlice()) |*patch| patch.draw(region);
        hazard_art.draw(g, actors, &effects.hazard_visibility, area, effects.forward, region);
        fungal_art.draw(g, &effects.hazard_visibility.fungi, effects.forward, region);
        pod_art.draw(g, &effects.hazard_visibility.pods, effects.forward, region);
        drawSpines(g, effects.spines.constSlice(), region, effects.forward);
        drawArrows(g, effects.arrows.constSlice(), region);
        drawQuarrels(g, effects.quarrels.constSlice(), region);
        drawCourse(effects, region);
        if (effects.hook) |*hook| hook.draw(region);
        drawParticles(g, effects.particles.constSlice(), effects.forward, region);
        const visible = effects.visible_foes.constSlice();
        drawPitchDrops(g, actors, visible, effects.forward, region);
        drawCorruptors(g, actors, visible, area, effects.forward, region);
        drawShamblers(actors, visible, effects.forward, region);
        drawWails(g, actors, visible, area, region);
        drawRegalHealing(g, actors, visible, area, effects.forward, region);
        drawFlies(effects, g, actors, visible, area, effects.forward, region);
        drawCentipedeEyes(actors, visible, effects.forward, region);
        drawLanternGlows(g, actors, visible, area, effects.forward, region);
        for (effects.fire_motes.constSlice()) |*motes| motes.draw(region);
        paintLayers(effects.layers.items, effects.forward, region);
    }

    const smoke_source: f32 = 0.24;
    const smoke_rate: f32 = 0.2;
    const smoke_source_extent = v(0.1, 0.06, 0.1);
    const smoke_drift = v(1.45, 2.4, 0.55);
    const smoke_sway: f32 = 0.34;
    const smoke_sway_depth: f32 = 0.4;
    const smoke_billow: f32 = 0.4;
    const smoke_expansion: f32 = 1.4;
    const max_puff_radius: f32 = 0.235;
    const puff_stretch: f32 = 1.2;
    const smoke_opacity: f32 = 0.095;
    const smoke_hot = rgb(0x6b5d50);
    const smoke_warm = rgb(0x625f5c);
    const smoke_cold = rgb(0x5a5b61);

    const Plume = struct {
        foot: V,
        scale: f32,

        const fire_scale: f32 = 1.5;
        const ember_scale: f32 = 0.75;
        const fire_drop: f32 = 0.05;

        fn of(bowl: arena.Brazier) Plume {
            if (bowl.flames()) return .{ .foot = bowl.pos.subtract(v(0, fire_drop * bowl.scale, 0)), .scale = fire_scale * bowl.scale };
            const scale = ember_scale * bowl.scale;
            return .{ .foot = bowl.flameBase().subtract(v(0, smoke_source * scale, 0)), .scale = scale };
        }

        fn point(p: Plume, local: V) V {
            return paper.along(p.foot, local, p.scale);
        }
    };

    pub fn smokeBounds(bowl: arena.Brazier) paper.Bounds {
        const max_billow = smoke_billow + smoke_expansion;
        const plume = Plume.of(bowl);
        const half_drift = smoke_drift.scale(0.5);
        const extent = half_drift.add(smoke_source_extent.scale(max_billow)).add(v(smoke_sway, 0, smoke_sway * smoke_sway_depth));
        const puff = max_puff_radius * puff_stretch * max_billow * bowl.fire().smoke;
        return .{
            .center = plume.point(half_drift.add(v(0, smoke_source, 0))),
            .radius = (rl.math.vector3Length(extent) + puff) * plume.scale,
        };
    }

    pub fn appendSmoke(bowl: arena.Brazier, time: f32, sight: f32, forward: V, layers: *std.ArrayListUnmanaged(Layer)) void {
        var prng = std.Random.DefaultPrng.init(bowl.seed +% 1);
        const rng = prng.random();
        const clock = fireClock(time, bowl);
        const plume = Plume.of(bowl);
        for (0..puffs_per_fire) |j| {
            const seed = (f(j) + 0.55 * rng.float(f32)) / puffs_per_fire;
            const r = calc.between(rng, 0.135, max_puff_radius);
            const shape = v(r, r * calc.between(rng, 0.72, 0.98), r * calc.between(rng, 0.85, puff_stretch));
            const source = v(smoke_source_extent.x * (rng.float(f32) * 2 - 1), smoke_source_extent.y * (rng.float(f32) * 2 - 1), smoke_source_extent.z * (rng.float(f32) * 2 - 1));
            const turn = rng.float(f32) * tau;
            const life = @mod(clock * smoke_rate + seed, 1);
            const billow = smoke_billow + smoke_expansion * life;
            const sway = @sin(clock * 0.63 + seed * 23) * smoke_sway * life;
            const local = v(
                source.x * billow + life * life * smoke_drift.x + sway,
                smoke_source + source.y * billow + life * smoke_drift.y,
                source.z * billow + life * life * smoke_drift.z - sway * smoke_sway_depth,
            );
            var color = if (seed < 0.3) smoke_hot else if (seed < 0.65) smoke_warm else smoke_cold;
            color.a = calc.toByte(sight * smoke_opacity * calc.ease(life, 0, 0.1) * (1 - calc.ease(life, 0.22, 0.9)));
            if (color.a == 0) continue;
            const radii = rl.math.vector3Scale(shape, billow * plume.scale * bowl.fire().smoke);
            layers.appendAssumeCapacity(Layer.init(.{ .puff = .{ .center = plume.point(local), .radii = radii, .turn = turn } }, color, forward));
        }
    }
};

pub const stain_rim = rim: {
    var points: [6]V = undefined;
    for (&points, 0..) |*point, i| {
        const angle = tau * f(i) / points.len;
        point.* = v(@cos(angle), 0, @sin(angle));
    }
    break :rim points;
};

pub const slam_rim = rim: {
    const along_edge = [_]f32{ 0.28, 0.69, 0.42, 0.73, 0.35, 0.55 };
    const radial = [_]f32{ 1.10, 0.88, 1.04, 0.87, 1.13, 0.98 };
    var points: [2 * stain_rim.len]V = undefined;
    for (stain_rim, along_edge, radial, 0..) |a, along, radius, i| {
        const b = stain_rim[(i + 1) % stain_rim.len];
        points[2 * i] = a;
        points[2 * i + 1] = v(std.math.lerp(a.x, b.x, along) * radius, 0, std.math.lerp(a.z, b.z, along) * radius);
    }
    break :rim points;
};

pub const splash_rims = rims: {
    const radii = [_][12]f32{
        .{ 1.00, 0.98, 0.83, 0.75, 0.94, 1.00, 0.90, 0.78, 0.83, 0.98, 0.94, 0.83 },
        .{ 0.95, 0.82, 0.87, 0.99, 1.00, 0.89, 0.73, 0.85, 0.98, 0.96, 0.80, 0.86 },
        .{ 0.83, 0.98, 0.97, 0.86, 0.72, 0.84, 0.96, 1.00, 0.88, 0.78, 0.91, 1.00 },
        .{ 0.99, 0.94, 0.77, 0.83, 0.97, 0.91, 0.80, 0.95, 1.00, 0.89, 0.75, 0.88 },
    };
    var out: [radii.len][radii[0].len]V = undefined;
    for (&out, radii) |*rim, profile| {
        for (rim, profile, 0..) |*point, radius, i| point.* = paper.circlePoint(v(0, 0, 0), radius, tau * f(i) / f(rim.len));
    }
    break :rims out;
};

fn stainPigment(fluid: fx.Stain.Fluid) u24 {
    return switch (fluid) {
        .goo => 0x4f8f7a,
        .ichor => 0x865784,
        .blood => 0x73332f,
        .toad_blood => 0x123e39,
        .mud => 0x4a3a2b,
        .hemolymph => 0x86a873,
        .luminous => 0x9cbc4e,
    };
}

fn drawMucus(g: *const game.Game, stain: *const fx.Stain, fade: ?*const TerrainFade) void {
    const streak = stain.streak orelse return;
    const from = streak.from;
    const to = streak.to;
    const pigment = rgb(if (stain.fluid == .goo) 0x9bd2b3 else stainPigment(stain.fluid));
    const start = pigment.fade(g.vision.groundRenderOpacity(from.pos, fade) * stain.opacityAt(stain.life - (to.time - from.time)));
    const end = pigment.fade(g.vision.groundRenderOpacity(to.pos, fade) * stain.opacity());
    if (start.a == 0 and end.a == 0) return;
    const clear = pigment.fade(0);
    rl.gl.rlBegin(rl.gl.rl_quads);
    paper.colorVertex(from.pos.add(from.side), clear);
    paper.colorVertex(to.pos.add(to.side), clear);
    paper.colorVertex(to.pos, end);
    paper.colorVertex(from.pos, start);
    paper.colorVertex(from.pos, start);
    paper.colorVertex(to.pos, end);
    paper.colorVertex(to.pos.subtract(to.side), clear);
    paper.colorVertex(from.pos.subtract(from.side), clear);
    rl.gl.rlEnd();
}

pub const Dent = struct {
    pub const sides = 13;
    const Ring = struct { out: f32, rise: f32, uneven: f32 };
    pub const rings = [_]Ring{
        .{ .out = 1.0, .rise = 0, .uneven = 0.34 },
        .{ .out = 0.72, .rise = 0.24, .uneven = 0.20 },
        .{ .out = 0.50, .rise = 0, .uneven = 0.16 },
    };

    pub fn rim(s: *const fx.Stain, ring: Ring) [sides]V {
        const c = @cos(s.angle);
        const k = @sin(s.angle);
        const seed: usize = @intFromFloat(s.shade * 4096);
        var out: [sides]V = undefined;
        for (&out, 0..) |*at, i| {
            const turn = tau * (f(i) + 0.5 * (calc.scatter(seed + i) - 0.5)) / sides;
            const reach = s.size * ring.out * (1 - ring.uneven * calc.scatter(seed + 53 * i + 7));
            const x = s.stretch * reach * @cos(turn);
            const z = reach * @sin(turn);
            const rise = s.size * ring.rise * std.math.lerp(0.2, 1, calc.scatter(seed + 29 * i + 3));
            at.* = s.pos.add(v(k * x - c * z, rise, c * x + k * z));
        }
        return out;
    }
};

fn drawDent(s: *const fx.Stain, opacity: f32) void {
    if (calc.toByte(opacity) == 0) return;
    const soil = rgb(stainPigment(s.fluid));
    const crumbs = tint(soil, 1.25).fade(opacity);
    const wall = tint(soil, 0.95).fade(opacity);
    const bed = tint(soil, 0.62).fade(opacity);
    var edges: [Dent.rings.len][Dent.sides]V = undefined;
    for (&edges, Dent.rings) |*edge, ring| edge.* = Dent.rim(s, ring);
    var last: usize = Dent.sides - 1;
    rl.gl.rlBegin(rl.gl.rl_triangles);
    defer rl.gl.rlEnd();
    for (0..Dent.sides) |i| {
        defer last = i;
        const grain = std.math.lerp(0.86, 1.12, calc.scatter(i + 61));
        band(edges[0][last], edges[0][i], edges[1][last], edges[1][i], tint(crumbs, grain).fade(0.35 * opacity), tint(crumbs, grain));
        band(edges[1][last], edges[1][i], edges[2][last], edges[2][i], tint(wall, grain), tint(wall, grain));
        for ([_]V{ s.pos, edges[2][i], edges[2][last] }) |at| paper.colorVertex(at, bed);
    }
}

fn band(outer_a: V, outer_b: V, inner_a: V, inner_b: V, outer: Color, inner: Color) void {
    for ([_]V{ outer_a, inner_a, inner_b, outer_a, inner_b, outer_b }, [_]Color{ outer, inner, inner, outer, inner, outer }) |at, color| paper.colorVertex(at, color);
}

fn drawPitchDrops(g: *const game.Game, actors: *const Actors, visible: []const usize, forward: V, region: ?*const Region) void {
    const frame = facing(forward);
    for (visible) |slot| {
        const foe = &g.foes[slot];
        if (foe.pitch_ticks == 0 or foe.hp == 0) continue;
        const size = foe.girth();
        if (!reachesRegion(region, .{ .center = foe.pos, .radius = size + 1 })) continue;
        const opacity = actors.visibility[slot] * calc.ease(f(foe.pitch_ticks), 0, 32);
        for (0..5) |i| {
            const phase = @mod(g.time * 1.6 + f(i) * 0.37, 1);
            const angle = f(i) * 2.4;
            const at = foe.pos.add(v(@sin(angle) * size, (1 - phase) * @min(size * 2, 1.3) + 0.06, @cos(angle) * size));
            const color = rgb(0x512637).fade(opacity * calc.window(phase, 0, 0.2, 0.75, 1));
            const width = frame.x.scale(0.045);
            tri(at.subtract(width), at.add(frame.y.scale(0.16)), at.add(width), color);
        }
    }
}

const VisiblePitch = struct {
    const Patch = @import("pitch.zig");
    const radius = Patch.radius;
    const sides = 24;

    bounds: paper.Bounds,
    center: V,
    edges: [sides]V,
    alpha: f32,
    lit: bool,

    fn prepare(patch: Patch, g: *const game.Game, area: *arena.Arena, region: ?*const Region, fade: ?*const TerrainFade) ?VisiblePitch {
        const bounds = paper.Bounds{ .center = patch.pos, .radius = radius * 1.1 };
        if (!reachesRegion(region, bounds)) return null;
        const alpha = patch.opacity() * g.vision.groundRenderOpacity(patch.pos, fade);
        if (alpha <= 0) return null;
        const center = patch.pos.add(v(0, 0.012, 0));
        var edges: [sides]V = @splat(center);
        for (&edges, 0..) |*edge, i| {
            const angle = tau * f(i) / sides;
            const direction = v(@cos(angle), 0, @sin(angle));
            for (0..5) |cut| {
                const reach = radius * (0.96 + 0.06 * @sin(angle * 7) - 0.2 * f(cut));
                var at = center.add(direction.scale(reach));
                at.y = area.floorBelow(at) + 0.026;
                if (!@import("combat.zig").radialReach(patch.pos, at, radius * 1.1, area)) continue;
                edge.* = at;
                break;
            }
        }
        return .{ .bounds = bounds, .center = center, .edges = edges, .alpha = alpha, .lit = patch.lit };
    }

    fn draw(patch: *const VisiblePitch, region: ?*const Region) void {
        if (!reachesRegion(region, patch.bounds)) return;
        const center = patch.center;
        const alpha = patch.alpha;
        const pigment: u24 = if (patch.lit) 0xe4541f else 0x412839;
        const rim: u24 = if (patch.lit) 0xffac37 else 0x774331;
        for (0..sides) |i| {
            const next = (i + 1) % sides;
            const edge = patch.edges[next];
            const previous = patch.edges[i];
            const angle = tau * f(next) / sides;
            const inner = center.lerp(edge, 0.89);
            const last = center.lerp(previous, 0.89);
            tri(center, inner, last, tint(rgb(pigment), 0.9 + 0.1 * @sin(angle * 5)).fade(alpha));
            band(previous, edge, last, inner, rgb(rim).fade(alpha * 0.35), rgb(rim).fade(alpha));
        }
    }
};

test "a visible pitch patch keeps its fade and full outline across passes" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game{};
    g.vision.everything = true;
    var patch = VisiblePitch.Patch{ .pos = v(0, 0, 0) };
    try std.testing.expect(VisiblePitch.prepare(patch, &g, area, null, null) == null);
    patch.age = @intCast(@import("sim_time.zig").ticksOf(0.15));
    const shown = VisiblePitch.prepare(patch, &g, area, null, null).?;
    try std.testing.expect(shown.alpha > 0 and shown.alpha < 1);
    for (shown.edges) |edge| try std.testing.expect(calc.distXZ(edge, patch.pos) > 0);
    patch.left = patch.age;
    patch.age *= 2;
    try std.testing.expectEqual(shown, VisiblePitch.prepare(patch, &g, area, null, null).?);
}

fn drawStains(g: *const game.Game, active: []const usize, region: ?*const Region, fade: ?*const TerrainFade) void {
    for (active) |i| {
        const s = &g.fx.stains[i];
        if (!reachesRegion(region, .{ .center = s.pos, .radius = s.size * @max(1, s.stretch) })) continue;
        if (s.mark == .mucus) {
            drawMucus(g, s, fade);
            continue;
        }
        const p = s.pos;
        if (s.mark == .dent) {
            drawDent(s, s.opacity() * g.vision.groundRenderOpacity(p, fade));
            continue;
        }
        var color = tint(rgb(stainPigment(s.fluid)), 0.77 + 0.23 * s.shade);
        color.a = calc.toByte(s.opacity() * g.vision.groundRenderOpacity(p, fade));
        if (color.a == 0) continue;
        const variant = @min(splash_rims.len - 1, @as(usize, @intFromFloat(s.shade * splash_rims.len)));
        const rim: []const V = if (s.mark == .slam) &slam_rim else &splash_rims[variant];
        const c = @cos(s.angle);
        const k = @sin(s.angle);
        const x = v(k, 0, c).scale(s.size * s.stretch);
        const z = v(-c, 0, k).scale(s.size);
        const last = rim[rim.len - 1];
        var previous = p.add(x.scale(last.x)).add(z.scale(last.z));
        for (rim) |point| {
            const at = p.add(x.scale(point.x)).add(z.scale(point.z));
            tri(p, at, previous, color);
            previous = at;
        }
    }
}

const TranslucentInk = struct {
    alpha: u8,

    pub fn tri(ink: TranslucentInk, a: V, b: V, c: V, pigment: u24) void {
        canvas.tri(a, b, c, wardrobe.hexColor(pigment, ink.alpha));
    }
};

fn drawArrows(g: *const game.Game, visible: []const VisibleProjectile, region: ?*const Region) void {
    for (visible) |shot| {
        if (!reachesRegion(region, shot.bounds)) continue;
        const arrow = &g.shots.constSlice()[shot.index];
        const flight = arrow.flight;
        bow.arrow(TranslucentInk{ .alpha = calc.toByte(shot.opacity) }, flight.tip, flight.dir, @min(bow.arrow_length, flight.distance));
        if (arrow.carries() == .frost) drawRime(flight, shot.opacity * arrow.charge.?.strength());
    }
}

fn drawQuarrels(g: *const game.Game, visible: []const VisibleProjectile, region: ?*const Region) void {
    for (visible) |shot| {
        if (!reachesRegion(region, shot.bounds)) continue;
        const flight = g.quarrels.constSlice()[shot.index].flight;
        bow.arrow(TranslucentInk{ .alpha = calc.toByte(shot.opacity) }, flight.tip, flight.dir, @min(projectiles.Quarrel.length, flight.distance));
    }
}

const course_mote: f32 = 0.036;
const course_opacity: f32 = 0.5;

fn drawCourse(effects: *const EffectLayers, region: ?*const Region) void {
    if (effects.course.len == 0) return;
    const plane = facing(effects.forward);
    const wide = plane.x.scale(course_mote);
    const tall = plane.y.scale(course_mote);
    texCoord(wardrobe.bandOffset(wardrobe.eye_glow_band), wardrobe.own_glow);
    defer texCoord(0, 0);
    for (effects.course.constSlice()) |mote| {
        if (!reachesRegion(region, .{ .center = mote.at, .radius = course_mote })) continue;
        quad(mote.at.subtract(tall), mote.at.add(wide), mote.at.add(tall), mote.at.subtract(wide), rgb(0xf6ecd2).fade(mote.opacity));
    }
}

const rime_tones = [_]u24{ 0xe4f6ff, 0xa9d5ee, 0xc7e8f8, 0x8fc0de, 0xd3eefb };

fn drawRime(flight: projectiles.Flight, opacity: f32) void {
    const frame = paper.basis(flight.dir, v(0, 1, 0), 0.9);
    const point = flight.tip.add(flight.dir.scale(0.07));
    const waist = flight.tip.subtract(flight.dir.scale(0.1));
    const tail = flight.tip.subtract(flight.dir.scale(@min(0.4, flight.distance)));
    const rim = paper.section(rime_tones.len, waist, frame.x, frame.y, 0.075, 0.062);
    for (rim, rime_tones, 0..) |a, tone, i| {
        const b = rim[(i + 1) % rim.len];
        const ice = wardrobe.hexColor(tone, calc.toByte(0.86 * opacity));
        tri(a, b, point, ice);
        tri(b, a, tail, ice);
    }
}

const VisibleHook = struct {
    const stations = 8;

    chain: hookshot.Chain,
    tip: V,
    dir: V,
    opacity: [stations + 1]f32,

    fn init(g: *const game.Game, area: *arena.Arena, fade: ?*const TerrainFade) ?VisibleHook {
        const hook = if (g.hook) |*thrown| thrown else return null;
        const hold = figure_pose.heroRig(g, area).hookHold(hook.left);
        var shown = VisibleHook{ .chain = .between(hold.grip, hold.axis, hook), .tip = hook.flight.tip, .dir = hook.flight.dir, .opacity = undefined };
        for (&shown.opacity, 0..) |*opacity, i| opacity.* = visibleOpacity(g, shown.chain.point(f(i) / stations), 1, fade, area);
        return shown;
    }

    fn draw(shown: *const VisibleHook, region: ?*const Region) void {
        const count = shown.chain.links();
        if (!reachesRegion(region, cylinderBounds(shown.chain.from, shown.tip, 0.2 + shown.chain.slack))) return;
        for (0..count) |i| {
            const at = (f(i) + 0.5) / f(count) * stations;
            const station: usize = @intFromFloat(at);
            const opacity = std.math.lerp(shown.opacity[station], shown.opacity[station + 1], at - f(station));
            if (opacity > 0) shown.chain.link(TranslucentInk{ .alpha = calc.toByte(opacity) }, i);
        }
        const seen = shown.opacity[stations];
        if (seen > 0) hookshot.head(TranslucentInk{ .alpha = calc.toByte(seen) }, shown.tip, shown.dir);
    }
};

fn glintPosition(tip: V, crown: V, feet: V, forward: V) V {
    const depth = @min(crown.dotProduct(forward), feet.add(v(0, 1.1, 0)).dotProduct(forward));
    const behind = tip.dotProduct(forward) - depth;
    return tip.subtract(forward.scale(@max(0.03, behind + 0.62)));
}

test "bow star clears the hat without leaving the arrowhead in projection" {
    const crown = v(0, 1.75, 0);
    for (0..32) |i| {
        const tip = v(0, 1.18, 0).add(calc.heading(tau * f(i) / 32, 0).scale(0.89));
        for ([_]f32{ -0.33, -0.78, -1.20 }) |pitch| {
            const forward = calc.heading(0, pitch);
            const at = glintPosition(tip, crown, calc.zero, forward);
            try std.testing.expect(at.subtract(tip).crossProduct(forward).length() < 0.0001);
            try std.testing.expect(at.subtract(crown).dotProduct(forward) < -0.60);
        }
    }
}

test "Firebolt focus brightens, holds and fades after release" {
    const release = hero_action.cast_release;
    try std.testing.expectEqual(0, channelStrength(0));
    try std.testing.expect(channelStrength(0.2) > 0 and channelStrength(0.2) < 1);
    try std.testing.expectEqual(1, channelStrength(release));
    try std.testing.expect(channelStrength(release + 0.08) > 0 and channelStrength(release + 0.08) < 1);
    try std.testing.expectEqual(0, channelStrength(1));
    for ([_]hero_action.Weapon{ .wand, .staff }) |weapon| {
        const frame = 1 / (30 * hero_action.castTime(weapon));
        try std.testing.expect(castFlash(release) > 0.8);
        try std.testing.expect(castFlash(release + frame) > 0.9);
        try std.testing.expect(channelStrength(release + frame) > 0.8);
        try std.testing.expectEqual(0, castFlash(1));
    }
}

pub fn drawBowGlint(alpha: f32, g: *const game.Game, actors: *const Actors, forward: V, region: ?*const Region) void {
    const at = glintPosition(actors.rig.bowGlintPoint(), actors.rig.crown(), g.pos, forward);
    const radius: f32 = 0.35;
    if (!reachesRegion(region, .{ .center = at, .radius = radius })) return;
    const plane = facing(forward);
    const pulse = @sin(16 * g.time);
    const spin = 0.13 + 0.28 * alpha + 0.15 * pulse;
    const wide = plane.x.scale(@cos(spin)).add(plane.y.scale(@sin(spin)));
    const tall = plane.y.scale(@cos(spin)).subtract(plane.x.scale(@sin(spin)));
    const pearl = wardrobe.hexColor(0xf7faff, calc.toByte(alpha));
    const pale = wardrobe.hexColor(0xfaffff, calc.toByte(alpha));
    const size = radius * (0.46 + 0.46 * alpha + 0.08 * pulse);
    const core = size * 0.251;
    paintHalo(at, wide.scale(core), tall.scale(core), pale, forward, region);
    paintHalo(at, wide.scale(size), tall.scale(size), rgb(0xacc4e0).fade(0.52 * alpha), forward, region);
    canvas.facing(at.subtract(tall.scale(size)), at.add(wide.scale(size * 0.16)), at.add(tall.scale(size)), at.subtract(wide.scale(size * 0.16)), forward.negate(), pearl);
    canvas.facing(at.subtract(wide.scale(size * 0.81)), at.add(tall.scale(size * 0.14)), at.add(wide.scale(size * 0.81)), at.subtract(tall.scale(size * 0.14)), forward.negate(), pale);
}

const spine_streak_length: f32 = 1.55;
const spine_streak_tone: u24 = 0xffcd6b;

fn drawSpines(g: *const game.Game, visible: []const VisibleProjectile, region: ?*const Region, forward: V) void {
    const radius: f32 = 0.13;
    for (visible) |shot| {
        if (!reachesRegion(region, shot.bounds)) continue;
        const spine = g.spines.constSlice()[shot.index];
        const flight = spine.flight;
        const alpha = shot.opacity;
        const a8 = calc.toByte(alpha);
        if (a8 == 0) continue;
        const tail = flight.tip.subtract(flight.dir.scale(spine.span()));
        const base = rl.math.vector3Lerp(tail, flight.tip, 0.19);
        const frame = paper.basis(flight.dir, v(0, 1, 0), 0.9);
        const width = radius * calc.ramp(spine.span(), 0, projectiles.Spine.length * 0.60);
        const rim = paper.section(5, base, frame.x, frame.y, width, width);
        for (rim, 0..) |a, i| {
            const b = rim[(i + 1) % rim.len];
            const pigment: u24 = if (a.y + b.y > base.y * 2) 0xffe494 else 0xffca66;
            tri(a, b, flight.tip, wardrobe.hexColor(pigment, a8));
            tri(b, a, tail, wardrobe.hexColor(0xe9a950, a8));
        }
        const streak = flight.tip.subtract(flight.dir.scale(@min(spine_streak_length, flight.distance)));
        const wing = rl.math.vector3Normalize(rl.math.vector3CrossProduct(flight.dir, forward)).scale(0.085 * alpha);
        const faint = wardrobe.hexColor(spine_streak_tone, calc.toByte(0.62 * alpha));
        const gl = rl.gl;
        gl.rlBegin(gl.rl_triangles);
        paper.colorVertex(base.subtract(wing), faint);
        paper.colorVertex(base.add(wing), faint);
        paper.colorVertex(streak, wardrobe.hexColor(spine_streak_tone, 0));
        gl.rlEnd();
    }
}

pub const ShownCrystal = struct { pose: crystal_model.Pose, glow: f32, opacity: f32, body: wardrobe.ColorLook, light: wardrobe.ColorLook };
pub const ShownCrystals = list.List(ShownCrystal);

pub fn gatherCrystals(shown: *ShownCrystals, g: *const game.Game, fade: ?*const TerrainFade, area: *arena.Arena, looks: *const wardrobe.Looks) void {
    shown.clear();
    for (g.crystals.constSlice()) |c| {
        const site = c.at.site();
        const opacity = g.vision.renderOpacity(g.pos, site.foot, fade, area);
        if (opacity > 0) shown.add(.{
            .pose = site.pose(g.time),
            .glow = c.glow,
            .opacity = opacity,
            .body = area.cuts().colorLook(c.at.fitting, .rest_crystal, looks),
            .light = area.cuts().colorLook(c.at.fitting, .rest_glow, looks),
        });
    }
}

pub fn drawCrystalGems(shown: []ShownCrystal, camera: rl.Camera3D) void {
    const Depth = struct {
        fn farther(forward: V, a: ShownCrystal, b: ShownCrystal) bool {
            return a.pose.center.dotProduct(forward) > b.pose.center.dotProduct(forward);
        }
    };
    std.mem.sort(ShownCrystal, shown, render_target.cameraForward(camera), Depth.farther);
    for (shown) |*c| crystal_model.drawGem(&c.pose, c.glow, c.opacity, camera.position, c.body, c.light);
}

pub fn drawCrystalMotes(shown: []const ShownCrystal, time: f32) void {
    for (shown) |*c| crystal_model.drawMotes(&c.pose, time, c.glow, c.opacity, c.light);
}

pub fn crackedFragmentCenter(foot: V) V {
    return v(foot.x, foot.y + 0.32, foot.z);
}

pub fn drawPickupGlows(lights: []const rl.Vector4, colors: []const wardrobe.ColorLook, time: f32) void {
    for (lights, colors) |light, look| drawCrackedFragment(v(light.x, light.y, light.z), time, light.w, look);
}

pub fn drawCrackedFragment(center: V, time: f32, opacity: f32, look: wardrobe.ColorLook) void {
    const phase = time + center.x * 0.37 + center.z * 0.61;
    const core = v(center.x, center.y + 0.035 * @sin(phase * 3), center.z);
    paper.glowShells(core, &.{ 0.105, 0.16, 0.22 }, &.{ 1, 0.20, 0.07 }, 1, look.apply(.white), opacity);
    var motes = fragment_motes;
    motes.color = look.apply(motes.color);
    motes.draw(core, core.y, phase * 0.62, phase * 1.2, opacity);
}

const fragment_motes = paper.Motes{ .count = 7, .base_radius = 0.05, .spread = 0.14, .rise = 1.1, .drop = 0.3, .curl = 3.2, .floored = true, .width = 0.026, .shrink = 0.5, .tip = 0.004, .fade_in = 0.15, .color = rl.Color.init(0xe8, 0xf1, 0xff, 0xff) };

const flame_uvs = [_][2]f32{ .{ -0.12, -0.18 }, .{ 1.12, -0.18 }, .{ 1.12, 1.18 }, .{ -0.12, 1.18 } };

pub fn flameCorners(right: V, up: V, bowl: arena.Brazier) [flame_uvs.len]V {
    return flameQuad(right, up, bowl.flameBase(), bowl.fire().flame_width * bowl.scale, bowl.fire().flame_rise * bowl.scale);
}

fn flameQuad(right: V, up: V, origin: V, width: f32, rise: f32) [flame_uvs.len]V {
    var corners: [flame_uvs.len]V = undefined;
    for (flame_uvs, &corners) |uv, *at| {
        const offset = flameOffset(uv, width, rise);
        at.* = paper.along(paper.along(origin, right, offset[0]), up, offset[1]);
    }
    return corners;
}

fn flameOffset(uv: [2]f32, width: f32, rise: f32) [2]f32 {
    return .{ (uv[0] - 0.5) * width, (uv[1] - 0.13) * rise };
}

fn flameVertexColor(mode: wardrobe.FlameMode, red: u8, blue: u8, opacity: f32) void {
    rl.gl.rlColor4ub(red, @intFromEnum(mode), blue, calc.toByte(opacity));
}

fn emitFlame(corners: [flame_uvs.len]V, seed: u8, opacity: f32, mode: wardrobe.FlameMode) void {
    flameVertexColor(mode, seed, 0, opacity);
    for (flame_uvs, corners) |uv, at| {
        rl.gl.rlTexCoord2f(uv[0], uv[1]);
        rl.gl.rlVertex3f(at.x, at.y, at.z);
    }
}

const Fireball = @import("projectile.zig").Fireball;

const fire_corona: f32 = 2;

fn fireSprite(at: V, right: V, up: V, spent: ?f32, opacity: f32) void {
    flameVertexColor(if (spent != null) .orb else .coal, calc.toByte(spent orelse 0), 0, opacity);
    for ([_][2]f32{ .{ -1, -1 }, .{ 1, -1 }, .{ 1, 1 }, .{ -1, 1 } }) |corner| {
        const uv = [2]f32{ fire_corona * corner[0], fire_corona * corner[1] };
        const point = at.add(right.scale(uv[0])).add(up.scale(uv[1]));
        rl.gl.rlTexCoord2f(uv[0], uv[1]);
        rl.gl.rlVertex3f(point.x, point.y, point.z);
    }
}

pub fn drawImpFire(camera: rl.Camera3D, pose: imp.Pose, opacity: f32) void {
    const view = render_target.cameraBasis(camera);
    const size = pose.fireScale();
    rl.gl.rlBegin(rl.gl.rl_quads);
    defer {
        rl.gl.rlEnd();
        texCoord(0, 0);
    }
    if (size > 0) {
        const center = pose.flameCenter();
        const charge = pose.charge();
        emitFlame(flameQuad(view.right, view.up, center.subtract(v(0, 0.105 * size, 0)), 0.89 * size, 0.81 * size), 0, opacity * (1 - 0.69 * charge), .tongue);
        if (charge > 0) {
            const radius = Fireball.radius * (0.48 + 0.52 * charge);
            fireSprite(center, view.right.scale(radius), view.up.scale(radius), 0, opacity * charge);
        }
    }
    const jet = pose.jet orelse return;
    const strength = opacity * calc.ramp(jet.length, 0, 0.65) * (1 - jet.spent);
    flameRibbon(view.forward, view.right, jet.start, jet.at(jet.length), imp.Jet.radius(jet.length), jet.spent, strength);
}

fn flameRibbon(forward: V, right: V, start: V, end: V, radius: f32, spent: f32, strength: f32) void {
    ribbonSection(beginStream(forward, right, start, end, radius, spent, strength), start, end, radius, 0, 1);
}

fn beginStream(forward: V, right: V, start: V, end: V, radius: f32, spent: f32, strength: f32) V {
    flameVertexColor(.stream, calc.toByte(radius), calc.toByte(1 - spent), strength);
    const side = forward.crossProduct(end.subtract(start).normalize());
    return if (side.length() < 0.1) right else side.normalize();
}

fn ribbonSection(across: V, start: V, end: V, radius: f32, from: f32, to: f32) void {
    for ([_][2]f32{ .{ -1, 0 }, .{ 1, 0 }, .{ 1, 1 }, .{ -1, 1 } }) |uv| {
        const u = std.math.lerp(from, to, uv[1]);
        const width = std.math.lerp(imp.Jet.radius(0), radius, u) * imp.Jet.spread * uv[0];
        const point = start.lerp(end, uv[1]).add(across.scale(width));
        rl.gl.rlTexCoord2f(width, u);
        rl.gl.rlVertex3f(point.x, point.y, point.z);
    }
}

fn cinderOpacity(p: *const fx.Particle) f32 {
    return calc.ease(p.max_life - p.life, 0, 0.048) * cinderFadeOut(p);
}

fn cinderFadeOut(p: *const fx.Particle) f32 {
    return calc.ease(p.life / p.max_life, 0, 0.53);
}

const cinder_sway = 0.048;
const cinder_height = 1.62;
const cinder_scale = 1.08;
const cinder_pulse = 0.21;
const ember_count = 3;
const ember_gap = 0.14;
const ember_width = 0.74;
const ember_drop = 0.093;

fn emberSize(i: usize) f32 {
    return 0.25 + 0.18 * f(i);
}

fn cinderBounds(p: *const fx.Particle) paper.Bounds {
    const peak = (cinder_scale + cinder_pulse) * p.size;
    return .{ .center = p.pos, .radius = cinder_sway + fire_corona * cinder_height * peak };
}

test "a cinder's culling sphere includes the outer glow at peak size" {
    const p = fx.Particle{ .kind = .cinder, .size = 0.038 };
    const height_at_peak = p.size * (cinder_scale + cinder_pulse) * cinder_height;
    try std.testing.expect(cinderBounds(&p).contains(v(cinder_sway, fire_corona * height_at_peak, 0)));
}

fn fireballBounds(ball: Fireball) paper.Bounds {
    return .{ .center = ball.flight.tip, .radius = @max(Fireball.radius * ball.flare(), ember_gap * ember_count + (ember_width + ember_drop) * emberSize(ember_count - 1)) };
}

const arrow_flames = [_]struct { back: f32, size: f32 }{ .{ .back = 0.62, .size = 0.2 }, .{ .back = 0.36, .size = 0.3 }, .{ .back = 0.08, .size = 0.44 } };
const arrow_flame_rise = 1.25;
const burning_arrow_reach = blk: {
    var reach = bow.arrow_length;
    for (arrow_flames) |flame| for (flame_uvs) |uv| {
        const offset = flameOffset(uv, flame.size, arrow_flame_rise * flame.size);
        reach = @max(reach, flame.back + @sqrt(offset[0] * offset[0] + offset[1] * offset[1]));
    };
    break :blk reach;
};

test "a burning arrow's culling sphere includes its flames from any heading" {
    for (0..16) |step| {
        const turn = tau * f(step) / 16;
        const dir = v(@cos(turn), @sin(turn), 0);
        for (arrow_flames) |flame| {
            const at = dir.scale(-flame.back);
            for (flameQuad(v(1, 0, 0), v(0, 1, 0), at, flame.size, arrow_flame_rise * flame.size)) |corner| {
                try std.testing.expect(corner.length() <= burning_arrow_reach + 0.0001);
            }
        }
    }
}

pub fn channelStrength(t: f32) f32 {
    return calc.window(t, 0.045, 0.40, hero_action.cast_release + 0.07, hero_action.cast_release + 0.211);
}

fn drawChannel(g: *const game.Game, actors: *const Actors, right: V, up: V, region: ?*const Region) void {
    const t = g.actionProgress();
    const strength = channelStrength(t);
    if (strength <= 0) return;
    const focus = actors.rig.spellFocus();
    const origin = g.current.cast_origin orelse focus;
    if (!reachesRegion(region, cylinderBounds(focus, origin, 1.5))) return;
    const staff = g.current.weapon == .staff;
    const flare = castFlash(t);
    const squeeze = calc.ease(t, hero_action.cast_channel, hero_action.cast_release);
    const radius = (if (staff) @as(f32, 0.192) else 0.146) * (0.41 + 0.59 * strength - 0.23 * squeeze + 0.54 * flare + 0.073 * @sin(21 * g.time));
    const count: usize = if (staff) 16 else 11;
    for (0..count) |i| {
        const phase = @mod(g.time * 2.25 + f(i) * 0.618, 1);
        const angle = tau * f(i) / f(count) + 4.5 * g.time + 2.1 * phase;
        const distance = (0.09 + (0.64 + 0.115 * @sin(f(i) * 5)) * (1 - phase)) * (1 - 0.73 * squeeze);
        const radial = right.scale(@cos(angle)).add(up.scale(@sin(angle)));
        const tangent = up.scale(@cos(angle)).subtract(right.scale(@sin(angle)));
        const spark = focus.add(radial.scale(distance)).add(v(0, -0.23 * (1 - phase), 0));
        const size = 0.046 + 0.034 * phase;
        const axis = radial.scale(0.57).subtract(tangent.scale(0.82));
        const side = tangent.scale(0.57).add(radial.scale(0.82));
        fireSprite(spark, side.scale(size), axis.scale(2.1 * size), null, calc.arch(phase) * strength * (1 - squeeze));
    }
    if (flare > 0) {
        const flash = if (staff) @as(f32, 0.74) else 0.63;
        const spread = calc.ease(t, hero_action.cast_release - 0.018, hero_action.cast_release + 0.165);
        for (0..7) |i| {
            const angle = 0.62 + tau * f(i) / 7;
            const ray = right.scale(@cos(angle)).add(up.scale(@sin(angle)));
            const across = up.scale(@cos(angle)).subtract(right.scale(@sin(angle)));
            const at = origin.add(ray.scale(flash * (0.21 + spread * (0.71 + 0.19 * @sin(f(i) * 11)))));
            fireSprite(at, across.scale(0.038), ray.scale(0.13 - 0.079 * spread), null, flare);
        }
        fireSprite(origin, right.scale(flash), up.scale(0.10), null, flare);
        fireSprite(origin, right.scale(0.12), up.scale(flash * 0.79), null, flare);
    }
    fireSprite(origin, right.scale(radius), up.scale(radius), 0, strength);
}

pub fn castFlash(t: f32) f32 {
    const release = hero_action.cast_release;
    return calc.window(t, release - 0.038, release + 0.008, release + 0.093, release + 0.177);
}

pub fn drawFlyingFire(effects: *const EffectLayers, actors: *const Actors, g: *const game.Game, region: ?*const Region) void {
    const view = render_target.cameraBasis(effects.camera);
    rl.gl.rlBegin(rl.gl.rl_quads);
    if (g.current.action == .cast) drawChannel(g, actors, view.right, view.up, region);
    for (effects.firebolts.constSlice()) |shot| {
        if (!reachesRegion(region, shot.bounds)) continue;
        const bolt = &g.firebolts.constSlice()[shot.index];
        const tip = bolt.center();
        const spent = calc.ramp(bolt.flight.stopped orelse 0, 0, projectiles.Firebolt.fade_time);
        const burst = bolt.burst();
        const scale: f32 = if (bolt.staff) 1.19 else 1;
        const tail = bolt.trailPoint(1);
        const length = tip.distance(tail);
        if (length > 0.01) {
            const strength = shot.opacity * calc.ease(length, 0, 0.36);
            const radius = 0.041 * scale;
            const across = beginStream(view.forward, view.right, tip, tail, radius, spent, strength);
            var last = tip;
            for (0..5) |j| {
                const next = bolt.trailPoint(f(j + 1) / 5);
                ribbonSection(across, last, next, radius, f(j) / 5, f(j + 1) / 5);
                last = next;
            }
            for (0..8) |i| {
                const u = @mod(6.3 * g.time + 0.381 * f(i), 1);
                const spark = bolt.trailPoint(u).add(across.scale(u * 0.168 * @sin(f(i) * 8)));
                fireSprite(spark, view.right.scale(0.038), view.up.scale(0.053), null, calc.arch(u) * strength);
            }
        }
        const radius = scale * (0.157 + 0.246 * burst);
        fireSprite(tip, view.right.scale(radius), view.up.scale(radius * (1 + 0.34 * burst)), spent, shot.opacity);
        if (burst > 0) {
            const spread = 1 - (1 - spent) * (1 - spent);
            const recoil = bolt.flight.dir.scale(-0.64 * spread);
            const plume = tip.add(recoil).add(v(0, 1.18 * spread, 0));
            flameRibbon(view.forward, view.right, tip, plume, 0.14 * scale, spent, shot.opacity * burst);
            for (0..9) |i| {
                const angle = tau * f(i) / 9 + 0.6;
                const out = view.right.scale(@cos(angle)).add(view.up.scale(@sin(angle)));
                const rise = 0.32 + 0.46 * @sin(4 * angle) + 0.39 * (1 - spent);
                const at = tip.add(recoil.scale(0.8)).add(v(0, spread * rise, 0)).add(out.scale((0.13 + 0.55 * spread) * (0.85 + 0.15 * @sin(5 * angle))));
                const across = view.up.scale(@cos(angle)).subtract(view.right.scale(@sin(angle)));
                fireSprite(at, across.scale(0.051), out.scale(0.16 - 0.09 * spent), null, shot.opacity * (1 - spent));
            }
        }
    }
    for (effects.cinders.constSlice()) |cinder| {
        const p = &g.fx.particles[cinder.index];
        if (!reachesRegion(region, cinderBounds(p))) continue;
        const age = p.max_life - p.life;
        const size = p.size * (cinder_scale + cinder_pulse * @sin(age * 19 + p.seed)) * (0.57 + 0.43 * cinderFadeOut(p));
        const center = p.pos.add(view.right.scale(cinder_sway * @sin(age * 9 + p.seed)));
        fireSprite(center, view.right.scale(size), view.up.scale(cinder_height * size), null, cinder.shown);
    }
    for (actors.fireballs.constSlice()) |fire| {
        const ball = g.fireballs.constSlice()[fire.index];
        if (!reachesRegion(region, fireballBounds(ball))) continue;
        const at = ball.flight.tip;
        const dir = ball.flight.dir.add(v(0, ball.lift / Fireball.speed, 0)).normalize();
        for (0..ember_count) |i| {
            const size = emberSize(i);
            const ember = at.subtract(dir.scale(ember_gap * f(ember_count - i))).subtract(view.up.scale(ember_drop * size));
            emitFlame(flameQuad(view.right, view.up, ember, ember_width * size, 0.59 * size), @intCast(57 * i), fire.shown * size, .tongue);
        }
        const radius = Fireball.radius * ball.flare() * (1 - 0.44 * ball.sputter());
        fireSprite(at, view.right.scale(radius), view.up.scale(radius), ball.sputter(), fire.shown);
    }
    for (effects.arrows.constSlice()) |shot| {
        const arrow = &g.shots.constSlice()[shot.index];
        if (!arrow.burning() or !reachesRegion(region, shot.bounds)) continue;
        const lit = shot.opacity * arrow.charge.?.strength();
        for (arrow_flames, 0..) |flame, i| {
            const at = arrow.flight.tip.subtract(arrow.flight.dir.scale(@min(flame.back, arrow.flight.distance)));
            emitFlame(flameQuad(view.right, view.up, at, flame.size, arrow_flame_rise * flame.size), @intCast(83 * i), lit, .brazier);
        }
    }
    rl.gl.rlEnd();
    texCoord(0, 0);
}

fn burn(corners: [flame_uvs.len]V, seed: u8, region: ?*const Region) void {
    if (region != null and !reachesRegion(region, cornerBounds(&corners))) return;
    emitFlame(corners, seed, 1, .brazier);
}

pub fn drawLanternFlames(camera: rl.Camera3D, lamps: []const minecart_art.Lamp, region: ?*const Region) void {
    const view = render_target.cameraBasis(camera);
    const fire = arena.Brazier.lantern_fire;
    rl.gl.rlBegin(rl.gl.rl_quads);
    for (lamps) |lamp| {
        const corners = flameQuad(view.right, view.up, lamp.at, fire.flame_width * lamp.size * minecart_art.flame_rise, fire.flame_rise * lamp.size * minecart_art.flame_rise);
        if (region == null or reachesRegion(region, cornerBounds(&corners))) emitFlame(corners, lamp.seed, lamp.opacity, .brazier);
    }
    rl.gl.rlEnd();
    texCoord(0, 0);
}

fn candleBounds(bowl: arena.Brazier, holder: candles.Holder, fire: arena.Brazier.Fire) paper.Bounds {
    const extent = flameOffset(flame_uvs[2], fire.flame_width, fire.flame_rise);
    return .{ .center = bowl.onMesh(candles.glow(holder)), .radius = (candles.wick_reach + extent[0] + extent[1]) * bowl.scale };
}

test "candle holder bounds include every flame corner after placement" {
    const placement = @import("placement.zig");
    for (std.enums.values(candles.Holder)) |holder| {
        const kind = placement.sameTag(placement.Kind, holder).?;
        for (0..6) |seed| {
            const bowl = arena.brazierOf(.{ .kind = kind, .x = 3, .z = -1, .scale = 1.7, .lean = 15, .lean_dir = 45, .lift = 0.5, .seed = seed });
            const fire = bowl.fire();
            const bounds = candleBounds(bowl, holder, fire);
            for (candles.row(holder, .{}, seed).constSlice()) |candle| {
                const corners = flameQuad(v(1, 0, 0), v(0, 0.8, 0.6), bowl.onMesh(candle.wick()), fire.flame_width * bowl.scale, fire.flame_rise * bowl.scale);
                for (corners) |corner| try std.testing.expect(bounds.contains(corner));
            }
        }
    }
}

pub fn drawFlames(camera: rl.Camera3D, braziers: []const arena.Brazier, recipes: gen.Recipes, region: ?*const Region) void {
    const view = render_target.cameraBasis(camera);
    rl.gl.rlBegin(rl.gl.rl_quads);
    for (braziers) |bowl| {
        if (!bowl.flames() or bowl.heat == 0) continue;
        const seed: u8 = @truncate(bowl.seed);
        if (candles.holderOf(bowl.kind)) |holder| {
            const fire = bowl.fire();
            if (!reachesRegion(region, candleBounds(bowl, holder, fire))) continue;
            for (candles.row(holder, recipes.with(bowl.style), bowl.seed).constSlice(), 0..) |candle, i| {
                burn(flameQuad(view.right, view.up, bowl.onMesh(candle.wick()), fire.flame_width * bowl.scale, fire.flame_rise * bowl.scale), seed +% @as(u8, @intCast(57 * i % 256)), region);
            }
        } else burn(flameCorners(view.right, view.up, bowl), seed, region);
    }
    rl.gl.rlEnd();
    texCoord(0, 0);
}

fn drawCentipedeEyes(actors: *const Actors, visible: []const usize, forward: V, region: ?*const Region) void {
    const frame = facing(forward);
    const spread = 0.15;
    for (visible) |slot| {
        const shown = actors.visibility[slot];
        const foe = if (actors.foes[slot]) |*drawn| &drawn.pose else continue;
        if (foe.* != .twinned_centipede) continue;
        const glow = shown * foe.twinned_centipede.eyeGlow();
        if (glow == 0) continue;
        for (centipede.eyes(foe.twinned_centipede)) |eye| {
            if (!reachesRegion(region, .{ .center = eye, .radius = spread })) continue;
            paintHalo(eye, frame.x.scale(spread), frame.y.scale(spread), rgb(0xffb84a).fade(0.45 * glow), forward, region);
        }
    }
}

pub const LastSpit = struct {
    pub const duration = 0.7;
    pub const count = 7;
    at: V,
    velocity: V,
    radius: f32,
    opacity: f32,

    pub fn drop(origin: V, face: V, floor: f32, t: f32, i: usize) LastSpit {
        const sideways = calc.rightXZ(face).scale((f(i) - 3) * 0.64);
        const launch = face.scale(1.7 + 1.8 * calc.scatter(i + 19)).add(sideways).add(v(0, 1.7 + 2.5 * calc.scatter(i + 8), 0));
        const gravity = v(0, -15, 0);
        const at = origin.add(launch.scale(t)).add(gravity.scale(0.5 * t * t));
        return .{
            .at = at,
            .velocity = launch.add(gravity.scale(t)),
            .radius = 0.062 + 0.068 * calc.scatter(i + 31),
            .opacity = calc.window(t, 0, 0.05, 0.45, duration) * calc.ease(at.y - floor, 0.15, 0.48),
        };
    }

    fn draw(pose: *const mother_lantern.Pose, g: *const game.Game, actors: *const Actors, slot: usize, area: *arena.Arena, forward: V, region: ?*const Region) void {
        const shown = actors.visibility[slot];
        const t = (pose.slain orelse return) - mother_lantern.last_spit_time;
        if (t <= 0 or t >= duration or shown <= 0) return;
        const motion = if (g.foes[slot].lantern_motion) |*m| m else return;
        const origin = pose.lastSpitOrigin(motion.from, motion.tail);
        const acid = wardrobe.blendHex(pose.look.glow, mother_lantern.acid_tone, 0.5);
        const color = rgb(mother_lantern.glowColor(acid, 0.54));
        texCoord(wardrobe.bandOffset(wardrobe.eye_glow_band), wardrobe.own_glow);
        defer texCoord(0, 0);
        for (0..count) |i| {
            const d = drop(origin, pose.face, pose.pos.y, t, i);
            if (d.opacity <= 0 or !reachesRegion(region, .{ .center = d.at, .radius = dropletReach(d.radius, d.velocity) })) continue;
            const opacity = actors.shownAt(shown, g, d.at, area) * d.opacity;
            if (opacity > 0) paintDroplet(d.at, d.radius, d.velocity, f(i), color.fade(opacity), forward);
        }
    }
};

fn drawLanternGlows(g: *const game.Game, actors: *const Actors, visible: []const usize, area: *arena.Arena, forward: V, region: ?*const Region) void {
    const frame = facing(forward);
    for (visible) |slot| {
        const shown = actors.visibility[slot];
        const foe = if (actors.foes[slot]) |*drawn| &drawn.pose else continue;
        if (foe.* == .mother_lantern) LastSpit.draw(&foe.mother_lantern, g, actors, slot, area, forward, region);
        switch (foe.*) {
            inline .mother_lantern, .larva => |*pose| for (pose.glows()) |glow| {
                if (glow.halo <= 0) continue;
                const strength = shown * std.math.clamp(glow.power / mother_lantern.resting_bulb_power, 0, 1);
                if (strength == 0 or !reachesRegion(region, .{ .center = glow.at, .radius = glow.halo })) continue;
                paintHalo(glow.at, frame.x.scale(glow.halo), frame.y.scale(glow.halo), rgb(glow.color).fade(0.5 * strength), forward, region);
            },
            else => {},
        }
    }
}

pub const Fly = struct {
    at: V,
    phase: f32,
    size: f32,
    opacity: f32,
    tail: V,
    light: f32,
    depth: f32,

    pub const waiting = 10;
    pub const flying = 90;
    pub const hovering = 3;

    pub fn hover(pose: *const toad.Pose, index: usize, time: f32) V {
        const t = time + 4.3 * f(index) + calc.scatter(pose.build.seed % 97) * tau;
        const angle = tau * f(index) / hovering + 0.58 * time + 0.18 * @sin(t * 1.7);
        const radius = 1.69 + 0.25 * @sin(t * 1.34);
        const bounce = if (pose.action) |a| a.bounce else 0;
        const y = 2.32 + bounce + 0.28 * @sin(1.81 * t) + 0.07 * @sin(4.2 * t);
        return pose.pos.add(v(radius * @cos(angle), y, radius * @sin(angle)).scale(pose.build.size));
    }

    pub fn wingColor(light: f32, opacity: f32) Color {
        return rgb(wardrobe.blendHex(0x555674, 0xd5f7e2, light)).fade(0.78 * opacity);
    }

    pub fn spread(index: usize, time: f32) f32 {
        const side: f32 = if (index % 2 == 0) -1 else 1;
        const phase = tau * calc.scatter(index + 222);
        return side * (0.49 + 0.46 * @cos(phase + 7.35 * time));
    }

    pub fn bodySize(index: usize) f32 {
        const base: f32 = switch (index % 5) {
            0, 3 => 0.075,
            1, 4 => 0.13,
            else => 0.205,
        };
        return base * (0.9 + 0.2 * calc.scatter(index + 613));
    }

    pub fn height(index: usize, time: f32, u: f32, lateral: f32) f32 {
        const open = calc.ease(u, 0, 0.7);
        const radius = 0.4 + 0.95 * open;
        const wave = @sin(tau * calc.scatter(index + 411) + 5.5 * time);
        return 0.87 + 0.71 * open + radius * wave * @sqrt(1 - lateral * lateral);
    }

    fn draw(fly: Fly, frame: paper.Basis) void {
        const at = fly.at;
        const size = fly.size;
        const opacity = fly.opacity;
        const phase = fly.phase;
        const roll = 0.31 * @sin(phase);
        const up = frame.y.add(frame.x.scale(roll)).scale(size);
        const across = frame.x.subtract(frame.y.scale(roll)).scale(size);
        const flap = @sin(phase * 3);
        const body = rgb(wardrobe.blendHex(0x1c142b, 0x39253c, fly.light)).fade(opacity);
        const wing = wingColor(fly.light, opacity);
        const eyes = rgb(wardrobe.blendHex(0x812939, 0xee603d, fly.light)).fade(opacity);
        const flank = across.scale(0.54);
        const neck = at.subtract(up.scale(0.43));
        const rear = at.add(up.scale(0.68));
        if (fly.tail.lengthSqr() > 0) tri(at.add(flank), at.subtract(flank), at.add(fly.tail), rgb(0x46213f).fade(0.35 * opacity));
        quad(rear.subtract(across.scale(0.31)), rear.add(across.scale(0.31)), neck.add(flank), neck.subtract(flank), body);
        quad(rear.add(flank), rear.add(up.scale(0.46)).add(across.scale(0.26)), rear.add(up.scale(0.46)).subtract(across.scale(0.26)), rear.subtract(flank), rgb(0x443141).fade(opacity));
        for ([_]f32{ -1, 1 }) |s| {
            const out = across.scale(s);
            const hinge = at.add(out.scale(0.26));
            const tip = hinge.add(out.scale(1.27 + 0.24 * flap)).add(up.scale(0.61 - 0.48 * flap));
            const edge = tip.subtract(out.scale(0.5)).add(up.scale(0.44));
            const vein = tip.subtract(up.scale(0.28));
            if (s > 0) quad(hinge, edge, tip, vein, wing) else quad(hinge, vein, tip, edge, wing);
            const eye = neck.add(out.scale(0.29));
            quad(eye.add(up.scale(0.22)), eye.add(across.scale(0.28)), eye.subtract(up.scale(0.3)), eye.subtract(across.scale(0.28)), eyes);
        }
    }
};

fn toadPose(actors: *const Actors, slot: usize) ?*const toad.Pose {
    const actor = if (actors.foes[slot]) |*shown| shown else return null;
    return if (actor.pose == .great_twinned_toad) &actor.pose.great_twinned_toad else null;
}

fn drawFlies(effects: *const EffectLayers, g: *const game.Game, actors: *const Actors, slots: []const usize, area: *arena.Arena, forward: V, region: ?*const Region) void {
    for (slots) |slot| {
        const foe = &g.foes[slot];
        const shown = actors.visibility[slot];
        const pose = toadPose(actors, slot) orelse continue;
        for (0..Fly.hovering) |i| {
            const at = Fly.hover(pose, i, g.time);
            if (!reachesRegion(region, .{ .center = at, .radius = 0.25 })) continue;
            const opacity = 0.66 * actors.shownAt(shown, g, at, area);
            if (opacity <= 0) continue;
            const fly = Fly{ .at = at, .phase = 11 * g.time + 2.3 * f(i), .size = 0.064 + 0.009 * f(i), .opacity = opacity, .tail = calc.zero, .light = 0.46, .depth = 0 };
            fly.draw(facing(forward));
        }
        if (!swarming(g, actors, slot)) continue;
        var built: Swarm = .{ .slot = slot };
        const swarm = effects.swarmOf(slot) orelse built: {
            buildSwarm(g, actors, slot, area, forward, region, &built);
            break :built &built;
        };
        const side = calc.rightXZ(foe.face);
        for (swarm.flies.constSlice()) |member| {
            const w = member.halo orelse continue;
            if (reachesRegion(region, .{ .center = member.fly.at, .radius = swarm_reach })) paintHalo(member.fly.at, side.scale(-w), foe.face.scale(0.62), rgb(0x62264a).fade(0.27 * member.fly.opacity), forward, region);
        }
        const frame = paper.basis(forward, foe.face.negate(), 0.99);
        for (swarm.flies.constSlice()) |member| {
            if (reachesRegion(region, .{ .center = member.fly.at, .radius = swarm_reach })) member.fly.draw(frame);
        }
    }
}

const swarm_reach = 0.62;
pub const swarm_death_fade: f32 = toad.Swarm.vanish;
const SwarmFly = struct { fly: Fly, halo: ?f32 };
const Swarm = struct { slot: usize, flies: std.BoundedArray(SwarmFly, Fly.waiting + Fly.flying) = .{} };

fn swarming(g: *const game.Game, actors: *const Actors, slot: usize) bool {
    const foe = &g.foes[slot];
    if (toadPose(actors, slot) == null) return false;
    if (foe.state == .windup and foe.toadMove() == .flies) return (foe.slain orelse 0) < swarm_death_fade;
    return foe.swarm_cut != null;
}

fn swarmCut(foe: *const foe_model.Foe) ?toad.Swarm.Cut {
    return if (foe.state == .windup) null else foe.swarm_cut;
}

fn buildSwarm(g: *const game.Game, actors: *const Actors, slot: usize, area: *arena.Arena, forward: V, region: ?*const Region, out: *Swarm) void {
    const foe = &g.foes[slot];
    const shown = actors.visibility[slot];
    const pose = toadPose(actors, slot).?;
    const cut = swarmCut(foe);
    const t = if (cut) |c| c.t else foe.attackProgress();
    const mouths = [2]V{ pose.fitPoint(pose.mouthPoint(true), 0), pose.fitPoint(pose.mouthPoint(false), 0) };
    const side = calc.rightXZ(foe.face);
    const cloud = toad.Swarm;
    const age = if (cut) |c| c.age else foe.slain orelse 0;
    const fade = 1 - calc.ease(age, 0, swarm_death_fade);
    const drift = age / cloud.duration;
    const warning = calc.window(t, 0.05, 0.135, cloud.release, cloud.release + 0.03);
    const breath = foe.pos.add(v(0, 1, 0));
    for (0..Fly.waiting + Fly.flying) |i| {
        const gathering = i < Fly.waiting;
        if (gathering and warning == 0) continue;
        const seed = calc.scatter(i + 31);
        const u = @mod(t / cloud.flight_fraction + (f(i) + seed) / Fly.flying, 1) + drift / cloud.flight_fraction;
        if (!gathering and u >= 1) continue;
        const mouth = mouths[i % 2];
        const distance = std.math.lerp(calc.dotXZ(mouth.subtract(foe.pos), foe.face), cloud.range, u);
        const alpha = if (gathering) warning else cloud.density(t + drift, distance) * calc.ease(u, 0, 0.04);
        if (alpha == 0) continue;
        const phase = tau * calc.scatter(i + 716) + 19 * g.time;
        const lateral = Fly.spread(i, g.time);
        const x = lateral * cloud.width(distance);
        const y = Fly.height(i, g.time, u, lateral);
        const target = pose.pos.add(foe.face.scale(distance)).add(side.scale(x)).add(v(0, y, 0));
        const at = if (gathering)
            mouth.add(side.scale(0.42 * @cos(phase))).add(v(0, 0.31 * @sin(phase), 0))
        else
            mouth.lerp(target, calc.ease(u, 0, 0.13));
        if (!reachesRegion(region, .{ .center = at, .radius = swarm_reach }) or !area.clearStrike(breath, at)) continue;
        const opacity = alpha * fade * actors.shownAt(shown, g, at, area);
        if (opacity <= 0) continue;
        const light = calc.ease(at.y - pose.pos.y, 0.2, 2.1);
        const size = if (gathering) 0.095 + 0.04 * seed else Fly.bodySize(i);
        const tail = foe.face.scale(if (gathering) 0 else -(0.17 + 1.95 * size));
        const halo: ?f32 = if (!gathering and i % 4 < 2) 0.38 + 0.22 * seed else null;
        out.flies.appendAssumeCapacity(.{ .fly = .{ .at = at, .phase = phase, .size = size, .opacity = opacity, .tail = tail, .light = light, .depth = at.dotProduct(forward) }, .halo = halo });
    }
    std.sort.block(SwarmFly, out.flies.slice(), {}, struct {
        fn deeper(_: void, a: SwarmFly, b: SwarmFly) bool {
            return a.fly.depth > b.fly.depth;
        }
    }.deeper);
}

fn drawCorruptors(g: *const game.Game, actors: *const Actors, visible: []const usize, area: *arena.Arena, forward: V, region: ?*const Region) void {
    const frame = facing(forward);
    for (visible) |slot| {
        const actor = if (actors.foes[slot]) |*a| a else continue;
        if (actor.pose != .corruptor) continue;
        const pose = actor.pose.corruptor;
        const shown = actors.visibility[slot];
        const glow = 0.085 * shown * pose.power();
        if (glow > 0) {
            const radius = 1.72 + 0.51 * pose.pressure;
            paintHalo(pose.center(), frame.x.scale(radius), frame.y.scale(radius), rgb(pose.bulbs).fade(glow), forward, region);
        }
        const ring = pose.ring orelse continue;
        const opacity = ring.opacity() * pose.life;
        if (opacity == 0) continue;
        for (0..@import("corruptor.zig").Ring.count) |i| {
            const puff = ring.puff(pose.pos, i);
            if (!reachesRegion(region, .{ .center = puff.at, .radius = 1.1 })) continue;
            const alpha = opacity * actors.shownAt(shown, g, puff.at, area);
            if (alpha == 0) continue;
            const shades = [_]u24{ 0xaaba56, 0x8f9a49, 0xdce88a };
            const tint_gas = rgb(shades[i % shades.len]).fade(0.54 * alpha);
            paintHalo(puff.at, frame.x.scale(puff.width), frame.y.scale(puff.width * 0.76), tint_gas, forward, region);
            const side = frame.x.scale(puff.size);
            const rise = frame.y.scale(1.46 * puff.size);
            const mote = puff.mote;
            quad(mote.add(rise), mote.add(side), mote.subtract(rise), mote.subtract(side), rgb(pose.bulbs).fade(alpha));
        }
    }
}

fn drawWails(g: *const game.Game, actors: *const Actors, visible: []const usize, area: *arena.Arena, region: ?*const Region) void {
    for (visible) |slot| {
        const pose = switch (if (actors.foes[slot]) |*a| a.pose else continue) {
            .split_morel => |p| p,
            else => continue,
        };
        const wail = pose.wail orelse continue;
        const opacity = wail.opacity();
        if (opacity == 0 or !reachesRegion(region, .{ .center = pose.pos, .radius = wail.radius() + 0.5 })) continue;
        canvas.texCoord(wardrobe.bandOffset(wardrobe.eye_glow_band), wardrobe.own_glow);
        defer canvas.texCoord(0, 0);
        const Wail = morel.Wail;
        for (Wail.echoes) |echo| {
            var shown: [Wail.corners + 1]f32 = undefined;
            var points: [Wail.corners + 1]V = undefined;
            var sides: [Wail.corners + 1]V = undefined;
            for (&points, &sides, 0..) |*at, *side, i| {
                const corner = wail.corner(pose.pos, echo, i);
                at.* = corner.at;
                side.* = corner.out;
                shown[i] = if (corner.strength == 0) 0 else corner.strength * actors.shownAt(actors.visibility[slot], g, corner.at, area);
            }
            const front = echo.lag == 0;
            if (front) fungal_art.softRibbon(&points, &sides, 0.24, fungal_art.ink(pose.eyes, 0.46 * opacity), &shown);
            const color = if (front) wardrobe.blendHex(pose.eyes, 0xf0fff9, 0.58) else pose.eyes;
            fungal_art.softRibbon(&points, &sides, echo.width, fungal_art.ink(color, echo.strength * opacity), &shown);
        }
    }
}

fn drawShamblers(actors: *const Actors, visible: []const usize, forward: V, region: ?*const Region) void {
    const plane = facing(forward);
    for (visible) |slot| {
        const actor = if (actors.foes[slot]) |*a| a else continue;
        if (actor.pose == .fungal_shambler) pod_art.drawBloom(&actor.pose.fungal_shambler, actors.visibility[slot], plane, forward, region);
    }
}

fn drawRegalHealing(g: *const game.Game, actors: *const Actors, visible: []const usize, area: *arena.Arena, forward: V, region: ?*const Region) void {
    const frame = facing(forward);
    for (visible) |slot| {
        const shown = actors.visibility[slot];
        const foe = if (actors.foes[slot]) |*drawn| &drawn.pose else continue;
        if (foe.* != .slime) continue;
        const pose = &foe.slime;
        if (pose.crownHalo()) |halo| {
            paintHalo(halo.center, frame.x.scale(halo.width), frame.y.scale(halo.height), rgb(0x61d2ff).fade(0.42 * pose.crown_glow * shown), forward, region);
        }
        if (pose.heal_motes == 0) continue;
        for (0..slime.heal_mote_count) |i| {
            const mote = pose.healMote(i);
            const fringe = mote.opacity * pose.healMoteFringe(mote, frame.x);
            if (fringe == 0 or !reachesRegion(region, .{ .center = mote.pos, .radius = 2.2 * mote.span })) continue;
            const sight = actors.shownAt(shown, g, mote.pos, area);
            const opacity = fringe * sight;
            if (opacity == 0) continue;
            const up = frame.y.scale(mote.span);
            const side = frame.x.scale(mote.span * 0.67);
            quad(mote.pos.add(up.scale(2.05)), mote.pos.add(side.scale(1.5)), mote.pos.subtract(up.scale(1.7)), mote.pos.subtract(side.scale(1.5)), rgb(0x48c2ff).fade(0.38 * opacity));
            quad(mote.pos.add(up.scale(1.28)), mote.pos.add(side), mote.pos.subtract(up), mote.pos.subtract(side), rgb(0xd1f6ff).fade(opacity));
        }
    }
}

pub const blood_color: u24 = 0xab3533;
const dust_pigment: u24 = 0xb3a18c;

const VisibleParticle = struct {
    index: usize,
    radius: f32,
    end: ?V,
    bounds: paper.Bounds,
    color: Color,

    fn prepare(g: *const game.Game, index: usize, style: DropStyle, fade: ?*const TerrainFade, area: *arena.Arena, region: ?*const Region, dyes: *const liquids.Liquids) ?VisibleParticle {
        const p = &g.fx.particles[index];
        const age = p.life / p.max_life;
        const size = p.size * (0.60 + 0.40 * age);
        const radius = size * style.radius;
        const end: ?V = if (style.streak > 0) p.pos.subtract(p.velocity.scale(style.streak)) else null;
        const bounds = if (end) |tail| cylinderBounds(p.pos, tail, radius) else if (p.kind == .skull) skullBounds(p.pos, radius) else paper.Bounds{
            .center = p.pos,
            .radius = if (p.kind == .membrane) radius else dropletReach(radius, p.velocity),
        };
        if (!reachesRegion(region, bounds)) return null;
        const opacity = g.vision.renderOpacity(g.pos, p.pos, fade, area);
        if (opacity == 0) return null;
        var color = particleColor(dyed(style.color(p), p, area, dyes), p.visualLife(area));
        const fade_in = switch (style.fade) {
            .splash => calc.ease(1 - age, 0, 0.16),
            .brief => calc.ease(p.max_life - p.life, 0, 0.045),
            .immediate => 1,
        };
        color.a = calc.fadeByte(color.a, opacity * fade_in);
        return if (color.a == 0) null else .{ .index = index, .radius = radius, .end = end, .bounds = bounds, .color = color };
    }
};

fn skullHead(at: V, radius: f32) V {
    return at.add(v(0, 0.9 * radius, 0));
}

fn skullBounds(at: V, radius: f32) paper.Bounds {
    return .{ .center = skullHead(at, radius), .radius = 1.75 * radius };
}

const Debris = enum { bone, skull, board, blade, hoop };

fn drawDebris(debris: Debris, p: *const fx.Particle, radius: f32, color: Color) void {
    const yaw = p.seed;
    const pitch = p.tumble();
    const axis = v(@cos(yaw) * @cos(pitch), @sin(pitch), @sin(yaw) * @cos(pitch)).scale(radius);
    const side = v(-@sin(yaw), 0, @cos(yaw)).scale(radius);
    const at = p.pos.add(v(0, radius * 0.14, 0));
    const a = at.subtract(axis);
    const b = at.add(axis);
    switch (debris) {
        .bone => {
            rl.drawCylinderEx(a, b, radius * 0.1, radius * 0.12, 5, color);
            for ([_]V{ a, b }) |end| rl.drawSphereEx(end, radius * 0.17, 3, 5, color);
        },
        .skull => {
            const head = skullHead(p.pos, radius);
            rl.drawSphereEx(head, radius * 0.84, 4, 7, color);
            const lower = head.add(axis.scale(0.51)).subtract(v(0, radius * 0.41, 0));
            rl.drawCylinderEx(lower, lower.add(axis.scale(0.4)), radius * 0.54, radius * 0.4, 6, tint(color, 0.86));
            for ([_]f32{ -0.35, 0.35 }) |s| rl.drawSphereEx(head.add(axis.scale(0.72)).add(side.scale(s)), radius * 0.22, 3, 5, tint(color, 0.32));
        },
        .board => rl.drawCylinderEx(a, b, radius * 0.18, radius * 0.12, 4, color),
        .blade => {
            const hilt = at.subtract(axis.scale(0.46));
            rl.drawCylinderEx(a, hilt, radius * 0.055, radius * 0.06, 5, tint(color, 0.45));
            const guard = side.scale(0.22);
            rl.drawCylinderEx(hilt.subtract(guard), hilt.add(guard), radius * 0.055, radius * 0.055, 4, tint(color, 0.65));
            rl.drawCylinderEx(hilt, b, radius * 0.11, radius * 0.018, 4, color);
        },
        .hoop => {
            var prev = b;
            for (1..11) |i| {
                const angle = @as(f32, @floatFromInt(i)) * std.math.tau / 10;
                const next = at.add(axis.scale(@cos(angle))).add(side.scale(@sin(angle)));
                rl.drawCylinderEx(prev, next, radius * 0.08, radius * 0.08, 4, color);
                prev = next;
            }
        },
    }
}

fn drawParticles(g: *const game.Game, active: []const VisibleParticle, forward: V, region: ?*const Region) void {
    for (active) |*entry| {
        if (!reachesRegion(region, entry.bounds)) continue;
        const p = &g.fx.particles[entry.index];
        const radius = entry.radius;
        const color = entry.color;
        if (entry.end) |tail| {
            rl.drawCylinderEx(p.pos, tail, radius, 0, if (p.kind == .ichor) 6 else 3, color);
        } else if (@import("placement.zig").sameTag(Debris, p.kind)) |debris| {
            drawDebris(debris, p, radius, color);
        } else if (p.kind == .membrane or p.kind == .leaf or p.kind == .cloth) {
            const spin = (p.max_life - p.life) * 12 + p.velocity.x;
            const radial = rl.math.vector3Normalize(v(p.velocity.x, 0, p.velocity.z));
            const wing = rl.math.vector3Scale(calc.leftXZ(radial), if (p.kind == .leaf) radius * 0.48 else radius);
            const fold = paper.along(p.pos, radial, 0.46 * radius);
            const tip = v(radial.x * @cos(spin) * radius, @sin(spin) * radius, radial.z * @cos(spin) * radius);
            const top = rl.math.vector3Add(p.pos, tip);
            const bottom = rl.math.vector3Subtract(p.pos, tip);
            const left = rl.math.vector3Subtract(p.pos, wing);
            const right = rl.math.vector3Add(p.pos, wing);
            for ([_][3]V{ .{ left, top, fold }, .{ fold, top, right }, .{ left, fold, bottom } }, 0..) |face, j| {
                const ink = if (j == 1) tint(color, 0.74) else color;
                const normal = paper.triNormal(face[0], face[1], face[2]);
                if (rl.math.vector3DotProduct(normal, forward) > 0) {
                    tri(face[2], face[1], face[0], ink);
                } else tri(face[0], face[1], face[2], ink);
            }
        } else {
            const glows = p.kind == .volatile_spore;
            if (glows) texCoord(wardrobe.bandOffset(wardrobe.eye_glow_band), wardrobe.own_glow);
            defer if (glows) texCoord(0, 0);
            paintDroplet(p.pos, radius, p.velocity, p.seed, color, forward);
        }
    }
}

fn cylinderBounds(a: V, b: V, radius: f32) paper.Bounds {
    return .{ .center = rl.math.vector3Lerp(a, b, 0.5), .radius = 0.5 * rl.math.vector3Distance(a, b) + radius };
}
