const std = @import("std");
const V = @import("raylib").Vector3;
const v = V.init;
const paper = @import("paper.zig");
const model = @import("creature_figure.zig");
const broken_wagon = @import("broken_wagon.zig");
const calc = @import("calc.zig");
const candles = @import("candles.zig");
const gen = @import("generation.zig");
const goods = @import("goods.zig");
const graves = @import("graves.zig");
const hook_pole = @import("hook_pole.zig");
const masonry = @import("masonry.zig");
const placement = @import("placement.zig");
const scenery = @import("scenery.zig");
const wardrobe = @import("wardrobe.zig");
const Part = wardrobe.Part;
const Figure = model.Figure;
const Frame = paper.Frame;
const lerp = std.math.lerp;
const tau = std.math.tau;
const sides = [_]f32{ -1, 1 };

pub const Piece = enum { luido, wunda, wolf, wagon, tent, campfire, smoldering_campfire, lantern_post, log_seat, sack, weapon_rack, goods_table, bedroll, hook_pole, large_tombstone, small_tombstone, crumbled_tombstone, broken_wagon, candles, melting_candles, candelabra, ritual_stand };

pub fn pieceOf(kind: placement.Kind) ?Piece {
    return placement.sameTag(Piece, kind);
}

pub fn extents(piece: Piece) scenery.Extents {
    return switch (piece) {
        .luido => .{ .height = 1.7, .reach = 0.75 },
        .wunda => .{ .height = 2.4, .reach = 0.8 },
        .wolf => .{ .height = 1.85, .reach = 1.6 },
        .wagon => .{ .height = 2.45, .reach = 1.75 },
        .tent => .{ .height = 2.2, .reach = 1.65 },
        .campfire => .{ .height = 1.5, .reach = 0.8 },
        .smoldering_campfire => .{ .height = 0.32, .reach = 0.8 },
        .lantern_post => .{ .height = 1.85, .reach = 0.45 },
        .log_seat => .{ .height = 0.6, .reach = 0.4 },
        .sack => .{ .height = 0.8, .reach = 0.7 },
        .weapon_rack => .{ .height = 1.85, .reach = 0.95 },
        .goods_table => .{ .height = 1.4, .reach = 0.95 },
        .bedroll => .{ .height = 0.45, .reach = 0.95 },
        .hook_pole => .{ .height = 1.85, .reach = 0.42 },
        .large_tombstone => .{ .height = 1.5, .reach = 0.62 },
        .small_tombstone => .{ .height = 0.8, .reach = 0.42 },
        .crumbled_tombstone => .{ .height = 0.75, .reach = 0.85 },
        .broken_wagon => .{ .height = 1.75, .reach = 1.55 },
        .candles => .{ .height = 0.72, .reach = 0.48 },
        .melting_candles => .{ .height = 0.42, .reach = 0.52 },
        .candelabra => .{ .height = 1.45, .reach = 0.42 },
        .ritual_stand => .{ .height = 1.2, .reach = 0.78 },
    };
}

pub fn solid(piece: Piece) ?scenery.Solid {
    return switch (piece) {
        .luido => .{ .half = 0.32, .height = 1.3 },
        .wunda => .{ .half = 0.3, .height = 1.9 },
        .wolf => .{ .half = 0.27, .depth = 0.88, .height = 1.4 },
        .wagon => .{ .half = 0.7, .depth = 0.92, .height = 1.8 },
        .tent => .{ .half = 0.42, .depth = tent_depth, .height = 1.45 },
        .campfire, .smoldering_campfire => .{ .half = 0.44, .height = 0.3 },
        .lantern_post => .{ .half = 0.06, .height = 1.6 },
        .log_seat => .{ .half = 0.16, .height = 0.28 },
        .sack => .{ .half = 0.19, .height = 0.4 },
        .weapon_rack => .{ .half = 0.72, .depth = 0.22, .height = 1.15 },
        .goods_table => .{ .half = 0.7, .depth = 0.34, .height = 0.75 },
        .hook_pole => .{ .half = hook_pole.post_half, .height = 1.38 },
        .large_tombstone => .{ .half = 0.44, .depth = 0.2, .height = 1.2 },
        .small_tombstone => .{ .half = 0.24, .depth = 0.1, .height = 0.62 },
        .crumbled_tombstone => .{ .half = 0.36, .depth = 0.34, .height = 0.34 },
        .broken_wagon => .{ .half = 0.72, .depth = 0.86, .height = 0.95 },
        .candelabra => .{ .half = 0.14, .height = 1.1 },
        .ritual_stand => .{ .half = 0.6, .depth = 0.35, .height = 0.78 },
        .bedroll, .candles, .melting_candles => null,
    };
}

pub fn hidesSight(piece: Piece) bool {
    return piece == .wagon or piece == .tent;
}

const tent_depth: f32 = 1.16;

// The canvas slopes, so only the tent's ridge reaches eye height. Its eaves stop bodies.
pub fn eaves(p: placement.Placement) [2]masonry.Block {
    var blocks: [2]masonry.Block = undefined;
    const turn = masonry.Turn.of(p.yaw);
    const bottom = masonry.floor_y + p.lift;
    for (&blocks, sides) |*block, s| {
        const at = turn.apply(s * 0.72 * p.scale, 0);
        block.* = scenery.leaned(p, .{ .x = p.x + at.x, .z = p.z + at.y, .w = 0.32 * p.scale, .d = tent_depth * p.scale, .bottom = bottom, .top = bottom + 0.72 * p.scale, .turn = turn }).box;
    }
    return blocks;
}

