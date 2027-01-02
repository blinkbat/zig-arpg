const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const mother = @import("mother_lantern.zig");
const figure = @import("creature_figure.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");
const Foe = @import("foe.zig").Foe;
const fx = @import("fx.zig");

const V = rl.Vector3;
const v = V.init;
const lerp = std.math.lerp;
const pi = std.math.pi;
const Figure = figure.Figure;
const Frame = paper.Frame;

pub const scale: f32 = 0.85;
pub const speed: f32 = 2.9;
const cycle: f32 = 0.64;
pub const cadence = speed * std.math.tau / cycle;
pub const marks = paper.Marks{ .bar = 0.98 * scale, .lock = 0.36 * scale };
pub const snap_start: f32 = 0.8;
pub const settle_time: f32 = 1.1;
pub const hatch_time: f32 = 2.1;
pub const hatch_cadence: f32 = 17;
pub const hatch_lag: f32 = 0.28;
const flop_at: f32 = 0.76;
// Claw scuffs and slime release as fractions of hatch time.
const scuffs_at = [_]f32{ 0.10, 0.19, 0.44, 0.54 };
const shake_at: f32 = 0.86;
const rim_at: f32 = -0.44;
pub const corpse_hold: f32 = settle_time + 0.5;
const flip_time: f32 = 0.42;
const size_spread: f32 = 0.16;

fn hookedTip(side: f32) V {
    return v(0.46 * side, 0.03, rim_at + 0.16);
}

pub fn shedHatching(f: *const Foe, before: f32, after: f32, effects: *fx.Effects, area: *@import("arena.zig").Arena) void {
    const still = calc.zero;
    for (scuffs_at, 0..) |scuff, i| {
        if (before >= scuff or after < scuff) continue;
        const claw = f.larvaPose(0).ground().point(hookedTip(if (i % 2 == 0) -1 else 1));
        const rim = area.walkingPoint(claw);
        if (!fx.splashAt(effects, rim, area, 4, 0.64)) effects.burst(.dust, rim, f.face, 4, 0.5);
    }
    if (before < flop_at and after >= flop_at) {
        if (!fx.splashAt(effects, f.pos, area, 6, 0.83)) effects.burst(.landing_dust, f.pos, still, 6, 0.5);
        effects.burst(.hemolymph, f.pos, still, 6, 0.6);
    }
    if (before < shake_at and after >= shake_at) effects.burstAt(.hemolymph, f.pos.add(v(0, 0.35, 0)), still, 14, 0.9);
}

const body_center = v(0, 0.27, 0);
const haunch = v(0, 0.10, -0.35);
const neck = v(0, 0.31, 0.12);
const head_length: f32 = 0.34;
const mouth_tilt: f32 = 0.72;
const half_width: f32 = 0.42;
const rest_gape: f32 = 0.92;
const maw = struct {
    const width: f32 = 0.275;
    const height: f32 = 0.155;
    const lip: f32 = 0.10;
};
const throat: u24 = 0x1c1020;

