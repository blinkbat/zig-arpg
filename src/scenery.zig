const std = @import("std");
const placement = @import("placement.zig");
const rl = @import("raylib");
const masonry = @import("masonry.zig");
const wardrobe = @import("wardrobe.zig");
const calc = @import("calc.zig");
const Flowers = @import("generation.zig").Flowers;
const Part = wardrobe.Part;
const Kind = placement.Kind;
const V = rl.Vector3;
const v = V.init;
const vec = rl.math;
const Color = rl.Color;
const tau = std.math.tau;
const between = calc.between;
const paper = @import("paper.zig");
const shade = paper.tint;
const wreck = @import("wreck.zig");
const mushroom = @import("mushroom.zig");
const remains = @import("remains.zig");
const camp = @import("camp.zig");
const ricochet = @import("ricochet_stone.zig");
const small_snag = @import("small_snag.zig");

// Depth is half the box along Z. A null depth makes the box square.
pub const Solid = struct { half: f32, height: f32, depth: ?f32 = null };

pub fn solid(kind: Kind) ?Solid {
    if (remains.pieceOf(kind)) |piece| return piece.solid();
    return switch (kind) {
        .boulder => .{ .half = 0.66, .height = 1.75 },
        .rock => .{ .half = 0.38, .height = 1.0 },
        .stalagmite => .{ .half = 0.33, .height = 2.05 },
        .rock_shelf => .{ .half = 0.58, .height = 0.96 },
        .basalt_columns => .{ .half = 0.64, .height = 1.83 },
        .basalt_column => .{ .half = 0.24, .height = 1.2 },
        .basalt_row => .{ .half = 1.1, .depth = 0.27, .height = 1.1 },
        .basalt_trio => .{ .half = 0.42, .height = 1.2 },
        .basalt_stubs => .{ .half = 0.64, .height = 0.38 },
        .crystal_spire => .{ .half = 0.32, .height = 2.3 },
        .crystal_crown => .{ .half = 0.5, .height = 1.4 },
        .crystal_cluster => .{ .half = 0.31, .height = 0.85 },
        .crystal_ridge => .{ .half = 1.02, .depth = 0.22, .height = 0.95 },
        .stump => .{ .half = 0.27, .height = 0.7 },
        .crate => .{ .half = 0.27, .height = 0.54 },
        .barrel, .explosive_barrel => .{ .half = 0.19, .height = 0.66 },
        .ricochet_stone => ricochet.solid,
        .small_snag => small_snag.solid,
        else => if (camp.pieceOf(kind)) |piece| camp.solid(piece) else mushroom.foot(kind),
    };
}

pub fn hidesSight(kind: Kind) bool {
    if (camp.pieceOf(kind)) |piece| return camp.hidesSight(piece);
    return switch (kind) {
        .boulder, .stalagmite, .rock_shelf, .basalt_columns, .basalt_column, .basalt_row, .basalt_trio, .crystal_spire, .crystal_crown => true,
        else => false,
    };
}

pub fn block(p: placement.Placement) ?masonry.Block {
    return (collision(p) orelse return null).box;
}

pub fn wings(p: placement.Placement) ?[wreck.bow_blocks]masonry.Block {
    return switch (p.kind) {
        .shipwreck => wreck.bowBlocks(p),
        .tent => camp.eaves(p),
        else => null,
    };
}

pub const Collision = struct { box: masonry.Block, prism: ?masonry.Prism = null };

pub fn leaned(p: placement.Placement, upright: masonry.Block) Collision {
    if (p.lean == 0) return .{ .box = upright };
    const tilted = upright.tilted(.init(p.x, p.z), masonry.floor_y + p.lift, .degrees(p.lean, p.lean_dir));
    return .{ .box = tilted.bounds(), .prism = tilted };
}

pub fn boxOf(p: placement.Placement, s: Solid) masonry.Block {
    const bottom = masonry.floor_y + p.lift;
    return .{ .x = p.x, .z = p.z, .w = s.half * p.scale, .d = (s.depth orelse s.half) * p.scale, .bottom = bottom, .top = bottom + s.height * p.scale, .turn = .of(p.yaw) };
}

pub fn collision(p: placement.Placement) ?Collision {
    return leaned(p, if (p.kind == .shipwreck) wreck.block(p) else boxOf(p, solid(p.kind) orelse return null));
}

pub const Extents = struct { height: f32, reach: f32 };
const stump_radius: f32 = 0.34;
const stump_root: f32 = 1.8;
const stump_foot_scale: f32 = 1.3;
const stump_height: f32 = 0.78;
const stump_rim: f32 = 0.09;