pub fn saltOf(seed: u64, recipe: anytype) usize {
    return @as(usize, @truncate(seed % 65521)) + 257 * @as(usize, recipe.seed_variation);
}

pub fn build(piece: Piece, seed: u64, recipes: gen.Recipes, sink: anytype) void {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    switch (piece) {
        inline else => |k| {
            const recipe = @field(recipes, @tagName(k));
            const salt = saltOf(seed, recipe);
            const p = Figure{ .map = .{ .frame = Frame.turned(calc.zero, 0, 0, 0), .seed = salt }, .mesh = mesh.start(), .shadow_opacity = 1 };
            switch (k) {
                .luido => {
                    const luido = @import("luido.zig");
                    var pose = luido.Pose.of(recipe, salt);
                    if (comptime std.meta.hasMethod(@TypeOf(sink), "showsStool")) if (sink.showsStool()) {
                        pose.fetched = luido.Stool.clears;
                    };
                    pose.dress(&mesh);
                },
                .wunda => @import("wunda.zig").Pose.of(recipe, salt).dress(&mesh),
                .wolf => @import("wolf.zig").Pose.of(recipe, salt).dress(&mesh),
                .wagon => @import("wagon.zig").Pose.of(recipe, salt).dress(&mesh),
                .tent => tent(p, recipe),
                .campfire => campfire(p, recipe),
                .smoldering_campfire => smolderingCampfire(p, recipe),
                .lantern_post => lanternPost(p, recipe),
                .log_seat => logSeat(p, recipe),
                .sack => sacks(p, recipe),
                .weapon_rack => goods.weaponRack(p, recipe),
                .goods_table => goods.goodsTable(p, recipe),
                .bedroll => bedroll(p, recipe),
                .hook_pole => hook_pole.build(p, recipe),
                .large_tombstone => graves.large(p, recipe),
                .small_tombstone => graves.small(p, recipe),
                .crumbled_tombstone => graves.crumbled(p, recipe),
                .broken_wagon => broken_wagon.build(p, recipe),
                .candles => candles.candles(p, recipe, salt),
                .melting_candles => candles.meltingCandles(p, recipe, salt),
                .candelabra => candles.candelabra(p, recipe),
                .ritual_stand => candles.ritualStand(p, recipe, salt),
            }
        },
    }
    mesh.feed(sink);
}

pub fn Ink(comptime P: type) type {
    return struct {
        p: P,
        color: u24,

        const Self = @This();

        pub fn tri(s: Self, a: V, b: V, c: V, shade: f32) void {
            s.p.tri(a, b, c, paper.tintHex(s.color, shade));
        }

        pub fn quad(s: Self, a: V, b: V, c: V, d: V, shade: f32) void {
            s.p.quad(a, b, c, d, paper.tintHex(s.color, shade));
        }

        pub fn join(s: Self, a: []const V, b: []const V, shade: f32) void {
            s.p.join(a, b, paper.tintHex(s.color, shade));
        }

        pub fn fan(s: Self, center: V, edge: []const V, shade: f32) void {
            s.p.fan(center, edge, paper.tintHex(s.color, shade));
        }

        pub fn cap(s: Self, edge: []const V, shade: f32) void {
            for (edge[1 .. edge.len - 1], edge[2..]) |a, b| s.tri(edge[0], a, b, shade);
        }

        // Both ends stay open, so bury them in other geometry.
        pub fn tube(s: Self, comptime count: usize, a: V, b: V, r0: f32, r1: f32, shade: f32) void {
            const ends = openEnds(count, a, b, r0, r1);
            s.join(&ends[0], &ends[1], shade);
        }

        pub fn rod(s: Self, comptime count: usize, a: V, b: V, r0: f32, r1: f32, shade: f32) void {
            const ends = openEnds(count, a, b, r0, r1);
            s.join(&ends[0], &ends[1], shade);
            for (&ends) |*end| s.cap(end, shade);
        }

        pub fn spike(s: Self, comptime count: usize, a: V, tip: V, r: f32, shade: f32) void {
            const ends = openEnds(count, a, tip, r, r);
            s.fan(tip, &ends[0], shade);
        }
    };
}

fn openEnds(comptime count: usize, a: V, b: V, r0: f32, r1: f32) [2][count]V {
    const frame = paper.basis(b.subtract(a).normalize(), v(0, 1, 0), 0.85);
    return .{ paper.section(count, a, frame.x, frame.y, r0, r0), paper.section(count, b, frame.x, frame.y, r1, r1) };
}

pub fn ink(p: anytype, part: Part) Ink(@TypeOf(p)) {
    return .{ .p = p.painted(part), .color = part.pigment() };
}

pub fn turned(p: Figure, at: V, yaw: f32, pitch: f32, roll: f32) Figure {
    return model.framed(p, Frame.turned(at, yaw, pitch, roll));
}

// Boxes rest on something, so they have no underside.
pub fn box(i: Ink(Figure), center: V, half: V, shade: f32, salt: usize) void {
    const corners = paper.boxCorners(center, half);
    const low, const high = .{ corners.low, corners.high };
    for (0..4) |k| {
        const j = (k + 1) % 4;
        i.quad(low[k], low[j], high[j], high[k], shade * i.p.map.worn(salt + k, 0.16));
    }
    i.quad(high[0], high[1], high[2], high[3], shade * i.p.map.worn(salt + 5, 0.16));
}

