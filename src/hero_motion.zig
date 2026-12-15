const std = @import("std");
const V = @import("raylib").Vector3;
const calc = @import("calc.zig");
const approach = calc.approach;
pub const walk_speed: f32 = 4.0;
pub const sprint_speed: f32 = 6.6;
pub const guard_speed: f32 = 2.15;
pub const eye_y: f32 = 1.47;

pub const Wake = struct {
    elapsed: f32 = 0,
    rise: ?f32 = null,

    const fade_time: f32 = 1.25;
    pub const rise_time: f32 = 3.05;

    pub fn advance(wake: *Wake, dt: f32, pressed: bool) bool {
        wake.elapsed += dt;
        if (wake.rise) |*age| {
            age.* += dt;
            return age.* >= rise_time;
        }
        if (pressed) wake.rise = 0;
        return false;
    }

    pub fn darkness(wake: Wake) f32 {
        return 1 - calc.ease(wake.elapsed, 0, fade_time);
    }
};

const jog_speed = walk_speed - 0.25;

pub const knee_out: f32 = 0.015;
pub const ankle_out: f32 = 0.023;
const leg = Motion.leg_length;
const degrees = std.math.degreesToRadians;
pub const strafe_stance: f32 = 0.52;
pub const strafe_reach: f32 = leg * @sin(degrees(16.5));
pub const strafe_cycle: f32 = 2 * strafe_reach / strafe_stance;
pub const strafe_cross: f32 = degrees(12.0);
pub const strafe_behind: f32 = degrees(7.0);
pub const strafe_land: f32 = degrees(4.0);
pub const strafe_clear: f32 = 0.03 * leg;
const strafe_sink: f32 = 0.016 * leg;
const strafe_out = strafe_reach + knee_out + ankle_out;
const strafe_fore = leg * @sin(strafe_land);
pub const strafe_dip: f32 =@sqrt(leg * leg - (knee_out + ankle_out) * (knee_out + ankle_out)) - @sqrt((leg - strafe_sink) * (leg - strafe_sink) - strafe_out * strafe_out - strafe_fore * strafe_fore);

pub const StrafeFoot = struct { offset: f32, arc: f32, swing: bool, travel: f32 };

pub fn strafeFoot(phase: f32) StrafeFoot {
    const q = @mod(phase, 1);
    if (q < strafe_stance) return .{ .offset = strafe_reach * (1 - 2 * q / strafe_stance), .arc = 0, .swing = false, .travel = q / strafe_stance };
    const swing_length = 1 - strafe_stance;
    const w = calc.ramp(q, strafe_stance, 1);
    const w2 = w * w;
    const w3 = w2 * w;
    const launch = -2 * strafe_reach * swing_length / strafe_stance;
    const offset = -strafe_reach * (2 * w3 - 3 * w2 + 1) + launch * (w3 - 2 * w2 + w) + strafe_reach * (3 * w2 - 2 * w3);
    return .{ .offset = offset, .arc = calc.arch(w), .swing = true, .travel = w };
}

pub fn strafeFlex(foot: StrafeFoot, crossing: bool) f32 {
    if (!crossing) return -strafe_behind * foot.arc;
    if (!foot.swing) return strafe_land * (1 - 2 * foot.travel);
    return strafe_cross * foot.arc + strafe_land * (2 * foot.travel - 1);
}
pub const reaction_time: f32 = 0.32;

const Spring = struct {
    value: f32 = 0,
    speed: f32 = 0,

    fn step(s: *Spring, target: f32, stiffness: f32, dt: f32) void {
        const h = dt * 0.5;
        for (0..2) |_| {
            s.speed += (stiffness * (target - s.value) - 1.35 * @sqrt(stiffness) * s.speed) * h;
            s.value += h * s.speed;
        }
    }
};

fn sample(keys: [8]f32, phase: f32) f32 {
    const u = @mod(phase, 1) * keys.len;
    const index = @as(usize, @intFromFloat(u)) % keys.len;
    const a = keys[index];
    const b = keys[(index + 1) % keys.len];
    const incoming = a - keys[(index + keys.len - 1) % keys.len];
    const outgoing = keys[(index + 2) % keys.len] - b;
    const t = u - @floor(u);
    const translation = calc.ease(t, 0, 1);
    const tangent_a = if (incoming * (b - a) > 0) (incoming + b - a) * 0.5 else 0;
    const tangent_b = if (outgoing * (b - a) > 0) (outgoing + b - a) * 0.5 else 0;
    const angle = std.math.lerp(a, b, translation) + t * (1 - t) * ((1 - t) * tangent_a - t * tangent_b);
    return std.math.degreesToRadians(angle);
}

pub const Stride = struct { hip: f32, knee: f32, foot: f32 };

