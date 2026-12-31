const std = @import("std");
const V = @import("raylib").Vector3;
const v = V.init;
const paper = @import("paper.zig");
const model = @import("creature_figure.zig");
const Figure = model.Figure;
const calc = @import("calc.zig");
const motion = @import("hero_motion.zig");

pub const ivory = 0xb2a789;
pub const bone = 0x958972;
pub const joint = 0x6f594b;
const hollow = 0x1f1924;
const rust = 0x7e4530;
const iron = 0x3e3e45;
const worn_iron = 0x64564b;
const leather = 0x452e2d;
const sides = [_]f32{ -1, 1 };
const front = v(0, 0, 1);
const up = v(0, 1, 0);

const arena = @import("arena.zig");
const Foe = @import("foe.zig").Foe;
const ai = @import("foe_ai.zig");
const combat = @import("combat.zig");
const fx = @import("fx.zig");
const wardrobe = @import("wardrobe.zig");
const tick = @import("sim_time.zig").tick;
const ease = calc.ease;
const lerp = std.math.lerp;
pub const size = 1.3;
const scale = 0.0122 * size;
pub const corpse_hold = 2.6;
pub const marks = paper.Marks{ .bar = 2.16 * size, .lock = 1.22 * size };
pub const shield_hp = 30;
pub const shove = 12.5;
pub const slam_shove = 10;
const block_time = 0.19;
const idle_cycle = 6;
pub const break_time = 0.62;
const break_reel = 0.43;
const stuck_until = 0.46;
pub const chase_speed: f32 = 2.2;
pub const melee_range = 1.43 * size;

pub fn cadence(travel_speed: f32) f32 {
    return strideOver(travel_speed, travel_speed);
}

pub const Move = enum(u8) {
    cut,
    backhand,
    push,
    smash,

    pub fn of(f: *const Foe) Move {
        return f.currentMove(Move);
    }

    pub fn commit(m: Move) f32 {
        return switch (m) {
            .cut => 0.48,
            .backhand => 0.55,
            .smash => 0.72,
            .push => 0.54,
        };
    }
};

pub fn available(f: *const Foe, m: Move, distance: f32) bool {
    const shielded = f.shield_hp > 0;
    return switch (m) {
        .cut => !shielded or distance > 1.11 * size or !f.ready(Move, .push),
        .backhand => false,
        .push => shielded,
        .smash => !shielded,
    };
}

pub fn touchingDown(f: *const Foe) bool {
    return Move.of(f) == .smash and f.recoverProgress() < 0.18;
}

pub fn followUp(f: *Foe) bool {
    if (f.timer > 0 or Move.of(f) != .cut) return false;
    f.windUpMove(Move, .backhand);
    return true;
}

pub fn strideOver(distance: f32, travel_speed: f32) f32 {
    return std.math.tau * distance / cycleOver(travel_speed);
}

fn cycleOver(travel_speed: f32) f32 {
    return size * (0.6 + 0.426 * travel_speed);
}

fn brace(t: f32) f32 {
    return calc.window(t, 0, 0.6, 3.8, 4.5);
}

fn guardOf(f: *const Foe, clock: f32) f32 {
    if (f.shield_hp == 0 or f.climb != null) return 0;
    return switch (f.state) {
        .idle => brace(@mod(f.idleClock(clock), idle_cycle)) * f.idleBlend(),
        .chase => 1,
        .windup => switch (Move.of(f)) {
            .push => 1,
            .cut => 1 - ease(f.attackProgress(), 0, 0.32),
            .backhand, .smash => 0,
        },
        .recover => switch (Move.of(f)) {
            .push => 1,
            .backhand => ease(f.recoverProgress(), 0.61, 1),
            .cut, .smash => 0,
        },
        .fleeing, .returning, .stagger, .stunned, .crouch, .dash, .fallen => 0,
    };
}

pub fn hookShield(f: *Foe, direction: V, held: V, clock: f32, area: *arena.Arena, effects: *fx.Effects) bool {
    return guardHit(f, direction, 0, held, clock, area, effects);
}

pub fn block(f: *Foe, direction: V, damage: f64, clock: f32, area: *arena.Arena, effects: *fx.Effects) bool {
    return guardHit(f, direction, damage, null, clock, area, effects);
}

fn guardHit(f: *Foe, direction: V, damage: f64, hook: ?V, clock: f32, area: *arena.Arena, effects: *fx.Effects) bool {
    if (f.hp == 0 or guardOf(f, clock) < 0.8 or calc.dotXZ(f.face, direction) > -0.48) return false;
    const center = Pose.of(f, clock, area).shieldCenter();
    const at = center.add(f.face.scale(0.06));
    f.provoke();
    if (hook) |held| {
        const span = std.math.clamp(calc.distXZ(center, held) - 0.72, 0.35, 2.65);
        f.shield_pull = calc.faceToward(center, held, f.face).scale(span);
        f.shield_hp = 0;
        f.shield_damage = .{};
    } else f.shield_hp -|= f.shield_damage.take(damage);
    const broken = f.shield_hp == 0;
    f.shield_impact = if (broken) break_time else block_time;
    effects.burstAt(.spark, at, f.face, if (broken and hook == null) 28 else 15, if (broken) 1.5 else 1.05);
    for (sides) |s| {
        const out = calc.rightXZ(f.face).scale(s).add(f.face.scale(0.35));
        effects.spurtScaled(.spark, at, out, if (broken) 1.5 else 1, 1.25);
    }
    if (broken) {
        f.shield_origin = center;
        if (hook == null) effects.burstAt(.stone_chip, center, f.face, 12, 1.1);
        f.staggerFor(break_reel, direction);
    }
    return true;
}

const slip = 0.34;

fn tornCenter(f: *const Foe, pull: V, t: f32) V {
    const loose = calc.ramp(t, slip, 0.89);
    const side = calc.rightXZ(pull.normalize());
    const height = 0.29 * calc.parabola(calc.ramp(t, 0.05, 0.76)) - (f.shield_origin.y - f.pos.y - 0.22) * loose * loose;
    return f.shield_origin.add(pull.scale(ease(t, 0.06, 0.77))).add(side.scale(0.78 * loose)).add(v(0, height, 0));
}

pub fn hookedCenter(f: *const Foe) ?V {
    const pull = f.shield_pull orelse return null;
    const t = 1 - f.shield_impact / break_time;
    return if (t <= slip) tornCenter(f, pull, t) else null;
}

pub fn tension(f: *const Foe) f32 {
    return calc.window(1 - f.shield_impact / break_time, 0, 0.19, 0.24, slip + 0.07);
}

const takeoff = 0.27;

fn flight(t: f32) f32 {
    return calc.ramp(t, takeoff, 1);
}

fn chop(t: f32) f32 {
    return std.math.pow(f32, calc.ramp(t, Move.commit(.smash), 1), 1.5);
}

pub fn jumpHeight(t: f32) f32 {
    const u = flight(t);
    return 0.87 * size * calc.parabola(u);
}

pub fn advance(f: *Foe, prey: ai.Prey, area: *arena.Arena, effects: *fx.Effects) ai.Strike {
    const move = Move.of(f);
    const before = f.attackProgress();
    const b = f.attack();
    const next = f.timer - tick;
    const t = f.attackProgressAt(next);
    const previous = if (t >= move.commit() and (move != .smash or t >= 0.91)) Pose.of(f, 0, area) else null;
    f.timer = next;
    if (before < move.commit()) {
        const airborne = move == .smash and before >= takeoff;
        f.turnTo(prey.pos, if (airborne) 2.6 else 5.5);
        if (move == .smash and t >= takeoff) {
            const standoff = 1.08 * size;
            const remaining = calc.distXZ(f.pos, prey.pos) - standoff;
            f.leap_distance = std.math.clamp(remaining / (1 - flight(before)), 0, b.trigger - standoff);
        }
    }
    const step = if (move == .smash) travel: {
        f.hop_height = jumpHeight(t);
        break :travel (flight(t) - flight(before)) * f.leap_distance;
    } else @min(@max(0, calc.distXZ(f.pos, prey.pos) - 0.79 * size), (ease(t, 0.1, 0.82) - ease(before, 0.1, 0.82)) * (if (move == .backhand) @as(f32, 0.72) else 0.24) * size);
    if (step > 0) f.pos = area.moveAlong(f.pos, f.face, step);
    var outcome = ai.Strike{};
    if (previous) |old| {
        const props = @import("game_props.zig");
        const now = Pose.of(f, 0, area);
        const eligible = !f.landed and prey.vulnerable and combat.torsoStrike(f.pos, f.face, prey.pos, b.reach, b.zone.arc, area);
        const contact: bool = if (move == .push) push: {
            const start = old.shieldCenter();
            const end = now.shieldCenter();
            const hit = eligible and prey.touchedBy(start, end, 0.35);
            props.sweep(effects, area, f.pos, start, end, 0.35);
            break :push hit;
        } else swing: {
            const start = old.blade();
            const edge = now.blade();
            const hit = eligible and swept(start, edge, prey);
            props.sweep(effects, area, f.pos, start[1], edge[1], 0.17);
            props.sweep(effects, area, f.pos, edge[0], edge[1], 0.17);
            break :swing hit;
        };
        if (contact) {
            f.landed = true;
            outcome.hit = f.hitOf(b, calc.faceToward(f.pos, prey.pos, f.face));
        }
    }
    if (f.timer <= 0) {
        f.hop_height = 0;
        f.finishWindup();
        if (move == .smash) {
            f.slam_target = null;
            const tip = Pose.of(f, 0, area).blade()[1];
            const at = area.walkingPoint(v(tip.x, f.pos.y, tip.z));
            f.slam_target = v(f.pos.x, at.y, f.pos.z);
            if (!fx.splashAt(effects, at, area, 38, 2.1)) {
                slamDebris(effects, at, f.face, area);
                effects.dent(at, f.face, 0.42 * size, area);
            }
            outcome.tremor = .{ .at = at, .strength = if (f.landed) 2 else 1.3, .duration = slam_shake };
        }
    }
    return outcome;
}

const slam_shake = 0.3;

pub fn freeAxe(f: *const Foe, effects: *fx.Effects, area: *arena.Arena) void {
    if (f.slam_target == null or Move.of(f) != .smash) return;
    const left = f.attack().recover * (1 - stuck_until);
    if (f.recoverLeft() > left or f.recoverLeft() + tick * f.recover_rate <= left) return;
    const edge = Pose.of(f, 0, area).blade()[1];
    const foot = area.walkingPoint(v(edge.x, f.pos.y, edge.z));
    const pull = ai.Dust{ .count = 6, .speed = 0.68, .size = 0.78, .splash = 0.86 };
    if (combat.clearLevelTorso(f.pos, foot, area)) pull.kick(foot, f.face.negate(), 1, effects, area);
}

