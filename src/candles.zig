const std = @import("std");
const V = @import("raylib").Vector3;
const v = V.init;
const calc = @import("calc.zig");
const camp = @import("camp.zig");
const gen = @import("generation.zig");
const paper = @import("paper.zig");
const placement = @import("placement.zig");
const model = @import("creature_figure.zig");
const Figure = model.Figure;
const Part = @import("wardrobe.zig").Part;
const lerp = std.math.lerp;
const tau = std.math.tau;
const sides = [_]f32{ -1, 1 };

pub const Holder = enum { candles, melting_candles, candelabra, ritual_stand };

pub fn holderOf(kind: anytype) ?Holder {
    return placement.sameTag(Holder, kind);
}

pub const max_candles = 7;

pub const Candle = struct {
    foot: V,
    top: V,
    radius: f32,

    const wick_length: f32 = 0.045;

    fn upright(at: V, tall: f32, radius: f32) Candle {
        return .{ .foot = at, .top = at.add(v(0, tall, 0)), .radius = radius };
    }

    pub fn wick(c: Candle) V {
        return c.top.add(v(0, wick_length - 0.3 * c.radius, 0));
    }

    fn height(c: Candle) f32 {
        return c.top.y - c.foot.y;
    }
};

pub const Row = std.BoundedArray(Candle, max_candles);

// The mesh and the flames both read this row, so every wick burns where it stands.
pub fn row(holder: Holder, recipes: gen.Recipes, seed: u64) Row {
    return switch (holder) {
        inline else => |h| {
            const recipe = @field(recipes, @tagName(h));
            const salt = camp.saltOf(seed, recipe);
            return switch (h) {
                .candles => pillars(recipe, salt),
                .melting_candles => stubs(recipe, salt),
                .candelabra => Stand.of(recipe).row(),
                .ritual_stand => altarCandles(recipe, salt),
            };
        },
    };
}

// The light sits above the middle candle, wherever the seed moves the others.
pub fn glow(holder: Holder) V {
    return v(0, switch (holder) {
        .candles => 0.5,
        .melting_candles => 0.36,
        .candelabra => 1.55,
        .ritual_stand => table_top + 0.36,
    }, 0);
}

const spots = [max_candles][2]f32{ .{ 0, -0.02 }, .{ 0.18, 0.07 }, .{ -0.16, 0.11 }, .{ 0.09, -0.2 }, .{ -0.2, -0.12 }, .{ 0.07, 0.25 }, .{ -0.02, -0.33 } };

fn spot(salt: usize, i: usize, spread: f32) V {
    const x = spots[i][0] + 0.05 * (model.seededNoise(salt, 2 * i) - 0.5);
    const z = spots[i][1] + 0.05 * (model.seededNoise(salt, 2 * i + 1) - 0.5);
    return v(spread * x, 0, spread * z);
}

fn pillars(r: gen.Candles, salt: usize) Row {
    var out = Row{};
    const tall = [max_candles]f32{ 0.42, 0.29, 0.19, 0.35, 0.24, 0.13, 0.17 };
    const stretch = gen.sized(r.height, 0.62, 1.3);
    const girth = gen.sized(r.girth, 0.78, 1.25);
    for (0..gen.candleCount(r.count)) |i| {
        const vary = 0.85 + 0.3 * model.seededNoise(salt, 20 + i);
        out.appendAssumeCapacity(.upright(spot(salt, i, @max(1, girth)), tall[i] * stretch * vary, girth * (0.06 + 0.02 * model.seededNoise(salt, 30 + i))));
    }
    return out;
}

