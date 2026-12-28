const std = @import("std");
const text_format = @import("text_format.zig");

pub const Attribute = enum {
    strength,
    dexterity,
    intelligence,
    vitality,
    endurance,
    luck,

    pub fn name(attribute: Attribute) [:0]const u8 {
        return switch (attribute) {
            .strength => "Strength",
            .dexterity => "Dexterity",
            .intelligence => "Intelligence",
            .vitality => "Vitality",
            .endurance => "Endurance",
            .luck => "Luck",
        };
    }
};
pub const Branch = enum { root, strength, dexterity, intelligence };

pub const NodeId = enum(u8) {
    root = 0,
    strength = 1,
    vitality = 2,
    strength_mastery = 3,
    dexterity = 4,
    endurance = 5,
    dexterity_mastery = 6,
    intelligence = 7,
    luck = 8,
    intelligence_mastery = 9,
    fortitude = 10,
    agility = 11,
    intuition = 12,
    iron_frame = 13,
    heavy_hands = 14,
    titan_grip = 15,
    giants_might = 16,
    hardy = 17,
    mending = 18,
    deep_reserves = 19,
    second_wind = 20,
    tough_hide = 21,
    iron_blood = 22,
    evergreen = 23,
    firm_grip = 24,
    concussion = 25,
    battering_ram = 26,
    bone_breaker = 27,
    shake_it_off = 28,
    unyielding = 29,
    earthshaker = 30,
    clean_blood = 31,
    antivenom = 32,
    clotting = 33,
    purity = 34,
    steadfast = 35,
    brutal_force = 36,
    iron_wall = 37,
    bastion = 38,
    scar_tissue = 39,
    bloodletting = 40,
    sanguine = 41,
    defiance = 42,
    spoils_of_battle = 43,
    last_stand = 44,
    keen_eye = 45,
    longshot = 46,
    eagle_eye = 47,
    deadeye = 48,
    sure_footed = 49,
    light_step = 50,
    open_stride = 51,
    fleetfoot = 52,
    track_runner = 53,
    marathon = 54,
    windrunner = 55,
    fletching = 56,
    marksman = 57,
    straight_flight = 58,
    piercing_shot = 59,
    keen_draw = 60,
    far_target = 61,
    bullseye = 62,
    tumble = 63,
    quickstep = 64,
    soft_landing = 65,
    slipstream = 66,
    blade_dance = 67,
    finesse = 68,
    swift_guard = 69,
    counterstep = 70,
    trailcraft = 71,
    nimble = 72,
    unbound = 73,
    vital_spots = 74,
    pinpoint = 75,
    perfect_shot = 76,
    focus = 77,
    spellcraft = 78,
    lucidity = 79,
    archmage = 80,
    steady_hands = 81,
    short_incantation = 82,
    quick_thought = 83,
    quick_cast = 84,
    serendipity = 85,
    clear_mind = 86,
    effortless_cast = 87,
    living_vessel = 88,
    conservation = 89,
    font = 90,
    deep_well = 91,
    channel = 92,
    economy = 93,
    wellspring = 94,
    fortunate_sign = 95,
    heat_ward = 96,
    frost_ward = 97,
    prismatic_ward = 98,
    vigil = 99,
    storm_ward = 100,
    void_ward = 101,
    aegis = 102,
    ember_ward = 103,
    winter_ward = 104,
    deep_ward = 105,
    thunder_ward = 106,
    siphon = 107,
    fragment_font = 108,
};

