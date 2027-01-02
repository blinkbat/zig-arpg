const std = @import("std");
const map_items = @import("map_items.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const chest_model = @import("chest.zig");
const wardrobe = @import("wardrobe.zig");

const V = rl.Vector3;
const Item = map_items.Item;
const Loot = map_items.Loot;
const Note = @import("notes.zig").Note;
const bestiary = @import("bestiary.zig");

pub const collect_fade = @import("vision.zig").TerrainFade.seconds;

fn leaving(collected: ?f32, time: f32) f32 {
    const at = collected orelse return 1;
    return 1 - calc.ease(time - at, 0, collect_fade);
}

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
        const end = p.collected orelse time;
        const shown = if (p.born) |start| calc.ease(end - start, 0, collect_fade) else 1;
        return shown * leaving(p.collected, time);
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
        return calc.ease(c.lid(time), 0.5, 1) * leaving(c.collected, time);
    }
};

pub const LootNotices = struct {
    pub const duration: f32 = 5;
    pub const fade: f32 = 0.22;
    pub const stack_limit = 8;
    const Stack = std.BoundedArray(Entry, std.enums.values(Item).len);

    pub const What = union(enum) {
        item: Item,
        note: Note,
        foe: struct { subject: bestiary.Subject, gain: bestiary.Gain },

        fn sharesToast(what: What, other: What) bool {
            return switch (what) {
                .foe => |foe| other == .foe and foe.subject == other.foe.subject,
                else => std.meta.eql(what, other),
            };
        }

        pub fn name(what: What) [:0]const u8 {
            return switch (what) {
                .item => |item| item.name(),
                .note => |note| note.title(),
                .foe => |foe| bestiary.name(foe.subject),
            };
        }
    };

    pub const Entry = struct {
        what: What,
        at: f32,
        fade_at: f32,
        expires: f32,
        count: u16 = 1,
        dismissed: ?f32 = null,
        fade_from: f32 = 0,

        pub fn init(item: Item, at: f32) Entry {
            return .of(.{ .item = item }, at);
        }

        fn of(what: What, at: f32) Entry {
            return .{ .what = what, .at = at, .fade_at = at, .expires = at + duration };
        }

        fn hold(n: *Entry, dt: f32) void {
            n.at += dt;
            n.fade_at += dt;
            n.expires += dt;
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
    popups: Stack = .{},
    toasts: Stack = .{},

    pub fn shown(stack: *const Stack) []const Entry {
        return stack.constSlice()[0..@min(stack.len, stack_limit)];
    }

    pub fn gain(n: *LootNotices, item: Item, count: u16) void {
        var entry = Entry.init(item, n.time);
        entry.count = count;
        if (!n.seen.contains(item)) {
            n.seen.insert(item);
            return push(&n.popups, entry);
        }
        n.toast(entry);
    }

    fn toast(n: *LootNotices, entry: Entry) void {
        for (n.toasts.slice()) |*shown_toast| {
            if (!shown_toast.what.sharesToast(entry.what)) continue;
            if (shown_toast.expires - n.time < fade) {
                shown_toast.fade_from = shown_toast.opacity(n.time);
                shown_toast.fade_at = n.time;
            }
            shown_toast.count +|= entry.count;
            shown_toast.expires = entry.expires;
            return;
        }
        push(&n.toasts, entry);
    }

    pub fn gainFoe(n: *LootNotices, subject: bestiary.Subject, gain_kind: bestiary.Gain) void {
        n.toast(.of(.{ .foe = .{ .subject = subject, .gain = gain_kind } }, n.time));
    }

    pub fn gainNote(n: *LootNotices, note: Note) void {
        push(&n.popups, .of(.{ .note = note }, n.time));
    }

    fn push(stack: *Stack, entry: Entry) void {
        if (stack.len == stack.capacity()) _ = stack.orderedRemove(0);
        stack.appendAssumeCapacity(entry);
    }

    pub fn see(n: *LootNotices, loot: Loot) void {
        for (Loot.items) |item| if (loot.count(item) != 0) n.seen.insert(item);
    }

    pub fn dismissPopup(n: *LootNotices) void {
        for (n.popups.slice()) |*entry| {
            if (entry.dismissed != null or entry.expires - n.time <= fade or entry.opacity(n.time) == 0) continue;
            entry.dismissed = n.time;
            return;
        }
    }

    pub fn advance(n: *LootNotices, dt: f32) void {
        if (n.popups.len == 0 and n.toasts.len == 0) return;
        n.time += dt;
        inline for (.{ &n.popups, &n.toasts }) |stack| {
            var live: usize = 0;
            for (stack.slice(), 0..) |*entry, i| {
                if (i >= stack_limit) entry.hold(dt);
                if (entry.end() <= n.time) continue;
                stack.buffer[live] = entry.*;
                live += 1;
            }
            stack.len = @intCast(live);
        }
        if (n.popups.len == 0 and n.toasts.len == 0) n.time = 0;
    }
};

test "repeat pickups extend a visible toast without replaying its entrance" {
    var notices = LootNotices{};
    notices.gain(.cracked_fragment, 1);
    notices.gain(.cracked_fragment, 1);
    notices.advance(1);
    notices.gain(.cracked_fragment, 1);
    const toast = notices.toasts.constSlice()[0];
    try std.testing.expectEqual(@as(u16, 2), toast.count);
    try std.testing.expectEqual(@as(f32, 0), toast.at);
    try std.testing.expectEqual(@as(f32, 1), toast.opacity(notices.time));
    notices.advance(LootNotices.duration - 0.5);
    try std.testing.expectEqual(@as(f32, 1), toast.opacity(notices.time));
    notices.advance(0.5);
    try std.testing.expectEqual(@as(usize, 0), notices.toasts.len);
}

test "notices past the limit wait unseen, then each gets its full time on screen" {
    var notices = LootNotices{};
    for (Loot.items) |item| notices.gain(item, 1);
    var seen = [_]f32{0} ** Loot.items.len;
    const dt = LootNotices.fade / 4;
    while (notices.popups.len != 0) {
        notices.advance(dt);
        var visible: usize = 0;
        for (notices.popups.constSlice()) |entry| {
            if (entry.opacity(notices.time) == 0) continue;
            visible += 1;
            seen[@intFromEnum(entry.what.item)] += dt;
        }
        try std.testing.expect(visible <= LootNotices.stack_limit);
        for (LootNotices.shown(&notices.popups).len..notices.popups.len) |i| try std.testing.expectEqual(@as(f32, 0), notices.popups.get(i).opacity(notices.time));
    }
    for (seen) |time| try std.testing.expectApproxEqAbs(LootNotices.duration, time, 2 * dt);
}

test "confirm leaves repeat pickups visible and counting until they expire" {
    var notices = LootNotices{ .seen = .initFull() };
    notices.gain(.arrows, 2);
    notices.gain(.cracked_fragment, 1);
    notices.advance(1);
    notices.dismissPopup();
    notices.advance(LootNotices.fade / 2);
    notices.gain(.arrows, 3);
    notices.dismissPopup();
    const toasts = notices.toasts.constSlice();
    try std.testing.expectEqual(@as(u16, 5), toasts[0].count);
    notices.advance(LootNotices.fade);
    try std.testing.expectEqual(@as(usize, 2), notices.toasts.len);
    for (toasts) |toast| try std.testing.expectEqual(@as(f32, 1), toast.opacity(notices.time));
    notices.advance(LootNotices.duration);
    try std.testing.expectEqual(@as(usize, 0), notices.toasts.len);
}

test "a toast renewed during its exit fades back from its current opacity" {
    var notices = LootNotices{};
    notices.gain(.cracked_fragment, 1);
    notices.gain(.cracked_fragment, 1);
    notices.advance(LootNotices.duration - LootNotices.fade / 2);
    const fading = notices.toasts.constSlice()[0].opacity(notices.time);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), fading, 0.001);
    notices.gain(.cracked_fragment, 1);
    const revived = notices.toasts.constSlice()[0];
    try std.testing.expectApproxEqAbs(fading, revived.opacity(notices.time), 0.001);
    try std.testing.expectEqual(@as(f32, 0), revived.at);
    try std.testing.expectEqual(@as(f32, 1), revived.opacity(notices.time + LootNotices.fade));
}

