const std = @import("std");
const V = @import("raylib").Vector3;
const v = V.init;
const paper = @import("paper.zig");
const model = @import("creature_figure.zig");
const calc = @import("calc.zig");
const camp = @import("camp.zig");
const wolf = @import("wolf.zig");
const Recipe = @import("generation.zig").Wagon;
const Part = @import("wardrobe.zig").Part;
const Figure = model.Figure;
const lerp = std.math.lerp;
const tau = std.math.tau;
const sides = [_]f32{ -1, 1 };

const wheel_radius: f32 = 0.56;
const tire: f32 = 0.055;
pub const wheel_x: f32 = 0.68;
pub const axle_z: f32 = -0.05;
const floor_y: f32 = 0.74;
const bed_x: f32 = 0.5;
const bed_z: f32 = 0.82;
pub const hitch: f32 = 2.24;
pub const lantern_hook = v(0.52, 1.62, 1.08);

pub const Pose = struct {
    pos: V,
    face: V,
    travel: f32 = 0,
    recipe: Recipe = .{},
    seed: usize = 5,

    pub fn of(recipe: Recipe, seed: usize) Pose {
        return .{ .pos = calc.zero, .face = v(0, 0, 1), .recipe = recipe, .seed = seed };
    }

    pub fn behind(w: wolf.Pose) Pose {
        return .{ .pos = w.pos.subtract(w.face.scale(hitch)), .face = w.face, .travel = w.travel };
    }

    pub fn bounds(p: Pose) paper.Bounds {
        return .{ .center = p.pos.add(p.face.scale(0.7)).add(v(0, 1, 0)), .radius = 2.7 };
    }

    pub fn dress(p: Pose, mesh: *paper.Mesh) void {
        const q = Figure{ .map = .{ .frame = model.frameOf(p.pos, p.face), .seed = p.seed }, .mesh = mesh.start(), .shadow_opacity = 1 };
        const cut = Cut.of(p.recipe);
        for (sides) |s| wheel(camp.turned(q, v(s * wheel_x, wheel_radius, axle_z), 0, -p.travel / wheel_radius, 0), .{ .wood = .wagon_wheels, .iron = .wagon_iron, .hub = .wagon_brass }, s, 6 + 2 * @as(usize, @intFromEnum(p.recipe.spokes)), 0);
        bed(q, cut);
        canopy(q, cut, p.recipe);
        shafts(q, p.recipe.shafts == .raised);
        wares(q, cut, p.recipe);
        rig(q, cut);
    }
};

const Cut = struct {
    wall: f32,
    crown: f32,

    fn of(r: Recipe) Cut {
        return .{
            .wall = switch (r.sides) {
                .low => 0.25,
                .medium => 0.34,
                .high => 0.43,
            },
            .crown = switch (r.canopy) {
                .low => 1.88,
                .medium => 2.02,
                .tall => 2.16,
            },
        };
    }

    fn flare(c: Cut, y: f32) f32 {
        return bed_x + 0.1 * (y - floor_y) / c.wall;
    }
};

pub const WheelParts = struct { wood: Part, iron: Part, hub: Part };

pub fn wheel(w: Figure, parts: WheelParts, s: f32, spokes: usize, lost: usize) void {
    const wood = camp.ink(w, parts.wood);
    const iron = camp.ink(w, parts.iron);
    const count = 10;
    const rim = struct {
        fn at(x: f32, radius: f32) [count]V {
            return paper.section(count, v(x, 0, 0), v(0, 0, 1), v(0, 1, 0), radius, radius);
        }
    }.at;
    const outer = [2][count]V{ rim(-0.04, wheel_radius), rim(0.04, wheel_radius) };
    const inner = [2][count]V{ rim(-0.04, wheel_radius - 2 * tire), rim(0.04, wheel_radius - 2 * tire) };
    iron.join(&outer[0], &outer[1], 1);
    wood.join(&inner[0], &inner[1], 0.74);
    for (0..2) |k| wood.join(&outer[k], &inner[k], 1);
    for (lost..spokes) |i| {
        const a = tau * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(spokes));
        const out = v(0, @sin(a), @cos(a));
        wood.tube(3, out.scale(0.07), out.scale(wheel_radius - 1.8 * tire), 0.036, 0.028, w.map.worn(i, 0.2));
    }
    wood.rod(5, v(-0.07, 0, 0), v(0.07, 0, 0), 0.105, 0.105, 0.76);
    camp.ink(w, parts.hub).spike(5, v(s * 0.07, 0, 0), v(s * 0.14, 0, 0), 0.06, 1);
}

