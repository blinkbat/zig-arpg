const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const gen = @import("generation.zig");
const melee = @import("melee.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");
const larva = @import("larva.zig");
const creature_figure = @import("creature_figure.zig");
const Map = creature_figure.Map;
const Figure = creature_figure.Figure;
const frameOf = creature_figure.frameOf;
const framed = creature_figure.framed;
const Slice = creature_figure.Slice;
const loft = creature_figure.loft;
const blob = creature_figure.blob;

const V = rl.Vector3;
const v = V.init;
const lerp = std.math.lerp;
const along = paper.along;
const cross = rl.math.vector3CrossProduct;
const normalize = rl.math.vector3Normalize;
const tau = std.math.tau;

pub const marks: paper.Marks = .{ .bar = 5.2, .lock = 2.7 };
pub const hole_radius: f32 = 1.5;
pub const column_height: f32 = 3.6;
pub const flash_tint: u24 = 0xd6ffe9;
pub const glow_out: f32 = 3.72;
pub const settle_time: f32 = glow_out + 2.28;

pub const Move = enum {
    snap,
    sweep,
    stab,
    flash,
    spit,
    brood,
    threads,
    rouse,
    jab,

    pub fn armed(move: Move) bool {
        return timings.get(move).weapon != null;
    }
};

pub const Timing = struct {
    // Tell fractions for strike, aim end, flare.
    fast: f32 = 1,
    aim: f32 = 0,
    commit: ?f32 = null,
    weapon: ?enum { claw, point } = null,
    // Maximum target angle from facing, in degrees.
    facing: f32 = 180,
    // Selected by range and facing.
    regular: bool = false,
    // Recovery interval with bonus damage to the soft or stuck tail.
    opening: ?struct { from: f32, until: f32, stuck: bool } = null,
};

fn clawTiming(move: Move) Timing {
    return .{ .fast = snap_start, .aim = snap_start, .commit = snap_start - 0.2, .weapon = .claw, .facing = 35, .regular = move == .snap };
}

pub const timings = std.EnumArray(Move, Timing).init(.{
    .snap = clawTiming(.snap),
    .sweep = .{ .fast = sweep_start, .aim = sweep_start, .commit = sweep_start - 0.16, .weapon = .claw, .facing = 60, .regular = true },
    .stab = .{ .fast = stab_start, .aim = stab_lock, .commit = stab_lock, .weapon = .point, .facing = 40, .regular = true, .opening = .{ .from = 0, .until = stab_free, .stuck = true } },
    .flash = .{ .opening = .{ .from = soft_start, .until = soft_end, .stuck = false } },
    .spit = .{ .fast = spit_start, .aim = 1, .facing = 50, .regular = true },
    .brood = .{},
    .threads = .{},
    .rouse = .{},
    .jab = clawTiming(.jab),
});

pub const snap_start: f32 = 0.76;
pub const sweep_start: f32 = 0.66;
pub const stab_start: f32 = 0.86;
pub const stab_lock: f32 = 0.67;
pub const stab_free: f32 = 0.72;
pub const spit_start: f32 = 0.86;
const flash_fall: f32 = 0.67;
const flash_down: f32 = 4.4;
const flash_rise: f32 = 0.59;
pub const flash_recover: f32 = flash_fall + flash_down + flash_rise;
pub const brood_delay: f32 = 1.3;
pub const soft_start: f32 = flash_fall / flash_recover;
pub const soft_end: f32 = (flash_fall + flash_down) / flash_recover;
pub const sweep_arc: f32 = 125.0 * std.math.pi / 180.0;
pub const sweep_reach: f32 = 6.9;

fn afterFlash(seconds: f32) f32 {
    return seconds / flash_recover;
}
pub const claw_reach: f32 = 3.1;
const snap_near: f32 = 1.9;
pub const stab_near: f32 = 2.2;
pub const stab_reach: f32 = 4.6;

pub fn fastFrom(move: Move) f32 {
    return timings.get(move).fast;
}

pub const Beat = union(enum) {
    rest,
    // Both phases use t from 0 to 1.
    windup: struct { move: Move, t: f32 },
    recover: struct { move: Move, t: f32 },
    reeling,
    stunned,
    slain: f32,
};

pub const Cue = struct {
    beat: Beat = .rest,
    // Resting tail side and striking claw side.
    tail: f32 = 1,
    claw: f32 = 1,
    // Snap or stab target in body space.
    mark: V = v(0, 0, 3.2),
    // Tail fall heading relative to forward.
    lay: f32 = 1.3,
    clock: f32 = 0,
    toil: f32 = 0,
};

const upper_arm: f32 = 2.1;
const claw_length: f32 = 2.65;
const claw_bend = 0.24 * claw_length;
const head_scale: f32 = 1.16;
const tail_root = v(0, -0.35, -0.85);
const tail_spacing: f32 = 0.30;
const bulbs = [_]struct { along: f32, radius: f32 }{ .{ .along = 0.44, .radius = 0.50 }, .{ .along = 1.16, .radius = 0.38 } };
const point_base: f32 = 1.48;
const lantern_length: f32 = 2.65;
const swollen: f32 = 0.62;

pub const Node = struct { pos: V, radius: f32, bulb: bool = false };
const spike_samples = [_]f32{ 0.15, 0.55, 0.92 };
const max_joints = 48;
const max_nodes = bulbs.len + spike_samples.len + max_joints - 1;
pub const max_node_contacts = bulbs.len + (max_nodes - bulbs.len + 1) / 2;
pub const Nodes = std.BoundedArray(Node, max_nodes);

pub const ArmCurve = struct {
    shoulder: V,
    bones: paper.TwoBone,
    away: V,
    bend: V,

    pub fn claw(a: ArmCurve, t: f32) V {
        return quadratic(a.bones.middle, a.bend, a.bones.end, t);
    }

    // Shoulder at -1, elbow at 0, claw tip at 1.
    pub fn reachAlong(a: ArmCurve, t: f32) V {
        if (t >= 0) return a.claw(t);
        return a.bones.middle.lerp(a.shoulder, -t);
    }
};

pub const Rig = struct {
    thorax: V = v(0, 2.55, 0.05),
    head: V = v(0, 3.22, 0.42),
    pitch: f32 = 0.16,
    twist: f32 = 0,
    roll: f32 = 0,
    claws: [2]V = .{ v(-0.85, 2.0, 1.85), v(0.85, 2.0, 1.85) },
    elbows: [2]V = .{ v(-1, 0.55, -0.15), v(1, 0.55, -0.15) },
    tail: [3]V = undefined,
    aim: V = undefined,
    swell: f32 = 0,
    glow: f32 = 0.45,
    eyes: f32 = 1,
    lids: f32 = 0,
    lid_bias: f32 = 0,
    flex: f32 = 0,
    flare: f32 = 0,
    // Bends of the left and right antenna: outward, tip forward, whole stalk forward.
    feelers: [2]V = @splat(v(0, 0, 0)),
    breath: f32 = 0,
    brace: f32 = 0,
    slack: f32 = 0,
    droop: f32 = 0,
    // Goo filling the mouth.
    throat: f32 = 0,
    gulp: f32 = 0,
    drip: f32 = 0,
    // Brightness in left claw, right claw, tail tip order.
    edges: V = v(0, 0, 0),

    pub fn mix(a: Rig, b: Rig, t: f32) Rig {
        if (t <= 0) return a;
        if (t >= 1) return b;
        var out: Rig = undefined;
        inline for (@typeInfo(Rig).@"struct".fields) |field| {
            const x = @field(a, field.name);
            const y = @field(b, field.name);
            @field(out, field.name) = switch (field.type) {
                f32 => lerp(x, y, t),
                V => x.lerp(y, t),
                else => joints: {
                    var points: field.type = undefined;
                    for (&points, x, y) |*joint, from, to| joint.* = from.lerp(to, t);
                    break :joints points;
                },
            };
        }
        return out;
    }

    pub fn aimed(r: Rig) V {
        return normalize(r.aim);
    }

    pub fn bulb(r: Rig, i: usize) V {
        return along(r.tail[2], r.aimed(), bulbs[i].along * (1 + 0.45 * r.swell));
    }

    pub fn bulbRadius(r: Rig, i: usize) f32 {
        return bulbs[i].radius * (1 + swollen * r.swell);
    }

    fn bulbNode(r: Rig, i: usize) Node {
        return .{ .pos = r.bulb(i), .radius = r.bulbRadius(i), .bulb = true };
    }

    pub fn lantern(r: Rig) V {
        return r.bulb(0).lerp(r.bulb(1), 0.5);
    }

    pub fn point(r: Rig) [2]V {
        const push = 0.72 * r.swell;
        return .{ along(r.tail[2], r.aimed(), point_base + push), along(r.tail[2], r.aimed(), lantern_length + push) };
    }

    // Fixed-length segments that don't fit the curve stay in the burrow.
    fn tailJoints(r: Rig) std.BoundedArray(V, max_joints) {
        const samples = 48;
        var points: [samples + 1]V = undefined;
        var lengths: [samples + 1]f32 = undefined;
        lengths[0] = 0;
        for (&points, 0..) |*at, i| {
            const t = @as(f32, @floatFromInt(i)) / samples;
            const u = 1 - t;
            at.* = tail_root.scale(u * u * u).add(r.tail[0].scale(3 * u * u * t)).add(r.tail[1].scale(3 * u * t * t)).add(r.tail[2].scale(t * t * t));
            if (i > 0) lengths[i] = lengths[i - 1] + rl.math.vector3Distance(points[i - 1], at.*);
        }
        var joints = std.BoundedArray(V, max_joints){};
        var left = lengths[samples];
        var i: usize = samples;
        while (left >= 0 and joints.len < joints.capacity()) : (left -= tail_spacing) {
            while (i > 1 and lengths[i - 1] > left) i -= 1;
            joints.appendAssumeCapacity(points[i - 1].lerp(points[i], calc.ramp(left, lengths[i - 1], lengths[i])));
        }
        return joints;
    }

    pub fn contactReach(r: *const Rig) f32 {
        // The control hull bounds the tail but excludes the spike.
        var reach = @max(3, calc.lengthXZ(r.head) + 2, calc.lengthXZ(r.tail[2]) + lantern_length + 1);
        for (r.tail[0..2]) |point_at| reach = @max(reach, calc.lengthXZ(point_at) + 1);
        for (0..r.claws.len) |i| {
            const bones = r.armBones(i, r.shoulderAt(i));
            const span = @max(calc.lengthXZ(bones.middle), calc.lengthXZ(bones.end));
            reach = @max(reach, span + claw_bend + 0.3);
        }
        return reach;
    }

    pub fn nodes(r: Rig) Nodes {
        var out = Nodes{};
        for (0..bulbs.len) |i| out.appendAssumeCapacity(r.bulbNode(i));
        const spike = r.point();
        for (spike_samples) |t| out.appendAssumeCapacity(.{ .pos = spike[0].lerp(spike[1], t), .radius = lerp(0.17, 0.09, t) });
        const joints = r.tailJoints();
        for (joints.constSlice()[1..], 1..) |pos, i| out.appendAssumeCapacity(.{ .pos = pos, .radius = tailRadius(i) });
        return out;
    }

    fn twisted(r: Rig, at: V) V {
        return calc.Rotation.of(r.twist).yaw(at);
    }

    fn armBones(r: Rig, i: usize, shoulder: V) paper.TwoBone {
        return paper.twoBone(shoulder, r.claws[i], upper_arm, claw_length, r.elbows[i]);
    }

    fn shoulderAt(r: Rig, i: usize) V {
        return r.twisted(r.thorax.add(v(@as(f32, if (i == 0) -0.82 else 0.82), 0.2, 0.28)));
    }

    pub fn armCurve(r: Rig, i: usize) ArmCurve {
        const shoulder = r.shoulderAt(i);
        const bones = r.armBones(i, shoulder);
        const line = bones.end.subtract(bones.middle);
        const out = paper.orthogonal(r.elbows[i], normalize(line));
        const bend = bones.middle.lerp(bones.end, 0.45).add(out.scale(claw_bend));
        return .{ .shoulder = shoulder, .bones = bones, .away = out, .bend = bend };
    }

    pub fn claw(r: Rig, i: usize, t: f32) V {
        return r.armCurve(i).claw(t);
    }

    pub fn headFrame(r: Rig) paper.Frame {
        const level = r.twisted(v(head_scale, 0, 0));
        const upright = r.twisted(v(0, @cos(r.pitch), @sin(r.pitch)).scale(head_scale));
        const c = @cos(r.roll);
        const s = @sin(r.roll);
        return .{
            .origin = r.twisted(r.head),
            .x = level.scale(c).add(upright.scale(s)),
            .y = upright.scale(c).subtract(level.scale(s)),
            .z = r.twisted(v(0, -@sin(r.pitch), @cos(r.pitch)).scale(head_scale)),
        };
    }

    fn lid(r: Rig, side: f32) f32 {
        return std.math.clamp(r.lids - side * r.lid_bias, 0, 1);
    }
};

const mouth_at = v(0.02, -0.26, 0.74);
pub const acid_tone: u24 = 0xb5aa1c;

fn tailRadius(i: usize) f32 {
    return 0.25 + 0.35 * calc.ease(@floatFromInt(i), 0, 24);
}

fn heading(angle: f32, reach: f32, height: f32) V {
    const d = calc.heading(angle, 0);
    return v(d.x * reach, height, d.z * reach);
}

pub fn sideIndex(side: f32) usize {
    return if (side < 0) 0 else 1;
}

pub fn turnOf(face: V, rooted: V) f32 {
    return calc.wrapAngle(calc.yawOf(face) - calc.yawOf(rooted));
}

pub const toil_period: f32 = 9;
pub const toil_peak: f32 = 1.5;

fn toil(clock: f32) struct { pull: f32, sag: f32 } {
    const t = @mod(clock, toil_period);
    return .{
        .pull = calc.window(t, 0.2, toil_peak, 2.1, 2.5),
        .sag = calc.window(t, 2.2, 3.1, 5.0, 7.2),
    };
}

