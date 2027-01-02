const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const canvas = @import("canvas.zig");
const effect_layer = @import("effect_layer.zig");
const effect_visibility = @import("effect_visibility.zig");
const game = @import("game.zig");
const hazards = @import("fungal_hazards.zig");
const model = @import("creature_figure.zig");
const paper = @import("paper.zig");
const vision = @import("vision.zig");
const wardrobe = @import("wardrobe.zig");
const Glow = paper.Glow;

const V = rl.Vector3;
const v = V.init;
const Fungi = hazards.Fungi;
const Shroom = hazards.Shroom;
const lerp = std.math.lerp;
const tau = std.math.tau;
const tone = paper.tintHex;
const Region = effect_layer.Region;

const frost: u24 = 0xdcf6ff;
const abyss: u24 = 0x1c3f7a;

const number = calc.number;

pub const ShroomPose = struct {
    pos: V,
    seed: f32,
    grown: f32,
    heat: f32,
    throb: f32,
    left: f32,
    shadow_opacity: f32,
    glow: u24,
    strain: hazards.Strain,
    fitting: wardrobe.Fitting,

    pub fn of(s: Shroom, glow: u24, opacity: f32) ShroomPose {
        const heat = s.heat();
        return .{
            .pos = s.pos,
            .seed = s.seed,
            .grown = s.grown(),
            .heat = heat,
            .throb = @sin(s.age * lerp(3, 26, heat) + s.seed) * lerp(0.02, 0.07, heat),
            .left = if (s.ends == .burst and s.ended != null) 0 else s.shown(),
            .shadow_opacity = opacity,
            .glow = glow,
            .strain = s.strain,
            .fitting = s.source.fitting,
        };
    }

    pub fn preview(strain: hazards.Strain, at: V, glow: u24, clock: f32) ShroomPose {
        const fuse = Shroom.fuses[0];
        return .of(.{ .pos = at, .seed = 0.6, .fuse = fuse, .size = strain.sizes()[1], .strain = strain, .age = lerp(Shroom.pop, fuse, 0.5 - 0.5 * @cos(clock)) }, glow, 1);
    }

    const sides = 20;
    const lobes = 5;
    const Row = struct { y: f32, r: f32, lobe: f32, shade: f32 };
    const cap = [_]Row{
        .{ .y = 0.34, .r = 0.24, .lobe = 0.02, .shade = 0.50 },
        .{ .y = 0.27, .r = 0.46, .lobe = 0.06, .shade = 0.66 },
        .{ .y = 0.42, .r = 0.61, .lobe = 0.08, .shade = 0.88 },
        .{ .y = 0.66, .r = 0.64, .lobe = 0.08, .shade = 1.00 },
        .{ .y = 0.88, .r = 0.54, .lobe = 0.06, .shade = 1.08 },
        .{ .y = 1.03, .r = 0.32, .lobe = 0.03, .shade = 1.14 },
    };

    fn lobed(a: f32) f32 {
        return @abs(@cos(0.5 * lobes * a)) - 0.6;
    }

    pub fn append(s: ShroomPose, mesh: *paper.Mesh) void {
        const size = s.grown * s.left;
        if (size < 0.02) return;
        const wide = size * (1 + 0.30 * s.heat + s.throb);
        const tall = size * (1 + 0.26 * s.heat - 0.7 * s.throb);
        const seed: usize = @intFromFloat(100 * s.seed);
        const face = calc.heading(s.seed, 0);
        const fig = model.Figure{ .mesh = mesh, .map = .{ .frame = model.frameOf(s.pos, face), .seed = seed, .facet_contrast = 0.7 }, .fitting = s.fitting, .shadow_opacity = s.shadow_opacity };
        const flesh = s.strain.flesh().pigment();
        model.loft(fig.painted(s.strain.flesh()), &.{
            .{ .at = v(0, 0, 0), .w = 0.30 * wide, .h = 0.30 * wide, .shade = 0.72 },
            .{ .at = v(0, 0.16 * tall, 0), .w = 0.36 * wide, .h = 0.36 * wide, .shade = 0.95 },
            .{ .at = v(0, 0.37 * tall, 0), .w = 0.27 * wide, .h = 0.27 * wide, .shade = 0.80 },
        }, v(0, 0, 1), 9, wardrobe.blendHex(flesh, s.glow, 0.35 * s.heat), 40, 0.1);
        const skin = wardrobe.blendHex(wardrobe.blendHex(abyss, s.glow, lerp(0.38, 0.66, s.heat)), frost, 0.06 * s.heat);
        const deep = wardrobe.blendHex(abyss, s.glow, 0.2 + 0.32 * s.heat);
        const lit = fig.banded(wardrobe.eye_glow_band);
        var below: [sides]V = undefined;
        for (cap, 0..) |row, j| {
            var ring: [sides]V = undefined;
            for (&ring, 0..) |*at, i| {
                const a = number(i) * tau / sides;
                const r = wide * (row.r + row.lobe * lobed(a) + 0.03 * (calc.scatter(seed + i + 19 * j) - 0.5));
                at.* = v(@sin(a) * r, tall * (row.y + 0.10 * row.lobe * @cos(2 * a)), @cos(a) * r);
            }
            if (j > 0) for (0..sides) |i| {
                const k = (i + 1) % sides;
                const crease = lerp(0.88, 1.06, calc.ramp(lobed((number(i) + 0.5) * tau / sides), -0.6, 0.4));
                const pigment = if (j == 1) deep else skin;
                lit.quad(below[i], below[k], ring[k], ring[i], tone(pigment, row.shade * crease * fig.map.worn(200 + 31 * j + i, 0.16)));
            };
            below = ring;
        }
        for (0..sides) |i| lit.tri(below[i], below[(i + 1) % sides], v(0, 1.08 * tall, 0), tone(skin, 1.2 * fig.map.worn(700 + i, 0.14)));
        s.spots(fig, wide, tall, seed);
    }

    fn spots(s: ShroomPose, fig: model.Figure, wide: f32, tall: f32, seed: usize) void {
        const lit = fig.banded(wardrobe.eye_glow_band);
        const pigment = wardrobe.blendHex(s.glow, frost, lerp(0.3, 0.55, s.heat));
        for (0..9) |i| {
            const a = calc.goldenTurn(s.seed, i);
            const j: usize = if (i % 3 == 0) 4 else 3;
            const lower = cap[j - 1];
            const upper = cap[j];
            const t = calc.scatter(seed + 7 * i);
            const y = lerp(lower.y, upper.y, t);
            const r = lerp(lower.r, upper.r, t) + lerp(lower.lobe, upper.lobe, t) * lobed(a);
            const at = v(@sin(a) * r * wide, y * tall, @cos(a) * r * wide);
            const out = v(@sin(a), if (j == 4) 0.85 else 0.35, @cos(a)).normalize();
            const axes = paper.basis(out, v(0, 1, 0), 0.95);
            const size = wide * lerp(0.055, 0.105, calc.scatter(seed + 3 * i + 1)) * (1 + 0.4 * s.heat);
            const base = paper.section(6, at.subtract(out.scale(0.02)), axes.x, axes.y, size, size);
            lit.fan(at.add(out.scale(0.55 * size)), &base, pigment);
        }
    }
};

