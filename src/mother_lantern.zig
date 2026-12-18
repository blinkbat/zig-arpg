const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const centipede = @import("twinned_centipede.zig");
const gen = @import("generation.zig");
const melee = @import("melee.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");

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
pub const corpse_hold: f32 = 5;
pub const fade_time: f32 = 1.1;
const collapse_time: f32 = 1.5;
pub const glow_out: f32 = 4.4;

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
    // Tell progress where the fast part starts.
    fast: f32 = 1,
    // Tell progress until which she turns and aims at the hero.
    aim: f32 = 0,
    // Tell progress where the weapon flares.
    commit: ?f32 = null,
    weapon: ?enum { claw, point } = null,
    // The widest angle in degrees between her facing and the hero for her to choose it.
    facing: f32 = 180,
    // Chosen by range and facing; the others follow rules of their own.
    regular: bool = false,
    // Recovery progress during which her soft tail or stuck point takes extra damage.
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
    // Progress through the tell, 0 to 1.
    windup: struct { move: Move, t: f32 },
    // Progress through the recovery, 0 to 1.
    recover: struct { move: Move, t: f32 },
    reeling,
    stunned,
    slain: f32,
};

pub const Cue = struct {
    beat: Beat = .rest,
    // The side the tail rests on and the side the striking claw is on.
    tail: f32 = 1,
    claw: f32 = 1,
    // Where the snap or stab lands, in her own frame.
    mark: V = v(0, 0, 3.2),
    // The heading the soft tail falls along, from straight ahead.
    lay: f32 = 1.3,
    clock: f32 = 0,
    // How hard she works at the slabs while nothing else holds her attention.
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
    flare: f32 = 0,
    breath: f32 = 0,
    brace: f32 = 0,
    slack: f32 = 0,
    // How full of goo her mouth is.
    throat: f32 = 0,
    // How brightly each weapon burns: left claw, right claw, tail point.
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

    pub fn lantern(r: Rig) V {
        return r.bulb(0).lerp(r.bulb(1), 0.5);
    }

    pub fn point(r: Rig) [2]V {
        const push = 0.72 * r.swell;
        return .{ along(r.tail[2], r.aimed(), point_base + push), along(r.tail[2], r.aimed(), lantern_length + push) };
    }

    fn curve(r: Rig, t: f32) V {
        const u = 1 - t;
        return tail_root.scale(u * u * u).add(r.tail[0].scale(3 * u * u * t)).add(r.tail[1].scale(3 * u * t * t)).add(r.tail[2].scale(t * t * t));
    }

    // Segments keep their length as the tail moves; whatever the curve has no room for stays down the hole.
    fn tailJoints(r: Rig) std.BoundedArray(V, max_joints) {
        const samples = 48;
        var points: [samples + 1]V = undefined;
        var lengths: [samples + 1]f32 = undefined;
        lengths[0] = 0;
        for (&points, 0..) |*at, i| {
            at.* = r.curve(@as(f32, @floatFromInt(i)) / samples);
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
        // The tail stays inside its control hull. Allow the full spike beyond its tip.
        var reach = @max(3, calc.lengthXZ(r.head) + 2, calc.lengthXZ(r.tail[2]) + lantern_length + 1);
        for (r.tail[0..2]) |point_at| reach = @max(reach, calc.lengthXZ(point_at) + 1);
        for (0..2) |i| {
            const bones = r.arm(i);
            const span = @max(calc.lengthXZ(bones.middle), calc.lengthXZ(bones.end));
            reach = @max(reach, span + claw_bend + 0.3);
        }
        return reach;
    }

    pub fn nodes(r: Rig) Nodes {
        var out = Nodes{};
        for (0..bulbs.len) |i| out.appendAssumeCapacity(.{ .pos = r.bulb(i), .radius = r.bulbRadius(i), .bulb = true });
        const spike = r.point();
        for (spike_samples) |t| out.appendAssumeCapacity(.{ .pos = spike[0].lerp(spike[1], t), .radius = lerp(0.17, 0.09, t) });
        const joints = r.tailJoints();
        for (joints.constSlice()[1..], 1..) |pos, i| out.appendAssumeCapacity(.{ .pos = pos, .radius = tailRadius(i) });
        return out;
    }

    fn twisted(r: Rig, at: V) V {
        return calc.Rotation.of(r.twist).yaw(at);
    }

    pub fn arm(r: Rig, i: usize) paper.TwoBone {
        return paper.twoBone(r.shoulderAt(i), r.claws[i], upper_arm, claw_length, r.elbows[i]);
    }

    fn shoulderAt(r: Rig, i: usize) V {
        return r.twisted(r.thorax.add(v(@as(f32, if (i == 0) -0.82 else 0.82), 0.2, 0.28)));
    }

    // The curved claw from its elbow, 0, to its tip, 1.
    pub fn claw(r: Rig, i: usize, t: f32) V {
        const bones = r.arm(i);
        const line = bones.end.subtract(bones.middle);
        const out = paper.orthogonal(r.elbows[i], normalize(line));
        const bend = bones.middle.lerp(bones.end, 0.45).add(out.scale(claw_bend));
        return quadratic(bones.middle, bend, bones.end, t);
    }

    // The whole arm: shoulder at -1, elbow at 0, claw tip at 1.
    pub fn reachAlong(r: Rig, i: usize, t: f32) V {
        if (t >= 0) return r.claw(i, t);
        return r.arm(i).middle.lerp(r.shoulderAt(i), -t);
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

    pub fn eye(r: Rig, side: f32) V {
        return r.headFrame().point(eyeCenter(side));
    }

    pub fn mouth(r: Rig) V {
        return r.headFrame().point(mouth_at);
    }
};

const mouth_at = v(0.02, -0.26, 0.74);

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

// The slabs let her twist only this far from where she was pinned.
pub const turn_limit: f32 = std.math.degreesToRadians(50);
const slab_gap: f32 = 0.5;

pub fn turnOf(face: V, rooted: V) f32 {
    return calc.wrapAngle(calc.yawOf(face) - calc.yawOf(rooted));
}

// Her arms work in the open ground between the side slabs, and only cross them when raised.
pub fn keepOffSlabs(r: *Rig, turn: f32) void {
    const left = slabs[0].angle + slab_gap;
    const right = slabs[slab_count - 1].angle - slab_gap;
    for (&r.claws, &r.elbows) |*claw_tip_at, *elbow| {
        const at = claw_tip_at.*;
        const angle = calc.yawOf(at);
        const pinned_angle = turn + angle;
        const off = (std.math.clamp(pinned_angle, left, right) - pinned_angle) * (1 - calc.ease(at.y, slab_height, slab_height + 0.8));
        if (off == 0) continue;
        claw_tip_at.* = heading(angle + off, calc.lengthXZ(at), at.y);
        elbow.* = rl.math.vector3RotateByAxisAngle(elbow.*, v(0, 1, 0), off);
    }
}

pub const toil_period: f32 = 9;
pub const toil_peak: f32 = 1.5;

// She pulls against the slabs, gives up and sinks with her light low, then props herself up again.
fn toil(clock: f32) struct { pull: f32, sag: f32 } {
    const t = @mod(clock, toil_period);
    return .{
        .pull = calc.ease(t, 0.2, toil_peak) * (1 - calc.ease(t, 2.1, 2.5)),
        .sag = calc.ease(t, 2.2, 3.1) * (1 - calc.ease(t, 5.0, 7.2)),
    };
}

pub fn toils(before: f32, after: f32) bool {
    return @floor((after - toil_peak) / toil_period) > @floor((before - toil_peak) / toil_period);
}

pub fn rest(cue: Cue) Rig {
    var r = poised(cue);
    if (cue.toil == 0) return r;
    const effort = toil(cue.clock);
    const pull = cue.toil * effort.pull;
    const sag = cue.toil * effort.sag;
    const shake = 0.057 * pull * @sin(cue.clock * 32);
    r.thorax = r.thorax.add(v(shake, 0.34 * pull - 0.42 * sag, 0.30 * pull + 0.1 * sag));
    r.head = r.head.add(v(1.6 * shake, 0.62 * pull - 0.95 * sag, 0.16 * pull + 0.22 * sag));
    r.pitch += 0.55 * sag - 0.28 * pull;
    r.roll *= 1 - 0.5 * pull;
    for (r.tail[1..], [_]f32{ 0.8, 1.15 }) |*at, share| at.* = at.add(v(shake, share * (0.35 * pull - 0.85 * sag), 0));
    r.brace = @max(r.brace, 0.7 * pull);
    r.eyes *= 1 + 0.25 * pull - 0.6 * sag;
    r.glow *= 1 + 0.5 * pull - 0.72 * sag;
    return r;
}

fn shudder(t: f32) f32 {
    return calc.ease(t, 0, 0.09) * (1 - calc.ease(t, 0.09, 0.72)) * @sin(33 * t);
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
    };
    // She props herself on the rim with the claw on the slab's side.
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
    return r;
}

fn cocked(cue: Cue) Rig {
    var r = sweeping(cue, 1);
    const i = sideIndex(cue.claw);
    r.claws[i] = heading(0.80 * sweep_arc * cue.claw, 4.0, 3.1);
    r.elbows[i] = v(0.5 * cue.claw, 1, -0.4);
    r.twist *= 0.42;
    r.head = v(-0.55 * cue.claw, 2.7, 0.95);
    r.roll = -0.2 * cue.claw;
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
    r.glow = 0.5;
    r.brace = 0.5;
    return r;
}

// She squeezes herself down around the charge, then the lantern swells over her.
fn swelling(cue: Cue, t: f32) Rig {
    const swell = calc.ease(t, 0.22, 1);
    const tremble = (0.25 + 0.75 * swell) * 0.105;
    var r = Rig.mix(rest(cue), scrunched(cue), calc.ease(t, 0, 0.36));
    const shiver = v(tremble * @sin(cue.clock * 43), 0.6 * tremble * @sin(cue.clock * 51), 0);
    r.thorax = r.thorax.add(shiver.scale(0.7));
    r.head = r.head.add(shiver);
    for (&r.claws) |*at| at.* = at.add(shiver);
    r.tail = .{
        v(0.5 * cue.tail, 4.2, -2.9),
        v(0.25 * cue.tail, 7.4, -2.3),
        v(tremble * @sin(cue.clock * 47), 5.7 + tremble * @sin(cue.clock * 39), -0.95),
    };
    r.aim = v(0, -0.22, 1);
    r.swell = swell;
    r.glow = 0.45 + 0.55 * swell;
    return r;
}

pub fn softBulbs(lay: f32) [bulbs.len]Node {
    const r = softened(.{ .lay = lay, .tail = if (lay < 0) -1 else 1 });
    var out: [bulbs.len]Node = undefined;
    for (&out, 0..) |*node, i| node.* = .{ .pos = r.bulb(i), .radius = r.bulbRadius(i), .bulb = true };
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
    r.flare = -0.7;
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
    r.lids = 0.45;
    r.slack = 1;
    r.flare = -0.5;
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
    r.throat = calc.ease(t, 0.05, 0.8);
    r.eyes = 1 + 0.3 * r.throat;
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
    return r;
}

const heaves = 3;

// She curls over her hole and pushes, and her light throbs with each push.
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
    r.lids = 0.5;
    r.brace = 0.9;
    return r;
}