pub const Pose = struct {
    pos: V,
    face: V,
    fitting: wardrobe.Fitting = .{},
    eyes: u24 = wardrobe.Part.larva_eyes.pigment(),
    seed: u32 = 0,
    stride: f32 = 0,
    pace: f32 = 0,
    idle: f32 = 1,
    clock: f32 = 0,
    shot: paper.Strike = .idle,
    reel: f32 = 0,
    flick: f32 = 0,
    sway: f32 = 0,
    slain: ?f32 = null,
    fate: u32 = 0,
    // Climb progress, 0 to 1.
    hatch: f32 = 1,
    orphan: ?struct { nudge: f32, nest: f32 } = null,

    pub fn bounds(p: Pose) paper.Bounds {
        const m = p.motion();
        return .{ .center = p.pos.add(v(0, 0.35, 0)), .radius = if (p.hatch < 1) 1.6 + std.math.hypot(m.shift, m.hop) else 1.3 };
    }

    fn size(p: Pose) f32 {
        return if (p.orphan != null) 0.63 else scale * (1 + size_spread * (calc.scatter(p.seed) - 0.5));
    }

    fn ground(p: Pose) Frame {
        return figure.frameOf(p.pos, p.face).scaled(p.size());
    }

    fn head(p: Pose) Frame {
        const m = p.motion();
        return p.ground().nested(m.body()).nested(m.head());
    }

    pub fn mouth(p: Pose) V {
        return p.head().point(throatPoint(head_length, p.motion().tilt));
    }

    pub fn jaws(p: Pose) [2]V {
        const m = p.motion();
        const at = throatPoint(head_length, m.tilt);
        const frame = p.head();
        const reach = maw.width + maw.lip;
        return .{ frame.point(at.subtract(v(reach, 0, 0))), frame.point(at.add(v(reach, 0, 0))) };
    }

    pub fn glows(p: Pose) [3]paper.Glow {
        const m = p.motion();
        const frame = p.head();
        const s = p.size();
        const ridge = shell_rows[2];
        const back = p.ground().nested(m.body()).point(ridge.corner(-1, 0, m.flare).lerp(ridge.corner(1, 0, m.flare), 0.5));
        return .{
            .{ .at = frame.point(eyeCenter(-1, m.tilt)), .color = p.eyes, .power = 6 * m.eyes, .reach = 0, .halo = 0.24 * s },
            .{ .at = frame.point(eyeCenter(1, m.tilt)), .color = p.eyes, .power = 6 * m.eyes, .reach = 0, .halo = 0.24 * s },
            .{ .at = back, .color = p.eyes, .power = 14 * m.charge, .reach = 0, .halo = 0.62 * s },
        };
    }

    fn motion(p: Pose) Motion {
        var m = Motion{};
        var calm: f32 = 1;
        switch (p.shot) {
            .idle => {},
            .windup => |t| {
                const coil = calc.ease(t, 0, 0.6);
                const snap = calc.ease(t, snap_start, 1);
                calm = 1 - coil;
                m.charge = coil * (1 - snap);
                m.flare = m.charge;
                m.shift = lerp(-0.14 * coil, snapped.shift, snap);
                m.pitch = lerp(0.42 * coil, snapped.pitch, snap);
                m.gape = lerp(lerp(rest_gape, 1.65, coil), snapped.gape, snap);
            },
            .recover => |t| {
                const held = 1 - calc.ease(t, 0.25, 0.9);
                calm = 1 - held;
                const snap_back = calc.window(t, 0, 0.19, 0.32, 0.67);
                m.shift = snapped.shift * held - 0.075 * snap_back;
                m.pitch = snapped.pitch * held + 0.32 * snap_back;
                m.turn = 0.46 * calc.window(t, 0.12, 0.36, 0.38, 0.72) - 0.23 * calc.window(t, 0.52, 0.74, 0.75, 1);
                m.gape = lerp(rest_gape, snapped.gape, held);
                m.roll = -0.36 * calc.window(t, 0.07, 0.28, 0.31, 0.63) + 0.17 * calc.window(t, 0.48, 0.68, 0.71, 1);
                m.flare = 0.56 * calc.window(t, 0.21, 0.43, 0.48, 0.83);
                m.hop = 0.12 * snap_back;
            },
        }
        if (p.idle > 0 and p.orphan == null) {
            const t = @mod(p.clock, 4.7);
            const resting = p.idle * (1 - p.pace) * calc.ease(p.hatch, 0.88, 1);
            const listen = resting * calc.window(t, 0.75, 0.98, 1.24, 1.64);
            m.hop += 0.12 * listen;
            m.turn += 0.42 * listen;
            m.roll -= 0.19 * listen;
            m.gape -= 0.54 * resting * calc.window(t, 1.01, 1.11, 1.18, 1.43);
        }
        m.pace = p.pace * calm;
        m.turn += calm * p.idle * 0.32 * @sin(0.9 * p.clock) * @sin(0.37 * p.clock);
        m.gape += calm * 0.07 * @sin(lerp(5.2, 2.3, p.idle) * p.clock);
        m.pitch += calm * 0.025 * @sin(1.7 * p.clock) + m.pace * 0.05 * @sin(2 * p.stride);
        m.roll += m.pace * 0.11 * @sin(p.stride - 0.35) + 0.20 * p.sway;
        m.turn -= m.pace * 0.095 * @sin(p.stride - 0.91);
        m.turn += 0.3 * p.sway;
        m.pitch += 0.30 * p.reel;
        m.shift -= 0.075 * p.flick;
        m.flare = @max(m.flare, 0.6 * p.reel, 0.85 * p.flick);
        m.gape = lerp(m.gape, 1.35, p.reel);
        if (p.hatch < 1) m.climb(p.hatch);
        if (p.orphan) |child| {
            m.gape = 0.24 + 0.13 * child.nudge;
            m.pitch += 0.29 * child.nudge - 0.085 * child.nest;
            m.tilt -= 0.55 * child.nest;
            m.curl = 0.54 * child.nest;
            m.eyes = 0.6 - 0.37 * child.nest;
            m.charge = 0;
            m.flare = 0;
        }
        if (p.slain) |age| m.die(@min(age, settle_time), if (p.fate & 1 == 0) 1 else -1);
        return m;
    }
};

