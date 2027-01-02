const std = @import("std");
const list = @import("list.zig");
const rl = @import("raylib");
const foe_ai = @import("foe_ai.zig");
const foe_kind = @import("foe_kind.zig");
const Foe = @import("foe.zig").Foe;
const V = rl.Vector3;

const none = std.math.maxInt(u16);
const slack: f32 = 1;

comptime {
    if (foe_kind.max_slots >= none) @compileError("foe slots must fit the crowd's links");
}

fn Layer(comptime tile: f32) type {
    return struct {
        const Self = @This();
        const Cell = [2]i32;
        const buckets = 4096;
        const Link = struct { next: u16 = none, prev: u16 = none, cell: Cell = undefined, held: bool = false };

        heads: [buckets]u16 = @splat(none),
        links: []Link = &.{},

        fn clear(l: *Self, count: usize) void {
            @memset(&l.heads, none);
            list.hold(Link, &l.links, count, .{});
            @memset(l.links, .{});
        }

        fn cellOf(at: V) Cell {
            return .{ @intFromFloat(@floor(at.x / tile)), @intFromFloat(@floor(at.z / tile)) };
        }

        fn bucket(cell: Cell) usize {
            const x: u32 = @bitCast(cell[0]);
            const z: u32 = @bitCast(cell[1]);
            return (x *% 73856093 ^ z *% 19349663) % buckets;
        }

        fn drop(l: *Self, i: usize) void {
            const link = &l.links[i];
            if (!link.held) return;
            const head = bucket(link.cell);
            if (link.prev == none) l.heads[head] = link.next else l.links[link.prev].next = link.next;
            if (link.next != none) l.links[link.next].prev = link.prev;
            link.held = false;
            crowd.changed(i);
        }

        fn file(l: *Self, i: usize, at: V) void {
            const cell = cellOf(at);
            const link = &l.links[i];
            if (link.held and std.meta.eql(link.cell, cell)) return;
            l.drop(i);
            const head = &l.heads[bucket(cell)];
            link.* = .{ .next = head.*, .cell = cell, .held = true };
            if (head.* != none) l.links[head.*].prev = @intCast(i);
            head.* = @intCast(i);
            crowd.changed(i);
        }

        fn collect(l: *const Self, at: V, half: f32, found: *Found) error{Overflow}!void {
            const low = cellOf(V.init(at.x - half, 0, at.z - half));
            const high = cellOf(V.init(at.x + half, 0, at.z + half));
            var z = low[1];
            while (z <= high[1]) : (z += 1) {
                var x = low[0];
                while (x <= high[0]) : (x += 1) {
                    const head = bucket(.{ x, z });
                    var i = l.heads[head];
                    while (i != none) : (i = l.links[i].next) {
                        if (l.links[i].cell[0] != x or l.links[i].cell[1] != z) continue;
                        try found.append(i);
                    }
                }
            }
        }
    };
}

const Found = std.BoundedArray(u16, 128);

// Bodies with jointed parts or their own scale reach past the shared spacing limit, so they keep a coarser layer.
const Crowd = struct {
    open: bool = false,
    fixed: Layer(4) = .{},
    wide: Layer(16) = .{},
    widest: f32 = 0,
    slots: []const Foe = &.{},
    asked: ?Question = null,
    answer: Found = .{},

    const Question = struct { of: *const Foe, at: V, half: f32, widest: f32 };

    fn changed(c: *Crowd, i: usize) void {
        if (c.asked) |q| if (q.of != &c.slots[i]) {
            c.asked = null;
        };
    }

    // In slot order. Null when there are too many to list.
    fn beside(c: *Crowd, q: Question) ?[]const u16 {
        if (c.asked) |asked| if (std.meta.eql(asked, q)) return c.answer.constSlice();
        c.asked = null;
        c.answer.len = 0;
        c.fixed.collect(q.at, q.half, &c.answer) catch return null;
        c.wide.collect(q.at, q.half + q.widest, &c.answer) catch return null;
        std.sort.insertion(u16, c.answer.slice(), {}, std.sort.asc(u16));
        c.asked = q;
        return c.answer.constSlice();
    }
};

var crowd = Crowd{};

pub fn begin(slots: []const Foe) usize {
    if (crowd.slots.ptr != slots.ptr or crowd.slots.len != slots.len) {
        crowd.fixed.clear(slots.len);
        crowd.wide.clear(slots.len);
        crowd.slots = slots;
    }
    crowd.asked = null;
    crowd.widest = 0;
    crowd.open = true;
    var live_end: usize = 0;
    for (slots, 0..) |*f, i| if (f.hp != 0) {
        live_end = i + 1;
        Body.of(f).file(i);
    } else {
        crowd.fixed.drop(i);
        crowd.wide.drop(i);
    };
    return live_end;
}

pub fn end() void {
    crowd.open = false;
}

