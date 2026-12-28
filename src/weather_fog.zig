const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const render_target = @import("render_target.zig");
const vision = @import("vision.zig");

const V = rl.Vector3;
const v = V.init;
const gl = rl.gl;
const spacing: f32 = 4.4;
const reach: f32 = 13.5;
const max_width: f32 = 3.75;
const min_alpha = calc.fromByte(1);
const drift = v(0.087, 0, -0.034);
const longest_period: f32 = 62;
const murk_density: f32 = 0.52;
const murk_tint = v(1.04, 1.14, 0.74);
const seed_offset = rl.Vector2.init(0.7, 1.5);
const bank_margin: f32 = 1.24;
const max_offset = @max(seed_offset.x + @abs(drift.x) * longest_period / 2, seed_offset.y + @abs(drift.z) * longest_period / 2);
const draw_reach = reach + max_width * bank_margin;
const tile_reach: i32 = @intFromFloat(@ceil((draw_reach + max_offset) / spacing));
const rim = directions: {
    var points: [10]rl.Vector2 = undefined;
    for (&points, 0..) |*p, i| {
        const a = std.math.tau * @as(f32, @floatFromInt(i)) / points.len;
        p.* = .init(@cos(a), @sin(a));
    }
    break :directions points;
};

const Bank = struct {
    center: V,
    width: f32,
    depth: f32,
    turn: f32,
    opacity: f32,
    tilt: f32 = 0.14,

    fn envelope(age: f32) f32 {
        return calc.window(age, 0, 0.24, 0.75, 1);
    }

    fn aboveSurface(bank: Bank, base: f32) Bank {
        var placed = bank;
        placed.tilt = -@min(0.22 * bank.depth, bank.center.y * 0.65);
        placed.center.y += base + 0.06;
        return placed;
    }

    fn sample(col: i32, row: i32, time: f32, rising: bool) Bank {
        const sx: u32 = @bitCast(col);
        const sz: u32 = @bitCast(row);
        var seeded = std.Random.DefaultPrng.init((@as(u64, sx) << 32 | sz) ^ 0x47f3_2ecb_a891_d617);
        const random = seeded.random();
        const period = if (rising) calc.between(random, 6, 12) else calc.between(random, 43, longest_period);
        const age = @mod(time / period + random.float(f32), 1);
        const slide = (age - 0.5) * period;
        const x = spacing * @as(f32, @floatFromInt(col)) + calc.between(random, -seed_offset.x, seed_offset.x);
        const z = spacing * @as(f32, @floatFromInt(row)) + calc.between(random, -seed_offset.y, seed_offset.y);
        if (rising) {
            const lift = age * calc.between(random, 1.6, 2.8);
            return .{
                .center = paper.along(v(x + 0.32 * @sin(age * std.math.tau), 0.08 + lift, z), drift, slide),
                .width = calc.between(random, 1.25, 2.05) + age * 0.95,
                .depth = calc.between(random, 0.74, 1.32) + age * 0.56,
                .turn = calc.between(random, -1.2, 1.2) + age * 0.7,
                .opacity = envelope(age) * calc.between(random, 0.68, 1),
            };
        }
        const rise = calc.between(random, 0.27, 0.53) + 0.05 * @sin(age * std.math.tau);
        return .{
            .center = paper.along(v(x, rise, z), drift, slide),
            .width = calc.between(random, 2.45, max_width),
            .depth = calc.between(random, 0.94, 1.8),
            .turn = calc.between(random, -0.45, 0.23),
            .opacity = envelope(age) * calc.between(random, 0.55, 1),
        };
    }

    fn billow(source: Bank, time: f32, side: f32, level: f32) Bank {
        const phase = source.turn * 2.7 + time * 0.46 + side * 1.85;
        const curl = phase - 4.8 * level;
        const crest = 1 - (2 * level - 1) * (2 * level - 1);
        const spread = 0.32 + 0.44 * level;
        const along = side * source.width * 0.32 + spread * @cos(curl);
        const across = spread * @sin(curl);
        const axis = v(@cos(source.turn), 0, @sin(source.turn));
        const lift = source.center.y * (0.17 + level * 0.83) + level * (0.92 + 0.44 * @sin(phase));
        const swell = (0.29 + 0.32 * crest) * (1 + 0.17 * @sin(phase + level * 8));
        return .{
            .center = v(source.center.x + along * axis.x - across * axis.z, lift, source.center.z + along * axis.z + across * axis.x),
            .width = source.width * swell,
            .depth = source.depth * swell,
            .turn = source.turn + 0.54 * @sin(curl),
            .opacity = source.opacity * (0.32 + 0.49 * crest),
        };
    }
};