const snapped = .{ .shift = 0.26, .pitch = -0.12, .gape = 0.10 };

const Motion = struct {
    shift: f32 = 0,
    pitch: f32 = 0,
    roll: f32 = 0,
    hop: f32 = 0,
    turn: f32 = 0,
    tilt: f32 = mouth_tilt,
    gape: f32 = rest_gape,
    flare: f32 = 0,
    charge: f32 = 0,
    eyes: f32 = 1,
    pace: f32 = 0,
    curl: f32 = 0,
    hook: [2]f32 = .{ 0, 0 },
    footed: f32 = 1,

    const Haul = struct { t: f32, shift: f32, hop: f32, pitch: f32 };
    const hauls = [_]Haul{
        .{ .t = 0, .shift = -0.82, .hop = -1.5, .pitch = 1.3 },
        .{ .t = 0.12, .shift = -0.82, .hop = -1.2, .pitch = 1.3 },
        .{ .t = 0.30, .shift = -0.76, .hop = -0.46, .pitch = 1.22 },
        .{ .t = 0.40, .shift = -0.80, .hop = -0.74, .pitch = 1.32 },
        .{ .t = 0.58, .shift = -0.56, .hop = -0.04, .pitch = 1.02 },
        .{ .t = 0.68, .shift = -0.22, .hop = 0.20, .pitch = 0.46 },
        .{ .t = flop_at, .shift = 0, .hop = 0, .pitch = -0.08 },
        .{ .t = 0.82, .shift = 0, .hop = 0.05, .pitch = 0.03 },
        .{ .t = 0.87, .shift = 0, .hop = 0, .pitch = 0 },
        .{ .t = 1, .shift = 0, .hop = 0, .pitch = 0 },
    };

    fn climb(m: *Motion, t: f32) void {
        const next = for (hauls[1..], 1..) |haul, i| {
            if (t <= haul.t) break i;
        } else hauls.len - 1;
        const from = hauls[next - 1];
        const to = hauls[next];
        const u = calc.ease(t, from.t, to.t);
        const live = calc.ease(t, flop_at, 1);
        const heave = calc.window(t, 0.38, 0.46, 0.56, 0.66);
        const shake = calc.window(t, 0.82, shake_at, 0.94, 1);
        const gasp = @max(calc.window(t, 0.16, 0.26, 0.34, 0.42), shake);
        m.shift = m.shift * live + lerp(from.shift, to.shift, u);
        m.hop = lerp(from.hop, to.hop, u);
        m.pitch = m.pitch * live + lerp(from.pitch, to.pitch, u) + 0.05 * heave * @sin(95 * t);
        m.roll = m.roll * live + 0.16 * @sin(21 * t) * calc.window(t, 0.2, 0.42, 0.6, 0.7) + 0.20 * shake * @sin(75 * t);
        m.turn = m.turn * live + 0.34 * @sin(17 * t) * calc.window(t, 0.18, 0.28, 0.5, 0.62);
        m.gape = lerp(m.gape, 1.7, gasp);
        m.gape = lerp(m.gape, 0.35, heave);
        m.flare = @max(m.flare, 0.9 * shake);
        m.charge = @max(m.charge, 0.7 * shake);
        m.pace = @max(0.9 * calc.window(t, 0.2, 0.3, 0.62, 0.74), live * m.pace);
        const free = calc.ease(t, 0.62, flop_at);
        for (&m.hook, [_]f32{ 0.02, 0.10 }) |*hold, reach| hold.* = calc.ease(t, reach, reach + 0.09) * (1 - free);
        m.footed = free;
    }

    fn die(m: *Motion, age: f32, side: f32) void {
        const slump = calc.ease(age, 0, 0.3);
        const live = 1 - slump;
        const flip = calc.ease(age, 0, flip_time);
        const rock = calc.ramp(age, flip_time, settle_time);
        m.shift *= live;
        m.pitch *= live;
        m.turn *= live;
        m.charge *= live;
        m.pace *= live;
        m.roll = m.roll * live + side * (pi * flip + 0.24 * @sin(3 * pi * rock) * (1 - rock));
        m.hop = m.hop * live + 0.24 * calc.arch(flip);
        m.tilt = lerp(m.tilt, 0.08, slump);
        m.gape = lerp(m.gape, 0.78, slump);
        m.flare = lerp(m.flare, 0.18, slump);
        m.eyes = 1 - calc.ease(age, 0.1, 0.7);
        m.curl = calc.ease(age, 0, 0.34) - 0.16 * calc.arch(rock);
    }

    fn body(m: Motion) Frame {
        const roll = Frame.turned(v(0, 0, 0), 0, 0, m.roll);
        const pitch = Frame.turned(v(0, 0, 0), 0, m.pitch, 0);
        const height = std.math.hypot(half_width * @sin(m.roll), body_center.y * @cos(m.roll)) + m.hop;
        const shell = roll.at(v(0, height, m.shift).subtract(roll.vector(body_center)));
        return shell.nested(pitch.at(haunch.subtract(pitch.vector(haunch))));
    }

    fn head(m: Motion) Frame {
        return .turned(neck, m.turn, 0, 0);
    }
};