pub fn extents(kind: Kind) Extents {
    if (remains.pieceOf(kind)) |piece| return piece.extents();
    if (wreck.pieceOf(kind)) |piece| return wreck.size(piece);
    if (mushroom.grows(kind)) return mushroom.extents(kind);
    if (camp.pieceOf(kind)) |piece| return camp.extents(piece);
    return switch (kind.base()) {
        .stalagmite => .{ .height = 2.35, .reach = 0.78 },
        .rock_shelf => .{ .height = 1.16, .reach = 1.22 },
        .basalt_columns => .{ .height = 2.05, .reach = 0.95 },
        .basalt_column => .{ .height = 1.75, .reach = 0.37 },
        .basalt_row => .{ .height = 1.85, .reach = 1.22 },
        .basalt_trio => .{ .height = 1.7, .reach = 0.7 },
        .basalt_stubs => .{ .height = 0.62, .reach = 0.95 },
        .crystal_spire => .{ .height = 3.05, .reach = 0.95 },
        .crystal_crown => .{ .height = 2.05, .reach = 1.3 },
        .crystal_cluster => .{ .height = 1.15, .reach = 0.8 },
        .crystal_ridge => .{ .height = 1.7, .reach = 1.65 },
        .crystal_growth => .{ .height = 1.07, .reach = 0.77 },
        .floor_crystals => .{ .height = 0.22, .reach = 0.81 },
        .wall_crystals => .{ .height = 1.38, .reach = 0.84 },
        .boulder => widest(&boulders),
        .rock => widest(&rocks),
        .stump => .{ .height = stump_height + stump_rim, .reach = stump_radius * stump_root * stump_foot_scale },
        .small_rocks => .{ .height = 0.25, .reach = 0.42 },
        .tall_grass => .{ .height = 1.0, .reach = 0.3 },
        .cattails => .{ .height = 1.45, .reach = 0.3 },
        .flowers => .{ .height = 0.45, .reach = 0.24 },
        .ricochet_stone => ricochet.extents,
        .small_snag => small_snag.extents,
        .great_twinned_toad => .{ .height = 7.6 * @import("great_twinned_toad.zig").scale, .reach = 5 * @import("great_twinned_toad.zig").scale },
        inline else => |k| if (comptime builtHere(k)) @compileError("Missing scenery extents for " ++ @tagName(k)) else unreachable,
    };
}

// sink.face(part, a, b, c, color) uses foot-relative points with Y from the floor.
pub fn build(kind: Kind, seed: u64, round: bool, recipes: @import("generation.zig").Recipes, sink: anytype) void {
    var prng = std.Random.DefaultPrng.init(seed);
    const r = prng.random();
    if (remains.pieceOf(kind)) |piece| return remains.build(piece, wardrobe.Model.of(kind).parts(), seed, sink);
    if (wreck.pieceOf(kind)) |piece| return wreck.build(piece, wardrobe.Model.of(kind).parts(), r, sink);
    if (mushroom.grows(kind)) return mushroom.build(kind, seed, recipes, sink);
    if (camp.pieceOf(kind)) |piece| return camp.build(piece, seed, recipes, sink);
    switch (kind.base()) {
        .stalagmite, .rock_shelf, .basalt_columns, .basalt_column, .basalt_row, .basalt_trio, .basalt_stubs, .crystal_spire, .crystal_crown, .crystal_cluster, .crystal_ridge, .crystal_growth, .floor_crystals, .wall_crystals => @import("formations.zig").build(kind, r, sink),
        .boulder => boulder(sink, r, round, boulders[@intFromBool(!round)]),
        .rock => if (round) lump(sink, r, 6, &rock_profile, rocks[0]) else lump(sink, r, 6, &shard_profile, rocks[1]),
        .small_rocks => if (round) pebbles(sink, r, &pebble_profile, 0) else pebbles(sink, r, &chip_profile, 0.16),
        .stump => stump(sink, r),
        .tall_grass => tallGrass(sink, r),
        .cattails => cattails(sink, r),
        .flowers => flowers(sink, r, petalTone(seed), recipes.flowers),
        .ricochet_stone => ricochet.build(r, sink),
        .small_snag => small_snag.build(seed, recipes.small_snag, sink),
        .great_twinned_toad => @import("great_twinned_toad.zig").place(recipes.great_twinned_toad, seed, sink),
        inline else => |k| if (comptime builtHere(k)) @compileError("Missing scenery build for " ++ @tagName(k)) else unreachable,
    }
}

fn builtHere(kind: Kind) bool {
    @setEvalBranchQuota(4000);
    return kind.scenery() and remains.pieceOf(kind) == null and wreck.pieceOf(kind) == null and !mushroom.grows(kind) and camp.pieceOf(kind) == null;
}

fn facet(sink: anytype, r: std.Random, part: Part, a: V, b: V, c: V) void {
    sink.face(part, a, b, c, shade(part.color(), between(r, 0.9, 1.06)));
}