const View = struct {
    hero: V,
    rising: bool = false,
    strength: f32,
    color: rl.Color,
    sight: *const vision.Vision,
    fade: ?*const vision.TerrainFade,
    ground: *const arena.terrain.Ground,

    fn alpha(view: View, point: V) u8 {
        const d2 = calc.distSquaredXZ(view.hero, point);
        const near = if (view.rising) calc.ease(d2, 1.1 * 1.1, 2.8 * 2.8) else calc.ease(d2, 0.5 * 0.5, 2 * 2);
        const shape = near * (1 - calc.ease(d2, 10 * 10, reach * reach));
        if (shape == 0) return 0;
        const contained = view.ground.floor().edgeFade(point.x, point.z);
        if (contained == 0) return 0;
        return calc.toByte(view.strength * shape * contained * view.sight.groundRenderOpacity(point, view.fade));
    }
};

fn surfaceY(ground: *const arena.terrain.Ground, at: V) f32 {
    const span: f32 = 0.75;
    const x0 = @floor(at.x / span) * span;
    const z0 = @floor(at.z / span) * span;
    const u = (at.x - x0) / span;
    const w = (at.z - z0) / span;
    const near = std.math.lerp(ground.surfaceY(x0, z0), ground.surfaceY(x0 + span, z0), u);
    const far = std.math.lerp(ground.surfaceY(x0, z0 + span), ground.surfaceY(x0 + span, z0 + span), u);
    return std.math.lerp(near, far, w);
}

fn drawBank(bank: Bank, view: View) void {
    const across = v(@cos(bank.turn), 0, @sin(bank.turn));
    const width = across.scale(bank.width);
    const depth = v(-across.z * bank.depth, bank.tilt, across.x * bank.depth);
    var center_color = view.color;
    center_color.a = view.alpha(bank.center);
    var edges: [rim.len]paper.FeatherEdge = undefined;
    var shown = center_color.a > 0;
    for (&edges, rim) |*e, d| {
        const reach_at = 1 + 0.12 * d.x - 0.11 * d.x * d.y;
        const edge = width.scale(d.x).add(depth.scale(d.y)).scale(reach_at);
        const inner = bank.center.add(edge.scale(0.47 + 0.11 * d.y));
        var color = view.color;
        color.a = @intFromFloat(@as(f32, @floatFromInt(view.alpha(inner))) * (0.68 + 0.16 * d.y));
        e.* = .{ .inner = inner, .outer = bank.center.add(edge), .color = color };
        shown = shown or color.a > 0;
    }
    if (!shown) return;
    for (edges, 0..) |a, i| {
        paper.featheredSector(bank.center, center_color, view.color, a, edges[(i + 1) % edges.len]);
    }
}

const mist_levels = 7;

fn drawMist(source: Bank, base: f32, time: f32, view: View) void {
    var layer = view;
    var pool = source;
    pool.center.y *= 0.15;
    pool.width *= 1.12;
    layer.strength = view.strength * source.opacity * 0.86;
    drawBank(pool.aboveSurface(base), layer);

    const crest = rl.colorLerp(view.color, .init(204, 231, 166, 255), 0.64);
    for (0..mist_levels) |i| {
        const level = @as(f32, @floatFromInt(i)) / (mist_levels - 1);
        layer.color = rl.colorLerp(view.color, crest, level);
        for ([_]f32{ -1, 1 }) |side| {
            const slice = source.billow(time, side, level);
            layer.strength = view.strength * slice.opacity;
            if (layer.strength < min_alpha) continue;
            drawBank(slice.aboveSurface(base), layer);
        }
    }
}

