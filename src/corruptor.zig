const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const foes = @import("foe.zig");
const fx = @import("fx.zig");
const model = @import("creature_figure.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");
const sim_time = @import("sim_time.zig");
const tick = sim_time.tick;
const V = rl.Vector3;
const v = V.init;
const tau = std.math.tau;
const up = v(0, 1, 0);
const tone = paper.tintHex;
const skin = wardrobe.Part.corruptor_skin.pigment();

pub const marks = paper.Marks{ .bar = 3.95, .lock = 2.18 };
pub const girth = 1.21;
pub const poison_dose = 0.42;
pub const pulse = foes.Blow{ .trigger = 4.6, .reach = 4.6, .tell = 1.22, .recover = 2.38, .damage_type = .chaos, .damage = 60, .lunge = 0, .swipe = false };
const flight: f32 = 0.92;
const tail: f32 = 0.32;
const deflation = 0.88;
const breath_rate = 2.45;
const pressure_release = 0.52;
const root_count = 6;

const number = calc.number;

const Limb = struct { yaw: f32, reach: f32, knee: f32, girth: f32, sway: f32 };

const limbs = [root_count]Limb{
    .{ .yaw = 0.44, .reach = 1.72, .knee = 0.38, .girth = 1.00, .sway = 0.30 },
    .{ .yaw = 1.63, .reach = 1.46, .knee = 0.74, .girth = 0.84, .sway = -0.34 },
    .{ .yaw = 2.47, .reach = 1.92, .knee = 0.12, .girth = 1.12, .sway = 0.22 },
    .{ .yaw = 3.72, .reach = 1.55, .knee = 0.60, .girth = 0.90, .sway = 0.38 },
    .{ .yaw = 4.58, .reach = 1.84, .knee = 0.22, .girth = 1.06, .sway = -0.25 },
    .{ .yaw = 5.86, .reach = 1.56, .knee = 0.44, .girth = 0.74, .sway = -0.32 },
};

fn foot(i: usize) V {
    return calc.heading(limbs[i].yaw, 0).scale(limbs[i].reach);
}

pub const Ring = struct {
    age: f32,
    shown: f32 = 1,

    const edge: f32 = 0.20;

    pub fn radius(r: Ring) f32 {
        return std.math.lerp(girth, pulse.reach, calc.ramp(r.age, 0, flight));
    }

    pub fn opacity(r: Ring) f32 {
        return r.shown * calc.ease(r.age, 0, 0.09) * (1 - calc.ease(r.age, flight - 0.04, flight + tail));
    }

    pub const count = 76;
    pub const Puff = struct { at: V, width: f32, mote: V, size: f32 };

    pub fn puff(r: Ring, origin: V, i: usize) Puff {
        const t = r.age / (flight + tail);
        const seed = calc.scatter(17 * i + 37);
        const drift = calc.scatter(i + 193);
        const angle = tau * (number(i) + 0.52 * drift) / count + t * 0.08;
        const dir = v(@sin(angle), 0, @cos(angle));
        const high = 0.32 + 0.45 * seed + 0.66 * t * t * drift;
        const at = origin.add(dir.scale(r.radius() + 0.42 * (drift - 0.5))).add(up.scale(high));
        const loft = @sin(t * 4.4 + 8 * seed);
        return .{
            .at = at,
            .width = (0.31 + 0.33 * calc.scatter(i + 731)) * (0.72 + 0.72 * t),
            .mote = at.add(dir.scale(0.35 * loft)).add(up.scale(0.19 + 0.34 * loft)),
            .size = 0.024 + 0.039 * seed,
        };
    }
};

const Gas = struct {
    pressure: f32 = 0,
    ring: ?Ring = null,

    fn of(f: *const foes.Foe) Gas {
        var gas = if (f.pulse_cut) |cut| cut.fading() else Gas{};
        if (f.state == .windup) gas.pressure = @max(gas.pressure, calc.ease(f.attackProgress(), 0, 1));
        if (f.state == .recover) {
            const since = pulse.recover - f.recoverLeft();
            gas.pressure = 1 - calc.ease(since, 0, pressure_release);
            const age = since + (f.slain orelse 0);
            gas.ring = if (age < flight + tail) .{ .age = age } else null;
        }
        return gas;
    }
};

pub const Cut = struct {
    gas: Gas,
    age: f32 = 0,

    pub const vanish = @max(pressure_release, tail);

    fn fading(cut: Cut) Gas {
        var gas = cut.gas;
        gas.pressure *= 1 - calc.ease(cut.age, 0, pressure_release);
        if (gas.ring) |*ring| {
            ring.age += cut.age;
            ring.shown *= 1 - calc.ease(cut.age, 0, tail);
        }
        return gas;
    }
};

