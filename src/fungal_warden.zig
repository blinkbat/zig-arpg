const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const foes = @import("foe.zig");
const generation = @import("generation.zig");
const model = @import("creature_figure.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");
const Glow = @import("mother_lantern.zig").Glow;
const tick = @import("sim_time.zig").tick;

const V = rl.Vector3;
const v = V.init;
const Figure = model.Figure;
const sized = generation.sized;
const lerp = std.math.lerp;
const tau = std.math.tau;
const tone = paper.tintHex;
const up = v(0, 1, 0);

pub const Recipe = generation.FungalWarden;

pub const Build = struct {
    size: f32 = 1,
    seed: u64 = 0,
    style: ?generation.Style = null,
};

const Shape = struct {
    wide: f32,
    tall: f32,
    hem: f32,
    crystal: f32,
    eyes: f32,
    neck: f32,
    trunk: f32,
    arms: f32,
    legs: f32,
    torso: f32,

    const head_size: f32 = 1.28;
    const flatness: f32 = 0.84;

    fn of(r: Recipe) Shape {
        return .{
            .wide = head_size * sized(r.cap, 1.12, 0.92),
            .tall = flatness * head_size * sized(r.cap, 0.80, 1.22),
            .hem = sized(r.hem, 0.35, 1.9),
            .crystal = 0.92 * sized(r.crystal, 0.72, 1.24),
            .eyes = 1.18 * sized(r.eyes, 0.76, 1.32),
            .neck = sized(r.neck, 0.72, 1.35),
            .trunk = sized(r.build, 0.84, 1.28),
            .arms = sized(r.arms, 0.74, 1.30),
            .legs = sized(r.legs, 0.80, 1.14),
            .torso = spine * sized(r.torso, 0.62, 1.30),
        };
    }

    fn cap(s: Shape, at: V) V {
        const slump = v(at.x + 0.07 * at.y * at.y, at.y - 0.10 * at.x, at.z - 0.04 * at.y * at.y);
        return v(slump.x * s.wide, slump.y * s.tall, slump.z * s.wide);
    }

    fn shard(s: Shape, at: V) V {
        return s.cap(shard_bottom).add(at.subtract(shard_bottom).scale(s.crystal));
    }
};

pub const Move = enum { stomp, whip, slaps, spores, sprout, summon, rile };

pub const marks = paper.Marks{ .bar = 10.3, .lock = 5.7 };
pub const span: f32 = 4.6;
pub const leg_count = 3;
// Where his feet belong around him: two in front and one behind, off true.
pub const homes = [leg_count]V{ v(-0.88, 0, 0.42), v(0.84, 0, 0.52), v(0.10, 0, -0.98) };
pub const stance = farthest: {
    var most: f32 = 0;
    for (homes) |home| most = @max(most, @sqrt(home.x * home.x + home.z * home.z));
    break :farthest most;
};
pub const sides = [_]f32{ -1, 1 };
pub const whip_side = 1;
const hip_height: f32 = 5.0;
// Where each leg leaves his trunk, measured from the hips. No two match.
const Leg = struct { thigh: f32, shin: f32, root: V, girth: f32 };
const uneven_legs = [leg_count]Leg{
    .{ .thigh = 2.28, .shin = 2.52, .root = v(-0.18, 0.30, 0.05), .girth = 1.08 },
    .{ .thigh = 2.50, .shin = 2.16, .root = v(0.14, -0.16, 0.12), .girth = 0.93 },
    .{ .thigh = 2.37, .shin = 2.37, .root = v(0.06, 0.08, -0.17), .girth = 1.0 },
};
const ankle: f32 = 0.62;
const straightest = 0.985;
const spine: f32 = 1.65;
const neck: f32 = 0.92;
const withered: f32 = 2.7;
pub const cap_drops: f32 = 3.1;
pub const cap_lands: f32 = 4.0;
pub const corpse_hold: f32 = 5.6;
pub const corpse_fade: f32 = 2.2;
pub const glow_out: f32 = 1.3;
pub const swipe_tint: u24 = 0xe9d9bd;

pub const Stomp = struct {
    pub const commit: f32 = 0.64;
    pub const slam: f32 = 0.84;
    pub const height: f32 = 2.9;
};

pub const Whip = struct {
    pub const lash: f32 = 0.66;
    pub const length: f32 = 3.95;
    pub const width: f32 = 0.10;
    pub const reached: f32 = 0.35;
};

pub const Spores = struct {
    pub const releases = [_]f32{ 0.46, 0.65, 0.84 };
    // How far to the hero's side each one is aimed.
    pub const asides = [releases.len]f32{ 0, 1.5, -1.5 };
};

pub const Sprout = struct {
    pub const opens: f32 = 0.24;
    pub const closes: f32 = 0.90;
    pub const calm = 16;
    pub const fury = 24;

    pub fn due(before: f32, now: f32, count: usize) usize {
        return passed(now, count) - passed(before, count);
    }

    fn passed(t: f32, count: usize) usize {
        return @intFromFloat(@floor(calc.ramp(t, opens, closes) * number(count)));
    }
};

pub const Summon = struct {
    pub const raised: f32 = 0.26;
    pub const dig: f32 = 0.42;
    pub const heave: f32 = 0.70;
};

pub const Rile = struct {
    pub const stamps = [_]f32{ 0.20, 0.40, 0.60 };
    pub const stamp_time: f32 = 0.38;
};

// He presses on for so many attacks or so long, whichever comes first, and tires a little with each. Then he has to catch his breath.
pub const Chain = struct {
    pub const most = 4;
    pub const longest: f32 = 14;
    pub const breather: f32 = 3.6;
    // How far into the last attack's own recovery he gives out.
    const collapse: f32 = 0.45;
    const drag: f32 = 0.5;

    blows: u8 = 0,
    seconds: f32 = 0,

    pub fn strain(c: Chain) f32 {
        return @min(1, @max(number(c.blows) / most, c.seconds / longest));
    }

    pub fn recovery(own: f32, strain_now: f32) f32 {
        return if (strain_now < 1) own * (1 + drag * strain_now) else collapse * own + breather;
    }
};

// Five slaps from alternate arms, quickening, then both arms come down together.
pub const Slaps = struct {
    pub const starts = [_]f32{ 0.80, 1.22, 1.60, 1.94, 2.24 };
    pub const sweep: f32 = 0.26;
    pub const raise: f32 = 2.52;
    pub const slam: f32 = 3.14;
    pub const drop: f32 = 0.17;
    pub const tell: f32 = slam + drop;
    pub const length: f32 = 2.7;
    pub const slam_out: f32 = 2.3;
    pub const slam_reach: f32 = 1.5;
    pub const slam_damage: u16 = 150;

    // A null side swings both arms.
    pub const Swing = struct { index: usize, side: ?usize, start: f32, time: f32 };

    pub fn side(i: usize) usize {
        return if (i % 2 == 0) whip_side else 1 - whip_side;
    }

    // The latest swing to have begun.
    pub fn at(t: f32) ?Swing {
        const now = t * tell + 0.0001;
        if (now >= slam) return .{ .index = starts.len, .side = null, .start = slam, .time = drop };
        var i = starts.len;
        while (i > 0) {
            i -= 1;
            if (now >= starts[i]) return .{ .index = i, .side = side(i), .start = starts[i], .time = sweep };
        }
        return null;
    }
};

pub const Arm = struct {
    yaw: f32,
    reach: f32,
    tip: f32,
    lag: f32 = 0,
    arch: f32 = 0,
    carry: f32 = 0,
};

pub const Rig = struct {
    drop: f32 = 0,
    lean: f32 = 0.05,
    sway: f32 = 0,
    nod: f32 = 0,
    tilt: f32 = 0,
    turn: f32 = 0,
    arms: [2]Arm = resting_arms,
    eyes: f32 = 1,
    crystal: f32 = 0.3,
    puff: f32 = 0,
    wither: f32 = 0,
    rot: f32 = 0,
    // Reaches 1 when the cap lands and 2 when it stops rocking.
    shed: f32 = 0,

    pub fn mix(a: Rig, b: Rig, t: f32) Rig {
        return if (t <= 0) a else if (t >= 1) b else blend(a, b, t);
    }
};

fn blend(a: anytype, b: @TypeOf(a), t: f32) @TypeOf(a) {
    const T = @TypeOf(a);
    if (T == f32) return lerp(a, b, t);
    var out: T = undefined;
    switch (@typeInfo(T)) {
        .array => for (&out, a, b) |*o, x, y| {
            o.* = blend(x, y, t);
        },
        .@"struct" => |info| inline for (info.fields) |field| {
            @field(out, field.name) = blend(@field(a, field.name), @field(b, field.name), t);
        },
        else => comptime unreachable,
    }
    return out;
}

const resting_arms = [2]Arm{
    .{ .yaw = 1.68, .reach = 1.24, .tip = 2.75, .arch = 0.30, .carry = 1 },
    .{ .yaw = 1.73, .reach = 1.34, .tip = 3.25, .arch = 0.36, .carry = 1 },
};

const snag_arms = [2]Arm{
    .{ .yaw = 1.85, .reach = 1.30, .tip = 6.6, .arch = -0.25 },
    .{ .yaw = 1.15, .reach = 1.05, .tip = 4.4, .arch = 0.42 },
};

pub const Beat = union(enum) {
    rest,
    windup: struct { move: Move, t: f32 },
    recover: struct { move: Move, t: f32 },
    winded: f32,
    reel,
    stunned: f32,
    slain: f32,

    pub fn of(f: *const foes.Foe) Beat {
        if (f.slain) |age| return .{ .slain = age };
        return switch (f.state) {
            .windup => .{ .windup = .{ .move = f.currentMove(Move), .t = f.attackProgress() } },
            .recover => recovering(f),
            .stagger => .reel,
            .stunned => .{ .stunned = f.stunSway() },
            .idle, .chase, .returning, .crouch, .dash, .fallen => .rest,
        };
    }

    fn recovering(f: *const foes.Foe) Beat {
        const move = f.currentMove(Move);
        const t = f.recoverProgress();
        if (f.fungal_motion == null or f.fungal_motion.?.strain < 1) return .{ .recover = .{ .move = move, .t = t } };
        const own = f.blowFor(Move, move).recover;
        const since = t * f.attack().recover;
        const spent = Chain.collapse * own;
        return if (since < spent) .{ .recover = .{ .move = move, .t = since / own } } else .{ .winded = calc.ramp(since, spent, spent + Chain.breather) };
    }
};

pub fn posed(beat: Beat, clock: f32) Rig {
    var r = rest(clock);
    switch (beat) {
        .rest => {},
        .windup => |w| windup(&r, w.move, w.t, clock),
        .recover => |w| recover(&r, w.move, w.t, clock),
        .winded => |t| pant(&r, t, clock),
        .reel => {
            r.lean = -0.28;
            r.nod = -0.42;
            r.drop = 0.18;
            for (&r.arms) |*arm| arm.* = .{ .yaw = 1.5, .reach = 1.6, .tip = 5.1, .arch = 0.3 };
        },
        .stunned => |sway| {
            r.drop = 0.62;
            r.lean = 0.24;
            r.nod = 0.72;
            r.tilt = 0.55 * sway;
            r.sway = 0.13 * sway;
            r.eyes = 0.22;
            r.crystal = 0.1;
            for (&r.arms) |*arm| arm.* = .{ .yaw = 0.8 + 0.2 * sway, .reach = 0.5, .tip = 0.7, .arch = 0.1 };
        },
        .slain => |age| {
            const dark = 1 - calc.ease(age, 0, glow_out);
            const gasp = calc.window(age, 0, 0.3, 0.6, 1.3);
            r.wither = calc.ease(age, 0.35, withered);
            r.rot = calc.ease(age, 0.9, cap_drops);
            r.shed = calc.ramp(age, cap_drops, cap_lands) + calc.ramp(age, cap_lands, cap_lands + 0.8);
            r.drop = lerp(0.16 * gasp, 0.42, r.wither);
            r.lean = lerp(-0.26 * gasp, 0.17, r.wither);
            r.nod = lerp(-0.45 * gasp, 0.62, r.rot);
            r.tilt = 0.34 * r.rot;
            r.sway = -0.10 * r.wither;
            r.turn = 0;
            r.eyes = dark;
            r.crystal = 0.3 * dark;
            r.puff = -1.4 * r.rot;
            for (&r.arms, snag_arms) |*arm, branch| arm.* = blend(Arm{ .yaw = 1.5, .reach = 1.7, .tip = 6.4, .arch = 0.4 }, branch, r.wither);
        },
    }
    return r;
}

