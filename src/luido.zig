const std = @import("std");
const V = @import("raylib").Vector3;
const v = V.init;
const paper = @import("paper.zig");
const pib = @import("pib.zig");
const calc = @import("calc.zig");
const model = @import("creature_figure.zig");
const Frame = paper.Frame;
const camp = @import("camp.zig");
const wardrobe = @import("wardrobe.zig");
const Recipe = @import("generation.zig").Luido;
const Part = wardrobe.Part;
const Paper = pib.Paper;
const Expression = @import("expression.zig").Expression;
const sides = [_]f32{ -1, 1 };
const across = v(1, 0, 0);

const upper_arm: f32 = 0.23;
const forearm: f32 = 0.22;

pub const Pose = struct {
    pos: V,
    face: V,
    clock: f32 = 0,
    // Seconds into fetching the stool and sitting down on it.
    fetched: f32 = 0,
    recipe: Recipe = .{},
    seed: usize = 13,
    mood: Expression = .{},

    pub fn of(recipe: Recipe, seed: usize) Pose {
        return .{ .pos = calc.zero, .face = v(0, 0, 1), .recipe = recipe, .seed = seed, .fetched = if (recipe.stance == .seated) Stool.time else 0 };
    }

    pub fn live(p: Pose, l: Life, clock: f32) Pose {
        var q = p;
        q.clock = clock;
        q.fetched = @max(p.fetched, l.fetched);
        return q;
    }

    pub fn bounds(p: Pose) paper.Bounds {
        return .{ .center = p.pos.add(v(0, 0.78, 0)), .radius = 1.05 };
    }

    fn stance(p: Pose) pib.Pose {
        const t = p.clock;
        const stool = Stool.at(p.fetched);
        const sway = 0.024 * (1 - stool.sit) * @sin(t * 0.45);
        const shift = v(sway, 0, Stool.back * stool.sit);
        var held = pib.Pose{
            .pos = p.pos.add(model.frameOf(calc.zero, p.face).point(shift)),
            .face = p.face,
            .tilt = -0.07 * stool.sit - 0.06 * stool.stoop,
            .drop = 0.012 * (1 - @cos(t * 2.2)) + 0.085 * stool.sit + 0.012 * calc.arch(calc.ramp(p.fetched, Stool.seated, Stool.time)),
            .shiver = 0.01 * @sin(t * 0.8) - 0.5 * sway,
            .head_turn = 0.16 * @sin(t * 0.4) - 0.1 * stool.stoop,
        };
        for (sides, 0..) |s, i| {
            const step = calc.ease(p.fetched, Stool.sits + 0.3 * @as(f32, @floatFromInt(i)), Stool.sits + 0.3 * @as(f32, @floatFromInt(i)) + 0.45);
            held.sprawl[i] = v(s * (0.17 + 0.02 * step), 0.05 * calc.arch(step), 0.13 * step).subtract(shift);
            held.limp[i] = 1;
        }
        return held;
    }

    pub fn dress(p: Pose, mesh: *paper.Mesh) void {
        p.dressIn(mesh, .{});
    }

    pub fn dressIn(p: Pose, mesh: *paper.Mesh, fitting: wardrobe.Fitting) void {
        const held = p.stance();
        emit(.{ .map = .{ .pose = &held, .lean = held.lean() }, .mesh = mesh.start(), .shadow_opacity = 1, .fitting = fitting }, p);
        const girth: f32 = switch (p.recipe.build) {
            .lean => 0.88,
            .stout => 1,
            .heavy => 1.1,
        };
        for (mesh.vertices.items) |*vertex| {
            vertex.p.x = p.pos.x + (vertex.p.x - p.pos.x) * girth;
            vertex.p.z = p.pos.z + (vertex.p.z - p.pos.z) * girth;
        }
    }
};