fn stubs(r: gen.MeltingCandles, salt: usize) Row {
    var out = Row{};
    const tall = [max_candles]f32{ 0.27, 0.2, 0.13, 0.17, 0.1, 0.075, 0.12 };
    const left: f32 = switch (r.melt) {
        .dripping => 1.15,
        .slumped => 0.9,
        .pooled => 0.55,
    };
    const lean: f32 = if (r.melt == .slumped) 0.45 else 0.16;
    for (0..gen.candleCount(r.count)) |i| {
        const at = spot(salt, i, 0.96);
        const height = tall[i] * left * (0.88 + 0.24 * model.seededNoise(salt, 20 + i));
        const a = tau * model.seededNoise(salt, 40 + i);
        const tip = lean * height * model.seededNoise(salt, 50 + i);
        out.appendAssumeCapacity(.{
            .foot = at.add(v(0, 0.012, 0)),
            .top = at.add(v(tip * @cos(a), 0.012 + height, tip * @sin(a))),
            .radius = 0.066 + 0.02 * model.seededNoise(salt, 30 + i),
        });
    }
    return out;
}

fn wickOn(p: Figure, c: Candle, part: Part) void {
    const root = c.top.add(v(0, -0.3 * c.radius, 0));
    camp.ink(p, part).tube(3, root, c.wick(), 0.011, 0.009, 1);
}

// The column's radius a share of the way down from its lip, as column() cuts it.
fn girthAt(flare: f32, down: f32) f32 {
    if (flare <= waisted) return lerp(lip_share, flare, down);
    return if (down < waist_drop) lerp(lip_share, waist_share, down / waist_drop) else lerp(waist_share, flare, (down - waist_drop) / (1 - waist_drop));
}

const waisted: f32 = 1.3;
const lip_share: f32 = 0.96;
const waist_share: f32 = 1.12;
const waist_drop: f32 = 0.66;

fn runnel(wax: camp.Ink(Figure), c: Candle, flare: f32, a: f32, share: f32, shade: f32) void {
    const length = share * c.height();
    const axis = c.top.subtract(c.foot).scale(1 / c.height());
    const out = v(@cos(a), 0, @sin(a));
    const side = v(-out.z, 0, out.x).scale(0.42 * c.radius);
    const root = c.top.add(v(0, 0.004, 0)).add(out.scale(0.86 * c.radius));
    const low = root.subtract(axis.scale(length));
    const bead = low.add(axis.scale(0.3 * length)).add(out.scale((girthAt(flare, 0.7 * share) - 0.72) * c.radius));
    const tip = low.add(out.scale((girthAt(flare, share) - 0.84) * c.radius));
    wax.tri(root.add(side), root.subtract(side), bead, 1.08 * shade);
    wax.tri(root.add(side), bead, tip, shade);
    wax.tri(root.subtract(side), bead, tip, 0.94 * shade);
}

fn column(comptime n: usize, p: Figure, wax: camp.Ink(Figure), c: Candle, flare: f32, salt: usize) void {
    const rim = lip_share * c.radius;
    const base = paper.ring(n, c.foot, flare * c.radius, flare * c.radius);
    var lip = paper.ring(n, c.top, rim, rim);
    for (&lip, 0..) |*at, i| at.y += 0.02 * (p.map.noise(salt + i) - 0.5);
    const well = paper.ring(n, c.top.add(v(0, -0.28 * c.radius, 0)), 0.62 * rim, 0.62 * rim);
    if (flare > waisted) {
        const waist = paper.ring(n, c.foot.lerp(c.top, 1 - waist_drop), waist_share * c.radius, waist_share * c.radius);
        wax.join(&base, &waist, 0.88 * p.map.worn(salt + 10, 0.12));
        wax.join(&waist, &lip, p.map.worn(salt + 11, 0.12));
    } else wax.join(&base, &lip, p.map.worn(salt + 10, 0.14));
    wax.join(&lip, &well, 1.1);
    wax.cap(&well, 0.94);
}

pub fn candles(p: Figure, r: gen.Candles, salt: usize) void {
    const wax = camp.ink(p, .candles_wax);
    for (pillars(r, salt).constSlice(), 0..) |c, i| {
        column(6, p, wax, c, 1.1, 60 + 12 * i);
        for (0..2) |k| {
            const a = tau * p.map.noise(150 + 2 * i + k);
            runnel(wax, c, 1.1, a, 0.25 + 0.4 * p.map.noise(170 + 2 * i + k), 1);
        }
        wickOn(p, c, .candles_wick);
    }
}