const slam_ring = 0.5 * size;

test "axe pull breaks the surface once even through extended recovery" {
    const area = try arena.testArena();
    defer area.destroy();
    var f = Foe.spawn(.skeleton_warrior, calc.zero);
    f.shield_hp = 0;
    f.windUpMove(Move, .smash);
    f.finishWindup();
    f.slam_target = f.pos;
    const edge = Pose.of(&f, 0, area).blade()[1];
    f.reel(2 * f.attack().recover);
    var effects = fx.Effects{};
    while (f.timer > 0) {
        f.timer -= tick;
        freeAxe(&f, &effects, area);
        if (f.recoverProgress() < stuck_until) try std.testing.expectEqual(0, effects.next_particle);
    }
    try std.testing.expectEqual(6, effects.next_particle);
    for (effects.particles[0..effects.next_particle]) |piece| {
        try std.testing.expect(piece.kind == .landing_dust and calc.distXZ(edge, piece.pos) < 0.13);
    }
}
const slam_dust = ai.Dust{ .count = 3, .splash = 1.2, .speed = 1.3, .size = 1.5 };

fn slamDebris(effects: *fx.Effects, at: V, face: V, area: *arena.Arena) void {
    const across = calc.rightXZ(face);
    for (sides) |s| {
        const out = across.scale(s * 1.35).add(face.scale(0.28));
        effects.burstScaled(.landing_dust, at, out, 12, 1.1, 1.7);
        effects.burst(.cave_smoke, at, out, 3, 0.75);
    }
    slam_dust.ring(at, slam_ring, 12, 1, effects, area);
    effects.burstScaled(.stone_chip, at, face.scale(0.42), 22, 1.65, 1.3);
}

fn swept(a: [2]V, b: [2]V, prey: ai.Prey) bool {
    return prey.touchedBy(a[0], b[0], 0.17) or prey.touchedBy(a[1], b[1], 0.17) or prey.touchedBy(b[0], b[1], 0.17);
}

fn planting(age: f32) f32 {
    return ease(age, 0, 0.39);
}

pub const Pose = struct {
    pos: V,
    face: V,
    fitting: wardrobe.Fitting = .{},
    stride: f32 = 0,
    pace: f32 = 0,
    travel_speed: f32 = chase_speed,
    climb: arena.Climb.Pose = .{},
    guard: f32 = 0,
    glance: f32 = 0,
    brace_weight: f32 = 0,
    settle: f32 = 0,
    move: ?Move = null,
    progress: f32 = 0,
    recovery: f32 = 0,
    lift: f32 = 0,
    recoil: f32 = 0,
    sag: f32 = 0,
    shielded: bool = true,
    block_recoil: f32 = 0,
    shield_origin: V = v(0, 0, 0),
    planted: V = v(0, 0, 0),
    breaking: f32 = 0,
    torn: bool = false,
    death: ?f32 = null,

    pub fn of(f: *const Foe, clock: f32, area: *arena.Arena) Pose {
        var pose = Pose{ .pos = f.pos, .face = f.face, .fitting = f.fitting, .stride = f.stride, .pace = f.pace, .climb = arena.Climb.pose(f.climb, area), .lift = f.hop_height, .recoil = f.wince(), .death = f.slain, .shielded = f.shield_hp > 0 };
        if (f.shield_impact > 0) {
            if (pose.shielded) {
                pose.block_recoil = calc.window(1 - f.shield_impact / block_time, 0, 0.22, 0.28, 1);
            } else {
                pose.breaking = f.shield_impact / break_time;
                pose.torn = f.shield_pull != null;
                pose.shield_origin = pose.local(if (f.shield_pull) |pull| tornCenter(f, pull, 1 - pose.breaking) else f.shield_origin);
            }
        }
        pose.travel_speed *= std.math.lerp(1, ai.Wander.speed_scale, f.patrolBlend());
        const blend = f.idleBlend() * (1 - planting(f.slain orelse 0));
        if (blend > 0) {
            pose.idle(f.idleClock(clock));
            pose.brace_weight *= blend;
            pose.glance *= blend;
            pose.settle *= blend;
        }
        const hit = f.recoil();
        if (f.state == .stagger) pose.recoil = hit.kick - 0.25 * hit.rebound;
        pose.glance += 0.12 * hit.rebound - 0.24 * hit.follow + 0.46 * hit.side;
        if (f.state == .stunned) {
            pose.recoil = f.hitFlinch() - 0.91 * f.stunWeight();
            pose.sag = f.stunDrag();
            pose.glance += 0.4 * f.stunSway() * pose.sag;
        }
        pose.guard = guardOf(f, clock);
        if (f.state == .windup or f.state == .recover) {
            pose.move = Move.of(f);
            pose.progress = f.attackProgress();
            if (pose.move == .smash and pose.death == null) pose.lift = jumpHeight(pose.progress);
            if (f.state == .recover) pose.recovery = f.recoverProgress();
            if (f.state == .recover and pose.move == .smash) {
                pose.glance += 0.58 * calc.window(pose.recovery, 0.10, 0.28, 0.34, 0.51) - 0.36 * calc.window(pose.recovery, 0.5, 0.63, 0.67, 0.92);
                if (f.slam_target) |anchor| pose.planted = pose.local(anchor).clampValue(0, 12);
            }
        }
        return pose;
    }

    pub fn idle(p: *Pose, clock: f32) void {
        const t = @mod(clock, idle_cycle);
        p.brace_weight = brace(t);
        p.guard = if (p.shielded) p.brace_weight else 0;
        p.settle = @sin(t * std.math.tau / 3);
        p.glance = 0.78 * calc.window(t, 0.68, 1.27, 1.88, 2.43) - 0.82 * calc.window(t, 2.28, 2.95, 3.42, 3.98);
    }

    fn point(p: Pose, at: V) V {
        return model.frameOf(p.pos, p.face).point(at.scale(scale)).add(v(0, p.lift, 0));
    }

    fn local(p: Pose, at: V) V {
        return @import("melee.zig").localPoint(p.pos, p.face, at).scale(1.0 / scale);
    }

    pub fn blade(p: Pose) [2]V {
        const haft = Rig.of(p).haft;
        const edge = axeEdge(-1, broad_reach);
        return .{ p.point(haft.point(axe_head.add(edge[3]))), p.point(haft.point(axe_head.add(edge[0]))) };
    }

    fn shieldCenter(p: Pose) V {
        return p.point(Rig.of(p).guard.origin);
    }

    fn looseShield(p: Pose) paper.Frame {
        const t = 1 - p.breaking;
        const peel = ease(t, 0.06, 0.42);
        const spin = calc.ramp(t, 0.2, 1);
        return frame(p.shield_origin, -0.42 * peel + 3.1 * spin, 0.05 + 0.49 * peel + 4.1 * spin, 0.03 - 1.9 * spin).scaled(1 - ease(t, 0.73, 1));
    }

    pub fn bounds(p: Pose) paper.Bounds {
        const center = p.pos.add(v(0, 1.1 * size + p.lift, 0));
        if (p.breaking > 0) return .{ .center = center, .radius = p.point(p.shield_origin).subtract(center).length() + 2.5 };
        return .{ .center = center, .radius = if (p.death != null or p.move != null or p.climb.weight > 0) 2.25 * size else 1.6 * size };
    }
};

const Gait = struct {
    weight: f32,
    phase: f32,
    cycle: f32,
    swing: f32,
    drag: f32,
    sway: f32,
    bob: f32,
    loll: f32,
    slump: f32,

    const splinted = 1;
    const splint_lands = 0.56;
    const reach = 72;

    fn of(p: Pose, plant: f32) Gait {
        const weight = p.pace * (1 - plant) * (1 - p.climb.weight);
        const phase = @mod(p.stride / std.math.tau, 1);
        const now = support(phase);
        const late = support(phase - 0.09);
        return .{
            .weight = weight,
            .phase = phase,
            .cycle = cycleOver(p.travel_speed) / scale,
            .swing = weight * @cos(std.math.tau * phase),
            .drag = weight * @cos(std.math.tau * (phase - 0.07)),
            .sway = weight * now.sway,
            .bob = weight * (7 * now.rise - 4),
            .loll = weight * late.sway,
            .slump = weight * (1 - late.rise),
        };
    }

    fn support(phase: f32) struct { sway: f32, rise: f32 } {
        const u = @mod(phase, 1);
        if (u < splint_lands) {
            const vault = calc.arch(u / splint_lands);
            return .{ .sway = vault, .rise = vault };
        }
        const vault = calc.arch((u - splint_lands) / (1 - splint_lands));
        return .{ .sway = -0.6 * vault, .rise = 0.45 * vault };
    }

    fn stanceEnd(g: Gait, s: f32) f32 {
        return @min(if (s == splinted) @as(f32, 0.5) else 0.62, reach / g.cycle);
    }

    fn foot(g: Gait, s: f32) struct { at: V, pitch: f32, turn: f32 } {
        const dragged = s == splinted;
        const phase = @mod(g.phase - if (dragged) @as(f32, splint_lands) else 0, 1);
        const stance = g.stanceEnd(s);
        const travel = calc.ramp(phase, stance, 1);
        const ahead = g.cycle * (0.5 * stance - phase + ease(travel, 0, 1));
        const upstroke = calc.arch(travel);
        const stride = motion.stride(phase, 0);
        const shin = stride.hip - stride.knee;
        const flex = 36 * (2 - @cos(stride.hip) - @cos(shin));
        const pitch = if (dragged)
            -0.42 * calc.window(phase, stance - 0.1, stance + 0.03, 0.86, 1)
        else
            (stride.foot + 0.18 * shin) * upstroke - 0.26 * calc.window(phase, stance - 0.1, stance, stance + 0.03, 0.81);
        const sole = 8 * @cos(pitch) + @max(8 * @sin(pitch), -24 * @sin(pitch));
        const clearance = upstroke * if (dragged) @as(f32, 0.8) else 3 + 0.36 * flex;
        return .{
            .at = v(if (dragged) 15 * s else 12 * s, sole + clearance, ahead - 2),
            .pitch = pitch,
            .turn = if (dragged) 0.42 * s else 0.055 * s,
        };
    }
};

