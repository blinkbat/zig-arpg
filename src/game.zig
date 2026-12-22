const std = @import("std");
const bow = @import("bow.zig");
const rl = @import("raylib");
const fx = @import("fx.zig");
const arena = @import("arena.zig");
const terrain = arena.terrain;
const foe_kind = @import("foe_kind.zig");
const foe_model = @import("foe.zig");
const foe_ai = @import("foe_ai.zig");
const centipede_ai = @import("centipede_ai.zig");
const toad_ai = @import("toad_ai.zig");
const lantern_ai = @import("mother_lantern_ai.zig");
const mother_lantern = @import("mother_lantern.zig");
pub const hazard_model = @import("lantern_hazards.zig");
const projectiles = @import("projectile.zig");
const combat = @import("combat.zig");
const sim_time = @import("sim_time.zig");
const play_camera = @import("play_camera.zig");
const calc = @import("calc.zig");
const melee = @import("melee.zig");
const hero_motion = @import("hero_motion.zig");
const bloat_model = @import("bloat.zig");
const golem_model = @import("golem.zig");
const slime_model = @import("slime.zig");
const corruptor = @import("corruptor.zig");
const spitter = @import("spine_spitter.zig");
const larva = @import("larva.zig");
const centipede = @import("twinned_centipede.zig");
const world_file = @import("world.zig");
pub const progression = @import("progression.zig");
const hero_action = @import("hero_action.zig");
const arc = @import("arc.zig");
const ailment_model = @import("ailments.zig");
const loot_model = @import("loot.zig");
const rest_model = @import("rest.zig");
const targeting = @import("targeting.zig");
const interaction = @import("interaction.zig");
const crystalline_bud = @import("crystalline_bud.zig");
const script = @import("script.zig");
const vision = @import("vision.zig");

const roll_time = hero_action.roll_time;
const starting_life_flasks = hero_action.starting_life_flasks;
const starting_mana_flasks = hero_action.starting_mana_flasks;
const Flask = hero_action.Flask;
const drink_time = hero_action.drink_time;
const block_cost = hero_action.block_cost;
const action_recovery_delay = hero_action.action_recovery_delay;
const sit_time = rest_model.sit_time;
const Respawn = rest_model.Respawn;
const cracked_fragment_value = loot_model.cracked_fragment_value;
const LootNotices = loot_model.LootNotices;
const hit_buildup = ailment_model.hit_buildup;
const environmental_poison = ailment_model.environmental_poison;
const GasCloud = ailment_model.GasCloud;
const sporeling = @import("sporeling.zig");
const mimic = @import("mimic.zig");
const imp = @import("fire_imp.zig");
const warrior = @import("skeleton_warrior.zig");
const roll_radius = hero_action.roll_radius;
const max_hp = hero_action.max_hp;
const Stats = hero_action.Stats;
const light_strike = hero_action.light_strike;
const heavy_strike = hero_action.heavy_strike;
const quick_shot = hero_action.quick_shot;
const charged_shot = hero_action.charged_shot;
const Input = hero_action.Input;
const Action = hero_action.Action;
const Weapon = hero_action.Weapon;
const HeldItem = hero_action.HeldItem;
const strikeWeight = hero_action.strikeWeight;
const Charge = hero_action.Charge;
pub const V = rl.Vector3;
pub const v = V.init;

pub const zero = v(0, 0, 0);
pub const tick = sim_time.tick;
const countDown = sim_time.countDown;
pub const ticksOf = sim_time.ticksOf;
pub const trail_fraction: f32 = 0.095;
const trail_ticks = blk: {
    var longest: f32 = 0;
    for (std.enums.values(Weapon)) |item| {
        for ([_]Action{ .swing, .heavy }) |action| longest = @max(longest, strikeWeight(item, action).?.time);
    }
    break :blk ticksOf(longest * trail_fraction);
};
pub const stagger_time = combat.stagger_time;
const fall_time: f32 = 3.6;
const death_hold: f32 = 0.85;
pub const stamina_flash_time: f32 = 0.24;
pub const torso_y = combat.torso_y;
const sprint_rest: f32 = 0.55;
const block_rest: f32 = 0.6;
const Capstone = progression.Capstone;
const evergreen_share = @as(f32, Capstone.evergreen_share_percent) / 100;
const earthshaker_stun_scale = hero_action.percentFactor(Capstone.earthshaker_bonus_percent, false);
const windrunner_cost_scale = hero_action.percentFactor(Capstone.windrunner_discount_percent, true);
const deadeye_speed_scale = hero_action.percentFactor(Capstone.deadeye_bonus_percent, false);

const EvergreenRecovery = combat.DamageWindow(Capstone.evergreen_seconds, u32);
const feedback_hold: f32 = 0.38;
const bolt_pitch: f32 = -0.055;
const refused_kick = Jolt{ .high = 0.08 };
pub const roll_turn_start: f32 = 0.65;
pub const roll_exit_end: f32 = 0.96;
const aggro_range = foe_ai.aggro_range;
const leash_radius = foe_ai.leash_radius;
const leash_grace = foe_ai.leash_grace;
const return_timeout = foe_ai.return_timeout;
const foeSpacing = foe_ai.foeSpacing;
const quake_reach: f32 = 12;
const shake_decay: f32 = 4.2;
const quake_during = combat.quake_during;
const hurt_flash: f32 = 0.45;
const hurt_shove: f32 = 5.6;
const guard_break_shove: f32 = 7.8;
const dazzle_time: f32 = 2.4;
const covered_dazzle: f32 = 0.4;
pub const flash_stun_range: f32 = 4.2;
const dodge_tip_range: f32 = 2.5;
const damage_tip_delay = ticksOf(0.5);
pub const corpse_fade = foe_model.corpse_fade;
const hero_flash_visible: f32 = 0.19;
const stun_time = foe_model.stun_time;
const stun_damage = foe_model.stun_damage;

const HitEffect = combat.HitEffect;

const Sparks = struct { count: usize, power: f32 };
const arrow_sparks = Sparks{ .count = 5, .power = 0.42 };
const bolt_sparks = Sparks{ .count = 8, .power = 0.5 };
const spine_launch_sparks = Sparks{ .count = 6, .power = 0.39 };
const spine_cover_sparks = Sparks{ .count = 7, .power = 0.52 };
const spine_hit_sparks = Sparks{ .count = 5, .power = 0.47 };

const BowShot = projectiles.BowShot;

const distXZ = calc.distXZ;

const faceToward = calc.faceToward;
pub const offset = calc.offsetXZ;

const dot = calc.dotXZ;

const turnToward = calc.turnToward;

const bodiesOverlap = foe_ai.bodiesOverlap;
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

const displace = foe_ai.displace;