fn drawField(camera: rl.Camera3D, time: f32, view: View) void {
    const center_x: i32 = @intFromFloat(@round(view.hero.x / spacing));
    const center_z: i32 = @intFromFloat(@round(view.hero.z / spacing));
    const screen = @import("scene_view.zig").View.of(camera.projection == .orthographic, render_target.activeViewProjection());
    const span = 2 * tile_reach + 1;
    gl.rlBegin(gl.rl_triangles);
    defer gl.rlEnd();
    for (0..span) |j| for (0..span) |i| {
        const col = center_x + @as(i32, @intCast(i)) - tile_reach;
        const row = center_z + @as(i32, @intCast(j)) - tile_reach;
        var bank = Bank.sample(col, row, time, view.rising);
        if (bank.opacity * view.strength < min_alpha) continue;
        if (calc.distSquaredXZ(view.hero, bank.center) >= draw_reach * draw_reach) continue;
        const radius = if (view.rising) max_width * bank_margin else bank.width * bank_margin;
        if (@abs(bank.center.x) > view.ground.hx + radius or @abs(bank.center.z) > view.ground.hz + radius) continue;
        const base = surfaceY(view.ground, bank.center);
        if (view.rising) {
            if (screen.seesRaised(v(bank.center.x, base + bank.center.y * 0.6, bank.center.z), radius)) drawMist(bank, base, time, view);
            continue;
        }
        bank.center.y += base;
        if (!screen.seesRaised(bank.center, radius)) continue;
        var layer = view;
        layer.strength *= bank.opacity;
        drawBank(bank, layer);
    };
}

pub fn draw(pos: V, camera: rl.Camera3D, time: f32, strength: f32, murk: f32, rising: f32, tint: V, sight: *const vision.Vision, fade: ?*const vision.TerrainFade, area: *arena.Arena) void {
    const opacity = std.math.lerp(0.22, murk_density, murk) * std.math.clamp(strength, 0, 1);
    if (opacity < min_alpha and rising < min_alpha) return;
    const pale = rl.math.vector3Lerp(tint, v(0.52, 0.59, 0.68), 0.44);
    const color = calc.opaqueColor(rl.math.vector3Lerp(pale, v(pale.x * murk_tint.x, pale.y * murk_tint.y, pale.z * murk_tint.z), murk));
    var view = View{ .hero = pos, .strength = opacity, .color = color, .sight = sight, .fade = fade, .ground = area.groundMap() };
    if (opacity >= min_alpha) paper.translucentColor(drawField, .{ camera, time, view });
    if (rising >= min_alpha) {
        view.rising = true;
        view.strength = rising;
        view.color = calc.opaqueColor(v(pale.x * 0.83, pale.y * 1.18, pale.z * 0.85));
        paper.translucentColor(drawField, .{ camera, time, view });
    }
}

test "rising mist keeps the entire feathered rim above its source surface" {
    var bank = Bank.sample(-2, 3, 20, true);
    for ([_]f32{ 0.01, 0.2, 1.6 }) |height| {
        bank.center.y = height;
        for ([_]f32{ -4, 0, 5 }) |base| {
            const layer = bank.aboveSurface(base);
            try std.testing.expect(layer.center.y - @abs(layer.tilt) * bank_margin > base);
        }
    }
}

test "rising mist curls through distinct heights with a soft crown and a denser middle" {
    const source = Bank.sample(-2, 3, 20, true);
    for ([_]f32{ -1, 1 }) |side| {
        const foot = source.billow(20, side, 0);
        const core = source.billow(20, side, 0.5);
        const crest = source.billow(20, side, 1);
        try std.testing.expect(foot.center.y > 0 and core.center.y > foot.center.y and crest.center.y > core.center.y);
        try std.testing.expect(core.opacity > foot.opacity and core.opacity > crest.opacity);
        try std.testing.expect(core.width > foot.width and core.depth > crest.depth);
        try std.testing.expect(calc.distSquaredXZ(core.center, source.billow(21, side, 0.5).center) > 0.01);
    }
}