const Rig = struct {
    ribs: paper.Frame,
    head: paper.Frame,
    haft: paper.Frame,
    guard: paper.Frame,
    support: V,
    pelvis: paper.Frame,
    gait: Gait,

    fn of(p: Pose) Rig {
        const age = p.death orelse 0;
        const plant = planting(age);
        const lean = ease(age, 0.08, 0.58);
        const gait = Gait.of(p, plant);
        const moving = gait.weight;
        const drag = gait.drag;
        const climb = p.climb;
        const raised = @max(p.guard, ease(p.breaking, 0.65, 1)) * (1 - plant);
        const ready = p.brace_weight;
        const carry = v(-42 - 4 * raised - 6 * gait.sway, 66 + 6 * raised + gait.bob - 2 * drag, 14 - 12 * drag);
        var hand = v(-67 + 8 * ready, 109 + raised * 7 + 2 * p.settle, 26 + 9 * ready).lerp(carry, moving);
        var yaw: f32 = -0.08;
        var pitch = lerp(0.34 - 0.3 * ready, -1.25 + 0.12 * drag, moving);
        var roll = -0.17 + 0.46 * moving;
        var edge_turn: f32 = 0;
        var shift: f32 = 0;
        var bank = 0.18 * gait.sway;
        var twist = lerp(-0.29 - ready * 0.18 + p.glance * 0.19, -0.18 * raised, moving) - drag * 0.1;
        var crouch = (@max(raised, ready) * 6 + p.settle * 1.4) * (1 - moving) - gait.bob;
        var bend = 0.2 * moving + 0.07 * gait.slump + ready * 0.09;
        var cut: f32 = 0;
        var two: f32 = 0;
        var push: f32 = 0;
        const t = p.progress;
        if (p.move) |move| {
            const fast = if (move == .smash) chop(t) else ease(t, move.commit(), 1);
            const weight = (switch (move) {
                .cut => @as(f32, 1),
                .smash => 1 - ease(p.recovery, 0.60, 1),
                .backhand, .push => 1 - ease(p.recovery, 0.12, 1),
            }) * (1 - plant);
            switch (move) {
                .cut, .backhand => {
                    const back = move == .backhand;
                    const k = weight * (if (back) @as(f32, 1) else ease(t, 0, move.commit()));
                    cut = k;
                    const turn = if (back) 0.5 * (1 - ease(t, 0, move.commit())) else 1 - 0.5 * ease(p.recovery, 0, 1);
                    edge_turn = std.math.pi * turn * k;
                    const a = if (back) lerp(@as(f32, 0.87), -1.52, fast) else lerp(@as(f32, -1.52), 0.87, fast);
                    hand = hand.lerp(v(59 * @sin(a) - 9, 104 - 11 * a, 59 * @cos(a) + 9), k);
                    yaw = lerp(yaw, a, k);
                    pitch = lerp(pitch, -1.65 - 0.24 * a, k);
                    roll *= 1 - k;
                    twist = lerp(twist, a * 0.72, k);
                    bend += 0.19 * k;
                },
                .push => {
                    push = weight * (fast - 0.28 * calc.window(t, 0, 0.51, 0.52, 0.95));
                    twist -= 0.42 * push;
                    bend += 0.26 * push;
                },
                .smash => {
                    const load = calc.window(t, 0, 0.15, 0.16, 0.32);
                    const draw = ease(t, 0.12, 0.64);
                    const hang = calc.window(t, 0.26, 0.61, 0.66, 0.88);
                    const catch_up = calc.window(p.recovery, 0, 0.09, 0.1, 0.38);
                    const strain = calc.window(p.recovery, 0.17, stuck_until, 0.49, 0.72);
                    const pull = ease(p.recovery, stuck_until, 0.61);
                    const wrench = calc.window(p.recovery, stuck_until, 0.54, 0.58, 0.81);
                    const drop = ease(t, 0.76, 1);
                    two = weight * ease(t, 0, takeoff);
                    const raised_hand = v(-14 + 9 * draw, 113 + 61 * draw - 18 * load, 42 - 14 * draw);
                    const impact = v(3, 47 + 23 * pull, 50 - 9 * pull).add(p.planted.scale(1 - pull));
                    const grip_at = raised_hand.lerp(impact, fast).add(v(-6, 0, 34).scale(calc.arch(fast)));
                    hand = hand.lerp(grip_at, two);
                    pitch = lerp(pitch, lerp(-0.4 + 1.15 * draw, -2.41 + 0.25 * pull, fast), two);
                    yaw = lerp(yaw, -0.19 * hang, two);
                    roll = lerp(roll, -0.16 * hang, two);
                    edge_turn = std.math.pi / 2.0 * two;
                    twist = lerp(twist, -0.38 * load + 0.31 * hang - 0.14 * drop, two);
                    shift = weight * (-7 * load + 5 * hang + 6 * catch_up - 9 * wrench);
                    bank = weight * (0.16 * load - 0.29 * hang - 0.18 * drop - 0.19 * strain + 0.32 * wrench);
                    crouch += weight * (20 * load - 4 * hang + 22 * drop + 9 * catch_up - 4 * strain - 10 * pull);
                    bend += weight * (0.33 * load - 0.21 * hang + 0.77 * drop + 0.15 * catch_up - 0.13 * strain - 0.28 * pull);
                },
            }
        }
        hand = hand.lerp(v(-55, 76, 32), p.sag);
        pitch = lerp(pitch, -0.86, p.sag);
        hand = hand.lerp(v(-23, climb.rung(-1, 3) / scale, 28), climb.weight);
        hand = hand.lerp(v(-44, 55, 60), plant);
        pitch = lerp(pitch, -std.math.pi, plant);
        yaw *= 1 - plant;
        roll *= 1 - plant;
        const haft = frame(hand, yaw, pitch, roll).nested(frame(v(0, 0, 0), edge_turn, 0, 0));
        crouch = lerp(crouch, 34, lean);
        bend = lerp(bend, 0.96, lean) - (p.recoil * 0.24 + p.block_recoil * 0.09) * (1 - plant);
        twist += 0.1 * p.block_recoil;
        if (p.torn) {
            const tug = calc.window(1 - p.breaking, 0, 0.21, 0.25, 0.56) * (1 - plant);
            bend += 0.51 * tug;
            twist -= 0.39 * tug;
            crouch += 5 * tug;
        }
        const sway = -6 * gait.sway + shift;
        const pelvis = frame(v(sway, 76 - crouch, -2), 0.29 * gait.swing + cut * twist * 0.35, 0, -0.09 * gait.sway);
        const ribs = frame(v(-6 * (1 - moving) + sway, 112 - crouch - 15 * bend, 24 * bend), twist, -0.03 - bend - 0.08 * lean, 0.2 - 0.15 * lean - 0.16 * moving + bank);
        const head = frame(ribs.point(v(0, 38.4, 13 - 9 * moving)), 0.065 + p.glance, 0.46 - bend - 0.70 * lean - 0.08 * moving - 0.1 * gait.slump, 0.15 - 0.12 * moving + 0.24 * gait.loll);
        const carry_shield = v(48 - 30 * raised - 6 * gait.sway, 70 + 38 * raised + gait.bob, 20 + 23 * raised + (11 - 7 * raised) * drag);
        var center = v(45 - 36 * raised, 101 + 19 * raised, 50 - 4 * raised + 36 * push).lerp(carry_shield, moving);
        center = center.lerp(v(63, 93, 8), cut);
        center = center.lerp(v(51, 74, 34), p.sag);
        center = center.add(v(4, -3, -10).scale(p.block_recoil));
        center = center.lerp(v(32, climb.rung(1, 3) / scale, 35), climb.weight);
        center = center.lerp(v(49, 71, 18), ease(age, 0, 0.25));
        const drop = calc.ramp(age, 0.25, 0.74);
        center.x += 19 * drop;
        center.z += 16 * drop;
        center.y = lerp(center.y, 4.1, drop * drop) + 4 * calc.arch(calc.ramp(age, 0.74, 0.91));
        const guard = frame(center, (0.4 + 0.52 * moving) * (1 - raised) + drop + 0.89 * cut, lerp(0.42 - 0.37 * raised - 0.12 * moving + 0.19 * p.block_recoil, std.math.pi / 2.0, drop), 0.23 - 0.2 * raised);
        const fist = guard.point(v(0, 0, -11));
        const free = if (p.shielded or climb.weight > 0) fist else v(55 - 15 * moving - 6 * gait.sway, 81 - 9 * moving + gait.bob + 3 * drag, 18 + 14 * drag).lerp(fist, raised);
        var support = free.lerp(haft.point(v(0, -16, 0)), @max(two, lean));
        if (p.torn) {
            const reach = 1 - ease(1 - p.breaking, 0.16, 0.47);
            const shoulder = ribs.point(collarEnd(1));
            const grip_at = p.looseShield().point(v(0, 0, -11));
            support = support.lerp(shoulder.add(grip_at.subtract(shoulder).clampValue(0, 74)), reach);
        }
        return .{ .ribs = ribs, .head = head, .haft = haft, .guard = guard, .support = support, .pelvis = pelvis, .gait = gait };
    }
};

const frame = paper.Frame.turned;

fn part(p: Figure, origin: V, yaw: f32, pitch: f32, roll: f32) Figure {
    return model.framed(p, frame(origin, yaw, pitch, roll));
}

pub fn knob(p: Figure, at: V, r: V, color: u24) void {
    const ring = paper.ring(4, at, r.x, r.z);
    p.fan(at.subtract(v(0, r.y, 0)), &ring, color);
    p.fanReversed(at.add(v(0, r.y, 0)), &ring, color);
}

pub fn shaft(p: Figure, a: V, b: V, r: f32, end: f32, color: u24) void {
    const axes = paper.basis(b.subtract(a).normalize(), front, 0.91);
    const low = paper.section(3, a, axes.x, axes.y, r, r);
    var high = paper.section(3, b, axes.x, axes.y, end, end);
    high[1] = high[1].lerp(low[1], 0.16);
    p.join(&low, &high, color);
    p.tri(low[0], low[2], low[1], color);
    p.tri(high[0], high[1], high[2], color);
}

pub fn arch(p: Figure, points: []const V, ref: V, r: f32, depth: f32, color: u24) void {
    var last: [3]V = undefined;
    for (points, 0..) |at, i| {
        const axis = points[@min(i + 1, points.len - 1)].subtract(points[i -| 1]).normalize();
        const axes = paper.basis(axis, ref, 0.97);
        const ring = paper.section(3, at, axes.x, axes.y, r, depth);
        if (i != 0) p.join(&last, &ring, paper.tintHex(color, p.map.worn(i, 0.13)));
        last = ring;
    }
    p.tri(last[0], last[1], last[2], joint);
}

pub fn longBone(p: Figure, a: V, b: V, r: f32) void {
    const axes = paper.basis(b.subtract(a).normalize(), front, 0.91);
    const low = paper.section(3, a, axes.x, axes.y, 1.7 * r, 1.6 * r);
    const mid = paper.section(3, a.lerp(b, 0.44), axes.x, axes.y, r, r);
    const high = paper.section(3, b, axes.x, axes.y, 1.6 * r, 1.5 * r);
    p.join(&low, &mid, bone);
    for (mid, 0..) |pt, i| {
        const j = (i + 1) % mid.len;
        p.tri(pt, mid[j], high[j], ivory);
        p.tri(pt, high[j], high[i], if (i == 1) joint else bone);
    }
}