pub fn breakOff(f: *foes.Foe) void {
    if (f.state == .windup or f.state == .recover) f.pulse_cut = .{ .gas = .of(f) };
}

pub fn advance(f: *foes.Foe, prey: @import("foe_ai.zig").Prey, area: *arena.Arena, effects: *fx.Effects) bool {
    if (f.hp == 0 or f.state == .stunned) return false;
    if (f.state == .idle or f.state == .chase or f.state == .returning) f.windUp(0);
    f.timer -= tick;
    if (f.state == .windup) {
        if (f.timer > 0) return false;
        f.finishWindup();
        const frame = model.frameOf(f.pos, f.face);
        for (0..root_count) |i| {
            const at = area.walkingPoint(frame.point(foot(i)));
            if (!fx.splashAt(effects, at, area, 4, 0.88)) effects.burst(.dust, at, calc.dirXZ(f.pos, at), 3, 0.42);
        }
    }
    if (f.timer <= 0) {
        f.windUp(0);
        return false;
    }
    if (f.state != .recover or f.landed or !prey.vulnerable) return false;
    const ring = Ring{ .age = pulse.recover - f.recoverLeft() };
    if (ring.age > flight or ring.age < 0.04) return false;
    if (!prey.touchedByRing(f.pos, ring.radius(), pulse.reach, Ring.edge, area)) return false;
    f.landed = true;
    return true;
}

pub const Pose = struct {
    pos: V,
    face: V,
    fitting: wardrobe.Fitting = .{},
    bulbs: u24 = wardrobe.Part.corruptor_bulbs.pigment(),
    pressure: f32 = 0,
    life: f32 = 1,
    breath: f32 = 0,
    sway: f32 = 0,
    recoil: f32 = 0,
    buckle: f32 = 0,
    ring: ?Ring = null,
    seats: [root_count]f32 = @splat(0),

    const lowest_seat: f32 = -0.55;

    pub fn onGround(p: Pose, ground: *const arena.terrain.Ground) Pose {
        if (ground.flat) return p;
        var seated = p;
        const frame = model.frameOf(p.pos, p.face);
        for (&seated.seats, 0..) |*height, i| {
            const at = frame.point(foot(i));
            height.* = std.math.clamp(ground.top(at.x, at.z) - at.y, lowest_seat, 0.48);
        }
        return seated;
    }

    pub fn of(f: *const foes.Foe, clock: f32, editing: bool) Pose {
        var p = Pose{ .pos = f.pos, .face = f.face, .fitting = f.fitting };
        const age = f.slain orelse 0;
        p.life = 1 - calc.ease(age, 0, deflation);
        const hit = f.recoil();
        p.recoil = @max(f.hitFlinch(), 1.35 * hit.kick * p.life) + 2.4 * f.stunWeight() * p.life;
        p.buckle = (hit.follow - 0.46 * hit.rebound + 0.88 * hit.side) * p.life;
        if (f.state == .stunned) p.buckle += 0.82 * f.stunDrag() * f.stunSway() * p.life;
        const time = f.lifeClock(clock);
        if (editing) {
            p.preview(time);
        } else {
            p.breathe(time, p.life);
            const gas = Gas.of(f);
            p.pressure = p.life * gas.pressure;
            p.ring = gas.ring;
            if (p.ring) |ring| {
                const sink = calc.window(ring.age, 0, 0.13, 0.16, 0.41);
                const spring = calc.window(ring.age, 0.29, 0.49, 0.52, 0.78);
                p.recoil += (1.35 * sink - 0.52 * spring) * p.life * ring.shown;
                const list = calc.window(ring.age, 0.08, 0.29, 0.34, 0.55);
                const right = calc.window(ring.age, 0.41, 0.60, 0.64, 0.87);
                p.buckle += (1.45 * list - 0.68 * right) * p.life * ring.shown;
            }
        }
        return p;
    }

    fn breathe(p: *Pose, clock: f32, depth: f32) void {
        p.breath = depth * @sin(breath_rate * clock);
        p.sway = depth * @cos(breath_rate * clock);
    }

    fn breathAt(p: Pose, phase: f32) f32 {
        return p.breath * @cos(phase) + p.sway * @sin(phase);
    }

    pub fn preview(p: *Pose, clock: f32) void {
        const t = @mod(clock, pulse.tell + pulse.recover);
        p.breathe(clock, 1);
        p.pressure = calc.ease(t, 0, pulse.tell) * (1 - calc.ease(t - pulse.tell, 0, pressure_release));
    }

    pub fn power(p: Pose) f32 {
        return 0.30 * p.life + 4.6 * p.pressure * p.pressure;
    }

    fn hub(p: Pose) V {
        return v(0.047 * p.breath + 0.075 * p.buckle, 1.86 + 0.33 * p.life + 0.12 * p.pressure + 0.028 * p.breath - 0.11 * p.recoil, -0.05 - 0.13 * p.buckle);
    }

    pub fn center(p: Pose) V {
        return model.frameOf(p.pos, p.face).point(p.hub());
    }

    pub fn bounds(p: Pose) paper.Bounds {
        return .{ .center = p.pos.add(up.scale(1.64)), .radius = 2.76 - @min(0, std.mem.min(f32, &p.seats)) };
    }

    fn bodyFrame(p: Pose) paper.Frame {
        const width = 0.93 + 0.07 * p.life + 0.054 * p.pressure;
        return .{ .origin = p.hub(), .x = v(width, 0, 0), .y = v(0, 0.84 + 0.16 * p.life + 0.035 * p.pressure, 0), .z = v(0, 0, width) };
    }
};