test "a bestiary update joins that foe's toast, beside item toasts, and a flood drops the oldest" {
    var notices = LootNotices{ .seen = .initFull() };
    notices.gainFoe(.pib, .new);
    notices.gain(.arrows, 3);
    notices.advance(1);
    notices.gainFoe(.pib, .updated);
    notices.gainFoe(.golem, .new);
    notices.gain(.arrows, 2);
    const toasts = notices.toasts.constSlice();
    try std.testing.expectEqual(3, toasts.len);
    try std.testing.expectEqualStrings("Pib", toasts[0].what.name());
    try std.testing.expectEqual(.new, toasts[0].what.foe.gain);
    try std.testing.expectEqual(1 + LootNotices.duration, toasts[0].expires);
    try std.testing.expectEqual(5, toasts[1].count);
    for (bestiary.subjects) |subject| notices.gainFoe(subject, .updated);
    for (Loot.items) |item| notices.gain(item, 1);
    try std.testing.expectEqual(notices.toasts.capacity(), notices.toasts.len);
}

test "every note is announced by title and a flood of notes drops the oldest" {
    var notices = LootNotices{};
    const kept = notices.popups.capacity();
    var buf: [16]u8 = undefined;
    for (0..kept + 1) |i| notices.gainNote(try .of(try std.fmt.bufPrint(&buf, "Page {d}", .{i}), ""));
    notices.gain(.sword, 1);
    const popups = notices.popups.constSlice();
    try std.testing.expectEqual(kept, popups.len);
    try std.testing.expectEqualStrings("Page 2", popups[0].what.name());
    try std.testing.expectEqualStrings(Item.sword.name(), popups[kept - 1].what.name());
    try std.testing.expectEqual(@as(usize, 0), notices.toasts.len);
}