fn bed(p: Figure, c: Cut) void {
    const wood = camp.ink(p, .wagon_timber);
    const paint = camp.ink(p, .wagon_paint);
    camp.box(wood, v(0, floor_y - 0.03, 0), v(bed_x, 0.035, bed_z), 1, 1);
    wood.tube(4, v(-wheel_x, wheel_radius, axle_z), v(wheel_x, wheel_radius, axle_z), 0.04, 0.04, 0.74);
    const boards = 3;
    const top = floor_y + c.wall;
    for (sides, 0..) |s, side| {
        for (0..boards) |i| {
            const y0 = floor_y + c.wall * @as(f32, @floatFromInt(i)) / boards;
            const y1 = y0 + c.wall / boards - 0.012;
            const shade: f32 = if (i == 1) 0.86 else 1;
            const outline = [_]V{ v(s * c.flare(y0), y0, -bed_z), v(s * c.flare(y0), y0, bed_z), v(s * c.flare(y1), y1, bed_z), v(s * c.flare(y1), y1, -bed_z) };
            paint.quad(outline[0], outline[1], outline[2], outline[3], shade * p.map.worn(20 * side + i, 0.18));
        }
        const thick = v(s * 0.035, 0, 0);
        wood.quad(v(s * bed_x, floor_y, -bed_z).subtract(thick), v(s * bed_x, floor_y, bed_z).subtract(thick), v(s * c.flare(top), top, bed_z).subtract(thick), v(s * c.flare(top), top, -bed_z).subtract(thick), 0.74);
        camp.box(wood, v(s * (c.flare(top) - 0.01), top + 0.015, 0), v(0.04, 0.022, bed_z + 0.03), 1.12, 30);
        for ([_]f32{ -bed_z + 0.04, bed_z - 0.04 }) |z| {
            wood.tube(4, v(s * (bed_x + 0.012), floor_y - 0.06, z), v(s * (c.flare(top) + 0.02), top, z), 0.03, 0.03, 0.8);
        }
    }
    for (sides) |end| {
        const y = floor_y + c.wall * @as(f32, if (end > 0) 0.62 else 0.8);
        const z = end * bed_z;
        const in = v(0, 0, end * 0.035);
        const board = [_]V{ v(-bed_x, floor_y, z), v(bed_x, floor_y, z), v(c.flare(y), y, z), v(-c.flare(y), y, z) };
        paint.quad(board[0], board[1], board[2], board[3], 1);
        wood.quad(board[0].subtract(in), board[1].subtract(in), board[2].subtract(in), board[3].subtract(in), 0.74);
        wood.quad(board[3], board[2], board[2].subtract(in), board[3].subtract(in), 1.12);
    }
    camp.box(wood, v(0, seat_y, bed_z - 0.13), v(bed_x + 0.02, 0.025, 0.13), 1.18, 40);
}

const seat_y = floor_y + 0.24;
const hoops = [_]f32{ -0.9, -0.19, 0.52 };
const arc_points = 7;

fn canopyArc(c: Cut, z: f32, sag: f32, grow: f32) [arc_points]V {
    const base = floor_y + c.wall - 0.02;
    const half = c.flare(base) + 0.05 + grow;
    var arc: [arc_points]V = undefined;
    for (&arc, 0..) |*at, i| {
        const a = std.math.pi * @as(f32, @floatFromInt(i)) / (arc_points - 1);
        const bulge = std.math.pow(f32, @max(0, @sin(a)), 0.78);
        at.* = v(half * @cos(a) * (1 + 0.13 * @sin(a)) * (1 - 0.4 * sag), base + (c.crown - base + grow) * bulge * (1 - sag), z);
    }
    return arc;
}

fn canopy(p: Figure, c: Cut, r: Recipe) void {
    const cloth = camp.ink(p, .wagon_canvas);
    const wood = camp.ink(p, .wagon_timber);
    const mend = camp.ink(p, .wagon_cloth);
    const slack: f32 = switch (r.canvas) {
        .taut => 0.012,
        .sagging => 0.075,
        .patched => 0.035,
    };
    var last = canopyArc(c, hoops[0], 0, 0);
    for (1..2 * hoops.len - 1) |k| {
        const between = k % 2 == 1;
        const z = if (between) (hoops[k / 2] + hoops[k / 2 + 1]) / 2 else hoops[k / 2];
        const arc = canopyArc(c, z, if (between) slack else 0, 0);
        for (0..arc_points - 1) |i| {
            const hem = i == 0 or i == arc_points - 2;
            const shade = (if (hem) @as(f32, 0.74) else if (between) @as(f32, 1) else 0.93) * p.map.worn(60 + 9 * k + i, 0.12);
            const patched = r.canvas == .patched and ((k == 3 and i == 1) or (k == 2 and i == 4));
            (if (patched) mend else cloth).quad(last[i], last[i + 1], arc[i + 1], arc[i], if (patched) 1.15 else shade);
        }
        last = arc;
    }
    for ([_]f32{ hoops[0], hoops[hoops.len - 1] }) |z| {
        const arc = canopyArc(c, z, 0, 0.012);
        for (arc[0 .. arc_points - 1], arc[1..]) |a, b| wood.tube(3, a, b, 0.03, 0.03, 0.8);
    }
    const back = canopyArc(c, hoops[0], 0, -0.01);
    const eye = v(0, 1.5, hoops[0]);
    for (0..arc_points - 1) |i| {
        const a = eye.lerp(back[i], 0.42);
        const b = eye.lerp(back[i + 1], 0.42);
        cloth.quad(back[i], back[i + 1], b, a, if (i % 2 == 0) 0.88 else 0.98);
        cloth.tri(a, b, eye.add(v(0, -0.06, 0.12)), 0.34);
    }
    cloth.tri(back[0], eye.lerp(back[0], 0.42), back[arc_points - 1], 0.98);
    cloth.tri(eye.lerp(back[0], 0.42), eye.lerp(back[arc_points - 1], 0.42), back[arc_points - 1], 0.88);
}