fn rest(clock: f32) Rig {
    var r = Rig{};
    r.sway = 0.05 * @sin(0.9 * clock);
    r.drop = 0.03 + 0.03 * @sin(1.8 * clock);
    r.puff = 0.12 * @sin(1.8 * clock + 0.6);
    for (&r.arms, 0..) |*arm, i| {
        const phase = 1.1 * clock + 2.1 * number(i);
        arm.yaw += 0.16 * @sin(phase);
        arm.reach += 0.10 * @sin(0.7 * phase + 1);
        arm.lag = 0.30 * @sin(phase - 0.9);
    }
    return r;
}

// Folded over with his arms hanging, heaving for breath until he straightens.
fn pant(r: *Rig, t: f32, clock: f32) void {
    const slumped = 1 - calc.ease(t, 0.78, 1);
    const breath = @sin(5.2 * clock);
    var spent = Rig{ .drop = 0.62 - 0.12 * breath, .lean = 0.34 - 0.07 * breath, .nod = 0.60 - 0.13 * breath, .puff = 0.55 * breath, .eyes = 0.35, .crystal = 0.1 };
    for (&spent.arms, 0..) |*arm, i| arm.* = .{ .yaw = 1.1 + 0.15 * number(i), .reach = 1.05, .tip = 0.6 + 0.12 * breath, .lag = 0.1 * breath, .arch = 0.12 };
    r.* = blend(r.*, spent, slumped);
}

fn windup(r: *Rig, move: Move, t: f32, clock: f32) void {
    switch (move) {
        .stomp => {
            const rear = calc.window(t, 0, 0.4, Stomp.slam, 1);
            r.lean = lerp(r.lean, -0.20, rear);
            r.nod = lerp(0.3 * calc.ease(t, Stomp.slam, 1), -0.24, rear);
            for (&r.arms) |*arm| arm.* = blend(arm.*, Arm{ .yaw = 1.6, .reach = 1.75, .tip = 5.9, .arch = 0.35 }, rear);
        },
        .whip => {
            const draw = calc.ease(t, 0, 0.5);
            r.turn = 0;
            r.lean = lerp(r.lean, -0.10, draw);
            r.arms[whip_side] = blend(r.arms[whip_side], drawn, draw);
            r.arms[1 - whip_side] = blend(r.arms[1 - whip_side], braced, draw);
            if (t > Whip.lash) lash(r, calc.ramp(t, Whip.lash, 1));
        },
        .spores => {
            const heave = calc.ease(t, 0, Spores.releases[0] - 0.1);
            var spit: f32 = 0;
            for (Spores.releases) |at| spit = @max(spit, calc.window(t, at - 0.07, at, at + 0.02, at + 0.14));
            r.nod = lerp(-0.46 * heave, 0.34, spit);
            r.lean = lerp(-0.14 * heave, 0.22, spit);
            r.puff = lerp(1.1 * heave, -0.5, spit);
            r.crystal = lerp(r.crystal, 0.8, heave);
            for (&r.arms) |*arm| arm.* = blend(arm.*, Arm{ .yaw = 2.2, .reach = 1.25, .tip = 3.9, .arch = 0.4 }, heave);
        },
        .sprout => {
            const hold = calc.window(t, 0, 0.2, 0.86, 1);
            const throb = 0.5 + 0.5 * @sin(11 * clock);
            r.drop = lerp(r.drop, 0.42, hold);
            r.nod = 0.22 * hold + 0.06 * hold * throb;
            r.puff = hold * (0.7 + 0.6 * throb);
            r.crystal = lerp(r.crystal, 0.9 + 0.35 * throb, hold);
            r.eyes = lerp(1, 0.55, hold);
            for (&r.arms, 0..) |*arm, i| arm.* = blend(arm.*, Arm{ .yaw = 0.95 + 0.12 * @sin(5 * clock + number(i)), .reach = 2.0, .tip = 6.6 + 0.2 * throb, .arch = -0.35 }, hold);
        },
        .slaps => slap(r, t * Slaps.tell),
        .summon => haul(r, t, clock),
        .rile => thrash(r, t, clock),
    }
}

fn thrash(r: *Rig, t: f32, clock: f32) void {
    const fit = calc.window(t, 0, 0.16, 0.80, 1);
    r.lean = lerp(r.lean, -0.20 + 0.10 * @sin(8 * clock), fit);
    r.nod = lerp(r.nod, -0.34 + 0.16 * @sin(16 * clock), fit);
    r.tilt = 0.38 * fit * @sin(12 * clock);
    r.turn = 0.30 * fit * @sin(12 * clock + 0.8);
    r.sway = lerp(r.sway, 0.14 * @sin(8 * clock), fit);
    r.puff = 0.8 * fit * @sin(16 * clock);
    r.crystal = lerp(r.crystal, 0.95 + 0.25 * @sin(16 * clock), fit);
    r.eyes = 1 + 1.1 * fit;
    for (&r.arms, 0..) |*arm, i| {
        const beat = 8 * clock + std.math.pi * number(i);
        arm.* = blend(arm.*, Arm{ .yaw = 1.45, .reach = 1.95, .tip = 5.7 + 1.1 * @sin(beat), .lag = 0.15 * @sin(beat - 0.9), .arch = 0.3 }, fit);
    }
}

// He drives both arms into the ground, strains, then hauls them up.
fn haul(r: *Rig, t: f32, clock: f32) void {
    const raise = calc.ease(t, 0, Summon.raised);
    const down = calc.plunge(calc.ramp(t, Summon.raised, Summon.dig), 0);
    const lift = calc.ease(t, Summon.heave, 0.94);
    const strain = @sin(38 * clock) * calc.window(t, Summon.dig, 0.5, Summon.heave, 0.8);
    const buried = Arm{ .yaw = 0.82 + 0.03 * strain, .reach = 1.75, .tip = 0.1, .arch = 0.7 };
    const flung = Arm{ .yaw = 1.05, .reach = 1.85, .tip = 7.3, .arch = -0.45 };
    for (&r.arms) |*arm| arm.* = blend(blend(blend(arm.*, overhead, raise), buried, down), flung, lift);
    r.turn = 0;
    r.lean = lerp(lerp(lerp(r.lean, -0.22, raise), 0.36, down), -0.24, lift);
    r.nod = lerp(lerp(-0.30 * raise, 0.34 + 0.04 * strain, down), -0.40, lift);
    r.drop = lerp(lerp(r.drop, 0.55, down), 0.05, lift);
    r.puff = 0.7 * down * (1 - lift);
    r.crystal = lerp(r.crystal, 1.15, @max(0.4 * raise, down));
    r.eyes = 1 + 0.8 * lift;
}

const drawn = Arm{ .yaw = 2.35, .reach = 1.95, .tip = 6.3, .lag = 0.45, .arch = 0.55 };
const braced = Arm{ .yaw = 1.5, .reach = 1.15, .tip = 4.3, .arch = 0.3 };
// The idle arm swings behind him, out of the lash's path.
const trailing = Arm{ .yaw = 2.55, .reach = 1.45, .tip = 4.6, .arch = 0.35 };

const cocked = Arm{ .yaw = 2.15, .reach = 1.75, .tip = 5.4, .lag = 0.3, .arch = 0.4 };
const overhead = Arm{ .yaw = 0.85, .reach = 1.6, .tip = 8.6, .arch = 0.6 };

fn swat(u: f32) Arm {
    const out = calc.ease(u, 0, 0.45);
    return .{
        .yaw = lerp(cocked.yaw, -0.85, calc.ease(u, 0, 1)),
        .reach = lerp(cocked.reach, Slaps.length, out),
        .tip = lerp(cocked.tip, 0.8, out),
        .lag = cocked.lag + 0.7 * calc.parabola(u) - 0.3 * u,
        .arch = lerp(cocked.arch, -2.5, out),
    };
}

fn slap(r: *Rig, now: f32) void {
    const draw = calc.ease(now, 0, 0.62);
    for (&r.arms) |*arm| arm.* = blend(arm.*, cocked, draw);
    r.turn = 0;
    var weight: f32 = 0;
    for (Slaps.starts, 0..) |start, i| {
        if (now < start) break;
        const side = Slaps.side(i);
        const done = start + Slaps.sweep;
        const next = if (i + 2 < Slaps.starts.len) Slaps.starts[i + 2] else Slaps.slam;
        var arm = blend(swat(calc.ramp(now, start, done)), cocked, calc.ease(now, done, next));
        arm.arch += 1.1 * calc.parabola(calc.ramp(now, done, next));
        r.arms[side] = arm;
        weight = lerp(weight, -sides[side], calc.ease(now, start, done));
    }
    const raise = calc.ease(now, Slaps.raise, Slaps.slam - 0.06);
    const down = calc.ramp(now, Slaps.slam, Slaps.tell);
    for (&r.arms) |*arm| {
        arm.* = blend(arm.*, overhead, raise);
        arm.* = blend(arm.*, Arm{ .yaw = 0.24, .reach = Slaps.slam_out + 0.4, .tip = 0.25, .arch = 0.5 }, down);
    }
    const swaying = weight * (1 - raise);
    r.sway += 0.20 * swaying;
    r.tilt = -0.22 * swaying;
    r.turn = -0.30 * swaying;
    r.lean = lerp(lerp(lerp(r.lean, -0.12, draw), 0.16, calc.ease(now, Slaps.starts[0], Slaps.starts[1])), -0.26, raise);
    r.lean = lerp(r.lean, 0.42, down);
    r.nod = lerp(-0.34 * raise, 0.36, down);
    r.drop = lerp(r.drop, 0.42, down);
    r.eyes = 1 + 0.9 * draw;
}

fn lash(r: *Rig, u: f32) void {
    const out = calc.ease(u, 0, Whip.reached);
    r.arms[whip_side] = .{
        .yaw = lerp(drawn.yaw, -1.05, calc.ease(u, 0, 1)),
        .reach = lerp(drawn.reach, Whip.length, out),
        .tip = lerp(drawn.tip, 0.62, out),
        .lag = drawn.lag * (1 - u) + 0.85 * calc.parabola(u),
        .arch = lerp(drawn.arch, -3.6, out),
    };
    r.arms[1 - whip_side] = blend(braced, trailing, calc.ease(u, 0, 0.7));
    r.lean = lerp(r.lean, 0.16, u);
    r.sway = lerp(r.sway, -0.14, u);
    r.turn = lerp(r.turn, -0.3, u);
}