const wattle_count = 11;
const raw = paper.tintChannels(skin, .{ 1.56, 0.92, 0.96 });
const wound = paper.tintChannels(skin, .{ 0.92, 0.52, 0.66 });

const Fold = struct { y: f32, girth: f32, shade: f32 };

const trunk = [_]Fold{
    .{ .y = -1.22, .girth = 0.26, .shade = 0.50 },
    .{ .y = -1.00, .girth = 0.63, .shade = 0.62 },
    .{ .y = -0.67, .girth = 1.02, .shade = 0.80 },
    .{ .y = -0.43, .girth = 1.13, .shade = 1.04 },
    .{ .y = -0.33, .girth = 0.97, .shade = 0.56 },
    .{ .y = 0.02, .girth = 1.07, .shade = 0.94 },
    .{ .y = 0.27, .girth = 1.04, .shade = 1.10 },
    .{ .y = 0.35, .girth = 0.89, .shade = 0.60 },
    .{ .y = 0.70, .girth = 0.81, .shade = 0.98 },
    .{ .y = 1.00, .girth = 0.50, .shade = 1.08 },
    .{ .y = 1.14, .girth = 0.20, .shade = 0.92 },
};

fn lean(y: f32) V {
    return v(0.17 * y + 0.09 * @sin(2.6 * y), y, 0.08 * @cos(2.1 * y) - 0.12 * y);
}

fn girthAt(y: f32) f32 {
    for (trunk[0 .. trunk.len - 1], trunk[1..]) |low, high| {
        if (y <= high.y) return std.math.lerp(low.girth, high.girth, calc.ramp(y, low.y, high.y));
    }
    return trunk[trunk.len - 1].girth;
}

fn hide(yaw: f32, y: f32, proud: f32) V {
    return lean(y).add(calc.heading(yaw, 0).scale(girthAt(y) + proud));
}

const Sac = struct { yaw: f32, y: f32, tilt: f32, width: f32, length: f32, sag: f32, burst: bool = false };

const sacs = [_]Sac{
    .{ .yaw = -0.76, .y = 0.50, .tilt = 0.46, .width = 0.50, .length = 0.62, .sag = 0.40 },
    .{ .yaw = 0.04, .y = 0.80, .tilt = 0.80, .width = 0.31, .length = 0.36, .sag = 0.13 },
    .{ .yaw = 2.86, .y = 0.64, .tilt = 0.62, .width = 0.42, .length = 0.52, .sag = 0.31 },
    .{ .yaw = 2.24, .y = 0.33, .tilt = 0.26, .width = 0.30, .length = 0.39, .sag = 0.25 },
    .{ .yaw = 1.42, .y = -0.18, .tilt = -0.10, .width = 0.44, .length = 0.70, .sag = 0.50 },
    .{ .yaw = 0.62, .y = 0.40, .tilt = 0.40, .width = 0.45, .length = 0.42, .sag = 0, .burst = true },
    .{ .yaw = 3.62, .y = -0.12, .tilt = 0.05, .width = 0.40, .length = 0.38, .sag = 0, .burst = true },
    .{ .yaw = 0.30, .y = -0.38, .tilt = -0.22, .width = 0.32, .length = 0.50, .sag = 0.38 },
    .{ .yaw = -0.27, .y = -0.47, .tilt = -0.30, .width = 0.19, .length = 0.24, .sag = 0.13 },
    .{ .yaw = -1.52, .y = -0.10, .tilt = 0.06, .width = 0.34, .length = 0.47, .sag = 0.36 },
    .{ .yaw = 0.95, .y = 0.98, .tilt = 1.12, .width = 0.25, .length = 0.29, .sag = 0.05 },
    .{ .yaw = 2.62, .y = -0.44, .tilt = -0.25, .width = 0.24, .length = 0.34, .sag = 0.26 },
    .{ .yaw = -2.02, .y = 0.48, .tilt = 0.46, .width = 0.28, .length = 0.29, .sag = 0.13 },
};