fn separate(a: *V, b: *V, spacing: f32, share: f32, a_flies: bool, b_flies: bool, area: *arena.Arena, hero: ?*const Game) void {
    if (!bodiesOverlap(a.*, b.*)) return;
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

fn canDisplace(f: *const Foe) bool {
    return f.climb == null and f.tune().knockback_scale != 0 and !f.disguised();
}

fn separationShare(move_a: bool, move_b: bool, share: f32) ?f32 {
    if (move_a) return if (move_b) share else 1;
    return if (move_b) 0 else null;
}

const limb_push: f32 = 4;

const Blockers = struct {
    mode: foe_model.Contacts.Mode,
    last: ?*const Foe = null,
    bodies: foe_model.Contacts = undefined,

    fn keepClear(b: *Blockers, foe: *const Foe, pos: *V, margin: f32, flies: bool, area: *arena.Arena, hero: ?*const Game) void {
        if (foe.lantern_motion != null and distXZ(foe.pos, pos.*) > foe_model.Lantern.span) return;
        if (!foe.contactsNear(pos.*, pos.*, margin)) return;
        if (b.last != foe) {
            b.bodies = foe.contactsFor(b.mode);
            b.last = foe;
        }
        b.bodies.at = 0;
        while (b.bodies.next()) |body| {
            const joint = body.pos;
            const spacing = body.radius + margin;
            const distance_sq = calc.distSquaredXZ(pos.*, joint);
            if (!bodiesOverlap(pos.*, joint) or distance_sq >= spacing * spacing) continue;
            const away = faceToward(joint, pos.*, calc.leftXZ(foe.face));
            const overlap = spacing - @sqrt(distance_sq);
            const gap = if (body.loose()) @min(overlap, limb_push * tick) else overlap;
            pos.* = if (hero) |g| area.moveWithRadius(pos.*, offset(pos.*, away, gap), g.bodyRadius()) else displace(pos.*, away, gap, flies, area);
        }
    }
};

const BodyContact = struct { pos: V, reach: f32 };

const BodyContacts = struct {
    foes: []const Foe,
    at: V,
    to: V,
    radius: f32,
    foe: usize = 0,
    bodies: ?foe_model.Contacts = null,

    fn next(it: *BodyContacts) ?BodyContact {
        while (true) {
            if (it.bodies) |*contacts| while (contacts.next()) |body| {
                if (bodiesOverlap(it.at, body.pos)) return .{ .pos = body.pos, .reach = it.radius + body.radius - arena.touch_eps };
            };
            while (it.foe < it.foes.len) {
                const foe = &it.foes[it.foe];
                it.foe += 1;
                if (foe.hp == 0 or foe.tune().anchored or foe.diving()) continue;
                if (!foe.contactsNear(it.at, it.to, it.radius)) continue;
                it.bodies = foe.contactsFor(.solid);
                break;
            } else return null;
        }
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

const Flight = projectiles.Flight;
pub const Spine = projectiles.Spine;

pub const Dash = foe_model.Dash;
const splash_spacing: f32 = 0.4;
const belch_reach: f32 = 9;
// Large bubbles per square metre of murkwater per second.
const belch_rate: f32 = 1.0 / 400.0;

pub const tuning = foe_model.tuning;
pub const Centipede = foe_model.Centipede;
pub const Foe = foe_model.Foe;
pub const Contact = foe_model.Contact;

pub const Firebolt = projectiles.Firebolt;
pub const Arrow = projectiles.Arrow;

const Jolt = struct { shake: f32 = 0, low: f32 = 0, high: f32 = 0 };
const guard_break_jolt = Jolt{ .shake = 0.8, .low = 0.92, .high = 0.55 };
const GroundJolt = struct { began: f32, strength: f32, duration: f32 };

pub const Feedback = combat.Feedback;

pub const foe_slots = foe_kind.slots;
pub const empty_slot = foe_model.empty_slot;

pub const facingOf = arena.facingOf;
pub const fireball_slots = foe_slots;
pub const gas_slots = foe_slots;
comptime {
    const spacing = foe_model.sporeling_blows.get(.leap).cooldown * sporeling.cooldown_scale[0];
    const lifetime = @as(f32, @floatFromInt(GasCloud.Kind.spores.duration())) * tick;
    if (sim_time.overlap(lifetime, spacing) > 1) @compileError("gas_slots allows one active cloud per foe");
}

pub const Bird = @import("bird.zig").Bird;
pub const flock_capacity = arena.PlacementCap.birds.drawn();
pub const chest_capacity = arena.PlacementCap.chests.drawn();
pub const item_capacity = arena.max_items + arena.max_spawns;
comptime {
    for (std.enums.values(FoeKind)) |kind| {
        if (tuning(kind).drop_odds != null and (!kind.canPlace() or kind.split() != null)) @compileError("item_capacity allows one drop per spawn, but " ++ @tagName(kind) ++ " belongs to a split family");
    }
}
pub const Flock = std.BoundedArray(Bird, flock_capacity);
pub const Rat = @import("rat.zig").Rat;
pub const pack_capacity = arena.PlacementCap.rats.drawn();
pub const Pack = std.BoundedArray(Rat, pack_capacity);
pub const School = @import("fish.zig").School;
pub const school_capacity = arena.PlacementCap.schools.drawn();
pub const Schools = std.BoundedArray(School, school_capacity);
pub const Item = world_file.Item;
pub const Loot = world_file.Loot;

pub const crystal_capacity = arena.PlacementCap.crystals.drawn();
const crystal_model = @import("crystal.zig");

pub const cave_model = @import("cave.zig");

const game_fixture = @import("game_fixture.zig");
const burrow_yard = game_fixture.burrow_yard;
const gateZ = game_fixture.gateZ;
const advance = game_fixture.advance;
const crystalTestWorld = game_fixture.crystalTestWorld;
const restUntilRenewed = game_fixture.restUntilRenewed;
const loadedArena = game_fixture.loadedArena;
const loneFoe = game_fixture.loneFoe;
const loneSlime = game_fixture.loneSlime;
const living = game_fixture.living;
const duel = game_fixture.duel;
const withNodes = game_fixture.withNodes;

pub const cave_capacity = arena.PlacementCap.caves.drawn();
pub const Cave = cave_model.Cave;
pub const Reach = interaction.Reach;

test "a bridge touchdown raises dust on its far bank and sends one jolt" {
    const world = @import("world.zig");
    var map = try world.loadBundled(world.bridge_fixture);
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = Game.fresh(area);
    const span = area.bridges()[0];
    area.fellBridge(0);
    advance(&g, ticksOf(arena.bridge.fall_time / 2), .{}, area);
    try std.testing.expect(!area.bridges()[0].landed() and g.cameraKick() == null and g.feel.motor_low == 0);
    for (0..ticksOf(arena.bridge.fall_time)) |_| {
        g.update(.{}, area);
        if (area.bridges()[0].landed()) break;
    } else return error.BridgeDidNotLand;
    try std.testing.expect(g.feel.shake > 0 and g.feel.motor_low > 0 and g.cameraKick() != null);
    try std.testing.expectEqual(g.time, g.feel.ground_jolt.?.began);
    var dust: usize = 0;
    for (&g.fx.particles) |*particle| {
        if (particle.life == 0 or particle.kind != .landing_dust) continue;
        try std.testing.expect(distXZ(particle.pos, span.tip) < span.half_width + 0.2);
        try std.testing.expect(!area.groundMap().wet(particle.pos.x, particle.pos.z));
        dust += 1;
    }
    try std.testing.expect(dust > 0);
    const emitted = g.fx.next_particle;
    const impact = g.feel.ground_jolt.?.began;
    advance(&g, ticksOf(quake_during / 4), .{}, area);
    try std.testing.expect(g.cameraKick().?.length() > 0);
    advance(&g, ticksOf(arena.bridge.rebound_time), .{}, area);
    try std.testing.expectEqual(emitted, g.fx.next_particle);
    try std.testing.expectEqual(impact, g.feel.ground_jolt.?.began);
    try std.testing.expect(g.cameraKick() == null and area.bridges()[0].rebound == 0);
}

pub const FoeTrail = struct {
    const capacity = blk: {
        var longest: f32 = 0;
        for (std.enums.values(FoeKind)) |kind| {
            if (tuning(kind).anchored) continue;
            for (tuning(kind).blows, 0..) |blow, i| {
                if (foe_model.swipeFamily(kind, @intCast(i)) != null) longest = @max(longest, blow.tell);
            }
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

    pub fn sample(trail: *const FoeTrail, ticks_back: usize) Sample {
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

const Queue = struct {
    action: Action = .idle,
    charge: ?Charge = null,
    weapon: Weapon = .sword,
    left: bool = false,
    time: f32 = 0,
    direction: V = zero,
    warned: bool = false,

    fn clear(q: *Queue) void {
        q.action = .idle;
        q.charge = null;
        q.time = 0;
    }
};

pub const Feel = struct {
    shake: f32 = 0,
    motor_low: f32 = 0,
    motor_high: f32 = 0,
    ground_jolt: ?GroundJolt = null,
    stamina_flash: f32 = 0,
    mana_flash: f32 = 0,
    dry_bow: f32 = 0,
    flash: f32 = 0,
    flash_duration: f32 = hurt_flash,
    dazzle: f32 = 0,
    feedback: Feedback = .none,
    feedback_time: f32 = 0,

    pub fn stillMotors(f: *Feel) void {
        f.motor_low = 0;
        f.motor_high = 0;
    }

    fn flashFor(f: *Feel, duration: f32) void {
        f.flash_duration = duration;
        f.flash = duration;
    }

    fn fade(f: *Feel) void {
        for ([_]*f32{ &f.flash, &f.stamina_flash, &f.mana_flash, &f.dry_bow }) |timer| countDown(timer);
        sim_time.countDownBy(&f.shake, shake_decay);
        sim_time.countDownBy(&f.dazzle, 1 / dazzle_time);
        sim_time.countDownBy(&f.motor_low, 3.2);
        sim_time.countDownBy(&f.motor_high, 5.2);
    }

    fn expireFeedback(f: *Feel) void {
        countDown(&f.feedback_time);
        if (f.feedback_time == 0) f.feedback = .none;
    }
};

const Tips = struct {
    const Pickup = struct { active: bool = false, opacity: f32 = 0 };

    sword: struct {
        active: bool = false,
        waiting_for_equip: bool = false,
        hand: ?progression.Hand = null,
        opacity: f32 = 0,
    } = .{},
    bow: Pickup = .{},
    buckler: Pickup = .{},
    dodge: struct { seen: bool = false, active: bool = false, opacity: f32 = 0 } = .{},
    damage: struct { seen: bool = false, delay_ticks: ?u8 = null, active: bool = false, opacity: f32 = 0 } = .{},

    pub fn skipPausing(t: *Tips) void {
        inline for (std.meta.fields(Tips)) |field| {
            if (@hasField(field.type, "seen")) @field(t, field.name).seen = true;
        }
    }
};

pub const CurrentAction = struct {
    action: Action = .idle,
    grabbed_by: ?usize = null,
    timer: f32 = 0,
    duration: f32 = 0,
    weapon: Weapon = .sword,
    left: bool = false,
    charge: ?Charge = null,
    chain: f32 = 0,
    cut: melee.Cut = .fore,
    roll_heading: V = v(0, 0, -1),
    roots: ?[trail_ticks]V = null,
    parry_spent: bool = false,
    struck: std.StaticBitSet(foe_slots) = .initEmpty(),
    struck_vines: std.StaticBitSet(cave_capacity) = .initEmpty(),
    bridge_chop: ?usize = null,
};

pub const Traveler = struct {
    bud: ?crystalline_bud.Bud = null,
    loot_notices: LootNotices = .{},
    ailments: ailment_model.AilmentState = .{},
    stats: Stats = starting_stats,
    hp: u16 = starting_stats.maxHp(),
    poise: combat.Poise = .{},
    life_recovery: f32 = 0,
    evergreen: EvergreenRecovery = .{},
    last_stand_spent: bool = false,
    last_stand_grace: f32 = 0,
    stamina: f32 = starting_stats.maxStamina(),
    mana: f32 = starting_stats.maxMana(),
    sprint_exhausted: bool = false,
    life_flasks: u8 = starting_life_flasks,
    mana_flasks: u8 = starting_mana_flasks,
    flask_life: u8 = starting_life_flasks,
    selected_flask: Flask = .life,
    arrows: u8 = hero_action.starting_arrows,
    loadout: progression.Loadout = .{},
    gear_access: progression.GearAccess = .all,
    lantern: bool = true,
    passives: progression.Tree = .{},
    memorized: ?progression.Spell = null,
    fragments: u16 = 0,
    rest: f32 = 0,
    tips: Tips = .{},

    const starting_stats = Stats{};
};

pub const Game = struct {
    traveler: Traveler = .{},
    items: std.BoundedArray(loot_model.GroundPickup, item_capacity) = .{},
    chests: std.BoundedArray(loot_model.Chest, chest_capacity) = .{},
    crystals: std.BoundedArray(rest_model.Crystal, crystal_capacity) = .{},
    caves: std.BoundedArray(Cave, cave_capacity) = .{},
    cave_request: ?usize = null,
    crossing: ?struct { gate: usize, from: V, to: V, age: f32 = 0 } = null,
    fog_grace: f32 = 0,
    script: script.Runtime = .{},
    resting: ?rest_model.Rest = null,
    respawn: ?Respawn = null,
    map_name: ?world_file.Name = null,
    fading_bud: ?crystalline_bud.Fade = null,
    drop_luck: std.Random.DefaultPrng = std.Random.DefaultPrng.init(0),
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
    hazards: hazard_model.Hazards = .{},
    spines: std.BoundedArray(Spine, foe_slots * Spine.slots_per_spitter) = .{},
    fireballs: std.BoundedArray(projectiles.Fireball, fireball_slots) = .{},
    shots: std.BoundedArray(Arrow, Arrow.capacity) = .{},
    luck: std.Random.DefaultPrng = std.Random.DefaultPrng.init(0x7069622d74726970),
    lava_damage: sim_time.Debt = .{},
    murk_stir: std.Random.DefaultPrng = std.Random.DefaultPrng.init(0x6d75726b),
    target: ?usize = null,
    target_tail: bool = false,
    target_hidden_since: ?f32 = null,
    vision: vision.Vision = .{},
    sprint_denied: bool = false,
    drinking: ?Flask = null,
    pending_loadout: ?progression.Loadout = null,
    startled: f32 = 0,
    camera_lift: play_camera.Lift = .{},
    cave_frame: ?struct { center: V, weight: f32 = 0 } = null,
    held_main: HeldItem = hero_action.starting_items.main,
    held_off: HeldItem = hero_action.starting_items.off,
    bow_direction: V = v(0, 0, -1),
    firebolts: std.BoundedArray(Firebolt, Firebolt.capacity) = .{},
    arcs: std.BoundedArray(arc.Bolt, arc.capacity) = .{},
    state: enum { playing, dead } = .playing,
    death_age: f32 = 0,
    chop_equip: f32 = 0,
    compact_body: bool = false,
    time: f32 = 0,
    guard: bool = false,
    fx: fx.Effects = .{},
    motion: hero_motion.Motion = .{},
    weather: @import("weather.zig").Weather = .{},
    local_weather: @import("weather.zig").Locations = .{},
    fall: f32 = 0,
    climb: ?arena.Climb = null,
    queue: Queue = .{},
    feel: Feel = .{},
    current: CurrentAction = .{},

    pub fn nearbyItem(g: *const Game, area: *arena.Arena) ?usize {
        return interaction.nearbyItem(g.pos, g.items.constSlice(), area);
    }

    pub fn canInteract(g: *const Game) bool {
        return g.state == .playing and g.resting == null and g.crossing == null and g.cave_request == null and
            g.climb == null and g.grabber() == null and !g.hazards.rooted();
    }

    pub fn reachable(g: *const Game, area: *arena.Arena) ?Reach {
        if (!g.canInteract()) return null;
        return interaction.reachable(&.{
            .pos = g.pos,
            .face = g.face,
            .time = g.time,
            .items = g.items.constSlice(),
            .chests = g.chests.constSlice(),
            .crystals = g.crystals.constSlice(),
            .caves = g.caves.constSlice(),
            .foes = &g.foes,
            .pending_foes = &g.pending_foes,
            .bud = g.localBud(),
            .action = g.current.action,
            .fall = g.fall,
        }, area);
    }

    fn sight(g: *const Game) targeting.View {
        return .{ .pos = g.pos, .foes = &g.foes, .vision = &g.vision, .sight_loss = g.traveler.ailments.sightLoss() };
    }

    fn setTarget(g: *Game, next: ?usize) void {
        if (g.target != next) g.target_hidden_since = null;
        g.target = next;
    }

    fn refreshTarget(g: *Game, area: *arena.Arena) void {
        if (g.state != .playing) return g.setTarget(null);
        const lock = g.sight().refresh(g.target orelse return, g.target_hidden_since, g.time, area);
        g.target = lock.target;
        g.target_hidden_since = lock.hidden_since;
    }

    fn lockedFacing(g: *const Game, fallback: V) ?V {
        return targeting.lockedFacing(g.pos, &g.foes[g.target orelse return null], g.target_tail, fallback);
    }

    pub fn lockElevation(g: *const Game) f32 {
        if (g.resting != null or g.climb != null) return 0;
        return targeting.lockElevation(g.pos, &g.foes[g.target orelse return 0], g.target_tail);
    }

    pub fn takeTraveler(g: *Game, source: *const Game) void {
        g.traveler = source.traveler;
        g.traveler.loadout = source.configuredLoadout();
        g.pending_loadout = null;
        g.holdForScript();
        g.sprint_denied = false;
        g.chop_equip = 0;
        g.current.timer = 0;
        g.current.duration = 0;
        g.current.roots = null;
        g.current.left = false;
        g.feel.stillMotors();
        g.snapHeldItems();
    }

    const AttackGear = struct { item: Weapon, left: bool = false };

    fn attackGear(g: *const Game) AttackGear {
        if (g.traveler.loadout.rightAttack()) |item| return .{ .item = item };
        if (g.traveler.loadout.wielded(.left)) |item| return .{ .item = item, .left = !item.twoHanded() and item.attack() != null };
        return .{ .item = g.traveler.loadout.wielded(.right) orelse .empty };
    }

    fn offHandAttack(g: *const Game, input: Input) ?AttackGear {
        if (!input.guard_pressed or g.canGuard()) return null;
        const item = g.traveler.loadout.wielded(.left) orelse return null;
        return .{ .item = item, .left = !item.twoHanded() };
    }

    pub fn weapon(g: *const Game) Weapon {
        return g.attackGear().item;
    }

    pub fn hasBuckler(g: *const Game) bool {
        return g.traveler.loadout.hasBuckler();
    }

    fn canGuard(g: *const Game) bool {
        return g.traveler.loadout.canGuard();
    }

    fn canSwapEquipment(g: *const Game) bool {
        return g.current.action == .idle and g.climb == null and g.crossing == null;
    }

    pub fn configuredLoadout(g: *const Game) progression.Loadout {
        return g.pending_loadout orelse g.traveler.loadout;
    }

    pub fn editLoadout(g: *Game, loadout: progression.Loadout) void {
        if (g.canSwapEquipment()) {
            g.traveler.loadout = loadout;
            g.pending_loadout = null;
        } else g.pending_loadout = loadout;
        g.queue.clear();
    }

    pub fn finishTome(g: *Game) void {
        if (!g.traveler.tips.sword.waiting_for_equip) return;
        const loadout = g.configuredLoadout();
        const hand: progression.Hand = if (loadout.wielded(loadout.last_swapped) == .sword)
            loadout.last_swapped
        else if (loadout.wielded(.right) == .sword)
            .right
        else if (loadout.wielded(.left) == .sword)
            .left
        else
            return;
        g.traveler.tips.sword = .{ .active = true, .hand = hand };
    }

    pub const Tutorial = std.meta.FieldEnum(Tips);

    pub fn tutorial(g: *const Game, include_pending: bool) ?Tutorial {
        if (g.state != .playing) return null;
        inline for (comptime std.enums.values(Tutorial)) |t| {
            const tip = @field(g.traveler.tips, @tagName(t));
            if (tip.opacity > 0 or (include_pending and tip.active)) return t;
        }
        return null;
    }

    pub fn tipOpacity(g: *const Game) f32 {
        var most: f32 = 0;
        inline for (comptime std.enums.values(Tutorial)) |t| most = @max(most, @field(g.traveler.tips, @tagName(t)).opacity);
        return most;
    }

    pub fn acceptsPlayInput(g: *const Game) bool {
        return g.state == .playing and g.resting == null and !g.script.engaged() and g.script.fade == 0;
    }

    pub fn tutorialPauses(g: *const Game) bool {
        return g.tutorial(true) != null;
    }

    fn snapHeldItems(g: *Game) void {
        const items = hero_action.posedItems(g.traveler.loadout);
        g.held_main = items.main;
        g.held_off = items.off;
    }

    fn updateHeldItems(g: *Game) void {
        const items = hero_action.posedItems(g.traveler.loadout);
        const swap_step = tick / 0.16;
        const chopping = g.current.bridge_chop != null and g.current.weapon != g.weapon() and g.actionProgress() < melee.heavy_end;
        g.chop_equip = calc.fadeToward(g.chop_equip, chopping, 2 * swap_step);
        const ready_at: f32 = switch (g.current.action) {
            .swing => melee.light_start,
            .heavy => melee.heavy_start,
            .quick_shot, .charged_shot => g.current.action.shot().?.weight.contact * hero_action.bow_ready_share,
            .cast => hero_action.cast_release,
            .parry => hero_action.parry_open,
            .idle, .roll, .drink, .stagger => 0,
        };
        const action_step = if (ready_at > 0) 2 * tick / @max(tick, g.current.duration * ready_at - 2 * tick) else 0;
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

    pub fn canAllocatePassive(g: *const Game, id: progression.NodeId) bool {
        return g.atCrystal() and g.traveler.passives.canTake(id, g.traveler.fragments);
    }

    pub fn canRefundPassive(g: *const Game, id: progression.NodeId) bool {
        return g.atCrystal() and g.traveler.passives.canRefund(id);
    }

    pub fn allocatePassive(g: *Game, id: progression.NodeId) bool {
        if (!g.atCrystal() or !g.traveler.passives.take(id, &g.traveler.fragments)) return false;
        g.refreshStats();
        return true;
    }

    pub fn refundPassive(g: *Game, id: progression.NodeId) bool {
        if (!g.atCrystal() or !g.traveler.passives.refund(id)) return false;
        g.refreshStats();
        return true;
    }

    pub fn memorize(g: *Game, spell: ?progression.Spell) bool {
        if (!g.atCrystal()) return false;
        g.traveler.memorized = spell;
        return true;
    }

    pub fn leaveCrystal(g: *Game) void {
        if (!g.atCrystal()) return;
        const r = &g.resting.?;
        r.rising = r.age;
    }

    pub fn restCurtain(g: *const Game) f32 {
        return if (g.resting) |r| r.curtain() else 0;
    }

    pub fn crystalCloseUp(g: *const Game) bool {
        return if (g.resting) |r| r.closeUp() else false;
    }

    pub fn portrait(g: *const Game) ?play_camera.Portrait {
        return if (g.crystalCloseUp()) g.resting.?.view() else null;
    }

    pub fn veiledInCloseUp(g: *const Game, slot: usize, area: *const arena.Arena) bool {
        return g.crystalCloseUp() and area.guardsBoss(slot);
    }

    pub fn allotFlasks(g: *Game, life: u8) bool {
        if (!g.atCrystal() or life > progression.flask_pool) return false;
        g.traveler.flask_life = life;
        g.refillFlasks();
        return true;
    }

    fn refillFlasks(g: *Game) void {
        g.traveler.life_flasks = g.traveler.flask_life;
        g.traveler.mana_flasks = progression.flask_pool - g.traveler.flask_life;
    }

    fn refreshStats(g: *Game) void {
        g.traveler.stats = Stats.fromTree(g.traveler.passives);
        g.traveler.hp = @min(g.traveler.hp, g.traveler.stats.maxHp());
        g.traveler.stamina = @min(g.traveler.stamina, g.traveler.stats.maxStamina());
        g.traveler.mana = @min(g.traveler.mana, g.traveler.stats.maxMana());
    }

    fn refillResources(g: *Game) void {
        g.traveler.hp = g.traveler.stats.maxHp();
        g.traveler.poise = .{};
        g.clearLifeRecovery();
        g.traveler.last_stand_grace = 0;
        g.traveler.stamina = g.traveler.stats.maxStamina();
        g.traveler.mana = g.traveler.stats.maxMana();
    }

    fn replenish(g: *Game) void {
        g.refillResources();
        g.refillFlasks();
        g.traveler.last_stand_spent = false;
    }

    pub fn flaskCharges(g: *const Game, kind: Flask) u8 {
        return switch (kind) {
            .life => g.traveler.life_flasks,
            .mana => g.traveler.mana_flasks,
        };
    }

    fn beginDrink(g: *Game) bool {
        const flask = g.traveler.selected_flask;
        if (g.flaskCharges(flask) == 0) return false;
        if (switch (flask) {
            .life => g.traveler.hp >= g.traveler.stats.maxHp(),
            .mana => g.traveler.mana >= g.traveler.stats.maxMana(),
        }) return false;
        g.beginAction(.drink, .empty, false, null);
        g.drinking = flask;
        return true;
    }

    fn finishDrink(g: *Game, flask: Flask) void {
        switch (flask) {
            .life => {
                g.traveler.life_flasks -= 1;
                g.traveler.hp = @min(g.traveler.stats.maxHp(), g.traveler.hp +| hero_action.flask_heal);
                if (g.traveler.hp == g.traveler.stats.maxHp()) g.clearLifeRecovery();
            },
            .mana => {
                const max = g.traveler.stats.maxMana();
                g.traveler.mana_flasks -= 1;
                g.traveler.mana = @min(max, g.traveler.mana + max * hero_action.flask_mana_fraction);
            },
        }
        g.healBurst();
        g.jolt(.{ .high = 0.15 });
    }

    fn healBurst(g: *Game) void {
        g.fx.burst(.heal, g.pos, zero, 14, 0.65);
    }

    pub fn character(g: *const Game) progression.Character {
        return .{ .fragments = g.traveler.fragments, .loadout = g.configuredLoadout(), .tree = g.traveler.passives, .memorized = g.traveler.memorized, .gear_access = g.traveler.gear_access, .flask_life = g.traveler.flask_life };
    }

    pub fn restoreCharacter(g: *Game, saved: progression.Character) void {
        g.traveler.fragments = saved.fragments;
        g.traveler.loadout = saved.loadout;
        g.pending_loadout = null;
        g.traveler.gear_access = saved.gear_access;
        g.traveler.passives = saved.tree;
        g.traveler.memorized = saved.memorized;
        g.traveler.flask_life = @min(saved.flask_life, progression.flask_pool);
        g.snapHeldItems();
        g.refreshStats();
        g.replenish();
    }

    pub fn clearEquipment(g: *Game) void {
        g.holdForScript();
        g.traveler.loadout = .unarmed;
        g.pending_loadout = null;
        g.traveler.gear_access = .unarmed;
        g.traveler.tips.sword = .{};
        g.traveler.tips.bow = .{};
        g.traveler.tips.buckler = .{};
        g.traveler.memorized = null;
        g.traveler.arrows = 0;
        g.snapHeldItems();
    }

    fn endAction(g: *Game) void {
        g.current.action = .idle;
        g.current.grabbed_by = null;
        g.drinking = null;
        g.current.bridge_chop = null;
        g.current.charge = null;
    }

    pub fn holdForScript(g: *Game) void {
        g.interruptAction();
        g.setTarget(null);
    }

    fn interruptAction(g: *Game) void {
        g.endAction();
        g.current.chain = 0;
        g.halt();
    }

    fn halt(g: *Game) void {
        g.velocity = zero;
        g.guard = false;
        g.queue.clear();
    }

    fn think(g: *Game, comptime thought: *const script.Line) void {
        g.holdForScript();
        g.script.openStandalone(thought);
    }

    pub fn frameCaveIn(g: *Game, center: V) void {
        g.cave_frame = .{ .center = center };
    }

    pub fn cameraFocus(g: *const Game) V {
        const focus = g.focusPoint().add(v(0, g.camera_lift.offset, 0));
        const frame = g.cave_frame orelse return focus;
        const distance = distXZ(g.pos, frame.center);
        const offset_ = calc.dirXZ(g.pos, frame.center).scale(@min(2.45, distance * 0.56) * frame.weight);
        return focus.add(offset_);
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
        area.resetFogDoors();
        area.resetLadders();
        area.resetBoulders();
        g.enterLoadedMap(area);
    }

    pub fn enterLoadedMap(g: *Game, area: *arena.Arena) void {
        const spot = Respawn.start(area);
        g.deinit();
        g.* = .{ .pos = spot.pos, .face = spot.face, .vision = .{ .bounds = .forGround(area.groundMap()) } };
        if (!area.underground()) g.weather = .forArea(area, std.crypto.random.int(u32));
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

    // Reserve trailing slots for split halves.
    pub fn placeFoes(g: *Game, spawns: []const arena.Spawn, area: *const arena.Arena) void {
        g.clearFoes();
        const n = @min(spawns.len, foe_slots);
        for (spawns[0..n], 0..) |spawn, i| g.placeLiveFoe(i, spawn, area);
    }

    pub fn placePreviewFoe(g: *Game, i: usize, spawn: ?arena.Spawn, area: *const arena.Arena) void {
        if (spawn) |at| g.placeLiveFoe(i, at, area) else g.foes[i] = empty_slot;
        if (g.foes[i].centipede_motion) |*c| c.enter(.surface);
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
        foe.initMotion(area);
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
        const distance = vision.day_radius + 3;
        return calc.distSquaredXZ(g.pos, v(x, 0, z)) >= distance * distance;
    }

    pub fn advanceTimedUnits(g: *Game, phase: f32, area: *const arena.Arena) void {
        if (g.state != .playing) return;
        const hour = vision.hourOf(phase);
        var pending = g.pending_foes.iterator(.{});
        var placed = false;
        while (pending.next()) |i| {
            const spawn = area.spawns()[i];
            if (spawn.time.weight(hour) == 0 or !g.spawnOutsideView(spawn.pos.x, spawn.pos.z)) continue;
            g.placeLiveFoe(i, spawn, area);
            g.pending_foes.unset(i);
            placed = true;
        }
        if (placed) g.seatBud(area);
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
        inline for (std.meta.fields(@TypeOf(fields))) |field| {
            const owner = if (@hasField(Traveler, field.name)) &g.traveler else &g;
            @field(owner, field.name) = @field(fields, field.name);
        }
        if (@hasField(@TypeOf(fields), "stats")) {
            if (!@hasField(@TypeOf(fields), "hp")) g.traveler.hp = g.traveler.stats.maxHp();
            if (!@hasField(@TypeOf(fields), "stamina")) g.traveler.stamina = g.traveler.stats.maxStamina();
            if (!@hasField(@TypeOf(fields), "mana")) g.traveler.mana = g.traveler.stats.maxMana();
        }
        if (@hasField(@TypeOf(fields), "loadout")) g.snapHeldItems();
        return g;
    }

    pub fn actionProgress(g: *const Game) f32 {
        return if (g.current.duration > 0 and g.current.action != .idle) 1 - calc.ramp(g.current.timer, 0, g.current.duration) else 0;
    }

    pub fn bowRaise(g: *const Game) f32 {
        const shot = g.current.action.shot() orelse return 0;
        const contact = shot.weight.contact;
        return calc.window(g.actionProgress(), 0, contact * hero_action.bow_ready_share, contact + 0.03, 1);
    }

    pub fn holdsCharge(g: *const Game) bool {
        const charge = g.current.charge orelse return false;
        return charge.phase != .committed;
    }

    pub fn bowGlint(g: *const Game) f32 {
        if (g.current.action != .charged_shot) return 0;
        const release = charged_shot.weight.contact;
        return calc.window(g.actionProgress(), release - 0.22, release - 0.09, release - 0.055, release + 0.04);
    }

    fn bowShelf(g: *const Game) V {
        return melee.bodyFrame(g.pos, g.face, 0, 0).point(bow.shelfAt(bow.hand));
    }

    fn aimProjectile(g: *const Game, origin: V, fallback_pitch: f32) V {
        const dir = if (g.target) |index| aim: {
            break :aim g.foes[index].aimPoint(g.target_tail).subtract(origin);
        } else v(g.face.x, fallback_pitch, g.face.z);
        return if (rl.math.vector3LengthSqr(dir) == 0) g.face else rl.math.vector3Normalize(dir);
    }

    fn aimBow(g: *Game) void {
        g.bow_direction = g.aimProjectile(g.bowShelf(), -0.11);
    }

    pub fn nearestPart(g: *const Game, foe: *const Foe) V {
        return targeting.nearestPart(g.pos, foe);
    }

    pub fn glowSeen(g: *const Game, at: V, area: *arena.Arena) f32 {
        return g.sight().glowSeen(at, area);
    }

    pub fn beacon(g: *const Game, foe: *const Foe, area: *arena.Arena) f32 {
        return g.sight().beacon(foe, area);
    }

    pub fn flashing(g: *const Game) bool {
        return g.feel.flash > @max(0, g.feel.flash_duration - hero_flash_visible);
    }

    pub fn poisoned(g: *const Game) bool {
        return g.traveler.ailments.poison.active();
    }

    pub fn clearFoes(g: *Game) void {
        if (g.current.grabbed_by != null) g.endAction();
        g.spines.len = 0;
        g.fireballs.len = 0;
        g.pending_foes = .initEmpty();
        for (&g.foes, &g.foe_trails) |*f, *trail| {
            f.hp = 0;
            f.slain = null;
            f.climb = null;
            trail.len = 0;
        }
    }

    fn warnStamina(g: *Game) void {
        g.refuse(&g.feel.stamina_flash, .{ .low = 0.17, .high = 0.19 });
    }

    fn refuse(g: *Game, flash: *f32, kick: Jolt) void {
        flash.* = stamina_flash_time;
        g.jolt(kick);
    }

    pub fn focusPoint(g: *const Game) V {
        return v(g.pos.x, g.pos.y + play_camera.focus_y, g.pos.z);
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
        if (g.current.grabbed_by != null) return 0;
        return if (g.current.action == .stagger) calc.arch(g.actionProgress()) else 0;
    }

    pub fn grabber(g: *const Game) ?*const Foe {
        const f = &g.foes[g.current.grabbed_by orelse return null];
        if (f.hp == 0 or f.kind != .mimic or f.state != .recover or !f.using(mimic.Move, .grab) or !f.landed) return null;
        return f;
    }

    pub fn squeezed(g: *const Game) mimic.Squeeze {
        const f = g.grabber() orelse return .{};
        return .at(f.recoverProgress());
    }

    pub fn attackRootAt(g: *const Game, progress: f32) V {
        const roots = if (g.current.roots) |*positions| positions else return g.pos;
        const ticks_back = std.math.clamp((g.actionProgress() - progress) * g.current.duration / tick, 0, @as(f32, @floatFromInt(trail_ticks)));
        const i = @min(@as(usize, @intFromFloat(ticks_back)), roots.len - 1);
        const newer = if (i == 0) g.pos else roots[i - 1];
        return rl.math.vector3Lerp(newer, roots[i], ticks_back - @as(f32, @floatFromInt(i)));
    }

    pub fn seated(g: *const Game) f32 {
        return if (g.resting) |r| r.seated() else 0;
    }

    fn sit(g: *Game, i: usize, area: *arena.Arena) void {
        const foot = g.crystals.constSlice()[i].at.site().foot;
        const toward = faceToward(foot, g.pos, g.face);
        var candidate = g.moveHero(g.pos, offset(v(foot.x, g.pos.y, foot.z), toward, crystal_model.seat_gap), area);
        candidate.y = area.walkingHeight(candidate);
        const seat = if (@abs(candidate.y - g.pos.y) <= terrain.stride_reach)
            candidate
        else
            area.walkingPoint(g.pos);
        g.resting = .{ .crystal = i, .from = g.pos, .seat = seat, .face_from = g.face, .face_to = g.face };
        g.setCrystalSeat(seat, area);
        g.holdForScript();
    }

    fn setCrystalSeat(g: *Game, seat: V, area: *arena.Arena) void {
        const r = &g.resting.?;
        const crystal = &g.crystals.constSlice()[r.crystal].at;
        const foot = crystal.site().foot;
        r.seat = seat;
        r.face_to = faceToward(seat, foot, r.face_to);
        r.portrait = rest_model.portraitOf(seat, v(foot.x, seat.y, foot.z), area);
        g.respawn = .{ .pos = seat, .face = r.face_to, .crystal_name = crystal.name };
    }

    fn resetEncounterObstacles(area: *arena.Arena) void {
        area.resetFogDoors();
        _ = area.mendBoulders(null);
    }

    fn repairCrystalSeat(g: *Game, area: *arena.Arena) void {
        const r = &g.resting.?;
        if (area.fitsAt(r.seat, arena.actor_radius)) return;
        const seat = area.playtestStartNear(r.seat) orelse return;
        g.setCrystalSeat(seat, area);
        g.pos = seat;
        g.face = r.face_to;
    }

    fn renew(g: *Game, area: *arena.Arena) void {
        const r = &g.resting.?;
        r.renewed = true;
        g.replenish();
        g.traveler.ailments = .{};
        resetEncounterObstacles(area);
        g.repairCrystalSeat(area);
        g.returnFoes(area);
    }

    fn returnFoes(g: *Game, area: *arena.Arena) void {
        g.gas = @splat(.{});
        g.hazards = .{};
        var i = g.items.len;
        while (i > 0) {
            i -= 1;
            if (g.items.constSlice()[i].dropped) _ = g.items.swapRemove(i);
        }
        g.placeLiveFoes(area);
        g.seatBud(area);
    }

    fn advanceRest(g: *Game, input: Input, area: *arena.Arena) void {
        const r = &g.resting.?;
        r.age += tick;
        if (r.rising) |began| {
            if (r.age - began >= rest_model.leave_time) g.resting = null;
            return;
        }
        const settle = calc.ease(r.age, 0, sit_time * rest_model.settle_share);
        g.pos = rl.math.vector3Lerp(r.from, r.seat, settle);
        g.face = calc.directionOrFacing(rl.math.vector3Lerp(r.face_from, r.face_to, settle), r.face_to);
        if (!r.listening()) return;
        if (!r.renewed) g.renew(area);
        if (input.interact or input.moving() or input.requestedAction() != .idle or g.offHandAttack(input) != null) r.rising = r.age;
    }

    fn kindleCrystals(g: *Game) void {
        const lit: ?usize = if (g.resting) |r| (if (r.rising == null) r.crystal else null) else null;
        for (g.crystals.slice(), 0..) |*c, i| {
            c.glow = calc.approach(c.glow, if (lit == i) 1 else 0, tick / rest_model.dim_time, tick / rest_model.kindle_time);
        }
    }

    pub fn rise(g: *Game, area: *arena.Arena) void {
        resetEncounterObstacles(area);
        const initial = Respawn.start(area);
        const spot = (if (g.respawn) |saved| saved.clear(area) else null) orelse
            initial.clear(area) orelse Respawn{ .pos = area.nearestGround(initial.pos) orelse return, .face = initial.face };
        const loadout = g.configuredLoadout();
        resetFields(g, persists_death);
        resetFields(&g.traveler, traveler_persists_death);
        g.standAt(spot.pos, spot.face, !area.fitsAt(spot.pos, arena.actor_radius));
        g.refillResources();
        g.refillFlasks();
        g.traveler.loadout = loadout;
        g.snapHeldItems();
        for (g.crystals.slice()) |*c| c.glow = 0;
        g.returnFoes(area);
    }

    pub fn standAt(g: *Game, pos: V, face: V, compact_body: bool) void {
        g.pos = pos;
        g.face = face;
        g.script.resetLocationTracking();
        g.vision.climbing = false;
        g.compact_body = compact_body;
    }

    pub fn localBud(g: *const Game) ?crystalline_bud.Bud {
        const bud = g.traveler.bud orelse return null;
        return if (!bud.waiting and bud.isOn(g.map_name)) bud else null;
    }

    pub fn seatBud(g: *Game, area: *const arena.Arena) void {
        const bud = if (g.traveler.bud) |*b| b else return;
        if (!bud.isOn(g.map_name)) return;
        const spot = crystalline_bud.seat(area, &g.foes, bud.pos);
        if (bud.waiting or spot == null) bud.born = g.time;
        bud.waiting = spot == null;
        if (spot) |pos| bud.pos = pos;
    }

    const persists_death = [_]FieldOf(Game){ .traveler, .items, .chests, .crystals, .caves, .respawn, .map_name, .fading_bud, .drop_luck, .birds, .rats, .schools, .pending_birds, .pending_rats, .pending_schools, .luck, .vision, .time, .weather, .local_weather, .fx, .script };
    const traveler_persists_death = [_]FieldOf(Traveler){ .bud, .loot_notices, .tips, .arrows, .loadout, .gear_access, .lantern, .selected_flask, .passives, .memorized, .stats, .flask_life, .last_stand_spent };

    fn FieldOf(comptime T: type) type {
        @setEvalBranchQuota(10_000);
        return std.meta.FieldEnum(T);
    }

    fn resetFields(target: anytype, comptime kept: anytype) void {
        const Field = FieldOf(@TypeOf(target.*));
        inline for (std.meta.fields(@TypeOf(target.*))) |field| {
            if (comptime std.mem.indexOfScalar(Field, &kept, @field(Field, field.name)) != null) continue;
            @field(target, field.name) = field.defaultValue().?;
        }
    }

    fn acquire(g: *Game, loot: Loot) void {
        for (Loot.items) |item| {
            const count = loot.count(item);
            if (count == 0) continue;
            const fragments_before = g.traveler.fragments;
            const gained = switch (item) {
                .cracked_fragment => fragments: {
                    g.traveler.fragments +|= @as(u16, count) * cracked_fragment_value;
                    break :fragments if (g.traveler.fragments > fragments_before) count else 0;
                },
                .arrows => arrows: {
                    const before = g.traveler.arrows;
                    g.traveler.arrows +|= count;
                    break :arrows g.traveler.arrows - before;
                },
                inline else => |gear| gain: {
                    const equipment = comptime gear.equipment().?;
                    g.traveler.gear_access = g.traveler.gear_access.unlock(equipment);
                    if (@hasField(Tips, @tagName(gear)) and !g.traveler.loot_notices.seen.contains(gear)) {
                        @field(g.traveler.tips, @tagName(gear)) = .{ .active = true };
                    }
                    break :gain count;
                },
            };
            if (gained != 0) g.traveler.loot_notices.gain(item, gained, g.traveler.fragments - fragments_before);
        }
    }

    pub fn collectChestLoot(g: *Game, i: usize) void {
        const c = &g.chests.slice()[i];
        if (c.opened == null or c.collected != null) return;
        c.collected = g.time;
        g.acquire(c.at.loot);
    }

    fn interact(g: *Game, area: *arena.Arena, map: ?*const world_file.World) void {
        switch (g.reachable(area) orelse return) {
            .crystalline_bud => {
                const bud = g.traveler.bud.?;
                g.traveler.fragments +|= bud.fragments;
                g.fading_bud = crystalline_bud.Fade.start(bud, g.time, true);
                g.traveler.bud = null;
            },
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
            .mimic => |i| g.foes[i].windUpMove(mimic.Move, .reveal),
            .crystal => |i| g.sit(i, area),
            .cave => |i| g.cave_request = i,
            .inspect_vines => g.think(&script.vines_thought),
            .gate => |i| area.openGate(i),
            .fog_door => |pass| {
                g.crossing = .{ .gate = pass.gate, .from = g.pos, .to = pass.to };
                g.face = calc.dirXZ(g.pos, pass.to);
                g.halt();
            },
            .ladder => |climb| {
                g.climb = climb;
                g.halt();
                const ladder = area.groundMap().ladders.constSlice()[climb.ladder];
                g.face = v(ladder.dx, 0, ladder.dz);
            },
            .inspect_gate => g.think(&script.gate_thought),
            .drop_ladder => |i| {
                const ladder = area.groundMap().ladders.constSlice()[i];
                g.velocity = zero;
                g.face = v(-ladder.dx, 0, -ladder.dz);
                area.dropLadder(i);
            },
            .bridge => |i| {
                const gear = g.attackGear();
                const kind = (gear.item.attack() orelse return g.think(&script.bridge_thought)).kind;
                g.queue.clear();
                g.velocity = zero;
                g.face = faceToward(g.pos, area.bridges()[i].root, g.face);
                if (kind == .melee) g.beginAction(.heavy, gear.item, gear.left, null) else g.beginAction(.heavy, .sword, false, null);
                g.current.bridge_chop = i;
            },
        }
    }

    pub fn update(g: *Game, input: Input, area: *arena.Arena) void {
        area.startPursuits();
        g.advanceTick(input, area);
    }

    pub fn advanceNotices(g: *Game, dt: f32) void {
        g.script.advanceTitle(dt);
        g.traveler.loot_notices.advance(dt);
    }

    pub fn bodyRadius(g: *const Game) f32 {
        return if (g.compact_body or g.current.action == .roll) roll_radius else arena.actor_radius;
    }

    fn bodiesBeside(g: *const Game, at: V, to: V, radius: f32) BodyContacts {
        return .{ .foes = &g.foes, .at = at, .to = to, .radius = radius };
    }

    fn slipsThroughFoes(g: *const Game) bool {
        return g.current.action == .roll and g.traveler.passives.hasCapstone(.slipstream);
    }

    fn moveHero(g: *const Game, from: V, target: V, area: *arena.Arena) V {
        var next = g.moveAmongFoes(from, target, area);
        var blockers = Blockers{ .mode = .hard };
        for (&g.foes) |*f| {
            if (!f.tune().anchored) continue;
            if (f.hp == 0) {
                const age = f.slain orelse continue;
                if (f.kind == .mother_lantern and age >= mother_lantern.settle_time) continue;
            }
            blockers.keepClear(f, &next, g.bodyRadius(), false, area, g);
        }
        return next;
    }

    fn moveAmongFoes(g: *const Game, from: V, target: V, area: *arena.Arena) V {
        const radius = g.bodyRadius();
        if (radius == arena.actor_radius) return area.move(from, target);
        const next = area.moveWithRadius(from, target, radius);
        if (g.slipsThroughFoes()) return next;
        const delta = next.subtract(from);
        const step_sq = calc.dotXZ(delta, delta);
        if (step_sq == 0) return next;
        var stop: f32 = 1;
        var bodies = g.bodiesBeside(from, next, radius);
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
        if (!g.compact_body or g.current.action == .roll or g.state == .dead or g.resting != null) return;
        const candidate = area.move(g.pos, g.pos);
        if (!area.fitsAt(candidate, arena.actor_radius)) return;
        var bodies = g.bodiesBeside(candidate, candidate, arena.actor_radius);
        while (bodies.next()) |body| {
            if (calc.distSquaredXZ(candidate, body.pos) < body.reach * body.reach) return;
        }
        g.pos = candidate;
        g.compact_body = false;
    }

    // Catch-up ticks share one pursuit budget per frame.
    pub fn advanceTick(g: *Game, input: Input, area: *arena.Arena) void {
        g.advanceScriptedTick(input, area, null, false);
    }

    const Step = struct {
        before: V,
        heading: V,
        walking: bool = false,
        sprinted: bool = false,
        lock: ?struct { index: usize, hero: V, foe: V } = null,
    };

    pub fn advanceScriptedTick(g: *Game, input: Input, area: *arena.Arena, map: ?*const world_file.World, held: bool) void {
        g.recordAttackRoot();
        var step = Step{ .before = g.pos, .heading = g.face };
        defer {
            g.updateHeldItems();
            g.finishMotion(&step, area);
            g.camera_lift.follow(g.pos.y - step.before.y, tick);
            g.finishLock(&step, area);
            g.vision.climbing = g.climb != null;
        }
        if (g.climb != null) g.velocity = zero;
        g.time += tick;
        const landings = g.advanceSurroundings(area);
        g.fadeReactions(held);
        if (g.canSwapEquipment()) if (g.pending_loadout) |loadout| g.editLoadout(loadout);
        g.landImpacts(landings, area);
        g.feel.expireFeedback();
        if (g.crossing == null) drift(&g.pos, &g.velocity, 10, area, g);
        g.settleFoes(area);
        countDown(&g.fog_grace);
        if (g.crossing) |*pass| {
            pass.age += tick;
            const duration = distXZ(pass.from, pass.to) / 2.65;
            g.pos = rl.math.vector3Lerp(pass.from, pass.to, calc.ease(pass.age, 0, duration));
            step.walking = true;
            g.advanceAilments();
            g.advanceGas(area);
            g.advanceProjectiles(step.before, area, true);
            g.advanceFoes(area);
            if (pass.age >= duration) {
                const mist = area.gates()[pass.gate].fog.?.mist;
                if (mist.boss) |boss| area.sealDoors(boss);
                g.crossing = null;
                g.fog_grace = 0.35;
            }
            return;
        }

        g.kindleCrystals();
        if (!g.advanceUpright(input, &step, area)) return;
        if (!g.sufferAilments(area)) return;
        if (g.current.grabbed_by != null) {
            if (g.grabber() != null) {
                g.advanceProjectiles(step.before, area, true);
                if (g.state == .playing) g.advanceFoes(area);
                if (g.current.grabbed_by != null and g.grabber() == null) g.endAction();
                return;
            }
            g.endAction();
        }
        var free_input = g.struggle(input);
        if (g.traveler.ailments.confused.active()) free_input.reverseMovement();
        if (!g.advanceInteraction(free_input, area, map)) return;
        if (g.holdsCharge() and (free_input.roll or (free_input.run and free_input.moving()))) {
            g.endAction();
            g.queue.clear();
        }
        const intent = g.readIntent(free_input, &step, area);
        g.braceForSprint(free_input);
        const action_input = g.actOn(free_input, intent, &step, area);
        g.recover(intent.request, step.sprinted);
        g.advanceAction(action_input, &step.walking, area);
        if (g.state != .playing) return;
        g.advanceProjectiles(step.before, area, true);
        if (g.state != .playing) return;
        g.advanceFoes(area);
    }

    fn recordAttackRoot(g: *Game) void {
        if (g.current.action.strike() == null) return;
        if (g.current.roots) |*roots| {
            std.mem.copyBackwards(V, roots[1..], roots[0 .. roots.len - 1]);
            roots[0] = g.pos;
        }
    }

    fn finishMotion(g: *Game, step: *const Step, area: *arena.Arena) void {
        if (g.climb == null and g.crossing == null) {
            area.settle(&g.pos, &g.fall, tick);
            g.restoreBody(area);
        }
        const gait_before = g.motion.gait;
        const roll_arch = if (g.current.action == .roll) calc.arch(g.actionProgress()) else 0;
        g.motion.step(v(g.pos.x - step.before.x, 0, g.pos.z - step.before.z), g.face, step.heading, step.walking, g.guard, roll_arch, g.time, tick);
        if (g.climb == null and g.state == .playing and g.resting == null) {
            if (g.motion.footfall(gait_before) != null) area.bridgeFootfall(g.pos);
            g.heroWade(step.before, gait_before, area);
        }
    }

    fn finishLock(g: *Game, step: *const Step, area: *arena.Arena) void {
        const unchanged = if (step.lock) |lock|
            g.state == .playing and g.target == lock.index and targeting.eligible(&g.foes[lock.index]) and
                std.meta.eql(lock.hero, g.pos) and std.meta.eql(lock.foe, g.foes[lock.index].pos)
        else
            false;
        if (!unchanged) g.refreshTarget(area);
        g.motion.trackElevation(g.lockElevation(), tick);
    }

    const Landings = struct {
        bridges: std.StaticBitSet(arena.max_bridges),
        boulders: std.StaticBitSet(arena.max_props),
    };

    fn boulderOccupants(g: *const Game, area: *const arena.Arena, mending: bool) arena.Arena.Occupants {
        var occupied_ladders = arena.OccupiedLadders.initEmpty();
        if (area.groundMap().ladders.len != 0 and (mending or area.hasPendingBoulders())) {
            if (g.climb) |climb| occupied_ladders.set(climb.ladder);
            for (&g.foes) |*foe| if (foe.climb) |climb| {
                occupied_ladders.set(climb.ladder);
            };
        }
        const leaving_ledge = mending and g.pos.y - area.walkingHeight(g.pos) > terrain.stride_reach;
        return .{
            .hero = if (g.state == .playing) g.pos else null,
            .ladders = occupied_ladders,
            .defer_mending = g.crossing != null or g.fall != 0 or leaving_ledge,
        };
    }

    fn advanceSurroundings(g: *Game, area: *arena.Arena) Landings {
        area.advanceGates(tick);
        _ = area.advanceLadders(tick);
        const bridge_landings = area.advanceBridges(tick);
        const before_boulders = area.version();
        const boulder_landings = area.advanceBouldersWithClimbers(g.boulderOccupants(area, false), tick);
        if (g.traveler.bud) |*bud| {
            const retry = bud.waiting and g.time - bud.born >= crystalline_bud.grow_time;
            if (retry or area.version() != before_boulders or bridge_landings.count() != 0) g.seatBud(area);
        }
        var remaining = g.items.len;
        while (remaining > 0) {
            remaining -= 1;
            const pickup = g.items.constSlice()[remaining];
            if (pickup.dropped and pickup.collected != null and pickup.opacity(g.time) == 0) _ = g.items.swapRemove(remaining);
        }
        g.weather.advance(tick, g.pos);
        g.local_weather.advance(tick, g.pos, g.weather, area.weatherAt(g.pos, g.local_weather.night));
        for (g.birds.slice()) |*bird| bird.update(g.pos, tick, area);
        for (g.rats.slice()) |*rat| rat.update(g.pos, tick, area);
        for (g.schools.slice()) |*school| school.update(area.groundMap());
        g.stirMurk(area);
        g.fx.update(tick, area);
        return .{ .bridges = bridge_landings, .boulders = boulder_landings };
    }

    fn fadeReactions(g: *Game, held: bool) void {
        g.feel.fade();
        g.traveler.poise.advance();
        countDown(&g.traveler.last_stand_grace);
        if (!held) sim_time.countDownBy(&g.startled, 3);
        if (g.cave_frame) |*frame| {
            frame.weight = calc.approach(frame.weight, if (held) 1 else 0, 2.5 * tick, 3.5 * tick);
            if (frame.weight == 0) g.cave_frame = null;
        }
    }

    fn landImpacts(g: *Game, landings: Landings, area: *arena.Arena) void {
        var landed = landings.bridges.iterator(.{});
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
        var boulders_landed = landings.boulders.iterator(.{});
        while (boulders_landed.next()) |i| {
            const boulder = &area.dropBoulders()[i];
            const at = boulder.impactPoint();
            if (boulder.roll != null) {
                g.fx.burstScaled(.landing_dust, at, zero, 19, 1.4, 1.4);
                g.fx.burst(.stone_chip, at, zero, 12, 1.55);
                g.fx.burst(.cave_smoke, at, zero, 12, 0.95);
                g.groundImpact(.{ .at = at, .strength = 2.7, .duration = 0.48 });
            } else {
                g.fx.burst(.landing_dust, at, zero, 14, 0.7);
                g.groundImpact(.{ .at = at, .strength = 0.82 });
            }
        }
    }

    fn settleFoes(g: *Game, area: *arena.Arena) void {
        for (&g.foes, &g.foe_trails) |*f, *trail| {
            if (f.hp == 0 and f.slain == null and f.flash == 0 and f.heal_motes == 0) {
                if (trail.len != 0) trail.len = 0;
                continue;
            }
            trail.record(f);
            if (f.hp > 0 and f.hatch > 0) {
                const before = 1 - f.sink();
                countDown(&f.hatch);
                g.shedHatching(f, before, 1 - f.sink());
                f.stride += tick * f.tune().cadence;
            }
            countDown(&f.flash);
            f.poise.advance();
            countDown(&f.shield_impact);
            if (f.tune().leaps and (f.hp == 0 or f.state.disrupted())) {
                const drop = if (f.hp > 0 and f.state == .stagger)
                    @max(6 * tick, f.hop_height * (tick / @max(tick, f.timer)))
                else
                    6 * tick;
                f.hop_height = @max(0, f.hop_height - drop);
                if (f.hp > 0) f.stride = 0;
            }
            countDown(&f.heal_motes);
            f.ageSwarmCut(tick);
            if (f.hp == 0) {
                const age = if (f.slain) |*seconds| seconds else continue;
                const previous_age = age.*;
                age.* += tick;
                if (f.family() == .slime and previous_age < slime_model.shudder_time) {
                    const spit_age = @min(age.*, slime_model.shudder_time);
                    if (@floor(spit_age / slime_model.spit_interval) > @floor(previous_age / slime_model.spit_interval)) g.spitGoo(f);
                }
                if (age.* >= f.corpseLife()) f.slain = null;
            }
            if (f.kind == .twinned_centipede) {
                f.ensureMotion(area);
                if (f.slain) |age| centipede_ai.writhe(f, age, area, &g.fx);
                f.centipede_motion.?.settle(f, area);
                continue;
            }
            if (f.tune().anchored) {
                f.velocity = zero;
                if (f.hp == 0) if (f.lantern_motion) |*m| m.follow(f);
                continue;
            }
            if (f.diving()) continue;
            drift(&f.pos, &f.velocity, 8, area, null);
            if (!f.tune().sac and f.climb == null) area.settle(&f.pos, &f.fall, tick);
        }
    }

    // False ends the tick.
    fn advanceUpright(g: *Game, input: Input, step: *Step, area: *arena.Arena) bool {
        if (g.state == .dead) {
            g.advanceProjectiles(step.before, area, false);
            g.death_age = @min(fall_time + death_hold, g.death_age + tick);
            return false;
        }
        if (g.resting != null) {
            g.advanceProjectiles(step.before, area, false);
            g.advanceRest(input, area);
            return false;
        }
        if (g.traveler.tips.damage.delay_ticks) |delay| {
            g.traveler.tips.damage.delay_ticks = delay -| 1;
            if (delay <= 1 and g.current.action != .stagger) {
                g.traveler.tips.damage.delay_ticks = null;
                g.traveler.tips.damage.seen = true;
                g.traveler.tips.damage.active = true;
                return false;
            }
        }
        return true;
    }

    fn advanceAilments(g: *Game) void {
        g.traveler.ailments.decayBuildup();
        _ = g.traveler.ailments.blinded.advance();
        _ = g.traveler.ailments.confused.advance();
        const fire = &g.traveler.ailments.burning;
        if (fire.active()) g.loseHealth(fire.advance());
        g.sufferPoison();
        g.sufferBleeding();
    }

    fn sufferAilments(g: *Game, area: *arena.Arena) bool {
        g.advanceAilments();
        if (g.grabber() == null) if (area.wadingAt(g.pos)) |water| {
            switch (water.kind) {
                .clear => {},
                .murkwater => g.addPoison(environmental_poison, ailment_model.murkwater_buildup_per_second * tick),
                .lava => if (!g.protected()) {
                    g.ignite(ailment_model.lava_buildup_per_second * tick);
                    g.loseHealth(g.lava_damage.drain(ailment_model.lava_damage_per_second));
                },
            }
        };
        if (g.traveler.hp == 0) {
            g.die(area);
            return false;
        }
        g.advanceGas(area);
        return g.state == .playing;
    }

    fn struggle(g: *Game, input: Input) Input {
        if (!g.hazards.rooted()) return input;
        g.velocity = zero;
        if (input.requestedAction() != .idle or input.guard_pressed or input.interact or input.drink_flask) {
            g.hazards.struggle();
            g.jolt(.{ .shake = 0.05, .low = 0.2, .high = 0.3 });
        }
        return .{
            .aim = input.facingDirection(),
            .guard = input.guard,
            .heavy_held = input.heavy_held,
            .toggle_lock = input.toggle_lock,
            .switch_part = input.switch_part,
            .cycle_target = input.cycle_target,
            .flick_target = input.flick_target,
            .cycle_flask = input.cycle_flask,
        };
    }

    fn advanceInteraction(g: *Game, input: Input, area: *arena.Arena, map: ?*const world_file.World) bool {
        if (input.interact and g.climb == null) {
            g.interact(area, map);
            if (g.climb != null or g.crossing != null) return false;
        }
        return g.resting == null and g.cave_request == null and !g.script.engaged();
    }

    const Intent = struct { request: Action, aim: V, locked_aim: ?V };

    fn readIntent(g: *Game, input: Input, step: *Step, area: *arena.Arena) Intent {
        if (input.cycle_flask) g.traveler.selected_flask = calc.cycle(Flask, g.traveler.selected_flask, true);
        g.shedSpores();
        countDown(&g.traveler.rest);
        const released_queue = g.ageQueue(input);
        countDown(&g.current.chain);
        g.refreshTarget(area);
        if (g.target) |i| step.lock = .{ .index = i, .hero = g.pos, .foe = g.foes[i].pos };
        if (input.toggle_lock) {
            g.setTarget(if (g.target == null) g.sight().nearestTarget(area) else null);
        } else if (g.target) |i| {
            if (input.switch_part and g.foes[i].lantern_motion != null) g.target_tail = !g.target_tail;
            if (input.cycle_target != 0) {
                g.setTarget(g.sight().switchTarget(i, input.cycle_target > 0, area));
            } else if (input.flick_target) |direction| {
                g.setTarget(g.sight().flickTarget(i, direction, area));
            }
        }
        const locked_aim = g.lockedFacing(g.face);
        if ((input.swap_weapon or input.swap_left) and g.canSwapEquipment()) {
            var loadout = g.traveler.loadout;
            if (input.swap_weapon) loadout.cycle(.right);
            if (input.swap_left) loadout.cycle(.left);
            if (!std.meta.eql(loadout, g.traveler.loadout)) g.editLoadout(loadout);
        }
        return .{ .request = g.queueRequest(input, locked_aim, released_queue), .aim = locked_aim orelse input.facingDirection(), .locked_aim = locked_aim };
    }

    fn ageQueue(g: *Game, input: Input) ?Charge.Source {
        countDown(&g.queue.time);
        if (g.queue.time == 0 and g.queue.action != .idle) g.queue.clear();
        if (g.queue.charge) |*charge| if (charge.phase == .drawing and charge.released(input)) {
            charge.phase = .committed;
            if (charge.releaseAim(input)) |aim| g.queue.direction = calc.directionOrFacing(aim, g.queue.direction);
            return charge.source;
        };
        return null;
    }

    fn queueRequest(g: *Game, input: Input, locked_aim: ?V, released_queue: ?Charge.Source) Action {
        var request = input.requestedAction();
        var charge_source: ?Charge.Source = if (request == .heavy) .heavy else null;
        var gear = g.attackGear();
        if (request == .parry) {
            if (g.traveler.loadout.leftHeavy()) |weapon_item| {
                gear = .{ .item = weapon_item, .left = true };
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
        if (request == .swing or request == .heavy) {
            const attack = gear.item.attack() orelse return .idle;
            request = Action.forAttack(attack, request == .heavy);
        }
        if (request == .idle or (request == .parry and g.climb != null)) return request;
        g.queue.action = request;
        g.queue.charge = if (request == .charged_shot or request == .cast)
            (if (charge_source) |source| .{ .source = source } else null)
        else
            null;
        g.queue.weapon = gear.item;
        g.queue.left = gear.left;
        g.queue.warned = false;
        g.queue.time = if (request == .swing and g.current.action == .swing) g.current.timer + hero_action.queue_window else hero_action.queue_window;
        var free_direction = if (input.combat_press) |press| press.direction else input.combatDirection();
        if (g.queue.charge) |*charge| {
            const current_owns_release = if (g.current.charge) |current| current.source == charge.source and current.phase != .committed else false;
            const release_aim = if (current_owns_release or released_queue == charge.source) null else charge.releaseAim(input);
            if (!charge.held(input) or (charge.source == .off_hand and release_aim != null)) {
                charge.phase = .committed;
                if (release_aim) |aim| free_direction = calc.directionOrFacing(aim, free_direction);
            }
        }
        const directional_roll = if (input.combat_press) |press| press.moving_roll else input.movingRoll();
        g.queue.direction = if (directional_roll) free_direction else locked_aim orelse free_direction;
        return request;
    }

    fn braceForSprint(g: *Game, input: Input) void {
        g.guard = g.canGuard() and g.climb == null and g.current.action == .idle and input.guardActive();
        if (g.traveler.stamina <= 0) g.traveler.sprint_exhausted = true;
        if (g.traveler.stamina >= hero_action.sprint_recovery) g.traveler.sprint_exhausted = false;
        const denied_run = g.current.action == .idle and input.run and !g.guard and g.traveler.sprint_exhausted and input.moving();
        if (denied_run and !g.sprint_denied) {
            g.traveler.rest = 0;
            g.warnStamina();
        }
        g.sprint_denied = denied_run;
    }

    fn actOn(g: *Game, input: Input, intent: Intent, step: *Step, area: *arena.Arena) Input {
        var action_input = input;
        if (g.climb) |*c| {
            if (input.move.z != 0) {
                c.up = input.move.z < 0;
                if (area.climbStep(c, &g.pos, &g.face, tick)) g.climb = null;
            }
            return action_input;
        }
        if (g.current.action != .idle and g.current.action != .drink) return action_input;
        g.face = calc.directionOrFacing(intent.aim, g.face);
        g.refuseUnpaidQueue();
        if (g.queue.action != .idle and g.traveler.stamina >= g.cost(g.queue.action, g.queue.weapon)) {
            const attack_direction = if (g.queue.action == .roll) g.queue.direction else intent.locked_aim orelse g.queue.direction;
            g.face = calc.directionOrFacing(attack_direction, g.face);
            g.startWith(g.queue.action, g.queue.weapon, g.queue.left, g.queue.charge);
            action_input.heavy_release_aim = null;
            action_input.guard_release_aim = null;
            g.queue.clear();
        } else if (g.current.action == .idle and !(input.drink_flask and g.beginDrink())) {
            g.walk(input, step, area);
        }
        return action_input;
    }

    fn refuseUnpaidQueue(g: *Game) void {
        if (g.queue.action.shot() != null and g.traveler.arrows == 0) {
            g.refuse(&g.feel.dry_bow, refused_kick);
            g.queue.clear();
        }
        const bolts_full = g.traveler.memorized == .firebolt and g.firebolts.len == g.firebolts.capacity();
        if (g.queue.action == .cast and (g.traveler.memorized == null or g.traveler.mana < g.castManaCost(castsCharged(g.queue.charge)) or bolts_full)) {
            g.refuse(&g.feel.mana_flash, refused_kick);
            g.queue.clear();
        }
        if (g.queue.action != .idle and g.traveler.stamina < g.cost(g.queue.action, g.queue.weapon) and !g.queue.warned) {
            g.traveler.rest = 0;
            g.warnStamina();
            g.queue.warned = true;
        }
    }

    fn walk(g: *Game, input: Input, step: *Step, area: *arena.Arena) void {
        const movement = g.traveler.stats.factor(.move_speed);
        const velocity = input.moveVelocity(g.guard, !g.traveler.sprint_exhausted).scale(movement);
        const next = g.moveHero(g.pos, offset(g.pos, velocity, tick), area);
        if (input.run and !g.guard and !g.traveler.sprint_exhausted) {
            const distance = distXZ(g.pos, next);
            if (distance > arena.touch_eps) {
                const per_distance = (hero_action.run_cost / hero_motion.sprint_speed) * g.traveler.stats.factor(.sprint_cost) / movement;
                const windrunner = g.traveler.passives.hasCapstone(.windrunner);
                const cost_scale: f32 = if (windrunner) windrunner_cost_scale else 1;
                g.traveler.stamina = @max(0, g.traveler.stamina - distance * per_distance * cost_scale);
                step.sprinted = true;
                g.traveler.rest = if (windrunner) 0 else sprint_rest;
            }
        }
        g.pos = next;
        step.walking = input.moving();
    }

    fn recover(g: *Game, request: Action, sprinted: bool) void {
        if (g.traveler.rest == 0 and !sprinted) {
            const slowed = g.guard and !g.traveler.passives.hasCapstone(.bastion);
            g.traveler.stamina = @min(g.traveler.stats.maxStamina(), g.traveler.stamina + g.traveler.stats.staminaRegen(slowed) * tick);
        }
        if ((g.current.action != .cast and request != .cast) or g.traveler.passives.hasCapstone(.wellspring)) {
            g.traveler.mana = @min(g.traveler.stats.maxMana(), g.traveler.mana + g.traveler.stats.manaRegen() * tick);
        }
        g.regenerateLife();
    }

    fn advanceFoes(g: *Game, area: *arena.Arena) void {
        var enemy_close = false;
        var peers = foe_ai.Peers{ .slots = &g.foes };
        var blockers = Blockers{ .mode = .solid };
        var i: usize = 0;
        while (i < (peers.live_end orelse g.foes.len)) : (i += 1) {
            const f = &g.foes[i];
            if (f.hp == 0) continue;
            const from = f.pos;
            const stride = f.stride;
            const was_burrowing = f.burrowing();
            g.stepFoe(f, area, &peers);
            if (g.state != .playing) return;
            if (f.hp == 0) continue;
            if (was_burrowing or f.burrowing() or f.diving()) f.splash_distance = 0 else g.wadeSplash(&f.splash_distance, from, f.pos, area);
            g.paceFoe(f, from, stride, area);
            g.spaceFoe(i, area, &blockers);
            enemy_close = enemy_close or (!g.traveler.tips.dodge.seen and g.threatens(f, area));
        }
        if (enemy_close) g.traveler.tips.dodge = .{ .seen = true, .active = true };
    }

    fn wander(f: *Foe, area: *arena.Arena, peers: *foe_ai.Peers) void {
        const next = foe_ai.wanderStep(f, area) orelse return;
        if (!peers.wanderClear(f, next)) return;
        if (f.kind == .skeleton_warrior) {
            const speed = f.tune().speed * foe_ai.Wander.speed_scale;
            f.stride += std.math.tau * distXZ(f.pos, next) / hero_motion.forwardCycle(speed);
        } else f.stride += f.tune().cadence * foe_ai.Wander.speed_scale * tick;
        f.pos = next;
    }

    fn paceFoe(g: *Game, f: *Foe, from: V, stride: f32, area: *arena.Arena) void {
        const striding = if (f.kind == .twinned_centipede)
            f.stride != stride
        else
            (f.state == .idle or f.state == .chase or f.state == .returning or (f.state == .dash and f.kind == .golem)) and distXZ(from, f.pos) > 0;
        const rate = f.tune().pace_rate;
        f.pace = calc.fadeToward(f.pace, striding, rate * tick);
        if (f.kind != .spine_spitter) return;
        if (f.fall != 0) {
            f.mucus_tail = null;
        } else if (striding and f.dripDue(distXZ(from, f.pos))) {
            const trail = offset(f.pos, f.face, -spitter.trail_offset);
            f.mucus_tail = if (sameLevel(f.pos, area.grounded(trail))) g.fx.mucus(f.mucus_tail, trail, f.face, spitter.scale, f.tune().fluid, g.time, area) else null;
            f.drip_distance = spitter.trail_spacing;
        }
    }

    fn jointedBody(f: *const Foe) bool {
        return f.centipede_motion != null or f.tune().anchored;
    }

    fn spaceFoe(g: *Game, i: usize, area: *arena.Arena, blockers: *Blockers) void {
        const f = &g.foes[i];
        const holding = g.grabber();
        if (holding == f) return;
        if (foe_ai.skipsSpacing(f)) return;
        const rule = f.tune();
        const girth = f.girth();
        const jointed = jointedBody(f);
        for (g.foes[0..i]) |*other| {
            if (other.hp == 0 or holding == other) continue;
            const other_jointed = jointedBody(other);
            if (jointed and other_jointed) continue;
            const spacing = foeSpacing(girth, other.girth());
            if (!jointed and !other_jointed and
                (@abs(f.pos.x - other.pos.x) >= spacing or @abs(f.pos.z - other.pos.z) >= spacing)) continue;
            if (foe_ai.skipsSpacing(other)) continue;
            const their_rule = other.tune();
            if (jointed) {
                if (canDisplace(other)) blockers.keepClear(f, &other.pos, spacing - rule.girth, their_rule.sac, area, null);
            } else if (other_jointed) {
                if (canDisplace(f)) blockers.keepClear(other, &f.pos, spacing - their_rule.girth, rule.sac, area, null);
            } else {
                const share = separationShare(canDisplace(f), canDisplace(other), 0.5) orelse continue;
                separate(&f.pos, &other.pos, spacing, share, rule.sac, their_rule.sac, area, null);
            }
        }
        if (holding != null or g.crossing != null or (g.slipsThroughFoes() and !f.disguised())) return;
        if (jointed) {
            if (g.climb == null) blockers.keepClear(f, &g.pos, g.bodyRadius(), false, area, g);
        } else if (separationShare(canDisplace(f), g.climb == null, 0.78)) |share| {
            const spacing = g.bodyRadius() + girth;
            const gap = if (f.landing()) @min(spacing, distXZ(f.pos, g.pos) + 7 * tick) else spacing;
            separate(&f.pos, &g.pos, gap, share, rule.sac, false, area, g);
        }
    }

    fn threatens(g: *const Game, f: *const Foe, area: *arena.Arena) bool {
        if (f.kind == .mimic and f.state == .windup and f.using(mimic.Move, .reveal)) return false;
        return !f.buried() and (f.state == .chase or f.state == .crouch or f.state == .dash or f.state == .windup) and
            combat.radialReach(f.pos, g.pos, dodge_tip_range, area);
    }

    fn cost(g: *const Game, action: Action, item: Weapon) f32 {
        if (action.weight(item)) |w| return w.cost;
        return switch (action) {
            .roll => hero_action.roll_cost * g.traveler.stats.factor(.dodge_cost),
            .cast => hero_action.cast_stamina,
            .idle, .swing, .heavy, .quick_shot, .charged_shot, .parry, .drink, .stagger => 0,
        };
    }

    pub fn castManaCost(g: *const Game, charged: bool) f32 {
        const spell = g.traveler.memorized orelse return 0;
        return hero_action.spellTuning(spell, charged).mana * g.traveler.stats.factor(.mana_cost);
    }

    fn castsCharged(charge: ?Charge) bool {
        return if (charge) |c| c.source == .heavy else false;
    }

    // Tap and hold share a button, so defer the charge cost until held.
    fn payOffHandCharge(g: *Game) bool {
        const charge = g.current.charge orelse return false;
        if (charge.source != .off_hand or charge.phase != .held) return false;
        const extra = g.castManaCost(true) - g.castManaCost(false);
        if (g.traveler.mana < extra) {
            g.refuse(&g.feel.mana_flash, refused_kick);
            return false;
        }
        g.traveler.mana -= extra;
        return true;
    }

    fn regenerateLife(g: *Game) void {
        const max = g.traveler.stats.maxHp();
        if (g.traveler.hp >= max) return g.clearLifeRecovery();
        g.traveler.life_recovery += g.traveler.stats.modifier(.life_regen) * tick;
        g.traveler.life_recovery += evergreen_share * @as(f32, @floatFromInt(g.traveler.evergreen.active_damage)) / EvergreenRecovery.duration;
        g.traveler.evergreen.advance();
        const healed: u16 = @intFromFloat(@min(g.traveler.life_recovery, @as(f32, @floatFromInt(max - g.traveler.hp))));
        g.traveler.hp += healed;
        if (g.traveler.hp == max) return g.clearLifeRecovery();
        g.traveler.life_recovery -= @floatFromInt(healed);
    }

    fn clearLifeRecovery(g: *Game) void {
        g.traveler.tips.damage.delay_ticks = null;
        g.traveler.life_recovery = 0;
        if (g.traveler.evergreen.active_damage != 0) g.traveler.evergreen = .{};
    }

    pub fn start(g: *Game, action: Action) void {
        const gear = g.attackGear();
        g.startWith(action, gear.item, gear.left, if (action == .charged_shot) .{ .source = .heavy, .phase = .committed } else null);
    }

    fn startWith(g: *Game, action: Action, item: Weapon, left: bool, charge: ?Charge) void {
        g.beginAction(action, item, left, charge);
        g.traveler.stamina -= g.cost(action, item);
        if (action == .cast) g.traveler.mana -= g.castManaCost(castsCharged(charge));
        g.traveler.rest = g.current.duration + action_recovery_delay;
        if (action == .roll) {
            g.compact_body = true;
            g.current.roll_heading = g.face;
            g.fx.burst(.dust, g.pos, offset(zero, g.face, -1), 8, 0.55);
        }
    }

    fn beginAction(g: *Game, action: Action, item: Weapon, left: bool, charge: ?Charge) void {
        const duration: f32 = if (action.weight(item)) |w| w.time else switch (action) {
            .roll => roll_time,
            .parry => hero_action.parry_duration,
            .stagger => stagger_time * g.traveler.stats.factor(.stagger_recovery),
            .drink => drink_time,
            .cast => hero_action.cast_time * g.traveler.stats.factor(.cast_time),
            .idle, .swing, .heavy, .quick_shot, .charged_shot => unreachable,
        };
        const next = CurrentAction{
            .action = action,
            .timer = duration,
            .duration = duration,
            .weapon = item,
            .left = left and (action.strike() != null or action == .cast),
            .charge = charge,
            .cut = if (action == .swing and g.current.chain > 0 and g.current.cut == .fore) .back else .fore,
            .roll_heading = g.current.roll_heading,
            .roots = if (action.strike() != null) @as([trail_ticks]V, @splat(g.pos)) else g.current.roots,
        };
        g.current = next;
        g.drinking = null;
        g.guard = false;
    }

    fn advanceAction(g: *Game, input: Input, walking: *bool, area: *arena.Arena) void {
        if (g.current.action == .idle) return;
        if (g.current.charge) |*charge| {
            const aim = if (charge.phase == .committed) zero else charge.releaseAim(input) orelse input.aim;
            if (charge.phase == .drawing and charge.released(input)) charge.phase = .committed;
            g.face = g.lockedFacing(g.face) orelse calc.directionOrFacing(aim, g.face);
            g.pos = g.moveHero(g.pos, offset(g.pos, input.velocityAt(hero_motion.guard_speed * g.traveler.stats.factor(.move_speed)), tick), area);
            walking.* = input.moving();
        }
        const before = g.actionProgress();
        countDown(&g.current.timer);
        const progress = g.actionProgress();
        switch (g.current.action) {
            .roll => {
                const exit = calc.ease(progress, 0.27, roll_exit_end);
                const stride = input.moveVelocity(g.canGuard() and input.guardActive(), !g.traveler.sprint_exhausted and g.traveler.stamina > 0).scale(g.traveler.stats.factor(.move_speed));
                const forward = rl.math.vector3Scale(g.current.roll_heading, 11.8);
                if (progress >= roll_turn_start) {
                    const desired = g.lockedFacing(g.current.roll_heading) orelse input.facingDirection();
                    const aim = calc.directionOrFacing(desired, g.current.roll_heading);
                    const turn = @abs(calc.angleXZ(g.current.roll_heading, aim)) * calc.ease(progress, roll_turn_start, 0.98);
                    g.face = turnToward(g.current.roll_heading, aim, turn);
                }
                const velocity = rl.math.vector3Lerp(forward, stride, exit);
                g.pos = g.moveHero(g.pos, offset(g.pos, velocity, tick), area);
                walking.* = progress >= hero_action.roll_recovery_start and input.moving();
            },
            .swing, .heavy => {
                const heavy = g.current.action == .heavy;
                const swing_arc: f32 = if (heavy) 0.42 else 0.02;
                const w = strikeWeight(g.current.weapon, g.current.action).?;
                const lunge_from = w.contact - 0.19;
                const lunge_to = w.contact + 0.11;
                const push = calc.ease(progress, lunge_from, lunge_to) - calc.ease(before, lunge_from, lunge_to);
                if (push > 0) g.pos = g.moveHero(g.pos, offset(g.pos, g.face, w.advance * push), area);
                const crossing = before < w.contact and progress >= w.contact;
                if (crossing) {
                    g.jolt(.{ .high = w.rumble });
                    if (g.current.bridge_chop orelse interaction.nearbyBridge(g.pos, g.face, area, swing_arc)) |i| {
                        area.fellBridge(i);
                        g.jolt(.{ .low = 0.45, .high = 0.55 });
                    }
                }
                const spear = g.current.weapon == .spear;
                const active = if (heavy and !spear) progress >= melee.heavy_active_start and before < melee.heavy_end else crossing;
                if (active and g.current.bridge_chop == null) {
                    const breath = g.motion.breathLift();
                    const blade = melee.CuttingEdge.forAttack(g.pos, g.face, g.current.weapon, progress, heavy, g.current.left, breath);
                    const reach = hero_action.strikeReach(g.current.weapon);
                    for (&g.foes, 0..) |*f, i| {
                        if (f.hp == 0 or g.current.struck.isSet(i)) continue;
                        if (blade) |edge| {
                            if (!f.contactsNear(edge.from, edge.to, melee.edge_slop)) continue;
                        } else if (!f.contactsNear(g.pos, g.pos, reach)) continue;
                        var bodies = f.meleeContacts();
                        var landed: ?Contact = null;
                        while (bodies.next()) |body| {
                            const hit = if (blade) |edge|
                                edge.touches(body.pos, body.radius, body.span, area)
                            else
                                body.withinBodyAt(g.pos.y) and
                                    torsoStrike(g.pos, g.face, body.pos, reach + body.radius - arena.actor_radius, swing_arc, area);
                            if (!hit) continue;
                            if (landed == null or (body.part == .weak and landed.?.part != .weak)) {
                                landed = body;
                                if (body.span == null) break;
                            }
                        }
                        if (landed) |body| g.strike(i, g.current.action, body, area);
                    }
                    g.cutVines(heavy, area);
                }
            },
            .quick_shot, .charged_shot, .cast => projectile: {
                const shot = g.current.action.shot();
                const contact = if (shot) |profile| profile.weight.contact else hero_action.cast_release;
                const held = if (g.current.charge) |charge| charge.phase == .held else false;
                if (before < contact or held) {
                    if (shot != null) {
                        g.face = g.lockedFacing(g.face) orelse g.face;
                        g.aimBow();
                    }
                    if (progress >= contact or held) {
                        if (g.current.charge) |*charge| {
                            if (charge.phase != .committed and !charge.released(input)) {
                                charge.phase = .held;
                                g.current.timer = g.current.duration * (1 - contact);
                                g.traveler.rest = @max(g.traveler.rest, g.current.timer + action_recovery_delay);
                                break :projectile;
                            }
                        }
                        const charged = castsCharged(g.current.charge) or (shot == null and g.payOffHandCharge());
                        g.current.charge = null;
                        if (shot) |w| g.fireArrow(w, area) else {
                            g.face = g.lockedFacing(g.face) orelse g.face;
                            g.castSpell(charged, area);
                        }
                    }
                }
            },
            .drink => if (g.current.timer == 0) {
                if (g.drinking) |flask| g.finishDrink(flask);
            },
            .idle, .stagger, .parry => {},
        }
        if (g.current.timer == 0) {
            if (g.current.action == .swing) g.current.chain = hero_action.chain_window;
            g.endAction();
        }
    }

    fn cutVines(g: *Game, heavy: bool, area: *arena.Arena) void {
        for (g.caves.slice(), 0..) |*c, i| {
            if (c.hp == 0 or g.current.struck_vines.isSet(i) or !interaction.caveFront(c.at, g.pos)) continue;
            const offset_x = std.math.clamp(c.at.across(g.pos), -c.at.half, c.at.half);
            const touch = c.at.target().add(calc.rightXZ(c.at.into).scale(offset_x));
            if (!torsoStrike(g.pos, g.face, touch, hero_action.strikeReach(g.current.weapon), if (heavy) 0.58 else 0.02, area)) continue;
            g.current.struck_vines.set(i);
            c.hp = if (heavy) 0 else c.hp - 1;
            c.hit = g.time;
            g.impact(if (heavy) .heavy_hit else .hit);
        }
    }

    fn strike(g: *Game, index: usize, action: Action, contact: Contact, area: *arena.Arena) void {
        const w = strikeWeight(g.current.weapon, action).?;
        const damage = g.traveler.stats.weaponDamage(g.current.weapon, w.damage);
        var hit = w.hit;
        hit.stun *= g.traveler.stats.factor(.stun);
        hit.knockback *= g.traveler.stats.factor(.knockback);
        g.current.struck.set(index);
        g.landWeaponHit(index, hit, damage, contact, calc.dirXZ(g.pos, g.foes[index].pos), if (action == .heavy) .heavy_hit else .hit, area);
    }

    pub fn landWeaponHit(g: *Game, index: usize, effect: HitEffect, damage: f64, contact: Contact, direction: V, landed: Feedback, area: *arena.Arena) void {
        const f = &g.foes[index];
        // One strike of an Arc can fell a foe the next was aimed at.
        if (f.hp == 0 or f.disguised()) return;
        const t = f.tune();
        if (t.sac) {
            g.defeat(f, area);
            g.impact(landed);
            return;
        }
        if (f.kind == .skeleton_warrior and warrior.block(f, direction, damage, g.time, area, &g.fx)) {
            if (f.shield_hp == 0) {
                g.jolt(guard_break_jolt);
            } else {
                g.impact(.block);
                g.jolt(.{ .low = 0.48, .high = 0.83 });
            }
            return;
        }
        const weakness = if (contact.part == .weak) f.weakness() else 1;
        const before = f.hp;
        f.wound(damage * weakness);
        if (f.hp > 0 and f.lantern_motion == null) {
            if (f.state == .idle or f.state == .returning) {
                f.restartPursuit(.chase);
                if (f.centipede_motion) |*c| {
                    if (c.resting_dive) c.surface();
                }
            } else if (f.return_left > 0) f.restartPursuit(f.state);
        }
        if (f.lantern_motion) |*m| m.flinch(weakness > 1);
        f.velocity = offset(f.velocity, direction, effect.knockback * t.knockback_scale);
        if (f.hp != 0) {
            g.dazeFoe(f, effect.stun);
            f.staggerFromHit(before - f.hp);
        }
        _ = g.resolveWound(index, direction, area);
        if (f.kind == .skeleton_warrior) {
            g.fx.burst(.stone_chip, f.pos, direction, 6, 0.7);
            g.impact(landed);
            return;
        }
        const spray: usize = @intFromFloat(@round(@as(f32, @floatFromInt(effect.spray)) * t.wound_scale));
        if (f.kind == .great_twinned_toad) {
            const out = calc.faceToward(f.pos, g.pos, direction.negate());
            const skin = offset(f.pos, out, f.girth() * 1.12);
            const wound = skin.add(v(0, 1.1 * f.marks().lock, 0));
            const hard = landed == .heavy_hit or f.state == .stunned or f.hp == 0;
            g.fx.burstScaled(fx.fluidKind(t.fluid), wound.subtract(v(0, 0.68, 0)), out, spray, effect.spray_power * 1.6, 2.8);
            g.fx.spurtScaled(.toad_bleed, wound, out.add(v(0, 0.34, 0)), if (hard) 1.45 else 1.15, 2.15);
            if (hard) {
                const side = calc.leftXZ(out);
                for ([_]f32{ -1.3, 1.3 }) |s| g.fx.spurtScaled(.toad_bleed, wound, out.add(side.scale(s)), 1.12, 1.75);
            }
            g.jolt(if (hard) .{ .shake = 0.78, .low = 0.89 } else .{ .shake = 0.4, .low = 0.49 });
        } else if (contact.mark) |mark| {
            g.fx.burstAt(fx.fluidKind(t.fluid), mark, direction.negate(), @intFromFloat(@round(@as(f32, @floatFromInt(spray)) * weakness)), effect.spray_power);
        } else g.fx.burst(fx.fluidKind(t.fluid), f.pos.add(v(0, f.hop_height, 0)), direction, spray, effect.spray_power);
        if (f.centipede_motion != null or f.lantern_motion != null) {
            for (0..4) |_| g.fx.drip(contact.pos, 0.3, t.fluid);
        }
        if (t.spores) g.fx.burst(.spore, f.pos, zero, 5, 0.4);
        const spill = if (contact.mark == null and f.kind != .great_twinned_toad) f.pos else offset(contact.pos, calc.dirXZ(contact.pos, g.pos), contact.radius);
        g.fx.stain(spill, direction, effect.stain * t.wound_scale, t.fluid, area);
        g.impact(if (weakness > 1) .heavy_hit else landed);
    }

    fn fireArrow(g: *Game, shot: *const BowShot, area: *arena.Arena) void {
        if (g.traveler.arrows == 0) return;
        g.traveler.arrows -= 1;
        g.jolt(.{ .high = shot.weight.rumble });
        const dir = g.bow_direction;
        const nock = bow.nockAt(g.bowShelf(), dir, shot.pull);
        if (!g.clearLaunch(v(g.pos.x, nock.y, g.pos.z), nock, dir.negate(), arrow_sparks, area)) return;
        g.shots.appendAssumeCapacity(.{
            .flight = .{ .tip = nock, .dir = dir },
            .shot = shot,
            .reach_scale = g.traveler.stats.factor(.bow_reach),
            .speed_scale = if (g.traveler.passives.hasCapstone(.deadeye)) deadeye_speed_scale else 1,
        });
    }

    fn sparksAt(g: *Game, at: V, dir: V, sparks: Sparks) void {
        g.fx.burstAt(.spark, at, dir, sparks.count, sparks.power);
    }

    fn advanceProjectiles(g: *Game, before: V, area: *arena.Arena, can_hit: bool) void {
        g.advanceArrows(area, can_hit);
        g.advanceFirebolts(area, can_hit);
        arc.advance(&g.arcs);
        g.advanceSpines(before, area, can_hit);
        g.advanceFireballs(before, area, can_hit);
        g.advanceHazards(area, can_hit);
    }

    fn advanceHazards(g: *Game, area: *arena.Arena, can_hit: bool) void {
        const hero: ?hazard_model.Target = if (can_hit and g.state == .playing and !g.protected()) .{
            .pos = g.pos,
            .radius = g.bodyRadius(),
            .vulnerable = g.vulnerable(),
            .dodging = g.current.action == .roll or g.climb != null,
        } else null;
        const out = g.hazards.step(hero, area, &g.fx);
        if (out.struck) |away| g.receiveHit(null, foe_model.Lantern.blows.get(.spit).damage, away, false, .{}, area);
        if (out.burn != 0 and g.state == .playing) {
            g.hurt(out.burn, area);
            g.fx.burst(.goo, g.pos, zero, 6, 0.4);
            g.jolt(.{ .shake = 0.12, .low = 0.25, .high = 0.2 });
        }
        if (out.snared) {
            if (g.current.action != .stagger) g.endAction();
            g.queue.clear();
            g.jolt(.{ .shake = 0.2, .low = 0.5, .high = 0.35 });
        }
    }

    fn advanceArrows(g: *Game, area: *arena.Arena, can_hit: bool) void {
        var i = g.shots.len;
        while (projectiles.nextFlying(&g.shots, &i, Arrow.fade_time)) |arrow| {
            const shot = arrow.shot;
            switch (arrow.advance(if (can_hit) &g.foes else &.{}, area)) {
                .clear => {},
                .cover => g.sparksAt(arrow.flight.tip, arrow.flight.dir.negate(), arrow_sparks),
                .foe => |hit| {
                    const direction = arrow.flight.headingXZ();
                    const weight = shot.weight;
                    g.landWeaponHit(hit.index, weight.hit, g.traveler.stats.weaponDamage(.bow, weight.damage), hit.contact.body, direction, shot.feedback, area);
                },
            }
        }
    }

    fn castSpell(g: *Game, charged: bool, area: *arena.Arena) void {
        switch (g.traveler.memorized orelse return) {
            .firebolt => g.fireBolt(area),
            .arc => g.dischargeArc(charged, area),
        }
    }

    pub fn castPoint(g: *const Game) V {
        return combat.castPoint(g.pos, g.face);
    }

    fn spellTip(g: *Game, area: *arena.Arena) ?V {
        const tip = g.castPoint();
        return if (g.clearLaunch(combat.torso(g.pos), tip, g.aimProjectile(tip, bolt_pitch).negate(), bolt_sparks, area)) tip else null;
    }

    fn clearLaunch(g: *Game, bore: V, tip: V, back: V, sparks: Sparks, area: *arena.Arena) bool {
        if (area.clearStrike(bore, tip)) return true;
        g.sparksAt(Flight.coveredTip(bore, tip, area), back, sparks);
        return false;
    }

    fn fireBolt(g: *Game, area: *arena.Arena) void {
        const tip = g.spellTip(area) orelse return;
        const damage = g.spellDamage(hero_action.spellTuning(.firebolt, false));
        g.firebolts.appendAssumeCapacity(.{ .flight = .{ .tip = tip, .dir = g.aimProjectile(tip, bolt_pitch) }, .damage = damage });
    }

    fn spellDamage(g: *const Game, spell: *const hero_action.SpellTuning) f64 {
        return g.traveler.stats.weaponDamage(g.current.weapon, spell.damage.of(g.current.weapon));
    }

    pub fn arcCaster(g: *const Game) arc.Caster {
        return .{ .pos = g.pos, .face = g.face, .foes = &g.foes, .target = g.target, .target_tail = g.target_tail };
    }

    fn dischargeArc(g: *Game, charged: bool, area: *arena.Arena) void {
        const tip = g.spellTip(area) orelse return;
        const spell = hero_action.spellTuning(.arc, charged);
        const damage = g.spellDamage(spell);
        const result = arc.discharge(g.arcCaster(), tip, charged, g.fx.random(), area);
        for (result.bolts.constSlice()) |bolt| g.arcs.append(bolt) catch break;
        for (result.strikes.constSlice()) |*strike_at| {
            g.fx.burstAt(.shock, strike_at.mark, strike_at.direction, 6, 0.75);
            g.landWeaponHit(strike_at.index, spell.hit, damage, strike_at.contact, strike_at.direction, if (charged) .heavy_hit else .hit, area);
        }
        if (result.strikes.len == 0) g.fx.burstAt(.shock, result.bolts.constSlice()[0].to, g.face.negate(), 5, 0.6);
        if (result.shocks_hero and g.vulnerable()) g.receiveHit(null, arc.self_damage, zero, true, .{}, area);
    }

    fn advanceFirebolts(g: *Game, area: *arena.Arena, can_hit: bool) void {
        var i = g.firebolts.len;
        while (projectiles.nextFlying(&g.firebolts, &i, Firebolt.fade_time)) |bolt| {
            const result = bolt.advance(if (can_hit) &g.foes else &.{}, area);
            if (result == .clear) continue;
            g.sparksAt(bolt.flight.tip, bolt.flight.dir.negate(), bolt_sparks);
            if (result == .foe) {
                const hit = result.foe;
                g.landWeaponHit(hit.index, hero_action.firebolt.hit, bolt.damage, hit.contact.body, bolt.flight.headingXZ(), .hit, area);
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

    fn projectileTarget(g: *const Game, before: V, can_hit: bool) ?projectiles.HeroTarget {
        if (!can_hit or g.state != .playing or !g.vulnerable()) return null;
        return .{ .before = before, .now = g.pos };
    }

    fn advanceFireballs(g: *Game, before: V, area: *arena.Arena, can_hit: bool) void {
        var i = g.fireballs.len;
        while (projectiles.nextFlying(&g.fireballs, &i, projectiles.Fireball.vanish)) |ball| {
            const event = ball.advance(g.projectileTarget(before, can_hit), area);
            const at = ball.flight.tip;
            const dir = ball.flight.dir;
            switch (event) {
                .clear => if (g.fx.random().float(f32) < 27 * tick) {
                    g.fx.cinders(at, dir.scale(0.72), 1, 0.82);
                },
                .bounce => {
                    const foot = at.subtract(v(0, projectiles.Fireball.radius - 0.055, 0));
                    g.fx.burstAt(.spark, foot, dir.scale(0.15), 16, 1.13);
                    g.fx.cinders(foot, dir.scale(0.48), 12, 1.74);
                },
                .cover, .hero, .expired => {
                    const recoil = if (event == .expired) dir.scale(0.55) else dir.negate();
                    g.fx.cinders(at, recoil, 25, 2.1);
                    g.fx.burstAt(.spark, at, recoil.scale(0.45), 14, 1.21);
                    if (event == .hero) {
                        const blow = foe_model.imp_blows.get(.throw);
                        g.receiveHit(null, blow.damage, dir, false, .{ .burning = blow.burning }, area);
                    }
                },
            }
        }
    }

    fn advanceSpines(g: *Game, before: V, area: *arena.Arena, can_hit: bool) void {
        var i = g.spines.len;
        while (projectiles.nextFlying(&g.spines, &i, Spine.vanish)) |spine| {
            switch (spine.advance(g.projectileTarget(before, can_hit), area)) {
                .clear => {},
                .cover => g.sparksAt(spine.flight.tip, spine.flight.dir.negate(), spine_cover_sparks),
                .hero => {
                    g.sparksAt(spine.flight.tip, spine.flight.dir.negate(), spine_hit_sparks);
                    const away = spine.flight.headingXZ();
                    g.receiveHit(null, spine_blow.damage, away, false, .{}, area);
                },
            }
        }
    }

    fn defeat(g: *Game, f: *Foe, area: *arena.Arena) void {
        if (g.state == .playing) g.traveler.fragments +|= if (f.brood) foe_model.Lantern.brood_fragments else f.tune().fragments;
        if (!f.brood) if (f.tune().drop_odds) |odds| if (g.traveler.stats.rollsDrop(odds, g.drop_luck.random())) {
            const pos = area.walkingPoint(f.pos);
            g.items.appendAssumeCapacity(.{ .pos = pos, .born = g.time, .dropped = true });
        };
        g.killFoe(f, area);
    }

    fn killFoe(g: *Game, f: *Foe, area: *arena.Arena) void {
        if (f.kind == .skeleton_warrior) f.velocity = zero;
        f.hp = 0;
        f.climb = null;
        if (f.tune().sac) {
            bloat_model.rupture(f, &g.fx);
            g.releaseGas(.poison, f.pos, area);
        } else {
            f.slain = 0;
            f.fate = g.fx.random().int(u32);
            g.fx.burst(switch (f.tune().fluid) {
                .blood, .toad_blood => .ember,
                else => fx.fluidKind(f.tune().fluid),
            }, f.pos.add(v(0, f.hop_height, 0)), zero, 12, 0.85);
        }
        if (f.kind == .mother_lantern) g.forsake(f, true, area);
        for (area.gates()) |gate| {
            const door = gate.fog orelse continue;
            const slot = door.mist.boss orelse continue;
            if (&g.foes[slot] == f) {
                area.clearDoors(slot);
                break;
            }
        }
    }

    fn heroWade(g: *Game, before: V, gait_before: f32, area: *const arena.Arena) void {
        const water = area.wadingAt(g.pos) orelse return;
        const direction = calc.dirXZ(before, g.pos);
        if (direction.x == 0 and direction.z == 0 and before.y - g.pos.y <= arena.touch_eps) return;
        const entered = area.wadingAt(before) == null;
        const planted = g.motion.footfall(gait_before);
        if (!entered and planted == null) return;
        const side: f32 = planted orelse if (g.motion.gait < 0.5) 1 else -1;
        const foot = g.pos.add(calc.leftXZ(g.face).scale(side * 0.17)).add(direction.scale(0.18));
        if (area.wadingAt(foot)) |underfoot| {
            g.wadeAt(foot, underfoot);
        } else if (entered) {
            g.wadeAt(g.pos, water);
        }
    }

    fn wadeAt(g: *Game, at: V, water: arena.terrain.Ground.Shallows) void {
        g.fx.wade(v(at.x, arena.floor_y + water.surface, at.z), water.kind);
    }

    fn wadeSplash(g: *Game, next_step: *f32, before: V, pos: V, area: *const arena.Arena) void {
        if (before.x == pos.x and before.y == pos.y and before.z == pos.z) return;
        const water = area.wadingAt(pos) orelse {
            next_step.* = 0;
            return;
        };
        const distance = distXZ(before, pos);
        if (distance <= arena.touch_eps and before.y - pos.y <= arena.touch_eps) return;
        if (area.wadingAt(before) == null) next_step.* = 0;
        next_step.* -= distance;
        if (next_step.* > 0) return;
        next_step.* = splash_spacing;
        g.wadeAt(pos, water);
    }

    fn murkSurface(ground: *const arena.terrain.Ground, x: f32, z: f32) ?f32 {
        return if (ground.waterKindAt(x, z) == .murkwater) ground.top(x, z) else null;
    }

    fn stirMurk(g: *Game, area: *const arena.Arena) void {
        const rng = g.murk_stir.random();
        if (rng.float(f32) >= belch_rate * std.math.pi * belch_reach * belch_reach * tick) return;
        const dir = calc.randomHeading(rng);
        const r = belch_reach * @sqrt(rng.float(f32));
        const x = g.pos.x + r * dir.x;
        const z = g.pos.z + r * dir.z;
        const ground = area.groundMap();
        const surface = murkSurface(ground, x, z) orelse return;
        const clear = fx.Belch.sizes[1] * 1.3;
        for ([_][2]f32{ .{ clear, 0 }, .{ -clear, 0 }, .{ 0, clear }, .{ 0, -clear } }) |o| {
            const edge = murkSurface(ground, x + o[0], z + o[1]) orelse return;
            if (edge != surface) return;
        }
        g.fx.belch(v(x, arena.floor_y + surface, z));
    }

    fn releaseGas(g: *Game, kind: GasCloud.Kind, at: V, area: *arena.Arena) void {
        for (&g.gas) |*cloud| {
            if (cloud.remaining != 0) continue;
            cloud.* = .{
                .kind = kind,
                .pos = v(at.x, @max(area.walkingHeight(at), area.groundMap().top(at.x, at.z)), at.z),
                .remaining = kind.duration(),
                .seed = g.fx.random().int(u32),
            };
            return;
        }
        unreachable;
    }

    fn advanceGas(g: *Game, area: *arena.Arena) void {
        const can_confuse = !g.traveler.ailments.confused.active() and !g.protected();
        var in_spores = false;
        for (&g.gas) |*cloud| {
            if (cloud.remaining == 0) continue;
            cloud.remaining -= 1;
            if (cloud.kind == .spores) {
                if (can_confuse and !in_spores) in_spores = cloud.covers(g.pos, area);
                continue;
            }
            if (cloud.remaining == 0 or cloud.remaining % GasCloud.interval != 0) continue;
            if (g.traveler.hp != 0 and !g.protected() and cloud.covers(g.pos, area)) {
                g.hurt(GasCloud.damage, area);
                g.addPoison(environmental_poison, GasCloud.poison_dose);
            }
            g.hurtFoesIn(.{ .gas = cloud }, GasCloud.foe_damage, area);
        }
        if (in_spores and g.traveler.hp > 0) {
            const dose = g.traveler.stats.ailmentBuildup(null, ailment_model.spore_buildup_per_second * tick);
            g.traveler.ailments.confused.add(ailment_model.confusion, dose);
        }
    }

    const AreaHit = union(enum) {
        gas: *const GasCloud,
        slam: struct { source: *const Foe, impact: *const golem_model.SlamImpact },
    };

    fn hurtFoesIn(g: *Game, hit: AreaHit, damage: u16, area: *arena.Arena) void {
        var newborn = std.StaticBitSet(foe_slots).initEmpty();
        const origin = switch (hit) {
            .gas => |cloud| cloud.pos,
            .slam => |slam| slam.source.pos,
        };
        const reach = switch (hit) {
            .gas => |cloud| if (cloud.remaining == 0) return else cloud.radius(),
            .slam => |slam| slam.impact.reachFrom(origin),
        };
        for (&g.foes, 0..) |*foe, i| {
            if (foe.hp == 0 or newborn.isSet(i) or (hit == .slam and foe == hit.slam.source)) continue;
            if (!foe.contactsNear(origin, origin, reach)) continue;
            var bodies = foe.contacts();
            while (bodies.next()) |body| {
                if (!body.withinBodyAt(origin.y)) continue;
                const reaches = switch (hit) {
                    .gas => combat.radialReach(origin, body.pos, reach, area),
                    .slam => |slam| slamReaches(slam.impact, origin, body.pos, body.radius, area),
                };
                if (!reaches) continue;
                if (hit == .gas) foe.indicators.show(.poison, GasCloud.pulse_time + ailment_model.Indicators.fade_time);
                if (g.hurtFoeFrom(i, damage, origin, hit == .slam, area)) |child| newborn.set(child);
                break;
            }
        }
    }

    fn hurtFoeFrom(g: *Game, i: usize, damage: u16, source: V, direct: bool, area: *arena.Arena) ?usize {
        const foe = &g.foes[i];
        const before = foe.hp;
        foe.wound(@floatFromInt(damage));
        if (direct) foe.staggerFromHit(before - foe.hp);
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
        g.loseHealth(g.traveler.ailments.poison.advance());
    }

    const heartbeat: f32 = 0.38;

    fn sufferBleeding(g: *Game) void {
        const ailments = &g.traveler.ailments;
        const bleed = &ailments.bleed;
        if (!bleed.active() or g.traveler.hp == 0) return;
        const strength = calc.ramp(bleed.remaining, 0, bleed.tuning.duration);
        g.loseHealth(bleed.advance());
        ailments.spurt -= tick;
        if (ailments.spurt <= 0) {
            ailments.spurt += heartbeat;
            const side = calc.randomHeading(g.fx.random());
            g.fx.spurt(combat.torso(offset(g.pos, side, 0.16)), side, 0.9 + 0.8 * strength);
        }
        if (!bleed.active()) ailments.spurt = 0;
    }

    fn loseHealth(g: *Game, damage: u16) void {
        g.damageHealth(damage, .ongoing);
    }

    fn damageHealth(g: *Game, damage: u16, source: enum { ongoing, hit, squeeze }) void {
        if (damage == 0 or g.traveler.hp == 0 or g.traveler.last_stand_grace > 0 or (source != .squeeze and g.protected())) return;
        if (damage >= g.traveler.hp and !g.traveler.last_stand_spent and g.traveler.passives.hasCapstone(.last_stand)) {
            g.traveler.hp = 1;
            g.traveler.last_stand_spent = true;
            g.traveler.last_stand_grace = Capstone.last_stand_seconds;
            g.interruptAction();
            g.healBurst();
            return;
        }
        g.traveler.hp -|= damage;
        if (source != .ongoing and g.traveler.hp > 0 and g.traveler.passives.hasCapstone(.evergreen)) g.traveler.evergreen.add(damage);
        if (!g.traveler.tips.damage.seen and g.traveler.tips.damage.delay_ticks == null) g.traveler.tips.damage.delay_ticks = damage_tip_delay;
    }

    fn hurt(g: *Game, damage: u16, area: *const arena.Arena) void {
        g.damageHealth(damage, .hit);
        if (g.traveler.hp == 0) g.die(area);
    }

    fn die(g: *Game, area: *const arena.Arena) void {
        if (g.state == .dead) return;
        if (g.localBud()) |bud| g.fading_bud = crystalline_bud.Fade.start(bud, g.time, false);
        g.traveler.bud = null;
        if (g.traveler.fragments > 0) {
            g.traveler.bud = .{ .pos = g.pos, .fragments = g.traveler.fragments, .map = g.map_name, .born = g.time };
            g.seatBud(area);
            g.traveler.fragments = 0;
        }
        g.state = .dead;
        g.traveler.tips.damage.delay_ticks = null;
        g.endAction();
        g.queue.clear();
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

    fn openSlot(g: *const Game, splitting: *const Foe, faded: bool, area: *const arena.Arena) ?usize {
        for (&g.foes, 0..) |*other, i| {
            if (other.hp != 0 or other == splitting or g.target == i or g.pending_foes.isSet(i) or area.guardsBoss(i)) continue;
            if (other.slain != null and (faded or other.tune().boss or other.kind == .corruptor)) continue;
            return i;
        }
        return null;
    }

    fn vacantSlot(g: *const Game, splitting: *const Foe, area: *const arena.Arena) ?usize {
        return g.openSlot(splitting, true, area) orelse g.openSlot(splitting, false, area);
    }

    fn fillSlot(g: *Game, index: usize, foe: Foe) void {
        g.foes[index] = foe;
        g.foe_trails[index].len = 0;
    }

    fn split(g: *Game, parent: usize, direction: V, area: *arena.Arena) ?usize {
        const f = &g.foes[parent];
        const next = f.kind.split() orelse return null;
        if (@as(u16, f.hp) * 2 >= f.max_hp) return null;
        const index = g.vacantSlot(f, area) orelse return null;
        f.kind = next;
        const remaining = f.hp;
        f.hp = @max(1, f.hp / 2);
        f.max_hp = f.hp;
        f.poise = .{};
        f.reel(split_reel);
        if (!f.state.disrupted()) f.state = .stagger;
        const across = calc.leftXZ(direction);
        const spread = 0.32 * f.tune().size;
        var half = f.*;
        half.hp = @max(1, remaining - f.hp);
        half.max_hp = half.hp;
        half.wound_damage = .{};
        f.pos = area.moveAlong(f.pos, across, spread);
        half.pos = area.moveAlong(half.pos, across, -spread);
        f.velocity = offset(offset(f.velocity, across, 2.6), direction, 1.2);
        half.velocity = offset(offset(half.velocity, across, -2.6), direction, 1.2);
        half.stride = f.stride + std.math.pi;
        g.fillSlot(index, half);
        g.current.struck.setValue(index, g.current.struck.isSet(parent));
        g.fx.burst(fx.fluidKind(f.tune().fluid), f.pos, zero, 14, 1.0);
        g.fx.burst(.spore, f.pos, zero, 8, 0.5);
        return index;
    }

    pub fn advanceFoe(g: *Game, f: *Foe, area: *arena.Arena) void {
        var peers = foe_ai.Peers{ .slots = &g.foes };
        g.stepFoe(f, area, &peers);
    }

    fn addPoison(g: *Game, poison: foe_model.Poison, dose: f32) void {
        g.traveler.ailments.poison.add(poison, g.traveler.stats.ailmentBuildup(.poison_resist, dose));
    }

    fn ignite(g: *Game, dose: f32) void {
        g.traveler.ailments.burning.add(ailment_model.burning, g.traveler.stats.ailmentBuildup(null, dose));
    }

    fn impAttack(g: *Game, f: *Foe, area: *arena.Arena) void {
        defer f.finishWindupIfDone();
        switch (imp.advance(f, g.prey(), g.time, area, &g.fx)) {
            .none => {},
            .hit => |hit| g.receiveFoeHit(f, hit, area),
            .fireball => |at| {
                g.fireballs.append(.{ .flight = .{ .tip = at, .dir = f.face } }) catch return;
                g.fx.cinders(at, f.face.scale(1.65), 9, 1.26);
            },
            .breath => |damage| {
                g.ignite(ailment_model.flame_buildup_per_second * tick);
                g.loseHealth(damage);
                if (g.traveler.hp == 0) g.die(area);
            },
        }
    }

    fn mimicAttack(g: *Game, f: *Foe, area: *arena.Arena) void {
        const before = f.attackProgress();
        if (mimic.strike(f, g.prey(), g.time, area)) |hit| g.receiveFoeHit(f, hit, area);
        if (f.using(mimic.Move, .reveal) and before < mimic.burst_at and f.attackProgress() >= mimic.burst_at) {
            mimic.erupt(f, &g.fx);
            g.groundImpact(.{ .at = f.pos, .strength = 0.76 });
        }
        f.finishWindupIfDone();
        if (f.state != .recover or !f.using(mimic.Move, .grab) or !g.vulnerable() or g.climb != null) return;
        const blow = f.attack();
        if (!torsoStrike(f.pos, f.face, g.pos, blow.reach, blow.zone.arc, area)) return;
        const slot = g.foeSlot(f) orelse return;
        g.halt();
        g.hazards.tear();
        g.start(.stagger);
        g.current.grabbed_by = slot;
        g.current.timer = blow.recover;
        g.current.duration = blow.recover;
        f.velocity = zero;
        f.landed = true;
        g.jolt(.{ .shake = 0.13, .low = 0.42, .high = 0.23 });
    }

    fn squeeze(g: *Game, f: *Foe, area: *arena.Arena) void {
        const before = f.recoverProgress();
        f.timer -= tick;
        g.current.timer = f.timer;
        const t = f.recoverProgress();
        if (before < mimic.crush_at and t >= mimic.crush_at) {
            g.damageHealth(f.attack().damage, .squeeze);
            g.feel.flashFor(hurt_flash);
            g.fx.burstAt(.blood, g.pos.add(v(0, 1.17, 0)), f.face, 9, 0.83);
            g.impact(.hurt);
            if (g.traveler.hp == 0) g.die(area);
            if (g.grabber() == null) f.landed = false;
        }
        if (t >= mimic.let_go) {
            f.landed = false;
            g.endAction();
        }
    }

    fn stepFoe(g: *Game, f: *Foe, area: *arena.Arena, peers: *foe_ai.Peers) void {
        const distance = distXZ(f.pos, g.pos);
        const t = f.tune();
        const idle_weight = f.idleBlend();
        defer f.idle_weight = calc.approach(idle_weight, if (f.state == .idle and !f.wander.active()) 1 else 0, 5 * tick, 2.5 * tick);
        foe_ai.tickCooldowns(f);
        f.indicators.advance();
        const regal = f.kind == .regal_slime;
        defer if (regal) slime_model.Regal.updateHealingGlow(f);
        if (f.hatch > 0 or f.disguised()) return;
        if (g.grabber()) |holder| {
            if (holder == f) return g.squeeze(f, area);
            if (distance < mimic.clearance and canDisplace(f) and !jointedBody(f) and !f.diving() and !f.burrowing() and combat.sameLevel(f.pos, g.pos)) {
                const away = calc.faceToward(g.pos, f.pos, f.face);
                f.pos = area.moveAlong(f.pos, away, @min(1.35 * tick, mimic.clearance - distance));
                if (f.state == .idle or f.state == .chase) return;
            }
        }
        if (f.kind == .mother_lantern) return g.advanceLantern(f, area, peers);
        if (f.kind == .corruptor) {
            if (corruptor.advance(f, g.prey(), area, &g.fx)) {
                g.hurt(corruptor.pulse.damage, area);
                g.addPoison(environmental_poison, corruptor.poison_dose);
            }
            return;
        }
        const outside = foe_ai.trackLeash(f, g.pos);
        if (f.kind == .mimic and f.state == .returning) return mimic.close(f);
        const asleep = foe_ai.updateSleep(f, g.vision.night_weight > 0);
        const previous_face = f.face;
        defer if (f.kind == .great_twinned_toad) toad_ai.updateScuttle(f, previous_face);
        if (f.kind == .great_twinned_toad) toad_ai.watchFront(f, g.pos, area);
        if (foe_ai.climb(f, area)) return;
        if (f.centipede_motion) |*c| {
            centipede_ai.considerMending(f);
            if (c.burrow != .surface) return g.feelOutcome(f, centipede_ai.burrow(f, g.prey(), area, g.luck.random(), &g.fx), area);
        }
        if (foe_ai.acquireTarget(f, g.pos, distance, outside, asleep, area) or asleep) return;
        if (f.kind == .sporeling) {
            const outcome = sporeling.advance(f, g.prey(), peers, area, g.luck.random(), &g.fx);
            if (outcome.spores) g.releaseGas(.spores, f.pos, area);
            if (outcome.hit) |hit| g.receiveFoeHit(f, hit, area);
            return;
        }
        if (regal and slime_model.Regal.advance(f, g.pos, distance, peers, area, g.luck.random())) return;
        if (t.sac) switch (bloat_model.advance(f, g.pos, g.face, area, g.luck.random(), &g.fx)) {
            .use_shared_ai => {},
            .handled => return,
            .burst => return g.defeat(f, area),
        };
        switch (f.state) {
            .idle => wander(f, area, peers),
            .chase, .returning => {
                const goal = foe_ai.pursuitGoal(f, g.pos) orelse {
                    if (f.centipede_motion) |*c| {
                        c.dive(false);
                        c.resting_dive = true;
                    }
                    return;
                };
                if (f.kind == .great_twinned_toad) return toad_ai.pursue(f, goal, area, g.luck.random(), &g.fx);
                if (f.kind == .mimic) return mimic.pursue(f, goal, area, &g.fx);
                if (f.centipede_motion != null) return centipede_ai.pursue(f, goal, g.pos, area, g.luck.random());
                foe_ai.groundChase(f, goal, g.pos, distance, area, g.luck.random(), &g.fx, g.time);
            },
            .windup => {
                if (f.kind == .twinned_centipede) return g.centipedeStrike(f, area);
                if (f.kind == .fire_imp) return g.impAttack(f, area);
                if (f.kind == .mimic) return g.mimicAttack(f, area);
                if (f.kind == .skeleton_warrior) return g.feelOutcome(f, warrior.advance(f, g.prey(), area, &g.fx), area);
                if (f.kind == .great_twinned_toad) {
                    g.feelOutcome(f, toad_ai.strike(f, g.prey(), area, &g.fx), area);
                    f.finishWindupIfDone();
                    return;
                }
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
                    foe_ai.finishLunge(f, b);
                    const hit = switch (b.zone) {
                        .pillar => g.golemSlam(f, b.damage, area, peers),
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
                if (f.state == .recover and f.kind == .mimic and f.timer <= 0 and f.using(mimic.Move, .lash)) {
                    return f.windUpMove(mimic.Move, .backhand);
                }
                if (f.state == .recover and f.kind == .skeleton_warrior and f.timer <= 0 and warrior.Move.of(f) == .cut) {
                    return f.windUpMove(warrior.Move, .backhand);
                }
                if (f.state == .recover and f.kind == .great_twinned_toad and f.toadMove() == .topple) {
                    if (toad_ai.thrash(f, g.prey(), area, &g.fx)) |hit| g.receiveHit(null, hit.damage, hit.away, hit.crushing, .{}, area);
                }
                if (f.timer > 0) return;
                if (f.kind == .great_twinned_toad and f.state == .recover) {
                    if (f.double_slam) return f.windUp(foe_model.toadIndex(.second_slam));
                    if (f.toadMove() == .topple) f.face = f.face.negate();
                }
                f.state = .chase;
            },
            .stunned => {},
        }
    }

    fn advanceLantern(g: *Game, f: *Foe, area: *arena.Arena, peers: *foe_ai.Peers) void {
        f.ensureMotion(area);
        const outcome = lantern_ai.step(f, g.prey(), &g.foes, area, g.luck.random(), &g.fx);
        if (outcome.tremor) |tremor| g.groundImpact(tremor);
        if (outcome.quit) g.forsake(f, false, area);
        if (outcome.spit) |from| g.hazards.spit(from, g.pos, calc.between(g.luck.random(), 0, std.math.tau), g.lanternSource(f));
        if (outcome.brood != 0) {
            g.bear(f, outcome.brood, area);
            peers.invalidate();
        }
        if (outcome.threads) g.hangThreads(f, area);
        if (outcome.flash) {
            g.sufferFlash(f, area);
            if (f.lantern_motion.?.fury) g.crackRocks(f, area);
        }
        if (f.state == .windup and f.lanternMove() == .flash) g.jolt(.{ .low = 0.3 * f.attackProgress() * g.beacon(f, area) });
        const struck = outcome.hit != null;
        if (outcome.hit) |hit| g.receiveFoeHit(f, hit, area);
        if (if (f.state == .windup) f.timer == 0 else struck) if (!lantern_ai.follows(f, g.pos)) f.finishWindup();
    }

    pub const thread_volley = 4;

    fn foeSlot(g: *const Game, f: *const Foe) ?usize {
        for (&g.foes, 0..) |*foe, i| if (foe == f) return i;
        return null;
    }

    pub fn lanternSource(g: *const Game, f: *const Foe) hazard_model.Source {
        return .{ .slot = g.foeSlot(f) orelse foe_slots, .fitting = f.fitting };
    }

    pub fn hangThreads(g: *Game, f: *const Foe, area: *arena.Arena) void {
        g.hazards.hang(g.pos, thread_volley, .{ .pos = f.pos, .radius = mother_lantern.hole_radius + arena.actor_radius, .source = g.lanternSource(f) }, area, g.luck.random());
    }

    fn shedHatching(g: *Game, f: *const Foe, before: f32, after: f32) void {
        const rim = offset(f.pos, f.face, -0.45);
        for (larva.scuffs_at) |scuff| if (before < scuff and after >= scuff) g.fx.burst(.dust, rim, zero, 4, 0.5);
        if (before < larva.flop_at and after >= larva.flop_at) {
            g.fx.burst(.landing_dust, f.pos, zero, 6, 0.5);
            g.fx.burst(.hemolymph, f.pos, zero, 6, 0.6);
        }
        if (before < larva.shake_at and after >= larva.shake_at) g.fx.burstAt(.hemolymph, f.pos.add(v(0, 0.35, 0)), zero, 14, 0.9);
    }

    fn bear(g: *Game, mother: *const Foe, count: u8, area: *arena.Arena) void {
        const berths = 12;
        const girth = tuning(.larva).girth;
        const toward = calc.dirXZ(mother.pos, g.pos);
        const middle = calc.yawOf(toward) + calc.between(g.luck.random(), -0.2, 0.2);
        var left = count;
        for (0..berths) |i| {
            if (left == 0) return;
            const aside: f32 = @floatFromInt((i + 1) / 2);
            const angle = middle + std.math.tau / @as(f32, berths) * (if (i % 2 == 0) aside else -aside);
            const out = calc.heading(angle, 0);
            const at = area.walkingPoint(offset(mother.pos, out, mother_lantern.hole_radius + girth + 0.15));
            if (!area.fitsAt(at, girth) or distXZ(at, g.pos) < girth + arena.actor_radius + 0.3) continue;
            const slot = g.vacantSlot(mother, area) orelse return;
            var foe: Foe = .spawn(.larva, at);
            foe.face = out;
            foe.state = .chase;
            foe.hatch = larva.hatch_time + larva.hatch_lag * @as(f32, @floatFromInt(count - left));
            foe.brood = true;
            g.fillSlot(slot, foe);
            g.current.struck.unset(slot);
            left -= 1;
        }
    }

    fn forsake(g: *Game, mother: *const Foe, dead: bool, area: *arena.Arena) void {
        const slot = g.lanternSource(mother).slot;
        g.hazards.quench(slot);
        if (!dead and area.mendBoulders(.{ .slot = slot, .occupied = g.boulderOccupants(area, true) })) g.seatBud(area);
        for (&g.foes) |*other| {
            if (other.kind != .larva or other.hp == 0 or !lantern_ai.attends(mother, other) or !(dead or other.brood)) continue;
            g.killFoe(other, area);
            other.slain = -0.09 * distXZ(mother.pos, other.pos);
        }
    }

    // A rock still shelters the hero from the flash that breaks it.
    pub fn crackRocks(g: *Game, mother: *const Foe, area: *arena.Arena) void {
        var lit = std.StaticBitSet(arena.max_props).initEmpty();
        for (area.dropBoulders(), 0..) |*boulder, i| {
            if (boulder.brittle != 0 and boulder.stands() and lantern_ai.lights(mother, boulder.prop.box, area)) lit.set(i);
        }
        const source = g.lanternSource(mother);
        var hit = lit.iterator(.{});
        while (hit.next()) |i| {
            const breakage = area.crackBoulderFrom(i, source);
            const box = area.dropBoulders()[i].prop.box;
            const foot = v(box.x, box.bottom, box.z);
            const middle = v(box.x, std.math.lerp(box.bottom, box.top, 0.6), box.z);
            const away = calc.dirXZ(mother.pos, foot);
            if (breakage == .broke) {
                g.fx.burstAt(.stone_chip, middle, away, 26, 1.9);
                g.fx.burstScaled(.landing_dust, foot, zero, 20, 1.3, 1.5);
                g.fx.burst(.cave_smoke, foot, zero, 12, 0.9);
                g.groundImpact(.{ .at = foot, .strength = 1.1, .duration = 0.35 });
            } else {
                g.fx.burstAt(.stone_chip, middle, away, 9, 1.1);
                g.fx.burst(.landing_dust, foot, zero, 6, 0.6);
            }
        }
    }

    fn sufferFlash(g: *Game, f: *const Foe, area: *arena.Arena) void {
        if (g.protected()) return;
        const seen = g.state == .playing and lantern_ai.seesHero(f, g.pos, area);
        g.feel.dazzle = if (seen) 1 else covered_dazzle;
        g.jolt(.{ .shake = 0.3 * g.feel.dazzle, .low = 0.5 * g.feel.dazzle, .high = 0.6 * g.feel.dazzle });
        if (!seen) return;
        g.hazards.tear();
        const before = g.traveler.hp;
        g.hurt(f.attack().damage, area);
        if (g.traveler.hp == 0) return;
        g.feel.flashFor(hurt_flash);
        g.traveler.ailments.blinded.add(ailment_model.blindness, g.traveler.stats.ailmentBuildup(null, ailment_model.flash_dose));
        if (distXZ(f.pos, g.pos) > flash_stun_range or g.traveler.last_stand_grace > 0) return;
        g.reactToHit(before - g.traveler.hp, calc.dirXZ(f.pos, g.pos), hurt_shove);
    }

    fn reactToHit(g: *Game, damage: u16, away: V, shove: f32) void {
        g.velocity = offset(g.velocity, away, shove);
        if (!combat.breaksPoise(&g.traveler.poise, damage, g.traveler.stats.maxHp())) return;
        g.climb = null;
        g.queue.clear();
        g.start(.stagger);
    }

    fn prey(g: *const Game) foe_ai.Prey {
        return .{ .pos = g.pos, .radius = g.bodyRadius(), .vulnerable = g.vulnerable(), .silk = if (g.hazards.rooted()) .held else if (g.hazards.holdsFlash()) .falling else .clear };
    }

    fn receiveFoeHit(g: *Game, f: *Foe, hit: foe_ai.Hit, area: *arena.Arena) void {
        if (hit.delivery == .swarm) {
            const dose = @as(u32, g.traveler.stats.maxHp()) * hit.damage;
            g.hurt(@intCast((dose + max_hp - 1) / max_hp), area);
            g.fx.burst(.blood, g.pos, hit.away, 2, 0.45);
            g.jolt(.{ .shake = 0.23, .high = 0.51 });
            return;
        }
        g.receiveHit(f, hit.damage, hit.away, hit.crushing, hit.afflictions, area);
    }

    fn feelOutcome(g: *Game, f: *Foe, outcome: foe_ai.Strike, area: *arena.Arena) void {
        if (outcome.tremor) |tremor| g.groundImpact(tremor);
        if (outcome.hit) |hit| g.receiveFoeHit(f, hit, area);
    }

    pub fn centipedeStrike(g: *Game, f: *Foe, area: *arena.Arena) void {
        if (centipede_ai.strike(f, g.prey(), area, &g.fx)) |hit| g.receiveFoeHit(f, hit, area);
        f.finishWindupIfDone();
    }

    fn protected(g: *const Game) bool {
        return g.crossing != null or g.fog_grace > 0 or g.grabber() != null;
    }

    fn vulnerable(g: *const Game) bool {
        const intangible = g.current.action == .roll and g.actionProgress() < hero_action.roll_recovery_start * g.traveler.stats.factor(.dodge_window);
        return !intangible and !g.protected() and g.feel.flash == 0 and g.traveler.last_stand_grace == 0;
    }

    fn slamReaches(slam: *const golem_model.SlamImpact, origin: V, target: V, radius: f32, area: *arena.Arena) bool {
        return sameLevel(origin, target) and slam.touches(target, radius) and clearTorso(origin, target, area);
    }

    fn golemSlam(g: *Game, source: *const Foe, damage: u16, area: *arena.Arena, peers: *foe_ai.Peers) bool {
        const slam = golem_model.slamImpact(source.*, g.time, &g.fx, area);
        g.groundImpact(.{ .at = slam.pose.worldFist(), .strength = 1 });
        g.hurtFoesIn(.{ .slam = .{ .source = source, .impact = &slam } }, damage, area);
        peers.invalidate();
        return slamReaches(&slam, source.pos, g.pos, arena.actor_radius, area);
    }

    fn advanceDash(g: *Game, f: *Foe, dash: Dash, area: *arena.Arena) void {
        const damage = foe_ai.advanceDash(f, dash, g.pos, g.vulnerable(), area, g.luck.random(), &g.fx) orelse return;
        g.receive(f, damage, area);
    }

    fn parryActive(g: *const Game) bool {
        if (g.current.action != .parry or g.current.parry_spent) return false;
        const t = g.actionProgress();
        return t >= hero_action.parry_open and t < hero_action.parry_close;
    }

    fn receive(g: *Game, f: *Foe, damage: u16, area: *arena.Arena) void {
        var hit = f.hitOf(f.attack(), calc.dirXZ(f.pos, g.pos));
        hit.damage = damage;
        g.receiveFoeHit(f, hit, area);
    }

    fn dazeFoe(g: *const Game, f: *Foe, amount: f32) void {
        f.dazeFor(amount, if (g.traveler.passives.hasCapstone(.earthshaker)) earthshaker_stun_scale else 1);
    }

    fn receiveHit(g: *Game, attacker: ?*Foe, damage: u16, away: V, crushing: bool, afflictions: foe_model.Afflictions, area: *arena.Arena) void {
        if (g.traveler.last_stand_grace > 0 or g.grabber() != null) return;
        const facing = dot(g.face, away) <= -0.05;
        const front = g.guard and facing;
        const guard_cost = block_cost * g.traveler.stats.factor(.guard_cost);
        if (facing and !crushing and g.parryActive()) {
            g.current.parry_spent = true;
            g.traveler.stamina = @min(g.traveler.stats.maxStamina(), g.traveler.stamina + hero_action.parry_refund * g.traveler.stats.factor(.parry_refund));
            if (attacker) |f| {
                f.state = .stagger;
                f.timer = hero_action.parry_reel;
                if (f.tune().knockback_scale != 0) f.velocity = offset(zero, away, -4.25);
                g.dazeFoe(f, hero_action.parry_stun);
            }
            g.fx.burst(.spark, offset(g.pos, g.face, 0.45), g.face, 30, 1.45);
            g.impact(.parry);
        } else if (front and !crushing and g.traveler.stamina >= guard_cost) {
            g.traveler.stamina -= guard_cost;
            g.traveler.rest = if (g.traveler.stamina == 0) 0 else block_rest;
            g.velocity = offset(g.velocity, away, 3.3);
            g.fx.burst(.spark, offset(g.pos, g.face, 0.4), away, 14, 0.8);
            g.motion.react(.block);
            g.impact(.block);
        } else {
            defer {
                if (front and !crushing) g.traveler.rest = 0;
            }
            if (front) {
                g.guard = false;
                g.traveler.stamina = 0;
                g.warnStamina();
            }
            const before = g.traveler.hp;
            g.damageHealth(damage, .hit);
            if (g.traveler.last_stand_grace > 0) return;
            g.hazards.tear();
            if (afflictions.poison) |poison| g.addPoison(poison, hit_buildup);
            if (afflictions.burning) g.ignite(hit_buildup);
            if (afflictions.bleed) |bleed| g.traveler.ailments.bleed.add(bleed, g.traveler.stats.ailmentBuildup(.bleed_resist, hit_buildup));
            const struck: ?foe_model.Blow = if (attacker) |f| f.attack() else null;
            g.feel.flashFor(if (struck) |b| b.hurt_flash orelse hurt_flash else hurt_flash);
            const shove = if (struck) |b| b.shove else null;
            const force = if (shove != null and (shove.?.through_guard or !front)) shove.?.force else if (front) guard_break_shove else hurt_shove;
            g.reactToHit(before - g.traveler.hp, away, force);
            g.fx.burst(.blood, g.pos, away, 3, 0.65);
            g.fx.stain(g.pos, away, 0.065, .blood, area);
            g.impact(if (front) .break_guard else .hurt);
            if (g.traveler.hp == 0) g.die(area);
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
        g.groundImpact(.{ .at = nearest, .strength = 0.78 });
    }

    pub fn caveTremor(g: *Game, at: V) void {
        g.groundImpact(.{ .at = at, .strength = 1.0, .duration = 0.68 });
    }

    pub fn advanceReactionEffects(g: *Game, dt: f32, area: *arena.Arena) void {
        if (g.startled == 0) return;
        g.fx.update(dt, area);
        if (g.feel.ground_jolt) |*kick| {
            kick.began -= dt;
            if (g.time - kick.began >= kick.duration) g.feel.ground_jolt = null;
        }
        g.feel.shake = @max(0, g.feel.shake - shake_decay * dt);
    }

    fn groundImpact(g: *Game, tremor: foe_ai.Tremor) void {
        const near = (1 - calc.ramp(distXZ(tremor.at, g.pos), 0, quake_reach)) * tremor.strength;
        if (near <= 0) return;
        const current = if (g.feel.ground_jolt) |kick| kick.strength * (1 - calc.ramp(g.time - kick.began, 0, kick.duration)) else 0;
        if (near >= current) g.feel.ground_jolt = .{ .began = g.time, .strength = near, .duration = tremor.duration };
        g.jolt(.{ .shake = 0.26 * near, .low = 0.62 * near, .high = 0.14 * near });
    }

    pub fn cameraKick(g: *const Game) ?rl.Vector2 {
        const kick = g.feel.ground_jolt orelse return null;
        const age = g.time - kick.began;
        if (age >= kick.duration) return null;
        const weight = kick.strength * calc.window(age, 0, 0.026, 0.045, kick.duration);
        return .init(0.043 * weight * @sin(age * 64), 0.095 * weight * @sin(age * 77));
    }

    fn jolt(g: *Game, j: Jolt) void {
        g.feel.shake = @max(g.feel.shake, j.shake);
        g.feel.motor_low = @max(g.feel.motor_low, j.low);
        g.feel.motor_high = @max(g.feel.motor_high, j.high);
    }

    fn impact(g: *Game, feedback: Feedback) void {
        const kick: Jolt = switch (feedback) {
            .hit => .{ .shake = 0.28, .low = 0.31, .high = 0.46 },
            .heavy_hit => .{ .shake = 0.56, .low = 0.70, .high = 0.42 },
            .block => .{ .shake = 0.33, .low = 0.37, .high = 0.65 },
            .parry => .{ .shake = 0.67, .low = 0.70, .high = 1.0 },
            .hurt => .{ .shake = 0.60, .low = 0.76, .high = 0.40 },
            .break_guard => guard_break_jolt,
            .none => return,
        };
        if (feedback.priority() >= g.feel.feedback.priority() or g.feel.feedback_time == 0) {
            g.feel.feedback = feedback;
            g.feel.feedback_time = feedback_hold;
        }
        g.jolt(kick);
    }
};

test "fog doors block sight and combat both ways, seal on entry and clear only for their boss" {
    var map = try world_file.parse(
        \\version: 8
        \\start: -0.85 0 90
        \\at: fog_door 0 0 90 w=1.7 top=2.4 boss=8
        \\at: mother_lantern -12 12 boss=4
        \\at: mother_lantern 8 0 boss=8
        \\at: fog_door 0 7 90 w=1.7 top=2.4 boss=8
    );
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const near = g.pos;
    const far = v(2, 0, 0);
    const before = area.sightRevision();
    try std.testing.expect(!g.vision.canSee(near, far, area));
    try std.testing.expectEqual(@as(f32, 0), area.sight().sightCoverage(far, near));
    try std.testing.expect(!lantern_ai.seesHero(&g.foes[1], near, area));
    try std.testing.expect(!clearTorso(near, far, area) and !clearTorso(far, near, area));
    try std.testing.expect(area.move(near, far).x < 0 and area.move(far, near).x > 0);
    try std.testing.expect(g.reachable(area).? == .fog_door);
    g.update(.{ .interact = true }, area);
    advance(&g, ticksOf(0.35), .{}, area);
    try std.testing.expect(g.crossing != null and g.pos.x > near.x and g.pos.x < 1);
    try std.testing.expect(!g.vulnerable() and g.reachable(area) == null);
    try std.testing.expect(!area.gates()[0].fog.?.mist.locked);
    advance(&g, ticksOf(0.55), .{}, area);
    try std.testing.expect(g.crossing == null and g.pos.x > 1);
    try std.testing.expect(area.gates()[0].fog.?.mist.locked and area.gates()[1].fog.?.mist.locked);
    g.pos = v(0.85, 0, 0);
    try std.testing.expect(g.reachable(area) == null);
    g.defeat(&g.foes[0], area);
    try std.testing.expect(!area.gates()[0].fog.?.mist.cleared);
    g.defeat(&g.foes[1], area);
    try std.testing.expect(area.gates()[0].fog.?.mist.cleared and area.gates()[1].fog.?.mist.cleared);
    try std.testing.expect(!before.eql(area.sightRevision()));
    try std.testing.expect(g.vision.canSee(near, far, area));
    try std.testing.expect(clearTorso(near, far, area));
    try std.testing.expectApproxEqAbs(far.x, area.move(near, far).x, 0.001);
    try std.testing.expect(area.fitsAt(v(0, 0, 1.7), arena.actor_radius));
    area.advanceGates(0.5);
    const fading = area.gates()[0].fog.?.mist.opacity;
    try std.testing.expect(fading > 0 and fading < 1);
    area.advanceGates(2);
    try std.testing.expectEqual(@as(f32, 0), area.gates()[0].fog.?.mist.opacity);
    const progress = area.layoutProgress();
    _ = try @import("lighting.zig").Renderer.loadPlayableMap(null, &map, .{ .progress = &progress }, area);
    try std.testing.expect(area.fitsAt(zero, arena.actor_radius));
    try std.testing.expect(g.vision.canSee(near, far, area));
    g.rise(area);
    area.advanceGates(0.5);
    const returning = area.gates()[0].fog.?.mist;
    try std.testing.expect(!returning.locked and returning.opacity > 0 and returning.opacity < 1);
    try std.testing.expect(g.reachable(area).? == .fog_door and !g.vision.canSee(near, far, area));
}

test "a burning puddle keeps aging without hurting the hero during a fog crossing" {
    var map = try world_file.parse(game_fixture.fog_door);
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.pos = v(0, 0, -0.85);
    g.traveler.hp = 1;
    g.hazards.pool(g.pos, 0, .{});
    g.hazards.burn = hazard_model.burn_interval - tick / 2;
    g.update(.{ .interact = true }, area);
    advance(&g, ticksOf(1), .{}, area);
    try std.testing.expect(g.pos.z > 1 and g.crossing == null and g.state == .playing);
    try std.testing.expect(g.hazards.puddles.constSlice()[0].age > 0.9 and g.hazards.burn == 0);
}

test "fog protection lets gas and ailments age without hurting the hero" {
    var map = try world_file.parse(game_fixture.fog_door);
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.pos = v(0, 0, -0.85);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.crossing != null);
    g.gas[0] = .{ .pos = g.pos, .remaining = GasCloud.interval + 1 };
    g.traveler.ailments.bleed.start(.{ .per_second = sim_time.ticks_per_second, .duration = 2 });
    g.update(.{}, area);
    try std.testing.expect(g.traveler.ailments.bleed.remaining < 2);
    try std.testing.expectEqual(max_hp, g.traveler.hp);
    try std.testing.expectEqual(GasCloud.interval, g.gas[0].remaining);
    advance(&g, ticksOf(1), .{}, area);
    try std.testing.expect(g.crossing == null and g.fog_grace > 0);
    g.gas[0] = .{ .pos = g.pos, .remaining = GasCloud.interval + 1 };
    const remaining = g.traveler.ailments.bleed.remaining;
    g.update(.{}, area);
    try std.testing.expectEqual(max_hp, g.traveler.hp);
    try std.testing.expectEqual(0, g.traveler.ailments.poison.buildup.fraction);
    try std.testing.expect(g.traveler.ailments.bleed.remaining < remaining);
    advance(&g, ticksOf(0.4), .{}, area);
    try std.testing.expect(g.traveler.hp < max_hp);
}

test "fog doors without a boss allow either approach but never walk through another obstacle" {
    var map = try world_file.parse(game_fixture.fog_door);
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    for ([_]f32{ -1, 1 }) |side| {
        g.pos = v(0, 0, 0.85 * side);
        g.update(.{ .interact = true }, area);
        advance(&g, ticksOf(1), .{}, area);
        try std.testing.expect(g.pos.z * side < -1 and !area.gates()[0].fog.?.mist.locked);
    }
    _ = try map.add(.{ .kind = .crate, .x = 0, .z = 1.24 });
    try area.load(&map);
    g.pos = v(0, 0, -0.85);
    try std.testing.expect(g.reachable(area) == null);
}

test "a fog door is only its veil, sized by its width and height" {
    var map = try world_file.parse("version: 8\nat: fog_door 0 0 w=0.8 top=1.5\nat: fog_door 0 10 w=3 top=4\n");
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    for (area.gates(), [_][2]f32{ .{ 0.8, 1.5 }, .{ 3, 4 } }) |gate, size| {
        try std.testing.expectEqual(@as(usize, 0), gate.frame().len);
        try std.testing.expectEqual(@as(usize, 1), gate.solids().len);
        const veil = gate.panel().?;
        try std.testing.expectEqual(size[0], veil.w);
        try std.testing.expectApproxEqAbs(size[1], veil.top - veil.bottom, 0.0001);
    }
    try std.testing.expect(area.fitsAt(v(1.3, 0, 0), arena.actor_radius));
    try std.testing.expect(!area.fitsAt(v(1.3, 0, 10), arena.actor_radius));
}

test "timed unit placements wait for their window and for the hero to leave" {
    var map = try world_file.parse(
        \\version: 7
        \\at: pib 3 0 spawnTime=night
        \\at: slime 4 2
        \\at: bird 3 2 spawnTime=dusk_night
        \\at: rat 3 -2 spawnTime=dawn
    );
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    try std.testing.expect(g.foes[0].hp == 0 and g.foes[1].hp > 0);
    try std.testing.expectEqual(@as(?usize, 2), g.openSlot(&g.foes[1], true, area));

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

    g.placeLiveFoe(0, area.spawns()[0], area);
    g.foes[0].climb = .{ .ladder = 0, .t = 0.5, .up = true };
    g.returnFoes(area);
    try std.testing.expect(g.pending_foes.isSet(0) and g.foes[0].hp == 0);
    try std.testing.expect(g.foes[0].climb == null);
}

test "foe trails retain the full slam after wraparound without reserving history for flies" {
    var foe = Foe.spawn(.golem, zero);
    foe.windUp(GolemBlow.slam.index());
    var history = FoeTrail{};
    const duration = trail_fraction * foe.attack().tell;
    try std.testing.expect(history.samples.len < ticksOf(trail_fraction * foe_model.toad_blows.get(.flies).tell));
    for (0..history.samples.len * 2 + 1) |_| {
        history.record(&foe);
        foe.pos.x += 1;
    }
    try std.testing.expectApproxEqAbs(foe.pos.x - duration / tick, history.previous(&foe, duration).pos.x, 0.0001);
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

test "twinned centipede bites with either head and commits a lunge along its heading" {
    var yard = world_file.World{};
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
        g.traveler.hp = g.traveler.stats.maxHp();
        g.feel.flash = 0;
        g.current.action = .idle;
        centipede_ai.chase(f, g.pos, g.pos, area, g.luck.random());
        try std.testing.expectEqual(end, c.lead);
        try std.testing.expectEqual(FoeState.windup, f.state);
        for (0..ticksOf(f.attack().tell) + 1) |i| {
            if (f.state != .windup) break;
            const snap = centipede.snapProgress(1 - calc.ramp(f.timer - tick, 0, f.attack().tell), false);
            const hp = g.traveler.hp;
            g.centipedeStrike(f, area);
            if (snap < centipede.snap_hit_progress) try std.testing.expectEqual(hp, g.traveler.hp);
            if (hp != g.traveler.hp) try std.testing.expect(@as(f32, @floatFromInt(i + 1)) * tick >= 0.6);
        }
        try std.testing.expectEqual(g.traveler.stats.maxHp() - Centipede.blows.get(.bite).damage, g.traveler.hp);
        try std.testing.expectEqual(head.pos, f.centipedeHead().pos);
    }

    for ([_]struct { distance: f32, sidestep: bool = false }{
        .{ .distance = 1.1 },
        .{ .distance = 1.2 },
        .{ .distance = 2.1 },
        .{ .distance = 3.65 },
        .{ .distance = 2.1, .sidestep = true },
    }) |attempt| {
        errdefer std.debug.print("charge from {d:.2}, sidestep {}\n", .{ attempt.distance, attempt.sidestep });
        f.* = .spawn(.twinned_centipede, zero);
        f.centipede_motion = Centipede.init(f, area);
        f.centipede_motion.?.burrow = .surface;
        f.state = .chase;
        const head = f.centipedeHead();
        g.pos = offset(head.pos, f.face, attempt.distance);
        g.traveler.hp = g.traveler.stats.maxHp();
        g.feel.flash = 0;
        g.current.action = .idle;
        centipede_ai.chase(f, g.pos, g.pos, area, g.luck.random());
        try std.testing.expectEqual(FoeState.windup, f.state);
        try std.testing.expectEqual(Centipede.blows.get(.lunge).damage, f.attack().damage);
        if (attempt.sidestep) g.pos.x += 1.3;
        var bursts: usize = 0;
        for (0..ticksOf(f.attack().tell) + 1) |_| {
            if (f.state != .windup) break;
            const before = f.centipedeHead().pos;
            const progress = 1 - calc.ramp(f.timer - tick, 0, f.attack().tell);
            const snap = centipede.snapProgress(progress, true);
            const hp = g.traveler.hp;
            g.centipedeStrike(f, area);
            const step = distXZ(before, f.centipedeHead().pos);
            if (progress <= centipede.charge_launch_progress) try std.testing.expectEqual(head.pos, f.centipedeHead().pos);
            if (step > arena.touch_eps) bursts += 1;
            try std.testing.expect(step < 10 * tick);
            if (snap < centipede.snap_hit_progress) try std.testing.expectEqual(hp, g.traveler.hp);
        }
        try std.testing.expect(bursts > ticksOf(0.4));
        try std.testing.expectApproxEqAbs(head.pos.z + Centipede.blows.get(.lunge).lunge, f.centipedeHead().pos.z, 0.0001);
        try std.testing.expectEqual(head.pos.x, f.centipedeHead().pos.x);
        try std.testing.expectEqual(g.traveler.stats.maxHp() - if (attempt.sidestep) @as(u8, 0) else Centipede.blows.get(.lunge).damage, g.traveler.hp);
    }
    const tail = f.centipede_motion.?.body[centipede.End.back.index(0)];
    try std.testing.expect(projectiles.foeContact(tail.add(v(-1, 0.4, 0)), tail.add(v(1, 0.4, 0)), f, area) != null);
}

test "ranged hits drip hemolymph from the contacted centipede segment" {
    var map = world_file.World{};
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

test "junkyard dogs alternate rest and short walks until they spot the hero" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.pos = v(10, 0, 10);
    for ([_]FoeKind{ .pib, .slime, .regal_slime, .bloat, .golem, .spine_spitter, .larva }) |kind| {
        var f = Foe.spawn(kind, zero);
        const initial = f.pos;
        const luck = g.luck;
        for (0..ticksOf(2)) |_| g.advanceFoe(&f, area);
        try std.testing.expectEqual(initial, f.pos);
        try std.testing.expectEqual(v(0, 0, 1), f.face);
        var walked = false;
        var still: usize = 0;
        for (0..ticksOf(30)) |_| {
            const before = f.pos;
            g.advanceFoe(&f, area);
            try std.testing.expect(f.state == .idle and f.climb == null);
            try std.testing.expect(distXZ(f.pos, f.home) <= foe_ai.Wander.radius);
            try std.testing.expectEqual(initial.y, f.pos.y);
            if (distXZ(f.pos, initial) > 0.3) walked = true;
            if (!walked) continue;
            if (std.meta.eql(before, f.pos)) {
                still += 1;
            } else if (still >= ticksOf(2)) break else still = 0;
        } else return error.MissingSecondWalk;
        try std.testing.expect(f.stride > 0 and f.wander.active());
        try std.testing.expectEqualDeep(luck, g.luck);
        g.pos = offset(f.pos, f.face, 2);
        g.pos.y = 0;
        const at = f.pos;
        g.advanceFoe(&f, area);
        try std.testing.expect(f.state == .chase and !f.wander.active());
        try std.testing.expectEqual(at, f.pos);
        g.pos = v(10, 0, 10);
    }
}

test "flying junkyard dogs drift over a pond without changing altitude" {
    var map = world_file.World{};
    defer map.deinit();
    var cells = terrain.Window.around(5, 0, 2, 2).cells();
    while (cells.next()) |cell| {
        map.terrain.levels[cell] = -1;
        map.terrain.water[cell] = 0;
    }
    const area = try loadedArena(&map);
    defer area.destroy();
    var f = Foe.spawn(.bloat, area.grounded(v(5, 0, 0)));
    try std.testing.expect(f.pos.y < area.flightFloor(f.pos));
    f.wander.goal = offset(f.pos, f.face, 0.8);
    const next = foe_ai.wanderStep(&f, area).?;
    try std.testing.expect(next.z > f.pos.z);
    try std.testing.expectEqual(f.pos.y, next.y);
}

test "junkyard dogs stop at a ramp or drop before their walking height changes" {
    var map = world_file.World{};
    defer map.deinit();
    terrain.paint(&map, -10, 10, 2, 10, 1);
    _ = try map.add(.{ .kind = .ramp, .x = 0, .z = 2, .yaw = 90, .shape = .{ .w = 1.5, .d = 1 } });
    const area = try loadedArena(&map);
    defer area.destroy();
    for ([_]V{ v(0, 0, 0.3), v(0, terrain.step, 3.7), v(4, terrain.step, 2.25) }) |home| {
        for ([_]FoeKind{ .pib, .bloat }) |kind| {
            var f = Foe.spawn(kind, home);
            f.face = v(0, 0, if (home.y == 0) 1 else -1);
            const goal = offset(home, f.face, 1.1);
            try std.testing.expect(area.walkingHeight(goal) != home.y);
            f.wander.goal = goal;
            for (0..ticksOf(2)) |_| {
                f.pos = foe_ai.wanderStep(&f, area) orelse break;
                try std.testing.expectEqual(home.y, area.walkingHeight(f.pos));
            }
            try std.testing.expect(f.wander.goal == null and distXZ(f.pos, goal) > 0.4);
        }
    }
}

test "a wanderer checks the final slot and ignores a fallen blocker in the same tick" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game{};
    const walker = &g.foes[0];
    walker.* = .spawn(.pib, zero);
    const goal = v(0, 0, 1);
    walker.wander.goal = goal;
    const blocker = &g.foes[foe_slots - 1];
    blocker.* = .spawn(.pib, v(0, 0, 0.2));
    var peers = foe_ai.Peers{ .slots = &g.foes };
    Game.wander(walker, area, &peers);
    try std.testing.expect(walker.wander.goal == null and walker.pos.z == 0);
    blocker.hp = 0;
    walker.wander.goal = goal;
    Game.wander(walker, area, &peers);
    try std.testing.expect(walker.pos.z > 0);
}

test "Mother Lantern extends a cached peer range when her brood fills a later slot" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game{ .pos = v(0, 0, 4) };
    const mother = &g.foes[0];
    mother.* = .spawn(.mother_lantern, zero);
    mother.initMotion(area);
    mother.lantern_motion.?.brood_due = tick / 2;
    for (1..foe_slots - 1) |i| g.pending_foes.set(i);
    var peers = foe_ai.Peers{ .slots = &g.foes };
    try std.testing.expectEqual(@as(usize, 1), peers.occupied().len);
    g.stepFoe(mother, area, &peers);
    try std.testing.expect(g.foes[foe_slots - 1].brood);
    try std.testing.expectEqual(@as(usize, foe_slots), peers.occupied().len);
}

test "a brood born beyond a healer's cached peers takes its turn in the same tick" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game{ .pos = v(0, 0, 4) };
    g.foes[0] = .spawn(.regal_slime, v(-8, 0, 0));
    g.foes[0].ai = .idle_neutral;
    const mother = &g.foes[1];
    mother.* = .spawn(.mother_lantern, zero);
    mother.initMotion(area);
    mother.lantern_motion.?.brood_due = tick / 2;
    for (2..foe_slots - 1) |i| g.pending_foes.set(i);
    g.advanceFoes(area);
    const child = &g.foes[foe_slots - 1];
    try std.testing.expect(child.brood and child.idle_weight != null);
}

test "the first cave Pib stays hidden until aggro and a neutral Pib waits for a hit" {
    var map = try world_file.loadBundled(world_file.first_cave);
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const index = area.firstSpawn(.pib).?;
    const f = &g.foes[index];
    const home = f.pos;
    const face = f.face;
    try std.testing.expect(f.ai == .idle);
    for (0..ticksOf(15)) |_| g.advanceFoe(f, area);
    try std.testing.expectEqual(home, f.pos);
    try std.testing.expectEqual(face, f.face);
    try std.testing.expect(f.state == .idle);
    g.pos = offset(home, face, 0.8);
    g.advanceFoe(f, area);
    try std.testing.expect(f.state == .chase);
    f.* = .fromSpawn(.{ .kind = .pib, .pos = home, .ai = .idle_neutral });
    for (0..ticksOf(10)) |_| g.advanceFoe(f, area);
    try std.testing.expect(f.state == .idle and std.meta.eql(home, f.pos));
    g.landWeaponHit(index, light_strike.hit, 5, f.ownBody(), g.face, .hit, area);
    try std.testing.expect(f.state == .stagger);
    for (0..ticksOf(stagger_time)) |_| g.advanceFoe(f, area);
    try std.testing.expect(f.state == .chase);
}

test "night sleepers stop wandering, wake up close and stay alert until they return home" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    for ([_]FoeKind{ .pib, .spine_spitter }) |kind| {
        g.vision.setPhase(vision.midnight, null);
        g.pos = v(0, 0, 3);
        var f = Foe.spawn(kind, zero);
        f.wander.goal = v(0, 0, 1);
        f.idle_weight = 0;
        for (0..ticksOf(0.2)) |_| g.advanceFoe(&f, area);
        try std.testing.expect(f.sleep_weight > 0 and f.sleep_weight < 1);
        for (0..ticksOf(8)) |_| g.advanceFoe(&f, area);
        try std.testing.expect(f.state == .idle and f.sleep_weight == 1 and !f.wander.active());
        try std.testing.expectEqual(zero, f.pos);
        if (kind == .spine_spitter) {
            const shell = f.spitterPose(0);
            try std.testing.expect(shell.retract == 1 and shell.muzzle().z < 0);
        }
        g.pos.z = if (kind == .pib) 1.4 else 1.9;
        g.advanceFoe(&f, area);
        try std.testing.expectEqual(FoeState.chase, f.state);
        g.pos.z = 8;
        g.advanceFoe(&f, area);
        try std.testing.expect(f.sleep_weight > 0 and f.sleep_weight < 1);
        for (0..ticksOf(0.3)) |_| g.advanceFoe(&f, area);
        try std.testing.expect(f.state == .chase and f.sleep_weight == 0 and f.pos.z > 0);

        f = Foe.spawn(kind, zero);
        g.pos.z = 3;
        for (0..ticksOf(1)) |_| g.advanceFoe(&f, area);
        g.vision.setPhase(vision.noon, null);
        g.advanceFoe(&f, area);
        try std.testing.expectEqual(FoeState.chase, f.state);
    }
}

test "night sleepers respect cover and neutral placements" {
    var map = world_file.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .wall, .x = 0, .z = 0.7, .shape = .{ .w = 2, .d = 0.2, .top = 2 } });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.vision.setPhase(vision.midnight, null);
    for ([_]FoeKind{ .pib, .spine_spitter }) |kind| {
        var f = Foe.spawn(kind, zero);
        g.pos = v(0, 0, 1.4);
        for (0..ticksOf(1)) |_| g.advanceFoe(&f, area);
        try std.testing.expect(f.state == .idle and f.sleep_weight == 1);
        f.ai = .idle_neutral;
        g.pos.z = -1;
        g.advanceFoe(&f, area);
        try std.testing.expectEqual(FoeState.idle, f.state);
    }
    var slime = Foe.spawn(.slime, zero);
    g.pos.z = -3;
    g.advanceFoe(&slime, area);
    try std.testing.expectEqual(FoeState.chase, slime.state);
}

test "resting bloats open their eyes and resting spine spitters unfurl when they spot the hero" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const pose = @import("figure_pose.zig");
    g.pos = v(0, 0, 3);
    var bloat = Foe.spawn(.bloat, zero);
    var snail = Foe.spawn(.spine_spitter, zero);
    const rest = snail.spitterPose(0);
    try std.testing.expectEqual(@as(f32, 1), pose.bloatPose(bloat, 0).shut);
    try std.testing.expectEqual(@as(f32, 1), rest.retract);
    try std.testing.expect(rest.releaseMuzzle().z > rest.muzzle().z + 0.4);
    g.advanceFoe(&bloat, area);
    g.advanceFoe(&snail, area);
    try std.testing.expect(bloat.state == .chase and snail.state == .chase);
    try std.testing.expect(bloat.idleBlend() > 0 and bloat.idleBlend() < 1);
    try std.testing.expect(snail.idleBlend() > 0 and snail.idleBlend() < 1);
    for (0..ticksOf(0.22)) |_| {
        g.advanceFoe(&bloat, area);
        g.advanceFoe(&snail, area);
    }
    try std.testing.expectEqual(@as(f32, 0), pose.bloatPose(bloat, 1).shut);
    try std.testing.expectEqual(@as(f32, 0), snail.spitterPose(1).retract);
}

test "a hit interrupts a centipede diving to rest outside ambush range" {
    var map = try world_file.parse(burrow_yard);
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const f = &g.foes[0];
    const c = &f.centipede_motion.?;
    c.enter(.surface);
    f.headHome();
    f.return_left = foe_ai.return_timeout;
    g.advanceFoe(f, area);
    for (0..ticksOf(centipede.dive_time / 4)) |_| g.advanceFoe(f, area);
    try std.testing.expect(c.resting_dive and !f.buried());
    g.landWeaponHit(0, hero_action.light_strike.hit, 1, f.ownBody(), g.face, .hit, area);
    for (0..ticksOf(centipede.dive_time + centipede.rise_time)) |_| g.advanceFoe(f, area);
    try std.testing.expect(f.state == .chase and c.burrow == .surface);
    try std.testing.expectEqual(f.max_hp - 1, f.hp);
    try std.testing.expectEqual(Centipede.mend_limit, c.mends_left);
}

test "a returning centipede burrows to rest without healing or using a charge" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.pos = v(8, 0, 8);
    var f = Foe.spawn(.twinned_centipede, zero);
    f.centipede_motion = .init(&f, area);
    const c = &f.centipede_motion.?;
    c.enter(.surface);
    f.hp = @max(f.max_hp / 2, 1);
    const life = f.hp;
    f.headHome();
    f.return_left = foe_ai.return_timeout;
    g.advanceFoe(&f, area);
    try std.testing.expect(f.state == .idle and c.burrow == .diving);
    for (0..ticksOf(centipede.dive_time / 2)) |_| g.advanceFoe(&f, area);
    try std.testing.expect(f.bodyShown() > 0 and f.sink() > 0 and f.sink() < 1);
    try std.testing.expect(f.centipedePose().dig_time > 0);
    var chips: usize = 0;
    var dust: usize = 0;
    for (&g.fx.particles) |*p| {
        if (p.life == 0) continue;
        if (p.kind == .stone_chip) chips += 1;
        if (p.kind == .landing_dust) dust += 1;
    }
    try std.testing.expect(chips >= 2 * (centipede.joint_count - 2) and dust >= chips);
    for (0..ticksOf(centipede.dive_time)) |_| g.advanceFoe(&f, area);
    try std.testing.expect(f.buried() and f.bodyShown() == 0 and c.burrow == .under);
    try std.testing.expectEqual(@as(f32, 0), f.centipedePose().dig_time);
    try std.testing.expectEqual(life, f.hp);
    try std.testing.expectEqual(Centipede.mend_limit, c.mends_left);
    g.pos = v(0, 0, 2.9);
    g.advanceFoe(&f, area);
    try std.testing.expect(c.burrow == .breaching and f.state == .chase);
}

test "twinned centipede waits buried, erupts under a close hero and surfaces into reach" {
    var yard = try world_file.parse(burrow_yard);
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    const f = &g.foes[0];
    const c = &f.centipede_motion.?;
    try std.testing.expectEqual(centipede.Burrow.under, c.burrow);
    try std.testing.expect(f.buried() and g.sight().nearestTarget(area) == null);
    try std.testing.expectEqual(@as(f32, 0), f.bodyShown());
    try std.testing.expectEqual(@as(f32, 0), f.marksShown());
    try std.testing.expect(projectiles.foeContact(f.pos.add(v(-1, 0.4, 0)), f.pos.add(v(1, 0.4, 0)), f, area) == null);
    advance(&g, 30, .{}, area);
    try std.testing.expectEqual(centipede.Burrow.under, c.burrow);

    const middle = c.body[centipede.middle];
    g.pos = offset(middle, calc.dirXZ(middle, centipede.End.back.frame(&c.body).pos), 1.0);
    const full = g.traveler.hp;
    advance(&g, 1, .{}, area);
    try std.testing.expectEqual(centipede.Burrow.breaching, c.burrow);
    try std.testing.expectEqual(centipede.End.back, c.lead);
    try std.testing.expectEqual(full, g.traveler.hp);
    advance(&g, ticksOf(Centipede.breach_tell), .{}, area);
    try std.testing.expectEqual(centipede.Burrow.rising, c.burrow);
    try std.testing.expectEqual(full - Centipede.eruption.damage, g.traveler.hp);

    var shown = f.bodyShown();
    var between = false;
    while (c.burrow == .rising) {
        advance(&g, 1, .{}, area);
        try std.testing.expect(f.bodyShown() >= shown);
        shown = f.bodyShown();
        between = between or (shown > 0 and shown < 1);
    }
    try std.testing.expect(between and !f.buried() and f.marksShown() == 1);
    try std.testing.expectEqual(@as(?usize, 0), g.sight().nearestTarget(area));
    try std.testing.expectEqual(ticksOf(10), c.burrow_wait);
    try std.testing.expectEqual(Centipede.mend_limit, c.mends_left);
    f.hp = 1;
    advance(&g, 1, .{}, area);
    try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);

    g.returnFoes(area);
    try std.testing.expect(f.buried());
    try std.testing.expectEqual(@as(f32, 0), f.bodyShown());
}

test "an escaping centipede chooses another landing if a blocker reaches its warning ring" {
    var yard = world_file.World{ .start = .{ .x = 5, .z = 0 } };
    defer yard.deinit();
    _ = try yard.add(.{ .kind = .twinned_centipede, .x = 0, .z = 0 });
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const f = &g.foes[0];
    const c = &f.centipede_motion.?;
    f.state = .chase;
    c.escaping = true;
    _ = centipede_ai.breach(f);
    c.burrow_ticks = ticksOf(Centipede.breach_tell) - 1;
    try std.testing.expect(area.fitsAt(f.pos, centipede.girth));
    _ = try yard.add(.{ .kind = .wall, .x = 0, .z = 0, .shape = .{ .w = 2, .d = 0.4, .top = 2 } });
    try area.load(&yard);
    try std.testing.expect(!area.fitsAt(f.pos, centipede.girth));

    const original = f.pos;
    g.advanceFoe(f, area);
    try std.testing.expect(c.burrow == .breaching and c.burrow_ticks == 0 and f.buried());
    try std.testing.expect(distXZ(original, f.pos) > 1);
    for (c.body) |joint| try std.testing.expect(area.fitsAt(joint, centipede.girth));
}

test "twinned centipede stays underground before breaching and can mend only twice" {
    var yard = try world_file.parse(burrow_yard);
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
    const at_threshold = f.max_hp * Centipede.mend_health_percent / 100;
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
    var yard = try world_file.parse(burrow_yard);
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
    const rise_ticks = ticksOf(centipede.rise_time);
    for (1..rise_ticks + 1) |i| {
        advance(&g, 1, .{}, area);
        try std.testing.expect(f.centipedePose().sink <= depth);
        depth = f.centipedePose().sink;
        if (i == ticksOf(centipede.writhe_time / 2)) {
            try std.testing.expect(distXZ(c.body[centipede.middle], c.body[centipede.middle + 1]) > distXZ(front, back) + 0.5);
        }
    }
    try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);
    for ([_]centipede.End{ .front, .back }, heads) |end, start| try std.testing.expect(distXZ(start, c.body[end.index(0)]) > 0.4);
    try std.testing.expect(f.centipedePose().split and f.pace > 0);
    for (centipede.End.front.index(0)..centipede.End.front.half() - 1) |i| try std.testing.expect(distXZ(c.body[i], c.body[i + 1]) <= centipede.spacing + 0.0001);
    advance(&g, ticksOf(centipede.writhe_time) - rise_ticks + 1, .{}, area);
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
    try std.testing.expectEqual(hit_buildup, g.traveler.ailments.bleed.buildup.fraction);
    try std.testing.expect(!g.traveler.ailments.bleed.active());
    g.receiveHit(null, 0, v(1, 0, 0), true, .{ .bleed = bleed }, area);
    try std.testing.expectEqual(bleed.duration, g.traveler.ailments.bleed.remaining);
    const before = g.traveler.hp;
    for (0..ticksOf(bleed.duration) + 2) |_| g.sufferBleeding();
    try std.testing.expect(!g.traveler.ailments.bleed.active());
    try std.testing.expectEqual(@as(f32, bleed.per_second * bleed.duration), @as(f32, @floatFromInt(before - g.traveler.hp)));
    var drops: usize = 0;
    for (g.fx.particles) |p| drops += @intFromBool(p.kind == .bleed and p.life > 0);
    try std.testing.expect(drops % fx.Effects.spurt_drops == 0 and drops >= fx.Effects.spurt_drops * @as(usize, @intFromFloat(bleed.duration / Game.heartbeat)));
}

test "spines stop at solid cover and remain spent after contact" {
    const area = try arena.testArena();
    defer area.destroy();
    const gate = area.gates()[0];
    var g = Game.with(.{ .pos = v(arena.pillar_x, gate.y, gate.z + 1.5) }, area);
    g.clearFoes();
    g.spines.appendAssumeCapacity(.{ .flight = .{ .tip = v(g.pos.x, g.pos.y + torso_y, gate.z - 1.5), .dir = v(0, 0, 1) } });
    for (0..ticksOf(spine_blow.reach / Spine.speed + Spine.vanish)) |_| g.advanceSpines(g.pos, area, true);
    try std.testing.expectEqual(@as(u16, max_hp), g.traveler.hp);
    try std.testing.expectEqual(@as(usize, 0), g.spines.len);
    try std.testing.expect(g.fx.particles[0].kind == .spark and g.fx.particles[0].life > 0);

    g.spines.appendAssumeCapacity(.{ .flight = .{ .tip = v(g.pos.x, g.pos.y + torso_y, g.pos.z + 1), .dir = v(0, 0, -1) } });
    g.face = v(0, 0, 1);
    g.guard = true;
    for (0..ticksOf(spine_blow.reach / Spine.speed + Spine.vanish)) |_| g.advanceSpines(g.pos, area, true);
    try std.testing.expectEqual(@as(u16, max_hp), g.traveler.hp);
    try std.testing.expectEqual(hero_action.max_stamina - block_cost, g.traveler.stamina);
    try std.testing.expectEqual(@as(usize, 0), g.spines.len);
}

test "a thrusting spitter cannot launch from the far side of a thin wall" {
    var yard = try world_file.parse("version: 1\nname: Spine lane\nfloor: 12 12\nstart: 0 2 180\nat: wall 0 0 0 1 w=1.8 d=0.2 top=1.5\n");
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
    var yard = world_file.World{};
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
    try std.testing.expect(g.current.action == .parry and !g.guard and !g.parryActive());
    advance(&g, 6, .{}, area);
    try std.testing.expect(g.parryActive());
    advance(&g, 16, .{}, area);
    try std.testing.expect(g.parryActive());
    g.update(.{ .guard = true }, area);
    try std.testing.expect(g.current.action == .parry and !g.guard and !g.parryActive());
    advance(&g, 26, .{ .guard = true }, area);
    try std.testing.expect(g.current.action == .idle and g.guard and !g.parryActive());

    g = duel(area);
    g.update(.{ .guard = true }, area);
    try std.testing.expectEqual(Feedback.block, g.feel.feedback);
}

test "light stagger uses max health on both sides and clears only the broken meter" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.golem, 4, area);
    defer g.deinit();
    const f = &g.foes[0];
    f.windUp(0);
    f.hp = 100;
    g.traveler.hp = 150;
    g.start(.heavy);
    g.queue.action = .roll;
    g.queue.time = hero_action.queue_window;
    g.receiveHit(null, 70, zero, false, .{}, area);
    g.landWeaponHit(0, light_strike.hit, 25, f.ownBody(), g.face, .hit, area);
    try std.testing.expect(g.current.action == .heavy and g.queue.action == .roll);
    try std.testing.expect(f.state == .windup and f.hp == 75);
    g.landWeaponHit(0, light_strike.hit, 5, f.ownBody(), g.face, .hit, area);
    try std.testing.expectEqual(FoeState.stagger, f.state);
    try std.testing.expectEqual(stagger_time, f.timer);
    try std.testing.expectEqual(2 * light_strike.hit.stun, f.stun);
    try std.testing.expectEqual(0, f.poise.active_damage);
    try std.testing.expectEqual(70, g.traveler.poise.active_damage);
    advance(&g, ticksOf(hurt_flash) + 1, .{}, area);
    try std.testing.expect(g.vulnerable() and f.state != .stagger);
    g.receiveHit(null, 5, zero, false, .{}, area);
    try std.testing.expect(g.current.action == .stagger and g.queue.action == .idle);
    try std.testing.expectEqual(stagger_time, g.current.duration);
    advance(&g, ticksOf(stagger_time), .{}, area);
    try std.testing.expect(g.current.action == .idle and !g.vulnerable());
}

test "expired hits cannot interrupt a later action and a full stun wins on the same hit" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.golem, 4, area);
    defer g.deinit();
    const f = &g.foes[0];
    g.traveler.tips.damage.seen = true;
    g.receiveHit(null, 70, zero, false, .{}, area);
    g.landWeaponHit(0, light_strike.hit, 25, f.ownBody(), g.face, .hit, area);
    advance(&g, combat.Poise.duration, .{}, area);
    f.windUp(0);
    g.start(.swing);
    g.receiveHit(null, 5, zero, false, .{}, area);
    g.landWeaponHit(0, light_strike.hit, 5, f.ownBody(), g.face, .hit, area);
    try std.testing.expect(g.current.action == .swing and f.state == .windup);
    f.stun = f.stunThreshold() - heavy_strike.hit.stun;
    g.landWeaponHit(0, heavy_strike.hit, 25, f.ownBody(), g.face, .heavy_hit, area);
    try std.testing.expect(f.state == .stunned and f.poise.active_damage == 0);
}

test "a stunned foe cannot act, takes extra damage, and stands once its bar drains" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    game_fixture.sturdy(&g.foes[0]);
    game_fixture.parryDuelHit(&g, area);
    const foe = &g.foes[0];
    const stun = foe.stun;
    g.strike(0, .swing, g.foes[0].ownBody(), area);
    try std.testing.expectEqual(FoeState.stunned, foe.state);
    try std.testing.expectEqual(@as(u8, game_fixture.sturdy_hp - light_strike.damage * stun_damage), foe.hp);
    try std.testing.expectEqual(stun, foe.stun);
    const stunned_for = ticksOf(foe.stunLevel() * stun_time);
    advance(&g, stunned_for - 2, .{}, area);
    try std.testing.expect(foe.state == .stunned and foe.stun > 0 and g.traveler.hp == max_hp);
    advance(&g, 4, .{}, area);
    try std.testing.expect(foe.state != .stunned and foe.stun == 0 and foe.stuns == 1);
}

test "heavy blows build more stun for their damage than light ones" {
    try std.testing.expect(heavy_strike.hit.stun / @as(f32, heavy_strike.damage) > light_strike.hit.stun / @as(f32, light_strike.damage));
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneSlime(.golem, area);
    const foe = &g.foes[0];
    g.strike(0, .heavy, g.foes[0].ownBody(), area);
    try std.testing.expectEqual(heavy_strike.hit.stun, foe.stun);
    g.strike(0, .swing, g.foes[0].ownBody(), area);
    try std.testing.expectApproxEqAbs(heavy_strike.hit.stun + light_strike.hit.stun, foe.stun, 1e-6);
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
    try std.testing.expect(tome.update(&g, .{ .menu = .{ .tome = true }, .pointer = pointer }, size, &.{}, 0.2));
    try std.testing.expect(!g.traveler.tips.sword.active and g.traveler.tips.sword.waiting_for_equip);

    tome = .{ .page = .equipment, .gear = .{ .slot = 2 } };
    for (0..2) |_| try std.testing.expect(!tome.update(&g, .{ .menu = .{ .confirm = true }, .pointer = pointer }, size, &.{}, 0.2));
    try std.testing.expectEqual(Weapon.sword, g.traveler.loadout.wielded(.left).?);
    try std.testing.expect(!g.traveler.tips.sword.active);
    try std.testing.expect(tome.update(&g, .{ .menu = .{ .tome = true }, .pointer = pointer }, size, &.{}, 0.2));
    try std.testing.expect(g.traveler.tips.sword.active and !g.traveler.tips.sword.waiting_for_equip);
    try std.testing.expectEqual(progression.Hand.left, g.traveler.tips.sword.hand.?);
    try std.testing.expect(hud.stepSwordTip(&g, .{ .confirm = true }, pointer, size, 0.2));

    g.update(.{ .guard_pressed = true }, area);
    try std.testing.expect(g.current.action == .swing and g.current.left and g.current.weapon == .sword);
    advance(&g, ticksOf(hero_action.attack_time + action_recovery_delay) + 1, .{}, area);
    g.update(.{ .parry = true }, area);
    try std.testing.expect(g.current.action == .heavy and g.current.left and g.current.weapon == .sword);
    try std.testing.expect(tome.update(&g, .{ .menu = .{}, .pointer = pointer }, size, &.{}, 0.2));
    try std.testing.expect(!g.traveler.tips.sword.active);
}

test "bow and buckler tips pause once per pickup and dismiss separately" {
    const hud = @import("hud.zig");
    var g = Game{};
    g.restoreCharacter(.new_game);
    g.acquire(.one(.arrows));
    try std.testing.expect(!g.tutorialPauses());
    var loot = Loot.one(.bow);
    loot.set(.buckler, 1);
    g.acquire(loot);
    inline for (.{ Game.Tutorial.bow, Game.Tutorial.buckler }) |tip| {
        try std.testing.expectEqual(tip, g.tutorial(true).?);
        try std.testing.expect(hud.stepTutorialTip(&g, .{}, .zero(), hud.View.reference, hud.ui_fade / 2));
        try std.testing.expectEqual(tip, g.tutorial(false).?);
        try std.testing.expect(g.tipOpacity() > 0 and g.tipOpacity() < 1);
        try std.testing.expect(hud.stepTutorialTip(&g, .{}, .zero(), hud.View.reference, hud.ui_fade));
        try std.testing.expect(hud.stepTutorialTip(&g, .{ .confirm = true }, .zero(), hud.View.reference, hud.ui_fade / 2));
        try std.testing.expect(g.tipOpacity() > 0 and g.tipOpacity() < 1);
        _ = hud.stepTutorialTip(&g, .{}, .zero(), hud.View.reference, hud.ui_fade);
    }
    try std.testing.expect(!g.tutorialPauses());
    g.acquire(loot);
    try std.testing.expect(!g.tutorialPauses());
}

test "first pickups stack, repeat toasts stack by item and both expire independently" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.acquire(.one(.cracked_fragment));
    g.advanceNotices(1);
    g.acquire(.one(.sword));
    try std.testing.expectEqual(@as(usize, 2), g.traveler.loot_notices.popups.len);
    g.traveler.tips.sword = .{};
    g.acquire(.one(.cracked_fragment));
    g.acquire(.one(.sword));
    g.acquire(.one(.cracked_fragment));
    try std.testing.expect(!g.traveler.tips.sword.active);
    try std.testing.expectEqual(3 * cracked_fragment_value, g.traveler.fragments);
    try std.testing.expectEqual(@as(usize, 2), g.traveler.loot_notices.toasts.len);
    try std.testing.expectEqual(@as(u16, 2), g.traveler.loot_notices.toasts.constSlice()[0].count);
    try std.testing.expectEqual(@as(u16, 1), g.traveler.loot_notices.toasts.constSlice()[1].count);

    g.advanceNotices(LootNotices.duration - LootNotices.fade / 2 - 1);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), g.traveler.loot_notices.popups.constSlice()[0].opacity(g.traveler.loot_notices.time), 0.001);
    g.advanceNotices(1 - LootNotices.fade);
    try std.testing.expectEqual(Item.sword, g.traveler.loot_notices.popups.constSlice()[0].item);
    try std.testing.expectEqual(@as(usize, 2), g.traveler.loot_notices.toasts.len);
    g.advanceNotices(1);
    try std.testing.expect(g.traveler.loot_notices.popups.len == 0 and g.traveler.loot_notices.toasts.len == 0);
    try std.testing.expectEqual(@as(f32, 0), g.traveler.loot_notices.time);
    g.acquire(.one(.cracked_fragment));
    try std.testing.expect(g.traveler.loot_notices.popups.len == 0 and g.traveler.loot_notices.toasts.len == 1);
}