fn shafts(p: Figure, raised: bool) void {
    const wood = camp.ink(p, .wagon_timber);
    const y: f32 = if (raised) wolf.shaft_y else 0.06;
    const heel_y = floor_y - 0.02;
    for (sides) |s| {
        const tip = v(s * wolf.shaft_x, y, hitch + wolf.shaft_tip_z);
        const heel = v(s * 0.4, heel_y, bed_z - 0.3);
        const knee = v(s * (wolf.shaft_x + 0.03), if (raised) y - 0.01 else lerp(heel_y, y, 0.36), bed_z + 0.5);
        wood.tube(3, heel, knee, 0.044, 0.04, 1);
        wood.tube(4, knee, tip, 0.04, 0.03, 1);
        camp.ink(p, .wagon_brass).spike(4, tip, tip.add(v(s * 0.045, 0.04, 0.08)), 0.038, 1);
    }
    if (raised) for (sides) |s| wood.tube(3, v(s * (wolf.shaft_x + 0.035), y - 0.02, bed_z + 0.34), v(s * (wolf.shaft_x + 0.08), 0.01, bed_z + 0.42), 0.028, 0.022, 0.86);
    const bar = v(0, if (raised) y - 0.02 else lerp(heel_y, y, 0.33), bed_z + 0.42);
    wood.tube(4, bar.subtract(v(0.42, 0, 0)), bar.add(v(0.42, 0, 0)), 0.03, 0.03, 0.76);
}

fn bottle(p: Figure, at: V, shade: f32) void {
    camp.spun(camp.turned(p, at, 0, 0, 0), 5, &.{ .{ .y = 0, .r = 0.05, .part = .wagon_goods }, .{ .y = 0.1, .r = 0.058, .part = .wagon_goods, .shade = shade }, .{ .y = 0.17, .r = 0.022, .part = .wagon_goods, .shade = shade } }, 0, 0);
}

fn pan(p: Figure, hook: V, radius: f32, swing: f32, part: Part) void {
    const q = camp.turned(p, hook, 0, 0, swing);
    camp.ink(q, .wagon_iron).tube(3, v(0, 0, 0), v(0, -0.2, 0), 0.014, 0.014, 1);
    const s = std.math.sign(hook.x);
    const rim = paper.section(6, v(s * 0.035, -0.2 - radius, 0), v(0, 0, 1), v(0, 1, 0), radius, radius);
    const base = paper.section(6, v(0, -0.2 - radius, 0), v(0, 0, 1), v(0, 1, 0), radius * 0.8, radius * 0.8);
    camp.ink(q, part).join(&rim, &base, 1);
    camp.ink(q, part).cap(&base, 0.85);
}

fn rug(p: Figure, at: V, shade: f32) void {
    const cloth = camp.ink(p, .wagon_cloth);
    cloth.rod(6, at.add(v(0, 0, -0.42)), at.add(v(0, 0, 0.42)), 0.092, 0.092, shade);
}

