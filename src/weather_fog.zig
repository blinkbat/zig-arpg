const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const effect_layer = @import("effect_layer.zig");
const paper = @import("paper.zig");
const render_target = @import("render_target.zig");
const vision = @import("vision.zig");

const Wisp = effect_layer.Wisp;
const V = rl.Vector3;
const v = V.init;
const gl = rl.gl;
const spacing: f32 = 4.4;
const reach: f32 = 13.5;
const max_width: f32 = 3.75;
const tuft_spread = [2]f32{ 1.5, 2.75 };
const wisps_per_tuft = 28;
const wisp_swell: f32 = 1.45;
const wisp_shades = [_]f32{ 0.84, 1, 1.16 };
const wisp_density = [2]f32{ 0.16, 0.9 };
const min_alpha = calc.fromByte(1);
const Flow = struct {
    drift: V,
    period: [2]f32,
    sway: f32 = 0,

    fn reach(flow: Flow) rl.Vector2 {
        const half = flow.period[1] / 2;
        return .init(seed_offset.x + @abs(flow.drift.x) * half + flow.sway, seed_offset.y + @abs(flow.drift.z) * half);
    }
};
const tuft_flow = Flow{ .drift = v(0.16, 0, -0.062), .period = .{ 52, 76 } };
const mist_flow = Flow{ .drift = v(0.087, 0, -0.034), .period = .{ 6, 12 }, .sway = 0.32 };
const tuft_churn: f32 = 0.45;
const fray: f32 = 0.8;
const ebb: f32 = 0.5;
const ebb_period = [2]f32{ 22, 38 };
const loosening: f32 = 0.28;
const air_density: f32 = 0.92;
const fullest_air: f32 = 0.55;
const murk_density: f32 = 0.6;
const thinning: f32 = 0.7;
const smoke_lift = [2]f32{ 1.28, 1.08 };
const murk_tint = v(1.04, 1.14, 0.74);
const seed_offset = rl.Vector2.init(0.7, 1.5);
const bank_margin: f32 = 1.24;
const max_offset = @max(tuft_flow.reach().x, tuft_flow.reach().y, mist_flow.reach().x, mist_flow.reach().y);
const tuft_reach = tuft_spread[1] * (1 + loosening) * (Wisp.farthest + Wisp.widest * wisp_swell);
const draw_reach = reach + @max(max_width * bank_margin, tuft_reach);
const tile_reach: i32 = @intFromFloat(@ceil((draw_reach + max_offset) / spacing));
const rim = directions: {
    var points: [10]rl.Vector2 = undefined;
    for (&points, 0..) |*p, i| {
        const a = std.math.tau * @as(f32, @floatFromInt(i)) / points.len;
        p.* = .init(@cos(a), @sin(a));
    }
    break :directions points;
};

const Tile = struct {
    prng: std.Random.DefaultPrng,
    age: f32,
    center: V,

    fn at(col: i32, row: i32, time: f32, flow: Flow) Tile {
        const sx: u32 = @bitCast(col);
        const sz: u32 = @bitCast(row);
        var prng = std.Random.DefaultPrng.init((@as(u64, sx) << 32 | sz) ^ 0x47f3_2ecb_a891_d617);
        const random = prng.random();
        const period = calc.pick(random, flow.period);
        const age = @mod(time / period + random.float(f32), 1);
        const x = spacing * @as(f32, @floatFromInt(col)) + calc.between(random, -seed_offset.x, seed_offset.x);
        const z = spacing * @as(f32, @floatFromInt(row)) + calc.between(random, -seed_offset.y, seed_offset.y);
        return .{ .prng = prng, .age = age, .center = paper.along(v(x, 0, z), flow.drift, (age - 0.5) * period) };
    }

    fn envelope(tile: Tile) f32 {
        return calc.window(tile.age, 0, 0.24, 0.75, 1);
    }
};

