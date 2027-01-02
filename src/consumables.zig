const std = @import("std");
const enum_fields = @import("enum_fields.zig");
const calc = @import("calc.zig");
const ticksOf = @import("sim_time.zig").ticksOf;

pub const brineberry_life = 100;
pub const brineberry_seconds = 20;
pub const brineberry_ticks = ticksOf(brineberry_seconds);

pub const glowcap_light: f32 = 1.5;
pub const wax_damage = 8;
pub const duskroot_gain_percent = 50;
pub const duskroot_seconds = 20;
pub const duskroot_cost_percent = 25;
pub const duskroot_slump_seconds = 10;
pub const echo_seconds = 3;

pub const Buff = enum {
    glowcap,
    wax,
    duskroot,
    poison_immunity,
    bleed_immunity,

    pub fn seconds(buff: Buff) comptime_int {
        return switch (buff) {
            .glowcap => 90,
            .wax, .poison_immunity, .bleed_immunity => 30,
            .duskroot => duskroot_seconds + duskroot_slump_seconds,
        };
    }

    pub fn of(item: Consumable) ?Buff {
        return switch (item) {
            .glowcap_morsel => .glowcap,
            .firefly_wax => .wax,
            .duskroot => .duskroot,
            .murkberry => .poison_immunity,
            .bloodcap => .bleed_immunity,
            .cracked_fragment, .chipped_fragment, .balanced_fragment, .prismatic_fragment, .brineberry, .firebomb, .poison_vial, .pitch_jar, .rancid_meat, .smokebomb, .crystal_echo => null,
        };
    }
};

pub const Buffs = struct {
    const fade_ticks = ticksOf(1);
    const mote_ticks: u16 = ticksOf(0.6);
    const slump_ticks = ticksOf(duskroot_slump_seconds);

    glowcap: u16 = 0,
    wax: u16 = 0,
    duskroot: u16 = 0,
    poison_immunity: u16 = 0,
    bleed_immunity: u16 = 0,

    pub fn left(b: *const Buffs, buff: Buff) u16 {
        return enum_fields.at(b, buff).*;
    }

    pub fn full(buff: Buff) u16 {
        return switch (buff) {
            inline else => |tag| comptime ticksOf(tag.seconds()),
        };
    }

    pub fn start(b: *Buffs, buff: Buff) void {
        enum_fields.at(b, buff).* = full(buff);
    }

    pub fn shedsMote(b: *const Buffs) bool {
        return b.glowcap > 0 and b.glowcap % mote_ticks == 0;
    }

    pub fn advance(b: *Buffs) void {
        for (std.enums.values(Buff)) |buff| enum_fields.at(b, buff).* -|= 1;
    }

    pub fn strength(b: *const Buffs, buff: Buff) f32 {
        const remaining = b.left(buff);
        const age = full(buff) - remaining;
        return calc.ease(@floatFromInt(@min(remaining, age)), 0, fade_ticks);
    }

    pub fn light(b: *const Buffs) f32 {
        return glowcap_light * b.strength(.glowcap);
    }

    pub fn slumping(b: *const Buffs) bool {
        return b.duskroot > 0 and b.duskroot <= slump_ticks;
    }

    pub fn startsSlump(b: *const Buffs) bool {
        return b.duskroot == slump_ticks;
    }

    pub fn staminaFactor(b: *const Buffs) f32 {
        if (b.duskroot == 0) return 1;
        const slump = b.slumping();
        return @import("hero_action.zig").percentFactor(if (slump) duskroot_cost_percent else duskroot_gain_percent, slump);
    }
};

pub const Gesture = enum { drink, throw, rub, raise };

pub const Consumable = enum {
    cracked_fragment,
    chipped_fragment,
    balanced_fragment,
    prismatic_fragment,
    murkberry,
    brineberry,
    firebomb,
    poison_vial,
    rancid_meat,
    glowcap_morsel,
    smokebomb,
    firefly_wax,
    duskroot,
    crystal_echo,
    bloodcap,
    pitch_jar,

    pub fn name(item: Consumable) [:0]const u8 {
        return switch (item) {
            .cracked_fragment => "Cracked Fragment",
            .chipped_fragment => "Chipped Fragment",
            .balanced_fragment => "Balanced Fragment",
            .prismatic_fragment => "Prismatic Fragment",
            .murkberry => "Murkberry",
            .bloodcap => "Bloodcap",
            .pitch_jar => "Pitch Jar",
            .brineberry => "Brineberry",
            .firebomb => "Firebomb",
            .poison_vial => "Poison Vial",
            .rancid_meat => "Rancid Meat",
            .glowcap_morsel => "Glowcap Morsel",
            .smokebomb => "Smokebomb",
            .firefly_wax => "Firefly Wax",
            .duskroot => "Duskroot",
            .crystal_echo => "Crystal Echo",
        };
    }

    pub fn fragments(item: Consumable) u16 {
        return switch (item) {
            .cracked_fragment => 20,
            .chipped_fragment => 50,
            .balanced_fragment => 100,
            .prismatic_fragment => 250,
            else => 0,
        };
    }

    pub fn beltOnly(item: Consumable) bool {
        return BeltItem.of(item).isThrown() or item == .crystal_echo;
    }
};

