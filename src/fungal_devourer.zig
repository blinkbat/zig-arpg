const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const ai = @import("foe_ai.zig");
const fx = @import("fx.zig");
const props = @import("game_props.zig");
const combat = @import("combat.zig");
const arena = @import("arena.zig");
const foes = @import("foe.zig");
const model = @import("creature_figure.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");
const sim_time = @import("sim_time.zig");

const Foe = foes.Foe;
const Figure = model.Figure;
const V = rl.Vector3;
const v = V.init;
const up = v(0, 1, 0);
const number = calc.number;
const tau = std.math.tau;
const tick = sim_time.tick;
const ease = calc.ease;
const lerp = std.math.lerp;
const tone = paper.tintHex;
const Part = wardrobe.Part;

pub const marks = paper.Marks{ .bar = 3.17, .lock = 1.40 };
pub const corpse_hold: f32 = 1.65;
pub const Move = enum { headbutt, charge, sweep, rake };
const Cut = struct { open: f32, close: f32, side: f32 };
pub const sweep = [_]Cut{.{ .open = 0.71, .close = 1.06, .side = 1 }};
pub const rake = [_]Cut{ .{ .open = 0.58, .close = 0.82, .side = -1 }, .{ .open = 1.11, .close = 1.35, .side = 1 } };

pub fn cuts(move: Move) []const Cut {
    return switch (move) {
        .sweep => &sweep,
        .rake => &rake,
        else => &.{},
    };
}

pub fn swingSide(f: *const Foe) f32 {
    return if (f.using(Move, .rake) and f.attackElapsed() < rake[1].open - 0.01) -1 else 1;
}

pub const speed: f32 = 2.35;
const step_length = 0.305;
pub const cadence = tau * speed / (4 * step_length);
pub const swipe_tint: u24 = 0xffdb98;
pub const swipe_trail: f32 = 0.11;
const launch = 0.48;
const flinch_blend: f32 = 0.14;
const run_step = 0.49;

pub fn strike(f: *Foe, prey: ai.Prey, clock: f32, area: *arena.Arena, effects: *fx.Effects) ai.Strike {
    const before = f.attackElapsed();
    const old = Pose.of(f, clock - tick);
    const move = f.currentMove(Move);
    const t = f.attackProgress();
    if (t < 0.38) f.turnTo(prey.pos, 4.1);
    f.timer -= tick;
    const blow = f.attack();
    switch (move) {
        .headbutt => if (f.timer > 0) return .{},
        .charge => {
            const progress = f.attackProgress();
            if (progress <= launch) return .{};
            const travel = blow.lunge * (ease(progress, launch, 1) - ease(t, launch, 1));
            const aim = calc.offsetXZ(f.pos, f.face, travel);
            const next = area.moveWithRadius(f.pos, aim, f.girth());
            if (calc.distXZ(next, aim) > 0.001) f.timer = 0;
            f.stride += calc.distXZ(f.pos, next) * tau / (4 * run_step);
            f.pos = next;
        },
        .sweep, .rake => {
            const elapsed = f.attackElapsed();
            for (cuts(move)) |cut| {
                if (before < cut.open and elapsed >= cut.open) f.landed = false;
                if (elapsed < cut.open or before >= cut.close) continue;
                const now = Pose.of(f, clock).edge(cut.side);
                const past = old.edge(cut.side);
                const radius = 0.19;
                defer props.sweep(effects, area, f.pos, now[0], now[1], radius);
                if (!prey.touchedBy(now[0], now[1], radius) and !prey.touchedBy(past[1], now[1], radius)) continue;
                if (ai.landBlow(f, blow, prey, area)) |hit| return .{ .hit = hit };
            }
            return .{};
        },
    }
    const skull = Pose.of(f, clock).ram();
    const radius = 0.41;
    defer props.charge(effects, area, f.pos, v(skull[1].x, f.pos.y, skull[1].z), radius);
    if (!prey.vulnerable or !combat.torsoStrike(f.pos, f.face, prey.pos, blow.reach, blow.zone.arc, area)) return .{};
    if (!prey.touchedBy(skull[0], skull[1], radius) and !prey.touchedBy(old.ram()[1], skull[1], radius)) return .{};
    f.timer = 0;
    return .{ .hit = f.hitOf(blow, f.face) };
}