fn wares(p: Figure, c: Cut, r: Recipe) void {
    const full = r.load == .full;
    if (r.load == .empty) return;
    const wood = camp.ink(p, .wagon_timber);
    const rail = floor_y + c.wall + 0.02;
    for (sides) |s| for ([_]f32{ -0.42, -0.06, 0.32 }, [_]f32{ 0.11, 0.085, 0.13 }, 0..) |z, radius, i| {
        if (if (s < 0) i != 1 or !full else i == 1 or (i == 0 and !full)) continue;
        pan(p, v(s * (c.flare(rail) + 0.055), rail, z), radius, 0.05 * s * (p.map.noise(100 + i) - 0.3), if (i == 1) .wagon_iron else .wagon_brass);
    };
    const shelf = seat_y + 0.025;
    bottle(p, v(-0.36, shelf, bed_z - 0.13), 0.78);
    if (full) {
        bottle(p, v(-0.23, shelf, bed_z - 0.16), 0.6);
    }
    camp.sack(camp.turned(p, v(0.25, floor_y, bed_z - 0.42), 0.4, 0, 0), .{}, .wagon_cloth, .wagon_canvas, 1);
    const rack = -bed_z - 0.24;
    camp.box(wood, v(0, floor_y - 0.04, rack), v(bed_x, 0.03, 0.22), 1.18, 70);
    const chest = camp.turned(p, v(-0.2, floor_y - 0.01, rack), 0, 0, 0);
    camp.box(camp.ink(chest, .wagon_timber), v(0, 0.12, 0), v(0.22, 0.12, 0.16), 0.82, 80);
    camp.box(camp.ink(chest, .wagon_timber), v(0, 0.27, 0), v(0.23, 0.035, 0.17), 0.96, 86);
    for (sides) |s| camp.ink(chest, .wagon_brass).quad(v(0.13 * s - 0.026, 0, -0.176), v(0.13 * s + 0.026, 0, -0.176), v(0.13 * s + 0.026, 0.31, -0.176), v(0.13 * s - 0.026, 0.31, -0.176), 1);
    if (!full) return;
    const keg = camp.turned(p, v(0.27, floor_y - 0.01, rack), 0, 0, 0);
    camp.spun(keg, 7, &.{ .{ .y = 0, .r = 0.135, .part = .wagon_timber }, .{ .y = 0.16, .r = 0.17, .part = .wagon_timber }, .{ .y = 0.23, .r = 0.17, .part = .wagon_iron }, .{ .y = 0.39, .r = 0.135, .part = .wagon_timber } }, 7, 0.02);
    rug(p, v(0.14, c.crown + 0.07, -0.28), 1);
    rug(p, v(-0.07, c.crown + 0.09, -0.24), 0.8);
    for ([_]f32{ -0.5, -0.02 }) |z| {
        const strap = [_]V{ v(-0.31, c.crown - 0.1, z), v(-0.16, c.crown + 0.165, z), v(0.17, c.crown + 0.185, z), v(0.34, c.crown - 0.12, z) };
        for (strap[0 .. strap.len - 1], strap[1..]) |a, b| camp.ink(p, .wagon_canvas).tube(3, a, b, 0.016, 0.016, 0.8);
    }
}

fn rig(p: Figure, c: Cut) void {
    const wood = camp.ink(p, .wagon_timber);
    const post = v(c.flare(floor_y + c.wall) - 0.02, floor_y + c.wall, bed_z - 0.02);
    const head = v(lantern_hook.x + 0.01, lantern_hook.y + 0.02, bed_z + 0.02);
    wood.tube(4, post, head, 0.03, 0.026, 0.86);
    wood.rod(4, head.add(v(0, -0.01, -0.05)), lantern_hook.add(v(0, 0.025, 0.03)), 0.023, 0.018, 0.86);
    camp.lantern(p, lantern_hook, .wagon_brass, .{});
}

test "the wagon wheels roll without slipping and the shafts reach the wolf's loops" {
    var before = paper.Mesh{};
    defer before.deinit();
    var after = paper.Mesh{};
    defer after.deinit();
    const step = 0.004;
    const rolling = Pose{ .pos = calc.zero, .face = v(0, 0, 1) };
    rolling.dress(&before);
    (Pose{ .pos = v(0, 0, step), .face = rolling.face, .travel = step }).dress(&after);
    var touching: usize = 0;
    var lowest: f32 = 1;
    var nearest: f32 = 1;
    const loop = v(wolf.shaft_x, wolf.shaft_y, hitch + 0.125);
    for (before.vertices.items) |vertex| lowest = @min(lowest, vertex.p.y);
    for (before.vertices.items, after.vertices.items) |a, b| {
        if (a.p.y < lowest + 0.001 and @abs(a.p.z - axle_z) < wheel_radius) {
            touching += 1;
            try std.testing.expect(@abs(b.p.z - a.p.z) < 0.15 * step);
        }
        if (a.p.z > loop.z) nearest = @min(nearest, @abs(a.p.y - loop.y) + @abs(a.p.x - loop.x));
    }
    try std.testing.expect(touching > 0 and lowest > -0.001 and lowest < 0.02);
    try std.testing.expect(nearest < 0.06);
    for (before.vertices.items) |vertex| try std.testing.expect(rolling.bounds().contains(vertex.p));
}
