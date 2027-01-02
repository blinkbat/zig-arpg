const std = @import("std");
const rl = @import("raylib");
const wardrobe = @import("wardrobe.zig");
const paper = @import("paper.zig");
const melee = @import("melee.zig");
const V = rl.Vector3;
const v = V.init;
const vm = rl.math;
const calc = @import("calc.zig");
const Rotation = calc.Rotation;
const expression = @import("expression.zig");
const Expression = expression.Expression;

const hide = wardrobe.Part.hide.pigment();
const shade = 0xc97482;
const snout = 0xd77b8a;
const inner_ear = 0x8e4654;
const trousers = wardrobe.Part.trousers.pigment();
const cuff = 0x6f7a8f;
const hoof = 0x46302f;
const nostril = 0x4a2329;
const brow_ink = 0x2e2022;
const eye = 0x140e0f;
const blade = 0xbfc2bc;
const tell_glow = paper.tell_glow;
const wrap_dark = 0x2b2423;
const wrap_light = 0x6b5b4e;
const hip_y: f32 = 0.28;
pub const speed: f32 = 2.45;
const cycle: f32 = 0.94;
pub const cadence = speed * std.math.tau / cycle;
const blade_length: f32 = 0.62;
const collar_offset: f32 = 0.1;
const pommel_offset: f32 = -0.13;
const pommel_cap: f32 = 0.025;
const collar_radius: f32 = 0.042;
const grip_wraps = 5;
const column_sides = 10;
const leg_sides = 6;
const crown = v(0, 1.28, 0.03);
const lie_angle: f32 = 1.48;
const lie_lift: f32 = 0.27;
const collapse_time: f32 = 0.45;
const lie_time: f32 = 1.1;
pub const slain_hold = collapse_time + lie_time;
const knife_fall_time: f32 = 0.3;
const knife_fall_spread: f32 = 0.35;
const prone_chance: f32 = 0.3;
const topple_share = [2]f32{ 0.65, 0.9 };
const max_buckle: f32 = 0.07;
const max_twist: f32 = 0.55;
const max_bounce: f32 = 0.06;
const bounce_time: f32 = 0.22;
const limb_lag = [2]f32{ 0.1, 0.8 };
const limb_settle = [2]f32{ 0.25, 0.6 };
const knife_spin: f32 = 0.6;
const foot_sprawl = [2]V{ v(0.18, 0.02, -0.18), v(0.34, 0.02, 0) };
const hand_sprawl = [2]V{ v(0.3, 0.55, -0.28), v(0.62, 1.0, -0.16) };
const knife_spot = [2]V{ v(0.35, collar_radius, -0.5), v(0.55, collar_radius, -0.15) };
const blade_side = v(-1, 0, 0);

const Knife = struct { grip: V, axis: V, side: V };

const knife_rest = Knife{ .grip = v(0.55, collar_radius, -0.2), .axis = v(0.3, 0, 1), .side = v(0, 1, 0) };

pub const marks = paper.Marks{ .bar = 1.65, .lock = 0.85 };