test "rising mist lifts from the surface, spreads and fades before repeating" {
    var last = Bank.sample(-2, 3, 0, true);
    var saw_reset = false;
    var rose = false;
    for (1..141) |i| {
        const next = Bank.sample(-2, 3, @as(f32, @floatFromInt(i)) * 0.1, true);
        if (next.center.y < last.center.y) {
            try std.testing.expect(last.opacity < 0.02 and next.opacity < 0.02);
            saw_reset = true;
        } else if (next.opacity > 0.4) {
            try std.testing.expect(next.center.y > last.center.y and next.width > last.width);
            rose = true;
        }
        last = next;
    }
    try std.testing.expect(saw_reset and rose);
}

test "ground fog banks drift slowly from world tiles and fade through each cycle" {
    const bank = Bank.sample(-2, 3, 20, false);
    try std.testing.expectEqual(bank, Bank.sample(-2, 3, 20, false));
    try std.testing.expect(bank.center.x != Bank.sample(-1, 3, 20, false).center.x);
    const later = Bank.sample(-2, 3, 21, false);
    try std.testing.expectApproxEqAbs(drift.x, later.center.x - bank.center.x, 1e-5);
    try std.testing.expectApproxEqAbs(drift.z, later.center.z - bank.center.z, 1e-5);
    try std.testing.expect(@abs(later.center.y - bank.center.y) < 0.02);
    try std.testing.expectEqual(@as(f32, 0), Bank.envelope(0));
    try std.testing.expectEqual(@as(f32, 0), Bank.envelope(1));
    try std.testing.expectEqual(@as(f32, 1), Bank.envelope(0.5));
    for ([_]f32{ 0.12, 0.875 }) |age| try std.testing.expectApproxEqAbs(@as(f32, 0.5), Bank.envelope(age), 1e-6);
}

test "ground fog height blends across the surface below a drifting bank" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = @import("world.zig").World{};
    defer map.deinit();
    arena.terrain.paint(&map, 0, 3, -2, 2, 1);
    try area.load(&map);
    const ground = area.groundMap();
    const low = ground.surfaceY(-0.75, 0);
    const high = ground.surfaceY(0, 0);
    try std.testing.expect(high > low);
    try std.testing.expectEqual(low, surfaceY(ground, v(-0.75, 0, 0)));
    try std.testing.expectApproxEqAbs((low + high) / 2, surfaceY(ground, v(-0.375, 0, 0)), 1e-6);
    const left = surfaceY(ground, v(-0.001, 0, 0));
    const right = surfaceY(ground, v(0.001, 0, 0));
    try std.testing.expectApproxEqAbs(left, right, 0.01);
}

test "ground fog takes the terrain sight fade and leaves clear space around the hero" {
    const area = try arena.testArena();
    defer area.destroy();
    const sight = vision.Vision{ .bounds = .forGround(area.groundMap()) };
    var fade = vision.TerrainFade{};
    defer fade.deinit();
    _ = fade.update(&sight, 0, 0);
    const view = View{ .hero = v(0, 0, 0), .strength = 0.2, .color = .white, .sight = &sight, .fade = &fade, .ground = area.groundMap() };
    const sample = v(4, 0.4, 0);
    try std.testing.expectEqual(@as(u8, 0), view.alpha(sample));
    @memset(fade.pixels, .{ .r = 128, .g = 128, .b = 128, .a = 128 });
    const fading = view.alpha(sample);
    try std.testing.expect(fading > 0);
    @memset(fade.pixels, .white);
    try std.testing.expect(view.alpha(sample) > fading);
    try std.testing.expectEqual(@as(u8, 0), view.alpha(view.hero));
    try std.testing.expectEqual(@as(u8, 0), view.alpha(v(reach + 1, 0, 0)));
}