const Ring = struct { h: f32, r: f32 };
const boulder_profile = [_]Ring{ .{ .h = -0.04, .r = 0.8 }, .{ .h = 0.32, .r = 1.0 }, .{ .h = 0.7, .r = 0.86 }, .{ .h = 0.93, .r = 0.48 } };
const rock_profile = [_]Ring{ .{ .h = -0.05, .r = 0.92 }, .{ .h = 0.4, .r = 1.0 }, .{ .h = 0.78, .r = 0.58 } };
const crag_profile = [_]Ring{ .{ .h = -0.04, .r = 1.08 }, .{ .h = 0.2, .r = 1.0 }, .{ .h = 0.6, .r = 0.84 }, .{ .h = 0.9, .r = 0.54 } };
const shard_profile = [_]Ring{ .{ .h = -0.05, .r = 1.1 }, .{ .h = 0.26, .r = 0.98 }, .{ .h = 0.74, .r = 0.62 } };
const chip_profile = [_]Ring{ .{ .h = -0.1, .r = 1.08 }, .{ .h = 0.4, .r = 0.76 } };
const pebble_profile = [_]Ring{ .{ .h = -0.1, .r = 0.95 }, .{ .h = 0.45, .r = 1.0 } };
const Lump = struct {
    part: Part,
    center: V = v(0, 0, 0),
    radius: f32,
    height: f32,
    jag: f32,
    peak: f32,
    // How far the top slants and the plan narrows, as shares of the height and radius.
    tilt: f32 = 0,
    narrow: f32 = 0,
    widest: f32 = 1,
    fractures: usize = 0,
    seed: u64 = 0,

    fn fractured(l: Lump, sides: usize, i: usize) bool {
        if (l.fractures == 0) return false;
        const sector = (i + l.seed % sides) % sides;
        return sector == 0 or sector == sides / 2 or (l.fractures > 1 and sector == sides - 2);
    }

    fn extents(l: Lump) Extents {
        return .{ .height = l.height * (1 + 0.5 * l.jag + l.tilt), .reach = l.radius * l.widest * (1 + l.jag) };
    }
};
// Round first, then angular.
const boulders = [2]Lump{
    .{ .part = .boulder_rock, .radius = 0.95, .height = solid(.boulder).?.height, .jag = 0.09, .peak = 0.12 },
    .{ .part = .boulder_rock, .radius = 1.0, .height = solid(.boulder).?.height, .jag = 0.12, .peak = 0.2, .tilt = 0.12, .narrow = 0.16, .widest = crag_profile[0].r },
};
const rocks = [2]Lump{
    .{ .part = .rock, .radius = 0.56, .height = solid(.rock).?.height, .jag = 0.17, .peak = 0.4 },
    .{ .part = .rock, .radius = 0.6, .height = solid(.rock).?.height, .jag = 0.15, .peak = 0.3, .tilt = 0.14, .narrow = 0.2, .widest = shard_profile[0].r },
};

fn widest(lumps: []const Lump) Extents {
    var out = lumps[0].extents();
    for (lumps[1..]) |l| {
        const size = l.extents();
        out = .{ .height = @max(out.height, size.height), .reach = @max(out.reach, size.reach) };
    }
    return out;
}

fn lump(sink: anytype, r: std.Random, comptime sides: usize, comptime profile: []const Ring, l: Lump) void {
    var rings: [profile.len][sides]V = undefined;
    const phase = r.float(f32) * tau;
    const step = tau / @as(f32, @floatFromInt(sides));
    const slant = if (l.tilt > 0) r.float(f32) * tau else 0;
    const grain = if (l.narrow > 0) r.float(f32) * tau else 0;
    for (profile, 0..) |ring, k| for (0..sides) |i| {
        const a = phase + step * (@as(f32, @floatFromInt(i)) + between(r, -0.28, 0.28));
        const radius = l.radius * ring.r * (1 + between(r, -l.jag, l.jag)) * (1 - l.narrow * @abs(@sin(a - grain)));
        const h = l.height * (if (k == 0) ring.h else (ring.h + 0.5 * between(r, -l.jag, l.jag)) * (1 + l.tilt * @cos(a - slant)));
        rings[k][i] = v(l.center.x + @cos(a) * radius, h, l.center.z + @sin(a) * radius);
    };
    const toward = r.float(f32) * tau;
    const top = v(l.center.x + @cos(toward) * l.peak * l.radius, l.height * (1 + 0.5 * between(r, -l.jag, l.jag)), l.center.z + @sin(toward) * l.peak * l.radius);
    for (0..profile.len - 1) |k| for (0..sides) |i| {
        const j = (i + 1) % sides;
        const a = rings[k][i];
        const b = rings[k][j];
        const c = rings[k + 1][j];
        const d = rings[k + 1][i];
        const forward = r.boolean();
        if (k > 0 and l.fractured(sides, i)) {
            const low = if (k == 1) Cut.tip(if (forward) a else b) else Cut.edge(a, b, l.seed, i, 2 * k);
            const high = Cut.edge(d, c, l.seed, i, 2 * k + 2);
            const lower = shade(l.part.color(), between(r, 0.9, 1.06));
            const upper = shade(l.part.color(), between(r, 0.9, 1.06));
            if (k == 1) {
                sink.face(l.part, a, b, if (forward) c else d, lower);
                split(sink, low, high, upper, false);
            } else {
                const mid = Cut.edge(if (forward) a else d, if (forward) c else b, l.seed, i, 2 * k + 1);
                split(sink, low, mid, lower, false);
                split(sink, mid, high, upper, true);
            }
        } else if (forward) {
            facet(sink, r, l.part, a, b, c);
            facet(sink, r, l.part, a, c, d);
        } else {
            facet(sink, r, l.part, a, b, d);
            facet(sink, r, l.part, b, c, d);
        }
    };
    const crown = rings[profile.len - 1];
    for (0..sides) |i| {
        const a = crown[i];
        const b = crown[(i + 1) % sides];
        if (l.fractured(sides, i)) {
            split(sink, Cut.edge(a, b, l.seed, i, 2 * (profile.len - 1)), Cut.tip(top), shade(l.part.color(), between(r, 0.9, 1.06)), false);
        } else facet(sink, r, l.part, top, a, b);
    }
    if (l.part != .pebble) {
        const base = rings[0];
        const center = v(l.center.x, base[0].y, l.center.z);
        for (0..sides) |i| sink.face(l.part, center, base[(i + 1) % sides], base[i], shade(l.part.color(), 0.76));
    }
}