fn pus(p: Pose, light: f32) u24 {
    const rust = 1 - light;
    const lit = 0.31 + 0.39 * p.life + 0.43 * p.pressure;
    return paper.tintChannels(p.bulbs, .{ lit * (1 - 0.34 * rust), lit * (1 - 0.56 * rust), lit * (1 - 0.62 * rust) });
}

fn oozing(figure: model.Figure, p: Pose) model.Figure {
    return if (p.life > 0) figure.banded(wardrobe.eye_glow_band) else figure.plain();
}

const Rim = struct { z: f32, radius: f32, ragged: f32 };

fn rimAt(comptime sides: usize, s: Sac, index: usize, axes: paper.Basis, axis: V, center: V, layer: Rim, size: f32) [sides]V {
    var edge = paper.section(sides, center, axes.x, axes.y, layer.radius * size * s.width, layer.radius * size * s.length);
    for (&edge, 0..) |*point, i| {
        const uneven = calc.scatter(index * 127 + i) - 0.5;
        const pinch = calc.scatter(index * 61 + 5 * i + 9) - 0.5;
        point.* = center.lerp(point.*, 1 + 0.46 * pinch).add(axis.scale(uneven * layer.ragged * s.length));
    }
    return edge;
}

fn patchwork(figure: model.Figure, low: []const V, high: []const V, color: u24, salt: usize, spread: f32) void {
    for (0..low.len) |i| {
        const k = (i + 1) % low.len;
        figure.quad(low[i], low[k], high[k], high[i], tone(color, 1 + spread * (calc.scatter(salt + 7 * i) - 0.5)));
    }
}

fn bulb(comptime sides: usize, body: model.Figure, p: Pose, s: Sac, index: usize) void {
    const axis = calc.heading(s.yaw, s.tilt);
    const axes = paper.basis(axis, up, null);
    const origin = hide(s.yaw, s.y, 0);
    const luminous = oozing(body, p);
    const size = 0.87 + 0.13 * p.life + 0.084 * p.pressure;
    const depth = s.length * (0.18 + 0.50 * p.life + 0.34 * p.pressure + 0.055 * p.breathAt(1.7 * number(index)));
    const slump = s.sag * depth / (0.8 * s.length);
    const socket = rimAt(sides, s, index, axes, axis, origin.subtract(axis.scale(0.55 * s.length)), .{ .z = 0, .radius = 1.24, .ragged = 0.1 }, size);
    const lip = rimAt(sides, s, index, axes, axis, origin.add(axis.scale(0.13)), .{ .z = 0, .radius = 1.17, .ragged = 0.42 }, size);
    const seam = rimAt(sides, s, index, axes, axis, origin.add(axis.scale(0.12)), .{ .z = 0, .radius = 0.95, .ragged = 0.16 }, size);
    patchwork(body, &socket, &lip, tone(skin, 1.04), index * 31, 0.36);
    patchwork(body, &lip, &seam, tone(raw, 0.86), index * 37, 0.30);
    const lurch = axes.x.scale(s.width * (calc.scatter(index * 11 + 2) - 0.5));
    const domes = [_]struct { t: f32, radius: f32, light: f32 }{
        .{ .t = 0.52, .radius = 1.0, .light = 0.18 },
        .{ .t = 0.90, .radius = 0.66, .light = 0.62 },
    };
    var previous = seam;
    for (domes, 0..) |dome, j| {
        const center = origin.add(axis.scale(0.12 + depth * dome.t)).add(lurch.scale(dome.t)).subtract(up.scale(slump * dome.t * dome.t));
        const ring = rimAt(sides, s, index, axes, axis, center, .{ .z = 0, .radius = dome.radius, .ragged = 0.12 }, size);
        patchwork(luminous, &previous, &ring, pus(p, dome.light), index * 41 + 13 * j, 0.30);
        previous = ring;
    }
    luminous.fan(origin.add(axis.scale(0.12 + 1.08 * depth)).add(lurch).subtract(up.scale(1.16 * slump)), &previous, pus(p, 1));
}