pub const Interrupted = struct {
    elapsed: f32,
    age: f32 = 0,

    pub const vanish = combat.stagger_time;
};

pub fn breakOff(f: *Foe) void {
    if (f.state != .windup and f.state != .recover) return;
    f.devourer_cut = .{ .elapsed = f.attackElapsed() };
    if (f.state == .windup) f.cutShort(f.blow, f.attack().cooldown);
}

pub const Pose = struct {
    pos: V,
    face: V,
    fitting: wardrobe.Fitting = .{},
    clock: f32 = 0,
    stride: f32 = 0,
    pace: f32 = 0,
    crouch: f32 = 0,
    lean: f32 = 0,
    nod: f32 = 0,
    brace: f32 = 0,
    sway: f32 = 0,
    fall: f32 = 0,
    twist: f32 = 0,
    rush: f32 = 0,
    claws: [2]Claw = @splat(.{}),

    const Claw = struct { weight: f32 = 0, angle: f32 = 0, span: f32 = 0, height: f32 = 0 };

    fn slash(p: *Pose, move: Move, seconds: f32) void {
        const wide = move == .sweep;
        for (cuts(move)) |cut| {
            const u = ease(seconds, cut.open, cut.close);
            const gather = ease(seconds, cut.open - (if (wide) @as(f32, 0.67) else 0.51), cut.open - 0.08);
            const follow = 1 - ease(seconds, cut.close + 0.05, cut.close + (if (wide) @as(f32, 0.80) else 0.45));
            const weight = gather * follow;
            const drive = ease(seconds, cut.open - 0.13, cut.close - 0.05);
            const turn = weight * cut.side * (1 - 2 * drive);
            p.twist += 0.42 * turn;
            p.sway -= 0.22 * turn;
            p.lean += weight * (-0.18 + 0.53 * drive);
            p.nod += 0.13 * weight;
            p.crouch += weight * (0.22 + 0.24 * drive);
            p.claws[if (cut.side < 0) @as(usize, 0) else 1] = .{
                .weight = weight,
                .angle = cut.side * (if (wide) lerp(1.78, -1.31, u) else lerp(1.09, -0.56, u)),
                .span = if (wide) 1.13 + 0.36 * calc.arch(u) else 1.02 + 0.65 * calc.arch(u),
                .height = if (wide) 0.82 - 0.39 * u else lerp(1.54, 0.47, u),
            };
        }
    }

    pub fn of(f: *const Foe, time: f32) Pose {
        var p = Pose{ .pos = f.pos, .face = f.face, .fitting = f.fitting, .clock = f.lifeClock(time), .stride = f.stride, .pace = f.pace };
        const idle = f.fidgetWeight();
        if (idle > 0) {
            const phase = @mod(p.clock, 7.4);
            p.sway = -0.15 * idle * calc.window(phase, 0.70, 0.99, 1.08, 1.53);
            p.nod = 0.18 * idle * calc.window(phase, 0.86, 1.13, 1.26, 1.67);
            p.twist = 0.35 * idle * calc.window(phase, 0.72, 1, 1.21, 1.66);
        }
        const cut = if (f.state == .stunned or f.state == .stagger) f.devourer_cut else null;
        if (f.state == .windup or f.state == .recover or cut != null) {
            const elapsed = if (cut) |interrupted| interrupted.elapsed else f.attackElapsed();
            const blow = f.attack();
            const t = calc.ramp(elapsed, 0, blow.tell);
            const r = calc.ramp(elapsed - blow.tell, 0, blow.recover);
            switch (f.currentMove(Move)) {
                .sweep, .rake => |move| p.slash(move, elapsed),
                .headbutt => {
                    const rear = calc.window(t, 0, 0.52, 0.65, 0.94);
                    const drive = ease(t, 0.62, 1) * (1 - ease(r, 0.12, 0.79));
                    p.lean += -0.31 * rear + 0.79 * drive;
                    p.crouch = -0.18 * rear + 1.04 * drive;
                    p.nod += 0.33 * rear - 0.46 * drive + 0.17 * calc.window(r, 0.14, 0.32, 0.39, 0.86);
                    p.brace = 0.74 * rear - 0.23 * drive;
                },
                .charge => {
                    const lower = ease(t, 0, 0.33) * (1 - ease(r, 0.24, 0.91));
                    const drive = ease(t, 0.33, launch) * (1 - ease(r, 0.04, 0.75));
                    p.rush = drive;
                    p.crouch = 0.96 * lower + 0.17 * calc.window(r, 0, 0.12, 0.18, 0.38);
                    p.lean += -0.24 * lower + 0.89 * drive;
                    p.nod += -0.53 * lower + 0.13 * calc.window(r, 0.19, 0.42, 0.53, 0.88);
                    p.brace = -0.84 * lower;
                },
            }
            if (cut) |interrupted| p.relax(1 - ease(interrupted.age, 0, Interrupted.vanish));
        }
        const hit = f.recoil();
        p.lean -= 0.18 * hit.kick;
        p.crouch += 0.17 * hit.kick;
        p.nod += 0.21 * hit.follow;
        p.sway += 0.07 * hit.rebound - 0.11 * hit.follow - 0.21 * hit.side;
        p.brace += 0.38 * (hit.follow - hit.rebound);
        if (f.state == .stunned) {
            p.crouch += 0.78 * f.stunWeight();
            p.nod -= 0.52 * f.stunDrag();
            p.sway += 0.20 * f.stunSway() * f.stunDrag();
        }
        // A strike lands along its telegraphed lean, so the flinch gives way around it.
        const steady = switch (f.state) {
            .windup => calc.ease(f.attackElapsed(), 0, flinch_blend),
            .recover => 1 - calc.ease(f.attackElapsed() - f.attack().tell, 0, flinch_blend),
            else => @as(f32, 0),
        };
        p.lean -= 0.19 * (1 - steady) * f.hitFlinch();
        if (f.slain) |age| {
            p.fall = ease(age, 0, 0.75);
            const side: f32 = if (f.fate & 1 == 0) 1 else -1;
            p.pace *= 1 - p.fall;
            p.relax(1 - p.fall);
            p.sway += 0.35 * side * p.fall;
        }
        return p;
    }

    fn relax(p: *Pose, weight: f32) void {
        for (&p.claws) |*claw| claw.weight *= weight;
        inline for (.{ "sway", "nod", "crouch", "lean", "brace", "twist", "rush" }) |field| @field(p, field) *= weight;
    }

    pub fn bounds(p: Pose) paper.Bounds {
        return .{ .center = p.pos.add(v(0, 1.34, 0)).add(p.face.scale(0.19)), .radius = 2.58 };
    }

    const Arm = struct { shoulder: V, elbow: V, hand: V, tip: V };

    fn arm(p: Pose, frame: paper.Frame, side: f32) Arm {
        const shoulder = frame.point(v(side * 0.36, 0.06, -0.09));
        const swing = side * p.pace * @cos(p.stride - 0.21);
        const roll = calc.Rotation.of(side * 0.61 * p.brace);
        const rest = shoulder.add(roll.rollAbout(v(side * (0.33 + 0.16 * p.fall + 0.25 * p.rush), -0.35, -0.1 - 0.18 * swing), 0));
        var wrist = rest.add(roll.rollAbout(v(side * 0.12, -0.31 + 0.06 * @abs(swing), 0.52 + 0.24 * p.brace - 0.23 * swing + 0.06 * @sin(2.5 * p.clock + side)), 0));
        wrist.y = @max(wrist.y, 0.39 - 0.28 * p.fall);
        const claw = p.claws[if (side < 0) @as(usize, 0) else 1];
        const dir = calc.heading(claw.angle, 0);
        const hand = wrist.lerp(dir.scale(claw.span).add(up.scale(claw.height)), claw.weight);
        const elbow = rest.lerp(shoulder.lerp(hand, 0.54).add(v(side * 0.21, -0.16, -0.18)), claw.weight);
        const tip = hand.add(v(-side * 0.07, -0.31, 0.31).lerp(dir.scale(0.45).subtract(up.scale(0.15)), claw.weight));
        return .{ .shoulder = shoulder, .elbow = elbow, .hand = hand, .tip = tip };
    }

    pub fn edge(p: Pose, side: f32) [2]V {
        const a = p.arm(p.chest(), side);
        const world = model.frameOf(p.pos, p.face);
        return .{ world.point(a.elbow), world.point(a.tip) };
    }

    fn chest(p: Pose) paper.Frame {
        const breath = (1 - p.fall) * @sin(2.6 * p.clock);
        const sway = p.pace * @sin(p.stride);
        const weight = p.pace * @sin(p.stride - 0.34);
        const rise = p.pace * (0.5 - 0.5 * @cos(2 * p.stride - 0.42));
        const seat = v(0.12 * sway - 0.033 * breath, 1.16 + 0.034 * breath + 0.093 * rise - 0.32 * p.crouch - 0.84 * p.fall, 0.48 * p.lean + 0.05 * weight);
        return paper.Frame.turned(seat, p.twist + 0.16 * p.pace * @cos(p.stride - 0.22), -0.24 * p.lean - 0.65 * p.fall, p.sway - 0.13 * weight);
    }

    fn skull(p: Pose) paper.Frame {
        const lift = @max(p.claws[0].weight, p.claws[1].weight);
        const seat = p.chest().point(v(0, 0.46 + 0.16 * lift - 0.14 * p.fall, 0.33 - 0.24 * lift + 0.44 * p.lean + 0.39 * p.fall));
        const pitch = 0.78 + p.nod + 0.066 * p.pace * @sin(2 * p.stride - 0.86) + 0.11 * p.fall;
        return paper.Frame.turned(seat, p.twist * 0.57, pitch, p.sway - 0.078 * p.pace * @sin(p.stride - 0.49)).scaled(1.08);
    }

    fn ram(p: Pose) [2]V {
        const head = model.frameOf(p.pos, p.face).nested(p.skull());
        return .{ head.point(v(0, 0, -0.30)), head.point(v(0, -0.29, 0.42)) };
    }
};

