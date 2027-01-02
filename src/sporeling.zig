const std = @import("std");
const V = @import("raylib").Vector3;
const v = V.init;
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const model = @import("creature_figure.zig");
const wardrobe = @import("wardrobe.zig");
const Foe = @import("foe.zig").Foe;
const ai = @import("foe_ai.zig");
const arena = @import("arena.zig");
const combat = @import("combat.zig");
const fx = @import("fx.zig");
const sim_time = @import("sim_time.zig");
const tick = sim_time.tick;
const lerp = std.math.lerp;
const Frame = paper.Frame;
const Part = wardrobe.Part;

pub const hop_reach = 1.05;
pub const coil: f32 = 0.16;
pub const hop_flight: f32 = 0.34;
const hop_land: f32 = 0.14;
const crouch_pitch: f32 = -0.245;
const crouch_depth: f32 = 0.38;
const crouch_arms: f32 = 0.25;
const coil_depth: f32 = 0.22;
const hop_pitch: f32 = 0.31;
const hop_settle = hop_land + 0.10;
pub const hop_time = coil + hop_flight + hop_settle;
pub const cooldown_scale = [2]f32{ 0.85, 1.4 };
pub const gather: f32 = 0.62;
pub const flight: f32 = 0.55;
pub const apex: f32 = 1.7;
pub const hop_apex: f32 = 0.42;
pub const stride = ai.Hop{ .reach = hop_reach, .coil = coil, .flight = hop_flight, .apex = hop_apex, .duration = hop_time };
pub const land: f32 = 0.16;
pub const recovery = land + 0.95;
pub const bonk_tell: f32 = 0.42;
pub const bonk_recovery: f32 = 0.55;
const bonk_thrust = 0.26;
pub const trip_fall: f32 = 0.24;
const stand: f32 = 0.5;
pub const trip_time = trip_fall + 1.15 + stand;
const scale: f32 = 1.29;
const settle_time: f32 = 0.56;
pub const corpse_hold: f32 = 0.9;
pub const aggro: f32 = 9;
pub const marks = paper.Marks{ .bar = 1.28, .lock = 0.67 };
pub const Move = enum(u8) { leap, bonk };

pub fn leaping(f: *const Foe) bool {
    return f.using(Move, .leap);
}

pub fn airborne(f: *const Foe) bool {
    return f.state == .windup and leaping(f) and f.timer < flight;
}

pub fn touchingDown(f: *const Foe) bool {
    return leaping(f) and f.timer > recovery - land;
}

pub fn leapHeight(remaining: f32) f32 {
    if (remaining <= 0 or remaining >= flight) return 0;
    return apex * calc.arch(remaining / flight);
}

pub const Outcome = struct {
    spores: bool = false,
    hit: ?ai.Hit = null,
};

pub fn advance(f: *Foe, prey: ai.Prey, peers: *ai.Peers, area: *arena.Arena, random: std.Random, effects: *fx.Effects) Outcome {
    switch (f.state) {
        .idle => {
            if (f.stride == 0 and ai.wanderStep(f, area) == null) return .{};
            const before = f.pos;
            hop(f, f.wander.goal orelse f.pos, area, effects);
            if (!std.meta.eql(before, f.pos) and !peers.wanderClear(f, f.pos)) {
                f.pos = before;
                f.leap_distance = 0;
            }
        },
        .chase, .fleeing, .returning => {
            const goal = ai.pursuitGoal(f, prey.pos, area) orelse return .{};
            hop(f, goal, area, effects);
        },
        .windup => switch (f.currentMove(Move)) {
            .leap => return advanceLeap(f, prey, area, random, effects),
            .bonk => {
                f.timer -= tick;
                if (f.timer > 0) return .{};
                const blow = f.attack();
                ai.finishLunge(f, blow);
                defer @import("game_props.zig").swing(effects, area, f.pos, f.face, blow.reach, blow.zone.arc);
                if (prey.vulnerable and combat.torsoStrike(f.pos, f.face, prey.pos, blow.reach, blow.zone.arc, area))
                    return .{ .hit = f.hitOf(blow, calc.dirXZ(f.pos, prey.pos)) };
            },
        },
        .recover, .stagger, .fallen => {
            f.timer -= tick;
            const catch_at = trip_time - trip_fall;
            if (f.state == .fallen and f.timer <= catch_at and f.timer + tick > catch_at) {
                if (!fx.splashAt(effects, f.pos, area, 7, 0.72)) effects.burst(.dust, f.pos, f.face, 7, 0.4);
            }
            if (f.timer <= 0) f.state = .chase;
        },
        .stunned => {},
        .crouch, .dash => unreachable,
    }
    return .{};
}