fn bend(s: f32, tilt: f32) f32 {
    return tilt * calc.ramp(s, 0, 0.8 * head_length);
}

fn throatPoint(s: f32, tilt: f32) V {
    const a = 0.8 * bend(s, tilt);
    return v(0, s * @sin(a), s * @cos(a));
}

fn upAt(s: f32, tilt: f32) V {
    const a = bend(s, tilt);
    return v(0, @cos(a), -@sin(a));
}

fn eyeCenter(side: f32, tilt: f32) V {
    return throatPoint(0.23, tilt).add(upAt(0.23, tilt).scale(0.13)).add(v(0.36 * side, 0, 0));
}

const ShellRow = struct {
    t: f32,
    w: f32,
    h: f32,
    vein: f32,

    fn corner(row: ShellRow, side: f32, angle: f32, flare: f32) V {
        return v(
            side * (0.008 + row.t * (0.010 + 0.16 * flare) + row.w * @sin(angle)),
            0.16 + row.h * @cos(angle) + 0.09 * flare * row.t + 0.105 * calc.ease(row.t, 0.61, 1),
            0.15 - 0.90 * row.t,
        );
    }

    fn wing(row: ShellRow, side: f32, flare: f32) [8]V {
        const width = 0.028 - 0.018 * row.t;
        const branch = row.vein + 0.045 + 0.48 * calc.ease(row.t, 0.34, 0.85);
        const angles = [_]f32{ 0, 0.26, row.vein - width, row.vein + width, branch + width, branch + 2.6 * width, 1.42, 1.84 };
        var points: [angles.len]V = undefined;
        for (&points, angles) |*point, angle| point.* = row.corner(side, angle, flare);
        return points;
    }
};

const shell_rows = [_]ShellRow{
    .{ .t = 0, .w = 0.27, .h = 0.22, .vein = 0.35 },
    .{ .t = 0.14, .w = 0.365, .h = 0.325, .vein = 0.46 },
    .{ .t = 0.34, .w = 0.40, .h = 0.38, .vein = 0.61 },
    .{ .t = 0.61, .w = 0.36, .h = 0.345, .vein = 0.69 },
    .{ .t = 0.84, .w = 0.245, .h = 0.24, .vein = 0.64 },
    .{ .t = 1, .w = 0.075, .h = 0.065, .vein = 0.50 },
};

fn appendShell(p: Figure, m: Motion, eyes: u24) void {
    const shell = wardrobe.Part.larva_shell.pigment();
    const cased = p.painted(.larva_shell);
    const lit = p.banded(wardrobe.eye_glow_band);
    const glow = wardrobe.blendHex(throat, mother.glowColor(eyes, m.charge), 0.28 + 0.72 * m.charge);
    for ([_]f32{ -1, 1 }) |side| {
        var front = shell_rows[0].wing(side, m.flare);
        for (shell_rows[1..]) |row| {
            const back = row.wing(side, m.flare);
            const crown: f32 = if (row.t == 0.34) 1.48 else 1.12;
            const fork: f32 = if (row.t > 0.34) 0.68 else 0.96;
            const shades = [_]f32{ 1.04, crown, 0.74, 1.0, fork, 0.94, 0.68 };
            for (shades, 0..) |shade, i| {
                const color = paper.tintHex(shell, shade);
                if (side > 0) {
                    cased.quad(front[i], front[i + 1], back[i + 1], back[i], color);
                } else {
                    cased.quad(front[i], back[i], back[i + 1], front[i + 1], color);
                }
            }
            front = back;
        }
        const tip = front[0].add(v(0.032 * side, -0.044, -0.037));
        for (front[0 .. front.len - 1], front[1..]) |a, b| {
            if (side > 0) cased.tri(a, b, tip, shell) else cased.tri(b, a, tip, shell);
        }
    }
    for (shell_rows[0 .. shell_rows.len - 1], shell_rows[1..]) |front, back| {
        lit.quad(front.corner(-1, 0, m.flare), front.corner(1, 0, m.flare), back.corner(1, 0, m.flare), back.corner(-1, 0, m.flare), glow);
    }
}