const bone = Part.devourer_hood.pigment();
const flesh = Part.devourer_gills.pigment();
const horn = Part.devourer_roots.pigment();
const matrix = Part.devourer_brain.pigment();
const amber = Part.devourer_eyes.pigment();

fn socket(mask: Figure, border: [8]V, center: V, width: f32, height: f32, tilt: f32) void {
    var rim: [8]V = undefined;
    var hollow: [8]V = undefined;
    var inner: [8]V = undefined;
    for (0..8) |i| {
        const a = tau * number(i) / 8;
        const x = width * @cos(a);
        const offset = v(x, height * @sin(a) + tilt * x, -tilt * x);
        rim[i] = center.add(offset.scale(1.23));
        hollow[i] = center.add(offset).add(v(0, 0, 0.027));
        inner[i] = center.add(offset.scale(0.72)).subtract(v(0, 0, 0.115));
    }
    mask.join(&border, &rim, bone);
    mask.join(&rim, &hollow, tone(bone, 1.09));
    mask.plain().join(&hollow, &inner, 0x422339);
    mask.plain().fan(center.subtract(v(0, 0, 0.15)), &inner, 0x23172f);
}

fn skullMask(fig: Figure) void {
    const mask = fig.painted(.devourer_hood);
    const brow = [_]V{ v(0.38, 0.32, 0.29), v(0.30, 0.56, 0.21), v(0, 0.63, 0.20), v(-0.30, 0.56, 0.21), v(-0.38, 0.32, 0.29), v(-0.22, 0.11, 0.38), v(0, 0.035, 0.44), v(0.22, 0.11, 0.38) };
    socket(mask, brow, v(0, 0.32, 0.40), 0.154, 0.177, 0);
    for ([_]f32{ -1, 1 }) |side| {
        const temple = v(side * 0.71, 0.25, 0.12);
        const cheek = v(side * 0.74, -0.065, 0.14);
        const jaw = v(side * 0.53, -0.38, 0.21);
        const bridge = v(side * 0.29, -0.30, 0.41);
        const root = v(0, -0.19, 0.51);
        const eye = if (side > 0)
            [_]V{ cheek, temple, brow[0], brow[7], brow[6], root, bridge, jaw }
        else
            [_]V{ brow[6], brow[5], brow[4], temple, cheek, jaw, bridge, root };
        socket(mask, eye, v(side * 0.398, -0.045, 0.428), 0.209, 0.16, 0.29 * side);

        const notch = v(side * 0.235, -0.62, 0.49);
        const tip = v(side * 0.19, -1.02, 0.53);
        const split = v(side * 0.049, -1.04, 0.58);
        const nostril = v(side * 0.11, -0.78, 0.57);
        const ridge = v(0, -0.49, 0.588);
        const back = v(0, -0.91, 0.42);
        const face = if (side > 0) [_]V{ root, ridge, nostril, split, tip, notch, bridge } else [_]V{ root, bridge, notch, tip, split, nostril, ridge };
        mask.fan(v(side * 0.167, -0.58, 0.554), &face, tone(bone, 1.045));
        if (side > 0) {
            fig.plain().quad(ridge, back, split, nostril, 0x472a32);
        } else {
            fig.plain().quad(ridge, nostril, split, back, 0x472a32);
        }

        const contour = [_]V{ brow[2], brow[if (side > 0) @as(usize, 1) else 3], eye[2], temple, cheek, jaw, bridge, notch, tip, split, back };
        var prev: V = undefined;
        const nape = v(0, -0.16, -0.34);
        for (contour, 0..) |at, i| {
            const tail = calc.ease(-at.y, 0.22, 0.91);
            const base = v(at.x * 0.87, at.y * 0.96, -0.23 + 0.57 * tail);
            if (i != 0) {
                const last = contour[i - 1];
                if (side > 0) {
                    mask.quad(last, prev, base, at, tone(bone, 0.8));
                    mask.tri(nape, prev, base, tone(bone, 0.57));
                } else {
                    mask.quad(last, at, base, prev, tone(bone, 0.8));
                    mask.tri(nape, base, prev, tone(bone, 0.57));
                }
            }
            prev = base;
        }
        model.limb(fig.painted(.devourer_roots), &.{
            .{ .at = v(side * 0.49, 0.235, -0.03), .w = 0.23, .h = 0.225, .shade = 0.62 },
            .{ .at = v(side * 0.76, 0.26, -0.012), .w = 0.198, .h = 0.208 },
            .{ .at = v(side * 1.06, 0.31, 0.063), .w = 0.141, .h = 0.159, .shade = 0.82 },
            .{ .at = v(side * 1.28, 0.5, 0.135), .w = 0.105, .h = 0.114, .shade = 0.62 },
            .{ .at = v(side * 1.39, 0.75, 0.22), .w = 0.06, .h = 0.062, .shade = 0.5 },
            .{ .at = v(side * 1.37, 0.97 + 0.055 * side, 0.37), .w = 0.008, .h = 0.008, .shade = 0.32 },
        }, v(0, 0, 1), 7, horn, 310, 0.11);
    }
}