pub const Modifier = enum {
    life_regen,
    melee_damage,
    stun,
    knockback,
    stagger_recovery,
    status_resist,
    poison_resist,
    bleed_resist,
    guard_cost,
    bow_damage,
    bow_reach,
    move_speed,
    sprint_cost,
    dodge_cost,
    dodge_window,
    parry_refund,
    spell_damage,
    cast_time,
    mana_cost,
    mana_regen,
    max_health,
    max_stamina,
    max_mana,
    confusion_resist,
    fire_resist,
    cold_resist,
    lightning_resist,
    elemental_resist,
    chaos_resist,
    item_drops,
    riposte_damage,

    pub fn label(effect: Modifier) [:0]const u8 {
        return switch (effect) {
            .life_regen => "life per second",
            .melee_damage => "melee damage",
            .stun => "melee stun buildup",
            .knockback => "melee knockback",
            .stagger_recovery => "stagger duration",
            .status_resist => "ailment buildup",
            .poison_resist => "poison buildup",
            .bleed_resist => "bleed buildup",
            .guard_cost => "block stamina cost",
            .bow_damage => "bow damage",
            .bow_reach => "bow range",
            .move_speed => "movement speed",
            .sprint_cost => "sprint stamina cost",
            .dodge_cost => "dodge stamina cost",
            .dodge_window => "dodge invulnerability",
            .parry_refund => "stamina from parries",
            .spell_damage => "spell damage",
            .cast_time => "cast time",
            .mana_cost => "mana cost",
            .mana_regen => "mana regeneration",
            .max_health => "maximum health",
            .max_stamina => "maximum stamina",
            .max_mana => "maximum mana",
            .confusion_resist => "confusion buildup",
            .fire_resist => "fire damage taken",
            .cold_resist => "cold damage taken",
            .lightning_resist => "lightning damage taken",
            .elemental_resist => "elemental damage taken",
            .chaos_resist => "chaos damage taken",
            .item_drops => "item drops",
            .riposte_damage => "riposte damage",
        };
    }

    pub fn title(effect: Modifier) [:0]const u8 {
        return switch (effect) {
            inline else => |tag| comptime capital: {
                const text = tag.label();
                break :capital std.fmt.comptimePrint("{c}{s}", .{ std.ascii.toUpper(text[0]), text[1..] });
            },
        };
    }

    pub fn flat(effect: Modifier) bool {
        return switch (effect) {
            .life_regen, .max_health, .max_stamina, .max_mana => true,
            else => false,
        };
    }

    pub fn reduces(effect: Modifier) bool {
        return switch (effect) {
            .stagger_recovery, .status_resist, .poison_resist, .bleed_resist, .confusion_resist, .fire_resist, .cold_resist, .lightning_resist, .elemental_resist, .chaos_resist, .guard_cost, .sprint_cost, .dodge_cost, .cast_time, .mana_cost => true,
            .life_regen, .melee_damage, .stun, .knockback, .bow_damage, .bow_reach, .move_speed, .dodge_window, .parry_refund, .spell_damage, .mana_regen, .max_health, .max_stamina, .max_mana, .item_drops, .riposte_damage => false,
        };
    }
};

pub const Planned = enum {
    life_leech,
    life_on_kill,
    critical_chance,
    critical_damage,
    mana_leech,
    mana_on_kill,

    pub fn label(effect: Planned) [:0]const u8 {
        return switch (effect) {
            .life_leech => "life leech",
            .life_on_kill => "life on kill",
            .critical_chance => "critical hit chance",
            .critical_damage => "critical damage",
            .mana_leech => "mana leech",
            .mana_on_kill => "mana on kill",
        };
    }

    pub fn flat(effect: Planned) bool {
        return effect == .life_on_kill or effect == .mana_on_kill;
    }
};

