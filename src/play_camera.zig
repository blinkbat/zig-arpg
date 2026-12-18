const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");

const V = rl.Vector3;

pub const offset = V.init(0, 17.05, 15.35);
pub const height: f32 = 12.32;
const width: f32 = 14.036;
pub const focus_y: f32 = 0.9;
pub const screen_aspects = [_]f32{ 4.0 / 3.0, 16.0 / 9.0, 21.0 / 9.0, 32.0 / 9.0 };

pub fn at(target: V, fovy: f32) rl.Camera3D {
    return .{ .position = rl.math.vector3Add(target, offset), .target = target, .up = V.init(0, 1, 0), .projection = .orthographic, .fovy = fovy };
}

pub fn viewHeight(aspect: f32) f32 {
    return @max(height, width / aspect);
}

pub const Lift = struct {
    const stiffness: f32 = 9;
    const settled: f32 = 0.0005;

    offset: f32 = 0,
    speed: f32 = 0,

    pub fn follow(l: *Lift, rise: f32, dt: f32) void {
        l.offset -= rise;
        const push = l.speed + stiffness * l.offset;
        const decay = @exp(-stiffness * dt);
        l.offset = (l.offset + push * dt) * decay;
        l.speed = (l.speed - stiffness * push * dt) * decay;
        if (@abs(l.offset) < settled and @abs(l.speed) < settled) l.* = .{};
    }
};

pub const Portrait = struct {
    const fovy: f32 = 36;
    pub const subject_share: f32 = 0.72;
    pub const swing: f32 = 0.34;
    pub const orbit_period: f32 = 120;

    eye: V,
    target: V,

    pub fn swung(d: V, angle: f32) V {
        return d.scale(@cos(angle)).add(calc.leftXZ(d).scale(@sin(angle)));
    }

    pub fn orbit(p: Portrait, seconds: f32) Portrait {
        const offset_xz = swung(p.eye.subtract(p.target), swing * @sin(seconds * std.math.tau / orbit_period));
        return .{ .eye = V.init(p.target.x + offset_xz.x, p.eye.y, p.target.z + offset_xz.z), .target = p.target };
    }

    pub fn viewHeight(p: Portrait) f32 {
        return 2 * p.target.distance(p.eye) * @tan(std.math.degreesToRadians(fovy) / 2);
    }

    pub fn camera(p: Portrait, aspect: f32) rl.Camera3D {
        const toward = p.target.subtract(p.eye);
        const half_width = p.viewHeight() * aspect / 2;
        const right = toward.crossProduct(V.init(0, 1, 0)).normalize();
        const shift = right.scale(-(2 * subject_share - 1) * half_width);
        return .{ .position = p.eye.add(shift), .target = p.target.add(shift), .up = V.init(0, 1, 0), .projection = .perspective, .fovy = fovy };
    }
};

test "the crystal portrait drifts slowly to either side without changing height or zoom" {
    const p = Portrait{ .eye = V.init(7.5, 2, -1), .target = V.init(0, 1.45, -1) };
    const step = calc.distXZ(p.eye, p.orbit(1).eye);
    try std.testing.expect(step > 0 and step < 0.15);
    const period = Portrait.orbit_period;
    try std.testing.expect(p.orbit(period / 4).eye.z > p.eye.z and p.orbit(3 * period / 4).eye.z < p.eye.z);
    for ([_]f32{ 0, 10, period / 4, 3 * period / 4, period }) |t| {
        const q = p.orbit(t);
        try std.testing.expectEqual(p.eye.y, q.eye.y);
        try std.testing.expectApproxEqAbs(@as(f32, 7.5), calc.distXZ(q.eye, q.target), 0.0001);
    }
}

test "the camera height eases over a step and comes to rest on the hero" {
    const dt = @import("sim_time.zig").tick;
    const step: f32 = 0.35;
    var lift = Lift{};
    var shown: f32 = 0;
    var fastest: f32 = 0;
    lift.follow(step, dt);
    try std.testing.expect(step + lift.offset < 0.02 * step);
    for (0..240) |_| {
        const before = shown;
        shown = step + lift.offset;
        try std.testing.expect(shown >= before and shown <= step);
        fastest = @max(fastest, shown - before);
        lift.follow(0, dt);
    }
    try std.testing.expect(fastest < 0.04 * step);
    try std.testing.expectEqual(Lift{}, lift);
}

test "a portrait keeps its subject on the right of the screen at any aspect" {
    const portrait = Portrait{ .eye = V.init(4, 0.9, 1), .target = V.init(0, 1.3, 0) };
    for (screen_aspects) |aspect| {
        const view = portrait.camera(aspect);
        const forward = view.target.subtract(view.position).normalize();
        const right = forward.crossProduct(view.up).normalize();
        const toward = portrait.target.subtract(view.position);
        const half_width = toward.dotProduct(forward) * @tan(std.math.degreesToRadians(view.fovy) / 2) * aspect;
        try std.testing.expectApproxEqAbs(2 * Portrait.subject_share - 1, toward.dotProduct(right) / half_width, 0.0001);
    }
}