test "a fragment loot notice records only the credit that fits in the wallet" {
    var g = Game{ .traveler = .{ .fragments = std.math.maxInt(u16) - 5 } };
    defer g.deinit();
    g.acquire(.one(.cracked_fragment));
    try std.testing.expectEqual(std.math.maxInt(u16), g.traveler.fragments);
    try std.testing.expectEqual(@as(u32, 5), g.traveler.loot_notices.popups.constSlice()[0].fragments);
    g.acquire(.one(.cracked_fragment));
    try std.testing.expectEqual(@as(usize, 0), g.traveler.loot_notices.toasts.len);
}

test "the traveler crosses maps whole with a waiting gear swap applied" {
    const area = try arena.testArena();
    defer area.destroy();
    var surface = Game.with(.{ .hp = 1, .fragments = 7, .arrows = 3, .last_stand_spent = true }, area);
    defer surface.deinit();
    var swapped = surface.traveler.loadout;
    swapped.cycle(.right);
    surface.pending_loadout = swapped;
    var cave = Game.fresh(area);
    defer cave.deinit();
    cave.takeTraveler(&surface);
    var expected = surface.traveler;
    expected.loadout = swapped;
    try std.testing.expectEqualDeep(expected, cave.traveler);
    try std.testing.expectEqual(null, cave.pending_loadout);
}

