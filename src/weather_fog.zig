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

    fn envelope(age: f32) f32 {
        return calc.window(age, 0, 0.24, 0.75, 1);
    }

    fn at(col: i32, row: i32, time: f32) Bank {
        const sx: u32 = @bitCast(col);
        const sz: u32 = @bitCast(row);
        var seeded = std.Random.DefaultPrng.init((@as(u64, sx) << 32 | sz) ^ 0x47f3_2ecb_a891_d617);
        const random = seeded.random();
        const period = calc.between(random, 43, longest_period);
        const age = @mod(time / period + random.float(f32), 1);
        const slide = (age - 0.5) * period;
        const x = spacing * @as(f32, @floatFromInt(col)) + calc.between(random, -seed_offset.x, seed_offset.x);
        const z = spacing * @as(f32, @floatFromInt(row)) + calc.between(random, -seed_offset.y, seed_offset.y);
        const rise = calc.between(random, 0.27, 0.53) + 0.05 * @sin(age * std.math.tau);
        return .{
            .center = paper.along(v(x, rise, z), drift, slide),
            .width = calc.between(random, 2.45, max_width),
            .depth = calc.between(random, 0.94, 1.8),
            .turn = calc.between(random, -0.45, 0.23),
            .opacity = envelope(age) * calc.between(random, 0.55, 1),
        };
    }
};

const View = struct {
    hero: V,
    strength: f32,
    color: rl.Color,
    sight: *const vision.Vision,
    fade: ?*const vision.TerrainFade,
    ground: *const arena.terrain.Ground,

    fn alpha(view: View, point: V) u8 {
        const d2 = calc.distSquaredXZ(view.hero, point);
        const shape = calc.ease(d2, 0.5 * 0.5, 2 * 2) * (1 - calc.ease(d2, 10 * 10, reach * reach));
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
    const depth = v(-across.z * bank.depth, 0.14, across.x * bank.depth);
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

fn drawField(camera: rl.Camera3D, time: f32, view: View) void {
    const center_x: i32 = @intFromFloat(@round(view.hero.x / spacing));
    const center_z: i32 = @intFromFloat(@round(view.hero.z / spacing));
    const ortho = if (camera.projection == .orthographic) render_target.OrthoProjection.init(render_target.activeViewProjection()) else null;
    const span = 2 * tile_reach + 1;
    gl.rlBegin(gl.rl_triangles);
    defer gl.rlEnd();
    for (0..span) |j| for (0..span) |i| {
        const col = center_x + @as(i32, @intCast(i)) - tile_reach;
        const row = center_z + @as(i32, @intCast(j)) - tile_reach;
        var bank = Bank.at(col, row, time);
        if (bank.opacity * view.strength < min_alpha) continue;
        if (calc.distSquaredXZ(view.hero, bank.center) >= draw_reach * draw_reach) continue;
        const radius = bank.width * bank_margin;
        if (@abs(bank.center.x) > view.ground.hx + radius or @abs(bank.center.z) > view.ground.hz + radius) continue;
        bank.center.y += surfaceY(view.ground, bank.center);
        if (ortho) |projection| {
            const bounds = projection.sphere(bank.center, radius);
            if (!bounds.reaches(render_target.OrthoProjection.clip_low, render_target.OrthoProjection.clip_high)) continue;
        }
        var layer = view;
        layer.strength *= bank.opacity;
        drawBank(bank, layer);
    };
}

pub fn draw(pos: V, camera: rl.Camera3D, time: f32, strength: f32, tint: V, sight: *const vision.Vision, fade: ?*const vision.TerrainFade, area: *arena.Arena) void {
    const opacity = 0.22 * std.math.clamp(strength, 0, 1);
    if (opacity < min_alpha) return;
    const pale = rl.math.vector3Lerp(tint, v(0.52, 0.59, 0.68), 0.44);
    const color = rl.Color.init(calc.toByte(pale.x), calc.toByte(pale.y), calc.toByte(pale.z), 255);
    const view = View{ .hero = pos, .strength = opacity, .color = color, .sight = sight, .fade = fade, .ground = area.groundMap() };
    paper.translucentColor(drawField, .{ camera, time, view });
}

test "ground fog banks drift slowly from world tiles and fade through each cycle" {
    const bank = Bank.at(-2, 3, 20);
    try std.testing.expectEqual(bank, Bank.at(-2, 3, 20));
    try std.testing.expect(bank.center.x != Bank.at(-1, 3, 20).center.x);
    const later = Bank.at(-2, 3, 21);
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