fn crystal(fig: Figure, root: V, tip: V, width: f32) void {
    const axis = tip.subtract(root);
    const basis = paper.basis(axis.normalize(), v(1, 0, 0), null);
    const base = paper.section(6, root, basis.x, basis.y, width * 0.76, width * 0.72);
    const seam = paper.section(6, root.lerp(tip, 0.32), basis.x, basis.y, width, width * 0.87);
    const crown = paper.section(6, root.lerp(tip, 0.75), basis.x, basis.y, width * 0.77, width * 0.66);
    fig.painted(.devourer_brain).join(&base, &seam, matrix);
    const gem = fig.painted(.devourer_eyes);
    gem.join(&seam, &crown, amber);
    gem.fan(tip, &crown, amber);
}

fn body(fig: Figure, p: Pose, frame: paper.Frame) void {
    const head = p.skull();
    model.limb(fig.painted(.devourer_gills), &.{
        .{ .at = v(0, 0.48 - 0.29 * p.fall, -0.13), .w = 0.21, .h = 0.20 },
        .{ .at = v(0, 0.69 - 0.14 * p.crouch - 0.46 * p.fall, -0.13), .w = 0.29, .h = 0.28, .shade = 0.67 },
        .{ .at = frame.point(v(0, -0.18, -0.08)), .w = 0.37, .h = 0.33, .shade = 0.82 },
        .{ .at = frame.point(v(0, 0.04, -0.11)), .w = 0.50, .h = 0.38 },
        .{ .at = frame.point(v(0, 0.25, -0.10)), .w = 0.46, .h = 0.37 },
        .{ .at = frame.point(v(0, 0.43, 0.02)), .w = 0.34, .h = 0.30 },
        .{ .at = head.point(v(0, 0, -0.10)), .w = 0.30, .h = 0.29, .shade = 0.56 },
    }, v(1, 0, 0), 10, flesh, 81, 0.13);
    const back = model.framed(fig, frame);
    crystal(back, v(0, 0.11, -0.24), v(-0.12, 1.00, -1.03), 0.186);
    crystal(back, v(0.15, 0.12, -0.22), v(0.61, 0.67, -0.87), 0.15);
    crystal(back, v(-0.21, 0.09, -0.21), v(-0.71, 0.51, -0.74), 0.138);
    crystal(back, v(0.09, -0.03, -0.28), v(0.29, 0.22, -0.97), 0.113);
    crystal(back, v(-0.12, -0.07, -0.25), v(-0.33, 0.16, -0.86), 0.091);
    skullMask(model.framed(fig, head));
}

