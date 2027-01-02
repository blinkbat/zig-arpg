const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const mother_lantern = @import("mother_lantern.zig");
const hero_motion = @import("hero_motion.zig");

const V = rl.Vector3;
const Foe = @import("foe.zig").Foe;
const beacon_range = [2]f32{ 12, 14 };
const Keg = arena.Keg;
const distXZ = calc.distXZ;
const dot = calc.dotXZ;
const faceToward = calc.faceToward;
const acquire_range = 8.5;
const release_range = 10.0;

pub const lock_sight_grace: f32 = 2;

pub const Target = union(enum) {
    foe: usize,
    keg: Mark,

    pub const Mark = struct { id: u32, heart: V };

    pub fn ofKeg(keg: *const Keg) Target {
        return .{ .keg = .{ .id = keg.id, .heart = keg.heart() } };
    }
};

pub fn eligible(foe: *const Foe) bool {
    return foe.hp > 0 and !foe.buried() and !foe.disguised();
}

pub fn nearestPart(pos: V, foe: *const Foe) V {
    if (foe.single() and foe.girth() <= arena.actor_radius) return foe.pos;
    var best = foe.pos;
    var least = distXZ(pos, foe.pos);
    var bodies = foe.contacts();
    while (bodies.next()) |body| {
        if (!body.withinBodyAt(pos.y)) continue;
        const distance = distXZ(pos, body.pos);
        const bulk = @min(distance, @max(0, body.radius - arena.actor_radius));
        if (distance - bulk >= least) continue;
        least = distance - bulk;
        best = calc.offsetXZ(body.pos, calc.dirXZ(body.pos, pos), bulk);
    }
    return V.init(best.x, foe.pos.y, best.z);
}

pub const View = struct {
    pos: V,
    foes: []const Foe,
    vision: *const @import("vision.zig").Vision,
    sight_loss: f32,

    pub fn glowSeen(g: View, at: V, area: *arena.Arena) f32 {
        const near = 1 - calc.ease(distXZ(g.pos, at), beacon_range[0], beacon_range[1]);
        const shown = near * (1 - g.sight_loss);
        return if (shown == 0) 0 else shown * area.sight().sightCoverage(g.pos, at);
    }

    pub fn beacon(g: View, foe: *const Foe, area: *arena.Arena) f32 {
        if (foe.kind != .mother_lantern) return 0;
        const burning = 1 - calc.ramp(foe.slain orelse 0, 0, mother_lantern.glow_out);
        return if (burning == 0) 0 else burning * g.glowSeen(foe.pos, area);
    }

    pub fn position(g: View, target: Target) V {
        return switch (target) {
            .foe => |i| g.foes[i].pos,
            .keg => |mark| mark.heart,
        };
    }

    pub fn stands(g: View, target: Target, area: *const arena.Arena) bool {
        return switch (target) {
            .foe => |i| eligible(&g.foes[i]),
            .keg => |mark| if (area.kegPlaced(mark.id)) |keg| keg.stands() else false,
        };
    }

    fn shows(g: View, target: Target, area: *arena.Arena) bool {
        return switch (target) {
            .foe => |i| g.vision.canSee(g.pos, nearestPart(g.pos, &g.foes[i]), area) or g.beacon(&g.foes[i], area) > 0,
            .keg => |mark| g.vision.canSee(g.pos, mark.heart, area),
        };
    }

    fn candidateDistance(g: View, slot: usize, target: Target, range: f32, area: *arena.Arena) ?f32 {
        const distance = distXZ(g.pos, g.position(target));
        if (distance > range) return null;
        const standing = switch (target) {
            .foe => |i| eligible(&g.foes[i]),
            .keg => area.kegs()[slot - g.foes.len].stands(),
        };
        if (!standing or !g.shows(target, area)) return null;
        return distance;
    }

    fn candidateCount(g: View, area: *const arena.Arena) usize {
        return g.foes.len + area.kegs().len;
    }

    fn candidate(g: View, slot: usize, area: *const arena.Arena) Target {
        return if (slot < g.foes.len) .{ .foe = slot } else .ofKeg(&area.kegs()[slot - g.foes.len]);
    }

    fn nearestAmong(g: View, first: usize, end: usize, area: *arena.Arena) ?Target {
        var closest: ?Target = null;
        var distance: f32 = acquire_range;
        for (first..end) |slot| {
            const target = g.candidate(slot, area);
            distance = g.candidateDistance(slot, target, distance, area) orelse continue;
            closest = target;
        }
        return closest;
    }

    pub fn nearestFoe(g: View, area: *arena.Arena) ?Target {
        return g.nearestAmong(0, g.foes.len, area);
    }

    pub fn nearestTarget(g: View, area: *arena.Arena) ?Target {
        return g.nearestFoe(area) orelse g.nearestAmong(g.foes.len, g.candidateCount(area), area);
    }

    pub fn switchTarget(g: View, current: Target, forward: bool, area: *arena.Arena) Target {
        if (current == .foe and current.foe >= g.foes.len) return current;
        const origin = g.position(current).x;
        var held = false;
        var next: ?Target = null;
        var wrap: ?Target = null;
        for (0..g.candidateCount(area)) |slot| {
            const target = g.candidate(slot, area);
            if (std.meta.eql(target, current)) {
                held = true;
                continue;
            }
            if (g.candidateDistance(slot, target, acquire_range, area) == null) continue;
            const x = g.position(target).x;
            const right = if (x == origin) held else x > origin;
            const best = if (right == forward) &next else &wrap;
            if (best.* == null or (x < g.position(best.*.?).x) == forward) best.* = target;
        }
        if (!held) return current;
        return next orelse wrap orelse current;
    }

    pub fn flickTarget(g: View, current: Target, direction: V, area: *arena.Arena) Target {
        var next = current;
        const origin = g.position(current);
        var best = std.math.inf(f32);
        for (0..g.candidateCount(area)) |slot| {
            const target = g.candidate(slot, area);
            if (std.meta.eql(target, current) or g.candidateDistance(slot, target, acquire_range, area) == null) continue;
            const at = g.position(target);
            const alignment = dot(direction, calc.dirXZ(origin, at));
            if (alignment < 0.5) continue;
            const score = distXZ(origin, at) / (alignment * alignment);
            if (score < best) {
                best = score;
                next = target;
            }
        }
        return next;
    }

    pub fn refresh(g: View, current: Target, hidden_since: ?f32, now: f32, area: *arena.Arena) Lock {
        if (!g.stands(current, area)) return .{ .target = g.nearestFoe(area) };
        if (distXZ(g.pos, g.position(current)) > release_range) return .{};
        if (g.shows(current, area)) return .{ .target = current };
        const since = hidden_since orelse now;
        if (now - since >= lock_sight_grace) return .{};
        return .{ .target = current, .hidden_since = since };
    }
};