const Ring = struct { s: f32, w: f32, h: f32, shade: f32 = 1 };
const barrel = [_]Ring{
    .{ .s = -0.07, .w = 0.26, .h = 0.22 },
    .{ .s = 0.04, .w = 0.31, .h = 0.255, .shade = 0.84 },
    .{ .s = 0.17, .w = 0.32, .h = 0.26, .shade = 1.04 },
};
const head_sides = 12;

fn headRing(ring: Ring, tilt: f32) [head_sides]V {
    return paper.section(head_sides, throatPoint(ring.s, tilt), v(1, 0, 0), upAt(ring.s, tilt), ring.w, ring.h);
}

fn skin(p: Figure, rings: []const Ring, tilt: f32, color: u24, salt: usize) void {
    for (rings[0 .. rings.len - 1], rings[1..], 0..) |a, b, j| {
        const low = headRing(a, tilt);
        const high = headRing(b, tilt);
        for (0..head_sides) |i| {
            const k = (i + 1) % head_sides;
            p.quad(low[i], low[k], high[k], high[i], paper.tintHex(color, b.shade * p.map.worn(salt + 17 * j + i, 0.2)));
        }
    }
}

fn appendHead(p: Figure, m: Motion, eyes: u24) void {
    const inner = maw.height * m.gape;
    const back = Ring{ .s = 0.27, .w = 0.345, .h = inner + 0.8 * maw.lip, .shade = 0.92 };
    const rim = Ring{ .s = head_length + 0.035, .w = maw.width, .h = inner, .shade = 0.74 };
    skin(p.painted(.larva_head), &(barrel ++ .{back}), m.tilt, wardrobe.Part.larva_head.pigment(), 800);
    skin(p.painted(.larva_lip), &.{
        back,
        .{ .s = 0.30, .w = maw.width + 1.15 * maw.lip, .h = inner + 1.15 * maw.lip, .shade = 0.86 },
        .{ .s = head_length + 0.02, .w = maw.width + maw.lip, .h = inner + maw.lip, .shade = 1.04 },
        .{ .s = head_length + 0.06, .w = maw.width + 0.45 * maw.lip, .h = inner + 0.45 * maw.lip, .shade = 1.16 },
        rim,
    }, m.tilt, wardrobe.Part.larva_lip.pigment(), 860);
    const gullet = Ring{ .s = 0.12, .w = 0.6 * maw.width, .h = 0.6 * inner };
    skin(p.plain(), &.{ rim, .{ .s = 0.26, .w = 0.88 * maw.width, .h = 0.85 * inner, .shade = 1.5 }, gullet }, m.tilt, throat, 920);
    p.plain().fan(throatPoint(gullet.s, m.tilt), &headRing(gullet, m.tilt), throat);
    appendTeeth(p.painted(.larva_teeth), m, 1, 4);
    appendTeeth(p.painted(.larva_teeth), m, -1, 3);
    const knobs = p.banded(wardrobe.eye_glow_band);
    for ([_]f32{ -1, 1 }, 0..) |side, i| {
        figure.blob(knobs, .{ .center = eyeCenter(side, m.tilt), .radii = v(0.085, 0.085, 0.085), .salt = 960 + 40 * i, .rough = 0.1, .contrast = 0.24 }, mother.glowColor(eyes, 0.62 * m.eyes + 0.3 * m.charge));
    }
}

const tooth_length: f32 = 0.165;