fn hop(f: *Foe, goal: V, area: *arena.Arena, effects: *fx.Effects) void {
    if (f.stride == 0) {
        const distance = calc.distXZ(f.pos, goal);
        const chasing = f.state == .chase;
        if (chasing and distance <= f.blowFor(Move, .leap).trigger and combat.clearLevelTorso(f.pos, goal, area)) {
            const close = distance <= f.blowFor(Move, .bonk).trigger;
            if ((close or f.ready(Move, .leap)) and !f.alignTo(goal)) return;
            if (close and f.ready(Move, .bonk)) return f.windUpMove(Move, .bonk);
            if (f.ready(Move, .leap)) {
                f.leap_distance = @max(0.8, distance);
                return f.windUpMove(Move, .leap);
            }
            if (close) return;
        }
    }
    if (stride.advance(f, goal, area) and !fx.splashAt(effects, f.pos, area, 4, 0.54)) effects.burst(.dust, f.pos, f.face, 4, 0.32);
}

fn advanceLeap(f: *Foe, prey: ai.Prey, area: *arena.Arena, random: std.Random, effects: *fx.Effects) Outcome {
    const before = f.timer;
    sim_time.countDown(&f.timer);
    if (f.timer >= flight) {
        if (f.timer < flight + 0.3 * gather and effects.random().float(f32) < 9 * tick)
            effects.burst(.violet_spore, f.pos, f.face, 1, 0.24);
        return .{};
    }
    const b = f.attack();
    if (before >= flight and random.float(f32) < 0.28) {
        f.state = .fallen;
        f.timer = trip_time;
        f.wait(Move, .leap).* = trip_time + b.cooldown * 0.55 * calc.between(random, 0.9, 1.2);
        return .{};
    }
    const step = (@min(before, flight) - f.timer) / flight;
    f.pos = area.moveAlong(f.pos, f.face, f.leap_distance * step);
    f.hop_height = leapHeight(f.timer);
    if (f.timer > 0) {
        if (effects.random().float(f32) < 26 * tick) effects.burst(.violet_spore, f.pos.add(v(0, f.hop_height, 0)), f.face, 1, 0.24);
        return .{};
    }
    f.pos = area.walkingPoint(f.pos);
    f.fall = 0;
    f.finishWindup();
    f.wait(Move, .leap).* = b.cooldown * calc.pick(random, cooldown_scale) - b.tell;
    effects.burst(.violet_spore, f.pos, v(0, 0, 0), 24, 1.6);
    if (!fx.splashAt(effects, f.pos, area, 14, 1)) effects.burst(.dust, f.pos, f.face, 14, 0.66);
    const hit = prey.vulnerable and combat.radialReach(f.pos, prey.pos, b.reach, area);
    @import("game_props.zig").blast(effects, area, f.pos, b.reach);
    return .{
        .spores = true,
        .hit = if (hit) f.hitOf(b, calc.faceToward(f.pos, prey.pos, f.face)) else null,
    };
}

