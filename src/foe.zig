const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const fx = @import("fx.zig");
const melee = @import("melee.zig");
const paper = @import("paper.zig");
const foe_kind = @import("foe_kind.zig");
const time = @import("sim_time.zig");
const bloat_model = @import("bloat.zig");
const sporeling = @import("sporeling.zig");
const mimic = @import("mimic.zig");
const grab = @import("grab.zig");
const scavenger = @import("quayside_scavenger.zig");
const imp = @import("fire_imp.zig");
const warrior = @import("skeleton_warrior.zig");
const golem_model = @import("golem.zig");
const pib_model = @import("pib.zig");
const slime_model = @import("slime.zig");
const corruptor = @import("corruptor.zig");
const devourer = @import("fungal_devourer.zig");
const morel = @import("split_morel.zig");
const fungal = @import("fungal_warden.zig");
const fungal_ai = @import("fungal_warden_ai.zig");
const brawler = @import("fungal_brawler.zig");
const shambler = @import("fungal_shambler.zig");
const spitter = @import("spine_spitter.zig");
const centipede = @import("twinned_centipede.zig");
const lantern = @import("mother_lantern.zig");
const toad = @import("great_twinned_toad.zig");
const larva_model = @import("larva.zig");
const foe_ai = @import("foe_ai.zig");
const toad_ai = @import("toad_ai.zig");
const rl = @import("raylib");

const V = rl.Vector3;
const v = V.init;
const zero = calc.zero;
const tick = time.tick;
const ticksOf = time.ticksOf;
const countDown = time.countDown;
const offset = calc.offsetXZ;
const distXZ = calc.distXZ;

const hit_flash: f32 = 0.14;
const foe_flash_visible: f32 = 0.06;
const stun_resistance: f32 = 0.5;
const stun_sway_rate: f32 = 4.5;
pub const stun_time: f32 = 3.2;
pub const stun_damage: u8 = 2;
pub const pressure_time: f32 = 2.5;
pub const stun_decay: f32 = 0.3;
pub const corpse_fade: f32 = 0.35;
pub const boss_hold: f32 = 30;
// Share of its cooldown an attack still costs when it is broken off.
pub const interrupted_wait: f32 = 0.5;
pub const boss_fade: f32 = 2.5;

pub const FoeState = enum {
    idle,
    chase,
    returning,
    windup,
    recover,
    stagger,
    stunned,
    crouch,
    dash,
    fallen,

    pub fn disrupted(s: FoeState) bool {
        return switch (s) {
            .stagger, .stunned, .fallen => true,
            .idle, .chase, .returning, .windup, .recover, .crouch, .dash => false,
        };
    }

    pub fn downtime(s: FoeState) bool {
        return s == .recover or s.disrupted();
    }
};
pub const FoeKind = foe_kind.Kind;
pub const FoeFamily = foe_kind.Family;
const Behavior = foe_kind.Behavior;
pub const SwipeFamily = foe_kind.SwipeFamily;
pub const FoeSwipe = struct { family: SwipeFamily, phase: enum { windup, recover } };

pub const Zone = union(enum) {
    // The cosine of the wedge's half-angle.
    arc: f32,
    pillar,
    // The cosine of the wedge's half-angle.
    sweep: f32,
    spine,
};

pub const DamageType = enum { physical, fire, cold, lightning, chaos };

pub const Blow = struct {
    trigger: f32,
    near: f32 = 0,
    reach: f32,
    zone: Zone = .{ .arc = 0.08 },
    tell: f32,
    recover: f32,
    lunge: f32,
    damage: u16,
    damage_type: DamageType = .physical,
    chaos_percent: u8 = 0,
    cooldown: f32 = 0,
    crushing: bool = false,
    bleed: ?Bleed = null,
    burning: bool = false,
    swipe: bool = true,
    shove: ?Shove = null,
    hurt_flash: ?f32 = null,

    pub fn hit(blow: Blow, away: V) foe_ai.Hit {
        return .{
            .damage = blow.damage,
            .damage_type = blow.damage_type,
            .chaos_percent = blow.chaos_percent,
            .away = away,
            .crushing = blow.crushing,
            .afflictions = .{ .bleed = blow.bleed, .burning = blow.burning },
            .shove = blow.shove,
            .hurt_flash = blow.hurt_flash,
        };
    }
};

pub const Shove = struct { force: f32, through_guard: bool = false };

pub const GolemBlow = enum {
    whack,
    sweep,
    slam,
    punch,

    pub fn index(blow: GolemBlow) u8 {
        return blowIndex(GolemBlow, blow);
    }

    pub fn move(blow: GolemBlow) GolemMove {
        return golem_attacks.get(blow).move;
    }
};
// commit is time before tell end, leap is distance and hop is height.
const GolemMove = struct { commit: f32, leap: f32, hop: f32 };
const golem_attacks = std.EnumArray(GolemBlow, struct { move: GolemMove, blow: Blow }).init(.{
    .whack = .{
        .move = .{ .commit = 0.10, .leap = 0.25, .hop = 0.09 },
        .blow = .{ .trigger = 1.92, .reach = 2.15, .zone = .{ .arc = 0.15 }, .tell = 0.74, .recover = 0.70, .lunge = 0, .damage = 80 },
    },
    .sweep = .{
        .move = .{ .commit = 0.32, .leap = 0.55, .hop = 0.16 },
        .blow = .{ .trigger = 3.4, .reach = 4.0, .zone = .{ .sweep = 0 }, .tell = 1.33, .recover = 0.91, .lunge = 0, .damage = 120 },
    },
    .slam = .{
        .move = .{ .commit = 0.15, .leap = 0.75, .hop = 0.22 },
        .blow = .{ .trigger = 5.5, .near = 3.1, .reach = 6.15, .zone = .pillar, .tell = 1.75, .recover = 1.4, .lunge = 0, .damage = 170, .cooldown = 5, .crushing = true },
    },
    .punch = .{
        .move = .{ .commit = 0.11, .leap = 0, .hop = 0 },
        .blow = .{ .trigger = 1.75, .reach = 2.05, .zone = .{ .arc = 0.95 }, .tell = 0.16, .recover = 0.50, .lunge = 0, .damage = 80 },
    },
});

pub const golem_blows = blows: {
    var table: std.EnumArray(GolemBlow, Blow) = undefined;
    for (golem_attacks.values, &table.values) |attack, *blow| blow.* = attack.blow;
    break :blows table;
};

pub fn golemCommit(blow: GolemBlow) f32 {
    const attack = golem_attacks.get(blow);
    return 1 - attack.move.commit / attack.blow.tell;
}
pub fn golemFlight(blow: GolemBlow, progress: f32) f32 {
    const takeoff = golemCommit(blow) - 0.08;
    return calc.ramp(progress, takeoff, 1);
}

pub const spine_blow = Blow{ .trigger = 5.8, .near = 1.65, .reach = 7.8, .zone = .spine, .tell = 0.79, .recover = 1.05, .lunge = 0, .damage = 75 };
pub const spine_aim_lock: f32 = 0.73;
pub const spitter_turn_rate: f32 = 6.8;
const spitter_aggro_margin: f32 = 0.5;

pub const Dash = struct {
    min_range: f32,
    max_range: f32,
    tell: f32,
    speed: f32,
    duration: f32,
    cooldown: f32,
    skid_time: f32,
    finish: union(enum) {
        charge: struct { contact: f32, damage: u16, trip_chance: f32, fallen_time: f32 },
        follow_up: u8,
    },
};

pub const Ailment = struct { per_second: f32, duration: f32 };
pub const Poison = Ailment;
pub const Bleed = Ailment;
pub const Afflictions = struct { poison: ?Poison = null, bleed: ?Bleed = null, burning: bool = false };

pub const Gait = enum {
    walk,
    pace,
    hop,
    bound,
    float,
    anchored,
};

pub const Steer = union(enum) {
    instant,
    turn: f32,
    square_up: f32,

    pub fn rate(s: Steer) ?f32 {
        return switch (s) {
            .instant => null,
            .turn, .square_up => |r| r,
        };
    }
};

pub const Tuning = struct {
    hp: u16,
    speed: f32,
    cadence: f32,
    blows: []const Blow,
    fragments: u16,
    gait: Gait = .walk,
    steer: Steer = .instant,
    girth: f32 = arena.actor_radius,
    berth: f32 = 0,
    dash: ?Dash = null,
    poison: ?Poison = null,
    size: f32 = 1,
    spores: bool = false,
    fluid: fx.Stain.Fluid = .blood,
    wound_scale: f32 = 1,
    ladders: bool = false,
    poise: f32 = 1,
    resistance_per_stun: f32 = stun_resistance,
    stun_drain: f32 = stun_decay,
    knockback_scale: f32 = 1,
    drop_odds: ?u8 = null,
    boss: bool = false,
    keeps_corpse: bool = false,
    sleeps: bool = false,
    shield_hp: u8 = 0,
    aggro: f32 = foe_ai.aggro_range,
    leaps: bool = false,
    fire_resist_percent: f32 = 0,
    pace_rate: f32 = 4,
    // Seconds a summoned one takes to come out of the ground.
    hatch: f32 = 0,
};

pub fn blowIndex(comptime E: type, blow: E) u8 {
    return @intCast(std.enums.EnumIndexer(E).indexOf(blow));
}

pub fn blowOf(comptime E: type, index: u8) E {
    return std.enums.EnumIndexer(E).keyForIndex(index);
}

pub fn swipeFamily(kind: FoeKind, index: u8) ?SwipeFamily {
    if (!tuning(kind).blows[index].swipe) return null;
    return FoeFamily.of(kind).swipe();
}

const tunings = tunings: {
    var table: std.EnumArray(FoeKind, Tuning) = undefined;
    for (std.enums.values(FoeKind)) |kind| table.set(kind, tuningOf(kind));
    break :tunings table;
};

pub fn tuning(kind: FoeKind) *const Tuning {
    return tunings.getPtrConst(kind);
}

fn brawlerTuning(breed: brawler.Breed) Tuning {
    const frame = brawler.physique(breed);
    return .{
        .hp = 85,
        .speed = frame.speed,
        .cadence = frame.cadence(),
        .fragments = 25,
        .girth = frame.girth(),
        .berth = frame.berth(),
        .knockback_scale = 0.6,
        .fluid = .ichor,
        .gait = .pace,
        .steer = .{ .square_up = 5 },
        .hatch = brawler.rise_time,
        .blows = &brawler_blows.getPtrConst(breed).values,
    };
}

const mold_fragments = 20;
// Calling more must never pay.
pub const summoned_fragments = 2;