pub const Pose = struct {
    pos: V,
    face: V,
    stride: f32 = 0,
    pace: f32 = 0,
    climb: @import("arena.zig").Climb.Pose = .{},
    tilt: f32 = 0,
    raise: f32 = 0,
    chop: f32 = 0,
    lunge: f32 = 0,
    drop: f32 = 0,
    fall: f32 = 0,
    shiver: f32 = 0,
    head_turn: f32 = 0,
    ears: [2]f32 = .{ 0, 0 },
    mood: Expression = .{},
    knife_check: f32 = 0,
    knife_turn: f32 = 0,
    sleep: f32 = 0,
    // 0 standing, 1 lying where it fell when slain.
    death: f32 = 0,
    prone: bool = false,
    sprawl: [4]V = @splat(v(0, 0, 0)),
    limp: [4]f32 = @splat(0),
    dropped: f32 = 0,
    release: Knife = knife_rest,
    rest: Knife = knife_rest,
    fitting: wardrobe.Fitting = .{},

    pub fn bounds(p: Pose) paper.Bounds {
        const down = p.lying() / lie_angle;
        const forward = 0.6 * down;
        return .{ .center = v(p.pos.x + p.face.x * forward, p.pos.y + 0.7 - 0.4 * @abs(down), p.pos.z + p.face.z * forward), .radius = 1.5 };
    }

    pub fn slay(p: *Pose, seconds: f32, fate: u32) void {
        var prng = std.Random.DefaultPrng.init(fate);
        const r = prng.random();
        p.release = p.heldKnife();
        p.prone = p.fall > 0 or r.float(f32) < prone_chance;
        const length = collapse_time * calc.pick(r, topple_share);
        const start = calc.between(r, 0, collapse_time - length);
        const impact = start + length;
        const topple = calc.ramp(seconds, start, impact);
        const bounce = calc.between(r, 0, max_bounce) * calc.arch(calc.ramp(seconds, impact, impact + bounce_time));
        p.death = topple * topple - bounce;
        for (&p.ears) |*ear| ear.* *= 1 - p.death;
        inline for (.{ "tilt", "raise", "chop", "lunge", "drop", "shiver", "head_turn", "knife_check", "knife_turn", "sleep" }) |name| @field(p, name) *= 1 - p.death;
        p.drop += calc.between(r, 0, max_buckle) * calc.arch(calc.ramp(seconds, 0, impact));
        p.face = Rotation.of(calc.between(r, -max_twist, max_twist) * calc.ease(seconds, start, impact + bounce_time)).yaw(p.face);
        for (&p.sprawl, &p.limp, 0..) |*at, *weight, i| {
            const box = if (i < 2) foot_sprawl else hand_sprawl;
            const spot = within(r, box);
            at.* = v(if (i % 2 == 1) spot.x else -spot.x, spot.y, spot.z);
            const from = start + length * calc.pick(r, limb_lag);
            weight.* = calc.ease(seconds, from, from + calc.pick(r, limb_settle));
        }
        const spin = Rotation.of(calc.between(r, -knife_spin, knife_spin));
        const grip_at = within(r, knife_spot);
        const axis = spin.yaw(knife_rest.axis);
        p.rest = .{ .grip = v(grip_at.x, grip_at.y, grip_at.z * p.upturned()), .axis = v(axis.x, axis.y, axis.z * p.upturned()), .side = knife_rest.side };
        p.dropped = calc.ramp(seconds, 0, calc.between(r, knife_fall_time * (1 - knife_fall_spread), knife_fall_time));
    }

    fn within(r: std.Random, box: [2]V) V {
        return v(calc.between(r, box[0].x, box[1].x), calc.between(r, box[0].y, box[1].y), calc.between(r, box[0].z, box[1].z));
    }

    fn upturned(p: Pose) f32 {
        return if (p.prone) -1 else 1;
    }

    fn lying(p: Pose) f32 {
        return std.math.lerp(lie_angle * p.fall, -lie_angle * p.upturned(), p.death);
    }

    fn limb(p: Pose, i: usize, held: V) V {
        const s = p.sprawl[i];
        return vm.vector3Lerp(held, v(s.x, s.y, s.z * p.upturned()), p.limp[i]);
    }

    pub const Lean = struct {
        tilt: Rotation,
        sway: Rotation,
        lift: f32,
        fall: Rotation,

        fn apply(l: Lean, a: V, grounded: bool) V {
            var q = a;
            if (!grounded) {
                q = l.sway.rollAbout(l.tilt.pitchAbout(q, hip_y), hip_y);
                q.y += l.lift;
            }
            if (l.fall.s != 0) {
                q = l.fall.pitchAbout(q, 0);
                q.y += lie_lift * @abs(l.fall.s);
            }
            return q;
        }
    };

    pub fn trot(p: Pose) f32 {
        return p.pace * (1 - p.climb.weight) * (1 - p.death) * (1 - p.lunge);
    }

    pub fn lean(p: Pose) Lean {
        const weight = p.trot();
        const load = weight * @cos(2 * p.stride - 0.48);
        return .{
            .tilt = .of(p.tilt + 0.052 * weight + 0.036 * load),
            .sway = .of(p.shiver - 0.096 * weight * @sin(p.stride - 0.16)),
            .lift = 0.021 * weight - 0.032 * load - p.drop,
            .fall = .of(p.lying()),
        };
    }

    fn foot(p: Pose, side: f32) V {
        const phase = p.stride + (if (side > 0) @as(f32, 0) else std.math.pi);
        const step = @import("creature_figure.zig").step(phase, cycle);
        const walk = p.pace * (1 - p.death);
        const lift = step.lift * walk;
        const at = v(side * (0.17 + 0.043 * lift), 0.092 * lift, step.ahead * walk);
        const stand = at.lerp(v(side * 0.17, p.climb.rung(side, -1), 0.21), p.climb.weight);
        return p.limb(@intFromBool(side > 0), stand.lerp(v(side * 0.21, 0, 0.19), p.sleep));
    }

    fn point(p: Pose, a: V, grounded: bool, lean_pose: Lean) V {
        return p.body(lean_pose.apply(a, grounded));
    }

    fn body(p: Pose, a: V) V {
        return melee.bodyPoint(p.pos, p.face, 0, 0, a);
    }

    fn heldKnife(p: Pose) Knife {
        const l = p.lean();
        const g = p.grip();
        const at = l.apply(g, false);
        return .{
            .grip = at,
            .axis = vm.vector3Subtract(l.apply(along(g, p.swordAxis(), 1), false), at),
            .side = vm.vector3Subtract(l.apply(vm.vector3Add(g, blade_side), false), at),
        };
    }

    fn looseKnife(p: Pose) Knife {
        const k = p.dropped * p.dropped;
        return .{
            .grip = vm.vector3Lerp(p.release.grip, p.rest.grip, k),
            .axis = vm.vector3Normalize(vm.vector3Lerp(p.release.axis, p.rest.axis, k)),
            .side = vm.vector3Normalize(vm.vector3Lerp(p.release.side, p.rest.side, k)),
        };
    }

    fn grip(p: Pose) V {
        const carry = p.trot() * @cos(p.stride - 0.40);
        const rest = v(0.08 + 0.066 * carry, 0.62 - 0.15 * p.sleep - 0.046 * carry, 0.36 - 0.056 * carry);
        const raised = v(0.06, 1.42, -0.02);
        const chopped = v(0, 0.6, 0.48);
        const thrust = v(0.1, 0.7, 0.5);
        const hold = vm.vector3Lerp(rest, v(0.14, 0.83, 0.42), p.knife_check);
        const hand = vm.vector3Lerp(vm.vector3Lerp(vm.vector3Lerp(hold, raised, p.raise), chopped, p.chop), thrust, p.lunge);
        return vm.vector3Lerp(hand, v(0.32, 0.68 + 0.15 * p.climb.rungOffset(-1), 0.21), p.climb.weight);
    }

    fn swordAxis(p: Pose) V {
        const drag = p.trot() * @cos(p.stride - 0.81);
        const rest = v(-0.8, 0.1 - 0.08 * p.sleep - 0.13 * drag, 0.6 - 0.36 * p.sleep + 0.14 * drag);
        const raised = v(0.05, 0.55, -0.85);
        const chopped = v(-0.05, -0.47, 0.88);
        const thrust = v(0, 0.05, 1);
        const hold = Rotation.of(p.knife_turn).yaw(vm.vector3Lerp(rest, v(-0.69, 0.48, 0.52), p.knife_check));
        const axis = vm.vector3Lerp(vm.vector3Lerp(vm.vector3Lerp(hold, raised, p.raise), chopped, p.chop), thrust, p.lunge);
        return vm.vector3Normalize(vm.vector3Lerp(axis, v(0.24, 0.97, 0), p.climb.weight));
    }

    fn hands(p: Pose, g: V, axis: V) [2]V {
        const rung = v(-0.23, p.climb.rung(1, 3), @import("terrain.zig").Ladder.grip_reach);
        return .{ along(g, axis, -0.07), along(g, axis, 0.045).lerp(rung, p.climb.weight) };
    }

    pub fn bladePoints(p: Pose, fractions: [2]f32) [2]V {
        const hand = p.grip();
        const axis = p.swordAxis();
        const pose = p.lean();
        var points: [2]V = undefined;
        for (&points, fractions) |*sample, fraction| {
            sample.* = p.point(along(hand, axis, collar_offset + blade_length * fraction), false, pose);
        }
        return points;
    }
};