fn crater(body: model.Figure, p: Pose, s: Sac, index: usize) void {
    const sides = 9;
    const axis = calc.heading(s.yaw, s.tilt);
    const axes = paper.basis(axis, up, null);
    const origin = hide(s.yaw, s.y, 0);
    const gape = 1 + 0.03 * p.breathAt(1.7 * number(index)) + 0.10 * p.pressure;
    const layers = [_]Rim{
        .{ .z = -0.55, .radius = 1.42, .ragged = 0.1 },
        .{ .z = 0.50, .radius = 1.04, .ragged = 0.85 },
        .{ .z = 0.42, .radius = 0.76, .ragged = 0.40 },
        .{ .z = 0.30, .radius = 0.54, .ragged = 0.05 },
    };
    const colors = [_]u24{ tone(skin, 1.10), raw, wound };
    var previous: [sides]V = undefined;
    for (layers, 0..) |layer, j| {
        const ring = rimAt(sides, s, index, axes, axis, origin.add(axis.scale(layer.z * s.length)), layer, gape);
        if (j > 0) patchwork(body, &previous, &ring, colors[j - 1], index * 43 + 17 * j, 0.36);
        previous = ring;
    }
    const pool = oozing(body, p);
    pool.fan(origin.add(axis.scale(0.27 * s.length)), &previous, pus(p, 0.10));
    trickle(pool, p, s, index);
}

fn trickle(luminous: model.Figure, p: Pose, s: Sac, index: usize) void {
    const steps = 6;
    const top = s.y - 0.70 * s.length;
    const bottom = -0.62 - 0.05 * p.breathAt(number(index));
    var left: V = undefined;
    var right: V = undefined;
    for (0..steps) |j| {
        const t = number(j) / (steps - 1);
        const y = std.math.lerp(top, bottom, t);
        const yaw = s.yaw + 0.16 * @sin(3.4 * t + number(index));
        const half = 0.115 * (1 - 0.55 * t) * (0.75 + 0.5 * calc.scatter(index * 17 + j));
        const proud = std.math.lerp(0.20, 0.09, t);
        const next_left = hide(yaw - half, y, proud);
        const next_right = hide(yaw + half, y, proud);
        if (j > 0) luminous.quad(left, right, next_right, next_left, pus(p, 0.25 + 0.4 * t));
        left = next_left;
        right = next_right;
    }
    strand(luminous, p, .{ .yaw = s.yaw + 0.16 * @sin(3.4 + number(index)), .y = bottom + 0.03, .length = 0.52, .width = 0.052 }, index);
}

const Strand = struct { yaw: f32, y: f32, length: f32, width: f32 };

const strands = [_]Strand{
    .{ .yaw = 1.40, .y = -0.66, .length = 0.98, .width = 0.062 },
    .{ .yaw = 0.27, .y = -0.76, .length = 0.55, .width = 0.050 },
    .{ .yaw = -0.92, .y = -0.78, .length = 0.88, .width = 0.056 },
    .{ .yaw = -1.60, .y = -0.62, .length = 0.42, .width = 0.048 },
    .{ .yaw = 2.33, .y = -0.80, .length = 0.79, .width = 0.054 },
};

fn strand(luminous: model.Figure, p: Pose, s: Strand, index: usize) void {
    const sides = 3;
    const top = hide(s.yaw, s.y, 0.02);
    const length = s.length * (1.12 - 0.12 * p.life + 0.10 * p.breathAt(2.3 * number(index)) + 0.22 * p.pressure);
    const swing = v(0.05 * p.breathAt(number(index)), 0, 0.05 * p.breathAt(number(index) + 1.9));
    const beads = [_]struct { t: f32, width: f32, light: f32 }{
        .{ .t = 0, .width = 1.8, .light = 0.2 },
        .{ .t = 0.42, .width = 0.38, .light = 0.35 },
        .{ .t = 0.91, .width = 1.15, .light = 0.7 },
    };
    var previous: [sides]V = undefined;
    for (beads, 0..) |bead, j| {
        const at = top.subtract(up.scale(length * bead.t)).add(swing.scale(bead.t * bead.t));
        const ring = paper.section(sides, at, v(1, 0, 0), v(0, 0, 1), s.width * bead.width, s.width * bead.width);
        if (j > 0) luminous.join(&previous, &ring, pus(p, bead.light));
        previous = ring;
    }
    luminous.fan(top.subtract(up.scale(length)).add(swing), &previous, pus(p, 0.9));
}

const Boil = struct { yaw: f32, y: f32, size: f32 };

const boils = [_]Boil{
    .{ .yaw = 0.02, .y = 0.22, .size = 0.13 },
    .{ .yaw = 0.16, .y = 0.06, .size = 0.085 },
    .{ .yaw = -0.12, .y = 0.02, .size = 0.07 },
    .{ .yaw = 0.98, .y = -0.40, .size = 0.12 },
    .{ .yaw = 0.86, .y = -0.56, .size = 0.075 },
    .{ .yaw = 1.94, .y = 0.20, .size = 0.12 },
    .{ .yaw = 2.09, .y = 0.05, .size = 0.08 },
    .{ .yaw = 3.02, .y = -0.08, .size = 0.10 },
    .{ .yaw = 4.32, .y = 0.18, .size = 0.13 },
    .{ .yaw = 4.18, .y = 0.02, .size = 0.08 },
    .{ .yaw = 4.02, .y = -0.48, .size = 0.11 },
};