fn tuningOf(kind: FoeKind) Tuning {
    return switch (kind) {
        .skeleton_warrior => .{ .hp = 90, .shield_hp = warrior.shield_hp, .speed = warrior.chase_speed, .cadence = warrior.cadence(warrior.chase_speed), .girth = arena.actor_radius * warrior.size, .fragments = 42, .ladders = true, .poise = 1.45, .wound_scale = 0, .leaps = true, .gait = .pace, .pace_rate = 10, .blows = &warrior_blows.values },
        .sporeling => .{ .hp = 30, .speed = sporeling.stride.speed(), .cadence = 1, .fragments = 15, .fluid = .ichor, .aggro = sporeling.aggro, .leaps = true, .gait = .bound, .blows = &sporeling_blows.values },
        .mimic => .{ .hp = 50, .speed = mimic.hop.speed(), .cadence = 1, .girth = 0.43, .fragments = 30, .fluid = .ichor, .leaps = true, .gait = .bound, .blows = &mimic_blows.values },
        .quayside_scavenger => .{ .hp = 150, .speed = scavenger.speed, .cadence = scavenger.cadence, .girth = scavenger.girth, .berth = 0.3, .fragments = 50, .poise = 1.8, .knockback_scale = 0.4, .leaps = true, .steer = .{ .square_up = scavenger.turn_rate }, .gait = .pace, .blows = &scavenger_blows.values },
        .fire_imp => .{ .hp = 45, .speed = imp.speed, .cadence = imp.cadence, .fragments = 24, .aggro = imp.aggro, .leaps = true, .fire_resist_percent = 95, .steer = .{ .square_up = imp.turn_rate }, .gait = .pace, .blows = &imp_blows.values },
        .bloat => .{ .hp = 5, .speed = 1.55, .cadence = 5, .fragments = 25, .gait = .float, .fluid = .ichor, .blows = &.{
            .{ .trigger = 1.2, .reach = 0, .tell = 0.65, .recover = 0, .lunge = 0, .damage = 0 },
        } },
        .pib => .{ .hp = 20, .sleeps = true, .speed = 2.45, .cadence = 11, .fragments = 15, .ladders = true, .drop_odds = 4, .blows = &.{
            .{ .trigger = 1.1, .reach = 1.45, .tell = 0.5, .recover = 0.62, .lunge = 2.4, .damage = 70 },
        }, .dash = .{
            .min_range = 2.4,
            .max_range = 5.5,
            .tell = 0.42,
            .speed = 8,
            .duration = 0.55,
            .cooldown = 5,
            .skid_time = 0.5,
            .finish = .{ .charge = .{ .contact = 0.8, .damage = 90, .trip_chance = 0.45, .fallen_time = 1.8 } },
        } },
        .slime => slimy(.{ .hp = 100, .speed = 1.45, .cadence = 5.5, .fragments = mold_fragments, .blows = &.{
            .{ .trigger = 1.65, .reach = 1.95, .tell = 0.52, .recover = 0.62, .lunge = 3.6, .damage = 60 },
        }, .poison = .{ .per_second = 2.1875, .duration = 32 } }),
        .slime_half => slimy(.{ .hp = 40, .speed = 1.8, .cadence = 6.5, .fragments = mold_fragments / 2, .blows = &.{
            .{ .trigger = 1.32, .reach = 1.58, .tell = 0.42, .recover = 0.46, .lunge = 3.1, .damage = 40 },
        }, .poison = .{ .per_second = 1.875, .duration = 28 }, .size = 0.72 }),
        .slime_quarter => slimy(.{ .hp = 20, .speed = 2.15, .cadence = 7.5, .fragments = mold_fragments / 4, .blows = &.{
            .{ .trigger = 1.08, .reach = 1.28, .tell = 0.35, .recover = 0.38, .lunge = 2.65, .damage = 25 },
        }, .poison = .{ .per_second = 1.5625, .duration = 24 }, .size = 0.5 }),
        .regal_slime => slimy(.{
            .hp = 130,
            .speed = 1.55,
            .cadence = 5.1,
            .fragments = 35,
            .size = 1.35,
            .girth = 0.56,
            .poise = 1.2,
            .blows = &.{.{ .trigger = 1.8, .reach = 2.18, .tell = 0.6, .recover = 0.78, .lunge = 3.8, .damage = 70 }},
        }),
        .golem => .{ .hp = 200, .speed = golem_speed, .cadence = golem_model.cadence(golem_speed), .fragments = 65, .girth = 0.90, .fluid = .mud, .poise = 2, .knockback_scale = 0.25, .blows = &golem_blows.values, .dash = .{
            .min_range = 2.45,
            .max_range = 4.1,
            .tell = 0.42,
            .speed = 8,
            .duration = 0.30,
            .cooldown = 6,
            .skid_time = 0.35,
            .finish = .{ .follow_up = GolemBlow.punch.index() },
        } },
        .corruptor => .{
            .hp = 160,
            .keeps_corpse = true,
            .speed = 0,
            .cadence = 1,
            .girth = corruptor.girth,
            .fragments = 45,
            .gait = .anchored,
            .poise = 2,
            .knockback_scale = 0,
            .fluid = .ichor,
            .blows = &.{corruptor.pulse},
        },
        .fungal_devourer => .{
            .hp = 100,
            .speed = devourer.speed,
            .cadence = devourer.cadence,
            .girth = 0.65,
            .fragments = 45,
            .steer = .{ .square_up = 4.5 },
            .gait = .pace,
            .poise = 1.4,
            .fluid = .ichor,
            .blows = &devourer_blows.values,
        },
        .split_morel => .{
            .hp = 70,
            .speed = morel.speed,
            .cadence = morel.cadence,
            .girth = morel.girth,
            .fragments = 35,
            .aggro = morel.aggro,
            .steer = .{ .turn = 4 },
            .gait = .pace,
            .pace_rate = 8,
            .poise = 1.2,
            .knockback_scale = 0.5,
            .fluid = .ichor,
            .blows = &morel_blows.values,
        },
        .spine_spitter => .{ .hp = 55, .sleeps = true, .speed = 0.72, .cadence = 5.4, .fragments = 25, .girth = 0.67 * spitter.scale, .fluid = .goo, .aggro = spine_blow.trigger + spitter_aggro_margin, .steer = .{ .turn = spitter_turn_rate }, .gait = .pace, .blows = &.{spine_blow} },
        .twinned_centipede => .{ .hp = 200, .speed = 5.3, .cadence = 6.7, .fragments = 40, .girth = centipede.girth, .fluid = .hemolymph, .knockback_scale = 0, .blows = &Centipede.blows.values },
        .mother_lantern => .{
            .hp = 1125,
            .speed = 0,
            .cadence = 1,
            .fragments = 350,
            .girth = lantern.hole_radius,
            .fluid = .luminous,
            .wound_scale = 5,
            .poise = 4,
            .resistance_per_stun = 0.125,
            .stun_drain = 0.08,
            .knockback_scale = 0,
            .gait = .anchored,
            .boss = true,
            .keeps_corpse = true,
            .blows = &Lantern.blows.values,
        },
        .great_twinned_toad => .{
            .hp = 875,
            .speed = 3.55,
            .cadence = 1.94,
            .fragments = 250,
            .girth = 1.94 * toad.scale,
            .poise = 3,
            .knockback_scale = 0,
            .stun_drain = 0.08,
            .fluid = .toad_blood,
            .wound_scale = 2.4,
            .gait = .bound,
            .boss = true,
            .keeps_corpse = true,
            .blows = &toad_blows.values,
        },
        .fungal_warden => .{
            .hp = 950,
            .speed = 2.55,
            .cadence = 1.6,
            .fragments = 300,
            .girth = 0.42,
            .poise = 3,
            .knockback_scale = 0,
            .stun_drain = 0.08,
            .fluid = .ichor,
            .wound_scale = 2,
            .boss = true,
            .keeps_corpse = true,
            .aggro = 9,
            .blows = &fungal_blows.values,
        },
        .fungal_oaf, .fungal_ravager => brawlerTuning(brawler.Breed.of(kind).?),
        .fungal_shambler => .{
            .hp = 120,
            .speed = shambler.speed,
            .cadence = shambler.cadence,
            .fragments = 45,
            .girth = shambler.girth,
            .aggro = 7.5,
            .poise = 1.2,
            .knockback_scale = 0.7,
            .fluid = .ichor,
            .wound_scale = 0.4,
            .gait = .pace,
            .steer = .{ .square_up = 3.2 },
            .keeps_corpse = true,
            .blows = &shambler_blows.values,
        },
        .larva => .{ .hatch = larva_model.hatch_time, .hp = 20, .speed = 2.9, .cadence = 17, .fragments = 5, .girth = 0.34 * larva_model.scale, .fluid = .hemolymph, .poise = 0.8, .blows = &.{
            .{ .trigger = 1.05, .reach = 1.25, .zone = .{ .arc = 0.35 }, .tell = 0.6, .recover = 0.7, .lunge = 2.6, .damage = 55 },
        } },
    };
}

const warrior_melee_zone = Zone{ .arc = 0.16 };
pub const warrior_blows = std.EnumArray(warrior.Move, Blow).init(.{
    .cut = .{ .trigger = warrior.melee_range, .reach = 1.556 * warrior.size, .zone = warrior_melee_zone, .tell = 0.36, .recover = 0.12, .lunge = 0, .damage = 60 },
    .backhand = .{ .trigger = 0, .reach = 1.574 * warrior.size, .zone = warrior_melee_zone, .tell = 0.34, .recover = 0.54, .lunge = 0, .damage = 80 },
    .push = .{ .trigger = warrior.melee_range, .reach = 1.204 * warrior.size, .zone = warrior_melee_zone, .tell = 0.31, .recover = 0.41, .lunge = 0, .damage = 25, .cooldown = 2.6, .swipe = false, .shove = .{ .force = warrior.shove, .through_guard = true } },
    .smash = .{ .trigger = 4.85, .near = 1.25 * warrior.size, .reach = 1.639 * warrior.size, .zone = .{ .arc = 0.79 }, .tell = 0.72, .recover = 0.95, .lunge = 0, .damage = 200, .cooldown = 3.8, .shove = .{ .force = warrior.slam_shove, .through_guard = true } },
});

pub const shambler_blows = std.EnumArray(shambler.Move, Blow).init(.{
    .volley = .{ .trigger = 8, .near = 2.6, .reach = 9, .tell = shambler.Volley.tell, .recover = 1.1, .lunge = 0, .damage_type = .fire, .damage = 55, .chaos_percent = 40, .cooldown = 4.6, .swipe = false, .shove = .{ .force = 1.2 }, .hurt_flash = 0.15 },
    .flail = .{ .trigger = 1.8, .reach = 2.15, .zone = .{ .arc = 0 }, .tell = shambler.Flail.tell, .recover = 1.05, .lunge = 0, .damage = 48, .chaos_percent = 15, .shove = .{ .force = 0.9 }, .hurt_flash = 0.2 },
});

pub const sporeling_blows = std.EnumArray(sporeling.Move, Blow).init(.{
    .leap = .{ .trigger = 5.4, .reach = 0.83, .tell = sporeling.gather + sporeling.flight, .recover = sporeling.recovery, .lunge = 0, .damage = 60, .chaos_percent = 35, .cooldown = 4.6 },
    .bonk = .{ .trigger = 1.32, .reach = 1.42, .zone = .{ .arc = 0.72 }, .tell = sporeling.bonk_tell, .recover = sporeling.bonk_recovery, .lunge = 0, .damage = 40, .chaos_percent = 10, .cooldown = 1.35 },
});

