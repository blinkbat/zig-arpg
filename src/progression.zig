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
const passives = @import("passive_nodes.zig");
pub const Attribute = passives.Attribute;
pub const Branch = passives.Branch;
pub const NodeId = passives.NodeId;
pub const Modifier = passives.Modifier;
pub const Capstone = passives.Capstone;
pub const nodes = passives.nodes;
pub const node_ids = std.enums.values(NodeId);

const NodeMask = u128;
const root_bit = bit(.root);
const available = mask: {
    var all: NodeMask = 0;
    for (node_ids) |id| {
        if (id != .root and !nodes.get(id).planned()) all |= bit(id);
    }
    break :mask all;
};

const neighbors = table: {
    @setEvalBranchQuota(5000);
    var links = std.EnumArray(NodeId, NodeMask).initFill(0);
    for (node_ids) |id| for (nodes.get(id).links) |other| {
        links.getPtr(id).* |= bit(other);
        links.getPtr(other).* |= bit(id);
    };
    break :table links;
};

fn bit(id: NodeId) NodeMask {
    return @as(NodeMask, 1) << @intCast(@intFromEnum(id));
}

fn connected(owned: NodeMask) bool {
    var remaining = owned;
    var frontier = root_bit;
    while (frontier != 0) {
        const here: NodeId = @enumFromInt(@ctz(frontier));
        frontier &= frontier - 1;
        const discovered = remaining & neighbors.get(here);
        remaining &= ~discovered;
        frontier |= discovered;
    }
    return remaining == 0;
}

pub const Bonuses = struct {
    attributes: std.EnumArray(Attribute, u8) = .initFill(0),
    modifiers: std.EnumArray(Modifier, u8) = .initFill(0),
};

pub const maximum_bonuses = totals: {
    @setEvalBranchQuota(5000);
    break :totals (Tree{ .owned = available }).bonuses();
};

pub const Tree = struct {
    pub const point_capacity = @popCount(available);
    owned: NodeMask = 0,
    unspent: u8 = 0,

    pub fn has(t: Tree, id: NodeId) bool {
        return id == .root or t.owned & bit(id) != 0;
    }

    pub fn hasCapstone(t: Tree, comptime capstone: Capstone) bool {
        return t.has(passives.capstoneNode(capstone));
    }

    pub fn valid(t: Tree) bool {
        return t.owned & ~available == 0 and t.pointCount() <= point_capacity and connected(t.owned);
    }

    pub fn canBuy(t: Tree, souls: u16, price: u16) bool {
        return souls >= price and t.pointCount() < point_capacity;
    }

    fn pointCount(t: Tree) usize {
        return @as(usize, t.unspent) + @popCount(t.owned);
    }

    pub fn buy(t: *Tree, souls: *u16, price: u16) bool {
        if (!t.canBuy(souls.*, price)) return false;
        souls.* -= price;
        t.unspent += 1;
        return true;
    }

    pub fn reachable(t: Tree, id: NodeId) bool {
        return t.has(id) or (t.owned | root_bit) & neighbors.get(id) != 0;
    }

    pub fn allocate(t: *Tree, id: NodeId) bool {
        if (!t.canAllocate(id)) return false;
        t.owned |= bit(id);
        t.unspent -= 1;
        return true;
    }

    pub fn canAllocate(t: Tree, id: NodeId) bool {
        return t.unspent > 0 and t.open(id);
    }

    fn open(t: Tree, id: NodeId) bool {
        return available & bit(id) != 0 and !t.has(id) and t.reachable(id);
    }

    pub fn canTake(t: Tree, id: NodeId, souls: u16, price: u16) bool {
        return t.open(id) and (t.unspent > 0 or t.canBuy(souls, price));
    }

    pub fn take(t: *Tree, id: NodeId, souls: *u16, price: u16) bool {
        if (!t.canTake(id, souls.*, price)) return false;
        if (t.unspent == 0 and !t.buy(souls, price)) unreachable;
        return t.allocate(id);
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

    pub fn bonuses(t: Tree) Bonuses {
        var total = Bonuses{};
        for (node_ids) |id| {
            if (!t.has(id)) continue;
            const b = nodes.get(id).bonus orelse continue;
            switch (b.effect) {
                .attribute => |attr| total.attributes.getPtr(attr).* += b.gain,
                .modifier => |effect| total.modifiers.getPtr(effect).* += b.gain,
                .planned => {},
            }
        }
        return total;
    }
};

pub const default_life_flasks: u8 = 2;
pub const flask_pool: u8 = 3;

pub const Character = struct {
    pub const new_game: Character = .{ .loadout = .unarmed, .gear_access = .unarmed };

    souls: u16 = 0,
    loadout: Loadout = .{},
    tree: Tree = .{},
    memorized: ?Spell = null,
    gear_access: GearAccess = .all,
    flask_life: u8 = default_life_flasks,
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
    try std.testing.expectEqual(@as(u8, 4), t.bonuses().attributes.get(.vitality));
    try std.testing.expect(t.valid());
}

test "the expanded tree preserves legacy IDs and round trips the upper ownership bits" {
    const allocator = std.testing.allocator;
    const old = try std.json.parseFromSlice(Tree, allocator, "{\"owned\":1030,\"unspent\":1}", .{});
    defer old.deinit();
    try std.testing.expect(old.value.valid());
    try std.testing.expect(old.value.has(.strength) and old.value.has(.vitality) and old.value.has(.fortitude));
    try std.testing.expectEqual(@as(u8, 1), old.value.unspent);

    var tree = Tree{ .unspent = Tree.point_capacity };
    for ([_]NodeId{ .intelligence, .steady_hands, .short_incantation, .quick_thought, .fortunate_sign }) |id| try std.testing.expect(tree.allocate(id));
    try std.testing.expect(tree.reachable(.heat_ward));
    const unspent_before = tree.unspent;
    try std.testing.expect(!tree.allocate(.heat_ward));
    try std.testing.expectEqual(unspent_before, tree.unspent);
    var remaining: usize = tree.unspent;
    while (remaining > 0) {
        for (node_ids) |id| _ = tree.allocate(id);
        try std.testing.expect(tree.unspent < remaining);
        remaining = tree.unspent;
    }
    try std.testing.expect(tree.valid());
    try std.testing.expect(tree.has(.wellspring));
    try std.testing.expect(!tree.has(.storm_ward));
    const bytes = try std.json.stringifyAlloc(allocator, tree, .{});
    defer allocator.free(bytes);
    const expanded = try std.json.parseFromSlice(Tree, allocator, bytes, .{});
    defer expanded.deinit();
    try std.testing.expectEqual(tree, expanded.value);
    try std.testing.expectEqual(maximum_bonuses, tree.bonuses());
}

test "all three branches have the same number of crown settings" {
    var counts = std.EnumArray(Branch, u8).initFill(0);
    var live: u8 = 0;
    for (node_ids) |id| {
        const node = nodes.get(id);
        const capstone = node.capstone orelse continue;
        counts.getPtr(node.branch).* += 1;
        try std.testing.expect(node.major);
        if (capstone != .planned) {
            try std.testing.expect(!node.planned());
            live += 1;
        }
    }
    try std.testing.expectEqual(@as(u8, 7), counts.get(.strength));
    try std.testing.expectEqual(counts.get(.strength), counts.get(.dexterity));
    try std.testing.expectEqual(counts.get(.strength), counts.get(.intelligence));
    try std.testing.expectEqual(@as(u8, 8), live);
}
