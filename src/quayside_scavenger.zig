const std = @import("std");
const V = @import("raylib").Vector3;
const v = V.init;
const ai = @import("foe_ai.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const foes = @import("foe.zig");
const fx = @import("fx.zig");
const grab = @import("grab.zig");
const melee = @import("melee.zig");
const model = @import("creature_figure.zig");
const paper = @import("paper.zig");
const terrain = @import("terrain.zig");
const wardrobe = @import("wardrobe.zig");
const Figure = model.Figure;
const Foe = foes.Foe;
const Frame = paper.Frame;
const Part = wardrobe.Part;
const Slice = model.Slice;
const ease = calc.ease;
const lerp = std.math.lerp;
const pi = std.math.pi;
const tick = @import("sim_time.zig").tick;
const tint = paper.tintHex;

const down = Part.scavenger_down.pigment();
const plume = Part.scavenger_wings.pigment();
const bill = Part.scavenger_bill.pigment();
const pouch = Part.scavenger_pouch.pigment();
const fang = Part.scavenger_fangs.pigment();
const iris = Part.scavenger_eyes.pigment();
const shank = Part.scavenger_legs.pigment();
const maw = 0x3b1d33;
const talon = 0x3a3038;
const front = v(0, 0, 1);
const up = v(0, 1, 0);
const sides = [_]f32{ -1, 1 };

pub const scale: f32 = 1.15;
const head_scale: f32 = 1.25;
pub const speed: f32 = 1.9;
pub const turn_rate: f32 = 5.2;
const step_length: f32 = 0.84;
pub const cadence = speed * pi / step_length;
pub const girth: f32 = 0.62;
pub const marks = paper.Marks{ .bar = 3.10, .lock = 1.42 };
pub const corpse_hold: f32 = 1.6;
const collapse_time: f32 = 0.72;
pub const swipe_tint: u24 = 0xe8d3a4;
const bill_length: f32 = 1.1;
const bill_radius: f32 = 0.17;

pub const Move = enum(u8) {
    peck,
    swipe_left,
    swipe_right,
    swallow,

    pub fn commit(move: Move) f32 {
        return switch (move) {
            .peck => 0.80,
            .swipe_left, .swipe_right => 0.60,
            .swallow => 0.74,
        };
    }

    // Progress at which it stops tracking the hero.
    fn lock(move: Move) f32 {
        return switch (move) {
            .peck => 0.54,
            .swipe_left, .swipe_right => 0.52,
            .swallow => move.commit(),
        };
    }

    fn side(move: Move) f32 {
        return switch (move) {
            .swipe_left => -1,
            .swipe_right => 1,
            .peck, .swallow => 0,
        };
    }

    fn lunge(move: Move) f32 {
        return switch (move) {
            .peck => 0.34,
            .swipe_left, .swipe_right => 0.22,
            .swallow => 0.62,
        };
    }
};

pub fn available(f: *const Foe, move: Move) bool {
    return switch (move) {
        .peck, .swallow => true,
        .swipe_left, .swipe_right => f.ready(Move, .peck) or !f.ready(Move, .swallow),
    };
}

pub const scooped_by: f32 = 0.12;
const dipped_at: f32 = 0.145;
pub const tossed_at: f32 = 0.19;
const caught_at: f32 = 0.38;
pub const gone_by: f32 = 0.45;
const gulps = [_]f32{ 0.50, 0.59, 0.68 };
const lower_from: f32 = 0.72;
pub const lowered_by: f32 = 0.80;
const clear_at: f32 = 0.84;
const let_go: f32 = 0.87;
const toss_height: f32 = 2.12;
const gone: f32 = 0.02;

pub const hold = grab.Hold{
    .blow = foes.blowIndex(Move, .swallow),
    .crushes = &gulps,
    .let_go = let_go,
    .missed = 1.15,
    .clearance = 2.6,
    .at = swallowed,
};

fn gulped(t: f32) f32 {
    var pressed: f32 = 0;
    for (gulps) |beat| pressed += calc.window(t, beat - 0.045, beat, beat, beat + 0.045);
    return pressed;
}

const Held = struct {
    lift: f32,
    distance: f32,
    pitch: f32,
    size: f32 = 1,

    fn within(s: Stance, spot: V, pitch: f32, size: f32) Held {
        const spot_at = s.skull().point(spot).scale(scale);
        return .{ .lift = spot_at.y - melee.pitch_pivot_y, .distance = spot_at.z, .pitch = pitch, .size = size };
    }

    fn toward(a: Held, b: Held, t: f32) Held {
        return model.blendRig(a, b, t);
    }

    fn cradle(s: Stance) Held {
        const jaw = s.jaw();
        return within(s, jaw.point(v(0, 0.31, 0.78)), s.look - s.gape - 0.5 * pi + 0.32, 1);
    }

    fn betweenJaws(s: Stance, along: f32) Held {
        return within(s, s.mouth(along), 0.5 * pi + s.look - 0.5 * s.gape, 1);
    }

    fn at(t: f32) Held {
        if (t < tossed_at) {
            const seized = Held{ .lift = 0, .distance = 1.28, .pitch = 0 };
            if (t >= scooped_by) return cradle(Stance.gulping(t));
            var rising = seized.toward(cradle(.scooping), ease(t, 0.02, scooped_by));
            rising.lift += 0.24 * calc.window(t, 0.02, 0.065, 0.07, scooped_by);
            return rising;
        }
        const mouth = betweenJaws(.receiving, 1.10);
        if (t < caught_at) {
            const u = calc.ramp(t, tossed_at, caught_at);
            const launched = cradle(.launching);
            var flung = launched.toward(mouth, u);
            flung.pitch = lerp(launched.pitch, mouth.pitch, ease(u, 0.08, 0.85));
            flung.distance = lerp(launched.distance, mouth.distance, ease(u, 0.20, 0.90));
            flung.lift += toss_height * calc.parabola(u);
            return flung;
        }
        const inside = within(Stance.gulping(t), gullet, mouth.pitch, gone);
        if (t < lowered_by) return mouth.toward(inside, calc.ramp(t, caught_at, gone_by));
        const lips = betweenJaws(.lowered, 0.76);
        const stood = Held{ .lift = 0, .distance = lips.distance, .pitch = 0 };
        var slid = inside.toward(lips, ease(t, lowered_by, clear_at));
        slid.pitch = lips.pitch;
        return slid.toward(stood, ease(t, clear_at, let_go));
    }
};

fn swallowed(t: f32) grab.Grip {
    const spot = Held.at(t);
    const pressure = gulped(t);
    const held = calc.window(t, 0, 0.05, clear_at, let_go);
    return .{
        .hold = held,
        .lift = spot.lift,
        .pressure = pressure,
        .struggle = held * @sin(80 * t),
        .pitch = spot.pitch + 0.13 * held,
        .distance = spot.distance,
        .size = spot.size,
        .tuck = calc.window(t, caught_at - 0.08, caught_at - 0.03, lowered_by, clear_at),
    };
}

pub const Flight = struct {
    from: V,
    to: V,
    apex: f32,
    time: f32,
    age: f32 = 0,

    pub const gather: f32 = 0.30;
    const settle: f32 = 0.24;
    const hop_span: f32 = 3.4;
    const range: f32 = 14;
    const cruise: f32 = 7.2;
    const ceiling: f32 = 4.2;
    const standoff: f32 = 2.2;
    const spacing: f32 = 0.3;
    const headroom: f32 = 0.35;

    pub fn ending(f: Flight) f32 {
        return gather + f.time + settle;
    }

    fn progress(f: Flight) f32 {
        return calc.ramp(f.age, gather, gather + f.time);
    }

    pub fn gathering(f: Flight) bool {
        return f.age <= gather;
    }

    pub fn airborne(f: Flight) bool {
        return !f.gathering() and !f.touchingDown();
    }

    pub fn touchingDown(f: Flight) bool {
        return f.age >= gather + f.time;
    }

    fn rise(u: f32) f32 {
        return calc.window(u, 0, 0.42, 0.58, 1);
    }

    fn at(f: Flight, u: f32) V {
        return f.from.lerp(f.to, u);
    }

    pub fn hops(f: Flight) bool {
        return calc.distXZ(f.from, f.to) <= hop_span;
    }

    pub fn between(from: V, to: V, radius: f32, area: *arena.Arena) ?Flight {
        const distance = calc.distXZ(from, to);
        if (distance < 0.6 or distance > range) return null;
        if (!standable(to, radius, area) or combat.acrossMist(from, to, area)) return null;
        const hop = distance <= hop_span;
        var flight = Flight{
            .from = from,
            .to = to,
            .apex = if (hop) 0.72 else 1.7,
            .time = if (hop) lerp(0.42, 0.66, distance / hop_span) else 0.5 + distance / cruise,
        };
        while (flight.apex <= ceiling) : (flight.apex += 0.5) if (flight.clear(area)) return flight;
        return null;
    }

    fn standable(p: V, radius: f32, area: *arena.Arena) bool {
        return area.fitsAt(p, radius) and @abs(area.walkingPoint(p).y - p.y) < terrain.stride_reach;
    }

    fn overGap(f: *const Foe, goal: V, area: *arena.Arena) ?Flight {
        const toward = calc.dirXZ(f.pos, goal);
        const reach = @min(hop_span, calc.distXZ(f.pos, goal) - f.girth());
        var crossed = false;
        var along = spacing;
        while (along <= reach) : (along += spacing) {
            const spot = area.walkingPoint(f.pos.add(toward.scale(along)));
            const solid = combat.sameLevel(spot, f.pos) and standable(spot, f.girth(), area);
            if (solid and crossed) return between(f.pos, spot, f.girth(), area);
            crossed = crossed or !solid;
        }
        return null;
    }

    fn clear(f: Flight, area: *arena.Arena) bool {
        const steps: usize = @intFromFloat(@ceil(calc.distXZ(f.from, f.to) / spacing));
        var last = combat.torso(f.from);
        for (1..steps + 1) |i| {
            const u = calc.number(i) / calc.number(steps);
            var foot = f.at(u);
            foot.y += f.apex * rise(u);
            if (area.floorClearance(foot) < arena.actor_radius) return false;
            const ends = u * calc.distXZ(f.from, f.to) < girth or (1 - u) * calc.distXZ(f.from, f.to) < girth;
            if (area.flightFloor(foot) > foot.y + if (ends) terrain.stride_reach else 0) return false;
            const next = combat.torso(foot).add(v(0, headroom * rise(u), 0));
            if (!area.clearStrike(last, next)) return false;
            last = next;
        }
        return true;
    }

    pub fn beside(f: *const Foe, goal: V, area: *arena.Arena) ?Flight {
        const near = calc.yawOf(calc.dirXZ(goal, f.pos));
        const turns = [_]f32{ 0, 0.6, -0.6, 1.2, -1.2, 1.9, -1.9, pi };
        for (turns) |turn| {
            const spot = calc.offsetXZ(goal, calc.heading(near + turn, 0), standoff);
            const at_rest = area.walkingPoint(v(spot.x, goal.y, spot.z));
            if (!combat.clearLevelTorso(at_rest, goal, area)) continue;
            if (between(f.pos, at_rest, f.girth(), area)) |flight| return flight;
        }
        return null;
    }
};

pub fn airborne(f: *const Foe) bool {
    return if (f.flight) |flight| flight.airborne() else false;
}

pub fn touchingDown(f: *const Foe) bool {
    return if (f.flight) |flight| flight.touchingDown() else false;
}

fn takeOff(f: *Foe, flight: Flight) void {
    f.flight = flight;
    f.pursuit = .{};
    f.velocity = calc.zero;
}

const Path = enum { direct, detour, none };

fn pathTo(f: *Foe, goal: V, area: *arena.Arena) Path {
    const target = area.pursuitTarget(f.pos, goal, false, &f.pursuit);
    if (calc.distXZ(target, goal) < 0.05) return .direct;
    return if (calc.distXZ(target, f.pos) < 0.05) .none else .detour;
}

const Thought = struct {
    const pause: f32 = 0.35;
    const rest: f32 = 4.5;
    const far: f32 = 5.6;
    const odds: f32 = 0.10;
};

pub fn takeTurn(f: *Foe, hero: V, area: *arena.Arena, random: std.Random) bool {
    if (f.flight != null) {
        if (f.flight.?.age < Flight.gather) f.turnTo(f.flight.?.to, 2 * turn_rate);
        return true;
    }
    if (f.state != .chase and f.state != .returning) return false;
    f.flight_choice = @max(0, f.flight_choice - tick);
    if (f.flight_choice > 0) return false;
    f.flight_choice = Thought.pause;
    const homing = f.state == .returning;
    const goal = if (homing) f.returnGoal() else hero;
    const distance = calc.distXZ(f.pos, goal);
    if (distance < 1.2 * Flight.standoff) return false;
    const path = pathTo(f, goal, area);
    const wanted = switch (path) {
        .none => true,
        .detour => gapped(f.pos, goal, area),
        .direct => !homing and distance > Thought.far and random.float(f32) < Thought.odds,
    };
    if (!wanted) return false;
    const hop = if (path == .direct) null else Flight.overGap(f, goal, area);
    const flight = hop orelse if (homing) Flight.between(f.pos, goal, f.girth(), area) else Flight.beside(f, goal, area);
    takeOff(f, flight orelse return false);
    f.flight_choice = if (path == .direct) Thought.rest else Thought.pause;
    return true;
}

fn gapped(from: V, to: V, area: *arena.Arena) bool {
    const steps: usize = @intFromFloat(@ceil(calc.distXZ(from, to) / Flight.spacing));
    for (1..steps) |i| {
        const at = from.lerp(to, calc.number(i) / calc.number(steps));
        const ground = area.walkingPoint(at);
        if (ground.y < at.y - combat.level_reach) return true;
        if (area.groundMap().wet(at.x, at.z) and !area.fitsAt(ground, arena.actor_radius)) return true;
    }
    return false;
}

const landing_dust = ai.Dust{ .count = 7, .splash = 1.1, .speed = 0.9, .size = 1.15 };

pub fn advanceFlight(f: *Foe, area: *arena.Arena, effects: *fx.Effects) bool {
    const flight = if (f.flight) |*flight| flight else return false;
    if (flight.gathering() and (f.hp == 0 or f.state.disrupted())) {
        f.flight = null;
        return false;
    }
    const before = flight.*;
    if (!before.airborne() and before.age + tick > Flight.gather and !before.touchingDown()) flight.from = f.pos;
    flight.age += tick;
    const u = flight.progress();
    const flying = flight.airborne() or before.airborne();
    if (flying) {
        f.pos = flight.at(u);
        f.hop_height = flight.apex * Flight.rise(u);
        f.velocity = calc.zero;
        f.fall = 0;
    }
    for ([_]bool{ flight.airborne() and !before.airborne(), flight.touchingDown() and !before.touchingDown() }) |beat| {
        if (beat) landing_dust.ring(f.pos, 0.5, 5, 1, effects, area);
    }
    if (flight.age >= flight.ending()) f.flight = null;
    return flying;
}

pub fn strike(f: *Foe, prey: ai.Prey, area: *arena.Arena, effects: *fx.Effects) ?ai.Hit {
    const move = f.currentMove(Move);
    const before = f.attackProgress();
    const old = Pose.of(f, 0);
    if (before < move.lock()) f.turnTo(prey.pos, turn_rate);
    f.timer -= tick;
    const t = f.attackProgress();
    const drive = ease(t, move.commit(), 1) - ease(before, move.commit(), 1);
    if (drive > 0) {
        const room = calc.distXZ(f.pos, prey.pos) - (girth + prey.radius + 0.25);
        f.pos = area.moveAlong(f.pos, f.face, std.math.clamp(room, 0, drive * move.lunge()));
    }
    if (move == .swallow or t <= move.commit()) return null;
    const now = Pose.of(f, 0);
    const edge = now.edge();
    defer @import("game_props.zig").sweep(effects, area, f.pos, edge[0], edge[1], bill_radius);
    if (f.landed or !prey.vulnerable) return null;
    if (!combat.clearLevelTorso(f.pos, prey.pos, area)) return null;
    if (!swept(old, now, prey)) return null;
    f.landed = true;
    return f.hitOf(f.attack(), calc.faceToward(f.pos, prey.pos, f.face));
}

fn swept(old: Pose, now: Pose, prey: ai.Prey) bool {
    const a = old.billLine();
    const b = now.billLine();
    if (prey.touchedBy(b[0], b[1], bill_radius) or prey.touchedBy(now.nape(), b[0], bill_radius)) return true;
    for ([_]f32{ 0.45, 0.72, 1 }) |along| if (prey.touchedBy(a[0].lerp(a[1], along), b[0].lerp(b[1], along), bill_radius)) return true;
    return false;
}

const Stance = struct {
    body: V = v(0, 1.03, -0.08),
    pitch: f32 = 0.74,
    yaw: f32 = 0,
    roll: f32 = 0,
    head: V = v(0.10, 2.16, 0.02),
    look: f32 = -0.55,
    turn: f32 = 0,
    tilt: f32 = 0,
    gape: f32 = 0.13,
    sag: f32 = 0,
    bow: f32 = 0,
    open: f32 = 0,
    beat: f32 = 0,
    tuck: f32 = 0,
    trail: f32 = 0,
    splay: f32 = 0,
    ruff: f32 = 0,

    const standing = Stance{};
    const walking = Stance{ .body = v(0, 1.0, -0.06), .pitch = 0.72, .head = v(0.08, 2.08, 0.19), .look = -0.45 };
    const reeling = Stance{ .body = v(0, 0.95, -0.16), .pitch = 0.86, .head = v(0.12, 1.92, 0.05), .look = -0.30, .tilt = 0.42, .gape = 0.42, .open = 0.34, .beat = 0.35, .ruff = 0.7 };
    const cocked = Stance{ .body = v(0, 0.99, -0.17), .pitch = 0.88, .head = v(0, 2.13, -0.02), .look = -0.42, .tilt = 0.24, .gape = 0.03, .ruff = 1 };
    const jabbed = Stance{ .body = v(0, 0.92, 0.12), .pitch = 0.30, .head = v(0, 1.42, 1.09), .look = -0.36, .gape = 0.02, .open = 0.10, .beat = 0.4 };
    const gaping = Stance{ .body = v(0, 0.90, -0.22), .pitch = 0.96, .head = v(0, 1.95, -0.10), .look = 0.16, .gape = 0.98, .sag = 0.85, .bow = 0.7, .open = 0.42, .beat = 0.62, .ruff = 1 };
    const engulfing = Stance{ .body = v(0, 0.92, -0.10), .pitch = 0.38, .head = v(0, 1.35, 0.25), .look = 0.42, .gape = 1.52, .sag = 0.7, .bow = 1, .open = 0.30, .beat = -0.2, .ruff = 1 };
    const scooping = Stance{ .body = v(0, 0.85, -0.18), .pitch = 0.40, .head = v(0, 1.24, 0.25), .look = 0.73, .gape = 1.23, .sag = 1.0, .bow = 1.25, .open = 0.30, .beat = 0.4, .ruff = 1 };
    const dipping = Stance{ .body = v(0, 0.78, -0.20), .pitch = 0.30, .head = v(0, 1.10, 0.30), .look = 0.64, .gape = 1.14, .sag = 1.0, .bow = 1.25, .open = 0.45, .beat = 0.9, .ruff = 1 };
    const launching = Stance{ .body = v(0, 0.89, -0.14), .pitch = 0.57, .head = v(0, 1.30, 0.23), .look = 1.55, .gape = 1.68, .sag = 0.9, .bow = 1.25, .open = 0.63, .beat = 0.74, .ruff = 1 };
    const receiving = Stance{ .body = v(0, 1.0, -0.14), .pitch = 1.05, .head = v(0, 1.92, 0.18), .look = 2.10, .gape = 1.22, .sag = 0.5, .bow = 1.25, .open = 0.75, .beat = 0.35, .ruff = 1 };
    const gorged = Stance{ .body = v(0, 1.02, -0.16), .pitch = 1.0, .head = v(0, 2.06, 0.10), .look = 0.72, .gape = 0.07, .sag = 1.75, .bow = 1.3, .open = 0.26, .beat = 0.5, .ruff = 1 };
    const lowered = Stance{ .body = v(0, 0.81, -0.26), .pitch = 0.40, .head = v(0, 1.42, 0.42), .look = 0.29, .gape = 1.40, .sag = 0.8, .bow = 1.25, .open = 0.34, .beat = 0.4, .ruff = 1 };
    const crouching = Stance{ .body = v(0, 0.78, -0.10), .pitch = 0.42, .head = v(0, 1.60, 0.52), .look = -0.34, .open = 0.72, .beat = 1 };
    const flying = Stance{ .body = v(0, 1.05, -0.05), .pitch = 0.13, .head = v(0, 1.45, 0.62), .look = -0.16, .gape = 0.06, .open = 1, .trail = 1 };
    const hopping = Stance{ .body = v(0, 1.05, -0.08), .pitch = 0.46, .head = v(0, 1.86, 0.52), .look = -0.52, .open = 0.62, .tuck = 1 };
    const alighting = Stance{ .body = v(0, 0.80, -0.12), .pitch = 0.60, .head = v(0, 1.73, 0.40), .look = -0.70, .open = 0.38, .beat = 0.5 };
    const collapsed = Stance{ .body = v(0, 0.47, -0.08), .pitch = 0.02, .roll = 0.16, .yaw = 0.15, .head = v(0.38, 0.23, 0.92), .look = -0.06, .turn = 0.62, .tilt = 0.52, .gape = 0.30, .open = 0.46, .beat = 0.12, .splay = 1 };

    fn gulping(t: f32) Stance {
        const inside = calc.window(t, caught_at, gone_by, lowered_by, let_go);
        const writhing = inside * @sin(80 * t);
        const pressure = gulped(t);
        var catching = receiving;
        catching.beat += 0.35 * @cos(60 * t);
        catching.gape *= 1 - 0.93 * ease(t, caught_at + 0.035, gone_by);
        catching.look -= 0.5 * (receiving.gape - catching.gape);
        catching.sag += 1.2 * inside;
        var full = gorged;
        full.look -= 0.20 * pressure;
        full.head.y -= 0.10 * pressure;
        full.sag += 0.42 * pressure + 0.13 * writhing;
        full.bow += 0.20 * pressure;
        full.tilt += 0.05 * writhing;
        full.open += 0.20 * pressure;
        var setting = lowered;
        setting.gape *= ease(t, lowered_by - 0.012, lowered_by + 0.024);
        setting.sag -= 0.45 * ease(t, lowered_by, let_go);
        setting.head = setting.head.lerp(v(0, 1.72, -0.14), ease(t, lowered_by + 0.015, clear_at + 0.01));
        return engulfing
            .toward(scooping, ease(t, 0.05, scooped_by))
            .toward(dipping, ease(t, scooped_by, dipped_at))
            .toward(launching, ease(t, dipped_at, tossed_at))
            .toward(catching, ease(t, tossed_at, tossed_at + 0.06))
            .toward(full, ease(t, gone_by, gone_by + 0.05))
            .toward(setting, ease(t, lower_from, lowered_by));
    }

    fn swinging(angle: f32) Stance {
        return .{
            .body = v(0.10 * @sin(angle), 0.94, -0.02),
            .pitch = 0.44,
            .yaw = 0.36 * angle,
            .roll = -0.10 * angle,
            .head = v(0.80 * @sin(angle), 1.50, 0.12 + 0.76 * @cos(angle)),
            .look = -0.34,
            .turn = 1.12 * angle,
            .tilt = -0.32 * angle,
            .gape = 0.10,
            .open = 0.16,
            .beat = 0.3,
            .ruff = 0.8,
        };
    }

    fn skull(s: Stance) Frame {
        return Frame.turned(s.head, s.turn, s.look, s.tilt).scaled(head_scale);
    }

    fn mouth(s: Stance, along: f32) V {
        return hinge.add(v(0, -@sin(0.5 * s.gape), @cos(0.5 * s.gape)).scale(along));
    }

    fn jaw(s: Stance) Frame {
        return .turned(hinge, 0, -s.gape, 0);
    }

    fn trunk(s: Stance) Frame {
        return .turned(s.body, s.yaw, s.pitch, s.roll);
    }

    fn toward(a: Stance, b: Stance, t: f32) Stance {
        return model.blendRig(a, b, t);
    }
};

const sweep_from: f32 = 1.42;
const sweep_to: f32 = -1.20;

pub const Pose = struct {
    pos: V,
    face: V,
    fitting: wardrobe.Fitting = .{},
    clock: f32 = 0,
    stride: f32 = 0,
    pace: f32 = 0,
    idle: f32 = 0,
    move: ?Move = null,
    progress: f32 = 0,
    recovery: f32 = 0,
    caught: bool = false,
    victim: ?V = null,
    flight: ?Flight = null,
    recoil: f32 = 0,
    reel: f32 = 0,
    sway: f32 = 0,
    death: f32 = 0,

    pub fn of(f: *const Foe, time: f32) Pose {
        var p = Pose{
            .pos = f.pos.add(v(0, f.hop_height, 0)),
            .face = f.face,
            .fitting = f.fitting,
            .clock = f.lifeClock(time),
            .stride = f.stride,
            .pace = ease(f.pace, 0, 1),
            .idle = ease(f.idleBlend(), 0, 1),
            .flight = f.flight,
            .recoil = f.hitFlinch() * @as(f32, if (f.gripping()) 0.2 else 1),
            .death = ease(f.slain orelse 0, 0, collapse_time),
        };
        if (f.state != .stunned and f.state != .fallen) {
            const hit = f.recoil();
            p.reel = 0.44 * hit.kick;
            p.recoil = @max(p.recoil, 1.25 * hit.follow);
            p.sway = 0.29 * hit.follow - 0.21 * hit.rebound + 0.51 * hit.side;
        } else {
            p.reel = if (f.state == .fallen) 1 else f.stunWeight();
            p.sway = f.stunSway() * f.stunDrag();
        }
        if (f.state != .windup and f.state != .recover) return p;
        p.move = f.currentMove(Move);
        p.progress = f.attackProgress();
        p.recovery = if (f.state == .recover) f.recoverProgress() else 0;
        p.caught = f.grabLanded();
        if (p.caught and !f.gripping()) p = p.around(f.grab_anchor.?);
        return p;
    }

    pub fn preview(p: *Pose, time: f32) void {
        p.clock = time;
        p.idle = 1;
    }

    pub fn around(p: Pose, victim: V) Pose {
        var pose = p;
        pose.victim = melee.localPoint(p.pos, p.face, victim).scale(1 / scale);
        return pose;
    }

    fn resting(p: Pose) Stance {
        var s = Stance.standing.toward(.walking, p.pace);
        const breath = @sin(1.9 * p.clock);
        s.body.y += 0.012 * breath * (1 - p.pace);
        s.sag += 0.42 + 0.07 * @sin(5.2 * p.clock);
        s.look += 0.018 * breath;
        const stepping = p.stride / pi;
        s.body.y += 0.028 * p.pace * @abs(@sin(p.stride));
        s.roll += 0.055 * p.pace * @sin(p.stride);
        s.head.z += p.pace * headThrust(stepping) / scale;
        const gaze = Gaze.at(p.clock);
        s.turn += 0.23 + p.idle * gaze.turn;
        s.tilt += p.idle * gaze.tilt;
        s.head.x += 0.16 * p.idle * @sin(gaze.turn);
        s.look += p.idle * gaze.dip;
        s.gape += p.idle * gaze.clap;
        const shake = p.idle * calc.window(@mod(p.clock, Gaze.cycle), 0.74, 0.94, 1.37, 1.68);
        s.open += 0.14 * shake;
        s.beat += shake * (0.4 + 0.36 * @sin(24 * p.clock));
        s.ruff += 0.65 * shake;
        return s;
    }

    fn flown(p: Pose, base: Stance) Stance {
        const flight = p.flight orelse return base;
        const hop = flight.hops();
        var aloft: Stance = if (hop) .hopping else .flying;
        const since = @max(0, flight.age - Flight.gather);
        const rate: f32 = if (hop) 8.5 else 13;
        aloft.beat = lerp(-0.1, 0.95, 0.5 + 0.5 * @cos(rate * since));
        aloft.body.y += 0.09 * @cos(rate * since + 0.9);
        const u = flight.progress();
        const leaving = ease(since, 0, if (hop) @as(f32, 0.12) else 0.2);
        const nearing = ease(u, if (hop) @as(f32, 0.62) else 0.78, 1);
        const settled = ease(flight.age, Flight.gather + flight.time, flight.ending());
        const crouched = base.toward(.crouching, ease(flight.age, 0, 0.8 * Flight.gather));
        return crouched.toward(aloft, leaving).toward(.alighting, nearing).toward(base, settled);
    }

    fn acted(p: Pose, base: Stance) Stance {
        const move = p.move orelse return base;
        const t = p.progress;
        const gathered = ease(t, 0, 0.88 * move.lock());
        return switch (move) {
            .peck => pecking: {
                const snap = calc.ramp(t, move.commit(), 1);
                var struck = base.toward(.cocked, gathered).toward(.jabbed, snap * snap);
                const pluck = calc.window(p.recovery, 0, 0.16, 0.19, 0.47);
                struck.head = struck.head.add(v(0, 0.10, -0.15).scale(pluck));
                struck.look += 0.10 * pluck;
                break :pecking struck.toward(base, ease(p.recovery, 0.16, 0.92));
            },
            .swipe_left, .swipe_right => swiping: {
                const u = calc.ramp(t, move.commit(), 1);
                const past = 0.30 * ease(p.recovery, 0, 0.24);
                const angle = lerp(sweep_from, sweep_to, u * u * (2 - u)) - past;
                const struck = base.toward(.swinging(move.side() * angle), gathered);
                break :swiping struck.toward(base, ease(p.recovery, 0.26, 1));
            },
            .swallow => engulf: {
                const struck = base.toward(.gaping, gathered).toward(.engulfing, ease(t, move.commit(), 1));
                if (p.caught) break :engulf p.holding().toward(base, ease(p.recovery, clear_at, let_go));
                var shut = struck;
                shut.gape *= 1 - ease(p.recovery, 0, 0.07);
                shut.bow *= 1 - ease(p.recovery, 0, 0.12);
                const clack = calc.window(p.recovery, 0.07, 0.19, 0.21, 0.40);
                shut.head = shut.head.add(v(0, 0.17, -0.17).scale(clack));
                shut.look += 0.20 * clack;
                shut.turn -= 0.37 * calc.window(p.recovery, 0.18, 0.37, 0.41, 0.70);
                shut.sag += 0.42 * calc.window(p.recovery, 0.13, 0.31, 0.33, 0.54);
                const balance = calc.window(p.recovery, 0, 0.15, 0.20, 0.55);
                shut.open += (1 - shut.open) * 0.54 * balance;
                shut.beat += 0.84 * balance;
                shut.ruff += 0.62 * calc.window(p.recovery, 0.13, 0.30, 0.36, 0.61);
                break :engulf shut.toward(base, ease(p.recovery, 0.30, let_go));
            },
        };
    }

    fn holding(p: Pose) Stance {
        var s = Stance.gulping(p.recovery);
        const victim = p.victim orelse return s;
        const grip = swallowed(p.recovery);
        const offset = v(victim.x, 0, victim.z - grip.distance.? / scale);
        const tracking = grip.hold * calc.ramp(grip.size, gone, 1);
        s.head = s.head.add(offset.scale(tracking * 0.4 / @max(0.4, offset.length())));
        return s;
    }

    fn stance(p: Pose) Stance {
        var s = p.acted(p.flown(p.resting()));
        s = s.toward(.reeling, p.reel * (1 - p.death));
        s.head.x += 0.30 * p.sway;
        s.tilt += 0.45 * p.sway;
        s.roll += 0.12 * p.sway;
        const jolt = p.recoil * (1 - p.death);
        s.head = s.head.add(v(0, 0.02, -0.10).scale(jolt));
        s.look += 0.16 * jolt;
        s.gape += 0.14 * jolt;
        s = s.toward(.collapsed, p.death);
        const skull = s.skull();
        const jaw = skull.nested(s.jaw());
        var lowest = @min(skull.point(bill_tip).y, jaw.point(jaw_tip).y);
        for (lower) |ring| lowest = @min(lowest, jaw.point(v(0, ring.bottom(s.sag), ring.z)).y);
        s.head.y += @max(0, bill_clearance - lowest);
        return s;
    }

    pub fn frame(p: Pose) Frame {
        return model.frameOf(p.pos, p.face).scaled(scale);
    }

    fn feet(p: Pose, s: Stance) [2]Frame {
        var out: [2]Frame = undefined;
        for (&out, sides, 0..) |*foot, side, i| {
            const step = Step.at(p.stride / pi + calc.number(i));
            var at = v(side * lerp(0.21, 0.15, p.pace), sole, 0.05 + 0.07 * side * (1 - p.pace) + p.pace * step.travel * step_length / scale);
            var pitch = 0.75 * p.pace * step.droop;
            at.y += 0.17 * p.pace * step.lift;
            at = at.lerp(v(side * 0.18, 0.40, 0.12), s.tuck).lerp(v(side * 0.13, 0.66, -0.86), s.trail);
            pitch = lerp(lerp(pitch, 0.62, s.tuck), 2.35, s.trail);
            at = at.lerp(v(side * 0.52 + 0.08, sole, 0.20 + 0.34 * side), s.splay);
            at.y = @max(at.y, sole + toe_reach * @sin(pitch));
            foot.* = .turned(at, side * lerp(0.24, 0.10, p.pace) + 0.5 * side * s.splay, -pitch, 0);
        }
        return out;
    }

    const Rig = struct { stance: Stance, body: Frame, head: Frame, jaw: Frame, feet: [2]Frame };

    pub fn rig(p: Pose) Rig {
        const s = p.stance();
        const skull = s.skull();
        return .{
            .stance = s,
            .body = s.trunk(),
            .head = skull,
            .jaw = skull.nested(s.jaw()),
            .feet = p.feet(s),
        };
    }

    pub fn billLine(p: Pose) [2]V {
        const s = p.stance();
        const skull = p.frame().nested(s.skull());
        return .{ skull.point(v(0, 0, 0.1)), skull.point(bill_tip) };
    }

    fn nape(p: Pose) V {
        return p.frame().nested(p.stance().trunk()).point(neck_root);
    }

    pub fn edge(p: Pose) [2]V {
        const line = p.billLine();
        return .{ line[0].lerp(line[1], 0.58), line[1] };
    }

    pub fn bounds(p: Pose) paper.Bounds {
        return .{ .center = p.pos.add(v(0, 1.45, 0)).add(p.face.scale(0.4)), .radius = 2.8 };
    }
};

const Step = struct {
    travel: f32,
    lift: f32,
    droop: f32,

    fn at(steps: f32) Step {
        const u = @mod(steps, 2);
        if (u < 1) return .{ .travel = 0.5 - u, .lift = 0, .droop = 0 };
        const swing = u - 1;
        return .{ .travel = ease(swing, 0, 1) - 0.5, .lift = calc.arch(swing), .droop = calc.window(swing, 0, 0.3, 0.45, 0.9) };
    }
};

const still_share: f32 = 0.62;

fn headThrust(steps: f32) f32 {
    const u = @mod(steps, 1);
    const reach = still_share * step_length;
    const u_thrust = calc.ramp(u, still_share, 1);
    return reach * (if (u < still_share) 0.5 - u / still_share else ease(u_thrust, 0, 1) - 0.5);
}

const Gaze = struct {
    turn: f32 = 0,
    tilt: f32 = 0,
    dip: f32 = 0,
    clap: f32 = 0,

    const Look = struct { until: f32, turn: f32, tilt: f32, dip: f32 = 0 };
    const looks = [_]Look{
        .{ .until = 2.3, .turn = 0, .tilt = 0 },
        .{ .until = 3.7, .turn = 0.72, .tilt = 0.10 },
        .{ .until = 4.6, .turn = 0.55, .tilt = 0.58, .dip = 0.18 },
        .{ .until = 7.4, .turn = 0, .tilt = 0 },
        .{ .until = 9.1, .turn = -0.84, .tilt = -0.16 },
        .{ .until = 10.4, .turn = -0.30, .tilt = -0.52, .dip = -0.22 },
    };
    const jerk: f32 = 0.13;
    const cycle = looks[looks.len - 1].until;

    fn at(clock: f32) Gaze {
        const t = @mod(clock, cycle);
        var out = Gaze{};
        for (looks, 0..) |look, i| {
            if (t >= look.until) continue;
            const from = looks[(i + looks.len - 1) % looks.len];
            const start = if (i == 0) 0 else from.until;
            const u = ease(t, start, start + jerk);
            out = .{ .turn = lerp(from.turn, look.turn, u), .tilt = lerp(from.tilt, look.tilt, u), .dip = lerp(from.dip, look.dip, u) };
            break;
        }
        const clapping = calc.window(t, 5.7, 5.76, 6.5, 6.56);
        out.clap = clapping * 0.17 * (0.5 - 0.5 * @cos(46 * (t - 5.7)));
        return out;
    }
};

pub const sole: f32 = 0.075;
const toe_reach: f32 = 0.47;
const hinge = v(0, -0.045, 0.06);
pub const gullet = v(0, -0.16, 0.34);
const bill_clearance: f32 = 0.06;
const jaw_tip = v(0, -0.004, bill_length - 0.09);
const bill_tip = v(0, -0.105, bill_length + 0.02);

const joint = Slice.round;

fn spike(p: Figure, root: V, tip: V, width: f32, depth: f32, color: u24) void {
    _ = model.spike(p, root, tip, width, depth, color);
}

fn feather(p: Figure, root: V, tip: V, across: V, width: f32, color: u24, salt: usize) void {
    const along = tip.subtract(root);
    const side = across.scale(width);
    const drop = across.crossProduct(along).normalize().scale(-0.22 * width);
    const left = root.add(along.scale(0.62)).subtract(side).add(drop);
    const right = root.add(along.scale(0.70)).add(side).add(drop);
    p.tri(root, left, tip, tint(color, p.map.worn(salt, 0.30)));
    p.tri(root, tip, right, tint(color, 0.86 * p.map.worn(salt + 5, 0.30)));
}

const Station = struct {
    z: f32,
    w: f32,
    top: f32,
    edge: f32,

    fn bottom(s: Station, sag: f32) f32 {
        return s.edge - s.top * (1 + 1.55 * sag);
    }
};
const upper = [_]Station{
    .{ .z = 0.10, .w = 0.142, .top = 0.135, .edge = -0.035 },
    .{ .z = 0.32, .w = 0.128, .top = 0.112, .edge = -0.028 },
    .{ .z = 0.58, .w = 0.116, .top = 0.088, .edge = -0.040 },
    .{ .z = 0.82, .w = 0.112, .top = 0.076, .edge = -0.034 },
    .{ .z = 1.00, .w = 0.082, .top = 0.050, .edge = -0.052 },
};
const lower = [_]Station{
    .{ .z = 0.02, .w = 0.128, .top = 0.10, .edge = -0.055 },
    .{ .z = 0.24, .w = 0.120, .top = 0.15, .edge = -0.052 },
    .{ .z = 0.50, .w = 0.110, .top = 0.14, .edge = -0.046 },
    .{ .z = 0.74, .w = 0.102, .top = 0.07, .edge = -0.040 },
    .{ .z = 0.92, .w = 0.066, .top = 0.012, .edge = -0.030 },
};

fn upperBill(head: Figure) void {
    const horny = head.painted(.scavenger_bill);
    const raw = head.painted(.scavenger_pouch);
    var last: [5]V = undefined;
    for (upper, 0..) |s, i| {
        const cheek = lerp(s.edge, s.top, 0.62);
        const ring = [5]V{ v(s.w, s.edge, s.z), v(0.80 * s.w, cheek, s.z), v(0, s.top, s.z), v(-0.80 * s.w, cheek, s.z), v(-s.w, s.edge, s.z) };
        if (i > 0) {
            const shades = [_]f32{ 0.84, 1.10, 1.03, 0.80 };
            const worn = lerp(1.0, 0.72, calc.number(i) / calc.number(upper.len));
            for (shades, 0..) |shade, k| horny.quad(last[k], last[k + 1], ring[k + 1], ring[k], tint(bill, shade * worn * head.map.worn(i * 7 + k, 0.24)));
            raw.quad(last[4], last[0], ring[0], ring[4], maw);
        }
        last = ring;
    }
    horny.fan(bill_tip, &last, tint(bill, 0.55));
    for (sides) |s| {
        for (upper_fangs, 0..) |tooth, i| {
            const root = v(s * tooth.x, tooth.y, tooth.z + 0.018 * s);
            const long = tooth.long * head.map.worn(i + if (s > 0) @as(usize, 11) else 3, 0.5);
            spike(head.painted(.scavenger_fangs), root, root.add(v(0.012 * s, -long, 0.022)), 0.026, 0.024, tint(fang, head.map.worn(i, 0.28)));
        }
    }
}

const Fang = struct { x: f32, y: f32, z: f32, long: f32 };
const upper_fangs = [_]Fang{
    .{ .x = 0.108, .y = -0.016, .z = 0.35, .long = 0.080 },
    .{ .x = 0.101, .y = -0.024, .z = 0.53, .long = 0.120 },
    .{ .x = 0.098, .y = -0.024, .z = 0.75, .long = 0.088 },
    .{ .x = 0.076, .y = -0.034, .z = 0.93, .long = 0.110 },
};
const lower_fangs = [_]Fang{
    .{ .x = 0.100, .y = -0.012, .z = 0.38, .long = 0.072 },
    .{ .x = 0.092, .y = -0.012, .z = 0.58, .long = 0.100 },
    .{ .x = 0.073, .y = -0.010, .z = 0.78, .long = 0.085 },
};

fn jawBow(s: Stance, z: f32) f32 {
    return 1 + 0.95 * s.bow * calc.arch(0.12 + 0.76 * z / lower[lower.len - 1].z);
}

fn lowerBill(jaw: Figure, s: Stance) [7]V {
    const horny = jaw.painted(.scavenger_bill);
    const raw = jaw.painted(.scavenger_pouch);
    var first: [7]V = undefined;
    var last: [7]V = undefined;
    for (lower, 0..) |at, i| {
        const w = at.w * jawBow(s, at.z);
        const deep = at.bottom(s.sag);
        const fold = lerp(at.edge, deep, 0.74);
        const ring = [7]V{
            v(-w, 0, at.z),   v(-0.93 * w, at.edge, at.z), v(-0.67 * w, fold, at.z),
            v(0, deep, at.z), v(0.67 * w, fold, at.z),     v(0.93 * w, at.edge, at.z),
            v(w, 0, at.z),
        };
        if (i == 0) first = ring else {
            const salt = 60 + 9 * i;
            horny.quad(last[0], last[1], ring[1], ring[0], tint(bill, 0.76 * jaw.map.worn(salt, 0.24)));
            horny.quad(last[5], last[6], ring[6], ring[5], tint(bill, 0.72 * jaw.map.worn(salt + 1, 0.24)));
            for (1..5) |k| raw.quad(last[k], last[k + 1], ring[k + 1], ring[k], tint(pouch, jaw.map.worn(salt + k + 1, 0.14)));
            raw.quad(last[6], last[0], ring[0], ring[6], tint(maw, 1.18));
        }
        last = ring;
    }
    horny.fan(jaw_tip, &last, tint(bill, 0.50));
    for (sides) |side| for (lower_fangs, 0..) |tooth, i| {
        const w = tooth.x * jawBow(s, tooth.z);
        const root = v(side * w, tooth.y, tooth.z - 0.016 * side);
        const long = tooth.long * jaw.map.worn(i + if (side > 0) @as(usize, 21) else 34, 0.5);
        spike(jaw.painted(.scavenger_fangs), root, root.add(v(0.010 * side, long, 0.018)), 0.025, 0.023, tint(fang, jaw.map.worn(40 + i, 0.28)));
    };
    return first;
}

fn eye(head: Figure, s: f32) void {
    const raw = head.painted(.scavenger_pouch);
    const at = v(0.144 * s, 0.043, 0.045);
    const out = v(0.90 * s, 0.38, 0.31).normalize();
    const axes = paper.basis(out, up, null);
    const count = 7;
    var rim: [count]V = undefined;
    var skirt: [count]V = undefined;
    var well: [count]V = undefined;
    for (&rim, &skirt, &well, 0..) |*lip, *hem, *deep, i| {
        const angle = calc.number(i) * std.math.tau / count;
        const ray = axes.x.scale(@cos(angle)).add(axes.y.scale(0.9 * @sin(angle)));
        lip.* = at.add(ray.scale(0.099)).add(out.scale(0.042));
        hem.* = at.add(ray.scale(0.142)).subtract(out.scale(0.052));
        deep.* = at.add(ray.scale(0.073)).add(out.scale(0.012));
    }
    for (0..count) |i| {
        const k = (i + 1) % count;
        const shade = head.map.worn(i + 91, 0.34);
        raw.quad(skirt[i], skirt[k], rim[k], rim[i], tint(pouch, 1.12 * shade));
        raw.quad(rim[i], rim[k], well[k], well[i], tint(pouch, 0.44 * shade));
    }
    head.painted(.scavenger_eyes).fan(at.add(out.scale(0.026)), &well, iris);
}

fn cranium(head: Figure, s: Stance) void {
    const downy = head.painted(.scavenger_down);
    model.loft(downy, &.{
        .{ .at = v(0, 0.010, -0.207), .w = 0.025, .h = 0.025 },
        .{ .at = v(0, 0.010, -0.177), .w = 0.106, .h = 0.116 },
        .{ .at = v(0, 0.012, -0.105), .w = 0.150, .h = 0.160 },
        .{ .at = v(0, 0.010, 0.030), .w = 0.166, .h = 0.176, .shade = 1.06 },
        .{ .at = v(0, 0.014, 0.150), .w = 0.136, .h = 0.140, .shade = 0.94 },
    }, up, 7, down, 12, 0.10);
    for (sides) |side| eye(head, side);
    for ([_]f32{ -1, 0, 1 }) |side| {
        const middle = 1 - @abs(side);
        const root = v(0.045 * side, 0.092, -0.010);
        const tip = v(0.115 * side, 0.19 + 0.034 * middle + 0.125 * s.ruff, -0.265 - 0.07 * middle + 0.09 * s.ruff);
        spike(downy, root, tip, 0.094, 0.089, tint(down, 0.91 + 0.12 * middle));
    }
}

const neck_root = v(0, 0.03, 0.47);
const neck_nodes = 6;
const neck_radii = [neck_nodes]f32{ 0.240, 0.212, 0.183, 0.168, 0.155, 0.125 };

fn neckLine(rig: Pose.Rig) [neck_nodes]V {
    const root = rig.body.point(neck_root);
    const top = rig.head.point(v(0, -0.01, -0.065));
    const span = root.distance(top);
    const up_of = rig.head.y.normalize();
    const ahead_of = rig.head.z.normalize();
    const away = root.subtract(top).scale(0.55 / @max(0.001, span)).add(up_of.scale(-0.42)).add(ahead_of.scale(-0.20)).normalize();
    const a = root.add(rig.body.z.scale(0.40 * span));
    const b = top.add(away.scale(0.44 * span));
    var out: [neck_nodes]V = undefined;
    for (&out, 0..) |*at, i| {
        const t = calc.number(i) / (neck_nodes - 1);
        const ab = a.lerp(b, t);
        at.* = root.lerp(a, t).lerp(ab, t).lerp(ab.lerp(b.lerp(top, t), t), t);
    }
    return out;
}

fn neck(base: Figure, pose: Pose, rig: Pose.Rig, jaw_ring: [7]V) void {
    const line = neckLine(rig);
    var slices: [neck_nodes]Slice = undefined;
    for (&slices, line, neck_radii, 0..) |*slice, at, radius, i| {
        slice.* = joint(at, radius);
        if (!pose.caught) continue;
        for (gulps) |beat| {
            const sunk = calc.ramp(pose.recovery, beat, beat + 0.16);
            const near = 1 - @min(1, @abs(calc.number(neck_nodes - 1 - i) - sunk * neck_nodes) / 1.4);
            const swell = 1 + 0.42 * near * calc.window(sunk, 0, 0.1, 0.85, 1);
            slice.w *= swell;
            slice.h *= swell;
        }
    }
    const downy = base.painted(.scavenger_down);
    model.limb(downy, &slices, rig.body.y, 7, down, 31, 0.10);
    const throat = base.painted(.scavenger_pouch);
    const ahead = rig.head.z.subtract(rig.head.y).normalize();
    const low = line[3].add(ahead.scale(0.165));
    const jowls = [2]V{ line[4].add(rig.head.x.scale(-0.10)), line[4].add(rig.head.x.scale(0.10)) };
    var last = jowls[0];
    for (jaw_ring[1..6]) |point| {
        const chin = rig.jaw.point(point);
        throat.tri(last, low, chin, tint(pouch, 0.86));
        last = chin;
    }
    throat.tri(last, low, jowls[1], tint(pouch, 0.86));
}

const body_slices = [_]Slice{
    .{ .at = v(0, 0.035, -0.66), .w = 0.130, .h = 0.075 },
    .{ .at = v(0, 0.000, -0.47), .w = 0.275, .h = 0.215 },
    .{ .at = v(0, -0.035, -0.17), .w = 0.400, .h = 0.365 },
    .{ .at = v(0, -0.040, 0.13), .w = 0.415, .h = 0.400 },
    .{ .at = v(0, -0.010, 0.36), .w = 0.330, .h = 0.330 },
    .{ .at = v(0, 0.025, 0.53), .w = 0.215, .h = 0.225 },
};

fn torso(body: Figure, s: Stance) void {
    model.loft(body.painted(.scavenger_down), &body_slices, up, 8, down, 43, 0.05);
    const vanes = body.painted(.scavenger_wings);
    for (0..5) |i| {
        const across = calc.number(i) - 2;
        const root = v(0.045 * across, 0.060 - 0.012 * across * across, -0.51);
        const spread = 1 + 0.7 * s.trail;
        const tip = root.add(v(0.060 * across * spread, -0.09 - 0.018 * across * across, -0.50 + 0.045 * across * across));
        feather(vanes, root, tip, v(1, 0, 0), 0.094, tint(plume, 0.94), 110 + i);
    }
}

const Wing = struct {
    leading: V,
    ridge: V,
    cover: V,
    trailing: V,
    underside: V,

    fn section(s: Stance, side: f32, u: f32) Wing {
        const round = calc.arch(u);
        const outer = ease(u, 0.52, 1);
        const folded = v(0.20 + 0.16 * round, 0.28 - 0.53 * u, 0.12 + 0.20 * round);
        const spread = v(0.22 + 1.28 * u, 0.18 + 0.09 * round, 0.26 - 0.14 * @sin(pi * u) - 0.04 * outer);
        const leading = folded.lerp(spread, s.open);
        const tail = v(0.26 + 0.14 * round, 0.17 - 0.40 * u, -0.42 - 0.26 * round);
        const fan = v(0.24 + 1.20 * u + 0.44 * outer, 0.12, -0.44 - 0.13 * round + 0.48 * outer);
        const trailing = tail.lerp(fan, s.open);
        const normal = v(1 - s.open, s.open, 0).normalize();
        const thickness = lerp(0.06 + 0.08 * round, 0.12 - 0.09 * u, s.open);
        const lift = s.open * (1.05 * s.beat - 0.18 + outer * (0.31 * s.beat - 0.15));
        var wing = Wing{
            .leading = leading,
            .ridge = leading.lerp(trailing, 0.25).add(normal.scale(thickness)),
            .cover = leading.lerp(trailing, 0.58 - 0.22 * outer).add(normal.scale(thickness * 0.74)),
            .trailing = trailing,
            .underside = leading.lerp(trailing, 0.38).subtract(normal.scale(thickness * 0.65)),
        };
        inline for (std.meta.fields(Wing)) |field| {
            const at = &@field(wing, field.name);
            const arm = at.subtract(v(0.22, 0.18, 0));
            at.x = side * (0.22 + arm.x * @cos(lift) - arm.y * @sin(lift));
            at.y = 0.18 + arm.x * @sin(lift) + arm.y * @cos(lift);
        }
        return wing;
    }

    fn cap(w: Wing, p: Figure) void {
        p.tri(w.leading, w.ridge, w.underside, tint(down, 0.88));
        p.tri(w.ridge, w.cover, w.underside, tint(down, 0.75));
        p.painted(.scavenger_wings).tri(w.cover, w.trailing, w.underside, plume);
    }
};

fn pinion(body: Figure, s: Stance, side: f32) void {
    const downy = body.painted(.scavenger_down);
    const vanes = body.painted(.scavenger_wings);
    const count = 7;
    var a = Wing.section(s, side, 0);
    a.cap(downy);
    for (1..count + 1) |i| {
        const u = calc.number(i) / count;
        const b = Wing.section(s, side, u);
        const shade = body.map.worn(130 + i, 0.16);
        downy.quad(a.leading, b.leading, b.ridge, a.ridge, tint(down, shade));
        downy.quad(a.ridge, b.ridge, b.cover, a.cover, tint(down, 0.80 * shade));
        downy.quad(a.underside, b.underside, b.leading, a.leading, tint(down, 0.70 * shade));
        const edge = a.trailing.lerp(b.trailing, 0.58);
        const tip = edge.add(edge.subtract(a.cover.lerp(b.cover, 0.58)).normalize().scale(0.08 + 0.06 * s.open));
        const color = tint(plume, (1.14 - 0.30 * u) * shade);
        vanes.tri(a.cover, b.cover, tip, color);
        vanes.tri(a.cover, tip, a.trailing, tint(color, 0.88));
        vanes.tri(b.cover, b.trailing, tip, tint(color, 1.08));
        vanes.tri(a.underside, a.trailing, tip, color);
        vanes.tri(a.underside, tip, b.underside, color);
        vanes.tri(b.underside, tip, b.trailing, color);
        a = b;
    }
    a.cap(downy);
}

const thigh_length: f32 = 0.40;
const shank_length: f32 = 0.50;

fn leg(base: Figure, body: Frame, foot: Frame, side: f32) void {
    const hip = body.point(v(side * 0.190, -0.245, -0.055));
    const bent = paper.twoBone(hip, foot.origin, thigh_length, shank_length, v(0.12 * side, 0, -1));
    const knee = bent.middle;
    const ankle = bent.end;
    const downy = base.painted(.scavenger_down);
    const horny = base.painted(.scavenger_legs);
    model.limb(downy, &.{ joint(hip.add(v(0, 0.06, 0)), 0.165), joint(hip.lerp(knee, 0.48), 0.128), joint(hip.lerp(knee, 0.93), 0.062) }, front, 6, tint(down, 0.86), 88, 0.12);
    const forearm = ankle.subtract(knee);
    model.limb(horny, &.{
        joint(knee.subtract(forearm.scale(0.10)), 0.036),
        joint(knee, 0.066),
        joint(knee.add(forearm.scale(0.16)), 0.040),
        joint(knee.add(forearm.scale(0.86)), 0.034),
        joint(ankle, 0.054),
    }, front, 5, shank, 95, 0.12);
    const web = model.framed(horny, foot.at(ankle));
    const tips = [_]V{ v(-0.200, -0.066, 0.270), v(0.010 * side, -0.066, 0.400), v(0.200, -0.066, 0.270) };
    const hub = v(0, 0.012, -0.02);
    for (tips, 0..) |tip, i| {
        spike(web, hub, tip, 0.048, 0.038, tint(shank, 0.92 + 0.12 * calc.number(i % 2)));
        spike(web, tip.scale(0.90), tip.add(v(tip.x * 0.22, -0.006, 0.062)), 0.026, 0.024, talon);
        if (i == 0) continue;
        const a = tips[i - 1];
        const notch = a.lerp(tip, 0.5).scale(0.80).add(v(0, -0.012, 0));
        web.tri(hub, a, notch, tint(shank, 0.72));
        web.tri(hub, notch, tip, tint(shank, 0.64));
    }
    spike(web, hub, v(0, -0.066, -0.165), 0.040, 0.034, tint(shank, 0.80));
}

const Dressing = struct {
    pose: Pose,
    flash: bool,

    fn on(d: Dressing, mesh: *paper.Mesh, rest: bool) void {
        const pose = if (rest) Pose{ .pos = calc.zero, .face = front, .fitting = d.pose.fitting } else d.pose;
        const base = Figure{ .map = .{ .frame = pose.frame(), .facet_contrast = 0.9 }, .mesh = mesh, .flash = d.flash, .fitting = pose.fitting };
        const rig = pose.rig();
        const body = model.framed(base, rig.body);
        const head = model.framed(base, rig.head);
        torso(body, rig.stance);
        for (sides, rig.feet) |side, foot| {
            pinion(body, rig.stance, side);
            leg(base, rig.body, foot, side);
        }
        cranium(head, rig.stance);
        upperBill(head);
        neck(base, pose, rig, lowerBill(model.framed(base, rig.jaw), rig.stance));
    }
};

pub fn dress(pose: Pose, flash: bool, mesh: *paper.Mesh) void {
    mesh.dress(.{ .shape = .quayside_scavenger, .flash = flash, .fitting = pose.fitting }, Dressing{ .pose = pose, .flash = flash }, Dressing.on);
}