pub const Stool = struct {
    sit: f32,
    stoop: f32,
    hand: f32,
    drawn: f32,
    set: f32,

    const grasps: f32 = 0.7;
    pub const clears: f32 = 1.3;
    const lands: f32 = 2.0;
    const sits: f32 = 2.4;
    const seated: f32 = 3.3;
    const time: f32 = 3.8;
    const back: f32 = -0.27;
    const height: f32 = 0.21;
    const radius: f32 = 0.23;

    fn at(t: f32) Stool {
        return .{
            .sit = calc.ease(t, sits, seated),
            .stoop = calc.window(t, clears - 0.2, lands, lands + 0.1, sits + 0.3),
            .hand = calc.window(t, 0.05, grasps, lands, sits),
            .drawn = calc.ease(t, grasps, clears),
            .set = calc.ramp(t, clears, lands),
        };
    }

    fn top(s: Stool) V {
        const hidden = v(-0.06, 0.66, -0.06);
        const out = v(-0.44, 0.52, -0.3);
        const ground = v(0, height, back - 0.02);
        return hidden.lerp(out, s.drawn).lerp(ground, calc.ease(s.set, 0, 1)).add(v(0, 0.05 * calc.arch(s.set), 0));
    }

    fn grip(s: Stool) V {
        const flank = v(-0.42, 0.6, -0.14);
        const held = flank.lerp(s.top().add(v(-0.6 * radius, 0.02, 0.1)), s.drawn);
        // His hand goes around the coat rather than through it.
        const out = @max(1, 0.44 / std.math.hypot(held.x, held.z));
        return v(held.x * out, held.y, held.z * out);
    }

    fn draw(s: Stool, p: Paper, shift: V) void {
        const size = 0.7 + 0.3 * s.drawn;
        const turn = Frame.turned(s.top().subtract(shift), 0.6 * s.drawn, 0.5 * calc.arch(s.set), 0.35 * s.drawn * (1 - calc.ease(s.set, 0.3, 1)));
        const n = 6;
        var rings: [2][n]V = undefined;
        for (&rings, [_]f32{ -height, 0 }, [_]f32{ 1.14, 0.96 }) |*ring, y, wide| {
            ring.* = paper.ring(n, v(0, y * size, 0), radius * wide * size, radius * wide * size);
            for (ring, 0..) |*pt, i| pt.* = turn.point(v(pt.x * (1 + 0.1 * (calc.scatter(i + 40) - 0.5)), pt.y, pt.z));
        }
        var ground = p;
        ground.map.grounded = true;
        const bark = camp.ink(ground, .luido_stool_bark);
        bark.join(&rings[0], &rings[1], 1);
        camp.ink(ground, .luido_stool_seat).cap(&rings[1], 1);
    }
};

pub const Life = struct {
    luck: std.Random.DefaultPrng,
    fetched: f32 = 0,
    wait: f32 = 0,
    night: ?bool = null,

    pub fn init(luck: std.Random.DefaultPrng) Life {
        return .{ .luck = luck };
    }

    pub fn update(l: *Life, night: bool, dt: f32) void {
        if (l.night == null) l.fetched = if (night) Stool.time else 0;
        const moving = l.fetched > 0 and l.fetched < Stool.time;
        if (l.night != night) l.wait = if (l.night == null or moving) 0 else calc.between(l.luck.random(), 1, 9);
        l.night = night;
        l.wait -= dt;
        if (l.wait <= 0) l.fetched = calc.approach(l.fetched, if (night) Stool.time else 0, dt, dt);
    }
};