pub const BeltItem = enum {
    life,
    mana,
    cracked_fragment,
    chipped_fragment,
    balanced_fragment,
    prismatic_fragment,
    murkberry,
    brineberry,
    firebomb,
    poison_vial,
    rancid_meat,
    glowcap_morsel,
    smokebomb,
    firefly_wax,
    duskroot,
    crystal_echo,
    bloodcap,
    pitch_jar,

    pub fn gesture(item: BeltItem) Gesture {
        return switch (item) {
            .firebomb, .poison_vial, .pitch_jar, .rancid_meat, .smokebomb => .throw,
            .firefly_wax => .rub,
            .crystal_echo => .raise,
            .life, .mana, .cracked_fragment, .chipped_fragment, .balanced_fragment, .prismatic_fragment, .murkberry, .bloodcap, .brineberry, .glowcap_morsel, .duskroot => .drink,
        };
    }

    pub fn isThrown(item: BeltItem) bool {
        return item.gesture() == .throw;
    }

    pub fn of(kind: Consumable) BeltItem {
        return switch (kind) {
            inline else => |tag| @field(BeltItem, @tagName(tag)),
        };
    }

    pub fn consumable(item: BeltItem) ?Consumable {
        return switch (item) {
            .life, .mana => null,
            inline else => |kind| @field(Consumable, @tagName(kind)),
        };
    }

    pub fn name(item: BeltItem) [:0]const u8 {
        return switch (item) {
            .life => "Life flask",
            .mana => "Mana flask",
            else => item.consumable().?.name(),
        };
    }
};

pub const Belt = struct {
    pub const capacity = 5;
    pub const starting: Belt = .{ .slots = .{ .life, null, null, null, null } };

    slots: [capacity]?BeltItem = .{ .life, .mana, null, null, null },
    index: u8 = 0,

    pub fn current(belt: Belt) ?BeltItem {
        return belt.slots[belt.index];
    }

    pub fn slotOf(belt: Belt, item: BeltItem) ?usize {
        return std.mem.indexOfScalar(?BeltItem, &belt.slots, item);
    }

    pub fn put(belt: *Belt, slot: usize, item: ?BeltItem) void {
        if (item) |kind| if (belt.slotOf(kind)) |old| {
            belt.slots[old] = null;
            if (old == belt.index) belt.index = @intCast(slot);
        };
        belt.slots[slot] = item;
        if (belt.current() == null) belt.first();
    }

    pub fn add(belt: *Belt, item: BeltItem) void {
        const free = std.mem.indexOfScalar(?BeltItem, &belt.slots, null) orelse return;
        belt.put(free, item);
    }

    pub fn remove(belt: *Belt, item: BeltItem) void {
        if (belt.slotOf(item)) |slot| belt.put(slot, null);
    }

    pub fn first(belt: *Belt) void {
        belt.index = 0;
        if (belt.current() == null) belt.cycle();
    }

    pub fn cycle(belt: *Belt) void {
        for (1..capacity) |step| {
            const next = (belt.index + step) % capacity;
            if (belt.slots[next] == null) continue;
            belt.index = @intCast(next);
            return;
        }
    }

    pub fn valid(belt: Belt, pouch: Pouch) bool {
        if (belt.index >= capacity) return false;
        for (belt.slots, 0..) |entry, i| {
            const item = entry orelse continue;
            if (belt.current() == null or belt.slotOf(item) != i) return false;
            if (item.consumable()) |kind| if (pouch.count(kind) == 0) return false;
        }
        return true;
    }
};

pub const Stack = struct { item: Consumable, count: u16 };