fn footing(p: Pose, side: f32) V {
    const t = @mod(p.stride / tau + @as(f32, if (side > 0) 0 else 0.5), 1);
    const swing = calc.ramp(t, 0.5, 1);
    const travel = if (t < 0.5) 1 - 4 * t else 2 * calc.ease(swing, 0.11, 0.96) - 1;
    const lift = calc.arch(swing) * p.pace * (1 + 0.24 * @cos(std.math.pi * swing));
    const stance = 0.405 + 0.31 * p.fall;
    return v(side * (stance - 0.11 * p.pace + 0.105 * lift), 0.067 + 0.24 * lift, side * 0.09 + lerp(step_length, run_step, p.rush) * travel * p.pace);
}

fn limbs(fig: Figure, p: Pose, frame: paper.Frame, side: f32) void {
    const foot = footing(p, side);
    const hip = v(0.21 * side, 0.67 - 0.16 * p.crouch - 0.45 * p.fall, -0.13);
    const ankle = foot.add(v(-0.044 * side, 0.17, -0.08));
    const knee = paper.twoBone(hip, ankle, 0.45, 0.43, v(0.51 * side, 0, 1)).middle;
    model.limb(fig, &.{
        .{ .at = hip, .w = 0.212, .h = 0.2, .shade = 0.67 },
        .{ .at = hip.lerp(knee, 0.47), .w = 0.194, .h = 0.209 },
        .{ .at = knee, .w = 0.158, .h = 0.158 },
        .{ .at = knee.lerp(ankle, 0.51), .w = 0.122, .h = 0.125, .shade = 0.74 },
        .{ .at = ankle, .w = 0.104, .h = 0.108 },
        .{ .at = foot, .w = 0.133, .h = 0.101 },
    }, v(1, 0, 0), 7, flesh, 133, 0.1);
    for ([_]f32{ -1, 0, 1, 2 }) |i| {
        const claw = if (i == 2) v(-0.05 * side, 0, -0.24) else v(0.18 * i, 0, 0.30 - 0.10 * @abs(i));
        const joint = foot.add(claw.scale(0.59)).add(v(0.04 * side, 0.006, 0));
        model.limb(fig, &.{
            .{ .at = foot, .w = 0.081, .h = 0.072 },
            .{ .at = joint, .w = 0.044, .h = 0.047 },
            .{ .at = foot.add(claw).subtract(v(0, 0.067, 0)), .w = 0.011, .h = 0.009 },
        }, up, 4, flesh, 390, 0.04);
    }
    const a = p.arm(frame, side);
    const curve = v(side * 0.057, -0.035, -0.04);
    model.limb(fig, &.{
        .{ .at = a.shoulder, .w = 0.245, .h = 0.238, .shade = 0.78 },
        .{ .at = a.shoulder.lerp(a.elbow, 0.41).add(curve), .w = 0.216, .h = 0.216 },
        .{ .at = a.elbow, .w = 0.119, .h = 0.126, .shade = 0.66 },
        .{ .at = a.elbow.lerp(a.hand, 0.45).subtract(curve), .w = 0.162, .h = 0.168 },
        .{ .at = a.hand, .w = 0.134, .h = 0.132 },
    }, up, 7, flesh, 227, 0.085);
    const axis = up.crossProduct(a.tip.subtract(a.hand)).normalize();
    for ([_]f32{ -1, 0, 1 }) |i| {
        const knuckle = a.hand.lerp(a.tip, 0.44).add(axis.scale(0.17 * i)).add(v(0, 0.088, 0.078));
        const tip = a.tip.add(axis.scale(0.17 * i)).add(v(0, 0.055 * @abs(i), 0));
        model.limb(fig.painted(.devourer_roots), &.{
            .{ .at = a.hand.add(axis.scale(0.115 * i)), .w = 0.092, .h = 0.094, .shade = 0.52 },
            .{ .at = knuckle, .w = 0.073, .h = 0.079 },
            .{ .at = knuckle.lerp(tip, 0.57).add(v(0, 0.042, 0.026)), .w = 0.049, .h = 0.052 },
            .{ .at = tip, .w = 0.006, .h = 0.006 },
        }, axis, 5, horn, 441, 0.04);
    }
}