pub const ShroomPoses = [Fungi.shroom_capacity]?ShroomPose;

pub fn shroomPoses(g: *const game.Game, fade: ?*const vision.TerrainFade, area: *arena.Arena) ShroomPoses {
    var out: ShroomPoses = @splat(null);
    for (g.fungi.shrooms.constSlice(), out[0..g.fungi.shrooms.len]) |shroom, *pose| {
        const opacity = g.vision.renderOpacity(g.pos, shroom.pos, fade, area);
        if (opacity > 0) pose.* = .of(shroom, shroom.strain.crystal().pigment(), opacity);
    }
    return out;
}

pub const SeedPose = struct {
    pos: V,
    phase: f32,
    spin: f32,
    circling: f32,
    lean: f32,
    open: f32,
    left: f32,
    shadow_opacity: f32,
    fitting: wardrobe.Fitting,

    const silk: u24 = 0xffefc9;
    const down: u24 = 0xfff4dc;
    const stem = 0.34;
    const barbs = 5;
    const rows = [_]struct { hairs: usize, folded: f32, spread: f32, length: f32 }{
        .{ .hairs = 11, .folded = 1.36, .spread = 0.16, .length = 0.37 },
        .{ .hairs = 7, .folded = 1.45, .spread = 0.74, .length = 0.33 },
    };
    const Hair = struct {
        turn: f32,
        spread: f32,
        phase: f32,
        length: f32,
        directions: [barbs][2]f32,
    };
    const hairs = blk: {
        @setEvalBranchQuota(5000);
        var rings: [rows.len][]const Hair = undefined;
        for (rows, 0..) |row, j| {
            var ring: [row.hairs]Hair = undefined;
            for (&ring, 0..) |*hair, i| {
                const salt = 31 * j + i;
                hair.turn = tau * (number(i) + 0.5 * number(j) + 0.34 * (calc.scatter(salt + 5) - 0.5)) / number(row.hairs);
                hair.spread = 0.16 * (calc.scatter(salt + 9) - 0.5);
                hair.phase = 2.3 * number(salt);
                hair.length = lerp(0.88, 1.1, calc.scatter(salt + 3));
                for (&hair.directions, 0..) |*direction, k| {
                    const a = tau * number(k) / barbs + number(salt);
                    direction.* = .{ @cos(a), @sin(a) };
                }
            }
            const fixed = ring;
            rings[j] = &fixed;
        }
        break :blk rings;
    };

    pub fn of(p: hazards.Puff, sight: f32) SeedPose {
        const rate = lerp(2.4, 4.2, calc.scatter(@intFromFloat(1000 * p.phase)));
        const turning: f32 = if (@sin(7 * p.phase) < 0) -1 else 1;
        const launch = calc.ease(p.age, 0, hazards.Puff.rise);
        const left = p.shown() * (1 - p.bloom());
        return .{
            .pos = p.pos(),
            .phase = p.phase,
            .spin = p.phase + turning * (rate * p.age + 4 * launch),
            .circling = 2 * p.phase + 0.9 * p.age,
            .lean = 0.30 + 0.16 * @sin(p.phase + 2.1 * p.age) + tau * (1 - launch),
            .open = calc.ease(p.age, 0.11, hazards.Puff.rise),
            .left = left,
            .shadow_opacity = sight * left,
            .fitting = p.source.fitting,
        };
    }

    fn frame(s: SeedPose) paper.Frame {
        return paper.Frame.turned(s.pos, s.circling, s.lean, 0).nested(.turned(v(0, 0, 0), s.spin - s.circling, 0, 0));
    }

    pub fn append(s: SeedPose, mesh: *paper.Mesh) void {
        const fig = model.Figure{
            .mesh = mesh,
            .map = .{ .frame = s.frame(), .seed = @intFromFloat(100 * s.phase), .facet_contrast = 0.5 },
            .alpha = calc.toByte(s.left),
            .fitting = s.fitting,
            .shadow_opacity = s.shadow_opacity,
        };
        const ahead = v(0, 0, 1);
        model.loft(fig.painted(.morel_folds), &.{
            .{ .at = v(0, -0.15, 0), .w = 0.014, .h = 0.014, .shade = 0.8 },
            .{ .at = v(0, -0.03, 0), .w = 0.066, .h = 0.052, .shade = 0.9 },
            .{ .at = v(0, 0.06, 0), .w = 0.056, .h = 0.046, .shade = 1.05 },
            .{ .at = v(0, 0.14, 0), .w = 0.018, .h = 0.018, .shade = 1.1 },
        }, ahead, 6, wardrobe.blendHex(wardrobe.Part.morel_folds.pigment(), 0xffaa46, 0.62), 11, 0.12);
        model.loft(fig, &.{ .round(v(0, 0.13, 0), 0.014), .round(v(0, stem, 0), 0.012) }, ahead, 3, silk, 17, 0);
        const hub = v(0, stem, 0);
        model.loft(fig, &.{ .round(v(0, stem - 0.035, 0), 0.016), .round(hub, 0.042), .round(v(0, stem + 0.03, 0), 0.016) }, ahead, 5, silk, 23, 0);
        for (rows, hairs) |row, ring| for (ring) |*hair| {
            const rise = lerp(row.folded, row.spread, s.open) + hair.spread * s.open + 0.05 * @sin(3 * s.spin + hair.phase);
            const out = calc.heading(hair.turn, rise);
            const length = row.length * lerp(0.45, 1, s.open) * hair.length;
            const tip = hub.add(out.scale(length));
            _ = model.spike(fig, hub, tip, 0.013, 0.013, silk);
            const axes = paper.basis(out, v(0, 1, 0), 0.95);
            const root = tip.subtract(out.scale(0.03));
            for (hair.directions) |direction| {
                const aside = axes.x.scale(direction[0]).add(axes.y.scale(direction[1]));
                _ = model.spike(fig, root, root.add(out.scale(0.10)).add(aside.scale(0.058)), 0.013, 0.013, down);
            }
        };
    }
};

