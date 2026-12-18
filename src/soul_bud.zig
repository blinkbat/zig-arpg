const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const world = @import("world.zig");
const map_files = @import("map_files.zig");
const wardrobe = @import("wardrobe.zig");

const V = rl.Vector3;
const v = V.init;
const gl = rl.gl;
pub const reach: f32 = 1.25;
pub const grow_time: f32 = 0.45;
const fade_time: f32 = 0.32;
pub const recovery_time: f32 = 0.53;
const glow = wardrobe.Part.bud_motes.color();
const stalk: u24 = 0x42694c;
const gem_center = v(0.09, 0.99, 0);

pub const Look = struct {
    crystal: wardrobe.ColorLook,
    stem: wardrobe.ColorLook,
    motes: rl.Color,

    pub fn of(looks: *const wardrobe.Looks) Look {
        return .{
            .crystal = .of(.bud_crystal, looks.bud_crystal),
            .stem = .of(.bud_stem, looks.bud_stem),
            .motes = wardrobe.ColorLook.of(.bud_motes, looks.bud_motes).apply(glow),
        };
    }
};

pub const Bud = struct {
    pos: V,
    souls: u16,
    map: ?world.Name = null,
    born: f32 = 0,

    pub fn isOn(b: Bud, map: ?world.Name) bool {
        const name = b.map orelse return map == null;
        return if (map) |other| map_files.sameName(name.constSlice(), other.constSlice()) else false;
    }

    pub fn growth(b: Bud, time: f32) f32 {
        return calc.ease(time - b.born, 0, grow_time);
    }
};

pub const Fade = struct {
    pos: V,
    removed: f32,
    growth: f32,
    recovered: bool,

    pub fn start(b: Bud, time: f32, recovered: bool) Fade {
        return .{ .pos = b.pos, .removed = time, .growth = b.growth(time), .recovered = recovered };
    }

    pub fn opacity(f: Fade, time: f32) f32 {
        return f.growth * (1 - calc.ease(time - f.removed, 0, fade_time));
    }
};

pub fn seat(area: *const arena.Arena, target: V) ?V {
    const surface = area.walkingPoint(target);
    if (area.fitsAt(surface, arena.actor_radius)) return surface;
    return area.playtestStartNear(surface);
}

const Model = struct {
    foot: V,
    scale: f32,
    opacity: f32,
    look: wardrobe.ColorLook,

    fn point(m: Model, p: V) V {
        return m.foot.add(p.scale(m.scale));
    }

    pub fn tri(m: Model, a: V, b: V, c: V, color: u24) void {
        const normal = paper.triNormal(a, b, c).normalize();
        const light = 0.76 + 0.24 * @abs(normal.dotProduct(v(-0.48, 0.79, 0.38)));
        const tint = m.look.apply(paper.tint(wardrobe.hexColor(color, 255), light)).fade(m.opacity);
        for ([_]V{ a, b, c }) |p| paper.colorVertex(m.point(p), tint);
    }

    pub fn quad(m: Model, a: V, b: V, c: V, d: V, color: u24) void {
        m.tri(a, b, c, color);
        m.tri(a, c, d, color);
    }
};

fn drawPlant(m: Model) void {
    const stem = [_]V{
        v(-0.27, 0.015, 0.20), v(-0.33, 0.07, 0.02), v(-0.17, 0.13, -0.14),
        v(0.08, 0.14, -0.14),  v(0.24, 0.19, 0.03),  v(0.15, 0.27, 0.16),
        v(-0.05, 0.34, 0.12),  v(-0.21, 0.51, 0),    v(-0.14, 0.73, -0.025),
    };
    var rings: [stem.len][5]V = undefined;
    for (&rings, stem, 0..) |*ring, node, i| {
        const before = stem[i -| 1];
        const after = stem[@min(i + 1, stem.len - 1)];
        const frame = paper.basis(after.subtract(before).normalize(), v(0, 0, 1), null);
        const radius = 0.065 - 0.003 * @as(f32, @floatFromInt(i));
        ring.* = paper.section(5, node, frame.x, frame.y, radius, radius);
    }
    for (rings[0 .. rings.len - 1], rings[1..]) |*a, *b| paper.join(m, a, b, stalk);
    paper.fan(m, stem[0], &rings[0], stalk);
    paper.fan(m, stem[stem.len - 1], &rings[rings.len - 1], stalk);
    const leaves = [_]struct { from: V, to: V, width: f32 }{
        .{ .from = stem[1], .to = v(-0.68, 0.16, -0.01), .width = 0.095 },
        .{ .from = stem[4], .to = v(0.48, 0.51, 0.09), .width = 0.085 },
        .{ .from = stem[6], .to = v(0.10, 0.46, 0.40), .width = 0.095 },
        .{ .from = stem[8], .to = v(-0.62, 0.94, 0.10), .width = 0.15 },
        .{ .from = stem[8], .to = v(-0.32, 1.02, -0.34), .width = 0.13 },
        .{ .from = stem[8], .to = v(0.30, 0.70, 0.30), .width = 0.14 },
    };
    for (leaves) |leaf| {
        const side = calc.leftXZ(calc.dirXZ(leaf.from, leaf.to)).scale(leaf.width);
        const middle = leaf.from.lerp(leaf.to, 0.53);
        const ridge = middle.add(v(0, 0.048, 0));
        m.quad(leaf.from, middle.add(side), leaf.to, ridge, wardrobe.Part.bud_stem.pigment());
        m.quad(leaf.from, ridge, leaf.to, middle.subtract(side), 0x497952);
    }
}

