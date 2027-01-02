const std = @import("std");
const enum_fields = @import("enum_fields.zig");
const Outfit = @import("armor.zig").Outfit;
const Rings = @import("rings.zig").Rings;
const Pouch = @import("consumables.zig").Pouch;
const Ring = @import("rings.zig").Ring;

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
    hookshot = 8,
    empty = 9,
    barbed_hookshot = 10,
    flame_bow = 11,
    black_widow = 12,
    mirror_shield = 13,
    moth_lantern = 14,
    needlepoint = 15,

    pub fn name(item: Item) [:0]const u8 {
        return switch (item) {
            .sword => "Sword",
            .needlepoint => "Needlepoint",
            .bow => "Bow",
            .mace => "Mace",
            .poleaxe => "Poleaxe",
            .wand => "Wand",
            .staff => "Staff",
            .buckler => "Buckler",
            .spear => "Spear",
            .hookshot => "Hookshot",
            .barbed_hookshot => "Barbed Hookshot",
            .flame_bow => "Flame Bow",
            .black_widow => "Black Widow",
            .mirror_shield => "Mirror Shield",
            .moth_lantern => "Moth Lantern",
            .empty => "Empty",
        };
    }

    pub fn twoHanded(item: Item) bool {
        return switch (item) {
            .poleaxe, .staff, .spear => true,
            else => isBow(item),
        };
    }

    pub fn isBlade(item: Item) bool {
        return item == .sword or item == .needlepoint;
    }

    pub fn isBow(item: ?Item) bool {
        return ((item orelse return false).attack() orelse return false).kind == .bow;
    }

    pub fn isMelee(item: ?Item) bool {
        return ((item orelse return false).attack() orelse return false).kind == .melee;
    }

    pub fn isShield(item: ?Item) bool {
        return item == .buckler or item == .mirror_shield;
    }

    pub fn fits(item: Item, hand: Hand) bool {
        return item != .moth_lantern or hand == .left;
    }

    pub const Attack = struct {
        kind: enum { melee, bow, spell, hook },
        scaling: Attribute,
    };

    pub fn attack(item: Item) ?Attack {
        return switch (item) {
            .sword, .needlepoint, .spear => .{ .kind = .melee, .scaling = .dexterity },
            .mace, .poleaxe => .{ .kind = .melee, .scaling = .strength },
            .bow, .flame_bow, .black_widow => .{ .kind = .bow, .scaling = .dexterity },
            .wand, .staff => .{ .kind = .spell, .scaling = .intelligence },
            .hookshot, .barbed_hookshot => .{ .kind = .hook, .scaling = .dexterity },
            .buckler, .mirror_shield, .moth_lantern, .empty => null,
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

    pub fn equip(l: *Loadout, hand: Hand, i: Slot, access: GearAccess, gear: Item) void {
        if (!gear.fits(hand) or !access.allows(gear) or gear == l.item(hand, i)) return;
        if (access != .all and gear != .empty) {
            for (slots) |entry| {
                const other_hand, const other_slot = entry;
                if (l.item(other_hand, other_slot) == gear) l.put(other_hand, other_slot, .empty);
            }
        }
        l.put(hand, i, gear);
    }

    pub fn allowedBy(l: Loadout, access: GearAccess) bool {
        var equipped = std.EnumSet(Item).initEmpty();
        for (slots) |entry| {
            const gear = l.item(entry[0], entry[1]);
            if (gear == .empty) continue;
            if (!gear.fits(entry[0]) or !access.allows(gear) or (access != .all and equipped.contains(gear))) return false;
            equipped.insert(gear);
        }
        return true;
    }

    pub fn cycle(l: *Loadout, hand: Hand) void {
        const current = l.slot(hand);
        const next = current +% 1;
        if (l.item(hand, next) != .empty) {
            l.select(hand, next);
        } else if (l.item(hand, current).twoHanded() and l.wielded(hand) == null) {
            l.select(hand, current);
        }
    }

    pub fn select(l: *Loadout, hand: Hand, i: Slot) void {
        switch (hand) {
            .right => l.right_slot = i,
            .left => l.left_slot = i,
        }
        l.last_swapped = hand;
    }

    pub fn shield(l: Loadout) ?Item {
        const left = l.wielded(.left);
        if (Item.isShield(left)) return left;
        const right = l.wielded(.right);
        return if (Item.isShield(right)) right else null;
    }

    pub fn hook(l: Loadout, access: GearAccess) ?Item {
        if (access.allows(.barbed_hookshot) and (l.handHolding(.barbed_hookshot) != null or !access.allows(.hookshot))) return .barbed_hookshot;
        return if (access.allows(.hookshot)) .hookshot else null;
    }

    pub fn rightAttack(l: Loadout) ?Item {
        const gear = l.wielded(.right) orelse return null;
        return if (gear.attack() != null) gear else null;
    }

    pub fn leftHeavy(l: Loadout) ?Item {
        const gear = l.wielded(.left) orelse return null;
        return if (gear.isBlade()) gear else null;
    }

    pub fn handHolding(l: Loadout, gear: Item) ?Hand {
        for (hands) |hand| if (l.wielded(hand) == gear) return hand;
        return null;
    }

    pub fn canGuard(l: Loadout) bool {
        return l.shield() != null and l.leftHeavy() == null;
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

pub const Spell = enum {
    firebolt,

    pub fn name(spell: Spell) [:0]const u8 {
        return switch (spell) {
            .firebolt => "Firebolt",
        };
    }

    pub fn scrollName(spell: Spell) [:0]const u8 {
        return switch (spell) {
            inline else => |s| comptime s.name() ++ " Scroll",
        };
    }
};

pub const Scrolls = struct {
    pub const all: Scrolls = .{ .owned = enum_fields.every(Spell) };

    owned: enum_fields.Flags(Spell) = .{},

    pub fn collect(s: *Scrolls, spell: Spell) void {
        enum_fields.at(&s.owned, spell).* = true;
    }

    pub fn owns(s: Scrolls, spell: Spell) bool {
        return enum_fields.at(&s.owned, spell).*;
    }
};
const passives = @import("passive_nodes.zig");
pub const Attribute = passives.Attribute;
pub const Branch = passives.Branch;
pub const NodeId = passives.NodeId;
pub const Modifier = passives.Modifier;
pub const Capstone = passives.Capstone;
pub const nodes = passives.nodes;
pub const node_label_max = passives.label_max;
pub const Bonus = passives.Bonus;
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

fn disconnected(owned: NodeMask, links: *const std.EnumArray(NodeId, NodeMask)) NodeMask {
    var remaining = owned;
    var frontier = root_bit;
    while (frontier != 0) {
        const here: NodeId = @enumFromInt(@ctz(frontier));
        frontier &= frontier - 1;
        const discovered = remaining & links.get(here);
        remaining &= ~discovered;
        frontier |= discovered;
    }
    return remaining;
}

pub const Bonuses = struct {
    attributes: std.EnumArray(Attribute, u8) = .initFill(0),
    modifiers: std.EnumArray(Modifier, u8) = .initFill(0),

    pub fn add(total: *Bonuses, bonus: Bonus) void {
        switch (bonus.effect) {
            .attribute => |attr| total.attributes.getPtr(attr).* += bonus.gain,
            .modifier => |effect| total.modifiers.getPtr(effect).* += bonus.gain,
            .planned => {},
        }
    }

    pub fn addRings(total: *Bonuses, rings: []const ?Ring) void {
        for (rings) |slot| if (slot) |ring| if (ring.bonus()) |bonus| total.add(bonus);
    }
};

const every_node = Tree{ .owned = available };

pub const maximum_bonuses = totals: {
    @setEvalBranchQuota(5000);
    var total = every_node.bonuses();
    for (std.enums.values(Ring)) |ring| total.addRings(&.{ring});
    break :totals total;
};

pub const first_point_price: u16 = 40;
const opening_steps = [_]u16{ 25, 25, 30, 40, 55, 70 };
const step_growth = 1.03;

pub const Tree = struct {
    pub const point_capacity = @popCount(available);
    const prices = table: {
        var result: [point_capacity + 1]u16 = undefined;
        result[0] = first_point_price;
        var step: f64 = opening_steps[opening_steps.len - 1];
        for (0..point_capacity) |i| {
            if (i >= opening_steps.len) step *= step_growth;
            const increase: u16 = if (i < opening_steps.len) opening_steps[i] else @intFromFloat(5 * @round(step / 5));
            result[i + 1] = result[i] + increase;
        }
        break :table result;
    };

    owned: NodeMask = 0,
    unspent: u8 = 0,

    pub fn has(t: Tree, id: NodeId) bool {
        return id == .root or t.owned & bit(id) != 0;
    }

    pub fn hasCapstone(t: Tree, comptime capstone: Capstone) bool {
        return t.has(passives.capstoneNode(capstone));
    }

    pub fn valid(t: Tree) bool {
        return t.owned & ~available == 0 and t.pointCount() <= point_capacity and disconnected(t.owned, &neighbors) == 0;
    }

    pub fn migrateSidePaths(t: *Tree) !void {
        const old = comptime table: {
            var links = neighbors;
            for ([_][4]NodeId{
                .{ .strength, .vitality, .hardy, .firm_grip },
                .{ .dexterity, .endurance, .sure_footed, .fletching },
                .{ .intelligence, .luck, .steady_hands, .living_vessel },
            }) |row| {
                for (row[2..]) |side| {
                    links.getPtr(row[0]).* |= bit(side);
                    links.getPtr(row[1]).* &= ~bit(side);
                    links.set(side, (links.get(side) & ~bit(row[1])) | bit(row[0]));
                }
            }
            break :table links;
        };
        const before = available & ~(bit(.void_ward) | bit(.deep_ward) | bit(.heat_ward) | bit(.frost_ward) | bit(.storm_ward) | bit(.ember_ward) | bit(.winter_ward) | bit(.thunder_ward) | bit(.prismatic_ward) | bit(.aegis));
        if (t.owned & ~before != 0 or t.pointCount() > @popCount(before) or disconnected(t.owned, &old) != 0) return error.InvalidPassiveTree;
        const detached = disconnected(t.owned, &neighbors);
        t.owned &= ~detached;
        t.unspent += @popCount(detached);
    }

    pub fn price(t: Tree) u16 {
        return prices[@min(t.pointCount(), point_capacity)];
    }

    pub fn canBuy(t: Tree, fragments: u16) bool {
        return fragments >= t.price() and t.pointCount() < point_capacity;
    }

    pub fn level(t: Tree) usize {
        return t.pointCount() + 1;
    }

    fn pointCount(t: Tree) usize {
        return @as(usize, t.unspent) + @popCount(t.owned);
    }

    pub fn buy(t: *Tree, fragments: *u16) bool {
        if (!t.canBuy(fragments.*)) return false;
        fragments.* -= t.price();
        t.unspent += 1;
        return true;
    }

    pub fn reachable(t: Tree, id: NodeId) bool {
        return t.has(id) or (t.owned | root_bit) & neighbors.get(id) != 0;
    }

    pub fn pathTo(t: Tree, id: NodeId) std.BoundedArray(NodeId, point_capacity) {
        var path = std.BoundedArray(NodeId, point_capacity){};
        var parent = std.EnumArray(NodeId, NodeId).initFill(.root);
        var queue: [node_ids.len]NodeId = undefined;
        var queued: usize = 0;
        var seen = t.owned | root_bit;
        for (node_ids) |owned| if (t.has(owned)) {
            queue[queued] = owned;
            queued += 1;
        };
        var head: usize = 0;
        while (head < queued and seen & bit(id) == 0) : (head += 1) {
            var fresh = neighbors.get(queue[head]) & available & ~seen;
            seen |= fresh;
            while (fresh != 0) : (fresh &= fresh - 1) {
                const next: NodeId = @enumFromInt(@ctz(fresh));
                parent.set(next, queue[head]);
                queue[queued] = next;
                queued += 1;
            }
        }
        if (seen & bit(id) == 0) return path;
        var at = id;
        while (!t.has(at)) : (at = parent.get(at)) path.appendAssumeCapacity(at);
        std.mem.reverse(NodeId, path.slice());
        return path;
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

    pub fn canTake(t: Tree, id: NodeId, fragments: u16) bool {
        return t.open(id) and (t.unspent > 0 or t.canBuy(fragments));
    }

    pub fn take(t: *Tree, id: NodeId, fragments: *u16) bool {
        if (!t.canTake(id, fragments.*)) return false;
        if (t.unspent == 0 and !t.buy(fragments)) unreachable;
        return t.allocate(id);
    }

    pub fn canRefund(t: Tree, id: NodeId) bool {
        return id != .root and t.has(id) and disconnected(t.owned & ~bit(id), &neighbors) == 0;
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
            if (nodes.get(id).bonus) |bonus| total.add(bonus);
        }
        return total;
    }
};

pub const starting_flasks: u8 = 1;
pub const mana_flask_capacity: u8 = 2;

pub const Ammo = enum {
    normal,
    ice,

    pub fn next(a: Ammo) Ammo {
        return if (a == .normal) .ice else .normal;
    }
};

pub const Character = struct {
    pub const new_game: Character = .{ .loadout = .unarmed, .gear_access = .unarmed, .scrolls = .{}, .belt = .starting };
    pub const everything: Character = .{ .outfit = .every_piece, .rings = .every_ring };

    fragments: u16 = 0,
    loadout: Loadout = .{},
    tree: Tree = .{},
    memorized: ?Spell = null,
    scrolls: Scrolls = .all,
    gear_access: GearAccess = .all,
    outfit: Outfit = .{},
    rings: Rings = .{},
    pouch: Pouch = .{},
    ammo: Ammo = .normal,
    ice_arrows: u8 = 0,
    notes: @import("notes.zig").Collection = .{},
    bestiary: @import("bestiary.zig").Bestiary = .{},
    belt: @import("consumables.zig").Belt = .{},
    flask_capacity: u8 = starting_flasks,
    flask_life: u8 = starting_flasks,
};

pub const GearAccess = enum(u16) {
    unarmed = 0,
    sword = equipmentBit(.sword),
    // The empty bit is never unlocked, so a character who finds every weapon still falls short of full access.
    all = every: {
        var bits: Bits = 0;
        for (std.enums.values(Item)) |item| bits |= equipmentBit(item);
        break :every bits;
    },
    _,

    const Bits = u16;

    fn equipmentBit(item: Item) Bits {
        return @as(Bits, 1) << @intFromEnum(item);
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

test "switching hands can draw a stowed two-handed weapon with no spare" {
    var l = Loadout{ .right = .{ .bow, .empty }, .left = .{ .empty, .staff }, .left_slot = 1 };
    l.cycle(.left);
    try std.testing.expectEqual(@as(?Item, .staff), l.wielded(.left));
    try std.testing.expect(l.wielded(.right) == null);
    l.cycle(.right);
    try std.testing.expectEqual(@as(?Item, .bow), l.wielded(.right));
    try std.testing.expect(l.wielded(.left) == null);
}

test "level prices ease in and grow through the last available point" {
    const opening = [_]u16{ 40, 65, 90, 120, 160, 215, 285 };
    var tree = Tree{};
    var previous: u16 = 0;
    var previous_step: u16 = 0;
    for (0..Tree.point_capacity) |i| {
        const cost = tree.price();
        if (i < opening.len) try std.testing.expectEqual(opening[i], cost);
        if (i > 0) {
            try std.testing.expect(cost - previous >= previous_step);
            previous_step = cost - previous;
        }
        previous = cost;
        var fragments = cost;
        try std.testing.expect(!tree.canBuy(cost - 1));
        try std.testing.expect(tree.buy(&fragments) and fragments == 0);
    }
    try std.testing.expect(previous_step > opening_steps[opening_steps.len - 1]);
    try std.testing.expect(!tree.canBuy(std.math.maxInt(u16)));
}

test "tree purchases and refunds preserve the pool and root connectivity" {
    var t = Tree{};
    var fragments: u16 = first_point_price - 1;
    try std.testing.expect(!t.buy(&fragments));
    try std.testing.expectEqual(first_point_price - 1, fragments);
    try std.testing.expectEqual(@as(u8, 0), t.unspent);
    for (0..5) |_| {
        const price = t.price();
        fragments = price;
        try std.testing.expect(t.buy(&fragments) and fragments == 0);
        try std.testing.expect(t.price() > price);
        fragments = price;
        try std.testing.expect(!t.buy(&fragments));
    }
    fragments = 0;
    const owed = t.price();
    try std.testing.expectEqual(@as(usize, 6), t.level());
    try std.testing.expect(!t.allocate(.vitality));
    try std.testing.expect(t.allocate(.strength));
    try std.testing.expect(t.allocate(.vitality));
    try std.testing.expect(t.allocate(.fortitude));
    try std.testing.expect(!t.canRefund(.strength));
    try std.testing.expect(t.allocate(.endurance));
    try std.testing.expect(t.allocate(.dexterity));
    try std.testing.expect(t.refund(.strength));
    try std.testing.expectEqual(@as(usize, 6), t.level());
    try std.testing.expectEqual(@as(u8, 1), t.unspent);
    try std.testing.expectEqual(owed, t.price());
    try std.testing.expectEqual(@as(u16, 0), fragments);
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
    const path = tree.pathTo(.thunder_ward);
    for (path.constSlice()) |id| try std.testing.expect(tree.allocate(id));
    try std.testing.expect(tree.reachable(.siphon));
    const unspent_before = tree.unspent;
    try std.testing.expect(!tree.allocate(.siphon));
    try std.testing.expectEqual(unspent_before, tree.unspent);
    var remaining: usize = tree.unspent;
    while (remaining > 0) {
        for (node_ids) |id| _ = tree.allocate(id);
        try std.testing.expect(tree.unspent < remaining);
        remaining = tree.unspent;
    }
    try std.testing.expect(tree.valid());
    try std.testing.expect(tree.has(.wellspring));
    try std.testing.expect(tree.has(.storm_ward));
    try std.testing.expect(!tree.has(.siphon));
    const bytes = try std.json.stringifyAlloc(allocator, tree, .{});
    defer allocator.free(bytes);
    const expanded = try std.json.parseFromSlice(Tree, allocator, bytes, .{});
    defer expanded.deinit();
    try std.testing.expectEqual(tree, expanded.value);
    try std.testing.expectEqual(every_node.bonuses(), tree.bonuses());
}

test "a path to any open node is a shortest allocation order from the owned nodes" {
    var distance = std.EnumArray(NodeId, usize).initFill(0);
    for (node_ids) |id| {
        const path = (Tree{}).pathTo(id);
        if (available & bit(id) == 0) {
            try std.testing.expectEqual(@as(usize, 0), path.len);
            continue;
        }
        var tree = Tree{ .unspent = Tree.point_capacity };
        for (path.constSlice()) |step| try std.testing.expect(tree.allocate(step));
        try std.testing.expect(tree.has(id) and path.len == @popCount(tree.owned));
        try std.testing.expectEqual(@as(usize, 0), tree.pathTo(id).len);
        distance.set(id, path.len);
    }
    for (node_ids) |id| for (node_ids) |other| {
        if (available & bit(id) == 0 or (available | root_bit) & neighbors.get(id) & bit(other) == 0) continue;
        try std.testing.expect(distance.get(id) <= distance.get(other) + 1);
    };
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
    try std.testing.expectEqual(std.enums.values(Capstone).len - 1, live);
}
