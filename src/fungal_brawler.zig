const std = @import("std");
const rl = @import("raylib");
const ai = @import("foe_ai.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const foes = @import("foe.zig");
const fx = @import("fx.zig");
const generation = @import("generation.zig");
const model = @import("creature_figure.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");
const tick = @import("sim_time.zig").tick;

const Foe = foes.Foe;
const V = rl.Vector3;
const v = V.init;
const Figure = model.Figure;
const Frame = paper.Frame;
const lerp = std.math.lerp;
const tau = std.math.tau;
const number = calc.number;
const tone = paper.tintHex;
const up = v(0, 1, 0);

pub const Recipe = generation.FungalBrawler;
pub const Head = generation.FungalBrawler.Head;
pub const Build = struct {
    seed: u64 = 0,
    style: ?generation.Style = null,
    recipe: Recipe = .{},

    pub fn frame(b: Build) Physique {
        return physique(b.recipe.head);
    }
};

pub const Physique = struct {
    // World units per model unit. The body below is measured in model units.
    scale: f32,
    arm: f32,
    speed: f32,

    pub fn marks(p: Physique) paper.Marks {
        return (paper.Marks{ .bar = 2.95, .lock = 1.3 }).scaled(p.scale);
    }

    pub fn girth(p: Physique) f32 {
        return 0.52 * p.scale;
    }

    pub fn berth(p: Physique) f32 {
        return 0.7 * p.scale;
    }

    pub fn armReach(p: Physique) f32 {
        return 1.75 * p.scale;
    }

    pub fn cadence(p: Physique) f32 {
        return tau * p.speed / (cycle * p.scale);
    }

    fn fist(p: Physique) f32 {
        return fist_size * p.arm * p.scale;
    }
};

pub fn physique(head: Head) Physique {
    return switch (head) {
        .oyster => .{ .scale = 1.14, .arm = 1.42, .speed = 1.25 },
        .chanterelle => .{ .scale = 0.78, .arm = 0.78, .speed = 2.1 },
    };
}

pub const largest: f32 = size: {
    var most: f32 = 0;
    for (std.enums.values(Head)) |head| most = @max(most, physique(head).scale);
    break :size most;
};
pub const rise_time: f32 = 1.7;
pub const rise_lag: f32 = 0.3;
pub const corpse_hold: f32 = 2.4;
pub const swipe_tint = @import("fungal_warden.zig").swipe_tint;
const settle_time: f32 = 1.1;
const sides = [_]f32{ -1, 1 };
const cycle: f32 = 1.15;
const stance: f32 = 0.6;
const step_height: f32 = 0.17;
const hip_height: f32 = 0.68;
const hip_gap: f32 = 0.21;
const foot_gap: f32 = 0.27;
const ankle: f32 = 0.14;
const thigh: f32 = 0.34;
const shin: f32 = 0.31;
const neck: f32 = 1.05;
const shoulder = v(0.36, 0.74, 0.12);
const upper: f32 = 0.45;
const lower: f32 = 0.42;
const fist_size: f32 = 0.19;
const tall: f32 = 2.75;

pub const Move = enum {
    hook,
    cross,
    second_hook,
    second_cross,
    haymaker,
    pound,

    pub fn commit(m: Move) f32 {
        return switch (m) {
            .hook, .cross, .second_hook, .second_cross => 0.64,
            .haymaker, .pound => 0.80,
        };
    }

    pub fn next(m: Move) ?Move {
        return switch (m) {
            .hook => .cross,
            .cross => .second_hook,
            .second_hook => .second_cross,
            .second_cross, .haymaker, .pound => null,
        };
    }

    pub fn heavy(m: Move) bool {
        return switch (m) {
            .haymaker, .pound => true,
            .hook, .cross, .second_hook, .second_cross => false,
        };
    }

    // The arm that swings, or null for both.
    fn side(m: Move) ?usize {
        return switch (m) {
            .hook, .second_hook, .haymaker => 1,
            .cross, .second_cross => 0,
            .pound => null,
        };
    }
};

pub const Pound = struct {
    pub const out: f32 = 1.05;
    pub const reach: f32 = 0.95;
};

pub fn followUp(f: *Foe) bool {
    if (f.timer > 0) return false;
    f.windUpMove(Move, f.currentMove(Move).next() orelse return false);
    return true;
}

pub fn advance(f: *Foe, prey: ai.Prey, area: *arena.Arena, effects: *fx.Effects) ai.Strike {
    const move = f.currentMove(Move);
    const attack = f.attack();
    const body_frame = f.brawler_build.frame();
    const scale = body_frame.scale;
    const before = f.attackProgress();
    const old = Pose.of(f, 0).fists();
    f.timer -= tick;
    const t = f.attackProgress();
    if (before < move.commit()) f.turnTo(prey.pos, if (move.heavy()) 2.6 else 4.2);
    const drive = calc.ease(t, 0.35, 0.95) - calc.ease(before, 0.35, 0.95);
    const room = @max(0, calc.distXZ(f.pos, prey.pos) - body_frame.girth() - prey.radius);
    f.pos = area.moveAlong(f.pos, f.face, @min(room, 0.55 * scale * drive));
    if (move == .pound) {
        if (f.timer > 0) return .{};
        const at = area.walkingPoint(calc.offsetXZ(f.pos, f.face, Pound.out * scale));
        if (!fx.splashAt(effects, at, area, 12, scale)) effects.burstScaled(.landing_dust, at, calc.zero, 10, scale, scale);
        const caught = prey.vulnerable and combat.radialReach(at, prey.pos, Pound.reach * scale + prey.radius, area);
        return .{
            .tremor = .{ .at = at, .strength = 0.45 },
            .hit = if (caught) f.hitOf(attack, calc.faceToward(f.pos, prey.pos, f.face)) else null,
        };
    }
    if (f.landed or t < move.commit() or !prey.vulnerable) return .{};
    if (!combat.torsoStrike(f.pos, f.face, prey.pos, attack.reach, attack.zone.arc, area)) return .{};
    const arm = move.side().?;
    const now = Pose.of(f, 0).fists()[arm];
    if (!prey.touchedBy(old[arm], now, body_frame.fist())) return .{};
    f.landed = true;
    return .{ .hit = f.hitOf(attack, calc.faceToward(f.pos, prey.pos, f.face)) };
}

const breaks_at = 0.08;
const steps_out_at = 0.86;

pub fn shedRising(f: *const Foe, before: f32, after: f32, effects: *fx.Effects) void {
    const scale = f.brawler_build.frame().scale;
    if (before < breaks_at and after >= breaks_at) effects.burstScaled(.landing_dust, f.pos, calc.zero, 12, scale, scale);
    for ([_]f32{ 0.2, 0.36, 0.52 }, 0..) |at, i| {
        if (before < at and after >= at) effects.burst(.mud, f.pos, calc.heading(2.1 * number(i), 0), 7, 1.1);
    }
    if (before < steps_out_at and after >= steps_out_at) effects.burst(.spore, f.pos.add(up.scale(1.8 * scale)), calc.zero, 9, 0.8);
}

const Shape = struct {
    wide: f32,
    cap: f32,
    frill: f32,
    arm: f32,
    leg: f32,

    fn of(r: Recipe) Shape {
        return .{
            .wide = generation.sized(r.build, 0.84, 1.16),
            .cap = generation.sized(r.cap, 0.80, 1.18),
            .frill = generation.sized(r.frill, 0.35, 1.9),
            .arm = physique(r.head).arm * generation.sized(r.arms, 0.84, 1.24),
            .leg = generation.sized(r.legs, 0.84, 1.22),
        };
    }
};

const Rig = struct {
    drop: f32 = 0,
    lean: f32 = 0.12,
    roll: f32 = 0,
    twist: f32 = 0,
    nod: f32 = 0,
    // Measured from the ground under him, not from his bent back.
    hands: [2]V,
    back: f32 = 0,
    wilt: f32 = 0,

    fn hang(clock: f32) Rig {
        const breath = @sin(1.7 * clock);
        var r = Rig{ .hands = undefined, .drop = 0.02 + 0.015 * breath, .roll = 0.03 * @sin(0.8 * clock), .nod = 0.05 * @sin(1.1 * clock + 0.7) };
        for (&r.hands, sides) |*hand, s| hand.* = v(0.54 * s, 0.78 + 0.02 * breath, 0.42 + 0.03 * @sin(0.8 * clock + s));
        return r;
    }

    fn guard(clock: f32) Rig {
        var r = Rig{ .hands = undefined, .lean = 0.20, .drop = 0.05 };
        for (&r.hands, sides) |*hand, s| hand.* = v(0.36 * s, 1.16 + 0.05 * @sin(5 * clock + 1.6 * s), 0.72 + 0.05 * s);
        return r;
    }

    fn mix(a: Rig, b: Rig, t: f32) Rig {
        var out = a;
        inline for (std.meta.fields(Rig)) |field| {
            if (field.type == f32) @field(out, field.name) = lerp(@field(a, field.name), @field(b, field.name), t);
        }
        for (&out.hands, a.hands, b.hands) |*hand, from, to| hand.* = from.lerp(to, t);
        return out;
    }

    fn swing(r: *Rig, side: usize, move: Move, t: f32) void {
        const s = sides[side];
        const wide = move.heavy();
        const draw = calc.ease(t, 0, 0.5);
        const u = calc.ramp(t, move.commit(), 1);
        const yaw = lerp(lerp(0.5, @as(f32, if (wide) 2.45 else 2.0), draw), -0.80, calc.ease(u, 0, 1));
        const reach = lerp(0.72, 0.86, calc.ease(u, 0, 0.4));
        const hand = v(s * (0.30 + reach * @sin(yaw)), lerp(1.24, 1.0, u), 0.15 + reach * @cos(yaw));
        r.hands[side] = r.hands[side].lerp(hand, draw);
        const wound = lerp(@as(f32, if (wide) 0.95 else 0.55) * draw, @as(f32, if (wide) -0.85 else -0.62), calc.ease(u, 0, 1));
        r.twist = s * wound;
        r.roll = @as(f32, if (wide) -0.20 else -0.10) * s * draw * (1 - u);
        r.lean = lerp(lerp(r.lean, @as(f32, if (wide) -0.08 else 0.08), draw), @as(f32, if (wide) 0.50 else 0.34), u);
        if (wide) r.drop = lerp(r.drop, 0.14, draw);
    }

    fn hammer(r: *Rig, t: f32) void {
        const raise = calc.ease(t, 0, 0.6);
        const down = calc.plunge(t, Move.pound.commit());
        const shake = 0.02 * @sin(70 * t) * calc.window(t, 0.45, 0.6, 0.74, 0.8);
        for (&r.hands, sides) |*hand, s| {
            hand.* = hand.lerp(v(0.74 * s + shake, 1.92, 0.62), raise).lerp(v(0.24 * s, 0.18, 1.12), down);
        }
        r.lean = lerp(lerp(r.lean, -0.24, raise), 0.86, down);
        r.nod = lerp(-0.16 * raise, 0.12, down);
        r.drop = lerp(lerp(r.drop, 0, raise), 0.24, down);
    }

    fn attack(r: *Rig, move: Move, t: f32) void {
        if (move.side()) |side| r.swing(side, move, t) else r.hammer(t);
    }
};

pub const Pose = struct {
    pos: V,
    face: V,
    fitting: wardrobe.Fitting = .{},
    build: Build = .{},
    rig: Rig = Rig.hang(0),
    stride: f32 = 0,
    pace: f32 = 0,
    clock: f32 = 0,
    // How much of him has come out of the ground.
    risen: f32 = 1,
    fate: u32 = 0,
    held: bool = false,

    pub fn of(f: *const Foe, time: f32) Pose {
        var p = Pose{ .pos = f.pos, .face = f.face, .fitting = f.fitting, .build = f.brawler_build, .stride = f.stride, .pace = f.pace, .fate = f.fate, .risen = 1 - f.sink() };
        p.clock = f.lifeClock(time);
        const guard = Rig.guard(p.clock);
        p.rig = Rig.hang(p.clock).mix(guard, if (f.state == .returning) 0 else 1 - f.idleBlend());
        if (f.slain) |age| {
            p.pace = 0;
            p.rig = Rig.hang(p.clock).mix(knocked(f.fate), calc.plunge(calc.ramp(age, 0, 0.62), 0));
            p.rig.drop += 0.05 * calc.window(age, 0.62, 0.68, 0.70, 0.95);
            p.rig.wilt = calc.ease(age, 0.5, settle_time + 0.6);
            return p;
        }
        switch (f.state) {
            .windup => p.rig.attack(f.currentMove(Move), f.attackProgress()),
            .recover => {
                const move = f.currentMove(Move);
                var spent = p.rig;
                spent.attack(move, 1);
                p.rig = spent.mix(p.rig, calc.ease(f.recoverProgress(), if (move.heavy()) 0.42 else 0.25, 1));
            },
            .stagger => p.rig = Rig{ .lean = -0.20, .nod = -0.18, .drop = 0.06, .twist = 0.2, .hands = .{ v(-0.72, 0.95, 0.30), v(0.68, 1.08, 0.22) } },
            .stunned => {
                const sway = f.stunSway();
                p.rig = Rig{ .lean = 0.34, .nod = 0.30, .drop = 0.12, .roll = 0.16 * sway, .hands = .{ v(-0.44 + 0.1 * sway, 0.52, 0.52), v(0.44 + 0.1 * sway, 0.52, 0.52) } };
            },
            .idle, .chase, .returning, .crouch, .dash, .fallen => {},
        }
        const recoil = f.flashLevel();
        p.rig.lean -= 0.10 * recoil;
        p.rig.nod -= 0.12 * recoil;
        if (p.risen < 1) p.climb();
        return p;
    }

    fn knocked(fate: u32) Rig {
        const loose = 0.5 * (calc.scatter(fate % 512) - 0.5);
        return .{ .back = 1, .drop = hip_height - 0.40, .lean = -1.50, .roll = 0, .twist = 0, .nod = 0.04, .hands = .{ v(-0.95, 0.16, -0.95 + loose), v(0.92, 0.16, -1.15 - loose) } };
    }

    // He pushes himself up out of the ground on both fists.
    fn climb(p: *Pose) void {
        const below = p.depth();
        const press = calc.window(p.risen, 0.22, 0.42, 0.72, 0.92);
        const heave = @sin(26 * p.risen) * (1 - p.risen);
        p.rig.roll += 0.16 * heave;
        p.rig.lean += 0.22 * press;
        for (&p.rig.hands, sides) |*hand, s| hand.* = hand.lerp(v(0.72 * s, below + fist_size, 0.40), press);
    }

    fn depth(p: Pose) f32 {
        return tall * (1 - calc.ease(p.risen, 0.04, 0.90));
    }

    pub fn preview(p: *Pose, clock: f32) void {
        p.clock = clock;
        p.held = true;
        p.hold();
    }

    fn hold(p: *Pose) void {
        p.rig = Rig.hang(p.clock);
        const guard = Rig.guard(p.clock);
        switch (p.build.recipe.pose) {
            .rest => {},
            .guard => p.rig = guard,
            .hook => {
                p.rig = guard;
                p.rig.attack(if (p.build.recipe.head == .oyster) .haymaker else .hook, 0.80);
            },
            .pound => {
                p.rig = guard;
                p.rig.attack(.pound, 0.7);
            },
        }
    }

    pub fn wear(p: *Pose, looks: *const wardrobe.Looks) void {
        p.build.recipe = looks.generators.with(p.build.style).fungal_brawler;
        if (p.held) p.hold();
    }

    fn still(p: Pose) Pose {
        return .{ .pos = calc.zero, .face = v(0, 0, 1), .fitting = p.fitting, .build = p.build, .rig = Rig.hang(0) };
    }

    fn world(p: Pose) Frame {
        const scale = p.build.frame().scale;
        return model.frameOf(p.pos.subtract(up.scale(scale * p.depth())), p.face).scaled(scale);
    }

    fn phase(p: Pose, i: usize) f32 {
        return @mod(p.stride / tau + 0.5 * number(i), 1);
    }

    fn foot(p: Pose, i: usize) V {
        const at = p.phase(i);
        const swung = calc.ramp(at, stance, 1);
        const ahead = if (at < stance) 0.5 * stance - at else stance * (calc.ease(swung, 0, 1) - 0.5);
        const spread = v(foot_gap * sides[i], 0, 0.06 * sides[i]);
        return spread.add(v(0, step_height * calc.arch(swung), cycle * ahead).scale(p.pace));
    }

    // Over the planted foot.
    fn waddle(p: Pose) f32 {
        return p.pace * @cos(tau * (p.phase(0) - 0.5 * stance));
    }

    fn hips(p: Pose) V {
        const at = v(-0.06 * p.waddle(), hip_height - p.rig.drop, -0.42 * p.rig.back);
        var height = at.y;
        for (0..2) |i| {
            const sole = p.foot(i);
            const out = calc.lengthXZ(v(at.x + (hip_gap * sides[i]) - sole.x, 0, at.z - sole.z));
            const longest = 0.99 * (thigh + shin);
            height = @min(height, sole.y + ankle + @sqrt(@max(0.04, longest * longest - out * out)));
        }
        return v(at.x, height, at.z);
    }

    const Spine = struct {
        const joints = 9;
        const span: f32 = neck / @as(f32, joints - 1);
        frames: [joints]Frame,

        fn at(s: Spine, y: f32) Frame {
            const j: usize = @intFromFloat(std.math.clamp(y / span, 0, joints - 1));
            return s.frames[j].at(s.frames[j].point(v(0, y - span * number(j), 0)));
        }
    };

    fn spine(p: Pose) Spine {
        var out: Spine = undefined;
        const roll = p.rig.roll + 0.10 * p.waddle();
        var origin = p.hips();
        for (&out.frames, 0..) |*frame, j| {
            const share = lerp(0.35 + 0.65 * number(j) / (Spine.joints - 1), 1, p.rig.back);
            frame.* = .turned(origin, p.rig.twist * share, -p.rig.lean * share, roll * share);
            origin = frame.point(v(0, Spine.span, 0));
        }
        return out;
    }

    fn head(p: Pose) Frame {
        const roll = p.rig.roll + 0.10 * p.waddle();
        return .turned(p.spine().at(neck).origin, 0.6 * p.rig.twist, -p.rig.lean - p.rig.nod, 1.3 * roll);
    }

    const Arm = struct { root: V, elbow: V, fist: V };

    fn arm(p: Pose, i: usize) Arm {
        const s = sides[i];
        const shape = Shape.of(p.build.recipe);
        const root = p.spine().at(shoulder.y).point(v(s * shoulder.x * shape.wide, 0, shoulder.z));
        const swinging = 0.13 * p.pace * -@cos(p.stride + std.math.pi * number(i));
        const hand = p.rig.hands[i].add(v(0, 0, swinging));
        const bent = paper.twoBone(root, hand, upper, lower, v(0.9 * s, -0.5, -0.35));
        return .{ .root = root, .elbow = bent.middle, .fist = bent.end };
    }

    pub fn fists(p: Pose) [2]V {
        const outer = p.world();
        return .{ outer.point(p.arm(0).fist), outer.point(p.arm(1).fist) };
    }

    pub fn soles(p: Pose) [2]V {
        const outer = p.world();
        return .{ outer.point(p.foot(0)), outer.point(p.foot(1)) };
    }

    // The striking edge of each arm in the swing, for its trail.
    pub fn edges(p: Pose, move: Move) std.BoundedArray([2]V, 2) {
        var out = std.BoundedArray([2]V, 2){};
        const outer = p.world();
        for (0..2) |i| {
            if (move.side()) |side| if (side != i) continue;
            const a = p.arm(i);
            const along = a.fist.subtract(a.elbow).normalize();
            out.appendAssumeCapacity(.{ outer.point(a.fist.subtract(along.scale(0.16))), outer.point(a.fist.add(along.scale(fist_size * p.build.frame().arm))) });
        }
        return out;
    }

    pub fn bounds(p: Pose) paper.Bounds {
        const center = p.world().point(v(0, 1.25 - 0.6 * p.rig.back, -0.7 * p.rig.back));
        return .{ .center = center, .radius = 2.35 * p.build.frame().scale };
    }
};

const columns = 18;
const Ring = [columns]V;

fn columnAngle(i: usize) f32 {
    return (number(i) + 0.5) * tau / columns;
}

fn facesFront(i: usize) bool {
    return i < columns / 2;
}

// The body's top edge, dipping to a point in front where the gills gather.
fn collar(s: Shape, i: usize) V {
    const a = columnAngle(i);
    const front = @max(0, @sin(a));
    return v(0.37 * s.wide * @cos(a), -0.36 * front * front, 0.35 * s.wide * @sin(a) + 0.02 * front);
}

const Crown = struct {
    const rows = 4;
    shape: Shape,
    seed: usize,
    clock: f32,
    wilt: f32,

    fn ripple(c: Crown, a: f32) f32 {
        const start = tau * calc.scatter(c.seed + 3);
        return c.shape.frill * (0.060 * @sin(4 * a + start) + 0.055 * @sin(7 * a + 1.7 * start));
    }

    // A one-sided fan. Front and back columns share a rim, so it closes in a thin lip.
    fn oyster(c: Crown, i: usize, h: f32) V {
        const a = columnAngle(i);
        const side = if (facesFront(i)) 1 - a / (0.25 * tau) else 1 - (tau - a) / (0.25 * tau);
        const tilt = 0.52 + 0.5 * c.wilt;
        const out = v(0, @cos(tilt), @sin(tilt));
        const behind = v(0, @sin(tilt), -@cos(tilt));
        const spread = 1.36 * side;
        const reach = c.shape.cap * (1.10 - 0.10 * side * side) * (1 + c.ripple(spread)) * (1 - 0.22 * c.wilt);
        const flutter = 0.02 * @sin(2.1 * c.clock + 3 * spread) + 0.6 * c.ripple(spread + 0.6);
        const curl = 0.22 * side * side - flutter;
        const lip: f32 = if (facesFront(i)) -0.035 else 0.035;
        const rim = v(0, 0.04, 0.08).add(v(reach * @sin(spread), 0, 0)).add(out.scale(reach * @cos(spread))).subtract(behind.scale(curl - lip));
        const swell: f32 = if (facesFront(i)) 0.10 else 0.42 * (1 - 0.6 * c.wilt) * (1 - 0.55 * side * side);
        return collar(c.shape, i).lerp(rim, h).add(behind.scale(swell * calc.parabola(h)));
    }

    // A trumpet with a wavy rim, ridged all the way round.
    fn chanterelle(c: Crown, i: usize, h: f32) V {
        const a = columnAngle(i);
        const base = collar(c.shape, i);
        const reach = c.shape.cap * 0.92 * (1 + 1.3 * c.ripple(a)) * (1 - 0.18 * c.wilt);
        const height = (0.80 + 1.5 * c.ripple(a + 0.9) + 0.02 * @sin(2.1 * c.clock + 2 * a)) * (1 - 0.3 * c.wilt);
        const flare = calc.plunge(h, 0) * (0.35 + 0.65 * h);
        return v(lerp(base.x, reach * @cos(a), flare), lerp(base.y, height, h), lerp(base.z, 0.18 + reach * @sin(a), flare));
    }

    // Past the rim, down into the hollow of the trumpet.
    fn hollow(c: Crown, i: usize, h: f32) V {
        const rim = c.chanterelle(i, 1);
        const floor = v(0, 0.36, 0.10);
        const inner = rim.lerp(floor, h);
        return v(inner.x, lerp(rim.y, floor.y, calc.ease(h, -0.4, 1)) + 0.05 * calc.parabola(@min(1, 2 * h)), inner.z);
    }
};

fn ridged(fig: Figure, low: Ring, high: Ring, i: usize, depth: [2]f32, pale: u24, salt: usize) void {
    const k = (i + 1) % columns;
    const out = high[i].subtract(low[i]).crossProduct(low[k].subtract(low[i]));
    const across = high[i].subtract(low[i]).crossProduct(high[k].subtract(high[i]));
    const normal = out.add(across).normalize();
    const foot = low[i].lerp(low[k], 0.5).add(normal.scale(depth[0]));
    const top = high[i].lerp(high[k], 0.5).add(normal.scale(depth[1]));
    const grain = fig.map.worn(salt, 0.16);
    fig.quad(low[i], high[i], top, foot, tone(pale, 1.10 * grain));
    fig.quad(foot, top, high[k], low[k], tone(pale, 0.72 * grain));
}

fn wall(fig: Figure, low: Ring, high: Ring, i: usize, color: u24) void {
    const k = (i + 1) % columns;
    fig.quad(low[i], high[i], high[k], low[k], color);
}

const rot_tone: u24 = 0x4a4029;

fn fleshTone(p: Pose) u24 {
    return wardrobe.blendHex(wardrobe.Part.brawler_flesh.pigment(), rot_tone, 0.4 * p.rig.wilt);
}

fn crown(fig: Figure, p: Pose) void {
    const c = Crown{ .shape = Shape.of(p.build.recipe), .seed = fig.map.seed, .clock = p.clock, .wilt = p.rig.wilt };
    const trumpet = p.build.recipe.head == .chanterelle;
    const part: wardrobe.Part = if (trumpet) .brawler_chanterelle else .brawler_oyster;
    const hide = fig.painted(part);
    const skin = wardrobe.blendHex(part.pigment(), rot_tone, 0.5 * p.rig.wilt);
    const flesh = fig.painted(.brawler_flesh);
    const stem = fleshTone(p);
    const gills = fig.painted(if (trumpet) part else .brawler_gills);
    const pale = wardrobe.blendHex(if (trumpet) tone(part.pigment(), 1.12) else wardrobe.Part.brawler_gills.pigment(), rot_tone, 0.5 * p.rig.wilt);
    var below: Ring = undefined;
    for (&below, 0..) |*at, i| at.* = collar(c.shape, i);
    for (1..Crown.rows) |j| {
        const h = number(j) / (Crown.rows - 1);
        var ring: Ring = undefined;
        for (&ring, 0..) |*at, i| at.* = if (trumpet) c.chanterelle(i, h) else c.oyster(i, h);
        const past = number(j - 1) / (Crown.rows - 1);
        for (0..columns) |i| {
            if (trumpet or i + 1 < columns / 2) {
                ridged(gills, below, ring, i, .{ 0.06 * calc.ease(past, 0, 0.3), if (j + 1 == Crown.rows) 0.015 else 0.06 }, pale, 90 + 19 * j + i);
            } else if (j == 1) {
                wall(flesh, below, ring, i, tone(stem, 1.08 * fig.map.worn(40 + i / 2, 0.24)));
            } else {
                wall(hide, below, ring, i, tone(skin, lerp(0.80, 1.12, h) * fig.map.worn(40 + 19 * j + i, 0.26)));
            }
        }
        below = ring;
    }
    if (trumpet) {
        for ([_]f32{ 0.18, 0.62 }, 0..) |h, j| {
            var ring: Ring = undefined;
            for (&ring, 0..) |*at, i| at.* = c.hollow(i, h);
            for (0..columns) |i| wall(hide, below, ring, i, tone(skin, ([_]f32{ 1.22, 0.94 })[j] * fig.map.worn(160 + 19 * j + i, 0.22)));
            below = ring;
        }
        const floor = c.hollow(0, 1);
        for (0..columns) |i| hide.tri(floor, below[(i + 1) % columns], below[i], tone(skin, 0.66 * fig.map.worn(210 + i, 0.2)));
        return;
    }
    for (0..columns / 2 - 1) |i| {
        hide.quad(below[i], below[columns - 1 - i], below[columns - 2 - i], below[i + 1], tone(skin, 1.12 * fig.map.worn(230 + i, 0.2)));
    }
}

fn body(fig: Figure, p: Pose) void {
    const s = Shape.of(p.build.recipe);
    const skin = fig.painted(.brawler_flesh);
    const flesh = fleshTone(p);
    const bent = p.spine();
    const rows = [_]struct { y: f32, w: f32, d: f32, z: f32, shade: f32 }{
        .{ .y = -0.13, .w = 0.24, .d = 0.21, .z = 0, .shade = 0.72 },
        .{ .y = 0.02, .w = 0.37, .d = 0.33, .z = 0.01, .shade = 0.74 },
        .{ .y = 0.26, .w = 0.43, .d = 0.41, .z = 0.04, .shade = 0.88 },
        .{ .y = 0.52, .w = 0.42, .d = 0.39, .z = 0.02, .shade = 0.98 },
    };
    var below: Ring = undefined;
    for (rows, 0..) |row, j| {
        const frame = bent.at(row.y);
        var ring: Ring = undefined;
        for (&ring, 0..) |*at, i| {
            const a = columnAngle(i);
            const lump = s.wide * fig.map.worn(300 + 23 * j + i / 2, 0.12);
            at.* = frame.point(v(row.w * lump * @cos(a), 0, row.d * lump * @sin(a) + row.z));
        }
        if (j == 0) skin.fan(frame.origin, &ring, tone(flesh, 0.72)) else for (0..columns) |i| {
            wall(skin, below, ring, i, tone(flesh, row.shade * fig.map.worn(360 + 23 * j + i / 2, 0.24)));
        }
        below = ring;
    }
    const top = p.head();
    var ring: Ring = undefined;
    for (&ring, 0..) |*at, i| at.* = top.point(collar(s, i));
    for (0..columns) |i| wall(skin, below, ring, i, tone(flesh, 1.06 * fig.map.worn(460 + i / 2, 0.24)));
}

fn limb(fig: Figure, p: Pose, i: usize) void {
    const s = Shape.of(p.build.recipe).arm;
    const flesh = fleshTone(p);
    const a = p.arm(i);
    const along = a.fist.subtract(a.elbow).normalize();
    const bend = a.root.lerp(a.fist, 0.5).lerp(a.elbow, 0.86);
    const slices = [_]model.Slice{
        .{ .at = a.root.lerp(bend, -0.22), .w = 0.12 * s, .h = 0.13 * s, .shade = 0.9 },
        .{ .at = a.root.lerp(bend, 0.42), .w = 0.145 * s, .h = 0.15 * s, .shade = 1.0 },
        .{ .at = bend, .w = 0.13 * s, .h = 0.14 * s, .shade = 0.94 },
        .{ .at = bend.lerp(a.fist, 0.62), .w = 0.15 * s, .h = 0.15 * s, .shade = 1.04 },
        .{ .at = a.fist, .w = 0.19 * s, .h = 0.185 * s, .shade = 1.10 },
        .{ .at = a.fist.add(along.scale(0.13)), .w = 0.155 * s, .h = 0.15 * s, .shade = 1.0 },
        .{ .at = a.fist.add(along.scale(fist_size)), .w = 0.015 * s, .h = 0.015 * s, .shade = 0.92 },
    };
    model.loft(fig.painted(.brawler_flesh), &slices, up.add(v(0.13, 0, 0.11)).normalize(), 8, flesh, 520 + 90 * i, 0.12);
}

fn leg(fig: Figure, p: Pose, i: usize) void {
    const s = Shape.of(p.build.recipe).leg;
    const side = sides[i];
    const flesh = fleshTone(p);
    const root = p.spine().at(0).point(v(hip_gap * side, 0.05, 0));
    const at = p.foot(i);
    const cuff = at.add(up.scale(ankle));
    const knee = paper.twoBone(root, cuff, thigh, shin, v(0.75 * side, 0.2, 1)).middle;
    const slices = [_]model.Slice{
        .{ .at = root, .w = 0.19 * s, .h = 0.20 * s, .shade = 0.80 },
        .{ .at = root.lerp(knee, 0.62), .w = 0.175 * s, .h = 0.18 * s, .shade = 0.86 },
        .{ .at = knee.lerp(cuff, 0.25), .w = 0.145 * s, .h = 0.15 * s, .shade = 0.92 },
        .{ .at = cuff.add(up.scale(0.02)), .w = 0.12 * s, .h = 0.125 * s, .shade = 0.88 },
        .{ .at = cuff.subtract(up.scale(0.09)), .w = 0.135 * s, .h = 0.14 * s, .shade = 0.8 },
    };
    const skin = fig.painted(.brawler_flesh);
    model.loft(skin, &slices, v(0.12, 0.1, 1).normalize(), 8, flesh, 720 + 90 * i, 0.10);
    const lift = calc.ramp(at.y, 0, step_height);
    const sole = model.framed(skin, .turned(at.add(v(0, 0.095, 0)), 0.24 * side, -0.30 * lift, 0));
    model.blob(sole, .{ .center = v(0, 0, 0.07), .radii = v(0.165 * s, 0.095, 0.225 * s), .salt = 900 + 60 * i, .rough = 0.12 }, flesh);
}

fn emit(p: Pose, flash: bool, mesh: *paper.Mesh) void {
    const root = Frame{ .x = v(1, 0, 0), .y = up, .z = v(0, 0, 1) };
    const fig = Figure{ .mesh = mesh, .map = .{ .frame = root, .seed = @as(u32, @truncate(p.build.seed)) +% p.build.recipe.seed_variation, .facet_contrast = 0.74 }, .flash = flash, .fitting = p.fitting };
    for (0..2) |i| leg(fig, p, i);
    body(fig, p);
    for (0..2) |i| limb(fig, p, i);
    crown(model.framed(fig, p.head()), p);
}

pub fn dress(p: Pose, flash: bool, mesh: *paper.Mesh) void {
    emit(p, flash, mesh.start());
    emit(p.still(), flash, paper.restLayout());
    paper.drape(mesh);
    const outer = p.world();
    const give = 0.02 + 0.12 * p.rig.back;
    for (mesh.vertices.items) |*vertex| {
        if (p.risen == 1) vertex.p.y = pressed(vertex.p.y, give);
        vertex.p = outer.point(vertex.p);
    }
}

// Soft flesh flattens against the ground instead of sinking in.
fn pressed(y: f32, give: f32) f32 {
    return if (y >= give) y else give * @exp((y - give) / give);
}