pub const mimic_blows = std.EnumArray(mimic.Move, Blow).init(.{
    .reveal = .{ .trigger = 0, .reach = 0, .tell = 0.68, .recover = 0.10, .lunge = 0, .damage = 0, .swipe = false },
    .bite = .{ .trigger = 1.17, .reach = mimic.bite_length + arena.actor_radius, .tell = 0.30, .recover = 0.40, .lunge = 0, .damage = 160, .cooldown = 2.3 },
    .lash = .{ .trigger = mimic.lash_trigger, .reach = mimic.lash_length + arena.actor_radius, .tell = 0.41, .recover = 0.13, .lunge = 0, .damage = 60, .cooldown = 1.85, .shove = .{ .force = 0.7 }, .hurt_flash = 0.22 },
    .backhand = .{ .trigger = mimic.lash_trigger, .reach = mimic.lash_length + arena.actor_radius, .tell = 0.28, .recover = 0.45, .lunge = 0, .damage = 60 },
    .grab = .{ .trigger = 1.72, .reach = mimic.grab_length + arena.actor_radius, .zone = .{ .arc = 0.90 }, .tell = 0.66, .recover = 1.9, .lunge = 0, .damage = 275, .cooldown = 4.2, .crushing = true, .swipe = false },
});

pub const devourer_blows = std.EnumArray(devourer.Move, Blow).init(.{
    .inhale = .{ .trigger = 3.85, .reach = 1.75, .zone = .{ .arc = 0.72 }, .tell = 1.22, .recover = 0.88, .lunge = 0, .damage = 95, .cooldown = 4.3, .swipe = false, .shove = .{ .force = 2.4 } },
    .swallow = .{ .trigger = 2.65, .reach = 1.77, .zone = .{ .arc = 0.85 }, .tell = 0.85, .recover = 2.4, .lunge = 1.12, .damage = 170, .cooldown = 6.4, .crushing = true, .swipe = false },
});

pub const morel_blows = std.EnumArray(morel.Move, Blow).init(.{
    .screech = .{ .trigger = 3.1, .reach = morel.Wail.reach, .tell = 0.95, .recover = 1.75, .lunge = 0, .damage_type = .chaos, .damage = 75, .cooldown = 5.5, .crushing = true, .swipe = false, .shove = .{ .force = 5, .through_guard = true } },
    .sprout = .{ .trigger = 7, .reach = 2.7, .tell = 1.05, .recover = 0.65, .lunge = 0, .damage_type = .cold, .damage = 60, .chaos_percent = 55, .cooldown = 5, .swipe = false },
});

pub const scavenger_blows = blows: {
    const bill_range = 2.45;
    const sweep = Blow{ .trigger = 2.2, .reach = 2.6, .tell = 0.78, .recover = 0.72, .lunge = 0, .damage = 90, .cooldown = 4.4, .shove = .{ .force = 2.6 } };
    break :blows std.EnumArray(scavenger.Move, Blow).init(.{
        .peck = .{ .trigger = bill_range, .reach = 2.75, .tell = 0.47, .recover = 0.56, .lunge = 0, .damage = 70, .cooldown = 0.7 },
        .swipe_left = sweep,
        .swipe_right = sweep,
        .swallow = .{ .trigger = bill_range, .reach = 2.3, .zone = .{ .arc = 0.88 }, .tell = 0.98, .recover = 3.8, .lunge = 0, .damage = 80, .cooldown = 7.5, .crushing = true, .swipe = false },
    });
};

pub const imp_blows = std.EnumArray(imp.Move, Blow).init(.{
    .claw = .{ .trigger = imp.close, .reach = 1.62, .zone = .{ .arc = 0.25 }, .tell = imp.combo, .recover = 0.48, .lunge = 0, .damage = 25, .cooldown = 1.46, .shove = .{ .force = 1.65 }, .hurt_flash = 0.19 },
    .breath = .{ .near = imp.close, .trigger = imp.medium, .reach = imp.reach, .tell = imp.inhale + imp.exhale, .recover = 0.95, .lunge = 0, .damage_type = .fire, .damage = 40, .cooldown = 3.4, .swipe = false },
    .throw = .{ .near = imp.medium, .trigger = imp.far, .reach = imp.ball_range, .tell = imp.cast_time, .recover = 0.7, .lunge = 0, .damage_type = .fire, .damage = 90, .cooldown = 2.8, .burning = true, .swipe = false },
    .retreat = .{ .trigger = 2.25, .reach = 0, .tell = imp.leap, .recover = 0.23, .lunge = 0, .damage = 0, .cooldown = 5.2, .swipe = false },
});

fn slimy(t: Tuning) Tuning {
    var slime = t;
    slime.gait = .hop;
    slime.spores = true;
    slime.fluid = .goo;
    return slime;
}

pub fn toadIndex(move: toad.Move) u8 {
    return blowIndex(toad.Move, move);
}

pub const toad_blows = std.EnumArray(toad.Move, Blow).init(.{
    .lash = .{ .trigger = 4.95, .reach = toad.reach, .tell = toad.lash_time, .recover = 0.86, .lunge = 0, .damage = 120, .cooldown = 1.55 },
    .slam = .{ .trigger = 8.2, .reach = toad.slam_radius, .zone = .pillar, .tell = 1.28, .recover = 1.36, .lunge = 0, .damage = 170, .crushing = true, .cooldown = 3.25, .swipe = false },
    .second_slam = .{ .trigger = 0, .reach = 1.94, .zone = .pillar, .tell = 0.76, .recover = 1.36, .lunge = 0, .damage = 130, .crushing = true, .swipe = false },
    .slaps = .{ .trigger = 2.45, .reach = 2.55, .zone = .{ .arc = 0.76 }, .tell = 1.1, .recover = 0.76, .lunge = 0, .damage = 60, .cooldown = 2.5 },
    .topple = .{ .trigger = 3.1, .reach = 1.85, .zone = .{ .arc = 0.68 }, .tell = 0.60, .recover = 2.35, .lunge = 0, .damage = 145, .crushing = true, .cooldown = 4.8, .swipe = false },
    .flies = .{ .trigger = toad.Swarm.full_range, .reach = toad.Swarm.range, .zone = .{ .arc = 0.84 }, .tell = toad.Swarm.duration, .recover = 2, .lunge = 0, .damage = 50, .crushing = true, .cooldown = 7, .swipe = false },
});

pub const fungal_blows = std.EnumArray(fungal.Move, Blow).init(.{
    .stomp = .{ .trigger = 3.4, .reach = 1.05, .zone = .pillar, .tell = 1.05, .recover = 1.35, .lunge = 0, .damage = 165, .chaos_percent = 20, .crushing = true, .cooldown = 3.4, .swipe = false },
    .whip = .{ .trigger = 3.6, .near = 1.8, .reach = fungal.Whip.length, .tell = 0.95, .recover = 0.62, .lunge = 0, .damage = 80, .chaos_percent = 30, .cooldown = 2, .shove = .{ .force = 1.4 } },
    .slaps = .{ .trigger = 3.7, .reach = fungal.Slaps.length, .tell = fungal.Slaps.tell, .recover = 1.7, .lunge = 0, .damage = 45, .chaos_percent = 25, .cooldown = 7, .shove = .{ .force = 1.1 }, .hurt_flash = 0.2 },
    .spores = .{ .trigger = 9, .reach = 9, .tell = 1.35, .recover = 0.9, .lunge = 0, .damage_type = .cold, .damage = 70, .chaos_percent = 65, .cooldown = 5, .swipe = false },
    .summon = .{ .trigger = 9, .reach = 9, .tell = 2.4, .recover = 0.7, .lunge = 0, .damage = 0, .cooldown = 45, .swipe = false },
    .sprout = .{ .trigger = 9, .reach = @import("fungal_hazards.zig").Fungi.field, .tell = 2.6, .recover = 0.8, .lunge = 0, .damage_type = .cold, .damage = 120, .chaos_percent = 45, .cooldown = 9, .swipe = false },
    .rile = .{ .trigger = 0, .reach = 0, .tell = 2, .recover = 0.4, .lunge = 0, .damage = 0, .swipe = false },
});

pub const brawler_blows = blows: {
    var table: std.EnumArray(brawler.Breed, std.EnumArray(brawler.Move, Blow)) = undefined;
    for (std.enums.values(brawler.Breed)) |breed| table.set(breed, brawlerBlows(breed));
    break :blows table;
};

fn brawlerJab(trigger: f32, arm: f32, tell: f32, recover: f32) Blow {
    return .{ .trigger = trigger, .reach = arm, .zone = .{ .arc = 0.2 }, .tell = tell, .recover = recover, .lunge = 0, .damage = 22, .chaos_percent = 20, .shove = .{ .force = 0.4 }, .hurt_flash = 0.2 };
}

fn brawlerBlows(breed: brawler.Breed) std.EnumArray(brawler.Move, Blow) {
    const frame = brawler.physique(breed);
    const arm = frame.armReach();
    const pound = (brawler.Pound.out + brawler.Pound.reach) * frame.scale;
    const flurry: f32 = if (breed == .fungal_ravager) arm else 0;
    const heavy: f32 = if (breed == .fungal_oaf) 1 else 0;
    return .init(.{
        .hook = brawlerJab(flurry, arm, 0.52, 0.12),
        .cross = brawlerJab(0, arm, 0.32, 0.12),
        .second_hook = brawlerJab(0, arm, 0.30, 0.14),
        .second_cross = .{ .trigger = 0, .reach = arm, .zone = .{ .arc = 0.2 }, .tell = 0.46, .recover = 0.90, .lunge = 0, .damage = 34, .chaos_percent = 25, .shove = .{ .force = 1.1 } },
        .haymaker = .{ .trigger = heavy * arm, .reach = arm, .zone = .{ .arc = 0.2 }, .tell = 1.30, .recover = 1.25, .lunge = 0, .damage = 120, .chaos_percent = 15, .shove = .{ .force = 2.2 } },
        .pound = .{ .trigger = heavy * pound, .reach = pound, .zone = .pillar, .tell = 1.75, .recover = 1.75, .lunge = 0, .damage = 170, .chaos_percent = 20, .cooldown = 6, .crushing = true },
    });
}

const golem_speed: f32 = 1.6;