const along = paper.along;
const ring = paper.ring;
const section = paper.section;

test "paired knife points are the same as posing the individual points" {
    const pose = Pose{ .pos = v(2, 1, -3), .face = v(0.6, 0, 0.8), .raise = 0.28, .chop = 0.61, .tilt = 0.19 };
    const fractions = [2]f32{ 0.82, 1 };
    for (pose.bladePoints(fractions), fractions) |point, fraction| {
        const expected = pose.point(along(pose.grip(), pose.swordAxis(), collar_offset + blade_length * fraction), false, pose.lean());
        try std.testing.expectEqual(expected, point);
    }
}

pub const Map = struct {
    pose: *const Pose,
    lean: Pose.Lean,
    grounded: bool = false,
    loose: bool = false,
    head_turn: ?Rotation = null,

    pub const rod_sides = 6;

    pub fn point(m: Map, a: V) V {
        const q = if (m.head_turn) |turn| a.lerp(turn.yaw(a), calc.ramp(a.y, 0.82, 1.01)) else a;
        return if (m.loose) m.pose.body(q) else m.pose.point(q, m.grounded, m.lean);
    }
};

pub const Paper = paper.Figure(Map);

fn planted(p: Paper) Paper {
    var q = p;
    q.map.grounded = true;
    return q;
}