// Unpainted faces are the pib's hooves and nostrils.
fn reclothe(p: Paper, from: usize) void {
    for (p.mesh.vertices.items[from..]) |*vertex| {
        const old = wardrobe.partAt(vertex.uv.x);
        const part: Part = if (old == .trousers) .luido_trousers else .luido_hide;
        vertex.uv = paper.uv(p.fitting.band(part), vertex.p);
        const base = wardrobe.hexColor((old orelse continue).pigment(), 255);
        const worn = wardrobe.hexColor(part.pigment(), 255);
        inline for (.{ "r", "g", "b" }) |c| {
            const share = @as(f32, @floatFromInt(@field(vertex.c, c))) / @as(f32, @floatFromInt(@field(base, c)));
            @field(vertex.c, c) = @intFromFloat(@min(255, share * @as(f32, @floatFromInt(@field(worn, c)))));
        }
    }
}

const Wear = struct {
    seed: usize,

    fn worn(w: Wear, i: usize, amount: f32) f32 {
        return 1 + amount * (model.seededNoise(w.seed, i) - 0.5);
    }
};

const Row = struct { y: f32, x: f32, z: f32, fore: f32 = 0.03 };

fn girthRing(comptime n: usize, row: Row, grow: f32) [n]V {
    return paper.ring(n, v(0, row.y, row.fore), row.x + grow, row.z + grow);
}

fn shell(i: camp.Ink(Paper), w: Wear, comptime n: usize, rows: []const Row, grow: f32, shade: f32, gap: f32) void {
    var last = girthRing(n, rows[0], grow);
    for (rows[1..], 1..) |row, r| {
        const next = girthRing(n, row, grow);
        for (0..n) |a| {
            const b = (a + 1) % n;
            const mid = last[a].lerp(last[b], 0.5);
            if (gap > 0 and mid.z > 0 and @abs(mid.x) < gap) continue;
            i.quad(last[a], last[b], next[b], next[a], shade * w.worn(a + 23 * r, 0.14));
        }
        last = next;
    }
}

const chest = [_]Row{ .{ .y = 0.45, .x = 0.335, .z = 0.28, .fore = 0.01 }, .{ .y = 0.66, .x = 0.345, .z = 0.3 }, .{ .y = 0.84, .x = 0.333, .z = 0.287, .fore = 0.034 } };
const scarf = [_]Row{ .{ .y = 0.745, .x = 0.345, .z = 0.297 }, .{ .y = 0.805, .x = 0.365, .z = 0.32 }, .{ .y = 0.862, .x = 0.3, .z = 0.262, .fore = 0.036 } };

fn rowAt(low: Row, high: Row, y: f32) Row {
    const k = (y - low.y) / (high.y - low.y);
    return .{ .y = y, .x = std.math.lerp(low.x, high.x, k), .z = std.math.lerp(low.z, high.z, k), .fore = std.math.lerp(low.fore, high.fore, k) };
}

fn heightOn(a: V, b: V, y: f32) V {
    return a.lerp(b, (y - a.y) / (b.y - a.y));
}