// Head thrown back and both claws raised to what hangs from the ceiling.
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
    r.eyes = 1.5;
    r.glow = 0.55 + 0.25 * @sin(cue.clock * 9);
    return r;
}

// She heaves at the rocks that hold her, and they hold.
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
    return r;
}

fn slain(cue: Cue, age: f32, held: Rig) Rig {
    var r = softened(cue);
    r.breath = 0;
    r.roll = 0.24 * cue.tail;
    r.twist = -0.1 * cue.tail;
    r.thorax = v(0, 1.35, 1.1);
    r.head = v(0, 0.62, 2.2);
    r.pitch = 1.12;
    r.claws = .{ v(-1.75, 0.12, 2.3), v(1.85, 0.12, 2.0) };
    r.elbows = .{ v(-1, 0.6, -0.3), v(1, 0.6, -0.3) };
    const left = 1 - calc.ramp(age, 0, glow_out);
    const beat = 0.5 + 0.5 * @cos(tau * (1.5 * age - 0.13 * age * age));
    r.eyes = 0.5 * calc.ramp(left, 0.3, 1);
    const fallen = held.mix(r, calc.ease(age, 0.1, collapse_time));
    var out = fallen;
    out.glow = left * lerp(0.12, 0.8, beat);
    out.swell = fallen.swell;
    return out;
}

// A slow smolder while she readies the weapon, then a flare as she commits to it.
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
            .spit => Rig.mix(spat(cue), rest(cue), calc.ease(w.t, 0.25, 1)),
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

// What the Look editor sets beyond each part's material.
pub const Look = struct {
    recipe: gen.MotherLantern = .{},
    eyes: u24 = wardrobe.Part.lantern_eyes.pigment(),
    glow: u24 = wardrobe.Part.lantern_bulbs.pigment(),

    pub fn of(looks: *const wardrobe.Looks, cuts: *const wardrobe.Cuts, fitting: wardrobe.Fitting) Look {
        return .{
            .recipe = looks.generators.mother_lantern,
            .eyes = cuts.dyed(fitting, .lantern_eyes, looks),
            .glow = cuts.dyed(fitting, .lantern_bulbs, looks),
        };
    }
};

pub const Pose = struct {
    pos: V,
    face: V,
    look: Look = .{},
    // Which way she faced when the slabs came down; they and the hole never turn.
    rooted: ?V = null,
    rig: ?Rig = null,
    clock: f32 = 0,
    fate: u32 = 0,
    fitting: wardrobe.Fitting = .{},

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
        const far = [_]V{ r.tail[0], r.tail[1], r.point()[1], r.bulb(1), r.claws[0], r.claws[1], r.headFrame().point(v(-1.2, 3.2, 0)), r.headFrame().point(v(1.2, 3.4, 0)) };
        for (far) |at| radius = @max(radius, rl.math.vector3Distance(at, center) + 1.1);
        return .{ .center = p.pos.add(center), .radius = radius };
    }

    pub fn eyes(p: Pose) [2]V {
        const r = p.rigged();
        return .{ p.world(r.eye(-1)), p.world(r.eye(1)) };
    }

    // The lights she sheds: each bulb, each eye, each weapon, then her mouth.
    pub fn glows(p: Pose) [glow_count]Glow {
        const r = p.rigged();
        var out: [glow_count]Glow = undefined;
        for (0..bulbs.len) |i| out[i] = .{
            .at = p.world(r.bulb(i)),
            .color = p.look.glow,
            .power = resting_bulb_power * r.glow + 90 * r.swell * r.swell,
            .reach = 5.5 + 2.5 * r.glow + 9 * r.swell,
            .halo = r.bulbRadius(i) * 2.6,
            .casts = true,
        };
        for (eye_sides, 0..) |side, i| {
            const face = r.headFrame();
            out[bulbs.len + i] = .{
                .at = p.world(along(r.eye(side), face.z.add(face.x.scale(0.5 * side)), 0.45)),
                .color = p.look.eyes,
                .power = 1.5 * r.eyes * (1 - 0.85 * r.lids),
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
            .at = p.world(r.mouth()),
            .color = p.look.glow,
            .power = 26 * r.throat,
            .reach = 6,
            .halo = 0.5 + 0.9 * r.throat,
        };
        return out;
    }

    pub fn lantern(p: Pose) V {
        return p.world(p.rigged().lantern());
    }

    pub fn clawEdge(p: Pose, side: f32, fractions: [2]f32) [2]V {
        const i = sideIndex(side);
        const r = p.rigged();
        return .{ p.world(r.claw(i, fractions[0])), p.world(r.claw(i, fractions[1])) };
    }

    pub fn spike(p: Pose) [2]V {
        const ends = p.rigged().point();
        return .{ p.world(ends[0]), p.world(ends[1]) };
    }
};

pub const frameOf = melee.groundFrame;

pub const Map = struct {
    frame: paper.Frame,
    seed: usize = 0,
    wear: f32 = 1,
    facet_contrast: f32 = 1,
    pub const rod_sides = 5;

    pub fn point(m: Map, a: V) V {
        return m.frame.point(a);
    }

    pub fn uv(_: Map, band: wardrobe.Band, at: V) rl.Vector2 {
        return centipede.glowUv(band, at, wardrobe.own_glow);
    }

    pub fn noise(m: Map, i: usize) f32 {
        return scatter(i + 131 * m.seed);
    }

    fn grain(m: Map, i: usize) f32 {
        return lerp(0.5, m.noise(i), m.facet_contrast);
    }

    pub fn worn(m: Map, i: usize, amount: f32) f32 {
        return 1 + amount * m.wear * (m.noise(i) - 0.5);
    }
};
pub const Figure = paper.Figure(Map);
const Part = wardrobe.Part;

const claw_tip: u24 = 0x161a1b;
const antenna_rest: u24 = 0x2a3a38;
const pit: u24 = 0x07090a;
const ichor: u24 = 0x1d2d29;

const blend = wardrobe.blendHex;
const scatter = calc.scatter;

// A glow's own color at a brightness: dull when spent, its hue in the middle, near white at full.
pub fn glowColor(color: u24, level: f32) u24 {
    return if (level < 0.6) blend(paper.tintHex(color, 0.28), color, level / 0.6) else blend(color, blend(color, 0xffffff, 0.8), (level - 0.6) / 0.4);
}

