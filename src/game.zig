const std = @import("std");
const map_names = @import("map_names.zig");
const placement = @import("placement.zig");
const rl = @import("raylib");
const bow = @import("bow.zig");
const fx = @import("fx.zig");
const arena = @import("arena.zig");
const list = @import("list.zig");
const List = list.List;
const Flags = list.Flags;
const foe_kind = @import("foe_kind.zig");
const foe_model = @import("foe.zig");
const hazard_model = @import("lantern_hazards.zig");
const projectiles = @import("projectile.zig");
const combat = @import("combat.zig");
const sim_time = @import("sim_time.zig");
const play_camera = @import("play_camera.zig");
const calc = @import("calc.zig");
const melee = @import("melee.zig");
const hero_motion = @import("hero_motion.zig");
const centipede = @import("twinned_centipede.zig");
const world_file = @import("world.zig");
const progression = @import("progression.zig");
const hero_action = @import("hero_action.zig");
const ailment_model = @import("ailments.zig");
const loot_model = @import("loot.zig");
const rest_model = @import("rest.zig");
const targeting = @import("targeting.zig");
const interaction = @import("interaction.zig");
const crystalline_bud = @import("crystalline_bud.zig");
const script = @import("script.zig");
const vision = @import("vision.zig");
const sporeling = @import("sporeling.zig");
const grab = @import("grab.zig");
const cave_model = @import("cave.zig");
const game_attack = @import("game_attack.zig");
const game_bodies = @import("game_bodies.zig");
const game_foes = @import("game_foes.zig");
const game_harm = @import("game_harm.zig");
const game_hero = @import("game_hero.zig");
const game_hook = @import("game_hook.zig");
const hookshot = @import("hookshot.zig");
const game_projectiles = @import("game_projectiles.zig");
const game_rest = @import("game_rest.zig");
const game_surroundings = @import("game_surroundings.zig");
const tick_watch = @import("tick_watch.zig");

const starting_life_flasks = hero_action.starting_life_flasks;
const starting_mana_flasks = hero_action.starting_mana_flasks;
const consumables = @import("consumables.zig");
const Respawn = rest_model.Respawn;
const LootNotices = loot_model.LootNotices;
const GasCloud = ailment_model.GasCloud;
const roll_radius = hero_action.roll_radius;
const Stats = hero_action.Stats;
const charged_shot = hero_action.charged_shot;
const course_rise: f32 = 0.35;
const course_fade: f32 = 0.12;
const Input = hero_action.Input;
const Action = hero_action.Action;
const Weapon = hero_action.Weapon;
const HeldItem = hero_action.HeldItem;
const strikeWeight = hero_action.strikeWeight;
const Charge = hero_action.Charge;
const V = rl.Vector3;
const v = V.init;
const FoeKind = foe_kind.Kind;
const Spine = projectiles.Spine;
const tuning = foe_model.tuning;
const Foe = foe_model.Foe;
const Firebolt = projectiles.Firebolt;
const Arrow = projectiles.Arrow;
const Feedback = combat.Feedback;
const foe_slots = foe_kind.slots;
const empty_slot = foe_model.empty_slot;
const Bird = @import("bird.zig").Bird;
const Rat = @import("rat.zig").Rat;
const Squirrel = @import("squirrel.zig").Squirrel;
const Crab = @import("crab.zig").Crab;
const Jellyfish = @import("jellyfish.zig").Jellyfish;
const School = @import("fish.zig").School;
const Cave = cave_model.Cave;
const Reach = interaction.Reach;
const zero = calc.zero;
const tick = sim_time.tick;
const countDown = sim_time.countDown;
const ticksOf = sim_time.ticksOf;
const Capstone = progression.Capstone;
const distXZ = calc.distXZ;
const drift = game_bodies.drift;

pub const trail_fraction: f32 = 0.095;
pub const trail_ticks = blk: {
    var longest: f32 = 0;
    for (std.enums.values(Weapon)) |item| {
        for ([_]Action{ .swing, .heavy }) |action| longest = @max(longest, strikeWeight(item, action).?.time);
    }
    break :blk ticksOf(longest * trail_fraction);
};
pub const fall_time: f32 = 3.6;
pub const death_hold: f32 = 0.85;
pub const stamina_flash_time: f32 = 0.24;

pub const EvergreenRecovery = combat.DamageWindow(Capstone.evergreen_seconds, u32);
pub const roll_turn_start: f32 = 0.65;
pub const roll_exit_end = hero_action.roll_exit_end;
pub const shake_decay: f32 = 4.2;
pub const hurt_flash: f32 = 0.45;
const dazzle_time: f32 = 2.4;
pub const flash_stun_range: f32 = 4.2;
pub const hero_flash_visible: f32 = 0.19;

const GroundJolt = struct { began: f32, strength: f32, duration: f32 };

pub const fireball_slots = foe_slots;
const vial_clouds = sim_time.overlap(GasCloud.poison_seconds, @import("firebomb.zig").duration);
pub const gas_slots = vial_clouds + foe_slots * clouds: {
    const spacing = foe_model.sporeling_blows.get(.leap).cooldown * sporeling.cooldown_scale[0];
    const lifetime = @as(f32, @floatFromInt(GasCloud.Kind.spores.duration())) * tick;
    break :clouds sim_time.overlap(lifetime, spacing);
};

pub const Flock = List(Bird);
pub const Pack = List(Rat);
const Camper = @import("camper.zig").Camper;
pub const Schools = List(School);
const max_caves = arena.PlacementCap.caves.drawn();