pub fn dress(p: Pose, flash: bool, mesh: *paper.Mesh) void {
    const fig = Figure{ .mesh = mesh.start(), .map = .{ .frame = model.frameOf(p.pos, p.face), .seed = 17, .facet_contrast = 0.52 }, .flash = flash, .fitting = p.fitting };
    const frame = p.chest();
    body(fig, p, frame);
    for ([_]f32{ -1, 1 }) |side| limbs(fig.painted(.devourer_gills), p, frame, side);
    for (mesh.vertices.items) |*vertex| vertex.p.y = @max(vertex.p.y, p.pos.y);
}

const expect = std.testing.expect;

test "devourer keeps the strike pose as a stun takes over, then lets the arms and skull settle" {
    for (std.enums.values(Move)) |move| {
        var f = Foe.spawn(.fungal_devourer, calc.zero);
        f.windUpMove(Move, move);
        f.setWindupProgress(0.83);
        const before = Pose.of(&f, 1);
        f.daze(f.stunThreshold());
        const after = Pose.of(&f, 1);
        try expect(before.skull().origin.distance(after.skull().origin) < 0.001);
        for ([_]f32{ -1, 1 }) |side| try expect(before.edge(side)[1].distance(after.edge(side)[1]) < 0.001);
        try expect(f.devourer_cut != null and f.recharge[f.blow] > 0);
        f.ageCuts(Interrupted.vanish);
        const eased = Pose.of(&f, 1 + Interrupted.vanish);
        try expect(f.devourer_cut == null and eased.rush == 0 and eased.claws[0].weight == 0 and eased.claws[1].weight == 0);
    }
}

