const std = @import("std");
const V = @import("raylib").Vector3;
const calc = @import("calc.zig");
const approach = calc.approach;
pub const walk_speed: f32 = 4.0;
pub const sprint_speed: f32 = 6.6;
pub const guard_speed: f32 = 2.15;
pub const turn_rate: f32 = std.math.pi / 0.08;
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
pub const Sidestep = struct {
    cycle: f32,
    stance: f32,
    spring: f32,

    pub fn init(speed: f32) Sidestep {
        const cycle = @max(0.72 + 0.22 * speed, 0.40 * speed);
        const spring = calc.ease(speed, 0.6, walk_speed);
        return .{
            .cycle = cycle,
            .stance = @min(0.22, (0.23 + 0.03 * spring) / cycle),
            .spring = spring,
        };
    }

    pub fn rise(step: Sidestep, phase: f32) f32 {
        const flight = calc.arch(calc.ramp(phase, step.stance, 1 - step.stance));
        return flight * flight * (0.016 + 0.054 * step.spring);
    }

    fn bob(step: Sidestep, phase: f32) f32 {
        const load = 1 - calc.ease(@min(phase, 1 - phase), 0, step.stance);
        return step.rise(phase) - 0.065 - 0.035 * step.spring - 0.016 * load;
    }

    const Foot = struct { spread: f32, lift: f32 = 0, flex: f32 = 0, pitch: f32 = 0, turn: f32 = 0 };

    pub fn foot(step: Sidestep, phase: f32, leading: bool) Foot {
        const q = if (leading) 1 - phase else phase;
        const distance = q * step.cycle;
        const gather = 0.02;
        if (q <= step.stance) return .{ .spread = distance - gather };

        const push = step.stance * step.cycle;
        const travel = calc.ramp(q, step.stance, 1);
        const swing = travel - 0.48 * travel * (1 - travel);
        const arc = calc.arch(swing);
        const fold = arc * arc * (0.35 + 0.65 * step.spring);
        const spread = push * (1 - calc.ease(swing, 0, 1)) - gather + followThrough(distance - push) - followThrough(step.cycle - distance);
        return .{
            .spread = spread,
            .lift = step.rise(phase) + fold * 0.065,
            .flex = fold * (if (leading) @as(f32, 0.20) else -0.22),
            .pitch = fold * (if (leading) @as(f32, 0.16) else -0.29),
            .turn = fold * (if (leading) @as(f32, 0.27) else -0.10),
        };
    }

    fn followThrough(distance: f32) f32 {
        const remaining = 1 - calc.ramp(distance, 0, 0.12);
        return distance * remaining * remaining;
    }
};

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