fn loose(p: Paper) Paper {
    var q = p;
    q.map.loose = true;
    return q;
}

pub fn legs(p: Paper) void {
    const ground = planted(p);
    const cloth = ground.painted(.trousers);
    for ([_]f32{ -1, 1 }) |side| {
        const pose = p.map.pose;
        const hip = v(side * 0.16, hip_y, 0);
        const foot = pose.foot(side);
        const ankle = vm.vector3Add(foot, v(0, 0.08, 0));
        cloth.rod(hip, vm.vector3Add(ankle, v(0, 0.03, 0)), 0.135, 0.125, trousers);
        const hem = ring(leg_sides, vm.vector3Add(ankle, v(0, 0.035, 0)), 0.13, 0.13);
        const low = ring(leg_sides, ankle, 0.132, 0.132);
        cloth.join(&low, &hem, cuff);
        cloth.fan(ankle, &low, cuff);
        const top = ring(leg_sides, vm.vector3Add(ankle, v(0, -0.005, 0.02)), 0.1, 0.115);
        const sole = ring(leg_sides, vm.vector3Add(foot, v(0, 0.004, 0.035)), 0.105, 0.13);
        ground.plain().join(&sole, &top, hoof);
        ground.plain().fan(vm.vector3Add(foot, v(0, 0.002, 0.035)), &sole, hoof);
    }
}

pub fn body(p: Paper) void {
    const cloth = p.painted(.trousers);
    const skin = p.painted(.hide);
    const seat = ring(column_sides, v(0, 0.22, -0.01), 0.3, 0.25);
    const waist = ring(column_sides, v(0, 0.46, 0.01), 0.335, 0.28);
    cloth.fan(v(0, 0.2, -0.01), &seat, cuff);
    cloth.join(&seat, &waist, trousers);
    const levels = [_][4]f32{
        .{ 0.66, 0.345, 0.3, 0.03 },
        .{ 0.88, 0.33, 0.285, 0.035 },
        .{ 1.06, 0.31, 0.27, 0.045 },
        .{ 1.18, 0.27, 0.24, 0.04 },
        .{ 1.25, 0.19, 0.17, 0.03 },
    };
    var below = waist;
    for (levels, 0..) |level, i| {
        const above = ring(column_sides, v(0, level[0], level[3]), level[1], level[2]);
        skin.join(&below, &above, if (i == 0) shade else hide);
        below = above;
    }
    skin.fan(crown, &below, hide);
}

pub fn muzzle(p: Paper) void {
    const skin = p.painted(.hide);
    const ink = p.plain();
    const across = v(1, 0, 0);
    const up = v(0, 1, 0);
    const root = section(10, v(0, 0.93, 0.25), across, up, 0.145, 0.082);
    const front = section(10, v(0, 0.935, 0.365), across, up, 0.138, 0.076);
    skin.join(&root, &front, snout);
    skin.fan(v(0, 0.935, 0.37), &front, snout);
    for ([_]f32{ -1, 1 }) |side| {
        const n = v(side * 0.05, 0.935, 0.373);
        ink.tri(vm.vector3Add(n, v(-0.014, 0.014, 0)), vm.vector3Add(n, v(0.014, 0.014, 0)), vm.vector3Add(n, v(0, -0.02, 0)), nostril);
    }
}