pub const Pose = struct {
    pos: V,
    face: V,
    fitting: wardrobe.Fitting = .{},
    clock: f32 = 0,
    squash: f32 = 1,
    pitch: f32 = 0,
    lag: f32 = 0,
    cock: f32 = 0,
    arms: f32 = 0,
    kick: f32 = 0,
    lift: f32 = 0,
    aloft: f32 = 0,
    calm: f32 = 1,
    thrust: f32 = 0,

    pub fn of(f: *const Foe, time: f32) Pose {
        const age = f.slain orelse 0;
        const clock = f.lifeClock(time);
        var p = Pose{ .pos = f.pos, .face = f.face, .clock = clock, .fitting = f.fitting, .lift = f.hop_height, .calm = 0 };
        switch (f.state) {
            .windup => if (!leaping(f)) {
                p.bonk(f.attackElapsed() - f.attack().tell);
            } else if (f.timer >= flight) {
                const k = calc.ease(f.attackElapsed(), 0, gather * 0.65);
                p.squash = 1 - crouch_depth * k;
                p.pitch = crouch_pitch * k;
                p.arms = crouch_arms * k;
                p.lag = 0.04 * k * @sin(clock * 44);
                p.calm = 1 - k;
            } else p.air(1 - f.timer / flight, true),
            .recover => if (!leaping(f)) {
                p.bonk(f.attackElapsed() - f.attack().tell);
            } else {
                const t = recovery - f.recoverLeft();
                const impact = calc.ease(t, 0, 0.055);
                const bounce = calc.ease(t, land, 0.76);
                const settle = calc.ease(t, 0.76, recovery);
                p.squash = 1 - 0.45 * impact + 0.19 * calc.ease(t, 0.055, land) + 0.33 * bounce - 0.07 * settle;
                p.pitch = 0.73 - 0.14 * impact - 0.69 * bounce + 0.1 * settle;
                p.arms = 1 - calc.ease(t, 0, 0.42);
                p.lag = -0.18 * @sin(t * 15) * (1 - bounce);
                p.calm = settle;
            },
            .fallen => {
                const t = trip_time - f.timer;
                const down = calc.ease(t, 0, trip_fall);
                const up = calc.ease(f.timer, 0, stand);
                p.pitch = (crouch_pitch + 1.61 * down + 0.25 * calc.window(t, 0, 0.17, 0.18, trip_fall)) * up;
                p.squash = 1 - (crouch_depth - 0.24 * down) * up;
                p.arms = lerp(crouch_arms, 1, down) * up;
                p.kick = @sin(clock * 16) * down * up;
                p.calm = 1 - up;
                p.lag = -0.36 * calc.arch(down);
            },
            .stagger => p.calm = 1 - f.recoil().kick,
            .stunned => {
                const recoil = f.hitFlinch();
                const sag = f.stunWeight();
                p.pitch = -0.65 * recoil + 0.13 * sag * @sin(clock * 5);
                p.squash = 1 - 0.09 * sag - 0.12 * recoil;
                p.lag = 0.22 * (f.stunDrag() - sag);
                p.calm = 1 - sag;
                p.arms = recoil;
            },
            else => if (f.stride == 0) {
                p.calm = 1;
            } else if (f.stride < coil) {
                p.squash = 1 - coil_depth * calc.ease(f.stride, 0, coil);
                p.calm = 1 - calc.ease(f.stride, 0, coil);
            } else if (f.stride < coil + hop_flight) {
                p.air((f.stride - coil) / hop_flight, false);
            } else {
                const t = f.stride - coil - hop_flight;
                const phase = t / hop_settle;
                p.squash = 1 - 0.40 * calc.window(phase, 0, 0.19, 0.20, 1);
                p.pitch = hop_pitch * (1 - calc.ease(t, 0, hop_land));
                p.lag = -0.16 * calc.window(phase, 0, 0.28, 0.32, 0.74) + 0.07 * calc.window(phase, 0.51, 0.78, 0.80, 1);
                p.arms = 0.4 * (1 - calc.ease(t, 0, hop_land));
                p.calm = calc.ease(t, hop_land, hop_settle);
            },
        }
        const idle = p.calm * f.fidgetWeight();
        if (idle > 0) {
            const t = @mod(clock, 4.9);
            const tip = calc.window(t, 0.72, 0.96, 1.12, 1.33);
            const flick = calc.window(t, 1.19, 1.32, 1.35, 1.58);
            p.cock += idle * (0.28 * tip - 0.17 * flick);
            p.arms += 0.26 * idle * calc.window(t, 1.07, 1.25, 1.28, 1.50);
        }
        const hit = f.recoil();
        p.pitch += 0.12 * hit.rebound - 0.41 * hit.kick;
        p.squash *= 1 - 0.18 * hit.kick + 0.06 * hit.follow;
        p.lag += 0.22 * (hit.kick - hit.follow) + 0.09 * hit.rebound;
        p.cock -= 0.39 * hit.side;
        p.arms = @max(p.arms, 0.72 * hit.follow);
        if (f.slain != null) {
            const t = calc.ease(age, 0, settle_time);
            p.pitch = lerp(p.pitch, 1.47, t);
            p.squash = lerp(p.squash, 0.70, t);
            p.arms *= 1 - t;
            p.kick *= 1 - t;
            p.lag *= 1 - t;
            p.cock *= 1 - t;
            p.calm *= 1 - t;
            p.thrust *= 1 - t;
        }
        return p;
    }

    fn bonk(p: *Pose, t: f32) void {
        const pull = calc.window(t, -bonk_tell, -0.19, -0.14, -0.04);
        const drive = calc.window(t, -0.14, 0, 0.035, 0.32);
        const recoil = calc.window(t, 0.17, 0.34, 0.35, bonk_recovery);
        p.squash = 1 - 0.28 * pull + 0.12 * drive - 0.12 * recoil;
        p.pitch = -0.44 * pull + 0.53 * drive - 0.17 * recoil;
        p.thrust = bonk_thrust * drive;
        p.lag = -0.17 * pull + 0.38 * calc.window(t, -0.09, 0.025, 0.07, 0.3) - 0.23 * recoil;
        const spring = calc.window(t, 0.06, 0.19, 0.21, 0.34);
        p.pitch -= 0.32 * spring;
        p.lag += 0.26 * spring - 0.28 * calc.window(t, 0.21, 0.30, 0.32, 0.45);
        p.cock = 0.48 * calc.window(t, 0.09, 0.23, 0.25, 0.40) - 0.21 * calc.window(t, 0.33, 0.43, 0.45, bonk_recovery);
        p.arms = 0.47 * pull + 0.91 * drive + 0.16 * recoil;
        p.arms += 0.48 * calc.window(t, 0.18, 0.28, 0.31, 0.51);
        p.calm = 1 - calc.window(t, -bonk_tell, -0.23, 0.32, bonk_recovery);
    }

    fn air(p: *Pose, t: f32, big: bool) void {
        const arc = calc.arch(t);
        const push = calc.ease(t, 0, 0.14);
        p.squash = lerp(1 - (if (big) crouch_depth else coil_depth), 1 + (if (big) @as(f32, 0.18) else 0.1) * arc, push);
        p.pitch = if (big) lerp(crouch_pitch, 0.73, t) else hop_pitch * t;
        p.arms = if (big) lerp(crouch_arms, 1, push) else 0.4 * push;
        p.kick = @sin(p.clock * 22) * 0.7 * arc;
        p.lag = -0.17 * arc;
        p.aloft = calc.window(t, 0, 0.25, 0.72, 1);
    }

    fn footPitch(p: Pose, angle: f32) f32 {
        return angle * @max(p.aloft, calc.ease(@abs(angle), 0.2, 1.3));
    }

    pub fn bounds(p: Pose) paper.Bounds {
        return .{ .center = p.pos.add(v(0, p.lift + 0.53, 0)), .radius = 1.43 };
    }
};

