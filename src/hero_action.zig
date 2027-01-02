const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const projectiles = @import("projectile.zig");
const combat = @import("combat.zig");
const calc = @import("calc.zig");
const enum_fields = @import("enum_fields.zig");
const hero_motion = @import("hero_motion.zig");
const progression = @import("progression.zig");
const consumables = @import("consumables.zig");
const Rings = @import("rings.zig").Rings;

const V = rl.Vector3;
const Weight = combat.Weight;
const HitEffect = combat.HitEffect;
const BowShot = projectiles.BowShot;
const lengthXZ = calc.lengthXZ;

const zero = calc.zero;

pub const attack_time: f32 = 0.36;
pub const heavy_time: f32 = 0.63;
pub const roll_radius: f32 = arena.actor_radius * 0.5;
pub const max_hp = 500;
pub const max_stamina = 125;
const base_mana = 40;
// Stamina per second.
pub const run_cost: f32 = 14;
const stamina_regen: f32 = 42;
const guard_regen: f32 = 10;

pub fn percentFactor(percent: f32, reduces: bool) f32 {
    const fraction = percent / 100;
    return if (reduces) 1 - fraction else 1 + fraction;
}

pub const Stats = struct {
    const starting = 10;

    vitality: u8 = starting,
    endurance: u8 = starting,
    strength: u8 = starting,
    dexterity: u8 = starting,
    intelligence: u8 = starting,
    luck: u8 = starting,
    modifiers: std.EnumArray(progression.Modifier, u8) = .initFill(0),

    pub fn from(tree: progression.Tree, rings: Rings) Stats {
        var bonuses = tree.bonuses();
        bonuses.addRings(rings.active());
        var stats = Stats{};
        inline for (comptime std.enums.values(progression.Attribute)) |attr| {
            @field(stats, @tagName(attr)) += bonuses.attributes.get(attr);
        }
        stats.modifiers = bonuses.modifiers;
        return stats;
    }

    pub fn modifier(s: Stats, effect: progression.Modifier) f32 {
        return @floatFromInt(s.modifiers.get(effect));
    }

    pub fn factor(s: Stats, effect: progression.Modifier) f32 {
        return percentFactor(s.modifier(effect), effect.reduces());
    }

    pub fn total(s: Stats, effect: progression.Modifier) f32 {
        return switch (effect) {
            .max_health => @floatFromInt(s.maxHp()),
            .max_stamina => s.maxStamina(),
            .max_mana => s.maxMana(),
            .life_regen => s.modifier(.life_regen),
            .chaos_resist, .elemental_resist => 100 - s.modifier(effect),
            .fire_resist, .cold_resist, .lightning_resist => 100 - s.modifier(effect) - s.modifier(.elemental_resist),
            .poison_resist, .bleed_resist, .confusion_resist => s.ailmentBuildup(effect, 100),
            else => 100 * s.factor(effect),
        };
    }

    pub fn ailmentBuildup(s: Stats, effect: ?progression.Modifier, dose: f32) f32 {
        const specific = if (effect) |resist| s.modifier(resist) else 0;
        return dose * (1 - (s.modifier(.status_resist) + specific) / 100);
    }

    pub fn maxHp(s: Stats) u16 {
        return max_hp + 25 * @as(u16, s.vitality) - 25 * starting + s.modifiers.get(.max_health);
    }

    fn gained(stat: u8) f32 {
        return @as(f32, @floatFromInt(stat)) - starting;
    }

    pub fn maxStamina(s: Stats) f32 {
        return max_stamina + 5 * gained(s.endurance) + s.modifier(.max_stamina);
    }

    pub fn staminaRegen(s: Stats, guarding: bool) f32 {
        const base = if (guarding) guard_regen else stamina_regen;
        return base * (1 + gained(s.endurance) * 0.02);
    }

    pub fn maxMana(s: Stats) f32 {
        return base_mana + 3 * gained(s.intelligence) + s.modifier(.max_mana);
    }

    pub fn manaRegen(s: Stats) f32 {
        return 0.20 * gained(s.intelligence) * s.factor(.mana_regen);
    }

    pub fn weaponDamage(s: Stats, weapon: Weapon, base: u8) f64 {
        const attack = weapon.attack().?;
        const stat = enum_fields.at(&s, attack.scaling).*;
        const modifier_bonus: ?progression.Modifier = switch (attack.kind) {
            .bow => .bow_damage,
            .spell => .spell_damage,
            .melee => .melee_damage,
            .hook => null,
        };
        const bonus: u32 = if (modifier_bonus) |effect| s.modifiers.get(effect) else 0;
        const scaled = @as(u32, base) * (starting + @as(u32, stat)) * (100 + bonus);
        return @as(f64, @floatFromInt(scaled)) / (200 * starting);
    }

    pub fn rollsDrop(s: Stats, odds: u8, random: std.Random) bool {
        const chance = (starting + @as(u32, s.luck)) * (100 + @as(u32, s.modifiers.get(.item_drops)));
        return random.uintLessThan(u32, @as(u32, odds) * (2 * starting) * 100) < chance;
    }
};
pub const light_strike = Weight{ .time = attack_time, .cost = 14, .contact = 0.43, .advance = 0.29, .rumble = 0.18, .damage = 10, .hit = .{ .stun = 0.2, .knockback = 3.2, .spray = 2, .spray_power = 0.55, .stain = 0.055 } };
pub const heavy_strike = Weight{ .time = heavy_time, .cost = 20, .contact = 0.58, .advance = 0.74, .rumble = 0.30, .damage = 15, .hit = .{ .stun = 0.5, .knockback = 8.8, .spray = 4, .spray_power = 0.8, .stain = 0.09 } };
pub const light_reach: f32 = 1.85;