pub const Lantern = struct {
    const Rig = lantern.Rig;
    const Move = lantern.Move;
    const leash = foe_ai.leash_radius;
    const flash_gap: f32 = 10;
    const flash_recover = lantern.flash_recover;
    const stab_reach = lantern.stab_reach;
    fn clawBlow(damage: u16, recover: f32) Blow {
        return .{ .trigger = 2.9, .reach = lantern.claw_reach, .tell = 0.56, .recover = recover, .lunge = 0, .damage = damage };
    }

    pub const blows = blows: {
        var table = unarmed;
        for (std.enums.values(Move)) |m| table.getPtr(m).swipe = m.armed();
        break :blows table;
    };
    const unarmed = std.EnumArray(Move, Blow).init(.{
        .snap = clawBlow(125, 0.6),
        .jab = clawBlow(55, 0.7),
        .sweep = .{ .trigger = lantern.sweep_reach - 0.4, .reach = lantern.sweep_reach, .tell = 1.15, .recover = 0.9, .lunge = 0, .damage = 250 },
        .stab = .{ .trigger = stab_reach, .near = lantern.stab_near, .reach = stab_reach, .tell = 0.92, .recover = 1.5, .lunge = 0, .damage = 410, .crushing = true },
        .flash = .{ .trigger = leash, .reach = leash, .tell = 2.6, .recover = flash_recover, .lunge = 0, .damage_type = .lightning, .damage = 180, .cooldown = flash_recover + flash_gap },
        .spit = .{ .trigger = leash, .near = stab_reach, .reach = leash, .tell = 0.9, .recover = 0.8, .lunge = 0, .damage_type = .chaos, .damage = 110, .cooldown = 3.2 },
        .brood = .{ .trigger = leash, .reach = leash, .tell = 1.2, .recover = 0.6, .lunge = 0, .damage = 0, .cooldown = 16 },
        .threads = .{ .trigger = leash, .reach = leash, .tell = 1.4, .recover = 0.5, .lunge = 0, .damage = 0, .cooldown = 9 },
        .rouse = .{ .trigger = leash, .reach = leash, .tell = 1.7, .recover = 0.6, .lunge = 0, .damage = 0 },
    });
    const fury_flash_gap: f32 = 7;
    const fury_flash_tell: f32 = 1.9;
    // Just past the hero's hurt window, so both jabs can land.
    const second_jab_tell: f32 = 0.5;
    const brood_bite: u8 = 80;
    pub const Wave = foe_kind.Brood;
    pub const soft_damage = 2.5;
    pub const stuck_damage = 1.75;
    pub const span: f32 = 6;
    const low_part: f32 = 1;
    const jolt_time: f32 = 0.35;

    const Key = struct { beat: std.meta.Tag(lantern.Beat), move: ?Move = null, second: bool = false };

    rooted: V,
    tail: f32 = 1,
    claw: f32 = 1,
    mark: V,
    lay: f32 = 1.3,
    rig: Rig,
    from: Rig,
    since: f32 = 0,
    blend: f32 = 0,
    key: Key = .{ .beat = .rest },
    clock: f32,
    last: ?Move = null,
    pause: f32 = 0,
    jolt: f32 = 0,
    fury: bool = false,
    roused: bool = false,
    can_chain_flash: bool = false,
    toil: f32 = 0,
    close_time: f32 = 0,
    second: bool = false,
    brood_due: ?f32 = null,
    gait: lantern.Gait = .{},

    pub fn init(f: *const Foe) Lantern {
        const clock = f.idleClock(0);
        const rig = lantern.rest(.{ .clock = clock });
        return .{ .rooted = f.face, .mark = offset(f.pos, f.face, 3.2), .rig = rig, .from = rig, .clock = clock };
    }

    pub fn blow(m: *const Lantern, which: Move) Blow {
        var b = blows.get(which);
        if (m.fury and which == .flash) {
            b.tell = fury_flash_tell;
            b.cooldown = flash_recover + fury_flash_gap;
        }
        if (m.second and which == .jab) b.tell = second_jab_tell;
        return b;
    }

    pub fn wave(m: *const Lantern) Wave {
        return if (m.fury) Wave.fury else Wave.calm;
    }

    pub fn world(_: *const Lantern, f: *const Foe, at: V) V {
        return melee.worldPoint(f.pos, f.face, 0, at);
    }

    pub fn local(_: *const Lantern, f: *const Foe, at: V) V {
        return melee.localPoint(f.pos, f.face, at);
    }

    pub fn clawIndex(m: *const Lantern) usize {
        return lantern.sideIndex(m.claw);
    }

    fn beat(f: *const Foe) lantern.Beat {
        if (f.slain) |age| return .{ .slain = age };
        return switch (f.state) {
            .windup => .{ .windup = .{ .move = f.lanternMove(), .t = f.attackProgress() } },
            .recover => .{ .recover = .{ .move = f.lanternMove(), .t = f.recoverProgress() } },
            .stagger, .fallen => .reeling,
            .stunned => .stunned,
            .idle, .chase, .returning, .crouch, .dash => .rest,
        };
    }

    fn keyOf(m: *const Lantern, b: lantern.Beat) Key {
        return switch (b) {
            .windup => |w| .{ .beat = .windup, .move = w.move, .second = m.second },
            .recover => |w| .{ .beat = .recover, .move = w.move, .second = m.second },
            else => .{ .beat = b },
        };
    }

    pub fn interrupted(m: *const Lantern, f: *const Foe) ?Move {
        return if (m.key.beat == .windup and f.state.disrupted()) m.key.move else null;
    }

    fn posed(m: *const Lantern, f: *const Foe) Rig {
        if (f.slain != null and m.key.beat != .slain) return m.rig;
        const target = lantern.posed(.{
            .beat = beat(f),
            .tail = m.tail,
            .claw = m.claw,
            .mark = m.local(f, m.mark),
            .lay = m.lay,
            .clock = m.clock,
            .toil = m.toil,
        }, m.from);
        var r = m.from.mix(target, if (m.blend == 0) 1 else calc.ease(m.since, 0, m.blend));
        const kick = m.jolt * m.jolt;
        r.glow += 0.9 * kick;
        r.eyes += 0.8 * kick;
        r.flare += 0.5 * kick;
        for (&r.feelers) |*at| at.* = at.add(v(0.2, -0.4, -0.8).scale(m.jolt));
        r.head = r.head.add(v(0, 0.12 * kick, -0.22 * kick));
        r.tail[2].y += 0.2 * kick;
        return r;
    }

    fn blendInto(from: Key, to: Key) f32 {
        return switch (to.beat) {
            .windup => 0.2,
            .recover => if (from.beat == .windup and from.move == to.move) 0 else 0.2,
            .reeling => 0.12,
            .stunned => 0.3,
            .slain => 0,
            .rest => if (from.beat == .recover) 0 else 0.4,
        };
    }

    pub fn flinch(m: *Lantern, weak: bool) void {
        m.jolt = @max(m.jolt, @as(f32, if (weak) 1 else 0.45));
    }

    pub fn follow(m: *Lantern, f: *const Foe) void {
        time.countDownBy(&m.jolt, 1 / jolt_time);
        const key = m.keyOf(beat(f));
        if (f.slain == null) m.clock += tick;
        m.gait.advance(lantern.turnOf(f.face, m.rooted), tick);
        m.toil = calc.approach(m.toil, if (f.state == .idle) 1 else if (m.fury) 0.4 else 0, tick / 0.6, tick / 1.5);
        if (std.meta.eql(key, m.key)) {
            m.since += tick;
        } else {
            m.blend = blendInto(m.key, key);
            m.from = m.rig;
            m.since = 0;
            m.key = key;
            if (key.beat == .recover and key.move == .flash) m.tail = if (m.lay < 0) -1 else 1;
        }
        m.rig = m.posed(f);
    }

    pub fn rest(m: *Lantern, f: *Foe) void {
        f.hp = f.max_hp;
        f.wound_damage = .{};
        f.poise = .{};
        f.stun = 0;
        f.stuns = 0;
        f.recharge = @splat(0);
        f.outside_time = 0;
        f.state = .idle;
        m.last = null;
        m.close_time = 0;
        m.pause = 0;
        m.fury = false;
        m.can_chain_flash = false;
        m.brood_due = null;
    }

    const claw_samples = [_]f32{ 0.2, 0.55, 0.9 };
    const max_contacts = 1 + 1 + 2 * claw_samples.len + lantern.max_node_contacts;

    fn bodies(m: *const Lantern, f: *const Foe, out: *Contacts, mode: Contacts.Mode) void {
        const r = &m.rig;
        out.put(.{ .pos = f.pos, .radius = lantern.hole_radius, .span = .{ 0, lantern.column_height }, .mark = lantern.marks.lockPoint(f.pos) });
        if (mode == .hard) return;
        if (mode == .all) {
            out.put(partAt(f, m.world(f, r.headFrame().point(v(0, 0.45, 0.25))), 0.85, .limb, false));
            for (0..2) |side| {
                const arm = r.armCurve(side);
                for (claw_samples) |t| out.put(partAt(f, m.world(f, arm.claw(t)), 0.28, .limb, false));
            }
        }
        const nodes = r.nodes();
        for (nodes.constSlice(), 0..) |node, i| {
            if (!node.bulb and i % 2 == 0) continue;
            const at = m.world(f, node.pos);
            const solid = at.y - node.radius < f.pos.y + low_part;
            if (mode == .all or solid) out.put(partAt(f, at, node.radius, if (node.bulb) .weak else .limb, solid));
        }
    }

    fn partAt(f: *const Foe, at: V, radius: f32, part: Contact.Part, solid: bool) Contact {
        const height = at.y - f.pos.y;
        return .{ .pos = v(at.x, f.pos.y, at.z), .radius = radius, .span = .{ @max(0, height - radius), height + radius }, .mark = at, .part = part, .solid = solid };
    }
};

pub const Contact = struct {
    pub const Part = enum { body, limb, weak };
    pos: V,
    radius: f32,
    // Heights above `pos`; null keeps each weapon's own range.
    span: ?[2]f32 = null,
    mark: ?V = null,
    part: Part = .body,
    solid: bool = true,

    pub fn loose(c: Contact) bool {
        return c.part == .limb or c.part == .weak;
    }

    pub fn withinBodyAt(c: Contact, feet: f32) bool {
        const span = c.span orelse return true;
        return c.pos.y + span[0] <= feet + melee.body_span[1] and c.pos.y + span[1] >= feet + melee.body_span[0];
    }
};

pub const Contacts = struct {
    pub const Mode = enum { all, solid, hard };

    pub const Cache = struct {
        last: ?*const Foe = null,
        mode: Mode = .all,
        bodies: Contacts = undefined,

        pub fn forFoe(c: *Cache, foe: *const Foe, mode: Mode) *Contacts {
            if (c.last != foe or c.mode != mode) {
                c.bodies = foe.contactsFor(mode);
                c.last = foe;
                c.mode = mode;
            }
            c.bodies.rewind();
            return &c.bodies;
        }
    };

    plain: []const V,
    radius: f32,
    parts: std.BoundedArray(Contact, Lantern.max_contacts),
    at: usize,

    pub fn put(c: *Contacts, contact: Contact) void {
        c.parts.appendAssumeCapacity(contact);
    }

    pub fn next(c: *Contacts) ?Contact {
        defer c.at += 1;
        if (c.at < c.parts.len) return c.parts.constSlice()[c.at];
        return if (c.at < c.plain.len) .{ .pos = c.plain[c.at], .radius = c.radius } else null;
    }

    pub fn rewind(c: *Contacts) void {
        c.at = 0;
    }
};