pub fn fissure(s: anytype, tip: V, left: V, right: V, pigment: Color) [2]V {
    const mix = rl.math.vector3Lerp;
    const mouth = mix(left, right, 0.37);
    const shoulder = mix(left, right, 0.405);
    const bend = mix(tip, mix(left, right, 0.62), 0.48);
    const lip = mix(bend, right, 0.022);
    const dark = shade(pigment, 0.60);
    s.triangle(tip, left, bend, pigment);
    s.triangle(left, mouth, bend, pigment);
    s.triangle(tip, bend, lip, dark);
    s.triangle(bend, mouth, shoulder, dark);
    s.triangle(bend, shoulder, lip, dark);
    s.triangle(tip, lip, right, pigment);
    s.triangle(lip, shoulder, right, pigment);
    return .{ mouth, shoulder };
}

pub const max_fissures = placement.max_brittle + 1;

pub fn fissuresShown(brittle: u8, cracks: u8) usize {
    return if (brittle == 0) 0 else max_fissures - @max(1, brittle -| cracks);
}

pub fn crackedBoulder(seed: u64, round: bool, fractures: usize, sink: anytype) void {
    var prng = std.Random.DefaultPrng.init(seed);
    var l = boulders[@intFromBool(!round)];
    l.fractures = fractures;
    l.seed = seed;
    boulder(sink, prng.random(), round, l);
}

fn boulder(sink: anytype, r: std.Random, round: bool, l: Lump) void {
    if (round) lump(sink, r, 8, &boulder_profile, l) else lump(sink, r, 7, &crag_profile, l);
}

const Cut = struct {
    left: V,
    right: V,
    a: V,
    b: V,
    root: V,

    fn tip(p: V) Cut {
        return .{ .left = p, .right = p, .a = p, .b = p, .root = p };
    }

    fn reverse(c: Cut) Cut {
        return .{ .left = c.right, .right = c.left, .a = c.b, .b = c.a, .root = c.root };
    }

    fn edge(left: V, right: V, seed: u64, sector: usize, step: usize) Cut {
        var prng = std.Random.DefaultPrng.init(seed ^ (calc.seed_mix *% (sector * 8 + step)));
        const r = prng.random();
        const at = between(r, 0.29, 0.71);
        const width = between(r, 0.036, 0.075) * (if (step == 6) @as(f32, 1.18) else 1);
        const half = @min(0.17, 0.5 * width / vec.vector3Distance(left, right));
        const center = vec.vector3Lerp(left, right, at);
        const inward = vec.vector3Normalize(v(0, 0.76, 0).subtract(center));
        return .{
            .left = left,
            .right = right,
            .a = vec.vector3Lerp(left, right, at - half),
            .b = vec.vector3Lerp(left, right, at + half),
            .root = center.add(inward.scale(width * 1.15)),
        };
    }
};

fn flank(sink: anytype, from: Cut, to: Cut, color: Color, fork: bool) void {
    const a = from.a;
    const b = to.a;
    const c = to.left;
    const d = from.left;
    const dark = shade(color, 0.43);
    if (fork and !std.meta.eql(b, c) and !std.meta.eql(a, d)) {
        const Stone = struct {
            target: @TypeOf(sink),
            pub fn triangle(s: @This(), u: V, w: V, z: V, tone: Color) void {
                s.target.face(.boulder_rock, u, w, z, tone);
            }
        };
        const mouth = fissure(Stone{ .target = sink }, c, a, b, color);
        sink.face(.boulder_rock, a, from.root, mouth[0], dark);
        sink.face(.boulder_rock, mouth[0], from.root, mouth[1], dark);
        sink.face(.boulder_rock, mouth[1], from.root, b, dark);
    } else {
        if (!std.meta.eql(b, c)) sink.face(.boulder_rock, a, b, c, color);
        if (!std.meta.eql(a, from.root)) sink.face(.boulder_rock, a, from.root, b, dark);
    }
    if (!std.meta.eql(c, d) and !std.meta.eql(a, d)) sink.face(.boulder_rock, a, c, d, color);
    if (!std.meta.eql(b, to.root)) sink.face(.boulder_rock, from.root, to.root, b, shade(color, 0.32));
}