fn pitchFrame(origin: V, angle: f32) Frame {
    return .turned(origin, 0, -angle, 0);
}

fn rollFrame(origin: V, angle: f32) Frame {
    return .turned(origin, 0, 0, angle);
}

fn cap(p: model.Figure) void {
    const sides = 14;
    const rows = [_][2]f32{ .{ -0.094, 0.36 }, .{ -0.034, 0.438 }, .{ 0.055, 0.46 }, .{ 0.176, 0.385 }, .{ 0.25, 0.23 } };
    const skin = p.painted(.sporeling_cap);
    const blue = Part.sporeling_cap.pigment();
    const gills = p.painted(.sporeling_gills);
    const lilac = Part.sporeling_gills.pigment();
    var rings: [rows.len][sides]V = undefined;
    for (rows, &rings, 0..) |row, *ring, j| {
        ring.* = paper.ring(sides, v(0.02, row[0], 0), row[1], row[1] * 0.935);
        for (ring, 0..) |*at, i| at.y += 0.018 * (p.map.noise(i) - 0.5);
        if (j > 0) paper.strip(skin, &rings[j - 1], ring, null, paper.tintHex(blue, 0.65 + 0.1 * @as(f32, @floatFromInt(j))));
    }
    skin.fanReversed(v(0.01, 0.285, -0.015), &rings[rows.len - 1], blue);
    const hub = v(0, -0.14, 0);
    for (rings[0], 0..) |a, i| {
        const b = rings[0][(i + 1) % sides];
        const fold = a.lerp(b, 0.5).subtract(v(0, 0.026, 0));
        gills.tri(hub, a, fold, lilac);
        gills.tri(hub, fold, b, paper.tintHex(lilac, 0.63));
    }
    const spots = p.painted(.sporeling_spots);
    for ([_][2]usize{ .{ 4, 0 }, .{ 4, 5 }, .{ 4, 10 }, .{ 3, 2 }, .{ 3, 4 }, .{ 3, 7 }, .{ 3, 9 }, .{ 3, 12 }, .{ 3, 13 } }, 0..) |pair, i| {
        const at = rings[pair[0]][pair[1]];
        const axis = v(at.x - 0.02, (at.y - 0.055) * 4, at.z).normalize();
        const basis = paper.basis(axis, v(0, 1, 0), 0.98);
        const size = (if (pair[0] == 4) @as(f32, 0.061) else 0.036) + 0.027 * p.map.noise(34 + i);
        const rim = paper.section(7, at.add(axis.scale(0.004)), basis.x, basis.y, size, 0.83 * size);
        const color = Part.sporeling_spots.pigment();
        spots.fanReversed(at.subtract(axis.scale(0.042)), &rim, paper.tintHex(color, 0.75));
        spots.fan(at.add(axis.scale(0.025)), &rim, color);
    }
}