test "pickup popups and timed toasts follow the traveler across maps" {
    const area = try arena.testArena();
    defer area.destroy();
    var surface = Game.fresh(area);
    surface.time = 60;
    surface.acquire(.default);
    surface.advanceNotices(0.5);
    surface.acquire(.default);
    surface.advanceNotices(0.5);
    surface.traveler.loot_notices.dismissPopup();

    var cave = Game.fresh(area);
    cave.takeTraveler(&surface);
    const popup = cave.traveler.loot_notices.popups.constSlice()[0];
    const toast = cave.traveler.loot_notices.toasts.constSlice()[0];
    try std.testing.expectEqual(@as(f32, 1), cave.traveler.loot_notices.time - popup.at);
    try std.testing.expectEqual(@as(f32, 0.5), cave.traveler.loot_notices.time - toast.at);
    cave.advanceNotices(LootNotices.fade / 2);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), popup.opacity(cave.traveler.loot_notices.time), 0.001);
    cave.advanceNotices(LootNotices.fade);
    try std.testing.expect(cave.traveler.loot_notices.popups.len == 0 and cave.traveler.loot_notices.toasts.len == 1);
    cave.traveler.loot_notices.dismissPopup();
    cave.advanceNotices(LootNotices.fade);
    try std.testing.expectEqual(@as(usize, 1), cave.traveler.loot_notices.toasts.len);
    cave.advanceNotices(LootNotices.duration);
    try std.testing.expect(cave.traveler.loot_notices.toasts.len == 0);
    cave.acquire(.default);
    try std.testing.expect(cave.traveler.loot_notices.popups.len == 0 and cave.traveler.loot_notices.toasts.len == 1);
}