pub fn forwardCycle(speed: f32) f32 {
    return 1.56 * std.math.clamp(0.55 + 0.45 * speed / guard_speed, 0.8, 2.0);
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

pub const fold_tuning = [_]struct { weight: f32, stiffness: f32, falloff: f32, length: f32 }{
    .{ .weight = 0.35, .stiffness = 175, .falloff = 0, .length = 0.38 },
    .{ .weight = 1, .stiffness = 69, .falloff = 4, .length = 0.80 },
};
pub const fold_rows = fold_tuning.len;
pub const fold_columns = 4;
pub const Folds = [fold_rows][fold_columns]V;
const Node = struct { side: Spring = .{}, trail: Spring = .{} };
const lamp_side_rest: f32 = 0.12;
const lamp_fore_rest: f32 = 0.20;
pub const Reaction = enum { none, block };
const Pivot = struct {
    yaw: [2]f32 = .{ 0, 0 },
    side: usize = 0,
    phase: f32 = 0,

    fn step(p: *Pivot, turn: f32, dt: f32) void {
        for (&p.yaw) |*yaw| yaw.* = std.math.clamp(yaw.* - turn, -0.86, 0.86);
        if (p.phase == 0) {
            if (@max(@abs(p.yaw[0]), @abs(p.yaw[1])) < 0.29) return;
            p.side = if (@abs(p.yaw[0]) > @abs(p.yaw[1])) 0 else 1;
        }
        const before = calc.ease(p.phase, 0, 1);
        p.phase = @min(1, p.phase + dt * 11);
        const u = calc.ease(p.phase, 0, 1);
        p.yaw[p.side] *= (1 - u) / @max(0.00001, 1 - before);
        if (p.phase == 1) p.phase = 0;
    }

    pub fn lift(p: Pivot, i: usize) f32 {
        return if (i == p.side) 0.064 * calc.arch(p.phase) else 0;
    }
};

pub const Motion = struct {
    pivot: Pivot = .{},
    nodes: [fold_rows][fold_columns]Node = @splat(@splat(.{})),
    speed: f32 = 0,
    // Body size beside the hero's. Speed is in body units, so a larger body breaks into a run at a lower one.
    size: f32 = 1,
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
        return calc.ramp(m.speed * @sqrt(m.size), jog_speed, sprint_speed) * @max(0, m.forward);
    }

    pub fn runLean(m: *const Motion) f32 {
        return 0.157 * m.run() * m.moving;
    }

    pub fn react(m: *Motion, reaction: Reaction) void {
        m.reaction = reaction;
        m.reaction_age = 0;
    }

    pub fn blockYield(m: *const Motion) f32 {
        if (m.reaction != .block) return 0;
        const t = m.reaction_age / reaction_time;
        return m.guard * (calc.window(t, 0, 0.23, 0.28, 0.82) - 0.11 * calc.window(t, 0.55, 0.8, 0.81, 1));
    }

    pub fn stepSway(m: *const Motion) f32 {
        return @sin(m.gait * std.math.tau) * m.moving * (1 - 0.8 * @abs(m.lateral));
    }

    pub fn armSwing(m: *const Motion) f32 {
        const phase = m.gait * std.math.tau;
        return (@cos(phase) * m.forward + 0.42 * @sin(phase) * m.lateral) * m.moving;
    }

    pub fn breathLift(m: *const Motion) f32 {
        return 0.009 * m.breath * (1 - m.moving);
    }

    pub fn footfall(m: *const Motion, before: f32) ?f32 {
        if (@abs(m.lateral) > @abs(m.forward)) {
            const leading = std.math.sign(m.lateral);
            if (m.gait < before) return -leading;
            const land = 1 - Sidestep.init(m.speed).stance;
            return if (before < land and m.gait >= land) leading else null;
        }
        if (m.gait < before) return 1;
        return if (before < 0.5 and m.gait >= 0.5) -1 else null;
    }

    pub fn bob(m: *const Motion) f32 {
        const phase = 2 * std.math.tau * m.gait;
        const walk = -0.022 * @cos(phase);
        const bounce = 0.045 * (1 - @cos(phase - 0.4 * std.math.tau));
        const run_mix = m.run();
        const side = Sidestep.init(m.speed).bob(m.gait);
        return m.moving * (@abs(m.forward) * std.math.lerp(walk, bounce, run_mix) - 0.108 * run_mix + side * @abs(m.lateral)) - 0.04 * m.guard;
    }

    // Distance covered by one full gait cycle.
    pub fn cycle(m: *const Motion, speed: f32) f32 {
        const sagittal = forwardCycle(speed) * (1 - 0.15 * @max(0, -m.forward));
        return std.math.lerp(sagittal, Sidestep.init(speed).cycle, @abs(m.lateral));
    }

    pub fn step(m: *Motion, delta: V, face: V, old_face: V, stance: struct { walking: bool = false, guarding: bool = false, pivot: bool = false }, tumble: f32, clock: f32, dt: f32) void {
        if (m.reaction != .none) {
            m.reaction_age += dt;
            if (m.reaction_age >= reaction_time) m.reaction = .none;
        }
        m.breath = @sin(clock * 2.35);
        m.guard = std.math.lerp(m.guard, @as(f32, @floatFromInt(@intFromBool(stance.guarding))), @min(1, dt * 21));
        const dx = calc.dotXZ(delta, calc.leftXZ(face));
        const dz = calc.dotXZ(delta, face);
        const distance = calc.lengthXZ(delta);
        const vx = std.math.clamp(dx / dt, -10, 10);
        const vz = std.math.clamp(dz / dt, -10, 10);
        const angle = calc.angleXZ(old_face, face);
        if (stance.pivot and !stance.walking) m.pivot.step(angle, dt) else m.pivot = .{};
        const turn = std.math.clamp(angle / dt, -16, 16);
        const stepping = stance.walking and distance > dt * 0.05;
        const speed = if (stepping) distance / dt else 0;
        if (stepping and m.moving == 0 and @abs(dx) > @abs(dz)) {
            m.gait = 0;
            m.forward = dz / distance;
            m.lateral = dx / distance;
        }
        m.speed = approach(m.speed, speed, 80 * dt, 80 * dt);
        m.moving = calc.fadeToward(m.moving, stepping, 10 * dt);
        if (stepping or m.moving == 0) {
            m.forward = approach(m.forward, if (stepping) dz / distance else 1, 22 * dt, 22 * dt);
            m.lateral = approach(m.lateral, if (stepping) dx / distance else 0, 22 * dt, 22 * dt);
        }
        if (stepping) {
            m.gait = @mod(m.gait + distance / m.cycle(speed), 1);
        }
        const step_sway = m.stepSway();
        m.lamp_side.step(std.math.clamp(lamp_side_rest - 0.045 * vx + 0.018 * turn + 0.28 * step_sway, -0.25, 0.64), 120, dt);
        m.lamp_fore.step(std.math.clamp(lamp_fore_rest - 0.025 * vz + 0.11 * step_sway + 0.67 * tumble, 0.04, 0.92), 96, dt);
        const sprint = m.run() * m.moving;
        const phase = m.gait * std.math.tau;
        const drag = @max(0, vz) * (0.092 - 0.033 * sprint);
        for (&m.nodes, fold_tuning, 0..) |*strip, tuning, row| {
            const weight = tuning.weight;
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
                const k = tuning.stiffness - j * tuning.falloff + 34 * sprint * weight;
                node.side.step(std.math.clamp(side, -0.40, 0.40), k, dt);
                node.trail.step(std.math.clamp(trail, 0, 0.72), k, dt);
            }
        }
    }

    pub fn folds(m: *const Motion) Folds {
        var out: Folds = undefined;
        for (&out, m.nodes, fold_tuning) |*strip, nodes, tuning| {
            const length = tuning.length;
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
        motion.step(stride_step, face, face, .{ .walking = true }, 0, clock, dt);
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
        motion.step(zero, face, face, .{}, 0, clock, dt);
    }
    for (motion.folds()[hem]) |edge| try std.testing.expect(edge.y < 0.02);
}