fn recover(r: *Rig, move: Move, t: f32, clock: f32) void {
    const back = calc.ease(t, 0.35, 1);
    const calm = r.*;
    switch (move) {
        .stomp => {
            windup(r, .stomp, 1, clock);
            const flop = calc.window(t, 0, 0.3, 0.62, 1);
            r.drop = lerp(calm.drop, 0.75, flop);
            r.lean = lerp(calm.lean, 0.36, flop);
            r.nod = 0.62 * flop + 0.10 * @sin(14 * t) * flop;
            for (&r.arms, calm.arms) |*arm, still| arm.* = blend(still, Arm{ .yaw = 1.5, .reach = 1.15, .tip = 1.4, .arch = 0.15 }, flop);
        },
        .whip => {
            lash(r, 1);
            r.arms[whip_side].yaw -= 0.35 * calc.ease(t, 0, 0.3);
            r.arms[whip_side].reach = lerp(Whip.length, 2.4, calc.ease(t, 0, 0.45));
            r.arms[whip_side].tip = lerp(r.arms[whip_side].tip, 0.35, calc.ease(t, 0, 0.17));
            const idle = r.arms[1 - whip_side];
            r.* = blend(r.*, calm, calc.ease(t, 0.4, 1));
            r.arms[1 - whip_side] = blend(idle, calm.arms[1 - whip_side], calc.ease(t, 0.72, 1));
        },
        .spores, .sprout, .summon, .rile => {
            windup(r, move, 1, clock);
            r.* = blend(r.*, calm, back);
        },
        .slaps => {
            windup(r, .slaps, 1, clock);
            const flop = calc.window(t, 0, 0.2, 0.6, 1);
            var spent = calm;
            spent.drop = 0.62;
            spent.lean = 0.38;
            spent.nod = 0.56;
            spent.eyes = 0.4;
            spent.arms = @splat(.{ .yaw = 0.5, .reach = 1.5, .tip = 0.3, .arch = 0.1 });
            r.* = blend(blend(r.*, spent, calc.ease(t, 0, 0.2)), calm, if (t < 0.6) 0 else 1 - flop);
        },
    }
}

// Moves a foot off the planted ones until each has its gap.
pub fn spaced(at: V, others: [leg_count - 1]V, gaps: [leg_count - 1]f32, out: V) V {
    var clear = at;
    for (0..8) |_| for (others, gaps) |other, gap| {
        if (calc.distXZ(clear, other) < gap) clear = calc.offsetXZ(v(other.x, at.y, other.z), calc.directionOrFacing(clear.subtract(other), out), gap);
    };
    return clear;
}

pub const Step = struct {
    leg: usize,
    from: V,
    to: V,
    body: V,
    time: f32,
    height: f32,
    // How far it keeps from each planted foot.
    clear: f32,
    stomp: bool = false,
    age: f32 = 0,
    planted: [leg_count - 1]V,
    outward: V,

    pub fn progress(s: Step) f32 {
        return calc.ramp(s.age, 0, s.time);
    }

    pub fn foot(s: Step) V {
        const t = s.progress();
        const at = s.skirted(if (s.stomp) calc.ease(t, 0.26, Stomp.slam) else calc.ease(t, 0.11, 0.92));
        const fall = if (s.stomp) calc.plunge(t, Stomp.slam - 0.06) else calc.ease(t, 0.53, 1);
        const raised = calc.ease(t, 0, if (s.stomp) 0.42 else 0.49) * (1 - fall);
        return at.add(up.scale(s.height * raised));
    }

    // The share of its clearance a foot needs on both sides to pass between two others.
    const threading: f32 = 0.65;

    fn skirted(s: Step, share: f32) V {
        const straight = s.from.lerp(s.to, share);
        const path = s.to.subtract(s.from);
        const length = calc.lengthXZ(path);
        if (length < 0.0001) return straight;
        const ahead = v(path.x / length, 0, path.z / length);
        const square = v(-ahead.z, 0, ahead.x);
        const abroad = std.math.copysign(@as(f32, 1), calc.dotXZ(square, s.outward));
        var sides_of: [s.planted.len]f32 = undefined;
        for (&sides_of, s.planted) |*side, foot_at| {
            const offset = calc.dotXZ(square, s.from.subtract(foot_at));
            side.* = if (@abs(offset) > 0.16 * s.clear) std.math.sign(offset) else abroad;
        }
        const clearance = 1.22 * s.clear;
        var room = clearance;
        for (s.planted, sides_of, 0..) |one, side, i| for (s.planted[0..i], sides_of[0..i]) |other, other_side| {
            if (side != other_side) room = @min(room, 0.5 * calc.distXZ(one, other));
        };
        if (room < threading * s.clear) {
            sides_of = @splat(abroad);
            room = clearance;
        }
        var gaps: [s.planted.len]f32 = undefined;
        for (&gaps, s.planted) |*gap, foot_at| gap.* = @min(calc.distXZ(s.from, foot_at), calc.distXZ(s.to, foot_at), room);
        var bow = [2]f32{ 0, 0 };
        for (s.planted, sides_of, gaps) |foot_at, side, gap| {
            const off = foot_at.subtract(s.from);
            const along = calc.dotXZ(off, ahead);
            const aside = gap + side * calc.dotXZ(off, square);
            if (along <= 0 or along >= length or aside <= 0 or aside >= 2 * gap) continue;
            const reached = share * length;
            const near = if (reached < along) reached / along else (length - reached) / (length - along);
            const eased = aside * calc.ease(@min(along, length - along), 0, 0.3 * s.clear) * @sin(0.5 * std.math.pi * near);
            const way = &bow[@intFromBool(side > 0)];
            way.* = @max(way.*, eased);
        }
        const out = straight.add(square.scale(bow[1] - bow[0]));
        return spaced(out, s.planted, gaps, s.outward);
    }
};

pub const stride_height: f32 = 1.9;
// Feet closer than this would overlap.
pub const foot_gap: f32 = 1.0;

pub const Motion = struct {
    pub const Loll = struct { roll: f32 = 0, pitch: f32 = 0 };
    // His whole body tips away from the lifted leg, and forward and back with each stride.
    pub const Rock = struct { list: f32 = 0, lean: f32 = 0 };
    const Key = struct {
        beat: std.meta.Tag(Beat) = .rest,
        move: ?Move = null,

        fn of(beat: Beat) Key {
            return .{ .beat = beat, .move = switch (beat) {
                .windup => |w| w.move,
                .recover => |w| w.move,
                .rest, .winded, .reel, .stunned, .slain => null,
            } };
        }
    };
    const stiffness: f32 = 13;
    const damping: f32 = 1.2;
    const limit: f32 = 0.95;
    const rock_rate: f32 = 8;

    recipe: Recipe = .{},
    feet: [leg_count]V,
    last: usize = leg_count - 1,
    step: ?Step = null,
    shuffle: ?Step = null,
    clock: f32,
    loll: Loll = .{},
    swing: Loll = .{},
    rock: Rock = .{},
    knee_offsets: [leg_count]V = @splat(calc.zero),
    rig: Rig,
    from: Rig,
    key: Key = .{},
    since: f32 = 0,
    blend: f32 = 0,
    // Seconds since he last began each move.
    idle: std.EnumArray(Move, f32) = .initFill(0),
    // Brawlers of his still standing.
    company: u8 = 0,
    riled: bool = false,
    // Strides back in a row to make room for a move.
    backed: u8 = 0,
    // Seconds on the move since his last attack.
    chased: f32 = 0,
    chain: Chain = .{},
    // His chain's strain when he began his latest attack.
    strain: f32 = 0,

    pub fn init(f: *const foes.Foe) Motion {
        const clock = f.idleClock(0);
        const rig = posed(.rest, clock);
        return .{ .feet = planted(f.pos, f.face, f.fungal_build.size), .clock = clock, .rig = rig, .from = rig };
    }

    pub fn jolt(m: *Motion, roll: f32, pitch: f32) void {
        m.swing.roll += roll;
        m.swing.pitch += pitch;
    }

    fn rockStep(m: *Motion) void {
        const strides = if (m.key.beat == .rest) m.step else null;
        const wanted: Rock = if (strides) |s| .{
            .list = -0.30 * direction(s.leg).x * calc.parabola(s.progress()),
            .lean = 0.05 - 0.19 * @cos(tau * (s.progress() - 0.12)),
        } else .{};
        m.rock.list += rock_rate * tick * (wanted.list - m.rock.list);
        m.rock.lean += rock_rate * tick * (wanted.lean - m.rock.lean);
    }

    fn lollStep(m: *Motion) void {
        var drift = wandering(m.clock);
        drift.roll -= 1.2 * m.rock.list;
        drift.pitch += 0.6 * m.rock.lean;
        inline for (.{ "roll", "pitch" }) |axis| {
            const at = &@field(m.loll, axis);
            const speed = &@field(m.swing, axis);
            speed.* += tick * (stiffness * (@field(drift, axis) - at.*) - damping * speed.*);
            at.* += tick * speed.*;
            if (@abs(at.*) > limit) {
                at.* = std.math.clamp(at.*, -limit, limit);
                speed.* *= -0.3;
            }
        }
    }

    fn wandering(clock: f32) Loll {
        return .{
            .roll = 0.44 * @sin(1.05 * clock) + 0.15 * @sin(2.3 * clock + 1.3),
            .pitch = 0.08 + 0.32 * @cos(1.05 * clock) + 0.13 * @sin(1.7 * clock + 0.4),
        };
    }

    fn blendTime(from: Key, to: Key) f32 {
        return switch (to.beat) {
            .windup => 0.18,
            .recover => if (from.beat == .windup and from.move == to.move) 0 else 0.2,
            .winded => 0.5,
            .reel => 0.1,
            .stunned => 0.3,
            .slain => 0.35,
            .rest => if (from.beat == .recover or from.beat == .winded) 0.12 else 0.35,
        };
    }

    pub fn follow(m: *Motion, f: *const foes.Foe) void {
        if (f.slain == null) {
            m.clock += tick;
            m.rockStep();
            m.lollStep();
        }
        const key = Key.of(.of(f));
        if (std.meta.eql(key, m.key)) m.since += tick else {
            m.from = m.rig;
            m.since = 0;
            m.blend = blendTime(m.key, key);
            m.key = key;
        }
        m.rig = m.rigged(f);
        const pose = Pose.of(f, false, 0);
        const free = pose.bentLegs();
        for (&m.knee_offsets, pose.settleLegs(free), free) |*offset, solved, natural| {
            offset.* = solved.b.subtract(natural.b).scale(1 - 10 * tick);
        }
    }

    pub fn rigged(m: *const Motion, f: *const foes.Foe) Rig {
        const beat = Beat.of(f);
        if (!std.meta.eql(Key.of(beat), m.key)) return m.rig;
        const target = posed(beat, m.clock);
        return if (m.blend == 0) target else m.from.mix(target, calc.ease(m.since, 0, m.blend));
    }
};

// Which way a leg points from his middle.
fn direction(i: usize) V {
    return calc.dirXZ(calc.zero, homes[i]);
}

pub fn outward(face: V, i: usize) V {
    return model.frameOf(calc.zero, face).vector(direction(i));
}

pub fn planted(pos: V, face: V, size: f32) [leg_count]V {
    const frame = model.frameOf(pos, face).scaled(size);
    var feet: [leg_count]V = undefined;
    for (&feet, homes) |*foot, home| foot.* = frame.point(home);
    return feet;
}

