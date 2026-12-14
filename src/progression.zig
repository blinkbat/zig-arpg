const std = @import("std");
const calc = @import("calc.zig");

pub const Hand = enum { right, left };

// Checkpoints store these equipment values as bit positions in GearAccess.
pub const Item = enum(u4) {
    sword = 0,
    bow = 1,
    mace = 2,
    poleaxe = 3,
    wand = 4,
    staff = 5,
    buckler = 6,
    spear = 7,
    empty = 8,

    pub fn name(item: Item) [:0]const u8 {
        return switch (item) {
            .sword => "Sword",
            .bow => "Bow",
            .mace => "Mace",
            .poleaxe => "Poleaxe",
            .wand => "Wand",
            .staff => "Staff",
            .buckler => "Buckler",
            .spear => "Spear",
            .empty => "Empty",
        };
    }

    pub fn twoHanded(item: Item) bool {
        return switch (item) {
            .bow, .poleaxe, .staff, .spear => true,
            .sword, .mace, .wand, .buckler, .empty => false,
        };
    }

    pub fn scaling(item: Item) ?Attribute {
        return switch (item) {
            .sword, .bow, .spear => .dexterity,
            .mace, .poleaxe => .strength,
            .wand, .staff => .intelligence,
            .buckler, .empty => null,
        };
    }

};

pub const Loadout = struct {
    pub const unarmed: Loadout = .{ .right = @splat(.empty), .left = @splat(.empty) };

    const Slot = u1;
    const slots_per_hand = @as(usize, std.math.maxInt(Slot)) + 1;
    const hands = std.enums.values(Hand);
    pub const slots = all: {
        var list: [hands.len * slots_per_hand]struct { Hand, Slot } = undefined;
        for (hands, 0..) |hand, h| {
            for (0..slots_per_hand) |i| list[h * slots_per_hand + i] = .{ hand, @intCast(i) };
        }
        break :all list;
    };

    right: [slots_per_hand]Item = .{ .sword, .bow },
    left: [slots_per_hand]Item = .{ .buckler, .wand },
    right_slot: Slot = 0,
    left_slot: Slot = 0,
    last_swapped: Hand = .right,

    pub fn slot(l: Loadout, hand: Hand) Slot {
        return switch (hand) {
            .right => l.right_slot,
            .left => l.left_slot,
        };
    }

    pub fn item(l: Loadout, hand: Hand, i: Slot) Item {
        return switch (hand) {
            .right => l.right[i],
            .left => l.left[i],
        };
    }

    pub fn put(l: *Loadout, hand: Hand, i: Slot, gear: Item) void {
        switch (hand) {
            .right => l.right[i] = gear,
            .left => l.left[i] = gear,
        }
        if (i == l.slot(hand)) l.last_swapped = hand;
    }

    pub fn cycleItem(l: *Loadout, hand: Hand, i: Slot, access: GearAccess, forward: bool) void {
        if (access == .unarmed) return;
        var gear = calc.cycle(Item, l.item(hand, i), forward);
        while (!access.allows(gear)) gear = calc.cycle(Item, gear, forward);
        if (access != .all and gear != .empty) {
            for (slots) |entry| {
                const other_hand, const other_slot = entry;
                if (l.item(other_hand, other_slot) == gear) l.put(other_hand, other_slot, .empty);
            }
        }
        l.put(hand, i, gear);
    }

    pub fn allowedBy(l: Loadout, access: GearAccess) bool {
        for (slots) |entry| if (!access.allows(l.item(entry[0], entry[1]))) return false;
        return true;
    }

    pub fn cycle(l: *Loadout, hand: Hand) void {
        const next = l.slot(hand) +% 1;
        if (l.item(hand, next) != .empty) l.select(hand, next);
    }

    pub fn select(l: *Loadout, hand: Hand, i: Slot) void {
        switch (hand) {
            .right => l.right_slot = i,
            .left => l.left_slot = i,
        }
        l.last_swapped = hand;
    }

    pub fn wielded(l: Loadout, hand: Hand) ?Item {
        const right = l.item(.right, l.right_slot);
        const left = l.item(.left, l.left_slot);
        const occupied: ?Hand = if (right.twoHanded() and left.twoHanded())
            l.last_swapped
        else if (right.twoHanded())
            .right
        else if (left.twoHanded())
            .left
        else
            null;
        if (occupied != null and occupied.? != hand) return null;
        const active = if (hand == .right) right else left;
        return if (active == .empty) null else active;
    }
};

pub const Spell = enum { firebolt };
pub const Attribute = enum { strength, dexterity, intelligence, vitality, endurance, luck };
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
};