fn clothes(p: Paper, r: Recipe, w: Wear, sit: f32) void {
    const coat = camp.ink(p, .luido_coat);
    const leather = camp.ink(p, .luido_leather);
    camp.ink(p, .luido_linen).quad(v(-0.12, 0.45, 0.325), v(0.12, 0.45, 0.325), v(0.12, 0.8, 0.34), v(-0.12, 0.8, 0.34), 1);
    // A worn scarf hides the top of the coat, so the cloth under it stops inside the wrap.
    const tuck = if (r.scarf == .bare) std.math.inf(f32) else (scarf[0].y + scarf[1].y) / 2;
    var bust = chest;
    bust[2] = rowAt(chest[1], chest[2], @min(chest[2].y, tuck));
    shell(coat, w, 12, &bust, 0.04, 1, 0.1);
    const hang: f32 = switch (r.coat) {
        .short => 0.3,
        .long => 0.13,
        .trailing => 0.05,
    };
    const k = (0.47 - hang) / 0.34;
    const spread = 0.05 * sit;
    const low = Row{ .y = std.math.lerp(hang, @max(hang, 0.33), sit), .x = 0.36 + 0.055 * k + spread, .z = 0.305 + 0.06 * k + spread, .fore = 0.01 - 0.03 * k };
    shell(coat, w, 12, &.{ low, .{ .y = 0.47, .x = 0.36, .z = 0.305, .fore = 0.01 } }, 0.022, 1, 0.13);
    shell(camp.ink(p, .luido_trim), w, 12, &.{ .{ .y = low.y - 0.04, .x = low.x + 0.005, .z = low.z + 0.005, .fore = low.fore }, low }, 0.024, 1, 0.13);
    for (sides) |s| {
        const bottom = v(s * 0.1, 0.52, 0.362);
        const top = heightOn(bottom, v(s * 0.12, 0.85, 0.345), @min(0.85, tuck));
        coat.quad(top, bottom, bottom.add(v(s * 0.05, 0, -0.01)), top.add(v(s * 0.12, 0, -0.035)), 0.78);
    }

    shell(leather, w, 12, &.{ .{ .y = 0.455, .x = 0.35, .z = 0.295, .fore = 0.012 }, .{ .y = 0.52, .x = 0.35, .z = 0.298, .fore = 0.016 } }, 0.055, 1, 0);
    const brass = camp.ink(p, .luido_brass);
    brass.spike(4, v(0, 0.488, 0.38), v(0, 0.488, 0.408), 0.052, 1);
    for (sides) |s| brass.spike(4, v(s * 0.185, 0.66, 0.345), v(s * 0.187, 0.66, 0.378), 0.027, 1);
    const breast = v(0.08, 0.71, 0.385);
    const strap = [_]V{ heightOn(breast, v(0.22, 0.86, 0.28), @min(0.86, tuck)), breast, v(-0.12, 0.59, 0.385), v(-0.33, 0.47, 0.21) };
    for (strap[0 .. strap.len - 1], strap[1..]) |a, b| leather.quad(a.add(v(0, 0.026, 0)), b.add(v(0, 0.026, 0)), b.add(v(0, -0.026, 0.004)), a.add(v(0, -0.026, 0.004)), 0.9);

    if (r.scarf == .bare) return;
    const wool = camp.ink(p, .luido_scarf);
    shell(wool, w, 10, &scarf, 0.05, 1, 0);
    if (r.scarf == .hanging) wool.quad(v(0.1, 0.8, 0.405), v(0.2, 0.8, 0.375), v(0.205, 0.545, 0.375), v(0.115, 0.52, 0.4), 0.9);
}

fn purse(p: Paper) void {
    const leather = camp.ink(p, .luido_leather);
    const at = v(-0.4, 0.36, 0.12);
    const belly = paper.ring(6, at, 0.09, 0.09);
    const neck = paper.ring(6, at.add(v(0, 0.075, 0)), 0.04, 0.04);
    const frill = paper.ring(6, at.add(v(0, 0.115, 0)), 0.062, 0.062);
    leather.fan(at.add(v(0, -0.075, 0)), &belly, 1);
    leather.join(&belly, &neck, 1.14);
    leather.join(&neck, &frill, 1.3);
    leather.cap(&frill, 0.8);
}