fn idleTail(r: *Rig, cue: Cue, quiet: f32) void {
    const s = cue.tail;
    const t = @mod(cue.clock, toil_period);
    const gather = calc.window(t, 5.1, 6.12, 6.35, 7.74);
    const lift = calc.window(t, 5.44, 6.54, 6.83, 8.03);
    const curl = calc.window(t, 5.83, 6.96, 7.07, 8.23);
    const settle = calc.window(t, 7.72, 8.18, 8.24, 8.92);
    const phase = 1.41 * cue.clock + 0.44 * @sin(0.63 * cue.clock);
    const drift = @sin(phase - 0.63);
    r.tail[0] = r.tail[0].add(v(-0.24 * s * gather, 0.42 * gather, -0.2 * @sin(phase)).scale(quiet));
    r.tail[1] = r.tail[1].add(v(s * (0.34 * @sin(phase) + 0.33 * gather), 0.7 * gather, 0.36 * drift).scale(quiet));
    r.tail[2] = r.tail[2].add(v(s * (0.31 + 0.3 * drift + 0.29 * lift), 0.85 * lift, 0.32 * @sin(phase - 1.17) + 0.35 * curl).scale(quiet));
    r.aim = r.aim.add(v(s * (0.16 * @sin(phase - 1.58) - 0.47 * curl + 0.2 * settle), 0.16 * curl, 0.1 * drift + 0.23 * curl).scale(quiet));
}

pub fn rest(cue: Cue) Rig {
    var r = poised(cue);
    const quiet: f32 = switch (cue.beat) {
        .rest => 1,
        .recover => |w| calc.ease(w.t, 0.56, 1),
        .windup, .reeling, .stunned, .slain => 0,
    };
    if (quiet > 0) idleTail(&r, cue, quiet);
    const t = @mod(cue.clock, toil_period);
    const left = calc.window(t, 5.38, 5.57, 5.69, 6.12);
    const right = calc.window(t, 5.49, 5.64, 5.71, 5.98);
    r.lids = quiet * 0.5 * (left + right);
    r.lid_bias = quiet * 0.5 * (left - right);
    if (cue.toil == 0) return r;
    const effort = toil(cue.clock);
    const pull = cue.toil * effort.pull;
    const sag = cue.toil * effort.sag;
    const shake = 0.057 * pull * @sin(cue.clock * 32);
    r.thorax = r.thorax.add(v(shake, 0.34 * pull - 0.42 * sag, 0.30 * pull + 0.1 * sag));
    r.head = r.head.add(v(1.6 * shake, 0.62 * pull - 0.95 * sag, 0.16 * pull + 0.22 * sag));
    r.pitch += 0.55 * sag - 0.28 * pull;
    r.roll *= 1 - 0.5 * pull;
    const buckle = cue.toil * calc.window(t, 1.95, 2.31, 2.4, 3.22);
    r.elbows[sideIndex(-cue.tail)].y -= 0.74 * buckle;
    r.thorax.x -= 0.22 * cue.tail * buckle;
    r.roll += 0.15 * cue.tail * buckle;
    r.flex = cue.toil * (0.48 * calc.window(t, 2.32, 2.75, 2.91, 3.5) - 0.18 * calc.window(t, 3.12, 3.51, 3.56, 4.15));
    for (r.tail[1..], [_]f32{ 0.8, 1.15 }, [_]f32{ 0.12, 0.29 }) |*at, share, lag| {
        const trailing = toil(cue.clock - lag);
        at.* = at.add(v(shake, share * cue.toil * (0.35 * trailing.pull - 0.85 * trailing.sag), 0));
    }
    r.aim.z += 0.35 * cue.toil * toil(cue.clock - 0.29).sag;
    r.lids += quiet * 0.38 * sag * (1 - r.lids);
    r.lid_bias += quiet * 0.12 * sag * (1 - left);
    r.brace = @max(r.brace, 0.7 * pull);
    r.eyes *= 1 + 0.25 * pull - 0.6 * sag;
    r.glow *= 1 + 0.5 * pull - 0.72 * sag;
    return r;
}

fn shudder(t: f32) f32 {
    return calc.window(t, 0, 0.09, 0.09, 0.72) * @sin(33 * t);
}

const flick_life: f32 = 0.52;
const flick_gap: f32 = 0.18;
const whip_lag: f32 = 0.06;

fn flick(t: f32) f32 {
    return calc.window(t, 0, 0.06, 0.08, 0.27) - 0.34 * calc.window(t, 0.19, 0.31, 0.33, flick_life);
}

fn feeling(clock: f32, side: f32) V {
    const i = sideIndex(side);
    const period = ([_]f32{ 1.55, 2.05 })[i];
    const luck = @mod(@floor(clock / period) * calc.golden_angle / std.math.tau + 0.37 * calc.number(i), 1);
    const t = @mod(clock, period) - luck * (period - flick_gap - whip_lag - flick_life);
    const twice: f32 = if (luck > 0.42) 1 else 0;
    const snap = flick(t) + 0.8 * twice * flick(t - flick_gap);
    const whip = flick(t - whip_lag) + 0.8 * twice * flick(t - flick_gap - whip_lag);
    const outward: f32 = if (@mod(luck * 5, 1) > 0.5) 0.5 else -0.32;
    const grope = 1.3 * clock + 0.6 * @sin(0.47 * clock) + 2.4 * calc.number(i);
    return v(0.17 * @sin(grope) + outward * snap, 0.38 * whip, 0.24 * @sin(0.71 * grope + 1.1) + 0.52 * snap);
}

fn poised(cue: Cue) Rig {
    const t = cue.clock;
    const phase = 1.85 * t + 0.32 * @sin(0.94 * t);
    const breath = @sin(phase) + 0.22 * @sin(2 * phase);
    const follow = @sin(phase - 0.42);
    const sway = @sin(t * 0.8);
    const ripple = @mod(t + 0.24 * @sin(t * 0.72), 5.8) - 3.8;
    const chest = shudder(ripple);
    const chin = shudder(ripple - 0.075);
    const tip = shudder(ripple - 0.19);
    const s = cue.tail;
    var r = Rig{
        .thorax = v(-0.25 * s + 0.085 * chest, 2.2 + 0.16 * breath, 0.85 + 0.08 * breath),
        .head = v((-1.15 + 0.11 * sway) * s + 0.11 * chin, 2.95 + 0.19 * follow, 2.35 + 0.11 * breath),
        .pitch = -0.34 - 0.085 * follow + 0.045 * chin,
        .twist = -0.10 * s + 0.035 * chest,
        .roll = 0.26 * s + 0.055 * sway + 0.09 * chin,
        .breath = breath,
        .flare = 0.17 * follow + 0.32 * chin,
        .feelers = .{ feeling(t, -1), feeling(t, 1) },
    };
    const braced = sideIndex(-s);
    const free = sideIndex(s);
    r.claws[braced] = v(-2.75 * s, 0.06, 1.55);
    r.elbows[braced] = v(-1 * s, 0.9, -0.5);
    r.claws[free] = v(1.15 * s, 1.0 + 0.15 * follow + 0.11 * chin, 3.0 + 0.08 * follow);
    r.elbows[free] = v(1 * s, 0.5, -0.2);
    r.tail = .{
        v(0.7 * s, 3.4, -2.3),
        v((4.4 + 0.12 * sway) * s + 0.16 * chin, 4.7 + 0.25 * follow, -1.5),
        v((3.15 + 0.18 * sway) * s + 0.16 * tip, 3.4 + 0.18 * @sin(phase - 0.88), 0.2 + 0.12 * follow),
    };
    r.aim = v(-0.10 * s, -0.86, 0.46 + 0.05 * sway);
    r.glow = 0.45 + 0.05 * @sin(cue.clock * 2.1);
    return r;
}

fn drawnClaw(cue: Cue) Rig {
    var r = rest(cue);
    const s = cue.claw;
    const i = sideIndex(s);
    r.claws[i] = v(2.0 * s, 3.5, 2.5);
    r.elbows[i] = v(1 * s, 0.75, -0.5);
    r.thorax = v(-0.2 * s, 2.35, 0.45);
    r.head = v(-0.75 * s, 2.95, 1.5);
    r.twist = 0.22 * s;
    r.feelers[i] = v(0.25, -0.35, -0.75);
    r.feelers[1 - i] = v(-0.2, 0.3, 0.6);
    return r;
}

fn snapped(cue: Cue) Rig {
    var r = rest(cue);
    const s = cue.claw;
    const i = sideIndex(s);
    const target = Stab.of(cue);
    r.claws[i] = target.ahead.scale(std.math.clamp(target.distance, snap_near, claw_reach)).add(v(0, 0.75, 0));
    r.elbows[i] = v(1 * s, 0.35, 0);
    r.thorax = v(0, 2.2, 0.5);
    r.head = v(0, 2.8, 1.0);
    r.pitch = 0.42;
    r.twist = -0.42 * s;
    r.feelers = @splat(v(0.15, -0.5, -0.65));
    return r;
}

fn sweeping(cue: Cue, turn: f32) Rig {
    var r = rest(cue);
    const s = cue.claw;
    const i = sideIndex(s);
    const angle = turn * sweep_arc * s;
    r.claws[i] = heading(angle, sweep_reach, 0.62);
    r.elbows[i] = heading(angle + 0.5 * std.math.pi * s, 1, 0.1);
    r.twist = 0.78 * angle;
    const lean = 1 - calc.ease(@abs(turn), 0.12, 0.95);
    r.thorax = v(0, 1.7 - 0.4 * lean, 1.1 + lean);
    r.head = v(0, 2.35, 1.48 + 0.6 * lean);
    r.pitch = 0.3;
    r.brace = 1;
    for (&r.feelers, eye_sides) |*at, side| at.* = v(0.6 * s * side, -0.4, -0.35);
    return r;
}

fn cocked(cue: Cue) Rig {
    var r = sweeping(cue, 1);
    const i = sideIndex(cue.claw);
    r.claws[i] = heading(0.59 * sweep_arc * cue.claw, 4.85, 3.55);
    r.elbows[i] = v(0.5 * cue.claw, 1, -0.4);
    r.twist *= 0.42;
    r.head = v(-0.55 * cue.claw, 2.7, 0.95);
    r.roll = -0.2 * cue.claw;
    for (&r.feelers, eye_sides) |*at, side| at.* = v(-0.5 * cue.claw * side, 0.3, 0.35);
    return r;
}

const Stab = struct {
    ahead: V,
    distance: f32,

    fn of(cue: Cue) Stab {
        return .{ .ahead = calc.directionOrFacing(v(cue.mark.x, 0, cue.mark.z), v(0, 0, 1)), .distance = calc.lengthXZ(cue.mark) };
    }

    fn aim(s: Stab) V {
        const tilt = lerp(0.12, 0.68, calc.ramp(s.distance, stab_near, stab_reach));
        return s.ahead.scale(@sin(tilt)).add(v(0, -@cos(tilt), 0));
    }
};

fn overhead(cue: Cue) Rig {
    var r = rest(cue);
    const stab = Stab.of(cue);
    const down = stuck(cue);
    r.tail[2] = along(down.tail[2], stab.ahead, -0.9).add(v(0, 5.1, 0));
    r.tail[1] = r.tail[2].add(v(0.9 * cue.tail, 1.3, 0)).subtract(stab.ahead.scale(1.9));
    r.tail[0] = v(0.8 * cue.tail, 4.0, -2.8);
    r.aim = stab.aim();
    r.head = v(-0.3 * cue.tail, 3.0, 0.25);
    r.pitch = 0.05;
    r.thorax.z = -0.15;
    r.feelers = @splat(v(-0.15, 0.55, 0.45));
    r.glow = 0.62;
    r.brace = 0.5;
    return r;
}

fn stuck(cue: Cue) Rig {
    var r = rest(cue);
    const stab = Stab.of(cue);
    const aim = stab.aim();
    const tip = v(cue.mark.x, cue.mark.y - 0.16, cue.mark.z);
    r.tail[2] = along(tip, aim, -lantern_length);
    r.tail[1] = along(r.tail[2], aim, -2.3).add(v(0.7 * cue.tail, 0.9, 0));
    r.tail[0] = v(0.9 * cue.tail, 4.6, -2.3);
    r.aim = aim;
    r.head = v(-0.35 * cue.tail, 2.8, 0.45);
    r.pitch = 0.34;
    r.thorax.y -= 0.2;
    r.feelers = @splat(v(0.3, -0.45, -0.55));
    r.glow = 0.5;
    r.brace = 0.5;
    return r;
}

fn swelling(cue: Cue, t: f32) Rig {
    const swell = calc.ease(t, 0.22, 1);
    const tremble = (0.25 + 0.75 * swell) * 0.105;
    var r = Rig.mix(rest(cue), scrunched(cue), calc.ease(t, 0, 0.36));
    const shiver = v(tremble * @sin(cue.clock * 43), 0.6 * tremble * @sin(cue.clock * 51), 0);
    r.thorax = r.thorax.add(shiver.scale(0.7));
    r.head = r.head.add(shiver);
    for (&r.claws) |*at| at.* = at.add(shiver);
    r.tail = .{
        v(0, 4.2, -2.9),
        v(0, 7.4, -2.3),
        v(tremble * @sin(cue.clock * 47), 5.7 + tremble * @sin(cue.clock * 39), -0.95),
    };
    r.aim = v(0, -0.22, 1);
    for (&r.feelers, eye_sides) |*at, side| at.* = at.add(v(tremble * @sin(cue.clock * 41 + side), 2 * tremble * @sin(cue.clock * 49 + side), 0));
    r.swell = swell;
    r.glow = 0.45 + 0.55 * swell;
    return r;
}

pub fn softBulbs(lay: f32) [bulbs.len]Node {
    const r = softened(.{ .lay = lay, .tail = if (lay < 0) -1 else 1 });
    var out: [bulbs.len]Node = undefined;
    for (&out, 0..) |*node, i| node.* = r.bulbNode(i);
    return out;
}

fn scrunched(cue: Cue) Rig {
    var r = rest(cue);
    r.thorax = v(0, 1.72, 0.25);
    r.head = v(0, 1.86, 1.34);
    r.pitch = 0.42;
    r.twist = 0;
    r.roll = 0;
    r.claws = .{ v(0.30, 0.95, 2.35), v(-0.30, 0.80, 2.25) };
    r.elbows = .{ v(-1, 0.35, -0.1), v(1, 0.35, -0.1) };
    r.lids = 1;
    r.lid_bias = 0;
    r.flare = -0.7;
    r.feelers = @splat(v(-0.2, -0.4, -0.85));
    r.brace = -0.8;
    return r;
}