pub fn framed(p: Figure, frame: paper.Frame) Figure {
    var q = p;
    q.map.frame = .{ .origin = p.map.frame.point(frame.origin), .x = p.map.frame.vector(frame.x), .y = p.map.frame.vector(frame.y), .z = p.map.frame.vector(frame.z) };
    return q;
}

// A frame at `a` whose z runs to `b` and whose y leans toward `up`.
fn linkFrame(a: V, b: V, up: V) paper.Frame {
    const z = normalize(b.subtract(a));
    const side = paper.basis(z, up, 0.97);
    return .{ .origin = a, .x = side.x, .y = side.y, .z = z };
}

pub const Slice = struct { at: V, w: f32, h: f32, shade: f32 = 1 };

// A faceted skin over cross-sections; every corner is a little off.
pub fn loft(p: Figure, slices: []const Slice, up: V, comptime sides: usize, color: u24, salt: usize, rough: f32) void {
    var previous: [sides]V = undefined;
    for (slices, 0..) |slice, j| {
        const ahead = slices[@min(j + 1, slices.len - 1)].at;
        const behind = slices[j -| 1].at;
        const z = normalize(ahead.subtract(behind));
        const y = paper.orthogonal(up, z);
        const x = cross(y, z);
        var ring = paper.section(sides, slice.at, x, y, slice.w, slice.h);
        for (&ring, 0..) |*at, i| at.* = slice.at.lerp(at.*, p.map.worn(salt + 13 * j + i, rough));
        if (j == 0) p.fan(slice.at, &ring, paper.tintHex(color, 0.5)) else for (0..sides) |i| {
            const k = (i + 1) % sides;
            const tint = lerp(1, slice.shade, 0.5 + 0.5 * p.map.facet_contrast);
            p.quad(previous[i], previous[k], ring[k], ring[i], paper.tintHex(color, tint * p.map.worn(salt + 29 * j + 3 * i, 0.30 * p.map.facet_contrast)));
        }
        if (j + 1 == slices.len) p.fan(slice.at, &ring, paper.tintHex(color, 0.5));
        previous = ring;
    }
}

pub const Blob = struct { center: V = v(0, 0, 0), radii: V, salt: usize, rough: f32 = 0.2, contrast: f32 = 0.2 };

pub fn blob(p: Figure, b: Blob, color: u24) void {
    const sides = 9;
    const rows = [_]struct { y: f32, r: f32 }{ .{ .y = -0.74, .r = 0.64 }, .{ .y = -0.22, .r = 0.98 }, .{ .y = 0.36, .r = 0.94 }, .{ .y = 0.82, .r = 0.55 } };
    var points: [rows.len][sides]V = undefined;
    for (&points, rows, 0..) |*row, shape, j| for (row, 0..) |*at, i| {
        const angle = (@as(f32, @floatFromInt(i)) + 0.5 * @as(f32, @floatFromInt(j % 2))) * tau / sides;
        const reach = shape.r * p.map.worn(b.salt + 13 * j + i, b.rough);
        at.* = b.center.add(v(@cos(angle) * b.radii.x * reach, shape.y * b.radii.y, @sin(angle) * b.radii.z * reach));
    };
    const bottom = b.center.subtract(v(0, b.radii.y, 0));
    const top = b.center.add(v(0, b.radii.y, 0));
    for (0..sides) |i| {
        const k = (i + 1) % sides;
        p.tri(bottom, points[0][i], points[0][k], paper.tintHex(color, 0.86 - b.contrast * (0.3 + p.map.grain(b.salt + i))));
        p.tri(top, points[rows.len - 1][k], points[rows.len - 1][i], paper.tintHex(color, 1.08 - b.contrast * p.map.grain(b.salt + 3 * i)));
        for (0..rows.len - 1) |j| {
            const height = 0.06 * @as(f32, @floatFromInt(rows.len - 2 - j));
            p.quad(points[j][i], points[j + 1][i], points[j + 1][k], points[j][k], paper.tintHex(color, 1.04 - height - b.contrast * p.map.grain(b.salt + 7 * i + 31 * j)));
        }
    }
}

fn crack(p: Figure, points: []const V, width: V, color: u24) void {
    for (points[0 .. points.len - 1], points[1..], 0..) |a, b, i| {
        const from = width.scale(0.35 + 0.9 * scatter(i + points.len));
        const to = width.scale(if (i + 2 == points.len) 0.1 else 0.35 + 0.9 * scatter(i + 1 + points.len));
        p.quad(a.subtract(from), a.add(from), b.add(to), b.subtract(to), color);
    }
}