test "devourer plants each foot for half a stride and carries the chest over it" {
    const f = Foe.spawn(.fungal_devourer, calc.zero);
    var p = Pose.of(&f, 0);
    p.pace = 1;
    for ([_]f32{ 0, 1 }) |rush| for ([_]f32{ 1, -1 }, 0..) |side, half| {
        p.rush = rush;
        var start: V = undefined;
        for (0..51) |i| {
            p.stride = tau * number(50 * half + i) / 100;
            const travel = 4 * lerp(step_length, run_step, rush) * p.stride / tau;
            const plant = footing(p, side).add(v(0, 0, travel));
            if (i == 0) start = plant;
            try expect(plant.distance(start) < 0.0001);
            if (i == 25) {
                try expect(footing(p, -side).y - plant.y > 0.23);
                try expect(p.chest().origin.x * side > 0.10);
            }
        }
    };
}

test "a hit late in the devourer's warning leaves its lean alone as the blow lands" {
    var f = Foe.spawn(.fungal_devourer, calc.zero);
    for (std.enums.values(Move)) |move| {
        f.windUpMove(Move, move);
        f.setWindupProgress(1);
        f.flash = 1;
        try std.testing.expect(f.hitFlinch() == 1);
        const last = Pose.of(&f, 0);
        f.finishWindup();
        try std.testing.expectApproxEqAbs(last.lean, Pose.of(&f, 0).lean, 0.001);
        f.setRecoverProgress(0.5);
        const struck = Pose.of(&f, 0);
        f.flash = 0;
        try std.testing.expectApproxEqAbs(0.19, Pose.of(&f, 0).lean - struck.lean, 0.001);
    }
}