pub fn mouth(p: Paper, mood: Expression) void {
    if (!mood.mouthMoves()) return;
    const shape = expression.Mouth{ .at = v(0, 0.897, 0.374), .reach = 0.09, .bow = 0, .curl = 0.028, .gape = 0.03, .corner = 0.004 };
    const ink = p.plain();
    for (shape.strips(mood)) |c| ink.quad(c[0], c[1], c[2], c[3], nostril);
}

fn scowl(p: Paper) void {
    const sleep = p.map.pose.sleep;
    const mood = p.map.pose.mood;
    const knit = mood.brow_angle * @as(f32, if (mood.brow_angle < 0) 0.4 else 1);
    const raise = 0.05 * mood.brow_height;
    const skin = p.painted(.hide);
    const ink = p.plain();
    for ([_]f32{ -1, 1 }) |side| {
        const inner_rest = v(side * 0.04, 1.025 + 0.045 * sleep, 0.33);
        const outer_rest = v(side * 0.185, 1.105 - 0.045 * sleep, 0.3);
        const inner = inner_rest.add(v(0, 0.085 * knit + raise, 0));
        const outer = outer_rest.add(v(0, raise - 0.045 * knit, 0));
        const drop = v(0, -0.032 + 0.017 * sleep, 0);
        const jut = v(0, 0, 0.03);
        ink.quad(inner, outer, vm.vector3Add(outer, drop), vm.vector3Add(inner, drop), brow_ink);
        ink.quad(vm.vector3Subtract(inner, jut), vm.vector3Subtract(outer, jut), outer, inner, brow_ink);
        const lid = vm.vector3Lerp(inner_rest, outer_rest, 0.5);
        const e = vm.vector3Add(lid, v(0, -0.05, -0.012 - 0.09 * sleep));
        const tall = mood.eyeHeight(1.6);
        ink.quad(vm.vector3Add(e, v(-side * 0.03, 0.006 * tall, 0)), vm.vector3Add(e, v(side * 0.03, 0.014 * tall, 0)), vm.vector3Add(e, v(side * 0.03, -0.004 * tall, 0)), vm.vector3Add(e, v(-side * 0.03, -0.01 * tall, 0)), eye);

        const a = v(side * 0.09, 1.25, 0.03);
        const b = v(side * (0.25 + 0.05 * sleep), 1.17 + 0.04 * sleep, 0.02 + 0.06 * sleep);
        const flick = p.map.pose.ears[@intFromBool(side > 0)] * (1 - sleep);
        const perk = (1 - sleep) * (1 - p.map.pose.death);
        const top = v(
            side * (0.27 + 0.17 * sleep + (0.075 + side * 0.024) * perk + 0.13 * flick),
            1.43 - 0.42 * sleep - 0.15 * flick - 0.038 * side * perk,
            0.05 + 0.13 * sleep - 0.072 * perk - 0.14 * flick,
        );
        const fold = b.lerp(top, 0.62).add(v(0.065 * side, -0.024, 0.055));
        const ridge = a.lerp(top, 0.56).add(v(-0.041 * side, 0.056, -0.042));
        const rim = [_]V{ a, b, fold, top, ridge };
        const center = a.lerp(b, 0.5).lerp(top, 0.52);
        var lip: [rim.len]V = undefined;
        for (&lip, rim) |*at, point| at.* = center.lerp(point, 0.71).add(v(0, 0.016, 0.022));
        skin.join(&rim, &lip, hide);
        skin.fan(center, &lip, inner_ear);
        skin.fanReversed(center.add(v(0, -0.039, -0.086)), &rim, shade);
    }
}

fn arms(p: Paper, glint: bool) void {
    const skin = p.painted(.hide);
    const ink = p.plain();
    const pose = p.map.pose;
    const g = pose.grip();
    const axis = pose.swordAxis();
    for ([_]f32{ 1, -1 }, pose.hands(g, axis)) |side, held| {
        const shoulder = v(side * 0.3, 0.84, 0.05);
        const i = 2 + @as(usize, @intFromBool(side > 0));
        const hand = pose.limb(i, held);
        const wrist = vm.vector3Normalize(vm.vector3Lerp(axis, vm.vector3Normalize(vm.vector3Subtract(hand, shoulder)), pose.limp[i]));
        skin.rod(shoulder, hand, 0.09, 0.078, hide);
        ink.rod(along(hand, wrist, -0.035), along(hand, wrist, 0.035), 0.072, 0.072, hoof);
    }
    if (pose.dropped == 0) return sword(ink, g, axis, blade_side, glint);
    const knife = pose.looseKnife();
    sword(loose(ink), knife.grip, knife.axis, knife.side, glint);
}