fn appendTeeth(p: Figure, m: Motion, jaw: f32, comptime count: usize) void {
    const inner = maw.height * m.gape;
    const up = upAt(head_length, m.tilt);
    const out = rl.math.vector3CrossProduct(v(1, 0, 0), up);
    const root = throatPoint(head_length + 0.03, m.tilt);
    const spread = 0.84 * pi / @as(f32, count);
    const ivory = wardrobe.Part.larva_teeth.pigment();
    for (0..count) |i| {
        const middle = pi / 2.0 + spread * (@as(f32, @floatFromInt(i)) - 0.5 * @as(f32, count - 1));
        const length = tooth_length * p.map.worn(980 + 7 * count + i, 0.4) * (0.72 + 0.28 * @sin(middle));
        const across = @min(length, 1.55 * inner * @sin(middle));
        const outward = @sqrt(@max(0, length * length - across * across));
        const gum = struct {
            fn at(origin: V, rise: V, angle: f32, side: f32, height: f32) V {
                return origin.add(v(1.02 * maw.width * @cos(angle), 0, 0)).add(rise.scale(side * 1.04 * height * @sin(angle)));
            }
        }.at;
        const left = gum(root, up, middle + 0.46 * spread, jaw, inner);
        const right = gum(root, up, middle - 0.46 * spread, jaw, inner);
        const base = gum(root, up, middle, jaw, inner);
        const front = base.add(out.scale(0.035));
        const behind = base.subtract(out.scale(0.05));
        const tip = base.add(v(-0.18 * across * @cos(middle), 0, 0)).add(up.scale(-jaw * across)).add(out.scale(outward));
        const faces = [_]struct { a: V, b: V, shade: f32 }{
            .{ .a = left, .b = front, .shade = 1.06 },
            .{ .a = front, .b = right, .shade = 0.86 },
            .{ .a = right, .b = behind, .shade = 0.6 },
            .{ .a = behind, .b = left, .shade = 0.6 },
        };
        for (faces) |face| if (jaw > 0) p.tri(face.a, tip, face.b, paper.tintHex(ivory, face.shade)) else p.tri(face.b, tip, face.a, paper.tintHex(ivory, face.shade));
    }
}

const Leg = struct { root: f32, knee: f32, ankle: f32, tip: f32 };
const legs = [_]Leg{
    .{ .root = 0.05, .knee = 0.15, .ankle = 0.24, .tip = 0.25 },
    .{ .root = -0.14, .knee = -0.15, .ankle = -0.16, .tip = -0.14 },
    .{ .root = -0.32, .knee = -0.44, .ankle = -0.53, .tip = -0.52 },
};

fn legStep(pose: Pose, i: usize, j: usize) V {
    const phase = pose.stride + pi * calc.number((i + j) % 2);
    if (pose.hatch < 1 or pose.orphan != null)
        return v(0, 0.09 * @max(0, @sin(phase)), -0.11 * @cos(phase));
    const step = figure.step(phase - 0.23 * calc.number(i), cycle / pose.size());
    const out: f32 = if (j == 0) -1 else 1;
    return v(out * 0.07 * step.lift, 0.14 * step.lift, step.ahead);
}

fn appendLegs(p: Figure, m: Motion, pose: Pose) void {
    const body = m.body();
    const chitin = p.painted(.larva_legs);
    for (legs, 0..) |leg, i| for ([_]f32{ -1, 1 }, 0..) |side, j| {
        const step = legStep(pose, i, j).scale(m.pace);
        const standing = [_]V{
            v(0.54 * side, 0.30, leg.knee).add(step.scale(0.6)),
            v(0.67 * side, 0.16, leg.ankle).add(step),
            v(0.60 * side, 0.012, leg.tip).add(step),
        };
        const folded = [_]V{ v(0.41 * side, 0.10, 0.8 * leg.knee), v(0.34 * side, 0.02, 0.7 * leg.ankle), v(0.17 * side, 0.03, 0.6 * leg.tip) };
        var joints: [4]V = undefined;
        joints[0] = body.point(v(0.27 * side, 0.17, leg.root));
        for (joints[1..], standing, folded) |*at, stand, fold| at.* = stand.add(v(0, 0, 0.4 * m.shift * m.footed)).lerp(body.point(fold), m.curl);
        if (m.footed < 1) {
            const hold = if (i == 0) m.hook[j] else 0;
            const strain = 0.03 * @sin(pose.stride + 2 * @as(f32, @floatFromInt(j)));
            const hooked = [_]V{ v(0.52 * side, 0.34 + strain, rim_at - 0.16), v(0.50 * side, 0.30 + strain, rim_at + 0.02), hookedTip(side) };
            for (joints[1..], standing, hooked) |*at, stand, hook| at.* = body.point(stand).lerp(hook, hold).lerp(at.*, m.footed);
        }
        figure.loft(chitin, &.{
            .{ .at = joints[0], .w = 0.052, .h = 0.052 },
            .{ .at = joints[1], .w = 0.050, .h = 0.050, .shade = 1.1 },
            .{ .at = joints[2], .w = 0.036, .h = 0.036, .shade = 0.95 },
            .{ .at = joints[3], .w = 0.008, .h = 0.008, .shade = 0.8 },
        }, v(0, 0.2, 1), 5, wardrobe.Part.larva_legs.pigment(), 1000 + 30 * (2 * i + j), 0.16);
    };
}

