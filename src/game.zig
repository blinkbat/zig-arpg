const std = @import("std");
const bow = @import("bow.zig");
const rl = @import("raylib");
const fx = @import("fx.zig");
const arena = @import("arena.zig");
const foe_kind = @import("foe_kind.zig");
const foe_model = @import("foe.zig");
const foe_ai = @import("foe_ai.zig");
const projectiles = @import("projectile.zig");
const combat = @import("combat.zig");
const sim_time = @import("sim_time.zig");
const calc = @import("calc.zig");
const melee = @import("melee.zig");
const paper = @import("paper.zig");
const hero_motion = @import("hero_motion.zig");
const bloat_model = @import("bloat.zig");
const golem_model = @import("golem.zig");
const slime_model = @import("slime.zig");
const spitter = @import("spine_spitter.zig");
const centipede = @import("twinned_centipede.zig");
const world_file = @import("world.zig");
pub const progression = @import("progression.zig");

pub const V = rl.Vector3;
pub const v = V.init;
pub const zero = v(0, 0, 0);
const ticks_per_second = sim_time.ticks_per_second;
pub const tick = sim_time.tick;
const countDown = sim_time.countDown;
pub const ticksOf = sim_time.ticksOf;

pub const attack_time: f32 = 0.36;
pub const heavy_time: f32 = 0.66;
pub const trail_fraction: f32 = 0.095;
const trail_ticks = blk: {
    var longest: f32 = 0;
    for (std.enums.values(Weapon)) |item| {
        for ([_]Action{ .swing, .heavy }) |action| longest = @max(longest, strikeWeight(item, action).?.time);
    }
    break :blk ticksOf(longest * trail_fraction);
};
pub const roll_time: f32 = 0.46;
const roll_radius: f32 = arena.actor_radius * 0.5;
pub const stagger_time: f32 = 0.46;
const fall_time: f32 = 3.6;
const death_hold: f32 = 0.85;
const roll_recovery_start: f32 = 0.68;
const max_hp = 100;
const max_stamina = 125;
const base_mana = 40;
// Stamina per second: spent running at full speed, and regained after the recovery delay, unguarded or guarding.
const run_cost: f32 = 14;
const stamina_regen: f32 = 42;
const guard_regen: f32 = 10;

pub const Stats = struct {
    const starting = 10;

    vitality: u8 = starting,
    endurance: u8 = starting,
    strength: u8 = starting,
    dexterity: u8 = starting,
    intelligence: u8 = starting,
    luck: u8 = starting,

    pub fn fromTree(tree: progression.Tree) Stats {
        var stats = Stats{};
        inline for (comptime std.enums.values(progression.Attribute)) |attr| {
            @field(stats, @tagName(attr)) += tree.bonus(attr);
        }
        return stats;
    }

    pub fn maxHp(s: Stats) u16 {
        return max_hp + 5 * @as(u16, s.vitality) - 5 * starting;
    }

    pub fn maxStamina(s: Stats) f32 {
        return max_stamina + 5 * (@as(f32, @floatFromInt(s.endurance)) - starting);
    }

    fn staminaRegen(s: Stats, guarding: bool) f32 {
        const base = if (guarding) guard_regen else stamina_regen;
        return base * (1 + (@as(f32, @floatFromInt(s.endurance)) - starting) * 0.02);
    }

    pub fn maxMana(s: Stats) f32 {
        return base_mana + 3 * (@as(f32, @floatFromInt(s.intelligence)) - starting);
    }

    fn manaRegen(s: Stats) f32 {
        return 1.8 + 0.20 * (@as(f32, @floatFromInt(s.intelligence)) - starting);
    }

    fn weaponDamage(s: Stats, weapon: Weapon, base: u8) u8 {
        const stat = switch (weapon.scaling().?) {
            inline else => |attribute| @field(s, @tagName(attribute)),
        };
        const scaled = @as(u32, base) * (starting + @as(u32, stat));
        return @intCast(@min(255, (scaled + starting) / (2 * starting)));
    }

    fn rollsDrop(s: Stats, odds: u8, random: std.Random) bool {
        return random.uintLessThan(u16, @as(u16, odds) * (2 * starting)) < starting + @as(u16, s.luck);
    }
};
pub const stamina_flash_time: f32 = 0.24;
pub const torso_y = combat.torso_y;
pub const focus_y: f32 = 0.9;
pub const view_offset = v(0, 17.05, 15.35);
pub const view_height: f32 = 12.32;
pub const view_width: f32 = 14.036;

pub fn playCamera(target: V, fovy: f32) rl.Camera3D {
    return .{ .position = rl.math.vector3Add(target, view_offset), .target = target, .up = v(0, 1, 0), .projection = .orthographic, .fovy = fovy };
}

pub fn playViewHeight(aspect: f32) f32 {
    return @max(view_height, view_width / aspect);
}
const starting_life_flasks: u8 = 2;
const starting_mana_flasks: u8 = 1;
pub const Flask = enum { life, mana };
pub const drink_time: f32 = 0.46;
const roll_cost: f32 = 20;
const block_cost: f32 = 20;
const parry_refund: f32 = 12;
const sprint_rest: f32 = 0.55;
const block_rest: f32 = 0.6;
const feedback_hold: f32 = 0.38;
const max_firebolts = 12;
const refused_kick = Jolt{ .shake = 0, .low = 0, .high = 0.08 };
const sprint_recovery: f32 = 16;
const flask_heal: u8 = 55;
const flask_mana_fraction: f32 = 0.5;
pub const roll_turn_start: f32 = 0.65;
pub const roll_exit_end: f32 = 0.96;
const aggro_range = foe_ai.aggro_range;
const leash_radius = foe_ai.leash_radius;
const leash_grace = foe_ai.leash_grace;
const return_timeout = foe_ai.return_timeout;
const foe_spacing: f32 = 0.82;

fn foeSpacing(girth: f32, other_girth: f32) f32 {
    return foe_spacing + girth + other_girth - 2 * arena.actor_radius;
}
const quake_reach: f32 = 12;
const shake_decay: f32 = 4.2;
const quake_during: f32 = 0.20;
const hurt_flash: f32 = 0.45;
const dodge_tip_range: f32 = 2.5;
const damage_tip_delay = ticksOf(0.5);
pub const corpse_fade = foe_model.corpse_fade;
const hero_flash_visible: f32 = 0.19;
const queue_window: f32 = 0.15;
const chain_window: f32 = 0.25;
// How fast a foe falls into or out of its stride, per second.
const pace_rate: f32 = 4;
const parry_duration: f32 = 0.40;
pub const parry_open: f32 = 0.05 / parry_duration;
pub const parry_close: f32 = parry_open + 0.145 / parry_duration;
const parry_reel: f32 = 1.16;
// Stun is measured in parries: a foe of unit poise is stunned by one.
const parry_stun: f32 = 1;
const pib_trip_stun = foe_ai.pib_trip_stun;
const stun_time = foe_model.stun_time;
const stun_damage = foe_model.stun_damage;
const pressure_time = foe_model.pressure_time;
const stun_decay = foe_model.stun_decay;

pub const Weight = combat.Weight;
const HitEffect = combat.HitEffect;
pub const light_strike = Weight{ .time = attack_time, .cost = 16, .contact = 0.43, .advance = 0.29, .rumble = 0.18, .damage = 2, .hit = .{ .stun = 0.2, .knockback = 3.2, .spray = 2, .spray_power = 0.55, .stain = 0.055 } };
pub const heavy_strike = Weight{ .time = heavy_time, .cost = 29, .contact = 0.58, .advance = 0.74, .rumble = 0.30, .damage = 3, .hit = .{ .stun = 0.5, .knockback = 8.8, .spray = 4, .spray_power = 0.8, .stain = 0.09 } };
pub const light_reach: f32 = 1.85;
pub const starting_arrows: u8 = 10;
const light_projectile_hit = HitEffect{ .stun = 0.10, .knockback = 1.1, .spray = 2, .spray_power = 0.4, .stain = 0.035 };
const wand_bolt_damage: u8 = 5;
const staff_bolt_damage: u8 = 8;

const Sparks = struct { count: usize, power: f32 };
const arrow_sparks = Sparks{ .count = 5, .power = 0.42 };
const bolt_sparks = Sparks{ .count = 8, .power = 0.5 };
const spine_launch_sparks = Sparks{ .count = 6, .power = 0.39 };
const spine_cover_sparks = Sparks{ .count = 7, .power = 0.52 };
const spine_hit_sparks = Sparks{ .count = 5, .power = 0.47 };

const BowShot = projectiles.BowShot;
const quick_shot = BowShot{
    .weight = .{ .time = 0.43, .cost = 12, .contact = 0.52, .advance = 0, .rumble = 0.16, .damage = 1, .hit = light_projectile_hit },
    .pull = 0.26,
    .speed = 23,
    .reach = 12,
    .feedback = .hit,
};
const charged_shot = BowShot{
    .weight = .{ .time = 0.91, .cost = 23, .contact = 0.76, .advance = 0, .rumble = 0.26, .damage = 3, .hit = .{ .stun = 0.28, .knockback = 2.8, .spray = 3, .spray_power = 0.55, .stain = 0.055 } },
    .pull = 0.39,
    .speed = 30,
    .reach = 18,
    .feedback = .heavy_hit,
};

const arrow_capacity = capacity: {
    const flight = @max(quick_shot.reach / quick_shot.speed, charged_shot.reach / charged_shot.speed) + Arrow.fade_time;
    const release = @min(quick_shot.weight.time * quick_shot.weight.contact, charged_shot.weight.time * charged_shot.weight.contact);
    break :capacity @as(usize, @intFromFloat(@ceil((flight + 2 * tick) / release))) + 1;
};

const distXZ = calc.distXZ;
const lengthXZ = calc.lengthXZ;

const faceToward = calc.faceToward;
pub const offset = calc.offsetXZ;

const dot = calc.dotXZ;

const turnToward = calc.turnToward;

const body_height = @import("masonry.zig").body_height;
const sameLevel = combat.sameLevel;
const inArc = combat.inArc;
const torsoStrike = combat.torsoStrike;
const clearTorso = combat.clearTorso;

fn drift(pos: *V, velocity: *V, drag: f32, area: *arena.Arena, hero: ?*const Game) void {
    if (velocity.x == 0 and velocity.z == 0) return;
    const next = offset(pos.*, velocity.*, tick);
    if (next.x == pos.x and next.z == pos.z) {
        velocity.* = zero;
        return;
    }
    pos.* = if (hero) |g| g.moveHero(pos.*, next, area) else area.move(pos.*, next);
    if (distXZ(next, pos.*) > arena.touch_eps) {
        const normal = calc.dirXZ(pos.*, next);
        velocity.* = offset(velocity.*, normal, -@max(0, dot(velocity.*, normal)));
    }
    velocity.* = offset(zero, velocity.*, 1 / (1 + drag * tick));
}

fn displace(p: V, dir: V, amount: f32, flying: bool, area: *arena.Arena) V {
    if (!flying) return area.moveAlong(p, dir, amount);
    const next = offset(p, dir, amount);
    return if (area.floorClearance(next) >= arena.actor_radius and area.flightFloor(next) <= p.y) next else p;
}

fn separate(a: *V, b: *V, spacing: f32, share: f32, a_flies: bool, b_flies: bool, area: *arena.Arena, hero: ?*const Game) void {
    if (@abs(a.y - b.y) >= body_height) return;
    const squared = calc.distSquaredXZ(a.*, b.*);
    if (squared >= spacing * spacing or spacing <= 0) return;
    const distance = @sqrt(squared);
    const away = faceToward(b.*, a.*, v(1, 0, 0));
    const overlap = spacing - distance;
    if (share > 0) a.* = displace(a.*, away, overlap * share, a_flies, area);
    if (share < 1) {
        const push = -overlap * (1 - share);
        b.* = if (hero) |g| g.moveHero(b.*, offset(b.*, away, push), area) else displace(b.*, away, push, b_flies, area);
    }
}

fn separationShare(a: ?arena.Climb, b: ?arena.Climb, share: f32) ?f32 {
    if (a == null) return if (b == null) share else 1;
    return if (b == null) 0 else null;
}

fn keepClear(foe: *const Foe, pos: *V, spacing: f32, flies: bool, area: *arena.Arena, hero: ?*const Game) void {
    const limit = spacing * spacing;
    for (foe.contacts()) |joint| {
        const distance_sq = calc.distSquaredXZ(pos.*, joint);
        if (@abs(pos.y - joint.y) >= body_height or distance_sq >= limit) continue;
        const away = faceToward(joint, pos.*, calc.leftXZ(foe.face));
        const gap = spacing - @sqrt(distance_sq);
        pos.* = if (hero) |g| area.moveWithRadius(pos.*, offset(pos.*, away, gap), g.bodyRadius()) else displace(pos.*, away, gap, flies, area);
    }
}

const BodyContact = struct { pos: V, reach: f32 };

const BodyContacts = struct {
    foes: []const Foe,
    at: V,
    radius: f32,
    foe: usize = 0,
    joint: usize = 0,

    fn next(it: *BodyContacts) ?BodyContact {
        while (it.foe < it.foes.len) : ({
            it.foe += 1;
            it.joint = 0;
        }) {
            const foe = &it.foes[it.foe];
            if (foe.hp == 0) continue;
            const joints = foe.contacts();
            while (it.joint < joints.len) {
                const pos = joints[it.joint];
                it.joint += 1;
                if (@abs(it.at.y - pos.y) < body_height) return .{ .pos = pos, .reach = foe.bodyReach(it.radius) };
            }
        }
        return null;
    }
};

pub const Input = struct {
    move: V = zero,
    aim: V = zero,
    combat_press: ?struct { direction: V, moving_roll: bool } = null,
    toggle_lock: bool = false,
    cycle_target: i8 = 0,
    flick_target: ?V = null,
    attack: bool = false,
    heavy: bool = false,
    heavy_held: bool = false,
    heavy_release_aim: ?V = null,
    swap_weapon: bool = false,
    swap_left: bool = false,
    roll: bool = false,
    run: bool = false,
    guard: bool = false,
    parry: bool = false,
    guard_pressed: bool = false,
    guard_release_aim: ?V = null,
    drink_flask: bool = false,
    cycle_flask: bool = false,
    interact: bool = false,

    pub fn moving(input: Input) bool {
        return input.move.x != 0 or input.move.z != 0;
    }

    fn guardActive(input: Input) bool {
        return input.guard or input.guard_pressed;
    }

    fn moveVelocity(input: Input, guarding: bool, can_run: bool) V {
        const speed: f32 = if (guarding) hero_motion.guard_speed else if (input.run and can_run) hero_motion.sprint_speed else hero_motion.walk_speed;
        return input.velocityAt(speed);
    }

    fn velocityAt(input: Input, speed: f32) V {
        return rl.math.vector3Scale(input.move, speed / @max(1, lengthXZ(input.move)));
    }

    pub fn movingRoll(input: Input) bool {
        return input.roll and lengthXZ(input.move) > 0.1;
    }

    pub fn combatDirection(input: Input) V {
        return if (input.movingRoll()) input.move else input.facingDirection();
    }

    pub fn facingDirection(input: Input) V {
        return if (lengthXZ(input.aim) > 0.12) input.aim else input.move;
    }

    pub const Field = std.meta.FieldEnum(Input);
    pub const CombatPress = struct { field: Field, action: Action };
    pub const latched_presses = [_]Field{ .guard_pressed, .interact, .drink_flask };
    pub const toggled_presses = [_]Field{ .toggle_lock, .swap_weapon, .swap_left, .cycle_flask };

    // Highest priority first.
    pub const combat_presses = [_]CombatPress{
        .{ .field = .roll, .action = .roll },
        .{ .field = .heavy, .action = .heavy },
        .{ .field = .attack, .action = .swing },
        .{ .field = .parry, .action = .parry },
    };

    pub fn requestedAction(input: Input) Action {
        inline for (combat_presses) |press| if (@field(input, @tagName(press.field))) return press.action;
        return .idle;
    }
};

pub const FoeState = foe_model.FoeState;
pub const FoeKind = foe_model.FoeKind;
pub const FoeFamily = foe_model.FoeFamily;
pub const SwipeFamily = foe_model.SwipeFamily;
pub const GolemBlow = foe_model.GolemBlow;
pub const golem_blows = foe_model.golem_blows;
pub const golemCommit = foe_model.golemCommit;
const spine_blow = foe_model.spine_blow;
const spine_aim_lock = foe_model.spine_aim_lock;

const Flight = projectiles.Flight;
pub const Spine = projectiles.Spine;

pub const Dash = foe_model.Dash;
pub const Poison = foe_model.Poison;
pub const Bleed = foe_model.Bleed;
const Afflictions = struct { poison: ?Poison = null, bleed: ?Bleed = null };

const hit_buildup: f32 = 0.6;
const environmental_poison = Poison{ .per_second = 1.25, .duration = 12 };
const murkwater_buildup_per_second: f32 = 0.25;
const splash_spacing: f32 = 0.4;
const belch_reach: f32 = 9;
// Large murkwater bubbles per square metre of murkwater per second.
const belch_rate: f32 = 1.0 / 400.0;

const Buildup = struct {
    fraction: f32 = 0,
    delay: f32 = 0,

    fn add(b: *Buildup, dose: f32) bool {
        b.fraction += dose;
        if (b.fraction >= 1 - 0.00001) {
            b.* = .{};
            return true;
        }
        b.delay = 2;
        return false;
    }

    fn decay(b: *Buildup) void {
        if (b.delay > 0) {
            countDown(&b.delay);
        } else if (b.fraction > 0) {
            b.fraction = @max(0, b.fraction - 0.125 * tick);
        }
    }
};

const AilmentState = struct {
    poison: f32 = 0,
    venom: Poison = .{ .per_second = 0, .duration = 0 },
    poison_buildup: Buildup = .{},
    poison_debt: f32 = 0,
    bleeding: f32 = 0,
    gash: Bleed = .{ .per_second = 0, .duration = 0 },
    bleed_buildup: Buildup = .{},
    bleed_debt: f32 = 0,
    spurt: f32 = 0,

    fn addPoison(a: *AilmentState, poison: Poison, dose: f32) void {
        if (a.poison == 0 and a.poison_buildup.add(dose)) {
            a.venom = poison;
            a.poison = poison.duration;
        }
    }

    fn addBleed(a: *AilmentState, bleed: Bleed) void {
        if (a.bleeding == 0 and a.bleed_buildup.add(hit_buildup)) {
            a.gash = bleed;
            a.bleeding = bleed.duration;
        }
    }
};

pub const GasCloud = struct {
    pub const lifetime: u16 = ticksOf(8);
    const interval: u16 = ticksOf(0.5);
    const damage: u8 = 3;
    const foe_damage: u8 = 1;
    const poison_dose: f32 = 0.2;
    seed: u32 = 0,
    pos: V = zero,
    remaining: u16 = 0,

    pub fn age(c: GasCloud) f32 {
        return @as(f32, @floatFromInt(lifetime - c.remaining)) * tick;
    }

    pub fn timeLeft(c: GasCloud) f32 {
        return @as(f32, @floatFromInt(c.remaining)) * tick;
    }

    pub fn radius(c: GasCloud) f32 {
        const t = calc.ramp(c.age(), 0, 2.5);
        return 0.5 + 3.25 * t * (2 - t);
    }

    fn covers(c: GasCloud, pos: V, area: *arena.Arena) bool {
        return sameLevel(c.pos, pos) and distXZ(c.pos, pos) <= c.radius() and clearTorso(c.pos, pos, area);
    }
};

pub const tuning = foe_model.tuning;
pub const Centipede = foe_model.Centipede;
pub const Foe = foe_model.Foe;
const max_foe_girth = foe_model.max_foe_girth;
const cruise_height = foe_model.cruise_height;

const Regal = foe_ai.Regal;

pub const Action = enum {
    idle,
    swing,
    heavy,
    quick_shot,
    charged_shot,
    cast,
    parry,
    roll,
    drink,
    stagger,

    pub fn strike(a: Action) ?Weight {
        return switch (a) {
            .swing => light_strike,
            .heavy => heavy_strike,
            else => null,
        };
    }

    pub fn shot(a: Action) ?*const BowShot {
        return switch (a) {
            .quick_shot => &quick_shot,
            .charged_shot => &charged_shot,
            else => null,
        };
    }
};

pub const Weapon = progression.Item;

pub const HeldItem = struct {
    item: ?Weapon,
    hand: progression.Hand,
    opacity: f32 = 1,

    fn update(held: *HeldItem, next: HeldItem, step: f32) void {
        if (held.item == next.item) {
            held.hand = next.hand;
            held.opacity = @min(1, held.opacity + step);
        } else {
            held.opacity = @max(0, held.opacity - step);
            if (held.opacity == 0) {
                held.item = next.item;
                held.hand = next.hand;
            }
        }
    }
};

fn posedItems(loadout: progression.Loadout) struct { main: HeldItem, off: HeldItem } {
    const right = loadout.wielded(.right);
    const left = loadout.wielded(.left);
    const left_uses_both = if (left) |item| item.twoHanded() else false;
    return .{
        .main = .{ .item = if (left_uses_both) left else right, .hand = if (left_uses_both) .left else .right },
        .off = .{ .item = if (left_uses_both) null else left, .hand = .left },
    };
}

const starting_items = posedItems(.{});

fn strikeWeight(item: Weapon, action: Action) ?Weight {
    var weight = action.strike() orelse return null;
    switch (item) {
        .mace => {
            weight.time = if (action == .heavy) 0.72 else 0.43;
            weight.damage += 2;
            weight.cost += 4;
            weight.advance *= 0.82;
            weight.hit.stun *= 1.5;
        },
        .poleaxe => {
            weight.time = if (action == .heavy) 0.80 else 0.52;
            weight.damage += 3;
            weight.cost += 7;
            weight.advance *= 1.12;
            weight.hit.knockback *= 1.3;
        },
        .spear => {
            weight.damage += if (action == .heavy) @as(u8, 2) else 1;
            weight.advance *= 1.2;
            weight.contact = melee.thrustContact(action == .heavy);
        },
        else => {},
    }
    return weight;
}

const cast_time: f32 = 0.48;
const cast_release: f32 = 0.55;
const bow_ready_share: f32 = 0.75;
const action_recovery_delay: f32 = 0.28;
const Charge = struct {
    const Source = enum { heavy, off_hand };
    const Phase = enum { drawing, committed, held };
    source: Source,
    phase: Phase = .drawing,

    fn releaseAim(charge: Charge, input: Input) ?V {
        return switch (charge.source) {
            .heavy => input.heavy_release_aim,
            .off_hand => input.guard_release_aim,
        };
    }

    fn held(charge: Charge, input: Input) bool {
        return switch (charge.source) {
            .heavy => input.heavy_held,
            .off_hand => input.guard,
        };
    }

    fn released(charge: Charge, input: Input) bool {
        return charge.releaseAim(input) != null or !charge.held(input);
    }
};
const cast_stamina: f32 = 12;
const cast_mana: f32 = 9;
pub const Firebolt = projectiles.Firebolt;
pub const Arrow = projectiles.Arrow;

const Jolt = struct { shake: f32, low: f32, high: f32 };
const GroundJolt = struct { began: f32, strength: f32, duration: f32 };

pub const Feedback = combat.Feedback;

pub const foe_slots = foe_kind.slots;
const empty_slot = blk: {
    var foe = Foe.spawn(.slime_quarter, v(0, 0, -1000));
    foe.hp = 0;
    break :blk foe;
};

pub const facingOf = arena.facingOf;
// Any slot may hold a sac in tests and fixtures; each one bursts once.
pub const gas_slots = foe_slots;

pub const Bird = @import("bird.zig").Bird;
pub const flock_capacity = arena.PlacementCap.birds.drawn();
pub const chest_capacity = arena.PlacementCap.chests.drawn();
pub const cracked_soul_value = 20;
pub const GroundPickup = struct {
    pos: V,
    loot: Loot = .default,
    born: ?f32 = null,
    collected: ?f32 = null,
    // Left by a slain foe; it goes when the foes return, so their next drops always have room.
    dropped: bool = false,

    pub fn fromPlacement(p: arena.Pickup, born: ?f32) GroundPickup {
        return .{ .pos = p.pos, .loot = p.loot, .born = born };
    }

    pub fn opacity(p: GroundPickup, time: f32) f32 {
        const duration = @import("vision.zig").TerrainFade.seconds;
        const end = p.collected orelse time;
        const shown = if (p.born) |start| calc.ease(end - start, 0, duration) else 1;
        return if (p.collected != null) shown * (1 - calc.ease(time - end, 0, duration)) else shown;
    }
};
pub const item_capacity = arena.max_items + arena.max_spawns;
comptime {
    for (std.enums.values(FoeKind)) |kind| {
        if (tuning(kind).drop_odds != null and kind.slotsNeeded() != 1) @compileError("item_capacity allows one drop per spawn, but " ++ @tagName(kind) ++ " splits");
    }
}
pub const Flock = std.BoundedArray(Bird, flock_capacity);
pub const Rat = @import("rat.zig").Rat;
pub const pack_capacity = arena.PlacementCap.rats.drawn();
pub const Pack = std.BoundedArray(Rat, pack_capacity);
pub const School = @import("fish.zig").School;
pub const school_capacity = arena.PlacementCap.schools.drawn();
pub const Schools = std.BoundedArray(School, school_capacity);
pub const Item = @import("world.zig").Item;
pub const Loot = @import("world.zig").Loot;
const chest_model = @import("chest.zig");
// From the front face, so the hero's body fits between it and the chest.
const chest_reach = arena.actor_radius + 0.55;
const chest_side_reach: f32 = 0.15;

pub const Chest = struct {
    at: arena.Chest,
    opened: ?f32 = null,
    collected: ?f32 = null,

    pub fn checkpointAnchor(c: *const Chest, chests: []const Chest) arena.Chest.Anchor {
        var anchor = c.at.anchor();
        for (chests) |*other| {
            if (other == c or !anchor.matches(other.at)) continue;
            anchor.turn = c.at.turn;
            break;
        }
        return anchor;
    }

    pub fn lid(c: Chest, time: f32) f32 {
        return chest_model.lidAt(time - (c.opened orelse return 0));
    }

    pub fn itemOpacity(c: Chest, time: f32) f32 {
        const revealed = calc.ease(c.lid(time), 0.5, 1);
        const left = if (c.collected) |at| 1 - calc.ease(time - at, 0, @import("vision.zig").TerrainFade.seconds) else 1;
        return revealed * left;
    }
};

pub const crystal_capacity = arena.PlacementCap.crystals.drawn();
const crystal_model = @import("crystal.zig");
pub const sit_time: f32 = 0.9;
pub const rise_time: f32 = 0.7;
const curtain_down: f32 = 0.75;
const curtain_up: f32 = 1.1;
const kindle_time: f32 = 1.6;
const dim_time: f32 = 2.4;
// The share of the sit by which he has shuffled onto the seat and turned to the crystal.
const settle_share: f32 = 0.45;

pub const Crystal = struct {
    at: arena.Crystal,
    glow: f32 = 0,
};

pub const Rest = struct {
    crystal: usize,
    age: f32 = 0,
    from: V,
    seat: V,
    face_from: V,
    face_to: V,
    rising: ?f32 = null,
    renewed: bool = false,

    pub fn seated(r: Rest) f32 {
        if (r.rising) |began| return 1 - calc.ease(r.age - began, 0, rise_time);
        return calc.ease(r.age, 0, sit_time);
    }

    pub fn curtain(r: Rest) f32 {
        if (r.rising != null) return 0;
        const t = r.age - sit_time;
        if (t < curtain_down) return calc.ramp(t, 0, curtain_down);
        return 1 - calc.ease(t, curtain_down, curtain_down + curtain_up);
    }

    pub fn listening(r: Rest) bool {
        return r.rising == null and r.age >= sit_time + curtain_down + curtain_up;
    }
};

pub const Respawn = struct {
    pos: V,
    face: V,

    fn start(area: *arena.Arena) Respawn {
        return .{ .pos = area.heroStart(), .face = facingOf(area.heroStartYaw()) };
    }

    fn clear(spot: Respawn, area: *const arena.Arena) ?Respawn {
        if (area.fitsAt(spot.pos, arena.actor_radius) or area.fitsAt(spot.pos, roll_radius)) return spot;
        var pos = area.move(spot.pos, spot.pos);
        pos.y = area.walkingHeight(pos);
        return if (area.fitsAt(pos, arena.actor_radius)) .{ .pos = pos, .face = spot.face } else null;
    }
};

pub const LootNotices = struct {
    pub const duration: f32 = 5;
    pub const fade: f32 = 0.22;
    pub const item_count = std.enums.values(Item).len;

    pub const Entry = struct {
        item: Item,
        at: f32,
        fade_at: f32,
        expires: f32,
        count: u16 = 1,
        souls: u32 = 0,
        dismissed: ?f32 = null,
        fade_from: f32 = 0,

        pub fn init(item: Item, at: f32) Entry {
            return .{ .item = item, .at = at, .fade_at = at, .expires = at + duration };
        }

        fn end(n: Entry) f32 {
            return if (n.dismissed) |at| @min(n.expires, at + fade) else n.expires;
        }

        pub fn opacity(n: Entry, time: f32) f32 {
            const until = n.end();
            const entered = std.math.lerp(n.fade_from, 1, calc.ease(@min(time, n.dismissed orelse time) - n.fade_at, 0, fade));
            return entered * (1 - calc.ease(time, until - fade, until));
        }
    };

    seen: std.EnumSet(Item) = .{},
    time: f32 = 0,
    popups: std.BoundedArray(Entry, item_count) = .{},
    toasts: std.BoundedArray(Entry, item_count) = .{},

    fn gain(n: *LootNotices, item: Item, count: u16, souls: u16) void {
        var entry = Entry.init(item, n.time);
        entry.count = count;
        entry.souls = souls;
        if (!n.seen.contains(item)) {
            n.seen.insert(item);
            n.popups.appendAssumeCapacity(entry);
            return;
        }
        for (n.toasts.slice()) |*toast| {
            if (toast.item != item) continue;
            if (n.time < toast.end()) {
                if (toast.dismissed != null or toast.expires - n.time < fade) {
                    toast.fade_from = toast.opacity(n.time);
                    toast.fade_at = n.time;
                }
                toast.count = if (toast.dismissed == null) toast.count +| count else count;
                toast.souls = if (toast.dismissed == null) toast.souls +| souls else souls;
                toast.dismissed = null;
                toast.expires = entry.expires;
            } else toast.* = entry;
            return;
        }
        n.toasts.appendAssumeCapacity(entry);
    }

    pub fn dismiss(n: *LootNotices) void {
        inline for (.{ &n.popups, &n.toasts }) |stack| {
            for (stack.slice()) |*entry| {
                if (entry.end() - n.time <= fade or entry.opacity(n.time) == 0) continue;
                entry.dismissed = n.time;
                return;
            }
        }
    }

    fn advance(n: *LootNotices, dt: f32) void {
        if (n.popups.len == 0 and n.toasts.len == 0) return;
        n.time += dt;
        inline for (.{ &n.popups, &n.toasts }) |stack| {
            var live: usize = 0;
            for (stack.constSlice()) |entry| {
                if (entry.end() <= n.time) continue;
                stack.buffer[live] = entry;
                live += 1;
            }
            stack.len = @intCast(live);
        }
        if (n.popups.len == 0 and n.toasts.len == 0) n.time = 0;
    }
};

pub const cave_model = @import("cave.zig");
pub const cave_capacity = arena.PlacementCap.caves.drawn();
pub const Cave = struct {
    at: cave_model.Site,
    hp: u8,
    hit: ?f32 = null,
    returnable: bool = false,

    pub fn init(at: cave_model.Site) Cave {
        return .{ .at = at, .hp = cave_model.vinesHp(at.kind) };
    }

    pub fn age(c: Cave, time: f32) f32 {
        return if (c.hit) |hit| @max(0, time - hit) else std.math.inf(f32);
    }

    pub fn vinesShown(c: Cave, time: f32) f32 {
        if (!c.at.hasVines()) return 0;
        if (c.hp != 0) return 1;
        return 1 - calc.ease(c.age(time), 0, cave_model.vine_fade);
    }
};

pub const Reach = union(enum) { item: usize, chest: usize, chest_item: usize, crystal: usize, cave: usize, inspect_vines, bridge: usize, gate: usize, inspect_gate, ladder: arena.Climb };

test "a turned iron gate opens only from its approach side and lets walkers through once raised" {
    const world = @import("world.zig");
    var map = try world.parse("version: 5\nat: iron_gate 0 0 90 1\n");
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    const approach = v(-0.75, 0, 0);
    const far = v(0.75, 0, 0);
    try area.loadPlayable(&map, approach);
    var g = Game.with(.{ .pos = far }, area);

    try std.testing.expectEqual(Reach.inspect_gate, g.reachable(area).?);
    g.update(.{ .interact = true }, area);
    const line = g.script.currentLine(&map.script).?;
    try std.testing.expectEqual(.hero, line.portrait);
    try std.testing.expectEqualStrings("This won't open from this side.", line.text.items());
    try std.testing.expect(area.gates()[0].lift == null);
    try std.testing.expect(area.move(far, approach).x > 0);
    try std.testing.expect(area.move(approach, far).x < 0);
    const torso = v(0, torso_y, 0);
    try std.testing.expect(!area.clearStrike(approach.add(torso), far.add(torso)));
    g.script.choose(&map.script, 0);

    g.pos = approach;
    try std.testing.expectEqual(Reach{ .gate = 0 }, g.reachable(area).?);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(?f32, 0), area.gates()[0].lift);
    advance(&g, ticksOf(arena.Gate.lift_time / 2), .{}, area);
    try std.testing.expect(area.gates()[0].panel().?.bottom > arena.floor_y);
    try std.testing.expect(area.move(approach, far).x < 0);
    advance(&g, ticksOf(arena.Gate.lift_time), .{}, area);
    try std.testing.expectEqual(@as(?f32, 1), area.gates()[0].lift);
    try std.testing.expect(g.reachable(area) == null);
    try std.testing.expect(area.clearStrike(approach.add(torso), far.add(torso)));
    try std.testing.expectApproxEqAbs(far.x, area.move(approach, far).x, 0.001);
    try std.testing.expectApproxEqAbs(approach.x, area.move(far, approach).x, 0.001);
}

test "a bridge opens from its felling bank after it lands and supports crossing in both directions" {
    const world = @import("world.zig");
    var map = try world.loadBundled(world.bridge_fixture);
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayable(&map, null);
    var g = Game.fresh(area);
    g.clearFoes();
    const pond = area.bridges()[0];
    const trench = area.bridges()[1];
    try std.testing.expect(pond.usable and trench.usable);
    try std.testing.expect(area.groundMap().wet(0, pond.root.z));
    try std.testing.expect(!area.groundMap().wet(0, trench.root.z));
    try std.testing.expect(trench.root.x > trench.tip.x);

    g.pos = v(pond.tip.x + 0.5, 0, pond.tip.z);
    try std.testing.expect(g.reachable(area) == null);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(area.bridges()[0].fall == null);
    g.pos = area.heroStart();
    try std.testing.expectEqual(Reach{ .bridge = 0 }, g.reachable(area).?);
    g.restoreCharacter(.new_game);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.script.active and g.action == .idle and area.bridges()[0].fall == null);
    try std.testing.expectEqual(.hero, g.script.currentLine(&map.script).?.portrait);
    g.script.choose(&map.script, 0);
    try std.testing.expect(!g.script.active and g.script.finished.count() == 0);

    const loadout = progression.Loadout{ .right = .{ .bow, .mace } };
    g.restoreCharacter(.{ .loadout = loadout });
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(Action.heavy, g.action);
    try std.testing.expectEqual(Weapon.sword, g.attack_weapon);
    try std.testing.expect(g.chop_equip > 0 and g.chop_equip < 1);
    for (0..ticksOf(g.duration)) |_| {
        if (area.bridges()[0].fall != null) break;
        try std.testing.expect(g.actionProgress() < heavy_strike.contact);
        try std.testing.expect(g.motor_low == 0 and g.motor_high == 0);
        g.update(.{ .interact = true }, area);
    } else return error.BridgeChopMissed;
    try std.testing.expectEqual(@as(?f32, 0), area.bridges()[0].fall);
    try std.testing.expect(g.motor_low > 0 and g.motor_high > heavy_strike.rumble);
    try std.testing.expectEqual(@as(f32, 1), g.chop_equip);
    try std.testing.expectEqual(loadout, g.loadout);
    try std.testing.expectEqual(Weapon.bow, g.heldForHand(.right).?.item.?);
    const rig = @import("art.zig").Actors.init(&g, area).rig;
    try std.testing.expect(rig.weapon == .sword and rig.weapon_opacity == 1);
    var fading_back = false;
    for (0..ticksOf(arena.bridge.fall_time / 2)) |_| {
        g.update(.{}, area);
        fading_back = fading_back or (g.chop_equip > 0 and g.chop_equip < 1);
    }
    try std.testing.expect(fading_back);
    try std.testing.expect(!area.bridges()[0].landed());
    try std.testing.expect(g.motor_low == 0 and g.motor_high == 0);
    try std.testing.expect(g.pos.x < -2.5);
    try std.testing.expect(g.reachable(area) == null);
    try std.testing.expectEqual(@as(f32, 0), g.chop_equip);
    try std.testing.expectEqual(@as(?Weapon, .bow), @import("art.zig").Actors.init(&g, area).rig.weapon);
    try std.testing.expectEqual(arena.terrain.levelRise(-1), area.walkingHeight(v(0, 0, pond.root.z)));

    for (0..ticksOf(arena.bridge.fall_time)) |_| g.update(.{}, area);
    try std.testing.expect(area.bridges()[0].landed());
    for ([_]f32{ 1, -1 }) |dir| {
        var crossed = false;
        for (0..ticksOf(4)) |_| {
            g.update(.{ .move = v(dir, 0, 0) }, area);
            if (@abs(g.pos.x) < 0.4) {
                crossed = true;
                try std.testing.expectApproxEqAbs(pond.root.y, g.pos.y, 0.0001);
            }
            if (g.pos.x * dir > pond.tip.x + 0.5) break;
        }
        try std.testing.expect(crossed and g.pos.x * dir > pond.tip.x + 0.5);
    }
    try std.testing.expectEqual(arena.terrain.levelRise(-1), area.walkingHeight(v(0, -2.4, pond.root.z)));

    g.pos = v(trench.root.x + 0.5, 0, trench.root.z);
    try std.testing.expectEqual(Reach{ .bridge = 1 }, g.reachable(area).?);
    g.update(.{ .interact = true }, area);
    advance(&g, ticksOf(g.duration + arena.bridge.fall_time) + 1, .{}, area);
    for (0..ticksOf(2)) |_| g.update(.{ .move = v(-1, 0, 0) }, area);
    try std.testing.expect(g.pos.x < trench.tip.x and g.fall == 0);

    const saved = area.bridgeFalls();
    try area.loadPlayable(&map, null);
    try std.testing.expect(!area.bridges()[0].landed());
    area.restoreBridgeFalls(saved.constSlice());
    try std.testing.expect(area.bridges()[0].landed() and area.bridges()[1].landed());
}

test "a melee hit fells a bridge trunk on its marked bank" {
    const world = @import("world.zig");
    var map = try world.loadBundled(world.bridge_fixture);
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayable(&map, null);
    const span = area.bridges()[0];
    const toward = calc.dirXZ(span.root, span.tip);
    for ([_]struct { pos: V, aim: V, heavy: bool = false, fells: bool = false }{
        .{ .pos = area.heroStart(), .aim = toward.negate() },
        .{ .pos = offset(span.tip, toward, 0.5), .aim = toward.negate() },
        .{ .pos = area.heroStart(), .aim = toward, .fells = true },
        .{ .pos = area.heroStart(), .aim = toward, .heavy = true, .fells = true },
    }) |attempt| {
        var g = Game.fresh(area);
        defer g.deinit();
        g.clearFoes();
        g.pos = attempt.pos;
        g.update(.{ .aim = attempt.aim, .attack = !attempt.heavy, .heavy = attempt.heavy }, area);
        try std.testing.expectEqual(if (attempt.heavy) Action.heavy else Action.swing, g.action);
        const strike_at = g.action.strike().?.contact;
        for (0..ticksOf(g.duration)) |_| {
            if (g.actionProgress() >= strike_at) break;
            try std.testing.expect(area.bridges()[0].fall == null);
            g.update(.{}, area);
        } else return error.BridgeStrikeDidNotReachContact;
        try std.testing.expectEqual(attempt.fells, area.bridges()[0].fall != null);
        try std.testing.expect(g.bridge_chop == null);
    }
}

test "a bridge touchdown raises dust on its far bank and sends one jolt" {
    const world = @import("world.zig");
    var map = try world.loadBundled(world.bridge_fixture);
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayable(&map, null);
    var g = Game.fresh(area);
    const span = area.bridges()[0];
    area.fellBridge(0);
    advance(&g, ticksOf(arena.bridge.fall_time / 2), .{}, area);
    try std.testing.expect(!area.bridges()[0].landed() and g.cameraKick() == null and g.motor_low == 0);
    for (0..ticksOf(arena.bridge.fall_time)) |_| {
        g.update(.{}, area);
        if (area.bridges()[0].landed()) break;
    } else return error.BridgeDidNotLand;
    try std.testing.expect(g.shake > 0 and g.motor_low > 0 and g.cameraKick() != null);
    try std.testing.expectEqual(g.time, g.ground_jolt.?.began);
    var dust: usize = 0;
    for (&g.fx.particles) |*particle| {
        if (particle.life == 0 or particle.kind != .landing_dust) continue;
        try std.testing.expect(distXZ(particle.pos, span.tip) < span.half_width + 0.2);
        try std.testing.expect(!area.groundMap().wet(particle.pos.x, particle.pos.z));
        dust += 1;
    }
    try std.testing.expect(dust > 0);
    const emitted = g.fx.next_particle;
    const impact = g.ground_jolt.?.began;
    advance(&g, ticksOf(quake_during / 4), .{}, area);
    try std.testing.expect(g.cameraKick().?.length() > 0);
    advance(&g, ticksOf(arena.bridge.rebound_time), .{}, area);
    try std.testing.expectEqual(emitted, g.fx.next_particle);
    try std.testing.expectEqual(impact, g.ground_jolt.?.began);
    try std.testing.expect(g.cameraKick() == null and area.bridges()[0].rebound == 0);
}

const FoeTrail = struct {
    const capacity = blk: {
        var longest: f32 = 0;
        for (std.enums.values(FoeKind)) |kind| {
            if (FoeFamily.of(kind).swipe() == null) continue;
            for (tuning(kind).blows) |blow| longest = @max(longest, blow.tell);
        }
        break :blk ticksOf(trail_fraction * longest);
    };
    const Sample = centipede.Head;
    samples: [capacity]Sample = undefined,
    next: usize = 0,
    len: usize = 0,

    fn record(trail: *FoeTrail, foe: *const Foe) void {
        if (foe.swipe() == null) {
            trail.len = 0;
            return;
        }
        trail.samples[trail.next] = anchor(foe);
        trail.next = (trail.next + 1) % capacity;
        trail.len = @min(trail.len + 1, capacity);
    }

    fn sample(trail: *const FoeTrail, ticks_back: usize) Sample {
        return trail.samples[(trail.next + capacity - ticks_back) % capacity];
    }

    fn anchor(foe: *const Foe) Sample {
        return if (foe.kind == .twinned_centipede) foe.centipedeHead() else .{ .pos = foe.pos, .face = foe.face };
    }

    pub fn previous(trail: *const FoeTrail, foe: *const Foe, seconds: f32) Sample {
        if (trail.len == 0 or seconds <= 0) return anchor(foe);
        const age = @min(seconds / tick, @as(f32, @floatFromInt(trail.len)));
        const whole: usize = @intFromFloat(age);
        const earlier = trail.sample(@min(whole + 1, trail.len));
        const later = if (whole == 0) anchor(foe) else trail.sample(whole);
        const share = age - @as(f32, @floatFromInt(whole));
        return .{
            .pos = rl.math.vector3Lerp(later.pos, earlier.pos, share),
            .face = calc.directionOrFacing(rl.math.vector3Lerp(later.face, earlier.face, share), later.face),
            .pitch = std.math.lerp(later.pitch, earlier.pitch, share),
        };
    }
};

pub const Game = struct {
    items: std.BoundedArray(GroundPickup, item_capacity) = .{},
    chests: std.BoundedArray(Chest, chest_capacity) = .{},
    crystals: std.BoundedArray(Crystal, crystal_capacity) = .{},
    caves: std.BoundedArray(Cave, cave_capacity) = .{},
    cave_request: ?usize = null,
    script: @import("script.zig").Runtime = .{},
    resting: ?Rest = null,
    respawn: ?Respawn = null,
    drop_luck: std.Random.DefaultPrng = std.Random.DefaultPrng.init(0),
    loot_notices: LootNotices = .{},
    sword_tip: struct {
        active: bool = false,
        waiting_for_equip: bool = false,
        hand: ?progression.Hand = null,
        opacity: f32 = 0,
    } = .{},
    dodge_tip: struct { seen: bool = false, active: bool = false, opacity: f32 = 0 } = .{},
    damage_tip: struct { seen: bool = false, delay_ticks: ?u8 = null, active: bool = false, opacity: f32 = 0 } = .{},
    birds: Flock = .{},
    rats: Pack = .{},
    schools: Schools = .{},
    pos: V = zero,
    face: V = v(0, 0, -1),
    velocity: V = zero,
    foes: [foe_slots]Foe = @splat(empty_slot),
    pending_foes: std.StaticBitSet(foe_slots) = .initEmpty(),
    pending_birds: std.StaticBitSet(arena.max_birds) = .initEmpty(),
    pending_rats: std.StaticBitSet(arena.max_rats) = .initEmpty(),
    pending_schools: std.StaticBitSet(arena.max_schools) = .initEmpty(),
    foe_trails: [foe_slots]FoeTrail = @splat(.{}),
    gas: [gas_slots]GasCloud = @splat(.{}),
    spines: std.BoundedArray(Spine, foe_slots * Spine.slots_per_spitter) = .{},
    shots: std.BoundedArray(Arrow, arrow_capacity) = .{},
    luck: std.Random.DefaultPrng = std.Random.DefaultPrng.init(0x7069622d74726970),
    ailments: AilmentState = .{},
    murk_stir: std.Random.DefaultPrng = std.Random.DefaultPrng.init(0x6d75726b),
    target: ?usize = null,
    target_hidden_since: ?f32 = null,
    vision: @import("vision.zig").Vision = .{},
    stats: Stats = starting_stats,
    hp: u16 = starting_stats.maxHp(),
    stamina: f32 = starting_stats.maxStamina(),
    stamina_flash: f32 = 0,
    mana: f32 = starting_stats.maxMana(),
    mana_flash: f32 = 0,
    queue_warned: bool = false,
    sprint_denied: bool = false,
    sprint_exhausted: bool = false,
    life_flasks: u8 = starting_life_flasks,
    mana_flasks: u8 = starting_mana_flasks,
    selected_flask: Flask = .life,
    drinking: ?Flask = null,
    arrows: u8 = starting_arrows,
    loadout: progression.Loadout = .{},
    pending_loadout: ?progression.Loadout = null,
    gear_access: progression.GearAccess = .all,
    lantern: bool = true,
    startled: f32 = 0,
    cave_frame: ?struct { center: V, weight: f32 = 0 } = null,
    passives: progression.Tree = .{},
    memorized: ?progression.Spell = null,
    attack_weapon: Weapon = .sword,
    queued_weapon: Weapon = .sword,
    attack_left: bool = false,
    queued_left: bool = false,
    held_main: HeldItem = starting_items.main,
    held_off: HeldItem = starting_items.off,
    bow_direction: V = v(0, 0, -1),
    firebolts: std.BoundedArray(Firebolt, max_firebolts) = .{},
    dry_bow: f32 = 0,
    souls: u16 = 0,
    state: enum { playing, dead } = .playing,
    death_age: f32 = 0,
    action: Action = .idle,
    bridge_chop: ?usize = null,
    chop_equip: f32 = 0,
    chain: f32 = 0,
    cut: melee.Cut = .fore,
    roll_heading: V = v(0, 0, -1),
    compact_body: bool = false,
    attack_roots: ?[trail_ticks]V = null,
    timer: f32 = 0,
    duration: f32 = 0,
    rest: f32 = 0,
    flash: f32 = 0,
    time: f32 = 0,
    guard: bool = false,
    parry_spent: bool = false,
    queued: Action = .idle,
    charge: ?Charge = null,
    queued_charge: ?Charge = null,
    queue_time: f32 = 0,
    queue_direction: V = zero,
    struck: std.StaticBitSet(foe_slots) = .initEmpty(),
    struck_vines: std.StaticBitSet(cave_capacity) = .initEmpty(),
    feedback: Feedback = .none,
    feedback_time: f32 = 0,
    shake: f32 = 0,
    ground_jolt: ?GroundJolt = null,
    motor_low: f32 = 0,
    motor_high: f32 = 0,
    fx: fx.Effects = .{},
    motion: hero_motion.Motion = .{},
    weather: @import("weather.zig").Weather = .{},
    fall: f32 = 0,
    climb: ?arena.Climb = null,

    const starting_stats = Stats{};

    pub fn takeTraveler(g: *Game, source: *const Game) void {
        inline for (.{
            "stats", "hp", "stamina", "rest", "sprint_exhausted", "life_flasks", "mana_flasks", "ailments",
            "loot_notices", "sword_tip", "dodge_tip", "damage_tip", "arrows", "mana", "lantern", "selected_flask",
        }) |field| @field(g, field) = @field(source, field);
        g.applyCharacter(source.currentCharacter());
        g.holdForScript();
        g.sprint_denied = false;
        g.chop_equip = 0;
        g.timer = 0;
        g.duration = 0;
        g.attack_roots = null;
        g.attack_left = false;
        g.motor_low = 0;
        g.motor_high = 0;
        g.snapHeldItems();
    }

    const AttackGear = struct { item: Weapon, left: bool = false };

    fn attackGear(g: *const Game) AttackGear {
        const right = g.loadout.wielded(.right);
        if (right) |item| if (item != .buckler) return .{ .item = item };
        if (g.loadout.wielded(.left)) |item| return .{ .item = item, .left = !item.twoHanded() and item != .buckler };
        return .{ .item = right orelse .empty };
    }

    fn offHandAttack(g: *const Game, input: Input) ?AttackGear {
        if (!input.guard_pressed or g.canGuard()) return null;
        const item = g.loadout.wielded(.left) orelse return null;
        return .{ .item = item, .left = !item.twoHanded() };
    }

    pub fn weapon(g: *const Game) Weapon {
        return g.attackGear().item;
    }

    pub fn hasBuckler(g: *const Game) bool {
        return g.loadout.wielded(.right) == .buckler or g.loadout.wielded(.left) == .buckler;
    }

    fn canGuard(g: *const Game) bool {
        return g.hasBuckler() and g.loadout.wielded(.left) != .sword;
    }

    fn canSwapEquipment(g: *const Game) bool {
        return g.action == .idle and g.climb == null;
    }

    pub fn configuredLoadout(g: *const Game) progression.Loadout {
        return g.pending_loadout orelse g.loadout;
    }

    pub fn editLoadout(g: *Game, loadout: progression.Loadout) void {
        if (g.canSwapEquipment()) {
            g.loadout = loadout;
            g.pending_loadout = null;
        } else g.pending_loadout = loadout;
        g.clearQueue();
    }

    pub fn finishTome(g: *Game) void {
        if (!g.sword_tip.waiting_for_equip) return;
        const loadout = g.configuredLoadout();
        const hand: progression.Hand = if (loadout.wielded(loadout.last_swapped) == .sword)
            loadout.last_swapped
        else if (loadout.wielded(.right) == .sword)
            .right
        else if (loadout.wielded(.left) == .sword)
            .left
        else
            return;
        g.sword_tip = .{ .active = true, .hand = hand };
    }

    pub const Tutorial = enum { sword, dodge, damage };

    pub fn tutorial(g: *const Game, include_pending: bool) ?Tutorial {
        if (g.state != .playing) return null;
        if (g.sword_tip.opacity > 0 or (include_pending and g.sword_tip.active)) return .sword;
        if (g.dodge_tip.opacity > 0 or (include_pending and g.dodge_tip.active)) return .dodge;
        if (g.damage_tip.opacity > 0 or (include_pending and g.damage_tip.active)) return .damage;
        return null;
    }

    pub fn tutorialPauses(g: *const Game) bool {
        return g.tutorial(true) != null;
    }

    fn clearQueue(g: *Game) void {
        g.queued = .idle;
        g.queued_charge = null;
        g.queue_time = 0;
    }

    fn snapHeldItems(g: *Game) void {
        const items = posedItems(g.loadout);
        g.held_main = items.main;
        g.held_off = items.off;
    }

    fn updateHeldItems(g: *Game) void {
        const items = posedItems(g.loadout);
        const swap_step = tick / 0.16;
        const chopping = g.bridge_chop != null and g.actionProgress() < melee.heavy_end;
        g.chop_equip = calc.approach(g.chop_equip, if (chopping) 1 else 0, 2 * swap_step, 2 * swap_step);
        const ready_at: f32 = switch (g.action) {
            .swing => melee.light_start,
            .heavy => melee.heavy_start,
            .quick_shot, .charged_shot => g.action.shot().?.weight.contact * bow_ready_share,
            .cast => cast_release,
            .parry => parry_open,
            else => 0,
        };
        const action_step = if (ready_at > 0) 2 * tick / @max(tick, g.duration * ready_at - 2 * tick) else 0;
        g.held_main.update(items.main, @max(2 * swap_step, action_step));
        g.held_off.update(items.off, @max(swap_step, action_step));
    }

    pub fn heldForHand(g: *const Game, hand: progression.Hand) ?HeldItem {
        var visible: ?HeldItem = null;
        for ([_]HeldItem{ g.held_main, g.held_off }) |held| {
            if (held.item == null or held.hand != hand) continue;
            if (visible == null or held.opacity > visible.?.opacity) visible = held;
        }
        return visible;
    }

    pub fn atCrystal(g: *const Game) bool {
        const rest = g.resting orelse return false;
        return rest.listening();
    }

    pub const passive_price = cracked_soul_value;

    pub fn canBuyPassive(g: *const Game) bool {
        return g.atCrystal() and g.passives.canBuy(g.souls, passive_price);
    }

    pub fn canAllocatePassive(g: *const Game, id: progression.NodeId) bool {
        return g.atCrystal() and g.passives.canAllocate(id);
    }

    pub fn canRefundPassive(g: *const Game, id: progression.NodeId) bool {
        return g.atCrystal() and g.passives.canRefund(id);
    }

    pub fn buyPassive(g: *Game) bool {
        return g.atCrystal() and g.passives.buy(&g.souls, passive_price);
    }

    pub fn allocatePassive(g: *Game, id: progression.NodeId) bool {
        if (!g.atCrystal() or !g.passives.allocate(id)) return false;
        g.refreshStats(false);
        return true;
    }

    pub fn refundPassive(g: *Game, id: progression.NodeId) bool {
        if (!g.atCrystal() or !g.passives.refund(id)) return false;
        g.refreshStats(false);
        return true;
    }

    pub fn canMemorizeFirebolt(g: *const Game) bool {
        return g.atCrystal() and g.memorized != .firebolt;
    }

    pub fn memorizeFirebolt(g: *Game) bool {
        if (!g.canMemorizeFirebolt()) return false;
        g.memorized = .firebolt;
        return true;
    }

    fn refreshStats(g: *Game, refill: bool) void {
        g.stats = Stats.fromTree(g.passives);
        if (refill) return g.refillResources();
        g.hp = @min(g.hp, g.stats.maxHp());
        g.stamina = @min(g.stamina, g.stats.maxStamina());
        g.mana = @min(g.mana, g.stats.maxMana());
    }

    fn refillResources(g: *Game) void {
        g.hp = g.stats.maxHp();
        g.stamina = g.stats.maxStamina();
        g.mana = g.stats.maxMana();
    }

    pub fn flaskCharges(g: *const Game, kind: Flask) u8 {
        return switch (kind) {
            .life => g.life_flasks,
            .mana => g.mana_flasks,
        };
    }

    fn beginDrink(g: *Game) bool {
        const flask = g.selected_flask;
        if (g.flaskCharges(flask) == 0) return false;
        if (switch (flask) {
            .life => g.hp >= g.stats.maxHp(),
            .mana => g.mana >= g.stats.maxMana(),
        }) return false;
        g.beginAction(.drink, .empty, false, null);
        g.drinking = flask;
        return true;
    }

    fn finishDrink(g: *Game, flask: Flask) void {
        switch (flask) {
            .life => {
                g.life_flasks -= 1;
                g.hp = @min(g.stats.maxHp(), g.hp +| flask_heal);
            },
            .mana => {
                const max = g.stats.maxMana();
                g.mana_flasks -= 1;
                g.mana = @min(max, g.mana + max * flask_mana_fraction);
            },
        }
        g.fx.burst(.heal, g.pos, zero, 14, 0.65);
        g.motor_high = @max(g.motor_high, 0.15);
    }

    pub fn character(g: *const Game) progression.Character {
        var saved = g.currentCharacter();
        if (g.state == .dead) saved.souls = 0;
        return saved;
    }

    fn currentCharacter(g: *const Game) progression.Character {
        return .{ .souls = g.souls, .loadout = g.configuredLoadout(), .tree = g.passives, .memorized = g.memorized, .gear_access = g.gear_access };
    }

    pub fn restoreCharacter(g: *Game, saved: progression.Character) void {
        g.applyCharacter(saved);
        g.snapHeldItems();
        g.refreshStats(true);
    }

    pub fn clearEquipment(g: *Game) void {
        g.holdForScript();
        g.loadout = .unarmed;
        g.pending_loadout = null;
        g.gear_access = .unarmed;
        g.sword_tip = .{};
        g.memorized = null;
        g.arrows = 0;
        g.snapHeldItems();
    }

    fn endAction(g: *Game) void {
        g.action = .idle;
        g.drinking = null;
        g.bridge_chop = null;
        g.charge = null;
    }

    pub fn holdForScript(g: *Game) void {
        g.endAction();
        g.velocity = zero;
        g.setTarget(null);
        g.guard = false;
        g.clearQueue();
    }

    pub fn frameCaveIn(g: *Game, center: V) void {
        g.cave_frame = .{ .center = center };
    }

    pub fn cameraFocus(g: *const Game) V {
        const focus = g.focusPoint();
        const frame = g.cave_frame orelse return focus;
        const distance = distXZ(g.pos, frame.center);
        const offset_ = calc.dirXZ(g.pos, frame.center).scale(@min(2.45, distance * 0.56) * frame.weight);
        return focus.add(offset_);
    }

    fn applyCharacter(g: *Game, saved: progression.Character) void {
        g.souls = saved.souls;
        g.loadout = saved.loadout;
        g.pending_loadout = null;
        g.gear_access = saved.gear_access;
        g.passives = saved.tree;
        g.memorized = saved.memorized;
    }

    pub fn fresh(area: *arena.Arena) Game {
        var g = Game{};
        g.reset(area);
        return g;
    }

    pub fn deinit(g: *Game) void {
        g.vision.deinit();
    }

    pub fn clone(g: *const Game) !Game {
        var copy = g.*;
        copy.vision = try g.vision.clone();
        return copy;
    }

    pub fn reset(g: *Game, area: *arena.Arena) void {
        area.restoreBridgeFalls(&.{});
        area.resetGates();
        area.resetBoulders();
        g.enterLoadedMap(area);
    }

    pub fn enterLoadedMap(g: *Game, area: *arena.Arena) void {
        const spot = Respawn.start(area);
        g.deinit();
        g.* = .{ .pos = spot.pos, .face = spot.face, .vision = .{ .bounds = .forGround(area.groundMap()) } };
        if (!area.underground()) {
            const weather_seed = std.crypto.random.int(u32);
            g.weather = if (area.hasShowers()) .showers(weather_seed) else .clearSkies(weather_seed);
        }
        g.drop_luck = std.Random.DefaultPrng.init(std.crypto.random.int(u64));
        for (area.items()) |pickup| g.items.appendAssumeCapacity(.fromPlacement(pickup, g.time));
        for (area.chests()) |c| g.chests.appendAssumeCapacity(.{ .at = c });
        for (area.crystals()) |c| g.crystals.appendAssumeCapacity(.{ .at = c });
        for (area.caves()) |c| g.caves.appendAssumeCapacity(.init(c));
        g.placeLiveFoes(area);
        inline for (comptime std.enums.values(Wildlife)) |kind| {
            const name = @tagName(kind);
            for (@field(arena.Arena, name)(area), 0..) |p, i| {
                if (p.spawnTime() == .always) {
                    g.placeWildlife(kind, p, area);
                } else {
                    @field(g, "pending_" ++ name).set(i);
                }
            }
        }
    }

    // The leading slots take `spawns`; the rest stay empty for split halves.
    pub fn placeFoes(g: *Game, spawns: []const arena.Spawn) void {
        g.clearFoes();
        const n = @min(spawns.len, foe_slots);
        for (g.foes[0..n], spawns[0..n]) |*foe, spawn| foe.* = .fromSpawn(spawn);
    }

    pub fn placePreviewFoe(g: *Game, i: usize, spawn: ?arena.Spawn) void {
        g.foes[i] = if (spawn) |at| .fromSpawn(at) else empty_slot;
        g.foe_trails[i].len = 0;
    }

    fn placeLiveFoes(g: *Game, area: *const arena.Arena) void {
        g.clearFoes();
        for (area.spawns(), 0..) |spawn, i| {
            if (spawn.time == .always) {
                g.placeLiveFoe(i, spawn, area);
            } else {
                g.pending_foes.set(i);
            }
        }
    }

    fn placeLiveFoe(g: *Game, i: usize, spawn: arena.Spawn, area: *const arena.Arena) void {
        const foe = &g.foes[i];
        foe.* = .fromSpawn(spawn);
        if (foe.kind == .twinned_centipede) foe.centipede_motion = Centipede.init(foe, area);
    }

    const Wildlife = enum { birds, rats, schools };

    fn placeWildlife(g: *Game, comptime kind: Wildlife, p: world_file.Placement, area: *const arena.Arena) void {
        switch (kind) {
            .birds => g.birds.appendAssumeCapacity(Bird.spawn(p, area.cuts().fitting(p))),
            .rats => g.rats.appendAssumeCapacity(Rat.spawn(p, area.cuts().fitting(p))),
            .schools => if (School.spawn(p, area.groundMap())) |school| g.schools.appendAssumeCapacity(school),
        }
    }

    fn spawnOutsideView(g: *const Game, x: f32, z: f32) bool {
        const distance = @import("vision.zig").day_radius + 3;
        return calc.distSquaredXZ(g.pos, v(x, 0, z)) >= distance * distance;
    }

    pub fn advanceTimedUnits(g: *Game, phase: f32, area: *const arena.Arena) void {
        if (g.state != .playing) return;
        const hour = @import("vision.zig").hourOf(phase);
        var pending = g.pending_foes.iterator(.{});
        while (pending.next()) |i| {
            const spawn = area.spawns()[i];
            if (spawn.time.weight(hour) == 0 or !g.spawnOutsideView(spawn.pos.x, spawn.pos.z)) continue;
            g.placeLiveFoe(i, spawn, area);
            g.pending_foes.unset(i);
        }
        inline for (comptime std.enums.values(Wildlife)) |kind| {
            const name = @tagName(kind);
            const waiting = &@field(g, "pending_" ++ name);
            const placements = @field(arena.Arena, name)(area);
            var wildlife = waiting.iterator(.{});
            while (wildlife.next()) |i| {
                const p = placements[i];
                if (p.spawnTime().weight(hour) == 0 or !g.spawnOutsideView(p.x, p.z)) continue;
                g.placeWildlife(kind, p, area);
                waiting.unset(i);
            }
        }
    }

    pub fn with(fields: anytype, area: *arena.Arena) Game {
        var g = fresh(area);
        inline for (std.meta.fields(@TypeOf(fields))) |field| @field(g, field.name) = @field(fields, field.name);
        if (@hasField(@TypeOf(fields), "stats")) {
            if (!@hasField(@TypeOf(fields), "hp")) g.hp = g.stats.maxHp();
            if (!@hasField(@TypeOf(fields), "stamina")) g.stamina = g.stats.maxStamina();
            if (!@hasField(@TypeOf(fields), "mana")) g.mana = g.stats.maxMana();
        }
        if (@hasField(@TypeOf(fields), "loadout")) g.snapHeldItems();
        return g;
    }

    pub fn actionProgress(g: *const Game) f32 {
        return if (g.duration > 0 and g.action != .idle) 1 - calc.ramp(g.timer, 0, g.duration) else 0;
    }

    pub fn bowRaise(g: *const Game) f32 {
        const shot = g.action.shot() orelse return 0;
        const contact = shot.weight.contact;
        return calc.window(g.actionProgress(), 0, contact * bow_ready_share, contact + 0.03, 1);
    }

    pub fn holdsCharge(g: *const Game) bool {
        const charge = g.charge orelse return false;
        return charge.phase != .committed;
    }

    pub fn bowGlint(g: *const Game) f32 {
        if (g.action != .charged_shot) return 0;
        const release = charged_shot.weight.contact;
        return calc.window(g.actionProgress(), release - 0.22, release - 0.09, release - 0.055, release + 0.04);
    }

    fn bowShelf(g: *const Game) V {
        return melee.bodyFrame(g.pos, g.face, 0, 0).point(bow.shelfAt(bow.hand));
    }

    fn aimProjectile(g: *const Game, origin: V, fallback_pitch: f32) V {
        const dir = if (g.target) |index| aim: {
            const foe = &g.foes[index];
            const mark = foe.marks().lockPoint(foe.pos);
            break :aim mark.subtract(origin);
        } else v(g.face.x, fallback_pitch, g.face.z);
        return if (rl.math.vector3LengthSqr(dir) == 0) g.face else rl.math.vector3Normalize(dir);
    }

    fn aimBow(g: *Game) void {
        g.bow_direction = g.aimProjectile(g.bowShelf(), -0.11);
    }

    pub fn flashing(g: *const Game) bool {
        return g.flash > hurt_flash - hero_flash_visible;
    }

    pub fn poisoned(g: *const Game) bool {
        return g.ailments.poison > 0;
    }

    pub fn clearFoes(g: *Game) void {
        g.spines.len = 0;
        g.pending_foes = .initEmpty();
        for (&g.foes, &g.foe_trails) |*f, *trail| {
            f.hp = 0;
            f.slain = null;
            trail.len = 0;
        }
    }

    const acquire_range = 8.5;
    const release_range = 10.0;
    const lock_sight_grace: f32 = 2;

    fn targetDistance(g: *const Game, foe: *const Foe, range: f32, area: *arena.Arena) ?f32 {
        if (foe.hp == 0 or foe.buried()) return null;
        const distance = distXZ(g.pos, foe.pos);
        if (distance > range or !g.vision.canSee(g.pos, foe.pos, area)) return null;
        return distance;
    }

    fn nearestTarget(g: *const Game, area: *arena.Arena) ?usize {
        var closest: ?usize = null;
        var distance: f32 = acquire_range;
        for (&g.foes, 0..) |*foe, i| {
            distance = g.targetDistance(foe, distance, area) orelse continue;
            closest = i;
        }
        return closest;
    }

    fn leftOf(g: *const Game, a: usize, b: usize) bool {
        const x = g.foes[a].pos.x;
        const y = g.foes[b].pos.x;
        return if (x == y) a < b else x < y;
    }

    fn switchTarget(g: *Game, current: usize, forward: bool, area: *arena.Arena) void {
        var order: [foe_slots]usize = undefined;
        var count: usize = 0;
        for (&g.foes, 0..) |*foe, i| {
            if (i != current and g.targetDistance(foe, acquire_range, area) == null) continue;
            order[count] = i;
            count += 1;
        }
        const targets = order[0..count];
        std.mem.sort(usize, targets, g, leftOf);
        g.setTarget(calc.stepIn(usize, targets, current, forward));
    }

    fn flickTarget(g: *Game, current: usize, direction: V, area: *arena.Arena) void {
        const origin = g.foes[current].pos;
        var best = std.math.inf(f32);
        for (&g.foes, 0..) |*foe, i| {
            if (i == current or g.targetDistance(foe, acquire_range, area) == null) continue;
            const alignment = dot(direction, calc.dirXZ(origin, foe.pos));
            if (alignment < 0.5) continue;
            const score = distXZ(origin, foe.pos) / (alignment * alignment);
            if (score < best) {
                best = score;
                g.setTarget(i);
            }
        }
    }

    fn setTarget(g: *Game, next: ?usize) void {
        if (g.target != next) g.target_hidden_since = null;
        g.target = next;
    }

    fn refreshTarget(g: *Game, area: *arena.Arena) void {
        if (g.state != .playing) {
            g.setTarget(null);
        } else if (g.target) |i| {
            const foe = &g.foes[i];
            if (foe.hp == 0 or foe.buried()) {
                g.setTarget(g.nearestTarget(area));
            } else if (distXZ(g.pos, foe.pos) > release_range) {
                g.setTarget(null);
            } else if (g.vision.canSee(g.pos, foe.pos, area)) {
                g.target_hidden_since = null;
            } else {
                const hidden_since = g.target_hidden_since orelse g.time;
                g.target_hidden_since = hidden_since;
                if (g.time - hidden_since >= lock_sight_grace) g.setTarget(null);
            }
        }
    }

    fn lockedFacing(g: *const Game, fallback: V) ?V {
        const foe = &g.foes[g.target orelse return null];
        if (foe.tune().sac and foe.pos.y > g.pos.y + hero_motion.eye_y and distXZ(g.pos, foe.pos) < arena.actor_radius) {
            return fallback;
        }
        return faceToward(g.pos, foe.pos, fallback);
    }

    fn lockElevation(g: *const Game) f32 {
        const foe = &g.foes[g.target orelse return 0];
        if (!foe.tune().sac or g.resting != null or g.climb != null) return 0;
        const mark = foe.marks().lockPoint(foe.pos);
        const height = mark.y - (g.pos.y + hero_motion.eye_y);
        return std.math.atan2(@max(0, height), @max(arena.touch_eps, distXZ(g.pos, mark)));
    }

    fn warnStamina(g: *Game) void {
        g.refuse(&g.stamina_flash, .{ .shake = 0, .low = 0.17, .high = 0.19 });
    }

    fn refuse(g: *Game, flash: *f32, kick: Jolt) void {
        flash.* = stamina_flash_time;
        g.jolt(kick);
    }

    pub fn focusPoint(g: *const Game) V {
        return v(g.pos.x, g.pos.y + focus_y, g.pos.z);
    }

    pub fn fallProgress(g: *const Game) f32 {
        return calc.ramp(g.death_age, 0, fall_time);
    }

    pub fn readyToRise(g: *const Game) bool {
        return g.state == .dead and g.death_age >= fall_time + death_hold;
    }

    pub fn slump(g: *const Game) f32 {
        return calc.ease(g.fallProgress(), 0, 0.5);
    }

    pub fn staggerArc(g: *const Game) f32 {
        return if (g.action == .stagger) calc.arch(g.actionProgress()) else 0;
    }

    pub fn attackRootAt(g: *const Game, progress: f32) V {
        const roots = if (g.attack_roots) |*positions| positions else return g.pos;
        const ticks_back = std.math.clamp((g.actionProgress() - progress) * g.duration / tick, 0, @as(f32, @floatFromInt(trail_ticks)));
        const i = @min(@as(usize, @intFromFloat(ticks_back)), roots.len - 1);
        const newer = if (i == 0) g.pos else roots[i - 1];
        return rl.math.vector3Lerp(newer, roots[i], ticks_back - @as(f32, @floatFromInt(i)));
    }

    pub fn nearbyItem(g: *const Game, area: *arena.Arena) ?usize {
        var nearest: ?usize = null;
        var best: f32 = 1.25 * 1.25;
        for (g.items.constSlice(), 0..) |pickup, i| {
            if (pickup.collected != null) continue;
            const p = pickup.pos;
            const distance = rl.math.vector3DistanceSqr(g.pos, p);
            if (distance > best or !area.clearStrike(v(g.pos.x, g.pos.y + 0.5, g.pos.z), v(p.x, p.y + 0.4, p.z))) continue;
            nearest = i;
            best = distance;
        }
        return nearest;
    }

    fn levelWith(g: *const Game, y: f32) bool {
        return @abs(g.pos.y - y) <= arena.terrain.climb;
    }

    pub fn nearbyChest(g: *const Game, area: *arena.Arena) ?usize {
        for (g.chests.constSlice(), 0..) |c, i| {
            if (c.collected != null or !g.levelWith(c.at.y)) continue;
            if (c.opened != null and c.lid(g.time) < 1) continue;
            const box = c.at.block();
            const l = box.local(g.pos.x, g.pos.z);
            if (@abs(l.x) > box.w + chest_side_reach or l.y < box.d or l.y > box.d + chest_reach) continue;
            const front = box.world(std.math.clamp(l.x, -box.w, box.w), box.d + arena.touch_eps);
            const hand = v(g.pos.x, g.pos.y + chest_model.body_height, g.pos.z);
            if (area.clearStrike(hand, v(front.x, box.bottom + chest_model.body_height, front.y))) return i;
        }
        return null;
    }

    pub fn nearbyCrystal(g: *const Game, area: *arena.Arena) ?usize {
        var nearest: ?usize = null;
        var best: f32 = crystal_model.reach;
        for (g.crystals.constSlice(), 0..) |c, i| {
            const foot = c.at.site().foot;
            const distance = distXZ(g.pos, foot);
            if (distance > best or !g.levelWith(c.at.y)) continue;
            const box = c.at.block();
            const l = box.local(g.pos.x, g.pos.z);
            const edge = v(std.math.clamp(l.x, -box.w, box.w), 0, std.math.clamp(l.y, -box.d, box.d));
            const out = calc.dirXZ(edge, v(l.x, 0, l.y));
            const face = box.world(edge.x + out.x * arena.touch_eps, edge.z + out.z * arena.touch_eps);
            if (!area.clearStrike(v(g.pos.x, g.pos.y + torso_y, g.pos.z), v(face.x, g.pos.y + torso_y, face.y))) continue;
            nearest = i;
            best = distance;
        }
        return nearest;
    }

    fn nearbyCave(g: *const Game, area: *arena.Arena) ?Reach {
        var nearest: ?Reach = null;
        var best = cave_model.reach;
        for (g.caves.constSlice(), 0..) |c, i| {
            const action: Reach = if (c.hp > 0)
                (if (c.at.kind == .vine_cave) .inspect_vines else continue)
            else if (c.at.travels(c.returnable))
                .{ .cave = i }
            else
                continue;
            const at = c.at.target();
            const distance = distXZ(g.pos, at);
            if (distance >= best or !caveFront(c.at, g.pos) or !clearTorso(g.pos, at, area)) continue;
            nearest = action;
            best = distance;
        }
        return nearest;
    }

    fn caveFront(at: cave_model.Site, pos: V) bool {
        return sameLevel(pos, at.foot) and dot(at.into, at.foot.subtract(pos)) > 0;
    }

    fn nearbyBridge(g: *const Game, area: *arena.Arena, strike_arc: ?f32) ?usize {
        var nearest: ?usize = null;
        var best: f32 = 1.4;
        for (area.bridges(), 0..) |span, i| {
            if (!span.usable or span.fall != null or !g.levelWith(span.root.y)) continue;
            const local = span.local(g.pos.x, g.pos.z);
            const distance = distXZ(g.pos, span.root);
            if (local.y > 0 or distance > best) continue;
            if (strike_arc) |cosine| {
                if (calc.dotXZ(g.face, calc.dirXZ(g.pos, span.root)) < cosine) continue;
            }
            const height = v(0, torso_y, 0);
            if (!area.clearStrikeExceptBridge(g.pos.add(height), span.root.add(height), i)) continue;
            nearest = i;
            best = distance;
        }
        return nearest;
    }

    fn nearbyGate(g: *const Game, area: *arena.Arena) ?Reach {
        var nearest: ?Reach = null;
        var best: f32 = arena.actor_radius + 0.65;
        for (area.gates(), 0..) |gate, i| {
            if (gate.lift != null or !g.levelWith(gate.y)) continue;
            const panel = gate.panel() orelse continue;
            const local = panel.local(g.pos.x, g.pos.z);
            const depth = @abs(local.y);
            if (@abs(local.x) > panel.w or depth <= panel.d or depth > best) continue;
            const face = panel.d + arena.touch_eps;
            const can_open = local.y * arena.Gate.opening_side > 0;
            const at = panel.world(local.x, std.math.sign(local.y) * face);
            if (!clearTorso(g.pos, v(at.x, gate.y, at.y), area)) continue;
            nearest = if (can_open) .{ .gate = i } else .inspect_gate;
            best = depth;
        }
        return nearest;
    }

    pub fn reachable(g: *const Game, area: *arena.Arena) ?Reach {
        if (g.resting != null or g.cave_request != null or g.climb != null or g.action == .drink or g.state == .dead) return null;
        if (g.nearbyChest(area)) |i| {
            return if (g.chests.constSlice()[i].opened == null) .{ .chest = i } else .{ .chest_item = i };
        }
        if (g.action == .idle and g.fall == 0 and
            @abs(g.pos.y - area.walkingHeight(g.pos)) <= arena.terrain.stride_reach)
        {
            if (g.nearbyCrystal(area)) |i| return .{ .crystal = i };
            if (g.nearbyCave(area)) |cave| return cave;
            if (g.nearbyGate(area)) |gate| return gate;
            if (g.nearbyBridge(area, null)) |i| return .{ .bridge = i };
            if (area.ladderReach(g.pos)) |climb| return .{ .ladder = climb };
        }
        if (g.nearbyItem(area)) |i| return .{ .item = i };
        return null;
    }

    pub fn seated(g: *const Game) f32 {
        return if (g.resting) |r| r.seated() else 0;
    }

    fn sit(g: *Game, i: usize, area: *arena.Arena) void {
        const foot = g.crystals.constSlice()[i].at.site().foot;
        const toward = faceToward(foot, g.pos, g.face);
        var candidate = g.moveHero(g.pos, offset(v(foot.x, g.pos.y, foot.z), toward, crystal_model.seat_gap), area);
        candidate.y = area.walkingHeight(candidate);
        const seat = if (@abs(candidate.y - g.pos.y) <= arena.terrain.stride_reach)
            candidate
        else
            v(g.pos.x, area.walkingHeight(g.pos), g.pos.z);
        const facing = faceToward(seat, foot, g.face);
        g.resting = .{ .crystal = i, .from = g.pos, .seat = seat, .face_from = g.face, .face_to = facing };
        g.respawn = .{ .pos = seat, .face = facing };
        g.holdForScript();
    }

    fn renew(g: *Game, area: *arena.Arena) void {
        const r = &g.resting.?;
        r.renewed = true;
        g.refillResources();
        g.life_flasks = starting_life_flasks;
        g.mana_flasks = starting_mana_flasks;
        g.ailments = .{};
        g.returnFoes(area);
    }

    fn returnFoes(g: *Game, area: *arena.Arena) void {
        g.gas = @splat(.{});
        var i = g.items.len;
        while (i > 0) {
            i -= 1;
            if (g.items.constSlice()[i].dropped) _ = g.items.swapRemove(i);
        }
        g.placeLiveFoes(area);
    }

    fn advanceRest(g: *Game, input: Input, area: *arena.Arena) void {
        const r = &g.resting.?;
        r.age += tick;
        if (r.rising) |began| {
            if (r.age - began >= rise_time) g.resting = null;
            return;
        }
        const settle = calc.ease(r.age, 0, sit_time * settle_share);
        g.pos = rl.math.vector3Lerp(r.from, r.seat, settle);
        g.face = calc.directionOrFacing(rl.math.vector3Lerp(r.face_from, r.face_to, settle), r.face_to);
        if (!r.renewed and r.age >= sit_time + curtain_down) g.renew(area);
        if (r.listening() and (input.interact or input.moving() or input.requestedAction() != .idle or g.offHandAttack(input) != null)) r.rising = r.age;
    }

    fn kindleCrystals(g: *Game) void {
        const lit: ?usize = if (g.resting) |r| (if (r.rising == null) r.crystal else null) else null;
        for (g.crystals.slice(), 0..) |*c, i| {
            c.glow = calc.approach(c.glow, if (lit == i) 1 else 0, tick / dim_time, tick / kindle_time);
        }
    }

    pub fn rise(g: *Game, area: *arena.Arena) void {
        const initial = Respawn.start(area);
        const spot = (if (g.respawn) |saved| saved.clear(area) else null) orelse
            initial.clear(area) orelse Respawn{ .pos = area.nearestGround(initial.pos) orelse return, .face = initial.face };
        const loadout = g.configuredLoadout();
        inline for (std.meta.fields(Game)) |field| {
            if (comptime persists_death.contains(@field(Field, field.name))) continue;
            @field(g, field.name) = field.defaultValue().?;
        }
        g.pos = spot.pos;
        g.script.resetLocationTracking();
        g.vision.climbing = false;
        g.face = spot.face;
        g.compact_body = !area.fitsAt(g.pos, arena.actor_radius);
        g.refillResources();
        g.loadout = loadout;
        g.snapHeldItems();
        for (g.crystals.slice()) |*c| c.glow = 0;
        g.returnFoes(area);
    }

    const Field = field: {
        @setEvalBranchQuota(10_000);
        break :field std.meta.FieldEnum(Game);
    };
    const persists_death = persists: {
        @setEvalBranchQuota(10_000);
        break :persists std.EnumSet(Field).initMany(&.{ .items, .chests, .crystals, .caves, .respawn, .drop_luck, .loot_notices, .sword_tip, .dodge_tip, .damage_tip, .birds, .rats, .schools, .pending_birds, .pending_rats, .pending_schools, .luck, .vision, .time, .weather, .fx, .arrows, .loadout, .gear_access, .lantern, .selected_flask, .passives, .memorized, .stats, .script });
    };

    fn acquire(g: *Game, loot: Loot) void {
        for (Loot.items) |item| {
            const count = loot.count(item);
            if (count == 0) continue;
            const souls_before = g.souls;
            const gained = switch (item) {
                .cracked_soul => souls: {
                    g.souls +|= @as(u16, count) * cracked_soul_value;
                    break :souls if (g.souls > souls_before) count else 0;
                },
                .arrows => arrows: {
                    const before = g.arrows;
                    g.arrows +|= count;
                    break :arrows g.arrows - before;
                },
                else => gear: {
                    const equipment = item.equipment().?;
                    g.gear_access = g.gear_access.unlock(equipment);
                    if (equipment == .sword and !g.loot_notices.seen.contains(.sword)) g.sword_tip = .{ .active = true };
                    break :gear count;
                },
            };
            if (gained != 0) g.loot_notices.gain(item, gained, g.souls - souls_before);
        }
    }

    pub fn collectChestLoot(g: *Game, i: usize) void {
        const c = &g.chests.slice()[i];
        if (c.opened == null or c.collected != null) return;
        c.collected = g.time;
        g.acquire(c.at.loot);
    }

    fn interact(g: *Game, area: *arena.Arena, map: ?*const @import("world.zig").World) void {
        switch (g.reachable(area) orelse return) {
            .item => |i| {
                const pickup = &g.items.slice()[i];
                pickup.collected = g.time;
                g.acquire(pickup.loot);
            },
            .chest => |i| {
                g.chests.slice()[i].opened = g.time;
                if (map) |w| g.script.chestOpened(w, i, .{ .hero = g, .area = area });
            },
            .chest_item => |i| g.collectChestLoot(i),
            .crystal => |i| g.sit(i, area),
            .cave => |i| g.cave_request = i,
            .inspect_vines => {
                g.holdForScript();
                g.script.openStandalone(&@import("script.zig").vines_thought);
            },
            .gate => |i| area.openGate(i),
            .ladder => |climb| {
                g.climb = climb;
                g.velocity = zero;
                g.guard = false;
                g.clearQueue();
                const ladder = area.groundMap().ladders.constSlice()[climb.ladder];
                g.face = v(ladder.dx, 0, ladder.dz);
            },
            .inspect_gate => {
                g.holdForScript();
                g.script.openStandalone(&@import("script.zig").gate_thought);
            },
            .bridge => |i| {
                if (g.weapon().scaling() == null) {
                    g.holdForScript();
                    g.script.openStandalone(&@import("script.zig").bridge_thought);
                    return;
                }
                g.clearQueue();
                g.velocity = zero;
                g.face = faceToward(g.pos, area.bridges()[i].root, g.face);
                g.beginAction(.heavy, .sword, false, null);
                g.bridge_chop = i;
            },
        }
    }

    pub fn update(g: *Game, input: Input, area: *arena.Arena) void {
        area.startPursuits();
        g.advanceTick(input, area);
    }

    pub fn advanceNotices(g: *Game, dt: f32) void {
        g.script.advanceTitle(dt);
        g.loot_notices.advance(dt);
    }

    fn bodyRadius(g: *const Game) f32 {
        return if (g.compact_body or g.action == .roll) roll_radius else arena.actor_radius;
    }

    fn bodiesBeside(g: *const Game, at: V, radius: f32) BodyContacts {
        return .{ .foes = &g.foes, .at = at, .radius = radius };
    }

    fn moveHero(g: *const Game, from: V, target: V, area: *arena.Arena) V {
        const radius = g.bodyRadius();
        if (radius == arena.actor_radius) return area.move(from, target);
        const next = area.moveWithRadius(from, target, radius);
        const delta = next.subtract(from);
        const step_sq = calc.dotXZ(delta, delta);
        if (step_sq == 0) return next;
        var stop: f32 = 1;
        var bodies = g.bodiesBeside(from, radius);
        while (bodies.next()) |body| {
            const gap = from.subtract(body.pos);
            const approach = calc.dotXZ(gap, delta);
            if (approach >= 0) continue;
            const clearance = calc.dotXZ(gap, gap) - body.reach * body.reach;
            if (clearance <= 0) return from;
            const discriminant = approach * approach - step_sq * clearance;
            if (discriminant > 0) stop = @min(stop, (-approach - @sqrt(discriminant)) / step_sq);
        }
        if (stop >= 1) return next;
        const clipped = offset(from, delta, stop);
        return if (area.fitsAt(clipped, radius)) clipped else from;
    }

    fn restoreBody(g: *Game, area: *arena.Arena) void {
        if (!g.compact_body or g.action == .roll or g.state == .dead or g.resting != null) return;
        const candidate = area.move(g.pos, g.pos);
        if (!area.fitsAt(candidate, arena.actor_radius)) return;
        var bodies = g.bodiesBeside(candidate, arena.actor_radius);
        while (bodies.next()) |body| {
            if (calc.distSquaredXZ(candidate, body.pos) < body.reach * body.reach) return;
        }
        g.pos = candidate;
        g.compact_body = false;
    }

    // One tick on the pursuit budget already granted, so a frame's catch-up ticks share one budget.
    pub fn advanceTick(g: *Game, input: Input, area: *arena.Arena) void {
        g.advanceScriptedTick(input, area, null, false);
    }

    pub fn advanceScriptedTick(g: *Game, input: Input, area: *arena.Arena, map: ?*const @import("world.zig").World, held: bool) void {
        defer g.vision.climbing = g.climb != null;
        if (g.action.strike() != null) {
            if (g.attack_roots) |*roots| {
                std.mem.copyBackwards(V, roots[1..], roots[0 .. roots.len - 1]);
                roots[0] = g.pos;
            }
        }
        var checked: ?struct { index: usize, hero: V, foe: V } = null;
        defer {
            const unchanged = if (checked) |lock|
                g.state == .playing and g.target == lock.index and g.foes[lock.index].hp > 0 and !g.foes[lock.index].buried() and
                    std.meta.eql(lock.hero, g.pos) and std.meta.eql(lock.foe, g.foes[lock.index].pos)
            else
                false;
            if (!unchanged) g.refreshTarget(area);
            g.motion.trackElevation(g.lockElevation(), tick);
        }
        const before = g.pos;
        const heading = g.face;
        var walking = false;
        defer {
            if (g.climb == null) {
                area.settle(&g.pos, &g.fall, tick);
                g.restoreBody(area);
            }
            const gait_before = g.motion.gait;
            g.motion.step(v(g.pos.x - before.x, 0, g.pos.z - before.z), g.face, heading, walking, g.guard, if (g.action == .roll) calc.arch(g.actionProgress()) else 0, g.time, tick);
            if (g.climb == null and g.state == .playing and g.resting == null) g.heroWade(before, gait_before, area);
        }
        if (g.climb != null) g.velocity = zero;
        g.time += tick;
        area.advanceGates(tick);
        const bridge_landings = area.advanceBridges(tick);
        var occupied_ladders = arena.OccupiedLadders.initEmpty();
        if (area.dropBoulders().len != 0 and area.groundMap().ladders.len != 0) {
            if (g.climb) |climb| occupied_ladders.set(climb.ladder);
            for (&g.foes) |*foe| if (foe.climb) |climb| {
                occupied_ladders.set(climb.ladder);
            };
        }
        const boulder_landings = area.advanceBouldersWithClimbers(if (g.state == .playing) g.pos else null, occupied_ladders, tick);
        var remaining = g.items.len;
        while (remaining > 0) {
            remaining -= 1;
            const pickup = g.items.constSlice()[remaining];
            if (pickup.dropped and pickup.collected != null and pickup.opacity(g.time) == 0) _ = g.items.swapRemove(remaining);
        }
        g.weather.advance(tick, g.pos);
        for (g.birds.slice()) |*bird| bird.update(g.pos, tick, area);
        for (g.rats.slice()) |*rat| rat.update(g.pos, tick, area);
        for (g.schools.slice()) |*school| school.update(area.groundMap());
        g.stirMurk(area);
        g.fx.update(tick, area);
        countDown(&g.flash);
        countDown(&g.stamina_flash);
        countDown(&g.mana_flash);
        countDown(&g.dry_bow);
        if (!held) g.startled = @max(0, g.startled - 3 * tick);
        if (g.cave_frame) |*frame| {
            frame.weight = calc.approach(frame.weight, if (held) 1 else 0, 2.5 * tick, 3.5 * tick);
            if (frame.weight == 0) g.cave_frame = null;
        }
        if (g.canSwapEquipment()) if (g.pending_loadout) |loadout| g.editLoadout(loadout);
        defer g.updateHeldItems();
        g.shake = @max(0, g.shake - shake_decay * tick);
        g.motor_low = @max(0, g.motor_low - 3.2 * tick);
        g.motor_high = @max(0, g.motor_high - 5.2 * tick);
        var landed = bridge_landings.iterator(.{});
        while (landed.next()) |i| g.bridgeImpact(area.bridges()[i], area);
        for (area.dropBoulders()) |*boulder| {
            if (!boulder.shedsDust(tick)) continue;
            const foot = boulder.pose(area.groundMap()).foot;
            const ground_y = area.floorAt(foot.x, foot.z);
            if (foot.y <= ground_y + 0.50) {
                const ground = v(foot.x, ground_y, foot.z);
                g.fx.burst(.landing_dust, ground, zero, 7, 0.67);
                g.fx.burst(.cave_smoke, ground, zero, 3, 0.43);
            } else {
                g.fx.burstAt(.stone_chip, foot, zero, 4, 0.75);
            }
        }
        var boulders_landed = boulder_landings.iterator(.{});
        while (boulders_landed.next()) |i| {
            const boulder = &area.dropBoulders()[i];
            const at = boulder.impactPoint();
            if (boulder.roll != null) {
                g.fx.burstScaled(.landing_dust, at, zero, 19, 1.4, 1.4);
                g.fx.burst(.stone_chip, at, zero, 12, 1.55);
                g.fx.burst(.cave_smoke, at, zero, 12, 0.95);
                g.groundImpact(at, 2.7, 0.48);
            } else {
                g.fx.burst(.landing_dust, at, zero, 14, 0.7);
                g.quake(at, 0.82);
            }
        }
        countDown(&g.feedback_time);
        if (g.feedback_time == 0) g.feedback = .none;
        drift(&g.pos, &g.velocity, 10, area, g);
        for (&g.foes, &g.foe_trails) |*f, *trail| {
            if (f.hp == 0 and f.slain == null and f.flash == 0 and f.heal_motes == 0) {
                if (trail.len != 0) trail.len = 0;
                continue;
            }
            trail.record(f);
            countDown(&f.flash);
            countDown(&f.heal_motes);
            if (f.hp == 0) {
                const age = if (f.slain) |*seconds| seconds else continue;
                const previous_age = age.*;
                age.* += tick;
                if (f.family() == .slime and previous_age < slime_model.shudder_time) {
                    const spit_age = @min(age.*, slime_model.shudder_time);
                    if (@floor(spit_age / slime_model.spit_interval) > @floor(previous_age / slime_model.spit_interval)) g.spitGoo(f);
                }
                if (age.* >= f.corpseHold() + f.corpseFade()) f.slain = null;
            }
            if (f.kind == .twinned_centipede) {
                if (f.centipede_motion == null) f.centipede_motion = Centipede.init(f, area);
                const c = &f.centipede_motion.?;
                if (f.slain) |age| g.writhe(f, c, age, area);
                c.settle(f, area);
                continue;
            }
            drift(&f.pos, &f.velocity, 8, area, null);
            if (!f.tune().sac and f.climb == null) area.settle(&f.pos, &f.fall, tick);
        }
        g.kindleCrystals();
        if (g.state == .dead) {
            g.advanceProjectiles(before, area, false);
            g.death_age = @min(fall_time + death_hold, g.death_age + tick);
            return;
        }
        if (g.resting != null) {
            g.advanceProjectiles(before, area, false);
            g.advanceRest(input, area);
            walking = false;
            return;
        }
        if (g.damage_tip.delay_ticks) |delay| {
            g.damage_tip.delay_ticks = delay -| 1;
            if (delay <= 1 and g.action != .stagger) {
                g.damage_tip.delay_ticks = null;
                g.damage_tip.seen = true;
                g.damage_tip.active = true;
                return;
            }
        }
        g.ailments.poison_buildup.decay();
        g.ailments.bleed_buildup.decay();
        g.sufferPoison();
        g.sufferBleeding();
        if (g.state != .playing) return;
        if (wadingAt(g.pos, area)) |water| {
            if (water.kind == .murkwater) g.ailments.addPoison(environmental_poison, murkwater_buildup_per_second * tick);
        }
        g.advanceGas(area);
        if (g.state != .playing) return;
        if (input.interact and g.climb == null) {
            g.interact(area, map);
            if (g.climb != null) return;
        }
        if (g.resting != null or g.cave_request != null or g.script.active or g.script.wake != null) return;
        if (input.cycle_flask) g.selected_flask = if (g.selected_flask == .life) .mana else .life;
        g.shedSpores();

        countDown(&g.rest);
        countDown(&g.queue_time);
        if (g.queue_time == 0 and g.queued != .idle) g.clearQueue();
        if (g.queued_charge) |*charge| if (charge.phase == .drawing and charge.released(input)) {
            charge.phase = .committed;
            if (charge.releaseAim(input)) |aim| g.queue_direction = calc.directionOrFacing(aim, g.queue_direction);
        };
        countDown(&g.chain);
        g.refreshTarget(area);
        if (g.target) |i| checked = .{ .index = i, .hero = g.pos, .foe = g.foes[i].pos };
        if (input.toggle_lock) {
            g.setTarget(if (g.target == null) g.nearestTarget(area) else null);
        } else if (g.target) |i| {
            if (input.cycle_target != 0) g.switchTarget(i, input.cycle_target > 0, area) else if (input.flick_target) |direction| g.flickTarget(i, direction, area);
        }
        const locked_aim = g.lockedFacing(g.face);
        const aim = locked_aim orelse input.facingDirection();
        if ((input.swap_weapon or input.swap_left) and g.canSwapEquipment()) {
            var loadout = g.loadout;
            if (input.swap_weapon) loadout.cycle(.right);
            if (input.swap_left) loadout.cycle(.left);
            if (!std.meta.eql(loadout, g.loadout)) g.editLoadout(loadout);
        }
        var request = input.requestedAction();
        var charge_source: ?Charge.Source = if (request == .heavy) .heavy else null;
        var gear = g.attackGear();
        if (request == .parry) {
            if (g.loadout.wielded(.left) == .sword) {
                gear = .{ .item = .sword, .left = true };
                request = .heavy;
            } else if (!g.canGuard()) {
                request = .idle;
            }
        }
        if (request == .idle) if (g.offHandAttack(input)) |off_hand| {
            gear = off_hand;
            request = .swing;
            charge_source = .off_hand;
        };
        if (request == .swing or request == .heavy) request = switch (gear.item) {
            .sword, .mace, .poleaxe, .spear => request,
            .bow => if (request == .heavy) .charged_shot else .quick_shot,
            .wand, .staff => .cast,
            .buckler, .empty => .idle,
        };
        if (request != .idle and (request != .parry or g.climb == null)) {
            g.queued = request;
            g.queued_charge = if (request == .charged_shot or request == .cast)
                (if (charge_source) |source| .{ .source = source } else null)
            else null;
            g.queued_weapon = gear.item;
            g.queued_left = gear.left;
            g.queue_warned = false;
            g.queue_time = if (request == .swing and g.action == .swing) g.timer + queue_window else queue_window;
            var free_direction = if (input.combat_press) |press| press.direction else input.combatDirection();
            if (g.queued_charge) |*charge| {
                if (!charge.held(input)) {
                    charge.phase = .committed;
                    if (charge.releaseAim(input)) |release_aim| free_direction = calc.directionOrFacing(release_aim, free_direction);
                }
            }
            const directional_roll = if (input.combat_press) |press| press.moving_roll else input.movingRoll();
            g.queue_direction = if (directional_roll) free_direction else locked_aim orelse free_direction;
        }
        g.guard = g.canGuard() and g.climb == null and g.action == .idle and input.guardActive();
        if (g.stamina <= 0) g.sprint_exhausted = true;
        if (g.stamina >= sprint_recovery) g.sprint_exhausted = false;
        const denied_run = g.action == .idle and input.run and !g.guard and g.sprint_exhausted and input.moving();
        if (denied_run and !g.sprint_denied) g.warnStamina();
        g.sprint_denied = denied_run;
        var action_input = input;
        if (g.climb) |*c| {
            if (input.move.z != 0) {
                c.up = input.move.z < 0;
                if (area.climbStep(c, &g.pos, &g.face, tick)) g.climb = null;
            }
        } else if (g.action == .idle or g.action == .drink) {
            g.face = calc.directionOrFacing(aim, g.face);
            if (g.queued.shot() != null and g.arrows == 0) {
                g.refuse(&g.dry_bow, refused_kick);
                g.clearQueue();
            }
            if (g.queued == .cast and (g.memorized == null or g.mana < cast_mana or g.firebolts.len == g.firebolts.capacity())) {
                g.refuse(&g.mana_flash, refused_kick);
                g.clearQueue();
            }
            const stamina_cost = cost(g.queued, g.queued_weapon);
            if (g.queued != .idle and g.stamina < stamina_cost and !g.queue_warned) {
                g.warnStamina();
                g.queue_warned = true;
            }
            if (g.queued != .idle and g.stamina >= stamina_cost) {
                const attack_direction = if (g.queued == .roll) g.queue_direction else locked_aim orelse g.queue_direction;
                g.face = calc.directionOrFacing(attack_direction, g.face);
                g.startWith(g.queued, g.queued_weapon, g.queued_left, g.queued_charge);
                action_input.heavy_release_aim = null;
                action_input.guard_release_aim = null;
                g.clearQueue();
            } else if (g.action == .idle and !(input.drink_flask and g.beginDrink())) {
                const velocity = input.moveVelocity(g.guard, !g.sprint_exhausted);
                const next = g.moveHero(g.pos, offset(g.pos, velocity, tick), area);
                if (input.run and !g.guard and !g.sprint_exhausted) {
                    const distance = distXZ(g.pos, next);
                    if (distance > arena.touch_eps) {
                        g.stamina = @max(0, g.stamina - distance * (run_cost / hero_motion.sprint_speed));
                        g.rest = sprint_rest;
                    }
                }
                g.pos = next;
                walking = input.moving();
            }
        }
        if (g.rest == 0) g.stamina = @min(g.stats.maxStamina(), g.stamina + g.stats.staminaRegen(g.guard) * tick);
        if (g.action != .cast and request != .cast) g.mana = @min(g.stats.maxMana(), g.mana + g.stats.manaRegen() * tick);
        g.advanceAction(action_input, &walking, area);
        if (g.state != .playing) return;
        g.advanceProjectiles(before, area, true);
        if (g.state != .playing) return;
        var enemy_close = false;
        for (&g.foes, 0..) |*f, i| {
            if (f.hp == 0) continue;
            const from = f.pos;
            const stride = f.stride;
            g.advanceFoe(f, area);
            if (g.state != .playing) return;
            if (f.hp == 0) continue;
            g.wadeSplash(&f.splash_distance, from, f.pos, area);
            const striding = if (f.kind == .twinned_centipede)
                f.stride != stride
            else
                (f.state == .chase or f.state == .returning or (f.state == .dash and f.kind == .golem)) and distXZ(from, f.pos) > 0;
            f.pace = calc.approach(f.pace, if (striding) 1 else 0, pace_rate * tick, pace_rate * tick);
            if (f.kind == .spine_spitter) {
                if (f.fall != 0) {
                    f.mucus_tail = null;
                } else if (striding and f.dripDue(distXZ(from, f.pos))) {
                    const trail = offset(f.pos, f.face, -0.70 * spitter.scale);
                    f.mucus_tail = if (sameLevel(f.pos, area.grounded(trail))) g.fx.mucus(f.mucus_tail, trail, f.face, spitter.scale, f.tune().fluid, g.time, area) else null;
                    f.drip_distance = 0.24 * spitter.scale;
                }
            }
            const rule = f.tune();
            const max_spacing = foeSpacing(rule.girth, max_foe_girth);
            const jointed = f.centipede_motion != null;
            for (g.foes[0..i]) |*other| {
                if (other.hp == 0) continue;
                const other_jointed = other.centipede_motion != null;
                if (jointed and other_jointed) continue;
                if (!jointed and !other_jointed and
                    (@abs(f.pos.x - other.pos.x) >= max_spacing or @abs(f.pos.z - other.pos.z) >= max_spacing)) continue;
                const their_rule = other.tune();
                const spacing = foeSpacing(rule.girth, their_rule.girth);
                if (jointed) {
                    if (other.climb == null) keepClear(f, &other.pos, spacing, their_rule.sac, area, null);
                } else if (other_jointed) {
                    if (f.climb == null) keepClear(other, &f.pos, spacing, rule.sac, area, null);
                } else {
                    const share = separationShare(f.climb, other.climb, 0.5) orelse continue;
                    separate(&f.pos, &other.pos, spacing, share, rule.sac, their_rule.sac, area, null);
                }
            }
            if (jointed) {
                if (g.climb == null) keepClear(f, &g.pos, g.bodyRadius() + rule.girth, false, area, g);
            } else if (separationShare(f.climb, g.climb, 0.78)) |share| {
                separate(&f.pos, &g.pos, g.bodyRadius() + rule.girth, share, rule.sac, false, area, g);
            }
            if (!g.dodge_tip.seen and !enemy_close and !f.buried() and (f.state == .chase or f.state == .crouch or f.state == .dash or f.state == .windup) and
                sameLevel(f.pos, g.pos) and distXZ(f.pos, g.pos) <= dodge_tip_range and clearTorso(f.pos, g.pos, area))
            {
                enemy_close = true;
            }
        }
        if (enemy_close) g.dodge_tip = .{ .seen = true, .active = true };
    }

    fn actionWeight(action: Action, item: Weapon) ?Weight {
        return strikeWeight(item, action) orelse if (action.shot()) |shot| shot.weight else null;
    }

    fn cost(action: Action, item: Weapon) f32 {
        if (actionWeight(action, item)) |w| return w.cost;
        return switch (action) {
            .roll => roll_cost,
            .cast => cast_stamina,
            else => 0,
        };
    }

    pub fn start(g: *Game, action: Action) void {
        const gear = g.attackGear();
        g.startWith(action, gear.item, gear.left, if (action == .charged_shot) .{ .source = .heavy, .phase = .committed } else null);
    }

    fn startWith(g: *Game, action: Action, item: Weapon, left: bool, charge: ?Charge) void {
        g.beginAction(action, item, left, charge);
        g.stamina -= cost(action, item);
        if (action == .cast) g.mana -= cast_mana;
        g.rest = g.duration + action_recovery_delay;
        if (action == .roll) {
            g.compact_body = true;
            g.roll_heading = g.face;
            g.fx.burst(.dust, g.pos, offset(zero, g.face, -1), 8, 0.55);
        }
    }

    fn beginAction(g: *Game, action: Action, item: Weapon, left: bool, charge: ?Charge) void {
        if (action.strike() != null) g.attack_roots = @as([trail_ticks]V, @splat(g.pos));
        const duration: f32 = if (actionWeight(action, item)) |w| w.time else switch (action) {
            .roll => roll_time,
            .parry => parry_duration,
            .stagger => stagger_time,
            .drink => drink_time,
            .cast => cast_time,
            else => unreachable,
        };
        g.cut = if (action == .swing and g.chain > 0 and g.cut == .fore) .back else .fore;
        g.chain = 0;
        g.action = action;
        g.drinking = null;
        g.bridge_chop = null;
        g.charge = charge;
        g.attack_weapon = item;
        g.attack_left = left and (action.strike() != null or action == .cast);
        g.timer = duration;
        g.duration = duration;
        g.struck = .initEmpty();
        g.struck_vines = .initEmpty();
        g.guard = false;
        g.parry_spent = false;
    }

    fn advanceAction(g: *Game, input: Input, walking: *bool, area: *arena.Arena) void {
        if (g.action == .idle) return;
        if (g.charge) |*charge| {
            const aim = if (charge.phase == .committed) zero else charge.releaseAim(input) orelse input.aim;
            if (charge.phase == .drawing and charge.released(input)) charge.phase = .committed;
            g.face = g.lockedFacing(g.face) orelse calc.directionOrFacing(aim, g.face);
            g.pos = g.moveHero(g.pos, offset(g.pos, input.velocityAt(hero_motion.guard_speed), tick), area);
            walking.* = input.moving();
        }
        const before = g.actionProgress();
        countDown(&g.timer);
        const progress = g.actionProgress();
        switch (g.action) {
            .roll => {
                const exit = calc.ease(progress, 0.27, roll_exit_end);
                const stride = input.moveVelocity(g.canGuard() and input.guardActive(), !g.sprint_exhausted and g.stamina > 0);
                const forward = rl.math.vector3Scale(g.roll_heading, 11.8);
                if (progress >= roll_turn_start) {
                    const desired = g.lockedFacing(g.roll_heading) orelse input.facingDirection();
                    const aim = calc.directionOrFacing(desired, g.roll_heading);
                    const turn = @abs(calc.angleXZ(g.roll_heading, aim)) * calc.ease(progress, roll_turn_start, 0.98);
                    g.face = turnToward(g.roll_heading, aim, turn);
                }
                const velocity = rl.math.vector3Lerp(forward, stride, exit);
                g.pos = g.moveHero(g.pos, offset(g.pos, velocity, tick), area);
                walking.* = progress >= roll_recovery_start and input.moving();
            },
            .swing, .heavy => {
                const heavy = g.action == .heavy;
                const swing_arc: f32 = if (heavy) 0.42 else 0.02;
                const w = strikeWeight(g.attack_weapon, g.action).?;
                const lunge_from = w.contact - 0.19;
                const lunge_to = w.contact + 0.11;
                const push = calc.ease(progress, lunge_from, lunge_to) - calc.ease(before, lunge_from, lunge_to);
                if (push > 0) g.pos = g.moveHero(g.pos, offset(g.pos, g.face, w.advance * push), area);
                const crossing = before < w.contact and progress >= w.contact;
                if (crossing) {
                    g.motor_high = @max(g.motor_high, w.rumble);
                    if (g.bridge_chop orelse g.nearbyBridge(area, swing_arc)) |i| {
                        area.fellBridge(i);
                        g.jolt(.{ .shake = 0, .low = 0.45, .high = 0.55 });
                    }
                }
                const spear = g.attack_weapon == .spear;
                const active = if (heavy and !spear) progress >= melee.heavy_active_start and before < melee.heavy_end else crossing;
                if (active and g.bridge_chop == null) {
                    const breath = g.motion.breathLift();
                    const blade = melee.CuttingEdge.forAttack(g.pos, g.face, g.attack_weapon, progress, heavy, g.attack_left, breath);
                    const reach = light_reach + (if (g.attack_weapon == .poleaxe) @as(f32, 0.55) else 0);
                    for (&g.foes, 0..) |*f, i| {
                        if (f.hp == 0 or g.struck.isSet(i)) continue;
                        const girth = f.tune().girth;
                        for (f.contacts()) |pos| {
                            const hit = if (blade) |edge| edge.touches(pos, girth, area) else torsoStrike(g.pos, g.face, pos, reach + girth - arena.actor_radius, swing_arc, area);
                            if (!hit) continue;
                            g.strike(i, g.action, pos, area);
                            break;
                        }
                    }
                    if (g.attack_weapon == .sword or g.attack_weapon == .poleaxe) g.cutVines(heavy, area);
                }
            },
            .quick_shot, .charged_shot, .cast => projectile: {
                const shot = g.action.shot();
                const contact = if (shot) |profile| profile.weight.contact else cast_release;
                const held = if (g.charge) |charge| charge.phase == .held else false;
                if (before < contact or held) {
                    if (shot != null) {
                        g.face = g.lockedFacing(g.face) orelse g.face;
                        g.aimBow();
                    }
                    if (progress >= contact or held) {
                        if (g.charge) |*charge| {
                            if (charge.phase != .committed and !charge.released(input)) {
                                charge.phase = .held;
                                g.timer = g.duration * (1 - contact);
                                g.rest = @max(g.rest, g.timer + action_recovery_delay);
                                break :projectile;
                            }
                        }
                        g.charge = null;
                        if (shot) |w| g.fireArrow(w, area) else {
                            g.face = g.lockedFacing(g.face) orelse g.face;
                            g.fireSpell(area);
                        }
                    }
                }
            },
            .drink => if (g.timer == 0) {
                if (g.drinking) |flask| g.finishDrink(flask);
            },
            .idle, .stagger, .parry => {},
        }
        if (g.timer == 0) {
            if (g.action == .swing) g.chain = chain_window;
            g.endAction();
        }
    }

    fn cutVines(g: *Game, heavy: bool, area: *arena.Arena) void {
        for (g.caves.slice(), 0..) |*c, i| {
            if (c.hp == 0 or g.struck_vines.isSet(i) or !caveFront(c.at, g.pos)) continue;
            const target = c.at.target();
            const lateral = v(c.at.into.z, 0, -c.at.into.x);
            const offset_x = std.math.clamp(dot(g.pos.subtract(target), lateral), -c.at.half, c.at.half);
            const touch = target.add(lateral.scale(offset_x));
            if (!torsoStrike(g.pos, g.face, touch, light_reach, if (heavy) 0.58 else 0.02, area)) continue;
            g.struck_vines.set(i);
            c.hp = if (heavy) 0 else c.hp - 1;
            c.hit = g.time;
            g.impact(if (heavy) .heavy_hit else .hit);
        }
    }

    fn strike(g: *Game, index: usize, action: Action, contact: V, area: *arena.Arena) void {
        const w = strikeWeight(g.attack_weapon, action).?;
        const damage = g.stats.weaponDamage(g.attack_weapon, w.damage);
        g.struck.set(index);
        g.landWeaponHit(index, w.hit, damage, contact, calc.dirXZ(g.pos, g.foes[index].pos), if (action == .heavy) .heavy_hit else .hit, area);
    }

    fn landWeaponHit(g: *Game, index: usize, effect: HitEffect, damage: u8, contact: V, direction: V, landed: Feedback, area: *arena.Arena) void {
        const f = &g.foes[index];
        const t = f.tune();
        if (t.sac) {
            g.defeat(f, area);
            g.impact(landed);
            return;
        }
        f.wound(damage);
        f.velocity = offset(f.velocity, direction, effect.knockback * t.knockback_scale);
        f.climb = null;
        if (f.hp != 0) f.daze(effect.stun);
        _ = g.resolveWound(index, direction, area);
        g.fx.burst(fx.fluidKind(t.fluid), f.pos, direction, effect.spray, effect.spray_power);
        if (f.centipede_motion != null) {
            for (0..4) |_| g.fx.drip(contact, 0.3, t.fluid);
        }
        if (t.spores) g.fx.burst(.spore, f.pos, zero, 5, 0.4);
        g.fx.stain(f.pos, direction, effect.stain, t.fluid, area);
        g.impact(landed);
    }

    fn fireArrow(g: *Game, shot: *const BowShot, area: *arena.Arena) void {
        if (g.arrows == 0) return;
        g.arrows -= 1;
        g.motor_high = @max(g.motor_high, shot.weight.rumble);
        const dir = g.bow_direction;
        const nock = bow.nockAt(g.bowShelf(), dir, shot.pull);
        const bore = v(g.pos.x, nock.y, g.pos.z);
        if (!area.clearStrike(bore, nock)) {
            g.sparksAt(Flight.coveredTip(bore, nock, area), dir.negate(), arrow_sparks);
            return;
        }
        g.shots.appendAssumeCapacity(.{ .flight = .{ .tip = nock, .dir = dir }, .shot = shot });
    }

    fn sparksAt(g: *Game, at: V, dir: V, sparks: Sparks) void {
        g.fx.burstAt(.spark, at, dir, sparks.count, sparks.power);
    }

    fn advanceProjectiles(g: *Game, before: V, area: *arena.Arena, can_hit: bool) void {
        g.advanceArrows(area, can_hit);
        g.advanceFirebolts(area, can_hit);
        g.advanceSpines(before, area, can_hit);
    }

    fn advanceArrows(g: *Game, area: *arena.Arena, can_hit: bool) void {
        var i = g.shots.len;
        while (projectiles.nextFlying(&g.shots, &i, Arrow.fade_time)) |arrow| {
            const shot = arrow.shot;
            switch (arrow.advance(if (can_hit) &g.foes else &.{}, area)) {
                .clear => {},
                .cover => g.sparksAt(arrow.flight.tip, arrow.flight.dir.negate(), arrow_sparks),
                .foe => |hit| {
                    const direction = calc.dirXZ(zero, arrow.flight.dir);
                    const weight = shot.weight;
                    g.landWeaponHit(hit.index, weight.hit, g.stats.weaponDamage(.bow, weight.damage), hit.contact.pos, direction, shot.feedback, area);
                },
            }
        }
    }

    fn fireSpell(g: *Game, area: *arena.Arena) void {
        const bore = g.pos.add(v(0, torso_y, 0));
        const tip = bore.add(g.face.scale(0.55));
        const dir = g.aimProjectile(tip, -0.055);
        if (!area.clearStrike(bore, tip)) {
            g.sparksAt(Flight.coveredTip(bore, tip, area), dir.negate(), bolt_sparks);
            return;
        }
        const damage = g.stats.weaponDamage(g.attack_weapon, if (g.attack_weapon == .staff) staff_bolt_damage else wand_bolt_damage);
        g.firebolts.appendAssumeCapacity(.{ .flight = .{ .tip = tip, .dir = dir }, .damage = damage });
    }

    fn advanceFirebolts(g: *Game, area: *arena.Arena, can_hit: bool) void {
        var i = g.firebolts.len;
        while (projectiles.nextFlying(&g.firebolts, &i, Firebolt.fade_time)) |bolt| {
            const result = bolt.advance(if (can_hit) &g.foes else &.{}, area);
            if (result == .clear) continue;
            g.sparksAt(bolt.flight.tip, bolt.flight.dir.negate(), bolt_sparks);
            if (result == .foe) {
                const hit = result.foe;
                g.landWeaponHit(hit.index, light_projectile_hit, bolt.damage, hit.contact.pos, calc.dirXZ(zero, bolt.flight.dir), .hit, area);
            }
        }
    }

    fn spitGoo(g: *Game, f: *const Foe) void {
        const size = f.tune().size;
        g.fx.burstScaled(fx.fluidKind(f.tune().fluid), v(f.pos.x, f.pos.y + slime_model.spitHeight(size), f.pos.z), zero, slime_model.spit_count, slime_model.spit_power, slime_model.spit_chunk * size);
    }

    fn fireSpine(g: *Game, f: *const Foe, area: *arena.Arena) void {
        const tip = f.spitterPose(g.time).muzzle();
        const dir = v(f.face.x * @cos(f.spine_pitch), @sin(f.spine_pitch), f.face.z * @cos(f.spine_pitch));
        const bore = v(f.pos.x, tip.y, f.pos.z);
        if (!area.clearStrike(bore, tip)) return;
        g.spines.appendAssumeCapacity(.{ .flight = .{ .tip = tip, .dir = dir } });
        g.sparksAt(tip, dir, spine_launch_sparks);
    }

    fn advanceSpines(g: *Game, before: V, area: *arena.Arena, can_hit: bool) void {
        var i = g.spines.len;
        while (projectiles.nextFlying(&g.spines, &i, Spine.vanish)) |spine| {
            const target: ?Spine.Target = if (can_hit and g.state == .playing and g.vulnerable()) .{ .before = before, .now = g.pos } else null;
            switch (spine.advance(target, area)) {
                .clear => {},
                .cover => g.sparksAt(spine.flight.tip, spine.flight.dir.negate(), spine_cover_sparks),
                .hero => {
                    g.sparksAt(spine.flight.tip, spine.flight.dir.negate(), spine_hit_sparks);
                    const away = calc.dirXZ(zero, spine.flight.dir);
                    g.receiveHit(null, spine_blow.damage, away, false, .{}, area);
                },
            }
        }
    }

    fn defeat(g: *Game, f: *Foe, area: *arena.Arena) void {
        f.hp = 0;
        f.climb = null;
        g.souls +|= f.tune().souls;
        if (f.tune().drop_odds) |odds| if (g.stats.rollsDrop(odds, g.drop_luck.random())) {
            const pos = v(f.pos.x, area.walkingHeight(f.pos), f.pos.z);
            g.items.appendAssumeCapacity(.{ .pos = pos, .born = g.time, .dropped = true });
        };
        if (f.tune().sac) {
            f.velocity = zero;
            g.fx.rupture(f.pos, bloat_model.burst_height, bloat_model.burst_radius);
            // Gas outlives a reused enemy slot.
            for (&g.gas) |*cloud| {
                if (cloud.remaining != 0) continue;
                cloud.* = .{
                    .pos = v(f.pos.x, area.groundMap().top(f.pos.x, f.pos.z), f.pos.z),
                    .remaining = GasCloud.lifetime,
                    .seed = g.fx.random().int(u32),
                };
                break;
            } else unreachable;
        } else {
            f.slain = 0;
            f.fate = g.fx.random().int(u32);
            g.fx.burst(if (f.tune().fluid == .blood) .ember else fx.fluidKind(f.tune().fluid), f.pos, zero, 12, 0.85);
        }
    }

    fn wadingAt(pos: V, area: *const arena.Arena) ?arena.terrain.Ground.Shallows {
        const water = area.groundMap().shallowsAt(pos.x, pos.z) orelse return null;
        return if (pos.y < water.surface - 0.01) water else null;
    }

    fn heroWade(g: *Game, before: V, gait_before: f32, area: *const arena.Arena) void {
        const water = wadingAt(g.pos, area) orelse return;
        const direction = calc.dirXZ(before, g.pos);
        if (direction.x == 0 and direction.z == 0 and before.y - g.pos.y <= arena.touch_eps) return;
        const entered = wadingAt(before, area) == null;
        const gait = g.motion.gait;
        const planted = gait < gait_before or (gait_before < 0.5 and gait >= 0.5);
        if (!entered and !planted) return;
        const side: f32 = if (gait < 0.5) 1 else -1;
        const foot = g.pos.add(calc.leftXZ(g.face).scale(side * 0.17)).add(direction.scale(0.18));
        if (wadingAt(foot, area)) |underfoot| {
            g.fx.wade(v(foot.x, arena.floor_y + underfoot.surface, foot.z), underfoot.kind);
        } else if (entered) {
            g.fx.wade(v(g.pos.x, arena.floor_y + water.surface, g.pos.z), water.kind);
        }
    }

    fn wadeSplash(g: *Game, next_step: *f32, before: V, pos: V, area: *const arena.Arena) void {
        if (before.x == pos.x and before.y == pos.y and before.z == pos.z) return;
        const water = wadingAt(pos, area) orelse {
            next_step.* = 0;
            return;
        };
        const distance = distXZ(before, pos);
        if (distance <= arena.touch_eps and before.y - pos.y <= arena.touch_eps) return;
        if (wadingAt(before, area) == null) next_step.* = 0;
        next_step.* -= distance;
        if (next_step.* > 0) return;
        next_step.* = splash_spacing;
        g.fx.wade(v(pos.x, arena.floor_y + water.surface, pos.z), water.kind);
    }

    fn murkSurface(ground: *const arena.terrain.Ground, x: f32, z: f32) ?f32 {
        return if (ground.waterKindAt(x, z) == .murkwater) ground.top(x, z) else null;
    }

    // Samples one spot near the hero each tick, so bubbles come at `belch_rate` over the murkwater in reach.
    fn stirMurk(g: *Game, area: *const arena.Arena) void {
        const rng = g.murk_stir.random();
        if (rng.float(f32) >= belch_rate * std.math.pi * belch_reach * belch_reach * tick) return;
        const angle = calc.between(rng, 0, std.math.tau);
        const r = belch_reach * @sqrt(rng.float(f32));
        const x = g.pos.x + r * @cos(angle);
        const z = g.pos.z + r * @sin(angle);
        const ground = area.groundMap();
        const surface = murkSurface(ground, x, z) orelse return;
        const clear = fx.Belch.sizes[1] * 1.3;
        for ([_][2]f32{ .{ clear, 0 }, .{ -clear, 0 }, .{ 0, clear }, .{ 0, -clear } }) |o| {
            const edge = murkSurface(ground, x + o[0], z + o[1]) orelse return;
            if (edge != surface) return;
        }
        g.fx.belch(v(x, arena.floor_y + surface, z));
    }

    fn advanceGas(g: *Game, area: *arena.Arena) void {
        for (&g.gas) |*cloud| {
            if (cloud.remaining == 0) continue;
            cloud.remaining -= 1;
            if (cloud.remaining == 0 or cloud.remaining % GasCloud.interval != 0) continue;
            if (g.hp != 0 and cloud.covers(g.pos, area)) {
                g.loseHealth(GasCloud.damage);
                g.ailments.addPoison(environmental_poison, GasCloud.poison_dose);
                if (g.hp == 0) g.die();
            }
            var newborn = std.StaticBitSet(foe_slots).initEmpty();
            for (&g.foes, 0..) |*foe, i| {
                if (foe.hp == 0 or newborn.isSet(i)) continue;
                for (foe.contacts()) |contact| {
                    if (!cloud.covers(contact, area)) continue;
                    if (g.hurtFoeFrom(i, GasCloud.foe_damage, cloud.pos, area)) |child| newborn.set(child);
                    break;
                }
            }
        }
    }

    fn hurtFoeFrom(g: *Game, i: usize, damage: u8, source: V, area: *arena.Arena) ?usize {
        const foe = &g.foes[i];
        foe.wound(damage);
        return g.resolveWound(i, faceToward(source, foe.pos, foe.face), area);
    }

    fn resolveWound(g: *Game, i: usize, direction: V, area: *arena.Arena) ?usize {
        const foe = &g.foes[i];
        if (foe.hp == 0) {
            g.defeat(foe, area);
            return null;
        }
        return g.split(i, direction, area);
    }

    fn sufferPoison(g: *Game) void {
        if (!g.poisoned()) return;
        const ailments = &g.ailments;
        countDown(&ailments.poison);
        g.loseHealth(accrue(&ailments.poison_debt, ailments.venom.per_second));
        if (@mod(g.time, 0.16) < tick) g.fx.burst(.bubble, g.pos, zero, 1, 0.25);
        if (!g.poisoned()) ailments.poison_debt = 0;
        if (g.hp == 0) g.die();
    }

    const heartbeat: f32 = 0.38;

    fn sufferBleeding(g: *Game) void {
        const ailments = &g.ailments;
        if (ailments.bleeding == 0 or g.hp == 0) return;
        const strength = calc.ramp(ailments.bleeding, 0, ailments.gash.duration);
        countDown(&ailments.bleeding);
        g.loseHealth(accrue(&ailments.bleed_debt, ailments.gash.per_second));
        ailments.spurt -= tick;
        if (ailments.spurt <= 0) {
            ailments.spurt += heartbeat;
            const angle = g.fx.random().float(f32) * std.math.tau;
            const side = v(@cos(angle), 0, @sin(angle));
            g.fx.spurt(offset(g.pos, side, 0.16).add(v(0, 0.95, 0)), side, 0.9 + 0.8 * strength);
        }
        if (ailments.bleeding == 0) {
            ailments.bleed_debt = 0;
            ailments.spurt = 0;
        }
        if (g.hp == 0) g.die();
    }

    // Whole points of health lost this tick, carrying the remainder.
    fn accrue(debt: *f32, per_second: f32) u8 {
        debt.* += per_second;
        const whole = @floor(debt.* / ticks_per_second);
        debt.* -= whole * ticks_per_second;
        return @intFromFloat(@min(whole, 255));
    }

    fn loseHealth(g: *Game, damage: u8) void {
        if (damage == 0 or g.hp == 0) return;
        g.hp -|= damage;
        if (!g.damage_tip.seen and g.damage_tip.delay_ticks == null) g.damage_tip.delay_ticks = damage_tip_delay;
    }

    fn die(g: *Game) void {
        g.state = .dead;
        g.damage_tip.delay_ticks = null;
        g.endAction();
        g.clearQueue();
        g.climb = null;
        g.guard = false;
    }

    fn shedSpores(g: *Game) void {
        for (&g.foes) |*f| {
            if (f.hp == 0 or !f.tune().spores) continue;
            if (g.fx.random().float(f32) < 1.6 * tick) g.fx.burst(.spore, f.pos, zero, 1, 0.18 * f.tune().size);
        }
    }

    const split_reel: f32 = 0.4;

    fn vacantSlot(g: *const Game, splitting: *const Foe, faded: bool) ?usize {
        for (&g.foes, 0..) |*other, i| {
            if (other.hp == 0 and other != splitting and g.target != i and !g.pending_foes.isSet(i) and (!faded or other.slain == null)) return i;
        }
        return null;
    }

    fn split(g: *Game, parent: usize, direction: V, area: *arena.Arena) ?usize {
        const f = &g.foes[parent];
        const next = f.kind.split() orelse return null;
        if (@as(u16, f.hp) * 2 >= f.max_hp) return null;
        const index = g.vacantSlot(f, true) orelse g.vacantSlot(f, false) orelse return null;
        const slot = &g.foes[index];
        f.kind = next;
        const remaining = f.hp;
        f.hp = @max(1, f.hp / 2);
        f.max_hp = f.hp;
        f.reel(split_reel);
        if (!f.state.disrupted()) f.state = .stagger;
        const across = calc.leftXZ(direction);
        const spread = 0.32 * f.tune().size;
        var half = f.*;
        half.hp = @max(1, remaining - f.hp);
        half.max_hp = half.hp;
        f.pos = area.moveAlong(f.pos, across, spread);
        half.pos = area.moveAlong(half.pos, across, -spread);
        f.velocity = offset(offset(f.velocity, across, 2.6), direction, 1.2);
        half.velocity = offset(offset(half.velocity, across, -2.6), direction, 1.2);
        half.stride = f.stride + std.math.pi;
        slot.* = half;
        g.struck.setValue(index, g.struck.isSet(parent));
        g.fx.burst(fx.fluidKind(f.tune().fluid), f.pos, zero, 14, 1.0);
        g.fx.burst(.spore, f.pos, zero, 8, 0.5);
        return index;
    }

    fn centipedeBurrow(g: *Game, f: *Foe, area: *arena.Arena) void {
        const c = &f.centipede_motion.?;
        c.burrow_ticks += 1;
        const head = c.lead.frame(&c.body).pos;
        const fold = c.body[centipede.middle];
        const puff = c.burrow_ticks % ticksOf(0.07) == 0;
        switch (c.burrow) {
            .surface => unreachable,
            .diving => {
                foe_ai.centipedeCrawl(f, g.pos, area, g.luck.random());
                if (puff) g.fx.burst(.landing_dust, head, zero, 3, 0.45);
                if (c.burrow_ticks < ticksOf(centipede.dive_time)) return;
                c.enter(.under);
                f.hp = @min(f.max_hp, f.hp +| Centipede.burrow_heal);
            },
            .under => {
                if (f.state == .idle) {
                    if (distXZ(fold, g.pos) > Centipede.ambush_range or !sameLevel(fold, g.pos)) return;
                    const other = c.lead.other().frame(&c.body).pos;
                    if (distXZ(other, g.pos) < distXZ(head, g.pos)) c.reverse(f);
                    g.breach(f);
                    return;
                }
                const hunting = f.state != .returning;
                foe_ai.centipedeCrawl(f, if (hunting) g.pos else f.home, area, g.luck.random());
                if (puff) g.fx.burstScaled(.landing_dust, c.lead.frame(&c.body).pos, zero, 4, 0.4, 1.2);
                if (c.burrow_ticks < ticksOf(Centipede.tunnel_min)) return;
                const middle = c.body[centipede.middle];
                const close = hunting and distXZ(middle, g.pos) <= Centipede.breach_range and sameLevel(middle, g.pos);
                if (close or c.burrow_ticks >= ticksOf(Centipede.tunnel_limit)) g.breach(f);
            },
            .breaching => {
                if (puff) {
                    g.fx.burstScaled(.landing_dust, fold, zero, 5, 0.7, 1.3);
                    g.fx.burstAt(.stone_chip, fold, zero, 4, 0.8);
                    const turn = @as(f32, @floatFromInt(c.burrow_ticks)) * 0.37;
                    for (0..4) |k| {
                        const angle = turn + @as(f32, @floatFromInt(k)) * std.math.tau / 4.0;
                        const rim = area.grounded(fold.add(v(@cos(angle), 0, @sin(angle)).scale(Centipede.eruption.radius)));
                        g.fx.burstAt(.landing_dust, rim, zero, 3, 0.35);
                    }
                }
                if (c.burrow_ticks >= ticksOf(Centipede.breach_tell)) g.erupt(f, area);
            },
            .rising => {
                if (c.burrow_ticks >= ticksOf(centipede.rise_time)) {
                    c.enter(.surface);
                    c.burrow_wait = ticksOf(Centipede.burrow_cooldown);
                }
            },
        }
    }

    fn writhe(g: *Game, f: *Foe, c: *Centipede, age: f32, area: *arena.Arena) void {
        const strength = 1 - calc.ramp(age, 0, centipede.writhe_time);
        const breaks = [_]centipede.End{ .front, .back };
        const fluid = f.tune().fluid;
        c.surface();
        if (age <= tick) {
            const gap = c.body[centipede.middle].lerp(c.body[centipede.middle + 1], 0.5);
            const across = calc.dirXZ(c.body[centipede.middle + 1], c.body[centipede.middle]);
            for ([_]f32{ -1, 1 }) |side| g.fx.burst(fx.fluidKind(fluid), gap.add(v(0, 0.2, 0)), across.scale(side), 8, 0.7);
            for (0..6) |_| g.fx.drip(gap, 0.24, fluid);
            g.fx.stain(gap, across, 0.24, fluid, area);
        }
        if (strength == 0) return;
        const speed = Centipede.writhe_speed * strength * strength;
        for (breaks, 0..) |end, side| {
            const head = end.frame(&c.body);
            const sway: f32 = if ((f.fate >> @intCast(side)) & 1 == 0) 1 else -1;
            const phase = @as(f32, @floatFromInt(f.fate % 13)) + 2.1 * @as(f32, @floatFromInt(side));
            const heading = calc.Rotation.of(sway * 3.4 * @cos(age * 6.3 + phase) * tick).yaw(head.face);
            const next = offset(head.pos, heading, speed * tick);
            const reached = area.moveWithRadius(head.pos, next, centipede.girth);
            if (distXZ(reached, next) > arena.touch_eps) continue;
            c.body[end.index(0)] = v(next.x, reached.y, next.z);
            for (1..end.half()) |distance| {
                const i = end.index(distance);
                const ahead = c.body[end.index(distance - 1)];
                const gap = distXZ(c.body[i], ahead) - centipede.spacing;
                if (gap > 0) c.body[i] = area.moveWithRadius(c.body[i], offset(c.body[i], calc.dirXZ(c.body[i], ahead), gap), centipede.girth);
            }
            const stump = c.body[end.index(end.half() - 1)];
            const beat = age + 0.09 * @as(f32, @floatFromInt(side));
            if (@mod(beat, 0.18) < tick) g.fx.drip(stump, 0.2, fluid);
            if (@mod(beat, 0.35) < tick) g.fx.stain(stump, heading, 0.07 + 0.06 * strength, fluid, area);
        }
        f.stride += speed * tick * f.tune().cadence;
        f.pace = strength;
    }

    fn breach(g: *Game, f: *Foe) void {
        const c = &f.centipede_motion.?;
        c.enter(.breaching);
        c.arc = null;
        f.state = .chase;
        f.pursuit = .{};
        g.groundImpact(c.body[centipede.middle], 0.35, Centipede.breach_tell);
    }

    fn erupt(g: *Game, f: *Foe, area: *arena.Arena) void {
        const c = &f.centipede_motion.?;
        c.enter(.rising);
        c.erupting = true;
        const at = c.body[centipede.middle];
        g.fx.burstScaled(.landing_dust, at, zero, 26, 1.7, 1.7);
        g.fx.burstScaled(.stone_chip, at, zero, 12, 2.1, 1.9);
        g.fx.burst(.stone_chip, at, zero, 22, 1.8);
        g.fx.burstScaled(.cave_smoke, at, zero, 12, 1.1, 1.3);
        for (0..8) |k| {
            const angle = @as(f32, @floatFromInt(k)) * std.math.tau / 8.0;
            const out = v(@cos(angle), 0, @sin(angle));
            const rim = area.grounded(offset(at, out, 0.6 * Centipede.eruption.radius));
            g.fx.burstScaled(.landing_dust, rim, out, 4, 0.9, 1.3);
        }
        for (centipede.middle - 1..centipede.middle + 2) |i| {
            const joint = c.body[i];
            g.fx.burstAt(.stone_chip, joint, zero, 4, 1.1);
            g.fx.burstScaled(.landing_dust, joint, zero, 3, 0.8, 1.2);
        }
        g.quake(at, 1.15);
        if (g.vulnerable() and sameLevel(at, g.pos) and
            distXZ(at, g.pos) <= Centipede.eruption.radius + g.bodyRadius() and clearTorso(at, g.pos, area))
        {
            g.receiveHit(f, Centipede.eruption.damage, faceToward(at, g.pos, f.face), true, .{}, area);
        }
    }

    fn centipedeStrike(g: *Game, f: *Foe, area: *arena.Arena) void {
        const c = &f.centipede_motion.?;
        const head = c.lead.frame(&c.body);
        const before = f.attackProgress();
        const blow = f.attack();
        const charging = blow.lunge > 0;
        f.timer -= tick;
        const snap = centipede.snapProgress(f.attackProgress(), charging);
        if (charging and !c.blocked and snap > centipede.charge_launch_progress) {
            const previous = centipede.snapProgress(before, true);
            const step = calc.ramp(snap, centipede.charge_launch_progress, 1) - calc.ramp(previous, centipede.charge_launch_progress, 1);
            c.arc = null;
            c.blocked = !c.move(offset(head.pos, f.face, blow.lunge * step), area);
            f.pos = c.body[centipede.middle];
        }
        if (snap >= centipede.snap_hit_progress and !f.landed and g.vulnerable()) {
            const next = c.lead.frame(&c.body);
            if (distXZ(next.pos, g.pos) <= blow.reach and sameLevel(next.pos, g.pos) and foe_ai.pincerSight(next.pos, g.pos, area)) {
                const pose = f.centipedePose();
                var previous_pose = pose;
                previous_pose.snap = .{ .windup = before };
                const old = previous_pose.pincers(head, c.lead);
                const jaws = pose.pincers(next, c.lead);
                const radius = g.bodyRadius() + 0.04;
                for (old, jaws) |previous, current| {
                    if (!calc.segmentReachesXZ(current[1], current[2], g.pos, radius) and
                        !calc.segmentReachesXZ(previous[2], current[2], g.pos, radius)) continue;
                    f.landed = true;
                    g.receiveHit(f, blow.damage, faceToward(next.pos, g.pos, next.face), blow.crushing, afflictionsOf(f, blow), area);
                    break;
                }
            }
        }
        if (f.state != .windup or f.timer <= 0) f.finishWindup(blow);
    }

    fn advanceFoe(g: *Game, f: *Foe, area: *arena.Arena) void {
        const distance = distXZ(f.pos, g.pos);
        const t = f.tune();
        foe_ai.tickCooldowns(f);
        const regal = f.kind == .regal_slime;
        defer if (regal) foe_ai.updateHealingGlow(f);
        const outside = foe_ai.trackLeash(f, g.pos);
        if (foe_ai.climb(f, area)) return;
        if (f.centipede_motion) |*c| {
            if (c.burrow == .surface) {
                c.burrow_wait -|= 1;
                if (c.wantsToMend(f)) {
                    c.mends_left -= 1;
                    c.enter(.diving);
                    f.state = .chase;
                }
            }
            if (c.burrow != .surface) return g.centipedeBurrow(f, area);
        }
        if (foe_ai.acquireTarget(f, g.pos, distance, outside, area)) return;
        if (regal and (f.state == .idle or f.state == .chase)) return foe_ai.regalStep(f, g.pos, distance, &g.foes, area, g.luck.random());
        switch (f.state) {
            .idle => {},
            .chase, .returning => {
                const goal = foe_ai.pursuitGoal(f, g.pos) orelse return;
                if (t.sac) return foe_ai.flyBloat(f, goal, g.pos, area, g.luck.random(), &g.fx);
                if (f.kind == .twinned_centipede) return foe_ai.centipedeChase(f, goal, g.pos, area, g.luck.random());
                foe_ai.groundChase(f, goal, g.pos, distance, area, g.luck.random(), &g.fx, g.time);
            },
            .windup => {
                if (f.kind == .twinned_centipede) return g.centipedeStrike(f, area);
                const before = f.attackProgress();
                foe_ai.advanceWindup(f, g.pos, before, g.time, area);
                const b = f.attack();
                if (b.zone == .sweep and !f.landed and g.vulnerable() and
                    inArc(f.pos, f.face, g.pos, b.reach, b.zone.sweep) and
                    golem_model.sweepContact(f.*, before, g.time, g.pos) and clearTorso(f.pos, g.pos, area))
                {
                    f.landed = true;
                    g.receive(f, b.damage, area);
                }
                if (f.state == .windup and f.timer <= 0) {
                    if (t.sac) {
                        g.defeat(f, area);
                        return;
                    }
                    f.velocity = offset(f.velocity, f.face, b.lunge);
                    f.finishWindup(b);
                    const hit = switch (b.zone) {
                        .pillar => g.golemSlam(f, b.damage, area),
                        .arc => |cosine| torsoStrike(f.pos, f.face, g.pos, b.reach, cosine, area),
                        .sweep => false,
                        .spine => hit: {
                            g.fireSpine(f, area);
                            break :hit false;
                        },
                    };
                    if (hit and g.vulnerable()) g.receive(f, b.damage, area);
                    if (f.state == .recover and f.golemBlow() == .sweep and
                        !f.return_sweep and distance <= b.reach and g.luck.random().boolean())
                    {
                        f.windUp(f.blow);
                        f.return_sweep = true;
                        f.setWindupProgress(0.5);
                    }
                }
            },
            .crouch => foe_ai.advanceCrouch(f, g.pos, t.dash.?),
            .dash => g.advanceDash(f, t.dash.?, area),
            .recover, .stagger, .fallen => {
                f.timer -= tick;
                if (f.timer <= 0) f.state = .chase;
            },
            .stunned => {},
        }
    }

    fn vulnerable(g: *const Game) bool {
        const intangible = g.action == .roll and g.actionProgress() < roll_recovery_start;
        return !intangible and g.flash == 0;
    }

    fn slamReaches(slam: *const golem_model.SlamImpact, origin: V, target: V, radius: f32, area: *arena.Arena) bool {
        return sameLevel(origin, target) and slam.touches(target, radius) and clearTorso(origin, target, area);
    }

    fn golemSlam(g: *Game, source: *const Foe, damage: u8, area: *arena.Arena) bool {
        const slam = golem_model.slamImpact(source.*, g.time, &g.fx, area);
        g.quake(slam.pose.worldFist(), 1);
        var newborn = std.StaticBitSet(foe_slots).initEmpty();
        for (&g.foes, 0..) |*foe, i| {
            if (foe == source or foe.hp == 0 or newborn.isSet(i)) continue;
            const girth = foe.tune().girth;
            for (foe.contacts()) |contact| {
                if (!slamReaches(&slam, source.pos, contact, girth, area)) continue;
                if (g.hurtFoeFrom(i, damage, source.pos, area)) |child| newborn.set(child);
                break;
            }
        }
        return slamReaches(&slam, source.pos, g.pos, arena.actor_radius, area);
    }

    fn advanceDash(g: *Game, f: *Foe, dash: Dash, area: *arena.Arena) void {
        const damage = foe_ai.advanceDash(f, dash, g.pos, g.vulnerable(), area, g.luck.random(), &g.fx) orelse return;
        g.receive(f, damage, area);
    }

    fn parryActive(g: *const Game) bool {
        if (g.action != .parry or g.parry_spent) return false;
        const t = g.actionProgress();
        return t >= parry_open and t < parry_close;
    }

    fn receive(g: *Game, f: *Foe, damage: u8, area: *arena.Arena) void {
        const away = calc.dirXZ(f.pos, g.pos);
        const blow = f.attack();
        g.receiveHit(f, damage, away, blow.crushing, afflictionsOf(f, blow), area);
    }

    fn afflictionsOf(f: *const Foe, blow: foe_model.Blow) Afflictions {
        return .{ .poison = f.tune().poison, .bleed = blow.bleed };
    }

    fn receiveHit(g: *Game, attacker: ?*Foe, damage: u8, away: V, crushing: bool, afflictions: Afflictions, area: *arena.Arena) void {
        const facing = dot(g.face, away) <= -0.05;
        const front = g.guard and facing;
        if (facing and !crushing and g.parryActive()) {
            g.parry_spent = true;
            g.stamina = @min(g.stats.maxStamina(), g.stamina + parry_refund);
            if (attacker) |f| {
                f.state = .stagger;
                f.timer = parry_reel;
                f.velocity = offset(zero, away, -4.25);
                f.daze(parry_stun);
            }
            g.fx.burst(.spark, offset(g.pos, g.face, 0.45), g.face, 30, 1.45);
            g.impact(.parry);
        } else if (front and !crushing and g.stamina >= block_cost) {
            g.stamina -= block_cost;
            g.rest = block_rest;
            g.velocity = offset(g.velocity, away, 3.3);
            g.fx.burst(.spark, offset(g.pos, g.face, 0.4), away, 14, 0.8);
            g.motion.react(.block);
            g.impact(.block);
        } else {
            if (front) {
                g.stamina = 0;
                g.warnStamina();
            }
            g.loseHealth(damage);
            g.climb = null;
            if (afflictions.poison) |poison| g.ailments.addPoison(poison, hit_buildup);
            if (afflictions.bleed) |bleed| g.ailments.addBleed(bleed);
            g.flash = hurt_flash;
            g.clearQueue();
            g.start(.stagger);
            g.velocity = offset(g.velocity, away, if (front) 7.8 else 5.6);
            g.fx.burst(.blood, g.pos, away, 3, 0.65);
            g.fx.stain(g.pos, away, 0.065, .blood, area);
            g.impact(if (front) .break_guard else .hurt);
            if (g.hp == 0) g.die();
        }
    }

    fn bridgeImpact(g: *Game, span: arena.bridge.Span, area: *arena.Arena) void {
        const ground = area.groundMap();
        for ([_]f32{ -1, 1 }) |side| {
            const at = span.deck(side * span.widthAt(1) * 0.78, 1);
            if (!ground.floor().contains(at.x, at.z) or ground.wet(at.x, at.z)) continue;
            const outward = span.turn.apply(side, 0);
            g.fx.burst(.landing_dust, v(at.x, area.floorAt(at.x, at.z), at.z), v(outward.x, 0, outward.y), 10, 0.55);
        }
        const nearest = calc.closestPointXZ(span.root, span.tip, g.pos, 0, 1);
        g.quake(nearest, 0.78);
    }

    fn quake(g: *Game, at: V, strength: f32) void {
        g.groundImpact(at, strength, quake_during);
    }

    pub fn caveTremor(g: *Game, at: V) void {
        g.groundImpact(at, 1.0, 0.68);
    }

    pub fn advanceReactionEffects(g: *Game, dt: f32, area: *arena.Arena) void {
        if (g.startled == 0) return;
        g.fx.update(dt, area);
        if (g.ground_jolt) |*kick| {
            kick.began -= dt;
            if (g.time - kick.began >= kick.duration) g.ground_jolt = null;
        }
        g.shake = @max(0, g.shake - shake_decay * dt);
    }

    fn groundImpact(g: *Game, at: V, strength: f32, duration: f32) void {
        const near = (1 - calc.ramp(distXZ(at, g.pos), 0, quake_reach)) * strength;
        if (near <= 0) return;
        const current = if (g.ground_jolt) |kick| kick.strength * (1 - calc.ramp(g.time - kick.began, 0, kick.duration)) else 0;
        if (near >= current) g.ground_jolt = .{ .began = g.time, .strength = near, .duration = duration };
        g.jolt(.{ .shake = 0.26 * near, .low = 0.62 * near, .high = 0.14 * near });
    }

    pub fn cameraKick(g: *const Game) ?rl.Vector2 {
        const kick = g.ground_jolt orelse return null;
        const age = g.time - kick.began;
        if (age >= kick.duration) return null;
        const weight = kick.strength * calc.window(age, 0, 0.026, 0.045, kick.duration);
        return .init(0.043 * weight * @sin(age * 64), 0.095 * weight * @sin(age * 77));
    }

    fn jolt(g: *Game, j: Jolt) void {
        g.shake = @max(g.shake, j.shake);
        g.motor_low = @max(g.motor_low, j.low);
        g.motor_high = @max(g.motor_high, j.high);
    }

    fn impact(g: *Game, feedback: Feedback) void {
        const kick: Jolt = switch (feedback) {
            .hit => .{ .shake = 0.28, .low = 0.31, .high = 0.46 },
            .heavy_hit => .{ .shake = 0.56, .low = 0.70, .high = 0.42 },
            .block => .{ .shake = 0.33, .low = 0.37, .high = 0.65 },
            .parry => .{ .shake = 0.67, .low = 0.70, .high = 1.0 },
            .hurt => .{ .shake = 0.60, .low = 0.76, .high = 0.40 },
            .break_guard => .{ .shake = 0.8, .low = 0.92, .high = 0.55 },
            .none => return,
        };
        if (priority(feedback) >= priority(g.feedback) or g.feedback_time == 0) {
            g.feedback = feedback;
            g.feedback_time = feedback_hold;
        }
        g.jolt(kick);
    }
};

test "timed unit placements wait for their window and for the hero to leave" {
    const vision = @import("vision.zig");
    var map = try world_file.parse(
        \\version: 7
        \\at: pib 3 0 spawnTime=night
        \\at: slime 4 2
        \\at: bird 3 2 spawnTime=dusk_night
        \\at: rat 3 -2 spawnTime=dawn
    );
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.load(&map);
    var g = Game.fresh(area);
    defer g.deinit();
    try std.testing.expect(g.foes[0].hp == 0 and g.foes[1].hp > 0);
    try std.testing.expectEqual(@as(?usize, 2), g.vacantSlot(&g.foes[1], true));

    g.advanceTimedUnits(vision.midnight, area);
    try std.testing.expect(g.foes[0].hp == 0 and g.birds.len == 0);
    g.pos.x = -20;
    g.advanceTimedUnits(vision.noon, area);
    try std.testing.expect(g.foes[0].hp == 0 and g.birds.len == 0 and g.rats.len == 0);
    g.advanceTimedUnits(vision.midnight, area);
    try std.testing.expect(g.foes[0].hp > 0 and g.birds.len == 1 and g.rats.len == 0);
    g.foes[0].hp = 0;
    g.advanceTimedUnits(vision.phaseAtHour(6), area);
    g.advanceTimedUnits(vision.midnight, area);
    try std.testing.expect(g.foes[0].hp == 0 and g.birds.len == 1 and g.rats.len == 1);
}

test "rewinding a moving foe uses its earlier root and heading" {
    var foe = Foe.spawn(.golem, v(2, 0, 3));
    foe.windUp(GolemBlow.slam.index());
    var history = FoeTrail{};
    history.record(&foe);
    foe.pos.x += 2;
    foe.face = v(1, 0, 0);
    const halfway = history.previous(&foe, tick / 2);
    try std.testing.expectEqual(v(3, 0, 3), halfway.pos);
    try std.testing.expectApproxEqAbs(halfway.face.x, halfway.face.z, 1e-6);
    const previous = history.previous(&foe, tick);
    try std.testing.expectEqual(v(2, 0, 3), previous.pos);
    try std.testing.expectEqual(v(0, 0, 1), previous.face);
}

test "twinned centipede follows alternating bends and switches its leading head against a wall" {
    var yard = try @import("world.zig").parse(
        \\version: 5
        \\floor: 28 28
        \\start: 5 4
        \\at: twinned_centipede -5 0
        \\at: wall -5 2.25 0 w=1.8 d=0.4 top=1.6
    );
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    const f = &g.foes[0];
    f.centipede_motion = Centipede.init(f, area);
    f.centipede_motion.?.burrow = .surface;
    f.state = .chase;
    f.recharge = @splat(10);
    const c = &f.centipede_motion.?;
    var switched = false;
    var opposite_bend = false;
    var travel_distance: f32 = 0;
    for (0..ticksOf(2.7)) |_| {
        const before = c.body;
        const turn = if (c.arc) |arc| arc.turn else 0;
        const lead = c.lead;
        foe_ai.centipedeChase(f, g.pos, g.pos, area, g.luck.random());
        c.settle(f, area);
        if (c.lead != lead) {
            try std.testing.expectEqualDeep(before, c.body);
            switched = true;
        } else {
            if (c.arc) |arc| opposite_bend = opposite_bend or (turn == -arc.turn);
            travel_distance += distXZ(before[lead.index(0)], c.body[lead.index(0)]);
        }
        for (c.body) |joint| try std.testing.expect(area.fitsAt(joint, centipede.girth));
        for (c.body[0 .. c.body.len - 1], c.body[1..]) |a, b|
            try std.testing.expect(distXZ(a, b) <= centipede.spacing + 0.0001);
    }
    try std.testing.expect(switched and opposite_bend);
    try std.testing.expect(travel_distance > 6);
}

test "twinned centipede bites with either head and commits a lunge along its heading" {
    var yard = @import("world.zig").World{};
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    const f = &g.foes[0];
    for ([_]centipede.End{ .front, .back }) |end| {
        f.* = .spawn(.twinned_centipede, zero);
        f.centipede_motion = Centipede.init(f, area);
        f.centipede_motion.?.burrow = .surface;
        f.state = .chase;
        const c = &f.centipede_motion.?;
        const head = end.frame(&c.body);
        g.pos = offset(head.pos, head.face, 0.82);
        g.hp = g.stats.maxHp();
        g.flash = 0;
        g.action = .idle;
        foe_ai.centipedeChase(f, g.pos, g.pos, area, g.luck.random());
        try std.testing.expectEqual(end, c.lead);
        try std.testing.expectEqual(FoeState.windup, f.state);
        for (0..ticksOf(f.attack().tell) + 1) |i| {
            if (f.state != .windup) break;
            const snap = centipede.snapProgress(1 - calc.ramp(f.timer - tick, 0, f.attack().tell), false);
            const hp = g.hp;
            g.centipedeStrike(f, area);
            if (snap < centipede.snap_hit_progress) try std.testing.expectEqual(hp, g.hp);
            if (hp != g.hp) try std.testing.expect(@as(f32, @floatFromInt(i + 1)) * tick >= 0.6);
        }
        try std.testing.expectEqual(g.stats.maxHp() - Centipede.blows.get(.bite).damage, g.hp);
        try std.testing.expectEqual(head.pos, f.centipedeHead().pos);
    }

    for ([_]struct { distance: f32, sidestep: bool = false }{
        .{ .distance = 1.2 },
        .{ .distance = 2.1 },
        .{ .distance = 2.85 },
        .{ .distance = 2.1, .sidestep = true },
    }) |attempt| {
        f.* = .spawn(.twinned_centipede, zero);
        f.centipede_motion = Centipede.init(f, area);
        f.centipede_motion.?.burrow = .surface;
        f.state = .chase;
        const head = f.centipedeHead();
        g.pos = offset(head.pos, f.face, attempt.distance);
        g.hp = g.stats.maxHp();
        g.flash = 0;
        g.action = .idle;
        foe_ai.centipedeChase(f, g.pos, g.pos, area, g.luck.random());
        try std.testing.expectEqual(FoeState.windup, f.state);
        try std.testing.expectEqual(Centipede.blows.get(.lunge).damage, f.attack().damage);
        if (attempt.sidestep) g.pos.x += 1.3;
        for (0..ticksOf(f.attack().tell) + 1) |_| {
            if (f.state != .windup) break;
            const snap = centipede.snapProgress(1 - calc.ramp(f.timer - tick, 0, f.attack().tell), true);
            const hp = g.hp;
            g.centipedeStrike(f, area);
            if (snap < centipede.snap_hit_progress) try std.testing.expectEqual(hp, g.hp);
        }
        try std.testing.expectApproxEqAbs(head.pos.z + Centipede.blows.get(.lunge).lunge, f.centipedeHead().pos.z, 0.0001);
        try std.testing.expectEqual(head.pos.x, f.centipedeHead().pos.x);
        try std.testing.expectEqual(g.stats.maxHp() - if (attempt.sidestep) @as(u8, 0) else Centipede.blows.get(.lunge).damage, g.hp);
    }
    const tail = f.centipede_motion.?.body[centipede.End.back.index(0)];
    try std.testing.expect(projectiles.foeContact(tail.add(v(-1, 0.4, 0)), tail.add(v(1, 0.4, 0)), f) != null);
}

const burrow_yard =
    \\version: 5
    \\floor: 28 28
    \\start: 8 0
    \\at: twinned_centipede 0 0
;

test "ranged hits drip hemolymph from the contacted centipede segment" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    for ([_]bool{ false, true }) |spell| {
        g.clearFoes();
        g.fx = .{};
        const f = &g.foes[0];
        f.* = .spawn(.twinned_centipede, zero);
        f.centipede_motion = Centipede.init(f, area);
        const c = &f.centipede_motion.?;
        c.burrow = .surface;
        for (&c.body, 0..) |*joint, i| joint.* = v(0, 0, @as(f32, @floatFromInt(i)) * centipede.spacing - centipede.middle * centipede.spacing);
        const tail = c.body[c.body.len - 1];
        g.pos = f.pos.add(v(-3, 0, 0));
        const flight = Flight{ .tip = tail.add(v(-centipede.girth - 0.1, 0.4, 0)), .dir = v(1, 0, 0) };
        const hp = f.hp;
        if (spell) {
            g.firebolts = .{};
            g.firebolts.appendAssumeCapacity(.{ .flight = flight, .damage = 1 });
            g.advanceFirebolts(area, true);
        } else {
            g.shots = .{};
            g.shots.appendAssumeCapacity(.{ .flight = flight, .shot = &quick_shot });
            g.advanceArrows(area, true);
        }
        try std.testing.expect(f.hp < hp);
        var drips: usize = 0;
        for (&g.fx.particles) |*particle| {
            if (particle.kind != .hemolymph or particle.velocity.y >= 0) continue;
            try std.testing.expectApproxEqAbs(tail.z, particle.pos.z, 0.16);
            drips += 1;
        }
        try std.testing.expectEqual(@as(usize, 4), drips);
    }
}

test "twinned centipede waits buried, erupts under a close hero and surfaces into reach" {
    var yard = try @import("world.zig").parse(burrow_yard);
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.dodge_tip.seen = true;
    g.damage_tip.seen = true;
    const f = &g.foes[0];
    const c = &f.centipede_motion.?;
    try std.testing.expectEqual(centipede.Burrow.under, c.burrow);
    try std.testing.expect(f.buried() and g.nearestTarget(area) == null);
    try std.testing.expectEqual(@as(f32, 0), f.bodyShown());
    try std.testing.expectEqual(@as(f32, 0), f.marksShown());
    try std.testing.expect(projectiles.foeContact(f.pos.add(v(-1, 0.4, 0)), f.pos.add(v(1, 0.4, 0)), f) == null);
    advance(&g, 30, .{}, area);
    try std.testing.expectEqual(centipede.Burrow.under, c.burrow);

    const middle = c.body[centipede.middle];
    g.pos = offset(middle, calc.dirXZ(middle, centipede.End.back.frame(&c.body).pos), 1.0);
    const full = g.hp;
    advance(&g, 1, .{}, area);
    try std.testing.expectEqual(centipede.Burrow.breaching, c.burrow);
    try std.testing.expectEqual(centipede.End.back, c.lead);
    try std.testing.expectEqual(full, g.hp);
    advance(&g, ticksOf(Centipede.breach_tell), .{}, area);
    try std.testing.expectEqual(centipede.Burrow.rising, c.burrow);
    try std.testing.expectEqual(full - Centipede.eruption.damage, g.hp);

    var shown = f.bodyShown();
    var between = false;
    while (c.burrow == .rising) {
        advance(&g, 1, .{}, area);
        try std.testing.expect(f.bodyShown() >= shown);
        shown = f.bodyShown();
        between = between or (shown > 0 and shown < 1);
    }
    try std.testing.expect(between and !f.buried() and f.marksShown() == 1);
    try std.testing.expectEqual(@as(?usize, 0), g.nearestTarget(area));
    try std.testing.expectEqual(ticksOf(10), c.burrow_wait);
    try std.testing.expectEqual(Centipede.mend_limit, c.mends_left);
    f.hp = 1;
    advance(&g, 1, .{}, area);
    try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);

    g.returnFoes(area);
    try std.testing.expect(f.buried());
    try std.testing.expectEqual(@as(f32, 0), f.bodyShown());
}

test "a centipede can reverse onto a head with overlapping joints at the map rim" {
    var yard = try @import("world.zig").parse(
        \\version: 6
        \\floor: 28 28
        \\at: twinned_centipede 0 -13.6
    );
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const f = &g.foes[0];
    const c = &f.centipede_motion.?;
    const back = centipede.End.back;
    const head = c.body[back.index(0)];
    try std.testing.expectEqual(@as(f32, 0), calc.distSquaredXZ(head, c.body[back.index(1)]));
    g.pos = head;

    g.update(.{}, area);
    try std.testing.expectEqual(back, c.lead);
    try std.testing.expectEqual(centipede.Burrow.breaching, c.burrow);
    try std.testing.expectApproxEqAbs(@as(f32, 1), calc.lengthXZ(f.face), 0.00001);
}

test "a wall blocks twinned centipede eruption damage but the centipede still rises" {
    var yard = try @import("world.zig").parse(burrow_yard);
    defer yard.deinit();
    _ = try yard.add(.{ .kind = .wall, .x = 0.9, .z = 0, .yaw = 90, .shape = .{ .w = 3, .d = 0.3, .top = 2 } });
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.dodge_tip.seen = true;
    g.damage_tip.seen = true;
    g.pos = v(1.8, 0, 0);
    const f = &g.foes[0];
    const start = f.centipede_motion.?.body[centipede.middle];
    try std.testing.expect(distXZ(start, g.pos) < Centipede.eruption.radius);
    try std.testing.expect(!clearTorso(start, g.pos, area));
    const hp = g.hp;
    advance(&g, 1 + ticksOf(Centipede.breach_tell), .{}, area);
    try std.testing.expectEqual(centipede.Burrow.rising, f.centipede_motion.?.burrow);
    try std.testing.expectEqual(hp, g.hp);
}

test "twinned centipede stays underground before breaching and can mend only twice" {
    var yard = try @import("world.zig").parse(burrow_yard);
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const f = &g.foes[0];
    f.centipede_motion = Centipede.init(f, area);
    const c = &f.centipede_motion.?;
    c.burrow = .surface;
    f.state = .chase;
    f.recharge = @splat(10);
    f.max_hp = 40;
    const at_threshold = 24;
    f.hp = at_threshold + 1;
    g.advanceFoe(f, area);
    try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);
    f.hp = at_threshold;
    g.advanceFoe(f, area);
    try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);
    f.hp -= 1;
    const healed_hp = f.hp + Centipede.burrow_heal;
    g.advanceFoe(f, area);
    try std.testing.expectEqual(centipede.Burrow.diving, c.burrow);
    var shown = f.bodyShown();
    var between = false;
    for (0..ticksOf(centipede.dive_time) - 1) |_| {
        g.advanceFoe(f, area);
        try std.testing.expect(f.bodyShown() <= shown);
        shown = f.bodyShown();
        between = between or (shown > 0 and shown < 1);
    }
    try std.testing.expect(between and f.buried());
    try std.testing.expectEqual(centipede.Burrow.under, c.burrow);
    try std.testing.expectEqual(healed_hp, f.hp);

    for (0..ticksOf(Centipede.tunnel_min) - 1) |_| {
        g.pos = c.body[centipede.middle];
        g.advanceFoe(f, area);
        try std.testing.expectEqual(centipede.Burrow.under, c.burrow);
    }
    g.pos = c.body[centipede.middle];
    g.advanceFoe(f, area);
    try std.testing.expectEqual(centipede.Burrow.breaching, c.burrow);
    for (0..ticksOf(Centipede.breach_tell) + ticksOf(centipede.rise_time)) |_| g.advanceFoe(f, area);
    try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);
    const cooldown = ticksOf(10);
    try std.testing.expectEqual(cooldown, c.burrow_wait);
    try std.testing.expectEqual(healed_hp, f.hp);

    f.hp = 1;
    f.state = .stagger;
    f.timer = 11;
    for (0..cooldown - 1) |_| {
        g.advanceFoe(f, area);
        try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);
    }
    g.advanceFoe(f, area);
    try std.testing.expectEqual(centipede.Burrow.diving, c.burrow);
    try std.testing.expectEqual(FoeState.chase, f.state);
    for (0..ticksOf(centipede.dive_time) - 1) |_| g.advanceFoe(f, area);
    try std.testing.expectEqual(centipede.Burrow.under, c.burrow);
    try std.testing.expectEqual(1 + Centipede.burrow_heal, f.hp);

    f.state = .returning;
    for (0..ticksOf(Centipede.tunnel_limit) - 1) |_| g.advanceFoe(f, area);
    try std.testing.expectEqual(centipede.Burrow.under, c.burrow);
    g.advanceFoe(f, area);
    try std.testing.expectEqual(centipede.Burrow.breaching, c.burrow);
    for (0..ticksOf(Centipede.breach_tell) + ticksOf(centipede.rise_time)) |_| g.advanceFoe(f, area);
    try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);
    f.hp = 1;
    f.state = .stagger;
    f.timer = 11;
    for (0..cooldown + 1) |_| {
        g.advanceFoe(f, area);
        try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);
    }
    try std.testing.expectEqual(@as(usize, 0), c.burrow_wait);
    try std.testing.expectEqual(@as(u8, 1), f.hp);
}

test "a slain twinned centipede splits and both halves crawl apart before curling up and sinking" {
    var yard = try @import("world.zig").parse(burrow_yard);
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    g.pos = v(9, 0, 9);
    const f = &g.foes[0];
    f.centipede_motion = Centipede.init(f, area);
    const c = &f.centipede_motion.?;
    c.enter(.diving);
    c.burrow_ticks = ticksOf(centipede.dive_time) / 3;
    g.defeat(f, area);
    const front = c.body[centipede.middle];
    const back = c.body[centipede.middle + 1];
    const heads = [_]V{ c.body[centipede.End.front.index(0)], c.body[centipede.End.back.index(0)] };
    var depth = f.centipedePose().sink;
    try std.testing.expect(depth > 0);
    for (0..ticksOf(centipede.rise_time)) |_| {
        advance(&g, 1, .{}, area);
        try std.testing.expect(f.centipedePose().sink <= depth);
        depth = f.centipedePose().sink;
    }
    try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);
    advance(&g, ticksOf(centipede.writhe_time / 2) - ticksOf(centipede.rise_time), .{}, area);
    const halfway = distXZ(c.body[centipede.middle], c.body[centipede.middle + 1]);
    try std.testing.expect(halfway > distXZ(front, back) + 0.5);
    for ([_]centipede.End{ .front, .back }, heads) |end, start| try std.testing.expect(distXZ(start, c.body[end.index(0)]) > 0.4);
    try std.testing.expect(f.centipedePose().split and f.pace > 0);
    for (centipede.End.front.index(0)..centipede.End.front.half() - 1) |i| try std.testing.expect(distXZ(c.body[i], c.body[i + 1]) <= centipede.spacing + 0.0001);
    advance(&g, ticksOf(centipede.writhe_time / 2) + 1, .{}, area);
    const settled = c.body;
    try std.testing.expectEqual(@as(f32, 0), f.centipedePose().sink);
    advance(&g, ticksOf(centipede.corpse_hold - centipede.writhe_time), .{}, area);
    try std.testing.expectEqual(settled, c.body);
    advance(&g, ticksOf(centipede.fade_time / 2), .{}, area);
    const pose = f.centipedePose();
    try std.testing.expect(pose.sink > 0 and pose.sink < 1 and f.corpseShown() > 0 and f.corpseShown() < 1);
}

test "a bleeding wound drains its full dose within seconds in pulsing spurts" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.clearFoes();
    const bleed = Centipede.blows.get(.bite).bleed.?;
    g.receiveHit(null, 0, v(1, 0, 0), true, .{ .bleed = bleed }, area);
    try std.testing.expectEqual(hit_buildup, g.ailments.bleed_buildup.fraction);
    try std.testing.expectEqual(@as(f32, 0), g.ailments.bleeding);
    g.receiveHit(null, 0, v(1, 0, 0), true, .{ .bleed = bleed }, area);
    try std.testing.expectEqual(bleed.duration, g.ailments.bleeding);
    const before = g.hp;
    for (0..ticksOf(bleed.duration) + 2) |_| g.sufferBleeding();
    try std.testing.expectEqual(@as(f32, 0), g.ailments.bleeding);
    try std.testing.expectEqual(@as(f32, bleed.per_second * bleed.duration), @as(f32, @floatFromInt(before - g.hp)));
    var drops: usize = 0;
    for (g.fx.particles) |p| drops += @intFromBool(p.kind == .bleed and p.life > 0);
    try std.testing.expect(drops % fx.Effects.spurt_drops == 0 and drops >= fx.Effects.spurt_drops * @as(usize, @intFromFloat(bleed.duration / Game.heartbeat)));
}

fn priority(feedback: Feedback) u8 {
    return switch (feedback) {
        .break_guard => 2,
        .parry => 1,
        .none, .hit, .heavy_hit, .block, .hurt => 0,
    };
}

pub fn duel(area: *arena.Arena) Game {
    var g = Game.with(.{ .pos = zero }, area);
    g.clearFoes();
    g.foes[0] = .spawn(.pib, v(0, 0, -1.25));
    g.foes[0].state = .windup;
    g.foes[0].timer = tick;
    g.foes[0].face = v(0, 0, 1);
    g.souls = 2 * tuning(.pib).souls;
    return g;
}

// A pib that survives one heavy, so partial damage stays observable.
const sturdy_hp = 5;
fn sturdy(f: *Foe) void {
    f.hp = sturdy_hp;
    f.max_hp = sturdy_hp;
}

fn gateZ(area: *arena.Arena) f32 {
    return area.gates()[0].z;
}

fn advance(g: *Game, count: usize, input: Input, area: *arena.Arena) void {
    for (0..count) |_| g.update(input, area);
}

test "the regal slime heals itself and nearby living slimes once per cast" {
    var yard = try @import("world.zig").parse(
        \\version: 5
        \\floor: 24 24
        \\start: 0 -7
        \\at: regal_slime 0 0 90
        \\at: slime 1.6 0
        \\at: wall 0 1.4 0 w=2 d=0.45 top=2
    );
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    const caster = &g.foes[0];
    const ally = &g.foes[1];
    try std.testing.expectEqual(FoeKind.regal_slime, caster.kind);
    try std.testing.expect(caster.max_hp > ally.max_hp and caster.face.x > 0.99);
    caster.hp -= Regal.heal_amount + 3;
    ally.hp -= 1;
    g.foes[2] = .spawn(.slime_half, v(-1.6, 0, 0));
    g.foes[3] = .spawn(.slime_quarter, v(0, 0, 2.8));
    g.foes[4] = .spawn(.slime, v(5, 0, 1));
    g.foes[5] = .spawn(.pib, v(-1.6, 0, 1.3));
    g.foes[6] = .spawn(.slime_quarter, v(1.6, 0, 1.4));
    g.foes[7] = .spawn(.slime_quarter, v(-1.6, 0, -1.4));
    for (g.foes[2..7]) |*target| target.hp -= 1;
    g.foes[6].hp = 0;
    g.foes[7].hp -= 1;
    const wounded = caster.hp;
    advance(&g, ticksOf(Regal.windup / 2), .{}, area);
    try std.testing.expectEqual(wounded, caster.hp);
    try std.testing.expect(caster.heal_glow > 0 and caster.heal_glow < 1);
    try std.testing.expectEqual(@as(f32, 0), ally.heal_motes);
    advance(&g, ticksOf(Regal.windup / 2) + 2, .{}, area);
    try std.testing.expectEqual(wounded + Regal.heal_amount, caster.hp);
    try std.testing.expectEqual(ally.max_hp, ally.hp);
    try std.testing.expect(caster.heal_motes > 0 and ally.heal_motes > 0);
    try std.testing.expectEqual(g.foes[2].max_hp, g.foes[2].hp);
    try std.testing.expectEqual(g.foes[7].max_hp, g.foes[7].hp);
    for (g.foes[3..6]) |target| {
        try std.testing.expectEqual(target.max_hp - 1, target.hp);
        try std.testing.expectEqual(@as(f32, 0), target.heal_motes);
    }
    try std.testing.expectEqual(@as(u8, 0), g.foes[6].hp);
    const peak = caster.heal_glow;
    advance(&g, ticksOf(Regal.afterglow / 2), .{}, area);
    try std.testing.expect(caster.heal_glow > 0 and caster.heal_glow < peak);
    advance(&g, ticksOf(Regal.windup), .{}, area);
    try std.testing.expectEqual(wounded + Regal.heal_amount, caster.hp);
    try std.testing.expectEqual(@as(f32, 0), caster.heal_glow);
}

test "the regal slime abandons a heal to retreat and lunges when backed against the map edge" {
    var yard = @import("world.zig").World{};
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.with(.{ .pos = v(0, 0, 4.2) }, area);
    const f = &g.foes[0];
    f.* = .spawn(.regal_slime, zero);
    f.hp -= 3;
    const wounded = f.hp;
    advance(&g, ticksOf(Regal.windup / 2), .{}, area);
    try std.testing.expect(f.heal_charge > 0);
    g.pos.z = 1.45;
    advance(&g, ticksOf(Regal.windup), .{}, area);
    try std.testing.expectEqual(wounded, f.hp);
    try std.testing.expectEqual(@as(f32, 0), f.heal_charge);
    try std.testing.expectEqual(FoeState.chase, f.state);
    try std.testing.expect(f.pos.z < -0.45 and f.face.z > 0.99);

    f.* = .spawn(.regal_slime, v(0, 0, -area.halfZ() + f.tune().girth));
    g.pos = f.pos.add(v(0, 0, 1.45));
    advance(&g, 2, .{}, area);
    try std.testing.expectEqual(FoeState.windup, f.state);
    advance(&g, ticksOf(f.attack().tell) + 1, .{}, area);
    try std.testing.expectEqual(FoeState.recover, f.state);
    try std.testing.expectEqual(g.stats.maxHp() - f.attack().damage, g.hp);
}

test "a spitter's committed shot hits a standing hero and a walk or roll can evade it" {
    var yard = @import("world.zig").World{};
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    for ([_]Input{ .{}, .{ .move = v(1, 0, 0) }, .{ .roll = true, .aim = v(0, 0, -1) } }) |input| {
        var g = Game.with(.{ .pos = v(0, 0, 4.8) }, area);
        const f = &g.foes[0];
        f.* = .spawn(.spine_spitter, zero);
        advance(&g, ticksOf(spine_blow.tell * spine_aim_lock) + 3, .{}, area);
        try std.testing.expect(f.state == .windup and f.attackProgress() >= spine_aim_lock);
        try std.testing.expectEqual(@as(usize, 0), g.spines.len);
        try std.testing.expectEqual(@as(u16, max_hp), g.hp);
        if (input.roll) {
            for (0..ticksOf(spine_blow.tell)) |_| {
                g.update(.{}, area);
                if (g.spines.len > 0) break;
            } else return error.MissingSpine;
            try std.testing.expectEqual(f.spitterPose(g.time).muzzle(), g.spines.constSlice()[0].flight.tip);
            try std.testing.expect(g.fx.particles[0].kind == .spark and g.fx.particles[0].life > 0);
            advance(&g, ticksOf(0.07), .{}, area);
        }
        g.update(input, area);
        if (input.moving()) {
            for (0..ticksOf(spine_blow.tell)) |_| {
                g.update(input, area);
                if (g.spines.len > 0) break;
            } else return error.MissingSpine;
            try std.testing.expectEqual(@as(f32, 0), g.spines.constSlice()[0].flight.dir.x);
        }
        advance(&g, ticksOf(spine_blow.reach / Spine.speed + Spine.vanish), if (input.roll) .{} else input, area);
        try std.testing.expectEqual(@as(usize, 0), g.spines.len);
        try std.testing.expectEqual(@as(u16, max_hp) - if (input.roll or input.moving()) @as(u16, 0) else spine_blow.damage, g.hp);
    }
}

test "spines stop at solid cover and remain spent after contact" {
    const area = try arena.testArena();
    defer area.destroy();
    const gate = area.gates()[0];
    var g = Game.with(.{ .pos = v(arena.pillar_x, gate.y, gate.z + 1.5) }, area);
    g.clearFoes();
    g.spines.appendAssumeCapacity(.{ .flight = .{ .tip = v(g.pos.x, g.pos.y + torso_y, gate.z - 1.5), .dir = v(0, 0, 1) } });
    for (0..ticksOf(spine_blow.reach / Spine.speed + Spine.vanish)) |_| g.advanceSpines(g.pos, area, true);
    try std.testing.expectEqual(@as(u16, max_hp), g.hp);
    try std.testing.expectEqual(@as(usize, 0), g.spines.len);
    try std.testing.expect(g.fx.particles[0].kind == .spark and g.fx.particles[0].life > 0);

    g.spines.appendAssumeCapacity(.{ .flight = .{ .tip = v(g.pos.x, g.pos.y + torso_y, g.pos.z + 1), .dir = v(0, 0, -1) } });
    g.face = v(0, 0, 1);
    g.guard = true;
    for (0..ticksOf(spine_blow.reach / Spine.speed + Spine.vanish)) |_| g.advanceSpines(g.pos, area, true);
    try std.testing.expectEqual(@as(u16, max_hp), g.hp);
    try std.testing.expectEqual(max_stamina - block_cost, g.stamina);
    try std.testing.expectEqual(@as(usize, 0), g.spines.len);
}

test "a thrusting spitter cannot launch from the far side of a thin wall" {
    var yard = try @import("world.zig").parse("version: 1\nname: Spine lane\nfloor: 12 12\nstart: 0 2 180\nat: wall 0 0 0 1 w=1.8 d=0.2 top=1.5\n");
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    var foe = Foe.spawn(.spine_spitter, v(0, 0, -0.56));
    foe.state = .recover;
    foe.timer = foe.attack().recover;
    const tip = foe.spitterPose(g.time).muzzle();
    try std.testing.expect(area.clearStrike(offset(tip, foe.face, -0.19 * spitter.scale), tip));
    try std.testing.expect(!area.clearStrike(v(foe.pos.x, tip.y, foe.pos.z), tip));
    g.fireSpine(&foe, area);
    try std.testing.expectEqual(@as(usize, 0), g.spines.len);
}

test "the spitter paints a fading trail as it crawls and fades after the shell settles" {
    var yard = @import("world.zig").World{};
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.with(.{ .pos = v(0, 0, 10) }, area);
    const f = &g.foes[0];
    f.* = .spawn(.spine_spitter, zero);
    f.state = .chase;
    advance(&g, ticksOf(2), .{}, area);
    try std.testing.expectApproxEqAbs(2 * f.tune().speed, f.pos.z, 0.02);
    try std.testing.expectApproxEqAbs(f.pos.z * (f.tune().cadence / f.tune().speed), f.stride, 0.01);
    try std.testing.expectApproxEqAbs(tuning(.slime).girth, f.tune().girth, 0.02);
    try std.testing.expect(f.tune().speed < hero_motion.walk_speed);
    try std.testing.expect(g.fx.stains[0].mark == .mucus and g.fx.stains[0].opacity() > 0 and g.fx.stains[0].pos.z < 0);
    const first_streak = g.fx.stains[0].streak.?;
    try std.testing.expectEqual(zero, first_streak.from.side);
    try std.testing.expectEqual(first_streak.to, g.fx.stains[1].streak.?.from);
    const before = g.fx.stains[0].opacity();
    advance(&g, ticksOf(1), .{}, area);
    try std.testing.expect(g.fx.stains[0].opacity() < before);

    g.defeat(f, area);
    advance(&g, ticksOf(spitter.crumble_hold), .{}, area);
    const settled = f.spitterPose(g.time);
    try std.testing.expectApproxEqAbs(@as(f32, 1), f.corpseShown(), 0.03);
    advance(&g, ticksOf(corpse_fade * 0.5), .{}, area);
    try std.testing.expectEqualDeep(settled, f.spitterPose(g.time));
    try std.testing.expect(f.corpseShown() > 0 and f.corpseShown() < 1);
    advance(&g, ticksOf(corpse_fade), .{}, area);
    try std.testing.expectEqual(@as(f32, 0), f.corpseShown());
}

test "a missed parry opens for one short interval and commits through recovery" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    g.clearFoes();
    g.update(.{ .parry = true }, area);
    try std.testing.expect(g.action == .parry and !g.guard and !g.parryActive());
    advance(&g, 6, .{}, area);
    try std.testing.expect(g.parryActive());
    advance(&g, 16, .{}, area);
    try std.testing.expect(g.parryActive());
    g.update(.{ .guard = true }, area);
    try std.testing.expect(g.action == .parry and !g.guard and !g.parryActive());
    advance(&g, 26, .{ .guard = true }, area);
    try std.testing.expect(g.action == .idle and g.guard and !g.parryActive());

    g = duel(area);
    g.update(.{ .guard = true }, area);
    try std.testing.expectEqual(Feedback.block, g.feedback);
}

fn parryDuelHit(g: *Game, area: *arena.Arena) void {
    for (&g.foes) |*f| if (f.state == .windup) {
        f.timer = 10 * tick;
    };
    g.update(.{ .parry = true }, area);
    advance(g, 10, .{}, area);
}

test "a directional parry catches a frontal hit and stuns a fresh pib" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    parryDuelHit(&g, area);
    try std.testing.expectEqual(Feedback.parry, g.feedback);
    try std.testing.expectEqual(@as(?[:0]const u8, null), g.feedback.banner());
    try std.testing.expectEqual(@as(u8, max_hp), g.hp);
    try std.testing.expectEqual(FoeState.stunned, g.foes[0].state);
    try std.testing.expectEqual(@as(f32, 1), g.foes[0].stunLevel());
    try std.testing.expect(g.motor_high > 0.9 and g.shake > 0.5);
    while (g.action == .parry) g.update(.{}, area);
    g.update(.{ .heavy = true }, area);
    advance(&g, 55, .{}, area);
    try std.testing.expectEqual(Feedback.heavy_hit, g.feedback);
    try std.testing.expectEqual(@as(u8, 0), g.foes[0].hp);
    try std.testing.expectEqual(3 * tuning(.pib).souls, g.souls);
    try std.testing.expect(g.fx.stains[0].size > 0);
}

test "a stunned foe cannot act, takes extra damage, and stands once its bar drains" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    sturdy(&g.foes[0]);
    parryDuelHit(&g, area);
    const foe = &g.foes[0];
    const stun = foe.stun;
    g.strike(0, .swing, g.foes[0].pos, area);
    try std.testing.expectEqual(FoeState.stunned, foe.state);
    try std.testing.expectEqual(@as(u8, sturdy_hp - light_strike.damage * stun_damage), foe.hp);
    try std.testing.expectEqual(stun, foe.stun);
    const stunned_for = ticksOf(foe.stunLevel() * stun_time);
    advance(&g, stunned_for - 2, .{}, area);
    try std.testing.expect(foe.state == .stunned and foe.stun > 0 and g.hp == max_hp);
    advance(&g, 4, .{}, area);
    try std.testing.expect(foe.state != .stunned and foe.stun == 0 and foe.stuns == 1);
}

test "heavy blows build more stun for their damage than light ones" {
    try std.testing.expect(heavy_strike.hit.stun / @as(f32, heavy_strike.damage) > light_strike.hit.stun / @as(f32, light_strike.damage));
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneSlime(.golem, area);
    const foe = &g.foes[0];
    g.strike(0, .heavy, g.foes[0].pos, area);
    try std.testing.expectEqual(heavy_strike.hit.stun, foe.stun);
    g.strike(0, .swing, g.foes[0].pos, area);
    try std.testing.expectApproxEqAbs(heavy_strike.hit.stun + light_strike.hit.stun, foe.stun, 1e-6);
}

test "a boss needs more than one parry, and every foe resists each later stun" {
    var golem = Foe.spawn(.golem, zero);
    golem.daze(parry_stun);
    try std.testing.expect(golem.state != .stunned and golem.stunLevel() < 1);
    var parries: usize = 1;
    while (golem.state != .stunned) : (parries += 1) golem.daze(parry_stun);
    try std.testing.expect(parries > 1);

    var pib = Foe.spawn(.pib, zero);
    pib.daze(parry_stun);
    try std.testing.expectEqual(FoeState.stunned, pib.state);
    const first = pib.stunThreshold();
    while (pib.state == .stunned) pib.settleStun();
    pib.daze(parry_stun);
    try std.testing.expect(pib.state != .stunned and pib.stunThreshold() > first);
}

test "built stun holds while pressure lasts, then drains away" {
    var foe = Foe.spawn(.pib, zero);
    foe.daze(light_strike.hit.stun);
    const built = foe.stun;
    for (0..ticksOf(pressure_time) - 1) |_| foe.settleStun();
    try std.testing.expectEqual(built, foe.stun);
    foe.daze(light_strike.hit.stun);
    for (0..ticksOf(pressure_time) - 1) |_| foe.settleStun();
    try std.testing.expectEqual(2 * built, foe.stun);
    for (0..2) |_| foe.settleStun();
    try std.testing.expect(foe.stun < 2 * built);
    for (0..ticksOf(1 / stun_decay)) |_| foe.settleStun();
    try std.testing.expectEqual(@as(f32, 0), foe.stun);
    try std.testing.expectEqual(@as(u8, 0), foe.stuns);
}

test "a chest reveals its item before a separate collection from the front" {
    var w = @import("world.zig").World{};
    defer w.deinit();
    w.start = .{ .x = 6, .z = 6 };
    _ = try w.add(.{ .kind = .chest, .x = 0, .z = 0 });
    _ = try w.add(.{ .kind = .chest, .x = 4, .z = 0, .yaw = 90 });
    const area = try loadedArena(&w);
    defer area.destroy();
    var g = Game.fresh(area);
    const stand = chest_model.half_depth + arena.actor_radius + 0.1;
    g.pos = v(0, 0, -stand);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.chests.constSlice()[0].opened == null and g.loot_notices.popups.len == 0);
    g.pos = v(0, 0, stand);
    const flasks = g.life_flasks;
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.chests.constSlice()[0].opened != null and g.chests.constSlice()[1].opened == null);
    try std.testing.expectEqual(flasks, g.life_flasks);
    const began = g.chests.constSlice()[0];
    try std.testing.expectEqual(@as(f32, 0), began.itemOpacity(g.time));
    const revealing = began.itemOpacity(g.time + 0.75 * chest_model.open_time);
    try std.testing.expect(revealing > 0 and revealing < 1);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.reachable(area) == null and g.souls == 0 and g.loot_notices.popups.len == 0);
    advance(&g, ticksOf(chest_model.open_time), .{}, area);
    try std.testing.expectEqual(@as(f32, 1), g.chests.constSlice()[0].lid(g.time));
    try std.testing.expectEqual(@as(f32, 1), g.chests.constSlice()[0].itemOpacity(g.time));
    g.pos = v(0, 0, -stand);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.souls == 0 and g.loot_notices.popups.len == 0);
    g.pos = v(0, 0, stand);
    try std.testing.expectEqual(Reach{ .chest_item = 0 }, g.reachable(area).?);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(cracked_soul_value, g.souls);
    try std.testing.expectEqual(Item.cracked_soul, g.loot_notices.popups.constSlice()[0].item);
    const taken = g.chests.constSlice()[0];
    const fading = taken.itemOpacity(g.time + @import("vision.zig").TerrainFade.seconds / 2);
    try std.testing.expect(fading > 0 and fading < 1);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(cracked_soul_value, g.souls);
    advance(&g, ticksOf(LootNotices.duration) + 1, .{}, area);
    g.advanceNotices(LootNotices.duration);
    try std.testing.expect(g.loot_notices.popups.len == 0 and taken.itemOpacity(g.time) == 0);
    g.pos = v(4 + stand, 0, 0);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.chests.constSlice()[1].opened != null and g.chests.constSlice()[1].collected == null);
    try std.testing.expectEqual(cracked_soul_value, g.souls);
    advance(&g, ticksOf(chest_model.open_time) + 1, .{}, area);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(2 * cracked_soul_value, g.souls);
    g.rise(area);
    g.pos = v(4 + stand, 0, 0);
    try std.testing.expect(g.chests.constSlice()[1].collected != null and g.reachable(area) == null);
    const stopped = area.move(v(0, 0, 2), v(0, 0, 0));
    try std.testing.expectApproxEqAbs(chest_model.half_depth + arena.actor_radius, stopped.z, 0.01);
    try std.testing.expect(!area.clearStrike(v(0, 0.3, 1), v(0, 0.3, -1)));
    try std.testing.expectEqual(@as(f32, 1), area.sight().sightCoverage(v(0, 0, 2), v(0, 0, -3)));
    try std.testing.expectEqual(@as(usize, 0), area.opaqueBlocks().len);
}

test "a new traveler equips the sword through the Tome and cuts the inspected vines in one swing" {
    const world = @import("world.zig");
    const driver = @import("driver.zig");
    var map = try world.loadBundled(world.first_cave);
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayable(&map, null);
    var g = Game.fresh(area);
    var initial = driver.initialCharacter(world.first_cave);
    initial.souls = 11;
    driver.restoreStartingCharacter(&g, initial);
    g.script.startMap(&map, .{ .hero = &g, .area = area });
    try std.testing.expectEqual(Weapon.empty, g.weapon());
    try std.testing.expect(g.heldForHand(.left) == null and g.heldForHand(.right) == null);
    try std.testing.expect(g.arrows == 0 and g.lantern and g.memorized == null);
    try std.testing.expectEqual(starting_life_flasks, g.life_flasks);
    try std.testing.expectEqual(starting_mana_flasks, g.mana_flasks);
    try std.testing.expectEqual(@as(u16, 11), g.souls);
    g.update(.{ .attack = true, .swap_weapon = true }, area);
    try std.testing.expectEqual(Action.idle, g.action);

    for (g.caves.constSlice(), 0..) |c, i| {
        if (!std.mem.eql(u8, c.at.door_name.constSlice(), "entrance")) continue;
        g.pos = area.grounded(c.at.landing());
        g.update(.{ .interact = true }, area);
        try std.testing.expectEqual(@as(?usize, i), g.cave_request);
        g.cave_request = null;
        break;
    } else return error.MissingTutorialEntrance;

    const chest = g.chests.constSlice()[0].at;
    const box = chest.block();
    const approach = map.namedLocation(driver.first_cave_in.approach).?.region();
    for ([_]f32{ -1, 1 }) |side| {
        for ([_]f32{ box.d, box.d + chest_reach }) |depth| {
            const corner = box.world(side * (box.w + chest_side_reach), depth);
            try std.testing.expect(approach.contains(corner.x, corner.y));
        }
    }
    const front = box.world(0, box.d + arena.actor_radius + 0.12);
    g.pos = area.grounded(v(front.x, chest.y, front.y));
    try std.testing.expectEqual(Reach{ .chest = 0 }, g.reachable(area).?);
    const before = g.configuredLoadout();
    g.advanceScriptedTick(.{ .interact = true }, area, &map, false);
    try std.testing.expect(g.chests.constSlice()[0].opened != null and g.chests.constSlice()[0].collected == null);
    try std.testing.expect(g.reachable(area) == null);
    try std.testing.expect(!g.sword_tip.active);
    for (0..ticksOf(chest_model.open_time) + 1) |_| g.advanceScriptedTick(.{}, area, &map, false);
    try std.testing.expectEqual(@as(f32, 1), g.chests.constSlice()[0].itemOpacity(g.time));
    try std.testing.expect(!g.sword_tip.active);
    try std.testing.expectEqual(progression.GearAccess.unarmed, g.character().gear_access);
    try std.testing.expectEqual(Reach{ .chest_item = 0 }, g.reachable(area).?);

    g.advanceScriptedTick(.{ .interact = true }, area, &map, false);
    try std.testing.expect(g.chests.constSlice()[0].collected != null and g.reachable(area) == null);
    try std.testing.expectEqual(Weapon.empty, g.weapon());
    try std.testing.expectEqual(before, g.configuredLoadout());
    try std.testing.expectEqual(progression.GearAccess.sword, g.character().gear_access);
    try std.testing.expect(g.sword_tip.active);
    try std.testing.expectEqual(Item.sword, g.loot_notices.popups.constSlice()[0].item);

    const hud = @import("hud.zig");
    const size = hud.View.reference;
    const pointer = rl.Vector2.init(0, 0);
    try std.testing.expect(hud.stepSwordTip(&g, .{}, pointer, size, 0.075));
    try std.testing.expect(g.sword_tip.opacity > 0 and g.sword_tip.opacity < 1);
    _ = hud.stepSwordTip(&g, .{}, pointer, size, LootNotices.duration + 1);
    try std.testing.expect(g.sword_tip.active and g.sword_tip.opacity == 1);
    try std.testing.expect(hud.stepSwordTip(&g, .{ .confirm = true }, pointer, size, 0.075));
    try std.testing.expect(!g.sword_tip.active and g.sword_tip.opacity > 0 and g.sword_tip.opacity < 1);
    try std.testing.expect(!hud.stepSwordTip(&g, .{}, pointer, size, 0.2));
    try std.testing.expectEqual(@as(f32, 0), g.sword_tip.opacity);

    const cave_index = for (g.caves.constSlice(), 0..) |c, i| {
        if (c.at.kind == .vine_cave) break i;
    } else return error.MissingTutorialVines;
    const door = g.caves.constSlice()[cave_index].at;
    g.clearFoes();
    g.pos = area.grounded(door.point(0, 0, 1.08));
    g.face = door.into;
    try std.testing.expectEqual(Reach.inspect_vines, g.reachable(area).?);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.cave_request == null and g.script.active);
    const thought = g.script.currentLine(&map.script).?;
    try std.testing.expectEqual(.hero, thought.portrait);
    try std.testing.expectEqualStrings("Dense vines block the way. Hmm...", thought.text.items());
    g.script.choose(&map.script, 0);

    var menu = @import("menu.zig").State{ .screen = .playing };
    _ = menu.update(.{ .tome = true }, false, pointer, size, 0.2);
    try std.testing.expectEqual(.character, menu.screen);
    menu.updateCharacter(&g, .{ .part = true }, pointer, size, 0.2);
    menu.updateCharacter(&g, .{}, pointer, size, 0.2);
    menu.updateCharacter(&g, .{ .right = true, .model = true }, pointer, size, 0.2);
    try std.testing.expectEqual(Weapon.sword, g.weapon());
    try std.testing.expect(!g.sword_tip.active and g.sword_tip.waiting_for_equip);
    menu.updateCharacter(&g, .{ .tome = true }, pointer, size, 0.2);
    try std.testing.expectEqual(.playing, menu.screen);
    try std.testing.expect(g.sword_tip.active and !g.sword_tip.waiting_for_equip);
    try std.testing.expectEqual(progression.Hand.right, g.sword_tip.hand.?);
    try std.testing.expect(hud.stepSwordTip(&g, .{ .back = true }, pointer, size, 0.2));

    g.update(.{ .attack = true, .aim = door.into }, area);
    advance(&g, ticksOf(attack_time) + 1, .{}, area);
    try std.testing.expectEqual(@as(u8, 0), g.caves.constSlice()[cave_index].hp);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(?usize, cave_index), g.cave_request);
}

test "the sword tip waits for the Tome to close and follows a left-hand equip" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.clearFoes();
    g.restoreCharacter(.new_game);
    g.acquire(.one(.sword));
    const hud = @import("hud.zig");
    const size = hud.View.reference;
    const pointer = rl.Vector2.init(0, 0);
    try std.testing.expect(hud.stepSwordTip(&g, .{ .confirm = true }, pointer, size, 0.2));
    var tome = @import("character_view.zig").State{};
    try std.testing.expect(tome.update(&g, .{ .tome = true }, pointer, size, 0.2));
    try std.testing.expect(!g.sword_tip.active and g.sword_tip.waiting_for_equip);

    tome = .{ .page = .equipment, .row = 2 };
    try std.testing.expect(!tome.update(&g, .{ .right = true }, pointer, size, 0.2));
    try std.testing.expectEqual(Weapon.sword, g.loadout.wielded(.left).?);
    try std.testing.expect(!g.sword_tip.active);
    try std.testing.expect(tome.update(&g, .{ .tome = true }, pointer, size, 0.2));
    try std.testing.expect(g.sword_tip.active and !g.sword_tip.waiting_for_equip);
    try std.testing.expectEqual(progression.Hand.left, g.sword_tip.hand.?);
    try std.testing.expect(hud.stepSwordTip(&g, .{ .confirm = true }, pointer, size, 0.2));

    g.update(.{ .guard_pressed = true }, area);
    try std.testing.expect(g.action == .swing and g.attack_left and g.attack_weapon == .sword);
    advance(&g, ticksOf(attack_time + action_recovery_delay) + 1, .{}, area);
    g.update(.{ .parry = true }, area);
    try std.testing.expect(g.action == .heavy and g.attack_left and g.attack_weapon == .sword);
    try std.testing.expect(tome.update(&g, .{}, pointer, size, 0.2));
    try std.testing.expect(!g.sword_tip.active);
}

test "a pickup beside an opening chest pays immediately and the repeat pickup toasts" {
    var w = @import("world.zig").World{};
    defer w.deinit();
    w.start = .{ .x = 0, .z = 1 };
    _ = try w.add(.{ .kind = .chest, .x = 0, .z = 0 });
    _ = try w.add(.{ .kind = .cracked_soul, .x = 0, .z = 1.5 });
    const area = try loadedArena(&w);
    defer area.destroy();
    var g = Game.fresh(area);
    g.update(.{ .interact = true }, area);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(cracked_soul_value, g.souls);
    try std.testing.expect(g.loot_notices.popups.len == 1 and g.loot_notices.toasts.len == 0);
    advance(&g, ticksOf(chest_model.open_time) + 1, .{}, area);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(2 * cracked_soul_value, g.souls);
    try std.testing.expect(g.loot_notices.popups.len == 1 and g.loot_notices.toasts.len == 1);
    try std.testing.expectEqual(Item.cracked_soul, g.loot_notices.toasts.constSlice()[0].item);
}

test "first pickups stack, repeat toasts stack by item and both expire independently" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.acquire(.one(.cracked_soul));
    g.advanceNotices(1);
    g.acquire(.one(.sword));
    try std.testing.expectEqual(@as(usize, 2), g.loot_notices.popups.len);
    g.sword_tip = .{};
    g.acquire(.one(.cracked_soul));
    g.acquire(.one(.sword));
    g.acquire(.one(.cracked_soul));
    try std.testing.expect(!g.sword_tip.active);
    try std.testing.expectEqual(3 * cracked_soul_value, g.souls);
    try std.testing.expectEqual(@as(usize, 2), g.loot_notices.toasts.len);
    try std.testing.expectEqual(@as(u16, 2), g.loot_notices.toasts.constSlice()[0].count);
    try std.testing.expectEqual(@as(u16, 1), g.loot_notices.toasts.constSlice()[1].count);

    g.advanceNotices(LootNotices.duration - LootNotices.fade / 2 - 1);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), g.loot_notices.popups.constSlice()[0].opacity(g.loot_notices.time), 0.001);
    g.advanceNotices(1 - LootNotices.fade);
    try std.testing.expectEqual(Item.sword, g.loot_notices.popups.constSlice()[0].item);
    try std.testing.expectEqual(@as(usize, 2), g.loot_notices.toasts.len);
    g.advanceNotices(1);
    try std.testing.expect(g.loot_notices.popups.len == 0 and g.loot_notices.toasts.len == 0);
    try std.testing.expectEqual(@as(f32, 0), g.time);
    g.acquire(.one(.cracked_soul));
    try std.testing.expect(g.loot_notices.popups.len == 0 and g.loot_notices.toasts.len == 1);
}

test "repeat pickups extend a visible toast without replaying its entrance" {
    var notices = LootNotices{};
    notices.gain(.cracked_soul, 1, cracked_soul_value);
    notices.gain(.cracked_soul, 1, cracked_soul_value);
    notices.advance(1);
    notices.gain(.cracked_soul, 1, cracked_soul_value);
    const toast = notices.toasts.constSlice()[0];
    try std.testing.expectEqual(@as(u16, 2), toast.count);
    try std.testing.expectEqual(@as(f32, 0), toast.at);
    try std.testing.expectEqual(@as(f32, 1), toast.opacity(notices.time));
    notices.advance(LootNotices.duration - 0.5);
    try std.testing.expectEqual(@as(f32, 1), toast.opacity(notices.time));
    notices.advance(0.5);
    try std.testing.expectEqual(@as(usize, 0), notices.toasts.len);
}

test "a soul loot notice records only the credit that fits in the wallet" {
    var g = Game{ .souls = std.math.maxInt(u16) - 5 };
    defer g.deinit();
    g.acquire(.one(.cracked_soul));
    try std.testing.expectEqual(std.math.maxInt(u16), g.souls);
    try std.testing.expectEqual(@as(u32, 5), g.loot_notices.popups.constSlice()[0].souls);
    g.acquire(.one(.cracked_soul));
    try std.testing.expectEqual(@as(usize, 0), g.loot_notices.toasts.len);
}

test "a toast renewed during its exit fades back from its current opacity" {
    var notices = LootNotices{};
    notices.gain(.cracked_soul, 1, cracked_soul_value);
    notices.gain(.cracked_soul, 1, cracked_soul_value);
    notices.advance(LootNotices.duration - LootNotices.fade / 2);
    const fading = notices.toasts.constSlice()[0].opacity(notices.time);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), fading, 0.001);
    notices.gain(.cracked_soul, 1, cracked_soul_value);
    const revived = notices.toasts.constSlice()[0];
    try std.testing.expectApproxEqAbs(fading, revived.opacity(notices.time), 0.001);
    try std.testing.expectEqual(@as(f32, 0), revived.at);
    try std.testing.expectEqual(@as(f32, 1), revived.opacity(notices.time + LootNotices.fade));
    notices.advance(LootNotices.fade);
    notices.dismiss();
    notices.advance(LootNotices.fade / 2);
    const dismissed = notices.toasts.constSlice()[0].opacity(notices.time);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), dismissed, 0.001);
    notices.gain(.cracked_soul, 1, cracked_soul_value);
    const replaced = notices.toasts.constSlice()[0];
    try std.testing.expectEqual(@as(u16, 1), replaced.count);
    try std.testing.expectApproxEqAbs(dismissed, replaced.opacity(notices.time), 0.001);
}

test "pickup popups and toasts follow the traveler with their dismissal fades" {
    const area = try arena.testArena();
    defer area.destroy();
    var surface = Game.fresh(area);
    surface.time = 60;
    surface.acquire(.default);
    surface.advanceNotices(0.5);
    surface.acquire(.default);
    surface.advanceNotices(0.5);
    surface.loot_notices.dismiss();

    var cave = Game.fresh(area);
    cave.takeTraveler(&surface);
    const popup = cave.loot_notices.popups.constSlice()[0];
    const toast = cave.loot_notices.toasts.constSlice()[0];
    try std.testing.expectEqual(@as(f32, 1), cave.loot_notices.time - popup.at);
    try std.testing.expectEqual(@as(f32, 0.5), cave.loot_notices.time - toast.at);
    cave.advanceNotices(LootNotices.fade / 2);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), popup.opacity(cave.loot_notices.time), 0.001);
    cave.advanceNotices(LootNotices.fade);
    try std.testing.expect(cave.loot_notices.popups.len == 0 and cave.loot_notices.toasts.len == 1);
    cave.loot_notices.dismiss();
    cave.advanceNotices(LootNotices.fade);
    try std.testing.expect(cave.loot_notices.toasts.len == 0);
    cave.acquire(.default);
    try std.testing.expect(cave.loot_notices.popups.len == 0 and cave.loot_notices.toasts.len == 1);
}

test "a wall between the hero and a chest blocks its prompt and interaction" {
    var w = @import("world.zig").World{};
    defer w.deinit();
    w.start = .{ .x = 0, .z = 1.14 };
    _ = try w.add(.{ .kind = .chest, .x = 0, .z = 0 });
    const wall = try w.add(.{ .kind = .wall, .x = 0, .z = 0.55, .shape = .{ .w = 1, .d = 0.2, .top = 2 } });
    const area = try loadedArena(&w);
    defer area.destroy();
    var g = Game.fresh(area);
    try std.testing.expect(g.reachable(area) == null);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.chests.constSlice()[0].opened == null);
    w.get(wall).?.x = 4;
    try area.load(&w);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.chests.constSlice()[0].opened != null);
}

fn crystalTestWorld(w: *@import("world.zig").World) !void {
    w.start = .{ .x = 0, .z = crystal_model.seat_gap + 0.3 };
    _ = try w.add(.{ .kind = .crystal, .x = 0, .z = 0 });
    _ = try w.add(.{ .kind = .pib, .x = 9, .z = 0 });
    _ = try w.add(.{ .kind = .chest, .x = -6, .z = 0 });
    _ = try w.add(.{ .kind = .cracked_soul, .x = -6, .z = 4 });
}

fn restUntilRenewed(g: *Game, area: *arena.Arena) !void {
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.resting != null);
    while (!g.resting.?.renewed) g.update(.{}, area);
}

test "bow quick and charged shots spend ammo at release and an empty quiver refuses both" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.with(.{ .arrows = 2 }, area);
    g.update(.{ .swap_weapon = true, .guard = true }, area);
    try std.testing.expect(g.weapon() == .bow and !g.guard);
    g.update(.{ .attack = true }, area);
    try std.testing.expectEqual(Action.quick_shot, g.action);
    try std.testing.expectEqual(@as(u8, 2), g.arrows);
    advance(&g, ticksOf(quick_shot.weight.time) + 1, .{}, area);
    try std.testing.expectEqual(@as(u8, 1), g.arrows);

    g.update(.{ .heavy = true }, area);
    try std.testing.expectEqual(Action.charged_shot, g.action);
    var saw_rise = false;
    var saw_fall = false;
    var saw_peak = false;
    while (g.action == .charged_shot) {
        const alpha = g.bowGlint();
        if (alpha == 1) saw_peak = true;
        if (alpha > 0 and alpha < 1) {
            if (saw_peak) saw_fall = true else saw_rise = true;
        }
        if (g.actionProgress() < charged_shot.weight.contact) try std.testing.expectEqual(@as(u8, 1), g.arrows);
        g.update(.{}, area);
    }
    try std.testing.expect(saw_rise and saw_peak and saw_fall);
    try std.testing.expectEqual(@as(u8, 0), g.arrows);
    const stamina = g.stamina;
    g.update(.{ .attack = true }, area);
    g.update(.{ .heavy = true }, area);
    try std.testing.expect(g.action == .idle and g.arrows == 0 and g.dry_bow > 0 and g.stamina >= stamina);
    g.update(.{ .swap_weapon = true, .attack = true }, area);
    try std.testing.expect(g.weapon() == .sword and g.action == .swing);
}

test "bow arrows keep bow scaling after a weapon swap and stop at the closest target or stone" {
    for ([_]bool{ false, true }) |blocked| {
        var map = @import("world.zig").World{};
        defer map.deinit();
        if (blocked) _ = try map.add(.{ .kind = .wall, .x = 0, .z = 2, .shape = .{ .w = 2, .d = 0.45, .top = 2 } });
        const area = try loadedArena(&map);
        defer area.destroy();
        var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1), .stats = Stats{ .dexterity = 30 }, .loadout = progression.Loadout{ .right_slot = 1 } }, area);
        g.foes[0] = .spawn(.golem, v(0, 0, 6));
        g.foes[1] = .spawn(.golem, v(0, 0, 4));
        g.start(.charged_shot);
        g.aimBow();
        g.fireArrow(&charged_shot, area);
        g.loadout.put(.right, 1, .mace);
        var stopped = false;
        for (0..ticksOf(1)) |_| {
            g.advanceArrows(area, true);
            for (g.shots.constSlice()) |arrow| stopped = stopped or arrow.flight.stopped != null;
        }
        try std.testing.expect(stopped and g.shots.len == 0);
        try std.testing.expectEqual(g.foes[0].max_hp, g.foes[0].hp);
        try std.testing.expectEqual(g.foes[1].max_hp - if (blocked) @as(u8, 0) else 2 * charged_shot.weight.damage, g.foes[1].hp);
    }
}

test "bow at full draw points the nocked shaft through a locked foe above the hero" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1), .loadout = progression.Loadout{ .right_slot = 1 } }, area);
    g.foes[0] = .spawn(.bloat, v(0, 0, 4));
    g.foes[0].pos.y += 2;
    g.target = 0;
    g.start(.charged_shot);
    g.timer = charged_shot.weight.time * (1 - charged_shot.weight.contact);
    g.aimBow();
    try std.testing.expect(g.bow_direction.y > 0);
    const pose = @import("art.zig").Actors.init(&g, area);
    const at = g.bowShelf().add(g.bow_direction.scale(bow.arrow_length - charged_shot.pull));
    try std.testing.expectApproxEqAbs(@as(f32, 0), rl.math.vector3Distance(at, pose.rig.bowGlintPoint()), 0.0001);
    g.fireArrow(&charged_shot, area);
    for (0..ticksOf(0.5)) |_| g.advanceArrows(area, true);
    try std.testing.expectEqual(@as(u8, 0), g.foes[0].hp);
}

test "locked arrows and Firebolts hit a bloat directly overhead" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1) }, area);
    g.foes[0] = .spawn(.bloat, zero);
    g.foes[0].pos.y = 4;
    g.target = 0;
    g.aimBow();
    g.fireArrow(&charged_shot, area);
    for (0..ticksOf(0.5)) |_| g.advanceArrows(area, true);
    try std.testing.expectEqual(@as(u8, 0), g.foes[0].hp);

    g.foes[0] = .spawn(.bloat, zero);
    g.foes[0].pos.y = 4;
    g.attack_weapon = .wand;
    g.fireSpell(area);
    for (0..ticksOf(0.5)) |_| g.advanceFirebolts(area, true);
    try std.testing.expectEqual(@as(u8, 0), g.foes[0].hp);
}

test "bow ammo survives an interrupted draw, a crystal rest and rising after death" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    try crystalTestWorld(&map);
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.with(.{ .arrows = 3, .loadout = progression.Loadout{ .right_slot = 1 } }, area);
    g.update(.{ .heavy = true }, area);
    try std.testing.expectEqual(Action.charged_shot, g.action);
    g.start(.stagger);
    advance(&g, ticksOf(stagger_time) + 1, .{}, area);
    try std.testing.expect(g.arrows == 3 and g.shots.len == 0);
    try restUntilRenewed(&g, area);
    try std.testing.expectEqual(@as(u8, 3), g.arrows);
    g.die();
    g.rise(area);
    try std.testing.expect(g.arrows == 3 and g.weapon() == .bow);
}

test "a left-hand Firebolt request checks both resources before spending" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.clearFoes();
    g.loadout.cycle(.left);
    g.memorized = .firebolt;
    g.mana = cast_mana - 1;
    g.update(.{ .guard_pressed = true }, area);
    try std.testing.expectEqual(Action.idle, g.action);
    try std.testing.expectEqual(g.stats.maxStamina(), g.stamina);
    try std.testing.expectEqual(cast_mana - 1, g.mana);
    g.mana = cast_mana;
    g.stamina = cast_stamina - 1;
    g.rest = 1;
    g.update(.{ .guard_pressed = true }, area);
    try std.testing.expectEqual(Action.idle, g.action);
    try std.testing.expectEqual(cast_mana, g.mana);
    g.stamina = cast_stamina;
    g.update(.{ .guard_pressed = true }, area);
    try std.testing.expectEqual(Action.cast, g.action);
    try std.testing.expect(g.attack_left and g.attack_weapon == .wand);
    try std.testing.expectEqual(@as(f32, 0), g.mana);
    try std.testing.expectEqual(@as(f32, 0), g.stamina);
}

test "heavy bow and Firebolt hold their charge, move slowly, and fire once on release" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    for ([_]Weapon{ .bow, .wand, .staff }) |item| {
        const projectile: Action = if (item == .bow) .charged_shot else .cast;
        var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1), .arrows = @as(u8, 2), .memorized = @as(?progression.Spell, .firebolt), .loadout = progression.Loadout{ .right = .{ item, .sword } } }, area);
        g.update(.{ .heavy = true, .heavy_held = true }, area);
        advance(&g, ticksOf(1), .{ .heavy_held = true }, area);
        try std.testing.expectEqual(projectile, g.action);
        try std.testing.expectEqual(Charge.Phase.held, g.charge.?.phase);
        try std.testing.expectEqual(@as(u8, 2), g.arrows);
        try std.testing.expectEqual(@as(usize, 0), g.firebolts.len);
        const timer = g.timer;
        const stamina = g.stamina;
        const mana = g.mana;
        const travel_ticks = 24;
        advance(&g, travel_ticks, .{ .heavy_held = true, .move = v(1, 0, 0), .run = true }, area);
        try std.testing.expectEqual(timer, g.timer);
        try std.testing.expectEqual(stamina, g.stamina);
        try std.testing.expectEqual(mana, g.mana);
        try std.testing.expectApproxEqAbs(hero_motion.guard_speed * tick * travel_ticks, g.pos.x, 0.001);
        try std.testing.expectEqual(v(0, 0, 1), g.face);
        if (item == .bow) {
            const pose = @import("art.zig").Actors.init(&g, area);
            try std.testing.expect(g.bowGlint() > 0 and pose.rig.nock_opacity == 1);
        }
        g.update(.{ .aim = v(1, 0, 0) }, area);
        try std.testing.expect(g.charge == null);
        try std.testing.expectEqual(v(1, 0, 0), g.face);
        try std.testing.expectEqual(if (item == .bow) @as(u8, 1) else @as(u8, 2), g.arrows);
        if (item == .bow) try std.testing.expectEqual(@as(usize, 1), g.shots.len) else try std.testing.expectEqual(@as(usize, 1), g.firebolts.len);
        advance(&g, 8, .{ .heavy_held = true }, area);
        if (item == .bow) try std.testing.expectEqual(@as(u8, 1), g.arrows) else try std.testing.expectEqual(@as(usize, 1), g.firebolts.len);
    }
}

test "letting go of a heavy bow shot early commits the original release" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .arrows = @as(u8, 2), .loadout = progression.Loadout{ .right_slot = 1 } }, area);
    g.clearFoes();
    g.update(.{ .heavy = true, .heavy_held = true }, area);
    const release = v(1, 0, 0);
    g.update(.{ .heavy_release_aim = release }, area);
    try std.testing.expectEqual(Charge.Phase.committed, g.charge.?.phase);
    try std.testing.expectEqual(@as(u8, 2), g.arrows);
    for (0..ticksOf(charged_shot.weight.time)) |_| {
        g.update(.{ .heavy_held = true, .aim = release.negate() }, area);
        if (g.shots.len != 0) break;
    }
    try std.testing.expectEqual(@as(u8, 1), g.arrows);
    try std.testing.expectEqual(@as(usize, 1), g.shots.len);
    try std.testing.expect(g.shots.constSlice()[0].flight.dir.x > 0.99);
}

test "the left-hand action can hold Firebolt while the right hand keeps a sword" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .memorized = @as(?progression.Spell, .firebolt), .loadout = progression.Loadout{ .left_slot = 1 } }, area);
    g.clearFoes();
    g.update(.{ .guard_pressed = true, .guard = true }, area);
    advance(&g, ticksOf(1), .{ .guard = true }, area);
    try std.testing.expect(g.action == .cast and g.attack_left and g.firebolts.len == 0 and g.holdsCharge());
    g.update(.{}, area);
    try std.testing.expect(g.firebolts.len == 1 and !g.holdsCharge());
}

test "Firebolt retains its staff potency after a hand swap and stops at stone or the nearest foe" {
    for ([_]bool{ false, true }) |blocked| {
        var map = @import("world.zig").World{};
        defer map.deinit();
        if (blocked) _ = try map.add(.{ .kind = .wall, .x = 0, .z = 2, .shape = .{ .w = 2, .d = 0.45, .top = 2 } });
        const area = try loadedArena(&map);
        defer area.destroy();
        var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1), .stats = Stats{ .intelligence = 24 } }, area);
        g.attack_weapon = .wand;
        g.fireSpell(area);
        const wand_damage = g.firebolts.constSlice()[0].damage;
        g.firebolts.len = 0;
        g.loadout.put(.right, 0, .staff);
        g.attack_weapon = .staff;
        g.fireSpell(area);
        const damage = g.firebolts.constSlice()[0].damage;
        try std.testing.expect(damage > wand_damage);
        try std.testing.expect(damage > (Stats{}).weaponDamage(.staff, staff_bolt_damage));
        g.loadout.cycle(.right);
        g.stats = .{};
        g.foes[0] = .spawn(.golem, v(0, 0, 6));
        g.foes[1] = .spawn(.golem, v(0, 0, 4));
        for (0..ticksOf(1)) |_| g.advanceFirebolts(area, true);
        try std.testing.expectEqual(@as(usize, 0), g.firebolts.len);
        try std.testing.expectEqual(g.foes[0].max_hp, g.foes[0].hp);
        try std.testing.expectEqual(g.foes[1].max_hp - if (blocked) @as(u8, 0) else damage, g.foes[1].hp);
    }
}

test "hand swap inputs skip empty slots and can select gear from a saved empty slot" {
    const area = try arena.testArena();
    defer area.destroy();
    const loadout = progression.Loadout{ .right = .{ .sword, .empty }, .left = .{ .empty, .buckler } };
    var g = Game.with(.{ .loadout = loadout }, area);
    g.clearFoes();
    g.stamina = 0;
    g.update(.{ .attack = true }, area);
    try std.testing.expectEqual(Action.swing, g.queued);
    g.update(.{ .swap_weapon = true }, area);
    try std.testing.expectEqual(loadout, g.loadout);
    try std.testing.expectEqual(Action.swing, g.queued);
    g.update(.{ .swap_left = true }, area);
    try std.testing.expectEqual(Weapon.buckler, g.loadout.wielded(.left).?);
    g.update(.{ .swap_weapon = true, .swap_left = true }, area);
    try std.testing.expectEqual(Weapon.sword, g.loadout.wielded(.right).?);
    try std.testing.expectEqual(Weapon.buckler, g.loadout.wielded(.left).?);
    try std.testing.expectEqual(progression.Hand.left, g.loadout.last_swapped);
}

test "equipment keeps its owning hand while fading and recognizes identical gear swapped between hands" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .loadout = progression.Loadout{ .left = .{ .buckler, .staff } } }, area);
    g.clearFoes();
    try std.testing.expectEqual(Weapon.sword, g.heldForHand(.right).?.item.?);
    try std.testing.expectEqual(Weapon.buckler, g.heldForHand(.left).?.item.?);

    g.update(.{ .swap_left = true }, area);
    g.update(.{}, area);
    const departing = g.heldForHand(.right).?;
    try std.testing.expect(departing.item == .sword and departing.opacity > 0 and departing.opacity < 1);
    for (0..ticksOf(0.5)) |_| g.update(.{}, area);
    try std.testing.expectEqual(Weapon.staff, g.heldForHand(.left).?.item.?);
    try std.testing.expectEqual(@as(f32, 1), g.heldForHand(.left).?.opacity);
    try std.testing.expect(g.heldForHand(.right) == null);

    g.loadout.put(.right, 0, .staff);
    g.update(.{}, area);
    try std.testing.expectEqual(Weapon.staff, g.heldForHand(.right).?.item.?);
    try std.testing.expectEqual(@as(f32, 1), g.heldForHand(.right).?.opacity);
    try std.testing.expect(g.heldForHand(.left) == null);
}

test "an immediate left-hand swing has its blade by the start of the swipe" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]Weapon{ .wand, .staff }) |prior| {
        var g = Game.with(.{ .loadout = progression.Loadout{ .right = .{ .buckler, .bow }, .left = .{ prior, .sword }, .last_swapped = .left } }, area);
        g.clearFoes();
        g.update(.{ .swap_left = true, .attack = true }, area);
        try std.testing.expect(g.action == .swing and g.attack_left);
        for (0..ticksOf(light_strike.time)) |_| {
            if (g.actionProgress() >= melee.light_start) break;
            g.update(.{}, area);
        }
        try std.testing.expectEqual(Weapon.sword, g.held_off.item.?);
        try std.testing.expectEqual(@as(f32, 1), g.held_off.opacity);
    }
}

test "crystal gains, spells and loadout survive death while souls are lost" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    try crystalTestWorld(&map);
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    g.souls = 3 * Game.passive_price;
    try std.testing.expect(!g.buyPassive() and !g.memorizeFirebolt());
    try restUntilRenewed(&g, area);
    while (!g.atCrystal()) g.update(.{}, area);
    const before = g.stats;
    try std.testing.expect(g.buyPassive() and g.allocatePassive(.strength));
    try std.testing.expect(g.buyPassive() and g.allocatePassive(.vitality));
    try std.testing.expect(g.stats.maxHp() > before.maxHp());
    try std.testing.expect(g.memorizeFirebolt());
    g.loadout.put(.right, 0, .mace);
    g.die();
    try std.testing.expectEqual(@as(u16, 0), g.character().souls);
    g.rise(area);
    try std.testing.expectEqual(Weapon.mace, g.weapon());
    try std.testing.expectEqual(progression.Spell.firebolt, g.memorized.?);
    try std.testing.expect(g.passives.has(.strength) and g.passives.has(.vitality));
    try std.testing.expectEqual(g.stats.maxHp(), g.hp);
}

test "the off-hand attack gets the hero up from a crystal" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    try crystalTestWorld(&map);
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    try restUntilRenewed(&g, area);
    while (!g.atCrystal()) g.update(.{}, area);
    g.update(.{ .guard_pressed = true }, area);
    try std.testing.expect(g.resting.?.rising == null);
    g.loadout.put(.left, 0, .wand);
    g.update(.{ .guard_pressed = true }, area);
    try std.testing.expect(g.resting.?.rising != null);
}

test "resting at a crystal seats the hero, renews him under the curtain and rises on input once he can listen" {
    var w = @import("world.zig").World{};
    defer w.deinit();
    try crystalTestWorld(&w);
    const area = try loadedArena(&w);
    defer area.destroy();
    var g = Game.fresh(area);
    const pib = &g.foes[0];
    const home = pib.pos;
    try std.testing.expectEqual(FoeKind.pib, pib.kind);
    pib.pos = v(9, 0, 6);
    pib.hp = 1;
    g.hp = 1;
    g.life_flasks = 0;
    g.mana_flasks = 0;
    g.ailments.poison = 3;
    g.ailments.bleeding = 2;
    g.ailments.spurt = Game.heartbeat / 2;
    g.items.appendAssumeCapacity(.{ .pos = v(2, 0, 2), .born = 0, .dropped = true });
    const placed = g.items.len - 1;
    try std.testing.expectEqual(Reach{ .crystal = 0 }, g.reachable(area).?);
    g.climb = .{ .ladder = 0, .t = 0, .up = true };
    try std.testing.expect(g.reachable(area) == null);
    g.climb = null;
    g.action = .roll;
    try std.testing.expect(!std.meta.eql(g.reachable(area), @as(?Reach, .{ .crystal = 0 })));
    g.action = .idle;

    g.update(.{ .interact = true, .guard = true }, area);
    try std.testing.expect(g.resting != null and g.reachable(area) == null and !g.guard);
    try std.testing.expectEqual(Respawn{ .pos = g.resting.?.seat, .face = g.resting.?.face_to }, g.respawn.?);
    advance(&g, ticksOf(sit_time + curtain_down) - 2, .{ .interact = true, .move = v(1, 0, 0) }, area);
    const rest = g.resting.?;
    try std.testing.expect(!rest.renewed and rest.rising == null and rest.curtain() > 0.9);
    try std.testing.expectEqual(@as(i32, 1), g.hp);
    try std.testing.expectEqual(v(9, 0, 6), pib.pos);
    const foot = g.crystals.constSlice()[0].at.site().foot;
    try std.testing.expectApproxEqAbs(crystal_model.seat_gap, distXZ(g.pos, foot), 0.01);
    try std.testing.expect(rl.math.vector3DotProduct(g.face, calc.dirXZ(foot, g.pos)) < -0.999);

    advance(&g, 3, .{}, area);
    try std.testing.expect(g.resting.?.renewed);
    try std.testing.expectEqual(g.stats.maxHp(), g.hp);
    try std.testing.expectEqual(starting_life_flasks, g.life_flasks);
    try std.testing.expectEqual(starting_mana_flasks, g.mana_flasks);
    try std.testing.expectEqual(@as(f32, 0), g.ailments.poison);
    try std.testing.expect(g.ailments.bleeding == 0 and g.ailments.spurt == 0);
    try std.testing.expectEqual(placed, g.items.len);
    try std.testing.expectEqual(home, pib.pos);
    try std.testing.expectEqual(pib.tune().hp, pib.hp);
    try std.testing.expectEqual(g.pos, g.respawn.?.pos);

    while (!g.resting.?.listening()) g.update(.{}, area);
    try std.testing.expect(g.crystals.constSlice()[0].glow > 0.99);
    g.update(.{ .move = v(1, 0, 0) }, area);
    try std.testing.expect(g.resting.?.rising != null);
    advance(&g, ticksOf(rise_time) + 1, .{}, area);
    try std.testing.expect(g.resting == null and g.seated() == 0);
    try std.testing.expect(g.crystals.constSlice()[0].glow < 1);
    advance(&g, ticksOf(dim_time) + 1, .{}, area);
    try std.testing.expectEqual(@as(f32, 0), g.crystals.constSlice()[0].glow);
}

test "death rises at the last crystal with souls lost and opened chests, gathered items and dropped loot kept in bounds" {
    var w = @import("world.zig").World{};
    defer w.deinit();
    try crystalTestWorld(&w);
    const area = try loadedArena(&w);
    defer area.destroy();
    var g = Game.fresh(area);
    g.souls = 40;
    g.hp = 0;
    g.life_flasks = 0;
    g.mana_flasks = 0;
    g.selected_flask = .mana;
    g.pos = v(-3, 0, -3);
    g.rise(area);
    try std.testing.expectEqual(area.heroStart(), g.pos);
    try std.testing.expectEqual(@as(u32, 0), g.souls);
    try std.testing.expectEqual(starting_life_flasks, g.life_flasks);
    try std.testing.expectEqual(starting_mana_flasks, g.mana_flasks);
    try std.testing.expectEqual(Flask.mana, g.selected_flask);

    try restUntilRenewed(&g, area);
    const spot = g.respawn.?;
    g.chests.slice()[0].opened = g.time;
    g.items.slice()[0].collected = g.time;
    const placed = g.items.len;
    for (0..item_capacity * 2) |_| {
        g.items.appendAssumeCapacity(.{ .pos = v(3, 0, 3), .born = g.time, .dropped = true });
        g.souls = 25;
        g.hp = 0;
        g.pos = v(5, 0, 5);
        g.foes[0].hp = 0;
        g.rise(area);
    }
    try std.testing.expectEqual(spot.pos, g.pos);
    try std.testing.expectEqual(spot.face, g.face);
    try std.testing.expectEqual(@as(u32, 0), g.souls);
    try std.testing.expectEqual(g.stats.maxHp(), g.hp);
    try std.testing.expect(g.resting == null and g.crystals.constSlice()[0].glow == 0);
    try std.testing.expectEqual(placed, g.items.len);
    try std.testing.expect(g.chests.constSlice()[0].opened != null and g.items.constSlice()[0].collected != null);
    try std.testing.expect(g.foes[0].hp > 0);
}

test "a crystal at a cliff edge keeps the resting hero on the supported tier" {
    var w = @import("world.zig").World{};
    defer w.deinit();
    arena.terrain.paint(&w, -5, 0, -4, 4, 1);
    w.start = .{ .x = -0.19, .z = 0.25 };
    _ = try w.add(.{ .kind = .crystal, .x = -1.5, .z = 0.25 });
    const area = try loadedArena(&w);
    defer area.destroy();
    var g = Game.fresh(area);
    try std.testing.expectEqual(arena.terrain.step, g.pos.y);
    const from = g.pos;
    try restUntilRenewed(&g, area);
    try std.testing.expectEqual(from, g.resting.?.seat);
    try std.testing.expectEqual(area.grounded(g.pos), g.respawn.?.pos);
}

test "resting at a crystal from a fallen bridge keeps the seat and respawn on the deck" {
    const world = @import("world.zig");
    var map = try world.loadBundled(world.bridge_fixture);
    defer map.deinit();
    _ = try map.add(.{ .kind = .crystal, .x = -4.1, .z = -2.5 });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    area.fellBridge(0);
    _ = area.advanceBridges(arena.bridge.fall_time);
    const span = area.bridges()[0];
    g.pos = span.deck(0, (-2.4 - span.root.x) / span.run);
    try std.testing.expect(area.rise(g.pos.x, g.pos.z) < g.pos.y);
    try restUntilRenewed(&g, area);
    const seat = g.resting.?.seat;
    try std.testing.expect(area.rise(seat.x, seat.z) < seat.y);
    try std.testing.expectEqual(area.walkingHeight(seat), seat.y);
    try std.testing.expectEqual(seat, g.respawn.?.pos);
    g.rise(area);
    try std.testing.expectEqual(seat, g.pos);
}

test "respawn clears a start or crystal seat covered by a landed boulder" {
    const world = @import("world.zig");
    var map = world.World{};
    defer map.deinit();
    try crystalTestWorld(&map);
    const trigger = v(5, 0, 5);
    const location = world.boundedName("collapse");
    _ = try map.add(.{ .kind = .location, .x = trigger.x, .z = trigger.z, .shape = .{ .w = 2, .d = 2 }, .location_name = location });
    _ = try map.add(.{ .kind = .boulder, .x = map.start.x, .z = map.start.z, .location_name = location });
    const area = try loadedArena(&map);
    defer area.destroy();
    for ([_]bool{ false, true }) |rested| {
        var g = Game.fresh(area);
        if (rested) try restUntilRenewed(&g, area);
        const covered = if (g.respawn) |spot| spot.pos else area.heroStart();
        g.pos = trigger;
        try std.testing.expect(area.advanceBoulders(g.pos, arena.DropBoulder.fall_time).isSet(0));
        try std.testing.expect(!area.fitsAt(covered, roll_radius));
        g.die();
        g.rise(area);
        try std.testing.expect(g.state == .playing and area.fitsAt(g.pos, g.bodyRadius()));
        try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    }
}

test "a brief escape resets the leash timer and a sustained escape sends foes home wounded" {
    var map = @import("world.zig").World{ .floor_w = 64, .floor_d = 64 };
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    for ([_]FoeKind{ .pib, .slime, .golem, .bloat }) |kind| {
        var foe = Foe.spawn(kind, zero);
        foe.hp = 1;
        foe.state = .chase;
        g.pos = v(leash_radius + 4, 0, 0);
        for (0..ticksOf(leash_grace / 2)) |_| g.advanceFoe(&foe, area);
        try std.testing.expectEqual(FoeState.chase, foe.state);
        g.pos.x = leash_radius - 1;
        g.advanceFoe(&foe, area);
        try std.testing.expectEqual(0, foe.outside_time);
        g.pos.x = leash_radius + 4;
        for (0..ticksOf(leash_grace) + 2) |_| g.advanceFoe(&foe, area);
        try std.testing.expectEqual(FoeState.returning, foe.state);
        for (0..ticksOf(return_timeout)) |_| {
            g.advanceFoe(&foe, area);
            if (foe.state == .idle) break;
        }
        try std.testing.expectEqual(FoeState.idle, foe.state);
        try std.testing.expect(distXZ(foe.pos, foe.home) < 0.6);
        try std.testing.expectEqual(1, foe.hp);
        g.pos = v(2, 0, 0);
        g.advanceFoe(&foe, area);
        try std.testing.expectEqual(FoeState.chase, foe.state);
    }
}

test "attack-moving home acquires beyond melee range, pursues, fights and resumes the home order" {
    var map = @import("world.zig").World{ .floor_w = 96, .floor_d = 96 };
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    var foe = Foe.spawn(.slime, zero);
    foe.pos.x = leash_radius + 1;
    foe.state = .returning;
    foe.return_left = return_timeout;
    g.pos = foe.pos;
    g.pos.x += aggro_range - 0.5;
    const encounter_x = foe.pos.x;
    for (0..ticksOf(6)) |_| {
        g.advanceFoe(&foe, area);
        if (foe.state == .windup) break;
    }
    try std.testing.expectEqual(FoeState.windup, foe.state);
    try std.testing.expect(foe.pos.x > encounter_x + 1);
    g.pos.x += aggro_range * 2;
    for (0..ticksOf(8)) |_| {
        g.advanceFoe(&foe, area);
        if (foe.pos.x < encounter_x) break;
    }
    try std.testing.expectEqual(FoeState.returning, foe.state);
    try std.testing.expect(foe.pos.x < encounter_x);
    g.pos.x = foe.pos.x + 3;
    g.advanceFoe(&foe, area);
    try std.testing.expectEqual(FoeState.chase, foe.state);
}

test "a foe that gives up on getting home still spots the hero where it stopped" {
    var map = @import("world.zig").World{ .floor_w = 96, .floor_d = 96 };
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    var foe = Foe.spawn(.pib, zero);
    foe.pos.x = leash_radius * 2;
    foe.state = .returning;
    foe.return_left = tick;
    g.pos = v(-leash_radius * 2, 0, 0);
    g.advanceFoe(&foe, area);
    try std.testing.expectEqual(FoeState.idle, foe.state);
    g.pos = foe.pos;
    g.pos.x += 2;
    g.advanceFoe(&foe, area);
    try std.testing.expectEqual(FoeState.chase, foe.state);
}

test "vitality and endurance set resource pools, healing and guarded recovery" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .stats = Stats{ .vitality = 50, .endurance = 20 } }, area);
    g.clearFoes();
    try std.testing.expectEqual(300, g.hp);
    try std.testing.expectEqual(175, g.stamina);
    g.hp -= 1;
    g.update(.{ .drink_flask = true }, area);
    advance(&g, ticksOf(drink_time), .{}, area);
    try std.testing.expectEqual(300, g.hp);
    try std.testing.expectEqual(starting_life_flasks - 1, g.life_flasks);
    g.stamina = 150;
    g.update(.{}, area);
    try std.testing.expectApproxEqAbs(150 + 50.4 * tick, g.stamina, 0.0001);
    const before = g.stamina;
    g.update(.{ .guard = true }, area);
    try std.testing.expectApproxEqAbs(before + 12 * tick, g.stamina, 0.0001);
}

test "both starter sword attacks use dexterity and heavy weapons use strength" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .stats = Stats{ .dexterity = 30 } }, area);
    for ([_]Action{ .swing, .heavy }) |action| {
        const foe = &g.foes[0];
        foe.* = .spawn(.golem, zero);
        g.strike(0, action, g.foes[0].pos, area);
        try std.testing.expectEqual(foe.max_hp - 2 * action.strike().?.damage, foe.hp);
    }
    try std.testing.expectEqual(3, g.stats.weaponDamage(.mace, 3));
    g.stats.strength = 30;
    try std.testing.expectEqual(6, g.stats.weaponDamage(.mace, 3));
}

test "mace and poleaxe use strength even for their light moves" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .stats = Stats{ .strength = 30, .dexterity = 10 } }, area);
    g.clearFoes();
    for ([_]Weapon{ .mace, .poleaxe }) |item| {
        g.loadout.put(.right, 0, item);
        g.action = .idle;
        g.stamina = g.stats.maxStamina();
        g.update(.{ .attack = true }, area);
        try std.testing.expectEqual(Action.swing, g.action);
        try std.testing.expectEqual(item, g.attack_weapon);
        const weight = strikeWeight(item, .swing).?;
        try std.testing.expect(weight.time > light_strike.time);
        const foe = &g.foes[0];
        foe.* = .spawn(.golem, zero);
        g.strike(0, .swing, g.foes[0].pos, area);
        try std.testing.expectEqual(foe.max_hp - 2 * weight.damage, foe.hp);
    }
}

test "the spear reaches down its point and leaves foes beside the thrust alone" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]Action{ .swing, .heavy }) |action| {
        var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1), .loadout = progression.Loadout{ .right = .{ .spear, .empty } } }, area);
        g.clearFoes();
        const weight = strikeWeight(.spear, action).?;
        g.foes[0] = .spawn(.slime_quarter, v(0, 0, 2.2));
        g.foes[1] = .spawn(.slime_quarter, v(0.9, 0, 1.4));
        for (g.foes[0..2]) |*foe| {
            foe.state = .stunned;
            foe.timer = weight.time;
        }
        g.update(.{ .attack = action == .swing, .heavy = action == .heavy }, area);
        try std.testing.expectEqual(action, g.action);
        advance(&g, ticksOf(weight.time * weight.contact), .{}, area);
        try std.testing.expect(g.struck.isSet(0));
        try std.testing.expect(!g.struck.isSet(1));
    }
}

test "allocations reach every derived character attribute" {
    var tree = progression.Tree{ .unspent = @intCast(std.enums.values(progression.NodeId).len - 1) };
    for (std.enums.values(progression.NodeId)) |node| {
        if (node != .root) try std.testing.expect(tree.allocate(node));
    }
    const stats = Stats.fromTree(tree);
    const base = Stats{};
    inline for (comptime std.enums.values(progression.Attribute)) |attr| {
        try std.testing.expect(@field(stats, @tagName(attr)) > @field(base, @tagName(attr)));
    }
    try std.testing.expect(stats.maxMana() > base.maxMana());
    try std.testing.expect(stats.manaRegen() > base.manaRegen());
}

test "luck increases an eligible foe's drop probability" {
    var seed = std.Random.DefaultPrng.init(42);
    var boosted = seed;
    const stats = Stats{ .luck = 30 };
    var base_count: usize = 0;
    var boosted_count: usize = 0;
    for (0..4096) |_| {
        if ((Stats{}).rollsDrop(4, seed.random())) base_count += 1;
        if (stats.rollsDrop(4, boosted.random())) boosted_count += 1;
    }
    try std.testing.expect(base_count > 900 and base_count < 1150);
    try std.testing.expect(boosted_count > 1900 and boosted_count < 2200);
}

test "Pib drops follow the quarter chance and other foes leave no item" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.drop_luck = std.Random.DefaultPrng.init(37);
    var rolls = g.drop_luck;
    var expected: usize = 0;
    for (0..32) |_| {
        var pib = Foe.spawn(.pib, zero);
        g.defeat(&pib, area);
        if (rolls.random().uintLessThan(u16, 80) < 20) expected += 1;
    }
    try std.testing.expect(expected > 0 and expected < 32);
    var slime = Foe.spawn(.slime, zero);
    g.defeat(&slime, area);
    try std.testing.expectEqual(expected, g.items.len);
}

test "a drop from a foe on a bridge can be collected from its deck" {
    const world = @import("world.zig");
    var map = try world.loadBundled(world.bridge_fixture);
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayable(&map, null);
    var g = Game.with(.{ .stats = Stats{ .luck = std.math.maxInt(u8) } }, area);
    area.fellBridge(0);
    _ = area.advanceBridges(arena.bridge.fall_time);
    g.pos = area.bridges()[0].deck(0, 0.5);
    var pib = Foe.spawn(.pib, g.pos);
    g.defeat(&pib, area);
    try std.testing.expectEqual(@as(usize, 1), g.items.len);
    try std.testing.expectEqual(g.pos, g.items.constSlice()[0].pos);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.items.constSlice()[0].collected != null);
}

test "collecting a partially revealed pickup fades from its current brightness" {
    const duration = @import("vision.zig").TerrainFade.seconds;
    var pickup = GroundPickup{ .pos = zero, .born = 0 };
    try std.testing.expectEqual(@as(f32, 0), pickup.opacity(0));
    try std.testing.expectEqual(@as(f32, 1), pickup.opacity(duration));
    const mid = duration / 2;
    pickup.collected = mid;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), pickup.opacity(mid), 0.0001);
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), pickup.opacity(duration), 0.0001);
    try std.testing.expectEqual(@as(f32, 0), pickup.opacity(2 * duration));
}

test "a placed Cracked Soul waits for a nearby interact press and pays once" {
    const world = @import("world.zig");
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .cracked_soul, .x = 3, .z = 0 });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(usize, 1), g.items.len);
    g.pos = v(3, 0, 0);
    g.update(.{}, area);
    try std.testing.expectEqual(@as(u16, 0), g.souls);
    g.update(.{ .interact = true }, area);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(?usize, null), g.nearbyItem(area));
    try std.testing.expect(g.items.constSlice()[0].opacity(g.time) > 0);
    advance(&g, ticksOf(@import("vision.zig").TerrainFade.seconds), .{}, area);
    try std.testing.expectEqual(@as(f32, 0), g.items.constSlice()[0].opacity(g.time));
    try std.testing.expect(g.nearbyItem(area) == null);
    try std.testing.expectEqual(@as(u16, cracked_soul_value), g.souls);
}

test "a lethal blow awards the foe's souls and play carries on" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    g.souls = 0;
    g.foes[0].hp = 2;
    g.foes[0].timer = tuning(.pib).blows[0].tell;
    g.update(.{ .attack = true }, area);
    advance(&g, 40, .{}, area);
    try std.testing.expectEqual(.playing, g.state);
    for (g.foes) |f| try std.testing.expectEqual(@as(u8, 0), f.hp);
    try std.testing.expectEqual(tuning(.pib).souls, g.souls);
}

test "holding guard spends stamina, depleted guard breaks and back attacks bypass it" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    g.foes[0].timer = 0.25;
    advance(&g, 32, .{ .guard = true }, area);
    try std.testing.expectEqual(Feedback.block, g.feedback);
    try std.testing.expectApproxEqAbs(max_stamina - block_cost, g.stamina, 0.01);
    try std.testing.expect(g.velocity.z > 0 and g.hp == max_hp);
    g.foes[0].state = .windup;
    g.foes[0].timer = 0.001;
    g.stamina = 4;
    g.update(.{ .guard = true }, area);
    try std.testing.expectEqual(Feedback.break_guard, g.feedback);
    try std.testing.expectEqual(Action.stagger, g.action);
    try std.testing.expect(g.hp == max_hp - tuning(.pib).blows[0].damage and g.stamina == 0);

    var back = duel(area);
    back.update(.{ .guard = true, .aim = v(0, 0, 1) }, area);
    try std.testing.expectEqual(Feedback.hurt, back.feedback);
    try std.testing.expectEqual(@as(u8, max_hp - tuning(.pib).blows[0].damage), back.hp);
}

test "early roll avoids contact but roll recovery can be punished" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    g.update(.{ .roll = true, .move = v(1, 0, 0) }, area);
    try std.testing.expect(g.hp == max_hp and g.pos.x > 0 and g.stamina == max_stamina - roll_cost);
    g.action = .roll;
    g.timer = roll_time * 0.2;
    g.foes[0].state = .windup;
    g.foes[0].timer = tick;
    g.update(.{}, area);
    try std.testing.expect(g.hp == max_hp - tuning(.pib).blows[0].damage);
}

test "a heavy on a recovering foe leaves its recovery alone" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    sturdy(&g.foes[0]);
    g.foes[0].state = .recover;
    g.foes[0].timer = 2;
    g.update(.{ .heavy = true }, area);
    var ticks: usize = 1;
    for (0..60) |_| {
        g.update(.{}, area);
        ticks += 1;
        if (g.foes[0].hp < sturdy_hp) break;
    }
    try std.testing.expect(g.foes[0].hp < sturdy_hp);
    try std.testing.expectEqual(FoeState.recover, g.foes[0].state);
    try std.testing.expectApproxEqAbs(2 - @as(f32, @floatFromInt(ticks)) * tick, g.foes[0].timer, 1e-4);
}

test "hits never interrupt a tell, a light attack hits once, hits respect facing" {
    const area = try arena.testArena();
    defer area.destroy();
    var heavy = duel(area);
    sturdy(&heavy.foes[0]);
    heavy.foes[0].timer = tuning(.pib).blows[0].tell;
    heavy.update(.{ .heavy = true }, area);
    for (0..60) |_| {
        heavy.update(.{}, area);
        if (heavy.foes[0].hp < sturdy_hp) break;
    }
    try std.testing.expectEqual(@as(u8, 2), heavy.foes[0].hp);
    try std.testing.expectEqual(FoeState.windup, heavy.foes[0].state);
    try std.testing.expect(heavy.foes[0].velocity.z < -5);
    var light = duel(area);
    sturdy(&light.foes[0]);
    light.foes[0].timer = tuning(.pib).blows[0].tell;
    light.update(.{ .attack = true }, area);
    advance(&light, 45, .{}, area);
    try std.testing.expectEqual(@as(u8, 3), light.foes[0].hp);
    try std.testing.expectEqual(FoeState.windup, light.foes[0].state);
    var miss = duel(area);
    sturdy(&miss.foes[0]);
    miss.foes[0].timer = tuning(.pib).blows[0].tell;
    miss.update(.{ .attack = true, .aim = v(0, 0, 1) }, area);
    advance(&miss, 45, .{}, area);
    try std.testing.expectEqual(@as(u8, sturdy_hp), miss.foes[0].hp);
}

test "knockback decays into the floor edge and blood lands as finite decals" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.clearFoes();
    g.pos = v(area.halfX() - arena.actor_radius - 0.04, 0, 0);
    g.velocity = v(12, 0, 1);
    g.fx.burst(.blood, zero, v(1, 0, 0), 48, 0.7);
    advance(&g, 120, .{}, area);
    const clearance = area.floorClearance(g.pos);
    try std.testing.expect(clearance >= arena.actor_radius - 0.00001 and clearance < arena.actor_radius + 0.002);
    try std.testing.expect(distXZ(g.velocity, zero) < 0.01);
    try std.testing.expect(g.fx.next_stain > 0);
    for (g.fx.particles) |p| try std.testing.expectEqual(@as(f32, 0), p.life);
    advance(&g, 600, .{}, area);
    try std.testing.expectEqual(zero, g.velocity);
}

test "fatal hit freezes combat while its impact decays, and a fresh game restores resources" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    g.hp = tuning(.pib).blows[0].damage;
    g.update(.{}, area);
    try std.testing.expectEqual(.dead, g.state);
    try std.testing.expectEqual(.idle, g.action);
    try std.testing.expectEqual(.idle, g.queued);
    try std.testing.expect(g.motor_low > 0);
    advance(&g, 160, .{ .drink_flask = true, .cycle_flask = true, .heavy = true }, area);
    try std.testing.expect(g.hp == 0 and g.motor_low == 0 and g.shake == 0 and g.life_flasks == starting_life_flasks and g.mana_flasks == starting_mana_flasks);
    g = Game.fresh(area);
    try std.testing.expect(g.state == .playing and g.hp == max_hp and g.souls == 0 and g.life_flasks == starting_life_flasks and g.mana_flasks == starting_mana_flasks);
}

test "movement respects analog magnitude and a flask restores health" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.update(.{ .move = v(0.4, 0, 0) }, area);
    try std.testing.expectApproxEqAbs(0.4 * hero_motion.walk_speed * tick, g.pos.x, 0.0001);
    try std.testing.expectApproxEqAbs(@as(f32, 1), g.face.x, 0.0001);
    const before_run = g.pos.x;
    g.update(.{ .move = v(0.4, 0, 0), .run = true }, area);
    try std.testing.expectApproxEqAbs(0.4 * hero_motion.sprint_speed * tick, g.pos.x - before_run, 0.0001);
    g.hp = 30;
    g.update(.{ .drink_flask = true }, area);
    try std.testing.expect(g.hp == 30 and g.life_flasks == starting_life_flasks);
    advance(&g, ticksOf(drink_time), .{}, area);
    try std.testing.expect(g.hp == 30 + flask_heal and g.life_flasks == 1);
    for (g.fx.particles) |p| {
        if (p.life > 0 and p.kind == .heal) break;
    } else return error.MissingHealingEffect;
}

test "cycling changes which flask the drink control uses" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    try std.testing.expectEqual(Flask.life, g.selected_flask);
    g.hp = 30;
    g.update(.{ .cycle_flask = true, .drink_flask = true }, area);
    try std.testing.expectEqual(Flask.mana, g.selected_flask);
    try std.testing.expectEqual(starting_mana_flasks, g.mana_flasks);
    try std.testing.expectEqual(@as(u8, 30), g.hp);

    g.mana = 0;
    g.update(.{ .drink_flask = true }, area);
    const regen = g.stats.manaRegen() * tick;
    const recovered = g.stats.maxMana() * flask_mana_fraction;
    try std.testing.expectApproxEqAbs(regen, g.mana, 0.0001);
    try std.testing.expectEqual(starting_mana_flasks, g.mana_flasks);
    var ticks: f32 = 1;
    while (g.action == .drink) : (ticks += 1) g.update(.{}, area);
    try std.testing.expectApproxEqAbs(recovered + ticks * regen, g.mana, 0.0001);
    try std.testing.expectEqual(@as(u8, 0), g.mana_flasks);
    try std.testing.expectEqual(starting_life_flasks, g.life_flasks);

    g.update(.{ .drink_flask = true }, area);
    try std.testing.expectApproxEqAbs(recovered + (ticks + 1) * regen, g.mana, 0.0001);
    try std.testing.expectEqual(@as(u8, 30), g.hp);

    g.update(.{ .cycle_flask = true, .drink_flask = true }, area);
    try std.testing.expectEqual(Flask.life, g.selected_flask);
    advance(&g, ticksOf(drink_time), .{}, area);
    try std.testing.expectEqual(starting_life_flasks - 1, g.life_flasks);
    try std.testing.expectEqual(@as(u8, 30) + flask_heal, g.hp);
}

test "rolling and taking a hit interrupt a flask drink without spending the charge" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.clearFoes();
    g.hp = 30;
    const idle = @import("art.zig").heroRig(&g, area);
    g.update(.{ .drink_flask = true }, area);
    advance(&g, ticksOf(drink_time / 2), .{}, area);
    try std.testing.expectEqual(Flask.life, g.drinking.?);
    const sipping = @import("art.zig").heroRig(&g, area);
    try std.testing.expect(sipping.grip.y > idle.grip.y + 0.35 and sipping.flask.?.opacity > 0.8);
    g.update(.{ .roll = true }, area);
    try std.testing.expectEqual(Action.roll, g.action);
    try std.testing.expect(g.drinking == null);
    try std.testing.expect(@import("art.zig").heroRig(&g, area).flask == null);
    advance(&g, ticksOf(roll_time) + 1, .{}, area);
    try std.testing.expectEqual(@as(u8, 30), g.hp);
    try std.testing.expectEqual(starting_life_flasks, g.life_flasks);

    g.update(.{ .drink_flask = true }, area);
    g.receiveHit(null, 2, zero, false, .{}, area);
    try std.testing.expectEqual(Action.stagger, g.action);
    try std.testing.expect(g.drinking == null and g.damage_tip.delay_ticks == @as(u8, @intCast(damage_tip_delay)));
    advance(&g, ticksOf(drink_time), .{}, area);
    try std.testing.expectEqual(@as(u8, 28), g.hp);
    try std.testing.expectEqual(starting_life_flasks, g.life_flasks);
}

test "the first close enemy shows the dodge tip before dealing damage" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = @import("world.zig").World{};
    defer map.deinit();
    try area.loadPlayable(&map, null);
    var g = Game.with(.{ .pos = zero }, area);
    defer g.deinit();
    g.foes[0] = .spawn(.pib, v(0, 0, -4));
    var driver = @import("driver.zig").Driver{};
    var phase: f32 = 0;
    const hp = g.hp;
    driver.run(&g, &phase, tick, .{}, false, &map, area);
    try std.testing.expectEqual(FoeState.chase, g.foes[0].state);
    try std.testing.expect(!g.dodge_tip.seen and !g.tutorialPauses());
    for (0..ticksOf(1.5)) |_| {
        if (g.dodge_tip.active) break;
        driver.run(&g, &phase, tick, .{}, false, &map, area);
    }
    try std.testing.expect(g.dodge_tip.seen and g.dodge_tip.active and g.tutorialPauses());
    try std.testing.expect(distXZ(g.pos, g.foes[0].pos) <= dodge_tip_range);
    try std.testing.expectEqual(hp, g.hp);
    const paused = g.time;
    driver.run(&g, &phase, tick, .{}, false, &map, area);
    try std.testing.expectEqual(paused, g.time);

    const hud = @import("hud.zig");
    const size = hud.View.reference;
    try std.testing.expect(hud.stepTutorialTip(&g, .{}, .zero(), size, 0.075));
    try std.testing.expect(g.dodge_tip.opacity > 0 and g.dodge_tip.opacity < 1);
    try std.testing.expect(hud.stepTutorialTip(&g, .{}, .zero(), size, 0.075));
    try std.testing.expect(hud.stepTutorialTip(&g, .{ .confirm = true }, .zero(), size, 0.075));
    try std.testing.expect(!g.dodge_tip.active and g.dodge_tip.opacity > 0 and g.tutorialPauses());
    try std.testing.expect(!hud.stepTutorialTip(&g, .{}, .zero(), size, 0.15));
    driver.run(&g, &phase, tick, .{}, false, &map, area);
    try std.testing.expect(g.time > paused and !g.tutorialPauses());
}

test "the first damage popup waits through the hit reaction, then pauses once" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    var driver = @import("driver.zig").Driver{};
    var phase: f32 = 0;
    const initial_hp = g.hp;
    g.loseHealth(0);
    try std.testing.expect(!g.damage_tip.active and !g.damage_tip.seen);
    g.receiveHit(null, 2, zero, false, .{}, area);
    try std.testing.expectEqual(initial_hp - 2, g.hp);
    try std.testing.expect(!g.damage_tip.active and !g.tutorialPauses());

    const hud = @import("hud.zig");
    const size = hud.View.reference;
    try std.testing.expect(!hud.stepTutorialTip(&g, .{ .confirm = true }, .zero(), size, 0.15));
    for (0..damage_tip_delay - 1) |i| {
        if (i == damage_tip_delay / 2) g.loseHealth(1);
        driver.run(&g, &phase, tick, .{}, false, null, area);
        try std.testing.expect(!g.tutorialPauses() and g.damage_tip.opacity == 0);
    }
    try std.testing.expectEqual(Action.idle, g.action);
    try std.testing.expectApproxEqAbs((damage_tip_delay - 1) * tick, g.time, 0.0001);
    driver.run(&g, &phase, tick, .{}, false, null, area);
    try std.testing.expect(g.damage_tip.active and g.damage_tip.seen and g.tutorialPauses());
    try std.testing.expect(hud.stepTutorialTip(&g, .{}, .zero(), size, 0.15));
    const time = g.time;
    const timer = g.timer;
    const paused_phase = phase;
    driver.run(&g, &phase, 1, .{ .drink_flask = true }, true, null, area);
    try std.testing.expectEqual(time, g.time);
    try std.testing.expectEqual(timer, g.timer);
    try std.testing.expectEqual(paused_phase, phase);
    try std.testing.expect(hud.stepTutorialTip(&g, .{ .confirm = true }, .zero(), size, 0.075));
    try std.testing.expect(!g.damage_tip.active and g.damage_tip.opacity > 0 and g.tutorialPauses());
    try std.testing.expect(!hud.stepTutorialTip(&g, .{}, .zero(), size, 0.15));
    g.loseHealth(1);
    advance(&g, damage_tip_delay + 1, .{}, area);
    try std.testing.expect(!g.damage_tip.active and !g.tutorialPauses());
}

test "the first damage popup waits for a second stagger to finish" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.clearFoes();
    g.receiveHit(null, 1, zero, false, .{}, area);
    advance(&g, ticksOf(hurt_flash) + 1, .{}, area);
    try std.testing.expect(g.vulnerable() and !g.tutorialPauses());
    g.receiveHit(null, 1, zero, false, .{}, area);
    advance(&g, damage_tip_delay - ticksOf(hurt_flash), .{}, area);
    try std.testing.expect(g.action == .stagger and !g.tutorialPauses());
    advance(&g, damage_tip_delay, .{}, area);
    try std.testing.expect(g.action == .idle and g.tutorialPauses());
}

test "dying before the first damage popup leaves it available after respawn" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.hp = 2;
    g.receiveHit(null, 1, zero, false, .{}, area);
    g.receiveHit(null, 1, zero, false, .{}, area);
    try std.testing.expect(g.state == .dead);
    g.rise(area);
    g.clearFoes();
    advance(&g, damage_tip_delay + 1, .{}, area);
    try std.testing.expect(!g.tutorialPauses() and !g.damage_tip.seen);
    g.receiveHit(null, 1, zero, false, .{}, area);
    advance(&g, damage_tip_delay, .{}, area);
    try std.testing.expect(g.tutorialPauses() and g.damage_tip.seen);
}

test "heavy contacts a body's width along the visible overhead sweep once" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]f32{ -1.5, 0, 1.5 }) |x| {
        var g = duel(area);
        g.foes[0] = .spawn(.pib, v(x, 0, -1.3));
        sturdy(&g.foes[0]);
        g.foes[0].state = .recover;
        g.foes[0].timer = 3;
        g.update(.{ .heavy = true }, area);
        advance(&g, 95, .{}, area);
        try std.testing.expectEqual(@as(u8, if (x == 0) 2 else sturdy_hp), g.foes[0].hp);
    }
}

test "a simultaneous hurt or heavy hit cannot erase a parry cue, and a stunned foe takes a heavy's extra damage" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    g.souls = tuning(.pib).souls;
    g.foes[1] = g.foes[0];
    g.foes[1].pos.x = 0.22;
    sturdy(&g.foes[1]);
    parryDuelHit(&g, area);
    try std.testing.expectEqual(Feedback.parry, g.feedback);
    try std.testing.expect(g.foes[0].state == .stunned and g.hp < max_hp);

    g.foes[0].pos = v(0.05, 0, -1.3);
    g.foes[1].pos = v(-0.05, 0, -1.3);
    g.start(.heavy);
    g.timer = heavy_time * 0.41;
    g.update(.{}, area);
    try std.testing.expectEqual(Feedback.parry, g.feedback);
    try std.testing.expect(g.foes[0].hp == 0 and g.foes[1].hp == sturdy_hp - heavy_strike.damage);
}

test "a foe keeps its last heading when a roll crosses its center" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    g.foes[0] = .spawn(.pib, g.pos);
    g.foes[0].face = v(1, 0, 0);
    g.foes[0].state = .chase;
    g.update(.{}, area);
    try std.testing.expectEqual(FoeState.windup, g.foes[0].state);
    try std.testing.expectEqual(v(1, 0, 0), g.foes[0].face);
}

test "gateposts stop player and enemy strikes while a clear stroke beside a post connects" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }) |clear| {
        const z = gateZ(area) + (if (clear) @as(f32, 1.0) else 0);
        const hero = v(0.70, 0, z);
        const foe = v(2.10, 0, z);
        for ([_]bool{ false, true }) |heavy| {
            var g = duel(area);
            g.pos = hero;
            g.foes[0] = .spawn(.pib, foe);
            g.foes[0].state = .recover;
            g.foes[0].timer = 5;
            g.update(.{ .attack = !heavy, .heavy = heavy, .aim = v(1, 0, 0) }, area);
            advance(&g, 86, .{}, area);
            try std.testing.expectEqual(clear, g.foes[0].hp != tuning(.pib).hp);
        }
        var g = duel(area);
        g.pos = hero;
        g.foes[0].pos = foe;
        g.foes[0].face = v(-1, 0, 0);
        g.update(.{}, area);
        try std.testing.expectEqual(clear, g.hp < max_hp);
    }
}

test "bloat gas rolls past three meters and still covers its rim after seven seconds" {
    const area = try arena.testArena();
    defer area.destroy();
    var cloud = GasCloud{ .remaining = GasCloud.lifetime };
    const edge = v(3.7, 0, 0);
    try std.testing.expect(!cloud.covers(edge, area));
    cloud.remaining -= comptime ticksOf(1);
    try std.testing.expect(cloud.radius() > 2 and cloud.radius() < 3);
    cloud.remaining -= comptime ticksOf(6);
    try std.testing.expect(cloud.covers(edge, area));
    try std.testing.expect(!cloud.covers(v(3.8, 0, 0), area));
}

test "bodies and gas on different steps do not reach each other" {
    const area = try arena.testArena();
    defer area.destroy();
    var upper = v(0, terrain.step, 0);
    var lower = zero;
    separate(&upper, &lower, foe_spacing, 0.5, false, false, area, null);
    try std.testing.expectEqual(v(0, terrain.step, 0), upper);
    try std.testing.expectEqual(zero, lower);
    const cloud = GasCloud{ .pos = lower, .remaining = GasCloud.lifetime / 2 };
    try std.testing.expect(cloud.covers(lower, area));
    try std.testing.expect(!cloud.covers(upper, area));
}

test "a charging pib hits through the open doorway but stops dealing damage across its lintel" {
    const area = try arena.testArena();
    defer area.destroy();
    const center = area.gates()[0].lintelCenter();
    for ([_]f32{ 0, center.y - torso_y }) |y| {
        var g = duel(area);
        g.pos = v(center.x, y, center.z + 0.4);
        const foe = &g.foes[0];
        foe.pos = v(center.x, y, center.z - 0.4);
        foe.face = v(0, 0, 1);
        foe.state = .dash;
        foe.timer = 0.2;
        g.advanceDash(foe, foe.tune().dash.?, area);
        try std.testing.expectEqual(y == 0, g.hp < max_hp);
    }
}

test "a trunk screens an idle foe from aggro and lock-on until the hero steps aside" {
    const area = try arena.testArena();
    defer area.destroy();
    const t = area.trees()[0];
    var g = duel(area);
    g.pos = v(t.x - 1.5, 0, t.z);
    g.foes[0] = .spawn(.pib, v(t.x + 1.5, 0, t.z));
    g.update(.{ .toggle_lock = true }, area);
    try std.testing.expect(g.target == null and g.foes[0].state == .idle);
    g.pos.z += 1.8;
    g.update(.{ .toggle_lock = true }, area);
    try std.testing.expect(g.target == 0 and g.foes[0].state == .chase);
}

test "slimes pursue a stationary opponent around posts and braziers from either side" {
    const area = try arena.testArena();
    defer area.destroy();
    const bowl = area.braziers()[1].contact;
    const contact_radius = area.braziers()[1].radius + arena.actor_radius;
    const rim_angle: f32 = std.math.pi / 20.0;
    for ([_][2]V{
        .{ v(0.70, 0, gateZ(area)), v(2.10, 0, gateZ(area)) },
        .{ v(bowl.x - 0.866, 0, bowl.z - 0.5), v(bowl.x + 0.866, 0, bowl.z + 0.5) },
        .{ v(0, 0, gateZ(area)), v(bowl.x + contact_radius * @cos(rim_angle), 0, bowl.z + contact_radius * @sin(rim_angle)) },
    }) |pair| {
        for (0..2) |i| {
            var g = duel(area);
            g.pos = pair[i];
            g.foes[0] = .spawn(.slime, pair[1 - i]);
            g.foes[0].state = .chase;
            for (0..5 * 120) |_| {
                g.update(.{}, area);
                if (g.hp < max_hp) break;
            }
            try std.testing.expect(g.hp < max_hp);
        }
    }
}

test "walk, dodge and impulses stop at arena solids and at the marked platform edge" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.clearFoes();
    const brazier = area.braziers()[0].contact;
    g.pos = v(brazier.x, 0, brazier.z + 1.4);
    g.update(.{ .roll = true, .move = v(0, 0, -1) }, area);
    advance(&g, 60, .{ .move = v(0, 0, -1) }, area);
    try std.testing.expectApproxEqAbs(arena.actor_radius + area.braziers()[0].radius, distXZ(g.pos, brazier), 0.0001);
    g.pos = v(arena.pillar_x, 0, gateZ(area) + 1);
    g.velocity = v(0, 0, -12);
    advance(&g, 100, .{ .move = v(0, 0, -1) }, area);
    try std.testing.expectApproxEqAbs(gateZ(area) + arena.pillar_depth / 2 + arena.actor_radius, g.pos.z, 0.0001);
    g.pos = zero;
    advance(&g, ticksOf((area.halfX() + 1) / hero_motion.sprint_speed), .{ .move = v(1, 0, 0), .run = true }, area);
    try std.testing.expectApproxEqAbs(arena.actor_radius, area.floorClearance(g.pos), 0.0001);
}

test "a roll fits into a narrow corridor and the hero can walk out before standing" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    const half_gap = (arena.actor_radius + roll_radius) / 2;
    const wall_depth: f32 = 0.4;
    for ([_]f32{ -1, 1 }) |side| {
        _ = try map.add(.{ .kind = .wall, .x = side * (half_gap + wall_depth), .z = 0, .yaw = 90, .shape = .{ .w = 3, .d = wall_depth, .top = 2 } });
    }
    const area = try loadedArena(&map);
    defer area.destroy();
    const start = v(0, 0, -3.7);
    const center = v(0, 0, 0);
    try std.testing.expect(!area.fitsAt(center, arena.actor_radius));
    try std.testing.expect(area.fitsAt(center, roll_radius));
    var walking = Game.with(.{ .pos = start }, area);
    advance(&walking, ticksOf(1), .{ .move = v(0, 0, 1) }, area);
    try std.testing.expect(walking.pos.z < -3);

    var rolling = Game.with(.{ .pos = start }, area);
    rolling.update(.{ .roll = true, .move = v(0, 0, 1) }, area);
    try std.testing.expectEqual(roll_radius, rolling.bodyRadius());
    try std.testing.expect(roll_radius <= arena.actor_radius * 0.6);
    advance(&rolling, ticksOf(roll_time), .{ .move = v(0, 0, 1) }, area);
    try std.testing.expect(rolling.pos.z > -2.5 and rolling.pos.z < 3);
    try std.testing.expect(rolling.action == .idle and rolling.compact_body and rolling.vulnerable());
    advance(&rolling, ticksOf(2), .{ .move = v(0, 0, 1) }, area);
    try std.testing.expect(rolling.pos.z > 3 and !rolling.compact_body);
    try std.testing.expect(area.fitsAt(rolling.pos, arena.actor_radius));
}

test "a rolling hero meets a living foe's body and can roll by its flank" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    const girth = tuning(.golem).girth;
    for ([_]bool{ false, true }) |flank| {
        const x = if (flank) girth + (arena.actor_radius + roll_radius) / 2 else 0;
        var g = Game.with(.{ .pos = v(x, 0, -1.6) }, area);
        g.foes[0] = .spawn(.golem, zero);
        g.foes[0].state = .recover;
        g.foes[0].timer = 2;
        g.update(.{ .roll = true, .move = v(0, 0, 1) }, area);
        for (0..ticksOf(roll_time)) |_| {
            try std.testing.expect(distXZ(g.pos, g.foes[0].pos) >= roll_radius + girth - 2 * arena.touch_eps);
            if (!flank) try std.testing.expect(g.pos.z < g.foes[0].pos.z);
            g.update(.{ .move = v(0, 0, 1) }, area);
        }
        if (flank) try std.testing.expect(g.pos.z > g.foes[0].pos.z);
    }
}

test "stamina recovers under a quiet held guard even after blocking a hit" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    g.foes[0].timer = 0.25;
    advance(&g, 32, .{ .guard = true }, area);
    try std.testing.expectEqual(Feedback.block, g.feedback);
    g.foes[0].hp = 0;
    advance(&g, 400, .{ .guard = true }, area);
    try std.testing.expectEqual(@as(f32, max_stamina), g.stamina);
    try std.testing.expect(g.guard and !g.parryActive());
}

test "a slain foe fades out, and a split takes a faded slot before its body" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.clearFoes();
    g.foes[0] = Foe.spawn(.pib, v(3, 0, 3));
    g.foes[2] = Foe.spawn(.slime, v(-3, 0, 3));
    g.defeat(&g.foes[0], area);
    try std.testing.expectEqual(@as(?usize, 1), g.vacantSlot(&g.foes[2], true) orelse g.vacantSlot(&g.foes[2], false));
    for (g.foes[3..]) |*f| f.* = Foe.spawn(.pib, v(-3, 0, -3));
    g.foes[1] = Foe.spawn(.pib, v(-3, 0, -3));
    try std.testing.expectEqual(@as(?usize, null), g.vacantSlot(&g.foes[2], true));
    try std.testing.expectEqual(@as(?usize, 0), g.vacantSlot(&g.foes[2], false));
    const hold = g.foes[0].corpseHold();
    advance(&g, ticksOf(hold), .{}, area);
    try std.testing.expectEqual(@as(f32, 1), g.foes[0].corpseShown());
    try std.testing.expectEqual(@as(f32, 0), g.foes[0].marksShown());
    advance(&g, ticksOf(corpse_fade / 2), .{}, area);
    try std.testing.expect(g.foes[0].corpseShown() > 0 and g.foes[0].corpseShown() < 1);
    advance(&g, ticksOf(corpse_fade / 2) + 1, .{}, area);
    try std.testing.expectEqual(@as(f32, 0), g.foes[0].corpseShown());
    try std.testing.expectEqual(@as(?f32, null), g.foes[0].slain);
}

test "a body slain in the air or on a ladder falls to the ground and keeps the killing shove" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.clearFoes();
    g.foes[0] = Foe.spawn(.pib, v(3, 1.5, 3));
    g.foes[0].climb = .{ .ladder = 0, .t = 0.5, .up = true };
    g.foes[0].velocity = v(2, 0, 0);
    g.defeat(&g.foes[0], area);
    try std.testing.expectEqual(@as(?arena.Climb, null), g.foes[0].climb);
    advance(&g, ticksOf(g.foes[0].corpseHold()), .{}, area);
    try std.testing.expectApproxEqAbs(area.groundMap().top(g.foes[0].pos.x, g.foes[0].pos.z), g.foes[0].pos.y, 1e-3);
    try std.testing.expect(g.foes[0].pos.x > 3.2);
}

test "a slain slime spits goo at full opacity before sinking and fading" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.clearFoes();
    g.foes[0] = Foe.spawn(.slime, v(3, 0, 3));
    g.defeat(&g.foes[0], area);
    g.fx = .{};
    const first_burst = ticksOf(slime_model.spit_interval) + 1;
    advance(&g, first_burst, .{}, area);
    const chunks_per_burst = g.fx.next_particle;
    try std.testing.expect(chunks_per_burst > 0);
    advance(&g, ticksOf(slime_model.shudder_time) - 1 - first_burst, .{}, area);
    try std.testing.expectEqual(@as(f32, 1), g.foes[0].corpseShown());
    const particles = g.fx.next_particle;
    var chunks: usize = 0;
    for (g.fx.particles[0..particles]) |piece| {
        if (piece.kind == .goo) chunks += 1;
    }
    const bursts: usize = @intFromFloat(@floor(slime_model.shudder_time / slime_model.spit_interval));
    try std.testing.expectEqual(bursts * chunks_per_burst, chunks);
    advance(&g, ticksOf(slime_model.sink_time / 2) + 1, .{}, area);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), g.foes[0].corpseShown(), 0.03);
    advance(&g, ticksOf(slime_model.sink_time / 2) + 2, .{}, area);
    try std.testing.expectEqual(particles, g.fx.next_particle);
    try std.testing.expectEqual(@as(f32, 0), g.foes[0].corpseShown());
    try std.testing.expectEqual(@as(?f32, null), g.foes[0].slain);
}

test "a hero anywhere around a crystal, even pressed against it, can rest there" {
    var w = @import("world.zig").World{};
    defer w.deinit();
    try crystalTestWorld(&w);
    const area = try loadedArena(&w);
    defer area.destroy();
    var g = Game.fresh(area);
    const foot = g.crystals.constSlice()[0].at.site().foot;
    for (0..16) |k| {
        const a = @as(f32, @floatFromInt(k)) * std.math.tau / 16;
        var d: f32 = crystal_model.cluster_half;
        while (d < crystal_model.reach - 0.05) : (d += 0.1) {
            const want = v(foot.x + d * @cos(a), foot.y, foot.z + d * @sin(a));
            g.pos = area.move(want, want);
            if (distXZ(g.pos, foot) > crystal_model.reach) continue;
            try std.testing.expectEqual(Reach{ .crystal = 0 }, g.reachable(area).?);
        }
    }
}

fn loadedArena(map: *@import("world.zig").World) !*arena.Arena {
    const area = try arena.Arena.create();
    errdefer area.destroy();
    try area.load(map);
    return area;
}

fn lonePib(distance: f32, area: *arena.Arena) Game {
    var g = Game.with(.{ .pos = zero }, area);
    const pib_index = area.firstSpawn(.pib).?;
    for (&g.foes, 0..) |*f, i| if (i != pib_index) {
        f.hp = 0;
    };
    g.foes[pib_index].pos = v(0, 0, -distance);
    g.foes[pib_index].state = .chase;
    return g;
}

test "a pib in lunge range crouches, charges along the locked heading and lands a hit" {
    const area = try arena.testArena();
    defer area.destroy();
    const dash = tuning(.pib).dash.?;
    var g = lonePib(4, area);
    const i = area.firstSpawn(.pib).?;
    g.update(.{}, area);
    try std.testing.expectEqual(FoeState.crouch, g.foes[i].state);
    try std.testing.expectApproxEqAbs(dash.cooldown, g.foes[i].dash_cooldown, tick);
    advance(&g, ticksOf(dash.tell), .{}, area);
    try std.testing.expectEqual(FoeState.dash, g.foes[i].state);
    advance(&g, ticksOf(dash.duration), .{}, area);
    try std.testing.expectEqual(@as(u8, max_hp - dash.finish.charge.damage), g.hp);
    try std.testing.expect(g.foes[i].state == .recover);
    try std.testing.expectEqual(@as(f32, 0), g.foes[i].stun);
}

test "a dodged lunge sometimes trips the pib, which then lies still until it gets up" {
    const area = try arena.testArena();
    defer area.destroy();
    const dash = tuning(.pib).dash.?;
    const i = area.firstSpawn(.pib).?;
    var trips: usize = 0;
    var skids: usize = 0;
    for (0..24) |seed| {
        var g = lonePib(4, area);
        g.luck = std.Random.DefaultPrng.init(seed);
        g.update(.{}, area);
        advance(&g, ticksOf(dash.tell), .{}, area);
        g.pos = v(3, 0, 0);
        advance(&g, ticksOf(dash.duration) + 1, .{}, area);
        try std.testing.expectEqual(@as(u8, max_hp), g.hp);
        switch (g.foes[i].state) {
            .fallen => {
                trips += 1;
                try std.testing.expectEqual(pib_trip_stun, g.foes[i].stun);
                try std.testing.expectEqual(g.foes[i].max_hp, g.foes[i].hp);
                const lying = g.foes[i].pos;
                advance(&g, @intFromFloat(dash.finish.charge.fallen_time / tick - 2), .{}, area);
                try std.testing.expect(g.foes[i].state == .fallen and distXZ(lying, g.foes[i].pos) < 0.4);
                advance(&g, 4, .{}, area);
                try std.testing.expect(g.foes[i].state != .fallen);
            },
            .recover => {
                skids += 1;
                try std.testing.expectEqual(@as(f32, 0), g.foes[i].stun);
            },
            else => return error.LungeDidNotEnd,
        }
    }
    try std.testing.expect(trips > 0 and skids > 0);
}

test "a lunge waits out its cooldown before the next charge" {
    const area = try arena.testArena();
    defer area.destroy();
    const dash = tuning(.pib).dash.?;
    var g = lonePib(4, area);
    const i = area.firstSpawn(.pib).?;
    g.foes[i].dash_cooldown = 1;
    g.update(.{}, area);
    try std.testing.expectEqual(FoeState.chase, g.foes[i].state);
    g = lonePib(dash.max_range + 0.5, area);
    g.update(.{}, area);
    try std.testing.expectEqual(FoeState.chase, g.foes[i].state);
}

test "a pib winds up inside its trigger range and keeps chasing just beyond it" {
    const area = try arena.testArena();
    defer area.destroy();
    const pib_index = area.firstSpawn(.pib).?;
    var g = lonePib(1.0, area);
    try std.testing.expectEqual(FoeKind.pib, g.foes[pib_index].kind);
    try std.testing.expectEqual(tuning(.pib).hp, g.foes[pib_index].hp);
    g.update(.{}, area);
    try std.testing.expectEqual(FoeState.windup, g.foes[pib_index].state);
    advance(&g, ticksOf(tuning(.pib).blows[0].tell) + 2, .{}, area);
    try std.testing.expectEqual(@as(u8, max_hp - tuning(.pib).blows[0].damage), g.hp);
    g = lonePib(1.3, area);
    g.update(.{}, area);
    try std.testing.expectEqual(FoeState.chase, g.foes[pib_index].state);
}

fn loneSlime(kind: FoeKind, area: *arena.Arena) Game {
    var g = Game.with(.{ .pos = zero }, area);
    g.clearFoes();
    g.foes[0] = .spawn(kind, v(0, 0, -1.2));
    return g;
}

fn living(g: *const Game) usize {
    var count: usize = 0;
    for (g.foes) |f| count += @intFromBool(f.hp > 0);
    return count;
}

test "each slime winds up at its new range and reaches a retreating hero" {
    const area = try arena.testArena();
    defer area.destroy();
    const margin = 0.03;
    for ([_]FoeKind{ .slime, .slime_half, .slime_quarter }) |kind| {
        const blow = tuning(kind).blows[0];
        const trigger = blow.trigger - margin;
        var g = loneSlime(kind, area);
        const foe = &g.foes[0];
        foe.pos = v(0, 0, -trigger);
        foe.state = .chase;
        g.update(.{}, area);
        try std.testing.expectEqual(FoeState.windup, foe.state);
        g.pos.z = blow.reach - margin - trigger;
        advance(&g, ticksOf(blow.tell) + 1, .{}, area);
        try std.testing.expectEqual(FoeState.recover, foe.state);
        try std.testing.expectEqual(max_hp - foe.attack().damage, g.hp);
    }
}

test "a blow that leaves a slime under half its hp splits it into two halves" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneSlime(.slime, area);
    const threshold = g.foes[0].max_hp / 2;
    const damage = g.stats.weaponDamage(.sword, light_strike.damage);
    g.foes[0].hp = threshold + damage;
    g.strike(0, .swing, g.foes[0].pos, area);
    try std.testing.expectEqual(@as(usize, 1), living(&g));
    g.strike(0, .swing, g.foes[0].pos, area);
    try std.testing.expectEqual(@as(usize, 2), living(&g));
    var remaining: u16 = 0;
    for (g.foes) |f| if (f.hp > 0) {
        try std.testing.expectEqual(FoeKind.slime_half, f.kind);
        try std.testing.expectEqual(f.hp, f.max_hp);
        remaining += f.hp;
    };
    try std.testing.expectEqual(@as(u16, threshold - damage), remaining);
    var halves: [2]V = undefined;
    var n: usize = 0;
    for (g.foes) |f| if (f.hp > 0) {
        halves[n] = f.pos;
        n += 1;
    };
    try std.testing.expect(distXZ(halves[0], halves[1]) > 0.3);
    try std.testing.expectEqual(@as(u16, 0), g.souls);
}

test "a split preserves odd remaining health across its two living children" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]u8{ 10, 4 }) |before| {
        var g = loneSlime(.slime, area);
        g.foes[0].hp = before;
        g.strike(0, .heavy, g.foes[0].pos, area);
        try std.testing.expectEqual(@as(usize, 2), living(&g));
        const expected = @max(2, before - heavy_strike.damage);
        try std.testing.expectEqual(expected, g.foes[0].hp + g.foes[1].hp);
        for (g.foes[0..2]) |child| try std.testing.expectEqual(child.hp, child.max_hp);
    }
}

test "a split keeps a stunned slime stunned and never shortens its downtime" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]FoeState{ .stunned, .recover, .chase }) |before| {
        var g = loneSlime(.slime, area);
        g.foes[0].hp = 9;
        g.foes[0].state = before;
        g.foes[0].timer = 1.5;
        if (before == .stunned) g.foes[0].stun = g.foes[0].stunThreshold();
        g.strike(0, .swing, g.foes[0].pos, area);
        try std.testing.expectEqual(@as(usize, 2), living(&g));
        for (g.foes) |f| if (f.hp > 0) {
            try std.testing.expectEqual(if (before == .stunned) FoeState.stunned else FoeState.stagger, f.state);
            try std.testing.expectEqual(if (before == .chase) Game.split_reel else 1.5, f.timer);
        };
    }
}

test "a split half cannot be struck again by the swing that split it" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneSlime(.slime, area);
    g.foes[0].hp = 8;
    g.foes[0].state = .stagger;
    g.foes[0].timer = 5;
    g.update(.{ .attack = true, .aim = v(0, 0, -1) }, area);
    advance(&g, 45, .{}, area);
    try std.testing.expectEqual(@as(usize, 2), living(&g));
    for (g.foes) |f| if (f.hp > 0) try std.testing.expectEqual(@as(u8, 3), f.hp);
}

test "a gas pulse splits a wounded slime once and both halves inherit its sword hit state" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }) |struck| {
        var g = loneSlime(.slime, area);
        g.foes[0].hp = 8;
        g.struck.setValue(0, struck);
        g.struck.setValue(1, !struck);
        g.gas[0] = .{ .pos = g.foes[0].pos, .remaining = GasCloud.interval + 1 };
        g.advanceGas(area);
        try std.testing.expectEqual(@as(usize, 2), living(&g));
        try std.testing.expectEqual(@as(u8, 7), g.foes[0].hp + g.foes[1].hp);
        for (g.foes[0..2], 0..) |child, i| {
            try std.testing.expectEqual(.slime_half, child.kind);
            try std.testing.expectEqual(child.max_hp, child.hp);
            try std.testing.expectEqual(struck, g.struck.isSet(i));
        }
    }
}

test "arrows and Firebolts preserve sword hit state when splitting a slime" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    for ([_]bool{ false, true }) |firebolt| {
        for ([_]bool{ false, true }) |struck| {
            var g = loneSlime(.slime, area);
            g.foes[0].hp = 8;
            g.struck.setValue(0, struck);
            g.struck.setValue(1, !struck);
            const flight = Flight{ .tip = g.foes[0].pos.add(v(0, 0.4, 0.2)), .dir = v(0, 0, -1) };
            if (firebolt) {
                g.firebolts.appendAssumeCapacity(.{ .flight = flight, .damage = 1 });
                g.advanceFirebolts(area, true);
            } else {
                g.shots.appendAssumeCapacity(.{ .flight = flight, .shot = &quick_shot });
                g.advanceArrows(area, true);
            }
            try std.testing.expectEqual(@as(usize, 2), living(&g));
            try std.testing.expectEqual(struck, g.struck.isSet(0));
            try std.testing.expectEqual(struck, g.struck.isSet(1));
        }
    }
}

test "slime poison does little damage up front and lingers until the full dose expires" {
    var g = Game{};
    for ([_]arena.FoeKind{ .slime, .slime_half, .slime_quarter }) |kind| {
        g.ailments.venom = tuning(kind).poison.?;
        g.ailments.poison = g.ailments.venom.duration;
        g.hp = max_hp;
        for (0..ticksOf(4)) |_| g.sufferPoison();
        try std.testing.expect(max_hp - g.hp <= 1);
        for (ticksOf(4)..ticksOf(20)) |_| g.sufferPoison();
        try std.testing.expect(g.poisoned());
        for (ticksOf(20)..ticksOf(g.ailments.venom.duration) + 1) |_| g.sufferPoison();
        const expected: u8 = @intFromFloat(g.ailments.venom.duration * g.ailments.venom.per_second);
        try std.testing.expectEqual(expected, max_hp - g.hp);
        try std.testing.expect(!g.poisoned());
    }
}

test "environmental poison drains fifteen health over its full dose" {
    var g = Game{};
    defer g.deinit();
    const before = g.hp;
    g.ailments.addPoison(environmental_poison, 1);
    for (0..ticksOf(environmental_poison.duration) + 1) |_| {
        g.time += tick;
        g.sufferPoison();
    }
    try std.testing.expectEqual(@as(u8, 15), before - g.hp);
    try std.testing.expect(!g.poisoned());
}

test "bloat gas pulses deal immediate damage and fill the poison meter" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneSlime(.slime, area);
    g.foes[0].hp = 0;
    g.gas[0] = .{ .pos = g.pos, .remaining = GasCloud.lifetime };
    for (0..GasCloud.interval) |_| g.advanceGas(area);
    try std.testing.expectEqual(@as(u8, max_hp - GasCloud.damage), g.hp);
    try std.testing.expectEqual(GasCloud.poison_dose, g.ailments.poison_buildup.fraction);
    try std.testing.expect(!g.poisoned());
    for (0..4 * GasCloud.interval) |_| g.advanceGas(area);
    try std.testing.expectEqual(@as(u8, max_hp - 5 * GasCloud.damage), g.hp);
    try std.testing.expect(g.poisoned());
    g.ailments.venom = tuning(.slime).poison.?;
    for (0..GasCloud.interval) |_| g.advanceGas(area);
    try std.testing.expectEqual(@as(u8, max_hp - 6 * GasCloud.damage), g.hp);
    try std.testing.expectEqual(tuning(.slime).poison.?, g.ailments.venom);
}

test "large bubbles rise now and then on murkwater only, clear of its shore" {
    var map = @import("world.zig").World{ .floor_w = 24, .floor_d = 24, .start = .{ .x = 0, .z = 5 } };
    defer map.deinit();
    terrain.paint(&map, -7, -1, -3, 3, -1);
    terrain.paint(&map, 1, 7, -3, 3, -1);
    for (&map.terrain.levels, &map.terrain.water, 0..) |level, *water, c| {
        if (level != -1) continue;
        const x, _ = terrain.center(c);
        water.* = (if (x < 0) terrain.WaterKind.murkwater else terrain.WaterKind.clear).store(0);
    }
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.load(&map);
    var g = Game.fresh(area);
    defer g.deinit();
    const ground = area.groundMap();
    var risen: usize = 0;
    for (0..ticksOf(60)) |_| {
        advance(&g, 1, .{}, area);
        for (&g.fx.belches) |*b| {
            if (b.life <= 0 or b.life < b.span - 1.5 * tick) continue;
            risen += 1;
            const surface = Game.murkSurface(ground, b.pos.x, b.pos.z) orelse return error.BubbleOffMurkwater;
            try std.testing.expectApproxEqAbs(arena.floor_y + surface, b.pos.y, 0.0001);
            for ([_][2]f32{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } }) |o| {
                try std.testing.expect(Game.murkSurface(ground, b.pos.x + o[0] * b.size, b.pos.z + o[1] * b.size) != null);
            }
        }
    }
    try std.testing.expect(risen > 0);
}

test "walking into shallows splashes and only murkwater builds poison" {
    var map = @import("world.zig").World{ .start = .{ .x = -1.7, .z = 0.25 } };
    defer map.deinit();
    for (&map.terrain.water, 0..) |*water, c| {
        const x, const z = terrain.center(c);
        if (@abs(z) > 1 or @abs(x) >= 1.5) continue;
        water.* = (if (x < 0) terrain.WaterKind.clear else terrain.WaterKind.murkwater).storeShallow();
    }
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.load(&map);
    var g = Game.fresh(area);
    defer g.deinit();
    const east = Input{ .move = v(1, 0, 0) };
    advance(&g, ticksOf(0.15), east, area);
    try std.testing.expectApproxEqAbs(-terrain.shallow_depth, g.pos.y, 0.0001);
    try std.testing.expectEqual(@as(f32, 0), g.ailments.poison_buildup.fraction);
    var clear_splash = false;
    for (&g.fx.particles) |*p| clear_splash = clear_splash or (p.life > 0 and p.kind == .splash);
    try std.testing.expect(clear_splash);
    var clear_ripple = false;
    for (&g.fx.ripples) |*r| clear_ripple = clear_ripple or (r.life > 0 and @abs(r.pos.y - arena.floor_y) < 0.01);
    try std.testing.expect(clear_ripple);

    advance(&g, ticksOf(0.4), east, area);
    try std.testing.expectEqual(terrain.WaterKind.murkwater, Game.wadingAt(g.pos, area).?.kind);
    var murk_splash = false;
    for (&g.fx.particles) |*p| murk_splash = murk_splash or (p.life > 0 and p.kind == .murk_splash);
    try std.testing.expect(murk_splash);
    advance(&g, ticksOf(1), .{}, area);
    try std.testing.expect(g.ailments.poison_buildup.fraction >= murkwater_buildup_per_second);
    try std.testing.expect(!g.poisoned());
    try std.testing.expectEqual(max_hp, g.hp);
    for (&g.fx.particles) |*p| try std.testing.expect(p.life == 0 or p.kind != .murk_splash);

    advance(&g, ticksOf(0.5), east, area);
    try std.testing.expect(g.pos.x > 1.5);
    try std.testing.expectEqual(@as(f32, 0), g.pos.y);
    const dose = g.ailments.poison_buildup.fraction;
    advance(&g, ticksOf(3), .{}, area);
    try std.testing.expect(g.ailments.poison_buildup.fraction < dose);
    g.pos = area.grounded(v(0.75, 0, 0.25));
    advance(&g, ticksOf(4), .{}, area);
    try std.testing.expect(g.poisoned());
}

test "a lethal blow never splits and a quarter slime never splits" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneSlime(.slime_half, area);
    g.foes[0].hp = 2;
    g.strike(0, .swing, g.foes[0].pos, area);
    try std.testing.expectEqual(@as(usize, 0), living(&g));
    try std.testing.expectEqual(tuning(.slime_half).souls, g.souls);
    g = loneSlime(.slime_quarter, area);
    g.foes[0].hp = 3;
    g.strike(0, .swing, g.foes[0].pos, area);
    try std.testing.expectEqual(@as(usize, 1), living(&g));
}

test "a big slime can become four quarters inside the reserved slots" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(20, 0, 20) }, area);
    const start = living(&g);
    const big = area.firstSpawn(.slime).?;
    var hits: usize = 0;
    while (hits < 40) : (hits += 1) {
        for (&g.foes, 0..) |*f, index| {
            if (f.hp == 0 or !f.tune().hops or f.kind.split() == null) continue;
            if (distXZ(f.pos, area.spawns()[big].pos) > 4) continue;
            f.stun = 0;
            const damage = g.stats.weaponDamage(.bow, quick_shot.weight.damage);
            g.landWeaponHit(index, quick_shot.weight.hit, damage, f.pos, calc.dirXZ(g.pos, f.pos), quick_shot.feedback, area);
            break;
        }
    }
    var quarters: usize = 0;
    for (g.foes) |f| quarters += @intFromBool(f.hp > 0 and f.kind == .slime_quarter);
    try std.testing.expectEqual(@as(usize, 4), quarters);
    try std.testing.expectEqual(start + 3, living(&g));
}

test "ambient slime spores preserve the combat random stream" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneSlime(.slime, area);
    var expected = g.luck;
    for (0..240) |_| g.shedSpores();
    try std.testing.expectEqual(expected.random().int(u64), g.luck.random().int(u64));
}

test "a slime hit builds up poison and a second dose causes damage over time" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneSlime(.slime, area);
    g.foes[0].face = v(0, 0, 1);
    g.foes[0].state = .windup;
    g.foes[0].timer = tick;
    g.update(.{}, area);
    const struck = max_hp - tuning(.slime).blows[0].damage;
    try std.testing.expectEqual(@as(u8, struck), g.hp);
    try std.testing.expectEqual(hit_buildup, g.ailments.poison_buildup.fraction);
    try std.testing.expect(!g.poisoned());
    g.foes[0].hp = 0;
    const poison = tuning(.slime).poison.?;
    g.receiveHit(null, 0, v(1, 0, 0), true, .{ .poison = poison }, area);
    try std.testing.expect(g.poisoned());
    advance(&g, ticksOf(poison.duration) + 2, .{}, area);
    const lost = struck - g.hp;
    try std.testing.expectApproxEqAbs(poison.per_second * poison.duration, @as(f32, @floatFromInt(lost)), 1);
    try std.testing.expectEqual(@as(f32, 0), g.ailments.poison);
    const settled = g.hp;
    advance(&g, 240, .{}, area);
    try std.testing.expectEqual(settled, g.hp);
}

fn loneGolem(distance: f32, area: *arena.Arena) Game {
    var g = Game.with(.{ .pos = zero, .face = v(0, 0, -1) }, area);
    g.clearFoes();
    g.foes[0] = .spawn(.golem, v(0, 0, -distance));
    g.foes[0].state = .chase;
    return g;
}

const golem_swing_distance: f32 = 4;

fn golemSwings(blow: GolemBlow, hero: V, input: Input, area: *arena.Arena) Game {
    var g = loneGolem(golem_swing_distance, area);
    g.foes[0].face = v(0, 0, 1);
    g.foes[0].windUp(blow.index());
    const tell = golem_blows.get(blow).tell;
    advance(&g, ticksOf(tell * golemCommit(blow)) + 1, input, area);
    g.pos = hero;
    advance(&g, ticksOf(g.foes[0].timer) + 1, input, area);
    return g;
}

test "a golem picks its slam from afar and its sweep up close" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]f32{ 4.2, 2.0 }, [_]GolemBlow{ .slam, .sweep }) |distance, blow| {
        var g = loneGolem(distance, area);
        g.update(.{}, area);
        try std.testing.expectEqual(FoeState.windup, g.foes[0].state);
        try std.testing.expectEqual(blow.index(), g.foes[0].blow);
    }
    var far = loneGolem(golem_blows.get(.slam).trigger + 0.2, area);
    far.update(.{}, area);
    try std.testing.expectEqual(FoeState.chase, far.foes[0].state);
}

test "the golem lands forward by the end of each attack" {
    const area = try arena.testArena();
    defer area.destroy();
    for (std.enums.values(GolemBlow)) |blow| {
        const g = golemSwings(blow, v(5, 0, 0), .{}, area);
        try std.testing.expectApproxEqAbs(-golem_swing_distance + blow.move().leap, g.foes[0].pos.z, 0.001);
    }
}

test "a golem dash closes the gap and only the quick punch deals damage" {
    const area = try arena.testArena();
    defer area.destroy();
    const dash = tuning(.golem).dash.?;
    const punch = golem_blows.get(.punch);
    var g = loneGolem(dash.max_range, area);
    const foe = &g.foes[0];
    g.update(.{}, area);
    try std.testing.expectEqual(FoeState.crouch, foe.state);
    try std.testing.expectEqual(dash.cooldown, foe.dash_cooldown);
    advance(&g, ticksOf(dash.tell), .{}, area);
    try std.testing.expectEqual(FoeState.dash, foe.state);
    for (0..ticksOf(dash.duration) + 1) |_| {
        if (foe.state != .dash) break;
        g.update(.{}, area);
    }
    try std.testing.expectEqual(FoeState.windup, foe.state);
    try std.testing.expectEqual(GolemBlow.punch, foe.golemBlow().?);
    try std.testing.expect(distXZ(foe.pos, g.pos) <= punch.trigger);
    try std.testing.expectEqual(max_hp, g.hp);
    advance(&g, ticksOf(punch.tell) + 1, .{}, area);
    try std.testing.expectEqual(@as(u8, max_hp - punch.damage), g.hp);
    try std.testing.expect(foe.dash_cooldown > 0);
}

test "a golem skips the dash during cooldown and skips the punch when the hero sidesteps" {
    const area = try arena.testArena();
    defer area.destroy();
    const dash = tuning(.golem).dash.?;
    var g = loneGolem(dash.min_range, area);
    const foe = &g.foes[0];
    foe.dash_cooldown = 2 * tick;
    g.update(.{}, area);
    try std.testing.expectEqual(FoeState.windup, foe.state);
    try std.testing.expectEqual(GolemBlow.sweep, foe.golemBlow().?);
    foe.state = .chase;
    g.update(.{}, area);
    try std.testing.expectEqual(FoeState.crouch, foe.state);
    advance(&g, ticksOf(dash.tell), .{}, area);
    try std.testing.expectEqual(FoeState.dash, foe.state);
    g.pos = v(2.5, 0, -dash.min_range + 0.8);
    advance(&g, ticksOf(dash.duration) + 1, .{}, area);
    try std.testing.expectEqual(FoeState.recover, foe.state);
    try std.testing.expect(foe.dash_recovery);
    try std.testing.expectApproxEqAbs(@as(f32, 0), foe.pos.x, 0.001);
    try std.testing.expectEqual(max_hp, g.hp);
}

test "a sweep can stop after one hit or cross back once before recovery" {
    const area = try arena.testArena();
    defer area.destroy();
    var single = false;
    var double = false;
    for (0..32) |seed| {
        var g = loneGolem(3, area);
        const f = &g.foes[0];
        f.windUp(GolemBlow.sweep.index());
        g.luck = std.Random.DefaultPrng.init(seed);
        while (f.state == .windup and !f.return_sweep) g.update(.{}, area);
        if (f.return_sweep) {
            const end = golem_model.of(f.*, g.time);
            const hp = g.hp;
            while (f.state == .windup) g.update(.{}, area);
            const crossed = golem_model.of(f.*, g.time);
            const swept = calc.yawOf(rl.math.vector3Subtract(end.worldFist(), end.pos)) - calc.yawOf(end.face) -
                (calc.yawOf(rl.math.vector3Subtract(crossed.worldFist(), crossed.pos)) - calc.yawOf(crossed.face));
            try std.testing.expectApproxEqAbs(2 * golem_model.sweep_edge, @abs(swept), 0.001);
            try std.testing.expect(g.hp < hp);
            double = true;
        } else single = true;
        try std.testing.expectEqual(FoeState.recover, f.state);
        if (single and double) break;
    }
    try std.testing.expect(single and double);
}

test "the sweep strikes a hero once, as the arm passes over them" {
    const area = try arena.testArena();
    defer area.destroy();
    const landed = -4 + GolemBlow.sweep.move().leap;
    var struck_at: [2]f32 = undefined;
    for ([_]f32{ 1, -1 }, &struck_at) |side, *when| {
        var g = loneGolem(4, area);
        const f = &g.foes[0];
        f.face = v(0, 0, 1);
        f.windUp(GolemBlow.sweep.index());
        advance(&g, ticksOf(golem_blows.get(.sweep).tell * golemCommit(.sweep)) - 1, .{}, area);
        g.pos = v(side * 2.5, 0, landed + 1.5);
        var hits: usize = 0;
        while (f.state == .windup and !f.return_sweep) {
            const hp = g.hp;
            const before = f.attackProgress();
            g.update(.{}, area);
            if (g.hp == hp) continue;
            hits += 1;
            when.* = before;
        }
        try std.testing.expectEqual(@as(usize, 1), hits);
        try std.testing.expect(when.* >= golemCommit(.sweep) and when.* < 1);
    }
    try std.testing.expect(struck_at[0] < struck_at[1]);
}

test "a moving golem sheds spaced drops that leave mud on the ground" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneGolem(8, area);
    advance(&g, ticksOf(1.25), .{}, area);
    try std.testing.expect(g.fx.next_particle >= 2 and g.fx.next_particle <= 3);
    try std.testing.expect(g.fx.next_stain >= 1);
    for (g.fx.stains[0..g.fx.next_stain]) |mark| {
        try std.testing.expectEqual(.mud, mark.fluid);
        try std.testing.expect(mark.pos.z < g.foes[0].pos.z);
    }
}

test "the slam crushes down its lane, a step aside escapes it, and it recharges before the next" {
    const area = try arena.testArena();
    defer area.destroy();
    const slam = golem_blows.get(.slam);
    var g = golemSwings(.slam, zero, .{}, area);
    try std.testing.expectEqual(@as(u8, max_hp - slam.damage), g.hp);
    try std.testing.expectEqual(FoeState.recover, g.foes[0].state);
    const aside = golemSwings(.slam, v(-1.2, 0, 0), .{}, area);
    try std.testing.expectEqual(@as(u8, max_hp), aside.hp);
    const beyond = golemSwings(.slam, v(0, 0, slam.reach + GolemBlow.slam.move().leap - golem_swing_distance + 0.2), .{}, area);
    try std.testing.expectEqual(@as(u8, max_hp), beyond.hp);
    g.hp = max_hp;
    g.foes[0].dash_cooldown = tuning(.golem).dash.?.cooldown;
    advance(&g, ticksOf(slam.recover) + 1, .{}, area);
    const before = distXZ(g.pos, g.foes[0].pos);
    advance(&g, 10, .{}, area);
    try std.testing.expectEqual(FoeState.chase, g.foes[0].state);
    try std.testing.expect(distXZ(g.pos, g.foes[0].pos) < before);
}

test "the golem slam harms other foes once in its lane and respects cover and elevation" {
    for ([_]bool{ false, true }) |blocked| {
        var map = @import("world.zig").World{};
        defer map.deinit();
        if (blocked) _ = try map.add(.{ .kind = .wall, .x = 0, .z = -1.5, .shape = .{ .w = 2, .d = 0.45, .top = 2 } });
        const area = try loadedArena(&map);
        defer area.destroy();
        var g = loneGolem(4 - GolemBlow.slam.move().leap, area);
        g.pos = v(-5, 0, 0);
        const source = &g.foes[0];
        source.face = v(0, 0, 1);
        source.windUp(GolemBlow.slam.index());
        source.timer = tick / 2;
        g.foes[1] = .spawn(.golem, zero);
        g.foes[2] = .spawn(.golem, v(0, terrain.step, 0));
        g.foes[3] = .spawn(.golem, v(-3, 0, 0));
        const crawler = &g.foes[4];
        crawler.* = .spawn(.twinned_centipede, v(centipede.middle * centipede.spacing, 0, 0));
        crawler.centipede_motion = Centipede.init(crawler, area);
        crawler.centipede_motion.?.burrow = .surface;
        for (&crawler.centipede_motion.?.body, 0..) |*joint, i| joint.* = v(@as(f32, @floatFromInt(i)) * centipede.spacing, 0, 0);
        const health = g.hp;
        g.advanceFoe(source, area);
        g.advanceFoe(source, area);
        try std.testing.expectEqual(health, g.hp);
        try std.testing.expectEqual(source.max_hp, source.hp);
        try std.testing.expectEqual(g.foes[1].max_hp - if (blocked) @as(u8, 0) else golem_blows.get(.slam).damage, g.foes[1].hp);
        try std.testing.expectEqual(g.foes[2].max_hp, g.foes[2].hp);
        try std.testing.expectEqual(g.foes[3].max_hp, g.foes[3].hp);
        try std.testing.expectEqual(crawler.max_hp - if (blocked) @as(u8, 0) else golem_blows.get(.slam).damage, crawler.hp);
        if (!blocked) {
            const after = crawler.hp;
            g.gas[0] = .{ .pos = v(-3, 0, 0), .remaining = GasCloud.interval + 1 };
            try std.testing.expect(!g.gas[0].covers(crawler.pos, area));
            try std.testing.expect(g.gas[0].covers(crawler.centipede_motion.?.body[1], area));
            g.advanceGas(area);
            try std.testing.expectEqual(after - 1, crawler.hp);
        }
    }
}

test "the sweep catches a hero out at the golem's flank that the whack can't reach, but not one just behind" {
    const area = try arena.testArena();
    defer area.destroy();
    const landed = -golem_swing_distance + GolemBlow.sweep.move().leap;
    const flank = v(3, 0, landed + 0.2);
    const sweep = golemSwings(.sweep, flank, .{}, area);
    try std.testing.expectEqual(@as(u8, max_hp - golem_blows.get(.sweep).damage), sweep.hp);
    const whack = golemSwings(.whack, flank, .{}, area);
    try std.testing.expectEqual(@as(u8, max_hp), whack.hp);
    const behind = golemSwings(.sweep, v(3, 0, -golem_swing_distance - 0.2), .{}, area);
    try std.testing.expectEqual(@as(u8, max_hp), behind.hp);
    const front = golemSwings(.whack, v(0, 0, -2.6), .{}, area);
    try std.testing.expectEqual(@as(u8, max_hp - golem_blows.get(.whack).damage), front.hp);
}

test "a golem tracks a sidestep during the windup and a timed dodge escapes its committed slam" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneGolem(4, area);
    g.foes[0].windUp(GolemBlow.slam.index());
    g.pos.x = 1.4;
    const tell = g.foes[0].attack().tell;
    advance(&g, ticksOf(tell * golemCommit(.slam)) + 1, .{}, area);
    const face = g.foes[0].face;
    try std.testing.expect(dot(face, calc.dirXZ(g.foes[0].pos, g.pos)) > 0.999);
    g.update(.{ .roll = true, .move = v(1, 0, 0) }, area);
    advance(&g, ticksOf(g.foes[0].timer) + 1, .{}, area);
    try std.testing.expectEqual(face, g.foes[0].face);
    try std.testing.expectEqual(@as(u8, max_hp), g.hp);
}

test "a roll passes through a committed golem sweep while the arm actually intersects it" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = loneGolem(4, area);
    const foe = &g.foes[0];
    foe.face = v(0, 0, 1);
    foe.windUp(GolemBlow.sweep.index());
    foe.setWindupProgress(0.90);
    const before = foe.attackProgress();
    var next = foe.*;
    next.timer -= tick;
    next.pos = offset(next.pos, next.face, (foe_model.golemFlight(.sweep, next.attackProgress()) - foe_model.golemFlight(.sweep, before)) * GolemBlow.sweep.move().leap);
    const fist = golem_model.of(next, g.time + tick).worldFist();
    g.pos = v(fist.x - 0.1, 0, fist.z);
    const health = g.hp;
    g.update(.{ .roll = true, .move = v(1, 0, 0) }, area);
    try std.testing.expect(inArc(foe.pos, foe.face, g.pos, foe.attack().reach, foe.attack().zone.sweep));
    try std.testing.expect(golem_model.sweepContact(foe.*, before, g.time, g.pos));
    advance(&g, 6, .{ .move = v(1, 0, 0) }, area);
    try std.testing.expect(g.pos.x > fist.x and g.hp == health);
}

test "the overhead golem slam breaks a held guard" {
    const area = try arena.testArena();
    defer area.destroy();
    const slam = golem_blows.get(.slam);
    const outer_edge = slam.reach + GolemBlow.slam.move().leap - golem_swing_distance + 0.06;
    for ([_]V{ zero, v(0, 0, outer_edge) }) |pos| {
        const g = golemSwings(.slam, pos, .{ .guard = true, .aim = v(0, 0, -1) }, area);
        try std.testing.expectEqual(@as(u8, max_hp - slam.damage), g.hp);
        try std.testing.expectEqual(Feedback.break_guard, g.feedback);
    }
}

test "a light swing reaches the golem's wide body where it would miss a pib" {
    const area = try arena.testArena();
    defer area.destroy();
    const distance = light_reach + light_strike.advance + (tuning(.golem).girth - arena.actor_radius) / 2;
    for ([_]FoeKind{ .golem, .pib }, [_]bool{ true, false }) |kind, hits| {
        var g = loneGolem(distance, area);
        g.foes[0] = .spawn(kind, v(0, 0, -distance));
        sturdy(&g.foes[0]);
        g.foes[0].state = .stagger;
        g.foes[0].timer = 1;
        g.update(.{ .attack = true, .aim = v(0, 0, -1) }, area);
        advance(&g, 45, .{}, area);
        try std.testing.expectEqual(hits, g.foes[0].hp < sturdy_hp);
    }
}

test "a slam shakes and rumbles faintly, fading with distance" {
    const area = try arena.testArena();
    defer area.destroy();
    var near = Game.with(.{ .pos = zero }, area);
    near.quake(v(0, 0, -3), 1);
    var far = Game.with(.{ .pos = zero }, area);
    far.quake(v(0, 0, -9), 1);
    var beyond = Game.with(.{ .pos = zero }, area);
    beyond.quake(v(0, 0, -quake_reach), 1);
    try std.testing.expect(near.shake > far.shake and far.shake > 0 and beyond.shake == 0);
    try std.testing.expect(near.motor_low > far.motor_low and beyond.motor_low == 0);
    near.time += quake_during / 4;
    far.time += quake_during / 4;
    try std.testing.expect(near.cameraKick().?.length() > far.cameraKick().?.length());
    try std.testing.expect(beyond.cameraKick() == null);
    var hurt = Game.with(.{ .pos = zero }, area);
    hurt.impact(.hurt);
    try std.testing.expect(near.shake < 0.5 * hurt.shake);
}

test "foe spawns stand clear of trunks and props" {
    const area = try arena.testArena();
    defer area.destroy();
    for (area.spawns()) |spawn| {
        try std.testing.expectEqual(spawn.pos, area.move(spawn.pos, spawn.pos));
        for (area.trees()) |t| try std.testing.expect(distXZ(spawn.pos, v(t.x, 0, t.z)) >= 2);
    }
}

test "a sword hit bursts a bloat at impact and its last cloud can kill the hero" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero, .hp = 4 }, area);
    g.clearFoes();
    const at = v(0, 0, -1.25);
    g.foes[0] = .spawn(.bloat, at);
    g.foes[0].pos = at;
    g.foes[0].state = .stagger;
    g.foes[0].timer = 1;
    g.update(.{ .attack = true, .aim = v(0, 0, -1) }, area);
    for (0..60) |_| {
        if (g.gas[0].remaining != 0) break;
        g.update(.{}, area);
    }
    try std.testing.expectEqual(at, g.gas[0].pos);
    try std.testing.expectEqual(@as(u8, 0), g.foes[0].hp);
    try std.testing.expectEqual(tuning(.bloat).souls, g.souls);
    try std.testing.expectEqual(.playing, g.state);
    advance(&g, 240, .{ .guard = true }, area);
    try std.testing.expectEqual(.dead, g.state);
}

test "a bloat popped above the hero's level drops its gas onto the ground below" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero }, area);
    g.clearFoes();
    const at = v(0, combat.level_reach + 0.3, -1.25);
    g.foes[0] = .spawn(.bloat, at);
    g.foes[0].pos = at;
    g.foes[0].state = .stagger;
    g.foes[0].timer = 1;
    for (0..60) |_| {
        if (g.gas[0].remaining != 0) break;
        g.update(.{ .heavy = true, .aim = v(0, 0, -1) }, area);
    }
    try std.testing.expect(g.gas[0].remaining != 0);
    try std.testing.expectEqual(area.groundMap().top(at.x, at.z), g.gas[0].pos.y);
    var spread = g.gas[0];
    spread.remaining -= comptime ticksOf(1);
    try std.testing.expect(spread.covers(g.pos, area));
}

test "a proximity burst poisons nearby foes, chains another sac, and dissipates" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero }, area);
    g.clearFoes();
    g.foes[0] = .spawn(.bloat, v(0, 0, -1));
    g.foes[0].pos.y = 0;
    g.foes[0].state = .windup;
    g.foes[0].timer = tick;
    g.foes[1] = .spawn(.bloat, v(0, 0, -2.1));
    g.foes[1].pos.y = 0;
    g.foes[1].state = .stagger;
    g.foes[1].timer = 1;
    g.foes[2] = .spawn(.pib, v(1.1, 0, -1));
    g.foes[2].state = .stagger;
    g.foes[2].timer = 8;
    g.update(.{}, area);
    try std.testing.expectEqual(@as(u8, max_hp), g.hp);
    g.pos = v(0, 0, 8);
    advance(&g, GasCloud.interval + 1, .{}, area);
    try std.testing.expectEqual(@as(u8, 0), g.foes[1].hp);
    try std.testing.expect(g.gas[1].remaining > 0);
    try std.testing.expect(g.foes[2].hp < tuning(.pib).hp);
    advance(&g, GasCloud.lifetime + 1, .{}, area);
    try std.testing.expectEqual(@as(u8, max_hp), g.hp);
    for (g.gas) |cloud| try std.testing.expectEqual(@as(u16, 0), cloud.remaining);
    for (g.foes) |f| try std.testing.expectEqual(@as(u8, 0), f.hp);
}

test "a bloat can climb out of sword reach and descend to burst" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero }, area);
    g.clearFoes();
    const f = &g.foes[0];
    for (0..32) |seed| {
        g.luck = std.Random.DefaultPrng.init(seed);
        f.* = .spawn(.bloat, v(0, 0, -1));
        f.state = .chase;
        g.advanceFoe(f, area);
        if (f.flight_lift > 0) break;
    } else return error.MissingAscent;
    for (0..90) |_| g.advanceFoe(f, area);
    try std.testing.expect(f.pos.y > 2 and f.state == .chase);
    for ([_]Action{ .swing, .heavy }) |attack| {
        g.start(attack);
        var walking = false;
        while (g.action != .idle) g.advanceAction(.{}, &walking, area);
        try std.testing.expect(f.hp > 0);
    }
    for (0..700) |_| {
        g.advanceFoe(f, area);
        if (f.state == .windup) break;
    } else return error.MissingDescent;
    try std.testing.expect(sameLevel(f.pos, g.pos));
}

test "a traveling bloat leaves a small falling drip behind its path" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero }, area);
    g.clearFoes();
    g.foes[0] = .spawn(.bloat, v(0, 0, -4));
    const drop = for (0..80) |_| {
        g.update(.{}, area);
        if (g.fx.next_particle > 0) break g.fx.particles[0];
    } else return error.MissingDrip;
    try std.testing.expectEqual(.ichor, drop.kind);
    try std.testing.expect(drop.velocity.y < 0 and drop.pos.y < g.foes[0].pos.y + bloat_model.drip_height);
    try std.testing.expect(drop.pos.z < g.foes[0].pos.z);
    advance(&g, 120, .{}, area);
    for (g.fx.stains) |stain| if (stain.life > 0 and stain.fluid == .ichor) return;
    return error.MissingDripMark;
}

test "lock tracks a living foe through strafes, switches in screen order, and releases" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero }, area);
    g.clearFoes();
    const positions = [_]V{ v(-3, 0, -2), v(0, 0, -2), v(3, 0, -2) };
    for (g.foes[0..positions.len], positions) |*f, pos| f.* = .spawn(.slime, pos);
    g.update(.{ .toggle_lock = true, .move = v(1, 0, 0) }, area);
    try std.testing.expectEqual(@as(?usize, 1), g.target);
    try std.testing.expect(g.pos.x > 0 and g.face.z < -0.99);
    g.update(.{ .cycle_target = 1, .attack = true, .aim = v(0, 0, 1) }, area);
    try std.testing.expectEqual(@as(?usize, 2), g.target);
    try std.testing.expect(g.face.x > 0 and g.face.z < 0);
    g.foes[2].hp = 0;
    g.update(.{}, area);
    try std.testing.expectEqual(@as(?usize, 1), g.target);
    g.update(.{ .cycle_target = -1 }, area);
    try std.testing.expectEqual(@as(?usize, 0), g.target);
    g.update(.{ .toggle_lock = true }, area);
    try std.testing.expectEqual(@as(?usize, null), g.target);
    g.update(.{ .toggle_lock = true }, area);
    g.foes[g.target.?].pos = v(25, 0, 0);
    g.update(.{}, area);
    try std.testing.expectEqual(@as(?usize, null), g.target);
}

test "locking a high bloat raises the head and keeps a stable horizontal facing overhead" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1) }, area);
    g.clearFoes();
    g.foes[0] = .spawn(.bloat, v(2, 3.4, 0));
    g.update(.{ .toggle_lock = true }, area);
    try std.testing.expectEqual(@as(?usize, 0), g.target);
    try std.testing.expectEqual(v(1, 0, 0), g.face);
    const entering = g.motion.look_up;
    try std.testing.expect(entering > 0);
    g.foes[0].pos.x = -arena.actor_radius / 2;
    g.foes[0].home.x = g.foes[0].pos.x;
    advance(&g, 12, .{}, area);
    try std.testing.expectEqual(v(1, 0, 0), g.face);
    const tracked = g.motion.look_up;
    try std.testing.expect(tracked > entering);
    g.update(.{ .toggle_lock = true }, area);
    try std.testing.expect(g.target == null and g.motion.look_up > 0 and g.motion.look_up < tracked);
    advance(&g, 24, .{}, area);
    try std.testing.expectEqual(@as(f32, 0), g.motion.look_up);
}

test "remembered ground cannot acquire a lock and an existing lock has two seconds of sight grace" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(0, 0, gateZ(area) - 0.55) }, area);
    g.foes[0].pos = v(arena.pillar_x, 0, gateZ(area) - 0.65);
    for (g.foes[1..]) |*f| f.hp = 0;
    defer g.deinit();
    g.vision.reveal(g.pos, area);
    g.target = g.nearestTarget(area);
    try std.testing.expectEqual(@as(?usize, 0), g.target);
    const visible = g.pos;
    g.pos = v(arena.pillar_x, 0, gateZ(area) + 1.5);
    const hidden = g.pos;
    g.vision.reveal(g.pos, area);
    g.refreshTarget(area);
    try std.testing.expect(g.target == 0 and g.nearestTarget(area) == null);
    try std.testing.expect(@import("art.zig").Actors.init(&g, area).foes[0] == null);
    g.time = 1.9;
    g.refreshTarget(area);
    try std.testing.expectEqual(@as(?usize, 0), g.target);
    g.pos = visible;
    g.vision.reveal(g.pos, area);
    g.refreshTarget(area);
    try std.testing.expect(g.target_hidden_since == null);
    g.pos = hidden;
    g.vision.reveal(g.pos, area);
    g.time = 2;
    g.refreshTarget(area);
    g.time = 4;
    g.refreshTarget(area);
    try std.testing.expect(g.target == null);
}

test "attack weight controls forward travel through impact" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }, [_]f32{ light_strike.advance, heavy_strike.advance }) |heavy, distance| {
        var g = Game.with(.{ .pos = zero, .face = v(1, 0, 0) }, area);
        g.update(.{ .attack = !heavy, .heavy = heavy, .aim = g.face }, area);
        while (g.action != .idle) g.update(.{}, area);
        try std.testing.expectApproxEqAbs(distance, g.pos.x, 0.001);
        try std.testing.expectApproxEqAbs(@as(f32, 0), g.pos.z, 0.001);
    }
}

test "chained light swings alternate forehand and backhand, and a fresh swing is a forehand" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero, .face = v(1, 0, 0) }, area);
    g.clearFoes();
    g.update(.{ .attack = true, .aim = g.face }, area);
    for ([_]melee.Cut{ .fore, .back, .fore }, 0..) |cut, i| {
        try std.testing.expectEqual(Action.swing, g.action);
        try std.testing.expectEqual(cut, g.cut);
        while (g.timer > tick) g.update(.{}, area);
        g.update(.{ .attack = i < 2, .aim = g.face }, area);
        g.update(.{}, area);
    }
    try std.testing.expectEqual(Action.idle, g.action);
    advance(&g, ticksOf(chain_window), .{}, area);
    g.update(.{ .attack = true, .aim = g.face }, area);
    try std.testing.expectEqual(Action.swing, g.action);
    try std.testing.expectEqual(melee.Cut.fore, g.cut);
}

test "a light press early in a swing or just after it still chains the backhand" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ true, false }) |early| {
        var g = Game.with(.{ .pos = zero, .face = v(1, 0, 0) }, area);
        g.clearFoes();
        g.update(.{ .attack = true, .aim = g.face }, area);
        if (early) g.update(.{ .attack = true, .aim = g.face }, area);
        while (g.action == .swing) g.update(.{}, area);
        if (early) g.update(.{}, area) else {
            advance(&g, ticksOf(chain_window) - 2, .{}, area);
            g.update(.{ .attack = true, .aim = g.face }, area);
        }
        try std.testing.expectEqual(Action.swing, g.action);
        try std.testing.expectEqual(melee.Cut.back, g.cut);
    }
}

test "sprinting spends stamina according to ground covered and exhaustion returns to a walk" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero, .stamina = 14 }, area);
    g.clearFoes();
    const run = Input{ .move = v(1, 0, 0), .run = true };
    advance(&g, 60, run, area);
    try std.testing.expectApproxEqAbs(@as(f32, 7), g.stamina, 0.01);
    advance(&g, 64, run, area);
    try std.testing.expect(g.sprint_exhausted and g.stamina < 1);
    const before = g.pos;
    g.update(run, area);
    try std.testing.expectApproxEqAbs(hero_motion.walk_speed * tick, g.pos.x - before.x, 0.00001);
    const spent = g.stamina;
    g.update(.{ .run = true }, area);
    try std.testing.expect(g.stamina >= spent);
    advance(&g, 170, .{ .run = true }, area);
    try std.testing.expect(!g.sprint_exhausted and g.stamina > sprint_recovery);
}

test "locked directional switching skips hidden or opposite targets and preserves free aim" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero }, area);
    g.foes[0].pos = v(0, 0, -3);
    g.foes[1].pos = v(3, 0, -2.5);
    g.foes[2].pos = v(-2, 0, -3);
    const right = Input{ .flick_target = v(1, 0, 0) };
    g.update(right, area);
    try std.testing.expect(g.target == null);
    g.target = 0;
    g.update(right, area);
    try std.testing.expectEqual(@as(?usize, 1), g.target);
    g.update(right, area);
    try std.testing.expectEqual(@as(?usize, 1), g.target);
    g.target = 0;
    g.foes[1].pos = v(12, 0, -2.5);
    g.update(right, area);
    try std.testing.expectEqual(@as(?usize, 0), g.target);
}

test "roll launches on input and lands at the requested walking velocity" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]V{ zero, v(1, 0, 0), v(0, 0, 0.5) }) |exit| {
        var g = Game.with(.{ .pos = zero, .face = v(1, 0, 0) }, area);
        g.update(.{ .roll = true, .move = v(1, 0, 0) }, area);
        try std.testing.expect(g.pos.x / tick > 11);
        var last = zero;
        while (g.action == .roll) {
            const before = g.pos;
            g.update(.{ .move = exit }, area);
            last = rl.math.vector3Subtract(g.pos, before);
        }
        try std.testing.expect(g.pos.x > 3);
        const landing = g.pos;
        g.update(.{ .move = exit }, area);
        try std.testing.expect(distXZ(rl.math.vector3Subtract(g.pos, landing), last) < 0.0001);
    }
}

test "insufficient stamina pulses once per action press or exhausted sprint attempt" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]Input{ .{ .attack = true }, .{ .heavy = true }, .{ .roll = true } }) |press| {
        var g = Game.with(.{ .stamina = 0, .rest = 1 }, area);
        g.update(press, area);
        try std.testing.expectEqual(Action.idle, g.action);
        try std.testing.expectEqual(stamina_flash_time, g.stamina_flash);
        try std.testing.expect(g.motor_low > 0 and g.motor_low < 0.25);
        g.update(.{}, area);
        try std.testing.expect(g.stamina_flash < stamina_flash_time);
    }
    var g = Game.with(.{ .stamina = 0, .rest = 1 }, area);
    const run = Input{ .move = v(1,0,0), .run = true };
    g.update(run, area);
    try std.testing.expectEqual(stamina_flash_time, g.stamina_flash);
    for (0..32) |_| g.update(run, area);
    try std.testing.expectEqual(@as(f32, 0), g.stamina_flash);
    g.update(.{}, area);
    g.update(run, area);
    try std.testing.expectEqual(stamina_flash_time, g.stamina_flash);
}

const terrain = arena.terrain;

fn onTerrainMap(area: *arena.Arena) !void {
    const world = @import("world.zig");
    var w = try world.loadBundled(world.terrain_fixture);
    defer w.deinit();
    try area.load(&w);
}

test "body separation leaves a mounted hero on the ladder" {
    const area = try arena.testArena();
    defer area.destroy();
    try onTerrainMap(area);
    var g = Game.fresh(area);
    g.clearFoes();
    g.pos = v(0.25, 0, 1.55);
    g.update(.{ .interact = true }, area);
    advance(&g, 12, .{ .move = v(0, 0, -1) }, area);
    try std.testing.expect(g.climb != null and g.pos.y > 0);
    const on_rung = g.pos;
    const at = v(on_rung.x + 0.45, 0, on_rung.z);
    g.foes[0] = .spawn(.pib, at);
    g.foes[0].state = .recover;
    g.foes[0].timer = 1;
    g.update(.{}, area);
    try std.testing.expectEqual(on_rung, g.pos);
    try std.testing.expect(g.climb != null and g.foes[0].pos.x > at.x);
}

test "the hero is walled by the cliff, climbs its ladder, drops off its lip and is stopped by water" {
    const area = try arena.testArena();
    defer area.destroy();
    try onTerrainMap(area);
    var g = Game.fresh(area);
    g.clearFoes();
    g.pos = v(3, 0, 0);
    advance(&g, 120, .{ .move = v(0, 0, 1) }, area);
    try std.testing.expectApproxEqAbs(2 - arena.actor_radius, g.pos.z, 0.001);
    try std.testing.expectEqual(@as(f32, 0), g.pos.y);
    g.pos = v(0.25, 0, 1.55);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.climb != null);
    var topped: ?usize = null;
    for (0..240) |i| {
        g.update(.{ .move = v(0, 0, -1) }, area);
        if (g.climb == null and g.pos.y >= terrain.step - 0.001) {
            topped = i + 1;
            break;
        }
    }
    const ticks: f32 = @floatFromInt(topped.?);
    try std.testing.expectApproxEqAbs(terrain.step / terrain.climb_speed / tick, ticks, 2);
    try std.testing.expectApproxEqAbs(terrain.step, g.pos.y, 0.001);
    try std.testing.expect(g.pos.z > 2 + arena.actor_radius);
    g.pos = v(3, terrain.step, 4);
    var airborne = false;
    for (0..180) |_| {
        g.update(.{ .move = v(0, 0, -1) }, area);
        if (g.pos.y > 0.001 and g.pos.y < terrain.step - 0.001) airborne = true;
    }
    try std.testing.expect(airborne and g.pos.y == 0 and g.pos.z < 2);
    advance(&g, 240, .{ .move = v(0, 0, -1) }, area);
    try std.testing.expectApproxEqAbs(-4 + arena.actor_radius, g.pos.z, 0.001);
}

test "ladder traversal needs a mount press and follows reversible up and down input" {
    const area = try arena.testArena();
    defer area.destroy();
    try onTerrainMap(area);
    const ladder = area.groundMap().ladders.constSlice()[0];
    const heading = v(ladder.dx, 0, ladder.dz);
    var g = Game.fresh(area);
    g.clearFoes();
    g.pos = ladder.endpoint(.foot);
    g.face = heading;
    g.update(.{ .move = heading.scale(-0.04) }, area);
    try std.testing.expect(g.climb == null);
    g.face = heading.scale(-1);
    g.update(.{ .move = heading.scale(0.04) }, area);
    try std.testing.expect(g.climb == null);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.climb != null and g.climb.?.up);
    const mounted = g.pos;
    advance(&g, 10, .{}, area);
    try std.testing.expectEqual(mounted, g.pos);
    advance(&g, 10, .{ .move = v(0, 0, -1) }, area);
    const rung = g.pos;
    try std.testing.expect(rung.y > mounted.y);
    const cape = @import("art.zig").heroRig(&g, area).folds[1][1];
    advance(&g, 10, .{}, area);
    try std.testing.expectEqual(rung, g.pos);
    try std.testing.expect(rl.math.vector3Distance(cape, @import("art.zig").heroRig(&g, area).folds[1][1]) > 0.0005);
    g.update(.{ .move = v(0, 0, 1) }, area);
    try std.testing.expect(g.pos.y < rung.y);
    advance(&g, ticksOf(terrain.step / terrain.climb_speed) + 1, .{ .move = v(0, 0, 1) }, area);
    try std.testing.expect(g.climb == null);
    g.pos = ladder.endpoint(.top);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.climb != null and !g.climb.?.up);
    g.update(.{ .move = v(0, 0, 1) }, area);
    try std.testing.expect(g.pos.y < ladder.high);
}

test "humanoid ladder poses alternate with height and blend out at either end" {
    const area = try arena.testArena();
    defer area.destroy();
    try onTerrainMap(area);
    var climb = arena.Climb{ .ladder = 0, .t = 0, .up = true };
    try std.testing.expectEqual(@as(f32, 0), arena.Climb.pose(climb, area).weight);
    const l = area.groundMap().ladders.constSlice()[0];
    climb.t = 0.30 / (l.high - l.low);
    const first = arena.Climb.pose(climb, area);
    try std.testing.expectEqual(@as(f32, 1), first.weight);
    const spacing = arena.terrain.Ladder.rung_spacing;
    climb.up = false;
    try std.testing.expectEqual(first, arena.Climb.pose(climb, area));
    for ([_]f32{ 1, -1 }, 0..) |side, i| {
        const start = spacing * @as(f32, @floatFromInt(i + 1));
        const rung = arena.floor_y + l.low + arena.terrain.Ladder.first_rung + arena.terrain.Ladder.rung_thickness / 2 + start;
        for (0..11) |sample| {
            climb.t = (start - spacing / 4 + spacing * @as(f32, @floatFromInt(sample)) / 10) / (l.high - l.low);
            const pose = arena.Climb.pose(climb, area);
            try std.testing.expectApproxEqAbs(rung, l.low + pose.travel + pose.rungOffset(side), 0.0001);
        }
    }
    climb.t = 1;
    try std.testing.expectEqual(@as(f32, 0), arena.Climb.pose(climb, area).weight);
}

test "taking a ladder drops guard and parry until the hero steps off" {
    const area = try arena.testArena();
    defer area.destroy();
    try onTerrainMap(area);
    var g = Game.fresh(area);
    g.clearFoes();
    g.pos = v(0.25, 0, 1.55);
    g.update(.{ .guard = true }, area);
    try std.testing.expect(g.guard and !g.parryActive());
    g.update(.{ .interact = true, .guard = true }, area);
    try std.testing.expect(g.climb != null and !g.guard and !g.parryActive());
    g.update(.{}, area);
    g.update(.{ .guard = true, .parry = true }, area);
    try std.testing.expect(g.climb != null and !g.guard and !g.parryActive());
    const ascent_ticks = ticksOf(terrain.step / terrain.climb_speed);
    advance(&g, ascent_ticks, .{ .move = v(0, 0, -1), .guard = true }, area);
    g.update(.{ .guard = true }, area);
    try std.testing.expect(g.climb == null and g.guard);
}

test "a bloat holds altitude over the flooded pit and flies straight up a cliff" {
    const area = try arena.testArena();
    defer area.destroy();
    try onTerrainMap(area);
    var g = Game.fresh(area);
    g.clearFoes();
    g.pos = v(3, terrain.step, 6);
    const f = &g.foes[0];
    f.* = .spawn(.bloat, v(3, 0, -12));
    f.state = .chase;
    var over_water = false;
    var on_plateau = false;
    for (0..1600) |_| {
        g.update(.{}, area);
        if (area.groundMap().wet(f.pos.x, f.pos.z)) {
            over_water = true;
            try std.testing.expect(f.pos.y >= cruise_height);
        }
        if (f.pos.z > 2.5) {
            on_plateau = true;
            try std.testing.expect(f.pos.y >= terrain.step);
            break;
        }
        try std.testing.expectApproxEqAbs(@as(f32, 3), f.pos.x, 0.001);
    }
    try std.testing.expect(over_water and on_plateau);
}

test "a pib climbs the ladder to the hero, a slime takes the ramp, and both walk around the pit" {
    const area = try arena.testArena();
    defer area.destroy();
    try onTerrainMap(area);
    for ([_]FoeKind{ .pib, .slime }) |kind| {
        var g = Game.fresh(area);
        g.clearFoes();
        g.pos = v(0, terrain.step, 6);
        g.foes[0] = .spawn(kind, v(0.25, 0, -1));
        g.foes[0].state = .chase;
        var climbed = false;
        var rose_at: ?f32 = null;
        for (0..120 * 20) |_| {
            g.update(.{}, area);
            const f = g.foes[0];
            climbed = climbed or f.climb != null;
            if (rose_at == null and f.pos.y > terrain.step / 2) rose_at = f.pos.x;
            if (f.pos.y >= terrain.step - 0.001 and distXZ(f.pos, g.pos) < 3) break;
        }
        try std.testing.expectApproxEqAbs(terrain.step, g.foes[0].pos.y, 0.001);
        try std.testing.expectEqual(kind == .pib, climbed);
        try std.testing.expectApproxEqAbs(@as(f32, if (kind == .pib) 0.25 else 6), rose_at.?, 1);
    }
    var g = Game.fresh(area);
    g.clearFoes();
    g.pos = v(0, 0, -12);
    g.foes[0] = .spawn(.pib, v(0, 0, -2));
    g.foes[0].state = .chase;
    var closest: f32 = std.math.inf(f32);
    for (0..120 * 20) |_| {
        g.update(.{}, area);
        try std.testing.expect(!area.groundMap().wet(g.foes[0].pos.x, g.foes[0].pos.z));
        closest = @min(closest, distXZ(g.foes[0].pos, g.pos));
    }
    try std.testing.expect(closest < 2);
}

test "high ground hides itself and the low ground past it, from the fog and from a foe's eye" {
    const area = try arena.testArena();
    defer area.destroy();
    try onTerrainMap(area);
    const vision = @import("vision.zig");
    var fog = vision.Vision{};
    defer fog.deinit();
    fog.setPhase(vision.noon, null);
    const low = v(3, 0, 0);
    fog.reveal(low, area);
    try std.testing.expect(!fog.canSee(low, v(3, terrain.step, 4), area));
    try std.testing.expect(fog.canSee(low, v(3, 0, 1.75), area));
    const past_block = v(-10.5, 0, -5);
    fog.reveal(past_block, area);
    try std.testing.expect(!fog.canSee(past_block, v(-10.5, 0, 1.25), area));
    try std.testing.expect(fog.canSee(past_block, v(-10.5, 0, -3), area));
    const high = v(3, terrain.step, 5);
    fog.reveal(high, area);
    try std.testing.expect(fog.canSee(high, low, area));
    try std.testing.expect(area.sight().sightCoverage(high, low) > 0);
    try std.testing.expectEqual(@as(f32, 0), area.sight().sightCoverage(low, high));
}