pub fn meltingCandles(p: Figure, r: gen.MeltingCandles, salt: usize) void {
    const wax = camp.ink(p, .melting_candles_wax);
    const melted = stubs(r, salt);
    const spread: f32 = switch (r.melt) {
        .dripping => 0.75,
        .slumped => 1,
        .pooled => 1.12,
    };
    const around: f32 = switch (r.count) {
        .three => 0.24,
        .five => 0.31,
        .seven => 0.36,
    };
    const n = 11;
    var rim = paper.ring(n, v(0, 0, 0.0), 1, 1);
    var crest = rim;
    for (&rim, &crest, 0..) |*edge, *inner, i| {
        const far = around * spread * (0.86 + 0.24 * p.map.noise(200 + i));
        const out = edge.*;
        edge.* = v(far * out.x, -0.004, far * out.z);
        inner.* = v(0.86 * far * out.x, 0.024, 0.86 * far * out.z);
    }
    wax.join(&rim, &crest, 0.9);
    wax.fan(v(0, 0.034, 0), &crest, 0.98);
    for (melted.constSlice(), 0..) |c, i| {
        const flare: f32 = if (r.melt == .dripping) 1.4 else 1.75;
        column(6, p, wax, c, flare, 60 + 12 * i);
        for (0..3) |k| {
            const a = calc.goldenTurn(tau * p.map.noise(150 + i), k);
            runnel(wax, c, flare, a, 0.55 + 0.4 * p.map.noise(170 + 3 * i + k), 1.06);
        }
        wickOn(p, c, .melting_candles_wick);
    }
}

const Stand = struct {
    recipe: gen.Candelabra,

    const crown: f32 = 1.14;
    const joint: f32 = 0.86;
    const candle: f32 = 0.17;
    const thick: f32 = 0.037;

    fn of(r: gen.Candelabra) Stand {
        return .{ .recipe = r };
    }

    fn arms(s: Stand) usize {
        return gen.candleCount(s.recipe.count) - 1;
    }

    fn cup(s: Stand, i: usize) V {
        const upper = s.recipe.branches == .tiered and i % 2 == 1;
        const reach: f32 = if (upper) 0.2 else 0.31;
        const turn = tau * calc.number(i) / calc.number(s.arms());
        return v(reach * @cos(turn), if (upper) 1.09 else if (s.recipe.branches == .tiered) 0.88 else 0.98, reach * @sin(turn));
    }

    fn row(s: Stand) Row {
        var out = Row{};
        out.appendAssumeCapacity(.upright(v(0, crown + 0.03, 0), 1.18 * candle, thick));
        for (0..s.arms()) |i| out.appendAssumeCapacity(.upright(s.cup(i).add(v(0, 0.03, 0)), candle * (1 - 0.12 * calc.number(i % 3)), thick));
        return out;
    }
};