pub const Turned = struct { y: f32, r: f32, part: Part, shade: f32 = 1 };

// Each row's part covers the band below it.
pub fn spun(p: Figure, comptime count: usize, rows: []const Turned, salt: usize, rough: f32) void {
    var last: [count]V = undefined;
    for (rows, 0..) |row, j| {
        const at = v(0, row.y, 0);
        const cloth = ink(p, row.part);
        var ring = paper.ring(count, at, row.r, row.r);
        for (&ring, 0..) |*pt, i| pt.* = at.lerp(pt.*, p.map.worn(salt + count * j + i, rough));
        if (j > 0) for (0..count) |i| {
            const k = (i + 1) % count;
            cloth.quad(last[i], last[k], ring[k], ring[i], row.shade * p.map.worn(salt + 40 + count * j + i, 0.15));
        };
        if (j + 1 == rows.len) cloth.cap(&ring, row.shade);
        last = ring;
    }
}

pub const Cage = struct { radius: f32 = 0.066, bars: usize = 3, hoop: bool = false };
pub const flame_drop: f32 = 0.235;

pub fn flameIn(hook: V) V {
    return hook.add(v(0, -flame_drop, 0));
}

pub fn lantern(p: Figure, hook: V, iron: Part, cage: Cage) void {
    const q = turned(p, hook, 0, 0, 0);
    const i = ink(q, iron);
    const r = cage.radius;
    i.tube(3, v(0, 0, 0), v(0, -0.07, 0), 0.01, 0.01, 1);
    const cap = paper.ring(5, v(0, -0.118, 0), r * 1.4, r * 1.4);
    i.fan(v(0, -0.05, 0), &cap, 1.05);
    i.cap(&cap, 0.8);
    const foot = [_][5]V{ paper.ring(5, v(0, -0.252, 0), r * 1.05, r * 1.05), paper.ring(5, v(0, -0.288, 0), r * 1.25, r * 1.25) };
    i.cap(&foot[0], 0.9);
    i.join(&foot[0], &foot[1], 1);
    for (0..cage.bars) |k| {
        const a = tau * @as(f32, @floatFromInt(k)) / @as(f32, @floatFromInt(cage.bars)) + 0.5;
        const out = v(r * 1.04 * @cos(a), 0, r * 1.04 * @sin(a));
        i.tube(3, out.add(v(0, -0.115, 0)), out.add(v(0, -0.255, 0)), 0.009, 0.009, 1);
    }
    if (cage.hoop) {
        const low = paper.ring(5, v(0, -0.193, 0), r * 1.12, r * 1.12);
        const high = paper.ring(5, v(0, -0.179, 0), r * 1.12, r * 1.12);
        i.join(&low, &high, 1);
    }
}

fn step(choice: anytype) f32 {
    return @as(f32, @floatFromInt(@intFromEnum(choice))) - 1;
}

const Canvas = struct {
    half: f32,
    depth: f32,
    ridge: f32,
    slack: f32,

    fn of(r: gen.Tent) Canvas {
        const size = 1 + 0.12 * step(r.size);
        return .{ .half = 1.12 * size, .depth = 1.2 * size, .ridge = 1.72 + 0.16 * step(r.pitch), .slack = 1 + 0.65 * step(r.slack) };
    }

    // Share u runs from the ridge to the ground and w from the back to the door.
    fn at(c: Canvas, s: f32, u: f32, w: f32) V {
        const span = calc.arch(w);
        const drape = calc.arch(u);
        const top = c.ridge - 0.08 * c.slack * span;
        return v(s * (c.half * (u + 0.07 * u * u) - 0.1 * c.slack * drape * (0.45 + 0.55 * span)), top * (1 - u) - 0.03 * c.slack * drape, lerp(-c.depth, c.depth, w));
    }

    fn poleFoot(c: Canvas, s: f32, end: f32) V {
        return v(s * (c.half + 0.12), 0, end * (c.depth + 0.05));
    }

    fn poleTop(c: Canvas, s: f32, end: f32) V {
        return v(-s * 0.17, c.ridge + 0.2, end * (c.depth + 0.05));
    }

    fn crossing(c: Canvas, end: f32) V {
        const foot = c.poleFoot(1, end);
        const top = c.poleTop(1, end);
        return foot.lerp(top, foot.x / (foot.x - top.x));
    }
};

const Guy = struct { from: V, peg: V };
const Guys = std.BoundedArray(Guy, 6);

fn guys(c: Canvas, r: gen.Tent) Guys {
    var ropes = Guys{};
    for (sides) |end| {
        const top = c.crossing(end);
        if (r.ropes == .two) {
            ropes.appendAssumeCapacity(.{ .from = top, .peg = v(0.04 * end, 0, end * (c.depth + 1.2)) });
        } else for (sides) |s| ropes.appendAssumeCapacity(.{ .from = top, .peg = v(s * 0.78, 0, end * (c.depth + 0.95)) });
    }
    if (r.ropes == .six) for (sides) |s| {
        const eave = c.at(s, 0.6, 0.5);
        ropes.appendAssumeCapacity(.{ .from = eave, .peg = v(s * (c.half + 0.62), 0, 0) });
    };
    return ropes;
}