test "ranged hits wake night sleepers and restart pursuit beyond normal sight range" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1) }, area);
    defer g.deinit();
    g.vision.setPhase(vision.midnight, null);
    g.target = 0;
    const f = &g.foes[0];
    f.* = .spawn(.pib, v(0, 0, 8));
    for (0..ticksOf(1)) |_| g.advanceFoe(f, area);
    try std.testing.expectEqual(@as(f32, 1), f.sleep_weight);
    g.aimBow();
    g.fireArrow(&quick_shot, area);
    for (0..ticksOf(0.5)) |_| g.advanceArrows(area, true);
    try std.testing.expectEqual(8, f.max_hp - f.hp);
    try std.testing.expect(f.state == .stagger);
    for (0..ticksOf(stagger_time)) |_| g.advanceFoe(f, area);
    try std.testing.expect(f.hp < f.max_hp and f.state == .chase);
    g.advanceFoe(f, area);
    try std.testing.expect(f.pos.z < 8);

    g.current.weapon = .wand;
    f.* = .spawn(.spine_spitter, v(0, 0, 4));
    for (0..ticksOf(1)) |_| g.advanceFoe(f, area);
    try std.testing.expectEqual(@as(f32, 1), f.sleep_weight);
    g.dischargeArc(false, area);
    try std.testing.expect(f.state == .stagger);
    for (0..ticksOf(stagger_time)) |_| g.advanceFoe(f, area);
    try std.testing.expect(f.hp < f.max_hp and f.state == .chase);

    f.* = .spawn(.golem, v(0, 0, 8));
    f.headHome();
    f.return_left = return_timeout;
    g.fireBolt(area);
    for (0..ticksOf(1)) |_| g.advanceFirebolts(area, true);
    try std.testing.expect(f.hp < f.max_hp and f.state == .chase and f.return_left == 0);
    g.advanceFoe(f, area);
    try std.testing.expect(f.state != .returning and f.state != .idle);
}