pub fn candelabra(p: Figure, r: gen.Candelabra) void {
    const metal = camp.ink(p, .candelabra_metal);
    const stand = Stand.of(r);
    const m = Part.candelabra_metal;
    const shaft_foot: f32 = switch (r.foot) {
        .tripod => 0.16,
        .round => 0.05,
    };
    camp.spun(p, 6, &.{
        .{ .y = shaft_foot, .r = 0.028, .part = m },
        .{ .y = shaft_foot + 0.07, .r = 0.056, .part = m, .shade = 0.9 },
        .{ .y = shaft_foot + 0.13, .r = 0.026, .part = m },
        .{ .y = 0.55, .r = 0.024, .part = m, .shade = 0.94 },
        .{ .y = 0.6, .r = 0.052, .part = m },
        .{ .y = 0.65, .r = 0.024, .part = m },
        .{ .y = Stand.joint - 0.04, .r = 0.03, .part = m, .shade = 0.94 },
        .{ .y = Stand.joint, .r = 0.05, .part = m },
        .{ .y = Stand.joint + 0.05, .r = 0.024, .part = m },
        .{ .y = Stand.crown, .r = 0.026, .part = m },
    }, 0, 0.02);
    switch (r.foot) {
        .tripod => for (0..3) |i| {
            const a = tau * calc.number(i) / 3 + std.math.pi / 2.0;
            const out = v(@cos(a), 0, @sin(a));
            const knee = out.scale(0.15).add(v(0, 0.17, 0));
            const toe = out.scale(0.27).add(v(0, 0.025, 0));
            metal.tube(4, v(0, shaft_foot + 0.07, 0), knee, 0.028, 0.026, 0.94);
            metal.tube(4, knee, toe, 0.026, 0.024, 1);
            metal.rod(5, toe.add(v(0, -0.025, 0)), toe.add(v(0, 0.025, 0)), 0.045, 0.03, 1.04);
        },
        .round => camp.spun(p, 8, &.{ .{ .y = 0, .r = 0.24, .part = m }, .{ .y = 0.035, .r = 0.235, .part = m }, .{ .y = 0.06, .r = 0.13, .part = m, .shade = 1.06 }, .{ .y = 0.11, .r = 0.04, .part = m } }, 60, 0.02),
    }
    for (0..stand.arms()) |i| {
        const cup = stand.cup(i);
        const out = v(cup.x, 0, cup.z).normalize();
        const reach = calc.lengthXZ(cup);
        const root = v(0, Stand.joint, 0);
        if (r.branches == .angular) {
            const elbow = out.scale(reach).add(v(0, Stand.joint, 0));
            metal.tube(4, root, elbow.add(out.scale(0.018)), 0.02, 0.02, 0.95);
            metal.tube(4, elbow, cup, 0.02, 0.018, 1);
        } else {
            const dip = out.scale(0.55 * reach).add(v(0, Stand.joint - 0.06, 0));
            const rise = out.scale(0.97 * reach).add(v(0, lerp(dip.y, cup.y, 0.42), 0));
            metal.tube(3, root, dip, 0.02, 0.02, 0.92);
            metal.tube(3, dip, rise, 0.02, 0.019, 1);
            metal.tube(3, rise, cup, 0.019, 0.017, 1.04);
        }
    }
    const wax = camp.ink(p, .candelabra_wax);
    for (stand.row().constSlice(), 0..) |c, i| {
        const pan = camp.turned(p, c.foot.add(v(0, -0.045, 0)), 0, 0, 0);
        camp.spun(pan, 6, &.{ .{ .y = 0, .r = 0.02, .part = m }, .{ .y = 0.045, .r = 0.08, .part = m }, .{ .y = 0.03, .r = 0.05, .part = m, .shade = 0.8 } }, 90 + i, 0.02);
        const lit = Candle{ .foot = c.foot.add(v(0, -0.012, 0)), .top = c.top, .radius = c.radius };
        column(5, p, wax, lit, 1.04, 140 + 12 * i);
        if (r.wax == .dripping) for (0..2) |k| runnel(wax, c, 1.04, calc.goldenTurn(tau * p.map.noise(230 + i), k), 0.35 + 0.4 * p.map.noise(240 + 2 * i + k), 1.06);
        wickOn(p, c, .candelabra_wick);
    }
}

const table_top: f32 = 0.78;
pub const table_half = v(0.62, 0.035, 0.37);

fn altarCandles(r: gen.RitualStand, salt: usize) Row {
    var out = Row{};
    const at = [_][2]f32{ .{ -0.5, -0.23 }, .{ 0.5, -0.23 }, .{ -0.36, -0.27 }, .{ 0.37, -0.28 }, .{ -0.52, -0.08 }, .{ 0.53, -0.09 } };
    const tall = [at.len]f32{ 0.27, 0.23, 0.15, 0.3, 0.12, 0.13 };
    const count: usize = switch (r.candles) {
        .two => 2,
        .four => 4,
        .six => 6,
    };
    for (at[0..count], tall[0..count], 0..) |spot_xz, height, i| {
        out.appendAssumeCapacity(.upright(v(spot_xz[0], table_top, spot_xz[1]), height * (0.85 + 0.3 * model.seededNoise(salt, 20 + i)), 0.042 + 0.01 * model.seededNoise(salt, 30 + i)));
    }
    return out;
}