fn softened(cue: Cue) Rig {
    var r = rest(cue);
    const a = cue.lay;
    r.tail = .{ heading(a + 0.75 * cue.tail, 1.5, 2.9), heading(a + 0.2 * cue.tail, 2.2, 2.2), heading(a, 2.55, bulbs[0].radius - 0.05) };
    r.aim = v(0.72 * @sin(a), -0.03, 0.72 * @cos(a) + 0.5);
    r.thorax = v(0, 2.2, 0.2);
    r.head = v(0, 2.75, 0.75);
    r.pitch = 0.6 + 0.04 * @sin(cue.clock * 2.4);
    r.claws = .{ v(-1.15, 1.45, 1.75), v(1.15, 1.45, 1.75) };
    r.glow = 0.2 + 0.04 * @sin(cue.clock * 3.1);
    r.eyes = 0.35;
    r.lids = 0.56;
    r.lid_bias = 0.14;
    r.slack = 1;
    r.flare = -0.5;
    for (&r.feelers) |*at| at.* = at.scale(0.45).add(v(0.3, 0.3, 0.4));
    return r;
}

fn gulping(cue: Cue, t: f32) Rig {
    var r = rest(cue);
    const s = cue.tail;
    const swallow = 0.07 * @sin(cue.clock * 19) * calc.ease(t, 0.1, 0.6);
    r.thorax = v(-0.1 * s, 2.25 + swallow, 0.25);
    r.head = v(-0.15 * s, 2.80 - 0.5 * swallow, 0.95);
    r.pitch = -0.50;
    r.roll = 0.1 * s;
    r.twist = 0;
    r.claws = .{ v(-1.9, 1.5, 1.35), v(1.9, 1.5, 1.35) };
    r.elbows = .{ v(-1, 0.8, -0.4), v(1, 0.8, -0.4) };
    r.flare = 0.5;
    r.brace = 0.6;
    r.gulp = calc.window(t, 0.08, 0.28, 0.55, 0.79);
    r.throat = calc.ease(t, 0.20, 0.8);
    r.eyes = 1 + 0.3 * r.throat;
    r.feelers = @splat(v(0.2, 4 * swallow - 0.2, -0.6));
    return r;
}

fn spat(cue: Cue) Rig {
    var r = rest(cue);
    r.thorax = v(0, 2.05, 0.95);
    r.head = v(0, 2.35, 2.35);
    r.pitch = 0.30;
    r.roll = 0;
    r.twist = 0;
    r.claws = .{ v(-2.2, 0.9, 0.9), v(2.2, 0.9, 0.9) };
    r.elbows = .{ v(-1, 0.9, -0.5), v(1, 0.9, -0.5) };
    r.brace = 0.6;
    r.throat = 0.68;
    r.feelers = @splat(v(-0.1, 0.6, 0.45));
    return r;
}

fn recoil(cue: Cue, t: f32) Rig {
    var r = Rig.mix(spat(cue), rest(cue), calc.ease(t, 0.24, 1));
    const kick = calc.window(t, 0.03, 0.16, 0.18, 0.52);
    r.head = r.head.add(v(0, 0.24 * kick, -0.49 * kick));
    r.pitch -= 0.32 * kick;
    for (&r.feelers) |*at| at.* = at.add(v(0, -0.5, -0.8).scale(kick));
    r.thorax.z -= 0.23 * calc.window(t, 0.05, 0.23, 0.26, 0.56);
    r.flex = 0.32 * calc.window(t, 0.08, 0.25, 0.27, 0.61);
    r.throat *= 1 - calc.ease(t, 0, 0.095);
    r.drip = calc.window(t, 0, 0.23, 0.36, 0.78);
    return r;
}

const heaves = 3;

fn birthing(cue: Cue, t: f32) Rig {
    var r = rest(cue);
    const push = calc.arch(@mod(t * heaves, 1));
    r.thorax = v(0, 1.65 + 0.30 * push, 0.30);
    r.head = v(0, 1.95 + 0.22 * push, 1.25);
    r.pitch = 0.85;
    r.roll = 0;
    r.twist = 0.06 * @sin(cue.clock * 23) * push;
    r.claws = .{ v(-2.5, 0.06, 1.0), v(2.5, 0.06, 1.0) };
    r.elbows = .{ v(-1, 1.2, -0.3), v(1, 1.2, -0.3) };
    r.tail[1].y += 0.3 * push;
    r.glow = 0.35 + 0.6 * push;
    r.flare = -0.5;
    for (&r.feelers, eye_sides) |*at, side| at.* = v(0.5 * push, 0.18 * @sin(cue.clock * 29 + side), 0.3 - 0.65 * push);
    r.lids = 0.5;
    r.brace = 0.9;
    return r;
}

fn beckoning(cue: Cue, t: f32) Rig {
    var r = rest(cue);
    const s = cue.tail;
    const quiver = 0.05 * @sin(cue.clock * 37) * calc.ease(t, 0.2, 1);
    r.thorax = v(0, 2.6, 0.1);
    r.head = v(quiver, 3.35, 0.45);
    r.pitch = -0.95;
    r.roll = 0;
    r.twist = 0;
    r.claws = .{ v(-2.3 + quiver, 4.3, 1.6), v(2.3 - quiver, 4.3, 1.6) };
    r.elbows = .{ v(-1, 0.2, -0.1), v(1, 0.2, -0.1) };
    r.tail[2] = r.tail[2].add(v(0.3 * s, 0.9, -0.3));
    r.flare = 1;
    for (&r.feelers, eye_sides) |*at, side| {
        const wave = 6.5 * cue.clock + 1.3 * side;
        at.* = v(0.38 * @sin(wave), 0.34 * @sin(wave - 0.9), 0.38 * @cos(wave));
    }
    r.eyes = 1.5;
    r.glow = 0.55 + 0.25 * @sin(cue.clock * 9);
    return r;
}

fn heaving(cue: Cue, t: f32) Rig {
    var r = Rig.mix(scrunched(cue), rest(cue), calc.ease(t, 0.26, 0.44));
    const strain = calc.ease(t, 0.26, 0.44);
    const wrench = strain * @sin(cue.clock * 13);
    const shiver = 0.06 * strain * @sin(cue.clock * 47);
    r.thorax = r.thorax.lerp(v(0.22 * wrench, 2.85, 0.75), strain);
    r.head = r.head.lerp(v(0.34 * wrench + shiver, 3.5, 1.1), strain);
    r.pitch = lerp(0.42, -0.7, strain);
    r.twist = 0.16 * wrench;
    r.claws = .{ v(-2.6, 0.06, 1.5), v(2.6, 0.06, 1.5) };
    r.elbows = .{ v(-1, 1.4, -0.3), v(1, 1.4, -0.3) };
    r.tail[1].y += 0.5 * strain;
    r.tail[2] = r.tail[2].add(v(shiver, 0.7 * strain, 0));
    r.lids = 1 - strain;
    r.flare = strain;
    for (&r.feelers, eye_sides) |*at, side| {
        const thrash = 13 * cue.clock + 1.7 * side;
        at.* = at.lerp(v(0.45 * @sin(thrash), 0.4 * @sin(thrash - 0.8), 0.35 * @cos(thrash) - 0.2), strain);
    }
    r.brace = 1;
    r.eyes = 1 + 0.8 * strain;
    r.glow = 0.45 + 0.55 * strain;
    return r;
}

fn reeling(cue: Cue) Rig {
    var r = rest(cue);
    r.thorax = v(0, 2.6, -0.3);
    r.head = v(0, 3.2, -0.05);
    r.pitch = -0.28;
    r.feelers = @splat(v(0.35, -0.6, -0.8));
    r.claws = .{ v(-2.5, 3.5, 0.4), v(2.5, 3.5, 0.4) };
    r.brace = 1;
    return r;
}

fn stunned(cue: Cue) Rig {
    var r = rest(cue);
    const roll = @sin(cue.clock * 3.2);
    r.tail = .{ v(0.9 * cue.tail, 2.9, -2.2), v(3.3 * cue.tail, 3.1, -1.2), v((2.75 + 0.1 * roll) * cue.tail, 1.8, 0.3) };
    r.aim = v(0.5 * cue.tail, -0.5, 0.62);
    r.glow = 0.3 + 0.08 * roll;
    r.thorax = v(0.12 * roll, 2.1, 0.3);
    r.head = v(0.24 * roll, 2.55, 0.95);
    r.pitch = 0.75;
    r.twist = 0.12 * roll;
    r.claws = .{ v(-1.3, 1.1, 1.7), v(1.3, 1.1, 1.7) };
    r.eyes = 0.5;
    r.slack = 0.7;
    r.flare = -0.4;
    for (&r.feelers, eye_sides) |*at, side| at.* = v(0.3 + 0.25 * side * roll, 0.4, 0.35 + 0.15 * @sin(cue.clock * 3.2 - 0.8));
    return r;
}

fn heartbeat(age: f32) f32 {
    return 0.72 * calc.window(age, 0.04, 0.24, 0.26, 0.64) +
        0.53 * calc.window(age, 0.72, 0.93, 0.96, 1.42) +
        0.34 * calc.window(age, 1.63, 1.91, 1.94, 2.42) +
        0.19 * calc.window(age, 2.99, 3.27, 3.29, glow_out);
}

pub const last_spit_time: f32 = 0.45;

fn slain(cue: Cue, age: f32, held: Rig) Rig {
    const side = cue.tail;
    const fall = calc.ease(age, 0.32, 1.56);
    const drop = calc.ease(age, 0.87, 1.61);
    const curl = calc.ease(age, 0.18, 1.97);
    const beat = heartbeat(age);
    const dark = calc.ease(age, 0, 0.42);
    var r = held.mix(.{
        .thorax = v(0, 1.29, 0.78),
        .head = held.head,
        .tail = held.tail,
        .aim = held.aim,
        .pitch = 0.99,
        .roll = 0.41 * side,
        .twist = 0,
        .slack = 1,
        .flare = -0.65,
        .lids = 1,
    }, fall);
    r.head = held.head.lerp(v(-0.15 * side, 0.84, 2.19), drop);
    const heave = calc.window(age, 0.14, last_spit_time, last_spit_time + 0.03, 0.77);
    r.pitch -= 0.32 * heave;
    r.head = r.head.add(v(0, 0.17 * heave, -0.15 * heave));
    r.head.y += 0.13 * calc.window(age, 1.61, 1.72, 1.73, 1.97);
    r.droop = calc.ease(age, 1.2, 2.25);
    for ([_]f32{ -1, 1 }, 0..) |s, i| {
        const lag: f32 = if (s == side) 0 else 0.38;
        const release = calc.ease(age - lag, 0.08, 0.79);
        const fold = calc.ease(age - lag, 0.65, 1.53);
        const rim = v(2.04 * s, 0.16, 1.77);
        r.claws[i] = held.claws[i].lerp(rim, release).lerp(v(0.57 * s, 0.13, 1.51), fold);
        r.elbows[i] = held.elbows[i].lerp(v(s, -0.14, 0.08), release);
    }
    const wrap = [_]V{ v(2.54 * side, 0.98, -2.61), v(3.71 * side, 0.52, 0.54), v(2.39 * side, 0.5, 1.81) };
    for (&r.tail, held.tail, wrap, 0..) |*point, from, to, i| {
        point.* = from.lerp(to, calc.ease(age, 0.09 * @as(f32, @floatFromInt(i)), 1.97));
    }
    r.aim = held.aim.lerp(v(-0.78 * side, -0.14, 0.63), curl);
    r.swell = held.swell * (1 - dark);
    r.glow = held.glow * (1 - dark) + 0.085 * dark * (1 - calc.ease(age, 0.4, glow_out)) + beat;
    r.eyes = held.eyes * (1 - calc.ease(age, 0.2, 1.54));
    r.edges = held.edges.scale(1 - dark);
    r.throat = @max(held.throat * (1 - dark), 0.42 * calc.window(age, 0.1, 0.36, last_spit_time, 0.56));
    r.drip = @max(held.drip * (1 - dark), 0.45 * heave);
    return r;
}

fn burning(move: Move, t: f32) f32 {
    const commit = timings.get(move).commit orelse return 0;
    return 0.35 * calc.ease(t, 0, commit) + 0.65 * calc.ease(t, commit, commit + 0.08);
}

fn kindled(r: Rig, cue: Cue, move: Move, level: f32) Rig {
    var out = r;
    switch (timings.get(move).weapon orelse return out) {
        .claw => if (cue.claw < 0) {
            out.edges.x = level;
        } else {
            out.edges.y = level;
        },
        .point => out.edges.z = level,
    }
    out.eyes = r.eyes + 0.9 * level;
    return out;
}

pub fn posed(cue: Cue, held: Rig) Rig {
    const r = beatPose(cue, held);
    return switch (cue.beat) {
        .windup => |w| kindled(r, cue, w.move, burning(w.move, w.t)),
        .recover => |w| kindled(r, cue, w.move, 1 - calc.ease(w.t, 0, 0.3)),
        .rest, .reeling, .stunned, .slain => r,
    };
}