pub fn dress(pose: Pose, flash: bool, mesh: *paper.Mesh) void {
    append(pose, flash, mesh.start());
}

pub fn append(pose: Pose, flash: bool, mesh: *paper.Mesh) void {
    const base = Figure{
        .map = .{ .frame = pose.ground(), .seed = pose.seed },
        .mesh = mesh,
        .fitting = pose.fitting,
        .flash = flash,
        .flash_tint = mother.flash_tint,
    };
    const m = pose.motion();
    appendLegs(base, m, pose);
    const body = figure.framed(base, m.body());
    figure.blob(body.painted(.larva_head), .{ .center = v(0, 0.20, -0.20), .radii = v(0.31, 0.13, 0.38), .salt = 600, .rough = 0.08 }, paper.tintHex(wardrobe.Part.larva_head.pigment(), 0.62));
    appendShell(body, m, pose.eyes);
    appendHead(figure.framed(body, m.head()), m, pose.eyes);
}

const test_shots = [_]paper.Strike{ .idle, .{ .windup = 0.3 }, .{ .windup = 0.7 }, .{ .windup = 0.9 }, .{ .windup = 1 }, .{ .recover = 0.5 } };

test "larva feet hold through the support half of a scuttle at different sizes" {
    for ([_]u32{ 0, 1, 137, 910 }) |seed| {
        var p = Pose{ .pos = calc.zero, .face = v(0, 0, 1), .seed = seed, .pace = 1 };
        for (0..legs.len) |i| for (0..2) |j| {
            const start = 0.23 * calc.number(i) + pi * calc.number((i + j) % 2);
            for (0..13) |k| {
                const travel = cycle * calc.number(k) / 24;
                p.stride = start + cadence * travel / speed;
                const step = legStep(p, i, j);
                try std.testing.expectApproxEqAbs(@as(f32, 0), step.y, 0.0001);
                try std.testing.expectApproxEqAbs(cycle / 4, travel + step.z * p.size(), 0.0001);
            }
            p.stride = start + 1.5 * pi;
            try std.testing.expect(legStep(p, i, j).y > 0.13);
        };
    }
}

test "a resting larva lifts its shell before working its jaws with the wing cases shut" {
    var pose = Pose{ .pos = calc.zero, .face = v(0, 0, 1), .clock = 0.98 };
    const raised = pose.motion();
    pose.clock = 1.14;
    const nip = pose.motion();
    try std.testing.expect(raised.hop > 0.1 and nip.gape < raised.gape - 0.45);
    try std.testing.expect(nip.flare == 0 and pose.glows()[2].power == 0);
    pose.shot = .{ .windup = 0 };
    try std.testing.expectEqual(nip.hop, pose.motion().hop);
    pose.idle = 0;
    try std.testing.expectEqual(@as(f32, 0), pose.motion().hop);
}

test "a larva opens its wings around the bite warning and closes them on the snap" {
    var pose = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1) };
    const tip = shell_rows[shell_rows.len - 1];
    const closed = tip.corner(1, 0, pose.motion().flare);
    try std.testing.expect(closed.x < 0.03);
    try std.testing.expectEqual(@as(f32, 0), pose.glows()[2].power);
    pose.shot = .{ .windup = snap_start };
    const warning = pose.glows()[2];
    const open = tip.corner(1, 0, pose.motion().flare);
    try std.testing.expect(open.x > closed.x + 0.14 and open.y > closed.y);
    try std.testing.expect(warning.power > 0 and @abs(warning.at.x) < 0.001);
    pose.shot = .{ .windup = 1 };
    try std.testing.expectEqual(closed, tip.corner(1, 0, pose.motion().flare));
    try std.testing.expectEqual(@as(f32, 0), pose.glows()[2].power);
}

