const std = @import("std");
const V = @import("raylib").Vector3;
const v = V.init;
const paper = @import("paper.zig");
const model = @import("creature_figure.zig");
const camp = @import("camp.zig");
const gen = @import("generation.zig");
const Part = @import("wardrobe.zig").Part;
const Figure = model.Figure;
const across = v(1, 0, 0);
const sides = [_]f32{ -1, 1 };

const Trim = struct { steel: Part, brass: Part, grip: Part, wood: Part };

// Weapons are built upright from their lowest end.
fn standing(p: Figure, foot: V, top: V) Figure {
    const axis = top.subtract(foot).normalize();
    const x = paper.orthogonal(across, axis);
    return model.framed(p, .{ .origin = foot, .x = x, .y = axis, .z = x.crossProduct(axis) });
}

fn diamond(y: f32, wide: f32, thick: f32) [4]V {
    return paper.ringFrom(4, v(0, y, 0), wide, thick, 0);
}

fn sword(p: Figure, t: Trim, length: f32) void {
    const steel = camp.ink(p, t.steel);
    const brass = camp.ink(p, t.brass);
    const base = diamond(0, 0.046, 0.016);
    const shoulder = diamond(0.84 * length, 0.036, 0.012);
    steel.join(&base, &shoulder, 1);
    steel.fan(v(0, length, 0), &shoulder, 1);
    brass.rod(4, v(-0.115, -0.012, 0), v(0.115, -0.012, 0), 0.024, 0.024, 1);
    camp.ink(p, t.grip).tube(4, v(0, -0.02, 0), v(0, -0.17, 0), 0.021, 0.019, 1);
    const pommel = diamond(-0.195, 0.034, 0.034);
    brass.fan(v(0, -0.16, 0), &pommel, 1);
    brass.fan(v(0, -0.23, 0), &pommel, 1);
}

fn axe(p: Figure, t: Trim) void {
    camp.ink(p, t.wood).rod(4, v(0, 0, 0), v(0, 1.2, 0), 0.023, 0.02, 1);
    const steel = camp.ink(p, t.steel);
    steel.tube(4, v(0, 0.97, 0), v(0, 1.15, 0), 0.042, 0.038, 0.8);
    const edge = [_]V{ v(0.22, 1.24, 0), v(0.26, 1.06, 0), v(0.185, 0.88, 0) };
    var high: [2]V = undefined;
    var low: [2]V = undefined;
    for (sides, &high, &low) |s, *a, *b| {
        a.* = v(0.02, 1.14, 0.026 * s);
        b.* = v(0.02, 0.99, 0.026 * s);
        var bevel: [edge.len]V = undefined;
        for (edge, &bevel) |at, *to| to.* = at.lerp(v(0.02, 1.065, 0), 0.36).add(v(0, 0, 0.036 * s));
        steel.tri(a.*, bevel[0], bevel[1], 0.8);
        steel.tri(a.*, bevel[1], b.*, 0.72);
        steel.tri(b.*, bevel[1], bevel[2], 0.8);
        for (0..edge.len - 1) |i| steel.quad(bevel[i], edge[i], edge[i + 1], bevel[i + 1], 1);
    }
    steel.tri(high[0], high[1], edge[0], 1);
    steel.tri(low[0], low[1], edge[2], 0.8);
}

fn spear(p: Figure, t: Trim) void {
    camp.ink(p, t.wood).rod(4, v(0, 0, 0), v(0, 1.4, 0), 0.021, 0.018, 1);
    camp.ink(p, t.brass).tube(4, v(0, 1.32, 0), v(0, 1.4, 0), 0.032, 0.028, 1);
    const widest = diamond(1.5, 0.056, 0.018);
    camp.ink(p, t.steel).fan(v(0, 1.72, 0), &widest, 1);
    camp.ink(p, t.steel).fan(v(0, 1.38, 0), &widest, 0.92);
}

fn shield(p: Figure, t: Trim, paint: Part, kite: bool) void {
    const n = 8;
    const reach: f32 = 0.27;
    var rim = paper.section(n, v(0, reach, 0), across, v(0, 1, 0), reach, reach);
    if (kite) for (&rim) |*at| {
        if (at.y > reach) continue;
        const down = (reach - at.y) / reach;
        at.* = v(at.x * (1 - 0.25 * down), at.y - 0.2 * down, 0);
    };
    const middle = v(0, reach, 0.05);
    var inset: [n]V = undefined;
    for (&inset, rim) |*to, from| to.* = from.lerp(middle, 0.16).add(v(0, 0, 0.025));
    camp.ink(p, t.steel).join(&rim, &inset, 1);
    for (0..n) |i| camp.ink(p, paint).tri(middle, inset[i], inset[(i + 1) % n], if (i / 2 % 2 == 0) 1 else 0.68);
    camp.ink(p, t.wood).cap(&rim, 0.8);
    const boss = paper.section(5, v(0, reach, 0.045), across, v(0, 1, 0), 0.075, 0.075);
    camp.ink(p, t.steel).fan(v(0, reach, 0.105), &boss, 1);
}