pub fn skull(p: Figure, recess_band: wardrobe.Band) void {
    const recess = p.banded(recess_band);
    const brow = [_]V{ v(0, 5, 25), v(13, 10, 23), v(22, 9, 12), v(24, 8, 0), v(20, 8, -14), v(10, 8, -22), v(0, 8, -25), v(-12, 8, -22), v(-21, 8, -13), v(-23, 8, 1), v(-21, 9, 14), v(-12, 8, 23) };
    const cheek = [_]V{ v(0, -14, 23), v(10, -14, 19), v(20, -10, 14), v(17, -10, 1), v(16, -9, -12), v(10, -10, -17), v(0, -10, -19), v(-10, -10, -17), v(-16, -9, -12), v(-17, -10, 1), v(-20, -8, 14), v(-10, -13, 19) };
    var dome = paper.ringFrom(12, v(-1, 17, -2), 20, 21, std.math.pi / 2.0);
    dome[11] = v(7, 13, 12);
    dome[10] = v(18, 16, 8);
    for (0..12) |i| {
        const j = (i + 1) % 12;
        const a = (12 - i) % 12;
        const b = (12 - j) % 12;
        if (i != 0) p.quad(brow[i], brow[j], dome[b], dome[a], if (i == 1) joint else paper.tintHex(ivory, p.map.worn(i, 0.32)));
        if (i >= 3 and i < 9) p.quad(cheek[i], cheek[j], brow[j], brow[i], bone);
    }
    const crown = v(-2, 25, -3);
    for (dome[0..11], 0..) |at, i| p.tri(crown, dome[i + 1], at, if (i == 10) bone else paper.tintHex(ivory, p.map.worn(29 + i, 0.31)));
    p.fanReversed(v(0, -14, 0), &cheek, joint);
    const chip = dome[0].lerp(dome[11], 0.32).add(v(0, -1.2, -0.9));
    p.tri(brow[0], brow[1], dome[0], ivory);
    p.tri(brow[1], dome[11], chip, bone);
    recess.tri(brow[1], chip, dome[0], 0x473732);
    recess.tri(crown, dome[0], chip, 0x60493d);
    p.tri(crown, chip, dome[11], ivory);
    for (sides) |s| {
        const r: usize = if (s > 0) 1 else 11;
        const temple = v(s * 20, -1, 13);
        const edge = [_]V{ v(0, -1, 24), cheek[0], cheek[r], cheek[(2 * r) % 12], temple, brow[(2 * r) % 12], brow[r], brow[0] };
        const orbit = [_]V{ v(3 * s, -3, 23), v(5 * s, -8, 21), v(12 * s, -8, 20), v(16 * s, -5, 16), v(17 * s, 1, 16), v(14 * s, 3, 21), v(9 * s, 2, 23), v(4 * s, -0.4, 24) };
        for (edge, 0..) |pt, i| {
            const j = (i + 1) % edge.len;
            p.quad(pt, edge[j], orbit[j], orbit[i], if (i == 5 or i == 6) bone else paper.tintHex(ivory, p.map.worn(i + 9, 0.27)));
            recess.tri(orbit[i], orbit[j], v(11 * s, -1, 11), if (i == 1 or i == 2) 0x38282a else hollow);
        }
        p.tri(edge[3], edge[5], temple, bone);
        p.quad(edge[3], cheek[(3 * r) % 12], brow[(3 * r) % 12], edge[5], bone);
        arch(p, &.{ v(s * 16, -6, 3), v(s * 12, -23 + s, 9), v(s * 6 - 2, -27 + s, 17), v(-2, -28, 18) }, front, 3.4, 3.7, bone);
        p.tri(v(s * 5, -4, 24), v(s * 4, -15, 23.6), v(s * 9, -13, 21), bone);
    }
    const jaw = paper.ring(6, v(0, -17, 15), 12, 7.5);
    const bridge = paper.ring(6, v(0, -9, 12), 15, 12);
    p.join(&jaw, &bridge, ivory);
    p.fan(v(0, -17, 15), &jaw, joint);
    recess.tri(v(0, -4, 25), v(-4.3, -15, 23.6), v(3.6, -15, 23.6), hollow);
    p.tri(v(0, -12, 24), v(-0.9, -15, 24), v(1, -15.4, 24), bone);
    for ([_]f32{ -8, -5, 0.5, 3.4, 7.6 }, 0..) |x, i| {
        const z = 20.7 - x * x * 0.048;
        const tip: f32 = switch (i) {
            1 => -19,
            3 => -21.8,
            else => -20.4 + p.map.noise(i),
        };
        const a = v(x - 1.5, -16, z);
        const b = v(x + 1.3, -16, z);
        const c = v(x + 1.25, tip, z + 0.4);
        const d = v(x - 1, tip - 0.5, z + 0.4);
        p.quad(a, b, c, d, ivory);
        p.tri(d, c, v(x, -16, z - 3), bone);
    }
}

pub fn torso(p: Figure, hips: paper.Frame, ribs: paper.Frame, head: V, death: ?f32) void {
    const start_spine = p.mesh.vertices.items.len;
    const base = hips.at(hips.point(v(0, -76, 2)));
    const hip = model.framed(p, base);
    const spine = [_]V{ base.point(v(0, 77, -4)), base.point(v(1, 88, -4)), ribs.point(v(0, 0, -10)), ribs.point(v(0, 14, -5)), head };
    arch(p, &spine, front, 6, 6, joint);
    if (death) |age| fallPiece(p, start_spine, age - 0.8, -0.12, -0.25, 0.5);
    const pelvis = p.mesh.vertices.items.len;
    knob(hip, v(1, 91, -4), v(7.5, 5, 7.5), bone);
    arch(hip, &.{ v(-16, 85, -4), v(-13, 76, -1), v(0, 74, 4), v(13, 76, -1), v(16, 85, -4) }, front, 5, 6, bone);
    for (sides) |s| arch(hip, &.{ v(0, 82, -4), v(14 * s, 84, -4), v(18 * s, 78, -3) }, front, 6.2, 6.5, bone);
    if (death) |age| fallPiece(p, pelvis, age - 0.77, 0.06, -0.15, -0.72);
    const chest = model.framed(p, ribs);
    for (sides) |s| {
        for ([_]f32{ 22, 24, 20, 17 }, 0..) |w, i| {
            const y = 10 - @as(f32, @floatFromInt(i)) * 8 + p.map.noise(i + 44) * 1.7;
            if (i == 3 and s < 0) continue;
            const sag: f32 = if (s > 0) 1.4 else -1;
            const rib = [_]V{
                v(0, y + 3, -10),
                v(s * w * 0.86, y + 2, -8),
                v(s * w, y - 1, 6),
                v(s * w * 0.54, y - 5 + sag, 15),
                v(0, y - 0.5, 17),
            };
            const broken = (i == 2 and s < 0) or i == 3;
            const start = p.mesh.vertices.items.len;
            arch(chest, rib[0..if (broken) @as(usize, 4) else 5], up, 2.8, 3.2, if (broken) bone else ivory);
            if (death) |age| fallPiece(p, start, age - 0.69 - 0.035 * @as(f32, @floatFromInt(i)), s * 0.35, 0.15, 0.85);
        }
        const collar = p.mesh.vertices.items.len;
        arch(chest, &.{ v(0, 12, 15), v(14 * s, 15, 9), collarEnd(s) }, up, 4, 3.6, bone);
        if (death) |age| fallPiece(p, collar, age - 0.76, s * 0.23, 0.05, -s);
    }
    const sternum = p.mesh.vertices.items.len;
    shaft(chest, v(0, 13, 15), v(0, -8, 16), 5, 2.4, ivory);
    if (death) |age| fallPiece(p, sternum, age - 0.7, 0.03, 0.19, 0.9);
}

pub fn collarEnd(s: f32) V {
    return v(28 * s, 16, 1);
}

const Leg = struct {
    hip: V,
    knee: V,
    heel: V,
    pitch: f32,
    turn: f32,

    const thigh = 37;
    const shin = 36.5;

    fn of(s: f32, pose: Pose, rig: Rig) Leg {
        const hip = rig.pelvis.point(v(14 * s, 0, 0));
        const rest = if (s < 0) v(-24, 8, -14) else v(38, 8, 10);
        const pace = rig.gait.weight;
        const step = rig.gait.foot(s);
        var goal = rest.lerp(step.at, pace);
        goal = goal.lerp(v(17 * s, 8 + pose.climb.rung(s, 0) / scale, 18), pose.climb.weight);
        var turn = lerp(if (s < 0) @as(f32, -0.86) else 0.34, step.turn, @max(pace, pose.climb.weight));
        var pitch = step.pitch * pace;
        if (pose.move == .smash) {
            const u = flight(pose.progress);
            const lead = s > 0;
            const tuck = if (lead) calc.window(u, 0, 0.36, 0.45, 0.91) else calc.window(u, 0.09, 0.49, 0.58, 1);
            const point = calc.window(u, 0, 0.24, 0.56, 1);
            const target = if (lead) v(19, 40, 29) else v(-17, 29, -43);
            goal = goal.lerp(target, tuck);
            turn = lerp(turn, 0.13 * s, point);
            pitch -= point * (if (lead) @as(f32, 0.26) else 0.84);
        }
        const pole = v(@sin(turn), 0, @cos(turn));
        const chain = paper.twoBone(hip, goal, thigh, shin, pole);
        return .{ .hip = hip, .knee = chain.middle, .heel = chain.end, .pitch = pitch, .turn = turn };
    }
};

