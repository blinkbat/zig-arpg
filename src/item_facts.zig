const std = @import("std");
const hero_action = @import("hero_action.zig");
const progression = @import("progression.zig");
const consumables = @import("consumables.zig");
const ailments = @import("ailments.zig");
const vision = @import("vision.zig");
const firebomb = @import("firebomb.zig");
const Buff = consumables.Buff;
const Item = @import("map_items.zig").Item;
const print = std.fmt.comptimePrint;
const BeltItem = consumables.BeltItem;
const Lines = []const [:0]const u8;

pub const moth_light = print("{d} to {d}", .{ vision.lantern_radius, vision.moth_radius });

pub fn lines(item: Item) Lines {
    @setEvalBranchQuota(100_000);
    return switch (item) {
        inline else => |tag| comptime described(tag),
    };
}

pub fn effect(item: BeltItem) [:0]const u8 {
    return switch (item) {
        .life => comptime print("Restores {d} life", .{hero_action.flask_heal}),
        .mana => comptime print("Restores {d}% of maximum mana", .{hero_action.flask_mana_fraction * 100}),
        inline else => |tag| lines(@field(Item, @tagName(tag)))[0],
    };
}

fn described(comptime item: Item) Lines {
    return switch (item) {
        .cracked_fragment, .chipped_fragment, .balanced_fragment, .prismatic_fragment => &.{print("Gives {d} Fragments when used", .{item.consumable().?.fragments()})},
        .murkberry => &.{print("Cure poison, immune for {d} s", .{Buff.poison_immunity.seconds()})},
        .bloodcap => &.{print("Stop bleeding, immune for {d} s", .{Buff.bleed_immunity.seconds()})},
        .pitch_jar => &.{ print("Flammable pitch for {d} s", .{@import("pitch.zig").seconds}), "Coats the ground and foes" },
        .ice_arrows => &.{"Cold arrows put out fires"},
        .poison_vial => &.{ "Poison gas on impact", print("Lasts {d} s, affects everyone", .{ailments.GasCloud.poison_seconds}) },
        .firebomb => &.{ print("Up to {d} fire damage", .{firebomb.yield.foe_damage}), "Explodes after landing" },
        .rancid_meat => &.{ print("Draws beasts within {d} m", .{firebomb.Bait.call}), print("Lasts {d} s, or {d} s once they eat", .{ firebomb.Bait.lasts, firebomb.Bait.meal }) },
        .smokebomb => &.{ print("Hides you for {d} s", .{ailments.GasCloud.smoke_seconds}), print("Smoke radius {d}", .{ailments.GasCloud.smoke_radius}) },
        .glowcap_morsel => &.{print("+{d} light radius for {d} s", .{ consumables.glowcap_light, Buff.glowcap.seconds() })},
        .firefly_wax => &.{ print("+{d} lightning to melee for {d} s", .{ consumables.wax_damage, Buff.wax.seconds() }), "A roll through water washes it off" },
        .duskroot => &.{ print("+{d}% stamina recovery for {d} s", .{ consumables.duskroot_gain_percent, consumables.duskroot_seconds }), print("Then -{d}% for {d} s", .{ consumables.duskroot_cost_percent, consumables.duskroot_slump_seconds }) },
        .crystal_echo => &.{ print("Return to your last crystal in {d} s", .{consumables.echo_seconds}), "Any hit shatters it" },
        .brineberry => &.{print("+{d} life over {d} s", .{ consumables.brineberry_life, consumables.brineberry_seconds })},
        .arrows => &.{"Ammunition for the bow"},
        .empty_flask => &.{ "Flask capacity +1", "Fills at a crystal" },
        else => switch (item.gear().?) {
            .weapon => |weapon| weaponLines(weapon),
            .armor => |piece| blk: {
                const rating = print("{s} slot, {d} armor", .{ piece.slot().name(), piece.rating() });
                break :blk if (piece == .sporetenders_hood) &.{ rating, hood_facts[0], hood_facts[1] } else &.{rating};
            },
            .ring => |ring| ring.lines(),
            .scroll => |spell| spellLines(spell),
        },
    };
}

pub const hood_facts: Lines = &.{ "Immune to poison", print("-{d}% chaos damage taken", .{@import("armor.zig").hood_chaos_resist}) };

pub fn utility(weapon: progression.Item) Lines {
    return switch (weapon) {
        .barbed_hookshot, .needlepoint => comptime &.{ buildup("bleed") ++ " on hit", ailment("Bleed", .bleed) },
        .flame_bow => comptime &.{ print("Lit arrows add {d} fire and ", .{hero_action.flame_damage}) ++ buildup("burn"), ailment("Burn", .burning) },
        .black_widow => comptime &.{ buildup("poison") ++ " on hit", ailment("Poison", .poison) },
        .mirror_shield => &.{"Parry to reflect direct shots"},
        .moth_lantern => comptime &.{print("+{d} lightning to attacks and spells", .{hero_action.moth_damage})},
        else => &.{},
    };
}