fn expression(p: Paper, clock: f32, r: Recipe, w: Wear, mood: Expression) void {
    const shut = calc.window(@mod(clock, 5.7), 0.1, 0.19, 0.24, 0.36);
    const hide = camp.ink(p, .luido_hide);
    const hair = camp.ink(p, .luido_brows);
    const weight: f32 = switch (r.brow) {
        .light => 0.7,
        .heavy => 1,
        .furrowed => 1.1,
    };
    const frown: f32 = if (r.brow == .furrowed) 0.026 else 0;
    const knit = 0.035 * mood.brow_angle;
    const raise = 0.03 * mood.brow_height;
    for (sides) |s| {
        const at = v(s * 0.108, 1.068, 0.32);
        const tall = 0.036 * (1 - 0.88 * shut) * mood.eyeHeight(0.45);
        const white = paper.section(6, at, across, v(0, 1, -0.14), 0.045, tall);
        camp.ink(p, .luido_linen).fan(at.add(v(0, 0, 0.014)), &white, 1.5);
        const iris = paper.section(5, at.add(v(-s * 0.002, -0.003, 0.014)), across, v(0, 1, -0.1), 0.023, 0.72 * tall);
        camp.ink(p, .luido_eyes).cap(&iris, 0.42);
        const lid = (0.5 + 0.4 * @max(0, mood.eyes)) * tall;
        const fold = @max(0.042, lid + 0.004);
        hide.quad(at.add(v(-s * 0.05, lid, 0.024)), at.add(v(s * 0.052, lid - 0.006, 0.008)), at.add(v(s * 0.05, fold, -0.012)), at.add(v(-s * 0.05, fold + 0.002, 0.004)), 0.94);

        const arch = [_]V{ v(s * 0.05, 1.126 - frown + knit + raise, 0.33), v(s * 0.115, 1.143 - 0.3 * frown + raise, 0.318), v(s * 0.188, 1.112 - 0.7 * knit + raise, 0.28) };
        const thick = [_]f32{ 0.024, 0.03, 0.008 };
        for (0..2) |i| hair.quad(arch[i].add(v(0, thick[i] * weight, -0.008)), arch[i + 1].add(v(0, thick[i + 1] * weight, -0.008)), arch[i + 1], arch[i], w.worn(320 + i, 0.2));

        if (r.mustache == .bare) continue;
        const whiskers = camp.ink(p, .luido_mustache);
        const part = 0.012 * mood.mouth_open;
        const under = [_]V{ v(s * 0.004, 0.884 + part, 0.404), v(s * 0.1, 0.862 + part + 0.012 * mood.mouth, 0.42) };
        const curl = v(0, 0.05 * mood.mouth, 0);
        const end = v(s * 0.235, 0.9, 0.37).add(curl);
        whiskers.tube(3, under[0], under[1], 0.034, 0.046, 1);
        if (r.mustache == .trimmed) {
            whiskers.spike(3, under[1], end, 0.046, 0.92);
        } else {
            whiskers.tube(3, under[1], end, 0.046, 0.028, 0.92);
            whiskers.spike(3, end, v(s * 0.262, 0.975, 0.345).add(curl), 0.028, 0.92);
        }
    }
}

fn ears(p: Paper, clock: f32, r: Recipe) void {
    const hide = camp.ink(p, .luido_hide);
    const long: f32 = switch (r.ears) {
        .short => 0.75,
        .natural => 1,
        .long => 1.35,
    };
    for (sides) |s| {
        const flap = 0.008 * @sin(clock * 0.9 + s) + 0.035 * calc.window(@mod(clock + 2.4 * s, 9), 2, 2.1, 2.2, 2.5);
        const top = v(s * 0.25, 1.165, 0.06);
        const low = v(s * 0.29, 1.055, 0.085);
        const heel = v(s * 0.28, 1.09, -0.06);
        const tip = v(s * 0.31, 1.11, 0.02).add(v(s * 0.095, 0.105 + flap, 0.01).scale(long));
        hide.tri(top, low, tip, 0.8);
        hide.tri(low, heel, tip, 0.92);
        hide.tri(heel, top, tip, 1);
    }
}