pub const Pose = struct {
    pos: V,
    face: V,
    fitting: wardrobe.Fitting = .{},
    build: Build = .{},
    recipe: Recipe = .{},
    eyes: u24 = wardrobe.Part.neruj_eyes.pigment(),
    crystal: u24 = wardrobe.Part.neruj_crystal.pigment(),
    feet: ?[leg_count]V = null,
    rig: Rig = .{},
    loll: Motion.Loll = .{},
    rock: Motion.Rock = .{},
    knee_offsets: [leg_count]V = @splat(calc.zero),
    clock: f32 = 0,
    held: bool = false,

    pub fn of(f: *const foes.Foe, editing: bool, time: f32) Pose {
        var fresh: Motion = undefined;
        const m = if (f.fungal_motion) |*moving| moving else fallback: {
            fresh = .init(f);
            break :fallback &fresh;
        };
        var p = Pose{ .pos = f.pos, .face = f.face, .fitting = f.fitting, .build = f.fungal_build, .recipe = m.recipe };
        if (editing) {
            p.preview(f.idleClock(time));
            return p;
        }
        p.feet = m.feet;
        p.rig = m.rigged(f);
        p.clock = m.clock;
        p.loll = m.loll;
        p.rock = m.rock;
        p.knee_offsets = m.knee_offsets;
        const recoil = f.flashLevel();
        p.rig.nod -= 0.14 * recoil;
        p.rig.drop += 0.05 * recoil;
        return p;
    }

    // Skips the blend between beats so a swing can be read back in time.
    pub fn swinging(f: *const foes.Foe) Pose {
        var p = of(f, false, 0);
        p.rig = posed(.of(f), p.clock);
        return p;
    }

    pub fn wear(p: *Pose, cuts: *const wardrobe.Cuts, looks: *const wardrobe.Looks) void {
        p.recipe = looks.generators.with(p.build.style).fungal_warden;
        if (p.held) p.hold();
        p.dye(cuts, looks);
    }

    fn dye(p: *Pose, cuts: *const wardrobe.Cuts, looks: *const wardrobe.Looks) void {
        p.eyes = cuts.dyed(p.fitting, .neruj_eyes, looks);
        p.crystal = cuts.dyed(p.fitting, .neruj_crystal, looks);
    }

    fn shape(p: Pose) Shape {
        var s = Shape.of(p.recipe);
        s.wide *= 1 - 0.16 * p.rig.rot;
        s.tall *= 1 - 0.24 * p.rig.rot;
        s.hem *= 1 + 0.8 * p.rig.rot;
        s.trunk *= 1 - 0.42 * p.rig.wither;
        s.arms *= 1 - 0.34 * p.rig.wither;
        s.legs *= 1 - 0.30 * p.rig.wither;
        s.torso *= 1 - 0.10 * p.rig.wither;
        return s;
    }

    pub fn trunkParts(p: Pose) [2]struct { at: V, radius: f32, half: f32 } {
        const outer = p.world();
        const s = p.shape();
        const size = p.build.size;
        return .{
            .{ .at = outer.point(p.torso().point(v(0, 0.5 * s.torso, 0))), .radius = 0.45 * size, .half = (0.5 * s.torso + 0.5) * size },
            .{ .at = outer.point(p.head().point(s.cap(v(0, 0.7, 0)))), .radius = 0.92 * s.wide * size, .half = 0.95 * s.tall * size },
        };
    }

    pub fn preview(p: *Pose, clock: f32) void {
        p.clock = clock;
        p.held = true;
        p.loll = Motion.wandering(clock);
        p.hold();
    }

    fn hold(p: *Pose) void {
        const move: Move, const t: f32 = switch (p.recipe.pose) {
            .rest => {
                p.rig = posed(.rest, p.clock);
                p.feet = null;
                return;
            },
            .stomp => .{ .stomp, 0.6 },
            .whip => .{ .whip, 0.88 },
            .spores => .{ .spores, Spores.releases[0] - 0.1 },
            .shrooms => .{ .sprout, 0.5 },
            .summon => .{ .summon, 0.6 },
            .slaps => .{ .slaps, (Slaps.starts[0] + 0.5 * Slaps.sweep) / Slaps.tell },
        };
        p.rig = posed(.{ .windup = .{ .move = move, .t = t } }, p.clock);
        var feet = planted(p.pos, p.face, p.build.size);
        if (move == .stomp) feet[1] = p.world().point(homes[1].add(v(0, Stomp.height, 0.9)));
        p.feet = feet;
    }

    fn still(p: Pose) Pose {
        return .{ .pos = calc.zero, .face = v(0, 0, 1), .fitting = p.fitting, .build = p.build, .recipe = p.recipe };
    }

    fn world(p: Pose) paper.Frame {
        return model.frameOf(p.pos, p.face).scaled(p.build.size);
    }

    fn local(p: Pose, at: V) V {
        const frame = model.frameOf(p.pos, p.face);
        const d = at.subtract(p.pos).scale(1 / p.build.size);
        return v(d.dotProduct(frame.x), d.y, d.dotProduct(frame.z));
    }

    fn foot(p: Pose, i: usize) V {
        const feet = p.feet orelse planted(p.pos, p.face, p.build.size);
        return p.local(feet[i]);
    }

    fn hips(p: Pose) V {
        const r = p.rig;
        const sway = r.sway + 0.7 * p.rock.list;
        const frame = p.trunkAxes();
        var height = hip_height - r.drop;
        for (uneven_legs, 0..) |own, i| {
            const at = p.sole(i).point(v(0, ankle, 0));
            const root = frame.vector(own.root).add(v(sway, 0, 0));
            const out = softMin(calc.distXZ(at, root), 3.1, 0.6);
            const longest = straightest * (own.thigh + own.shin);
            const limit = at.y - root.y + @sqrt(longest * longest - out * out);
            height = softMin(height, limit, 0.18);
        }
        return v(sway, height, 0);
    }

    fn softMin(a: f32, b: f32, width: f32) f32 {
        const overlap = @max(0, width - @abs(a - b));
        return @min(a, b) - overlap * overlap / (4 * width);
    }

    pub fn torso(p: Pose) paper.Frame {
        return p.trunkAxes().at(p.hips());
    }

    fn trunkAxes(p: Pose) paper.Frame {
        return .turned(calc.zero, 0, -p.rig.lean - p.rock.lean, -0.4 * p.rig.sway - p.rock.list);
    }

    fn collar(p: Pose) V {
        return p.torso().point(v(0.05, p.shape().torso, 0.10));
    }

    const Carriage = struct { seat: V, turn: f32, pitch: f32, roll: f32 };

    fn carriage(p: Pose) Carriage {
        const r = p.rig;
        const loose = 1 - r.wither;
        const pitch = r.lean + p.rock.lean + r.nod + loose * p.loll.pitch + 0.06;
        const roll = r.tilt - 0.5 * p.rock.list + loose * p.loll.roll + 0.05;
        const bend = paper.Frame.turned(p.collar(), r.turn, -0.55 * pitch, 0.55 * roll);
        return .{ .seat = bend.point(v(0, neck * p.shape().neck, 0)), .turn = r.turn, .pitch = pitch, .roll = roll };
    }

    // Where the neck holds the cap, before and after it drops.
    fn perch(p: Pose) paper.Frame {
        const c = p.carriage();
        return .turned(c.seat, c.turn, -c.pitch, c.roll);
    }

    pub fn head(p: Pose) paper.Frame {
        if (p.rig.shed <= 0) return p.perch();
        const c = p.carriage();
        const s = p.shape();
        const u = @min(1, p.rig.shed);
        const rock = @max(0, p.rig.shed - 1);
        const sway = @sin(3 * std.math.pi * rock) * (1 - rock);
        const spin = calc.ease(u, 0, 0.95);
        const clear = p.besides(1.25 * s.wide);
        const yaw = -0.9;
        const pitch = 1.86;
        const resting = paper.Frame.turned(calc.zero, yaw, pitch, 0);
        const lain = v(clear.x, @max(0.90 * s.wide, -resting.vector(s.shard(shard_tip)).y), clear.z);
        return .turned(
            v(lerp(c.seat.x, lain.x, u), lerp(c.seat.y, lain.y, u * u) + 0.10 * @abs(sway), lerp(c.seat.z, lain.z, u)),
            lerp(c.turn, yaw, spin),
            lerp(-c.pitch, pitch, spin) + 0.13 * sway,
            lerp(c.roll, 0, spin),
        );
    }

    // The nearest spot in the widest gap between his feet with this much room around it.
    fn besides(p: Pose, radius: f32) V {
        var best = calc.zero;
        var widest: f32 = 0;
        for (0..leg_count) |i| {
            const from = calc.yawOf(p.foot(i));
            var gap: f32 = tau;
            for (0..leg_count) |k| if (k != i) {
                gap = @min(gap, @mod(calc.yawOf(p.foot(k)) - from, tau));
            };
            if (gap <= widest) continue;
            widest = gap;
            best = calc.heading(from + 0.5 * gap, 0);
        }
        const room = radius + 0.5;
        var out = room;
        for (0..leg_count) |i| {
            const at = p.foot(i);
            const along = calc.dotXZ(best, at);
            const aside = calc.lengthXZ(at.subtract(best.scale(along)));
            if (aside < room) out = @max(out, along + @sqrt(room * room - aside * aside));
        }
        return best.scale(out);
    }

    fn sole(p: Pose, i: usize) paper.Frame {
        const at = p.foot(i);
        const lift = calc.ease(at.y, 0, stride_height);
        return .turned(at, 0.16 * direction(i).x, -0.52 * lift, 0);
    }

    // Every leg, their knees bowed clear of the cap and of each other.
    fn legs(p: Pose) [leg_count]Bone {
        return p.settleLegs(p.bentLegs());
    }

    fn bentLegs(p: Pose) [leg_count]Bone {
        const frame = p.torso();
        var all: [leg_count]Bone = undefined;
        for (&all, 0..) |*leg_bone, i| leg_bone.* = p.bone(i, frame);
        return all;
    }

    fn settleLegs(p: Pose, free: [leg_count]Bone) [leg_count]Bone {
        var all = free;
        for (&all, p.knee_offsets) |*leg_bone, offset| leg_bone.b = leg_bone.b.add(offset);
        const above = p.crown();
        for (0..settling) |_| {
            var touching = false;
            for (&all) |*leg_bone| touching = duck(leg_bone, above) or touching;
            for (0..leg_count) |i| for (0..i) |k| {
                touching = spread(&all[k], &all[i]) or touching;
            };
            if (!touching) break;
        }
        return all;
    }

    fn duck(leg_bone: *Bone, above: Capsule) bool {
        var deepest: f32 = 0;
        var clear = calc.zero;
        for (leg_bone.lower()) |spot_at| {
            const out = above.push(spot_at.at, spot_at.width + knee_room).subtract(spot_at.at);
            const pull = Bone.hold(spot_at.t);
            if (pull < 0.1 or out.length() <= deepest) continue;
            deepest = out.length();
            clear = out.scale(1 / pull);
        }
        leg_bone.b = leg_bone.b.add(clear);
        return deepest > 0;
    }

    // The room his cap takes up.
    fn crown(p: Pose) Capsule {
        const s = p.shape();
        const top = p.perch();
        return .{ .a = top.point(s.cap(v(0, 0.55, 0))), .b = top.point(s.cap(v(0, 1.05, 0))), .ra = 0.90 * s.wide, .rb = 0.68 * s.wide };
    }

    fn spread(one: *Bone, other: *Bone) bool {
        var deepest: f32 = 0;
        var apart = calc.zero;
        var pull = [2]f32{ 0, 0 };
        const near = one.lower();
        const far = other.lower();
        for (near) |a| for (far) |b| {
            const gap = b.at.subtract(a.at);
            const depth = a.width + b.width + knee_room - gap.length();
            if (depth <= deepest) continue;
            deepest = depth;
            apart = gap.normalize();
            pull = .{ Bone.hold(a.t), Bone.hold(b.t) };
        };
        const give = pull[0] * pull[0] + pull[1] * pull[1];
        if (give < 0.01) return false;
        one.b = one.b.subtract(apart.scale(deepest * pull[0] / give));
        other.b = other.b.add(apart.scale(deepest * pull[1] / give));
        return true;
    }

    fn bone(p: Pose, i: usize, frame: paper.Frame) Bone {
        const root = frame.point(uneven_legs[i].root);
        const cuff = p.sole(i).point(v(0, ankle, 0));
        const own = uneven_legs[i];
        const pole = direction(i).add(v(0, 0, 0.34));
        const stretch = @max(1, root.distance(cuff) / (straightest * (own.thigh + own.shin)));
        const knee = paper.twoBone(root, cuff, own.thigh * stretch, own.shin * stretch, pole);
        return .{ .a = root, .b = knee.middle, .c = cuff, .girth = p.shape().legs * own.girth, .wither = p.rig.wither };
    }

    // The volumes his arms have to go around.
    fn mass(p: Pose, all: *const [leg_count]Bone) Mass {
        const s = p.shape();
        var out: Mass = undefined;
        out[0] = .{ .a = p.hips(), .b = p.collar(), .ra = 0.26 * s.trunk, .rb = 0.21 * s.trunk };
        for (all, 0..) |leg_bone, i| {
            const middle = leg_bone.at(0.5);
            out[1 + 2 * i] = .{ .a = leg_bone.a, .b = middle, .ra = leg_bone.width(0), .rb = leg_bone.width(0.5) };
            out[2 + 2 * i] = .{ .a = middle, .b = leg_bone.c, .ra = leg_bone.width(0.5), .rb = 1.1 * leg_bone.width(1) };
        }
        out[out.len - 1] = p.crown();
        return out;
    }

    pub const joints = 11;

    pub fn arm(p: Pose, i: usize) [joints]V {
        return p.reaching(i, &p.mass(&p.legs()));
    }

    fn arms(p: Pose) [2][joints]V {
        const body = p.mass(&p.legs());
        return .{ p.reaching(0, &body), p.reaching(1, &body) };
    }

    fn reaching(p: Pose, i: usize, body: *const Mass) [joints]V {
        const a = p.rig.arms[i];
        const s = p.shape();
        const shoulder = p.torso().point(v(shoulders[i].x, s.torso + shoulders[i].y, shoulders[i].z));
        const girth = arm_girth * s.arms;
        const side = sides[i];
        const sweep = calc.ease(-a.arch, 0, 2.5);
        const rise = a.tip - shoulder.y;
        const swing = side * p.rock.list * a.carry;
        const reach = a.reach - 0.75 * swing;
        var points: [joints]V = undefined;
        for (&points, 0..) |*at, j| {
            const t = number(j) / (joints - 1);
            const bend = calc.parabola(t);
            const yaw = a.yaw + a.lag * t * t + t * (1.5 * p.rock.lean * a.carry - 1.2 * swing);
            const out = v(side * @sin(yaw), 0, @cos(yaw)).scale(reach * (t + 0.14 * bend * (1 - sweep)));
            const curl = 0.05 * @sin(2.2 * p.clock - 5 * t + number(i)) * t;
            const hang = rise * t + @max(-0.45, a.arch) * bend;
            const low = rise * (1 - (1 - t) * (1 - t) * (1 - t)) - 0.45 * bend;
            const elbow = v(side * 0.33, 0, -0.21).scale(bend * (1 - sweep));
            at.* = shoulder.add(out).add(elbow).add(up.scale(lerp(hang, low, sweep) + curl));
            if (a.carry > 0) {
                var wide = side * at.x;
                for (body[1 .. body.len - 1]) |part| wide = @max(wide, part.outside(at.*, side, girth));
                at.x = lerp(at.x, side * wide, a.carry * calc.ease(t, 0, 0.4));
            }
            at.* = at.add(gnarl(70 + 13 * i + j).scale(0.42 * p.rig.wither * calc.ease(t, 0, 0.5)));
        }
        for (0..4) |pass| {
            const previous = points;
            for (points[1..], 1..) |*at, j| {
                if (pass > 0 and j + 1 < joints) at.* = at.lerp(previous[j - 1].lerp(previous[j + 1], 0.5), 0.65);
                const t = number(j) / (joints - 1);
                const free = calc.ease(t, 0, 0.3);
                const attempts: usize = if (free < 1) 1 else settling;
                for (0..attempts) |_| {
                    const before = at.*;
                    var shoved: f32 = 0;
                    for (body) |part| {
                        const next = at.lerp(part.push(at.*, girth), free);
                        shoved += at.distance(next);
                        at.* = next;
                    }
                    if (shoved < 0.001) break;
                    // Pinched between two of them, it slips out to the side.
                    if (at.distance(before) < 0.25 * shoved) at.* = calc.offsetXZ(at.*, calc.dirXZ(shoulder, at.*), 0.25 * girth);
                }
                at.y = @max(at.y, 0.06);
            }
        }
        return points;
    }

    // How deep his limbs sink into the rest of him, for tests.
    pub fn sunk(p: Pose) f32 {
        const girth = arm_girth * p.shape().arms;
        var deepest: f32 = 0;
        const all = p.legs();
        const body = p.mass(&all);
        for (0..2) |i| for (p.reaching(i, &body)[4..]) |at| {
            for (body) |part| deepest = @max(deepest, part.push(at, girth).distance(at));
        };
        const crowned = body[body.len - 1];
        for (all, 0..) |q, i| {
            for (2..11) |j| {
                const at = q.at(number(j) / 10);
                deepest = @max(deepest, crowned.push(at, q.width(number(j) / 10)).distance(at));
            }
            for (all[0..i]) |other| for (q.lower()) |a| for (other.lower()) |b| {
                deepest = @max(deepest, a.width + b.width - a.at.distance(b.at));
            };
        }
        return deepest;
    }

    pub fn limbs(p: Pose) [2][joints]V {
        const frame = p.world();
        var both = p.arms();
        for (&both) |*points| for (points) |*at| {
            at.* = frame.point(at.*);
        };
        return both;
    }

    pub const Shank = struct { at: V, radius: f32 };

    pub fn shanks(p: Pose) [leg_count][joints]Shank {
        const frame = p.world();
        var all: [leg_count][joints]Shank = undefined;
        for (&all, p.legs()) |*along, leg_bone| for (along, 0..) |*shank, j| {
            const t = number(j) / (joints - 1);
            shank.* = .{ .at = frame.point(leg_bone.at(t)), .radius = leg_bone.width(t) * p.build.size };
        };
        return all;
    }

    pub fn whip(p: Pose) [joints]V {
        return p.limbs()[whip_side];
    }

    pub fn lashEdge(p: Pose, side: usize) [2]V {
        const frame = p.world();
        const points = p.arm(side);
        return .{ frame.point(points[joints - 5]), frame.point(points[joints - 1]) };
    }

    pub fn eye(p: Pose, i: usize) struct { at: V, out: V } {
        const outer = p.world();
        const frame = p.head();
        const e = eyes[i];
        const out = e.normal();
        return .{ .at = outer.point(frame.point(p.shape().cap(e.seat()).add(out.scale(0.16)))), .out = outer.vector(frame.vector(out)).normalize() };
    }

    pub fn muzzle(p: Pose) V {
        return p.world().point(p.head().point(p.shape().cap(v(0, -0.02, 0.84))));
    }

    fn eyePower(p: Pose, i: usize) f32 {
        return @max(0, p.rig.eyes * (1 + 0.08 * @sin(3.7 * p.clock + 2 * number(i))));
    }

    pub const glow_count = eyes.len + 1;

    pub fn glows(p: Pose) [glow_count]Glow {
        var out: [glow_count]Glow = undefined;
        for (0..eyes.len) |i| {
            const e = p.eye(i);
            out[i] = .{ .at = e.at.add(e.out.scale(0.35)), .color = p.eyes, .power = 1.9 * p.eyePower(i), .reach = 6.2, .halo = 0, .casts = false };
        }
        const shard = p.world().point(p.head().point(p.shape().shard(v(0.05, 1.64, 0.65))));
        out[eyes.len] = .{ .at = shard, .color = p.crystal, .power = 5.2 * p.rig.crystal, .reach = 7.5, .halo = 0, .casts = false };
        return out;
    }

    pub fn bounds(p: Pose) paper.Bounds {
        const center = v(0, 5.1, 0);
        var radius: f32 = 5.4;
        const both = p.arms();
        for (both) |points| for (points) |at| {
            radius = @max(radius, at.distance(center) + 0.3);
        };
        for (0..leg_count) |i| radius = @max(radius, p.foot(i).distance(center) + 0.7);
        const top = p.head();
        const s = p.shape();
        for ([_]V{ s.shard(shard_tip), s.cap(v(1.3, 0, 0)), s.cap(v(-1.3, 0, 0)), s.cap(v(0, 0, 1.3)), s.cap(v(0, 0, -1.3)) }) |at| radius = @max(radius, top.point(at).distance(center) + 0.2);
        return .{ .center = p.pos.add(center.scale(p.build.size)), .radius = p.build.size * radius };
    }
};