pub fn ritualStand(p: Figure, r: gen.RitualStand, salt: usize) void {
    const wood = camp.ink(p, .ritual_stand_wood);
    const under = table_top - 2 * table_half.y;
    camp.box(wood, v(0, table_top - table_half.y, 0), table_half, 1.05, 1);
    camp.box(wood, v(0, under - 0.045, 0), v(0.52, 0.045, 0.29), 0.78, 8);
    for (sides) |x| for (sides) |z| {
        const head = v(0.47 * x, under, 0.24 * z);
        const knee = v(0.51 * x, 0.42, 0.265 * z);
        const foot = v(0.46 * x, -0.02, 0.24 * z);
        wood.tube(4, head, knee, 0.062, 0.046, 0.94 * p.map.worn(14, 0.14));
        wood.tube(4, knee, foot, 0.046, 0.056, 0.88 * p.map.worn(15, 0.14));
    };
    for (sides) |x| wood.tube(4, v(0.48 * x, 0.2, -0.25), v(0.48 * x, 0.2, 0.25), 0.03, 0.03, 0.8);
    wood.tube(4, v(-0.48, 0.2, 0), v(0.48, 0.2, 0), 0.032, 0.032, 0.86);
    runner(p, r);
    stoneBowl(p);
    goblets(p, r);
    papers(p, r);
    herbs(p, r);
    const wax = camp.ink(p, .ritual_stand_wax);
    for (altarCandles(r, salt).constSlice(), 0..) |c, i| {
        column(5, p, wax, c, 1.28, 60 + 12 * i);
        runnel(wax, c, 1.28, calc.goldenTurn(2, i), 0.55, 1.06);
        wickOn(p, c, .ritual_stand_wick);
    }
}

fn runner(p: Figure, r: gen.RitualStand) void {
    const cloth = camp.ink(p, .ritual_stand_cloth);
    const drop: f32 = switch (r.cloth) {
        .bare => return,
        .short => 0.2,
        .long => 0.42,
    };
    const y = table_top + 0.01;
    const z = table_half.z + 0.014;
    const n = 4;
    const half: f32 = 0.27;
    var hem: [n + 1]V = undefined;
    for (&hem, 0..) |*at, i| {
        const u = 2 * calc.number(i) / n - 1;
        at.* = v(0.96 * half * u, y - drop * (1.3 - 0.42 * @abs(u)), z + 0.012 + 0.03 * p.map.noise(200 + i));
    }
    for (0..n) |i| {
        const x0 = half * (2 * calc.number(i) / n - 1);
        const x1 = half * (2 * calc.number(i + 1) / n - 1);
        const shade = p.map.worn(210 + i, 0.18);
        cloth.quad(v(x0, y, -z), v(x1, y, -z), v(x1, y, z), v(x0, y, z), shade);
        cloth.quad(v(x0, y, z), v(x1, y, z), hem[i + 1], hem[i], 0.88 * shade);
        cloth.quad(v(x0, y, -z), v(x1, y, -z), v(x1, y - 0.6 * drop, -z - 0.02), v(x0, y - 0.6 * drop, -z - 0.02), 0.8 * shade);
    }
}

fn stoneBowl(p: Figure) void {
    const b = Part.ritual_stand_bowl;
    camp.spun(camp.turned(p, v(0, table_top + 0.008, -0.1), 0.4, 0, 0), 7, &.{
        .{ .y = 0, .r = 0.085, .part = b },
        .{ .y = 0.035, .r = 0.1, .part = b, .shade = 0.84 },
        .{ .y = 0.12, .r = 0.185, .part = b },
        .{ .y = 0.15, .r = 0.18, .part = b, .shade = 1.1 },
        .{ .y = 0.142, .r = 0.14, .part = b, .shade = 1.06 },
        .{ .y = 0.09, .r = 0.1, .part = b, .shade = 0.62 },
    }, 230, 0.07);
}