fn helmet(p: Figure, t: Trim) void {
    camp.spun(p, 7, &.{ .{ .y = 0, .r = 0.15, .part = t.brass }, .{ .y = 0.045, .r = 0.156, .part = t.brass }, .{ .y = 0.15, .r = 0.128, .part = t.steel }, .{ .y = 0.225, .r = 0.03, .part = t.steel } }, 40, 0);
    camp.ink(p, t.steel).quad(v(-0.022, 0.06, 0.16), v(0.022, 0.06, 0.16), v(0.016, -0.05, 0.168), v(-0.016, -0.05, 0.168), 1);
}

fn bottle(p: Figure, glass: Part, wax: Part, shade: f32) void {
    camp.spun(p, 5, &.{ .{ .y = 0, .r = 0.05, .part = glass }, .{ .y = 0.06, .r = 0.068, .part = glass, .shade = shade }, .{ .y = 0.13, .r = 0.024, .part = glass, .shade = 1.1 * shade }, .{ .y = 0.18, .r = 0.028, .part = wax } }, 60, 0);
}

pub fn weaponRack(p: Figure, r: gen.WeaponRack) void {
    const t = Trim{ .steel = .weapon_rack_steel, .brass = .weapon_rack_brass, .grip = .weapon_rack_grips, .wood = .weapon_rack_wood };
    const wood = camp.ink(p, t.wood);
    const half: f32 = 0.7;
    const rail: f32 = 1.02;
    for (sides, 0..) |s, i| {
        wood.rod(4, v(s * half, 0, 0), v(s * half, rail + 0.13, 0), 0.05, 0.042, p.map.worn(i, 0.2));
        camp.box(wood, v(s * half, 0.045, 0.06), v(0.045, 0.045, 0.27), 0.9, 10 + 6 * i);
        if (r.frame == .braced) wood.tube(3, v(s * half, 0.62, -0.01), v(s * (half - 0.34), rail, -0.01), 0.026, 0.026, 0.84);
    }
    camp.box(wood, v(0, rail, 0), v(half + 0.07, 0.035, 0.035), 1.1, 30);
    camp.box(wood, v(0, 0.12, 0.2), v(half, 0.03, 0.03), 0.95, 40);

    const Arm = enum { sword, axe, spear };
    const arms: [4]Arm = switch (r.weapons) {
        .mixed => .{ .sword, .axe, .sword, .spear },
        .swords => @splat(.sword),
        .polearms => .{ .spear, .axe, .spear, .axe },
    };
    for (arms, 0..) |arm, i| {
        if (r.stock == .light and i % 2 == 1) continue;
        const x = -0.48 + 0.31 * @as(f32, @floatFromInt(i));
        const tilt = 0.05 * (p.map.noise(50 + i) - 0.5);
        const foot = v(x + tilt, 0.02, 0.26);
        const head = v(x, rail, 0.06);
        switch (arm) {
            .sword => sword(standing(p, v(x, rail + 0.05, 0.075), v(x + tilt, 0.2, 0.09)), t, 0.72 + 0.12 * p.map.noise(60 + i)),
            .axe => axe(standing(p, foot, head), t),
            .spear => spear(standing(p, foot, head), t),
        }
    }
    if (r.shield != .bare) shield(standing(p, v(0.38, if (r.shield == .kite) 0.21 else 0.01, 0.42), v(0.42, 1, 0.12)), t, .weapon_rack_paint, r.shield == .kite);
}