const Tuft = struct {
    center: V,
    spread: f32,
    life: f32,
    turnout: f32,
    seed: u64,

    const Puff = struct { wisp: Wisp, presence: f32 };

    fn sample(col: i32, row: i32, time: f32) Tuft {
        var tile = Tile.at(col, row, time, tuft_flow);
        const random = tile.prng.random();
        return .{
            .center = tile.center,
            .spread = calc.between(random, tuft_spread[0], tuft_spread[1]),
            .life = calc.window(tile.age, 0, 0.42, 0.58, 1),
            .turnout = random.float(f32),
            .seed = random.int(u64),
        };
    }

    fn gathered(tuft: Tuft, cover: f32) f32 {
        return calc.ease(cover - 0.85 * tuft.turnout, -0.25, 0.15);
    }

    fn puff(tuft: Tuft, random: std.Random, i: usize, time: f32, steepness: f32) Puff {
        var w = Wisp.sample(random, i, wisps_per_tuft, time * tuft_churn, tuft.spread);
        const held = calc.ease((1 + fray) * tuft.life - fray * random.float(f32), 0, 1);
        const pulse = std.math.tau * (time / calc.pick(random, ebb_period) + random.float(f32));
        const presence = held * (1 - ebb * (0.5 + 0.5 * @sin(pulse)));
        const loose = 1 + loosening * (1 - presence);
        w.size *= wisp_swell * loose;
        w.at.x *= loose;
        w.at.z *= loose;
        // Resting each wisp on the ground keeps the terrain from slicing its lower edge flat.
        w.at.y = @max(w.at.y, w.size * Wisp.tallest * steepness);
        return .{ .wisp = w, .presence = presence };
    }

    fn draw(tuft: Tuft, time: f32, view: View, screen: *const effect_layer.Region, eye: anytype) void {
        var prng = std.Random.DefaultPrng.init(tuft.seed);
        const random = prng.random();
        for (0..wisps_per_tuft) |i| {
            const puff_now = tuft.puff(random, i, time, eye.up.y);
            const billow = puff_now.wisp;
            const density = calc.pick(random, wisp_density);
            if (puff_now.presence == 0) continue;
            var layer = view;
            layer.strength = view.strength * density * puff_now.presence * billow.thickness();
            const at = tuft.center.add(billow.at);
            if (!screen.seesRaised(at, billow.radius())) continue;
            var color = paper.tint(view.color, wisp_shades[i % wisp_shades.len]);
            color.a = layer.alpha(at);
            if (color.a == 0) continue;
            effect_layer.paintLayers(&.{billow.layer(at, 0, color, eye)}, eye.forward, null);
        }
    }
};