// One leg's sagittal angles at `phase` cycles into the gait, from a walk (`run` 0) to a sprint (1).
pub fn stride(phase: f32, run: f32) Stride {
    return .{
        .hip = std.math.lerp(sample(.{ 25, 13, 3, -5, -10, -3, 12, 22 }, phase), sample(.{ 42, 25, 8, -8, 5, 35, 60, 55 }, phase), run),
        .knee = std.math.lerp(sample(.{ 5, 18, 10, 4, 10, 38, 62, 30 }, phase), sample(.{ 26, 48, 40, 28, 62, 98, 80, 44 }, phase), run),
        .foot = std.math.lerp(sample(.{ -2, -6, 2, 9, 6, -14, -6, -1 }, phase), sample(.{ -3, 10, 22, 2, -18, -6, 0, -2 }, phase), run),
    };
}

pub const fold_rows = 2;
pub const fold_weights = [fold_rows]f32{ 0.35, 1 };
const fold_stiffness = [fold_rows]f32{ 175, 69 };
const fold_stiffness_falloff = [fold_rows]f32{ 0, 4 };
const fold_lengths = [fold_rows]f32{ 0.38, 0.80 };
pub const fold_columns = 4;
pub const Folds = [fold_rows][fold_columns]V;
const Node = struct { side: Spring = .{}, trail: Spring = .{} };
const lamp_side_rest: f32 = 0.12;
const lamp_fore_rest: f32 = 0.20;
pub const Reaction = enum { none, block };
pub const Motion = struct {
    nodes: [fold_rows][fold_columns]Node = @splat(@splat(.{})),
    speed: f32 = 0,
    guard: f32 = 0,
    reaction: Reaction = .none,
    reaction_age: f32 = 0,
    breath: f32 = 0,
    lamp_side: Spring = .{ .value = lamp_side_rest },
    lamp_fore: Spring = .{ .value = lamp_fore_rest },
    gait: f32 = 0,
    moving: f32 = 0,
    forward: f32 = 1,
    lateral: f32 = 0,
    look_up: f32 = 0,

    pub const thigh_length: f32 = 0.325;
    pub const shin_length: f32 = 0.320;
    pub const leg_length = thigh_length + shin_length;

    pub fn trackElevation(m: *Motion, elevation: f32, dt: f32) void {
        m.look_up = approach(m.look_up, @min(elevation, 0.64), 3.8 * dt, 3.8 * dt);
    }

    pub fn run(m: *const Motion) f32 {
        return calc.ramp(m.speed, jog_speed, sprint_speed) * @max(0, m.forward);
    }

    pub fn runLean(m: *const Motion) f32 {
        return 0.157 * m.run() * m.moving;
    }

    pub fn react(m: *Motion, reaction: Reaction) void {
        m.reaction = reaction;
        m.reaction_age = 0;
    }

    pub fn stepSway(m: *const Motion) f32 {
        return @sin(m.gait * std.math.tau) * m.moving * (1 - 0.8 * @abs(m.lateral));
    }

    pub fn armSwing(m: *const Motion) f32 {
        return @cos(m.gait * std.math.tau) * m.moving * m.forward;
    }

    pub fn breathLift(m: *const Motion) f32 {
        return 0.009 * m.breath * (1 - m.moving);
    }

    pub fn bob(m: *const Motion) f32 {
        const phase = 2 * std.math.tau * m.gait;
        const walk = -0.022 * @cos(phase);
        const bounce = 0.045 * (1 - @cos(phase - 0.4 * std.math.tau));
        const run_mix = m.run();
        return m.moving * (@abs(m.forward) * std.math.lerp(walk, bounce, run_mix) - 0.108 * run_mix - strafe_dip * @abs(m.lateral)) - 0.04 * m.guard;
    }

    pub fn step(m: *Motion, delta: V, face: V, old_face: V, walk: bool, guarding: bool, tumble: f32, clock: f32, dt: f32) void {
        if (m.reaction != .none) {
            m.reaction_age += dt;
            if (m.reaction_age >= reaction_time) m.reaction = .none;
        }
        m.breath = @sin(clock * 2.35);
        m.guard = std.math.lerp(m.guard, @as(f32, @floatFromInt(@intFromBool(guarding))), @min(1, dt * 21));
        const dx = calc.dotXZ(delta, calc.leftXZ(face));
        const dz = calc.dotXZ(delta, face);
        const distance = calc.lengthXZ(delta);
        const vx = std.math.clamp(dx / dt, -10, 10);
        const vz = std.math.clamp(dz / dt, -10, 10);
        const turn = std.math.clamp(calc.angleXZ(old_face, face) / dt, -16, 16);
        const stepping = walk and distance > dt * 0.05;
        const speed = if (stepping) distance / dt else 0;
        m.speed = approach(m.speed, speed, 80 * dt, 80 * dt);
        m.moving = approach(m.moving, if (stepping) 1 else 0, 10 * dt, 10 * dt);
        m.forward = approach(m.forward, if (stepping) dz / distance else 1, 22 * dt, 22 * dt);
        m.lateral = approach(m.lateral, if (stepping) dx / distance else 0, 22 * dt, 22 * dt);
        if (stepping) {
            const sagittal = 1.56 * std.math.clamp(0.55 + 0.45 * distance / (dt * guard_speed), 0.8, 2.0) * (1 - 0.15 * @max(0, -m.forward));
            m.gait = @mod(m.gait + distance / std.math.lerp(sagittal, strafe_cycle, @abs(m.lateral)), 1);
        }
        const step_sway = m.stepSway();
        m.lamp_side.step(std.math.clamp(lamp_side_rest - 0.045 * vx + 0.018 * turn + 0.28 * step_sway, -0.25, 0.64), 120, dt);
        m.lamp_fore.step(std.math.clamp(lamp_fore_rest - 0.025 * vz + 0.11 * step_sway + 0.67 * tumble, 0.04, 0.92), 96, dt);
        const sprint = m.run() * m.moving;
        const phase = m.gait * std.math.tau;
        const drag = @max(0, vz) * (0.092 - 0.033 * sprint);
        for (&m.nodes, 0..) |*strip, row| {
            const weight = fold_weights[row];
            const wave = phase - 1.3 * weight;
            const sway = if (sprint > 0) 0.145 * sprint * @sin(wave + 0.15 * weight) else 0;
            const pulse = if (sprint > 0) 0.07 * sprint * @sin(2 * phase - 2 * weight) else 0;
            for (strip, 0..) |*node, col| {
                const j: f32 = @floatFromInt(col);
                const parent = if (row == 0) Node{} else m.nodes[0][col];
                const sail = 0.012 * @sin(clock * 2.7 + j * 0.62) + 0.009 * @sin(clock * 4.2 - j * 0.48);
                const billow = if (sprint > 0) pulse + 0.25 * sprint * @sin(wave - 0.6 * j) else 0;
                const side = weight * (-vx * 0.050 + turn * 0.024 + sail + sway) + 0.55 * parent.side.value;
                const trail = weight * (drag + @abs(turn) * 0.009 + tumble * 0.34 + 0.026 + sail + billow) + 0.55 * parent.trail.value;
                const k = fold_stiffness[row] - j * fold_stiffness_falloff[row] + 34 * sprint * weight;
                node.side.step(std.math.clamp(side, -0.40, 0.40), k, dt);
                node.trail.step(std.math.clamp(trail, 0, 0.72), k, dt);
            }
        }
    }

    pub fn folds(m: *const Motion) Folds {
        var out: Folds = undefined;
        for (&out, m.nodes, fold_lengths) |*strip, nodes, length| {
            for (strip, nodes) |*p, node| {
                const roll = std.math.clamp(node.side.value / length, -0.72, 0.72);
                const pitch = std.math.clamp(node.trail.value / length, 0, 1.08);
                p.* = .{ .x = length * @sin(roll) * @cos(pitch), .y = length * (1 - @cos(pitch) * @cos(roll)), .z = -length * @sin(pitch) };
            }
        }
        return out;
    }
};