pub const Effect = union(enum) { attribute: Attribute, modifier: Modifier, planned: Planned };
pub const Bonus = struct {
    effect: Effect,
    gain: u8,

    pub const Text = text_format.Format("{s}{d}{s} {s}", .{ 1, u8, 1, bonus_label_max });

    pub fn modifying(effect: Modifier, gain: u8) Bonus {
        return .{ .effect = .{ .modifier = effect }, .gain = gain };
    }

    pub fn print(b: Bonus, buf: *Text.Buffer) [:0]const u8 {
        return switch (b.effect) {
            .attribute => |attribute| Text.print(buf, .{ "+", b.gain, "", attribute.name() }),
            .modifier => |effect| Text.print(buf, .{ if (effect.reduces()) "-" else "+", b.gain, if (effect.flat()) "" else "%", effect.label() }),
            .planned => |effect| Text.print(buf, .{ "+", b.gain, if (effect.flat()) "" else "%", effect.label() }),
        };
    }
};
pub const Capstone = enum {
    planned,
    evergreen,
    earthshaker,
    bastion,
    last_stand,
    windrunner,
    slipstream,
    deadeye,
    wellspring,

    pub const evergreen_share_percent = 25;
    pub const evergreen_seconds = 3;
    pub const earthshaker_bonus_percent = 50;
    pub const last_stand_seconds: f32 = 1.5;
    pub const windrunner_discount_percent = 50;
    pub const deadeye_bonus_percent = 50;

    pub fn description(capstone: Capstone) []const [:0]const u8 {
        return switch (capstone) {
            .planned => &.{"Capstone effect planned"},
            .evergreen => &.{
                std.fmt.comptimePrint("Recover {d}% of life lost to hits", .{evergreen_share_percent}),
                std.fmt.comptimePrint("over {d} seconds.", .{evergreen_seconds}),
            },
            .earthshaker => &.{ "Foes you stun stay stunned", std.fmt.comptimePrint("{d}% longer.", .{earthshaker_bonus_percent}) },
            .bastion => &.{ "Stamina recovers at its normal", "rate while you guard." },
            .last_stand => &.{ "Survive lethal damage at 1 life", std.fmt.comptimePrint("and take no damage for {d} seconds.", .{last_stand_seconds}), "Refreshes at a crystal rest." },
            .windrunner => &.{ std.fmt.comptimePrint("Spend {d}% less stamina sprinting.", .{windrunner_discount_percent}), "Recover as soon as you stop." },
            .slipstream => &.{"Dodge through foes."},
            .deadeye => &.{std.fmt.comptimePrint("Arrows fly {d}% faster.", .{deadeye_bonus_percent})},
            .wellspring => &.{ "Mana keeps recovering while", "you cast or hold a charge." },
        };
    }
};

pub const Node = struct {
    label: [:0]const u8,
    branch: Branch,
    point: [2]f32,
    links: []const NodeId,
    bonus: ?Bonus,
    major: bool,
    capstone: ?Capstone = null,

    fn crown(n: Node, capstone: Capstone) Node {
        var outer = n;
        outer.capstone = capstone;
        return outer;
    }

    pub fn planned(n: Node) bool {
        return if (n.bonus) |b| b.effect == .planned else false;
    }
};

const spokes = @typeInfo(Branch).@"enum".fields.len - 1;
const spoke_turn = std.math.tau / @as(f32, spokes);
const column_step: f32 = 27;
const outer_column: f32 = 3;
const ring_bend = column_step * spokes * (2 * outer_column + 1) / std.math.tau;

fn heading(branch: Branch) f32 {
    const spoke: f32 = switch (branch) {
        .root, .intelligence => 0,
        .dexterity => 1,
        .strength => 2,
    };
    return -std.math.pi / 2.0 + spoke_turn * spoke;
}

fn polar(angle: f32, radius: f32) [2]f32 {
    return .{ radius * @cos(angle), radius * @sin(angle) };
}

fn sector(branch: Branch, comptime column: f32, y: f32) [2]f32 {
    if (@abs(column) > outer_column) @compileError("passive node beyond the outer column");
    if (y == 0) return .{ 0, 0 };
    return polar(heading(branch) + column * column_step / @min(y, ring_bend), y);
}

fn seam(branch: Branch, radius: f32) [2]f32 {
    return polar(heading(branch) + spoke_turn / 2, radius);
}

fn node(label: [:0]const u8, branch: Branch, point: [2]f32, links: []const NodeId, bonus: ?Bonus, major: bool) Node {
    return .{ .label = label, .branch = branch, .point = point, .links = links, .bonus = bonus, .major = major };
}