pub const Pouch = struct {
    const Counts = std.enums.EnumFieldStruct(Consumable, u16, 0);
    counts: Counts = .{},

    pub fn count(pouch: Pouch, item: Consumable) u16 {
        return enum_fields.at(&pouch.counts, item).*;
    }

    pub fn add(pouch: *Pouch, item: Consumable, quantity: u16) u16 {
        const held = enum_fields.at(&pouch.counts, item);
        const before = held.*;
        held.* +|= quantity;
        return held.* - before;
    }

    pub fn remove(pouch: *Pouch, item: Consumable, quantity: u16) void {
        enum_fields.at(&pouch.counts, item).* -= quantity;
    }

    pub fn usable(pouch: Pouch, item: Consumable, purse: u16) u16 {
        if (item.beltOnly()) return 0;
        const worth = item.fragments();
        const limit = if (worth > 0) (std.math.maxInt(u16) - purse) / worth else 1;
        return @min(pouch.count(item), limit);
    }
};

test "a duskroot boost runs its full length before the slump and both end" {
    var buffs = Buffs{};
    try std.testing.expectEqual(1, buffs.staminaFactor());
    buffs.start(.duskroot);
    var ticks = [2]usize{ 0, 0 };
    while (buffs.duskroot > 0) : (buffs.advance()) {
        const slumping = buffs.slumping();
        try std.testing.expectEqual(slumping, buffs.staminaFactor() < 1);
        ticks[@intFromBool(slumping)] += 1;
    }
    try std.testing.expectEqual([2]usize{ ticksOf(duskroot_seconds), ticksOf(duskroot_slump_seconds) }, ticks);
    try std.testing.expectEqual(1, buffs.staminaFactor());
}

test "a buff fades in and out and holds its full strength between" {
    for (std.enums.values(Buff)) |buff| {
        var buffs = Buffs{};
        buffs.start(buff);
        try std.testing.expectEqual(0, buffs.strength(buff));
        for (0..Buffs.fade_ticks / 2) |_| buffs.advance();
        try std.testing.expect(buffs.strength(buff) > 0 and buffs.strength(buff) < 1);
        for (0..Buffs.fade_ticks) |_| buffs.advance();
        try std.testing.expectEqual(1, buffs.strength(buff));
        while (buffs.left(buff) > Buffs.fade_ticks / 2) buffs.advance();
        try std.testing.expect(buffs.strength(buff) > 0 and buffs.strength(buff) < 1);
        while (buffs.left(buff) > 0) buffs.advance();
        try std.testing.expectEqual(0, buffs.strength(buff));
    }
}

test "cycling skips gaps, holding returns to the first assignment and an empty belt stays empty" {
    var belt = Belt{};
    belt.put(0, null);
    belt.put(4, .murkberry);
    belt.cycle();
    try std.testing.expect(belt.current() == .murkberry);
    belt.cycle();
    try std.testing.expect(belt.current() == .mana);
    belt.cycle();
    belt.first();
    try std.testing.expect(belt.current() == .mana);
    belt.put(1, null);
    try std.testing.expect(belt.current() == .murkberry);
    belt.put(4, null);
    belt.cycle();
    try std.testing.expect(belt.current() == null);
    belt.put(3, .life);
    try std.testing.expect(belt.current() == .life);
}

test "moving the selected item between belt slots keeps it selected" {
    var belt = Belt{};
    belt.put(4, .life);
    try std.testing.expect(belt.current() == .life and belt.index == 4);
    belt.put(0, .mana);
    try std.testing.expect(belt.current() == .life);
}

test "invalid selections, duplicate assignments and missing stacks cannot load" {
    var belt = Belt{};
    belt.index = Belt.capacity;
    try std.testing.expect(!belt.valid(.{}));
    belt.index = 0;
    belt.slots[1] = .life;
    try std.testing.expect(!belt.valid(.{}));
    belt.slots[1] = .murkberry;
    try std.testing.expect(!belt.valid(.{}));
}

test "a pouch counts only what fits and offers only what the purse can hold" {
    const most = std.math.maxInt(u16);
    var pouch = Pouch{};
    try std.testing.expectEqual(@as(u16, 3), pouch.add(.cracked_fragment, 3));
    try std.testing.expectEqual(@as(u16, 3), pouch.usable(.cracked_fragment, 0));
    const worth = Consumable.cracked_fragment.fragments();
    try std.testing.expectEqual(@as(u16, 2), pouch.usable(.cracked_fragment, most - 2 * worth));
    try std.testing.expectEqual(@as(u16, 0), pouch.usable(.cracked_fragment, most - worth + 1));
    try std.testing.expectEqual(most - 3, pouch.add(.cracked_fragment, most));
    try std.testing.expectEqual(@as(u16, 0), pouch.add(.cracked_fragment, 1));
    pouch.remove(.cracked_fragment, most - 1);
    try std.testing.expectEqual(@as(u16, 1), pouch.count(.cracked_fragment));
}