fn guy(p: Figure, g: Guy, salt: usize) void {
    const rope = ink(p, .tent_rope);
    const wood = ink(p, .tent_poles);
    const away = v(g.peg.x - g.from.x, 0, g.peg.z - g.from.z).normalize();
    const head = g.peg.add(away.scale(0.05)).add(v(0, 0.15, 0));
    wood.rod(3, head, g.peg.subtract(away.scale(0.03)).add(v(0, -0.02, 0)), 0.036, 0.018, 1.25 * p.map.worn(salt, 0.2));
    const notch = head.lerp(g.peg, 0.34);
    rope.tube(3, g.from, notch, 0.018, 0.018, 1);
    rope.tube(3, notch.add(v(0, -0.024, 0)), notch.add(v(0, 0.024, 0)), 0.05, 0.05, 0.88);
}

fn tent(p: Figure, r: gen.Tent) void {
    const c = Canvas.of(r);
    const cloth = ink(p, .tent_canvas);
    const hem = ink(p, .tent_hem);
    const wood = ink(p, .tent_poles);
    const rope = ink(p, .tent_rope);
    const down = [_]f32{ 0, 0.36, 0.76, 1 };
    const run = 4;
    for (sides, 0..) |s, side| for (0..run) |k| for (0..down.len - 1) |j| {
        const w0 = @as(f32, @floatFromInt(k)) / run;
        const w1 = @as(f32, @floatFromInt(k + 1)) / run;
        const shade = (if (k % 2 == 1) @as(f32, 0.9) else 1) * p.map.worn(20 * side + 4 * k + j, 0.12);
        (if (j == 2) hem else cloth).quad(c.at(s, down[j], w0), c.at(s, down[j], w1), c.at(s, down[j + 1], w1), c.at(s, down[j + 1], w0), shade);
    };
    const tie: f32 = switch (r.door) {
        .closed => 0.03,
        .half_open => 0.52,
        .open => 1,
    };
    for (sides) |s| {
        const back = c.at(s, 0, 0);
        const low = c.at(s, 0.76, 0);
        const belly = v(0, low.y, -c.depth - 0.03);
        cloth.tri(back, low, belly, 0.9);
        hem.quad(low, c.at(s, 1, 0), v(0, 0, -c.depth), belly, 1);
        const apex = c.at(s, 0, 1);
        const shoulder = c.at(s, 0.76, 1);
        const corner = c.at(s, 1, 1);
        const fold = v(s * 0.68 * tie, 0.02, c.depth + 0.02 + 0.38 * tie);
        const lift = apex.lerp(fold, 0.74);
        cloth.tri(apex, shoulder, lift, 1);
        hem.quad(shoulder, corner, fold, lift, 1);
        for (sides) |end| wood.rod(4, c.poleFoot(s, end), c.poleTop(s, end), 0.038, 0.03, p.map.worn(60, 0.2));
    }
    const ends = [_]V{ c.crossing(-1), c.crossing(1) };
    wood.rod(4, ends[0].add(v(0, 0.03, -0.18)), ends[1].add(v(0, 0.03, 0.18)), 0.032, 0.032, 1.08);
    for (ends) |at| rope.rod(5, at.add(v(0, -0.055, 0)), at.add(v(0, 0.06, 0)), 0.072, 0.072, 0.92);
    const lines = guys(c, r);
    for (lines.constSlice(), 0..) |line, i| guy(p, line, 70 + i);
    if (r.wear != .sound) {
        const spots = [_]V{ c.at(1, 0.43, 0.63), c.at(1, 0.41, 0.77), c.at(1, 0.63, 0.79), c.at(1, 0.65, 0.61) };
        var patch: [4]V = undefined;
        for (&patch, spots) |*to, from| to.* = from.add(v(0.022, 0.018, 0));
        hem.quad(patch[0], patch[1], patch[2], patch[3], 1.15);
    }
    if (r.wear == .torn) {
        const lift = v(0.02, 0.016, 0);
        for (sides) |s| hem.tri(c.at(s, 0.3, 0.34).add(v(s * lift.x, lift.y, 0)), c.at(s, 0.55, 0.3).add(v(s * lift.x, lift.y, 0)), c.at(s, 0.6, 0.4).add(v(s * lift.x, lift.y, 0)), 0.55);
    }
    box(ink(p, .tent_hem), v(0, 0.012, 0.05), v(c.half * 0.86, 0.012, c.depth * 0.95), 0.78, 77);
    if (r.floor == .bedroll) spread(turned(p, v(0.16, 0.012, 0.2), 0.06, 0, 0), ink(p, .tent_bedding), ink(p, .tent_canvas), .{});
}