fn mustache(p: model.Figure) void {
    for ([_]f32{ -1, 1 }) |side| model.loft(p, &.{
        .{ .at = v(0, 0.252, 0.246), .w = 0.018, .h = 0.020 },
        .{ .at = v(0.050 * side, 0.236, 0.242), .w = 0.025, .h = 0.041 },
        .{ .at = v(0.108 * side, 0.219, 0.227), .w = 0.022, .h = 0.027 },
        .{ .at = v(0.155 * side, 0.236, 0.205), .w = 0.016, .h = 0.016 },
        .{ .at = v(0.176 * side, 0.276, 0.189), .w = 0.008, .h = 0.008 },
    }, v(0, 1, 0), 5, 0x332050, 16, 0.08);
}

pub fn dress(p: Pose, flash: bool, mesh: *paper.Mesh) void {
    const breath = @sin(p.clock * 1.9);
    const sy = p.squash + p.calm * 0.03 * breath;
    const angle = p.pitch + p.calm * 0.035 * @sin(p.clock * 0.7);
    const base = model.Figure{ .map = .{ .frame = model.frameOf(p.pos, p.face).scaled(scale), .facet_contrast = 0.42 }, .mesh = mesh.start(), .flash = flash, .fitting = p.fitting };
    var spine = pitchFrame(v(0, 0, 0), angle);
    const width = 0.94 / @sqrt(sy);
    spine.x = spine.x.scale(width);
    spine.z = spine.z.scale(width);
    spine.y = spine.y.scale(sy);
    const stem = model.framed(base.painted(.sporeling_stem), spine);
    const flesh = Part.sporeling_stem.pigment();
    const toes = paper.tintHex(flesh, 0.69);
    model.loft(stem, &.{
        .{ .at = v(0, 0.03, 0.015), .w = 0.13, .h = 0.12 },
        .{ .at = v(0, 0.12, 0.015), .w = 0.25, .h = 0.23 },
        .{ .at = v(0, 0.239, 0), .w = 0.272, .h = 0.252 },
        .{ .at = v(0, 0.36, p.thrust * 0.42), .w = 0.222, .h = 0.20 },
        .{ .at = v(0, 0.52, p.thrust), .w = 0.168, .h = 0.15 },
    }, v(0, 0, 1), 10, flesh, 21, 0.045);
    mustache(stem.plain());
    const crown = model.framed(stem, pitchFrame(v(0, 0.515, 0.02 + p.thrust), p.lag - 0.14 * p.calm));
    cap(model.framed(crown, rollFrame(v(0, 0, 0), p.cock + 0.042 * @sin(2.35 * p.clock))));
    for ([_]f32{ -1, 1 }) |side| {
        const spread = 0.21 + 1.26 * (p.arms + p.calm * (0.06 + 0.05 * breath));
        const arm = model.framed(stem, rollFrame(v(0.207 * side, 0.315, 0.03), spread * side));
        const hand = v(0.16 * side, -0.06, 0.04);
        arm.rod(v(0, 0, 0), hand, 0.058, 0.044, flesh);
        model.blob(arm, .{ .center = hand, .radii = v(0.052, 0.049, 0.052), .salt = 4 }, toes);
        const feet = model.framed(base.painted(.sporeling_stem), pitchFrame(v(0, 0, 0), p.footPitch(angle)));
        const foot = model.framed(feet, pitchFrame(v(0.135 * side, 0.063, 0.04), side * p.kick * 0.59));
        model.blob(foot, .{ .center = v(0.01 * side, 0, 0.048), .radii = v(0.075, 0.063, 0.117), .salt = 8 }, toes);
    }
    var low: f32 = std.math.inf(f32);
    for (mesh.vertices.items) |vertex| low = @min(low, vertex.p.y);
    for (mesh.vertices.items) |*vertex| vertex.p.y += p.pos.y + p.lift - low;
}