fn beatPose(cue: Cue, held: Rig) Rig {
    return switch (cue.beat) {
        .rest => rest(cue),
        .reeling => reeling(cue),
        .stunned => stunned(cue),
        .slain => |age| slain(cue, age, held),
        .windup => |w| switch (w.move) {
            .snap, .jab => Rig.mix(drawnClaw(cue), snapped(cue), calc.plunge(w.t, snap_start)),
            .sweep => if (w.t < sweep_start)
                Rig.mix(cocked(cue), sweeping(cue, 1), calc.ease(w.t, sweep_start - 0.14, sweep_start))
            else
                sweeping(cue, 1 - 2 * sweepShare(w.t)),
            .stab => Rig.mix(overhead(cue), stuck(cue), calc.plunge(w.t, stab_start)),
            .flash => swelling(cue, w.t),
            .spit => Rig.mix(gulping(cue, w.t), spat(cue), calc.plunge(w.t, spit_start)),
            .brood => birthing(cue, w.t),
            .threads => beckoning(cue, w.t),
            .rouse => heaving(cue, w.t),
        },
        .recover => |w| switch (w.move) {
            .snap, .jab => Rig.mix(snapped(cue), rest(cue), calc.ease(w.t, 0.3, 1)),
            .sweep => Rig.mix(sweeping(cue, -1 - 0.12 * calc.ease(w.t, 0, 0.3)), rest(cue), calc.ease(w.t, 0.34, 1)),
            .stab => tugging: {
                var r = stuck(cue);
                const tug = 0.09 * calc.ease(w.t, stab_free - 0.34, stab_free) * @sin(cue.clock * 41);
                r.tail[1].x += tug;
                r.thorax.x += 0.6 * tug;
                r.head.x += tug;
                break :tugging Rig.mix(r, rest(cue), calc.ease(w.t, stab_free, 1));
            },
            .spit => recoil(cue, w.t),
            .brood => Rig.mix(birthing(cue, 1), rest(cue), calc.ease(w.t, 0, 1)),
            .threads => Rig.mix(beckoning(cue, 1), rest(cue), calc.ease(w.t, 0, 1)),
            .rouse => Rig.mix(heaving(cue, 1), rest(cue), calc.ease(w.t, 0, 1)),
            .flash => spent: {
                var limp = softened(cue);
                const bounce = 0.35 * calc.arch(calc.ramp(w.t, soft_start, soft_start + afterFlash(0.29)));
                for (limp.tail[0..2]) |*at| at.y += bounce;
                const elapsed = (w.t - soft_start) * flash_recover;
                limp.thorax.y += 0.11 * limp.breath - bounce;
                limp.head.y += 0.13 * limp.breath - 1.4 * bounce;
                limp.roll += 0.16 * shudder(elapsed - 0.06);
                limp.head.x += 0.19 * shudder(elapsed - 0.06);
                for (&limp.claws, [_]f32{ 0.13, 0.21 }) |*at, lag| at.y += 0.2 * shudder(elapsed - lag);
                var r = Rig.mix(swelling(cue, 1), limp, calc.plunge(w.t / soft_start, 0.1));
                const spill = 1 - calc.ease(w.t, 0, afterFlash(0.38));
                r.swell = spill;
                r.glow = lerp(limp.glow, 1, spill) + 0.35 * calc.ease(w.t, soft_end - afterFlash(0.5), soft_end);
                break :spent Rig.mix(r, rest(cue), calc.ease(w.t, soft_end, 1));
            },
        },
    };
}

fn sweepShare(t: f32) f32 {
    const u = calc.ramp(t, sweep_start, 1);
    return u * u * (1.6 - 0.6 * u);
}

pub const resting_bulb_power: f32 = 15;
pub const Glow = struct { at: V, color: u24, power: f32, reach: f32, halo: f32, casts: bool = false };
const eye_sides = [_]f32{ -1, 1 };
const WeaponTips = [3]V;
pub const glow_count = bulbs.len + eye_sides.len + @typeInfo(WeaponTips).array.len + 1;

pub const Look = struct {
    recipe: gen.MotherLantern = .{},
    eyes: u24 = wardrobe.Part.lantern_eyes.pigment(),
    orphan_eyes: u24 = wardrobe.Part.larva_eyes.pigment(),
    glow: u24 = wardrobe.Part.lantern_bulbs.pigment(),

    pub fn of(looks: *const wardrobe.Looks, cuts: *const wardrobe.Cuts, fitting: wardrobe.Fitting) Look {
        return .{
            .recipe = looks.generators.mother_lantern,
            .eyes = cuts.dyed(fitting, .lantern_eyes, looks),
            .orphan_eyes = cuts.dyed(.{}, .larva_eyes, looks),
            .glow = glowOf(looks, cuts, fitting),
        };
    }

    pub fn glowOf(looks: *const wardrobe.Looks, cuts: *const wardrobe.Cuts, fitting: wardrobe.Fitting) u24 {
        return cuts.dyed(fitting, .lantern_bulbs, looks);
    }
};

pub const Pose = struct {
    pos: V,
    face: V,
    look: Look = .{},
    rooted: ?V = null,
    rig: ?Rig = null,
    clock: f32 = 0,
    slain: ?f32 = null,
    fate: u32 = 0,
    fitting: wardrobe.Fitting = .{},
    gait: Gait = .{},

    pub fn world(p: Pose, local: V) V {
        return melee.worldPoint(p.pos, p.face, 0, local);
    }

    pub fn fixed(p: Pose, local: V) V {
        return melee.worldPoint(p.pos, p.ground(), 0, local);
    }

    fn ground(p: Pose) V {
        return p.rooted orelse p.face;
    }

    pub fn rigged(p: Pose) Rig {
        var r = p.rig orelse rest(.{ .clock = p.clock });
        const stretch: f32 = switch (p.look.recipe.neck) {
            .short => 0.80,
            .long => 1,
            .craning => 1.28,
        };
        r.head = r.thorax.lerp(r.head, stretch);
        return r;
    }

    fn frame(p: Pose) paper.Frame {
        return frameOf(p.pos, p.face);
    }

    pub fn bounds(p: Pose) paper.Bounds {
        const r = p.rigged();
        const center = v(0, 2.6, 0);
        var radius: f32 = 4.6;
        const far = [_]V{ r.tail[0], r.tail[1], r.point()[1], r.bulb(1), r.claws[0], r.claws[1] };
        for (far) |at| radius = @max(radius, rl.math.vector3Distance(at, center) + 1.1);
        const head = fittedHead(r, p.look);
        for (eye_sides) |side| {
            const antenna = Antenna.of(side, r, p.look, p.clock);
            for (antenna.stalk()) |at| radius = @max(radius, head.point(antenna.point(at)).distance(center) + 1.1);
        }
        return .{ .center = p.pos.add(center), .radius = radius };
    }

    fn orphan(p: Pose, r: Rig) ?larva.Pose {
        const age = (p.slain orelse return null) - glow_out;
        if (age <= 0) return null;
        const side: f32 = if (r.tail[2].x > 0) -1 else 1;
        const hatch = calc.ease(age, 0, 0.74);
        const walk = calc.ease(age, 0.48, 1.48);
        const turn = calc.ease(age, 0.63, 1.29);
        const nudge = calc.window(age, 1.32, 1.53, 1.59, 1.83);
        const nest = calc.ease(age, 1.84, settle_time - glow_out);
        const cheek = r.headFrame().point(eyeCenter(side));
        const bulk = headWidth(p.look);
        const start = v(1.46 * side, 0, 1.38);
        const end = v(cheek.x + side * (0.58 * bulk - 0.23 * nudge - 0.16 * nest), 0, cheek.z + 0.25);
        const at = start.lerp(end, walk).add(v(0.38 * side * calc.arch(walk), 0, 0));
        const face = calc.heading(side * lerp(@as(f32, 0.55), -1.9, turn), 0);
        return .{
            .pos = p.world(at),
            .face = p.frame().vector(face),
            .seed = p.fate % 1024,
            .eyes = p.look.orphan_eyes,
            .hatch = hatch,
            .stride = 19 * walk,
            .pace = calc.window(age, 0.47, 0.72, 1.26, 1.49),
            .idle = 0,
            .orphan = .{ .nudge = nudge, .nest = nest },
        };
    }

    pub fn lastSpitOrigin(p: Pose, held: Rig, side: f32) V {
        var launch = p;
        launch.rig = posed(.{ .beat = .{ .slain = last_spit_time }, .tail = side }, held);
        return launch.mouth();
    }

    pub fn mouth(p: Pose) V {
        return p.world(fittedHead(p.rigged(), p.look).point(mouth_at));
    }

    fn pulse(p: Pose, r: Rig, i: usize) f32 {
        const lag: f32 = if (i == 0) 0 else 0.22;
        const beat = calc.window(@mod(p.clock - lag, 2.7), 0.14, 0.43, 0.47, 1.04);
        const charge = calc.window(r.swell - lag, 0, 0.18, 0.23, 0.68);
        const live = if (p.slain) |age| 1 - calc.ease(age, 0, 0.32) else 1;
        return live * lerp(beat * 0.7, charge, calc.ease(r.swell, 0, 0.15));
    }

    pub fn glows(p: Pose) [glow_count]Glow {
        const r = p.rigged();
        var out: [glow_count]Glow = undefined;
        for (0..bulbs.len) |i| out[i] = .{
            .at = p.world(r.bulb(i)),
            .color = p.look.glow,
            .power = resting_bulb_power * r.glow * (1 + 0.3 * p.pulse(r, i)) + 90 * r.swell * r.swell,
            .reach = 5.5 + 2.5 * r.glow + 9 * r.swell,
            .halo = r.bulbRadius(i) * 2.6,
            .casts = true,
        };
        const face = r.headFrame();
        const head = fittedHead(r, p.look);
        for (eye_sides, 0..) |side, i| {
            out[bulbs.len + i] = .{
                .at = p.world(along(head.point(eyeCenter(side)), face.z.add(face.x.scale(0.5 * side)), 0.45)),
                .color = p.look.eyes,
                .power = 1.5 * r.eyes * (1 - 0.85 * r.lid(side)),
                .reach = 3,
                .halo = 0.62,
            };
        }
        const tips = WeaponTips{ r.claw(0, 0.9), r.claw(1, 0.9), r.point()[1] };
        for (out[bulbs.len + eye_sides.len ..][0..tips.len], tips, [_]f32{ r.edges.x, r.edges.y, r.edges.z }) |*glow, at, level| glow.* = .{
            .at = p.world(at),
            .color = p.look.glow,
            .power = 14 * level,
            .reach = 3.4,
            .halo = 0.4 + 0.5 * level,
        };
        out[glow_count - 1] = .{
            .at = p.mouth(),
            .color = p.look.glow,
            .power = 26 * r.throat,
            .reach = 6,
            .halo = 0.5 + 0.9 * r.throat,
        };
        return out;
    }

    pub fn clawEdge(p: Pose, side: f32, fractions: [2]f32) [2]V {
        const arm = p.rigged().armCurve(sideIndex(side));
        return .{ p.world(arm.claw(fractions[0])), p.world(arm.claw(fractions[1])) };
    }

    pub fn spike(p: Pose) [2]V {
        const ends = p.rigged().point();
        return .{ p.world(ends[0]), p.world(ends[1]) };
    }
};

const Part = wardrobe.Part;

const tip_shade = 0.6;
const antenna_rest: u24 = 0x2a3a38;

const blend = wardrobe.blendHex;
const scatter = calc.scatter;

pub fn glowColor(color: u24, level: f32) u24 {
    return glowAt(color, level, 0.8);
}

fn tellColor(color: u24, level: f32) u24 {
    return glowAt(color, level, 0.3);
}

fn glowAt(color: u24, level: f32, white: f32) u24 {
    if (level < 0.6) return blend(paper.tintHex(color, 0.28), color, level / 0.6);
    return blend(color, blend(color, 0xffffff, white), (level - 0.6) / 0.4);
}

// Local Z points from a to b, Y toward up.
fn linkFrame(a: V, b: V, up: V) paper.Frame {
    const z = normalize(b.subtract(a));
    const side = paper.basis(z, up, 0.97);
    return .{ .origin = a, .x = side.x, .y = side.y, .z = z };
}

const crown_sides = 14;
const HeadRow = struct { y: f32, w: f32, d: f32, z: f32, brow: f32 = 0, shade: f32 };
const head_rows = [_]HeadRow{
    .{ .y = -0.46, .w = 0.17, .d = 0.13, .z = 0.46, .shade = 0.80 },
    .{ .y = -0.30, .w = 0.40, .d = 0.28, .z = 0.40, .shade = 0.86 },
    .{ .y = 0.06, .w = 0.61, .d = 0.42, .z = 0.30, .shade = 0.98 },
    .{ .y = 0.46, .w = 0.75, .d = 0.50, .z = 0.21, .brow = 0.02, .shade = 1.06 },
    .{ .y = 0.82, .w = 0.80, .d = 0.50, .z = 0.14, .brow = 0.08, .shade = 1.12 },
    .{ .y = 1.06, .w = 0.80, .d = 0.45, .z = 0.08, .brow = 0.24, .shade = 1.20 },
    .{ .y = 1.12, .w = 0.70, .d = 0.30, .z = 0.06, .brow = 0.30, .shade = 1.24 },
};

fn eyeCenter(side: f32) V {
    return if (side < 0) v(-0.63, 0.52, 0.47) else v(0.65, 0.58, 0.45);
}

fn headWidth(look: Look) f32 {
    return switch (look.recipe.head) {
        .broad => 1,
        .narrow => 0.82,
        .heavy => 1.18,
    };
}

fn fittedHead(r: Rig, look: Look) paper.Frame {
    var frame = r.headFrame();
    frame.x = frame.x.scale(headWidth(look));
    if (look.recipe.head == .heavy) frame.y = frame.y.scale(1.08);
    return frame;
}