// Where each arm leaves his trunk, measured from the collar.
const shoulders = [2]V{ v(-0.15, -0.52, 0.02), v(0.15, -0.10, 0.11) };
const arm_girth: f32 = 0.13;

const Mass = [2 + 2 * leg_count]Capsule;
const Capsule = struct {
    a: V,
    b: V,
    ra: f32,
    rb: f32,

    fn outside(c: Capsule, at: V, side: f32, pad: f32) f32 {
        const along = c.b.subtract(c.a);
        const d = at.subtract(c.a);
        const radius = @max(c.ra, c.rb) + pad + 0.16;
        const projected = along.y * along.y + along.z * along.z;
        const t = std.math.clamp((d.y * along.y + d.z * along.z + radius * side * along.x) / @max(0.0001, projected), 0, 1);
        const core = c.a.lerp(c.b, t);
        const y = at.y - core.y;
        const z = at.z - core.z;
        return side * core.x + radius - (y * y + z * z) / (2 * radius);
    }

    fn push(c: Capsule, at: V, pad: f32) V {
        const along = c.b.subtract(c.a);
        const t = std.math.clamp(at.subtract(c.a).dotProduct(along) / @max(0.0001, along.dotProduct(along)), 0, 1);
        const core = c.a.lerp(c.b, t);
        const out = at.subtract(core);
        const clear = lerp(c.ra, c.rb, t) + pad;
        const gap = out.length();
        return if (gap >= clear or gap < 0.0001) at else core.add(out.scale(clear / gap));
    }
};

const throat_width: f32 = 0.275;
// A joined part starts this far inside its neighbor, so facets of either never part at the seam.
const sunk_seam: f32 = 0.78;

const knee_room: f32 = 0.02;
// Passes a limb gets at working clear of what it touches.
const settling = 24;

const Bone = struct {
    a: V,
    b: V,
    c: V,
    girth: f32,
    wither: f32,

    // How closely the leg follows its knee instead of cutting the corner.
    const knee_pull: f32 = 2.8;

    // The knee's share of the leg at this point.
    fn hold(t: f32) f32 {
        const knee = 2 * knee_pull * t * (1 - t);
        return knee / (knee + (1 - t) * (1 - t) + t * t);
    }

    fn at(q: Bone, t: f32) V {
        const low = t * t / (t * t + (1 - t) * (1 - t));
        return q.a.lerp(q.c, low).lerp(q.b, hold(t));
    }

    const Spot = struct { t: f32, at: V, width: f32 };

    // From above the knee down, where two legs can meet.
    fn lower(q: Bone) [7]Spot {
        var out: [7]Spot = undefined;
        for (&out, 4..) |*spot_at, j| {
            const t = number(j) / 10;
            spot_at.* = .{ .t = t, .at = q.at(t), .width = q.width(t) };
        }
        return out;
    }

    fn width(q: Bone, t: f32) f32 {
        const knee = 0.045 * calc.window(t, 0.30, 0.46, 0.50, 0.66);
        return q.girth * (lerp(0.16, throat_width, t * (0.45 + 0.55 * t)) + knee);
    }
};

fn gnarl(seed: usize) V {
    return v(calc.scatter(seed) - 0.5, calc.scatter(seed + 401) - 0.5, calc.scatter(seed + 809) - 0.5);
}

fn dried(p: Pose, color: u24) u24 {
    return wardrobe.blendHex(color, wardrobe.Part.wood.pigment(), 0.92 * p.rig.wither);
}

const rot_tone: u24 = 0x3f3a24;
const bruise: u24 = 0x3d2440;

fn rotted(p: Pose, color: u24) u24 {
    return wardrobe.blendHex(color, rot_tone, 0.86 * p.rig.rot);
}

const number = calc.number;

const Row = struct { y: f32, r: f32, shade: f32 };
const bell = [_]Row{
    .{ .y = -0.14, .r = 0.97, .shade = 0.60 },
    .{ .y = 0.08, .r = 0.92, .shade = 0.84 },
    .{ .y = 0.42, .r = 0.88, .shade = 0.92 },
    .{ .y = 0.80, .r = 0.79, .shade = 1.00 },
    .{ .y = 1.15, .r = 0.63, .shade = 1.08 },
    .{ .y = 1.42, .r = 0.38, .shade = 1.15 },
};
const crown: f32 = 1.58;

fn bellRadius(y: f32) f32 {
    for (bell[1..], bell[0 .. bell.len - 1]) |above, below| {
        if (y <= above.y) return lerp(below.r, above.r, calc.ramp(y, below.y, above.y));
    }
    return lerp(bell[bell.len - 1].r, 0, calc.ramp(y, bell[bell.len - 1].y, crown));
}