fn split(sink: anytype, low: Cut, high: Cut, color: Color, fork: bool) void {
    if (comptime std.meta.hasMethod(@TypeOf(sink), "seam")) {
        sink.seam(low.a, low.b, high.b, high.a);
        return;
    }
    flank(sink, low, high, color, fork);
    flank(sink, high.reverse(), low.reverse(), color, false);
}

fn pebbles(sink: anytype, r: std.Random, comptime profile: []const Ring, narrow: f32) void {
    const turn = r.float(f32) * tau;
    for ([_]f32{ 0.19, 0.14, 0.11 }, 0..) |size, i| {
        const a = turn + @as(f32, @floatFromInt(i)) * tau / 3.0 + between(r, -0.4, 0.4);
        const d = if (i == 0) between(r, 0, 0.08) else between(r, 0.2, 0.3);
        lump(sink, r, 5, profile, .{ .part = .pebble, .center = paper.circlePoint(v(0, 0, 0), d, a), .radius = size, .height = size * between(r, 1.0, 1.35), .jag = 0.16, .peak = 0.3, .narrow = narrow });
    }
    for (0..3) |i| {
        const a = turn + (@as(f32, @floatFromInt(i)) + 0.5) * tau / 3.0;
        const d = between(r, 0.3, 0.4);
        lump(sink, r, 4, profile, .{ .part = .pebble, .center = paper.circlePoint(v(0, 0, 0), d, a), .radius = 0.045, .height = 0.06, .jag = 0.2, .peak = 0.2, .narrow = narrow });
    }
}

fn stump(sink: anytype, r: std.Random) void {
    const sides = 9;
    const radius = stump_radius;
    const height = between(r, 0.6, stump_height);
    var roots: [4]f32 = undefined;
    for (&roots) |*a| a.* = r.float(f32) * tau;
    var foot: [sides]V = undefined;
    var flare: [sides]V = undefined;
    var body: [sides]V = undefined;
    var rim: [sides]V = undefined;
    var inner: [sides]V = undefined;
    const phase = r.float(f32) * tau;
    for (0..sides) |i| {
        const a = phase + tau * (@as(f32, @floatFromInt(i)) + between(r, -0.2, 0.2)) / sides;
        const out = v(@cos(a), 0, @sin(a));
        var root: f32 = 1;
        for (roots) |angle| if (@abs(calc.wrapAngle(a - angle)) < 0.35) {
            root = stump_root;
        };
        const lip = height + between(r, -0.06, stump_rim);
        foot[i] = vec.vector3Add(vec.vector3Scale(out, radius * root * between(r, 1.15, stump_foot_scale)), v(0, -0.04, 0));
        flare[i] = vec.vector3Add(vec.vector3Scale(out, radius * between(r, 1.05, 1.15)), v(0, 0.14, 0));
        body[i] = vec.vector3Add(vec.vector3Scale(out, radius * between(r, 0.96, 1.02)), v(0, height * 0.6, 0));
        rim[i] = vec.vector3Add(vec.vector3Scale(out, radius * between(r, 0.95, 1.0)), v(0, lip, 0));
        inner[i] = vec.vector3Add(vec.vector3Scale(out, radius * 0.8), v(0, lip - 0.015, 0));
    }
    for ([_][]const V{ &foot, &flare, &body }, [_][]const V{ &flare, &body, &rim }) |low, high| {
        for (0..sides) |i| {
            const j = (i + 1) % sides;
            facet(sink, r, .stump_bark, low[i], low[j], high[j]);
            facet(sink, r, .stump_bark, low[i], high[j], high[i]);
        }
    }
    const heart = v(between(r, -0.04, 0.04), height - 0.03, between(r, -0.04, 0.04));
    for (0..sides) |i| {
        const j = (i + 1) % sides;
        facet(sink, r, .stump_bark, rim[i], rim[j], inner[j]);
        facet(sink, r, .stump_bark, rim[i], inner[j], inner[i]);
        facet(sink, r, .heartwood, heart, inner[i], inner[j]);
    }
}