test "bow arrows keep bow scaling after a weapon swap and stop at the closest target or stone" {
    for ([_]bool{ false, true }) |blocked| {
        var map = world_file.World{};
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
        g.traveler.loadout.put(.right, 1, .mace);
        var stopped = false;
        for (0..ticksOf(1)) |_| {
            g.advanceArrows(area, true);
            for (g.shots.constSlice()) |arrow| stopped = stopped or arrow.flight.stopped != null;
        }
        try std.testing.expect(stopped and g.shots.len == 0);
        try std.testing.expectEqual(g.foes[0].max_hp, g.foes[0].hp);
        try std.testing.expectEqual(FoeState.idle, g.foes[0].state);
        try std.testing.expectEqual(if (blocked) FoeState.idle else FoeState.stagger, g.foes[1].state);
        try std.testing.expectEqual(g.foes[1].max_hp - if (blocked) @as(u8, 0) else 2 * charged_shot.weight.damage, g.foes[1].hp);
    }
}

test "bow at full draw points the nocked shaft through a locked foe above the hero" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1), .loadout = progression.Loadout{ .right_slot = 1 } }, area);
    g.foes[0] = .spawn(.bloat, v(0, 0, 4));
    g.foes[0].pos.y += 2;
    g.target = 0;
    g.start(.charged_shot);
    g.current.timer = charged_shot.weight.time * (1 - charged_shot.weight.contact);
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
    var map = world_file.World{};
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
    g.current.weapon = .wand;
    g.fireBolt(area);
    for (0..ticksOf(0.5)) |_| g.advanceFirebolts(area, true);
    try std.testing.expectEqual(@as(u8, 0), g.foes[0].hp);
}

test "bow ammo survives an interrupted draw, a crystal rest and rising after death" {
    var map = world_file.World{};
    defer map.deinit();
    try crystalTestWorld(&map);
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.with(.{ .arrows = 3, .loadout = progression.Loadout{ .right_slot = 1 } }, area);
    g.update(.{ .heavy = true }, area);
    try std.testing.expectEqual(Action.charged_shot, g.current.action);
    g.start(.stagger);
    advance(&g, ticksOf(stagger_time) + 1, .{}, area);
    try std.testing.expect(g.traveler.arrows == 3 and g.shots.len == 0);
    try restUntilRenewed(&g, area);
    try std.testing.expectEqual(@as(u8, 3), g.traveler.arrows);
    g.die(area);
    g.rise(area);
    try std.testing.expect(g.traveler.arrows == 3 and g.weapon() == .bow);
}

test "Firebolt retains its staff potency after a hand swap and stops at stone or the nearest foe" {
    for ([_]bool{ false, true }) |blocked| {
        var map = world_file.World{};
        defer map.deinit();
        if (blocked) _ = try map.add(.{ .kind = .wall, .x = 0, .z = 2, .shape = .{ .w = 2, .d = 0.45, .top = 2 } });
        const area = try loadedArena(&map);
        defer area.destroy();
        var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1), .stats = Stats{ .intelligence = 24 } }, area);
        g.current.weapon = .wand;
        g.fireBolt(area);
        const wand_damage = g.firebolts.constSlice()[0].damage;
        g.firebolts.len = 0;
        g.traveler.loadout.put(.right, 0, .staff);
        g.current.weapon = .staff;
        g.fireBolt(area);
        const damage = g.firebolts.constSlice()[0].damage;
        try std.testing.expect(damage > wand_damage);
        try std.testing.expect(damage > (Stats{}).weaponDamage(.staff, hero_action.firebolt.damage.staff));
        g.traveler.loadout.cycle(.right);
        g.traveler.stats = .{};
        g.foes[0] = .spawn(.golem, v(0, 0, 6));
        g.foes[1] = .spawn(.golem, v(0, 0, 4));
        for (0..ticksOf(1)) |_| g.advanceFirebolts(area, true);
        try std.testing.expectEqual(@as(usize, 0), g.firebolts.len);
        try std.testing.expectEqual(g.foes[0].max_hp, g.foes[0].hp);
        try std.testing.expectEqual(g.foes[1].max_hp - if (blocked) @as(u8, 0) else @as(u16, @intFromFloat(damage)), g.foes[1].hp);
    }
}

test "crystal gains, spells and loadout survive death while carried fragments go to the bud" {
    var map = world_file.World{};
    defer map.deinit();
    try crystalTestWorld(&map);
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    const spare = 11;
    g.traveler.fragments = spare;
    var priced = g.traveler.passives;
    for (0..2) |_| {
        g.traveler.fragments += priced.price();
        priced.unspent += 1;
    }
    try std.testing.expect(!g.allocatePassive(.strength) and !g.memorize(.firebolt));
    try restUntilRenewed(&g, area);
    while (!g.atCrystal()) g.update(.{}, area);
    const before = g.traveler.stats;
    try std.testing.expect(g.allocatePassive(.strength));
    try std.testing.expect(g.allocatePassive(.vitality));
    try std.testing.expect(g.traveler.stats.maxHp() > before.maxHp());
    try std.testing.expect(g.memorize(.firebolt));
    try std.testing.expect(g.allotFlasks(1));
    g.traveler.loadout.put(.right, 0, .mace);
    g.die(area);
    try std.testing.expectEqual(@as(u16, 0), g.character().fragments);
    g.rise(area);
    try std.testing.expectEqual(@as(u16, spare), g.localBud().?.fragments);
    try std.testing.expectEqual(Weapon.mace, g.weapon());
    try std.testing.expectEqual(progression.Spell.firebolt, g.traveler.memorized.?);
    try std.testing.expectEqual(@as(u8, 1), g.flaskCharges(.life));
    try std.testing.expectEqual(@as(u8, 2), g.flaskCharges(.mana));
    try std.testing.expect(g.traveler.passives.has(.strength) and g.traveler.passives.has(.vitality));
    try std.testing.expectEqual(g.traveler.stats.maxHp(), g.traveler.hp);
}

test "a Crystalline Bud returns fragments once on interact without interrupting a swing" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    const fallen = v(-3, 0, -3);
    g.pos = fallen;
    g.traveler.fragments = 40;
    g.traveler.hp = 1;
    g.receiveHit(null, 1, v(1, 0, 0), true, .{}, area);
    try std.testing.expectEqual(fallen, g.localBud().?.pos);
    try std.testing.expectEqual(@as(u16, 0), g.traveler.fragments);
    g.rise(area);
    g.clearFoes();
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(u16, 0), g.traveler.fragments);
    g.pos = fallen.add(v(0.8, 0, 0));
    advance(&g, ticksOf(crystalline_bud.grow_time), .{}, area);
    try std.testing.expectEqual(@as(u16, 0), g.traveler.fragments);
    try std.testing.expect(g.reachable(area).? == .crystalline_bud);
    g.update(.{ .attack = true }, area);
    try std.testing.expectEqual(Action.swing, g.current.action);
    const before = g.actionProgress();
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(Action.swing, g.current.action);
    try std.testing.expect(g.actionProgress() > before);
    try std.testing.expectEqual(@as(u16, 40), g.traveler.fragments);
    try std.testing.expect(g.traveler.bud == null and g.fading_bud.?.recovered);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(u16, 40), g.traveler.fragments);
}

test "a Crystalline Bud clears Mother Lantern and nearby foes on death and on rising" {
    var map = world_file.World{ .start = .{ .x = 0, .z = 8 } };
    defer map.deinit();
    _ = try map.add(.{ .kind = .mother_lantern, .x = 0, .z = 0 });
    _ = try map.add(.{ .kind = .golem, .x = 6, .z = 0 });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const boss = &g.foes[0];
    const guard = &g.foes[1];
    const home = guard.pos;
    guard.pos = v(-2, 0, -2);
    g.pos = boss.pos;
    g.traveler.fragments = 31;
    g.die(area);
    const nearby = g.localBud().?.pos;
    try std.testing.expect(area.fitsAt(nearby, arena.actor_radius));
    try std.testing.expect(distXZ(nearby, boss.pos) < 5);
    for (g.foes[0..2]) |*foe| {
        var bodies = foe.contacts();
        while (bodies.next()) |body| {
            const gap = if (foe == boss) crystalline_bud.reach + arena.actor_radius else arena.actor_radius;
            try std.testing.expect(distXZ(nearby, body.pos) >= body.radius + gap);
        }
    }
    g.rise(area);
    guard.pos = v(-5, 0, 0);
    g.pos = home;
    g.traveler.fragments = 19;
    g.die(area);
    try std.testing.expectEqual(home, g.localBud().?.pos);
    g.rise(area);
    const bud = g.localBud().?;
    try std.testing.expectEqual(home, guard.pos);
    try std.testing.expect(distXZ(home, bud.pos) >= guard.tune().girth + arena.actor_radius);
    try std.testing.expect(distXZ(home, bud.pos) < 2.3);
    g.pos = bud.pos;
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(u16, 19), g.traveler.fragments);
}

test "a fully occupied floor holds the fragments until the bud can grow" {
    var map = world_file.World{ .floor_w = 8, .floor_d = 8, .start = .{ .x = 0, .z = 0 } };
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    for (0..16) |i| {
        const x = @as(f32, @floatFromInt(i % 4)) * 2 - 3;
        const z = @as(f32, @floatFromInt(i / 4)) * 2 - 3;
        g.foes[i] = .spawn(.golem, v(x, 0, z));
    }
    g.traveler.fragments = 14;
    g.die(area);
    try std.testing.expect(g.localBud() == null);
    g.rise(area);
    try std.testing.expectEqual(@as(u16, 14), g.localBud().?.fragments);
    try std.testing.expectEqual(zero, g.localBud().?.pos);
}

test "a later death replaces the bud on clear ground or clears it with no Fragments" {
    var map = world_file.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .wall, .x = 3, .z = 4, .shape = .{ .w = 0.8, .d = 0.35, .top = 2 } });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.pos = v(-3, 0, -3);
    g.traveler.fragments = 40;
    g.die(area);
    const first = g.localBud().?.pos;
    g.rise(area);
    advance(&g, ticksOf(crystalline_bud.grow_time), .{}, area);
    const blocked = v(3, 0, 4);
    try std.testing.expect(!area.fitsAt(blocked, arena.actor_radius));
    g.pos = blocked;
    g.traveler.fragments = 7;
    g.die(area);
    const bud = g.localBud().?;
    try std.testing.expectEqual(@as(u16, 7), bud.fragments);
    try std.testing.expect(area.fitsAt(bud.pos, arena.actor_radius));
    try std.testing.expect(distXZ(blocked, bud.pos) <= 1.0);
    try std.testing.expectEqual(first, g.fading_bud.?.pos);
    try std.testing.expect(!g.fading_bud.?.recovered);
    g.rise(area);
    g.die(area);
    try std.testing.expect(g.traveler.bud == null);
}

test "resting moves the crystal seat clear of a returning fog door" {
    var map = world_file.World{};
    defer map.deinit();
    try crystalTestWorld(&map);
    const approach = map.start.z;
    map.start.z = 5;
    _ = try map.add(.{ .kind = .fog_door, .x = 0, .z = crystal_model.seat_gap, .shape = @import("jitter.zig").defaultShape(.fog_door), .boss = 1 });
    _ = try map.add(.{ .kind = .mother_lantern, .x = -10, .z = -10, .boss = 1 });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.defeat(&g.foes[area.firstSpawn(.mother_lantern).?], area);
    g.pos.z = approach;
    try game_fixture.restUntilRenewed(&g, area);
    try std.testing.expect(!area.gates()[0].fog.?.mist.cleared);
    try std.testing.expect(area.fitsAt(g.pos, arena.actor_radius));
    try std.testing.expectEqual(g.pos, g.respawn.?.pos);
    try std.testing.expectEqual(g.pos, g.resting.?.seat);
}

test "renewing a crystal moves the seat clear of a mended rock" {
    var map = world_file.World{};
    defer map.deinit();
    try crystalTestWorld(&map);
    const approach = map.start.z;
    map.start.z = 5;
    _ = try map.add(.{ .kind = .boulder, .x = 0, .z = crystal_model.seat_gap, .brittle = 1 });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    try std.testing.expectEqual(.broke, area.crackBoulder(0));
    g.pos.z = approach;
    g.hazards.root = hazard_model.root_time;
    try std.testing.expect(g.reachable(area) == null);
    g.hazards.tear();
    try game_fixture.restUntilRenewed(&g, area);
    try std.testing.expect(!area.dropBoulders()[0].broken());
    try std.testing.expect(area.fitsAt(g.pos, arena.actor_radius));
    try std.testing.expectEqual(g.pos, g.respawn.?.pos);
    g.update(.{}, area);
    try std.testing.expectEqual(g.pos, g.resting.?.seat);
}

test "resting at a crystal seats the hero, renews him under the curtain and rises on input once he can listen" {
    var w = world_file.World{};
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
    g.traveler.hp = 1;
    g.traveler.life_flasks = 0;
    g.traveler.mana_flasks = 0;
    g.traveler.ailments.poison.remaining = 3;
    g.traveler.ailments.bleed.remaining = 2;
    g.traveler.ailments.spurt = Game.heartbeat / 2;
    g.items.appendAssumeCapacity(.{ .pos = v(2, 0, 2), .born = 0, .dropped = true });
    const placed = g.items.len - 1;
    try std.testing.expectEqual(Reach{ .crystal = 0 }, g.reachable(area).?);
    g.climb = .{ .ladder = 0, .t = 0, .up = true };
    try std.testing.expect(g.reachable(area) == null);
    g.climb = null;
    g.current.action = .roll;
    try std.testing.expect(!std.meta.eql(g.reachable(area), @as(?Reach, .{ .crystal = 0 })));
    g.current.action = .idle;

    g.current.chain = hero_action.chain_window;
    g.update(.{ .interact = true, .guard = true }, area);
    try std.testing.expectEqual(@as(f32, 0), g.current.chain);
    try std.testing.expect(g.resting != null and g.reachable(area) == null and !g.guard);
    try std.testing.expectEqual(Respawn{ .pos = g.resting.?.seat, .face = g.resting.?.face_to }, g.respawn.?);
    advance(&g, ticksOf(rest_model.renew_time) - 2, .{ .interact = true, .move = v(1, 0, 0) }, area);
    const rest = g.resting.?;
    try std.testing.expect(!rest.renewed and rest.rising == null and rest.curtain() > 0.9);
    try std.testing.expectEqual(@as(i32, 1), g.traveler.hp);
    try std.testing.expectEqual(v(9, 0, 6), pib.pos);
    const foot = g.crystals.constSlice()[0].at.site().foot;
    try std.testing.expectApproxEqAbs(crystal_model.seat_gap, distXZ(g.pos, foot), 0.01);
    try std.testing.expect(rl.math.vector3DotProduct(g.face, calc.dirXZ(foot, g.pos)) < -0.999);

    advance(&g, 3, .{}, area);
    try std.testing.expect(g.resting.?.renewed);
    try std.testing.expectEqual(g.traveler.stats.maxHp(), g.traveler.hp);
    try std.testing.expectEqual(starting_life_flasks, g.traveler.life_flasks);
    try std.testing.expectEqual(starting_mana_flasks, g.traveler.mana_flasks);
    try std.testing.expect(!g.poisoned());
    try std.testing.expect(!g.traveler.ailments.bleed.active() and g.traveler.ailments.spurt == 0);
    try std.testing.expectEqual(placed, g.items.len);
    try std.testing.expectEqual(home, pib.pos);
    try std.testing.expectEqual(pib.tune().hp, pib.hp);
    try std.testing.expectEqual(g.pos, g.respawn.?.pos);

    while (!g.resting.?.listening()) g.update(.{}, area);
    try std.testing.expect(g.crystals.constSlice()[0].glow > 0.99);
    g.update(.{ .move = v(1, 0, 0) }, area);
    try std.testing.expect(g.resting.?.rising != null);
    advance(&g, ticksOf(rest_model.curtain_down) - 2, .{}, area);
    try std.testing.expect(g.restCurtain() > 0.99 and g.seated() == 1 and g.portrait() != null);
    advance(&g, 3, .{}, area);
    try std.testing.expect(g.restCurtain() > 0.99 and g.seated() == 1 and g.portrait() == null);
    advance(&g, ticksOf(rest_model.leave_time - rest_model.curtain_down) + 1, .{}, area);
    try std.testing.expect(g.resting == null and g.seated() == 0);
    try std.testing.expect(g.crystals.constSlice()[0].glow < 1);
    advance(&g, ticksOf(rest_model.dim_time) + 1, .{}, area);
    try std.testing.expectEqual(@as(f32, 0), g.crystals.constSlice()[0].glow);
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
        g.die(area);
        g.rise(area);
        try std.testing.expect(g.state == .playing and area.fitsAt(g.pos, g.bodyRadius()));
        try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    }
}