fn bellNormal(a: f32, y: f32) V {
    const h = 0.12;
    const slope = (bellRadius(y - h) - bellRadius(y + h)) / (2 * h);
    return v(@sin(a), slope, @cos(a)).normalize();
}

const Eye = struct {
    yaw: f32,
    y: f32,
    size: f32,

    fn seat(e: Eye) V {
        const r = bellRadius(e.y);
        return v(@sin(e.yaw) * r, e.y, @cos(e.yaw) * r);
    }

    fn normal(e: Eye) V {
        return bellNormal(e.yaw, e.y);
    }
};

pub const eyes = [_]Eye{
    .{ .yaw = -0.06, .y = 0.56, .size = 0.138 },
    .{ .yaw = -0.48, .y = 0.19, .size = 0.102 },
    .{ .yaw = 0.40, .y = 0.27, .size = 0.121 },
};

const cap_sides = 18;

// A torn wedge in the rim, always clear of his eyes.
fn torn(i: usize, seed: usize) f32 {
    const at = 3 + @as(usize, @intFromFloat(11.9 * calc.scatter(seed + 23)));
    const second = 3 + (at + 3) % 12;
    return if (i == at) 1 else if (i == second) 0.55 else 0;
}

// How far his breath puffs the cap out at this height.
fn swollen(puff: f32, y: f32) f32 {
    return 0.09 * puff * calc.parabola(calc.ramp(y, -0.6, 1.6));
}

fn capRow(row: Row, puff: f32, j: usize, s: Shape, seed: usize) [cap_sides]V {
    var ring: [cap_sides]V = undefined;
    const hem = 1 - calc.ramp(row.y, bell[0].y, 0.5);
    for (&ring, 0..) |*at, i| {
        const a = (number(i) + 0.5) * tau / cap_sides;
        const turn = tau * calc.scatter(seed) * @as(f32, if (seed == 0) 0 else 1);
        const wave = s.hem * (0.085 * @sin(5 * a + 0.7 + turn) + 0.06 * @sin(3 * a + turn) + 0.05 * (calc.scatter(seed + 7 * i + 3) - 0.5));
        const lump = 0.10 * (calc.scatter(seed + i + 41 * j) - 0.5);
        const r = row.r * (1 + swollen(puff, row.y) + hem * 0.7 * wave + lump);
        const rip = torn(i, seed) * @as(f32, switch (j) {
            0 => 0.46,
            1 => 0.30,
            else => 0,
        });
        at.* = s.cap(v(@sin(a) * r, row.y + hem * wave + rip + 0.05 * puff * row.y, @cos(a) * r));
    }
    return ring;
}

// Bruised and faded patches that spread as he rots.
fn mottle(p: Pose, color: u24, a: f32, y: f32, seed: usize) u24 {
    const turn = tau * calc.scatter(seed + 5);
    const patch = @sin(2 * a + 1.3 + turn) * @sin(2.6 * y + a + 0.4) + 0.25 * @sin(5 * a + 4 * y);
    const faded = wardrobe.blendHex(color, 0x7d6a3c, 0.40 * calc.ease(patch, 0.20, 0.90));
    const bruised = wardrobe.blendHex(faded, bruise, 0.46 * calc.ease(-patch, 0.20, 0.90));
    return rotted(p, bruised);
}

fn cap(fig: Figure, p: Pose) void {
    const skin = wardrobe.Part.neruj_cap.pigment();
    const flesh = fig.painted(.neruj_cap);
    const puff = p.rig.puff;
    const s = p.shape();
    const seed: usize = fig.map.seed;
    var below = capRow(bell[0], puff, 0, s, seed);
    const hem = below;
    for (bell[1..], 1..) |row, j| {
        const ring = capRow(row, puff, j, s, seed);
        for (0..cap_sides) |i| {
            const k = (i + 1) % cap_sides;
            const facets = [_]struct { [3]V, f32, f32 }{ .{ .{ below[i], below[k], ring[k] }, 1.17, 0.33 }, .{ .{ below[i], ring[k], ring[i] }, 0.83, 0.67 } };
            for (facets, 0..) |facet, half| {
                const corners, const across, const above = facet;
                const stained = mottle(p, skin, (number(i) + across) * tau / cap_sides, lerp(bell[j - 1].y, row.y, above), seed);
                flesh.tri(corners[0], corners[1], corners[2], tone(stained, row.shade * fig.map.worn(61 * j + 2 * i + half, 0.22)));
            }
        }
        below = ring;
    }
    for (0..cap_sides) |i| flesh.tri(below[i], below[(i + 1) % cap_sides], s.cap(v(0.02, crown + 0.05 * puff, -0.02)), tone(rotted(p, skin), 1.2 * fig.map.worn(500 + i, 0.2)));
    gills(fig, &hem, p);
    spots(fig, p);
}

fn gills(fig: Figure, hem: *const [cap_sides]V, p: Pose) void {
    const s = p.shape();
    const pigment = rotted(p, wardrobe.Part.neruj_gills.pigment());
    const under = fig.painted(.neruj_gills);
    const fins = 2 * cap_sides;
    const throat = paper.ring(fins, s.cap(v(0, 0.24, 0)), 0.34 * s.wide, 0.34 * s.wide);
    for (0..cap_sides) |i| {
        const k = (i + 1) % cap_sides;
        const a = hem[i];
        const b = hem[k];
        const middle = a.lerp(b, 0.5);
        const inner = [3]V{ nearest(&throat, a), nearest(&throat, middle), nearest(&throat, b) };
        const ridge = middle.lerp(inner[1], 0.45).subtract(up.scale(0.10));
        under.tri(b, middle, ridge, tone(pigment, 0.74));
        under.tri(middle, a, ridge, tone(pigment, 0.95));
        under.quad(b, ridge, inner[1], inner[2], tone(pigment, 0.50));
        under.quad(ridge, a, inner[0], inner[1], tone(pigment, 0.68));
    }
    under.fanReversed(s.cap(v(0, 0.30, 0)), &throat, tone(pigment, 0.42));
}

fn nearest(points: []const V, at: V) V {
    var best = points[0];
    for (points[1..]) |q| {
        if (calc.distSquaredXZ(q, at) < calc.distSquaredXZ(best, at)) best = q;
    }
    return best;
}

fn spot(fig: Figure, at: V, out: V, size: f32, seed: usize, pigment: u24) void {
    const count = 6;
    const axes = paper.basis(out, up, 0.95);
    const wart = fig.painted(.neruj_spots);
    const base = paper.section(count, at.subtract(out.scale(0.35 * size)), axes.x, axes.y, 1.15 * size, 1.15 * size * lerp(0.8, 1.2, calc.scatter(seed)));
    const lean = axes.x.scale(0.3 * size * (calc.scatter(seed + 3) - 0.5));
    const top = paper.section(count, at.add(out.scale(0.42 * size)).add(lean), axes.x, axes.y, 0.72 * size, 0.72 * size);
    wart.join(&base, &top, tone(pigment, 0.74));
    wart.fan(at.add(out.scale(0.68 * size)).add(lean), &top, tone(pigment, 0.94));
}

const Fed = struct {
    fig: Figure,
    p: Pose,

    fn skin(q: Fed) u24 {
        return dried(q.p, wardrobe.blendHex(wardrobe.Part.neruj_cap.pigment(), 0x8a5a34, 0.4));
    }

    fn gill(q: Fed) u24 {
        return dried(q.p, wardrobe.Part.neruj_gills.pigment());
    }

    // Brackets stacked up his side, pale at the lip.
    fn brackets(q: Fed, at: V, out: V, size: f32, seed: usize) void {
        const tiers = [_]struct { rise: f32, aside: f32, size: f32 }{
            .{ .rise = 0, .aside = 0, .size = 1 },
            .{ .rise = 0.62, .aside = 0.28, .size = 0.74 },
            .{ .rise = -0.52, .aside = -0.24, .size = 0.62 },
        };
        const across = up.crossProduct(out).normalize();
        for (tiers, 0..) |tier, i| {
            const twist = 0.5 * (calc.scatter(seed + i) - 0.5);
            const ahead = out.add(across.scale(twist)).normalize();
            q.bracket(at.add(up.scale(tier.rise * size)).add(across.scale(tier.aside * size)), ahead, tier.size * size, seed + 19 * i);
        }
    }

    fn bracket(q: Fed, at: V, out: V, size: f32, seed: usize) void {
        const count = 7;
        const across = up.crossProduct(out).normalize();
        const root = at.subtract(out.scale(0.55 * size));
        const hide = q.fig.painted(.neruj_cap);
        const lip = q.fig.painted(.neruj_flesh);
        const cream = dried(q.p, wardrobe.Part.neruj_flesh.pigment());
        var inner: [count]V = undefined;
        var ring: [count]V = undefined;
        var edge: [count]V = undefined;
        for (0..count) |i| {
            const a = lerp(-1.75, 1.75, number(i) / (count - 1));
            const ripple = 1 + 0.20 * (calc.scatter(seed + 7 * i) - 0.5);
            const way = across.scale(@sin(a)).add(out.scale(@cos(a)));
            inner[i] = at.add(way.scale(0.52 * size * ripple)).add(up.scale(0.19 * size));
            ring[i] = at.add(way.scale(0.86 * size * ripple)).add(up.scale(0.09 * size * ripple));
            edge[i] = at.add(way.scale(size * ripple)).subtract(up.scale(0.05 * size));
        }
        const crest = root.add(up.scale(0.34 * size));
        const belly = root.subtract(up.scale(0.42 * size));
        for (0..count - 1) |i| {
            const k = i + 1;
            const grain = q.fig.map.worn(seed + 3 * i, 0.24);
            hide.tri(crest, inner[i], inner[k], tone(q.skin(), 0.84 * grain));
            hide.quad(inner[i], ring[i], ring[k], inner[k], tone(q.skin(), 1.20 * grain));
            lip.quad(ring[i], edge[i], edge[k], ring[k], tone(cream, 1.04 * grain));
            q.fig.painted(.neruj_gills).tri(belly, edge[k], edge[i], tone(q.gill(), 0.74 * grain));
        }
    }
};

fn crowded(at: V, size: f32, recipe: Recipe, seed: usize) bool {
    const s = Shape.of(recipe);
    for (eyes) |e| if (at.distance(e.seat()) < rim_width * s.eyes * e.size + 2 * size) return true;
    if (at.y < 0.62) for (0..cap_sides) |i| {
        const a = (number(i) + 0.5) * tau / cap_sides;
        if (torn(i, seed) > 0 and at.distance(v(@sin(a) * bellRadius(at.y), at.y, @cos(a) * bellRadius(at.y))) < 0.24 + size) return true;
    };
    const cluster = Cluster.of(s);
    const seat = s.cap(at);
    for (spires) |spire| {
        const width = cluster.size * spire.rows[spire.rows.len - 1].w;
        const room = Capsule{ .a = cluster.point(spire.root), .b = cluster.point(spire.tip), .ra = width, .rb = width };
        if (room.push(seat, size).distance(seat) > 0) return true;
    }
    return false;
}

fn spots(fig: Figure, p: Pose) void {
    const s = p.shape();
    const puff = p.rig.puff;
    const pigment = rotted(p, wardrobe.Part.neruj_spots.pigment());
    const columns: usize = switch (p.recipe.spots) {
        .sparse => 3,
        .rows => 4,
        .dense => 7,
    };
    const own: usize = fig.map.seed;
    const rise = [2]f32{ 0.16, 1.22 };
    for (0..columns) |c| {
        var yaw = (number(c) + 0.5 + 0.4 * (calc.scatter(own + c + 7) - 0.5)) * tau / number(columns);
        var y = rise[0] + 0.14 * calc.scatter(own + c + 31);
        var j: usize = 0;
        while (y < rise[1]) : (j += 1) {
            const seed = own + 17 * c + j;
            const size = lerp(0.128, 0.052, calc.ramp(y, rise[0], rise[1])) * lerp(0.82, 1.12, calc.scatter(seed + 5));
            const r = bellRadius(y);
            const at = v(@sin(yaw) * r, y, @cos(yaw) * r);
            if (!crowded(at, size, p.recipe, own)) {
                const swell = 1 + swollen(puff, y);
                spot(fig, s.cap(v(at.x * swell, y, at.z * swell)), bellNormal(yaw, y), size, seed, pigment);
            }
            y += 1.75 * size;
            yaw += 0.10 * (calc.scatter(seed) - 0.5);
        }
    }
}

