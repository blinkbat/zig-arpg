const arena = @import("arena.zig");
const calc = @import("calc.zig");
const V = @import("raylib").Vector3;
const v = V.init;

pub const torso_y: f32 = 0.95;
pub const hero_height: f32 = 1.6;
pub const hero_torso_span = [2]f32{ 0.38, 1.44 };
pub const quake_during: f32 = 0.20;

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

pub fn clearTorso(from: V, to: V, area: *arena.Arena) bool {
    return area.clearStrike(v(from.x, from.y + torso_y, from.z), v(to.x, to.y + torso_y, to.z));
}

pub fn acrossMist(from: V, to: V, area: *const arena.Arena) bool {
    const lift = v(0, torso_y, 0);
    return area.crossesMist(from.add(lift), to.add(lift));
}
