const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const chest_model = @import("chest.zig");
const wardrobe = @import("wardrobe.zig");

const V = rl.Vector3;
const Item = @import("world.zig").Item;
const Loot = @import("world.zig").Loot;

pub const cracked_soul_value = 20;
pub const GroundPickup = struct {
    pos: V,
    loot: Loot = .default,
    fitting: wardrobe.Fitting = .{},
    born: ?f32 = null,
    collected: ?f32 = null,
    // Left by a slain foe; it goes when the foes return, so their next drops always have room.
    dropped: bool = false,

    pub fn fromPlacement(p: arena.Pickup, born: ?f32) GroundPickup {
        return .{ .pos = p.pos, .loot = p.loot, .fitting = p.fitting, .born = born };
    }

    pub fn opacity(p: GroundPickup, time: f32) f32 {
        const duration = @import("vision.zig").TerrainFade.seconds;
        const end = p.collected orelse time;
        const shown = if (p.born) |start| calc.ease(end - start, 0, duration) else 1;
        return if (p.collected != null) shown * (1 - calc.ease(time - end, 0, duration)) else shown;
    }
};
// From the front face, so the hero's body fits between it and the chest.
pub const chest_reach = arena.actor_radius + 0.55;
pub const chest_side_reach: f32 = 0.15;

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

    pub fn gain(n: *LootNotices, item: Item, count: u16, souls: u16) void {
        var entry = Entry.init(item, n.time);
        entry.count = count;
        entry.souls = souls;
        if (!n.seen.contains(item)) {
            n.seen.insert(item);
            n.popups.appendAssumeCapacity(entry);
            return;
        }
        for (n.toasts.slice(), 0..) |*toast, i| {
            if (toast.item != item) continue;
            if (toast.dismissed != null) {
                entry.at = toast.at;
                entry.fade_from = toast.opacity(n.time);
                _ = n.toasts.orderedRemove(i);
                break;
            }
            if (toast.expires - n.time < fade) {
                toast.fade_from = toast.opacity(n.time);
                toast.fade_at = n.time;
            }
            toast.count +|= count;
            toast.souls +|= souls;
            toast.expires = entry.expires;
            return;
        }
        n.toasts.appendAssumeCapacity(entry);
    }

    pub fn see(n: *LootNotices, loot: Loot) void {
        for (Loot.items) |item| if (loot.count(item) != 0) n.seen.insert(item);
    }

    pub fn dismiss(n: *LootNotices) void {
        inline for (.{ &n.popups, &n.toasts }) |stack| {
            for (stack.slice()) |*entry| {
                if (entry.dismissed != null or entry.expires - n.time <= fade or entry.opacity(n.time) == 0) continue;
                entry.dismissed = n.time;
                return;
            }
        }
    }

    pub fn advance(n: *LootNotices, dt: f32) void {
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

test "a pickup replacing a dismissed toast waits behind older notices" {
    var notices = LootNotices{ .seen = .initFull() };
    notices.gain(.arrows, 2, 0);
    notices.gain(.cracked_soul, 1, cracked_soul_value);
    notices.advance(1);
    notices.dismiss();
    notices.advance(LootNotices.fade / 2);
    notices.gain(.arrows, 3, 0);
    notices.dismiss();
    const toasts = notices.toasts.constSlice();
    try std.testing.expect(toasts[0].item == .cracked_soul and toasts[0].dismissed != null);
    try std.testing.expect(toasts[1].item == .arrows and toasts[1].dismissed == null);
    try std.testing.expectEqual(@as(u16, 3), toasts[1].count);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), toasts[1].opacity(notices.time), 0.001);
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