fn hat(p: Paper, r: Recipe) void {
    if (r.hat == .bare) return;
    const felt = camp.ink(p, .luido_hat);
    const seat = paper.Frame.turned(v(0, 1.215, 0.02), 0, -0.05, 0.08);
    const n = 8;
    const Ring = struct {
        fn at(f: paper.Frame, y: f32, radius: f32) [n]V {
            var ring = paper.ring(n, v(0, y, 0), radius, radius * 0.94);
            for (&ring) |*pt| pt.* = f.point(pt.*);
            return ring;
        }
    };
    const wide: f32 = if (r.hat == .wide) 0.34 else 0.28;
    var brim = Ring.at(seat, 0.02, wide);
    var under = Ring.at(seat, 0.004, wide - 0.01);
    for (&brim, &under, 0..) |*top, *low, i| {
        const sag = 0.02 * (top.z * top.z) / 0.12 - 0.035 * @abs(top.x) / wide - 0.012 * calc.scatter(i + 41);
        top.y -= sag;
        low.y -= sag;
    }
    const foot = Ring.at(seat, 0.045, 0.215);
    const band = Ring.at(seat, 0.085, 0.208);
    const wall = Ring.at(seat, 0.205, 0.165);
    felt.cap(&under, 0.66);
    felt.join(&under, &brim, 0.7);
    felt.join(&brim, &foot, 1);
    camp.ink(p, .luido_trim).join(&foot, &band, 1);
    felt.join(&band, &wall, 1.04);
    felt.fan(seat.point(v(0.01, 0.16, 0.01)), &wall, 0.78);

    if (r.feather == .bare) return;
    const reach: f32 = if (r.feather == .long) 1 else 0.68;
    const quill = seat.point(v(0.19, 0.06, 0.06));
    const tip = quill.lerp(seat.point(v(0.31, 0.36, -0.16)), reach);
    const mid = quill.lerp(tip, 0.55).add(v(0.03 * reach, 0.01, 0.01));
    const wide_at = v(0.024, -0.01, 0.045).scale(reach);
    const plume = camp.ink(p, .luido_feather);
    plume.quad(quill, mid.add(wide_at), tip, mid, 1);
    plume.quad(quill, mid, tip, mid.subtract(wide_at), 0.8);
}

const Reach = struct { shoulder: V, elbow: V, wrist: V };

fn reachFor(side: f32, wrist: V, pole: V) Reach {
    const shoulder = v(side * 0.32, 0.785, 0.04);
    const chain = paper.twoBone(shoulder, wrist, upper_arm, forearm, pole);
    return .{ .shoulder = shoulder, .elbow = chain.middle, .wrist = chain.end };
}

fn offering(clock: f32) Reach {
    return reachFor(1, v(0.41, 0.6 + 0.006 * @sin(clock * 1.1), 0.38), v(0.7, -0.8, -0.2));
}

fn resting(fetched: f32, shift: V) Reach {
    const stool = Stool.at(fetched);
    const loose = v(-0.4, 0.545, 0.16).lerp(v(-0.27, 0.47, 0.3), stool.sit);
    return reachFor(-1, loose.lerp(stool.grip().subtract(shift), stool.hand), v(-1, 0.1, -0.5));
}

fn sleeve(p: Paper, arm: Reach, palm: V) void {
    const coat = camp.ink(p, .luido_coat);
    const cuff = arm.elbow.lerp(arm.wrist, 0.68);
    coat.tube(5, arm.shoulder, arm.elbow, 0.108, 0.092, 1);
    coat.tube(5, arm.elbow, cuff, 0.092, 0.086, 1);
    camp.ink(p, .luido_trim).rod(5, cuff, arm.wrist, 0.1, 0.104, 1);
    camp.ink(p, .luido_linen).tube(5, arm.wrist, arm.wrist.lerp(palm, 0.35), 0.084, 0.08, 1);
    camp.ink(p, .luido_hide).rod(5, arm.wrist.lerp(palm, 0.3), palm, 0.072, 0.078, 0.55);
}