fn boil(body: model.Figure, p: Pose, b: Boil, index: usize) void {
    const sides = 5;
    const axis = calc.heading(b.yaw, 0.15);
    const axes = paper.basis(axis, up, null);
    const at = hide(b.yaw, b.y, 0);
    const swell = b.size * (1 + 0.10 * p.breathAt(0.8 * number(index)) + 0.22 * p.pressure);
    const base = paper.section(sides, at.subtract(axis.scale(0.06)), axes.x, axes.y, 1.7 * swell, 1.6 * swell);
    const neck = paper.section(sides, at.add(axis.scale(0.62 * swell + 0.03)), axes.x, axes.y, 0.74 * swell, 0.70 * swell);
    patchwork(body, &base, &neck, raw, index * 19, 0.4);
    oozing(body, p).fan(at.add(axis.scale(1.25 * swell + 0.03)).subtract(up.scale(0.2 * swell)), &neck, pus(p, 0.8));
}

fn root(base: model.Figure, p: Pose, index: usize) void {
    const limb = limbs[index];
    const dir = calc.heading(limb.yaw, 0);
    const side = calc.rightXZ(dir);
    const seat = foot(index).add(up.scale(p.seats[index]));
    const hip = p.hub().subtract(up.scale(0.66)).add(dir.scale(0.66));
    const drop = 0.30 * (1 - p.life);
    const spread = if (p.ring) |ring| blk: {
        const age = ring.age - 0.035 * number(index);
        break :blk 0.32 * calc.window(age, 0, 0.15, 0.22, 0.58) * p.life * ring.shown;
    } else 0;
    const knee = dir.scale(0.84 * limb.reach + spread).add(side.scale(limb.sway)).add(up.scale(hip.y + limb.knee - drop + 0.06 * p.pressure + 0.012 * p.breathAt(number(index))));
    const ankle = seat.add(up.scale(0.19)).subtract(dir.scale(0.11));
    const path = [_]V{
        hip,
        hip.lerp(knee, 0.42).add(up.scale(0.17)),
        hip.lerp(knee, 0.80).add(up.scale(0.16)),
        knee,
        knee.lerp(ankle, 0.17).add(dir.scale(0.15)),
        knee.lerp(ankle, 0.42).add(dir.scale(0.17)).subtract(side.scale(0.30 * limb.sway)),
        knee.lerp(ankle, 0.72).subtract(dir.scale(0.03)).subtract(side.scale(0.62 * limb.sway)),
        ankle,
        seat.add(up.scale(0.045)),
    };
    const radii = [_]f32{ 0.215, 0.138, 0.098, 0.134, 0.092, 0.070, 0.058, 0.070, 0.112 };
    const sides = 5;
    var previous: [sides]V = undefined;
    for (path, radii, 0..) |at, width, j| {
        const axis = if (j + 1 == path.len) up.scale(-1) else path[j + 1].subtract(path[j -| 1]).normalize();
        const axes = paper.basis(axis, side, null);
        const gnarl = 0.86 + 0.28 * calc.scatter(index * 23 + j);
        const thickness = width * limb.girth * gnarl * (1 - 0.10 * (1 - p.life));
        const ring = paper.section(sides, at, axes.x, axes.y, thickness, thickness);
        const age = 1.12 - 0.045 * number(j);
        if (j > 0) patchwork(base, &previous, &ring, if (j == 3) tone(raw, 0.78) else tone(skin, age), index * 71 + j * 11, 0.44);
        previous = ring;
    }
    const toes = 5;
    for (0..toes) |i| {
        const seed = calc.scatter(index * 53 + i);
        const splay = (number(i) + 0.5 * seed) * tau / toes;
        const toe = dir.scale(@cos(splay)).add(side.scale(@sin(splay)));
        const across = calc.rightXZ(toe).scale(0.088 * limb.girth);
        const heel = seat.add(toe.scale(0.05));
        const ridge = seat.add(toe.scale(0.10)).add(up.scale(0.115));
        const tip = seat.add(toe.scale(0.15 + 0.36 * seed * seed)).add(across.scale(2.8 * (seed - 0.5)));
        base.tri(heel.subtract(across), ridge, tip, tone(skin, 0.94));
        base.tri(ridge, heel.add(across), tip, tone(skin, 0.68));
    }
}