test "sporeling feet tip and level without a snap through hops, leaps and trips" {
    const Motion = enum { hop, leap, trip };
    for (std.enums.values(Motion)) |motion| {
        var f = Foe.spawn(.sporeling, calc.zero);
        f.state = .chase;
        if (motion == .leap) f.windUpMove(Move, .leap);
        if (motion == .trip) f.state = .fallen;
        const duration = switch (motion) {
            .hop => hop_time,
            .leap => gather + flight + recovery,
            .trip => trip_time,
        };
        const half = 0.5 * tick;
        var previous: ?f32 = null;
        for (0..sim_time.ticksOf(duration)) |i| {
            const t = @as(f32, @floatFromInt(i)) * tick + half;
            switch (motion) {
                .hop => f.stride = t,
                .leap => {
                    if (t > gather + flight and f.state == .windup) f.finishWindup();
                    f.timer = (if (f.state == .windup) gather + flight else duration) - t;
                },
                .trip => f.timer = trip_time - t,
            }
            const p = Pose.of(&f, t);
            const feet = p.footPitch(p.pitch);
            if (previous) |last| try std.testing.expect(@abs(feet - last) < 0.2);
            previous = feet;
        }
        try std.testing.expect(@abs(previous.?) < 0.05);
    }
}

test "sporeling feet land before the stem compresses and the cap catches up last" {
    for ([_]bool{ false, true }) |big| {
        var f = Foe.spawn(.sporeling, calc.zero);
        f.state = .chase;
        if (big) f.windUpMove(Move, .leap);
        var lowest: usize = 0;
        var lagged: usize = 0;
        var low: f32 = 1;
        var lag: f32 = 0;
        var previous: Pose = undefined;
        const duration = if (big) recovery else hop_settle;
        for (0..sim_time.ticksOf(duration) + 2) |i| {
            const t = (@as(f32, @floatFromInt(i)) - 1) * tick;
            if (big) {
                if (i == 1) f.finishWindup();
                f.timer = if (i == 0) tick else @max(0, recovery - t);
            } else f.stride = coil + hop_flight + t;
            const p = Pose.of(&f, t);
            if (i > 0) {
                try std.testing.expect(@abs(p.squash - previous.squash) < 0.12);
                try std.testing.expect(@abs(p.pitch - previous.pitch) < 0.05);
                try std.testing.expect(@abs(p.arms - previous.arms) < 0.05);
            }
            if (p.squash < low) {
                low = p.squash;
                lowest = i;
            }
            if (p.lag < lag) {
                lag = p.lag;
                lagged = i;
            }
            previous = p;
        }
        try std.testing.expect(low < 0.62 and lag < -0.15 and lowest > 1 and lagged > lowest);
        try std.testing.expectApproxEqAbs(@as(f32, 1), previous.squash, 0.001);
        try std.testing.expectApproxEqAbs(@as(f32, 1), previous.calm, 0.001);
    }
}

test "a sporeling landing releases spores once even when the hero evades the hit" {
    const area = try arena.testArena();
    defer area.destroy();
    var peers = ai.Peers{ .slots = &.{} };
    var luck = std.Random.DefaultPrng.init(1);
    for ([_]bool{ false, true }) |vulnerable| {
        var f = Foe.spawn(.sporeling, v(0, 0, 0));
        f.windUpMove(Move, .leap);
        f.timer = tick;
        var effects = fx.Effects{};
        const prey = ai.Prey{ .pos = f.pos, .radius = arena.actor_radius, .vulnerable = vulnerable };
        const landing = advance(&f, prey, &peers, area, luck.random(), &effects);
        try std.testing.expect(landing.spores and f.state == .recover);
        try std.testing.expectEqual(vulnerable, landing.hit != null);
        if (landing.hit) |hit| try std.testing.expectEqual(f.face, hit.away);
        const next = advance(&f, prey, &peers, area, luck.random(), &effects);
        try std.testing.expect(!next.spores and next.hit == null);
    }
}