fn attr(attribute: Attribute, gain: u8) Bonus {
    return .{ .effect = .{ .attribute = attribute }, .gain = gain };
}

const mod = Bonus.modifying;

fn stub(effect: Planned, gain: u8) Bonus {
    return .{ .effect = .{ .planned = effect }, .gain = gain };
}

const bonus_label_max = @max(text_format.longest(Attribute, Attribute.name), text_format.longest(Modifier, Modifier.label), text_format.longest(Planned, Planned.label));
pub const label_max = text_format.longest(NodeId, struct {
    fn name(id: NodeId) []const u8 {
        return nodes.get(id).label;
    }
}.name);

pub const nodes = std.EnumArray(NodeId, Node).init(.{
    .root = node("Root", .root, sector(.root, 0, 0), &.{}, null, true),
    .strength = node("Strength", .strength, sector(.strength, 0, 29), &.{.root}, attr(.strength, 2), true),
    .vitality = node("Vitality", .strength, sector(.strength, 0, 58), &.{.strength}, attr(.vitality, 2), false),
    .strength_mastery = node("Strength mastery", .strength, sector(.strength, 0, 87), &.{.vitality}, attr(.strength, 4), true),
    .dexterity = node("Dexterity", .dexterity, sector(.dexterity, 0, 29), &.{.root}, attr(.dexterity, 2), true),
    .endurance = node("Endurance", .dexterity, sector(.dexterity, 0, 58), &.{.dexterity}, attr(.endurance, 2), false),
    .dexterity_mastery = node("Dexterity mastery", .dexterity, sector(.dexterity, 0, 87), &.{.endurance}, attr(.dexterity, 4), true),
    .intelligence = node("Intelligence", .intelligence, sector(.intelligence, 0, 29), &.{.root}, attr(.intelligence, 2), true),
    .luck = node("Luck", .intelligence, sector(.intelligence, 0, 58), &.{.intelligence}, attr(.luck, 2), false),
    .intelligence_mastery = node("Intelligence mastery", .intelligence, sector(.intelligence, 0, 87), &.{.luck}, attr(.intelligence, 4), true),
    .fortitude = node("Fortitude", .strength, seam(.dexterity, 30), &.{ .vitality, .endurance }, attr(.vitality, 2), false),
    .agility = node("Agility", .dexterity, seam(.intelligence, 30), &.{ .endurance, .luck }, attr(.endurance, 2), false),
    .intuition = node("Intuition", .intelligence, seam(.strength, 30), &.{ .luck, .vitality }, attr(.luck, 2), false),
    .iron_frame = node("Iron frame", .strength, sector(.strength, 0, 114), &.{ .strength_mastery, .deep_reserves, .battering_ram }, attr(.strength, 3), false),
    .heavy_hands = node("Heavy hands", .strength, sector(.strength, 0, 141), &.{ .iron_frame, .second_wind, .bone_breaker }, mod(.melee_damage, 8), false),
    .titan_grip = node("Titan grip", .strength, sector(.strength, 0, 168), &.{ .heavy_hands, .tough_hide, .shake_it_off }, attr(.strength, 4), false),
    .giants_might = node("Giant's might", .strength, sector(.strength, 0, 195), &.{.titan_grip}, mod(.melee_damage, 12), true).crown(.planned),
    .hardy = node("Hardy", .strength, sector(.strength, -1, 52), &.{.vitality}, attr(.vitality, 2), false),
    .mending = node("Mending", .strength, sector(.strength, -1, 77), &.{.hardy}, mod(.life_regen, 5), false),
    .deep_reserves = node("Deep reserves", .strength, sector(.strength, -1, 104), &.{.mending}, attr(.vitality, 3), false),
    .second_wind = node("Second wind", .strength, sector(.strength, -1, 131), &.{.deep_reserves}, mod(.life_regen, 5), false),
    .tough_hide = node("Tough hide", .strength, sector(.strength, -1, 158), &.{.second_wind}, attr(.vitality, 3), false),
    .iron_blood = node("Iron blood", .strength, sector(.strength, -1, 185), &.{.tough_hide}, mod(.status_resist, 8), false),
    .evergreen = node("Evergreen", .strength, sector(.strength, -1, 212), &.{.iron_blood}, mod(.life_regen, 10), true).crown(.evergreen),
    .firm_grip = node("Firm grip", .strength, sector(.strength, 1, 52), &.{.vitality}, attr(.strength, 2), false),
    .concussion = node("Concussion", .strength, sector(.strength, 1, 77), &.{.firm_grip}, mod(.stun, 8), false),
    .battering_ram = node("Battering ram", .strength, sector(.strength, 1, 104), &.{.concussion}, mod(.knockback, 8), false),
    .bone_breaker = node("Bone breaker", .strength, sector(.strength, 1, 131), &.{.battering_ram}, mod(.stun, 12), false),
    .shake_it_off = node("Shake it off", .strength, sector(.strength, 1, 158), &.{.bone_breaker}, mod(.stagger_recovery, 8), false),
    .unyielding = node("Unyielding", .strength, sector(.strength, 1, 185), &.{.shake_it_off}, attr(.strength, 3), false),
    .earthshaker = node("Earthshaker", .strength, sector(.strength, 1, 212), &.{.unyielding}, mod(.stun, 15), true).crown(.earthshaker),
    .clean_blood = node("Clean blood", .strength, sector(.strength, -2, 99), &.{.deep_reserves}, mod(.status_resist, 5), false),
    .antivenom = node("Antivenom", .strength, sector(.strength, -2, 126), &.{.clean_blood}, mod(.poison_resist, 8), false),
    .clotting = node("Clotting", .strength, sector(.strength, -2, 153), &.{ .antivenom, .tough_hide }, mod(.bleed_resist, 8), false),
    .purity = node("Purity", .strength, sector(.strength, -2, 180), &.{.clotting}, mod(.status_resist, 10), true).crown(.planned),
    .steadfast = node("Steadfast", .strength, sector(.strength, 2, 99), &.{.battering_ram}, mod(.stagger_recovery, 5), false),
    .brutal_force = node("Brutal force", .strength, sector(.strength, 2, 126), &.{.steadfast}, mod(.knockback, 12), false),
    .iron_wall = node("Iron wall", .strength, sector(.strength, 2, 153), &.{ .brutal_force, .shake_it_off }, mod(.guard_cost, 10), false),
    .bastion = node("Bastion", .strength, sector(.strength, 2, 180), &.{.iron_wall}, mod(.guard_cost, 15), true).crown(.bastion),
    .scar_tissue = node("Scar tissue", .strength, sector(.strength, -3, 126), &.{ .antivenom, .vital_spots }, attr(.vitality, 2), false),
    .bloodletting = node("Bloodletting", .strength, sector(.strength, -3, 153), &.{ .scar_tissue, .pinpoint }, stub(.life_leech, 1), false),
    .sanguine = node("Sanguine", .strength, sector(.strength, -3, 180), &.{ .bloodletting, .purity }, stub(.life_leech, 2), true).crown(.planned),
    .defiance = node("Defiance", .strength, sector(.strength, 3, 126), &.{.brutal_force}, attr(.vitality, 2), false),
    .spoils_of_battle = node("Spoils of battle", .strength, sector(.strength, 3, 153), &.{.defiance}, stub(.life_on_kill, 2), false),
    .last_stand = node("Last stand", .strength, sector(.strength, 3, 180), &.{ .spoils_of_battle, .bastion }, null, true).crown(.last_stand),
    .keen_eye = node("Keen eye", .dexterity, sector(.dexterity, 0, 114), &.{ .dexterity_mastery, .open_stride, .straight_flight }, attr(.dexterity, 3), false),
    .longshot = node("Longshot", .dexterity, sector(.dexterity, 0, 141), &.{ .keen_eye, .fleetfoot, .piercing_shot }, mod(.bow_reach, 8), false),
    .eagle_eye = node("Eagle eye", .dexterity, sector(.dexterity, 0, 168), &.{ .longshot, .track_runner, .keen_draw }, attr(.dexterity, 4), false),
    .deadeye = node("Deadeye", .dexterity, sector(.dexterity, 0, 195), &.{.eagle_eye}, mod(.bow_damage, 16), true).crown(.deadeye),
    .sure_footed = node("Sure-footed", .dexterity, sector(.dexterity, -1, 52), &.{.endurance}, attr(.endurance, 2), false),
    .light_step = node("Light step", .dexterity, sector(.dexterity, -1, 77), &.{.sure_footed}, mod(.move_speed, 3), false),
    .open_stride = node("Open stride", .dexterity, sector(.dexterity, -1, 104), &.{.light_step}, attr(.endurance, 3), false),
    .fleetfoot = node("Fleetfoot", .dexterity, sector(.dexterity, -1, 131), &.{.open_stride}, mod(.move_speed, 4), false),
    .track_runner = node("Track runner", .dexterity, sector(.dexterity, -1, 158), &.{.fleetfoot}, mod(.sprint_cost, 10), false),
    .marathon = node("Marathon", .dexterity, sector(.dexterity, -1, 185), &.{.track_runner}, attr(.endurance, 3), false),
    .windrunner = node("Windrunner", .dexterity, sector(.dexterity, -1, 212), &.{.marathon}, mod(.move_speed, 5), true).crown(.windrunner),
    .fletching = node("Fletching", .dexterity, sector(.dexterity, 1, 52), &.{.endurance}, attr(.dexterity, 2), false),
    .marksman = node("Marksman", .dexterity, sector(.dexterity, 1, 77), &.{.fletching}, mod(.bow_damage, 8), false),
    .straight_flight = node("Straight flight", .dexterity, sector(.dexterity, 1, 104), &.{.marksman}, mod(.bow_reach, 8), false),
    .piercing_shot = node("Piercing shot", .dexterity, sector(.dexterity, 1, 131), &.{.straight_flight}, mod(.bow_damage, 12), false),
    .keen_draw = node("Keen draw", .dexterity, sector(.dexterity, 1, 158), &.{.piercing_shot}, attr(.dexterity, 3), false),
    .far_target = node("Far target", .dexterity, sector(.dexterity, 1, 185), &.{.keen_draw}, mod(.bow_reach, 12), false),
    .bullseye = node("Bullseye", .dexterity, sector(.dexterity, 1, 212), &.{.far_target}, mod(.bow_damage, 16), true).crown(.planned),
    .tumble = node("Tumble", .dexterity, sector(.dexterity, -2, 99), &.{.open_stride}, mod(.dodge_cost, 6), false),
    .quickstep = node("Quickstep", .dexterity, sector(.dexterity, -2, 126), &.{.tumble}, mod(.dodge_window, 4), false),
    .soft_landing = node("Soft landing", .dexterity, sector(.dexterity, -2, 153), &.{ .quickstep, .track_runner }, mod(.dodge_cost, 8), false),
    .slipstream = node("Slipstream", .dexterity, sector(.dexterity, -2, 180), &.{.soft_landing}, mod(.dodge_window, 6), true).crown(.slipstream),
    .blade_dance = node("Blade dance", .dexterity, sector(.dexterity, 2, 99), &.{.straight_flight}, attr(.dexterity, 2), false),
    .finesse = node("Finesse", .dexterity, sector(.dexterity, 2, 126), &.{.blade_dance}, mod(.melee_damage, 6), false),
    .swift_guard = node("Swift guard", .dexterity, sector(.dexterity, 2, 153), &.{ .finesse, .keen_draw }, mod(.guard_cost, 8), false),
    .counterstep = node("Counterstep", .dexterity, sector(.dexterity, 2, 180), &.{.swift_guard}, mod(.parry_refund, 15), true).crown(.planned),
    .trailcraft = node("Trailcraft", .dexterity, sector(.dexterity, -3, 126), &.{ .quickstep, .thunder_ward }, attr(.endurance, 2), false),
    .nimble = node("Nimble", .dexterity, sector(.dexterity, -3, 153), &.{ .trailcraft, .siphon }, mod(.sprint_cost, 10), false),
    .unbound = node("Unbound", .dexterity, sector(.dexterity, -3, 180), &.{ .nimble, .slipstream }, mod(.dodge_cost, 12), true).crown(.planned),
    .vital_spots = node("Vital spots", .dexterity, sector(.dexterity, 3, 126), &.{.finesse}, stub(.critical_chance, 3), false),
    .pinpoint = node("Pinpoint", .dexterity, sector(.dexterity, 3, 153), &.{.vital_spots}, stub(.critical_damage, 10), false),
    .perfect_shot = node("Perfect shot", .dexterity, sector(.dexterity, 3, 180), &.{ .pinpoint, .counterstep }, stub(.critical_chance, 5), true).crown(.planned),
    .focus = node("Focus", .intelligence, sector(.intelligence, 0, 114), &.{ .intelligence_mastery, .quick_thought, .font }, attr(.intelligence, 3), false),
    .spellcraft = node("Spellcraft", .intelligence, sector(.intelligence, 0, 141), &.{ .focus, .quick_cast, .deep_well }, mod(.spell_damage, 8), false),
    .lucidity = node("Lucidity", .intelligence, sector(.intelligence, 0, 168), &.{ .spellcraft, .serendipity, .channel }, attr(.intelligence, 4), false),
    .archmage = node("Archmage", .intelligence, sector(.intelligence, 0, 195), &.{.lucidity}, mod(.spell_damage, 14), true).crown(.planned),
    .steady_hands = node("Steady hands", .intelligence, sector(.intelligence, -1, 52), &.{.luck}, attr(.dexterity, 2), false),
    .short_incantation = node("Short incantation", .intelligence, sector(.intelligence, -1, 77), &.{.steady_hands}, mod(.cast_time, 5), false),
    .quick_thought = node("Quick thought", .intelligence, sector(.intelligence, -1, 104), &.{.short_incantation}, attr(.intelligence, 2), false),
    .quick_cast = node("Quick cast", .intelligence, sector(.intelligence, -1, 131), &.{.quick_thought}, mod(.cast_time, 7), false),
    .serendipity = node("Serendipity", .intelligence, sector(.intelligence, -1, 158), &.{.quick_cast}, attr(.luck, 2), false),
    .clear_mind = node("Clear mind", .intelligence, sector(.intelligence, -1, 185), &.{.serendipity}, attr(.intelligence, 3), false),
    .effortless_cast = node("Effortless cast", .intelligence, sector(.intelligence, -1, 212), &.{.clear_mind}, mod(.cast_time, 10), true).crown(.planned),
    .living_vessel = node("Living vessel", .intelligence, sector(.intelligence, 1, 52), &.{.luck}, attr(.vitality, 2), false),
    .conservation = node("Conservation", .intelligence, sector(.intelligence, 1, 77), &.{.living_vessel}, mod(.mana_cost, 5), false),
    .font = node("Font", .intelligence, sector(.intelligence, 1, 104), &.{.conservation}, mod(.mana_regen, 10), false),
    .deep_well = node("Deep well", .intelligence, sector(.intelligence, 1, 131), &.{.font}, attr(.intelligence, 3), false),
    .channel = node("Channel", .intelligence, sector(.intelligence, 1, 158), &.{.deep_well}, mod(.mana_regen, 15), false),
    .economy = node("Economy", .intelligence, sector(.intelligence, 1, 185), &.{.channel}, mod(.mana_cost, 10), false),
    .wellspring = node("Wellspring", .intelligence, sector(.intelligence, 1, 212), &.{.economy}, mod(.mana_regen, 20), true).crown(.wellspring),
    .fortunate_sign = node("Fortunate sign", .intelligence, sector(.intelligence, -2, 99), &.{.quick_thought}, attr(.luck, 2), false),
    .heat_ward = node("Heat ward", .intelligence, sector(.intelligence, -2, 126), &.{.fortunate_sign}, mod(.fire_resist, 8), false),
    .frost_ward = node("Frost ward", .intelligence, sector(.intelligence, -2, 153), &.{ .heat_ward, .serendipity }, mod(.cold_resist, 8), false),
    .prismatic_ward = node("Prismatic ward", .intelligence, sector(.intelligence, -2, 180), &.{.frost_ward}, mod(.elemental_resist, 8), true).crown(.planned),
    .vigil = node("Vigil", .intelligence, sector(.intelligence, 2, 99), &.{.font}, attr(.vitality, 2), false),
    .storm_ward = node("Storm ward", .intelligence, sector(.intelligence, 2, 126), &.{.vigil}, mod(.lightning_resist, 8), false),
    .void_ward = node("Void ward", .intelligence, sector(.intelligence, 2, 153), &.{ .storm_ward, .channel }, mod(.chaos_resist, 8), false),
    .aegis = node("Aegis", .intelligence, sector(.intelligence, 2, 180), &.{.void_ward}, mod(.elemental_resist, 10), true).crown(.planned),
    .ember_ward = node("Ember ward", .intelligence, sector(.intelligence, -3, 126), &.{ .heat_ward, .fortunate_sign, .defiance }, mod(.fire_resist, 12), false),
    .winter_ward = node("Winter ward", .intelligence, sector(.intelligence, -3, 153), &.{ .ember_ward, .spoils_of_battle }, mod(.cold_resist, 12), false),
    .deep_ward = node("Deep ward", .intelligence, sector(.intelligence, -3, 180), &.{ .winter_ward, .prismatic_ward }, mod(.chaos_resist, 12), true).crown(.planned),
    .thunder_ward = node("Thunder ward", .intelligence, sector(.intelligence, 3, 126), &.{ .storm_ward, .vigil }, mod(.lightning_resist, 12), false),
    .siphon = node("Siphon", .intelligence, sector(.intelligence, 3, 153), &.{.thunder_ward}, stub(.mana_leech, 1), false),
    .fragment_font = node("Fragment font", .intelligence, sector(.intelligence, 3, 180), &.{ .siphon, .aegis }, stub(.mana_on_kill, 2), true).crown(.planned),
});