pub const Node = struct {
    label: [:0]const u8,
    branch: Branch,
    point: [2]f32,
    links: []const NodeId,
    bonus: ?Bonus = null,
};

pub const Bonus = struct { attribute: Attribute, gain: u8 };

pub const nodes = std.EnumArray(NodeId, Node).init(.{
    .root = .{ .label = "Root", .branch = .root, .point = .{ 0, 0 }, .links = &.{} },
    .strength = .{ .label = "Strength", .branch = .strength, .point = .{ -0.27, 0.16 }, .links = &.{.root}, .bonus = .{ .attribute = .strength, .gain = 2 } },
    .vitality = .{ .label = "Vitality", .branch = .strength, .point = .{ -0.55, 0.32 }, .links = &.{.strength}, .bonus = .{ .attribute = .vitality, .gain = 2 } },
    .strength_mastery = .{ .label = "Strength mastery", .branch = .strength, .point = .{ -0.83, 0.48 }, .links = &.{.vitality}, .bonus = .{ .attribute = .strength, .gain = 4 } },
    .dexterity = .{ .label = "Dexterity", .branch = .dexterity, .point = .{ 0.27, 0.16 }, .links = &.{.root}, .bonus = .{ .attribute = .dexterity, .gain = 2 } },
    .endurance = .{ .label = "Endurance", .branch = .dexterity, .point = .{ 0.55, 0.32 }, .links = &.{.dexterity}, .bonus = .{ .attribute = .endurance, .gain = 2 } },
    .dexterity_mastery = .{ .label = "Dexterity mastery", .branch = .dexterity, .point = .{ 0.83, 0.48 }, .links = &.{.endurance}, .bonus = .{ .attribute = .dexterity, .gain = 4 } },
    .intelligence = .{ .label = "Intelligence", .branch = .intelligence, .point = .{ 0, -0.29 }, .links = &.{.root}, .bonus = .{ .attribute = .intelligence, .gain = 2 } },
    .luck = .{ .label = "Luck", .branch = .intelligence, .point = .{ 0, -0.58 }, .links = &.{.intelligence}, .bonus = .{ .attribute = .luck, .gain = 2 } },
    .intelligence_mastery = .{ .label = "Intelligence mastery", .branch = .intelligence, .point = .{ 0, -0.87 }, .links = &.{.luck}, .bonus = .{ .attribute = .intelligence, .gain = 4 } },
    .fortitude = .{ .label = "Fortitude", .branch = .strength, .point = .{ 0, 0.57 }, .links = &.{ .vitality, .endurance }, .bonus = .{ .attribute = .vitality, .gain = 2 } },
    .agility = .{ .label = "Agility", .branch = .dexterity, .point = .{ 0.55, -0.31 }, .links = &.{ .endurance, .luck }, .bonus = .{ .attribute = .endurance, .gain = 2 } },
    .intuition = .{ .label = "Intuition", .branch = .intelligence, .point = .{ -0.55, -0.31 }, .links = &.{ .luck, .vitality }, .bonus = .{ .attribute = .luck, .gain = 2 } },
});

const ids = std.enums.values(NodeId);
const mask = bit(.root);
const valid_bits = valid: {
    var all: u32 = 0;
    for (ids) |id| all |= bit(id);
    break :valid all & ~mask;
};

fn bit(id: NodeId) u32 {
    return @as(u32, 1) << @intCast(@intFromEnum(id));
}

fn connected(owned: u32) bool {
    const all = owned | mask;
    var reached = mask;
    while (reached != all) {
        const before = reached;
        for (ids) |id| {
            const here = bit(id);
            if (all & here == 0) continue;
            for (nodes.get(id).links) |link| {
                const there = bit(link);
                if (all & there != 0 and reached & (here | there) != 0) reached |= here | there;
            }
        }
        if (reached == before) return false;
    }
    return true;
}