pub fn goodsTable(p: Figure, r: gen.GoodsTable) void {
    const t = Trim{ .steel = .goods_table_steel, .brass = .goods_table_brass, .grip = .goods_table_paint, .wood = .goods_table_wood };
    const wood = camp.ink(p, t.wood);
    const half = v(0.72, 0.025, 0.33);
    const top: f32 = 0.74;
    camp.box(wood, v(0, top - half.y, 0), half, 1, 0);
    for (sides) |s| for (sides) |k| wood.tube(4, v(s * 0.6, 0, k * 0.3), v(s * 0.52, top - 0.03, -k * 0.2), 0.034, 0.03, 0.85);
    wood.tube(4, v(-0.56, 0.36, 0), v(0.56, 0.36, 0), 0.024, 0.024, 0.8);

    if (r.cloth != .bare) {
        const cloth = camp.ink(p, .goods_table_cloth);
        const drop: f32 = if (r.cloth == .long) 0.42 else 0.22;
        const y = top + 0.006;
        const z = half.z + 0.012;
        const n = 5;
        for (0..n) |i| {
            const x0 = -0.56 + 1.12 * @as(f32, @floatFromInt(i)) / n;
            const x1 = x0 + 1.12 / @as(f32, n);
            const shade = p.map.worn(20 + i, 0.24);
            cloth.quad(v(x0, y, -z), v(x1, y, -z), v(x1, y, z), v(x0, y, z), shade);
            const hang = y - drop * (0.9 + 0.2 * p.map.noise(30 + i));
            cloth.quad(v(x0, y, z), v(x1, y, z), v(x1, hang, z + 0.03), v(x0, hang, z + 0.012), 0.92 * shade);
            cloth.tri(v(x0, hang, z + 0.012), v(x1, hang, z + 0.03), v((x0 + x1) / 2, hang - 0.07, z + 0.02), 0.8 * shade);
        }
    }

    const Ware = enum { helmet, bottle, sword, bowl, box, shield };
    const Spot = struct { ware: Ware, x: f32, z: f32 = 0 };
    const wares: []const Spot = switch (r.wares) {
        .mixed => &.{ .{ .ware = .helmet, .x = -0.48, .z = -0.06 }, .{ .ware = .sword, .x = -0.24, .z = 0.2 }, .{ .ware = .bowl, .x = 0.1, .z = -0.1 }, .{ .ware = .bottle, .x = 0.36, .z = -0.15 }, .{ .ware = .bottle, .x = 0.55, .z = -0.04 }, .{ .ware = .box, .x = -0.16, .z = -0.16 } },
        .armor => &.{ .{ .ware = .helmet, .x = -0.48, .z = -0.06 }, .{ .ware = .sword, .x = -0.24, .z = 0.2 }, .{ .ware = .helmet, .x = 0.02, .z = -0.12 }, .{ .ware = .shield, .x = 0.42, .z = -0.12 } },
        .bottles => &.{ .{ .ware = .bottle, .x = -0.52, .z = 0.05 }, .{ .ware = .box, .x = -0.24, .z = -0.12 }, .{ .ware = .bottle, .x = 0, .z = 0.08 }, .{ .ware = .bowl, .x = 0.24, .z = -0.06 }, .{ .ware = .bottle, .x = 0.44, .z = 0.1 }, .{ .ware = .bottle, .x = 0.55, .z = -0.12 } },
    };
    for (wares, 0..) |spot, i| {
        if (r.stock == .light and i % 3 == 2) continue;
        const at = v(spot.x, top + 0.01, spot.z);
        const q = camp.turned(p, at, 0.7 * (p.map.noise(70 + i) - 0.5), 0, 0);
        switch (spot.ware) {
            .helmet => helmet(camp.turned(p, at.add(v(0, 0.045, 0)), 0.5 * (p.map.noise(70 + i) - 0.5), 0, 0), t),
            .bottle => bottle(q, .goods_table_glass, .goods_table_paint, if (i % 2 == 0) 0.8 else 1.1),
            .bowl => camp.spun(q, 7, &.{ .{ .y = 0, .r = 0.06, .part = t.brass }, .{ .y = 0.08, .r = 0.135, .part = t.brass }, .{ .y = 0.055, .r = 0.1, .part = t.brass, .shade = 1.25 } }, 80, 0.03),
            .box => {
                camp.box(camp.ink(q, t.wood), v(0, 0.055, 0), v(0.1, 0.055, 0.07), 1.15, 90);
                camp.box(camp.ink(q, t.brass), v(0, 0.065, 0.07), v(0.018, 0.024, 0.008), 1, 96);
            },
            .sword => sword(model.framed(p, .{ .origin = at.add(v(0, 0.018, 0)), .x = v(-0.06, 0, 1).normalize(), .y = v(1, 0, 0.06).normalize(), .z = v(0, 1, 0) }), t, 0.76),
            .shield => shield(standing(p, at, at.add(v(0, 1, -0.32))), t, .goods_table_paint, false),
        }
    }
}