fn appendHead(p: Figure, r: Rig, look: Look, clock: f32) void {
    const q = framed(p, fittedHead(r, look));
    const shell = q.painted(.lantern_head);
    const color = Part.lantern_head.pigment();
    var rings: [head_rows.len][crown_sides]V = undefined;
    for (head_rows, &rings, 0..) |row, *ring, j| {
        for (ring, 0..) |*at, i| {
            const angle = (@as(f32, @floatFromInt(i)) + 0.5) * tau / crown_sides;
            const x = @cos(angle);
            const wear = q.map.worn(301 + 17 * j + i, 0.11);
            at.* = v(row.w * x * wear, row.y + row.brow * x * x + 0.05 * q.map.wear * (q.map.noise(331 + 5 * j + i) - 0.5), row.z + row.d * @sin(angle) * wear);
        }
        if (j == 0) shell.fan(v(0.02, -0.53, 0.47), ring, paper.tintHex(color, 0.7)) else for (0..crown_sides) |i| {
            const k = (i + 1) % crown_sides;
            shell.quad(rings[j - 1][i], rings[j - 1][k], ring[k], ring[i], paper.tintHex(color, lerp(1, row.shade, 0.65) * q.map.worn(401 + 19 * j + i, 0.07)));
        }
    }
    shell.fan(v(0.04, 1.02, 0.06), &rings[head_rows.len - 1], paper.tintHex(color, 0.84));
    for ([_]f32{ -1, 1 }) |side| {
        const i = sideIndex(side);
        const socket = framed(q, .{
            .origin = eyeCenter(side),
            .x = normalize(v(0.80, -0.20 * side, -0.58 * side)),
            .y = normalize(v(0.26 * side, 0.96, 0.02)),
            .z = normalize(v(0.58 * side, 0.02, 0.80)),
        });
        const radii = if (side < 0) v(0.25, 0.45, 0.18) else v(0.31, 0.53, 0.21);
        blob(socket.painted(.lantern_head), .{ .center = v(0, 0, -0.06), .radii = v(radii.x + 0.07, radii.y + 0.09, radii.z), .salt = 5 + 8 * i, .rough = 0.14 }, paper.tintHex(color, 0.9));
        const level = if (side < 0) 0.45 * r.eyes else 0.6 * r.eyes;
        const lid = r.lid(side);
        const open = v(radii.x, radii.y * lerp(1, 0.09, lid), radii.z * lerp(1, 1.12, lid));
        const squint = 0.5 * side * lid;
        const slit = framed(socket, .turned(v(0, 0, 0), 0, 0, squint));
        const iris = if (level > 0) slit.banded(wardrobe.eye_glow_band) else slit.plain();
        blob(iris, .{ .center = v(0, 0, 0.03), .radii = open, .salt = 17 + 8 * i, .rough = 0.08, .contrast = 0.42 }, tellColor(look.eyes, level * (1 - 0.35 * lid)));
        if (lid > 0) {
            const shut = calc.ease(lid, 0, 1);
            for ([_]f32{ -1, 1 }) |half| blob(slit.painted(.lantern_head), .{
                .center = v(0, half * radii.y * lerp(0.98, 0.50, shut), 0.02),
                .radii = v(radii.x * 1.06, radii.y * 0.50 * shut, radii.z * lerp(0.6, 1.08, shut)),
                .salt = 60 + 8 * i,
                .rough = 0.12,
            }, paper.tintHex(color, if (half > 0) 1.0 else 0.8));
        }
        appendAntenna(q, side, r, look, clock);
    }
    if (r.throat > 0 or r.drip > 0) appendSpit(p, r, look, clock);
}

fn appendSpit(p: Figure, r: Rig, look: Look, clock: f32) void {
    const head = fittedHead(r, look);
    const mouth = head.point(mouth_at);
    const goo = p.banded(wardrobe.eye_glow_band);
    const acid = blend(look.glow, acid_tone, 0.5);
    const full = r.throat;
    if (full > 0) {
        const q = framed(goo, head.at(mouth));
        const lip = v(0, -0.04, -0.18);
        loft(q, &.{
            .{ .at = lip, .w = 0.28 * full, .h = 0.16 * full },
            .{ .at = v(0, -0.09 * full, 0), .w = 0.4 * full, .h = 0.29 * full, .shade = 0.68 },
            .{ .at = v(0, -0.07 * full, 0.2 * full), .w = 0.31 * full, .h = 0.23 * full },
            .{ .at = v(0, -0.04 * full, 0.32 * full), .w = 0.09 * full, .h = 0.08 * full, .shade = 0.85 },
        }, v(0, 1, 0), 8, tellColor(acid, 0.4 + 0.4 * full), 47, 0.1);
    }
    const strand = 0.48 * full + r.drip;
    const root = head.point(v(-0.07, -0.32, 0.63));
    const tip = root.add(v(0.06 * @sin(clock * 8), -0.76, 0.11 + r.drip * 0.12).scale(strand));
    const waist = root.lerp(tip, 0.57).add(v(0, 0, 0.09 * strand));
    const tint = glowColor(acid, 0.52);
    goo.rod(root, waist, 0.063 * strand, 0.023 * strand, tint);
    goo.rod(waist, tip, 0.023 * strand, 0.037 * strand, tint);
    blob(goo, .{ .center = tip, .radii = v(0.077, 0.115, 0.077).scale(strand), .salt = 55 }, tint);
}

const Stroke = struct { from: [2]f32, to: [2]f32 };

// Brow coordinates run outward, then up.
const sweeping_stalk = [_][2]f32{ .{ 0, 0 }, .{ 0.03, 0.50 }, .{ 0.16, 1.08 }, .{ 0.36, 1.53 }, .{ 0.62, 1.80 }, .{ 0.98, 1.94 }, .{ 1.40, 1.88 }, .{ 1.78, 1.80 }, .{ 1.92, 1.92 } };
const sweeping_hairs = [_]Stroke{
    .{ .from = .{ 0.02, 0.40 }, .to = .{ -0.13, 0.64 } },
    .{ .from = .{ 0.06, 0.68 }, .to = .{ -0.34, 1.20 } },
    .{ .from = .{ 0.15, 1.03 }, .to = .{ -0.46, 1.94 } },
    .{ .from = .{ 0.32, 1.45 }, .to = .{ -0.02, 2.26 } },
    .{ .from = .{ 0.56, 1.75 }, .to = .{ 0.46, 2.60 } },
    .{ .from = .{ 0.96, 1.94 }, .to = .{ 0.96, 2.46 } },
    .{ .from = .{ 1.36, 1.89 }, .to = .{ 1.54, 2.16 } },
};
const forked_stalk = [_][2]f32{ .{ 0, 0 }, .{ 0.17, 0.60 }, .{ 0.28, 1.12 }, .{ 0.38, 1.74 }, .{ 0.47, 2.25 }, .{ 0.68, 2.58 }, .{ 1.02, 2.74 }, .{ 1.32, 2.94 } };
const forked_hairs = [_]Stroke{
    .{ .from = .{ 0.17, 0.60 }, .to = .{ -0.02, 1.02 } },
    .{ .from = .{ 0.27, 1.08 }, .to = .{ -0.06, 1.56 } },
    .{ .from = .{ 0.37, 1.70 }, .to = .{ -0.36, 2.16 } },
    .{ .from = .{ 0.46, 2.20 }, .to = .{ -0.20, 2.60 } },
    .{ .from = .{ 0.68, 2.58 }, .to = .{ 0.50, 2.98 } },
};

const Antenna = struct {
    root: V,
    side: f32,
    flare: f32,
    clock: f32,
    droop: f32,
    flex: f32,
    bend: V,
    head: paper.Frame,
    const scale: f32 = 0.76;

    fn of(side: f32, r: Rig, look: Look, clock: f32) Antenna {
        return .{ .root = v(0.66 * side, if (side < 0) 1.24 else 1.28, 0.10), .side = side, .flare = r.flare, .clock = clock, .droop = r.droop, .flex = r.flex, .bend = r.feelers[sideIndex(side)].scale(1 - r.droop), .head = fittedHead(r, look) };
    }

    fn stalk(a: Antenna) []const [2]f32 {
        return if (a.side < 0) &sweeping_stalk else &forked_stalk;
    }

    fn point(a: Antenna, at: [2]f32) V {
        const reach = 0.36 * at[1];
        const drift = reach * reach * (0.10 * @sin(a.clock * 1.1 + 1.4 * a.side) + 0.05 * @sin(a.clock * 2.7 + at[0] + a.side));
        const sag = a.droop * reach;
        const x = at[0] * (1 + 0.28 * a.flare) + drift + 0.68 * sag;
        const z = (a.flex - 0.16) * reach * reach + 0.5 * drift - 0.10 * @abs(at[0]);
        const y = at[1] * (1 + 0.06 * a.flare - 0.27 * sag);
        const lean = calc.Rotation.of((a.bend.z + a.bend.y * reach) * reach);
        const splay = calc.Rotation.of(a.bend.x * reach);
        const raised = y * lean.c - z * lean.s;
        var point_at = a.root.add(v((x * splay.c + raised * splay.s) * a.side, raised * splay.c - x * splay.s, y * lean.s + z * lean.c).scale(scale));
        if (a.droop > 0) {
            const lower = a.droop * calc.ease(reach, 0, 0.88);
            point_at.z += lower * (a.head.point(point_at).y - 0.09) / @max(0.45, -a.head.z.y);
        }
        return point_at;
    }
};

fn appendAntenna(p: Figure, side: f32, r: Rig, look: Look, clock: f32) void {
    const antenna = Antenna.of(side, r, look, clock);
    const stalk = antenna.stalk();
    const hairs: []const Stroke = if (side < 0) &sweeping_hairs else &forked_hairs;
    const q = p.painted(.lantern_antennae);
    const color = Part.lantern_antennae.pigment();
    for (stalk[0 .. stalk.len - 1], stalk[1..], 0..) |a, b, i| {
        const from = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(stalk.len - 1));
        const to = @as(f32, @floatFromInt(i + 1)) / @as(f32, @floatFromInt(stalk.len - 1));
        q.rod(antenna.point(a), antenna.point(b), lerp(0.081, 0.019, from), lerp(0.081, 0.019, to), paper.tintHex(color, q.map.worn(500 + i, 0.08)));
    }
    const lit = r.flare > 0;
    const hair_figure = if (lit) p.banded(wardrobe.eye_glow_band) else q;
    const hair_color = if (lit) blend(antenna_rest, tellColor(look.glow, 1), r.flare) else paper.tintHex(color, 1.35);
    for (hairs, 0..) |hair, i| {
        if (look.recipe.antennae == .sparse and i % 2 == 1) continue;
        appendHair(hair_figure, antenna, hair, hair_color, 0);
        if (look.recipe.antennae == .lush) appendHair(hair_figure, antenna, hair, hair_color, 0.17);
    }
}

fn appendHair(p: Figure, antenna: Antenna, hair: Stroke, color: u24, along_stalk: f32) void {
    const pieces = 5;
    const dx = hair.to[0] - hair.from[0];
    const dy = hair.to[1] - hair.from[1];
    const shrink = 1 - along_stalk;
    var last = [2]f32{ hair.from[0] + 0.1 * along_stalk, hair.from[1] + along_stalk };
    const origin = last;
    for (1..pieces + 1) |k| {
        const t = @as(f32, @floatFromInt(k)) / pieces;
        const u = 1 - t;
        const next = [2]f32{
            origin[0] + shrink * dx * (2 * u * t * 0.12 + t * t),
            origin[1] + shrink * dy * (2 * u * t * 0.74 + t * t),
        };
        p.rod(antenna.point(last), antenna.point(next), lerp(0.035, 0.009, t - 0.2), lerp(0.035, 0.009, t), color);
        last = next;
    }
}

fn bladeSlice(arm: ArmCurve, t: f32, heft: f32) Slice {
    const belly = std.math.pow(f32, calc.arch(@min(1, (t + 0.04) / 0.84)), 1.15);
    const whisker = 0.052 * (1 - calc.ramp(t, 0.72, 1)) + 0.004;
    return .{
        .at = arm.claw(t),
        .w = @max(whisker, heft * 0.15 * belly),
        .h = @max(whisker, heft * 0.35 * belly) + 0.06 * (1 - calc.ramp(t, 0, 0.12)),
        .shade = lerp(0.92 + 0.34 * t, tip_shade, calc.ramp(t, 0.72, 1)),
    };
}

fn appendHeat(p: Figure, slices: []Slice, level: f32, up: V, look: Look) void {
    for (slices) |*slice| {
        slice.w = 1.12 * slice.w + 0.022;
        slice.h = 1.12 * slice.h + 0.022;
        slice.shade = 1;
    }
    loft(p.banded(wardrobe.eye_glow_band), slices, up, 6, tellColor(look.glow, 0.36 + 0.64 * level), 940, 0);
}

fn appendClaw(p: Figure, r: Rig, i: usize, look: Look) void {
    const arm = r.armCurve(i);
    const shoulder = arm.shoulder;
    const bones = arm.bones;
    const q = p.painted(.lantern_claws);
    const color = Part.lantern_claws.pigment();
    const salt = 600 + 90 * i;
    const heft: f32 = switch (look.recipe.claws) {
        .leaf => 1,
        .slender => 0.66,
        .heavy => 1.32,
    };
    blob(q, .{ .center = shoulder, .radii = v(0.30, 0.28, 0.30), .salt = salt }, paper.tintHex(color, 0.9));
    const up = paper.orthogonal(r.elbows[i], normalize(bones.middle.subtract(shoulder)));
    const bow = up.scale(0.16);
    loft(q, &.{
        .{ .at = shoulder, .w = 0.17, .h = 0.17 },
        .{ .at = shoulder.lerp(bones.middle, 0.4).add(bow), .w = 0.13, .h = 0.14, .shade = 0.95 },
        .{ .at = shoulder.lerp(bones.middle, 0.8).add(bow.scale(0.6)), .w = 0.13, .h = 0.13, .shade = 1.08 },
        .{ .at = bones.middle, .w = 0.19, .h = 0.20, .shade = 1.1 },
    }, up, 6, color, salt + 10, 0.3);
    const away = arm.away;
    const across = cross(away, normalize(bones.end.subtract(bones.middle)));
    blob(q, .{ .center = bones.middle, .radii = v(0.24, 0.25, 0.24), .salt = salt + 20, .rough = 0.4 }, paper.tintHex(color, 1.1));
    blob(q, .{ .center = bones.middle.add(away.scale(0.20)).add(across.scale(0.10)), .radii = v(0.14, 0.13, 0.14), .salt = salt + 30, .rough = 0.4 }, paper.tintHex(color, 1.22));
    q.rod(bones.middle.subtract(across.scale(0.1)), bones.middle.add(away.scale(0.40)).subtract(across.scale(0.16)), 0.11, 0.012, paper.tintHex(color, 1.3));
    const pieces = 11;
    var slices: [pieces + 1]Slice = undefined;
    for (&slices, 0..) |*slice, k| {
        const t = @as(f32, @floatFromInt(k)) / pieces;
        slice.* = bladeSlice(arm, t, heft);
        if (q.map.noise(salt + 40 + k) > 0.80) slice.h *= 0.80;
    }
    const tip_from = 8;
    loft(q, slices[0 .. tip_from + 1], away, 6, color, salt + 50, 0.22);
    loft(q, slices[tip_from..], away, 5, color, salt + 60, 0);
    const hot = if (i == 0) r.edges.x else r.edges.y;
    if (hot > 0) {
        var heat: [7]Slice = undefined;
        for (&heat, 0..) |*slice, k| slice.* = bladeSlice(arm, lerp(1 - 0.85 * hot, 1, @as(f32, @floatFromInt(k)) / (heat.len - 1)), heft);
        appendHeat(p, &heat, hot, away, look);
    }
}

