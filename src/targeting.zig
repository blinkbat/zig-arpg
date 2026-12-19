const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const game = @import("game.zig");
const hero_motion = @import("hero_motion.zig");

const V = rl.Vector3;
const Game = game.Game;
const Foe = game.Foe;
const foe_slots = game.foe_slots;
const distXZ = calc.distXZ;
const dot = calc.dotXZ;
const faceToward = calc.faceToward;
const acquire_range = 8.5;
const release_range = 10.0;

pub const lock_sight_grace: f32 = 2;

pub fn eligible(foe: *const Foe) bool {
    return foe.hp > 0 and !foe.buried();
}

fn targetDistance(g: *const Game, foe: *const Foe, range: f32, area: *arena.Arena) ?f32 {
    if (!eligible(foe)) return null;
    const distance = distXZ(g.pos, foe.pos);
    if (distance > range or !shows(g, foe, area)) return null;
    return distance;
}

pub fn nearestTarget(g: *const Game, area: *arena.Arena) ?usize {
    var closest: ?usize = null;
    var distance: f32 = acquire_range;
    for (&g.foes, 0..) |*foe, i| {
        distance = targetDistance(g, foe, distance, area) orelse continue;
        closest = i;
    }
    return closest;
}

fn leftOf(g: *const Game, a: usize, b: usize) bool {
    const x = g.foes[a].pos.x;
    const y = g.foes[b].pos.x;
    return if (x == y) a < b else x < y;
}

pub fn switchTarget(g: *Game, current: usize, forward: bool, area: *arena.Arena) void {
    var order: [foe_slots]usize = undefined;
    var count: usize = 0;
    for (&g.foes, 0..) |*foe, i| {
        if (i != current and targetDistance(g, foe, acquire_range, area) == null) continue;
        order[count] = i;
        count += 1;
    }
    const targets = order[0..count];
    std.mem.sort(usize, targets, g, leftOf);
    setTarget(g, calc.stepIn(usize, targets, current, forward));
}

pub fn flickTarget(g: *Game, current: usize, direction: V, area: *arena.Arena) void {
    const origin = g.foes[current].pos;
    var best = std.math.inf(f32);
    for (&g.foes, 0..) |*foe, i| {
        if (i == current or targetDistance(g, foe, acquire_range, area) == null) continue;
        const alignment = dot(direction, calc.dirXZ(origin, foe.pos));
        if (alignment < 0.5) continue;
        const score = distXZ(origin, foe.pos) / (alignment * alignment);
        if (score < best) {
            best = score;
            setTarget(g, i);
        }
    }
}

fn shows(g: *const Game, foe: *const game.Foe, area: *arena.Arena) bool {
    return g.vision.canSee(g.pos, g.nearestPart(foe), area) or g.beacon(foe, area) > 0;
}

pub fn setTarget(g: *Game, next: ?usize) void {
    if (g.target != next) g.target_hidden_since = null;
    g.target = next;
}

pub fn refreshTarget(g: *Game, area: *arena.Arena) void {
    if (g.state != .playing) {
        setTarget(g, null);
    } else if (g.target) |i| {
        const foe = &g.foes[i];
        if (!eligible(foe)) {
            setTarget(g, nearestTarget(g, area));
        } else if (distXZ(g.pos, foe.pos) > release_range) {
            setTarget(g, null);
        } else if (shows(g, foe, area)) {
            g.target_hidden_since = null;
        } else {
            const hidden_since = g.target_hidden_since orelse g.time;
            g.target_hidden_since = hidden_since;
            if (g.time - hidden_since >= lock_sight_grace) setTarget(g, null);
        }
    }
}

fn aloft(foe: *const Foe) bool {
    return foe.tune().sac or foe.diving();
}

pub fn lockedFacing(g: *const Game, fallback: V) ?V {
    const foe = &g.foes[g.target orelse return null];
    if (aloft(foe) and foe.pos.y > g.pos.y + hero_motion.eye_y and distXZ(g.pos, foe.pos) < arena.actor_radius) {
        return fallback;
    }
    return faceToward(g.pos, foe.aimPoint(g.target_tail), fallback);
}

pub fn lockElevation(g: *const Game) f32 {
    const foe = &g.foes[g.target orelse return 0];
    if ((!aloft(foe) and foe.lantern_motion == null) or g.resting != null or g.climb != null) return 0;
    const mark = foe.aimPoint(g.target_tail);
    const height = mark.y - (g.pos.y + hero_motion.eye_y);
    return std.math.atan2(@max(0, height), @max(arena.touch_eps, distXZ(g.pos, mark)));
}