fn goblets(p: Figure, r: gen.RitualStand) void {
    const g = Part.ritual_stand_gold;
    const at = [_][2]f32{ .{ 0.31, 0.09 }, .{ -0.27, -0.08 }, .{ 0.46, 0.2 } };
    const count: usize = switch (r.cups) {
        .one => 1,
        .two => 2,
        .three => 3,
    };
    for (at[0..count], 0..) |xz, i| {
        const size = 1.12 - 0.12 * calc.number(i);
        const q = camp.turned(p, v(xz[0], table_top + 0.008, xz[1]), 2 * p.map.noise(240 + i), 0, 0);
        camp.spun(q, 5, &.{
            .{ .y = 0, .r = 0.058 * size, .part = g },
            .{ .y = 0.022 * size, .r = 0.02 * size, .part = g, .shade = 0.9 },
            .{ .y = 0.085 * size, .r = 0.02 * size, .part = g },
            .{ .y = 0.125 * size, .r = 0.062 * size, .part = g, .shade = 0.94 },
            .{ .y = 0.2 * size, .r = 0.07 * size, .part = g },
            .{ .y = 0.14 * size, .r = 0.042 * size, .part = g, .shade = 0.7 },
        }, 250 + 60 * i, 0.02);
    }
}

fn papers(p: Figure, r: gen.RitualStand) void {
    const sheet = camp.ink(p, .ritual_stand_paper);
    const Sheet = struct { x: f32, z: f32, yaw: f32 };
    const laid = [_]Sheet{ .{ .x = -0.4, .z = 0.18, .yaw = 0.3 }, .{ .x = -0.17, .z = 0.21, .yaw = -0.35 }, .{ .x = 0.12, .z = 0.2, .yaw = 0.16 }, .{ .x = -0.31, .z = 0.08, .yaw = 1.1 }, .{ .x = 0.3, .z = 0.26, .yaw = -0.5 } };
    const count: usize = switch (r.papers) {
        .few => 2,
        .scattered => 4,
        .strewn => 5,
    };
    for (laid[0..count], 0..) |s, i| {
        const lift = table_top + 0.02 + 0.009 * calc.number(i);
        const q = camp.turned(p, v(s.x, lift, s.z), s.yaw + 0.3 * (p.map.noise(430 + i) - 0.5), 0, 0);
        var page = sheet;
        page.p.map.frame = q.map.frame;
        const curl = 0.012 + 0.03 * p.map.noise(440 + i);
        const half = v(0.085, 0, 0.115);
        const shade = p.map.worn(450 + i, 0.16);
        page.quad(v(-half.x, 0, -half.z), v(half.x, 0, -half.z), v(half.x, 0, 0.4 * half.z), v(-half.x, 0, 0.4 * half.z), shade);
        page.tri(v(-half.x, 0, 0.4 * half.z), v(half.x, 0, 0.4 * half.z), v(-half.x, 0, half.z), 0.97 * shade);
        page.tri(v(half.x, 0, 0.4 * half.z), v(half.x, curl, half.z), v(-half.x, 0, half.z), 1.08 * shade);
        for (0..3) |k| {
            const z = half.z * (-0.72 + 0.32 * calc.number(k));
            const end = half.x * (0.35 + 0.45 * p.map.noise(460 + 3 * i + k));
            page.quad(v(-0.76 * half.x, 0.009, z), v(end, 0.009, z), v(end, 0.009, z + 0.014), v(-0.76 * half.x, 0.009, z + 0.014), 0.45);
        }
    }
}