fn blade(sink: anytype, part: Part, root: V, out: V, lean: f32, height: f32, width: f32, droop: f32, color: Color) void {
    const side = vec.vector3Scale(calc.leftXZ(out), width / 2);
    const mid = vec.vector3Add(root, v(out.x * lean * height * 0.35, height * 0.55, out.z * lean * height * 0.35));
    const tip = bladeTip(root, out, lean, height, droop);
    const narrow = vec.vector3Scale(side, 0.7);
    const b0 = vec.vector3Subtract(root, side);
    const b1 = vec.vector3Add(root, side);
    const m0 = vec.vector3Subtract(mid, narrow);
    const m1 = vec.vector3Add(mid, narrow);
    sink.face(part, b0, b1, m1, color);
    sink.face(part, b0, m1, m0, color);
    sink.face(part, m0, m1, tip, color);
}

fn bladeTip(root: V, out: V, lean: f32, height: f32, droop: f32) V {
    const reach = lean + droop;
    return vec.vector3Add(root, v(out.x * reach * height, height * (1 - droop), out.z * reach * height));
}

fn around(r: std.Random, reach: f32) struct { root: V, out: V } {
    const a = r.float(f32) * tau;
    const out = v(@cos(a), 0, @sin(a));
    return .{ .root = vec.vector3Scale(out, between(r, 0, reach)), .out = out };
}

pub fn stand(sink: anytype, root: V) void {
    if (comptime std.meta.hasMethod(@TypeOf(sink), "stand")) sink.stand(root);
}

fn tallGrass(sink: anytype, r: std.Random) void {
    const count = 11 + r.uintLessThan(usize, 5);
    for (0..count) |_| {
        const at = around(r, 0.12);
        stand(sink, at.root);
        const droop: f32 = if (r.float(f32) < 0.2) between(r, 0.03, 0.08) else 0;
        blade(sink, .tall_blades, at.root, at.out, between(r, 0.08, 0.25), between(r, 0.55, 1.15), between(r, 0.035, 0.06), droop, shade(Part.tall_blades.color(), between(r, 0.85, 1.1)));
    }
}

fn prism(sink: anytype, r: std.Random, part: Part, center: V, low: f32, high: f32, radius: f32) void {
    const sides = 6;
    const bottom = paper.ringFrom(sides, v(center.x, low, center.z), radius, radius, 0);
    const top = paper.ringFrom(sides, v(center.x, high, center.z), radius, radius, 0);
    const lid = v(center.x, high + radius * 0.6, center.z);
    const base = v(center.x, low - radius * 0.6, center.z);
    for (0..sides) |i| {
        const j = (i + 1) % sides;
        facet(sink, r, part, bottom[i], bottom[j], top[j]);
        facet(sink, r, part, bottom[i], top[j], top[i]);
        facet(sink, r, part, lid, top[i], top[j]);
        facet(sink, r, part, base, bottom[j], bottom[i]);
    }
}

fn cattails(sink: anytype, r: std.Random) void {
    const stalks = 2 + r.uintLessThan(usize, 2);
    const reed = Part.reeds.color();
    for (0..stalks) |_| {
        const at = around(r, 0.1);
        stand(sink, at.root);
        const height = between(r, 1.1, 1.5);
        const lean = between(r, 0.02, 0.08);
        blade(sink, .reeds, at.root, at.out, lean, height, 0.025, 0, reed);
        const top = bladeTip(at.root, at.out, lean, height, 0);
        prism(sink, r, .cattail_heads, top, height - between(r, 0.32, 0.38), height - 0.07, between(r, 0.04, 0.05));
        blade(sink, .reeds, v(top.x, height - 0.07, top.z), at.out, 0.05, between(r, 0.08, 0.14), 0.012, 0, reed);
    }
    const leaves = 4 + r.uintLessThan(usize, 3);
    for (0..leaves) |_| {
        const at = around(r, 0.12);
        stand(sink, at.root);
        blade(sink, .reeds, at.root, at.out, between(r, 0.15, 0.35), between(r, 0.7, 1.25), 0.04, 0, shade(reed, between(r, 0.88, 1.08)));
    }
}

const petal_tones = [_]u24{ Part.petals.pigment(), 0xb9a6e0, 0xa9c6ea, 0xf2ecd8, 0xeeb4c4 };

// Separate stream so tone never changes patch shape.
fn petalTone(seed: u64) Color {
    var prng = std.Random.DefaultPrng.init(seed +% calc.seed_mix);
    return wardrobe.hexColor(petal_tones[prng.random().uintLessThan(usize, petal_tones.len)], 255);
}

fn flowers(sink: anytype, r: std.Random, petal: Color, recipe: Flowers) void {
    const stems = 3 + r.uintLessThan(usize, 3);
    for (0..stems) |_| {
        const at = around(r, 0.07);
        stand(sink, at.root);
        const height = between(r, 0.28, 0.5);
        const lean = between(r, 0.1, 0.3);
        blade(sink, .stems, at.root, at.out, lean, height, 0.014, 0, Part.stems.color());
        const head = bladeTip(at.root, at.out, lean, height, 0);
        bloom(sink, r, head, at.out, petal, recipe);
    }
    const leaves = 3 + r.uintLessThan(usize, 2);
    for (0..leaves) |_| {
        const at = around(r, 0.05);
        stand(sink, at.root);
        blade(sink, .stems, at.root, at.out, 0.6, between(r, 0.12, 0.2), 0.05, 0.1, shade(Part.stems.color(), between(r, 0.9, 1.1)));
    }
}