pub const SeedPoses = [Fungi.puff_capacity]?SeedPose;

pub fn seedPoses(g: *const game.Game, fade: ?*const vision.TerrainFade, area: *arena.Arena) SeedPoses {
    var out: SeedPoses = @splat(null);
    for (g.fungi.puffs.constSlice(), out[0..g.fungi.puffs.len]) |puff, *pose| {
        if (puff.shown() == 0 or puff.bloom() == 1) continue;
        const sight = g.vision.renderOpacity(g.pos, puff.pos(), fade, area);
        if (sight > 0) pose.* = .of(puff, sight);
    }
    return out;
}

test "dandelion seeds have depth from every side, turn all the way around as they fall and fade on landing" {
    var puff = hazards.Puff{ .from = v(0, 3, 0), .to = v(0, 0, 4), .peak = 2, .phase = 1, .flight = 4, .source = .{} };
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    puff.age = 1;
    const falling = SeedPose.of(puff, 1);
    falling.append(mesh.start());
    for (0..12) |i| {
        const side = calc.heading(tau * number(i) / 12, 0);
        var low: f32 = 0;
        var high: f32 = 0;
        for (mesh.vertices.items) |vertex| {
            const at = vertex.p.subtract(falling.pos).dotProduct(side);
            low = @min(low, at);
            high = @max(high, at);
        }
        try std.testing.expect(high - low > 0.55);
    }
    var last = falling.frame();
    var turned: f32 = 0;
    while (puff.age < puff.flight) {
        puff.age += 1.0 / 60.0;
        const next = SeedPose.of(puff, 1).frame();
        const step = std.math.acos(std.math.clamp(last.x.dotProduct(next.x), -1, 1));
        try std.testing.expect(step > 0 and step < 0.2);
        try std.testing.expect(next.y.y > 0.8);
        turned += step;
        last = next;
    }
    try std.testing.expect(turned > tau);
    puff.age = puff.flight + 0.13;
    const landing = SeedPose.of(puff, 0.5);
    try std.testing.expect(landing.left > 0 and landing.left < 1 and landing.shadow_opacity == 0.5 * landing.left);
}