pub fn strikeReach(weapon: Weapon) f32 {
    return switch (weapon) {
        .needlepoint => 1.28,
        .mace => 1.56,
        .poleaxe => 2.19,
        .spear => 2.48,
        else => light_reach,
    };
}
pub const light_projectile_hit = HitEffect{ .stun = 0.10, .knockback = 1.1, .spray = 2, .spray_power = 0.4, .stain = 0.035 };
pub const quick_shot = BowShot{
    .weight = .{ .time = 0.36, .cost = 8, .contact = 0.52, .advance = 0, .rumble = 0.16, .damage = 8, .hit = light_projectile_hit },
    .pull = 0.305,
    .speed = 23,
    .reach = 12,
    .feedback = .hit,
};
pub const charged_shot = BowShot{
    .weight = .{ .time = 0.91, .cost = 22, .contact = 0.76, .advance = 0, .rumble = 0.26, .damage = 24, .hit = .{ .stun = 0.28, .knockback = 2.8, .spray = 3, .spray_power = 0.55, .stain = 0.055 } },
    .pull = 0.39,
    .speed = 30,
    .reach = 18,
    .feedback = .heavy_hit,
};

pub const hook_shot = Weight{ .time = 0.55, .cost = 16, .contact = 0.38, .advance = 0, .rumble = 0.28, .damage = 6, .hit = .{ .stun = 0.65, .knockback = 1.8, .spray = 2, .spray_power = 0.45, .stain = 0.035 } };