fn drawGem(m: Model) void {
    const foot = v(-0.14, 0.71, -0.025);
    const tip = v(0.29, 1.28, -0.09);
    const along = tip.subtract(foot).normalize();
    const side = v(along.y, -along.x, 0).normalize();
    const across = along.crossProduct(side);
    const lower = paper.section(5, foot.lerp(tip, 0.25), side, across, 0.128, 0.104);
    const upper = paper.section(5, foot.lerp(tip, 0.80), side, across, 0.147, 0.117);
    const sides = [_]u24{ 0xafe6ff, 0x4289d8, 0x244985, wardrobe.Part.bud_crystal.pigment(), 0xd5f5ff };
    for (sides, 0..) |color, i| {
        const j = (i + 1) % sides.len;
        m.tri(foot, lower[j], lower[i], color);
        m.quad(lower[i], lower[j], upper[j], upper[i], color);
        m.tri(upper[i], upper[j], tip, paper.tintHex(color, 1.2));
    }
}

fn modelScale(growth: f32) f32 {
    return 0.45 + 0.55 * growth;
}

pub fn drawModel(pos: V, growth: f32, opacity: f32, look: Look) void {
    var model = Model{ .foot = pos, .scale = modelScale(growth), .opacity = opacity, .look = look.stem };
    gl.rlBegin(gl.rl_triangles);
    defer gl.rlEnd();
    drawPlant(model);
    model.look = look.crystal;
    drawGem(model);
}

const motes = paper.Motes{
    .count = 8,
    .base_radius = 0.23,
    .spread = 0.19,
    .rise = 0.85,
    .drop = 0.11,
    .curl = 1.6,
    .width = 0.014,
    .shrink = 0.48,
    .tip = 0.002,
    .fade_in = 0.20,
    .color = glow,
};

pub fn drawMotes(pos: V, time: f32, opacity: f32, color: rl.Color) void {
    var shown = motes;
    shown.color = color;
    shown.draw(pos.add(gem_center), pos.y + 0.63, time * 0.65, 0, opacity * 0.82);
}

pub fn drawRecovery(fade: Fade, time: f32, hero: V, opacity: f32, color: rl.Color) void {
    const age = (time - fade.removed) / recovery_time;
    if (!fade.recovered or age <= 0 or age >= 1 or opacity <= 0) return;
    const start = fade.pos.add(gem_center.scale(modelScale(fade.growth)));
    const end = hero.add(v(0, 1.03, 0));
    for (0..9) |i| {
        const index: f32 = @floatFromInt(i);
        const progress = (age - 0.025 * index) / 0.79;
        const life = calc.window(progress, 0, 0.18, 0.75, 1);
        if (life <= 0) continue;
        const t = calc.ease(progress, 0, 1);
        const curl = index * calc.golden_angle + t * 3.1;
        const spread = (0.11 + 0.29 * calc.arch(t)) * (1 - t);
        const thread = v(@cos(curl) * spread, 0.55 * calc.arch(t) + @sin(curl) * spread, @sin(curl) * spread);
        paper.glowShells(start.lerp(end, t).add(thread), &.{ 0.032, 0.075 }, &.{ 0.96, 0.21 }, 1, color, opacity * life);
    }
}

test "a soul bud fades in and its last visible size fades out" {
    const bud = Bud{ .pos = v(1, 0, 2), .souls = 40, .born = 2 };
    const between = bud.born + grow_time / 2;
    const fade = Fade.start(bud, between, true);
    try std.testing.expectEqual(@as(f32, 0), bud.growth(bud.born));
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), bud.growth(between), 0.0001);
    try std.testing.expectEqual(@as(f32, 1), bud.growth(bud.born + 1));
    try std.testing.expectEqual(bud.growth(between), fade.opacity(between));
    try std.testing.expectApproxEqAbs(fade.growth / 2, fade.opacity(between + fade_time / 2), 0.0001);
    try std.testing.expectEqual(@as(f32, 0), fade.opacity(between + 1));
}