pub const Lock = struct {
    target: ?Target = null,
    hidden_since: ?f32 = null,
};

fn aloft(foe: *const Foe) bool {
    return foe.tune().gait == .float or foe.diving();
}

pub fn lockedFacing(pos: V, foe: *const Foe, tail: bool, fallback: V) V {
    if (aloft(foe) and foe.pos.y > pos.y + hero_motion.eye_y and distXZ(pos, foe.pos) < arena.actor_radius) {
        return fallback;
    }
    return faceToward(pos, foe.aimPoint(tail), fallback);
}

pub fn lockElevation(pos: V, foe: *const Foe, tail: bool) f32 {
    if (!aloft(foe) and !foe.towering()) return 0;
    const mark = foe.aimPoint(tail);
    const height = mark.y - (pos.y + hero_motion.eye_y);
    return std.math.atan2(@max(0, height), @max(arena.touch_eps, distXZ(pos, mark)));
}

test "cycling wraps in both directions and breaks horizontal ties in slot order" {
    const area = try arena.testArena();
    defer area.destroy();
    var foes: [4]Foe = undefined;
    for (&foes, [_]f32{ 0, 2, -2, 0 }) |*foe, x| foe.* = .spawn(.pib, V.init(x, 0, 3));
    const vision = @import("vision.zig").Vision{ .everything = true };
    const view = View{ .pos = V.init(0, 0, 0), .foes = &foes, .vision = &vision, .sight_loss = 0 };
    const order = [_]usize{ 2, 0, 3, 1 };
    for (order, 0..) |slot, i| {
        const next = order[(i + 1) % order.len];
        try std.testing.expectEqual(next, view.switchTarget(.{ .foe = slot }, true, area).foe);
        try std.testing.expectEqual(slot, view.switchTarget(.{ .foe = next }, false, area).foe);
    }
}

test "a flick without a candidate preserves a hidden lock until its deadline" {
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.load(&.{});
    var foes: [2]Foe = @splat(@import("foe.zig").empty_slot);
    foes[0] = .spawn(.pib, V.init(0, 0, 4));
    const vision = @import("vision.zig").Vision{ .reach = 1 };
    const view = View{ .pos = V.init(0, 0, 0), .foes = &foes, .vision = &vision, .sight_loss = 0 };
    const first = view.refresh(.{ .foe = 0 }, null, 1, area);
    try std.testing.expectEqual(Lock{ .target = .{ .foe = 0 }, .hidden_since = 1 }, first);
    const next = view.flickTarget(first.target.?, V.init(1, 0, 0), area);
    try std.testing.expectEqual(first, view.refresh(next, first.hidden_since, 1.5, area));
    try std.testing.expectEqual(Lock{}, view.refresh(next, first.hidden_since, 1 + lock_sight_grace, area));
}