fn appendSac(q: Figure, radius: f32, from: f32, to: f32, pulse: f32, k: usize, color: u24) void {
    const full = radius * (1 + 0.09 * pulse);
    const lean = full * @as(f32, if (k == 0) 0.08 else -0.1);
    const pinch = radius * (0.32 - 0.08 * pulse);
    loft(q, &.{
        .{ .at = v(0, 0, -from), .w = pinch, .h = pinch },
        .{ .at = v(lean * 0.4, 0, -0.64 * from), .w = 0.65 * full, .h = 0.56 * full, .shade = 0.52 },
        .{ .at = v(lean, 0, -0.2 * from), .w = 0.94 * full, .h = 0.84 * full, .shade = 0.83 },
        .{ .at = v(lean, 0, 0.21 * to), .w = full, .h = 0.93 * full, .shade = 1 },
        .{ .at = v(lean * 0.6, 0, 0.66 * to), .w = 0.82 * full, .h = 0.74 * full, .shade = 0.92 },
        .{ .at = v(0, 0, 0.91 * to), .w = 0.52 * full, .h = 0.47 * full, .shade = 0.68 },
        .{ .at = v(0, 0, to), .w = pinch, .h = pinch, .shade = 0.45 },
    }, v(0, 1, 0), 10, color, 71 + 131 * k, 0.068);
}

fn appendTail(p: Figure, r: Rig, pose: Pose) void {
    const look = pose.look;
    const joints = r.tailJoints();
    const links = joints.constSlice();
    const shell = p.painted(.lantern_tail);
    const color = Part.lantern_tail.pigment();
    const heft: f32 = if (look.recipe.tail == .gaunt) 0.72 else 1;
    const per: usize = if (look.recipe.tail == .ringed) 2 else 4;
    var first: usize = 0;
    var number: usize = 0;
    // Number from the lantern to keep plate identity as the tail extends.
    while (first + 1 < links.len) : (number += 1) {
        const last = @min(first + per, links.len - 1);
        const count = last - first + 1;
        var slices: [6]Slice = undefined;
        const girth = shell.map.worn(700 + number, 0.22) * heft;
        for (slices[0..count], 0..) |*slice, k| {
            const t = @as(f32, @floatFromInt(k)) / @as(f32, @floatFromInt(count - 1));
            const index = first + k;
            const barrel = 0.92 + 0.14 * calc.arch(t) + 0.18 * calc.ramp(t, 0.80, 1);
            slice.* = .{ .at = links[index], .w = tailRadius(index) * girth * barrel, .h = tailRadius(index) * girth * barrel * 0.96, .shade = 1.1 - 0.16 * t };
        }
        loft(shell, slices[0..count], v(0.2, 1, 0.1), 9, color, 720 + 41 * number, 0.17);
        const rim = links[last];
        const back = normalize(links[last - 1].subtract(rim));
        const out = paper.orthogonal(v(0.1, 1, -0.3), back);
        if (shell.map.noise(740 + number) > 0.3) {
            const width = tailRadius(last) * girth;
            const heel = rim.add(out.scale(width * 0.92));
            shell.rod(heel, heel.add(out.scale(0.20)).add(back.scale(-0.12)), 0.12, 0.012, paper.tintHex(color, 1.3));
        }
        first = last;
    }
    const glow = if (r.glow > 0) p.banded(wardrobe.eye_glow_band) else p.plain();
    const frame = linkFrame(r.tail[2], r.point()[1], v(0, 0.3, 1));
    const size: f32 = if (look.recipe.bulbs == .swollen) 1.22 else 1;
    const lumps: usize = if (look.recipe.bulbs == .lumpy) 4 else 0;
    const neck = r.tail[2];
    const aim = r.aimed();
    const waist = r.bulb(0).lerp(r.bulb(1), 0.55);
    const spike = r.point();
    for (0..bulbs.len) |k| {
        const at = r.bulb(k);
        const radius = r.bulbRadius(k) * size;
        const q = framed(glow, frame.at(at));
        const pulse = pose.pulse(r, k);
        const bright = tellColor(look.glow, r.glow * (1 + 0.3 * pulse));
        const dim = paper.tintHex(bright, if (k == 0) 1 else 0.88);
        const from = if (k == 0) at.distance(neck) - 0.07 else at.distance(waist) - 0.03;
        const to = if (k == 0) at.distance(waist) - 0.03 else at.distance(spike[0]);
        appendSac(q, radius, from, to, pulse, k, dim);
        for (0..lumps) |n| {
            const angle = (@as(f32, @floatFromInt(n)) + 0.9 * q.map.noise(n + 7 * k)) * tau / @as(f32, @floatFromInt(lumps));
            const out = v(@cos(angle), @sin(angle), 0.9 * (q.map.noise(n + 11 * k) - 0.5));
            blob(q, .{ .center = out.scale(radius * 0.74), .radii = v(1, 0.9, 1.05).scale(radius * (0.22 + 0.30 * q.map.noise(n + 5 * k))), .salt = 97 + 13 * n, .rough = 0.3, .contrast = 0.40 }, paper.tintHex(dim, 0.80 + 0.26 * q.map.grain(n + 3 + k)));
        }
    }
    loft(shell, &.{ .{ .at = neck, .w = 0.23, .h = 0.22 }, .{ .at = along(neck, aim, 0.14), .w = 0.19, .h = 0.20 } }, v(0, 0.3, 1), 7, color, 890, 0.2);
    loft(shell, &.{ .{ .at = waist.subtract(aim.scale(0.12)), .w = 0.16, .h = 0.17 }, .{ .at = waist.add(aim.scale(0.12)), .w = 0.17, .h = 0.15 } }, v(0, 0.3, 1), 7, color, 895, 0.2);
    const bent = spike[0].lerp(spike[1], 0.55).add(frame.x.scale(0.07));
    loft(shell, &.{
        .{ .at = along(spike[0], aim, -0.14), .w = 0.17, .h = 0.17 },
        .{ .at = along(spike[0], aim, 0.16), .w = 0.145, .h = 0.14, .shade = 1.1 },
        .{ .at = bent, .w = 0.075, .h = 0.078, .shade = 0.7 },
        .{ .at = spike[1], .w = 0.004, .h = 0.004, .shade = 0.5 },
    }, v(0, 0.3, 1), 6, color, 897, 0.12);
    const hot = r.edges.z;
    if (hot > 0) {
        var heat: [5]Slice = undefined;
        for (&heat, 0..) |*slice, k| {
            const t = lerp(1 - hot, 1, @as(f32, @floatFromInt(k)) / (heat.len - 1));
            const width = lerp(0.15, 0.01, t);
            slice.* = .{ .at = if (t < 0.55) spike[0].lerp(bent, t / 0.55) else bent.lerp(spike[1], (t - 0.55) / 0.45), .w = width, .h = width };
        }
        appendHeat(p, &heat, hot, v(0, 0.3, 1), look);
    }
}

const Column = struct {
    top: V,

    fn of(r: Rig, turn: f32) Column {
        return .{ .top = calc.Rotation.of(turn).yaw(v(r.thorax.x, r.thorax.y - 0.42, r.thorax.z - 0.22)) };
    }

    fn center(column: Column, t: f32) V {
        return quadratic(v(0, -0.50, -0.22), v(0, 1.02, 0), column.top, t);
    }
};

fn columnRadius(t: f32) f32 {
    return lerp(1.10, 0.68, t);
}

fn appendColumn(p: Figure, column: Column) void {
    const count = 8;
    const pale = p.painted(.lantern_body);
    const color = Part.lantern_body.pigment();
    for (0..count) |i| {
        const t = @as(f32, @floatFromInt(i)) / count;
        const a = column.center(t);
        const b = column.center(@as(f32, @floatFromInt(i + 1)) / count);
        const reach = b.subtract(a);
        const tilt = v(pale.map.noise(i + 900) - 0.5, 0, pale.map.noise(i + 910) - 0.5).scale(0.10 * pale.map.wear);
        const width = columnRadius(t) * pale.map.worn(i + 920, 0.14);
        loft(pale, &.{
            .{ .at = a.subtract(reach.scale(0.10)).add(tilt), .w = width * 0.84, .h = width * 0.84 },
            .{ .at = a.add(reach.scale(0.48)), .w = width * 1.05, .h = width * 1.03, .shade = 0.70 + 0.06 * t },
            .{ .at = b.add(reach.scale(0.06)).subtract(tilt), .w = width * 0.84, .h = width * 0.82, .shade = 1.02 + 0.06 * t },
        }, v(0.1, 0, -1), 11, color, 930 + 37 * i, 0.13);
    }
}

fn throatBulge(r: Rig, t: f32) f32 {
    return 0.29 * r.gulp * (1 - calc.ease(@abs(t - r.throat), 0, 0.45));
}

fn appendThorax(p: Figure, r: Rig) void {
    const expansion = 1 + 0.065 * r.breath;
    const shell = framed(p, .{ .origin = r.thorax, .x = r.twisted(v(expansion, 0.16, 0)), .y = v(-0.16, 1, 0), .z = r.twisted(v(0, 0, expansion)) });
    const chest = shell.painted(.lantern_thorax);
    const color = Part.lantern_thorax.pigment();
    blob(chest, .{ .radii = v(0.94, 0.84, 0.96), .salt = 23, .rough = 0.18 }, color);
    blob(chest, .{ .center = v(0.12, 0.28, -0.30), .radii = v(0.84, 0.64, 0.74), .salt = 29, .rough = 0.28 }, paper.tintHex(color, 0.82));
    blob(chest, .{ .center = v(-0.46, 0.40, -0.12), .radii = v(0.46, 0.36, 0.50), .salt = 37, .rough = 0.36 }, paper.tintHex(color, 1.1));
    for ([_][2]V{ .{ v(0.34, 0.76, -0.36), v(0.50, 1.12, -0.62) }, .{ v(0.66, 0.50, -0.46), v(1.04, 0.70, -0.78) }, .{ v(-0.10, 0.74, -0.60), v(-0.16, 0.96, -0.98) } }) |spine| {
        chest.rod(spine[0], spine[1], 0.12, 0.012, paper.tintHex(color, 1.2));
    }
    const base = r.twisted(r.thorax.add(v(0, 0.34, 0.42)));
    const socket = r.headFrame().point(v(0, 0.10, 0.10));
    const middle = base.lerp(socket, 0.5).add(v(-0.10, 0.06, 0.20));
    const pale = p.painted(.lantern_body);
    const rings = 6;
    const skin = Part.lantern_body.pigment();
    for (0..rings) |i| {
        const t = @as(f32, @floatFromInt(i)) / rings;
        const next = @as(f32, @floatFromInt(i + 1)) / rings;
        const a = quadratic(base, middle, socket, t);
        const b = quadratic(base, middle, socket, next);
        const width = (lerp(0.50, 0.33, t) + throatBulge(r, t)) * pale.map.worn(1010 + i, 0.2);
        const reach = b.subtract(a);
        loft(pale, &.{
            .{ .at = a.subtract(reach.scale(0.12)), .w = width * 0.86, .h = width * 0.86 },
            .{ .at = a.add(reach.scale(0.5)), .w = width * 1.08, .h = width * 1.06, .shade = 0.72 },
            .{ .at = b.add(reach.scale(0.08)), .w = width * 0.86, .h = width * 0.84, .shade = 1.0 },
        }, v(0, 0.3, -1), 9, skin, 1020 + 31 * i, 0.16);
    }
}

fn quadratic(a: V, b: V, c: V, t: f32) V {
    const u = 1 - t;
    return a.scale(u * u).add(b.scale(2 * u * t)).add(c.scale(t * t));
}

const Leg = struct { angle: f32, reach: f32, knee: f32, crook: f32 };
const legs = [_]Leg{
    .{ .angle = -2.04, .reach = 2.30, .knee = 1.53, .crook = -0.15 },
    .{ .angle = -1.12, .reach = 2.34, .knee = 1.85, .crook = 0.20 },
    .{ .angle = -0.52, .reach = 2.12, .knee = 1.25, .crook = -0.18 },
    .{ .angle = 0.36, .reach = 2.20, .knee = 1.55, .crook = 0.18 },
    .{ .angle = 0.94, .reach = 2.14, .knee = 1.15, .crook = -0.20 },
    .{ .angle = 1.92, .reach = 2.36, .knee = 1.95, .crook = -0.16 },
};
pub const Gait = struct {
    pub const reach: f32 = 0.2;
    pub const lead: f32 = 0.12;
    pub const swing_time: f32 = 0.12;

    pub const Foot = struct {
        offset: f32,
        from: f32 = 0,
        to: f32 = 0,
        swing: ?f32 = null,

        pub fn lift(foot: Foot) f32 {
            return if (foot.swing) |t| calc.arch(t) else 0;
        }
    };

    turn: f32 = 0,
    feet: [legs.len]Foot = staggered(),

    fn staggered() [legs.len]Foot {
        var feet: [legs.len]Foot = undefined;
        for (&feet, 0..) |*foot, i| foot.* = .{ .offset = (2 * @mod(0.37 * @as(f32, @floatFromInt(i)), 1) - 1) * 0.8 * reach };
        return feet;
    }

    fn swinging(g: *const Gait, i: usize) bool {
        if (i >= legs.len) return false;
        return if (g.feet[i].swing) |t| t < 0.5 else false;
    }

    pub fn advance(g: *Gait, turn: f32, dt: f32) void {
        const moved = calc.wrapAngle(turn - g.turn);
        g.turn = turn;
        for (&g.feet) |*foot| {
            if (foot.swing) |t| {
                const next = t + dt / swing_time;
                foot.swing = if (next < 1) next else null;
                foot.offset = std.math.lerp(foot.from, foot.to, calc.ease(next, 0, 1));
            } else foot.offset -= moved;
        }
        while (g.mostStretched()) |i| {
            const offset = g.feet[i].offset;
            g.feet[i] = .{ .offset = offset, .from = offset, .to = -std.math.sign(offset) * lead, .swing = 0 };
        }
    }

    fn mostStretched(g: *const Gait) ?usize {
        var best: ?usize = null;
        for (g.feet, 0..) |foot, i| {
            if (foot.swing != null or @abs(foot.offset) <= reach) continue;
            if ((i > 0 and g.swinging(i - 1)) or g.swinging(i + 1)) continue;
            if (best == null or @abs(foot.offset) > @abs(g.feet[best.?].offset)) best = i;
        }
        return best;
    }
};