fn wattle(body: model.Figure, p: Pose, index: usize) void {
    const seed = calc.scatter(index * 29 + 5);
    const yaw = calc.goldenTurn(0.4, index);
    const y = -0.50 - 0.34 * calc.scatter(index + 83);
    const half = 0.12 + 0.13 * seed;
    const left = hide(yaw - half, y, 0.03);
    const right = hide(yaw + half, y + 0.05 * (seed - 0.5), 0.03);
    const ridge = hide(yaw, y - 0.05, 0.11);
    const tip = hide(yaw + 0.10 * (seed - 0.5), y, 0.02).subtract(up.scale(0.20 + 0.34 * seed + 0.02 * p.breathAt(number(index))));
    body.tri(left, hide(yaw, y + 0.13, 0.01), ridge, tone(skin, 1.10));
    body.tri(hide(yaw, y + 0.13, 0.01), right, ridge, tone(skin, 0.98));
    body.tri(left, ridge, tip, tone(raw, 0.74));
    body.tri(tip, ridge, right, tone(skin, 0.66));
}

pub fn dress(p: Pose, flash: bool, mesh: *paper.Mesh) void {
    const frame = model.frameOf(p.pos, p.face);
    const base = (model.Figure{ .mesh = mesh.start(), .map = .{ .frame = frame, .facet_contrast = 0.68 }, .flash = flash, .fitting = p.fitting }).painted(.corruptor_skin);
    for (0..root_count) |i| root(base, p, i);
    const body = model.framed(base, p.bodyFrame());
    var slices: [trunk.len]model.Slice = undefined;
    for (&slices, trunk) |*slice, fold| slice.* = .{ .at = lean(fold.y), .w = fold.girth, .h = fold.girth, .shade = fold.shade };
    model.loft(body, &slices, v(0, 0, 1), 13, skin, 53, 0.13);
    for (sacs, 0..) |s, i| {
        if (s.burst) crater(body, p, s, i) else if (s.width > 0.4) bulb(9, body, p, s, i) else bulb(7, body, p, s, i);
    }
    for (boils, 0..) |b, i| boil(body, p, b, i);
    for (0..wattle_count) |i| wattle(body, p, i);
    const luminous = oozing(body, p);
    for (strands, 0..) |s, i| strand(luminous, p, s, i);
}

test "corruptor pulses expand through the roots and dissipate beyond sword reach" {
    const expect = std.testing.expect;
    const origin = v(0, 0, 0);
    const first = Ring{ .age = 0 };
    const mid = Ring{ .age = flight * 0.5 };
    const last = Ring{ .age = flight + tail };
    try expect(first.opacity() == 0 and mid.opacity() == 1 and last.opacity() == 0);
    try expect(first.radius() == girth and mid.radius() > girth and last.radius() > mid.radius());
    for (0..Ring.count) |i| {
        const puff = mid.puff(origin, i);
        try expect(@abs(calc.distXZ(puff.at, origin) - mid.radius()) < 0.22);
        try expect(puff.at.y > 0 and puff.mote.y > 0);
        const next = mid.puff(origin, (i + 1) % Ring.count);
        try expect(calc.distXZ(next.at, puff.at) < puff.width + next.width);
    }
}

test "a corruptor standing over a drop keeps its lowered feet inside its bounds" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const f = foes.Foe.spawn(.corruptor, calc.zero);
    var p = Pose.of(&f, 0, false);
    p.seats = @splat(Pose.lowest_seat);
    dress(p, false, &mesh);
    for (mesh.vertices.items) |vertex| try std.testing.expect(p.bounds().contains(vertex.p));
}

test "corruptor stays planted through the pulse and remains dim and smaller after death" {
    const expect = std.testing.expect;
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var f = foes.Foe.spawn(.corruptor, v(1, -0.15, 3));
    f.face = v(0.6, 0, 0.8);
    f.windUp(0);
    var heights: [3]f32 = @splat(0);
    var powers: [3]f32 = undefined;
    var soles: [3]usize = @splat(0);
    for (0..3) |i| {
        if (i == 1) f.setWindupProgress(1);
        if (i == 2) {
            f.hp = 0;
            f.slain = 120;
        }
        const p = Pose.of(&f, 0, false);
        powers[i] = p.power();
        dress(p, false, &mesh);
        try expect(!mesh.out_of_memory and mesh.vertices.items.len / 3 <= 2200);
        var lit: usize = 0;
        for (mesh.vertices.items) |vertex| {
            try expect(p.bounds().contains(vertex.p));
            const height = vertex.p.y - f.pos.y;
            try expect(height >= 0);
            if (height == 0) soles[i] += 1;
            heights[i] = @max(heights[i], height);
            if (wardrobe.bandAt(vertex.uv.x) == wardrobe.eye_glow_band) lit += 1;
        }
        try expect((lit > 0) == (i != 2));
    }
    try expect(heights[0] > 3.15 and heights[1] > heights[0] + 0.16 and heights[1] < marks.bar);
    try expect(heights[2] < heights[0] - 0.25 and heights[2] > 0.7 * heights[0]);
    try expect(powers[1] > powers[0] and powers[0] > 0 and powers[2] == 0);
    try expect(soles[0] > 0 and soles[0] == soles[1] and soles[0] == soles[2]);
    try expect(f.bodyShown() == 1 and f.marksShown() == 0);
}