fn leg(p: Figure, s: f32, pose: Pose, rig: Rig) void {
    const chain = Leg.of(s, pose, rig);
    const hip = chain.hip;
    const knee = chain.knee;
    const heel = chain.heel;
    const start = p.mesh.vertices.items.len;
    longBone(p, hip, knee, 3.9);
    knob(p, knee.add(v(0, 1, 2)), v(7.2, 7.5, 7.5), ivory);
    if (pose.death) |age| fallPiece(p, start, age - 0.74, s * 0.27, -0.21, 1.3 * s);
    const lower = p.mesh.vertices.items.len;
    longBone(p, knee, heel, 3.5);
    shaft(p, knee.add(v(5 * s, 0, -2)), heel.add(v(3 * s, 0, -2)), 2, 1.7, joint);
    if (s > 0) {
        shaft(p.plain(), knee.lerp(heel, 0.31), knee.lerp(heel, 0.53), 6.4, 5.8, leather);
        shaft(p.plain(), knee.lerp(heel, 0.57), knee.lerp(heel, 0.66), 5.9, 6.1, 0x6b4435);
    }
    const foot = part(p, heel, chain.turn, chain.pitch, 0);
    knob(foot, v(0, -2, 1), v(7, 6, 9), joint);
    for ([_]f32{ -1, 0, 1 }) |i| {
        const at = v(s * i * 6.6, -6, 19 - i * 2.3);
        const down = v(0, -1, 0);
        const across = v(1, 0, 0);
        const base = paper.section(3, v(s * i * 2.2, -1, 1), down, across, 4.2, 3.9);
        const tip = paper.section(3, at, down, across, 4, 3.4 - i * 0.45);
        foot.join(&base, &tip, bone);
        foot.fan(at.add(v(0, -0.7, 3.7)), &tip, ivory);
    }
    if (pose.death) |age| fallPiece(p, lower, age - 0.8, s * 0.14, -0.15, 1.37 * s);
}

fn arm(p: Figure, shoulder: V, fist: V, s: f32, death: ?f32) void {
    const elbow = paper.twoBone(shoulder, fist, 37, 38, v(0.4 * s, -0.85, -1.05)).middle;
    const start = p.mesh.vertices.items.len;
    knob(p, shoulder, v(8, 7, 7), bone);
    longBone(p, shoulder, elbow, 3.7);
    knob(p, elbow, v(6, 6, 6), joint);
    if (death) |age| fallPiece(p, start, age - 0.76 - s * 0.04, s * 0.29, 0.14, s);
    const lower = p.mesh.vertices.items.len;
    for (sides) |bone_side| {
        const offset = v(0, 2.7 * bone_side, -1.3 * bone_side);
        shaft(p, elbow.add(offset), fist.add(offset), 3, 2.4, bone);
    }
    if (s < 0) {
        shaft(p.plain(), elbow.lerp(fist, 0.49), elbow.lerp(fist, 0.73), 7.3, 6.8, 0x57372d);
        shaft(p, elbow.lerp(fist, 0.75), elbow.lerp(fist, 0.82), 7, 6.8, joint);
    }
    if (death) |age| fallPiece(p, lower, age - 0.82 - s * 0.04, s * 0.54, 0.27, -1.45 * s);
}

fn grip(p: Figure) void {
    knob(p, v(1, 0, -3), v(8, 10, 6), bone);
    for ([_]f32{ -5, 0, 5 }) |y| {
        const end = v(2.8, y - 1, 4.7);
        const knuckle = v(-4.9, y, 3.2);
        const base = paper.section(3, v(-2, y, -3), up, v(-1, 0, 0), 3.3, 3.5);
        const bend = paper.section(3, knuckle, up, v(-0.7, 0, 0.7), 3.2, 3.5);
        const tip = paper.section(3, end, up, front, 2.6, 2.5);
        p.join(&base, &bend, bone);
        p.join(&bend, &tip, ivory);
        p.tri(tip[0], tip[1], tip[2], bone);
    }
    knob(p, v(3.5, 2, 2), v(3.7, 6, 5.3), ivory);
}

const axe_head = v(0, 41, 0);
const broad_reach = 25;

fn axeEdge(side: f32, reach: f32) [4]V {
    const profile = [_]V{ v(0.64, 0.8, 0), v(0.96, 0.34, 0), v(0.99, -0.38, 0), v(0.71, -0.99, 0) };
    var edge: [profile.len]V = undefined;
    for (profile, &edge) |pt, *e| e.* = v(side * reach * pt.x, reach * pt.y, 0);
    return edge;
}

fn blade(p: Figure, side: f32, reach: f32) void {
    const edge = axeEdge(side, reach);
    for (sides) |s| {
        const top = v(3 * side, 5, s * 2.9);
        const base = v(3 * side, -5, s * 2.9);
        const waist = v(reach * 0.43 * side, 0, s * 2.6);
        var bevel: [edge.len]V = undefined;
        for (edge, &bevel) |pt, *b| b.* = pt.lerp(waist, 0.32).add(v(0, 0, s * 0.8));
        for (0..edge.len - 1) |i| {
            if (i == 1 and side < 0) {
                const nick = edge[i].lerp(edge[i + 1], 0.35).lerp(waist, 0.27);
                const lip = edge[i].lerp(edge[i + 1], 0.54);
                p.tri(edge[i], nick, bevel[i], worn_iron);
                p.tri(nick, bevel[i + 1], bevel[i], rust);
                p.tri(nick, lip, bevel[i + 1], iron);
                p.tri(lip, edge[i + 1], bevel[i + 1], 0x93897b);
            } else p.quad(edge[i], edge[i + 1], bevel[i + 1], bevel[i], paper.tintHex(0x897d70, p.map.worn(i + 25, 0.45)));
            p.tri(bevel[i], bevel[i + 1], waist, if (i == 2) 0x5e392d else iron);
        }
        p.tri(top, waist, base, 0x5b4039);
        for ([_]usize{ 0, edge.len - 1 }, [_]V{ top, base }) |i, root| {
            const neck = v(waist.x, root.y, 0);
            p.tri(edge[i], bevel[i], neck, iron);
            p.quad(root, neck, bevel[i], waist, if (i == 0) iron else 0x634438);
            p.tri(root, v(root.x, root.y, 0), neck, iron);
        }
    }
}

fn axe(p: Figure) void {
    paper.rod(p.plain(), 4, v(0, -32, 0), v(0, 50, 0), 3.7, 3.2, 0x663b2e);
    paper.rod(p.plain(), 3, v(0, -13, 0), v(0, 12, 0), 4.8, 4.7, leather);
    const head = part(p, axe_head, 0, 0, 0);
    blade(head, -1, broad_reach);
    blade(head, 1, 14.5);
    paper.rod(head, 4, v(0, -9, 0), v(0, 9, 0), 6.1, 6.1, 0x523b38);
}

fn shield(p: Figure, t: f32) void {
    const outline = [_]V{ v(-3, 19, 0), v(-21, 25, 0), v(-24, 8, 0), v(-17, -8, 0), v(-2, -29, 0), v(15, -16, 0), v(21, -5, 0), v(23, 9, 0), v(14, 13, 0), v(21, 16, 0), v(20, 24, 0) };
    var back: [outline.len]V = undefined;
    var rim: [outline.len]V = undefined;
    var inset: [outline.len]V = undefined;
    for (outline, &back, &rim, &inset) |pt, *a, *b, *c| {
        a.* = pt.add(v(0, 0, -4));
        b.* = pt.scale(0.94).add(v(0, 0, 2.7));
        c.* = pt.scale(0.82).add(v(0, 0, 1.6));
    }
    for (inset, 0..) |pt, i| {
        const j = (i + 1) % inset.len;
        const piece = if (t > 0) shard(p, pt.lerp(inset[j], 0.5), i, t) else p;
        piece.tri(v(0, 0, -2), back[j], back[i], 0x50372c);
        piece.quad(back[i], back[j], rim[j], rim[i], iron);
        piece.quad(rim[i], rim[j], inset[j], pt, if (i == 7 or i == 4) rust else paper.tintHex(worn_iron, p.map.worn(86 + i, 0.42)));
        piece.tri(v(0, 0, 1.6), pt, inset[j], paper.tintHex(0x5b3029, p.map.worn(25 + i, 0.54)));
    }
    if (t < 0.4) shieldFace(if (t > 0) shard(p, v(0, 2, 0), 11, t * 2.5) else p);
}

fn shard(p: Figure, rim: V, i: usize, t: f32) Figure {
    const spin = 2 * p.map.noise(i + 32) - 1;
    const pivot = rim.scale(0.55);
    const lift = 36 + rim.y * 1.65 + 24 * p.map.noise(i);
    const travel = v(rim.x * 3.6, lift - 190 * t, 15 + 35 * spin).scale(t);
    const shrink = 1 - ease(t, 0.58 + 0.17 * p.map.noise(i + 9), 1);
    var rotation = frame(pivot.add(travel), spin * t * 6, t * (3 + spin), -spin * t * 4);
    rotation.x = rotation.x.scale(shrink);
    rotation.y = rotation.y.scale(shrink);
    rotation.z = rotation.z.scale(shrink);
    rotation.origin = rotation.origin.subtract(rotation.vector(pivot));
    return model.framed(p, rotation);
}

fn shieldFace(p: Figure) void {
    for ([_]f32{ -7, 6 }) |x| {
        p.tri(v(x, -17, 1.7), v(x - 0.65, 16, 1.7), v(x + 0.28, 17, 1.7), 0x4f272b);
    }
    const faded = 0xa78151;
    p.plain().quad(v(-12, 10, 1.8), v(-8, 7, 1.8), v(9, 7, 1.8), v(12, 10.8, 1.8), faded);
    p.plain().quad(v(-12, 10, 1.81), v(-1, -15, 1.81), v(0, -10, 1.81), v(-8, 9, 1.81), faded);
    p.plain().quad(v(9, 9, 1.82), v(-1, -15, 1.82), v(1, -14, 1.82), v(12, 10.8, 1.82), 0xb18b5b);
    p.plain().quad(v(-13, -2, 1.85), v(11, -1.3, 1.85), v(13, 1.6, 1.85), v(-12, 0.5, 1.85), faded);
    p.tri(v(15, 12, 1.9), v(-6, -3, 1.9), v(14, 8, 1.9), 0x362325);
    p.tri(v(-14, -6, 1.9), v(-2, 2, 1.9), v(-13, -2, 1.9), 0x462831);
    p.tri(v(12, 4, 1.9), v(-5, -14, 1.9), v(9, 2, 1.9), 0x3e2526);
    arch(p.plain(), &.{ v(0, -11, -3), v(0, -9, -11), v(0, 9, -11), v(0, 11, -3) }, v(1, 0, 0), 3, 3, leather);
}

fn farthest(piece: []const paper.Vertex, from: V) V {
    var best = from;
    var distance: f32 = 0;
    for (piece) |vertex| {
        const delta = vertex.p.subtract(from);
        const d = delta.dotProduct(delta);
        if (d > distance) {
            best = vertex.p;
            distance = d;
        }
    }
    return best;
}