fn sprig(p: Figure, leaves: usize, length: f32, salt: usize) void {
    const green = camp.ink(p, .ritual_stand_herbs);
    green.tube(4, v(0, 0, -0.45 * length), v(0, 0, 0.1 * length), 0.013, 0.02, 0.7);
    for (0..leaves) |i| {
        const u = if (leaves == 1) 0 else 2 * calc.number(i) / calc.number(leaves - 1) - 1;
        const root = v(0.012 * u, 0, 0.02 * calc.number(i % 2));
        const reach = length * (0.62 + 0.3 * p.map.noise(salt + i));
        const tip = v(0.75 * reach * u, 0.02 + 0.03 * p.map.noise(salt + 10 + i), reach * (1 - 0.35 * @abs(u)));
        const mid = root.lerp(tip, 0.52).add(v(0, 0.022, 0));
        const side = calc.leftXZ(v(tip.x, 0, tip.z).normalize()).scale(0.026);
        const shade = p.map.worn(salt + 20 + i, 0.36);
        green.tri(root, mid.add(side), tip, 1.06 * shade);
        green.tri(root, mid.subtract(side), tip, 0.86 * shade);
    }
}

fn herbs(p: Figure, r: gen.RitualStand) void {
    const piled = camp.turned(p, v(0, table_top + 0.12, -0.1), 0, 0, 0);
    for (0..3) |i| sprig(camp.turned(piled, calc.zero, calc.goldenTurn(0.6, i), 0.75, 0), 2, 0.17, 500 + 40 * i);
    const Bundle = struct { at: V, yaw: f32, pitch: f32 };
    const edge = table_half.z + 0.035;
    const bundles = [_]Bundle{
        .{ .at = v(0.16, table_top + 0.028, 0.17), .yaw = 1.2, .pitch = 0 },
        .{ .at = v(-0.44, table_top - 0.14, edge), .yaw = 0, .pitch = -1.45 },
        .{ .at = v(0.45, table_top - 0.14, edge), .yaw = 0, .pitch = -1.45 },
        .{ .at = v(0.31, table_top - 0.14, edge), .yaw = 0, .pitch = -1.45 },
    };
    const count: usize = switch (r.herbs) {
        .sprig => 1,
        .bundles => 3,
        .plenty => 4,
    };
    for (bundles[0..count], 0..) |b, i| {
        const q = camp.turned(p, b.at, b.yaw, b.pitch, 0);
        sprig(q, 6, 0.23, 640 + 40 * i);
        camp.ink(q, .ritual_stand_cloth).tube(5, v(0, 0, -0.02), v(0, 0, 0.012), 0.027, 0.027, 0.9);
    }
}

test "every candle burns at the tip of its own wick, whatever the seed and recipe" {
    const Wicks = struct {
        part: Part,
        tips: std.BoundedArray(V, 4 * max_candles * 24) = .{},

        pub fn face(w: *@This(), part: Part, a: V, b: V, c: V, _: @import("raylib").Color) void {
            if (part == w.part) w.tips.appendSliceAssumeCapacity(&.{ a, b, c });
        }
    };
    for (std.enums.values(Holder)) |holder| {
        const kind = placement.sameTag(gen.Kind, holder).?;
        const part = switch (holder) {
            .candles => Part.candles_wick,
            .melting_candles => .melting_candles_wick,
            .candelabra => .candelabra_wick,
            .ritual_stand => .ritual_stand_wick,
        };
        for (gen.rows(kind), 0..) |_, field| {
            var recipes = gen.Recipes{};
            for (0..6) |seed| {
                var seen = Wicks{ .part = part };
                camp.build(placement.sameTag(camp.Piece, holder).?, seed, recipes, &seen);
                const lit = row(holder, recipes, seed);
                try std.testing.expect(lit.len > 1);
                for (lit.constSlice()) |c| {
                    var nearest: f32 = 1;
                    for (seen.tips.constSlice()) |tip| nearest = @min(nearest, tip.distance(c.wick()));
                    try std.testing.expect(nearest < 0.02);
                    try std.testing.expect(c.wick().distance(glow(holder)) < 0.75);
                }
                recipes.step(kind, field, true);
            }
        }
    }
}