test "sidestep reaches with the lead foot before the trailing boot gathers" {
    const step = Sidestep.init(walk_speed);
    const reach = step.foot(0.33, true);
    const gather = step.foot(0.67, false);
    try std.testing.expect(reach.lift > step.foot(0.33, false).lift + 0.04);
    try std.testing.expect(gather.lift > step.foot(0.67, true).lift + 0.04);
    try std.testing.expect(reach.turn > 0.2 and reach.pitch > 0);
    try std.testing.expect(gather.pitch < -0.2);
}

test "sidestep feet meet the ground continuously at every pace" {
    const samples = 2000;
    for ([_]f32{ 0.5, guard_speed, walk_speed, sprint_speed }) |speed| {
        const step = Sidestep.init(speed);
        for ([_]bool{ false, true }) |leading| {
            var previous = step.foot(0, leading);
            for (1..samples + 1) |i| {
                const foot = step.foot(@as(f32, @floatFromInt(i)) / samples, leading);
                try std.testing.expect(@abs(foot.spread - previous.spread) < 1.1 * step.cycle / samples);
                try std.testing.expect(@abs(foot.lift - previous.lift) < 0.001);
                try std.testing.expect(@abs(foot.flex - previous.flex) < 0.001);
                try std.testing.expect(@abs(foot.pitch - previous.pitch) < 0.001);
                try std.testing.expect(@abs(foot.turn - previous.turn) < 0.001);
                previous = foot;
            }
        }
    }
}