fn spread(p: Figure, blanket: Ink(Figure), lining: Ink(Figure), r: gen.Bedroll) void {
    var cover = blanket;
    cover.p.map.frame = p.map.frame;
    var under = lining;
    under.p.map.frame = p.map.frame;
    box(under, v(0, 0.045, 0), v(0.35, 0.045, 0.8), 0.8, 3);
    const rows = 4;
    const n = 4;
    const rough: f32 = switch (r.blanket) {
        .neat => 0.2,
        .folded => 0.6,
        .rumpled => 1.6,
    };
    const top: f32 = if (r.blanket == .folded) 0.12 else -0.3;
    var last: [n]V = undefined;
    for (0..rows) |k| {
        const z = lerp(0.84, top, @as(f32, @floatFromInt(k)) / (rows - 1));
        var line: [n]V = undefined;
        for (&line, 0..) |*at, i| {
            const x = lerp(-0.39, 0.39, @as(f32, @floatFromInt(i)) / (n - 1));
            const crease = 0.045 * rough * p.map.noise(140 + 5 * k + i);
            at.* = v(x, if (i == 0 or i == n - 1) 0.02 else 0.115 + crease, z + 0.05 * rough * (p.map.noise(180 + i) - 0.5));
        }
        if (k > 0) for (0..n - 1) |i| cover.quad(last[i], last[i + 1], line[i + 1], line[i], p.map.worn(200 + 5 * k + i, 0.18));
        last = line;
    }
    if (r.blanket == .folded) box(cover, v(0, 0.145, top + 0.07), v(0.38, 0.035, 0.12), 1.1, 15);
    if (r.pillow == .bundle) {
        const q = turned(p, v(0.02, 0.15, -0.6), 0.1, 0, 0);
        var bundle = under;
        bundle.p.map.frame = q.map.frame;
        const slices = [_][3]f32{ .{ -0.26, 0.055, 0.075 }, .{ -0.02, 0.095, 0.15 }, .{ 0.26, 0.055, 0.075 } };
        var ring = paper.section(5, v(slices[0][0], 0, 0), v(0, 0, 1), v(0, 1, 0), slices[0][2], slices[0][1]);
        bundle.cap(&ring, 1);
        for (slices[1..], 0..) |s, i| {
            const next = paper.section(5, v(s[0], 0, 0), v(0, 0, 1), v(0, 1, 0), s[2], s[1]);
            bundle.join(&ring, &next, p.map.worn(230 + i, 0.16));
            ring = next;
        }
        bundle.cap(&ring, 1);
    }
}

fn bedroll(p: Figure, r: gen.Bedroll) void {
    const blanket = ink(p, .bedroll_blanket);
    const lining = ink(p, .bedroll_lining);
    if (r.state == .spread) {
        const loose = ink(p, .bedroll_strap);
        for (sides) |s| {
            const line = [_]V{ v(s * 0.2, 0.05, 0.78), v(s * 0.21, 0.02, 0.88), v(s * 0.27, 0.012, 1.06) };
            for (line[0 .. line.len - 1], line[1..]) |a, b| loose.quad(a.add(v(-0.032, 0, 0)), a.add(v(0.032, 0, 0)), b.add(v(0.032, 0, 0)), b.add(v(-0.032, 0, 0)), 1);
        }
        return spread(p, blanket, lining, r);
    }
    const n = 7;
    const ends = [_]f32{ -0.37, 0.37 };
    var rims: [2][n]V = undefined;
    for (ends, &rims, 0..) |x, *rim, k| {
        rim.* = paper.section(n, v(x, 0.165, 0), v(0, 0, 1), v(0, 1, 0), 0.165, 0.16);
        for (rim, 0..) |*at, i| at.* = v(x, 0.165, 0).lerp(at.*, p.map.worn(20 * k + i, 0.08));
        const core = v(x + std.math.sign(x) * 0.012, 0.165, 0);
        lining.cap(rim, 0.9);
        const coil = paper.section(5, core.add(v(std.math.sign(x) * 0.004, 0, 0)), v(0, 0, 1), v(0, 1, 0), 0.085, 0.082);
        blanket.cap(&coil, 0.7);
    }
    for (0..n) |i| {
        const j = (i + 1) % n;
        blanket.quad(rims[0][i], rims[0][j], rims[1][j], rims[1][i], p.map.worn(50 + i, 0.18));
    }
    const strap = ink(p, .bedroll_strap);
    for ([_]f32{ -0.2, 0.2 }) |x| {
        const a = paper.section(n, v(x - 0.024, 0.165, 0), v(0, 0, 1), v(0, 1, 0), 0.178, 0.165);
        const b = paper.section(n, v(x + 0.024, 0.165, 0), v(0, 0, 1), v(0, 1, 0), 0.178, 0.165);
        strap.join(&a, &b, 1);
    }
    if (r.pillow == .bundle) box(ink(turned(p, v(0.05, 0.36, 0.01), 0.35, 0, 0), .bedroll_lining), v(0, 0, 0), v(0.2, 0.045, 0.11), 1.06, 90);
}

pub const hearth_y: f32 = 0.13;
const hook_y: f32 = 1.32;

fn fireRing(p: Figure, stones: gen.FireRing, part: Part) void {
    const rock = ink(p, part);
    const count: usize = switch (stones) {
        .sparse => 6,
        .ring => 8,
        .heavy => 9,
    };
    const bulk: f32 = if (stones == .heavy) 1.3 else 1;
    for (0..count) |i| {
        const angle = tau * (@as(f32, @floatFromInt(i)) + 0.3 * p.map.noise(i)) / @as(f32, @floatFromInt(count));
        const size = (0.115 + 0.045 * p.map.noise(i + 20)) * bulk;
        const q = turned(p, v(0.5 * @cos(angle), size * 0.55, 0.5 * @sin(angle)), angle * 1.7, 0.15 * p.map.noise(i + 7), 0);
        var stone = rock;
        stone.p.map.frame = q.map.frame;
        const waist = paper.ring(5, v(0, -0.5 * size, 0), size * 1.12, size * 0.95);
        const crown = paper.ring(5, v(0.1 * size, 0.55 * size, 0), size * 0.66, size * 0.56);
        const shade = p.map.worn(i + 31, 0.34);
        stone.join(&waist, &crown, shade);
        stone.cap(&crown, 1.08 * shade);
    }
}