fn arms(p: Paper, clock: f32, r: Recipe, rest: Reach) void {
    const give = offering(clock);
    const palm = give.wrist.add(v(0.01, 0.028, 0.085));
    sleeve(p, give, palm);
    if (r.hand == .bottle) {
        const glass = camp.ink(p, .luido_bottle);
        const wax = camp.ink(p, .luido_scarf);
        const base = palm.add(v(0, 0.06, 0.005));
        const heights = [_]f32{ 0.045, 0.1, 0.14, 0.23 };
        const radii = [_]f32{ 0.078, 0.068, 0.027, 0.03 };
        var last = paper.ring(6, base, 0.05, 0.05);
        for (heights, radii, 0..) |y, radius, i| {
            const next = paper.ring(6, base.add(v(0, y, 0)), radius, radius);
            (if (i == 3) wax else glass).join(&last, &next, 0.92 + 0.07 * @as(f32, @floatFromInt(i)));
            last = next;
        }
        wax.cap(&last, 1.1);
    }
    sleeve(p, rest, rest.wrist.add(v(0.035, -0.075, 0.03)));
}

fn tail(p: Paper) void {
    const hide = camp.ink(p, .luido_hide);
    const curl = [_]V{ v(0, 0.48, -0.27), v(0.045, 0.545, -0.325), v(-0.03, 0.575, -0.35), v(-0.055, 0.505, -0.375), v(0.01, 0.485, -0.4) };
    for (curl[0 .. curl.len - 1], curl[1..], 0..) |a, b, i| {
        const r = 0.026 - 0.003 * @as(f32, @floatFromInt(i));
        hide.tube(3, a, b, r, r - 0.003, 0.8);
    }
    hide.spike(3, curl[curl.len - 1], v(0.05, 0.53, -0.41), 0.014, 0.8);
}

// Judge by the unposed body so every pose keeps the same faces.
fn buryBody(p: Paper) void {
    const Scratch = struct {
        threadlocal var body: paper.Mesh = .{};
    };
    const still = Scratch.body.start();
    const stand = pib.Pose{ .pos = calc.zero, .face = v(0, 0, 1) };
    const plain = Paper{ .map = .{ .pose = &stand, .lean = stand.lean(), .grounded = true }, .mesh = still };
    pib.legs(plain);
    pib.body(plain);
    const list = &p.mesh.vertices;
    if (still.out_of_memory or list.items.len != still.vertices.items.len) {
        p.mesh.out_of_memory = true;
        return;
    }
    var kept: usize = 0;
    var i: usize = 0;
    while (i < still.vertices.items.len) : (i += 3) {
        const rest = still.vertices.items[i..][0..3];
        const top = @max(rest[0].p.y, rest[1].p.y, rest[2].p.y);
        const bottom = @min(rest[0].p.y, rest[1].p.y, rest[2].p.y);
        const underfoot = top < 0.15 and top - bottom < 0.004;
        if (underfoot or (top < 0.8 and bottom > 0.15)) continue;
        const face = list.items[i..][0..3].*;
        list.items[kept..][0..3].* = face;
        kept += 3;
    }
    list.shrinkRetainingCapacity(kept);
}

fn emit(p: Paper, pose: Pose) void {
    const r = pose.recipe;
    const w = Wear{ .seed = pose.seed };
    var upper = p;
    upper.map.head_turn = .of(p.map.pose.head_turn);
    pib.legs(p);
    pib.body(upper);
    buryBody(p);
    pib.muzzle(upper);
    reclothe(p, 0);
    tail(p);
    ears(upper, pose.clock, r);
    expression(upper, pose.clock, r, w, pose.mood);
    pib.mouth(upper, pose.mood);
    hat(upper, r);
    const stool = Stool.at(pose.fetched);
    const shift = v(0, 0, Stool.back * stool.sit);
    clothes(p, r, w, stool.sit);
    purse(p);
    arms(p, pose.clock, r, resting(pose.fetched, shift));
    stool.draw(p, shift);
}