fn sword(ink: Paper, g: V, axis: V, flat_side: V, glint: bool) void {
    const pommel = along(g, axis, pommel_offset);
    ink.rod(along(pommel, axis, -pommel_cap), pommel, 0.03, 0.03, wrap_dark);
    const wrap = (collar_offset - pommel_offset) / grip_wraps;
    for (0..grip_wraps) |k| {
        const from = along(pommel, axis, wrap * @as(f32, @floatFromInt(k)));
        ink.rod(from, along(from, axis, wrap), 0.024, 0.024, if (k % 2 == 0) wrap_dark else wrap_light);
    }
    const collar = along(g, axis, collar_offset);
    ink.rod(along(collar, axis, -0.02), collar, collar_radius, collar_radius, wrap_dark);

    const frame = paper.basis(axis, flat_side, 0.95);
    const edge_dir = frame.x;
    const flat = frame.y;
    const base_back = along(collar, edge_dir, -0.045);
    const base_edge = along(collar, edge_dir, 0.055);
    const shoulder_point = along(collar, axis, blade_length * 0.82);
    const mid_back = along(shoulder_point, edge_dir, -0.04);
    const mid_edge = along(shoulder_point, edge_dir, 0.048);
    const point = along(along(collar, axis, blade_length), edge_dir, -0.03);
    const metal: u24 = if (glint) tell_glow else blade;
    const spine = flat.scale(0.024);
    const edge = flat.scale(0.005);
    for ([_]f32{ -1, 1 }) |side| {
        const bb = base_back.add(spine.scale(side));
        const be = base_edge.add(edge.scale(side));
        const mb = mid_back.add(spine.scale(side));
        const me = mid_edge.add(edge.scale(side));
        ink.quad(bb, mb, me, be, metal);
        ink.tri(mb, point, me, metal);
    }
    edgeQuad(ink, base_edge, mid_edge, edge, metal);
    edgeQuad(ink, base_back, mid_back, spine, metal);
    ink.tri(mid_edge.subtract(edge), mid_edge.add(edge), point, metal);
    ink.tri(mid_back.subtract(spine), mid_back.add(spine), point, metal);
    ink.quad(base_back.subtract(spine), base_back.add(spine), base_edge.add(edge), base_edge.subtract(edge), metal);
}

fn edgeQuad(p: Paper, from: V, to: V, half: V, color: u24) void {
    p.quad(vm.vector3Subtract(from, half), vm.vector3Add(from, half), vm.vector3Add(to, half), vm.vector3Subtract(to, half), color);
}

pub fn tail(p: Paper) void {
    const skin = p.painted(.hide);
    var previous = v(0, 0.48, -0.27);
    for (1..9) |k| {
        const step: f32 = @floatFromInt(k);
        const a = step * 1.2;
        const radius = 0.06 - 0.0045 * step;
        const next = v(radius * @cos(a) - 0.01 * step, 0.5 + radius * @sin(a) + 0.008 * step, -0.28 - 0.016 * step * (1 - p.map.pose.death));
        skin.rod(previous, next, 0.02, 0.017, shade);
        previous = next;
    }
}

pub fn dress(pose: Pose, look: paper.FoeLook, mesh: *paper.Mesh) void {
    const Dress = struct {
        pose: Pose,
        look: paper.FoeLook,
        fn on(d: @This(), out: *paper.Mesh, rest: bool) void {
            const shown = if (rest) Pose{ .pos = d.pose.pos, .face = d.pose.face, .mood = d.pose.mood } else d.pose;
            emit(.{ .map = .{ .pose = &shown, .lean = shown.lean() }, .flash = d.look.flash, .mesh = out, .fitting = d.pose.fitting }, d.look.tell);
        }
    };
    mesh.dress(.{ .shape = .pib, .flash = look.flash, .fitting = pose.fitting }, Dress{ .pose = pose, .look = look }, Dress.on);
}