fn smolderingCampfire(p: Figure, r: gen.SmolderingCampfire) void {
    fireRing(p, r.stones, .smoldering_stones);
    const ash = ink(p, .smoldering_ash);
    const wood = ink(p, .smoldering_logs);
    const ember = ink(p, .smoldering_embers);
    const rim = paper.ring(9, v(0, 0.018, 0), 0.45, 0.44);
    ash.fan(v(0, 0.075, 0), &rim, 0.85);
    for (0..9) |i| {
        const angle = calc.golden_angle * @as(f32, @floatFromInt(i));
        const at = paper.circlePoint(v(0, 0.06, 0), 0.074 * @sqrt(@as(f32, @floatFromInt(i))), angle);
        const coal = paper.ring(5, at, 0.087, 0.072);
        const peak = at.add(v(0.025 * @cos(angle), 0.05 + 0.025 * p.map.noise(50 + i), 0.025 * @sin(angle)));
        for (coal, 0..) |a, j| {
            const hot = (i + j) % 3 == 0;
            const face = if (hot) ember else wood;
            face.tri(a, peak, coal[(j + 1) % coal.len], p.map.worn(60 + 5 * i + j, 0.45));
        }
    }
    const count: usize = switch (r.logs) {
        .three => 3,
        .four => 4,
        .five => 5,
    };
    for (0..count) |i| {
        const angle = tau * (@as(f32, @floatFromInt(i)) + 0.32 * p.map.noise(110 + i)) / @as(f32, @floatFromInt(count));
        const outer = paper.circlePoint(v(0, 0.07, 0), 0.34 + 0.06 * p.map.noise(120 + i), angle);
        const inner = paper.circlePoint(v(0, 0.115, 0), 0.13 + 0.05 * p.map.noise(130 + i), angle + 0.45);
        const ends = openEnds(5, outer, inner, 0.065, 0.052);
        wood.join(&ends[0], &ends[1], p.map.worn(140 + i, 0.4));
        ash.cap(&ends[0], 0.7);
        ember.fan(inner.add(inner.subtract(outer).scale(0.16)), &ends[1], p.map.worn(150 + i, 0.32));
    }
}

fn campfire(p: Figure, r: gen.Campfire) void {
    fireRing(p, r.stones, .campfire_stones);
    const ash = paper.ring(7, v(0, 0.03, 0), 0.44, 0.44);
    ink(p, .campfire_stones).cap(&ash, 0.62);
    const log = ink(p, .campfire_logs);
    switch (r.logs) {
        .leaning => for (0..5) |i| {
            const angle = tau * @as(f32, @floatFromInt(i)) / 5 + 0.4 + 0.3 * p.map.noise(50 + i);
            const out = v(@cos(angle), 0, @sin(angle));
            log.rod(4, out.scale(0.4).add(v(0, 0.045, 0)), out.scale(0.05).add(v(0, 0.27, 0)), 0.052, 0.036, p.map.worn(60 + i, 0.3));
        },
        .crossed => for (0..3) |i| {
            const angle = std.math.pi * @as(f32, @floatFromInt(i)) / 3 + 0.3 * p.map.noise(50 + i);
            const out = v(0.42 * @cos(angle), 0, 0.42 * @sin(angle));
            const y = 0.06 + 0.035 * @as(f32, @floatFromInt(i));
            log.rod(5, out.add(v(0, y, 0)), out.negate().add(v(0, y + 0.02, 0)), 0.056, 0.05, p.map.worn(60 + i, 0.3));
        },
        .stacked => for (0..4) |i| {
            const s: f32 = if (i % 2 == 0) 0.15 else -0.15;
            const y = 0.055 + 0.09 * @as(f32, @floatFromInt(i / 2));
            const a = if (i < 2) v(-0.36, y, s) else v(s, y, -0.34);
            const b = if (i < 2) v(0.36, y, s * 0.8) else v(s * 0.8, y, 0.34);
            log.rod(5, a, b, 0.056, 0.048, p.map.worn(60 + i, 0.3));
        },
    }
    if (r.cooking == .bare) return;
    const peak = v(0, hook_y + 0.04, 0);
    const pole = ink(p, .campfire_poles);
    for (0..3) |i| {
        const angle = tau * @as(f32, @floatFromInt(i)) / 3 + 0.55;
        const out = v(@cos(angle), 0, @sin(angle));
        pole.rod(3, out.scale(0.74), peak.subtract(out.scale(0.07)).add(v(0, 0.08, 0)), 0.032, 0.025, p.map.worn(80 + i, 0.2));
    }
    if (r.cooking == .tripod) return;
    const iron = Part.campfire_iron;
    ink(p, iron).tube(3, v(0, hook_y + 0.03, 0), v(0, hook_y - 0.2, 0), 0.012, 0.012, 1);
    const kettle = turned(p, v(0, hook_y - 0.6, 0), 0, 0, 0);
    spun(kettle, 7, &.{ .{ .y = 0, .r = 0.11, .part = iron }, .{ .y = 0.09, .r = 0.195, .part = iron }, .{ .y = 0.255, .r = 0.175, .part = iron }, .{ .y = 0.225, .r = 0.14, .part = iron, .shade = 0.7 } }, 90, 0.05);
    const grip = v(0, 0.41, 0);
    for (sides) |s| ink(kettle, iron).tube(3, v(0.17 * s, 0.24, 0), grip, 0.012, 0.012, 1);
}