pub const Body = struct {
    foe: *const Foe,
    reach: ?f32,

    pub fn of(f: *const Foe) Body {
        return .{ .foe = f, .reach = if (crowd.open and spreads(f)) f.contactReach() else null };
    }

    pub fn file(body: Body, i: usize) void {
        if (!crowd.open) return;
        if (body.reach) |reach| {
            crowd.fixed.drop(i);
            crowd.wide.file(i, body.foe.pos);
            crowd.widest = @max(crowd.widest, reach);
        } else {
            crowd.wide.drop(i);
            crowd.fixed.file(i, body.foe.pos);
        }
    }

    pub fn neighbors(body: Body, at: V, limit: f32, slots_end: usize) Neighbors {
        var near = Neighbors{ .of_foe = body.foe, .end = slots_end, .limit = limit, .reach = body.reach orelse 0, .center = at };
        near.collect(0);
        return near;
    }

    pub fn rouse(body: Body, slots: []Foe, i: usize) void {
        if (!crowd.open) return;
        const f = body.foe;
        var near = body.neighbors(f.pos, foe_ai.fixedSpacingLimit(f.girth(), f.tune().berth), slots.len);
        while (near.next()) |j| {
            if (j > i and slots[j].rest.epoch != 0 and !apart(f, &slots[j])) slots[j].rest = .{};
        }
    }
};

fn spreads(f: *const Foe) bool {
    return f.jointed() or f.girthScale() != null;
}

pub const Neighbors = struct {
    of_foe: *const Foe,
    end: usize,
    limit: f32,
    reach: f32,
    center: V,
    found: Found = .{},
    next_found: usize = 0,
    // Set when every slot has to be visited.
    next_slot: ?usize = null,

    fn collect(near: *Neighbors, from: usize) void {
        near.found.len = 0;
        near.next_found = 0;
        if (!crowd.open) {
            near.next_slot = from;
            return;
        }
        const half = near.reach + near.limit + slack;
        near.next_slot = null;
        const beside = crowd.beside(.{ .of = near.of_foe, .at = near.center, .half = half, .widest = crowd.widest }) orelse {
            near.next_slot = from;
            return;
        };
        for (beside) |i| if (i >= from and i < near.end) near.found.appendAssumeCapacity(i);
    }

    pub fn next(near: *Neighbors) ?usize {
        if (near.next_slot) |*slot| {
            if (slot.* >= near.end) return null;
            defer slot.* += 1;
            return slot.*;
        }
        if (near.next_found == near.found.len) return null;
        defer near.next_found += 1;
        return near.found.constSlice()[near.next_found];
    }

    pub fn follow(near: *Neighbors, at: V, visited: usize) void {
        if (near.next_slot != null) return;
        if (@abs(at.x - near.center.x) < slack / 2 and @abs(at.z - near.center.z) < slack / 2) return;
        near.center = at;
        near.collect(visited + 1);
    }
};

test "neighbors from the crowd cover everyone within spacing, in slot order, as foes move" {
    var prng = std.Random.DefaultPrng.init(21);
    const r = prng.random();
    const kinds = [_]foe_kind.Kind{ .pib, .slime, .golem, .twinned_centipede, .mother_lantern, .great_twinned_toad, .mimic, .fungal_warden, .larva };
    const slots = try std.testing.allocator.alloc(Foe, 600);
    defer std.testing.allocator.free(slots);
    for (slots, 0..) |*f, i| f.* = .spawn(kinds[i % kinds.len], V.init(r.float(f32) * 160 - 80, 0, r.float(f32) * 160 - 80));
    try std.testing.expectEqual(slots.len, begin(slots));
    defer end();
    var near_pairs: usize = 0;
    for (0..4000) |_| {
        const i = r.uintLessThan(usize, slots.len);
        const f = &slots[i];
        f.pos = V.init(r.float(f32) * 160 - 80, 0, r.float(f32) * 160 - 80);
        const body = Body.of(f);
        body.file(i);
        const limit = foe_ai.fixedSpacingLimit(f.girth(), f.tune().berth);
        var near = body.neighbors(f.pos, limit, i);
        var expected: usize = 0;
        while (near.next()) |j| {
            try std.testing.expect(j >= expected and j < i);
            for (slots[expected..j]) |*missed| try std.testing.expect(apart(f, missed));
            expected = j + 1;
            near_pairs += 1;
        }
        for (slots[expected..i]) |*missed| try std.testing.expect(apart(f, missed));
    }
    try std.testing.expect(near_pairs > 1000);
    for (slots) |*f| f.hp = 0;
    try std.testing.expectEqual(0, begin(slots));
    slots[137].hp = 1;
    try std.testing.expectEqual(Foe.liveEnd(slots), begin(slots));
}

pub fn apart(f: *const Foe, other: *const Foe) bool {
    const spacing = foe_ai.spacingBetween(f, other);
    if (f.contactsNear(other.pos, other.pos, spacing - f.girth()) or other.contactsNear(f.pos, f.pos, spacing - other.girth())) return false;
    return @abs(f.pos.x - other.pos.x) >= spacing or @abs(f.pos.z - other.pos.z) >= spacing;
}