test "a tripped sporeling raises dust once and resumes pursuit without a landing strike" {
    const area = try arena.testArena();
    defer area.destroy();
    var peers = ai.Peers{ .slots = &.{} };
    var luck = std.Random.DefaultPrng.init(1);
    var effects = fx.Effects{};
    var f = Foe.spawn(.sporeling, v(0, 0, 0));
    f.state = .fallen;
    f.timer = trip_time;
    const prey = ai.Prey{ .pos = f.pos, .radius = arena.actor_radius, .vulnerable = true };
    var bursts: usize = 0;
    for (0..sim_time.ticksOf(trip_time) + 1) |_| {
        const before = effects.next_particle;
        const result = advance(&f, prey, &peers, area, luck.random(), &effects);
        try std.testing.expect(!result.spores and result.hit == null);
        if (effects.next_particle != before) {
            bursts += 1;
            try std.testing.expectApproxEqAbs(trip_fall, trip_time - f.timer, tick);
            try std.testing.expectEqual(.dust, effects.particles[before].kind);
        }
        if (f.state == .chase) break;
    }
    try std.testing.expectEqual(@as(usize, 1), bursts);
    try std.testing.expect(f.state == .chase and f.timer <= 0);
}

test "a sporeling gathers from rest, trips from its crouch and stands back at rest" {
    var f = Foe.spawn(.sporeling, calc.zero);
    f.state = .chase;
    const resting = Pose.of(&f, 0);
    f.windUpMove(Move, .leap);
    try std.testing.expectEqual(resting.calm, Pose.of(&f, 0).calm);
    f.timer = flight;
    const crouched = Pose.of(&f, 0);
    f.state = .fallen;
    f.timer = trip_time;
    const tripping = Pose.of(&f, 0);
    try std.testing.expectApproxEqAbs(crouched.arms, tripping.arms, 0.001);
    try std.testing.expectApproxEqAbs(crouched.calm, tripping.calm, 0.001);
    f.timer = 0;
    try std.testing.expectEqual(resting.calm, Pose.of(&f, 0).calm);
}

test "sporeling plants its feet and drives the cap forward through the bonk" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var f = Foe.spawn(.sporeling, v(0, 0, 0));
    f.windUpMove(Move, .bonk);
    var reach: f32 = 0;
    for ([_]f32{ 0.16, 0 }) |remaining| {
        f.timer = remaining;
        const p = Pose.of(&f, 0);
        dress(p, false, &mesh);
        var tip: f32 = 0;
        for (mesh.vertices.items) |vertex| {
            try std.testing.expect(p.bounds().contains(vertex.p));
            tip = @max(tip, vertex.p.dotProduct(f.face));
        }
        if (remaining == 0) try std.testing.expect(tip - reach > 0.65);
        reach = tip;
    }
    f.finishWindup();
    try std.testing.expectEqual(@as(f32, bonk_thrust), Pose.of(&f, 0).thrust);
}

test "sporeling mesh sits on its feet below a Pib and stays inside its bounds through flight, trip and death" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var f = Foe.spawn(.sporeling, v(0, 0, 0));
    const pib = @import("pib.zig");
    pib.dress(.{ .pos = f.pos, .face = f.face, .pace = 0 }, .{}, &mesh);
    var top: f32 = 0;
    for (mesh.vertices.items) |vertex| top = @max(top, vertex.p.y);
    for ([_]@import("foe.zig").FoeState{ .idle, .windup, .recover, .fallen, .stunned }) |state| {
        f.state = state;
        for (0..21) |i| {
            const t = @as(f32, @floatFromInt(i)) / 20;
            f.timer = (1 - t) * switch (state) {
                .windup => f.attack().tell,
                .recover => recovery,
                else => trip_time,
            };
            f.hop_height = if (state == .windup) leapHeight(f.timer) else 0;
            f.slain = if (state == .stunned) t else null;
            const pose = Pose.of(&f, t);
            dress(pose, false, &mesh);
            var low: f32 = 99;
            var high: f32 = 0;
            for (mesh.vertices.items) |vertex| {
                try std.testing.expect(pose.bounds().contains(vertex.p));
                low = @min(low, vertex.p.y);
                high = @max(high, vertex.p.y);
            }
            try std.testing.expectApproxEqAbs(f.hop_height, low, 0.0001);
            if (state == .idle) try std.testing.expect(high > top * 0.7 and high < top);
        }
    }
}