pub const Centipede = struct {
    pub const Move = enum { bite, lunge };
    pub const blows = std.EnumArray(Move, Blow).init(.{
        .bite = .{ .trigger = 0.95, .reach = 1.18, .zone = .{ .arc = 0.45 }, .tell = 0.68, .recover = 0.28, .lunge = 0, .damage = 90, .cooldown = 0.5, .bleed = .{ .per_second = 30, .duration = 4.5 } },
        .lunge = .{ .trigger = 3.75, .near = 1.10, .reach = 1.02, .zone = .{ .arc = 0.88 }, .tell = 0.92, .recover = 0.36, .lunge = 3.1, .damage = 130, .cooldown = 1.3 },
    });

    pub const burrow_cooldown: f32 = 10;
    pub const mend_health_percent: u16 = 60;
    pub const burrow_heal: u8 = 40;
    pub const mend_limit: u8 = 2;
    pub const ambush_range: f32 = 3.6;
    pub const breach_range: f32 = 1.1;
    pub const breach_tell: f32 = 0.5;
    pub const tunnel_min: f32 = 3;
    pub const tunnel_limit: f32 = 7;
    pub const escape_delay: f32 = 1.4;
    pub const escape_underground: f32 = 0.35;
    pub const writhe_speed: f32 = 1.8;
    pub const eruption = struct {
        pub const radius: f32 = 1.9;
        pub const damage: u8 = 80;
    };

    pub fn index(blow: Move) u8 {
        return blowIndex(Move, blow);
    }

    body: centipede.Body,
    falls: [centipede.joint_count]f32 = @splat(0),
    lead: centipede.End = .front,
    arc: ?centipede.Arc = null,
    speed: f32 = 1,
    blocked: bool = false,
    obstruction: ?Obstruction = null,
    escaping: bool = false,
    resting_dive: bool = false,
    escape_landing: ?centipede.Body = null,
    burrow: centipede.Burrow = .under,
    burrow_ticks: usize = 0,
    burrow_wait: usize = 0,
    mends_left: u8 = mend_limit,
    erupting: bool = false,

    const Obstruction = struct { origin: V, ticks: usize = 0 };

    pub fn trackCrawl(c: *Centipede, goal: V, blocked: bool) void {
        if (c.burrow != .surface) return;
        const center = c.body[centipede.middle];
        if (c.obstruction) |stalled| {
            if (distXZ(stalled.origin, goal) - distXZ(center, goal) >= 3 * centipede.spacing) c.obstruction = null;
        }
        if (c.obstruction == null and blocked) c.obstruction = .{ .origin = center };
        if (c.obstruction) |*stalled| stalled.ticks += 1;
    }

    pub fn needsEscape(c: *const Centipede) bool {
        const stalled = c.obstruction orelse return false;
        return stalled.ticks >= ticksOf(escape_delay);
    }

    pub fn dive(c: *Centipede, escaping: bool) void {
        c.escaping = escaping;
        c.resting_dive = false;
        c.escape_landing = null;
        c.obstruction = null;
        if (escaping) {
            c.arc = null;
            c.blocked = false;
        }
        c.enter(.diving);
    }

    pub fn emergeAt(c: *Centipede, f: *Foe, body: centipede.Body) void {
        c.body = body;
        c.falls = @splat(0);
        c.lead = .front;
        c.escape_landing = null;
        f.pos = c.body[centipede.middle];
        f.face = c.lead.frame(&c.body).face;
    }

    pub fn burrowAge(c: *const Centipede) f32 {
        return @as(f32, @floatFromInt(c.burrow_ticks)) * tick;
    }

    pub fn sink(c: *const Centipede) f32 {
        return c.burrow.sink(c.burrowAge());
    }

    pub fn wantsToMend(c: *const Centipede, f: *const Foe) bool {
        const free = switch (f.state) {
            .chase, .recover, .stagger => true,
            .idle, .returning, .windup, .stunned, .crouch, .dash, .fallen => false,
        };
        const wounded = @as(u16, f.hp) * 100 < @as(u16, f.max_hp) * mend_health_percent;
        return free and wounded and c.burrow_wait == 0 and c.mends_left != 0;
    }

    pub fn surface(c: *Centipede) void {
        if (c.burrow == .surface) return;
        if (c.burrow != .rising) {
            const depth = c.sink();
            c.enter(.rising);
            while (c.sink() > depth) c.burrow_ticks += 1;
        }
        c.burrow_ticks += 1;
        if (c.burrow_ticks >= ticksOf(centipede.rise_time)) c.enter(.surface);
    }

    pub fn enter(c: *Centipede, burrow: centipede.Burrow) void {
        c.burrow = burrow;
        if (burrow != .diving and burrow != .under) c.resting_dive = false;
        c.burrow_ticks = 0;
        c.erupting = false;
    }

    pub fn init(f: *const Foe, area: *const arena.Arena) Centipede {
        var body = centipede.restingBody(f.pos, f.face);
        for (&body) |*joint| {
            const seated = area.grounded(joint.*);
            joint.* = area.moveWithRadius(seated, seated, centipede.girth);
        }
        return .{ .body = body };
    }

    pub fn reverse(c: *Centipede, f: *Foe) void {
        c.lead = c.lead.other();
        f.face = c.lead.frame(&c.body).face;
        c.arc = null;
    }

    pub fn move(c: *Centipede, head_next: V, area: *const arena.Arena) bool {
        var body = c.body;
        for (0..body.len) |distance| {
            const i = c.lead.index(distance);
            const from = body[i];
            const next = if (distance == 0) head_next else followChain(from, body[c.lead.index(distance - 1)]) orelse continue;
            const reached = area.moveWithRadius(from, v(next.x, from.y, next.z), centipede.girth);
            if (distXZ(reached, next) > arena.touch_eps) return false;
            body[i] = v(next.x, reached.y, next.z);
        }
        c.body = body;
        return true;
    }

    pub fn followChain(joint: V, ahead: V) ?V {
        const gap = distXZ(joint, ahead) - centipede.spacing;
        return if (gap <= 0) null else offset(joint, calc.dirXZ(joint, ahead), gap);
    }

    pub fn settle(c: *Centipede, f: *Foe, area: *const arena.Arena) void {
        for (&c.body, &c.falls) |*joint, *fall| area.settle(joint, fall, tick);
        f.pos = c.body[centipede.middle];
    }
};

pub const max_blows = count: {
    var largest: usize = 0;
    for (std.enums.values(FoeKind)) |kind| {
        const attacks = tuning(kind);
        if (attacks.dash) |dash| if (dash.finish == .follow_up) {
            const index = dash.finish.follow_up;
            if (index >= attacks.blows.len or attacks.blows[index].zone != .arc) {
                @compileError(@tagName(kind) ++ " dash follow-up must name a blow with an arc");
            }
        };
        largest = @max(largest, attacks.blows.len);
    }
    break :count largest;
};

pub const empty_slot = blk: {
    var foe = Foe.spawn(.slime_quarter, v(0, 0, -1000));
    foe.hp = 0;
    break :blk foe;
};