pub const max_glows = Fungi.shroom_capacity + Fungi.ball_capacity + Fungi.flare_capacity;
pub const Glows = std.BoundedArray(Glow, max_glows);

pub const Lit = struct {
    shown: f32 = 0,
    color: u24 = 0,

    pub fn ballGlow(lit: Lit, b: hazards.Ball, power: f32, reach: f32) ?Glow {
        if (lit.shown <= 0) return null;
        return .{ .at = b.pos(), .color = lit.color, .power = power * lit.shown, .reach = reach, .halo = 0 };
    }

    pub fn flareGlow(lit: Lit, f: hazards.Flare, style: struct { purity: f32, power: f32, reach: f32 }) ?Glow {
        const left = 1 - f.spent();
        const power = lit.shown * style.power * f.size * left * left;
        if (power <= 0) return null;
        return .{ .at = f.pos.add(v(0, 0.25, 0)), .color = cast(lit.color, style.purity), .power = power, .reach = style.reach * f.size, .halo = 0, .casts = true };
    }
};

const PuffSight = struct { body: Lit, ground: f32 };

const PuffLayers = std.BoundedArray(effect_layer.Layer, 12);

fn puffLayers(p: hazards.Puff, sight: PuffSight, plane: paper.Basis, forward: V) PuffLayers {
    const color = sight.body.color;
    const bloom = p.bloom();
    const t = p.phase + 2.2 * p.age;
    const amber = wardrobe.blendHex(color, 0xffaa46, 0.62);
    var layers: PuffLayers = .{};
    if (sight.ground > 0) {
        const r = lerp(0.24, hazards.Puff.reach(), calc.ease(p.age, hazards.Puff.rise, p.flight));
        const shade = wardrobe.blendHex(0x52203e, color, bloom);
        layers.appendAssumeCapacity(.vapor(p.to.add(v(0, 0.035, 0)), v(r, 0, 0), v(0, 0, -r), ink(shade, 0.58 * sight.ground), forward));
    }
    if (sight.body.shown <= 0) return layers;
    const shown = sight.body.shown * bloom;
    if (shown <= 0) return layers;
    const middle = p.pos();
    const radius = lerp(0.19, hazards.Puff.reach(), bloom) * (1 + 0.045 * @sin(t * 2));
    for (0..5) |i| {
        const a = t * 0.58 + tau * number(i) / 5;
        const ring = calc.heading(a, 0).scale(radius * 0.49);
        const center = middle.add(ring).add(v(0, radius * (0.15 + 0.12 * @sin(t + a)), 0));
        const size = radius * (0.51 + 0.12 * @cos(a + p.phase));
        layers.appendAssumeCapacity(.vapor(center, plane.x.scale(size), plane.y.scale(size), ink(amber, 0.61 * shown), forward));
        const mote = middle.add(ring.scale(1.6)).add(v(0, radius * (0.78 + 0.48 * @sin(a + t)), 0));
        const dot = 0.03 + 0.021 * @cos(t + a);
        layers.appendAssumeCapacity(.vapor(mote, plane.x.scale(dot), plane.y.scale(dot), ink(0xffde91, shown), forward));
    }
    const core = radius * lerp(0.83, 0.54, bloom);
    layers.appendAssumeCapacity(.vapor(middle, plane.x.scale(core), plane.y.scale(core), ink(wardrobe.blendHex(0xffebb3, color, bloom), shown * (1 - 0.33 * bloom)), forward));
    return layers;
}