const rim_width: f32 = 1.24;

fn eyeball(fig: Figure, p: Pose, i: usize) void {
    const count = 10;
    const s = p.shape();
    var e = eyes[i];
    const power = p.eyePower(i);
    const out = e.normal();
    const axes = paper.basis(out, up, 0.95);
    const at = s.cap(e.seat());
    e.size *= s.eyes;
    const socket = fig.painted(.neruj_gills);
    const rim = wardrobe.Part.neruj_gills.pigment();
    const lit = if (power > 0.02) fig.banded(wardrobe.eye_glow_band) else fig.plain();
    const shine = calc.ramp(power, 0, 1);
    const hot = calc.ramp(power, 1, 3);
    const color = wardrobe.blendHex(tone(p.eyes, lerp(0.20, 0.92, shine)), 0xfff3cf, 0.65 * hot);
    const back = paper.section(count, at.subtract(out.scale(0.06)), axes.x, axes.y, rim_width * e.size, rim_width * e.size);
    const edge = paper.section(count, at.add(out.scale(0.08)), axes.x, axes.y, 1.08 * e.size, 1.08 * e.size);
    const bulge = paper.section(count, at.add(out.scale(0.07)), axes.x, axes.y, 0.94 * e.size, 0.94 * e.size);
    const dome = paper.section(count, at.add(out.scale(0.07 + 0.55 * e.size)), axes.x, axes.y, 0.58 * e.size, 0.58 * e.size);
    socket.join(&back, &edge, tone(rim, 0.62));
    socket.join(&edge, &bulge, tone(rim, 0.40));
    lit.join(&bulge, &dome, tone(color, 0.80));
    lit.fan(at.add(out.scale(0.07 + 0.74 * e.size)), &dome, color);
}

const shard_bottom = v(0.02, 0.68, 0.34);
const shard_tip = v(-0.14, 2.24, 0.04);

// The cluster as drawn from the front, its root at zero and the tallest point one unit up.
const Spire = struct {
    const Girdle = struct { at: V, w: f32, d: f32, notch: f32 = 0, rise: f32 = 0 };
    facets: usize,
    root: V,
    rows: []const Girdle,
    tip: V,
};
const spires = [_]Spire{
    .{ .facets = 6, .root = v(0.008, 0, 0), .rows = &.{
        .{ .at = v(0.006, 0.10, 0), .w = 0.055, .d = 0.050 },
        .{ .at = v(0.004, 0.28, 0), .w = 0.135, .d = 0.120 },
        .{ .at = v(0.000, 0.50, 0), .w = 0.165, .d = 0.145 },
        .{ .at = v(-0.005, 0.78, 0), .w = 0.180, .d = 0.155, .notch = 0.105, .rise = -0.10 },
    }, .tip = v(-0.034, 1, 0) },
    .{ .facets = 6, .root = v(-0.01, 0.13, 0.02), .rows = &.{
        .{ .at = v(-0.10, 0.27, 0.04), .w = 0.070, .d = 0.065 },
        .{ .at = v(-0.19, 0.42, 0.04), .w = 0.088, .d = 0.080 },
        .{ .at = v(-0.24, 0.56, 0.04), .w = 0.088, .d = 0.080, .notch = 0.045, .rise = -0.5 },
        .{ .at = v(-0.232, 0.635, 0.03), .w = 0.066, .d = 0.012, .rise = -0.8 },
    }, .tip = v(-0.232, 0.636, 0.03) },
    .{ .facets = 4, .root = v(0.02, 0.17, 0.03), .rows = &.{
        .{ .at = v(0.115, 0.33, 0.09), .w = 0.088, .d = 0.075 },
    }, .tip = v(0.262, 0.56, 0.11) },
    .{ .facets = 4, .root = v(0, 0.13, 0.03), .rows = &.{
        .{ .at = v(-0.10, 0.225, 0.10), .w = 0.052, .d = 0.050 },
    }, .tip = v(-0.27, 0.31, 0.15) },
    .{ .facets = 4, .root = v(0, 0.10, 0.03), .rows = &.{
        .{ .at = v(0.08, 0.165, 0.09), .w = 0.050, .d = 0.046 },
    }, .tip = v(0.205, 0.22, 0.14) },
    .{ .facets = 4, .root = v(0.005, 0.06, 0.02), .rows = &.{
        .{ .at = v(-0.05, 0.115, 0.08), .w = 0.038, .d = 0.036 },
    }, .tip = v(-0.14, 0.165, 0.12) },
    .{ .facets = 4, .root = v(0.006, 0.03, 0.02), .rows = &.{
        .{ .at = v(0.042, 0.07, 0.06), .w = 0.032, .d = 0.030 },
    }, .tip = v(0.10, 0.10, 0.09) },
};

const Cluster = struct {
    frame: paper.Frame,
    size: f32,

    fn of(s: Shape) Cluster {
        const root = s.shard(shard_bottom);
        const along = s.shard(shard_tip).subtract(root);
        const y = along.normalize();
        const x = y.crossProduct(v(0, 0, 1)).normalize();
        return .{ .frame = .{ .origin = root, .x = x, .y = y, .z = x.crossProduct(y) }, .size = along.length() };
    }

    fn point(c: Cluster, at: V) V {
        return c.frame.point(at.scale(c.size));
    }
};

fn grow(fig: Figure, cluster: Cluster, spire: Spire, color: u24, level: f32, seed: usize) void {
    const most = 6;
    const n = spire.facets;
    const y = spire.tip.subtract(spire.root).normalize();
    const x = y.crossProduct(v(0, 0, 1)).normalize();
    const z = x.crossProduct(y);
    var below: [most]V = @splat(cluster.point(spire.root));
    for (spire.rows, 0..) |row, j| {
        var ring: [most]V = undefined;
        for (ring[0..n], 0..) |*at, i| {
            const a = number(i) * tau / number(n);
            const across = row.w * @sin(a);
            const lift = row.rise * across - if (i == 0) row.notch else 0;
            at.* = cluster.point(row.at.add(x.scale(across)).add(z.scale(row.d * @cos(a))).add(y.scale(lift)));
        }
        for (0..n) |i| {
            const k = (i + 1) % n;
            const pigment = tone(color, level * facetShade(seed + i) * lerp(0.80, 1.08, number(j) / number(spire.rows.len)));
            if (j == 0) fig.tri(below[i], ring[k], ring[i], pigment) else fig.quad(below[i], below[k], ring[k], ring[i], pigment);
        }
        below = ring;
    }
    const point = cluster.point(spire.tip);
    for (0..n) |i| fig.tri(below[i], below[(i + 1) % n], point, tone(color, 1.22 * level * facetShade(seed + i + 3)));
}

fn facetShade(i: usize) f32 {
    const shades = [_]f32{ 1.20, 0.86, 1.02, 0.70, 1.08, 0.78 };
    return shades[i % shades.len];
}

fn gem(fig: Figure, p: Pose) void {
    const lit = if (p.rig.crystal > 0.02) fig.banded(wardrobe.eye_glow_band) else fig.plain();
    const level = 0.50 + 0.42 * calc.ramp(p.rig.crystal, 0, 1.2);
    const cluster = Cluster.of(p.shape());
    for (spires, 0..) |spire, i| grow(lit, cluster, spire, p.crystal, level, i);
}

fn stalk(fig: Figure, p: Pose) void {
    const pigment = dried(p, wardrobe.Part.neruj_flesh.pigment());
    const strands = 9;
    const rows = 6;
    const skin = fig.painted(.neruj_flesh);
    const root = p.torso().point(v(0.05, p.shape().torso - 0.18, 0.08));
    const top = p.perch();
    const crownward = top.point(v(0, lerp(0.30, 0.10, p.rig.wither), 0));
    const middle = root.lerp(crownward, 0.5).add(p.torso().y.scale(0.10));
    const from = p.torso();
    const brittle = lerp(1, 0.16, p.rig.wither);
    var below: [2 * strands]V = undefined;
    for (0..rows) |j| {
        const t = number(j) / (rows - 1);
        const at = root.lerp(middle, t).lerp(middle.lerp(crownward, t), t);
        const x = from.x.lerp(top.x, t).normalize();
        const z = from.z.lerp(top.z, t).normalize();
        const r = lerp(0.15, 0.44 * brittle, t);
        var ring = paper.section(2 * strands, at, x, z.negate(), r, r);
        for (&ring, 0..) |*point, i| {
            const pull = if (i % 2 == 1) lerp(0.80, 0.90, calc.scatter(i + 640)) else lerp(0.86, 1.12, calc.scatter(i + 3 * j + 660));
            point.* = at.lerp(point.*, pull);
        }
        if (j > 0) for (0..ring.len) |i| {
            const k = (i + 1) % ring.len;
            const shade: f32 = if (i % 2 == 0) 0.96 else 0.66;
            skin.quad(below[i], below[k], ring[k], ring[i], tone(pigment, shade * lerp(1, 0.6, t) * fig.map.worn(700 + i, 0.2)));
        };
        below = ring;
    }
    skin.fan(crownward.add(top.y.scale(0.22 * p.rig.wither)), &below, tone(pigment, 0.6));
}

const Flank = struct { t: f32, x: f32 = 0, z: f32 = 0, w: f32, h: f32, shade: f32 };

// Sagging folds over a gaunt frame, bent off true.
const flanks = [_]Flank{
    .{ .t = -0.16, .w = 0.12, .h = 0.11, .shade = 0.62 },
    .{ .t = -0.05, .w = 0.23, .h = 0.17, .shade = 0.80 },
    .{ .t = 0.10, .x = -0.03, .z = 0.05, .w = 0.255, .h = 0.225, .shade = 0.96 },
    .{ .t = 0.22, .x = -0.03, .z = 0.05, .w = 0.225, .h = 0.20, .shade = 0.80 },
    .{ .t = 0.27, .x = -0.02, .z = 0.02, .w = 0.17, .h = 0.15, .shade = 0.64 },
    .{ .t = 0.40, .x = 0.02, .z = 0.01, .w = 0.20, .h = 0.175, .shade = 0.98 },
    .{ .t = 0.51, .x = 0.04, .z = 0, .w = 0.15, .h = 0.135, .shade = 0.68 },
    .{ .t = 0.66, .x = 0.05, .z = 0.02, .w = 0.185, .h = 0.16, .shade = 1.00 },
    .{ .t = 0.82, .x = 0.05, .z = 0.05, .w = 0.215, .h = 0.165, .shade = 1.06 },
    .{ .t = 0.95, .x = 0.05, .z = 0.09, .w = 0.18, .h = 0.15, .shade = 1.02 },
    .{ .t = 1.03, .x = 0.05, .z = 0.10, .w = 0.13, .h = 0.13, .shade = 0.94 },
};

const Perch = struct { at: V, out: V };

fn flank(t: f32, yaw: f32, s: Shape) Perch {
    const last = for (1..flanks.len) |i| {
        if (t <= flanks[i].t) break i;
    } else flanks.len - 1;
    const a = flanks[last - 1];
    const b = flanks[last];
    const u = calc.ramp(t, a.t, b.t);
    const out = v(@sin(yaw), 0, @cos(yaw));
    const x = lerp(a.x, b.x, u) + lerp(a.w, b.w, u) * out.x;
    const z = lerp(a.z, b.z, u) + lerp(a.h, b.h, u) * out.z;
    return .{ .at = v(x * s.trunk, t * s.torso, z * s.trunk), .out = out };
}