pub const Foe = struct {
    pos: V,
    home: V,
    outside_time: f32 = 0,
    return_left: f32 = 0,
    kind: FoeKind,
    ai: foe_kind.AI,
    wander: foe_ai.Wander = .{},
    velocity: V = zero,
    face: V = v(0, 0, 1),
    hp: u16,
    max_hp: u16,
    state: FoeState = .idle,
    timer: f32 = 0,
    flash: f32 = 0,
    stride: f32 = 0,
    splash_distance: f32 = 0,
    // 0 standing, 1 in full stride.
    pace: f32 = 0,
    idle_weight: ?f32 = null,
    sleep_weight: f32 = 0,
    // Current or last index into tuning.blows.
    blow: u8 = 0,
    shield_hp: u16 = 0,
    shield_damage: combat.DamageRemainder = .{},
    wound_damage: combat.DamageRemainder = .{},
    shield_impact: f32 = 0,
    shield_origin: V = zero,
    return_sweep: bool = false,
    dash_recovery: bool = false,
    recover_rate: f32 = 1,
    landed: bool = false,
    grab_anchor: ?V = null,
    recharge: [max_blows]f32 = @splat(0),
    dash_cooldown: f32 = 0,
    heal_charge: f32 = 0,
    heal_wait: f32 = 0,
    heal_glow: f32 = 0,
    heal_motes: f32 = 0,
    warp: slime_model.Warp = .{},
    drip_distance: f32 = 0,
    mucus_tail: ?fx.MucusPoint = null,
    spine_pitch: f32 = 0,
    flame_debt: time.Debt = .{},
    centipede_motion: ?Centipede = null,
    lantern_motion: ?Lantern = null,
    fungal_motion: ?fungal.Motion = null,
    toad_build: toad.Build = .{},
    fungal_build: fungal.Build = .{},
    brawler_build: brawler.Build = .{},
    mimic_seed: u64 = 0,
    latch_yaw: f32 = 0,
    toad_scuttle: toad.Scuttle = .{},
    lash_aim: ?toad.Aim = null,
    swarm_cut: ?toad.Swarm.Cut = null,
    pulse_cut: ?corruptor.Cut = null,
    wail_cut: ?morel.Cut = null,
    reopening: ?mimic.Reopening = null,
    quench: ?imp.Quench = null,
    slam_target: ?V = null,
    front_time: f32 = 0,
    double_slam: bool = false,
    long_lash: bool = false,
    toad_recipe: @import("generation.zig").GreatTwinnedToad = .{},
    flight_choice: f32 = 0,
    flyover: ?bloat_model.Flyover = null,
    flight: ?scavenger.Flight = null,
    leap_distance: f32 = 0,
    hop_height: f32 = 0,
    indicators: @import("ailments.zig").Indicators = .{},
    fall: f32 = 0,
    climb: ?arena.Climb = null,
    pursuit: arena.Pursuit = .{},
    poise: combat.Poise = .{},
    stun: f32 = 0,
    stun_duration_scale: f32 = 1,
    pressure: f32 = 0,
    stuns: u8 = 0,
    fitting: @import("wardrobe.zig").Fitting = .{},
    // Seconds since it was slain, while its body still shows.
    slain: ?f32 = null,
    fate: u32 = 0,
    // Seconds left climbing out of her hole.
    hatch: f32 = 0,
    // A foe slot.
    summoner: ?usize = null,

    pub fn liveEnd(slots: []const Foe) usize {
        var n = slots.len;
        while (n > 0 and slots[n - 1].hp == 0) n -= 1;
        return n;
    }

    pub fn spawn(kind: FoeKind, pos: V) Foe {
        const hp = tuning(kind).hp;
        return .{ .pos = if (tuning(kind).gait == .float) v(pos.x, pos.y + bloat_model.cruise_height, pos.z) else pos, .home = pos, .shield_hp = tuning(kind).shield_hp, .kind = kind, .ai = kind.defaultAI(), .hp = hp, .max_hp = hp };
    }

    pub fn fromSpawn(s: arena.Spawn) Foe {
        var foe = spawn(s.kind, s.pos);
        if (s.ai) |ai| foe.ai = ai;
        foe.face = arena.facingOf(s.yaw);
        foe.fitting = s.fitting;
        foe.toad_build = s.toad;
        foe.fungal_build = s.fungal;
        foe.brawler_build = s.brawler;
        foe.mimic_seed = s.mimic_seed;
        foe.latch_yaw = s.yaw;
        return foe;
    }

    pub fn initMotion(f: *Foe, area: *const arena.Arena) void {
        switch (f.kind) {
            .twinned_centipede => f.centipede_motion = .init(f, area),
            .great_twinned_toad => f.toad_recipe = area.trunkRecipes().with(f.toad_build.style).great_twinned_toad,
            .mother_lantern => f.lantern_motion = .init(f),
            inline .fungal_oaf, .fungal_ravager => |breed| f.brawler_build.recipe = @field(area.trunkRecipes().with(f.brawler_build.style), @tagName(breed)),
            .fungal_warden => {
                f.fungal_motion = .init(f);
                f.fungal_motion.?.recipe = area.trunkRecipes().with(f.fungal_build.style).fungal_warden;
            },
            .pib, .skeleton_warrior, .slime, .slime_half, .slime_quarter, .regal_slime, .bloat, .sporeling, .mimic, .fire_imp, .golem, .spine_spitter, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .larva, .fungal_shambler => {},
        }
    }

    pub fn ensureMotion(f: *Foe, area: *const arena.Arena) void {
        if (f.single()) f.initMotion(area);
    }

    pub fn single(f: *const Foe) bool {
        return if (f.kind == .twinned_centipede) f.centipede_motion == null else !f.towering();
    }

    pub fn towering(f: *const Foe) bool {
        return switch (f.kind) {
            .mother_lantern => f.lantern_motion != null,
            .fungal_warden => f.fungal_motion != null,
            else => false,
        };
    }

    pub fn flashing(f: Foe) bool {
        return f.flash > hit_flash - foe_flash_visible;
    }

    pub fn corpseHold(f: Foe) f32 {
        return switch (f.family()) {
            .pib => pib_model.slain_hold,
            .skeleton_warrior => warrior.corpse_hold,
            .golem => golem_model.crumble_hold,
            .corruptor => std.math.inf(f32),
            .split_morel => morel.corpse_hold,
            .fungal_devourer => devourer.corpse_hold,
            .spine_spitter => spitter.crumble_hold,
            .twinned_centipede => centipede.corpse_hold,
            .mother_lantern, .great_twinned_toad => boss_hold,
            .fungal_warden => fungal.corpse_hold,
            .fungal_oaf, .fungal_ravager => brawler.corpse_hold,
            .fungal_shambler => shambler.Demise.burst,
            .larva => larva_model.corpse_hold,
            .slime => slime_model.shudder_time,
            .bloat => 0,
            .sporeling => sporeling.corpse_hold,
            .mimic => mimic.corpse_hold,
            .quayside_scavenger => scavenger.corpse_hold,
            .fire_imp => imp.corpse_hold,
        };
    }

    pub fn corpseFade(f: Foe) f32 {
        return switch (f.family()) {
            .slime => slime_model.sink_time,
            .twinned_centipede => centipede.fade_time,
            .mother_lantern, .great_twinned_toad => boss_fade,
            .fungal_warden => fungal.corpse_fade,
            .fungal_shambler => shambler.Demise.scatter,
            .pib, .skeleton_warrior, .golem, .spine_spitter, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .larva, .bloat, .sporeling, .mimic, .fire_imp, .fungal_oaf, .fungal_ravager => corpse_fade,
        };
    }

    pub fn corpseLife(f: Foe) f32 {
        return f.corpseHold() + f.corpseFade();
    }

    pub fn corpseShown(f: Foe) f32 {
        if (f.hp > 0) return 1;
        const age = f.slain orelse return 0;
        const hold = f.corpseHold();
        if (age <= hold) return 1;
        return 1 - calc.ramp(age, hold, hold + f.corpseFade());
    }

    pub fn bodyShown(f: *const Foe) f32 {
        // The rim hides hatchlings until their claws emerge.
        const from: f32 = if (f.hatch > 0) 0.97 else 0.75;
        return f.corpseShown() * (1 - calc.ease(f.sink(), from, 1));
    }

    const buried_depth: f32 = 0.5;

    pub fn marksShown(f: *const Foe) f32 {
        if (f.disguised()) return 0;
        const surfaced = 1 - calc.ease(f.sink(), 0, buried_depth);
        if (f.hp > 0) return surfaced;
        const age = f.slain orelse return 0;
        return if (age < 0) 0 else surfaced * (1 - calc.ramp(age, 0, corpse_fade));
    }

    pub fn sink(f: *const Foe) f32 {
        if (f.hatch > 0) return @min(1, f.hatch / f.tune().hatch);
        return if (f.centipede_motion) |*c| c.sink() else f.warp.depth;
    }

    pub fn burrowing(f: *const Foe) bool {
        return if (f.centipede_motion) |*c| c.burrow != .surface else f.warp.active();
    }

    pub fn buried(f: *const Foe) bool {
        return f.sink() > buried_depth;
    }

    pub fn disguised(f: *const Foe) bool {
        return switch (f.behavior()) {
            .mimic => f.state == .idle and f.hp > 0,
            .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .great_twinned_toad, .sporeling, .skeleton_warrior, .fire_imp, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler => false,
        };
    }

    pub fn holdOf(f: *const Foe) ?*const grab.Hold {
        return switch (f.behavior()) {
            .mimic => &mimic.hold,
            .fungal_devourer => &devourer.hold,
            .quayside_scavenger => &scavenger.hold,
            .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .great_twinned_toad, .sporeling, .skeleton_warrior, .fire_imp, .split_morel, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler => null,
        };
    }

    pub fn gripAt(f: *Foe, at: V) void {
        f.landed = true;
        f.grab_anchor = at;
    }

    pub fn gripping(f: *const Foe) bool {
        return f.landed and f.grabLanded();
    }

    pub fn grabLanded(f: *const Foe) bool {
        return f.state == .recover and f.grab_anchor != null;
    }

    pub fn releaseGrip(f: *Foe) void {
        if (f.gripping()) f.landed = false;
    }

    pub fn occupiesSpace(f: *const Foe) bool {
        return f.hp > 0 or (f.slain != null and f.blocksHero());
    }

    pub fn blocksHero(f: *const Foe) bool {
        if (f.tune().gait != .anchored) return false;
        if (f.hp > 0) return true;
        const age = f.slain orelse return false;
        return switch (f.behavior()) {
            .mother_lantern => age < lantern.settle_time,
            .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .larva, .great_twinned_toad, .sporeling, .skeleton_warrior, .fire_imp, .mimic, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler => true,
        };
    }

    pub fn head(f: *const Foe) centipede.Head {
        return switch (f.behavior()) {
            .twinned_centipede => f.centipedeHead(),
            .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .mother_lantern, .larva, .great_twinned_toad, .sporeling, .skeleton_warrior, .fire_imp, .mimic, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler => .{ .pos = f.pos, .face = f.face },
        };
    }

    pub fn behavior(f: *const Foe) Behavior {
        return .of(f.kind);
    }

    pub fn family(f: Foe) FoeFamily {
        return .of(f.kind);
    }

    pub fn idleBlend(f: Foe) f32 {
        return f.idle_weight orelse if (f.state == .idle) 1 else 0;
    }

    pub fn idleClock(f: Foe, clock: f32) f32 {
        return clock + f.home.x * 0.79 + f.home.z * 1.23;
    }

    pub fn lifeClock(f: Foe, clock: f32) f32 {
        return f.idleClock(clock - (f.slain orelse 0));
    }

    fn settledSlain(f: *const Foe, settle_time: f32) ?f32 {
        return if (f.slain) |age| @min(age, settle_time) else null;
    }

    pub fn slimeStretch(f: Foe) f32 {
        return std.math.lerp(1.0, slime_model.rest_stretch, f.idleBlend());
    }

    pub fn marks(f: Foe) paper.Marks {
        return switch (f.family()) {
            .pib => .{
                .bar = pib_model.marks.bar - 0.3 * f.sleep_weight,
                .lock = pib_model.marks.lock - 0.15 * f.sleep_weight,
            },
            .slime => blk: {
                var mark = slime_model.marks(f.tune().size, f.kind == .regal_slime);
                const height = f.slimeStretch();
                mark.lock *= height;
                mark.bar *= if (f.kind == .regal_slime) std.math.lerp(height, 1, 0.35) else height;
                break :blk mark;
            },
            .bloat => bloat_model.marks,
            .sporeling => sporeling.marks.raised(f.hop_height),
            .mimic => mimic.marks(&f),
            .quayside_scavenger => scavenger.marks.raised(f.hop_height),
            .fire_imp => imp.marks.raised(f.hop_height),
            .skeleton_warrior => warrior.marks.raised(f.hop_height),
            .golem => golem_model.marks,
            .corruptor => corruptor.marks,
            .split_morel => morel.marks,
            .fungal_devourer => devourer.marks,
            .fungal_warden => fungal.marks.scaled(f.fungal_build.size),
            .fungal_oaf, .fungal_ravager => brawler.frameOf(&f).marks(),
            .fungal_shambler => shambler.marks,
            .spine_spitter => spitter.marks,
            .twinned_centipede => centipede.marks,
            .mother_lantern => lantern.marks,
            .larva => larva_model.marks,
            .great_twinned_toad => blk: {
                const a = f.toadAction();
                const size = f.toad_build.size;
                const center = 2.31 * toad.scale * a.squat;
                break :blk .{ .bar = size * (2 * center + a.bounce), .lock = size * (center + a.bounce) };
            },
        };
    }

    pub fn contactsNear(f: *const Foe, from: V, to: V, padding: f32) bool {
        if (f.fungal_motion != null) return arena.segmentNear(from, to, f.pos.x, f.pos.z, fungal.span * f.fungal_build.size + padding, fungal.span * f.fungal_build.size + padding);
        const m = if (f.lantern_motion) |*motion| motion else {
            const roundoff = 0.001;
            const radius = f.girth() + f.meleePadding() + padding + roundoff;
            const c = if (f.centipede_motion) |*c| c else return arena.segmentNear(from, to, f.pos.x, f.pos.z, radius, radius);
            var lo = c.body[0];
            var hi = lo;
            for (c.body[1..]) |joint| {
                lo = lo.min(joint);
                hi = hi.max(joint);
            }
            return arena.segmentNear(from, to, (lo.x + hi.x) / 2, (lo.z + hi.z) / 2, (hi.x - lo.x) / 2 + radius, (hi.z - lo.z) / 2 + radius);
        };
        const span = Lantern.span + padding;
        if (arena.segmentNear(from, to, f.pos.x, f.pos.z, span, span)) return true;
        const reach = m.rig.contactReach() + padding;
        return arena.segmentNear(from, to, f.pos.x, f.pos.z, reach, reach);
    }

    pub fn contacts(f: *const Foe) Contacts {
        return f.contactsFor(.all);
    }

    pub fn bodySpan(f: *const Foe, body: Contact) [2]f32 {
        return body.span orelse {
            const m = f.marks();
            return .{ @max(0, m.bottom()), m.bar };
        };
    }

    fn meleePadding(f: *const Foe) f32 {
        return switch (f.behavior()) {
            .great_twinned_toad => 0.45 * f.toad_build.size,
            .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .sporeling, .skeleton_warrior, .fire_imp, .mimic, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler => 0,
        };
    }

    pub fn meleeContacts(f: *const Foe) Contacts {
        var bodies = f.contacts();
        bodies.radius += f.meleePadding();
        return bodies;
    }

    pub fn contactsFor(f: *const Foe, mode: Contacts.Mode) Contacts {
        return f.collectContacts(mode, f.buried() or (mode == .all and f.disguised()));
    }

    pub fn placementContacts(f: *const Foe) Contacts {
        return f.collectContacts(.all, false);
    }

    fn collectContacts(f: *const Foe, mode: Contacts.Mode, hidden: bool) Contacts {
        var out: Contacts = undefined;
        out.parts.len = 0;
        out.at = 0;
        out.radius = f.girth();
        out.plain = if (hidden or f.towering()) &.{} else if (f.centipede_motion) |*c| &c.body else (&f.pos)[0..1];
        if (!hidden and f.tune().leaps) {
            out.plain = &.{};
            out.put(.{ .pos = f.pos, .radius = out.radius, .span = .{ f.hop_height, f.marks().bar } });
        }
        if (f.lantern_motion) |*m| m.bodies(f, &out, mode);
        if (f.fungal_motion != null) fungal_ai.bodies(f, &out, mode);
        return out;
    }

    pub fn girth(f: *const Foe) f32 {
        return f.tune().girth * (f.girthScale() orelse 1);
    }

    pub fn girthScale(f: *const Foe) ?f32 {
        return switch (f.behavior()) {
            .great_twinned_toad => f.toad_build.size,
            .fungal_warden => f.fungal_build.size,
            .mimic => mimic.size(f),
            .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .sporeling, .skeleton_warrior, .fire_imp, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_oaf, .fungal_ravager, .fungal_shambler => null,
        };
    }

    pub fn ownBody(f: *const Foe) Contact {
        return .{ .pos = f.pos, .radius = f.girth() };
    }

    pub fn weakness(f: *const Foe) f32 {
        if (f.lantern_motion == null) return 1;
        if (f.hp == 0) return 1;
        if (f.state == .stunned) return Lantern.stuck_damage;
        if (f.state != .recover) return 1;
        const t = f.recoverProgress();
        const open = lantern.timings.get(f.lanternMove()).opening orelse return 1;
        if (t < open.from or t >= open.until) return 1;
        return if (open.stuck) Lantern.stuck_damage else Lantern.soft_damage;
    }

    pub fn aimPoint(f: *const Foe, tail: bool) V {
        if (tail) if (f.lantern_motion) |*m| return m.world(f, m.rig.lantern());
        return f.marks().lockPoint(f.pos);
    }

    pub fn centipedeHead(f: *const Foe) centipede.Head {
        if (f.centipede_motion) |*c| return c.lead.frame(&c.body);
        const body = centipede.restingBody(f.pos, f.face);
        return centipede.End.front.frame(&body);
    }

    pub fn centipedePose(f: *const Foe) centipede.Pose {
        const motion = if (f.centipede_motion) |*c| c else null;
        const emerge: ?f32 = if (motion) |c| (if (c.erupting) calc.ramp(@as(f32, @floatFromInt(c.burrow_ticks)), 0, @floatFromInt(ticksOf(centipede.rise_time))) else null) else null;
        const corpse_sink = calc.ease(f.slain orelse 0, centipede.corpse_hold, centipede.corpse_hold + f.corpseFade());
        return .{
            .pos = f.pos,
            .face = f.face,
            .body = if (motion) |c| c.body else null,
            .lead = if (motion) |c| c.lead else .front,
            .stride = f.stride,
            .pace = f.pace,
            .snap = f.strike(),
            .charging = f.attack().lunge > 0,
            .slain = f.slain orelse 0,
            .fate = f.fate,
            .fitting = f.fitting,
            .sink = if (emerge != null) corpse_sink else @max(f.sink(), corpse_sink),
            .dig_time = if (motion != null and motion.?.burrow == .diving and f.slain == null) motion.?.burrowAge() else 0,
            .split = f.slain != null,
            .emerge = emerge,
        };
    }

    pub fn lanternPose(f: *const Foe) lantern.Pose {
        const m = f.lantern_motion orelse Lantern.init(f);
        return .{
            .pos = f.pos,
            .face = f.face,
            .rooted = m.rooted,
            .rig = m.posed(f),
            .clock = m.clock,
            .slain = f.settledSlain(lantern.settle_time),
            .fate = f.fate,
            .fitting = f.fitting,
            .gait = m.gait,
        };
    }

    pub fn larvaPose(f: *const Foe, clock: f32) larva_model.Pose {
        return .{
            .pos = f.pos,
            .face = f.face,
            .fitting = f.fitting,
            .seed = @truncate(std.hash.Wyhash.hash(0, std.mem.asBytes(&f.home)) % 1024),
            .stride = f.stride,
            .pace = f.pace,
            .idle = f.idleBlend(),
            .clock = f.idleClock(clock - std.math.clamp(f.slain orelse 0, 0, larva_model.settle_time)),
            .shot = f.strike(),
            .reel = if (f.state.disrupted()) 1 else 0,
            .sway = if (f.state == .stunned) f.stunSway() else 0,
            .slain = f.slain,
            .fate = f.fate,
            .hatch = 1 - f.sink(),
        };
    }

    pub fn toadMove(f: *const Foe) toad.Move {
        return f.currentMove(toad.Move);
    }

    pub fn ageCuts(f: *Foe, dt: f32) void {
        ageCut(&f.swarm_cut, toad.Swarm.vanish, dt);
        ageCut(&f.pulse_cut, corruptor.Cut.vanish, dt);
        ageCut(&f.wail_cut, morel.Cut.vanish, dt);
        ageCut(&f.reopening, mimic.Reopening.time, dt);
        ageCut(&f.quench, imp.Quench.vanish, dt);
    }

    fn ageCut(slot: anytype, lasts: f32, dt: f32) void {
        const cut = if (slot.*) |*cut| cut else return;
        cut.age += dt;
        if (cut.age >= lasts) slot.* = null;
    }

    pub fn atHalfHealth(f: *const Foe) bool {
        return @as(u32, f.hp) * 2 <= f.max_hp;
    }

    pub fn diving(f: *const Foe) bool {
        if (f.hp == 0) return false;
        return switch (f.behavior()) {
            .skeleton_warrior, .fire_imp => f.hop_height > 0,
            .sporeling => sporeling.airborne(f),
            .quayside_scavenger => scavenger.airborne(f),
            .great_twinned_toad => toad_ai.airborne(f),
            .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .mimic, .split_morel, .fungal_devourer, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler => false,
        };
    }

    pub fn landing(f: *const Foe) bool {
        if (scavenger.touchingDown(f)) return true;
        if (f.state != .recover) return false;
        return switch (f.behavior()) {
            .skeleton_warrior => warrior.touchingDown(f),
            .sporeling => sporeling.touchingDown(f),
            .great_twinned_toad => toad_ai.touchingDown(f),
            .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .fire_imp, .mimic, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler => false,
        };
    }

    pub fn toadProgress(f: *const Foe, t: f32) f32 {
        return if (f.long_lash) t * ((toad.lash_time + toad.lash_hold) / toad.lash_time) else t;
    }

    fn toadAction(f: *const Foe) toad.Action {
        var held: toad.Action = switch (f.state) {
            .idle => .{ .idle = f.idleBlend() },
            .windup => .attack(f.toadMove(), f.toadProgress(f.attackProgress()), 0),
            .recover => .attack(f.toadMove(), 1, f.recoverProgress()),
            .stunned, .stagger => .{ .squat = 0.69, .lean = 0.3 },
            .chase, .returning => .hop(f.stride),
            .crouch, .dash, .fallen => .{},
        };
        f.toad_scuttle.apply(&held);
        return if (f.slain) |age| held.slain(age, f.fate) else held;
    }

    pub fn toadPose(f: *const Foe, preview: bool) toad.Pose {
        var action = f.toadAction();
        if (f.flash > 0 and f.slain == null and !(f.state == .windup and f.toadMove() == .lash)) {
            const t = 1 - f.flashLevel();
            const recoil = calc.window(t, 0, 0.15, 0.2, 0.56) - 0.42 * calc.window(t, 0.5, 0.72, 0.75, 1);
            action.squat *= 1 - 0.14 * recoil;
            action.nod += 0.18 * recoil;
        }
        return .{ .pos = f.pos, .face = f.face, .recipe = f.toad_recipe, .build = f.toad_build, .aim = f.lash_aim, .fitting = f.fitting, .action = if (preview) null else action };
    }

    pub fn swipe(f: *const Foe) ?FoeSwipe {
        if (f.hp == 0) return null;
        const phase: @FieldType(FoeSwipe, "phase") = switch (f.state) {
            .windup => .windup,
            .recover => if (f.dash_recovery) return null else .recover,
            else => return null,
        };
        return .{ .family = swipeFamily(f.kind, f.blow) orelse return null, .phase = phase };
    }

    pub fn flashLevel(f: Foe) f32 {
        return calc.ramp(f.flash, 0, hit_flash);
    }

    pub fn wince(f: Foe) f32 {
        return if (f.state.disrupted()) 1 else f.flashLevel();
    }

    pub fn hop(f: Foe) f32 {
        return @max(0, @sin(f.stride));
    }

    pub fn hopDrive(f: Foe) f32 {
        return 1.7 * f.hop() + 0.12;
    }

    pub fn tune(f: Foe) *const Tuning {
        return tuning(f.kind);
    }

    pub fn strideOver(f: *const Foe, traveled: f32, speed_scale: f32) f32 {
        const t = f.tune();
        return t.cadence * (if (t.gait == .pace) traveled / t.speed else speed_scale * tick);
    }

    pub fn attack(f: Foe) Blow {
        if (f.lantern_motion) |*m| return m.blow(f.lanternMove());
        var blow = f.tune().blows[f.blow];
        if (f.fungal_motion) |*m| blow.recover = fungal.Chain.recovery(blow.recover, m.strain);
        if (f.double_slam) blow.recover = 0.18;
        if (f.long_lash) blow.tell += toad.lash_hold;
        if (f.kind == .larva and f.summoner != null) blow.damage = Lantern.brood_bite;
        return blow;
    }

    pub fn hitOf(f: *const Foe, blow: Blow, away: V) foe_ai.Hit {
        var hit = blow.hit(away);
        hit.afflictions.poison = f.tune().poison;
        return hit;
    }

    pub fn lanternMove(f: *const Foe) lantern.Move {
        return f.currentMove(lantern.Move);
    }

    pub fn currentMove(f: *const Foe, comptime Move: type) Move {
        return blowOf(Move, f.blow);
    }

    pub fn using(f: *const Foe, comptime Move: type, m: Move) bool {
        return f.blow == blowIndex(Move, m);
    }

    pub fn blowFor(f: *const Foe, comptime Move: type, m: Move) Blow {
        return f.tune().blows[blowIndex(Move, m)];
    }

    pub fn cutShort(f: *Foe, index: usize, cooldown: f32) void {
        f.recharge[index] = @max(f.recharge[index], interrupted_wait * cooldown);
    }

    pub fn wait(f: anytype, comptime Move: type, move: Move) @TypeOf(&f.recharge[0]) {
        return &f.recharge[blowIndex(Move, move)];
    }

    pub fn ready(f: *const Foe, comptime Move: type, move: Move) bool {
        return f.wait(Move, move).* == 0;
    }

    pub fn windUpMove(f: *Foe, comptime Move: type, move: Move) void {
        f.windUp(blowIndex(Move, move));
    }

    pub fn golemBlow(f: Foe) ?GolemBlow {
        return if (f.family() == .golem) blowOf(GolemBlow, f.blow) else null;
    }

    pub fn stunThreshold(f: Foe) f32 {
        const t = f.tune();
        return t.poise * (1 + t.resistance_per_stun * @as(f32, @floatFromInt(f.stuns)));
    }

    pub fn stunLevel(f: Foe) f32 {
        return calc.ramp(f.stun, 0, f.stunThreshold());
    }

    pub fn stunDuration(f: *const Foe, fraction: f32) f32 {
        return fraction * stun_time * f.stun_duration_scale;
    }

    // Tie sway to the stun bar so drift cannot change it.
    pub fn stunSway(f: Foe) f32 {
        return @sin(f.stunDuration(f.stunLevel()) * stun_sway_rate);
    }

    pub fn daze(f: *Foe, amount: f32) void {
        f.dazeFor(amount, 1);
    }

    pub fn dazeFor(f: *Foe, amount: f32, duration_scale: f32) void {
        if (f.state == .stunned) return;
        f.pressure = pressure_time;
        f.stun = @min(f.stunThreshold(), f.stun + amount);
        if (f.stun < f.stunThreshold()) return;
        f.poise = .{};
        f.interrupt(.stunned);
        f.stun_duration_scale = duration_scale;
    }

    pub fn staggerFromHit(f: *Foe, damage: u16) void {
        if (f.flight) |flight| {
            if (damage > 0 and flight.gathering()) f.flight = null;
        }
        if (f.hp == 0 or f.state == .stunned or f.state == .fallen) return;
        if (!combat.breaksPoise(&f.poise, damage, f.max_hp)) return;
        const reeling = f.reelTime(combat.stagger_time);
        f.releaseGrip();
        if (f.state != .recover) f.stagger();
        f.drawOut(reeling);
    }

    pub fn stagger(f: *Foe) void {
        if (f.state == .idle and f.ai == .idle_neutral) f.return_left = foe_ai.return_timeout;
        f.interrupt(.stagger);
    }

    fn interrupt(f: *Foe, state: FoeState) void {
        switch (f.behavior()) {
            .great_twinned_toad => toad_ai.breakOff(f),
            .corruptor => corruptor.breakOff(f),
            .split_morel => morel.breakOff(f),
            .mimic => mimic.reopen(f),
            .fire_imp => imp.breakOff(f),
            .fungal_warden, .fungal_shambler, .fungal_devourer => if (f.state == .windup) f.cutShort(f.blow, f.attack().cooldown),
            .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .quayside_scavenger, .larva, .sporeling, .skeleton_warrior, .fungal_oaf, .fungal_ravager => {},
        }
        if (f.state == .idle) if (f.lantern_motion) |*m| {
            m.roused = true;
        };
        f.state = state;
        f.climb = null;
    }

    pub fn heal(f: *Foe, amount: u16) void {
        f.hp = @min(f.max_hp, f.hp +| amount);
        if (f.hp == f.max_hp) f.wound_damage = .{};
    }

    pub fn resisted(f: *const Foe, element: ?arena.Element, damage: f64) f64 {
        const percent = switch (element orelse return damage) {
            .fire => f.tune().fire_resist_percent,
            .frost => 0,
        };
        return damage * (1 - percent / 100);
    }

    pub fn woundFrom(f: *Foe, element: ?arena.Element, damage: f64) u16 {
        const before = f.hp;
        f.wound(f.resisted(element, damage));
        return before - f.hp;
    }

    pub fn wound(f: *Foe, damage: f64) void {
        const prior = f.hp;
        f.hp -|= f.wound_damage.take(if (f.state == .stunned) damage * stun_damage else damage);
        if (f.hp > 0 and f.hp < prior) @import("sound_bank.zig").foe(f.kind, .hurt, f.pos);
        if (f.hp == 0) f.wound_damage = .{};
        f.flash = hit_flash;
        f.heal_charge = 0;
    }

    pub fn reel(f: *Foe, duration: f32) void {
        f.drawOut(f.reelTime(duration));
    }

    fn drawOut(f: *Foe, left: f32) void {
        if (f.state == .recover and left > 0) f.recover_rate *= f.timer / left;
        f.timer = left;
    }

    fn reelTime(f: *const Foe, duration: f32) f32 {
        return if (f.state.downtime()) @max(f.timer, duration) else duration;
    }

    pub fn settleStun(f: *Foe) void {
        countDown(&f.pressure);
        if (f.state == .stunned) {
            f.stun -= f.stunThreshold() / f.stunDuration(1) * tick;
            if (f.stun > 0) return;
            f.stun = 0;
            f.stuns +|= 1;
            f.state = .chase;
        } else if (f.pressure == 0 and f.stun > 0) {
            f.stun = @max(0, f.stun - f.tune().stun_drain * f.stunThreshold() * tick);
        }
    }

    pub fn headHome(f: *Foe) void {
        f.state = .returning;
        f.return_left = foe_ai.return_timeout;
        f.pursuit = .{};
        f.flyover = null;
        f.heal_charge = 0;
    }

    pub fn restartPursuit(f: *Foe, state: FoeState) void {
        f.state = state;
        if (f.disguised()) f.face = arena.facingOf(f.latch_yaw);
        f.wander.goal = null;
        f.pursuit = .{};
        f.outside_time = 0;
        f.return_left = 0;
    }

    pub fn provoke(f: *Foe) void {
        const settled = f.state == .idle or f.state == .returning;
        if (!settled and f.return_left == 0) return;
        switch (f.behavior()) {
            .mimic => mimic.reopen(f),
            .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .great_twinned_toad, .sporeling, .skeleton_warrior, .fire_imp, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler => {},
        }
        f.restartPursuit(if (settled) .chase else f.state);
        if (f.centipede_motion) |*c| {
            if (settled and c.resting_dive) c.surface();
        }
    }

    pub fn windUp(f: *Foe, blow: u8) void {
        f.flame_debt = .{};
        switch (f.behavior()) {
            .great_twinned_toad => toad_ai.gather(f, blow),
            .fungal_warden => fungal_ai.gather(f, blow),
            .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .sporeling, .skeleton_warrior, .fire_imp, .mimic, .split_morel, .fungal_devourer, .quayside_scavenger, .corruptor, .fungal_oaf, .fungal_ravager, .fungal_shambler => {},
        }
        f.return_sweep = false;
        f.dash_recovery = false;
        f.landed = false;
        f.grab_anchor = null;
        f.blow = blow;
        @import("sound_bank.zig").foe(f.kind, .attack, f.pos);
        f.state = .windup;
        f.timer = f.attack().tell;
    }

    pub fn finishWindupIfDone(f: *Foe) void {
        if (f.state != .windup or f.timer <= 0) f.finishWindup();
    }

    pub fn finishWindup(f: *Foe) void {
        const blow = f.attack();
        f.recharge[f.blow] = blow.cooldown;
        if (f.state != .windup) return;
        f.state = .recover;
        f.timer = blow.recover;
        f.recover_rate = 1;
    }

    pub fn recoverIn(f: *Foe, seconds: f32) void {
        f.recover_rate = f.attack().recover / seconds;
        f.timer = seconds;
    }

    pub fn attackProgress(f: Foe) f32 {
        return f.attackProgressAt(f.timer);
    }

    pub fn attackProgressAt(f: *const Foe, timer: f32) f32 {
        return switch (f.state) {
            .windup => 1 - calc.ramp(timer, 0, f.attack().tell),
            .crouch => 1 - calc.ramp(timer, 0, f.tune().dash.?.tell),
            .recover, .dash => 1,
            .idle, .chase, .returning, .stagger, .stunned, .fallen => 0,
        };
    }

    pub fn setWindupProgress(f: *Foe, progress: f32) void {
        f.timer = (1 - progress) * f.attack().tell;
    }

    pub fn dripDue(f: *Foe, traveled: f32) bool {
        if (traveled == 0) return false;
        f.drip_distance -= traveled;
        return f.drip_distance <= 0;
    }

    pub fn recoverProgress(f: Foe) f32 {
        return 1 - calc.ramp(f.timer * f.recover_rate, 0, f.attack().recover);
    }

    pub fn turnTo(f: *Foe, target: V, rate: f32) void {
        f.face = calc.turnToward(f.face, calc.faceToward(f.pos, target, f.face), rate * tick);
    }

    pub fn attackElapsed(f: Foe) f32 {
        const blow = f.attack();
        return f.attackProgress() * blow.tell + if (f.state == .recover) blow.recover * f.recoverProgress() else 0;
    }

    pub fn spitterPose(f: Foe, clock: f32) spitter.Pose {
        return .{
            .pos = f.pos,
            .face = f.face,
            .fitting = f.fitting,
            .stride = f.stride,
            .pace = f.pace,
            .clock = if (f.slain) |age| (if (age < spitter.settle_time) clock else 0) else clock,
            .retract = f.idleBlend(),
            .sleep = f.sleep_weight,
            .pitch = f.spine_pitch,
            .shot = f.strike(),
            .slain = f.settledSlain(spitter.settle_time),
            .fate = f.fate,
        };
    }

    fn strike(f: Foe) paper.Strike {
        return switch (f.state) {
            .windup => .{ .windup = f.attackProgress() },
            .recover => .{ .recover = f.recoverProgress() },
            .idle, .chase, .returning, .stagger, .stunned, .fallen, .crouch, .dash => .idle,
        };
    }

    pub fn setRecoverProgress(f: *Foe, progress: f32) void {
        f.timer = (1 - progress) * f.attack().recover;
        f.recover_rate = 1;
    }

    // 0 standing, 1 flat on the ground.
    pub fn fallProgress(f: Foe) f32 {
        if (f.state != .fallen) return 0;
        const total = f.tune().dash.?.finish.charge.fallen_time;
        return @min(calc.ease(total - f.timer, 0, 0.22), calc.ease(f.timer, 0, 0.4));
    }
};