test "outer columns ring the board evenly and passages join neighboring branches" {
    const gap = struct {
        fn of(a: NodeId, b: NodeId) f32 {
            const p = nodes.get(a).point;
            const q = nodes.get(b).point;
            return std.math.hypot(p[0] - q[0], p[1] - q[1]);
        }
    }.of;
    for ([_][3]NodeId{
        .{ .spoils_of_battle, .iron_wall, .winter_ward },
        .{ .siphon, .void_ward, .nimble },
        .{ .pinpoint, .swift_guard, .bloodletting },
    }) |row| {
        try std.testing.expectApproxEqAbs(gap(row[0], row[1]), gap(row[0], row[2]), 0.01);
        try std.testing.expect(nodes.get(row[0]).branch != nodes.get(row[2]).branch);
        try std.testing.expect(std.mem.indexOfScalar(NodeId, nodes.get(row[2]).links, row[0]) != null);
    }
}

pub fn capstoneNode(comptime capstone: Capstone) NodeId {
    return comptime lookup: {
        if (capstone == .planned) @compileError("Planned capstones have no gameplay effect");
        var found: ?NodeId = null;
        for (std.enums.values(NodeId)) |id| {
            const n = nodes.get(id);
            if (n.capstone != capstone) continue;
            if (found != null or n.planned()) @compileError("Capstone must have a unique, playable node: " ++ @tagName(capstone));
            found = id;
        }
        break :lookup found orelse @compileError("Missing capstone node: " ++ @tagName(capstone));
    };
}