test "at a steady sprint the cape billows across the hem and settles after stopping" {
    const dt = @import("sim_time.zig").tick;
    const face = V.init(0, 0, 1);
    const stride_step = V.init(0, 0, sprint_speed * dt);
    const zero = V.init(0, 0, 0);
    const hem = fold_rows - 1;
    var motion = Motion{};
    var low = std.math.inf(f32);
    var high = -low;
    var left_high = false;
    var right_high = false;
    var clock: f32 = 0;
    for (0..240) |frame| {
        clock += dt;
        motion.step(stride_step, face, face, true, false, 0, clock, dt);
        if (frame < 60) continue;
        const folds = motion.folds();
        low = @min(low, folds[hem][1].y);
        high = @max(high, folds[hem][1].y);
        const tilt = folds[hem][0].y - folds[hem][fold_columns - 1].y;
        left_high = left_high or tilt > 0.06;
        right_high = right_high or tilt < -0.06;
    }
    try std.testing.expect(high - low > 0.12);
    try std.testing.expect(left_high and right_high);

    for (0..120) |_| {
        clock += dt;
        motion.step(zero, face, face, false, false, 0, clock, dt);
    }
    for (motion.folds()[hem]) |edge| try std.testing.expect(edge.y < 0.02);
}

test "a sidestep foot's sweep and hip flex never jump across the cycle" {
    const samples = 2000;
    const step = strafe_cycle / samples;
    for ([_]bool{ false, true }) |crossing| {
        var previous = strafeFoot(0);
        for (1..samples + 1) |i| {
            const foot = strafeFoot(@as(f32, @floatFromInt(i)) / samples);
            try std.testing.expect(@abs(foot.offset - previous.offset) < 2 * step);
            try std.testing.expect(@abs(strafeFlex(foot, crossing) - strafeFlex(previous, crossing)) < 0.005);
            previous = foot;
        }
    }
}