test "devourer keeps its toes down and its skull within bounds through each move" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var f = Foe.spawn(.fungal_devourer, v(2, 0.1, -4));
    f.face = v(0.6, 0, 0.8);
    var count: usize = 0;
    var last_tell: Pose = undefined;
    for (std.enums.values(Move)) |move| {
        f.windUpMove(Move, move);
        for (0..43) |i| {
            if (i <= 20) {
                f.setWindupProgress(number(i) / 20);
            } else if (i <= 41) {
                if (i == 21) f.finishWindup();
                f.setRecoverProgress(number(i - 21) / 20);
            } else f.slain = corpse_hold;
            const pose = Pose.of(&f, number(i) * 0.1);
            if (i == 20) {
                last_tell = pose;
                switch (move) {
                    .headbutt, .charge => try expect(pose.lean > 0.6),
                    .sweep, .rake => try expect(pose.claws[1].weight == 1),
                }
            }
            if (i == 21) {
                try std.testing.expectApproxEqAbs(last_tell.lean, pose.lean, 0.001);
                try std.testing.expectApproxEqAbs(last_tell.nod, pose.nod, 0.001);
            }
            dress(pose, false, &mesh);
            const size = mesh.vertices.items.len / 3;
            if (count == 0) count = size;
            try expect(!mesh.out_of_memory and size == count and size <= 1950);
            var low: f32 = 10;
            var high: f32 = 0;
            for (mesh.vertices.items) |vertex| {
                try expect(pose.bounds().contains(vertex.p));
                low = @min(low, vertex.p.y - f.pos.y);
                high = @max(high, vertex.p.y - f.pos.y);
            }
            try expect(low >= 0 and high < marks.bar);
            try expect(low < 0.001);
        }
        f.slain = null;
    }
}