pub const Input = struct {
    move: V = zero,
    aim: V = zero,
    combat_press: ?Direction = null,
    toggle_lock: bool = false,
    switch_part: bool = false,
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
    guard_aim_from_move: bool = false,
    guard_release_aim: ?V = null,
    use_item: bool = false,
    cycle_item: bool = false,
    first_item: bool = false,
    interact: bool = false,

    pub fn moving(input: Input) bool {
        return input.move.x != 0 or input.move.z != 0;
    }

    pub fn guardActive(input: Input) bool {
        return input.guard or input.guard_pressed;
    }

    pub fn moveVelocity(input: Input, stance: struct { guarding: bool, can_run: bool }) V {
        const speed: f32 = if (stance.guarding) hero_motion.guard_speed else if (input.run and stance.can_run) hero_motion.sprint_speed else hero_motion.walk_speed;
        return input.velocityAt(speed);
    }

    pub fn velocityAt(input: Input, speed: f32) V {
        return rl.math.vector3Scale(input.move, speed / @max(1, lengthXZ(input.move)));
    }

    pub fn movingRoll(input: Input) bool {
        return input.roll and lengthXZ(input.move) > 0.1;
    }

    pub fn reverseMovement(input: *Input) void {
        input.move = input.move.negate();
        if (input.guard_aim_from_move) input.aim = input.aim.negate();
        if (input.combat_press) |*press| {
            if (press.from_move) press.direction = press.direction.negate();
        }
    }

    const Direction = struct { direction: V, moving_roll: bool, from_move: bool };

    pub fn bufferedPress(input: Input, facing: V, roll: bool) Direction {
        const move = roll or !input.hasAim();
        const direction = calc.directionOrFacing(if (move) input.move else input.aim, zero);
        const fallback = direction.x == 0 and direction.z == 0;
        return .{ .direction = if (fallback) facing else direction, .moving_roll = roll, .from_move = move and !fallback };
    }

    fn hasAim(input: Input) bool {
        return lengthXZ(input.aim) > 0.12;
    }

    pub fn combatDirection(input: Input) V {
        return if (input.movingRoll()) input.move else input.facingDirection();
    }

    pub fn facingDirection(input: Input) V {
        return if (input.hasAim()) input.aim else input.move;
    }

    pub const Field = std.meta.FieldEnum(Input);
    pub const CombatPress = struct { field: Field, action: Action };
    pub const latched_presses = [_]Field{ .guard_pressed, .interact, .use_item, .cycle_item, .first_item };
    pub const toggled_presses = [_]Field{ .toggle_lock, .switch_part, .swap_weapon, .swap_left };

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

pub const Action = enum {
    idle,
    swing,
    heavy,
    quick_shot,
    charged_shot,
    cast,
    hook,
    parry,
    roll,
    drink,
    stagger,

    pub fn forAttack(attack: Weapon.Attack, heavy: bool) Action {
        return switch (attack.kind) {
            .melee => if (heavy) .heavy else .swing,
            .bow => if (heavy) .charged_shot else .quick_shot,
            .spell => .cast,
            .hook => .hook,
        };
    }

    pub fn weight(a: Action, item: Weapon) ?Weight {
        if (a == .hook) return hook_shot;
        return strikeWeight(item, a) orelse if (a.shot()) |profile| profile.weight else null;
    }

    pub fn takesEitherHand(a: Action) bool {
        return a.strike() != null or a == .cast or a == .hook;
    }

    pub fn strike(a: Action) ?Weight {
        return switch (a) {
            .swing => light_strike,
            .heavy => heavy_strike,
            .idle, .quick_shot, .charged_shot, .cast, .hook, .parry, .roll, .drink, .stagger => null,
        };
    }

    pub fn shot(a: Action) ?*const BowShot {
        return switch (a) {
            .quick_shot => &quick_shot,
            .charged_shot => &charged_shot,
            .idle, .swing, .heavy, .cast, .hook, .parry, .roll, .drink, .stagger => null,
        };
    }
};

pub const Weapon = progression.Item;
pub const flame_damage = 4;
pub const moth_damage = 3;

pub fn flameBonus(weapon: Weapon, burning: bool) u8 {
    return if (weapon == .flame_bow and burning) flame_damage else 0;
}

pub fn lightningBonus(loadout: progression.Loadout, weapon: Weapon, buffs: consumables.Buffs) u8 {
    const moth: u8 = if (!weapon.twoHanded() and loadout.wielded(.left) == .moth_lantern) moth_damage else 0;
    const wax: u8 = if (buffs.wax > 0 and Weapon.isMelee(weapon)) consumables.wax_damage else 0;
    return moth + wax;
}

pub const HeldItem = struct {
    item: ?Weapon,
    hand: progression.Hand,
    opacity: f32 = 1,

    pub fn update(held: *HeldItem, next: HeldItem, step: f32) void {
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

pub fn posedItems(loadout: progression.Loadout) struct { main: HeldItem, off: HeldItem } {
    const right = loadout.wielded(.right);
    const left = loadout.wielded(.left);
    const left_uses_both = if (left) |item| item.twoHanded() else false;
    return .{
        .main = .{ .item = if (left_uses_both) left else right, .hand = if (left_uses_both) .left else .right },
        .off = .{ .item = if (left_uses_both) null else left, .hand = .left },
    };
}

pub const starting_items = posedItems(.{});

pub fn strikeWeight(item: Weapon, action: Action) ?Weight {
    var weight = action.strike() orelse return null;
    const heavy = action == .heavy;
    switch (item) {
        .needlepoint => {
            weight.time = if (heavy) 0.42 else 0.25;
            weight.damage = if (heavy) 10 else 6;
            weight.cost = if (heavy) 14 else 9;
            weight.advance = if (heavy) 0.44 else 0.18;
            weight.hit.stun *= 0.45;
            weight.hit.knockback *= 0.35;
            weight.hit.buildup = .bleed;
            weight.rumble *= 0.7;
        },
        .mace => {
            weight.time = if (heavy) 0.87 else 0.56;
            weight.damage = if (heavy) 27 else 16;
            weight.cost = if (heavy) 33 else 21;
            weight.advance = if (heavy) 0.52 else 0.24;
            weight.hit.stun = if (heavy) 0.62 else 0.39;
            weight.rumble *= 1.35;
        },
        .poleaxe => {
            weight.time = if (heavy) 0.98 else 0.65;
            weight.damage = if (heavy) 31 else 18;
            weight.cost = if (heavy) 37 else 24;
            weight.advance = if (heavy) 0.66 else 0.34;
            weight.hit.knockback *= 1.3;
            weight.rumble *= 1.25;
        },
        .spear => {
            weight.time = if (heavy) 0.72 else 0.44;
            weight.damage = if (heavy) 20 else 12;
            weight.cost = if (heavy) 27 else 17;
            weight.advance = if (heavy) 0.88 else 0.32;
            weight.hit.stun *= 0.75;
            weight.hit.knockback *= 0.75;
        },
        else => {},
    }
    return weight;
}
pub const Charge = struct {
    pub const Source = enum { heavy, off_hand };
    pub const Phase = enum { drawing, committed, held };
    source: Source,
    phase: Phase = .drawing,

    pub fn releaseAim(charge: Charge, input: Input) ?V {
        return switch (charge.source) {
            .heavy => input.heavy_release_aim,
            .off_hand => input.guard_release_aim,
        };
    }

    pub fn held(charge: Charge, input: Input) bool {
        return switch (charge.source) {
            .heavy => input.heavy_held,
            .off_hand => input.guard,
        };
    }

    pub fn released(charge: Charge, input: Input) bool {
        return charge.releaseAim(input) != null or !charge.held(input);
    }
};

test "allocations reach every derived character attribute" {
    const tree = try @import("game_fixture.zig").treeWith(&.{ .strength, .vitality, .dexterity, .endurance, .intelligence, .luck });
    const stats = Stats.from(tree, .{});
    const base = Stats{};
    inline for (comptime std.enums.values(progression.Attribute)) |attr| {
        try std.testing.expect(@field(stats, @tagName(attr)) > @field(base, @tagName(attr)));
    }
    try std.testing.expect(stats.maxMana() > base.maxMana());
    try std.testing.expectEqual(@as(f32, 0), base.manaRegen());
    try std.testing.expect(stats.manaRegen() > 0);
}

test "each ring adds exactly its stated bonus, and every bonus together leaves costs and buildup above zero" {
    const Ring = @import("rings.zig").Ring;
    const base = Stats{};
    for (std.enums.values(Ring)) |ring| {
        var rings = Rings.every_ring;
        try std.testing.expectEqual(base, Stats.from(.{}, rings));
        rings.wear(Rings.slots - 1, ring);
        const stats = Stats.from(.{}, rings);
        const bonus = ring.bonus() orelse {
            try std.testing.expectEqual(base, stats);
            continue;
        };
        const effect = bonus.effect.modifier;
        const gain: f32 = @floatFromInt(bonus.gain);
        try std.testing.expectApproxEqAbs(base.total(effect) + if (effect.reduces()) -gain else gain, stats.total(effect), 0.001);
    }
    const most = Stats{ .modifiers = progression.maximum_bonuses.modifiers };
    for (std.enums.values(progression.Modifier)) |effect| if (effect.reduces()) try std.testing.expect(most.total(effect) > 0);
}

test "the Magpie Ring doubles an eligible drop" {
    var rings = Rings.every_ring;
    rings.wear(0, .magpie_ring);
    const lucky = Stats.from(.{}, rings);
    const odds = 4;
    var plain_drops: usize = 0;
    var ringed_drops: usize = 0;
    const rolls = 40_000;
    var seed = std.Random.DefaultPrng.init(7);
    for (0..rolls) |_| {
        if ((Stats{}).rollsDrop(odds, seed.random())) plain_drops += 1;
        if (lucky.rollsDrop(odds, seed.random())) ringed_drops += 1;
    }
    try std.testing.expectApproxEqAbs(@as(f64, 1.0 / 4.0), @as(f64, @floatFromInt(plain_drops)) / rolls, 0.01);
    try std.testing.expectApproxEqAbs(@as(f64, 2.0 / 4.0), @as(f64, @floatFromInt(ringed_drops)) / rolls, 0.01);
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

pub const roll_time: f32 = 0.46;
pub const roll_speed: f32 = 11.8;
pub const roll_recovery_start: f32 = 0.68;
pub const roll_landing: f32 = 0.80;
pub const roll_exit_end: f32 = 0.96;

pub fn rollExit(progress: f32) f32 {
    return calc.ease(progress, 0.27, roll_exit_end);
}
pub const starting_life_flasks = progression.starting_flasks;
pub const starting_mana_flasks: u8 = 0;
pub const drink_time: f32 = 1.5;
pub const drink_commit: f32 = 0.2;
pub const drink_effect: f32 = 0.7;
pub const echo_release: f32 = 0.94;
pub const roll_cost: f32 = 20;
pub const block_cost: f32 = 20;
pub const parry_refund: f32 = 12;
pub const sprint_recovery: f32 = 16;
pub const flask_heal: u16 = 275;
pub const flask_mana_fraction: f32 = 0.5;
pub const queue_window: f32 = 0.15;
pub const chain_window: f32 = 0.25;
pub const parry_duration: f32 = 0.40;
pub const parry_open: f32 = 0.05 / parry_duration;
pub const parry_close: f32 = parry_open + 0.145 / parry_duration;
pub const parry_reel: f32 = 1.16;
pub const riposte_window: f32 = 3;
// Stun is measured in parries: a foe of unit poise is stunned by one.
pub const parry_stun: f32 = 1;
pub const starting_arrows: u8 = 10;

pub const SpellTuning = struct {
    const Potency = struct {
        wand: u8,
        staff: u8,

        pub fn of(p: Potency, weapon: Weapon) u8 {
            return if (weapon == .staff) p.staff else p.wand;
        }
    };

    mana: f32,
    damage: Potency,
    hit: HitEffect = light_projectile_hit,
};
pub const firebolt = SpellTuning{ .mana = 9, .damage = .{ .wand = 19, .staff = 30 }, .hit = fire: {
    var hit = light_projectile_hit;
    hit.element = .fire;
    break :fire hit;
} };

pub fn fireboltHit(staff: bool) HitEffect {
    var hit = firebolt.hit;
    if (staff) {
        hit.stun = 0.19;
        hit.knockback = 2.25;
    }
    return hit;
}

pub fn spellTuning(spell: progression.Spell) *const SpellTuning {
    return switch (spell) {
        .firebolt => &firebolt,
    };
}

pub const cast_time: f32 = 0.51;
const staff_cast_time: f32 = 0.84;
pub const cast_channel: f32 = 0.42;
pub const cast_release: f32 = 0.58;

pub fn castTime(item: Weapon) f32 {
    return if (item == .staff) staff_cast_time else cast_time;
}

pub fn castOverlap(comptime lifetime: f32) usize {
    const fastest = Stats{ .modifiers = progression.maximum_bonuses.modifiers };
    const release = @min(cast_time, staff_cast_time) * fastest.factor(.cast_time) * cast_release;
    return @import("sim_time.zig").overlap(lifetime, release);
}

pub const bow_ready_share: f32 = 0.52;
pub const hook_raise_share: f32 = 0.71;
pub const action_recovery_delay: f32 = 0.28;
pub const cast_stamina: f32 = 12;

test "committing to a heavy blow buys more damage per stamina at later contact" {
    for (std.enums.values(Weapon)) |weapon| {
        if (!weapon.isMelee()) continue;
        const quick = strikeWeight(weapon, .swing).?;
        const committed = strikeWeight(weapon, .heavy).?;
        try std.testing.expect(committed.time * committed.contact > 1.8 * quick.time * quick.contact);
        try std.testing.expect(calc.number(committed.damage) / committed.cost > calc.number(quick.damage) / quick.cost);
        try std.testing.expect(committed.hit.stun > quick.hit.stun and committed.hit.knockback > quick.hit.knockback);
    }
}

test "weapon recovery and stamina pay for reach, burst and sustained damage" {
    const sword = strikeWeight(.sword, .swing).?;
    const spear = strikeWeight(.spear, .swing).?;
    const axe = strikeWeight(.poleaxe, .heavy).?;
    const mace = strikeWeight(.mace, .heavy).?;
    try std.testing.expect(calc.number(sword.damage) / sword.cost > calc.number(spear.damage) / spear.cost);
    try std.testing.expect(calc.number(axe.damage) / axe.cost > calc.number(mace.damage) / mace.cost);
    try std.testing.expect(sword.time * (1 - sword.contact) < spear.time * (1 - spear.contact));
    try std.testing.expect(axe.time * (1 - axe.contact) > mace.time * (1 - mace.contact));
    try std.testing.expect(calc.number(charged_shot.weight.damage) / charged_shot.weight.cost > calc.number(quick_shot.weight.damage) / quick_shot.weight.cost);
    try std.testing.expect(castTime(.wand) * (1 - cast_release) < castTime(.staff) * (1 - cast_release));
    try std.testing.expect(fireboltHit(true).stun > fireboltHit(false).stun);
    try std.testing.expect(fireboltHit(true).knockback > fireboltHit(false).knockback);
}

test "weapon tradeoffs preserve speed, reach, stagger and displacement" {
    for ([_]Action{ .swing, .heavy }) |action| {
        const sword = strikeWeight(.sword, action).?;
        const spear = strikeWeight(.spear, action).?;
        const mace = strikeWeight(.mace, action).?;
        const axe = strikeWeight(.poleaxe, action).?;
        try std.testing.expect(sword.time < spear.time and spear.time < mace.time and mace.time < axe.time);
        try std.testing.expect(spear.advance > sword.advance and mace.advance < sword.advance);
        try std.testing.expect(mace.hit.stun > axe.hit.stun and axe.hit.knockback > mace.hit.knockback);
        try std.testing.expect(sword.cost < mace.cost and mace.cost < axe.cost);
        const baseline = @as(f32, @floatFromInt(light_strike.damage)) / light_strike.time;
        for ([_]Weight{ sword, spear, mace, axe }) |move| {
            const rate = @as(f32, @floatFromInt(move.damage)) / move.time;
            try std.testing.expect(rate >= baseline * 0.80 and rate <= baseline * 1.15);
        }
    }
    try std.testing.expect(strikeReach(.spear) > strikeReach(.poleaxe) and strikeReach(.poleaxe) > strikeReach(.sword) and strikeReach(.sword) > strikeReach(.mace));
    try std.testing.expect(castTime(.staff) > castTime(.wand) and firebolt.damage.staff > firebolt.damage.wand);
    try std.testing.expect(quick_shot.weight.cost < charged_shot.weight.cost and quick_shot.reach < charged_shot.reach);
    try std.testing.expect(hook_shot.hit.stun > strikeWeight(.mace, .heavy).?.hit.stun);
}