fn bloom(sink: anytype, r: std.Random, center: V, out: V, petal: Color, recipe: Flowers) void {
    const petals = 5;
    const normal = vec.vector3Normalize(paper.along(v(0, 1, 0), out, 0.5));
    const u = calc.leftXZ(out);
    const w = vec.vector3CrossProduct(normal, u);
    const scale: f32 = switch (recipe.bloom_size) {
        .small => 0.75,
        .medium => 1,
        .large => 1.4,
    };
    const length = between(r, 0.05, 0.07) * scale;
    const turn = r.float(f32) * tau;
    for (0..petals) |i| {
        const a = turn + tau * @as(f32, @floatFromInt(i)) / petals;
        const dir = vec.vector3Add(vec.vector3Scale(u, @cos(a)), vec.vector3Scale(w, @sin(a)));
        const side = vec.vector3Add(vec.vector3Scale(u, -@sin(a)), vec.vector3Scale(w, @cos(a)));
        const outer = paper.along(center, dir, length);
        const left = paper.along(paper.along(center, dir, length * 0.55), side, length * 0.38);
        const right = paper.along(paper.along(center, dir, length * 0.55), side, -length * 0.38);
        switch (recipe.petal_shape) {
            .pointed => {
                sink.face(.petals, center, left, outer, petal);
                sink.face(.petals, center, outer, right, petal);
            },
            .rounded, .notched => {
                const rim = paper.along(center, dir, length * 0.92);
                const shoulder = vec.vector3Scale(side, length * 0.31);
                const lobe_l = vec.vector3Add(rim, shoulder);
                const lobe_r = vec.vector3Subtract(rim, shoulder);
                const middle = if (recipe.petal_shape == .rounded) outer else paper.along(center, dir, length * 0.65);
                sink.face(.petals, center, left, lobe_l, petal);
                sink.face(.petals, center, lobe_l, middle, petal);
                sink.face(.petals, center, middle, lobe_r, petal);
                sink.face(.petals, center, lobe_r, right, petal);
            },
        }
    }
    const eye = paper.along(center, normal, 0.008);
    for (0..petals) |i| {
        const a = turn + tau * (@as(f32, @floatFromInt(i)) + 0.5) / petals;
        const b = turn + tau * (@as(f32, @floatFromInt(i)) + 1.5) / petals;
        const pa = paper.along(eye, vec.vector3Add(vec.vector3Scale(u, @cos(a)), vec.vector3Scale(w, @sin(a))), length * 0.22);
        const pb = paper.along(eye, vec.vector3Add(vec.vector3Scale(u, @cos(b)), vec.vector3Scale(w, @sin(b))), length * 0.22);
        sink.face(.petals, eye, pa, pb, shade(petal, 0.5));
    }
}

pub const Bounds = struct {
    lo: V = v(std.math.inf(f32), std.math.inf(f32), std.math.inf(f32)),
    hi: V = v(-std.math.inf(f32), -std.math.inf(f32), -std.math.inf(f32)),
    reach: f32 = 0,
    faces: usize = 0,
    finite: bool = true,

    pub fn face(b: *Bounds, _: Part, p: V, q: V, s: V, _: Color) void {
        b.faces += 1;
        for ([_]V{ p, q, s }) |x| {
            b.finite = b.finite and std.math.isFinite(x.x) and std.math.isFinite(x.y) and std.math.isFinite(x.z);
            b.lo = vec.vector3Min(b.lo, x);
            b.hi = vec.vector3Max(b.hi, x);
            b.reach = @max(b.reach, calc.lengthXZ(x));
        }
    }
};

test "every scenery kind has a seeded mesh that stays near its foot" {
    for (std.enums.values(Kind)) |kind| {
        if (!kind.scenery()) continue;
        const size = extents(kind);
        for ([_]bool{ true, false }) |round| for (0..16) |seed| {
            var b = Bounds{};
            build(kind, seed, round, .{}, &b);
            try std.testing.expect(b.faces > 0 and b.finite);
            try std.testing.expect(b.lo.y > -0.2 and b.reach <= 2 * size.reach + 1.2);
            try std.testing.expect(b.hi.y <= size.height + 0.25);
            var again = Bounds{};
            build(kind, seed, round, .{}, &again);
            try std.testing.expectEqual(b.hi, again.hi);
        };
    }
}