test "a larva stays above the ground and inside its bounds in every pose" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for (0..24) |i| for (test_shots) |shot| for ([_]?f32{ null, 0.08, 0.2, 0.34, 0.6, settle_time }) |slain| {
        const n: f32 = @floatFromInt(i);
        const pose = Pose{ .pos = v(2, 0.5, -1), .face = v(0.6, 0, 0.8), .seed = @intCast(i), .fate = @intCast(i), .stride = n, .pace = 1, .clock = 1.7 * n, .shot = shot, .slain = slain, .sway = @sin(n), .reel = @as(f32, @floatFromInt(i % 2)) };
        dress(pose, false, &mesh);
        for (mesh.vertices.items) |vertex| {
            try std.testing.expect(vertex.p.y > pose.pos.y - 0.05);
            try std.testing.expect(pose.bounds().contains(vertex.p));
        }
    };
}

test "a larva starts out of sight in the hole, hooks the rim before its head shows and ends in its resting pose" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var pose = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1), .hatch = 0 };
    dress(pose, false, &mesh);
    for (mesh.vertices.items) |vertex| try std.testing.expect(vertex.p.y < 0);
    pose.hatch = 0.12;
    try std.testing.expect(pose.motion().hook[0] > 0.9 and pose.mouth().y < 0);
    pose.hatch = 0.3;
    try std.testing.expect(pose.mouth().y > 0.2);
    for (0..101) |i| {
        pose.hatch = @as(f32, @floatFromInt(i)) / 100;
        dress(pose, false, &mesh);
        for (mesh.vertices.items) |vertex| try std.testing.expect(pose.bounds().contains(vertex.p));
    }
    const landed = pose.mouth();
    pose.hatch = 0.999;
    try std.testing.expect(rl.math.vector3Distance(landed, pose.mouth()) < 0.01);
}

test "a larva killed partway out of the hole dies from the pose it held" {
    for ([_]f32{ 0.05, 0.12, 0.3, 0.4, 0.58, 0.68 }) |hatch| for ([_]u32{ 0, 1 }) |fate| {
        var pose = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1), .hatch = hatch, .fate = fate };
        const alive = pose.mouth();
        pose.slain = 0;
        try std.testing.expect(rl.math.vector3Distance(alive, pose.mouth()) < 0.1);
        pose.slain = settle_time;
        try std.testing.expect(pose.motion().hop > -0.001);
    };
}

test "a bite lands where its recovery starts and settles back to rest" {
    const base = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1) };
    var landed = base;
    landed.shot = .{ .windup = 1 };
    var after = base;
    after.shot = .{ .recover = 0 };
    try std.testing.expect(rl.math.vector3Distance(landed.mouth(), after.mouth()) < 1e-4);
    try std.testing.expect(landed.mouth().z > base.mouth().z + 0.2);
    after.shot = .{ .recover = 0.19 };
    try std.testing.expect(after.mouth().z < landed.mouth().z - 0.04 and after.mouth().y > landed.mouth().y);
    after.shot = .{ .recover = 1 };
    try std.testing.expect(rl.math.vector3Distance(base.mouth(), after.mouth()) < 1e-4);
}

test "a slain larva starts from its live pose and settles on its back" {
    var pose = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1), .stride = 0.8, .pace = 1, .shot = .{ .windup = 0.6 } };
    const live = pose.mouth();
    pose.slain = 0;
    try std.testing.expect(rl.math.vector3Distance(live, pose.mouth()) < 1e-4);
    var settled = paper.Mesh{};
    defer settled.deinit();
    var later = paper.Mesh{};
    defer later.deinit();
    pose.slain = settle_time;
    const m = pose.motion();
    try std.testing.expect(m.body().y.y < -0.99);
    try std.testing.expectApproxEqAbs(@as(f32, 0), m.eyes, 1e-6);
    dress(pose, false, &settled);
    pose.slain = corpse_hold + 0.3;
    dress(pose, false, &later);
    try std.testing.expectEqualSlices(paper.Vertex, settled.vertices.items, later.vertices.items);
}

test "the mouth faces the play camera from the front and shows its shell from behind" {
    const pose = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1) };
    const toward = rl.math.vector3Normalize(@import("play_camera.zig").at(pose.pos, 10).position);
    const up = upAt(head_length, mouth_tilt);
    const out = rl.math.vector3CrossProduct(v(1, 0, 0), up);
    try std.testing.expect(rl.math.vector3DotProduct(out, toward) > 0.9);
    try std.testing.expect(rl.math.vector3DotProduct(v(out.x, out.y, -out.z), toward) < 0.2);
}