pub const post_hook = v(0.31, 1.68, 0);

fn lanternPost(p: Figure, r: gen.LanternPost) void {
    const wood = ink(p, .lantern_post_wood);
    const bend: f32 = if (r.post == .straight) 0 else 0.045 + 0.03 * p.map.noise(3);
    const bends = [_]V{ v(0, -0.02, 0), v(-bend, 0.62, 0.5 * bend), v(0.6 * bend, 1.18, -0.4 * bend), v(0.03, 1.74, 0) };
    const radii = [_]f32{ 0.058, 0.048, 0.043, 0.034 };
    for (0..bends.len - 1) |i| wood.tube(5, bends[i], bends[i + 1], radii[i], radii[i + 1], p.map.worn(10 + i, 0.22));
    ink(p, .lantern_post_wood).spike(5, bends[3], bends[3].add(v(0, 0.02, 0)), radii[3], 1.1);
    wood.rod(4, v(0.0, 1.57, 0), post_hook.add(v(0.03, 0.04, 0)), 0.034, 0.024, 1.08);
    if (r.post == .forked) wood.rod(4, bends[2], v(-0.2, 1.68, 0.06), 0.034, 0.014, 0.92);
    const cord = ink(p, .lantern_post_cord);
    if (r.brace != .bare) {
        const low = bends[2].lerp(bends[3], 0.18);
        const high = v(0.17, 1.645, 0);
        wood.tube(3, low, high, 0.021, 0.019, 0.9);
        if (r.brace == .bound) for ([_]V{ low, high }) |at| cord.tube(5, at.add(v(0, -0.035, 0)), at.add(v(0, 0.035, 0)), 0.056, 0.056, 1);
    }
    if (r.footing == .stones) footingStones(p, .lantern_post_cord, .{ .count = 4, .out = 0.13, .size = 0.075, .vary = 0.03, .rise = 0.8, .crown = 0.6, .seed = 30 });
    lantern(p, post_hook, .lantern_post_iron, switch (r.lantern) {
        .slim => .{ .radius = 0.056, .bars = 3 },
        .broad => .{ .radius = 0.074, .bars = 4 },
        .caged => .{ .radius = 0.074, .bars = 4, .hoop = true },
    });
}

pub const Footing = struct { count: usize, out: f32, size: f32, vary: f32, rise: f32, crown: f32, seed: usize };

pub fn footingStones(p: Figure, part: Part, f: Footing) void {
    const stone = ink(p, part);
    for (0..f.count) |i| {
        const angle = tau * calc.number(i) / calc.number(f.count) + 0.5 * p.map.noise(f.seed + i);
        const size = f.size + f.vary * p.map.noise(f.seed + 10 + i);
        const at = v(f.out * @cos(angle), 0, f.out * @sin(angle));
        const base = paper.ring(5, at.add(v(0, -0.02, 0)), size, size * 0.9);
        const crown = paper.ring(5, at.add(v(0, size * f.rise, 0)), size * f.crown, size * 0.55);
        stone.join(&base, &crown, p.map.worn(f.seed + 20 + i, 0.3));
        stone.cap(&crown, p.map.worn(f.seed + 30 + i, 0.3));
    }
}

fn logSeat(p: Figure, r: gen.LogSeat) void {
    const h = 0.38 + 0.09 * step(r.height);
    const w = 0.21 + 0.035 * step(r.width);
    const bark = Part.log_seat_bark;
    const wood = Part.log_seat_wood;
    spun(p, 7, &.{
        .{ .y = -0.02, .r = w * 1.2, .part = bark },
        .{ .y = 0.09, .r = w * 1.05, .part = bark },
        .{ .y = h - 0.01, .r = w, .part = bark },
        .{ .y = h, .r = w * 0.8, .part = bark, .shade = 1.15 },
    }, 31, 0.08);
    const face = paper.ring(7, v(0, h + 0.002, 0), w * 0.8, w * 0.8);
    ink(p, wood).cap(&face, 1);
    if (r.seat == .split) for ([_]f32{ 0.4, 2.3, 4.5 }) |angle| {
        const out = v(@cos(angle), 0, @sin(angle));
        const side = calc.leftXZ(out).scale(0.014);
        const y = v(0, h + 0.006, 0);
        ink(p, wood).tri(y, out.scale(w * 0.85).add(side).add(y), out.scale(w * 0.85).subtract(side).add(y), 0.5);
    };
    if (r.seat == .cushioned) spun(turned(p, v(0, h - 0.01, 0), 0, 0, 0), 7, &.{
        .{ .y = 0, .r = w * 0.56, .part = .log_seat_cloth, .shade = 0.8 },
        .{ .y = 0.035, .r = w * 0.62, .part = .log_seat_cloth },
        .{ .y = 0.075, .r = w * 0.46, .part = .log_seat_cloth, .shade = 1.08 },
    }, 71, 0.08);
}

fn sacks(p: Figure, r: gen.Sack) void {
    const spots = [_]V{ v(0, 0, 0), v(0.44, 0, 0.14), v(0.13, 0, 0.45) };
    for (spots[0 .. @intFromEnum(r.count) + 1], 0..) |at, i| {
        var q = turned(p, at, 1.9 * @as(f32, @floatFromInt(i)), 0.05 * p.map.noise(i), 0);
        q.map.seed += 7 * i;
        sack(q, r, .sack_cloth, .sack_cord, if (i == 0) 1 else 0.88);
    }
}