fn fallPiece(p: Figure, start: usize, elapsed: f32, dx: f32, dz: f32, turn: f32) void {
    if (elapsed <= 0 or p.mesh.out_of_memory) return;
    const piece = p.mesh.vertices.items[start..];
    if (piece.len == 0) return;
    const u = calc.ramp(elapsed, 0, 0.49);
    const a = farthest(piece, piece[0].p);
    const b = farthest(piece, a);
    const pivot = a.lerp(b, 0.5);
    const axis = calc.yawPitch(b.subtract(a));
    const zero = calc.zero;
    const rotation = frame(zero, axis.yaw + turn * u, -axis.pitch * u, 0).nested(frame(zero, -axis.yaw, 0, 0));
    var low: f32 = std.math.inf(f32);
    for (piece) |*vertex| {
        vertex.p = rotation.vector(vertex.p.subtract(pivot)).add(pivot);
        low = @min(low, vertex.p.y);
    }
    const bounce = 0.065 * calc.arch(calc.ramp(elapsed, 0.49, 0.67));
    const shift = v(dx * u, -low * (if (low < 0) 1 else u * u) + bounce, dz * u);
    for (piece) |*vertex| vertex.p = vertex.p.add(shift);
}

pub fn dress(pose: Pose, flash: bool, mesh: *paper.Mesh) void {
    const rig = Rig.of(pose);
    const root = paper.Frame{ .x = v(scale, 0, 0), .y = v(0, scale, 0), .z = v(0, 0, scale) };
    const p = Figure{ .map = .{ .frame = root, .uv_scale = scale, .facet_contrast = 0.72 }, .mesh = mesh.start(), .flash = flash, .fitting = pose.fitting };
    const bones = p.painted(.warrior_bone);
    for (sides) |s| leg(bones, s, pose, rig);
    torso(bones, rig.pelvis, rig.ribs, rig.head.origin, pose.death);
    const head_start = mesh.vertices.items.len;
    var head = rig.head;
    head.x = head.x.scale(0.67);
    head.y = head.y.scale(0.76);
    head.z = head.z.scale(0.72);
    skull(model.framed(bones, head), 0);
    if (pose.death) |age| fallPiece(p, head_start, age - 0.63, 0.29, 0.37, 1.47);
    arm(bones, rig.ribs.point(collarEnd(-1)), rig.haft.origin, -1, pose.death);
    arm(bones, rig.ribs.point(collarEnd(1)), rig.support, 1, pose.death);
    const hands = mesh.vertices.items.len;
    grip(model.framed(bones, rig.haft));
    if (pose.shielded or pose.breaking > 0) {
        knob(bones, rig.support, v(8, 10, 7), bone);
    } else {
        var off_hand = if (pose.move == .smash or pose.death != null) rig.haft.at(rig.support) else frame(rig.support, -0.08, 0.34, -0.17);
        off_hand.x = off_hand.x.negate();
        grip(model.framed(bones, off_hand));
    }
    if (pose.death) |age| fallPiece(p, hands, age - 0.84, -0.26, 0.08, -0.9);
    if (pose.torn) {
        shield(model.framed(p.painted(.warrior_shield), pose.looseShield()), 0);
    } else if (pose.shielded or pose.breaking > 0) {
        const guard = if (pose.shielded) rig.guard else frame(pose.shield_origin, 0, 0.05, 0.03);
        shield(model.framed(p.painted(.warrior_shield), guard), if (pose.shielded) 0 else 1 - pose.breaking);
    }
    axe(model.framed(p.painted(.warrior_iron), rig.haft));
    const world = model.frameOf(pose.pos.add(v(0, pose.lift, 0)), pose.face);
    for (mesh.vertices.items) |*vertex| vertex.p = world.point(vertex.p);
}

test "skeleton warrior keeps the axe finish off the haft and shield" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const p = Figure{ .map = .{ .frame = frame(v(0, 0, 0), 0, 0, 0) }, .mesh = mesh.start() };
    axe(p.painted(.warrior_iron));
    var shiny: usize = 0;
    for (mesh.vertices.items) |vertex| {
        if (wardrobe.partAt(vertex.uv.x) == .warrior_iron) {
            try expect(vertex.p.y >= axe_head.y - broad_reach);
            shiny += 1;
        }
    }
    try expect(shiny > 0 and shiny < mesh.vertices.items.len);
    const start = mesh.vertices.items.len;
    shield(p.painted(.warrior_shield), 0);
    for (mesh.vertices.items[start..]) |vertex| try expect(wardrobe.partAt(vertex.uv.x) != .warrior_iron);
}

test "skeleton warrior stands on both feet and keeps both weapons within bounds and triangle budget" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]V{ front, v(-1, 0, 0) }) |face| {
        const pose = Pose{ .pos = v(3, 2, -1), .face = face };
        dress(pose, false, &mesh);
        var planted = [_]bool{ false, false };
        const right = calc.rightXZ(face);
        var crown: f32 = 0;
        for (mesh.vertices.items) |vertex| {
            try std.testing.expect(pose.bounds().contains(vertex.p));
            const local = vertex.p.subtract(pose.pos);
            try std.testing.expect(local.y >= -0.0001);
            const across = local.dotProduct(right);
            if (@abs(across) < 0.4) crown = @max(crown, local.y);
            if (local.y < 0.0001) planted[@intFromBool(across > 0)] = true;
        }
        try std.testing.expectApproxEqAbs(@as(f32, 2.033 * size), crown, 0.01);
        try std.testing.expect(planted[0] and planted[1]);
        try std.testing.expect(!mesh.out_of_memory);
        try std.testing.expect(mesh.vertices.items.len <= 1024 * 3);
    }
}

const Game = @import("game.zig").Game;
const loneFoe = @import("game_fixture.zig").loneFoe;
const ticksOf = @import("sim_time.zig").ticksOf;
const expect = std.testing.expect;

test "skeleton warrior braces, scans both sides and leaves an opening before the next brace" {
    const area = try arena.testArena();
    defer area.destroy();
    var f = Foe.spawn(.skeleton_warrior, v(0, 0, 0));
    const left = Pose.of(&f, 1.5, area);
    const right = Pose.of(&f, 3.2, area);
    const rest = Pose.of(&f, 5, area);
    try expect(left.guard == 1 and left.glance > 0.7 and right.glance < -0.7);
    try expect(rest.guard == 0 and rest.glance == 0);
    var effects = fx.Effects{};
    try expect(!block(&f, front.negate(), 1, 5, area, &effects));
    try expect(!block(&f, front, 1, 1.5, area, &effects));
    try expect(block(&f, front.negate(), 1, 1.5, area, &effects));
    try expect(f.state == .chase and f.shield_hp == shield_hp - 1);
}

test "the hook only strips a braced shield and carries it whole out of a shove" {
    const area = try arena.testArena();
    defer area.destroy();
    var f = Foe.spawn(.skeleton_warrior, calc.zero);
    var effects = fx.Effects{};
    const held = v(0.3, 1.1, 5);
    try expect(!hookShield(&f, front.negate(), held, 5, area, &effects));
    try expect(!hookShield(&f, front, held, 1.5, area, &effects));
    try expect(f.shield_hp == shield_hp and f.shield_pull == null);
    f.windUpMove(Move, .push);
    f.setWindupProgress(0.89);
    const center = Pose.of(&f, 0, area).shieldCenter();
    try expect(hookShield(&f, front.negate(), held, 0, area, &effects));
    try expect(f.state == .stagger and f.shield_hp == 0 and f.hp == f.max_hp);
    try expect(hookedCenter(&f).?.distance(center) < 0.001);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var width: f32 = 0;
    for (0..41) |i| {
        const t = calc.number(i) / 40;
        f.shield_impact = break_time * (1 - t);
        f.timer = @max(0, break_reel - break_time * t);
        const pose = Pose.of(&f, 0, area);
        try checkMesh(pose, &mesh);
        try checkHands(pose);
        try expect((hookedCenter(&f) != null) == (t <= slip));
        var radius: f32 = 0;
        const at = pose.point(pose.shield_origin);
        for (mesh.vertices.items) |vertex| {
            if (wardrobe.partAt(vertex.uv.x) == .warrior_shield) radius = @max(radius, vertex.p.distance(at));
        }
        if (i == 0) width = radius;
        if (i <= 28) try std.testing.expectApproxEqAbs(width, radius, 0.001);
        if (i == 17) {
            try expect(at.z > center.z + 1 and at.y > center.y);
            try expect(at.distance(pose.point(Rig.of(pose).support)) > 0.8);
        }
        if (i == 34) try expect(radius > 0 and radius < width and at.y < center.y);
        if (i == 40) try expect(radius == 0 and !pose.torn);
    }
    try expect(width > 0.4);
}

test "skeleton warrior breaks his shield on blocked damage and loses the push" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.skeleton_warrior, 1, area);
    defer g.deinit();
    const f = &g.foes[0];
    f.state = .chase;
    try expect(!available(f, .smash, 3));
    const strike = @import("hero_action.zig").light_strike.hit;
    const center = Pose.of(f, 0, area).shieldCenter();
    g.landWeaponHit(0, strike, 2, f.ownBody(), front.negate(), .hit, area);
    try expect(f.shield_hp == shield_hp - 2 and f.hp == f.max_hp);
    try expect(g.feel.motor_high > 0.8 and g.feel.motor_low > 0.4);
    try expect(g.fx.next_particle > 10);
    for (g.fx.particles[0..g.fx.next_particle]) |particle| {
        try expect(particle.kind == .spark and particle.pos.subtract(center).length() < 0.18);
    }
    f.shield_impact = block_time * 0.75;
    const braced = Pose.of(f, 0, area);
    try expect(braced.guard == 1 and braced.shieldCenter().z < center.z - 0.1);
    try checkHands(braced);
    f.shield_impact = 0;
    try expect(Pose.of(f, 0, area).shieldCenter().subtract(center).length() < 0.001);
    f.windUpMove(Move, .push);
    f.setWindupProgress(0.9);
    const pushed = Pose.of(f, 0, area).shieldCenter();
    g.landWeaponHit(0, strike, shield_hp, f.ownBody(), front.negate(), .hit, area);
    try expect(f.shield_hp == 0 and f.hp == f.max_hp and f.state == .stagger);
    try expect(!available(f, .push, 1));
    try expect(Pose.of(f, 0, area).breaking == 1);
    try expect(f.shield_origin.subtract(pushed).length() < 0.001 and g.feel.motor_low > 0.9);
    try expect(g.feel.feedback.banner() == null);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for (0..31) |i| {
        f.shield_impact = break_time * (1 - @as(f32, @floatFromInt(i)) / 30);
        const pose = Pose.of(f, 0, area);
        try checkMesh(pose, &mesh);
        var spread: f32 = 0;
        for (mesh.vertices.items) |vertex| {
            if (wardrobe.partAt(vertex.uv.x) == .warrior_shield) spread = @max(spread, @abs(vertex.p.x - pushed.x));
        }
        if (i == 15) try expect(spread > 0.55);
        if (i == 30) try expect(spread == 0);
    }
    g.landWeaponHit(0, strike, 2, f.ownBody(), front.negate(), .hit, area);
    try expect(f.hp == f.max_hp - 2);
}