pub const Tree = struct {
    const point_capacity = ids.len - 1;
    owned: u32 = 0,
    unspent: u8 = 0,

    pub fn has(t: Tree, id: NodeId) bool {
        return id == .root or t.owned & bit(id) != 0;
    }

    pub fn valid(t: Tree) bool {
        return t.owned & ~valid_bits == 0 and t.pointCount() <= point_capacity and connected(t.owned);
    }

    pub fn canBuy(t: Tree, souls: u16, price: u16) bool {
        return souls >= price and t.pointCount() < point_capacity;
    }

    fn pointCount(t: Tree) usize {
        return t.unspent + @as(usize, @popCount(t.owned));
    }

    pub fn buy(t: *Tree, souls: *u16, price: u16) bool {
        if (!t.canBuy(souls.*, price)) return false;
        souls.* -= price;
        t.unspent += 1;
        return true;
    }

    pub fn reachable(t: Tree, id: NodeId) bool {
        return connected(t.owned | (bit(id) & ~mask));
    }

    pub fn allocate(t: *Tree, id: NodeId) bool {
        if (!t.canAllocate(id)) return false;
        t.owned |= bit(id);
        t.unspent -= 1;
        return true;
    }

    pub fn canAllocate(t: Tree, id: NodeId) bool {
        return t.unspent > 0 and !t.has(id) and t.reachable(id);
    }

    pub fn canRefund(t: Tree, id: NodeId) bool {
        return id != .root and t.has(id) and connected(t.owned & ~bit(id));
    }

    pub fn refund(t: *Tree, id: NodeId) bool {
        if (!t.canRefund(id)) return false;
        t.owned &= ~bit(id);
        t.unspent += 1;
        return true;
    }

    pub fn bonus(t: Tree, attribute: Attribute) u8 {
        var gain: u8 = 0;
        for (ids) |id| {
            const node = nodes.get(id);
            if (node.bonus) |b| if (b.attribute == attribute and t.has(id)) {
            gain += b.gain;
        };
        }
        return gain;
    }
};

pub const Character = struct {
    pub const new_game: Character = .{ .loadout = .unarmed, .gear_access = .unarmed };

    souls: u16 = 0,
    loadout: Loadout = .{},
    tree: Tree = .{},
    memorized: ?Spell = null,
    gear_access: GearAccess = .all,
};

pub const GearAccess = enum(u8) {
    unarmed = 0,
    sword = equipmentBit(.sword),
    all = std.math.maxInt(u8),
    _,

    comptime {
        for (std.enums.values(Item)) |item| {
            if (item != .empty and @intFromEnum(item) >= @bitSizeOf(u8)) @compileError("GearAccess has no bit for " ++ @tagName(item));
        }
    }

    fn equipmentBit(item: Item) u8 {
        return @as(u8, 1) << @as(std.math.Log2Int(u8), @intCast(@intFromEnum(item)));
    }

    pub fn allows(access: GearAccess, item: Item) bool {
        return item == .empty or @intFromEnum(access) & equipmentBit(item) != 0;
    }

    pub fn unlock(access: GearAccess, item: Item) GearAccess {
        return if (item == .empty) access else @enumFromInt(@intFromEnum(access) | equipmentBit(item));
    }
};

test "hand slots cycle separately and two-handed gear puts the other item away" {
    var l = Loadout{};
    try std.testing.expectEqual(Item.sword, l.wielded(.right).?);
    try std.testing.expectEqual(Item.buckler, l.wielded(.left).?);
    l.cycle(.left);
    try std.testing.expectEqual(Item.wand, l.wielded(.left).?);
    l.cycle(.right);
    try std.testing.expectEqual(Item.bow, l.wielded(.right).?);
    try std.testing.expect(l.wielded(.left) == null);
    l.cycle(.right);
    try std.testing.expectEqual(Item.wand, l.wielded(.left).?);
    l.put(.left, 1, .staff);
    try std.testing.expect(l.wielded(.right) == null);
    try std.testing.expectEqual(Item.staff, l.wielded(.left).?);
    l.cycle(.left);
    try std.testing.expectEqual(Item.sword, l.wielded(.right).?);
    try std.testing.expectEqual(Item.buckler, l.wielded(.left).?);
}

test "tree purchases and refunds preserve the pool and root connectivity" {
    var t = Tree{};
    var souls: u16 = 9;
    try std.testing.expect(!t.buy(&souls, 10));
    try std.testing.expectEqual(@as(u16, 9), souls);
    try std.testing.expectEqual(@as(u8, 0), t.unspent);
    souls = 50;
    for (0..5) |_| try std.testing.expect(t.buy(&souls, 10));
    try std.testing.expect(!t.allocate(.vitality));
    try std.testing.expect(t.allocate(.strength));
    try std.testing.expect(t.allocate(.vitality));
    try std.testing.expect(t.allocate(.fortitude));
    try std.testing.expect(!t.canRefund(.strength));
    try std.testing.expect(t.allocate(.endurance));
    try std.testing.expect(t.allocate(.dexterity));
    try std.testing.expect(t.refund(.strength));
    try std.testing.expectEqual(@as(u8, 1), t.unspent);
    try std.testing.expectEqual(@as(u16, 0), souls);
    try std.testing.expectEqual(@as(u8, 4), t.bonus(.vitality));
    try std.testing.expect(t.valid());
}