test "spore puffs fade separately from their landing shadows and open on contact" {
    var puff = hazards.Puff{ .from = v(0, 3, 0), .to = v(0, 0, 4), .peak = 2, .phase = 1, .flight = 4, .source = .{} };
    const forward = v(0, -0.8, -0.6);
    const plane = effect_layer.facing(forward);
    const body = Lit{ .shown = 0.5, .color = 0xd45b45 };
    try std.testing.expect(puff.shown() == 0);
    puff.age = 0.06;
    try std.testing.expect(puff.shown() > 0 and puff.shown() < 1);
    puff.age = hazards.Puff.rise;
    try std.testing.expect(puff.pos().y == 5 and puff.bloom() == 0);
    try std.testing.expect(puffLayers(puff, .{ .body = .{}, .ground = 0 }, plane, forward).len == 0);
    try std.testing.expect(puffLayers(puff, .{ .body = .{}, .ground = 0.5 }, plane, forward).len == 1);
    try std.testing.expect(puffLayers(puff, .{ .body = body, .ground = 0 }, plane, forward).len == 0);
    puff.age = puff.flight + 0.13;
    const settling = puffLayers(puff, .{ .body = body, .ground = 0.5 }, plane, forward);
    try std.testing.expect(settling.len == settling.capacity());
    puff.age = puff.flight + 0.3;
    const layers = puffLayers(puff, .{ .body = body, .ground = 0.5 }, plane, forward);
    try std.testing.expect(puff.bloom() == 1 and layers.len == 12);
    for (layers.constSlice()) |layer| try std.testing.expect(layer.color.a > 0 and layer.color.a < 130);
    puff.age = puff.flight + hazards.Puff.linger + 0.25;
    try std.testing.expect(puff.shown() > 0 and puff.shown() < 1);
    puff.age += 0.5;
    try std.testing.expect(puff.shown() == 0);
}