const Bank = struct {
    center: V,
    width: f32,
    depth: f32,
    turn: f32,
    opacity: f32,
    tilt: f32 = 0.14,

    fn aboveSurface(bank: Bank, base: f32) Bank {
        var placed = bank;
        placed.tilt = -@min(0.22 * bank.depth, bank.center.y * 0.65);
        placed.center.y += base + 0.06;
        return placed;
    }

    fn sample(col: i32, row: i32, time: f32) Bank {
        var tile = Tile.at(col, row, time, mist_flow);
        const random = tile.prng.random();
        const age = tile.age;
        const lift = age * calc.between(random, 1.6, 2.8);
        return .{
            .center = tile.center.add(v(mist_flow.sway * @sin(age * std.math.tau), 0.08 + lift, 0)),
            .width = calc.between(random, 1.25, 2.05) + age * 0.95,
            .depth = calc.between(random, 0.74, 1.32) + age * 0.56,
            .turn = calc.between(random, -1.2, 1.2) + age * 0.7,
            .opacity = tile.envelope() * calc.between(random, 0.68, 1),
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
    center: V,
    hero: V,
    rising: bool = false,
    strength: f32,
    color: rl.Color,
    sight: *const vision.Vision,
    fade: ?*const vision.TerrainFade,
    ground: *const arena.terrain.Ground,

    fn alpha(view: View, point: V) u8 {
        const from_hero = calc.distSquaredXZ(view.hero, point);
        const near = if (view.rising) calc.ease(from_hero, 1.1 * 1.1, 2.8 * 2.8) else calc.ease(from_hero, 0.5 * 0.5, 2 * 2);
        const shape = near * (1 - calc.ease(calc.distSquaredXZ(view.center, point), 10 * 10, reach * reach));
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

const Field = struct {
    center: V,
    cover: f32,
    time: f32,

    fn draw(field: Field, camera: rl.Camera3D, view: View) void {
        const center_x: i32 = @intFromFloat(@round(field.center.x / spacing));
        const center_z: i32 = @intFromFloat(@round(field.center.z / spacing));
        const screen = @import("scene_view.zig").View.of(camera.projection == .orthographic, render_target.activeViewProjection());
        const eye = render_target.cameraBasis(camera);
        const span = 2 * tile_reach + 1;
        const drift_limit = if (view.rising) mist_flow.reach() else tuft_flow.reach();
        for (0..span) |j| for (0..span) |i| {
            const col = center_x + @as(i32, @intCast(i)) - tile_reach;
            const row = center_z + @as(i32, @intCast(j)) - tile_reach;
            if (!field.canReach(col, row, drift_limit)) continue;
            if (view.rising) field.rise(col, row, &screen, view) else field.drift(col, row, &screen, eye, view);
        };
    }

    fn canReach(field: Field, col: i32, row: i32, limit: rl.Vector2) bool {
        const dx = @max(0, @abs(field.center.x - spacing * @as(f32, @floatFromInt(col))) - limit.x);
        const dz = @max(0, @abs(field.center.z - spacing * @as(f32, @floatFromInt(row))) - limit.y);
        const radius = draw_reach + arena.touch_eps;
        return dx * dx + dz * dz <= radius * radius;
    }

    fn shows(field: Field, at: V, radius: f32, view: View) bool {
        if (calc.distSquaredXZ(field.center, at) >= draw_reach * draw_reach) return false;
        return @abs(at.x) <= view.ground.hx + radius and @abs(at.z) <= view.ground.hz + radius;
    }

    fn drift(field: Field, col: i32, row: i32, screen: *const effect_layer.Region, eye: anytype, view: View) void {
        var tuft = Tuft.sample(col, row, field.time);
        var layer = view;
        layer.strength *= tuft.gathered(field.cover);
        if (layer.strength * tuft.life < min_alpha or !field.shows(tuft.center, tuft_reach, view)) return;
        tuft.center.y = surfaceY(view.ground, tuft.center);
        if (screen.seesRaised(tuft.center, tuft_reach + Wisp.highest)) tuft.draw(field.time, layer, screen, eye);
    }

    fn rise(field: Field, col: i32, row: i32, screen: *const effect_layer.Region, view: View) void {
        const bank = Bank.sample(col, row, field.time);
        const radius = max_width * bank_margin;
        if (bank.opacity * view.strength < min_alpha or !field.shows(bank.center, radius, view)) return;
        const base = surfaceY(view.ground, bank.center);
        if (!screen.seesRaised(v(bank.center.x, base + bank.center.y * 0.6, bank.center.z), radius)) return;
        gl.rlBegin(gl.rl_triangles);
        defer gl.rlEnd();
        drawMist(bank, base, field.time, view);
    }
};

pub const Cover = struct { fog: f32, murk: f32, rising: f32 };

// Past its fullest, heavier air fog spreads instead of thickening, so the ground still shows through.
fn thicknessOf(cover: Cover) f32 {
    const air = air_density * std.math.pow(f32, @min(cover.fog, fullest_air), thinning);
    return std.math.lerp(air, murk_density * std.math.pow(f32, cover.fog, thinning), cover.murk);
}

pub fn draw(center: V, hero: V, camera: rl.Camera3D, time: f32, cover: Cover, tint: V, sight: *const vision.Vision, fade: ?*const vision.TerrainFade, ground: *const arena.terrain.Ground) void {
    const opacity = thicknessOf(cover);
    if (opacity < min_alpha and cover.rising < min_alpha) return;
    const pale = rl.math.vector3Lerp(tint, v(0.52, 0.59, 0.68), 0.44);
    const smoke = calc.opaqueColor(rl.math.vector3Lerp(pale, v(pale.x * murk_tint.x, pale.y * murk_tint.y, pale.z * murk_tint.z), cover.murk).scale(std.math.lerp(smoke_lift[0], smoke_lift[1], cover.murk)));
    const field = Field{ .center = center, .cover = cover.fog, .time = time };
    var view = View{ .center = center, .hero = hero, .strength = opacity, .color = smoke, .sight = sight, .fade = fade, .ground = ground };
    if (opacity >= min_alpha) paper.translucentColor(Field.draw, .{ field, camera, view });
    if (cover.rising >= min_alpha) {
        view.rising = true;
        view.strength = cover.rising;
        view.color = calc.opaqueColor(v(pale.x * 0.83, pale.y * 1.18, pale.z * 0.85));
        paper.translucentColor(Field.draw, .{ field, camera, view });
    }
}

test "fog skips distant tiles without losing a drifting tuft or rising bank" {
    const span = 2 * tile_reach + 1;
    for ([_]V{ v(0, 0, 0), v(-2.1, 0, 1.9), v(431, 0, -389) }) |center| {
        const field = Field{ .center = center, .cover = 1, .time = 0 };
        inline for (.{ Tuft, Bank }, .{ tuft_flow, mist_flow }) |Layer, flow| {
            var skipped: usize = 0;
            for (0..span) |j| for (0..span) |i| {
                const col = @as(i32, @intFromFloat(@round(center.x / spacing))) + @as(i32, @intCast(i)) - tile_reach;
                const row = @as(i32, @intFromFloat(@round(center.z / spacing))) + @as(i32, @intCast(j)) - tile_reach;
                if (field.canReach(col, row, flow.reach())) continue;
                skipped += 1;
                for (0..80) |t| {
                    const at = Layer.sample(col, row, @floatFromInt(t)).center;
                    try std.testing.expect(calc.distSquaredXZ(center, at) >= draw_reach * draw_reach);
                }
            };
            try std.testing.expect(skipped > span * span / 4);
        }
    }
}

test "rising mist keeps the entire feathered rim above its source surface" {
    var bank = Bank.sample(-2, 3, 20);
    for ([_]f32{ 0.01, 0.2, 1.6 }) |height| {
        bank.center.y = height;
        for ([_]f32{ -4, 0, 5 }) |base| {
            const layer = bank.aboveSurface(base);
            try std.testing.expect(layer.center.y - @abs(layer.tilt) * bank_margin > base);
        }
    }
}

test "rising mist curls through distinct heights with a soft crown and a denser middle" {
    const source = Bank.sample(-2, 3, 20);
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
    var last = Bank.sample(-2, 3, 0);
    var saw_reset = false;
    var rose = false;
    for (1..141) |i| {
        const next = Bank.sample(-2, 3, @as(f32, @floatFromInt(i)) * 0.1);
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

test "fog tufts drift slowly from world tiles and keep their shape between frames" {
    const tuft = Tuft.sample(-2, 3, 20);
    try std.testing.expectEqual(tuft, Tuft.sample(-2, 3, 20));
    try std.testing.expect(tuft.center.x != Tuft.sample(-1, 3, 20).center.x);
    const later = Tuft.sample(-2, 3, 21);
    try std.testing.expectApproxEqAbs(tuft_flow.drift.x, later.center.x - tuft.center.x, 1e-5);
    try std.testing.expectApproxEqAbs(tuft_flow.drift.z, later.center.z - tuft.center.z, 1e-5);
    try std.testing.expect(tuft.seed == later.seed and tuft.spread == later.spread);
}

test "a fog tuft frays wisp by wisp, slowly and without a pop when it reforms" {
    const frame: f32 = 0.1;
    var last: [wisps_per_tuft]f32 = undefined;
    var emptied = false;
    var filled = false;
    var frayed = false;
    for (0..1600) |step| {
        const time = @as(f32, @floatFromInt(step)) * frame;
        const tuft = Tuft.sample(-2, 3, time);
        var prng = std.Random.DefaultPrng.init(tuft.seed);
        var low: f32 = 1;
        var high: f32 = 0;
        for (&last, 0..) |*before, i| {
            const puff = tuft.puff(prng.random(), i, time, 0.7);
            try std.testing.expect(puff.presence >= 0 and puff.presence <= 1);
            if (step > 0) try std.testing.expect(@abs(puff.presence - before.*) < 0.25 * frame);
            try std.testing.expect(@sqrt(calc.distSquaredXZ(.init(0, 0, 0), puff.wisp.at)) + puff.wisp.radius() <= tuft_reach);
            before.* = puff.presence;
            low = @min(low, puff.presence);
            high = @max(high, puff.presence);
        }
        emptied = emptied or high < 0.02;
        filled = filled or low > 0.45;
        frayed = frayed or (low == 0 and high > 0.3);
    }
    try std.testing.expect(emptied and filled and frayed);
}

test "heavy air fog spreads without thickening while murk keeps deepening" {
    const air = Cover{ .fog = fullest_air, .murk = 0, .rising = 0 };
    var heavy = air;
    heavy.fog *= 1.5;
    try std.testing.expectEqual(thicknessOf(air), thicknessOf(heavy));
    const tuft = Tuft{ .center = calc.zero, .spread = 1, .life = 1, .turnout = 0.8, .seed = 0 };
    try std.testing.expect(tuft.gathered(heavy.fog) > tuft.gathered(air.fog));
    try std.testing.expect(thicknessOf(.{ .fog = heavy.fog, .murk = 1, .rising = 0 }) > thicknessOf(.{ .fog = air.fog, .murk = 1, .rising = 0 }));
}

test "every fog wisp clears the ground below it" {
    const tuft = Tuft.sample(-2, 3, 20);
    for ([_]f32{ 0.3, 0.7, 1 }) |steepness| for (0..60) |time| {
        var prng = std.Random.DefaultPrng.init(tuft.seed);
        for (0..wisps_per_tuft) |i| {
            const wisp = tuft.puff(prng.random(), i, @floatFromInt(time), steepness).wisp;
            const layer = wisp.layer(wisp.at, 0, .white, .{ .right = v(1, 0, 0), .up = v(0, steepness, @sqrt(1 - steepness * steepness)), .forward = v(0, -1, 0) });
            for (layer.shape.vapor) |corner| try std.testing.expect(corner.y > -1e-5);
        }
    };
}

test "thin fog gathers in scattered tufts and heavy fog fills the gaps" {
    var gathered: [3]usize = @splat(0);
    for (&gathered, [_]f32{ 0.3, 0.7, 1.2 }) |*count, cover| {
        for (0..40) |i| for (0..40) |j| {
            const tuft = Tuft.sample(@intCast(i), @intCast(j), 20);
            if (tuft.gathered(cover) > 0.5) count.* += 1;
        };
    }
    const tiles = 40 * 40;
    try std.testing.expect(gathered[0] > tiles / 5 and gathered[0] < tiles / 2);
    try std.testing.expect(gathered[1] > gathered[0] and gathered[1] < tiles);
    try std.testing.expectEqual(tiles, gathered[2]);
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
    const view = View{ .center = v(0, 0, 0), .hero = v(0, 0, 0), .strength = 0.2, .color = .white, .sight = &sight, .fade = &fade, .ground = area.groundMap() };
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