test "a brief escape resets the leash timer and a sustained escape sends foes home wounded" {
    var map = world_file.World{ .floor_w = 64, .floor_d = 64 };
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
    var map = world_file.World{ .floor_w = 96, .floor_d = 96 };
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
    var map = world_file.World{ .floor_w = 96, .floor_d = 96 };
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

test "a bloat that gives up on getting home keeps its cruise height above the ground" {
    var map = world_file.World{ .floor_w = 96, .floor_d = 96 };
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    g.pos = v(-leash_radius * 2, 0, 0);
    var foe = Foe.spawn(.bloat, zero);
    const cruise = foe.pos.y;
    for ([_]f32{ leash_radius * 2, 0 }) |x| {
        foe.pos.x = x;
        foe.state = .returning;
        foe.return_left = tick;
        g.advanceFoe(&foe, area);
        try std.testing.expectEqual(FoeState.idle, foe.state);
        try std.testing.expectEqual(x, foe.home.x);
        foe.pos.x += 3;
        foe.state = .returning;
        foe.return_left = return_timeout;
        for (0..ticksOf(10)) |_| {
            g.advanceFoe(&foe, area);
            if (foe.state == .idle) break;
        }
        try std.testing.expectEqual(FoeState.idle, foe.state);
        try std.testing.expectApproxEqAbs(cruise, foe.pos.y, 0.001);
    }
}

test "starter weapon damage and fractional bonuses on separate foes" {
    const base = Stats{};
    try std.testing.expectEqual(500, base.maxHp());
    try std.testing.expectEqual(10, base.weaponDamage(.sword, light_strike.damage));
    try std.testing.expectEqual(15, base.weaponDamage(.sword, heavy_strike.damage));
    try std.testing.expectEqual(8, base.weaponDamage(.bow, quick_shot.weight.damage));
    try std.testing.expectEqual(24, base.weaponDamage(.bow, charged_shot.weight.damage));

    var imp_foe = Foe.spawn(.fire_imp, zero);
    for (0..4) |_| imp_foe.wound(base.weaponDamage(.sword, light_strike.damage));
    try std.testing.expectEqual(5, imp_foe.hp);
    imp_foe.wound(base.weaponDamage(.sword, light_strike.damage));
    try std.testing.expectEqual(0, imp_foe.hp);

    var stats = base;
    var first = Foe.spawn(.golem, zero);
    var second = Foe.spawn(.golem, zero);
    for (0..5) |_| {
        stats.modifiers.set(.melee_damage, 6);
        first.wound(stats.weaponDamage(.sword, light_strike.damage));
        stats.modifiers.set(.melee_damage, 8);
        second.wound(stats.weaponDamage(.sword, light_strike.damage));
    }
    try std.testing.expectEqual(53, first.max_hp - first.hp);
    try std.testing.expectEqual(54, second.max_hp - second.hp);
}

test "healing clears fractional damage only at full life and stun multiplies the whole hit" {
    var f = Foe.spawn(.golem, zero);
    f.wound(10.75);
    f.heal(5);
    f.wound(10.25);
    try std.testing.expectEqual(16, f.max_hp - f.hp);
    f.wound(10.75);
    f.heal(f.max_hp);
    f.state = .stunned;
    f.wound(10.75);
    try std.testing.expectEqual(21, f.max_hp - f.hp);
}

test "both starter sword attacks use dexterity and heavy weapons use strength" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .stats = Stats{ .dexterity = 30 } }, area);
    for ([_]Action{ .swing, .heavy }) |action| {
        const foe = &g.foes[0];
        foe.* = .spawn(.golem, zero);
        g.strike(0, action, g.foes[0].ownBody(), area);
        try std.testing.expectEqual(foe.max_hp - 2 * action.strike().?.damage, foe.hp);
    }
    try std.testing.expectEqual(3, g.traveler.stats.weaponDamage(.mace, 3));
    g.traveler.stats.strength = 30;
    try std.testing.expectEqual(6, g.traveler.stats.weaponDamage(.mace, 3));
}

test "mace and poleaxe use strength even for their light moves" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .stats = Stats{ .strength = 30, .dexterity = 10 } }, area);
    g.clearFoes();
    for ([_]Weapon{ .mace, .poleaxe }) |item| {
        g.traveler.loadout.put(.right, 0, item);
        g.current.action = .idle;
        g.traveler.stamina = g.traveler.stats.maxStamina();
        g.update(.{ .attack = true }, area);
        try std.testing.expectEqual(Action.swing, g.current.action);
        try std.testing.expectEqual(item, g.current.weapon);
        const weight = strikeWeight(item, .swing).?;
        try std.testing.expect(weight.time > light_strike.time);
        const foe = &g.foes[0];
        foe.* = .spawn(.golem, zero);
        g.strike(0, .swing, g.foes[0].ownBody(), area);
        try std.testing.expectEqual(foe.max_hp - 2 * weight.damage, foe.hp);
    }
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
        if (g.traveler.stats.rollsDrop(tuning(.pib).drop_odds.?, rolls.random())) expected += 1;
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
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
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

test "a flask survives a small hit but rolling or breaking poise interrupts it without spending a charge" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.clearFoes();
    g.traveler.hp = 150;
    const idle = @import("figure_pose.zig").heroRig(&g, area);
    g.update(.{ .drink_flask = true }, area);
    advance(&g, ticksOf(drink_time / 2), .{}, area);
    try std.testing.expectEqual(Flask.life, g.drinking.?);
    const sipping = @import("figure_pose.zig").heroRig(&g, area);
    try std.testing.expect(sipping.grip.y > idle.grip.y + 0.35 and sipping.flask.?.opacity > 0.8);
    g.update(.{ .roll = true }, area);
    try std.testing.expectEqual(Action.roll, g.current.action);
    try std.testing.expect(g.drinking == null);
    try std.testing.expect(@import("figure_pose.zig").heroRig(&g, area).flask == null);
    advance(&g, ticksOf(roll_time) + 1, .{}, area);
    try std.testing.expectEqual(@as(u16, 150), g.traveler.hp);
    try std.testing.expectEqual(starting_life_flasks, g.traveler.life_flasks);

    g.update(.{ .drink_flask = true }, area);
    g.receiveHit(null, 10, zero, false, .{}, area);
    try std.testing.expect(g.current.action == .drink and g.drinking == .life);
    try std.testing.expectEqual(@as(u8, @intCast(damage_tip_delay)), g.traveler.tips.damage.delay_ticks.?);
    advance(&g, ticksOf(hurt_flash) + 1, .{}, area);
    try std.testing.expect(g.vulnerable() and g.current.action == .drink);
    g.receiveHit(null, 65, zero, false, .{}, area);
    try std.testing.expectEqual(Action.stagger, g.current.action);
    try std.testing.expect(g.drinking == null);
    advance(&g, ticksOf(drink_time), .{}, area);
    try std.testing.expectEqual(@as(u16, 75), g.traveler.hp);
    try std.testing.expectEqual(starting_life_flasks, g.traveler.life_flasks);
}

test "the first close enemy shows the dodge tip before dealing damage" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = world_file.World{};
    defer map.deinit();
    try area.loadPlayable(&map, null);
    var g = Game.with(.{ .pos = zero }, area);
    defer g.deinit();
    g.foes[0] = .spawn(.pib, v(0, 0, -4));
    var driver = @import("driver.zig").Driver{};
    var phase: f32 = 0;
    const hp = g.traveler.hp;
    driver.run(&g, &phase, tick, .{}, false, &map, area);
    try std.testing.expectEqual(FoeState.chase, g.foes[0].state);
    try std.testing.expect(!g.traveler.tips.dodge.seen and !g.tutorialPauses());
    for (0..ticksOf(1.5)) |_| {
        if (g.traveler.tips.dodge.active) break;
        driver.run(&g, &phase, tick, .{}, false, &map, area);
    }
    try std.testing.expect(g.traveler.tips.dodge.seen and g.traveler.tips.dodge.active and g.tutorialPauses());
    try std.testing.expect(distXZ(g.pos, g.foes[0].pos) <= dodge_tip_range);
    try std.testing.expectEqual(hp, g.traveler.hp);
    const paused = g.time;
    driver.run(&g, &phase, tick, .{}, false, &map, area);
    try std.testing.expectEqual(paused, g.time);

    const hud = @import("hud.zig");
    const size = hud.View.reference;
    try std.testing.expect(hud.stepTutorialTip(&g, .{}, .zero(), size, 0.075));
    try std.testing.expect(g.traveler.tips.dodge.opacity > 0 and g.traveler.tips.dodge.opacity < 1);
    try std.testing.expect(hud.stepTutorialTip(&g, .{}, .zero(), size, 0.075));
    try std.testing.expect(hud.stepTutorialTip(&g, .{ .confirm = true }, .zero(), size, 0.075));
    try std.testing.expect(!g.traveler.tips.dodge.active and g.traveler.tips.dodge.opacity > 0 and g.tutorialPauses());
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
    const initial_hp = g.traveler.hp;
    g.loseHealth(0);
    try std.testing.expect(!g.traveler.tips.damage.active and !g.traveler.tips.damage.seen);
    g.receiveHit(null, 2, zero, false, .{}, area);
    try std.testing.expectEqual(initial_hp - 2, g.traveler.hp);
    try std.testing.expect(!g.traveler.tips.damage.active and !g.tutorialPauses());

    const hud = @import("hud.zig");
    const size = hud.View.reference;
    try std.testing.expect(!hud.stepTutorialTip(&g, .{ .confirm = true }, .zero(), size, 0.15));
    for (0..damage_tip_delay - 1) |i| {
        if (i == damage_tip_delay / 2) g.loseHealth(1);
        driver.run(&g, &phase, tick, .{}, false, null, area);
        try std.testing.expect(!g.tutorialPauses() and g.traveler.tips.damage.opacity == 0);
    }
    try std.testing.expectEqual(Action.idle, g.current.action);
    try std.testing.expectApproxEqAbs((damage_tip_delay - 1) * tick, g.time, 0.0001);
    driver.run(&g, &phase, tick, .{}, false, null, area);
    try std.testing.expect(g.traveler.tips.damage.active and g.traveler.tips.damage.seen and g.tutorialPauses());
    try std.testing.expect(hud.stepTutorialTip(&g, .{}, .zero(), size, 0.15));
    const time = g.time;
    const timer = g.current.timer;
    const paused_phase = phase;
    driver.run(&g, &phase, 1, .{ .drink_flask = true }, true, null, area);
    try std.testing.expectEqual(time, g.time);
    try std.testing.expectEqual(timer, g.current.timer);
    try std.testing.expectEqual(paused_phase, phase);
    try std.testing.expect(hud.stepTutorialTip(&g, .{ .confirm = true }, .zero(), size, 0.075));
    try std.testing.expect(!g.traveler.tips.damage.active and g.traveler.tips.damage.opacity > 0 and g.tutorialPauses());
    try std.testing.expect(!hud.stepTutorialTip(&g, .{}, .zero(), size, 0.15));
    g.loseHealth(1);
    advance(&g, damage_tip_delay + 1, .{}, area);
    try std.testing.expect(!g.traveler.tips.damage.active and !g.tutorialPauses());
}

test "Evergreen capstone recovers a quarter of hit damage over time alongside life regeneration" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    try withNodes(&g, &.{.evergreen});
    const initial = g.traveler.hp;
    g.receiveHit(null, 200, v(1, 0, 0), false, .{}, area);
    try std.testing.expectEqual(initial - 200, g.traveler.hp);
    const ordinary_per_second: u16 = @intFromFloat(g.traveler.stats.modifier(.life_regen));
    advance(&g, ticksOf(1.5), .{}, area);
    try std.testing.expect(g.traveler.hp > initial - 200 + ordinary_per_second);
    g.receiveHit(null, 100, v(1, 0, 0), false, .{}, area);
    advance(&g, ticksOf(1.5) + 1, .{}, area);
    try std.testing.expectEqual(@as(u32, 100), g.traveler.evergreen.active_damage);
    try std.testing.expectEqual(initial - 300 + 3 * ordinary_per_second + 62, g.traveler.hp);
    advance(&g, ticksOf(1.5) + 2, .{}, area);
    try std.testing.expectEqual(initial - 300 + 9 * ordinary_per_second / 2 + 75, g.traveler.hp);
    g.loseHealth(5);
    try std.testing.expectEqual(@as(u32, 0), g.traveler.evergreen.active_damage);
}

test "Earthshaker capstone extends a stun caused by the traveler" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    try withNodes(&g, &.{.earthshaker});
    g.foes[0] = .spawn(.golem, v(0, 0, 4));
    const foe = &g.foes[0];
    g.dazeFoe(foe, foe.stunThreshold());
    for (0..ticksOf(stun_time) + 1) |_| foe.settleStun();
    try std.testing.expectEqual(FoeState.stunned, foe.state);
    for (0..ticksOf(stun_time / 2)) |_| foe.settleStun();
    try std.testing.expectEqual(FoeState.chase, foe.state);
}

test "Bastion and Last Stand capstones use a held guard and replenish at a crystal" {
    var w = world_file.World{};
    defer w.deinit();
    try crystalTestWorld(&w);
    const area = try loadedArena(&w);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    try withNodes(&g, &.{ .bastion, .last_stand });
    g.traveler.loadout.left = .{ .buckler, .empty };
    g.traveler.stamina = 50;
    g.update(.{ .guard = true }, area);
    try std.testing.expect(g.guard);
    try std.testing.expectApproxEqAbs(50 + g.traveler.stats.staminaRegen(false) * tick, g.traveler.stamina, 0.0001);

    const away = g.face.negate();
    g.receiveHit(null, 5, away, false, .{}, area);
    try std.testing.expect(g.traveler.rest > 0);
    g.traveler.hp = 2;
    g.traveler.stamina = 4;
    g.foes[0] = .spawn(.golem, offset(g.pos, g.face, 5));
    g.setTarget(0);
    g.receiveHit(null, 5, away, false, .{}, area);
    try std.testing.expectEqual(@as(?usize, 0), g.target);
    g.clearFoes();
    try std.testing.expectEqual(@as(u16, 1), g.traveler.hp);
    try std.testing.expect(g.traveler.last_stand_spent and !g.vulnerable());
    try std.testing.expectEqual(Action.idle, g.current.action);
    try std.testing.expectEqual(@as(f32, 0), g.traveler.rest);
    g.loseHealth(5);
    try std.testing.expectEqual(@as(u16, 1), g.traveler.hp);
    advance(&g, ticksOf(Capstone.last_stand_seconds) + 1, .{}, area);
    try std.testing.expect(g.vulnerable());
    g.receiveHit(null, 25, v(1, 0, 0), true, .{}, area);
    try std.testing.expectEqual(.dead, g.state);
    g.rise(area);
    try std.testing.expect(g.traveler.last_stand_spent);
    g.sit(0, area);
    g.renew(area);
    try std.testing.expect(!g.traveler.last_stand_spent);
    g.traveler.hp = 2;
    g.loseHealth(5);
    try std.testing.expectEqual(@as(u16, 1), g.traveler.hp);
}

test "Windrunner capstone spends half as much on a sprint and recovers on the first stopped tick" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero }, area);
    defer g.deinit();
    g.clearFoes();
    try withNodes(&g, &.{.windrunner});
    const initial = g.traveler.stamina;
    const run = Input{ .move = v(1, 0, 0), .run = true };
    g.traveler.rest = action_recovery_delay;
    advance(&g, 12, run, area);
    const spent = hero_action.run_cost * g.traveler.stats.factor(.sprint_cost) * windrunner_cost_scale * 12 * tick;
    try std.testing.expectApproxEqAbs(initial - spent, g.traveler.stamina, 0.001);
    g.update(.{}, area);
    try std.testing.expectApproxEqAbs(initial - spent + g.traveler.stats.staminaRegen(false) * tick, g.traveler.stamina, 0.001);
}

test "Deadeye capstone speeds up quick and charged arrows without changing their shot type" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero }, area);
    defer g.deinit();
    g.clearFoes();
    try withNodes(&g, &.{.deadeye});
    g.bow_direction = v(0, 0, -1);
    for ([_]*const BowShot{ &quick_shot, &charged_shot }) |shot| {
        g.fireArrow(shot, area);
        const arrow = &g.shots.slice()[g.shots.len - 1];
        try std.testing.expectEqual(shot, arrow.shot);
        _ = arrow.advance(&.{}, area);
        const before = arrow.flight.distance;
        _ = arrow.advance(&.{}, area);
        try std.testing.expectApproxEqAbs(shot.speed * deadeye_speed_scale * tick, arrow.flight.distance - before, 0.0001);
    }
}

test "Wellspring capstone recovers mana through the Firebolt windup and held charge" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .loadout = progression.Loadout{ .right = .{ .wand, .empty } }, .memorized = .firebolt }, area);
    defer g.deinit();
    g.clearFoes();
    try withNodes(&g, &.{.wellspring});
    g.traveler.mana = g.castManaCost(true);
    g.update(.{ .heavy = true, .heavy_held = true }, area);
    try std.testing.expectEqual(Action.cast, g.current.action);
    try std.testing.expectApproxEqAbs(g.traveler.stats.manaRegen() * tick, g.traveler.mana, 0.0001);
    advance(&g, ticksOf(hero_action.cast_time), .{ .heavy_held = true }, area);
    try std.testing.expectEqual(Charge.Phase.held, g.current.charge.?.phase);
    const mana = g.traveler.mana;
    g.update(.{ .heavy_held = true }, area);
    try std.testing.expectApproxEqAbs(mana + g.traveler.stats.manaRegen() * tick, g.traveler.mana, 0.0001);
}

test "expanded passive nodes affect life regeneration dodge and Firebolt" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{}, area);
    g.clearFoes();
    var traveler = progression.Character{ .memorized = .firebolt };
    traveler.loadout.right = .{ .wand, .empty };
    traveler.tree = try game_fixture.treeWith(&.{ .mending, .quickstep, .short_incantation, .conservation });
    g.restoreCharacter(traveler);

    g.traveler.hp -= 10;
    advance(&g, ticksOf(1) + 1, .{}, area);
    try std.testing.expectEqual(g.traveler.stats.maxHp() - 5, g.traveler.hp);
    g.start(.roll);
    try std.testing.expectApproxEqAbs(g.traveler.stats.maxStamina() - hero_action.roll_cost * 0.94, g.traveler.stamina, 0.001);
    g.current.timer = g.current.duration * (1 - hero_action.roll_recovery_start - 0.01);
    try std.testing.expect(!g.vulnerable());

    g.endAction();
    const mana = g.traveler.mana;
    g.start(.cast);
    try std.testing.expectApproxEqAbs(hero_action.cast_time * 0.95, g.current.duration, 0.001);
    try std.testing.expectApproxEqAbs(mana - hero_action.firebolt.mana * 0.95, g.traveler.mana, 0.001);
}

test "the first damage popup waits for a second stagger to finish" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.clearFoes();
    g.receiveHit(null, 75, zero, false, .{}, area);
    try std.testing.expectEqual(Action.stagger, g.current.action);
    advance(&g, ticksOf(hurt_flash) + 1, .{}, area);
    try std.testing.expect(g.vulnerable() and !g.tutorialPauses());
    g.receiveHit(null, 75, zero, false, .{}, area);
    advance(&g, damage_tip_delay - ticksOf(hurt_flash), .{}, area);
    try std.testing.expect(g.current.action == .stagger and !g.tutorialPauses());
    advance(&g, damage_tip_delay, .{}, area);
    try std.testing.expect(g.current.action == .idle and g.tutorialPauses());
}

test "resting before the first damage popup leaves it available for the next injury" {
    var map = world_file.World{};
    defer map.deinit();
    try crystalTestWorld(&map);
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.loseHealth(1);
    try restUntilRenewed(&g, area);
    g.clearFoes();
    g.leaveCrystal();
    advance(&g, ticksOf(rest_model.leave_time) + damage_tip_delay + 1, .{}, area);
    try std.testing.expect(g.resting == null and !g.tutorialPauses() and !g.traveler.tips.damage.seen);
    g.loseHealth(1);
    advance(&g, damage_tip_delay, .{}, area);
    try std.testing.expect(g.tutorialPauses() and g.traveler.tips.damage.seen);
}

test "dying before the first damage popup leaves it available after respawn" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.traveler.hp = 2;
    g.receiveHit(null, 1, zero, false, .{}, area);
    g.receiveHit(null, 1, zero, false, .{}, area);
    try std.testing.expect(g.state == .dead);
    g.rise(area);
    g.clearFoes();
    advance(&g, damage_tip_delay + 1, .{}, area);
    try std.testing.expect(!g.tutorialPauses() and !g.traveler.tips.damage.seen);
    g.receiveHit(null, 1, zero, false, .{}, area);
    advance(&g, damage_tip_delay, .{}, area);
    try std.testing.expect(g.tutorialPauses() and g.traveler.tips.damage.seen);
}

test "defeating one Mother Lantern leaves the other's spit and silk active" {
    var map = world_file.World{};
    defer map.deinit();
    for ([_]f32{ -5, 5 }) |x| _ = try map.add(.{ .kind = .mother_lantern, .x = x, .z = -7 });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    for (g.foes[0..2]) |*mother| {
        mother.windUpMove(mother_lantern.Move, .spit);
        mother.timer = 0;
        g.advanceFoe(mother, area);
    }
    try std.testing.expectEqual(2, g.hazards.gobs.len);
    g.pos = v(5, 0, 2);
    g.hangThreads(&g.foes[1], area);
    g.defeat(&g.foes[0], area);
    const shots = g.hazards.gobs.constSlice();
    try std.testing.expect(shots[0].doused != null and shots[1].doused == null);
    const target = hazard_model.Target{ .pos = g.pos, .radius = arena.actor_radius, .dodging = false, .vulnerable = true };
    for (0..ticksOf(2)) |_| _ = g.hazards.step(target, area, &g.fx);
    try std.testing.expect(g.hazards.rooted());
    try std.testing.expectEqual(1, g.hazards.puddles.len);
    try std.testing.expect(g.hazards.puddles.constSlice()[0].burns());
    g.defeat(&g.foes[1], area);
    try std.testing.expect(!g.hazards.rooted());
    try std.testing.expect(!g.hazards.puddles.constSlice()[0].burns());
}

test "bloat gas settles on the bridge when the burst is above the deck" {
    var map = try world_file.loadBundled(world_file.bridge_fixture);
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    area.fellBridge(1);
    _ = area.advanceBridges(arena.bridge.fall_time);
    const deck = area.bridges()[1].deck(0, 0.5);
    const below = v(deck.x, area.groundMap().top(deck.x, deck.z), deck.z);
    for ([_]V{ deck, below }, 0..) |pos, i| {
        var foe = Foe.spawn(.bloat, pos);
        g.defeat(&foe, area);
        try std.testing.expect(g.gas[i].covers(pos, area));
        try std.testing.expect(!g.gas[i].covers(if (i == 0) below else deck, area));
    }
}

test "foe spacing follows the scaled Toad in either slot order" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    for (0..2) |i| {
        var g = Game{ .pos = v(8, 0, 8) };
        defer g.deinit();
        const toad = &g.foes[i];
        const pib = &g.foes[1 - i];
        toad.* = .spawn(.great_twinned_toad, zero);
        pib.* = .spawn(.pib, v(foeSpacing(toad.girth(), arena.actor_radius) + 0.1, 0, 0));
        toad.toad_build.size = 1.5;
        const spacing = foeSpacing(toad.girth(), pib.girth());
        try std.testing.expect(pib.pos.x < spacing);
        var blockers = Blockers{ .mode = .solid };
        g.spaceFoe(1, area, &blockers);
        try std.testing.expectApproxEqAbs(spacing, distXZ(toad.pos, pib.pos), 0.0001);
    }
}

test "bodies and gas on different steps do not reach each other" {
    const area = try arena.testArena();
    defer area.destroy();
    var upper = v(0, terrain.step, 0);
    var lower = zero;
    separate(&upper, &lower, foe_ai.foe_spacing, 0.5, false, false, area, null);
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
        try std.testing.expectEqual(y == 0, g.traveler.hp < max_hp);
    }
}

test "compact movement checks the whole segment and skips distant bodies" {
    const foes = [_]Foe{
        .spawn(.golem, v(20, 0, 0)),
        .spawn(.golem, v(0, 0, 3)),
        .spawn(.golem, v(0, 0, 6)),
    };
    var sweep = BodyContacts{ .foes = &foes, .at = zero, .to = v(0, 0, 6), .radius = roll_radius };
    try std.testing.expectEqual(foes[1].pos, sweep.next().?.pos);
    try std.testing.expectEqual(foes[2].pos, sweep.next().?.pos);
    try std.testing.expect(sweep.next() == null);
    var standing = BodyContacts{ .foes = &foes, .at = sweep.to, .to = sweep.to, .radius = arena.actor_radius };
    try std.testing.expectEqual(foes[2].pos, standing.next().?.pos);
    try std.testing.expect(standing.next() == null);
}

test "a roll fits into a narrow corridor and the hero can walk out before standing" {
    var map = world_file.World{};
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
    try std.testing.expect(rolling.current.action == .idle and rolling.compact_body and rolling.vulnerable());
    advance(&rolling, ticksOf(2), .{ .move = v(0, 0, 1) }, area);
    try std.testing.expect(rolling.pos.z > 3 and !rolling.compact_body);
    try std.testing.expect(area.fitsAt(rolling.pos, arena.actor_radius));
}

test "stamina recovers under a quiet held guard even after blocking a hit" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    g.foes[0].timer = 0.25;
    advance(&g, 32, .{ .guard = true }, area);
    try std.testing.expectEqual(Feedback.block, g.feel.feedback);
    g.foes[0].hp = 0;
    advance(&g, 400, .{ .guard = true }, area);
    try std.testing.expectEqual(@as(f32, hero_action.max_stamina), g.traveler.stamina);
    try std.testing.expect(g.guard and !g.parryActive());
}

test "dying bosses lose their marks, settle, keep their slot and fade after a long hold" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    for ([_]FoeKind{ .great_twinned_toad, .mother_lantern }) |kind| {
        const f = &g.foes[0];
        f.* = .spawn(kind, v(3, 0, 3));
        f.initMotion(area);
        g.defeat(f, area);
        try std.testing.expectEqual(@as(?usize, 1), g.openSlot(&g.foes[2], false, area));
        for (0..ticksOf(7)) |_| g.settleFoes(area);
        try std.testing.expect(f.bodyShown() == 1 and f.marksShown() == 0 and f.swipe() == null);
        const before = f.*;
        f.slain = f.corpseHold() - tick;
        g.settleFoes(area);
        try std.testing.expectApproxEqAbs(@as(f32, 1), f.bodyShown(), 0.001);
        if (kind == .mother_lantern) {
            try std.testing.expectEqual(before.lanternPose(), f.lanternPose());
            try std.testing.expectEqual(f.pos, g.moveHero(f.pos, f.pos, area));
        } else try std.testing.expectEqual(before.toadPose(false), f.toadPose(false));
        f.slain = f.corpseHold() + 0.5 * f.corpseFade();
        try std.testing.expectApproxEqAbs(@as(f32, 0.5), f.bodyShown(), 0.001);
        f.slain = f.corpseLife() - 0.5 * tick;
        g.settleFoes(area);
        try std.testing.expect(f.slain == null and f.bodyShown() == 0);
        try std.testing.expectEqual(@as(?usize, 0), g.openSlot(&g.foes[2], true, area));
    }
}

test "a slain foe fades out, and a split takes a faded slot before its body" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    g.clearFoes();
    g.foes[0] = Foe.spawn(.pib, v(3, 0, 3));
    g.foes[2] = Foe.spawn(.slime, v(-3, 0, 3));
    g.defeat(&g.foes[0], area);
    try std.testing.expectEqual(@as(?usize, 1), g.vacantSlot(&g.foes[2], area));
    for (g.foes[3..]) |*f| f.* = Foe.spawn(.pib, v(-3, 0, -3));
    g.foes[1] = Foe.spawn(.pib, v(-3, 0, -3));
    try std.testing.expectEqual(@as(?usize, null), g.openSlot(&g.foes[2], true, area));
    try std.testing.expectEqual(@as(?usize, 0), g.openSlot(&g.foes[2], false, area));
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

test "a split or brood never takes the slot a fog door guards" {
    var map = world_file.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .fog_door, .x = 0, .z = -3, .boss = 1, .shape = @import("jitter.zig").defaultShape(.fog_door) });
    _ = try map.add(.{ .kind = .mother_lantern, .x = -7, .z = 2, .boss = 1 });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const guarded = area.gates()[0].fog.?.mist.boss.?;
    g.clearFoes();
    const splitting = &g.foes[foe_slots - 1];
    for ([_]bool{ true, false }) |faded| {
        const slot = g.openSlot(splitting, faded, area) orelse return error.TestUnexpectedResult;
        try std.testing.expect(slot != guarded);
    }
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

test "a blow that leaves a slime under half its hp splits it into two halves" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneSlime(.slime, area);
    const threshold = g.foes[0].max_hp / 2;
    const damage: u16 = @intFromFloat(g.traveler.stats.weaponDamage(.sword, light_strike.damage));
    g.foes[0].hp = threshold + damage;
    g.strike(0, .swing, g.foes[0].ownBody(), area);
    try std.testing.expectEqual(@as(usize, 1), living(&g));
    g.strike(0, .swing, g.foes[0].ownBody(), area);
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
    try std.testing.expectEqual(@as(u16, 0), g.traveler.fragments);
}

test "a split preserves odd remaining health across its two living children" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]u8{ 50, 16 }) |before| {
        var g = loneSlime(.slime, area);
        g.foes[0].hp = before;
        g.strike(0, .heavy, g.foes[0].ownBody(), area);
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
        g.foes[0].hp = 45;
        g.foes[0].state = before;
        g.foes[0].timer = 1.5;
        if (before == .stunned) g.foes[0].stun = g.foes[0].stunThreshold();
        g.strike(0, .swing, g.foes[0].ownBody(), area);
        try std.testing.expectEqual(@as(usize, 2), living(&g));
        for (g.foes) |f| if (f.hp > 0) {
            try std.testing.expectEqual(if (before == .stunned) FoeState.stunned else FoeState.stagger, f.state);
            try std.testing.expectEqual(if (before == .chase) Game.split_reel else 1.5, f.timer);
        };
    }
}

test "a gas pulse splits a wounded slime once and both halves inherit its sword hit state" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }) |struck| {
        var g = loneSlime(.slime, area);
        g.foes[0].hp = 40;
        g.current.struck.setValue(0, struck);
        g.current.struck.setValue(1, !struck);
        g.gas[0] = .{ .pos = g.foes[0].pos, .remaining = GasCloud.interval + 1 };
        g.advanceGas(area);
        try std.testing.expectEqual(@as(usize, 2), living(&g));
        try std.testing.expectEqual(@as(u16, 35), g.foes[0].hp + g.foes[1].hp);
        for (g.foes[0..2], 0..) |child, i| {
            try std.testing.expectEqual(.slime_half, child.kind);
            try std.testing.expectEqual(child.max_hp, child.hp);
            try std.testing.expectEqual(struck, g.current.struck.isSet(i));
        }
    }
}

test "arrows and Firebolts preserve sword hit state when splitting a slime" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    for ([_]bool{ false, true }) |firebolt| {
        for ([_]bool{ false, true }) |struck| {
            var g = loneSlime(.slime, area);
            g.foes[0].hp = 40;
            g.current.struck.setValue(0, struck);
            g.current.struck.setValue(1, !struck);
            const flight = Flight{ .tip = g.foes[0].pos.add(v(0, 0.4, 0.2)), .dir = v(0, 0, -1) };
            if (firebolt) {
                g.firebolts.appendAssumeCapacity(.{ .flight = flight, .damage = 1 });
                g.advanceFirebolts(area, true);
            } else {
                g.shots.appendAssumeCapacity(.{ .flight = flight, .shot = &quick_shot });
                g.advanceArrows(area, true);
            }
            try std.testing.expectEqual(@as(usize, 2), living(&g));
            try std.testing.expectEqual(struck, g.current.struck.isSet(0));
            try std.testing.expectEqual(struck, g.current.struck.isSet(1));
        }
    }
}

test "fire imp takes three light cuts then jumps back with two wingbeats" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.fire_imp, 1.25, area);
    defer g.deinit();
    const f = &g.foes[0];
    g.advanceFoe(f, area);
    g.advanceFoe(f, area);
    try std.testing.expect(f.state == .windup and f.using(imp.Move, .claw));
    const cut = f.attack().damage;
    var hits: usize = 0;
    for (0..ticksOf(imp.combo + 0.03)) |_| {
        const hp = g.traveler.hp;
        countDown(&g.feel.flash);
        g.advanceFoe(f, area);
        if (hp != g.traveler.hp) {
            try std.testing.expectEqual(cut, hp - g.traveler.hp);
            try std.testing.expect(g.flashing());
            hits += 1;
        }
    }
    try std.testing.expectEqual(imp.strikes.len, hits);
    for (0..ticksOf(0.53)) |_| g.advanceFoe(f, area);
    try std.testing.expect(f.state == .windup and f.using(imp.Move, .retreat));
    const from = f.pos;
    var height: f32 = 0;
    for (0..ticksOf(imp.leap)) |_| {
        g.advanceFoe(f, area);
        height = @max(height, f.hop_height);
    }
    try std.testing.expect(f.hop_height == 0 and height > 0.8 and f.pos.z < from.z - 2.8 and f.face.z > 0.99);
}

test "fire imp misses a roll and a parry stops the next claw" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.fire_imp, 1.2, area);
    defer g.deinit();
    g.face = v(0, 0, -1);
    const f = &g.foes[0];
    f.windUpMove(imp.Move, .claw);
    g.current = .{ .action = .roll, .duration = 1, .timer = 0.9 };
    for (0..ticksOf(0.43)) |_| g.advanceFoe(f, area);
    try std.testing.expect(g.traveler.hp == max_hp and !f.landed);
    game_fixture.holdParry(&g);
    for (0..ticksOf(0.26)) |_| g.advanceFoe(f, area);
    try std.testing.expect(g.current.parry_spent and f.state.disrupted() and g.traveler.hp == max_hp);
    try std.testing.expect(!f.ready(imp.Move, .claw));
}

test "a fire imp finishes a throw without release sparks when the projectile list is full" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.fire_imp, 7.1, area);
    defer g.deinit();
    const f = &g.foes[0];
    f.windUpMove(imp.Move, .throw);
    f.timer = tick;
    while (g.fireballs.len < g.fireballs.capacity()) g.fireballs.appendAssumeCapacity(.{ .flight = .{ .tip = zero, .dir = f.face } });
    const cursor = g.fx.next_particle;
    g.advanceFoe(f, area);
    try std.testing.expect(f.state == .recover and !f.ready(imp.Move, .throw));
    try std.testing.expectEqual(cursor, g.fx.next_particle);
    try std.testing.expectEqual(g.fireballs.capacity(), g.fireballs.len);
    for (g.fireballs.constSlice()) |ball| try std.testing.expectEqual(zero, ball.flight.tip);
}

test "fire imp breath commits, builds burning on contact and stops on interruption" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.fire_imp, 3.4, area);
    defer g.deinit();
    const f = &g.foes[0];
    g.advanceFoe(f, area);
    g.advanceFoe(f, area);
    try std.testing.expect(f.state == .windup and f.using(imp.Move, .breath));
    const status = &g.traveler.ailments.burning;
    for (0..ticksOf(imp.inhale)) |_| g.advanceFoe(f, area);
    try std.testing.expect(status.fraction() == 0 and g.traveler.hp == max_hp);
    for (0..ticksOf(0.59)) |_| g.advanceFoe(f, area);
    const dose = status.fraction();
    try std.testing.expect(dose > 0.3 and dose < 0.6 and g.traveler.hp < max_hp);
    g.pos.x = 2;
    for (0..ticksOf(0.2)) |_| g.advanceFoe(f, area);
    try std.testing.expectEqual(dose, status.fraction());
    g.pos.x = 0;
    for (0..ticksOf(0.8)) |_| g.advanceFoe(f, area);
    try std.testing.expect(status.active());
    f.state = .stagger;
    try std.testing.expect(imp.Pose.of(f, 0, area).jet == null);
    const hp = g.traveler.hp;
    for (0..ticksOf(ailment_model.burning.duration) + 2) |_| g.advanceAilments();
    try std.testing.expect(!status.active());
    try std.testing.expectEqual(100, hp - g.traveler.hp);
    try std.testing.expect(ailment_model.burning.per_second > environmental_poison.per_second and ailment_model.burning.duration < environmental_poison.duration);
}