fn legHeft(look: Look) f32 {
    return switch (look.recipe.legs) {
        .thick => 1.2,
        .spindly => 0.66,
        .massive => 1.6,
    };
}

fn legJoints(leg: Leg, turn: f32, foot: Gait.Foot, r: Rig) [4]V {
    const tense = r.brace - r.slack;
    const angle = leg.angle + turn;
    const lift = foot.lift();
    const hip = heading(angle + 0.5 * leg.crook, 0.86, -0.05 + 0.12 * tense);
    const knee = heading(angle + 0.45 * foot.offset + leg.crook, 0.72 * leg.reach + 0.12 * r.slack, leg.knee * (1 + 0.14 * tense) + 0.22 * lift);
    const shin = heading(angle + 0.8 * foot.offset + 0.3 * leg.crook, leg.reach * 0.97, 0.62 + 0.12 * tense + 0.2 * lift);
    const toe = heading(angle + foot.offset, leg.reach + 0.10 * r.slack, 0.005 + 0.2 * lift);
    return .{ hip, knee, shin, toe };
}

fn appendShank(p: Figure, joints: [4]V, heft: f32, salt: usize) void {
    const q = p.painted(.lantern_legs);
    const color = Part.lantern_legs.pigment();
    const up = v(0.1, 1, 0.2);
    loft(q, &.{
        .{ .at = joints[0], .w = 0.17 * heft, .h = 0.18 * heft },
        .{ .at = joints[0].lerp(joints[1], 0.45), .w = 0.20 * heft, .h = 0.22 * heft, .shade = 0.9 },
        .{ .at = joints[1], .w = 0.12 * heft, .h = 0.13 * heft, .shade = 1.1 },
    }, up, 6, color, salt, 0.26);
    const thigh = normalize(joints[1].subtract(joints[0]));
    q.rod(joints[1], joints[1].add(thigh.scale(0.24 * heft)), 0.12 * heft, 0.015, paper.tintHex(color, 1.25));
    loft(q, &.{
        .{ .at = joints[1], .w = 0.13 * heft, .h = 0.14 * heft },
        .{ .at = joints[1].lerp(joints[2], 0.4), .w = 0.145 * heft, .h = 0.16 * heft, .shade = 1.15 },
        .{ .at = joints[2], .w = 0.095 * heft, .h = 0.10 * heft, .shade = 0.95 },
    }, up, 6, color, salt + 40, 0.26);
    loft(q, &.{
        .{ .at = joints[2].lerp(joints[1], 0.06), .w = 0.11 * heft, .h = 0.12 * heft },
        .{ .at = joints[3], .w = 0.006, .h = 0.006, .shade = tip_shade },
    }, up, 5, color, salt + 80, 0.1);
}

const burrow_sides = 28;

const Rim = struct {
    apron: V,
    skirt: V,
    bank: V,
    lip: V,
    wall: V,
    throat: V,

    fn section(map: Map, i: usize) Rim {
        const angle = (@as(f32, @floatFromInt(i)) + 0.44 * (map.noise(i) - 0.5)) * tau / burrow_sides;
        const ridge = 0.5 + 0.27 * @sin(3 * angle + 0.9) + 0.23 * @sin(5 * angle - 0.3);
        const width = 0.19 + 0.33 * ridge + 0.24 * map.noise(i + 40);
        const spill = map.noise(i + 240);
        const radius = hole_radius + 0.063 * @sin(2 * angle + 0.6) + 0.09 * (map.noise(i + 80) - 0.5);
        const rise = 0.125 + 0.15 * ridge + 0.12 * map.noise(i + 120);
        return .{
            .apron = heading(angle + 0.025, radius + width + 0.08 + 0.48 * spill * spill, 0.006),
            .skirt = heading(angle, radius + width, rise * 0.17),
            .bank = heading(angle + 0.018, radius + 0.48 * width, rise * (0.54 + 0.32 * spill)),
            .lip = heading(angle, radius, rise),
            .wall = heading(angle - 0.017, radius - 0.09, rise * 0.57),
            .throat = heading(angle, radius - 0.19, 0.022),
        };
    }
};

fn appendHole(p: Figure) void {
    const soil = p.painted(.lantern_hole);
    const earth = Part.lantern_hole.pigment();
    var rim: [burrow_sides]Rim = undefined;
    for (&rim, 0..) |*at, i| at.* = .section(p.map, i);
    for (rim, 0..) |a, i| {
        const b = rim[(i + 1) % rim.len];
        const grain = 0.85 + 0.3 * p.map.noise(i + 160);
        const slope = paper.tintHex(earth, grain * 1.02);
        const crest = paper.tintHex(earth, grain * 1.37);
        soil.quad(a.apron, b.apron, b.skirt, a.skirt, paper.tintHex(earth, grain * 0.78));
        if (p.map.noise(i + 200) < 0.32) {
            const l = a.bank.lerp(b.bank, 0.21);
            const r = a.bank.lerp(b.bank, 0.36);
            const cut = paper.tintHex(earth, 0.5);
            soil.tri(a.skirt, l, a.bank, slope);
            soil.tri(a.skirt, r, l, cut);
            soil.quad(a.skirt, b.skirt, b.bank, r, slope);
            soil.tri(a.bank, l, a.lip, crest);
            soil.tri(l, r, a.lip, cut);
            soil.quad(r, b.bank, b.lip, a.lip, crest);
        } else {
            soil.quad(a.skirt, b.skirt, b.bank, a.bank, slope);
            soil.quad(a.bank, b.bank, b.lip, a.lip, crest);
        }
        soil.quad(a.lip, b.lip, b.wall, a.wall, paper.tintHex(earth, grain * 0.69));
        soil.quad(a.wall, b.wall, b.throat, a.throat, paper.tintHex(earth, grain * 0.39));
        p.plain().tri(a.throat, b.throat, v(0, 0.012, 0), 0x201321);
    }
}

pub fn dress(pose: Pose, flash: bool, mesh: *paper.Mesh) void {
    const wear: f32 = switch (pose.look.recipe.wear) {
        .battered => 1,
        .worn => 0.45,
        .ruined => 1.7,
    };
    const ground = Figure{
        .map = .{ .frame = frameOf(pose.pos, pose.ground()), .seed = pose.look.recipe.seed_variation, .wear = wear, .facet_contrast = 0.28 },
        .mesh = mesh.start(),
        .fitting = pose.fitting,
        .flash_tint = flash_tint,
    };
    const look = pose.look;
    appendHole(ground);
    const r = pose.rigged();
    const turn = turnOf(pose.face, pose.ground());
    var body = ground;
    body.flash = flash;
    const column = Column.of(r, turn);
    appendColumn(body, column);
    const heft = legHeft(look);
    for (legs, pose.gait.feet, 0..) |leg, foot, i| appendShank(body, legJoints(leg, turn, foot, r), heft, 1200 + 100 * i);
    body.map.frame = pose.frame();
    appendThorax(body, r);
    appendHead(body, r, look, pose.clock);
    for (0..r.claws.len) |i| appendClaw(body, r, i, look);
    appendTail(body, r, pose);
    if (pose.orphan(r)) |child| larva.append(child, false, mesh);
}

fn testPose(beat: Beat) Pose {
    return .{ .pos = v(3, 0.5, -2), .face = v(0.6, 0, 0.8), .rooted = v(0, 0, 1), .rig = posed(.{ .beat = beat }, rest(.{})) };
}

const test_beats = [_]Beat{
    .rest,                                         .reeling,                                     .stunned,
    .{ .windup = .{ .move = .snap, .t = 0.4 } },   .{ .windup = .{ .move = .snap, .t = 1 } },    .{ .windup = .{ .move = .sweep, .t = 0.5 } },
    .{ .windup = .{ .move = .sweep, .t = 0.8 } },  .{ .windup = .{ .move = .sweep, .t = 1 } },   .{ .windup = .{ .move = .stab, .t = 0.7 } },
    .{ .windup = .{ .move = .stab, .t = 1 } },     .{ .windup = .{ .move = .flash, .t = 1 } },   .{ .recover = .{ .move = .flash, .t = 0.5 } },
    .{ .recover = .{ .move = .stab, .t = 0.85 } }, .{ .windup = .{ .move = .spit, .t = 0.55 } }, .{ .windup = .{ .move = .spit, .t = 1 } },
    .{ .recover = .{ .move = .spit, .t = 0.3 } },  .{ .slain = settle_time },
};

test "Lantern blinks unevenly, bears down on a planted claw and lets the tail follow" {
    const expect = std.testing.expect;
    const blink = rest(.{ .clock = 5.5 });
    try expect(blink.lid(-1) > 0.6 and blink.lid(1) < 0.1);
    const spent = softened(.{});
    try expect(spent.lid(-1) > spent.lid(1) and spent.lid(1) > 0.3);
    const time = @import("sim_time.zig");
    for ([_]f32{ -1, 1 }) |side| {
        const hand = sideIndex(-side);
        const high = rest(.{ .tail = side, .toil = 1, .clock = toil_peak });
        const low = rest(.{ .tail = side, .toil = 1, .clock = 2.35 });
        try expect(low.armCurve(hand).bones.middle.y < high.armCurve(hand).bones.middle.y - 0.2);
        const caught = rest(.{ .tail = side, .toil = 1, .clock = 2.8 });
        try expect(caught.flex > low.flex and caught.tail[2].y < low.tail[2].y);
        var last = rest(.{ .tail = side, .toil = 1 });
        for (1..time.ticksOf(3 * toil_period)) |i| {
            const r = rest(.{ .tail = side, .toil = 1, .clock = @as(f32, @floatFromInt(i)) * time.tick });
            try expect(r.claw(hand, 1).distance(high.claws[hand]) < 0.001);
            try expect(r.point()[1].y > 0 and r.point()[1].distance(last.point()[1]) < 0.1);
            try expect(r.tailJoints().len < max_joints);
            last = r;
        }
    }
}

test "Lantern lifts the arch before the sacs and curls the point last" {
    const gather = rest(.{ .clock = 6.1 });
    const raised = rest(.{ .clock = 6.6 });
    const curl = rest(.{ .clock = 7 });
    const swing = rest(.{ .clock = 8.18 });
    try std.testing.expect(gather.tail[1].y > 5 and raised.lantern().y > gather.lantern().y);
    try std.testing.expect(curl.aim.x < raised.aim.x and swing.aim.x > 0);
    const pose = testPose(.rest);
    var r = pose.rigged();
    r.swell = 0.2;
    try std.testing.expect(pose.pulse(r, 0) > pose.pulse(r, 1));
    r.swell = 0.5;
    try std.testing.expect(pose.pulse(r, 1) > pose.pulse(r, 0));
}

test "Lantern's sweep tip clears both bulbs at commitment in the front play view" {
    const view = @import("play_camera.zig").offset.normalize();
    for ([_]f32{ -1, 1 }) |side| {
        const r = cocked(.{ .claw = side, .tail = side });
        for (0..bulbs.len) |k| {
            const delta = r.claw(sideIndex(side), 1).subtract(r.bulb(k));
            const gap = delta.subtract(view.scale(view.dotProduct(delta))).length();
            try std.testing.expect(gap > r.bulbRadius(k) + 0.5);
        }
    }
}

test "Lantern's gulp climbs the neck and recoil trails the release" {
    const early = gulping(.{}, 0.3);
    const late = gulping(.{}, 0.6);
    try std.testing.expect(throatBulge(early, 0) > throatBulge(early, 0.67));
    try std.testing.expect(throatBulge(late, 0.67) > throatBulge(late, 0));
    const release = spat(.{});
    try std.testing.expectEqual(release, recoil(.{}, 0));
    const kick = recoil(.{}, 0.17);
    try std.testing.expect(kick.head.z < release.head.z - 0.4 and kick.throat == 0 and kick.drip > 0.5);
    try std.testing.expectEqual(rest(.{}), recoil(.{}, 1));
}

test "Mother Lantern's burrow stays fixed and unlit by hit flashes" {
    var normal = paper.Mesh{};
    defer normal.deinit();
    var hit = paper.Mesh{};
    defer hit.deinit();
    const pose = testPose(.rest);
    dress(pose, false, &normal);
    var turned = testPose(.{ .windup = .{ .move = .flash, .t = 1 } });
    turned.face = v(-1, 0, 0);
    dress(turned, true, &hit);
    var soil: usize = 0;
    for (normal.vertices.items, 0..) |vertex, i| {
        if (wardrobe.bandAt(vertex.uv.x) != Part.lantern_hole.band()) continue;
        try std.testing.expectEqualDeep(vertex, hit.vertices.items[i]);
        soil += 1;
    }
    try std.testing.expect(soil >= burrow_sides * 5 * 6);
}

test "Mother Lantern's claw and foot tips darken their own materials" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const pose = testPose(.rest);
    dress(pose, false, &mesh);
    const r = pose.rigged();
    const toe = legJoints(legs[0], turnOf(pose.face, pose.ground()), pose.gait.feet[0], r)[3];
    const tips = [_]V{
        pose.world(r.claw(0, 1)),
        pose.fixed(toe),
    };
    for (tips, [_]Part{ .lantern_claws, .lantern_legs }) |tip, part| {
        const base = wardrobe.hexColor(part.pigment(), 255);
        var found = false;
        for (mesh.vertices.items) |vertex| {
            if (vertex.p.distance(tip) > 0.01) continue;
            try std.testing.expectEqual(part.band(), wardrobe.bandAt(vertex.uv.x));
            inline for (.{ "r", "g", "b" }) |channel| {
                const value = @field(vertex.c, channel);
                const full = @field(base, channel);
                try std.testing.expect(value >= full / 2 and value < full);
            }
            found = true;
        }
        try std.testing.expect(found);
    }
}