const Growth = struct { t: f32, yaw: f32, size: f32 };
// Shelves up his trunk, clear of his neck. A crowded one carries them all.
const shelves = [_]Growth{
    .{ .t = 0.30, .yaw = -1.9, .size = 0.30 },
    .{ .t = 0.62, .yaw = 1.5, .size = 0.25 },
    .{ .t = 0.46, .yaw = 2.9, .size = 0.27 },
    .{ .t = 0.12, .yaw = 0.7, .size = 0.23 },
    .{ .t = 0.70, .yaw = -1.2, .size = 0.20 },
};
const LegShelf = struct { leg: usize, t: f32, out: V, size: f32 };
const leg_shelves = [_]LegShelf{
    .{ .leg = 1, .t = 0.30, .out = v(1, 0.1, 0.35), .size = 0.34 },
    .{ .leg = 0, .t = 0.72, .out = v(-1, 0.1, 0.3), .size = 0.36 },
    .{ .leg = 2, .t = 0.52, .out = v(0.4, 0.1, -1), .size = 0.34 },
    .{ .leg = 1, .t = 0.80, .out = v(0.5, 0.1, 1), .size = 0.30 },
    .{ .leg = 0, .t = 0.24, .out = v(-0.6, 0.1, -1), .size = 0.28 },
};

fn shelved(comptime T: type, all: []const T, recipe: Recipe) []const T {
    return all[0..switch (recipe.growths) {
        .bare => 0,
        .clustered => 3,
        .crowded => all.len,
    }];
}

fn trunk(fig: Figure, p: Pose) void {
    const s = p.shape();
    const pigment = dried(p, wardrobe.Part.neruj_flesh.pigment());
    const frame = p.torso();
    const body = model.framed(fig, frame);
    var slices: [flanks.len]model.Slice = undefined;
    for (&slices, flanks, 0..) |*slice, f, i| {
        const bent = gnarl(930 + i).scale(0.16 * p.rig.wither);
        slice.* = .{ .at = v(f.x * s.trunk + bent.x, f.t * s.torso, f.z * s.trunk + bent.z), .w = f.w * s.trunk, .h = f.h * s.trunk, .shade = f.shade };
    }
    model.loft(body.painted(.neruj_flesh), &slices, v(0, 0, 1), 9, pigment, 210, 0.16 + 0.22 * p.rig.wither);
    const fed = Fed{ .fig = body, .p = p };
    for (shelved(Growth, &shelves, p.recipe), 0..) |shelf, i| {
        const on = flank(shelf.t, shelf.yaw, s);
        fed.brackets(on.at, on.out, shelf.size, 33 + 100 * i);
    }
    if (p.rig.wither > 0) for ([_]Growth{ .{ .t = 0.34, .yaw = 1.2, .size = 0.62 }, .{ .t = 0.55, .yaw = -1.7, .size = 0.46 }, .{ .t = 0.80, .yaw = 2.6, .size = 0.70 }, .{ .t = 1.0, .yaw = 0.4, .size = 0.50 } }, 0..) |b, i| {
        const on = flank(b.t, b.yaw, s);
        twig(body, p, on.at, on.out.add(up.scale(0.9)), b.size, 960 + i);
    };
}

fn twig(fig: Figure, p: Pose, at: V, along: V, length: f32, seed: usize) void {
    const count = 4;
    const grown = length * calc.ease(p.rig.wither, 0.35, 1);
    const out = along.normalize();
    const axes = paper.basis(out, up, 0.95);
    const bark = fig.painted(.neruj_flesh);
    const pigment = dried(p, wardrobe.Part.neruj_flesh.pigment());
    const elbow = at.add(out.scale(0.5 * grown)).add(gnarl(seed).scale(0.35 * grown));
    const base = paper.section(count, at.subtract(out.scale(0.06)), axes.x, axes.y, 0.09 * grown, 0.09 * grown);
    const knot = paper.section(count, elbow, axes.x, axes.y, 0.055 * grown, 0.055 * grown);
    bark.join(&base, &knot, tone(pigment, 0.82));
    bark.fan(at.add(out.scale(grown)).add(gnarl(seed + 7).scale(0.4 * grown)), &knot, tone(pigment, 1.02));
}

const slack: f32 = 2.4;

fn limb(fig: Figure, p: Pose, i: usize, points: [Pose.joints]V) void {
    const salt = 400 + 60 * i;
    const pigment = dried(p, wardrobe.Part.neruj_flesh.pigment());
    var length: f32 = 0;
    for (points[1..], points[0 .. points.len - 1]) |b, a| length += a.distance(b);
    const thin = p.shape().arms * @min(1, @sqrt(slack / length));
    var slices: [Pose.joints + 2]model.Slice = undefined;
    const arm = slices[1..];
    for (arm[0..points.len], points, 0..) |*slice, at, j| {
        const t = number(j) / (Pose.joints - 1);
        const knot = 0.022 * calc.window(t, 0.34, 0.48, 0.52, 0.68);
        const r = thin * (lerp(0.112, lerp(0.094, 0.034, p.rig.wither), t) + knot) * (1 + 0.26 * (calc.scatter(salt + j) - 0.5));
        slice.* = .{ .at = at, .w = r, .h = r, .shade = lerp(1.05, 0.82, t) };
    }
    const end = points[points.len - 1];
    const along = end.subtract(points[points.len - 2]).normalize();
    const r = arm[points.len - 1].w;
    arm[points.len] = .{ .at = end.add(along.scale(0.7 * r)), .w = 0.58 * r, .h = 0.58 * r, .shade = 0.82 };
    const socket = 0.9 * arm[0].w;
    slices[0] = .{ .at = p.torso().point(v(0.05, p.shape().torso + shoulders[i].y - 0.10, 0.05)), .w = socket, .h = socket, .shade = 0.96 };
    model.limb(fig.painted(.neruj_flesh), &slices, v(0.12, 0.1, 1).normalize(), 7, pigment, salt, 0.16);
    if (p.rig.wither > 0) for ([_]usize{ 4, 6, 8, 9 }) |j| {
        const out = points[j].subtract(points[j - 1]).normalize();
        twig(fig, p, points[j], out.add(gnarl(salt + 31 * j).scale(2.6)), lerp(0.62, 0.34, number(j) / 9), salt + 17 * j);
    };
}

fn leg(fig: Figure, p: Pose, i: usize, curve: Bone) void {
    const pigment = dried(p, wardrobe.Part.neruj_flesh.pigment());
    const sole = p.sole(i);
    const bends = 9;
    var slices: [bends + 2]model.Slice = undefined;
    const socket = 0.8 * curve.width(0);
    slices[0] = .{ .at = p.torso().point(direction(i).scale(0.05).add(v(0, uneven_legs[i].root.y + 0.30, 0))), .w = socket, .h = socket, .shade = 0.96 };
    slices[bends + 1] = .{ .at = sole.point(v(0, ankle - 0.16, 0)), .w = curve.girth * throat_width, .h = curve.girth * throat_width, .shade = 0.84 };
    for (slices[1 .. bends + 1], 0..) |*slice, j| {
        const t = number(j) / (bends - 1);
        const lump = 1 + 0.16 * (1 - t) * (calc.scatter(330 + 40 * i + j) - 0.5);
        const bent = gnarl(970 + 17 * i + j).scale(0.34 * p.rig.wither * calc.parabola(t));
        slice.* = .{ .at = curve.at(t).add(bent), .w = lump * curve.width(t), .h = lump * curve.width(t), .shade = lerp(1.04, 0.80, t) };
    }
    model.limb(fig.painted(.neruj_flesh), &slices, direction(i).add(v(0.1, 0.1, 0.2)).normalize(), 8, pigment, 300 + 40 * i, 0.12);
    const fed = Fed{ .fig = fig, .p = p };
    for (shelved(LegShelf, &leg_shelves, p.recipe), 0..) |shelf, k| {
        if (shelf.leg != i) continue;
        const along = curve.at(shelf.t + 0.02).subtract(curve.at(shelf.t - 0.02)).normalize();
        const out = paper.orthogonal(shelf.out, along);
        fed.brackets(curve.at(shelf.t).add(out.scale(0.9 * curve.width(shelf.t))), out, shelf.size, 870 + 100 * k);
    }
    var hem = sole;
    hem.x = hem.x.scale(curve.girth);
    hem.z = hem.z.scale(curve.girth);
    hoof(model.framed(fig, hem), p, i);
}

fn hoof(fig: Figure, p: Pose, i: usize) void {
    const teeth = 9;
    const count = 2 * teeth;
    const flesh = dried(p, wardrobe.Part.neruj_flesh.pigment());
    const fringe = dried(p, wardrobe.Part.neruj_fringe.pigment());
    const skin = fig.painted(.neruj_flesh);
    const frill = fig.painted(.neruj_fringe);
    const throat = paper.ring(count, v(0, ankle, 0), sunk_seam * throat_width, sunk_seam * throat_width);
    const flare = paper.ring(count, v(0, 0.46, 0.01), 0.325, 0.325);
    var hem: [count]V = undefined;
    var tuck: [count]V = undefined;
    var lace: [count]V = undefined;
    var sole: [count]V = undefined;
    const spread = paper.ring(count, v(0, 0, 0.03), 1, 1);
    for (0..count) |k| {
        const point = k % 2 == 0;
        const ragged = calc.scatter(31 * i + k);
        const out = v(spread[k].x, 0, spread[k].z - 0.03);
        hem[k] = out.scale(if (point) 0.42 + 0.09 * ragged else 0.345).add(v(0, if (point) 0.07 + 0.17 * ragged else 0.38, 0.02));
        tuck[k] = out.scale(0.29).add(v(0, 0.30, 0.02));
        lace[k] = out.scale(if (point) 0.42 else 0.50 + 0.05 * ragged).add(v(0, if (point) 0.10 else 0.055, 0.03));
        sole[k] = out.scale(if (point) 0.36 else 0.44).add(v(0, 0, 0.03));
    }
    for (0..count) |k| {
        const n = (k + 1) % count;
        const grain = fig.map.worn(900 + 19 * i + k, 0.2);
        skin.quad(throat[k], throat[n], flare[n], flare[k], tone(flesh, 0.86 * grain));
        skin.quad(flare[k], flare[n], hem[n], hem[k], tone(flesh, (if (k % 2 == 0) @as(f32, 1.02) else 0.78) * grain));
        frill.quad(hem[k], hem[n], tuck[n], tuck[k], tone(fringe, 0.40));
        frill.quad(tuck[k], tuck[n], lace[n], lace[k], tone(fringe, (if (k % 2 == 0) @as(f32, 1.04) else 0.70) * grain));
        frill.quad(lace[k], lace[n], sole[n], sole[k], tone(fringe, 0.56));
    }
    frill.fan(v(0, 0, 0.03), &sole, tone(fringe, 0.42));
}

fn emit(p: Pose, flash: bool, mesh: *paper.Mesh) void {
    const fig = Figure{ .mesh = mesh, .map = .{ .frame = p.world(), .seed = @as(u32, @truncate(p.build.seed)) +% p.recipe.seed_variation, .facet_contrast = 0.74 }, .flash = flash, .fitting = p.fitting };
    const legs = p.legs();
    const body = p.mass(&legs);
    for (legs, 0..) |bone, i| leg(fig, p, i, bone);
    trunk(fig, p);
    for (0..2) |i| limb(fig, p, i, p.reaching(i, &body));
    stalk(fig, p);
    const top = model.framed(fig, p.head());
    cap(top, p);
    for (0..eyes.len) |i| eyeball(top, p, i);
    gem(top, p);
}

pub fn dress(p: Pose, flash: bool, mesh: *paper.Mesh) void {
    emit(p, flash, mesh.start());
    var still = p.still();
    still.rig.eyes = p.rig.eyes;
    still.rig.crystal = p.rig.crystal;
    still.rig.wither = p.rig.wither;
    still.clock = p.clock;
    emit(still, flash, paper.restLayout());
    paper.drape(mesh);
}