test "stopping a corruptor mid-pulse fades its glow and gas without hurting anyone" {
    const sim = @import("game.zig");
    const expect = std.testing.expect;
    const area = try arena.testArena();
    defer area.destroy();
    const Break = enum { stagger, stun };
    for ([_]struct { by: Break, ring: bool }{
        .{ .by = .stagger, .ring = false },
        .{ .by = .stun, .ring = false },
        .{ .by = .stun, .ring = true },
    }) |case| {
        var g: sim.Game = @import("game_fixture.zig").loneFoe(.corruptor, 3.65, area);
        defer g.deinit();
        const f = &g.foes[0];
        f.windUp(0);
        if (case.ring) {
            f.finishWindup();
            f.timer = pulse.recover - 0.3;
        } else f.setWindupProgress(0.8);
        var last = Pose.of(f, 0, false);
        switch (case.by) {
            .stagger => f.staggerFromHit(f.max_hp),
            .stun => f.daze(f.stunThreshold()),
        }
        try expect(f.state.disrupted());
        const cut = Pose.of(f, 0, false);
        try std.testing.expectApproxEqAbs(last.pressure, cut.pressure, 0.001);
        const hp = g.traveler.hp;
        var fading = false;
        for (0..sim_time.ticksOf(Cut.vanish) + 1) |_| {
            g.update(.{}, area);
            const now = Pose.of(f, 0, false);
            try expect(@abs(now.pressure - last.pressure) < 0.05);
            const before = if (last.ring) |ring| ring.opacity() else 0;
            const after = if (now.ring) |ring| ring.opacity() else 0;
            try expect(@abs(after - before) < 0.05);
            fading = fading or after > 0.2 and after < 0.8;
            last = now;
        }
        try expect(f.pulse_cut == null and last.ring == null);
        try expect(fading == case.ring and g.traveler.hp == hp);
        if (case.by == .stun) try expect(last.pressure == 0);
    }
}

test "corruptor ring hits once at its moving edge, respects cover and stops when slain" {
    const sim = @import("game.zig");
    const run = @import("game_fixture.zig").advance;
    const expect = std.testing.expect;
    var map = try map_bundle.loadBundled(map_bundle.corruptor_fixture);
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.traveler.tips.dodge.seen = true;
    g.traveler.tips.damage.seen = true;
    g.traveler.outfit = .every_piece;
    for (std.enums.values(@import("armor.zig").Piece)) |piece| g.traveler.outfit.wear(piece.slot(), piece);
    try expect(g.traveler.outfit.soften(pulse.damage) < pulse.damage);
    g.pos = v(0, 0, 3.65);
    g.vision.revealAll();
    const f = &g.foes[0];
    const start = f.pos;
    const hp = g.traveler.hp;
    const seated = Pose.of(f, 0, false).onGround(area.groundMap());
    for (seated.seats) |height| try std.testing.expectApproxEqAbs(arena.terrain.shallow_depth, height, 0.001);
    try expect(f.kind == .corruptor and area.groundMap().waterKindAt(start.x, start.z) == .murkwater);
    g.update(.{ .toggle_lock = true }, area);
    try expect(g.lockedFoe() == 0);
    run(&g, sim_time.ticksOf(pulse.tell + 0.30), .{}, area);
    try expect(f.state == .recover and g.traveler.hp == hp);
    try expect(Pose.of(f, g.time, false).ring.?.opacity() > 0);
    run(&g, sim_time.ticksOf(0.65), .{}, area);
    try expect(g.traveler.hp == hp - pulse.damage and g.traveler.ailments.poison.buildup.fraction > 0);
    const hurt = g.traveler.hp;
    g.pos = v(-4.1, 0, 1.09);
    try expect(!combat.clearTorso(start, g.pos, area));
    run(&g, sim_time.ticksOf(pulse.tell + pulse.recover), .{}, area);
    try expect(g.traveler.hp == hurt and f.pos.distance(start) < 0.001);
    g.pos = v(0, 0, 3.65);
    g.landWeaponHit(0, @import("hero_action.zig").light_strike.hit, @floatFromInt(f.hp), f.ownBody(), g.face, .hit, area);
    run(&g, sim_time.ticksOf(5), .{}, area);
    try expect(f.hp == 0 and f.bodyShown() == 1 and g.target == null);
    try expect(g.traveler.hp == hurt and Pose.of(f, g.time, false).power() == 0);
    try expect(area.groundMap().waterKindAt(start.x, start.z) == .murkwater);
    g.placeFoes(area.spawns(), area);
    try expect(f.hp == f.max_hp and f.slain == null);
}