test "fire imp leaves rising embers and harmless drifting fire after exhaling" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(4, 0, 0) }, area);
    defer g.deinit();
    g.clearFoes();
    const f = &g.foes[0];
    f.* = .spawn(.fire_imp, zero);
    f.windUpMove(imp.Move, .breath);
    f.timer = 0.65;
    for (0..ticksOf(0.66)) |_| g.advanceFoe(f, area);
    const last = imp.Pose.of(f, g.time, area).jet.?;
    try std.testing.expect(f.state == .recover and last.length > 4 and last.spent > 0);
    try std.testing.expect(!last.touches(v(0, 0, 3), area));
    f.timer = f.attack().recover - imp.disperse * 0.5;
    const fading = imp.Pose.of(f, g.time, area).jet.?;
    try std.testing.expect(fading.spent > last.spent and fading.at(3).y > last.at(3).y);
    f.timer = f.attack().recover - imp.disperse - tick;
    try std.testing.expect(imp.Pose.of(f, g.time, area).jet == null);
    try std.testing.expect(g.fx.next_particle >= 10);
    const mote = &g.fx.particles[0];
    const from = mote.pos.y;
    g.fx.update(0.12, area);
    try std.testing.expect(mote.kind == .cinder and mote.pos.y > from and mote.life < mote.max_life);
    g.fx.update(1, area);
    try std.testing.expect(mote.life == 0);
}

test "fire imp throws a slow bouncing ball that burns once and fades" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.fire_imp, 7.1, area);
    defer g.deinit();
    const f = &g.foes[0];
    g.advanceFoe(f, area);
    g.advanceFoe(f, area);
    try std.testing.expect(f.state == .windup and f.using(imp.Move, .throw));
    for (0..ticksOf(0.84)) |_| g.advanceFoe(f, area);
    const windup = imp.Pose.of(f, g.time, area);
    try std.testing.expect(windup.charge() > 0.9 and g.fireballs.len == 0);
    for (0..ticksOf(imp.cast_time) + 1 - ticksOf(0.84)) |_| g.advanceFoe(f, area);
    try std.testing.expectEqual(1, g.fireballs.len);
    try std.testing.expect(g.fireballs.constSlice()[0].flight.tip.z > windup.flameCenter().z + 1);
    try std.testing.expectEqual(0, g.fireballs.constSlice()[0].opacity());
    var bounced = false;
    var fading = false;
    for (0..ticksOf(2.65)) |i| {
        const previous = if (g.fireballs.len != 0) g.fireballs.constSlice()[0].lift else 0;
        const cursor = g.fx.next_particle;
        g.advanceFireballs(g.pos, area, true);
        if (g.fireballs.len == 0) break;
        const ball = g.fireballs.constSlice()[0];
        if (i == 3) try std.testing.expect(ball.opacity() > 0 and ball.opacity() < 1);
        if (i < ticksOf(0.85)) try std.testing.expectEqual(max_hp, g.traveler.hp);
        if (!bounced and ball.lift > 0 and previous < 0) {
            try std.testing.expect(g.fx.next_particle >= cursor + 20);
            try std.testing.expectApproxEqAbs(projectiles.Fireball.radius, ball.flight.tip.y - area.floorBelow(ball.flight.tip), 0.001);
            bounced = true;
        }
        if (ball.flight.stopped != null and ball.opacity() > 0 and ball.opacity() < 1) fading = true;
    }
    try std.testing.expect(bounced and fading and g.fireballs.len == 0);
    try std.testing.expectEqual(max_hp - f.attack().damage, g.traveler.hp);
    try std.testing.expectEqual(hit_buildup, g.traveler.ailments.burning.fraction());
}

test "fire imp orb flares and breaks into embers even when it reaches its range without a hit" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(4, 0, 0) }, area);
    defer g.deinit();
    try g.fireballs.append(.{ .flight = .{ .tip = v(0, 1, 0), .dir = v(0, 0, 1), .distance = imp.ball_range - 0.01 } });
    g.advanceFireballs(g.pos, area, false);
    try std.testing.expect(g.fx.next_particle >= 25);
    for (0..ticksOf(0.06)) |_| g.advanceFireballs(g.pos, area, false);
    const ball = g.fireballs.constSlice()[0];
    try std.testing.expect(ball.flare() > 1.3 and ball.sputter() > 0);
    for (0..ticksOf(projectiles.Fireball.vanish)) |_| g.advanceFireballs(g.pos, area, false);
    try std.testing.expect(g.fireballs.len == 0 and g.traveler.hp == max_hp);
}

test "fire imp breath and fireball stop at cover" {
    var yard = try world_file.parse("version: 1\nname: Fire lane\nfloor: 12 12\nstart: 0 2 180\nat: wall 0 0 0 1 w=1.8 d=0.2 top=2\n");
    defer yard.deinit();
    const area = try arena.Arena.loaded(&yard);
    defer area.destroy();
    var f = Foe.spawn(.fire_imp, v(0, 0, -2));
    f.windUpMove(imp.Move, .breath);
    f.timer = 1;
    const jet = imp.Pose.of(&f, 0, area).jet.?;
    try std.testing.expect(jet.at(jet.length).z < 0 and !jet.touches(v(0, 0, 1), area));
    var ball = projectiles.Fireball{ .flight = .{ .tip = combat.torso(f.pos), .dir = f.face } };
    for (0..ticksOf(1)) |_| if (ball.advance(null, area) == .cover) break;
    try std.testing.expect(ball.flight.stopped != null and ball.flight.tip.z < 0);
}

test "fire imp cannot hit a hero just behind a closed iron gate" {
    var map = world_file.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .iron_gate, .x = 0, .z = 5.88 });
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    const hero = v(0, 0, 6.34);
    for ([_]bool{ false, true }) |open| {
        if (open) {
            area.openGate(0);
            area.advanceGates(arena.Gate.lift_time);
        }
        var ball = projectiles.Fireball{ .flight = .{ .tip = v(0, 1, 5.64), .dir = v(0, 0, 1) } };
        for (0..12) |_| {
            const result = ball.advance(.{ .before = hero, .now = hero }, area);
            if (result == .clear) continue;
            try std.testing.expect(if (open) result == .hero else result == .cover);
            break;
        } else return error.MissedContact;
    }
}

test "sporeling clouds build once per tick, reverse both movement axes and spare aim and health" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero }, area);
    defer g.deinit();
    g.clearFoes();
    const status = &g.traveler.ailments.confused;
    for (0..2) |_| g.releaseGas(.spores, g.pos, area);
    advance(&g, ticksOf(1), .{}, area);
    try std.testing.expect(g.gas[0].covers(v(2.55, 0, 0), area));
    try std.testing.expect(!g.gas[0].covers(v(2.65, 0, 0), area));
    try std.testing.expectApproxEqAbs(ailment_model.spore_buildup_per_second, status.fraction(), 0.0001);
    advance(&g, ticksOf(1.5), .{}, area);
    try std.testing.expect(status.active());
    const input = Input{ .move = v(0.4, 0, 0.7), .aim = v(1, 0, 0) };
    advance(&g, ticksOf(0.2), input, area);
    try std.testing.expect(g.pos.x < 0 and g.pos.z < 0 and g.face.x > 0.99);
    advance(&g, ticksOf(5.6), .{}, area);
    try std.testing.expect(status.active());
    advance(&g, ticksOf(0.2), .{}, area);
    try std.testing.expect(!status.active() and status.fraction() == 0);
    const before = g.pos;
    advance(&g, ticksOf(0.2), input, area);
    try std.testing.expect(g.pos.x > before.x and g.pos.z > before.z);
    try std.testing.expectEqual(max_hp, g.traveler.hp);
    try std.testing.expectEqual(@as(f32, 0), g.traveler.ailments.poison.fraction());
}

test "sporeling prefers a grounded headbutt in reach and cannot turn through the strike" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }) |evade| {
        var g = Game.with(.{ .pos = v(0, 0, 1.1) }, area);
        defer g.deinit();
        g.clearFoes();
        const f = &g.foes[0];
        f.* = .spawn(.sporeling, zero);
        f.state = .chase;
        g.advanceFoe(f, area);
        try std.testing.expect(f.state == .windup and !sporeling.leaping(f) and !f.diving());
        if (evade) g.pos.z *= -1;
        for (0..ticksOf(0.45)) |_| g.advanceFoe(f, area);
        try std.testing.expect(f.state == .recover and !f.landing() and g.gas[0].remaining == 0);
        try std.testing.expectEqual(if (evade) max_hp else max_hp - f.attack().damage, g.traveler.hp);
    }
}

test "sporeling commits before leaping, only strikes on landing, and sometimes falls flat instead" {
    const area = try arena.testArena();
    defer area.destroy();
    var landed = false;
    var tripped = false;
    for (0..12) |seed| {
        var g = Game.with(.{ .pos = v(0, 0, 3) }, area);
        defer g.deinit();
        g.clearFoes();
        g.luck = std.Random.DefaultPrng.init(seed);
        const f = &g.foes[0];
        f.* = .spawn(.sporeling, zero);
        g.advanceFoe(f, area);
        g.advanceFoe(f, area);
        try std.testing.expectEqual(FoeState.windup, f.state);
        const evade = seed % 2 == 1;
        if (evade) g.pos.x = 3;
        var high: f32 = 0;
        for (0..ticksOf(1.3)) |_| {
            try std.testing.expectEqual(max_hp, g.traveler.hp);
            g.advanceFoe(f, area);
            high = @max(high, f.hop_height);
            if (f.state != .windup) break;
        }
        if (f.state == .fallen) {
            tripped = true;
            try std.testing.expect(high == 0 and g.gas[0].remaining == 0 and g.traveler.hp == max_hp);
            try std.testing.expectEqual(zero, f.pos);
        } else {
            landed = true;
            try std.testing.expect(f.state == .recover and high > 1.6 and f.hop_height == 0);
            try std.testing.expectApproxEqAbs(@as(f32, 3), f.pos.z, 0.0001);
            try std.testing.expectEqual(@as(f32, 0), f.pos.x);
            try std.testing.expectEqual(GasCloud.Kind.spores, g.gas[0].kind);
            try std.testing.expectEqual(GasCloud.spore_lifetime, g.gas[0].remaining);
            try std.testing.expectEqual(@as(u16, if (evade) max_hp else max_hp - f.attack().damage), g.traveler.hp);
            try std.testing.expect(g.gas[1].remaining == 0);
        }
    }
    try std.testing.expect(landed and tripped);
}

test "light stagger grounds interrupted leaps before pursuit resumes" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]FoeKind{ .fire_imp, .skeleton_warrior, .sporeling }) |kind| {
        var g = loneFoe(kind, 2, area);
        defer g.deinit();
        const f = &g.foes[0];
        switch (kind) {
            .fire_imp => f.windUpMove(imp.Move, .retreat),
            .skeleton_warrior => {
                f.shield_hp = 0;
                f.windUpMove(warrior.Move, .smash);
            },
            .sporeling => {
                f.windUpMove(sporeling.Move, .leap);
                f.timer = sporeling.flight / 2;
            },
            else => unreachable,
        }
        for (0..ticksOf(2)) |_| {
            g.advanceFoe(f, area);
            if (f.hop_height > 0.8) break;
        } else return error.MissingLeap;
        const height = f.hop_height;
        f.wound(15);
        f.staggerFromHit(15);
        try std.testing.expectEqual(.stagger, f.state);
        g.update(.{}, area);
        try std.testing.expect(f.hop_height > 0 and f.hop_height < height);
        for (0..ticksOf(combat.stagger_time)) |_| {
            if (f.state != .stagger) break;
            g.update(.{}, area);
        }
        try std.testing.expectEqual(.chase, f.state);
        try std.testing.expectEqual(@as(f32, 0), f.hop_height);
        try std.testing.expect(!foe_ai.skipsSpacing(f));
    }
}

test "stunning an airborne sporeling cancels the impact and cloud and lowers its lock point" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.sporeling, 1.8, area);
    defer g.deinit();
    const f = &g.foes[0];
    f.windUpMove(sporeling.Move, .leap);
    f.timer = sporeling.flight / 2;
    f.leap_distance = 3.6;
    g.advanceFoe(f, area);
    const lock = f.aimPoint(false);
    try std.testing.expect(lock.y > 2 and f.diving());
    var contacts = f.meleeContacts();
    try std.testing.expect(contacts.next().?.span.?[0] > 1.6);
    f.daze(f.stunThreshold());
    g.update(.{}, area);
    try std.testing.expect(f.hop_height > 1.5 and f.aimPoint(false).y < lock.y);
    advance(&g, ticksOf(0.5), .{}, area);
    try std.testing.expect(f.hop_height == 0 and g.gas[0].remaining == 0 and g.traveler.hp == max_hp);
}

test "sporeling buildup decays outside the cloud, respects height and leaves foes unharmed" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.pib, 0, area);
    defer g.deinit();
    g.releaseGas(.spores, zero, area);
    const status = &g.traveler.ailments.confused;
    for (0..ticksOf(0.5)) |_| g.advanceGas(area);
    const dose = status.fraction();
    try std.testing.expect(dose > 0 and dose < 1);
    g.pos.y = terrain.step;
    for (0..ticksOf(1)) |_| g.advanceGas(area);
    try std.testing.expectEqual(dose, status.fraction());
    for (0..ticksOf(5)) |_| {
        g.advanceGas(area);
        g.advanceAilments();
    }
    try std.testing.expectEqual(@as(f32, 0), status.fraction());
    try std.testing.expectEqual(g.foes[0].max_hp, g.foes[0].hp);
    g.releaseGas(.poison, zero, area);
    for (0..GasCloud.interval) |_| g.advanceGas(area);
    try std.testing.expect(g.foes[0].indicators.active());
}

test "sporeling finishes an idle hop without pushing its neighbor" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game{ .pos = v(0, 0, 30) };
    const f = &g.foes[0];
    f.* = .spawn(.sporeling, zero);
    f.wander.goal = v(0, 0, 1);
    const other = &g.foes[1];
    other.* = .spawn(.pib, v(0, 0, 1.2));
    for (0..ticksOf(0.8)) |_| g.advanceFoe(f, area);
    try std.testing.expect(f.pos.z > 0 and distXZ(f.pos, other.pos) >= foeSpacing(f.girth(), other.girth()));
    try std.testing.expect(f.hop_height == 0 and f.stride == 0);
}

test "sporeling counts down the leash while hopping home and settles at timeout" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(0, 0, 30) }, area);
    defer g.deinit();
    g.clearFoes();
    var f = Foe.spawn(.sporeling, zero);
    f.pos.z = 3;
    f.headHome();
    f.return_left = 2 * tick;
    f.stride = sporeling.coil;
    f.leap_distance = 1;
    g.advanceFoe(&f, area);
    try std.testing.expect(f.state == .returning and f.hop_height > 0);
    g.advanceFoe(&f, area);
    try std.testing.expect(f.state == .idle and f.stride == 0 and f.hop_height == 0);
    try std.testing.expectEqual(f.pos, f.home);
}

test "sporeling short hops pause for the coil and cover one stride without leaving a cloud" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(0, 0, 7) }, area);
    defer g.deinit();
    g.clearFoes();
    var f = Foe.spawn(.sporeling, zero);
    f.state = .chase;
    for (0..ticksOf(0.12)) |_| g.advanceFoe(&f, area);
    try std.testing.expectEqual(zero, f.pos);
    for (0..ticksOf(0.21)) |_| g.advanceFoe(&f, area);
    try std.testing.expect(f.hop_height > 0.4 and f.pos.z > 0.45);
    for (0..ticksOf(0.31)) |_| g.advanceFoe(&f, area);
    try std.testing.expectApproxEqAbs(@as(f32, sporeling.hop_reach), f.pos.z, 0.0001);
    try std.testing.expect(f.hop_height == 0 and g.gas[0].remaining == 0);
}

test "slime poison does little damage up front and lingers until the full dose expires" {
    var g = Game{};
    for ([_]arena.FoeKind{ .slime, .slime_half, .slime_quarter }) |kind| {
        const poison = tuning(kind).poison.?;
        g.traveler.ailments.poison.start(poison);
        g.traveler.hp = max_hp;
        for (0..ticksOf(4)) |_| g.sufferPoison();
        try std.testing.expectEqual(@as(u16, @intFromFloat(4 * poison.per_second)), max_hp - g.traveler.hp);
        for (ticksOf(4)..ticksOf(20)) |_| g.sufferPoison();
        try std.testing.expect(g.poisoned());
        for (ticksOf(20)..ticksOf(poison.duration) + 1) |_| g.sufferPoison();
        const expected: u8 = @intFromFloat(poison.duration * poison.per_second);
        try std.testing.expectEqual(expected, max_hp - g.traveler.hp);
        try std.testing.expect(!g.poisoned());
    }
}

test "environmental poison drains seventy-five health over its full dose" {
    var g = Game{};
    defer g.deinit();
    const before = g.traveler.hp;
    g.traveler.ailments.poison.add(environmental_poison, 1);
    for (0..ticksOf(environmental_poison.duration) + 1) |_| {
        g.time += tick;
        g.sufferPoison();
    }
    try std.testing.expectEqual(@as(u16, 75), before - g.traveler.hp);
    try std.testing.expect(!g.poisoned());
}

test "bloat gas pulses deal immediate damage and fill the poison meter" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneSlime(.slime, area);
    g.foes[0].hp = 0;
    g.gas[0] = .{ .pos = g.pos, .remaining = GasCloud.lifetime };
    for (0..GasCloud.interval) |_| g.advanceGas(area);
    try std.testing.expectEqual(@as(u16, max_hp - GasCloud.damage), g.traveler.hp);
    try std.testing.expectEqual(GasCloud.poison_dose, g.traveler.ailments.poison.buildup.fraction);
    try std.testing.expect(!g.poisoned());
    for (0..4 * GasCloud.interval) |_| g.advanceGas(area);
    try std.testing.expectEqual(@as(u16, max_hp - 5 * GasCloud.damage), g.traveler.hp);
    try std.testing.expect(g.poisoned());
    g.traveler.ailments.poison.tuning = tuning(.slime).poison.?;
    for (0..GasCloud.interval) |_| g.advanceGas(area);
    try std.testing.expectEqual(@as(u16, max_hp - 6 * GasCloud.damage), g.traveler.hp);
    try std.testing.expectEqual(tuning(.slime).poison.?, g.traveler.ailments.poison.tuning);
}

test "large bubbles rise now and then on murkwater only, clear of its shore" {
    var map = world_file.World{ .floor_w = 24, .floor_d = 24, .start = .{ .x = 0, .z = 5 } };
    defer map.deinit();
    terrain.paint(&map, -7, -1, -3, 3, -1);
    terrain.paint(&map, 1, 7, -3, 3, -1);
    for (&map.terrain.levels, &map.terrain.water, 0..) |level, *water, c| {
        if (level != -1) continue;
        const x, _ = terrain.center(c);
        water.* = (if (x < 0) terrain.WaterKind.murkwater else terrain.WaterKind.clear).store(0);
    }
    const area = try loadedArena(&map);
    defer area.destroy();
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

test "lava contact hurts before ignition and only burning follows the hero onto land" {
    var map = world_file.World{ .start = .{ .x = 0.25, .z = 0.25 } };
    defer map.deinit();
    map.terrain.water[terrain.cellAt(0.25, 0.25).?] = terrain.WaterKind.lava.storeShallow();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const fire = &g.traveler.ailments.burning;
    const start = g.pos;
    g.pos.y = 1;
    for (0..ticksOf(1)) |_| try std.testing.expect(g.sufferAilments(area));
    try std.testing.expectEqual(max_hp, g.traveler.hp);
    try std.testing.expectEqual(0, fire.fraction());
    g.pos = start;
    for (0..ticksOf(1)) |_| try std.testing.expect(g.sufferAilments(area));
    try std.testing.expectEqual(max_hp - @as(u16, @intFromFloat(ailment_model.lava_damage_per_second)), g.traveler.hp);
    try std.testing.expectApproxEqAbs(ailment_model.lava_buildup_per_second, fire.fraction(), 0.001);
    try std.testing.expect(!fire.active() and g.traveler.ailments.poison.fraction() == 0);
    for (0..ticksOf(1)) |_| try std.testing.expect(g.sufferAilments(area));
    try std.testing.expect(fire.active());
    g.pos = v(2, 0, 0);
    const left = g.traveler.hp;
    for (0..ticksOf(1)) |_| try std.testing.expect(g.sufferAilments(area));
    try std.testing.expectEqual(left - @as(u16, @intFromFloat(ailment_model.burning.per_second)), g.traveler.hp);
}

test "walking into shallows splashes and only murkwater builds poison" {
    var map = world_file.World{ .start = .{ .x = -1.7, .z = 0.25 } };
    defer map.deinit();
    for (&map.terrain.water, 0..) |*water, c| {
        const x, const z = terrain.center(c);
        if (@abs(z) > 1 or @abs(x) >= 1.5) continue;
        water.* = (if (x < 0) terrain.WaterKind.clear else terrain.WaterKind.murkwater).storeShallow();
    }
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const east = Input{ .move = v(1, 0, 0) };
    advance(&g, ticksOf(0.15), east, area);
    try std.testing.expectApproxEqAbs(-terrain.shallow_depth, g.pos.y, 0.0001);
    try std.testing.expectEqual(@as(f32, 0), g.traveler.ailments.poison.buildup.fraction);
    var clear_splash = false;
    for (&g.fx.particles) |*p| clear_splash = clear_splash or (p.life > 0 and p.kind == .splash);
    try std.testing.expect(clear_splash);
    var clear_ripple = false;
    for (&g.fx.ripples) |*r| clear_ripple = clear_ripple or (r.life > 0 and @abs(r.pos.y - arena.floor_y) < 0.01);
    try std.testing.expect(clear_ripple);

    advance(&g, ticksOf(0.4), east, area);
    try std.testing.expectEqual(terrain.WaterKind.murkwater, area.wadingAt(g.pos).?.kind);
    var murk_splash = false;
    for (&g.fx.particles) |*p| murk_splash = murk_splash or (p.life > 0 and p.kind == .murk_splash);
    try std.testing.expect(murk_splash);
    advance(&g, ticksOf(1), .{}, area);
    try std.testing.expect(g.traveler.ailments.poison.buildup.fraction >= ailment_model.murkwater_buildup_per_second);
    try std.testing.expect(!g.poisoned());
    try std.testing.expectEqual(max_hp, g.traveler.hp);
    for (&g.fx.particles) |*p| try std.testing.expect(p.life == 0 or p.kind != .murk_splash);

    advance(&g, ticksOf(0.5), east, area);
    try std.testing.expect(g.pos.x > 1.5);
    try std.testing.expectEqual(@as(f32, 0), g.pos.y);
    const dose = g.traveler.ailments.poison.buildup.fraction;
    advance(&g, ticksOf(3), .{}, area);
    try std.testing.expect(g.traveler.ailments.poison.buildup.fraction < dose);
    g.pos = area.grounded(v(0.75, 0, 0.25));
    advance(&g, ticksOf(4), .{}, area);
    try std.testing.expect(g.poisoned());
}

test "a lethal blow never splits and a quarter slime never splits" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneSlime(.slime_half, area);
    g.foes[0].hp = 10;
    g.strike(0, .swing, g.foes[0].ownBody(), area);
    try std.testing.expectEqual(@as(usize, 0), living(&g));
    try std.testing.expectEqual(tuning(.slime_half).fragments, g.traveler.fragments);
    g = loneSlime(.slime_quarter, area);
    g.foes[0].hp = 15;
    g.strike(0, .swing, g.foes[0].ownBody(), area);
    try std.testing.expectEqual(@as(usize, 1), living(&g));
}

test "a Mold Slime pays the same total for every combination of splits" {
    const area = try arena.testArena();
    defer area.destroy();
    for (0..4) |splits| {
        var g = loneSlime(.slime, area);
        for (0..splits) |_| {
            for (&g.foes, 0..) |*f, i| {
                if (f.hp == 0 or f.kind.split() == null) continue;
                try std.testing.expect(g.hurtFoeFrom(i, @intCast(f.hp / 2 + 1), g.pos, true, area) != null);
                break;
            } else return error.MissingSlime;
        }
        try std.testing.expectEqual(splits + 1, living(&g));
        try std.testing.expectEqual(@as(u16, 0), g.traveler.fragments);
        for (&g.foes, 0..) |*f, i| {
            if (f.hp > 0) _ = g.hurtFoeFrom(i, @intCast(f.hp), g.pos, true, area);
        }
        try std.testing.expectEqual(@as(u16, 20), g.traveler.fragments);
    }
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
            const damage = g.traveler.stats.weaponDamage(.bow, quick_shot.weight.damage);
            g.landWeaponHit(index, quick_shot.weight.hit, damage, f.ownBody(), calc.dirXZ(g.pos, f.pos), quick_shot.feedback, area);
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
    try std.testing.expectEqual(@as(u16, struck), g.traveler.hp);
    try std.testing.expectEqual(hit_buildup, g.traveler.ailments.poison.buildup.fraction);
    try std.testing.expect(!g.poisoned());
    g.foes[0].hp = 0;
    const poison = tuning(.slime).poison.?;
    g.receiveHit(null, 0, v(1, 0, 0), true, .{ .poison = poison }, area);
    try std.testing.expect(g.poisoned());
    advance(&g, ticksOf(poison.duration) + 2, .{}, area);
    const lost = struck - g.traveler.hp;
    try std.testing.expectApproxEqAbs(poison.per_second * poison.duration, @as(f32, @floatFromInt(lost)), 1);
    try std.testing.expect(!g.poisoned());
    const settled = g.traveler.hp;
    advance(&g, 240, .{}, area);
    try std.testing.expectEqual(settled, g.traveler.hp);
}

test "a regal slime notices a golem wound after another healer checked the same tick" {
    var map = world_file.World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = game_fixture.loneGolem(4 - GolemBlow.slam.move().leap, area);
    defer g.deinit();
    g.pos = v(-12, 0, 0);
    g.foes[1] = g.foes[0];
    g.foes[1].face = v(0, 0, 1);
    g.foes[1].windUp(GolemBlow.slam.index());
    g.foes[1].timer = tick / 2;
    g.foes[0] = .spawn(.regal_slime, v(-3, 0, 0));
    g.foes[2] = .spawn(.regal_slime, v(3, 0, 0));
    const ally = &g.foes[foe_slots - 1];
    ally.* = .spawn(.slime, zero);
    ally.max_hp = 400;
    ally.hp = ally.max_hp;
    g.advanceFoes(area);
    try std.testing.expectEqual(ally.max_hp - golem_blows.get(.slam).damage, ally.hp);
    try std.testing.expectEqual(@as(f32, 0), g.foes[0].heal_charge);
    try std.testing.expectEqual(tick, g.foes[2].heal_charge);
}

test "the golem slam harms other foes once in its lane and respects cover and elevation" {
    for ([_]bool{ false, true }) |blocked| {
        var map = world_file.World{};
        defer map.deinit();
        if (blocked) _ = try map.add(.{ .kind = .wall, .x = 0, .z = -1.5, .shape = .{ .w = 2, .d = 0.45, .top = 2 } });
        const area = try loadedArena(&map);
        defer area.destroy();
        var g = game_fixture.loneGolem(4 - GolemBlow.slam.move().leap, area);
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
        const health = g.traveler.hp;
        g.advanceFoe(source, area);
        g.advanceFoe(source, area);
        try std.testing.expectEqual(health, g.traveler.hp);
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
            try std.testing.expectEqual(after - GasCloud.foe_damage, crawler.hp);
        }
    }
}

test "mimic squeezes once while nearby foes step back and all other damage is blocked" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = @import("game_fixture.zig").loneFoe(.mimic, 1, area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    const f = &g.foes[0];
    f.windUpMove(mimic.Move, .grab);
    const grab = f.attack();
    f.timer = tick;
    const hp = g.traveler.hp;
    g.update(.{}, area);
    try std.testing.expect(g.grabber() == f and !g.vulnerable());
    const other = &g.foes[1];
    other.* = .spawn(.pib, v(1.1, 0, 0));
    other.state = .chase;
    g.receiveHit(other, 50, other.face, true, .{}, area);
    g.loseHealth(35);
    g.hurt(25, area);
    for (0..ticksOf(grab.recover * 0.46)) |_| g.update(.{ .interact = true, .move = v(1, 0, 0) }, area);
    try std.testing.expectEqual(hp, g.traveler.hp);
    try std.testing.expectEqual(zero, g.pos);
    try std.testing.expect(other.pos.x > 1.6 and g.squeezed().lift > 0.28);
    for (0..ticksOf(grab.recover * 0.19)) |_| g.update(.{}, area);
    try std.testing.expect(g.grabber() == f and g.squeezed().pressure > 0.5);
    try std.testing.expectEqual(grab.damage, hp - g.traveler.hp);
    g.loseHealth(35);
    for (0..ticksOf(grab.recover * 0.21)) |_| g.update(.{}, area);
    try std.testing.expectEqual(grab.damage, hp - g.traveler.hp);
    try std.testing.expect(g.grabber() == null and g.current.action == .idle);
    g.loseHealth(1);
    try std.testing.expectEqual(grab.damage + 1, hp - g.traveler.hp);
}

test "a lethal mimic squeeze releases the hero on death or Last Stand" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }) |survive| {
        var g = @import("game_fixture.zig").loneFoe(.mimic, 1, area);
        defer g.deinit();
        g.traveler.tips.skipPausing();
        if (survive) try withNodes(&g, &.{.last_stand});
        g.traveler.hp = 3;
        const f = &g.foes[0];
        f.windUpMove(mimic.Move, .grab);
        f.timer = tick;
        for (0..ticksOf(f.attack().recover * mimic.crush_at) + 3) |_| g.update(.{}, area);
        try std.testing.expect(g.grabber() == null and g.current.grabbed_by == null);
        try std.testing.expectEqual(survive, g.traveler.last_stand_spent);
        try std.testing.expectEqual(!survive, g.state == .dead);
        try std.testing.expectEqual(@as(u16, @intFromBool(survive)), g.traveler.hp);
    }
}

test "a slam shakes and rumbles faintly, fading with distance" {
    const area = try arena.testArena();
    defer area.destroy();
    var near = Game.with(.{ .pos = zero }, area);
    near.groundImpact(.{ .at = v(0, 0, -3), .strength = 1 });
    var far = Game.with(.{ .pos = zero }, area);
    far.groundImpact(.{ .at = v(0, 0, -9), .strength = 1 });
    var beyond = Game.with(.{ .pos = zero }, area);
    beyond.groundImpact(.{ .at = v(0, 0, -quake_reach), .strength = 1 });
    try std.testing.expect(near.feel.shake > far.feel.shake and far.feel.shake > 0 and beyond.feel.shake == 0);
    try std.testing.expect(near.feel.motor_low > far.feel.motor_low and beyond.feel.motor_low == 0);
    near.time += quake_during / 4;
    far.time += quake_during / 4;
    try std.testing.expect(near.cameraKick().?.length() > far.cameraKick().?.length());
    try std.testing.expect(beyond.cameraKick() == null);
    var hurt = Game.with(.{ .pos = zero }, area);
    hurt.impact(.hurt);
    try std.testing.expect(near.feel.shake < 0.5 * hurt.feel.shake);
}

test "a bloat flies over the hero without pushing and arms behind them in under a second" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.bloat, 2.9, area);
    defer g.deinit();
    g.luck = std.Random.DefaultPrng.init(0);
    const f = &g.foes[0];
    const start = g.pos;
    var overhead = false;
    for (0..ticksOf(1)) |_| {
        g.update(.{}, area);
        try std.testing.expectEqual(start, g.pos);
        if (distXZ(f.pos, start) < arena.actor_radius) {
            try std.testing.expect(!bodiesOverlap(f.pos, start));
            overhead = true;
        }
        if (f.state == .windup) break;
    } else return error.MissingWindup;
    try std.testing.expect(overhead and dot(g.face, f.pos.subtract(start)) < -0.8);
}

test "a bloat clears sword reach and commits to the hero's back at takeoff" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.bloat, 1, area);
    defer g.deinit();
    const f = &g.foes[0];
    g.luck = std.Random.DefaultPrng.init(0);
    f.state = .chase;
    const start = g.pos;
    const facing = g.face;
    for (0..ticksOf(0.3)) |_| {
        g.advanceFoe(f, area);
        if (f.pos.y > 2) break;
    } else return error.MissingAscent;
    try std.testing.expect(f.state == .chase);
    for ([_]Action{ .swing, .heavy }) |attack| {
        g.start(attack);
        var walking = false;
        while (g.current.action != .idle) g.advanceAction(.{}, &walking, area);
        try std.testing.expect(f.hp > 0);
    }
    g.pos = start;
    g.face = facing.scale(-1);
    for (0..ticksOf(0.7)) |_| {
        g.advanceFoe(f, area);
        if (f.state == .windup) break;
    } else return error.MissingDescent;
    try std.testing.expect(sameLevel(f.pos, g.pos));
    try std.testing.expect(dot(facing, f.pos.subtract(start)) < -0.8);
}

test "remembered ground cannot acquire a lock and an existing lock has two seconds of sight grace" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(0, 0, gateZ(area) - 0.55) }, area);
    g.foes[0].pos = v(arena.pillar_x, 0, gateZ(area) - 0.65);
    for (g.foes[1..]) |*f| f.hp = 0;
    defer g.deinit();
    g.vision.reveal(g.pos, area);
    g.target = g.sight().nearestTarget(area);
    try std.testing.expectEqual(@as(?usize, 0), g.target);
    const visible = g.pos;
    g.pos = v(arena.pillar_x, 0, gateZ(area) + 1.5);
    const hidden = g.pos;
    g.vision.reveal(g.pos, area);
    g.refreshTarget(area);
    try std.testing.expect(g.target == 0 and g.sight().nearestTarget(area) == null);
    try std.testing.expect(@import("art.zig").Actors.init(&g, area).foes[0] == null);
    g.time = targeting.lock_sight_grace - 0.1;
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
    g.time += targeting.lock_sight_grace;
    g.refreshTarget(area);
    try std.testing.expect(g.target == null);
}

test "taking a ladder drops guard and parry until the hero steps off" {
    const area = try arena.testArena();
    defer area.destroy();
    try game_fixture.onTerrainMap(area);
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