test "a blocked hit keeps a skeleton warrior from turning home" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.skeleton_warrior, 1, area);
    defer g.deinit();
    const f = &g.foes[0];
    f.state = .chase;
    f.return_left = ai.return_timeout;
    g.landWeaponHit(0, @import("hero_action.zig").light_strike.hit, 2, f.ownBody(), front.negate(), .hit, area);
    try expect(f.shield_hp < shield_hp and f.hp == f.max_hp);
    try expect(f.state == .chase and f.return_left == 0);
}

test "a parried shove or smash still starts its cooldown" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]Move{ .push, .smash }) |move| {
        var g = loneFoe(.skeleton_warrior, 1, area);
        defer g.deinit();
        const f = &g.foes[0];
        if (move == .smash) f.shield_hp = 0;
        f.windUpMove(Move, move);
        for (0..ticksOf(f.attack().tell)) |_| {
            if (f.state != .windup) break;
            @import("game_fixture.zig").holdParry(&g);
            g.advanceFoe(f, area);
        }
        try std.testing.expectEqual(.parry, g.feel.feedback);
        try std.testing.expectEqual(g.traveler.stats.maxHp(), g.traveler.hp);
        try std.testing.expectEqual(f.attack().cooldown, f.wait(Move, move).*);
    }
}

test "skeleton warrior chooses the shield up close and can shove from axe range" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]f32{ 1.05, melee_range }) |distance| {
        var g = loneFoe(.skeleton_warrior, distance, area);
        defer g.deinit();
        const f = &g.foes[0];
        f.state = .chase;
        if (distance == melee_range) f.wait(Move, .cut).* = 0.1;
        g.advanceFoe(f, area);
        try expect(f.state == .windup and Move.of(f) == .push);
        for (0..ticksOf(f.attack().tell)) |_| g.advanceFoe(f, area);
        try expect(f.landed and !f.ready(Move, .push));
        f.state = .chase;
        g.advanceFoe(f, area);
        try expect(f.state == .windup and Move.of(f) == .cut);
    }
}

test "skeleton warrior can connect both axe cuts in one combo and shoves harder with the shield" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]Move{ .cut, .push }) |move| {
        var g = loneFoe(.skeleton_warrior, 1.05, area);
        defer g.deinit();
        const f = &g.foes[0];
        f.windUpMove(Move, move);
        const hp = g.traveler.hp;
        var speed: f32 = 0;
        for (0..ticksOf(if (move == .cut) 1.1 else 0.5)) |_| {
            g.update(.{}, area);
            speed = @max(speed, g.velocity.z);
        }
        if (move == .cut) {
            try expect(Move.of(f) == .backhand);
            try std.testing.expectEqual(f.blowFor(Move, .cut).damage + f.blowFor(Move, .backhand).damage, hp - g.traveler.hp);
            try expect(speed < shove);
        } else {
            try std.testing.expectEqual(f.attack().damage, hp - g.traveler.hp);
            try expect(speed >= shove and g.pos.z > 0.45);
        }
    }
}

test "skeleton warrior tracks a crossing hero in flight and commits on the downswing" {
    const area = try arena.testArena();
    defer area.destroy();
    var hit_kick: f32 = 0;
    for ([_]bool{ false, true }) |sidestep| {
        var g = loneFoe(.skeleton_warrior, 3, area);
        defer g.deinit();
        const f = &g.foes[0];
        f.state = .chase;
        f.shield_hp = 0;
        const hp = g.traveler.hp;
        g.advanceFoe(f, area);
        try expect(f.state == .windup and Move.of(f) == .smash);
        const tell = f.attack().tell;
        for (0..ticksOf(0.32 * tell)) |_| g.advanceFoe(f, area);
        try expect(f.hop_height > 0);
        for (0..ticksOf(0.38 * tell)) |_| {
            g.pos.x += 2.6 * tick;
            g.pos.z += 1.7 * tick;
            g.advanceFoe(f, area);
        }
        for (0..ticksOf(0.05 * tell)) |_| g.advanceFoe(f, area);
        try expect(f.face.x > 0.2 and f.pos.x > 0.1);
        try expect(calc.dotXZ(f.face, calc.dirXZ(f.pos, g.pos)) > 0.99);
        try expect(f.hop_height > 0.7 and hp == g.traveler.hp);
        try expect(g.cameraKick() == null);
        const committed = f.face;
        if (sidestep) g.pos.x += 2;
        for (0..ticksOf(0.3 * tell)) |_| g.advanceFoe(f, area);
        try std.testing.expectEqual(committed, f.face);
        try expect(f.hop_height == 0 and f.state == .recover);
        try std.testing.expectEqual(if (sidestep) @as(u8, 0) else 200, hp - g.traveler.hp);
        g.time += 0.03;
        const kick = g.cameraKick().?.length();
        try expect(kick > 0);
        if (sidestep) {
            try expect(kick < hit_kick);
        } else hit_kick = kick;
        g.time += slam_shake;
        try expect(g.cameraKick() == null);
    }
}

test "skeleton warrior rig keeps the axe planted while the bones fall and fade" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.skeleton_warrior, 1, area);
    defer g.deinit();
    const f = &g.foes[0];
    f.windUpMove(Move, .cut);
    f.setWindupProgress(0.68);
    g.landWeaponHit(0, @import("hero_action.zig").light_strike.hit, 100, f.ownBody(), front.negate(), .hit, area);
    try expect(f.hp == 0 and f.slain != null and f.swipe() == null);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var anchor: ?V = null;
    var fading = false;
    for (0..ticksOf(f.corpseLife()) + 2) |_| {
        g.update(.{}, area);
        const age = f.slain orelse break;
        if (age < 0.42) continue;
        const pose = Pose.of(f, g.time, area);
        const edge = pose.blade()[1];
        if (anchor) |fixed| {
            try expect(fixed.subtract(edge).length() < 0.0001);
        } else anchor = edge;
        if (age > 0.59 and age < 0.62) {
            const rig = Rig.of(pose);
            try expect(rig.head.origin.y < 90);
            try expect(calc.distXZ(rig.head.origin, rig.haft.origin) > 22);
            try expect(rig.support.subtract(rig.haft.point(v(0, -16, 0))).length() < 0.001);
        }
        if (age > 1.6 and age < 1.63) {
            dress(pose, false, &mesh);
            var buried = false;
            for (mesh.vertices.items) |vertex| {
                if (wardrobe.partAt(vertex.uv.x) == .warrior_bone) try expect(vertex.p.y < 0.5 * size);
                if (vertex.p.y < -0.03) buried = true;
            }
            try expect(buried);
        }
        fading = fading or (f.corpseShown() > 0 and f.corpseShown() < 1);
    }
    try expect(anchor != null and fading and f.slain == null);
}

test "a slain skeleton warrior lets his shield down from where he held it and blocks nothing" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]@import("foe.zig").FoeState{ .idle, .chase }) |state| {
        var f = Foe.spawn(.skeleton_warrior, calc.zero);
        f.state = state;
        var before = Rig.of(Pose.of(&f, 1.5, area));
        f.hp = 0;
        for (0..ticksOf(0.6)) |i| {
            f.slain = calc.number(i) * tick;
            const now = Rig.of(Pose.of(&f, 1.5, area));
            try expect(before.guard.origin.distance(now.guard.origin) < 4);
            before = now;
        }
        f.slain = 0;
        var effects = fx.Effects{};
        try expect(!block(&f, front.negate(), 1, 1.5, area, &effects));
    }
}

test "skeleton warrior rig stays inside its draw bounds and budget in motion" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const rest = Pose{ .pos = v(0, 0, 0), .face = front };
    for (0..25) |i| {
        const t = @as(f32, @floatFromInt(i)) / 24;
        var idle = rest;
        idle.idle(6 * t);
        var run = rest;
        run.stride = t * std.math.tau;
        run.pace = 1;
        run.guard = 1;
        var fall = rest;
        fall.death = 1.6 * t;
        for ([_]Pose{ idle, run, fall }) |pose| try checkMesh(pose, &mesh);
        for (std.enums.values(Move)) |move| {
            var attack = rest;
            attack.move = move;
            attack.progress = t;
            if (move == .push) attack.guard = 1;
            if (move == .smash) {
                attack.shielded = false;
                attack.lift = jumpHeight(t);
                if (t > 0.3) {
                    const rig = Rig.of(attack);
                    try expect(rig.support.subtract(rig.haft.point(v(0, -16, 0))).length() < 0.001);
                }
            }
            try checkMesh(attack, &mesh);
        }
    }
}

fn checkMesh(pose: Pose, mesh: *paper.Mesh) !void {
    dress(pose, false, mesh);
    try expect(!mesh.out_of_memory and mesh.vertices.items.len <= 1024 * 3);
    for (mesh.vertices.items) |vertex| try expect(pose.bounds().contains(vertex.p));
}

test "skeleton warrior lurches over planted feet and drags the splinted leg" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const samples = 100;
    for ([_]f32{ ai.Wander.speed_scale, 1 }) |speed_scale| {
        const travel_speed = chase_speed * speed_scale;
        const cycle = cycleOver(travel_speed);
        try std.testing.expectApproxEqAbs(@as(f32, std.math.tau), cadence(travel_speed) * cycle / travel_speed, 0.0001);
        var pose = Pose{ .pos = v(0, 0, 0), .face = front, .pace = 1, .travel_speed = travel_speed };
        var lift = [_]f32{ 0, 0 };
        var hips = [_]f32{ 0, 0 };
        for (sides, 0..) |s, side| {
            const lands = if (s == Gait.splinted) @as(f32, Gait.splint_lands) else 0;
            var planted: f32 = undefined;
            for (0..samples) |i| {
                const phase = @as(f32, @floatFromInt(i)) / samples;
                pose.stride = (lands + phase) * std.math.tau;
                const rig = Rig.of(pose);
                const chain = Leg.of(s, pose, rig);
                try std.testing.expectApproxEqAbs(@as(f32, Leg.thigh), chain.hip.subtract(chain.knee).length(), 0.001);
                try std.testing.expectApproxEqAbs(@as(f32, Leg.shin), chain.heel.subtract(chain.knee).length(), 0.001);
                try expect(chain.heel.y >= 7.99);
                try expect(rig.head.origin.z - rig.pelvis.origin.z > 10);
                if (i == 0) planted = chain.heel.z;
                if (phase < rig.gait.stanceEnd(s)) {
                    if (chain.pitch == 0) try std.testing.expectApproxEqAbs(@as(f32, 8), chain.heel.y, 0.1);
                    try std.testing.expectApproxEqAbs(planted * scale, chain.heel.z * scale + phase * cycle, 0.002);
                    hips[side] = @max(hips[side], rig.pelvis.origin.y);
                    if (i == samples / 4) try expect(rig.pelvis.origin.x * s > 0);
                }
                leg(.{ .map = .{ .frame = frame(v(0, 0, 0), 0, 0, 0) }, .mesh = mesh.start() }, s, pose, rig);
                var sole: f32 = std.math.inf(f32);
                for (mesh.vertices.items) |vertex| sole = @min(sole, vertex.p.y);
                try expect(sole > -1);
                lift[side] = @max(lift[side], sole);
            }
        }
        try expect(hips[0] > hips[1] + 2);
        try expect(lift[0] > 3 * lift[1]);
        pose.stride = 0;
        const start = Rig.of(pose);
        pose.stride = std.math.pi;
        const half = Rig.of(pose);
        try expect(half.haft.origin.z > start.haft.origin.z and half.support.z < start.support.z);
    }
}