pub const Visibility = struct {
    puffs: [Fungi.puff_capacity]PuffSight = undefined,
    shrooms: [Fungi.shroom_capacity]Lit = undefined,
    balls: [Fungi.ball_capacity]Lit = undefined,
    flares: [Fungi.flare_capacity]Lit = undefined,

    pub fn prepare(g: *const game.Game, fade: ?*const vision.TerrainFade, area: *arena.Arena, looks: *const wardrobe.Looks, poses: *const ShroomPoses) Visibility {
        const cuts = area.cuts();
        var out = Visibility{};
        const h = &g.fungi;
        for (h.shrooms.constSlice(), 0..) |s, i| {
            out.shrooms[i] = if (poses[i]) |pose| .{ .shown = s.shown() * pose.shadow_opacity, .color = pose.glow } else .{};
        }
        for (h.puffs.constSlice(), 0..) |p, i| {
            const shown = p.shown();
            out.puffs[i] = .{
                .body = .{ .shown = effect_visibility.visibleOpacity(g, p.pos(), shown, fade, area), .color = cuts.dyed(p.source.fitting, .morel_folds, looks) },
                .ground = effect_visibility.visibleOpacity(g, p.to, shown * calc.ease(p.age, 0.33, 0.88), fade, area),
            };
        }
        for (h.balls.constSlice(), 0..) |b, i| out.balls[i] = .{ .shown = effect_visibility.selfLitOpacity(g, b.pos(), b.shown(), fade, area), .color = cuts.dyed(b.source.fitting, .neruj_spores, looks) };
        for (h.flares.constSlice(), 0..) |f, i| out.flares[i] = .{ .shown = effect_visibility.selfLitOpacity(g, f.pos, 1, fade, area), .color = cuts.dyed(f.source.fitting, f.strain.crystal(), looks) };
        return out;
    }
};

// Pigments wash out as light, so what they shine is purer than what they show.
pub fn cast(color: u24, purity: f32) u24 {
    var c = wardrobe.hexColor(color, 255);
    const most = calc.fromByte(@max(1, c.r, c.g, c.b));
    inline for (.{ "r", "g", "b" }) |field| @field(c, field) = calc.toByte(most * std.math.pow(f32, calc.fromByte(@field(c, field)) / most, purity));
    return wardrobe.hexOf(c);
}

const crystal_purity: f32 = 2;

pub fn glows(g: *const game.Game, visibility: *const Visibility) Glows {
    var out = Glows{};
    for (g.fungi.shrooms.constSlice(), 0..) |s, i| {
        const lit = visibility.shrooms[i];
        const power = (6 * s.grown() + 8 * s.size * s.heat()) * lit.shown;
        if (power > 0) out.appendAssumeCapacity(.{ .at = s.pos.add(v(0, 1.3 * s.size, 0)), .color = cast(lit.color, crystal_purity), .power = power, .reach = s.size * (4.6 + 1.6 * s.heat()), .halo = 0 });
    }
    for (g.fungi.balls.constSlice(), 0..) |b, i| {
        out.appendAssumeCapacity(visibility.balls[i].ballGlow(b, 5, 4.2) orelse continue);
    }
    for (g.fungi.flares.constSlice(), 0..) |f, i| {
        out.appendAssumeCapacity(visibility.flares[i].flareGlow(f, .{ .purity = crystal_purity, .power = 46, .reach = 8.5 }) orelse continue);
    }
    return out;
}

pub fn ink(color: u24, alpha: f32) rl.Color {
    return wardrobe.hexColor(color, calc.toByte(alpha));
}

