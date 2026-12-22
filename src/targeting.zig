const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const mother_lantern = @import("mother_lantern.zig");
const hero_motion = @import("hero_motion.zig");

const V = rl.Vector3;
const Foe = @import("foe.zig").Foe;
const foe_slots = @import("foe_kind.zig").slots;
const beacon_range = [2]f32{ 12, 14 };
const distXZ = calc.distXZ;
const dot = calc.dotXZ;
const faceToward = calc.faceToward;
const acquire_range = 8.5;
const release_range = 10.0;

pub const lock_sight_grace: f32 = 2;

pub fn eligible(foe: *const Foe) bool {
    return foe.hp > 0 and !foe.buried() and !foe.disguised();
}

pub fn nearestPart(pos: V, foe: *const Foe) V {
    if (foe.lantern_motion == null and foe.centipede_motion == null and foe.girth() <= arena.actor_radius) return foe.pos;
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
    foes: *const [foe_slots]Foe,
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

    fn targetDistance(g: View, foe: *const Foe, range: f32, area: *arena.Arena) ?f32 {
        if (!eligible(foe)) return null;
        const distance = distXZ(g.pos, foe.pos);
        if (distance > range or !g.shows(foe, area)) return null;
        return distance;
    }

    pub fn nearestTarget(g: View, area: *arena.Arena) ?usize {
        var closest: ?usize = null;
        var distance: f32 = acquire_range;
        for (g.foes, 0..) |*foe, i| {
            distance = g.targetDistance(foe, distance, area) orelse continue;
            closest = i;
        }
        return closest;
    }

    fn leftOf(g: View, a: usize, b: usize) bool {
        const x = g.foes[a].pos.x;
        const y = g.foes[b].pos.x;
        return if (x == y) a < b else x < y;
    }

    pub fn switchTarget(g: View, current: usize, forward: bool, area: *arena.Arena) usize {
        var order: [foe_slots]usize = undefined;
        var count: usize = 0;
        for (g.foes, 0..) |*foe, i| {
            if (i != current and g.targetDistance(foe, acquire_range, area) == null) continue;
            order[count] = i;
            count += 1;
        }
        const targets = order[0..count];
        std.mem.sort(usize, targets, g, leftOf);
        return calc.stepIn(usize, targets, current, forward);
    }

    pub fn flickTarget(g: View, current: usize, direction: V, area: *arena.Arena) usize {
        var next = current;
        const origin = g.foes[current].pos;
        var best = std.math.inf(f32);
        for (g.foes, 0..) |*foe, i| {
            if (i == current or g.targetDistance(foe, acquire_range, area) == null) continue;
            const alignment = dot(direction, calc.dirXZ(origin, foe.pos));
            if (alignment < 0.5) continue;
            const score = distXZ(origin, foe.pos) / (alignment * alignment);
            if (score < best) {
                best = score;
                next = i;
            }
        }
        return next;
    }

    fn shows(g: View, foe: *const Foe, area: *arena.Arena) bool {
        return g.vision.canSee(g.pos, nearestPart(g.pos, foe), area) or g.beacon(foe, area) > 0;
    }

    pub fn refresh(g: View, current: usize, hidden_since: ?f32, now: f32, area: *arena.Arena) Lock {
        const foe = &g.foes[current];
        if (!eligible(foe)) return .{ .target = g.nearestTarget(area) };
        if (distXZ(g.pos, foe.pos) > release_range) return .{};
        if (g.shows(foe, area)) return .{ .target = current };
        const since = hidden_since orelse now;
        if (now - since >= lock_sight_grace) return .{};
        return .{ .target = current, .hidden_since = since };
    }
};

pub const Lock = struct {
    target: ?usize = null,
    hidden_since: ?f32 = null,
};

fn aloft(foe: *const Foe) bool {
    return foe.tune().sac or foe.diving();
}

pub fn lockedFacing(pos: V, foe: *const Foe, tail: bool, fallback: V) V {
    if (aloft(foe) and foe.pos.y > pos.y + hero_motion.eye_y and distXZ(pos, foe.pos) < arena.actor_radius) {
        return fallback;
    }
    return faceToward(pos, foe.aimPoint(tail), fallback);
}

pub fn lockElevation(pos: V, foe: *const Foe, tail: bool) f32 {
    if (!aloft(foe) and foe.lantern_motion == null) return 0;
    const mark = foe.aimPoint(tail);
    const height = mark.y - (pos.y + hero_motion.eye_y);
    return std.math.atan2(@max(0, height), @max(arena.touch_eps, distXZ(pos, mark)));
}

test "a flick without a candidate preserves a hidden lock until its deadline" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = @import("world.zig").World{};
    defer map.deinit();
    try area.load(&map);
    var foes: [foe_slots]Foe = @splat(@import("foe.zig").empty_slot);
    foes[0] = .spawn(.pib, V.init(0, 0, 4));
    const vision = @import("vision.zig").Vision{ .reach = 1 };
    const view = View{ .pos = V.init(0, 0, 0), .foes = &foes, .vision = &vision, .sight_loss = 0 };
    const first = view.refresh(0, null, 1, area);
    try std.testing.expectEqual(Lock{ .target = 0, .hidden_since = 1 }, first);
    const next = view.flickTarget(first.target.?, V.init(1, 0, 0), area);
    try std.testing.expectEqual(first, view.refresh(next, first.hidden_since, 1.5, area));
    try std.testing.expectEqual(Lock{}, view.refresh(next, first.hidden_since, 1 + lock_sight_grace, area));
}