test "skeleton warrior keeps both grips in reach through stagger and full stun" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ true, false }) |shielded| {
        var f = Foe.spawn(.skeleton_warrior, calc.zero);
        if (!shielded) f.shield_hp = 0;
        f.staggerFromHit(f.max_hp);
        while (f.timer > 0) : (f.timer -= tick) try checkHands(Pose.of(&f, 0, area));
        f.daze(f.stunThreshold());
        while (f.state == .stunned) : (f.settleStun()) try checkHands(Pose.of(&f, 0, area));
    }
}

test "skeleton warrior grips remain reachable on patrol and through attacks" {
    for (0..61) |i| {
        const phase = @as(f32, @floatFromInt(i)) / 60;
        var pose = Pose{ .pos = v(0, 0, 0), .face = front, .pace = 1, .stride = phase * std.math.tau };
        pose.travel_speed = chase_speed * ai.Wander.speed_scale;
        try checkHands(pose);
        pose.travel_speed = chase_speed;
        pose.guard = 1;
        try checkHands(pose);
        pose.shielded = false;
        pose.guard = 0;
        try checkHands(pose);
        pose.pace = 0;
        for (std.enums.values(Move)) |move| {
            pose.move = move;
            pose.shielded = move != .smash;
            pose.guard = if (move == .push) 1 else 0;
            pose.progress = phase;
            pose.recovery = 0;
            try checkHands(pose);
            pose.progress = 1;
            pose.recovery = phase;
            try checkHands(pose);
        }
    }
}

fn checkHands(pose: Pose) !void {
    const rig = Rig.of(pose);
    for (sides, [_]V{ rig.haft.origin, rig.support }) |side, hand| {
        const span = hand.subtract(rig.ribs.point(collarEnd(side))).length();
        try expect(span <= 75.001);
    }
}

test "skeleton warrior advances each gait by actual ground travel" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = v(0, 0, 6) }, area);
    defer g.deinit();
    g.clearFoes();
    const f = &g.foes[0];
    for ([_]bool{ true, false }) |patrol| {
        f.* = .spawn(.skeleton_warrior, v(0, 0, 0));
        if (patrol) {
            g.pos = v(0, 0, 20);
            f.wander.goal = v(0, 0, 0.9);
        } else {
            g.pos = v(0, 0, 6);
            f.state = .chase;
        }
        for (0..ticksOf(0.2)) |_| g.update(.{}, area);
        const pose = Pose.of(f, g.time, area);
        try expect(f.pos.z > 0.1 * pose.travel_speed and pose.pace == 1);
        try std.testing.expectApproxEqAbs(f.pos.z, pose.stride / std.math.tau * cycleOver(pose.travel_speed), 0.001);
        try expect((pose.travel_speed < chase_speed) == patrol);
    }
}

test "skeleton warrior keeps his stride length on the tick he notices the hero" {
    const area = try arena.testArena();
    defer area.destroy();
    var f = Foe.spawn(.skeleton_warrior, v(0, 0, 0));
    f.easeRest(f.idleBlend(), f.calmBlend(), f.patrolBlend());
    const strolling = Pose.of(&f, 0, area).travel_speed;
    f.state = .chase;
    try std.testing.expectEqual(strolling, Pose.of(&f, 0, area).travel_speed);
    for (0..ticksOf(0.6)) |_| f.easeRest(f.idleBlend(), f.calmBlend(), f.patrolBlend());
    try std.testing.expectEqual(chase_speed, Pose.of(&f, 0, area).travel_speed);
}

test "skeleton warrior leads with the broad edge through both cuts and the falling chop" {
    const rest = Pose{ .pos = v(0, 0, 0), .face = front };
    for ([_]Move{ .cut, .backhand, .smash }) |move| {
        var pose = rest;
        pose.move = move;
        pose.shielded = move != .smash;
        for (2..9) |i| {
            const t = @as(f32, @floatFromInt(i)) / 10;
            pose.progress = lerp(move.commit(), 1, t);
            const haft = Rig.of(pose).haft;
            const head = haft.point(axe_head);
            const edge = pose.blade();
            for (edge) |at| try expect(at.subtract(pose.point(head)).dotProduct(haft.x) < -15 * scale);
            pose.progress += 0.001;
            const direction = Rig.of(pose).haft.point(axe_head).subtract(head).normalize();
            try expect(direction.dotProduct(haft.x.negate()) > 0.7);
        }
    }
    var link = rest;
    link.move = .cut;
    link.progress = 1;
    link.recovery = 1;
    const finish = link.blade();
    link.move = .backhand;
    link.progress = 0;
    link.recovery = 0;
    for (finish, link.blade()) |a, b| try expect(a.subtract(b).length() < 0.0001);
}

test "skeleton warrior draws the axe after takeoff, splits the legs and absorbs the landing" {
    var pose = Pose{ .pos = v(0, 0, 0), .face = front, .move = .smash, .shielded = false, .progress = takeoff };
    const launch = Rig.of(pose);
    pose.progress = lerp(@as(f32, takeoff), 1, 0.5);
    const apex = Rig.of(pose);
    try expect(apex.haft.origin.y > launch.haft.origin.y + 34);
    const lead = Leg.of(1, pose, apex);
    const trail = Leg.of(-1, pose, apex);
    try expect(lead.heel.z > trail.heel.z + 55 and lead.knee.y > trail.knee.y);
    try expect(trail.pitch < lead.pitch - 0.4);
    pose.progress = 1;
    const landing = Rig.of(pose);
    pose.recovery = 0.09;
    const settle = Rig.of(pose);
    try expect(landing.pelvis.origin.y > settle.pelvis.origin.y + 7);
    try expect(landing.haft.origin.subtract(settle.haft.origin).length() < 0.001);
    try expect(jumpHeight(takeoff) == 0 and jumpHeight(1) == 0);
}

test "skeleton warrior holds the embedded axe through a weight shift and pulls it free with both hands" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneFoe(.skeleton_warrior, 3, area);
    defer g.deinit();
    const f = &g.foes[0];
    f.shield_hp = 0;
    f.state = .chase;
    g.advanceFoe(f, area);
    for (0..ticksOf(f.attack().tell) + 1) |_| g.advanceFoe(f, area);
    const edge = Pose.of(f, 0, area).blade();
    try expect(edge[1].y < area.walkingHeight(edge[1]) - 0.06);
    const hp = g.traveler.hp;
    f.pos.z -= 0.05;
    for (0..ticksOf(0.4)) |_| {
        g.advanceFoe(f, area);
        const pose = Pose.of(f, 0, area);
        try checkHands(pose);
        for (edge, pose.blade()) |a, b| try expect(a.subtract(b).length() < 0.001);
    }
    for (0..ticksOf(0.15)) |_| g.advanceFoe(f, area);
    const free = Pose.of(f, 0, area);
    const rig = Rig.of(free);
    try expect(free.blade()[1].y > edge[1].y + 0.25);
    try expect(rig.support.subtract(rig.haft.point(v(0, -16, 0))).length() < 0.001);
    try expect(f.state == .recover and hp == g.traveler.hp);
}

test "skeleton warrior slam lands on a fallen bridge deck" {
    const area = try @import("game_fixture.zig").landedBridge();
    defer area.destroy();
    const span = &area.loaded_layout.bridges.slice()[0];
    span.half_width = 3;
    var f = Foe.spawn(.skeleton_warrior, span.deck(0, 0.3));
    const along = span.tip.subtract(span.root);
    f.face = calc.directionOrFacing(along, along);
    f.shield_hp = 0;
    f.windUpMove(Move, .smash);
    f.timer = tick;
    var effects = fx.Effects{};
    const prey = ai.Prey{ .pos = span.tip, .radius = 0.3, .vulnerable = false };
    const landing = (advance(&f, prey, area, &effects).tremor orelse return error.MissedLanding).at;
    try expect(landing.y > area.grounded(landing).y);
    try expect(landing.y >= f.pos.y - arena.terrain.climb);
}

test "skeleton warrior slam throws dust and bouncing chips from the axe once even on a miss" {
    const area = try arena.testArena();
    defer area.destroy();
    var f = Foe.spawn(.skeleton_warrior, v(0, 0, 0));
    f.shield_hp = 0;
    f.windUpMove(Move, .smash);
    f.leap_distance = 1.6;
    var effects = fx.Effects{};
    const prey = ai.Prey{ .pos = v(0, 0, 3), .radius = 0.3, .vulnerable = false };
    for (0..ticksOf(f.attack().tell) + 1) |_| {
        try expect(effects.next_particle == 0);
        const result = advance(&f, prey, area, &effects);
        if (result.tremor) |tremor| {
            try expect(f.state == .recover and result.hit == null);
            const blade_tip = Pose.of(&f, 0, area).blade()[1];
            try expect(calc.distXZ(tremor.at, blade_tip) < 0.001);
            break;
        }
    } else return error.MissedLanding;
    const at = Pose.of(&f, 0, area).blade()[1];
    var dust = [_]bool{ false, false };
    var chip = false;
    var cloud = false;
    for (&effects.particles) |*p| {
        if (p.life == 0) continue;
        try expect(calc.distXZ(p.pos, at) < slam_ring + 0.12);
        switch (p.kind) {
            .landing_dust => if (@abs(p.velocity.x) > 1) {
                dust[@intFromBool(p.velocity.x > 0)] = true;
            },
            .stone_chip => chip = chip or p.velocity.y > 2,
            .cave_smoke => cloud = true,
            else => {},
        }
    }
    try expect(dust[0] and dust[1] and chip and cloud);
    var bounced = false;
    for (0..ticksOf(2.5)) |_| {
        effects.update(tick, area);
        for (&effects.particles) |*p| {
            if (p.kind == .stone_chip and p.bounced) bounced = true;
        }
    }
    try expect(bounced);
    for (&effects.particles) |*p| try expect(p.life <= 0);
}