pub fn draw(g: *const game.Game, visibility: *const Visibility, forward: V, region: ?*const Region) void {
    const h = &g.fungi;
    if (h.shrooms.len + h.balls.len + h.flares.len + h.puffs.len == 0) return;
    canvas.texCoord(wardrobe.bandOffset(wardrobe.eye_glow_band), wardrobe.own_glow);
    defer canvas.texCoord(0, 0);
    const plane = effect_layer.facing(forward);
    for (h.shrooms.constSlice(), 0..) |s, i| {
        const lit = visibility.shrooms[i];
        if (lit.shown == 0) continue;
        if (s.ended == null or s.ends != .burst) {
            const aura = ShroomPose.of(s, lit.color, lit.shown);
            const middle = s.pos.add(v(0, 0.62 * aura.grown, 0));
            const spread = aura.grown * aura.left * (1.35 + 0.45 * aura.heat + 3 * aura.throb);
            if (spread > 0 and effect_layer.reachesRegion(region, .{ .center = middle, .radius = spread }))
                groundHalo(middle, s.pos.y, spread, ink(lit.color, lerp(0.18, 0.32, aura.heat) * lit.shown), plane, forward);
            continue;
        }
        const t = calc.ramp(s.ended.?, 0, Shroom.flash);
        const at = s.pos.add(v(0, 0.6 * s.size, 0));
        const size = s.size * Shroom.reach * lerp(0.6, 1.25, calc.ease(t, 0, 1));
        if (!effect_layer.reachesRegion(region, .{ .center = at, .radius = size })) continue;
        groundHalo(at, s.pos.y, size, ink(wardrobe.blendHex(lit.color, frost, 1 - t), 0.85 * lit.shown), plane, forward);
    }
    for (h.puffs.constSlice(), 0..) |p, i| {
        const sight = visibility.puffs[i];
        if (sight.body.shown == 0 and sight.ground == 0) continue;
        const layers = puffLayers(p, sight, plane, forward);
        effect_layer.paintLayers(layers.constSlice(), forward, region);
    }
    for (h.balls.constSlice(), 0..) |b, i| {
        const lit = visibility.balls[i];
        const at = b.pos();
        if (lit.shown == 0 or !effect_layer.reachesRegion(region, .{ .center = at, .radius = 1.6 })) continue;
        drawBall(b, .{}, lit.shown, lit.color, plane, forward);
    }
    for (h.flares.constSlice(), 0..) |f, i| {
        const lit = visibility.flares[i];
        const flash = burst.scaled(f.size);
        if (lit.shown == 0 or !effect_layer.reachesRegion(region, .{ .center = f.pos, .radius = flash.span() })) continue;
        drawFlash(flash, f.pos, f.floor, f.spent(), lit.shown, lit.color, plane, forward);
    }
}

pub fn previewBall(over: V, color: u24, camera: rl.Camera3D) void {
    const forward = @import("render_target.zig").cameraForward(camera);
    drawBall(.hanging(over), .{}, 1, color, effect_layer.facing(forward), forward);
}

// Slides a halo toward the camera until the ground no longer cuts its lower edge.
pub fn groundHalo(at: V, ground: f32, size: f32, color: rl.Color, plane: paper.Basis, forward: V) void {
    const sunk = @max(0, ground + size * plane.y.y - at.y);
    const near = at.subtract(forward.scale(sunk / @max(0.2, -forward.y)));
    effect_layer.paintHalo(near, plane.x.scale(size), plane.y.scale(size), color, forward, null);
}

fn ribbonEnds(alpha: u8, a: f32, b: f32) ?[2]u8 {
    const near = calc.fadeByte(alpha, a);
    const far = calc.fadeByte(alpha, b);
    return if (near == 0 and far == 0) null else .{ near, far };
}

test "ribbons cull fully transparent spans and retain both fade directions" {
    try std.testing.expect(ribbonEnds(100, 0, 0.004) == null);
    try std.testing.expectEqual([2]u8{ 0, 50 }, ribbonEnds(100, 0, 0.5).?);
    try std.testing.expectEqual([2]u8{ 50, 0 }, ribbonEnds(100, 0.5, 0).?);
}

pub fn softRibbon(points: []const V, sides: []const V, width: f32, core: rl.Color, heads: []const f32) void {
    if (core.a == 0) return;
    const gl = rl.gl;
    gl.rlBegin(gl.rl_triangles);
    defer gl.rlEnd();
    var clear = core;
    clear.a = 0;
    for (1..points.len) |i| {
        const ends = ribbonEnds(core.a, heads[i - 1], heads[i]) orelse continue;
        const a = points[i - 1];
        const b = points[i];
        var near = core;
        near.a = ends[0];
        var far = core;
        far.a = ends[1];
        for ([_]f32{ -1, 1 }) |side| {
            const c = b.add(sides[i].scale(side * width));
            const d = a.add(sides[i - 1].scale(side * width));
            const corners = [_]struct { V, rl.Color }{ .{ a, near }, .{ b, far }, .{ c, clear }, .{ a, near }, .{ c, clear }, .{ d, clear } };
            for (0..corners.len) |k| {
                const at = corners[if (side < 0) corners.len - 1 - k else k];
                paper.colorVertex(at[0], at[1]);
            }
        }
    }
}

const ring_lift: f32 = 0.9;