fn leak(shell: Figure, glow: Figure, points: []const V, out: V, width: V, deep: u24, light: u24) void {
    crack(shell, points, width.scale(1.5), deep);
    var raised: [8]V = undefined;
    for (points, raised[0..points.len]) |at, *high| high.* = at.add(out.scale(0.012));
    crack(glow, raised[0..points.len], width.scale(0.3), light);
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

fn appendHead(p: Figure, r: Rig, look: Look, clock: f32) void {
    const bulk: f32 = switch (look.recipe.head) {
        .broad => 1,
        .narrow => 0.82,
        .heavy => 1.18,
    };
    var frame = r.headFrame();
    frame.x = frame.x.scale(bulk);
    if (look.recipe.head == .heavy) frame.y = frame.y.scale(1.08);
    const q = framed(p, frame);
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
    appendFracture(shell, .{ .rings = &rings }, color);
    for ([_]f32{ -1, 1 }) |side| {
        const i = sideIndex(side);
        const socket = framed(q, .{
            .origin = eyeCenter(side),
            .x = normalize(v(0.80, -0.20 * side, -0.58 * side)),
            .y = normalize(v(0.26 * side, 0.96, 0.02)),
            .z = normalize(v(0.58 * side, 0.02, 0.80)),
        });
        const radii = if (side < 0) v(0.25, 0.45, 0.18) else v(0.31, 0.53, 0.21);
        blob(socket.painted(.lantern_head), .{ .center = v(0, 0, -0.06), .radii = v(radii.x + 0.07, radii.y + 0.09, radii.z), .salt = 5 + 8 * i, .rough = 0.14 }, paper.tintHex(color, 0.58));
        const level = if (side < 0) 0.45 * r.eyes else 0.6 * r.eyes;
        const open = v(radii.x, radii.y * lerp(1, 0.09, r.lids), radii.z * lerp(1, 1.12, r.lids));
        const squint = 0.5 * side * r.lids;
        const slit = framed(socket, .{ .x = v(@cos(squint), @sin(squint), 0), .y = v(-@sin(squint), @cos(squint), 0), .z = v(0, 0, 1) });
        blob(slit.banded(wardrobe.eye_glow_band), .{ .center = v(0, 0, 0.03), .radii = open, .salt = 17 + 8 * i, .rough = 0.08, .contrast = 0.42 }, glowColor(look.eyes, level * (1 - 0.35 * r.lids)));
        if (r.lids > 0) {
            const shut = calc.ease(r.lids, 0, 1);
            for ([_]f32{ -1, 1 }) |half| blob(slit.painted(.lantern_head), .{
                .center = v(0, half * radii.y * lerp(0.98, 0.50, shut), 0.02),
                .radii = v(radii.x * 1.06, radii.y * 0.50 * shut, radii.z * lerp(0.6, 1.08, shut)),
                .salt = 60 + 8 * i,
                .rough = 0.12,
            }, paper.tintHex(color, if (half > 0) 1.0 else 0.8));
            for ([_]f32{ -0.5, 0, 0.5 }) |spread| {
                const reach = 0.12 + 0.20 * shut;
                const corner = v(side * radii.x * 1.02, spread * 0.34, radii.z * 0.72);
                const crease = [_]V{ corner, corner.add(v(side * reach * 0.7, spread * reach, -0.10)) };
                crack(slit.plain(), &crease, v(0, 0.030 * shut, 0), paper.tintHex(color, 0.3));
            }
        }
        appendAntenna(q, side, r, look, clock);
    }
    if (r.throat > 0) {
        const goo = q.banded(wardrobe.eye_glow_band);
        const full = r.throat;
        blob(goo, .{ .center = mouth_at.add(v(0, -0.06 * full, 0.05 * full)), .radii = v(0.44, 0.36, 0.34).scale(full), .salt = 47, .rough = 0.3, .contrast = 0.22 }, glowColor(look.glow, 0.55 + 0.35 * full));
        for ([_]f32{ -0.17, 0.02, 0.19 }, 0..) |x, i| {
            const from = mouth_at.add(v(x * full, -0.14 * full, 0.10 * full));
            const sag = full * (0.22 + 0.14 * @sin(clock * 5 + 2.1 * @as(f32, @floatFromInt(i))));
            goo.rod(from, from.add(v(0, -sag, 0.02)), 0.05 * full, 0.018 * full, glowColor(look.glow, 0.5));
        }
    }
}

const Plate = struct {
    rings: *const [head_rows.len][crown_sides]V,

    const Spot = struct {
        p: V,
        n: V,

        fn off(s: Spot, side: V, height: f32) V {
            return s.p.add(side).add(s.n.scale(height));
        }
    };

    // A point on the head's own facets. The first coordinate counts sides round from her left, the second counts rows up.
    fn at(plate: Plate, spot: [2]f32) Spot {
        const i: usize = @intFromFloat(spot[0]);
        const j: usize = @min(@as(usize, @intFromFloat(spot[1])), head_rows.len - 2);
        const s = spot[0] - @as(f32, @floatFromInt(i));
        const t = spot[1] - @as(f32, @floatFromInt(j));
        const a = plate.rings[j][i % crown_sides];
        const b = plate.rings[j][(i + 1) % crown_sides];
        const c = plate.rings[j + 1][(i + 1) % crown_sides];
        const d = plate.rings[j + 1][i % crown_sides];
        const across = if (s >= t) b.subtract(a) else c.subtract(d);
        const up = if (s >= t) c.subtract(b) else d.subtract(a);
        const normal = normalize(rl.math.vector3CrossProduct(across, up));
        const p = a.add(across.scale(s)).add(up.scale(t));
        return .{ .p = p, .n = if (rl.math.vector3DotProduct(normal, v(p.x, 0.2 * (p.y - 0.4), p.z - 0.1)) < 0) normal.scale(-1) else normal };
    }
};

const Split = struct { path: []const [2]f32, width: f32 };
const chip_at = [2]f32{ 3.98, 4.75 };
const splits = [_]Split{
    .{ .width = 0.020, .path = &.{ chip_at, .{ 3.82, 4.15 }, .{ 3.86, 3.65 }, .{ 3.60, 3.05 }, .{ 3.62, 2.50 } } },
    .{ .width = 0.011, .path = &.{ .{ 3.82, 4.15 }, .{ 3.40, 4.05 }, .{ 3.08, 3.66 } } },
};

// The slab that fell on her chipped her brow and split the shell below it.
fn appendFracture(shell: Figure, plate: Plate, color: u24) void {
    for (splits, 0..) |split, k| appendSplit(shell, plate, split, color, 40 * k);
    const sides = 6;
    var rim: [sides]V = undefined;
    const middle = plate.at(chip_at);
    for (&rim, 0..) |*at, i| {
        const angle = tau * @as(f32, @floatFromInt(i)) / sides;
        const reach = 0.6 + 0.6 * scatter(611 + i);
        at.* = plate.at(.{ chip_at[0] + 0.14 * reach * @cos(angle), chip_at[1] + 0.18 * reach * @sin(angle) }).off(v(0, 0, 0), 0.012);
    }
    for (0..sides) |i| facet(shell, middle.off(v(0, 0, 0), 0.006), &.{ rim[i], rim[(i + 1) % sides] }, middle.n, paper.tintHex(color, 0.81 + 0.07 * scatter(670 + i)));
}

// Two points make one triangle with the middle, more close into a fan.
fn facet(p: Figure, middle: V, points: []const V, out: V, color: u24) void {
    for (0..if (points.len == 2) 1 else points.len) |i| {
        const a = points[i];
        const b = points[(i + 1) % points.len];
        const side = cross(a.subtract(middle), b.subtract(middle));
        if (rl.math.vector3DotProduct(side, out) >= 0) p.tri(middle, a, b, color) else p.tri(middle, b, a, color);
    }
}

fn appendSplit(shell: Figure, plate: Plate, split: Split, color: u24, salt: usize) void {
    const steps = 5;
    var spots: [steps * 8 + 1]Plate.Spot = undefined;
    var widths: [steps * 8 + 1]f32 = undefined;
    const pieces = split.path.len - 1;
    const count = pieces * steps + 1;
    for (spots[0..count], widths[0..count], 0..) |*spot, *width, i| {
        const piece = @min(i / steps, pieces - 1);
        const t = @as(f32, @floatFromInt(i - piece * steps)) / steps;
        const from = split.path[piece];
        const to = split.path[piece + 1];
        const held = i % steps == 0;
        const stray = if (held) 0 else 0.17 * (scatter(salt + 7 * i) - 0.5);
        const run = [2]f32{ to[0] - from[0], to[1] - from[1] };
        spot.* = plate.at(.{ lerp(from[0], to[0], t) + stray * run[1], lerp(from[1], to[1], t) - stray * run[0] });
        const gone = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(count - 1));
        width.* = split.width * @sqrt(1 - gone) * (0.55 + 0.75 * scatter(salt + 3 * i + 1));
    }
    for (spots[0 .. count - 1], spots[1..count], widths[0 .. count - 1], widths[1..count]) |a, b, wide, narrow| {
        const along_it = normalize(b.p.subtract(a.p));
        const left = normalize(rl.math.vector3CrossProduct(a.n, along_it));
        const right = normalize(rl.math.vector3CrossProduct(b.n, along_it));
        strip(shell, a.off(left.scale(-0.5 * wide), 0.010), a.off(left.scale(0.5 * wide), 0.010), b.off(right.scale(0.5 * narrow), 0.010), b.off(right.scale(-0.5 * narrow), 0.010), paper.tintHex(color, 0.72));
    }
}

fn strip(p: Figure, a: V, b: V, c: V, d: V, color: u24) void {
    p.tri(a, b, c, color);
    p.tri(a, c, d, color);
    p.tri(a, c, b, color);
    p.tri(a, d, c, color);
}

fn leakColor(look: Look, r: Rig, clock: f32) u24 {
    return glowColor(look.glow, (0.09 + 0.025 * @sin(clock * 1.7)) * calc.ramp(r.glow, 0, 0.2));
}

const Stroke = struct { from: [2]f32, to: [2]f32 };

// The stalks and the hairs that wisp in from them, as drawn: outward, then up, from each horn of the brow.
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
    const scale: f32 = 0.76;

    // Bends the flat drawing: the far ends trail behind and drift more.
    fn point(a: Antenna, at: [2]f32) V {
        const reach = 0.36 * at[1];
        const drift = reach * reach * (0.10 * @sin(a.clock * 1.1 + 1.4 * a.side) + 0.05 * @sin(a.clock * 2.7 + at[0] + a.side));
        const x = at[0] * (1 + 0.28 * a.flare) + drift;
        return a.root.add(v(x * a.side, at[1] * (1 + 0.06 * a.flare), -0.16 * reach * reach + 0.5 * drift - 0.10 * @abs(at[0])).scale(scale));
    }
};

fn appendAntenna(p: Figure, side: f32, r: Rig, look: Look, clock: f32) void {
    const antenna = Antenna{ .root = v(0.66 * side, if (side < 0) 1.24 else 1.28, 0.10), .side = side, .flare = r.flare, .clock = clock };
    const stalk: []const [2]f32 = if (side < 0) &sweeping_stalk else &forked_stalk;
    const hairs: []const Stroke = if (side < 0) &sweeping_hairs else &forked_hairs;
    const q = p.painted(.lantern_antennae);
    const color = Part.lantern_antennae.pigment();
    for (stalk[0 .. stalk.len - 1], stalk[1..], 0..) |a, b, i| {
        const from = 1 - @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(stalk.len));
        const to = 1 - @as(f32, @floatFromInt(i + 1)) / @as(f32, @floatFromInt(stalk.len));
        q.rod(antenna.point(a), antenna.point(b), 0.022 + 0.078 * from, 0.022 + 0.078 * to, paper.tintHex(color, q.map.worn(500 + i, 0.08)));
    }
    const lit = r.flare > 0;
    const hair_figure = if (lit) p.banded(wardrobe.eye_glow_band) else q;
    const hair_color = if (lit) blend(antenna_rest, glowColor(look.glow, 1), r.flare) else paper.tintHex(color, 1.35);
    for (hairs, 0..) |hair, i| {
        if (look.recipe.antennae == .sparse and i % 2 == 1) continue;
        appendHair(hair_figure, antenna, hair, hair_color, 0);
        if (look.recipe.antennae == .lush) appendHair(hair_figure, antenna, hair, hair_color, 0.17);
    }
}

// Rises off the stalk, then curls in toward the other antenna.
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
        p.rod(antenna.point(last), antenna.point(next), lerp(0.052, 0.012, t - 0.2), lerp(0.052, 0.012, t), color);
        last = next;
    }
}