test "tall grass tips rise more than they bend outward" {
    const Tips = struct {
        upright: bool = true,

        pub fn face(s: *@This(), _: Part, a: V, b: V, tip: V, _: Color) void {
            if (a.y == 0 or b.y == 0) return;
            const mid = vec.vector3Scale(vec.vector3Add(a, b), 0.5);
            s.upright = s.upright and tip.y - mid.y > calc.distXZ(tip, mid);
        }
    };
    var tips = Tips{};
    for (0..64) |seed| build(.tall_grass, seed, false, .{}, &tips);
    try std.testing.expect(tips.upright);
}

test "placed flowers bloom in every petal tone across seeds" {
    const Petals = struct {
        seen: [petal_tones.len]bool = @splat(false),

        pub fn face(s: *@This(), part: Part, _: V, _: V, _: V, c: Color) void {
            if (part != .petals) return;
            for (petal_tones, &s.seen) |tone, *seen| {
                if (std.meta.eql(c, wardrobe.hexColor(tone, 255))) seen.* = true;
            }
        }
    };
    var petals = Petals{};
    for (0..64) |seed| build(.flowers, seed, false, .{}, &petals);
    for (petals.seen) |seen| try std.testing.expect(seen);
}

test "solid rock meshes have two opposing faces at every edge" {
    const Shell = struct {
        faces: std.ArrayList([3]V) = std.ArrayList([3]V).init(std.testing.allocator),

        pub fn face(s: *@This(), _: Part, a: V, b: V, c: V, _: Color) void {
            s.faces.append(.{ a, b, c }) catch @panic("out of memory");
        }
    };
    var shell = Shell{};
    defer shell.faces.deinit();
    for ([_]Kind{ .boulder, .rock, .stalagmite, .rock_shelf, .basalt_columns, .basalt_trio, .crystal_spire, .crystal_crown, .crystal_cluster, .crystal_ridge, .crystal_growth, .floor_crystals, .wall_crystals }) |kind| for ([_]bool{ true, false }) |round| for (0..4) |seed| for (0..if (kind == .boulder) @as(usize, 3) else 1) |cuts| {
        shell.faces.clearRetainingCapacity();
        if (cuts == 0) build(kind, seed, round, .{}, &shell) else crackedBoulder(seed, round, cuts, &shell);
        try std.testing.expect(shell.faces.items.len > 0);
        for (shell.faces.items) |triangle| for (triangle, 0..) |a, i| {
            const b = triangle[(i + 1) % triangle.len];
            var reverse: usize = 0;
            for (shell.faces.items) |other| for (other, 0..) |c, j| {
                reverse += @intFromBool(std.meta.eql(b, c) and std.meta.eql(a, other[(j + 1) % other.len]));
            };
            try std.testing.expectEqual(@as(usize, 1), reverse);
        };
    };
}

test "a rock shows one more fissure for every hit it has taken and all but one before it breaks" {
    try std.testing.expectEqual(@as(usize, 0), fissuresShown(0, 0));
    for (1..placement.max_brittle + 1) |brittle| {
        const hits: u8 = @intCast(brittle);
        for (0..hits) |cracks| try std.testing.expectEqual(fissuresShown(hits, 0) + cracks, fissuresShown(hits, @intCast(cracks)));
        try std.testing.expectEqual(@as(usize, max_fissures - 1), fissuresShown(hits, hits - 1));
    }
}

test "boulder cuts recess the root below both lips of the original edge" {
    const inside = v(0, 0.76, 0);
    for (0..32) |seed| {
        const cut = Cut.edge(v(0, 1.5, 0.6), v(0.4, 1.6, 0.3), seed, 2, 6);
        try std.testing.expect(vec.vector3Distance(cut.root, inside) < @min(vec.vector3Distance(cut.a, inside), vec.vector3Distance(cut.b, inside)));
    }
}

test "a solid prop's box stands inside its mesh and no taller" {
    for (std.enums.values(Kind)) |kind| {
        const size = solid(kind) orelse continue;
        for ([_]bool{ true, false }) |round| for (0..32) |seed| {
            var b = Bounds{};
            build(kind, seed, round, .{}, &b);
            try std.testing.expect(std.math.hypot(size.half, size.depth orelse size.half) <= b.reach);
            try std.testing.expect(size.height <= b.hi.y + 0.15);
        };
    }
}

test "angular rocks are widest nearer the ground than round ones" {
    const Girth = struct {
        most: V = v(0, 0, 0),

        pub fn face(s: *@This(), _: Part, a: V, b: V, c: V, _: Color) void {
            for ([_]V{ a, b, c }) |p| if (calc.lengthXZ(p) > calc.lengthXZ(s.most)) {
                s.most = p;
            };
        }
    };
    for ([_]Kind{ .boulder, .rock }) |kind| {
        var height = [2]f32{ 0, 0 };
        for (&height, [_]bool{ true, false }) |*total, round| for (0..64) |seed| {
            var girth = Girth{};
            build(kind, seed, round, .{}, &girth);
            total.* += @max(0, girth.most.y);
        };
        try std.testing.expect(height[1] < 0.5 * height[0]);
    }
}