pub const Flash = struct {
    size: f32,
    rays: usize,
    pale: u24,
    ring: f32,
    ring_width: f32,

    pub fn scaled(q: Flash, size: f32) Flash {
        var out = q;
        inline for (.{ "size", "ring", "ring_width" }) |field| @field(out, field) *= size;
        return out;
    }

    pub fn span(q: Flash) f32 {
        return @max(1.9 * q.size, q.ring + q.ring_width);
    }
};
const burst = Flash{ .size = 1.5, .rays = 9, .pale = frost, .ring = Shroom.reach, .ring_width = 0.34 };

pub fn drawFlash(q: Flash, pos: V, floor: f32, t: f32, shown: f32, color: u24, plane: paper.Basis, forward: V) void {
    const left = 1 - t;
    const bloom = q.size * lerp(0.7, 1.3, calc.ease(t, 0, 0.4));
    groundHalo(pos, floor, bloom, ink(wardrobe.blendHex(color, q.pale, left), 0.75 * left * left * shown), plane, forward);
    const seed: usize = @intFromFloat(@abs(31 * pos.x + 57 * pos.z));
    for (0..q.rays) |i| {
        const a = calc.goldenTurn(pos.x + pos.z, i);
        const out = plane.x.scale(@cos(a)).add(plane.y.scale(@sin(a)));
        const reach = q.size * lerp(0.8, 1.9, calc.scatter(seed + i)) * calc.ease(t, 0, 0.35);
        const points = [_]V{ pos.add(out.scale(0.35 * reach)), pos.add(out.scale(0.7 * reach)), pos.add(out.scale(reach)) };
        const side = out.crossProduct(forward).normalize();
        softRibbon(&points, &.{ side, side.scale(0.6), side.scale(0.1) }, 0.10 * q.size, ink(q.pale, 0.9 * left * shown), &.{ 0, 0.8, 0 });
    }
    if (pos.y - floor > ring_lift) return;
    const spread = q.ring * calc.ease(t, 0, 0.6);
    const count = 24;
    var rim: [count + 1]V = undefined;
    var sides: [count + 1]V = undefined;
    for (&rim, &sides, 0..) |*at, *side, i| {
        const a = tau * number(i) / count;
        side.* = v(@cos(a), 0, @sin(a));
        at.* = v(pos.x, floor + 0.06, pos.z).add(side.scale(spread));
    }
    softRibbon(&rim, &sides, q.ring_width, ink(color, 0.65 * left * shown), &(@as([count + 1]f32, @splat(1))));
}

pub const BallStyle = struct { size: f32 = 1, pale: u24 = 0xdfe9ff };

pub fn drawBall(b: hazards.Ball, style: BallStyle, shown: f32, color: u24, plane: paper.Basis, forward: V) void {
    const deep = tone(color, 0.62);
    const pale = wardrobe.blendHex(color, style.pale, 0.55);
    const puffs = 7;
    for (0..puffs) |k| {
        var past = b;
        past.age -= 0.035 * number(puffs - k);
        if (past.age <= 0) continue;
        const t = 1 - number(k) / puffs;
        const drift = v(0.10 * @sin(b.seed + 2.3 * number(k)), 0.10 * t, 0.10 * @cos(b.seed + 1.7 * number(k)));
        const size = style.size * lerp(0.34, 0.20, t);
        effect_layer.paintHalo(past.pos().add(drift), plane.x.scale(size), plane.y.scale(size), ink(wardrobe.blendHex(color, pale, t), 0.5 * (1 - t) * shown), forward, null);
    }
    const at = b.pos();
    const velocity = b.velocity().scale(0.25);
    effect_layer.paintHalo(at, plane.x.scale(0.62 * style.size), plane.y.scale(0.62 * style.size), ink(color, 0.42 * shown), forward, null);
    for (0..9) |k| {
        const a = calc.goldenTurn(b.seed + 5 * b.age, k);
        const lift = 1 - 2 * (number(k) + 0.5) / 9;
        const rim = @sqrt(1 - lift * lift);
        const out = v(rim * @sin(a), lift, rim * @cos(a));
        effect_layer.paintDroplet(at.add(out.scale(0.24 * style.size)), 0.085 * style.size, calc.zero, b.seed + number(k), ink(if (k % 2 == 0) pale else deep, shown), forward);
    }
    effect_layer.paintDroplet(at, 0.26 * style.size, velocity, b.seed, ink(color, shown), forward);
}
