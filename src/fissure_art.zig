const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const game = @import("game.zig");
const model = @import("creature_figure.zig");
const paper = @import("paper.zig");
const vision = @import("vision.zig");
const wardrobe = @import("wardrobe.zig");
const fissure = @import("fissure.zig");

const V = rl.Vector3;
const v = V.init;
const lerp = std.math.lerp;
const number = calc.number;
const tone = paper.tintHex;
const Fissure = fissure.Fissure;

const depth: u24 = 0x351d2b;
const ember: u24 = 0x5b2f2c;
const earth = wardrobe.Part.cliff;
const lift: f32 = 0.022;

pub const Pose = struct {
    crack: Fissure,
    shown: f32,

    pub fn append(p: Pose, mesh: *paper.Mesh) void {
        const c = &p.crack;
        const points = c.points.constSlice();
        if (points.len < 2) return;
        const side = calc.rightXZ(c.dir);
        const fig = model.Figure{ .mesh = mesh, .map = .{ .frame = .{ .x = v(1, 0, 0), .y = v(0, 1, 0), .z = v(0, 0, 1) }, .seed = c.seed, .facet_contrast = 0.7 }, .shadow_opacity = p.shown };
        const lit = fig.painted(earth);
        const reach = Fissure.alongAt(points.len - 1);
        var low: [2]V = undefined;
        var middle: V = undefined;
        for (points, 0..) |at, i| {
            const along = Fissure.alongAt(i);
            const open = p.shown * c.open(along);
            const taper = calc.ease(along, -0.35, 0.5) * (1 - 0.9 * calc.ease(along, reach - 1.1, reach));
            const wander = 0.20 * (calc.scatter(c.seed + 7 * i) - 0.5) * 2 * calc.ramp(along, 0, 0.5);
            const wide = open * taper * lerp(0.16, 0.30, calc.scatter(c.seed + 11 * i + 3));
            const heart = at.add(side.scale(wander)).add(v(0, lift, 0));
            const rim = [2]V{ heart.subtract(side.scale(wide)), heart.add(side.scale(wide)) };
            if (i > 0) {
                fig.quad(low[0], middle, heart, rim[0], tone(depth, fig.map.worn(20 + i, 0.2)));
                fig.quad(middle, low[1], rim[1], heart, tone(ember, fig.map.worn(60 + i, 0.2)));
                for ([_]f32{ -1, 1 }, 0..) |s, k| slab(lit, c.seed + 31 * i + 17 * k, low[k], rim[k], side.scale(s), c.dir, open * lerp(0.45, 1, taper));
            }
            low = rim;
            middle = heart;
        }
    }

    // Broken ground tips up and away from the crack.
    fn slab(fig: model.Figure, seed: usize, near: V, far: V, out: V, dir: V, open: f32) void {
        if (open < 0.02) return;
        const roll = [_]f32{ calc.scatter(seed), calc.scatter(seed + 1), calc.scatter(seed + 2), calc.scatter(seed + 3) };
        const height = open * lerp(0.12, 0.40, roll[0]);
        const deep = lerp(0.20, 0.40, roll[1]);
        const slide = dir.scale(0.12 * (roll[2] - 0.5));
        const over = out.scale(0.07 * open);
        const a = near.subtract(over);
        const b = far.subtract(over);
        const crest = [2]V{ near.add(over).add(v(0, height * lerp(0.6, 1, roll[3]), 0)).add(slide), far.add(over).add(v(0, height, 0)).add(slide) };
        const foot = [2]V{ near.add(out.scale(deep)).subtract(v(0, 0.03, 0)), far.add(out.scale(deep * lerp(0.7, 1.1, roll[2]))).subtract(v(0, 0.03, 0)) };
        const shade = lerp(0.86, 1.10, roll[1]);
        const pigment = earth.pigment();
        both(fig, a, crest[0], crest[1], b, tone(pigment, 0.62 * shade));
        both(fig, crest[0], foot[0], foot[1], crest[1], tone(pigment, 1.08 * shade));
        both(fig, a, foot[0], crest[0], crest[0], tone(pigment, 0.80 * shade));
        both(fig, b, crest[1], foot[1], foot[1], tone(pigment, 0.88 * shade));
    }

    fn both(fig: model.Figure, a: V, b: V, c: V, d: V, color: u24) void {
        fig.tri(a, b, c, color);
        fig.tri(a, c, b, color);
        if (std.meta.eql(c, d)) return;
        fig.tri(a, c, d, color);
        fig.tri(a, d, c, color);
    }
};

pub const Poses = [fissure.capacity]?Pose;

pub fn posesOf(g: *const game.Game, fade: ?*const vision.TerrainFade, area: *arena.Arena) Poses {
    var out: Poses = @splat(null);
    for (g.fissures.constSlice(), out[0..g.fissures.len]) |crack, *pose| {
        const shown = @max(
            g.vision.renderOpacity(g.pos, crack.points.get(0), fade, area),
            g.vision.renderOpacity(g.pos, crack.front, fade, area),
        );
        if (shown > 0) pose.* = .{ .crack = crack, .shown = shown };
    }
    return out;
}