test "texture rides with the pib's legs, arms and sword instead of sliding over them" {
    var still = paper.Mesh{};
    defer still.deinit();
    var moving = paper.Mesh{};
    defer moving.deinit();
    const rest = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1) };
    dress(rest, .{}, &still);
    const pose = Pose{ .pos = rest.pos, .face = rest.face, .stride = 1.3, .raise = 0.6, .chop = 0.3, .tilt = 0.2 };
    dress(pose, .{ .tell = true }, &moving);
    try paper.expectPaintedOn(still.vertices.items, moving.vertices.items);
    dress(pose, .{ .tell = true }, &still);
    try std.testing.expectEqualSlices(paper.Vertex, moving.vertices.items, still.vertices.items);
}

fn emit(p: Paper, glint: bool) void {
    legs(p);
    var upper = p;
    if (p.map.pose.head_turn != 0) upper.map.head_turn = .of(p.map.pose.head_turn);
    body(upper);
    muzzle(upper);
    scowl(upper);
    mouth(upper, p.map.pose.mood);
    arms(p, glint);
    tail(p);
}

test "the pib knife stays at least two pixels wide head-on through the lift and chop" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]Pose{
        .{ .pos = calc.zero, .face = v(0, 0, 1), .raise = 1, .tilt = -0.2 },
        .{ .pos = calc.zero, .face = v(0, 0, 1), .chop = 1, .tilt = 0.06 },
    }) |pose| {
        const p = Paper{ .map = .{ .pose = &pose, .lean = pose.lean() }, .mesh = mesh.start() };
        sword(p, pose.grip(), pose.swordAxis(), blade_side, false);
        const base, const tip = pose.bladePoints(.{ 0, 1 });
        const axis = tip.subtract(base).normalize();
        var left: f32 = 1;
        var right: f32 = -1;
        for (mesh.vertices.items) |vertex| {
            const offset = vertex.p.subtract(base);
            const along_blade = offset.dotProduct(axis);
            if (along_blade < 0.7 * blade_length or along_blade > 0.9 * blade_length) continue;
            const across = offset.x - axis.x * along_blade;
            left = @min(left, across);
            right = @max(right, across);
        }
        try std.testing.expect((right - left) * @import("mesh_study.zig").pixels_per_unit >= 2);
    }
}

test "a trotting pib loads the planted hoof and carries the knife without crossing its wrists" {
    var pose = Pose{ .pos = calc.zero, .face = v(0, 0, 1), .pace = 1 };
    for ([_]f32{ 1, -1 }, 0..) |side, half| {
        for (0..25) |i| {
            const t = calc.number(i) / 24;
            pose.stride = std.math.pi * (calc.number(half) + t);
            const foot = pose.foot(side);
            try std.testing.expectApproxEqAbs(@as(f32, 0), foot.y, 0.0001);
            try std.testing.expectApproxEqAbs(cycle / 4, foot.z + t * cycle / 2, 0.0001);
            const hands = pose.hands(pose.grip(), pose.swordAxis());
            try std.testing.expect(hands[0].x > hands[1].x);
            try std.testing.expectApproxEqAbs(@as(f32, 0.115), hands[0].distance(hands[1]), 0.0001);
            if (i == 12) {
                try std.testing.expect(pose.foot(-side).y > 0.08);
                try std.testing.expect(pose.lean().apply(crown, false).x * side > 0.08);
            }
        }
    }
    pose.pace = 0;
    for ([_]f32{ 1, -1 }) |side| try std.testing.expectEqual(v(0.17 * side, 0, 0), pose.foot(side));
}