fn bladeSlice(r: Rig, i: usize, t: f32, heft: f32) Slice {
    const belly = std.math.pow(f32, calc.arch(@min(1, (t + 0.04) / 0.84)), 1.15);
    const whisker = 0.052 * (1 - calc.ramp(t, 0.72, 1)) + 0.004;
    return .{
        .at = r.claw(i, t),
        .w = @max(whisker, heft * 0.15 * belly),
        .h = @max(whisker, heft * 0.35 * belly) + 0.06 * (1 - calc.ramp(t, 0, 0.12)),
        .shade = 0.92 + 0.34 * t,
    };
}

// Light creeps up a weapon from its tip as she readies it.
fn appendHeat(p: Figure, slices: []Slice, level: f32, up: V, look: Look) void {
    for (slices) |*slice| {
        slice.w = 1.12 * slice.w + 0.022;
        slice.h = 1.12 * slice.h + 0.022;
        slice.shade = 1;
    }
    loft(p.banded(wardrobe.eye_glow_band), slices, up, 6, glowColor(look.glow, 0.45 + 0.55 * level), 940, 0);
}

fn appendClaw(p: Figure, r: Rig, i: usize, look: Look) void {
    const shoulder = r.shoulderAt(i);
    const bones = r.arm(i);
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
    // Knobs stand off the joint, one of them broken to a spur.
    const away = paper.orthogonal(r.elbows[i], normalize(bones.end.subtract(bones.middle)));
    const across = cross(away, normalize(bones.end.subtract(bones.middle)));
    blob(q, .{ .center = bones.middle, .radii = v(0.24, 0.25, 0.24), .salt = salt + 20, .rough = 0.4 }, paper.tintHex(color, 1.1));
    blob(q, .{ .center = bones.middle.add(away.scale(0.20)).add(across.scale(0.10)), .radii = v(0.14, 0.13, 0.14), .salt = salt + 30, .rough = 0.4 }, paper.tintHex(color, 1.22));
    q.rod(bones.middle.subtract(across.scale(0.1)), bones.middle.add(away.scale(0.40)).subtract(across.scale(0.16)), 0.11, 0.012, paper.tintHex(color, 1.3));
    const pieces = 11;
    var slices: [pieces + 1]Slice = undefined;
    for (&slices, 0..) |*slice, k| {
        const t = @as(f32, @floatFromInt(k)) / pieces;
        slice.* = bladeSlice(r, i, t, heft);
        if (q.map.noise(salt + 40 + k) > 0.80) slice.h *= 0.80;
    }
    const tip_from = 8;
    loft(q, slices[0 .. tip_from + 1], away, 6, color, salt + 50, 0.22);
    loft(q, slices[tip_from..], away, 5, claw_tip, salt + 60, 0);
    const hot = if (i == 0) r.edges.x else r.edges.y;
    if (hot > 0) {
        var heat: [7]Slice = undefined;
        for (&heat, 0..) |*slice, k| slice.* = bladeSlice(r, i, lerp(1 - 0.85 * hot, 1, @as(f32, @floatFromInt(k)) / (heat.len - 1)), heft);
        appendHeat(p, &heat, hot, away, look);
    }
}