test "dying Mother Lantern folds her claws, pulses slower and shelters a single larva after dark" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const expect = std.testing.expect;
    for ([_]f32{ -1, 1 }) |side| {
        const cue = Cue{ .tail = side };
        const held = swelling(cue, 1);
        const first = slain(cue, 0.73, held);
        try expect(first.claws[sideIndex(side)].y < first.claws[sideIndex(-side)].y);
        const still = slain(cue, settle_time, held);
        try std.testing.expectEqual(still, slain(cue, 30, held));
        try expect(still.head.y < 1 and still.droop == 1 and still.lids == 1);
        try expect(still.point()[1].x * side < still.tail[2].x * side);
        try expect(still.claws[0].distance(still.claws[1]) < 1.3);
        var last: f32 = 100;
        for ([_]f32{ 0.24, 0.93, 1.91, 3.27 }) |age| {
            const rig = slain(cue, age, held);
            try expect(rig.glow > 0.15 and rig.glow < last);
            last = rig.glow;
        }
        var pose = testPose(.rest);
        pose.rig = still;
        pose.slain = glow_out;
        try expect(pose.orphan(still) == null);
        for (pose.glows()) |light| try std.testing.expectEqual(@as(f32, 0), light.power);
        pose.slain = glow_out + 1.54;
        const nudge = pose.orphan(still).?;
        pose.slain = glow_out + 1.83;
        const pause = pose.orphan(still).?;
        const cheek = pose.world(fittedHead(still, pose.look).point(eyeCenter(-side)));
        try expect(nudge.mouth().distance(cheek) < pause.mouth().distance(cheek));
        pose.slain = settle_time;
        var looks = wardrobe.Looks{};
        looks.larva_eyes.red = 92;
        pose.look = Look.of(&looks, &.{}, .{});
        const child = pose.orphan(still).?;
        try std.testing.expectEqual(@as(u8, 92), child.eyes >> 16);
        try expect(child.pace == 0 and child.orphan.?.nest == 1);
        for ([_]f32{ 1.28, 1.54, 1.8, 2.25, 4.18, 5.26, settle_time }, 0..) |age, i| {
            pose.slain = age;
            pose.rig = slain(cue, age, held);
            pose.clock = @as(f32, @floatFromInt(i)) * 1.4;
            pose.look.recipe.head = if (side > 0) .heavy else .narrow;
            pose.look.recipe.neck = if (side > 0) .craning else .short;
            pose.look.recipe.antennae = .lush;
            dress(pose, false, &mesh);
            const bounds = pose.bounds();
            for (mesh.vertices.items) |vertex| try expect(bounds.contains(vertex.p));
        }
    }
}

test "Mother Lantern's drooped antennae stay above the ground with every head" {
    const still = slain(.{}, settle_time, swelling(.{}, 1));
    for (std.enums.values(@FieldType(gen.MotherLantern, "head"))) |head| {
        var look = Look{};
        look.recipe.head = head;
        const frame = fittedHead(still, look);
        for (eye_sides) |side| {
            const antenna = Antenna.of(side, still, look, 1.7);
            for (antenna.stalk()) |at| try std.testing.expect(frame.point(antenna.point(at)).y >= 0.09 - 1e-4);
        }
    }
}

test "Mother Lantern's antennae flick on their own at rest, take part in every attack and never jump or touch the ground" {
    const expect = std.testing.expect;
    const Tips = [2]V;
    const tipsOf = struct {
        fn at(r: Rig, clock: f32) !Tips {
            const head = fittedHead(r, .{});
            var out: Tips = undefined;
            for (&out, eye_sides) |*tip, side| {
                const antenna = Antenna.of(side, r, .{}, clock);
                for (antenna.stalk()) |spot| {
                    tip.* = head.point(antenna.point(spot));
                    if (spot[1] > 0) try expect(tip.y > 0.3);
                }
            }
            return out;
        }
    }.at;
    const tick = @import("sim_time.zig").tick;
    var flicks = [2]usize{ 0, 0 };
    var together: usize = 0;
    var last: ?[2]V = null;
    var quick = [2]bool{ false, false };
    for (0..@import("sim_time.zig").ticksOf(20)) |i| {
        const clock = @as(f32, @floatFromInt(i)) * tick;
        const now = [2]V{ feeling(clock, -1), feeling(clock, 1) };
        _ = try tipsOf(rest(.{ .clock = clock }), clock);
        if (last) |before| {
            var moving: usize = 0;
            for (now, before, &quick, &flicks) |a, b, *was, *count| {
                const speed = a.distance(b) / tick;
                try expect(speed < 40);
                const fast = speed > 4;
                if (fast and !was.*) count.* += 1;
                was.* = fast;
                moving += @intFromBool(fast);
            }
            together += @intFromBool(moving == 2);
        }
        last = now;
    }
    for (flicks) |count| try expect(count >= 8);
    try expect(together < 60);
    for (std.enums.values(Move)) |move| {
        const clock = 2.3;
        var swing: f32 = 0;
        for (0..11) |k| {
            const t = @as(f32, @floatFromInt(k)) / 10;
            for ([_]Beat{ .{ .windup = .{ .move = move, .t = t } }, .{ .recover = .{ .move = move, .t = t } } }) |beat| {
                const r = posed(.{ .clock = clock, .beat = beat }, rest(.{}));
                _ = try tipsOf(r, clock);
                for (r.feelers, rest(.{ .clock = clock }).feelers) |a, b| swing = @max(swing, a.distance(b));
            }
        }
        try expect(swing > 0.35);
    }
}

test "Mother Lantern's eye glows keep their distance from the eyes with every head" {
    var pose = testPose(.rest);
    var gaps: [eye_sides.len]?V = @splat(null);
    for (std.enums.values(@FieldType(gen.MotherLantern, "head"))) |head| {
        pose.look.recipe.head = head;
        const frame = fittedHead(pose.rigged(), pose.look);
        for (eye_sides, pose.glows()[bulbs.len..][0..eye_sides.len], &gaps) |side, glow, *gap| {
            const now = glow.at.subtract(pose.world(frame.point(eyeCenter(side))));
            if (gap.*) |first| try std.testing.expect(now.distance(first) < 1e-4) else gap.* = now;
        }
    }
}

test "Mother Lantern's bounds hold every vertex of every pose" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for (test_beats) |beat| {
        const pose = testPose(beat);
        dress(pose, false, &mesh);
        const bounds = pose.bounds();
        for (mesh.vertices.items) |vertex| try std.testing.expect(bounds.contains(vertex.p));
    }
}

test "each attack starts and ends where the pose beside it leaves off" {
    const cue = Cue{ .clock = 2.3 };
    for (std.enums.values(Move)) |move| {
        var landed = cue;
        landed.beat = .{ .windup = .{ .move = move, .t = 1 } };
        var after = cue;
        after.beat = .{ .recover = .{ .move = move, .t = 0 } };
        const a = posed(landed, rest(cue));
        const b = posed(after, rest(cue));
        for (a.claws ++ a.tail ++ .{ a.head, a.thorax }, b.claws ++ b.tail ++ .{ b.head, b.thorax }) |x, y| {
            try std.testing.expect(rl.math.vector3Distance(x, y) < 0.001);
        }
        for (a.feelers, b.feelers) |x, y| try std.testing.expect(x.distance(y) < 0.001);
        try std.testing.expectApproxEqAbs(a.swell, b.swell, 0.001);
        try std.testing.expectApproxEqAbs(a.glow, b.glow, 0.001);
        after.beat = .{ .recover = .{ .move = move, .t = 1 } };
        const settled = posed(after, rest(cue));
        for (settled.claws ++ settled.tail, rest(cue).claws ++ rest(cue).tail) |x, y| try std.testing.expect(rl.math.vector3Distance(x, y) < 0.001);
    }
}

test "the tail keeps its segment length as it rises, stabs and falls" {
    for (test_beats) |beat| {
        const joints = testPose(beat).rigged().tailJoints();
        try std.testing.expect(joints.len < joints.capacity());
        for (joints.constSlice()[0 .. joints.len - 1], joints.constSlice()[1..]) |a, b| {
            const gap = rl.math.vector3Distance(a, b);
            try std.testing.expect(gap <= tail_spacing + 0.001 and gap > 0.9 * tail_spacing);
        }
    }
}

test "the soft lantern rests on the floor and the swollen one hangs over her" {
    const soft = testPose(.{ .recover = .{ .move = .flash, .t = 0.5 } }).rigged();
    const full = testPose(.{ .windup = .{ .move = .flash, .t = 1 } }).rigged();
    for (0..bulbs.len) |i| {
        try std.testing.expect(soft.bulb(i).y - soft.bulbRadius(i) < 0.15 and soft.bulb(i).y > 0.2);
        try std.testing.expect(calc.lengthXZ(soft.bulb(i)) > hole_radius + 0.7);
        try std.testing.expect(full.bulbRadius(i) > 1.5 * soft.bulbRadius(i));
    }
    try std.testing.expect(calc.lengthXZ(full.lantern()) < 0.5);
}

test "the burrow slopes inward from a low lip at the solid edge" {
    for (0..32) |seed| {
        const map = Map{ .frame = frameOf(v(0, 0, 0), v(0, 0, 1)), .seed = seed };
        for (0..burrow_sides) |i| {
            const rim = Rim.section(map, i);
            try std.testing.expect(@abs(calc.lengthXZ(rim.lip) - hole_radius) < 0.12);
            try std.testing.expect(rim.lip.y > 0.12 and rim.lip.y < 0.4);
            try std.testing.expect(rim.apron.y < rim.skirt.y and calc.lengthXZ(rim.apron) > calc.lengthXZ(rim.skirt));
            try std.testing.expect(rim.skirt.y < rim.bank.y and rim.bank.y < rim.lip.y);
            try std.testing.expect(rim.lip.y > rim.wall.y and rim.wall.y > rim.throat.y);
            try std.testing.expect(calc.lengthXZ(rim.throat) < hole_radius);
        }
    }
}

test "she scrunches up with her eyes shut before the flash and opens them after it" {
    const calm = rest(.{});
    const early = posed(.{ .beat = .{ .windup = .{ .move = .flash, .t = 0.36 } } }, calm);
    const late = posed(.{ .beat = .{ .windup = .{ .move = .flash, .t = 1 } } }, calm);
    for ([_]Rig{ early, late }) |r| {
        try std.testing.expectApproxEqAbs(@as(f32, 1), r.lids, 1e-5);
        try std.testing.expect(r.head.y < calm.head.y - 0.8 and r.thorax.y < calm.thorax.y - 0.3);
    }
    for ([_]Move{ .snap, .sweep, .stab }) |move| {
        for (0..11) |i| try std.testing.expectEqual(@as(f32, 0), posed(.{ .beat = .{ .windup = .{ .move = move, .t = @as(f32, @floatFromInt(i)) / 10 } } }, calm).lids);
    }
    const spent = posed(.{ .beat = .{ .recover = .{ .move = .flash, .t = 1 } } }, calm);
    try std.testing.expectEqual(@as(f32, 0), spent.lids);
}

test "Mother Lantern's tells brighten while keeping most of the glow tint" {
    const glow = Part.lantern_bulbs.pigment();
    const base = wardrobe.hexColor(glow, 255);
    const peak = wardrobe.hexColor(tellColor(glow, 1), 255);
    try std.testing.expectEqual(glowColor(glow, 0.45), tellColor(glow, 0.45));
    try std.testing.expect(peak.r > base.r and peak.b > base.b);
    try std.testing.expect(peak.g - peak.r > (base.g - base.r) / 2);
}

test "every weapon smolders, then flares before its fast part, and only that weapon burns" {
    const calm = rest(.{});
    for ([_]Move{ .snap, .sweep, .stab }) |move| for ([_]f32{ -1, 1 }) |side| {
        const at = struct {
            fn level(m: Move, claw: f32, t: f32, held: Rig) [3]f32 {
                const e = posed(.{ .claw = claw, .beat = .{ .windup = .{ .move = m, .t = t } } }, held).edges;
                return .{ e.x, e.y, e.z };
            }
        }.level;
        const used: usize = if (move == .stab) 2 else sideIndex(side);
        const early = at(move, side, 0.2, calm);
        const ready = at(move, side, fastFrom(move), calm);
        for (early, ready, 0..) |a, b, i| {
            if (i != used) {
                try std.testing.expectEqual(@as(f32, 0), b);
                continue;
            }
            try std.testing.expect(a > 0 and a < 0.4);
            try std.testing.expectApproxEqAbs(@as(f32, 1), b, 1e-5);
        }
    };
}

test "every Generator row reshapes her and the same choices repeat exactly" {
    const pose = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1) };
    var base = paper.Mesh{};
    defer base.deinit();
    var edited = paper.Mesh{};
    defer edited.deinit();
    var repeat = paper.Mesh{};
    defer repeat.deinit();
    dress(pose, false, &base);
    for (gen.rows(.mother_lantern), 0..) |_, row| {
        var recipes = gen.Recipes{};
        recipes.step(.mother_lantern, row, true);
        var changed = pose;
        changed.look.recipe = recipes.mother_lantern;
        dress(changed, false, &edited);
        dress(changed, false, &repeat);
        try std.testing.expect(!std.mem.eql(u8, std.mem.sliceAsBytes(base.vertices.items), std.mem.sliceAsBytes(edited.vertices.items)));
        try std.testing.expectEqualSlices(paper.Vertex, edited.vertices.items, repeat.vertices.items);
        for (edited.vertices.items) |vertex| try std.testing.expect(changed.bounds().contains(vertex.p));
    }
}

test "her eyes and bulbs take the colors set in the editor" {
    var looks = wardrobe.Looks{};
    looks.lantern_bulbs.red = 240;
    looks.lantern_bulbs.green = 60;
    const look = Look.of(&looks, &.{}, .{});
    try std.testing.expectEqual(wardrobe.Part.lantern_eyes.pigment(), look.eyes);
    try std.testing.expect(look.glow >> 16 > 200 and (look.glow >> 8) & 0xff < 100);
}
