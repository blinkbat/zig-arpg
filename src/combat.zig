const arena = @import("arena.zig");
const calc = @import("calc.zig");
const V = @import("raylib").Vector3;
const v = V.init;

pub const torso_y: f32 = 0.95;
pub const hero_height: f32 = 1.6;
pub const hero_torso_span = [2]f32{ 0.38, 1.44 };
pub const quake_during: f32 = 0.20;

pub fn sweptContact(from: V, to: V, target: V, bounds: [2]f32, reach: f32, comptime level_tolerance: f32) ?V {
    const end_y = if (@abs(to.y - from.y) <= level_tolerance) from.y else to.y;
    var height = arena.Interval{};
    if (!height.slab(from.y, end_y, bounds[0], bounds[1])) return null;
    const point = calc.closestPointXZ(from, to, target, height.low, height.high);
    return if (calc.distSquaredXZ(point, target) <= reach * reach) point else null;
}

test "swept contact clips height before testing reach and respects a blade's level tolerance" {
    const expect = @import("std").testing.expect;
    const from = v(-1, 1, 0);
    const to = v(1, 1.000005, 0);
    const target = v(0, 0, 0.25);
    try expect(sweptContact(from, v(1, 1, 0), target, .{ 0, 1 }, 0.25, 0) != null);
    try expect(sweptContact(from, to, target, .{ 0, 1 }, 0.25, 0) == null);
    try expect(sweptContact(from, to, target, .{ 0, 1 }, 0.25, 0.00001) != null);
    try expect(sweptContact(from, v(1, 3, 0), target, .{ 0, 1.5 }, 0.25, 0) == null);
}

pub const Weight = struct {
    time: f32,
    cost: f32,
    contact: f32,
    advance: f32,
    rumble: f32,
    damage: u8,
    hit: HitEffect,
};

pub const HitEffect = struct {
    stun: f32,
    knockback: f32,
    spray: usize,
    spray_power: f32,
    stain: f32,
};

pub const Feedback = enum {
    none,
    hit,
    heavy_hit,
    block,
    parry,
    hurt,
    break_guard,

    pub fn banner(f: Feedback) ?[:0]const u8 {
        return switch (f) {
            .break_guard => "GUARD BROKEN",
            .none, .hit, .heavy_hit, .block, .parry, .hurt => null,
        };
    }
};

pub const level_reach: f32 = 0.9;

pub fn sameLevel(a: V, b: V) bool {
    return @abs(b.y - a.y) <= level_reach;
}

pub fn inArc(from: V, face: V, to: V, reach: f32, cosine: f32) bool {
    return calc.distXZ(from, to) <= reach and sameLevel(from, to) and calc.dotXZ(face, calc.dirXZ(from, to)) >= cosine;
}

pub fn torsoStrike(from: V, face: V, to: V, reach: f32, cosine: f32, area: *arena.Arena) bool {
    return inArc(from, face, to, reach, cosine) and clearTorso(from, to, area);
}

pub fn radialReach(from: V, to: V, reach: f32, area: *arena.Arena) bool {
    return sameLevel(from, to) and calc.distXZ(from, to) <= reach and clearTorso(from, to, area);
}

pub fn castPoint(pos: V, face: V) V {
    const spell_reach: f32 = 0.55;
    return torso(pos).add(face.scale(spell_reach));
}

pub fn torso(p: V) V {
    return v(p.x, p.y + torso_y, p.z);
}

pub fn clearTorso(from: V, to: V, area: *arena.Arena) bool {
    return area.clearStrike(torso(from), torso(to));
}

pub fn acrossMist(from: V, to: V, area: *const arena.Arena) bool {
    return area.crossesMist(torso(from), torso(to));
}