test "stumpy legs stay planted while the column leans and the sword swings inside the bounds" {
    var pose = Pose{ .pos = v(2, 0, -1), .face = v(0, 0, 1) };
    for (0..16) |i| {
        pose.stride = @as(f32, @floatFromInt(i)) * 0.4;
        pose.tilt = 0.3;
        const foot = pose.point(v(0.17, 0, 0.1), true, pose.lean());
        try std.testing.expectApproxEqAbs(@as(f32, 0), foot.y, 1e-6);
        const tipped = pose.point(v(0, 1.25, 0), false, pose.lean());
        try std.testing.expect(tipped.z > pose.pos.z + 0.2);
    }
    pose = .{ .pos = v(0, 0, 0), .face = v(1, 0, 0) };
    try std.testing.expectApproxEqAbs(@as(f32, 1), pose.point(v(1, hip_y, 0), false, pose.lean()).z, 1e-5);
    for ([_][2]f32{ .{ 0, 0 }, .{ 1, 0 }, .{ 0, 1 } }) |swing| {
        pose.raise = swing[0];
        pose.chop = swing[1];
        const lean_pose = pose.lean();
        const end = pose.bladePoints(.{ 0, 1 })[1];
        try std.testing.expect(end.y > 0.05 and pose.bounds().contains(end));
        const pommel = pose.point(along(pose.grip(), pose.swordAxis(), pommel_offset - pommel_cap), false, lean_pose);
        try std.testing.expect(pose.bounds().contains(pommel));
    }
    pose.raise = 1;
    pose.chop = 0;
    try std.testing.expect(pose.bladePoints(.{ 0, 1 })[1].y > 1.6);
}

test "a tripped pib lies on its gut ahead of its feet and stays inside its bounds" {
    var pose = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1), .fall = 1, .lunge = 1 };
    const lean_pose = pose.lean();
    const top = pose.point(crown, false, lean_pose);
    try std.testing.expect(top.y < 0.45 and top.z > 1.1);
    for ([_]V{ v(0, 0.66, 0.33), v(0, 1.06, -0.24), v(0.17, 0, 0.1) }) |a| {
        const p = pose.point(a, a.y == 0, lean_pose);
        try std.testing.expect(p.y > -0.05 and pose.bounds().contains(p));
    }
    try std.testing.expect(pose.bounds().contains(pose.bladePoints(.{ 0, 1 })[1]));
    pose.fall = 0;
    try std.testing.expectEqual(crown, pose.point(crown, false, pose.lean()));
}

test "a slain pib lets its knife fall beside it and lies splayed where it fell" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]Pose{
        .{ .pos = v(1, 0, 2), .face = v(0, 0, 1), .raise = 1 },
        .{ .pos = v(1, 0, 2), .face = v(1, 0, 0), .chop = 1, .tilt = 0.3 },
        .{ .pos = v(1, 0, 2), .face = v(0, 0, -1), .fall = 1, .lunge = 1 },
    }) |alive| for (0..48) |fate| {
        var pose = alive;
        pose.slay(knife_fall_time / 2, @intCast(fate));
        const held = alive.point(alive.grip(), false, alive.lean());
        const rest = pose.body(pose.rest.grip);
        try std.testing.expect(vm.vector3Distance(pose.body(pose.looseKnife().grip), rest) < vm.vector3Distance(held, rest));
        pose = alive;
        pose.slay(slain_hold, @intCast(fate));
        const top = pose.body(pose.lean().apply(crown, false));
        const ahead = vm.vector3DotProduct(vm.vector3Subtract(top, pose.pos), pose.face);
        try std.testing.expect(top.y < 0.45 and ahead * pose.upturned() < -1.1);
        try std.testing.expectApproxEqAbs(collar_radius, pose.body(pose.looseKnife().grip).y, 1e-6);
        dress(pose, .{}, &mesh);
        var lowest: f32 = 1;
        var highest: f32 = 0;
        for (mesh.vertices.items) |vertex| {
            lowest = @min(lowest, vertex.p.y);
            highest = @max(highest, vertex.p.y);
            try std.testing.expect(pose.bounds().contains(vertex.p));
        }
        try std.testing.expect(lowest > -0.1 and highest < 0.6 * crown.y);
    };
}

test "each fate lays a pib down its own way, settling after it lands" {
    const alive = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1) };
    var tops: [8]V = undefined;
    var prone: usize = 0;
    for (&tops, 0..) |*top, fate| {
        var pose = alive;
        pose.slay(slain_hold, @intCast(fate));
        top.* = pose.body(pose.lean().apply(crown, false));
        prone += @intFromBool(pose.prone);
        try std.testing.expectEqual(@as(f32, 1), pose.death);
        try std.testing.expectEqual(@as([4]f32, @splat(1)), pose.limp);
    }
    for (tops[1..]) |top| try std.testing.expect(vm.vector3Distance(top, tops[0]) > 0.05);
    try std.testing.expect(prone > 0 and prone < tops.len);
}