test "Luido's arms keep their bone lengths and his figure stays on the ground inside its bounds" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for (0..40) |i| {
        const pose = Pose{ .pos = v(1, 0, -2), .face = v(0.6, 0, 0.8), .clock = @as(f32, @floatFromInt(i)) * 0.23 };
        for ([_]Reach{ offering(pose.clock), resting(pose.fetched, calc.zero) }) |arm| {
            try std.testing.expectApproxEqAbs(upper_arm, arm.shoulder.distance(arm.elbow), 0.001);
            try std.testing.expectApproxEqAbs(forearm, arm.elbow.distance(arm.wrist), 0.001);
        }
        pose.dress(&mesh);
        for (mesh.vertices.items) |vertex| {
            try std.testing.expect(vertex.p.y > -0.01);
            try std.testing.expect(pose.bounds().contains(vertex.p));
        }
    }
}

test "nothing Luido wears pokes through his scarf" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const held = (Pose{ .pos = calc.zero, .face = v(0, 0, 1) }).stance();
    const p = Paper{ .map = .{ .pose = &held, .lean = held.lean() }, .mesh = mesh.start(), .shadow_opacity = 1 };
    clothes(p, .{ .scarf = .hanging }, .{ .seed = 13 }, 0);
    var wrap: f32 = 0;
    var under: f32 = 0;
    for (mesh.vertices.items) |vertex| {
        const part = wardrobe.partAt(vertex.uv.x) orelse continue;
        const top = if (part == .luido_scarf) &wrap else &under;
        top.* = @max(top.*, vertex.p.y);
    }
    try std.testing.expect(under > 0.5);
    try std.testing.expect(under < wrap - 0.05);
}

test "Luido fetches his stump at night, sits on it and puts it away by day" {
    var life = Life.init(std.Random.DefaultPrng.init(4));
    life.update(false, 0.1);
    try std.testing.expectEqual(@as(f32, 0), life.fetched);
    for (0..200) |_| {
        const before = life.fetched;
        life.update(true, 0.1);
        try std.testing.expect(life.fetched - before < 0.11);
    }
    try std.testing.expectEqual(Stool.time, life.fetched);
    for (0..200) |_| life.update(false, 0.1);
    try std.testing.expectEqual(@as(f32, 0), life.fetched);
    var arriving = Life.init(std.Random.DefaultPrng.init(4));
    arriving.update(true, 0.1);
    try std.testing.expectEqual(Stool.time, arriving.fetched);
}

test "Luido turns back at once when day breaks while he fetches his stump" {
    var life = Life.init(std.Random.DefaultPrng.init(4));
    life.update(false, 0.1);
    while (life.fetched < Stool.clears) life.update(true, 0.1);
    const held = life.fetched;
    life.update(false, 0.1);
    try std.testing.expect(life.fetched < held);
}

test "Luido's feet stay down, his stump lands under him and every frame has the same faces" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var faces: ?usize = null;
    for (0..77) |i| {
        const fetched = @as(f32, @floatFromInt(i)) / 20;
        const pose = Pose{ .pos = calc.zero, .face = v(0, 0, 1), .clock = 2 + fetched, .fetched = fetched };
        pose.dress(&mesh);
        const count = mesh.vertices.items.len;
        try std.testing.expectEqual(faces orelse count, count);
        faces = count;
        var soles: f32 = 1;
        var stump: f32 = 1;
        for (mesh.vertices.items) |vertex| {
            errdefer std.debug.print("at {d:.2}: {d:.3} {d:.3} {d:.3}\n", .{ fetched, vertex.p.x, vertex.p.y, vertex.p.z });
            try std.testing.expect(vertex.p.y > -0.02);
            try std.testing.expect(pose.bounds().contains(vertex.p));
            if (wardrobe.partAt(vertex.uv.x) == .luido_stool_bark) stump = @min(stump, vertex.p.y) else soles = @min(soles, vertex.p.y);
        }
        try std.testing.expect(soles < 0.02);
        if (fetched >= Stool.lands) try std.testing.expectApproxEqAbs(@as(f32, 0), stump, 0.01);
        if (fetched <= Stool.grasps) try std.testing.expect(stump > 0.3);
    }
}