fn buildup(comptime name: []const u8) [:0]const u8 {
    return print("{d}% {s} buildup", .{ @round(ailments.hit_buildup * 100), name });
}

fn ailment(comptime name: []const u8, comptime kind: ailments.WeaponAilments.Kind) [:0]const u8 {
    const effect_of = kind.effect();
    return print("{s}: {d} damage over {d} s", .{ name, effect_of.per_second * effect_of.duration, effect_of.duration });
}

fn weaponLines(comptime weapon: progression.Item) Lines {
    const notes = utility(weapon);
    if (weapon == .moth_lantern) return @as(Lines, &.{ "Left hand only", "Light radius " ++ moth_light }) ++ notes;
    const grip = if (weapon.twoHanded()) "Two-handed" else "One-handed";
    const attack = weapon.attack() orelse return @as(Lines, &.{ grip, "Guards and parries" }) ++ notes;
    const scaling: Lines = &.{print("{s}, scales with {s}", .{ grip, attack.scaling.name() })};
    return scaling ++ (switch (attack.kind) {
        .melee => strikes(weapon, attack, .{ "Light", "Heavy" }),
        .bow => strikes(weapon, attack, .{ "Quick", "Charged" }),
        .hook => strikes(weapon, attack, .{"Hook"}),
        .spell => spells: {
            var each: Lines = &.{};
            for (std.enums.values(progression.Spell)) |spell| {
                each = each ++ [_][:0]const u8{print("{s} {d} damage", .{ spell.name(), hero_action.spellTuning(spell).damage.of(weapon) })};
            }
            break :spells each;
        },
    }) ++ notes;
}

fn strikes(comptime weapon: progression.Item, comptime attack: progression.Item.Attack, comptime names: anytype) Lines {
    var each: Lines = &.{};
    for (names, 0..) |name, i| {
        const weight = hero_action.Action.forAttack(attack, i == 1).weight(weapon).?;
        each = each ++ [_][:0]const u8{print("{s} {d} damage, {d} stamina", .{ name, weight.damage, weight.cost })};
    }
    return each;
}

fn spellLines(comptime spell: progression.Spell) Lines {
    const tuning = hero_action.spellTuning(spell);
    return &.{print("{s} {d} mana, {d} wand or {d} staff damage", .{ spell.name(), tuning.mana, tuning.damage.wand, tuning.damage.staff })};
}

test "every item has a fact, and every piece of gear with a stat gives its number" {
    for (std.enums.values(Item)) |item| {
        const facts = lines(item);
        try std.testing.expect(facts.len > 0);
        if (item.ammo() != null or item == .buckler or item == .mirror_shield) continue;
        var numbered = false;
        for (facts) |fact| numbered = numbered or std.mem.indexOfAny(u8, fact, "0123456789") != null;
        try std.testing.expect(numbered);
    }
}

test "a weapon's stated ailment damage is what the ailment deals" {
    for ([_]struct { progression.Item, ailments.WeaponAilments.Kind }{
        .{ .barbed_hookshot, .bleed },
        .{ .flame_bow, .burning },
        .{ .black_widow, .poison },
    }) |entry| {
        const weapon, const kind = entry;
        var status = ailments.TimedAilment{};
        status.start(kind.effect());
        var dealt: u32 = 0;
        while (status.active()) dealt += status.advance();
        var buf: [64]u8 = undefined;
        const wanted = try std.fmt.bufPrint(&buf, ": {d} damage over {d} s", .{ dealt, kind.effect().duration });
        const notes = utility(weapon);
        try std.testing.expect(std.mem.endsWith(u8, notes[notes.len - 1], wanted));
    }
}

test "belt facts give each flask's amount" {
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings(try std.fmt.bufPrint(&buf, "Restores {d} life", .{hero_action.flask_heal}), effect(.life));
    const share: u32 = @intFromFloat(@round(hero_action.flask_mana_fraction * 100));
    try std.testing.expectEqualStrings(try std.fmt.bufPrint(&buf, "Restores {d}% of maximum mana", .{share}), effect(.mana));
}

test "weapon facts match the damage a starting hero deals" {
    const stats = hero_action.Stats{};
    for (std.enums.values(Item)) |item| {
        const weapon = switch (item.gear() orelse continue) {
            .weapon => |held| held,
            .armor, .ring, .scroll => continue,
        };
        const attack = weapon.attack() orelse continue;
        if (attack.kind == .spell) continue;
        const weight = hero_action.Action.forAttack(attack, false).weight(weapon).?;
        var buf: [64]u8 = undefined;
        const wanted = try std.fmt.bufPrint(&buf, " {d} damage", .{stats.weaponDamage(weapon, weight.damage)});
        try std.testing.expect(std.mem.indexOf(u8, lines(item)[1], wanted) != null);
    }
}