pub const FoeTrail = struct {
    const capacity = blk: {
        var longest: f32 = 0;
        for (std.enums.values(FoeKind)) |kind| {
            if (tuning(kind).gait == .anchored) continue;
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

    pub fn record(trail: *FoeTrail, foe: *const Foe) void {
        if (foe.swipe() == null) {
            trail.len = 0;
            return;
        }
        trail.samples[trail.next] = foe.head();
        trail.next = (trail.next + 1) % capacity;
        trail.len = @min(trail.len + 1, capacity);
    }

    pub fn sample(trail: *const FoeTrail, ticks_back: usize) Sample {
        return trail.samples[(trail.next + capacity - ticks_back) % capacity];
    }

    pub fn previous(trail: *const FoeTrail, foe: *const Foe, seconds: f32) Sample {
        if (trail.len == 0 or seconds <= 0) return foe.head();
        const age = @min(seconds / tick, @as(f32, @floatFromInt(trail.len)));
        const whole: usize = @intFromFloat(age);
        const earlier = trail.sample(@min(whole + 1, trail.len));
        const later = if (whole == 0) foe.head() else trail.sample(whole);
        const share = age - @as(f32, @floatFromInt(whole));
        return .{
            .pos = rl.math.vector3Lerp(later.pos, earlier.pos, share),
            .face = calc.directionOrFacing(rl.math.vector3Lerp(later.face, earlier.face, share), later.face),
            .pitch = std.math.lerp(later.pitch, earlier.pitch, share),
        };
    }
};

pub const Queue = struct {
    action: Action = .idle,
    charge: ?Charge = null,
    weapon: Weapon = .sword,
    left: bool = false,
    time: f32 = 0,
    direction: V = zero,
    warned: bool = false,

    pub fn clear(q: *Queue) void {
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
    cloud_flash: f32 = 0,
    dazzle: f32 = 0,
    feedback: Feedback = .none,
    feedback_time: f32 = 0,

    pub fn stillMotors(f: *Feel) void {
        f.motor_low = 0;
        f.motor_high = 0;
    }

    pub fn flashFor(f: *Feel, duration: f32) void {
        f.flash_duration = duration;
        f.flash = duration;
    }

    fn fade(f: *Feel) void {
        for ([_]*f32{ &f.flash, &f.cloud_flash, &f.stamina_flash, &f.mana_flash, &f.dry_bow }) |timer| countDown(timer);
        sim_time.countDownBy(&f.shake, shake_decay);
        sim_time.countDownBy(&f.dazzle, 1 / dazzle_time);
        sim_time.countDownBy(&f.motor_low, 3.2);
        sim_time.countDownBy(&f.motor_high, 5.2);
    }

    pub fn expireFeedback(f: *Feel) void {
        countDown(&f.feedback_time);
        if (f.feedback_time == 0) f.feedback = .none;
    }
};

pub const Tips = struct {
    const Pickup = struct { active: bool = false, opacity: f32 = 0 };

    sword: struct {
        active: bool = false,
        waiting_for_equip: bool = false,
        hand: ?progression.Hand = null,
        opacity: f32 = 0,
    } = .{},
    bow: Pickup = .{},
    buckler: Pickup = .{},
    empty_flask: Pickup = .{},
    dodge: struct { seen: bool = false, active: bool = false, opacity: f32 = 0 } = .{},
    damage: struct { seen: bool = false, delay_ticks: ?u8 = null, active: bool = false, opacity: f32 = 0 } = .{},

    pub fn skipPausing(t: *Tips) void {
        inline for (std.meta.fields(Tips)) |field| {
            if (@hasField(field.type, "seen")) @field(t, field.name).seen = true;
        }
    }
};

pub const CurrentAction = struct {
    lightning: u8 = 0,
    action: Action = .idle,
    grabbed_by: ?usize = null,
    held_lift: f32 = 0,
    timer: f32 = 0,
    duration: f32 = 0,
    weapon: Weapon = .sword,
    left: bool = false,
    charge: ?Charge = null,
    cast_origin: ?V = null,
    step_distance: f32 = 0,
    step_plant: f32 = 0,
    chain: f32 = 0,
    strike_link: f32 = 0,
    hook_catch: f32 = 0,
    cut: melee.Cut = .fore,
    roll_heading: V = v(0, 0, -1),
    roots: ?[trail_ticks]V = null,
    parry_spent: bool = false,
    riposte: bool = false,
    struck: std.StaticBitSet(foe_kind.max_slots) = .initEmpty(),
    struck_vines: std.StaticBitSet(max_caves) = .initEmpty(),
    bridge_chop: ?usize = null,
    hook_pole: ?usize = null,
    borrowed: bool = false,
};

pub const Traveler = struct {
    bud: ?crystalline_bud.Bud = null,
    loot_notices: LootNotices = .{},
    ailments: ailment_model.AilmentState = .{},
    stats: Stats = starting_stats,
    hp: u16 = starting_stats.maxHp(),
    poise: combat.Poise = .{},
    life_recovery: f32 = 0,
    brineberry_ticks: u16 = 0,
    buffs: consumables.Buffs = .{},
    rested: bool = false,
    ward_savings: combat.DamageRemainder = .{},
    evergreen: EvergreenRecovery = .{},
    last_stand_spent: bool = false,
    last_stand_grace: f32 = 0,
    stamina: f32 = starting_stats.maxStamina(),
    mana: f32 = starting_stats.maxMana(),
    sprint_exhausted: bool = false,
    life_flasks: u8 = starting_life_flasks,
    mana_flasks: u8 = starting_mana_flasks,
    flask_capacity: u8 = progression.starting_flasks,
    flask_life: u8 = starting_life_flasks,
    belt: consumables.Belt = .starting,
    arrows: u8 = hero_action.starting_arrows,
    ice_arrows: u8 = 0,
    ammo: progression.Ammo = .normal,
    loadout: progression.Loadout = .{},
    gear_access: progression.GearAccess = .all,
    outfit: @import("armor.zig").Outfit = .{},
    rings: @import("rings.zig").Rings = .{},
    riposte: f32 = 0,
    pouch: consumables.Pouch = .{},
    notes: @import("notes.zig").Collection = .{},
    bestiary: @import("bestiary.zig").Bestiary = .{},
    lantern: bool = true,
    passives: progression.Tree = .{},
    memorized: ?progression.Spell = null,
    scrolls: progression.Scrolls = .all,
    fragments: u16 = 0,
    rest: f32 = 0,
    tips: Tips = .{},

    const starting_stats = Stats{};

    pub fn ammoStack(hero: anytype, ammo: progression.Ammo) @TypeOf(&hero.arrows) {
        return switch (ammo) {
            .normal => &hero.arrows,
            .ice => &hero.ice_arrows,
        };
    }

    pub fn previewDamage(hero: *const Traveler, weapon: Weapon, base: u8, loadout: progression.Loadout) f64 {
        const lightning: f64 = @floatFromInt(hero_action.lightningBonus(loadout, weapon, hero.buffs));
        const fire: f64 = @floatFromInt(hero_action.flameBonus(weapon, Arrow.initialCharge(weapon, hero.ammo) == .fire));
        return hero.stats.weaponDamage(weapon, base) + lightning + fire;
    }

    pub const castManaCost = game_attack.castManaCost;
    pub const usableItems = game_hero.usableItems;
    pub const beltCount = game_hero.beltCount;
    pub const hasManaFlask = game_hero.hasManaFlask;
    pub const leastLifeFlasks = game_hero.leastLifeFlasks;
    pub const useItems = game_hero.useItems;
    pub const holdsMelee = game_hero.holdsMelee;
    pub const editRings = game_rest.editRings;
};

pub const Game = struct {
    traveler: Traveler = .{},
    items: List(loot_model.GroundPickup) = .{},
    chests: List(loot_model.Chest) = .{},
    crystals: List(rest_model.Crystal) = .{},
    caves: List(Cave) = .{},
    cave_request: ?usize = null,
    crossing: ?struct { gate: usize, from: V, to: V, age: f32 = 0 } = null,
    fog_grace: f32 = 0,
    sealed_boss: ?usize = null,
    script: script.Runtime = .{},
    resting: ?rest_model.Rest = null,
    respawn: ?Respawn = null,
    map_name: ?map_names.Name = null,
    fading_bud: ?crystalline_bud.Fade = null,
    drop_luck: std.Random.DefaultPrng = std.Random.DefaultPrng.init(0),
    birds: Flock = .{},
    rats: Pack = .{},
    squirrels: List(Squirrel) = .{},
    crabs: List(Crab) = .{},
    jellyfish: List(Jellyfish) = .{},
    campers: List(Camper) = .{},
    schools: Schools = .{},
    pos: V = zero,
    face: V = v(0, 0, -1),
    turn_goal: ?V = null,
    velocity: V = zero,
    foes: []Foe = &.{},
    pending_foes: Flags = .{},
    defeated_bosses: arena.DefeatedBosses = .initEmpty(),
    pending_birds: Flags = .{},
    pending_rats: Flags = .{},
    pending_squirrels: Flags = .{},
    pending_crabs: Flags = .{},
    pending_jellyfish: Flags = .{},
    pending_schools: Flags = .{},
    foe_trails: []FoeTrail = &.{},
    foe_watch: @import("foe_rest.zig").Watch = .{},
    gas: [gas_slots]GasCloud = @splat(.{}),
    smoke_end: usize = 0,
    hazards: hazard_model.Hazards = .{},
    fungi: @import("fungal_hazards.zig").Fungi = .{},
    pods: @import("volatile_spores.zig").Pods = .{},
    spines: std.BoundedArray(Spine, foe_slots * Spine.slots_per_shooter) = .{},
    fireballs: std.BoundedArray(projectiles.Fireball, fireball_slots) = .{},
    quarrels: std.BoundedArray(projectiles.Quarrel, foe_slots * projectiles.Quarrel.slots_per_shooter) = .{},
    fissures: std.BoundedArray(@import("fissure.zig").Fissure, @import("fissure.zig").capacity) = .{},
    fissure_rings: @import("fissure.zig").Ring.Pool = .{},
    shots: std.BoundedArray(Arrow, Arrow.capacity) = .{},
    luck: std.Random.DefaultPrng = std.Random.DefaultPrng.init(0x7069622d74726970),
    lava_damage: sim_time.Debt = .{},
    bubble_stir: std.Random.DefaultPrng = std.Random.DefaultPrng.init(0x6d75726b),
    spray: game_surroundings.Spray = .{},
    target: ?targeting.Target = null,
    target_tail: bool = false,
    target_hidden_since: ?f32 = null,
    vision: vision.Vision = .{},
    notice_reach: f32 = vision.day_radius,
    sprint_denied: bool = false,
    drinking: ?consumables.BeltItem = null,
    pending_loadout: ?progression.Loadout = null,
    startled: f32 = 0,
    camera_lift: play_camera.Lift = .{},
    cave_frame: ?struct { center: V, weight: f32 = 0 } = null,
    held_main: HeldItem = hero_action.starting_items.main,
    held_off: HeldItem = hero_action.starting_items.off,
    bow_direction: V = v(0, 0, -1),
    course_shown: f32 = 0,
    ride: ?@import("game_minecart.zig").Session = null,
    hook_direction: V = v(0, 0, -1),
    hook: ?hookshot.Hook = null,
    firebolts: std.BoundedArray(Firebolt, Firebolt.capacity) = .{},
    pitch: @import("pitch.zig").List = .{},
    firebombs: @import("firebomb.zig").List = .{},
    echoing: bool = false,
    state: enum { playing, dead } = .playing,
    death_age: f32 = 0,
    robbery: @import("game_robbery.zig").Robbery = .{},
    borrowed: struct { item: Weapon = .sword, weight: f32 = 0 } = .{},
    compact_body: bool = false,
    time: f32 = 0,
    guard: bool = false,
    fx: fx.Effects = .{},
    motion: hero_motion.Motion = .{},
    weather: @import("weather.zig").Weather = .{},
    local_weather: @import("weather.zig").Locations = .{},
    fall: f32 = 0,
    climb: ?arena.Climb = null,
    climb_shift: V = zero,
    climb_mount: V = zero,
    queue: Queue = .{},
    feel: Feel = .{},
    current: CurrentAction = .{},

    pub const advanceFoe = game_foes.advanceFoe;
    pub const advanceReactionEffects = game_harm.advanceReactionEffects;
    pub const allocatePassive = game_rest.allocatePassive;
    pub const allotFlasks = game_rest.allotFlasks;
    pub const atCrystal = game_rest.atCrystal;
    pub const cameraKick = game_harm.cameraKick;
    pub const canAllocatePassive = game_rest.canAllocatePassive;
    pub const canRefundPassive = game_rest.canRefundPassive;
    pub const caveTremor = game_harm.caveTremor;
    pub const centipedeStrike = game_foes.centipedeStrike;
    pub const character = game_rest.character;
    pub const collectChestLoot = game_hero.collectChestLoot;
    pub const crackRocks = game_foes.crackRocks;
    pub const crystalCloseUp = game_rest.crystalCloseUp;
    pub const hangThreads = game_foes.hangThreads;
    pub const landWeaponHit = game_attack.landWeaponHit;
    pub const leaveCrystal = game_rest.leaveCrystal;
    pub const localBud = game_rest.localBud;
    pub const memorize = game_rest.memorize;
    pub const portrait = game_rest.portrait;
    pub const refundPassive = game_rest.refundPassive;
    pub const restCurtain = game_rest.restCurtain;
    pub const restoreCharacter = game_rest.restoreCharacter;
    pub const rise = game_rest.rise;
    pub const seatBud = game_rest.seatBud;
    pub const start = game_attack.start;
    pub const thread_volley = game_foes.thread_volley;
    pub const veiledInCloseUp = game_rest.veiledInCloseUp;

    pub fn nearbyItem(g: *const Game, area: *arena.Arena) ?usize {
        return interaction.nearbyItem(g.pos, g.items.constSlice(), area);
    }

    pub fn canInteract(g: *const Game) bool {
        return g.state == .playing and g.resting == null and !g.carried() and g.cave_request == null and
            g.climb == null and g.grabber() == null and !g.hazards.rooted();
    }

    pub fn reachable(g: *const Game, area: *arena.Arena) ?Reach {
        if (!g.canInteract()) return null;
        return interaction.reachable(&g.interactionView(), area);
    }

    pub fn interactionView(g: *const Game) interaction.View {
        const tool = g.traveler.loadout.hook(g.traveler.gear_access);
        return .{
            .pos = g.pos,
            .face = g.face,
            .time = g.time,
            .items = g.items.constSlice(),
            .chests = g.chests.constSlice(),
            .crystals = g.crystals.constSlice(),
            .caves = g.caves.constSlice(),
            .foes = g.foes,
            .pending_foes = &g.pending_foes,
            .bud = game_rest.localBud(g),
            .action = g.current.action,
            .has_hookshot = tool != null,
            .hook_left = if (g.current.action == .hook) g.current.left else if (tool) |item| g.traveler.loadout.handHolding(item) == .left else false,
            .fall = g.fall,
            .vision = &g.vision,
        };
    }

    pub fn sight(g: *const Game) targeting.View {
        return .{ .pos = g.pos, .foes = g.foes, .vision = &g.vision, .sight_loss = g.traveler.ailments.sightLoss() };
    }

    pub fn lockedFoe(g: *const Game) ?usize {
        const target = g.target orelse return null;
        return if (target == .foe) target.foe else null;
    }

    pub fn lockedKeg(g: *const Game) ?targeting.Target.Mark {
        const target = g.target orelse return null;
        return if (target == .keg) target.keg else null;
    }

    pub fn setTarget(g: *Game, next: ?targeting.Target) void {
        if (!std.meta.eql(g.target, next)) g.target_hidden_since = null;
        g.target = next;
    }

    pub fn refreshTarget(g: *Game, area: *arena.Arena) void {
        if (g.state != .playing) return g.setTarget(null);
        const lock = g.sight().refresh(g.target orelse return, g.target_hidden_since, g.time, area);
        g.target = lock.target;
        g.target_hidden_since = lock.hidden_since;
    }

    pub fn aimFacing(g: *const Game) V {
        return g.turn_goal orelse g.face;
    }

    pub fn aimAt(g: *Game, direction: V) void {
        const goal = calc.directionOrFacing(direction, g.aimFacing());
        g.turn_goal = if (std.meta.eql(goal, g.face)) null else goal;
    }

    pub fn advanceTurn(g: *Game) void {
        const goal = g.turn_goal orelse return;
        g.face = calc.turnToward(g.face, goal, hero_motion.turn_rate * tick);
        if (std.meta.eql(g.face, goal)) g.turn_goal = null;
    }

    pub fn lockedFacing(g: *const Game, fallback: V) ?V {
        return switch (g.target orelse return null) {
            .foe => |i| targeting.lockedFacing(g.pos, &g.foes[i], g.target_tail, fallback),
            .keg => |mark| calc.faceToward(g.pos, mark.heart, fallback),
        };
    }

    pub fn lockElevation(g: *const Game) f32 {
        if (g.resting != null or g.climb != null) return 0;
        return targeting.lockElevation(g.pos, &g.foes[g.lockedFoe() orelse return 0], g.target_tail);
    }

    pub fn takeTraveler(g: *Game, source: *const Game) void {
        g.traveler = source.traveler;
        g.traveler.loadout = source.configuredLoadout();
        g.pending_loadout = null;
        g.holdForScript();
        g.sprint_denied = false;
        g.borrowed.weight = 0;
        g.current.timer = 0;
        g.current.duration = 0;
        g.current.roots = null;
        g.current.left = false;
        g.feel.stillMotors();
        g.snapHeldItems();
    }

    const AttackGear = struct { item: Weapon, left: bool = false };

    pub fn attackGear(g: *const Game) AttackGear {
        if (g.traveler.loadout.rightAttack()) |item| return .{ .item = item };
        if (g.traveler.loadout.wielded(.left)) |item| return .{ .item = item, .left = !item.twoHanded() and item.attack() != null };
        return .{ .item = g.traveler.loadout.wielded(.right) orelse .empty };
    }

    pub fn offHandAttack(g: *const Game, input: Input) ?AttackGear {
        if (!input.guard_pressed or g.canGuard() or g.weapon().isBow()) return null;
        const item = g.traveler.loadout.wielded(.left) orelse return null;
        return .{ .item = item, .left = !item.twoHanded() };
    }

    pub fn weapon(g: *const Game) Weapon {
        return g.attackGear().item;
    }

    pub fn canGuard(g: *const Game) bool {
        return g.traveler.loadout.canGuard();
    }

    pub fn pull(g: *const Game) ?*const hookshot.Pull {
        const hook = if (g.hook) |*thrown| thrown else return null;
        return if (hook.phase == .pulling) &hook.phase.pulling else null;
    }

    pub fn carried(g: *const Game) bool {
        return g.crossing != null or g.pull() != null;
    }

    pub fn loadoutLocked(g: *const Game) bool {
        if (g.state != .playing or g.current.action != .idle or g.crossing != null or g.guard or
            g.hazards.rooted() or g.feel.feedback_time > 0) return true;
        for (g.foes, 0..) |*f, i| {
            if (f.hp == 0 or g.pending_foes.isSet(i)) continue;
            if (g.sealed_boss == i) return true;
            if (f.state != .idle and f.state != .returning and f.behavior() != .corruptor) return true;
            if (targeting.eligible(f) and distXZ(g.pos, f.pos) <= f.tune().aggro) return true;
        }
        return false;
    }

    pub fn canSwapEquipment(g: *const Game) bool {
        return g.current.action == .idle and g.climb == null and !g.carried();
    }

    pub fn configuredLoadout(g: *const Game) progression.Loadout {
        if (g.ride) |*s| if (s.own_loadout) |own| return own;
        return g.pending_loadout orelse g.traveler.loadout;
    }

    pub fn riding(g: *const Game) bool {
        return if (g.ride) |*s| s.riding() else false;
    }

    pub fn foeShown(g: *const Game, slot: usize) f32 {
        const shown = g.foes[slot].bodyShown();
        if (shown == 0) return 0;
        return if (g.ride) |*s| shown * s.foeShown(slot) else shown;
    }

    pub fn bowReach(g: *const Game) f32 {
        return if (g.riding()) Arrow.longest_reach / hero_action.charged_shot.reach else g.traveler.stats.factor(.bow_reach);
    }

    pub fn editLoadout(g: *Game, loadout: progression.Loadout) void {
        if (g.ride) |*s| if (s.own_loadout) |*own| {
            own.* = loadout;
            return;
        };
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

    pub fn snapHeldItems(g: *Game) void {
        const items = hero_action.posedItems(g.traveler.loadout);
        g.held_main = items.main;
        g.held_off = items.off;
    }

    pub fn updateHeldItems(g: *Game) void {
        const items = hero_action.posedItems(g.traveler.loadout);
        const swap_step = tick / 0.16;
        const borrowing = g.current.borrowed and (g.hook != null or g.actionProgress() < @as(f32, if (g.current.action == .hook) hero_action.hook_shot.contact else melee.heavy_end));
        if (borrowing) g.borrowed.item = g.current.weapon;
        g.borrowed.weight = calc.fadeToward(g.borrowed.weight, borrowing, 2 * swap_step);
        const ready_at: f32 = switch (g.current.action) {
            .swing => melee.light_start,
            .heavy => melee.heavy_start,
            .quick_shot, .charged_shot => g.current.action.shot().?.weight.contact * hero_action.bow_ready_share,
            .cast => hero_action.cast_release,
            .hook => hero_action.hook_shot.contact * hero_action.bow_ready_share,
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

    pub fn clearEquipment(g: *Game) void {
        g.holdForScript();
        if (g.riding()) g.editLoadout(.unarmed) else g.traveler.loadout = .unarmed;
        g.pending_loadout = null;
        g.traveler.gear_access = .unarmed;
        g.traveler.outfit = .{};
        g.traveler.editRings(.{ .unlocked = g.traveler.rings.unlocked });
        g.traveler.tips.sword = .{};
        g.traveler.tips.bow = .{};
        g.traveler.tips.buckler = .{};
        g.traveler.memorized = null;
        g.traveler.scrolls = .{};
        g.traveler.arrows = 0;
        g.traveler.ice_arrows = 0;
        g.traveler.ammo = .normal;
        g.snapHeldItems();
    }

    pub fn endAction(g: *Game) void {
        g.current.action = .idle;
        if (g.current.grabbed_by) |slot| g.foes[slot].releaseGrip();
        g.current.grabbed_by = null;
        g.pos.y += g.current.held_lift;
        g.current.held_lift = 0;
        g.drinking = null;
        g.current.bridge_chop = null;
        g.current.hook_pole = null;
        g.current.cast_origin = null;
        g.current.borrowed = false;
        g.current.charge = null;
    }

    pub fn holdForScript(g: *Game) void {
        game_hero.interruptAction(g);
        g.setTarget(null);
    }

    pub fn frameCaveIn(g: *Game, center: V) void {
        g.cave_frame = .{ .center = center };
    }

    pub fn cameraFocus(g: *const Game) V {
        const focus = g.focusPoint().add(v(0, g.camera_lift.offset, 0));
        if (g.ride) |*s| return s.cameraFocus(focus);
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
        g.releaseFoes();
        inline for (map_lists) |name| @field(g, @tagName(name)).deinit();
    }

    pub fn releaseFoes(g: *Game) void {
        list.allocator.free(g.foes);
        list.allocator.free(g.foe_trails);
        g.foes = &.{};
        g.foe_trails = &.{};
    }

    pub fn disown(g: *Game) void {
        g.vision = .{};
        g.foes = &.{};
        g.foe_trails = &.{};
        inline for (map_lists) |name| @field(g, @tagName(name)) = .{};
    }

    pub const map_lists = lists: {
        const Field = game_rest.FieldOf(Game);
        const kinds = std.enums.values(Wildlife);
        var live: [kinds.len]Field = undefined;
        var pending: [kinds.len]Field = undefined;
        for (kinds, &live, &pending) |kind, *active, *waiting| {
            active.* = @field(Field, @tagName(kind));
            waiting.* = @field(Field, "pending_" ++ @tagName(kind));
        }
        break :lists [_]Field{ .items, .chests, .crystals, .caves, .campers, .pending_foes } ++ live ++ pending;
    };

    pub fn holdFoes(g: *Game, spawns: usize) void {
        g.holdSlots(foe_kind.slotsFor(spawns));
    }

    fn holdSpawns(g: *Game, spawns: []const arena.Spawn) void {
        g.holdSlots(@max(foe_kind.slotsFor(spawns.len), arena.spawnSlotsNeeded(spawns)));
    }

    fn holdSlots(g: *Game, count: usize) void {
        list.hold(Foe, &g.foes, count, empty_slot);
        list.hold(FoeTrail, &g.foe_trails, count, .{});
    }

    pub fn clone(g: *const Game) !Game {
        var copy = g.*;
        copy.disown();
        errdefer copy.deinit();
        copy.vision = try g.vision.clone();
        copy.foes = try list.allocator.dupe(Foe, g.foes);
        copy.foe_trails = try list.allocator.dupe(FoeTrail, g.foe_trails);
        inline for (map_lists) |name| @field(copy, @tagName(name)) = @field(g, @tagName(name)).clone();
        return copy;
    }

    pub fn reset(g: *Game, area: *arena.Arena) void {
        area.restoreBridges(&.{});
        area.resetGates();
        area.resetFogDoors(true);
        area.resetLadders();
        area.resetBoulders();
        area.resetProps();
        area.resetFires();
        g.enterLoadedMap(area);
    }

    pub fn enterLoadedMap(g: *Game, area: *arena.Arena) void {
        g.enterSavedMap(area, .initEmpty());
    }

    pub fn enterSavedMap(g: *Game, area: *arena.Arena, defeated: arena.DefeatedBosses) void {
        const spot = Respawn.start(area);
        g.deinit();
        g.* = .{ .pos = spot.pos, .face = spot.face, .vision = .{ .bounds = .forGround(area.groundMap()) } };
        g.defeated_bosses = defeated;
        if (!area.underground()) g.weather = .forArea(area, std.crypto.random.int(u32));
        g.drop_luck = std.Random.DefaultPrng.init(std.crypto.random.int(u64));
        for (area.items()) |pickup| g.items.add(.fromPlacement(pickup, g.time));
        for (area.chests()) |c| g.chests.add(.{ .at = c });
        for (area.campers()) |p| g.campers.add(.spawn(p, area.cuts().fitting(p)));
        for (area.crystals()) |c| g.crystals.add(.{ .at = c });
        for (area.caves()) |c| g.caves.add(.init(c));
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
        g.holdSpawns(spawns);
        g.resetEncounter();
        for (spawns, 0..) |spawn, i| g.placeLiveFoe(i, spawn, area);
    }

    pub fn placePreviewFoe(g: *Game, i: usize, spawn: ?arena.Spawn, area: *const arena.Arena) void {
        if (i >= g.foes.len) g.holdFoes(i + 1);
        if (spawn) |at| g.placeLiveFoe(i, at, area) else g.foes[i] = empty_slot;
        if (g.foes[i].centipede_motion) |*c| c.enter(.surface);
        g.foe_trails[i].len = 0;
    }

    pub fn placeLiveFoes(g: *Game, area: *const arena.Arena) void {
        if (g.foes.len == 0) g.holdSpawns(area.spawns());
        g.resetEncounter();
        for (area.spawns(), 0..) |spawn, i| {
            if (g.defeated_bosses.isSet(i)) continue;
            if (spawn.time == .always) {
                g.placeLiveFoe(i, spawn, area);
            } else {
                g.pending_foes.set(i);
            }
        }
    }

    pub fn placeLiveFoe(g: *Game, i: usize, spawn: arena.Spawn, area: *const arena.Arena) void {
        const foe = &g.foes[i];
        foe.* = .fromSpawn(spawn);
        foe.initMotion(area);
    }

    pub const Wildlife = enum { birds, rats, squirrels, crabs, schools, jellyfish };

    fn placeWildlife(g: *Game, comptime kind: Wildlife, p: placement.Placement, area: *const arena.Arena) void {
        g.addWildlife(kind, p, area.cuts().fitting(p), area.groundMap());
    }

    pub fn addWildlife(g: *Game, comptime kind: Wildlife, p: placement.Placement, fitting: @import("wardrobe.zig").Fitting, ground: *const arena.terrain.Ground) void {
        switch (kind) {
            .birds => g.birds.add(.spawn(p, fitting)),
            .rats => g.rats.add(.spawn(p, fitting)),
            .squirrels => g.squirrels.add(.spawn(p, fitting)),
            .crabs => g.crabs.add(.spawn(p, fitting)),
            .jellyfish => if (Jellyfish.spawn(p, fitting, ground)) |jelly| g.jellyfish.add(jelly),
            .schools => if (School.spawn(p, ground)) |school| g.schools.add(school),
        }
    }

    fn spawnOutsideView(g: *const Game, x: f32, z: f32) bool {
        const distance = vision.day_radius + 3;
        return calc.distSquaredXZ(g.pos, v(x, 0, z)) >= distance * distance;
    }

    pub fn advanceTimedUnits(g: *Game, phase: f32, area: *const arena.Arena) void {
        if (g.state != .playing) return;
        const hour = vision.hourOf(phase);
        var pending = g.pending_foes.iterator();
        var placed = false;
        while (pending.next()) |i| {
            const spawn = area.spawns()[i];
            if (spawn.time.weight(hour) == 0 or !g.spawnOutsideView(spawn.pos.x, spawn.pos.z)) continue;
            g.placeLiveFoe(i, spawn, area);
            g.pending_foes.unset(i);
            placed = true;
        }
        if (placed) game_rest.seatBud(g, area);
        inline for (comptime std.enums.values(Wildlife)) |kind| {
            const name = @tagName(kind);
            const waiting = &@field(g, "pending_" ++ name);
            const placements = @field(arena.Arena, name)(area);
            var wildlife = waiting.iterator();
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
        return calc.window(g.actionProgress(), 0, contact * hero_action.bow_ready_share, contact + 0.105, 1);
    }

    pub fn hookLoad(g: *const Game) struct { kick: f32 = 0, pull: f32 = 0 } {
        const hook = if (g.hook) |*hook| hook else {
            if (g.current.action != .hook) return .{};
            const since = g.actionProgress() - hero_action.hook_shot.contact;
            return .{ .pull = g.current.hook_catch * calc.window(since, 0, 0.076, 0.104, 0.38) };
        };
        if (hook.phase == .pulling) return .{};
        if (hook.phase == .reeling) return .{ .pull = 1 };
        if (hook.phase == .snagged) return .{ .pull = @import("skeleton_warrior.zig").tension(&g.foes[hook.phase.snagged]) };
        const d = hook.flight.distance;
        const returning = if (hook.phase == .back) blk: {
            const away = hookshot.grip(g.pos, g.face, hook.left).distance(hook.flight.tip) - hookshot.loaded_length;
            break :blk 1 - calc.ease(away, 0, @max(0.001, d));
        } else 0;
        return .{
            .kick = calc.window(d, 0, 0.83, 1.36, 4.05) * (1 - returning),
            .pull = calc.ease(d, 0.28, 4.36) * 0.79 * calc.arch(returning),
        };
    }

    pub fn hookRaise(g: *const Game) f32 {
        if (g.pull() != null) return 1;
        if (g.current.action != .hook) return 0;
        const contact = hero_action.hook_shot.contact;
        return calc.window(g.actionProgress(), 0, contact * hero_action.hook_raise_share, contact + 0.18, 1);
    }

    pub fn pullWeight(g: *const Game) f32 {
        return if (g.pull()) |drawn| drawn.weight() else 0;
    }

    pub fn holdsCharge(g: *const Game) bool {
        const charge = g.current.charge orelse return false;
        return charge.phase != .committed;
    }

    pub fn bowGlint(g: *const Game) f32 {
        if (g.current.action != .charged_shot) return 0;
        const release = charged_shot.weight.contact;
        return calc.window(g.actionProgress(), release - 0.25, release - 0.08, release, release + 0.11);
    }

    pub fn bowShelf(g: *const Game) V {
        return melee.bodyFrame(g.pos, g.aimFacing(), 0, 0).point(bow.shelfAt(bow.hand));
    }

    pub fn projectileTarget(g: *const Game) ?V {
        return switch (g.target orelse return null) {
            .foe => |i| g.foes[i].aimPoint(g.target_tail),
            .keg => |mark| mark.heart,
        };
    }

    pub fn aimProjectile(g: *const Game, origin: V, fallback_pitch: f32) V {
        const aim = g.aimFacing();
        const dir = if (g.projectileTarget()) |mark| mark.subtract(origin) else v(aim.x, fallback_pitch, aim.z);
        return if (rl.math.vector3LengthSqr(dir) == 0) aim else rl.math.vector3Normalize(dir);
    }

    fn selectedAmmo(g: *const Game) progression.Ammo {
        return if (g.riding()) .normal else g.traveler.ammo;
    }

    pub fn usingIce(g: *const Game) bool {
        return g.selectedAmmo() == .ice;
    }

    pub fn ammoCount(g: *const Game) u8 {
        return g.traveler.ammoStack(g.selectedAmmo()).*;
    }

    pub fn hasArrow(g: *const Game) bool {
        return g.riding() or g.ammoCount() != 0;
    }

    pub fn spendArrow(g: *Game) bool {
        if (!g.hasArrow()) return false;
        if (!g.riding()) g.traveler.ammoStack(g.traveler.ammo).* -= 1;
        return true;
    }

    pub fn arrowCharge(g: *const Game) ?arena.Element {
        return Arrow.initialCharge(g.current.weapon, g.selectedAmmo());
    }

    pub fn aimBow(g: *Game, shot: *const projectiles.BowShot, area: *arena.Arena) void {
        const shelf = g.bowShelf();
        g.bow_direction = if (g.target != null)
            g.aimProjectile(shelf, 0)
        else if (g.riding())
            g.aimFacing()
        else
            projectiles.loft(shelf, g.aimFacing(), shot.reach * g.bowReach(), .{ .arrow = g.arrowCharge() }, g.foes, area);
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
        return g.feel.cloud_flash > 0 or g.feel.flash > @max(0, g.feel.flash_duration - hero_flash_visible);
    }

    pub fn poisoned(g: *const Game) bool {
        return g.traveler.ailments.poison.active();
    }

    pub fn putGas(g: *Game, slot: usize, cloud: GasCloud) void {
        g.gas[slot] = cloud;
        if (cloud.kind == .smoke) g.smoke_end = @max(g.smoke_end, slot + 1);
    }

    pub fn resetEncounter(g: *Game) void {
        g.clearFoes();
        g.firebombs.len = 0;
        g.pitch.len = 0;
        g.gas = @splat(.{});
        g.smoke_end = 0;
        g.hazards = .{};
    }

    pub fn clearFoes(g: *Game) void {
        g.sealed_boss = null;
        if (g.current.grabbed_by != null) g.endAction();
        g.spines.len = 0;
        g.fireballs.len = 0;
        g.quarrels.len = 0;
        g.fissures.len = 0;
        g.fissure_rings.len = 0;
        g.fungi = .{};
        g.pods = .{};
        g.pending_foes.clear();
        for (g.foes, g.foe_trails) |*f, *trail| {
            f.hp = 0;
            f.slain = null;
            f.climb = null;
            trail.len = 0;
        }
    }

    pub fn figurePosition(g: *const Game) V {
        return if (g.climb != null) g.pos.add(g.climb_shift) else g.pos;
    }

    pub fn focusPoint(g: *const Game) V {
        return g.figurePosition().add(v(0, play_camera.focus_y, 0));
    }

    pub fn fallProgress(g: *const Game) f32 {
        return calc.ramp(g.death_age, 0, fall_time);
    }

    pub fn readyToRise(g: *const Game) bool {
        return g.canRise() and g.death_age >= fall_time + death_hold;
    }

    pub fn canRise(g: *const Game) bool {
        return g.state == .dead and g.robbery.stage == .none;
    }

    pub fn collapse(g: *const Game) f32 {
        return calc.ramp(g.death_age + g.robbery.age, 0, fall_time);
    }

    pub fn slump(g: *const Game) f32 {
        return calc.ease(g.collapse(), 0, 0.5);
    }

    pub fn staggerArc(g: *const Game) f32 {
        if (g.current.grabbed_by != null) return 0;
        return if (g.current.action == .stagger) calc.arch(g.actionProgress()) else 0;
    }

    pub fn grabber(g: *const Game) ?*const Foe {
        const f = &g.foes[g.current.grabbed_by orelse return null];
        if (f.hp == 0 or !f.gripping()) return null;
        return f;
    }

    pub fn squeezed(g: *const Game) grab.Grip {
        const f = g.grabber() orelse return .{};
        return f.holdOf().?.at(f.recoverProgress());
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

    pub fn standAt(g: *Game, pos: V, face: V, compact_body: bool) void {
        g.pos = pos;
        g.face = face;
        g.turn_goal = null;
        g.script.resetLocationTracking();
        g.vision.climbing = false;
        g.compact_body = compact_body;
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

    // Catch-up ticks share one pursuit budget per frame.
    pub fn advanceTick(g: *Game, input: Input, area: *arena.Arena) void {
        g.advanceScriptedTick(input, area, null, false);
    }

    pub const Step = struct {
        before: V,
        heading: V,
        walking: bool = false,
        sprinted: bool = false,
        lock: ?struct { target: targeting.Target, hero: V, at: V } = null,
    };

    pub fn advanceScriptedTick(g: *Game, input: Input, area: *arena.Arena, map: ?*const world_file.World, held: bool) void {
        if (@import("game_minecart.zig").advance(g, input, area, held)) return;
        g.recordAttackRoot();
        var step = Step{ .before = g.pos, .heading = g.face };
        defer {
            g.updateHeldItems();
            g.finishMotion(&step, area);
            g.camera_lift.follow(g.pos.y - step.before.y, tick);
            g.finishLock(&step, area);
            g.vision.climbing = g.climb != null or g.pull() != null;
            tick_watch.lap(.finish);
        }
        var shoal = School.Shoal{ .schools = g.schools.slice(), .ground = area.groundMap() };
        shoal.start();
        defer shoal.finish();
        if (g.climb != null) g.velocity = zero;
        g.time += tick;
        const landings = game_surroundings.advanceSurroundings(g, area);
        tick_watch.lap(.surroundings);
        g.fadeReactions(held);
        if (g.canSwapEquipment()) if (g.pending_loadout) |loadout| g.editLoadout(loadout);
        game_surroundings.landImpacts(g, landings, area);
        g.feel.expireFeedback();
        if (!g.carried()) drift(&g.pos, &g.velocity, 10, area, g);
        game_foes.settleFoes(g, area);
        tick_watch.lap(.bodies);
        countDown(&g.fog_grace);
        if (g.crossing) |*pass| {
            g.advanceTurn();
            pass.age += tick;
            const duration = distXZ(pass.from, pass.to) / 2.65;
            g.pos = rl.math.vector3Lerp(pass.from, pass.to, calc.ease(pass.age, 0, duration));
            step.walking = true;
            g.advanceWhileCarried(&step, area);
            if (pass.age >= duration) {
                const mist = area.gates()[pass.gate].fog.?.mist;
                if (mist.boss) |boss| {
                    area.sealDoors(boss);
                    if (!mist.cleared) g.sealed_boss = boss;
                }
                g.crossing = null;
                g.fog_grace = 0.35;
            }
            return;
        }
        if (g.pull() != null) {
            game_hook.advancePull(g, &g.hook.?.phase.pulling);
            g.advanceWhileCarried(&step, area);
            return;
        }

        game_rest.kindleCrystals(g.crystals.slice(), g.resting);
        if (!game_hero.advanceUpright(g, input, &step, area)) return;
        if (!game_harm.sufferAilments(g, area)) return;
        if (g.current.grabbed_by != null) {
            if (g.grabber() != null) {
                g.advanceThreats(&step, area);
                if (g.current.grabbed_by != null and g.grabber() == null) g.endAction();
                return;
            }
            g.endAction();
        }
        var free_input = game_hero.struggle(g, input);
        if (g.traveler.ailments.confused.active()) free_input.reverseMovement();
        if (!game_hero.advanceInteraction(g, free_input, area, map)) return;
        if (g.holdsCharge() and (free_input.roll or (free_input.run and free_input.moving()))) {
            g.endAction();
            g.queue.clear();
        }
        const intent = game_hero.readIntent(g, free_input, &step, area);
        game_hero.braceForSprint(g, free_input);
        const action_input = game_hero.actOn(g, free_input, intent, &step, area);
        game_hero.recover(g, intent.request, step.sprinted);
        game_attack.advanceAction(g, action_input, &step.walking, area);
        if (g.state == .playing) g.advanceThreats(&step, area);
    }

    fn advanceWhileCarried(g: *Game, step: *const Step, area: *arena.Arena) void {
        game_harm.advanceAilments(g);
        if (game_harm.surviveExposure(g, area)) g.advanceThreats(step, area);
    }

    fn advanceThreats(g: *Game, step: *const Step, area: *arena.Arena) void {
        tick_watch.lap(.hero);
        game_projectiles.advanceProjectiles(g, step.before, area, true);
        tick_watch.lap(.projectiles);
        if (g.state == .playing) game_foes.advanceFoes(g, area);
        tick_watch.lap(.foes);
    }

    fn recordAttackRoot(g: *Game) void {
        if (g.current.action.strike() == null) return;
        if (g.current.roots) |*roots| {
            std.mem.copyBackwards(V, roots[1..], roots[0 .. roots.len - 1]);
            roots[0] = g.pos;
        }
    }

    fn finishMotion(g: *Game, step: *const Step, area: *arena.Arena) void {
        if (g.climb == null and !g.carried()) {
            area.settle(&g.pos, &g.fall, tick);
            game_bodies.restoreBody(g, area);
        }
        const gait_before = g.motion.gait;
        const roll_arch = if (g.current.action == .roll) calc.arch(g.actionProgress()) else 0;
        g.motion.step(v(g.pos.x - step.before.x, 0, g.pos.z - step.before.z), g.face, step.heading, .{ .walking = step.walking, .guarding = g.guard, .pivot = g.current.action.shot() != null or g.current.action == .cast or g.guard }, roll_arch, g.time, tick);
        if (g.fall == 0 and g.climb == null and g.pull() == null and g.state == .playing and g.resting == null) {
            if (g.motion.footfall(gait_before) != null) area.bridgeFootfall(g.pos);
            game_surroundings.heroWade(g, step.before, gait_before, area);
        }
    }

    fn finishLock(g: *Game, step: *const Step, area: *arena.Arena) void {
        const unchanged = if (step.lock) |lock|
            g.state == .playing and std.meta.eql(g.target, lock.target) and g.sight().stands(lock.target, area) and
                std.meta.eql(lock.hero, g.pos) and std.meta.eql(lock.at, g.sight().position(lock.target))
        else
            false;
        if (!unchanged) g.refreshTarget(area);
        g.motion.trackElevation(g.lockElevation(), tick);
    }

    pub fn fadeReactions(g: *Game, held: bool) void {
        g.feel.fade();
        const drawing = (g.current.action == .charged_shot and g.current.charge != null or g.riding()) and g.target == null and g.hasArrow();
        g.course_shown = calc.approach(g.course_shown, if (drawing) 1 else 0, tick / course_fade, tick / course_rise);
        g.traveler.poise.advance();
        countDown(&g.traveler.last_stand_grace);
        countDown(&g.traveler.riposte);
        if (!held) sim_time.countDownBy(&g.startled, 3);
        if (g.cave_frame) |*frame| {
            frame.weight = calc.approach(frame.weight, if (held) 1 else 0, 2.5 * tick, 3.5 * tick);
            if (frame.weight == 0) g.cave_frame = null;
        }
    }
};