fn appendTail(p: Figure, r: Rig, look: Look) void {
    const joints = r.tailJoints();
    const links = joints.constSlice();
    const shell = p.painted(.lantern_tail);
    const color = Part.lantern_tail.pigment();
    const heft: f32 = if (look.recipe.tail == .gaunt) 0.72 else 1;
    const per: usize = if (look.recipe.tail == .ringed) 2 else 4;
    var first: usize = 0;
    var number: usize = 0;
    // Counted from the lantern, so each plate stays itself as the tail slides in and out of the hole.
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
        // The plate nearer the hole sleeves the one it carries.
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
    const glow = p.banded(wardrobe.eye_glow_band);
    const bright = glowColor(look.glow, r.glow);
    const frame = linkFrame(r.tail[2], r.point()[1], v(0, 0.3, 1));
    const size: f32 = if (look.recipe.bulbs == .swollen) 1.22 else 1;
    const lumps: usize = if (look.recipe.bulbs == .lumpy) 4 else 0;
    for (0..bulbs.len) |k| {
        const at = r.bulb(k);
        const radius = r.bulbRadius(k) * size;
        const q = framed(glow, frame.at(at));
        const dim = paper.tintHex(bright, if (k == 0) 1 else 0.84);
        blob(q, .{ .center = v(0.04, 0.03, 0), .radii = v(radius * 1.04, radius * 0.90, radius * 0.90), .salt = 71 + 29 * k, .rough = 0.12, .contrast = 0.24 }, dim);
        for (0..lumps) |n| {
            const angle = (@as(f32, @floatFromInt(n)) + 0.9 * q.map.noise(n + 7 * k)) * tau / @as(f32, @floatFromInt(lumps));
            const out = v(@cos(angle), @sin(angle), 0.9 * (q.map.noise(n + 11 * k) - 0.5));
            blob(q, .{ .center = out.scale(radius * 0.74), .radii = v(1, 0.9, 1.05).scale(radius * (0.22 + 0.30 * q.map.noise(n + 5 * k))), .salt = 97 + 13 * n, .rough = 0.3, .contrast = 0.40 }, paper.tintHex(dim, 0.80 + 0.26 * q.map.grain(n + 3 + k)));
        }
    }
    const neck = r.tail[2];
    const aim = r.aimed();
    const waist = r.bulb(0).lerp(r.bulb(1), 0.52);
    loft(shell, &.{ .{ .at = neck, .w = 0.23, .h = 0.22 }, .{ .at = along(neck, aim, 0.14), .w = 0.19, .h = 0.20 } }, v(0, 0.3, 1), 7, color, 890, 0.2);
    loft(shell, &.{ .{ .at = waist.subtract(aim.scale(0.12)), .w = 0.16, .h = 0.17 }, .{ .at = waist.add(aim.scale(0.12)), .w = 0.17, .h = 0.15 } }, v(0, 0.3, 1), 7, color, 895, 0.2);
    const spike = r.point();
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

// The slabs hold her lower body where it was crushed, so only the top of the column follows her turn.
const crushed = v(0.46, 1.02, -0.10);

const Column = struct {
    top: V,

    fn of(r: Rig, turn: f32) Column {
        return .{ .top = calc.Rotation.of(turn).yaw(v(r.thorax.x, r.thorax.y - 0.42, r.thorax.z - 0.22)) };
    }

    fn center(column: Column, t: f32) V {
        return quadratic(v(-0.06, -0.50, -0.34), crushed, column.top, t);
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
        const caved = 1 - 0.10 * calc.window(t, 0.1, 0.3, 0.5, 0.8);
        loft(pale, &.{
            .{ .at = a.subtract(reach.scale(0.10)).add(tilt), .w = width * 0.84 * caved, .h = width * 0.84 },
            .{ .at = a.add(reach.scale(0.48)), .w = width * 1.05 * caved, .h = width * 1.03, .shade = 0.70 + 0.06 * t },
            .{ .at = b.add(reach.scale(0.06)).subtract(tilt), .w = width * 0.84 * caved, .h = width * 0.82, .shade = 1.02 + 0.06 * t },
        }, v(0.1, 0, -1), 11, color, 930 + 37 * i, 0.13);
    }
}

fn stoneFigure(p: Figure) Figure {
    var rock = p;
    rock.flash = false;
    return rock.painted(.lantern_slabs);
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
    const stone = stoneFigure(shell);
    const rock = Part.lantern_slabs.pigment();
    blob(stone, .{ .center = v(-0.56, 0.76, -0.18), .radii = v(0.24, 0.17, 0.21), .salt = 211, .rough = 0.5 }, rock);
    blob(stone, .{ .center = v(-0.24, 0.80, -0.38), .radii = v(0.15, 0.11, 0.14), .salt = 223, .rough = 0.5 }, paper.tintHex(rock, 0.8));
    const tear = [_]V{ v(-0.82, 0.34, 0.56), v(-0.62, 0.16, 0.80), v(-0.68, -0.04, 0.80), v(-0.42, -0.20, 0.94), v(-0.44, -0.46, 0.82) };
    crack(chest, &tear, v(0.018, 0.011, 0.007), paper.tintHex(color, 0.69));
    // Scratches scored across the chest.
    for (0..3) |i| {
        const x = 0.18 + 0.15 * @as(f32, @floatFromInt(i));
        const mark = [_]V{ v(x, 0.14, 1.0), v(x + 0.05, -0.02, 0.99), v(x + 0.13, -0.16, 0.93) };
        crack(chest, &mark, v(0.009, 0, 0), paper.tintHex(color, 0.81));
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
        const width = lerp(0.50, 0.33, t) * pale.map.worn(1010 + i, 0.2);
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
    .{ .angle = -1.12, .reach = 2.34, .knee = 1.85, .crook = 0.20 },
    .{ .angle = -0.52, .reach = 2.12, .knee = 1.25, .crook = -0.18 },
    .{ .angle = 0.36, .reach = 2.20, .knee = 1.55, .crook = 0.18 },
    .{ .angle = 0.94, .reach = 2.14, .knee = 1.15, .crook = -0.20 },
    .{ .angle = 1.46, .reach = 2.36, .knee = 1.95, .crook = -0.16 },
};
const leg_sway: f32 = 0.22;
const leg_steps = 48.0;

// Her crushed hips cannot follow a turn, so the free feet only shuffle toward it, one at a time.
fn footing(facing: f32, i: usize) struct { angle: f32, lift: f32 } {
    const turn = leg_sway * @sin(facing);
    const stride = tau / leg_steps;
    const phase = @mod(0.37 * @as(f32, @floatFromInt(i)), 1);
    const progress = turn / stride + phase;
    const whole = @floor(progress);
    const step = progress - whole;
    return .{ .angle = (whole + calc.ease(step, 0.62, 1) - phase) * stride, .lift = calc.arch(calc.ramp(step, 0.62, 1)) };
}

fn legHeft(look: Look) f32 {
    return switch (look.recipe.legs) {
        .thick => 1.2,
        .spindly => 0.66,
        .massive => 1.6,
    };
}

fn appendLeg(p: Figure, leg: Leg, angle: f32, lift: f32, r: Rig, heft: f32, salt: usize) void {
    const tense = r.brace - r.slack;
    const hip = heading(angle + 0.5 * leg.crook, 0.86, -0.05 + 0.12 * tense);
    const knee = heading(angle + leg.crook, 0.72 * leg.reach + 0.12 * r.slack, leg.knee * (1 + 0.14 * tense) + 0.22 * lift);
    const shin = heading(angle + 0.3 * leg.crook, leg.reach * 0.97, 0.62 + 0.12 * tense + 0.2 * lift);
    const toe = heading(angle, leg.reach + 0.10 * r.slack, 0.005 + 0.2 * lift);
    appendShank(p, .{ hip, knee, shin, toe }, heft, salt);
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
    loft(p.plain(), &.{
        .{ .at = joints[2].lerp(joints[1], 0.06), .w = 0.11 * heft, .h = 0.12 * heft },
        .{ .at = joints[3], .w = 0.006, .h = 0.006 },
    }, up, 5, claw_tip, salt + 80, 0.1);
}

// A leg caught under a slab: where it passes beneath, across the slab's width, and which way its end drags.
const Pinned = struct { slab: usize, across: f32, drag: f32, heft: f32, phase: f32 };
const pinned_legs = [_]Pinned{
    .{ .slab = 0, .across = 0.62, .drag = 0.55, .heft = 1.05, .phase = 0.4 },
    .{ .slab = 0, .across = -0.42, .drag = 0.10, .heft = 0.85, .phase = 2.9 },
    .{ .slab = 1, .across = 0.30, .drag = 0.34, .heft = 0.8, .phase = 4.6 },
    .{ .slab = 2, .across = -0.58, .drag = -0.58, .heft = 1, .phase = 1.7 },
    .{ .slab = 2, .across = 0.45, .drag = 0.22, .heft = 0.75, .phase = 5.5 },
};

// A weak spasm every few seconds that never gets the leg anywhere.
fn twitch(clock: f32, phase: f32) f32 {
    const beat = @mod(clock + phase, 3.7);
    return calc.window(beat, 0, 0.10, 0.12, 0.55) + 0.6 * calc.window(beat, 0.62, 0.70, 0.72, 1.3);
}

const PinnedPath = struct {
    hip: V,
    knee: V,
    crushed: [4]V,
    knuckle: V,
    shin: V,
    toe: V,

    fn of(leg: Pinned, r: Rig, clock: f32) PinnedPath {
        const slab = slabs[leg.slab];
        const base = heading(slab.angle, slab_reach, 0);
        const out = heading(slab.angle, 1, 0);
        const across = v(out.z, 0, -out.x);
        const jerk = twitch(clock, leg.phase) * calc.ramp(r.eyes, 0, 0.3);
        const at = struct {
            base: V,
            out: V,
            across: V,
            fn at(f: @This(), side: f32, reach: f32, height: f32) V {
                return f.base.add(f.across.scale(side)).add(f.out.scale(reach)).add(v(0, height, 0));
            }
        }{ .base = base, .out = out, .across = across };
        const lane = leg.across * slab.width;
        return .{
            .hip = heading(slab.angle + 0.12 * leg.across, 0.80, -0.05),
            .knee = at.at(0.7 * lane, -0.86, 0.66 + 0.10 * (r.brace - r.slack) + 0.05 * jerk),
            .crushed = .{ at.at(lane, -0.40, 0.09), at.at(lane, -0.14, 0.05), at.at(lane + 0.1 * leg.drag, 0.24, 0.05), at.at(lane + 0.22 * leg.drag, 0.46, 0.085) },
            .knuckle = at.at(lane + 0.62 * leg.drag, 0.82, 0.25 + 0.10 * jerk),
            .shin = at.at(lane + (1.25 + 0.10 * jerk) * leg.drag, 1.12, 0.13 + 0.16 * jerk),
            .toe = at.at(lane + (1.95 + 0.22 * jerk) * leg.drag, 1.16 - 0.06 * jerk, 0.012 + 0.05 * jerk),
        };
    }
};

fn appendPinned(p: Figure, leg: Pinned, r: Rig, clock: f32, heft: f32, salt: usize) void {
    const path = PinnedPath.of(leg, r, clock);
    const q = p.painted(.lantern_legs);
    const color = Part.lantern_legs.pigment();
    const up = v(0.1, 1, 0.2);
    const h = heft * leg.heft;
    const flat = path.crushed;
    const spill = flat[3].lerp(path.knuckle, 0.2);
    var pool: [9]V = undefined;
    for (&pool, 0..) |*at, i| at.* = v(spill.x, 0.018, spill.z).add(heading(@as(f32, @floatFromInt(i)) * tau / pool.len, 0.62 * p.map.worn(salt + i, 0.9), 0));
    p.plain().fan(v(spill.x, 0.018, spill.z), &pool, ichor);
    loft(q, &.{
        .{ .at = path.hip, .w = 0.17 * h, .h = 0.18 * h },
        .{ .at = path.hip.lerp(path.knee, 0.5), .w = 0.20 * h, .h = 0.21 * h, .shade = 0.9 },
        .{ .at = path.knee, .w = 0.13 * h, .h = 0.13 * h, .shade = 1.1 },
    }, up, 6, color, salt, 0.26);
    loft(q, &.{
        .{ .at = path.knee, .w = 0.14 * h, .h = 0.14 * h },
        .{ .at = flat[0], .w = 0.20 * h, .h = @min(0.085, 0.10 * h), .shade = 0.9 },
        .{ .at = flat[1], .w = 0.34 * h, .h = 0.045, .shade = 0.6 },
        .{ .at = flat[2], .w = 0.36 * h, .h = 0.045, .shade = 0.66 },
        .{ .at = flat[3], .w = 0.19 * h, .h = @min(0.08, 0.10 * h), .shade = 0.95 },
        .{ .at = path.knuckle, .w = 0.105 * h, .h = 0.11 * h, .shade = 1.15 },
    }, up, 6, color, salt + 40, 0.34);
    loft(q, &.{
        .{ .at = path.knuckle, .w = 0.115 * h, .h = 0.12 * h },
        .{ .at = path.shin, .w = 0.085 * h, .h = 0.085 * h, .shade = 0.9 },
    }, up, 6, color, salt + 60, 0.26);
    loft(p.plain(), &.{
        .{ .at = path.shin.lerp(path.knuckle, 0.08), .w = 0.095 * h, .h = 0.10 * h },
        .{ .at = path.toe, .w = 0.006, .h = 0.006 },
    }, up, 5, claw_tip, salt + 80, 0.1);
    for (0..4) |i| {
        const angle = p.map.noise(salt + i) * tau;
        const size = 0.06 + 0.06 * p.map.noise(salt + 5 + i);
        const at = flat[2].lerp(flat[3], p.map.noise(salt + 9 + i)).add(heading(angle, 0.26 + 0.20 * p.map.noise(salt + 13 + i), 0.02));
        blob(q, .{ .center = at, .radii = v(size * 1.3, size * 0.4, size * 0.8), .salt = salt + 90 + i, .rough = 0.7 }, paper.tintHex(color, 0.7 + 0.5 * p.map.grain(salt + 17 + i)));
    }
}

fn appendHole(p: Figure) void {
    const sides = 22;
    var lip: [sides]V = undefined;
    var edge: [sides]V = undefined;
    var dark: [sides]V = undefined;
    for (&lip, &edge, &dark, 0..) |*outer, *middle, *inner, i| {
        const angle = (@as(f32, @floatFromInt(i)) + 0.8 * (p.map.noise(i) - 0.5)) * tau / sides;
        const ragged = 1 + 0.06 * @sin(2 * angle + 0.7) + 0.045 * @sin(3 * angle + 2.1) + 0.16 * (p.map.noise(i + 40) - 0.5);
        outer.* = heading(angle, (hole_radius + 0.10 + 0.28 * p.map.noise(i + 50)) * ragged, 0.012);
        middle.* = heading(angle, (hole_radius - 0.06) * ragged, 0.05 + 0.13 * p.map.noise(i + 55));
        inner.* = heading(angle, (hole_radius - 0.20) * ragged, 0.03);
    }
    const q = p.painted(.lantern_hole);
    const earth = Part.lantern_hole.pigment();
    for (0..sides) |i| {
        const k = (i + 1) % sides;
        q.quad(lip[i], lip[k], edge[k], edge[i], paper.tintHex(earth, 0.8 + 0.45 * p.map.grain(i + 65)));
        q.quad(edge[i], edge[k], dark[k], dark[i], paper.tintHex(earth, 0.42));
    }
    p.plain().fan(v(0, 0.025, 0), &dark, pit);
    for (0..9) |i| {
        var angle = (@as(f32, @floatFromInt(i)) + 0.9 * p.map.noise(i + 100)) * tau / 9.0;
        var reach: f32 = hole_radius + 0.05;
        var width: f32 = 0.019 + 0.015 * p.map.noise(i + 104);
        for (0..4) |j| {
            const next = angle + 0.36 * (p.map.noise(3 * i + j + 110) - 0.5);
            const far = reach + 0.14 + 0.34 * p.map.noise(5 * i + j + 120);
            const narrow = if (j == 3) 0.004 else width * 0.66;
            const across = heading(angle + 0.5 * std.math.pi, 1, 0);
            const a = heading(angle, reach, 0.016);
            const b = heading(next, far, 0.016);
            q.quad(a.subtract(across.scale(width)), a.add(across.scale(width)), b.add(across.scale(narrow)), b.subtract(across.scale(narrow)), paper.tintHex(earth, 0.72));
            angle = next;
            reach = far;
            width = narrow;
        }
    }
    const stone = stoneFigure(p);
    for (0..15) |i| {
        const angle = (@as(f32, @floatFromInt(i)) + 0.9 * p.map.noise(i + 60)) * tau / 15.0;
        const size = 0.06 + 0.17 * p.map.noise(i + 80) * p.map.noise(i + 85);
        blob(stone, .{ .center = heading(angle, hole_radius + 0.10 + 0.75 * p.map.noise(i + 90), size * 0.35), .radii = v(size * 1.4, size * 0.8, size), .salt = 130 + i, .rough = 0.6 }, paper.tintHex(Part.lantern_slabs.pigment(), 0.62 + 0.4 * p.map.grain(i + 70)));
    }
}

const Slab = struct { angle: f32, lean: f32, width: f32, length: f32, spin: f32 };
const slabs = [_]Slab{
    .{ .angle = -1.96, .lean = 0.62, .width = 1.12, .length = 2.75, .spin = 0.30 },
    .{ .angle = -2.66, .lean = 0.82, .width = 0.74, .length = 1.75, .spin = -0.42 },
    .{ .angle = 2.26, .lean = 1.12, .width = 0.92, .length = 1.70, .spin = 0.36 },
};
pub const slab_count = slabs.len;
const slab_reach: f32 = 2.42;
pub const slab_height: f32 = 2.2;

// The ground each slab covers, in her rooted frame.
pub fn slabFoot(i: usize) struct { pos: V, radius: f32 } {
    return .{ .pos = heading(slabs[i].angle, 1.95, 0), .radius = 0.78 };
}

// How far a slab tips away from her, in radians, as she heaves at it or twists against it.
fn slabFlex(slab: Slab, r: Rig, turn: f32, clock: f32) f32 {
    const heave = calc.ramp(r.brace, 0, 1);
    const press = @max(0, @sin(turn) * @sin(slab.angle));
    return 0.075 * heave * (1 + 0.25 * @sin(clock * 31 + 5 * slab.angle)) + 0.07 * press;
}

fn appendSlabs(p: Figure, look: Look, r: Rig, turn: f32, clock: f32) void {
    const stone = stoneFigure(p);
    const length_scale: f32, const fall: f32 = switch (look.recipe.slabs) {
        .broken => .{ 1, 0 },
        .crushing => .{ 1.28, -0.08 },
        .sunken => .{ 0.72, 0.16 },
    };
    for (slabs, 0..) |slab, k| {
        const out = heading(slab.angle, 1, 0);
        const across = v(out.z, 0, -out.x);
        const lean = slab.lean + fall - slabFlex(slab, r, turn, clock);
        const up = normalize(v(0, @cos(lean), 0).subtract(out.scale(@sin(lean))));
        const leaning = across.scale(@cos(slab.spin)).add(up.scale(@sin(slab.spin)));
        const rise = up.scale(@cos(slab.spin)).subtract(across.scale(@sin(slab.spin)));
        const q = framed(stone, .{ .origin = heading(slab.angle, slab_reach, -0.15), .x = leaning, .y = rise, .z = cross(leaning, rise) });
        const length = slab.length * length_scale;
        const tone = paper.tintHex(Part.lantern_slabs.pigment(), 0.92 + 0.14 * q.map.grain(k + 3));
        for (strata, 0..) |bed, j| appendBed(q, bed, slab.width, length, tone, 1100 + 211 * k + 67 * j);
        const face = strata[strata.len - 1].front + 0.012;
        const start = 0.5 * (q.map.noise(k + 1190) - 0.5) * slab.width;
        var split: [5]V = undefined;
        for (&split, 0..) |*at, i| {
            const climb = @as(f32, @floatFromInt(i)) / (split.len - 1);
            at.* = v(start + 0.42 * slab.width * (climb * slab.spin + q.map.noise(k * 5 + i + 1200) - 0.5), length * lerp(0.06, 0.60, climb), face);
        }
        crack(q, &split, v(0.018, 0.005, 0), paper.tintHex(tone, 0.72));
        const fork = split[2].add(v(0.34 * slab.width * (if (slab.spin > 0) @as(f32, -1) else 1), 0.16 * length, 0));
        crack(q, &.{ split[2], split[2].lerp(fork, 0.5).add(v(0, -0.05, 0)), fork }, v(0.011, 0.005, 0), paper.tintHex(tone, 0.78));
        for (0..4) |i| {
            const size = 0.13 + 0.20 * p.map.noise(7 * k + i + 1300);
            const at = heading(slab.angle + 0.62 * (p.map.noise(5 * k + i + 1310) - 0.5) + (if (i % 2 == 0) @as(f32, 0.36) else -0.36), slab_reach + 0.05 + 0.4 * p.map.noise(3 * k + i + 1320), 0.45 * size);
            blob(stone, .{ .center = at, .radii = v(1.35 * size, 0.8 * size, size), .salt = 160 + 9 * k + i, .rough = 0.6, .contrast = 0.2 }, paper.tintHex(tone, 0.78 + 0.2 * p.map.grain(k + i + 1330)));
        }
    }
}

// The slabs split along their beds, so each layer breaks off at its own line and leaves a ledge.
const Bed = struct { back: f32, front: f32, top: f32, side: f32 };
const strata = [_]Bed{
    .{ .back = -0.30, .front = 0.08, .top = 1, .side = 1 },
    .{ .back = 0.08, .front = 0.32, .top = 0.80, .side = 0.95 },
};
const bed_outline = [_][2]f32{ .{ -0.96, 0 }, .{ 0.92, 0 }, .{ 1.02, 0.32 }, .{ 0.95, 0.58 }, .{ 0.66, 0.80 }, .{ 0.30, 0.90 }, .{ -0.08, 1 }, .{ -0.45, 0.88 }, .{ -0.80, 0.76 }, .{ -1.02, 0.40 } };

fn appendBed(q: Figure, bed: Bed, width: f32, length: f32, tone: u24, salt: usize) void {
    const n = bed_outline.len;
    const middle = v(0, 0.44 * length * bed.top, 0);
    var back: [n]V = undefined;
    var edge: [n]V = undefined;
    var face: [n]V = undefined;
    var inner: [n]V = undefined;
    for (bed_outline, 0..) |corner, i| {
        const x = corner[0] * width * bed.side * q.map.worn(salt + i, 0.26);
        const y = corner[1] * length * bed.top * q.map.worn(salt + i + 11, 0.22);
        const out = v(x, y, 0);
        const chip = 0.05 + 0.10 * q.map.noise(salt + i + 23);
        edge[i] = out.add(v(0, 0, bed.front - 0.6 * chip));
        back[i] = out.lerp(middle, 0.05 * q.map.noise(salt + i + 31)).add(v(0, 0, bed.back));
        face[i] = out.lerp(middle, chip / @max(0.3, out.distance(middle))).add(v(0, 0, bed.front));
        inner[i] = out.lerp(middle, 0.46 + 0.2 * q.map.noise(salt + i + 37)).add(v(0, 0, bed.front + 0.07 * (q.map.noise(salt + i + 41) - 0.35)));
    }
    const heart = middle.add(v(0.2 * width * (q.map.noise(salt + 50) - 0.5), 0, bed.front + 0.02));
    const rear = middle.add(v(0, 0, bed.back - 0.02));
    for (0..n) |i| {
        const j = (i + 1) % n;
        // Earth still stains the buried end.
        const damp = lerp(0.72, 1, calc.ease(0.5 * (edge[i].y + edge[j].y), 0, 0.34 * length));
        const grain = 0.86 + 0.24 * q.map.grain(salt + i + 53);
        q.quad(back[i], back[j], edge[j], edge[i], paper.tintHex(tone, (0.80 + 0.16 * q.map.grain(salt + i + 61)) * damp));
        q.quad(edge[i], edge[j], face[j], face[i], paper.tintHex(tone, 1.1 * grain * damp));
        q.tri(face[i], face[j], inner[j], paper.tintHex(tone, grain * damp));
        q.tri(face[i], inner[j], inner[i], paper.tintHex(tone, (0.88 + 0.2 * q.map.grain(salt + i + 71)) * damp));
        q.tri(inner[i], inner[j], heart, paper.tintHex(tone, 0.92 + 0.2 * q.map.grain(salt + i + 79)));
        q.tri(back[j], back[i], rear, paper.tintHex(tone, (0.68 + 0.2 * q.map.grain(salt + i + 83)) * damp));
    }
}

// Light leaks through the shell where the slabs cracked it.
fn appendCracks(p: Figure, column: Column, r: Rig, look: Look, clock: f32) void {
    const glow = p.banded(wardrobe.eye_glow_band);
    for ([_]f32{ -2.3, -1.45, -0.85, 1.75 }, [_]usize{ 5, 6, 4, 3 }, 0..) |start, pieces, k| {
        var points: [6]V = undefined;
        var angle = start;
        var t: f32 = 0.24 + 0.14 * scatter(k + 20);
        for (points[0..pieces], 0..) |*at, i| {
            at.* = column.center(t).add(heading(angle, columnRadius(t) * 1.07, 0));
            angle += (if (i % 2 == 0) @as(f32, 0.17) else -0.13) * (1 + 1.2 * (scatter(9 * k + i) - 0.5));
            t = @min(0.96, t + 0.09 + 0.05 * scatter(5 * k + i));
        }
        leak(p.painted(.lantern_body), glow, points[0..pieces], heading(start, 1, 0), heading(start + 0.5 * std.math.pi, 0.021, 0.004), paper.tintHex(Part.lantern_body.pigment(), 0.66), leakColor(look, r, clock));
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
    appendSlabs(ground, look, r, turn, pose.clock);
    var body = ground;
    body.flash = flash;
    const column = Column.of(r, turn);
    appendColumn(body, column);
    appendCracks(body, column, r, look, pose.clock);
    const heft = legHeft(look);
    for (legs, 0..) |leg, i| {
        const foot = footing(turn, i);
        appendLeg(body, leg, leg.angle + foot.angle, foot.lift, r, heft, 1200 + 100 * i);
    }
    for (pinned_legs, 0..) |leg, i| appendPinned(body, leg, r, pose.clock, heft, 1700 + 120 * i);
    body.map.frame = pose.frame();
    appendThorax(body, r);
    for (0..2) |i| appendClaw(body, r, i, look);
    appendHead(body, r, look, pose.clock);
    appendTail(body, r, look);
}

fn testPose(beat: Beat) Pose {
    return .{ .pos = v(3, 0.5, -2), .face = v(0.6, 0, 0.8), .rooted = v(0, 0, 1), .rig = posed(.{ .beat = beat }, rest(.{})) };
}

const test_beats = [_]Beat{
    .rest,                                         .reeling,                                        .stunned,
    .{ .windup = .{ .move = .snap, .t = 0.4 } },   .{ .windup = .{ .move = .snap, .t = 1 } },       .{ .windup = .{ .move = .sweep, .t = 0.5 } },
    .{ .windup = .{ .move = .sweep, .t = 0.8 } },  .{ .windup = .{ .move = .sweep, .t = 1 } },      .{ .windup = .{ .move = .stab, .t = 0.7 } },
    .{ .windup = .{ .move = .stab, .t = 1 } },     .{ .windup = .{ .move = .flash, .t = 1 } },      .{ .recover = .{ .move = .flash, .t = 0.5 } },
    .{ .recover = .{ .move = .stab, .t = 0.85 } }, .{ .slain = corpse_hold },
};

test "a hit flashes Mother Lantern's shell but leaves all stone unchanged" {
    var normal = paper.Mesh{};
    defer normal.deinit();
    var hit = paper.Mesh{};
    defer hit.deinit();
    for ([_]Beat{ .rest, .{ .windup = .{ .move = .flash, .t = 1 } } }) |beat| {
        const pose = testPose(beat);
        dress(pose, false, &normal);
        dress(pose, true, &hit);
        try std.testing.expectEqual(normal.vertices.items.len, hit.vertices.items.len);
        const center = pose.world(pose.rigged().thorax);
        var chest = false;
        var embedded = false;
        for (normal.vertices.items, hit.vertices.items) |a, b| {
            const band = wardrobe.bandAt(a.uv.x);
            if (band == Part.lantern_slabs.band()) {
                try std.testing.expectEqualDeep(a, b);
                if (a.p.distance(center) < 1.2) embedded = true;
            } else if (band == Part.lantern_thorax.band()) {
                chest = true;
                try std.testing.expectEqual(flash_tint, wardrobe.hexOf(b.c));
            }
        }
        try std.testing.expect(chest and embedded);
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

test "each crushed leg lies flat under its slab and only its end gets out" {
    for (0..40) |tick| for (pinned_legs) |leg| {
        const path = PinnedPath.of(leg, rest(.{}), @as(f32, @floatFromInt(tick)) * 0.1);
        const slab = slabs[leg.slab];
        const out = heading(slab.angle, 1, 0);
        for (path.crushed[1..3]) |at| try std.testing.expect(at.y < 0.06);
        try std.testing.expect(calc.dotXZ(path.crushed[1], out) < slab_reach and calc.dotXZ(path.crushed[2], out) > slab_reach);
        try std.testing.expect(@abs(leg.across) < 0.9);
        try std.testing.expect(calc.dotXZ(path.toe, out) > slab_reach + 0.8 and path.toe.y < 0.1);
        try std.testing.expect(path.knuckle.y < 0.4);
    };
}

test "the slabs keep their place and tip only a little as she turns and strains" {
    const calm = rest(.{});
    for (slabs) |slab| {
        try std.testing.expectEqual(@as(f32, 0), slabFlex(slab, calm, 0, 0));
        for (0..33) |i| {
            const turn = lerp(-turn_limit, turn_limit, @as(f32, @floatFromInt(i)) / 32);
            for ([_]f32{ 0, 1 }) |brace| {
                var r = calm;
                r.brace = brace;
                const flex = slabFlex(slab, r, turn, @as(f32, @floatFromInt(i)) * 0.31);
                try std.testing.expect(flex >= 0 and flex < 0.16);
            }
        }
    }
}

test "her lowered claws stay between the side slabs however she turns and strikes" {
    for (std.enums.values(Move)) |move| for (0..9) |i| for (0..41) |j| {
        const turn = lerp(-turn_limit, turn_limit, @as(f32, @floatFromInt(i)) / 8);
        var r = posed(.{ .beat = .{ .windup = .{ .move = move, .t = @as(f32, @floatFromInt(j)) / 40 } } }, rest(.{}));
        keepOffSlabs(&r, turn);
        for (r.claws) |tip| {
            if (tip.y > slab_height) continue;
            const spot = heading(turn + calc.yawOf(tip), calc.lengthXZ(tip), 0);
            for (0..slab_count) |k| try std.testing.expect(calc.distXZ(spot, slabFoot(k).pos) > slabFoot(k).radius);
        }
    };
}

test "her free legs stay out from under the slabs whichever way she faces" {
    for (0..64) |step| for (legs, 0..) |leg, i| {
        const angle = leg.angle + footing(@as(f32, @floatFromInt(step)) * tau / 64, i).angle;
        for (0..slab_count) |k| {
            const foot = slabFoot(k);
            for ([_]f32{ angle, angle + leg.crook }) |bearing| try std.testing.expect(calc.distXZ(heading(bearing, foot.pos.length(), 0), foot.pos) > 0.6 * foot.radius);
        }
    };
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