pub fn sack(p: Figure, r: gen.Sack, cloth: Part, cord: Part, size: f32) void {
    const girth = (1 + 0.13 * step(r.fill)) * size;
    const tall = (1 + 0.1 * step(r.fill)) * size;
    const body = [_]Turned{
        .{ .y = 0, .r = 0.21 * girth, .part = cloth },
        .{ .y = 0.12 * tall, .r = 0.28 * girth, .part = cloth, .shade = 0.9 },
        .{ .y = 0.31 * tall, .r = 0.25 * girth, .part = cloth },
    };
    const mouth: []const Turned = switch (r.mouth) {
        .tied => &.{ .{ .y = 0.455 * tall, .r = 0.075 * size, .part = cloth }, .{ .y = 0.505 * tall, .r = 0.075 * size, .part = cord }, .{ .y = 0.6 * tall, .r = 0.13 * size, .part = cloth, .shade = 1.08 } },
        .folded => &.{ .{ .y = 0.42 * tall, .r = 0.21 * size, .part = cloth }, .{ .y = 0.48 * tall, .r = 0.13 * size, .part = cloth, .shade = 1.08 } },
        .open => &.{ .{ .y = 0.46 * tall, .r = 0.235 * size, .part = cloth }, .{ .y = 0.4 * tall, .r = 0.18 * size, .part = cloth, .shade = 0.7 } },
    };
    var rows: [8]Turned = undefined;
    @memcpy(rows[0..body.len], &body);
    @memcpy(rows[body.len..][0..mouth.len], mouth);
    spun(p, 6, rows[0 .. body.len + mouth.len], 13, 0.2);
}

test "every generator choice of a camp piece stands on the ground inside its extents" {
    for (std.enums.values(Piece)) |piece| {
        const kind = std.meta.stringToEnum(gen.Kind, @tagName(piece)).?;
        const size = extents(piece);
        for (gen.rows(kind), 0..) |_, row| {
            var recipes = gen.Recipes{};
            for (0..12) |seed| {
                var r = scenery.Bounds{};
                build(piece, seed, recipes, &r);
                if (r.faces == 0 or r.lo.y < -0.06 or r.lo.y > 0.03 or r.hi.y > size.height or r.reach > 2 * size.reach) {
                    std.debug.print("{s} row {d}: lo {d:.3} hi {d:.3} reach {d:.3}\n", .{ @tagName(piece), row, r.lo.y, r.hi.y, r.reach });
                    return error.TestUnexpectedResult;
                }
                recipes.step(kind, row, true);
            }
        }
    }
}

test "every tent rope runs from the poles or canvas to a peg in the ground" {
    for (std.enums.values(@FieldType(gen.Tent, "ropes"))) |ropes| for (std.enums.values(@FieldType(gen.Tent, "size"))) |size| {
        const r = gen.Tent{ .ropes = ropes, .size = size };
        const c = Canvas.of(r);
        const lines = guys(c, r);
        try std.testing.expectEqual(2 * (@as(usize, @intFromEnum(ropes)) + 1), lines.len);
        for (lines.constSlice()) |line| {
            const held = @min(line.from.distance(c.crossing(1)), line.from.distance(c.crossing(-1)));
            const sewn = line.from.distance(c.at(std.math.sign(line.peg.x), 0.6, 0.5));
            try std.testing.expect(@min(held, sewn) < 0.001);
            try std.testing.expectEqual(@as(f32, 0), line.peg.y);
            try std.testing.expect(@abs(line.peg.x) > c.half or @abs(line.peg.z) > c.depth + 0.5);
        }
        for (sides) |end| try std.testing.expect(@abs(c.crossing(end).y - c.ridge) < 0.08);
    };
}

// The closest foes at play zoom set these. See the table in docs/CREATURES.md.
pub fn triangleLimit(piece: Piece) usize {
    return switch (piece) {
        .luido, .wunda => 800,
        .wolf => 900,
        .wagon => 1024,
        .tent => 360,
        .campfire, .smoldering_campfire => 280,
        .lantern_post => 200,
        .sack => 200,
        .weapon_rack, .goods_table, .hook_pole => 320,
        .log_seat, .bedroll => 96,
        .large_tombstone => 320,
        .small_tombstone => 280,
        .crumbled_tombstone => 480,
        .broken_wagon => 1024,
        .candles => 320,
        .melting_candles => 440,
        .candelabra => 760,
        .ritual_stand => 780,
    };
}

test "every camp model stays within its triangle limit at its most detailed" {
    var over = false;
    for (std.enums.values(Piece)) |piece| {
        const kind = std.meta.stringToEnum(gen.Kind, @tagName(piece)).?;
        var worst = gen.Recipes{};
        var most: usize = 0;
        for (gen.rows(kind), 0..) |_, row| {
            var trial = worst;
            for (0..8) |_| {
                var r = scenery.Bounds{};
                build(piece, 3, trial, &r);
                if (r.faces > most) {
                    most = r.faces;
                    worst = trial;
                }
                trial.step(kind, row, true);
            }
        }
        if (most <= triangleLimit(piece)) continue;
        std.debug.print("{s} has {d} triangles and may have {d}\n", .{ @tagName(piece), most, triangleLimit(piece) });
        over = true;
    }
    try std.testing.expect(!over);
}
