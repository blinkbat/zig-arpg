const std = @import("std");
const rl = @import("raylib");
const world = @import("world.zig");
const masonry = @import("masonry.zig");
const wardrobe = @import("wardrobe.zig");
const calc = @import("calc.zig");
const Flowers = @import("generation.zig").Flowers;
const Part = wardrobe.Part;
const Kind = world.Kind;
const V = rl.Vector3;
const v = V.init;
const vec = rl.math;
const Color = rl.Color;
const tau = std.math.tau;
const between = calc.between;
const paper = @import("paper.zig");
const shade = paper.tint;
const wreck = @import("wreck.zig");

pub const Solid = struct { half: f32, height: f32 };

pub fn solid(kind: Kind) ?Solid {
    return switch (kind) {
        .boulder => .{ .half = 0.66, .height = 1.75 },
        .rock => .{ .half = 0.38, .height = 1.0 },
        .stump => .{ .half = 0.27, .height = 0.7 },
        .crate => .{ .half = 0.27, .height = 0.54 },
        .barrel => .{ .half = 0.19, .height = 0.66 },
        else => null,
    };
}

pub fn hidesSight(kind: Kind) bool {
    return kind == .boulder;
}

// Collision, strikes and sight use this upright box at the placement's yaw and seated lift.
pub fn block(p: world.Placement) ?masonry.Block {
    return (collision(p) orelse return null).box;
}

pub fn collision(p: world.Placement) ?struct { box: masonry.Block, prism: ?masonry.Prism = null } {
    const bottom = masonry.floor_y + p.lift;
    const upright = if (p.kind == .shipwreck) wreck.block(p) else box: {
        const s = solid(p.kind) orelse return null;
        break :box masonry.Block{ .x = p.x, .z = p.z, .w = s.half * p.scale, .d = s.half * p.scale, .bottom = bottom, .top = bottom + s.height * p.scale, .turn = .of(p.yaw) };
    };
    if (p.lean == 0) return .{ .box = upright };
    const tilted = upright.tilted(.init(p.x, p.z), bottom, .degrees(p.lean, p.lean_dir));
    return .{ .box = tilted.bounds(), .prism = tilted };
}

const Extents = struct { height: f32, reach: f32 };
const stump_radius: f32 = 0.34;
const stump_root: f32 = 1.8;
const stump_foot_scale: f32 = 1.3;
const stump_height: f32 = 0.78;
const stump_rim: f32 = 0.09;

pub fn extents(kind: Kind) Extents {
    if (wreck.pieceOf(kind)) |piece| {
        const size = wreck.size(piece);
        return .{ .height = size.height, .reach = size.reach };
    }
    return switch (kind.base()) {
        .boulder => boulder_lump.extents(),
        .rock => rock_lump.extents(),
        .stump => .{ .height = stump_height + stump_rim, .reach = stump_radius * stump_root * stump_foot_scale },
        .small_rocks => .{ .height = 0.25, .reach = 0.42 },
        .tall_grass => .{ .height = 1.0, .reach = 0.3 },
        .cattails => .{ .height = 1.45, .reach = 0.3 },
        .flowers => .{ .height = 0.45, .reach = 0.24 },
        inline else => |k| if (comptime builtHere(k)) @compileError("Missing scenery extents for " ++ @tagName(k)) else unreachable,
    };
}

// `sink.face(part, a, b, c, color)` takes triangles relative to the foot, with y measured from the floor.
pub fn build(kind: Kind, seed: u64, recipe: Flowers, sink: anytype) void {
    var prng = std.Random.DefaultPrng.init(seed);
    const r = prng.random();
    if (wreck.pieceOf(kind)) |piece| return wreck.build(piece, r, sink);
    switch (kind.base()) {
        .boulder => lump(sink, r, 8, &boulder_profile, boulder_lump),
        .rock => lump(sink, r, 6, &rock_profile, rock_lump),
        .small_rocks => pebbles(sink, r),
        .stump => stump(sink, r),
        .tall_grass => tallGrass(sink, r),
        .cattails => cattails(sink, r),
        .flowers => flowers(sink, r, petalTone(seed), recipe),
        inline else => |k| if (comptime builtHere(k)) @compileError("Missing scenery build for " ++ @tagName(k)) else unreachable,
    }
}

fn builtHere(kind: Kind) bool {
    return kind.scenery() and wreck.pieceOf(kind) == null;
}

fn facet(sink: anytype, r: std.Random, part: Part, a: V, b: V, c: V) void {
    sink.face(part, a, b, c, shade(part.color(), between(r, 0.9, 1.06)));
}

const Ring = struct { h: f32, r: f32 };
const boulder_profile = [_]Ring{ .{ .h = -0.04, .r = 0.8 }, .{ .h = 0.32, .r = 1.0 }, .{ .h = 0.7, .r = 0.86 }, .{ .h = 0.93, .r = 0.48 } };
const rock_profile = [_]Ring{ .{ .h = -0.05, .r = 0.92 }, .{ .h = 0.4, .r = 1.0 }, .{ .h = 0.78, .r = 0.58 } };
const pebble_profile = [_]Ring{ .{ .h = -0.1, .r = 0.95 }, .{ .h = 0.45, .r = 1.0 } };
const Lump = struct {
    part: Part = .rock,
    center: V = v(0, 0, 0),
    radius: f32,
    height: f32,
    jag: f32,
    peak: f32,

    fn extents(l: Lump) Extents {
        return .{ .height = l.height * (1 + 0.5 * l.jag), .reach = l.radius * (1 + l.jag) };
    }
};
const boulder_lump = Lump{ .radius = 0.95, .height = solid(.boulder).?.height, .jag = 0.09, .peak = 0.12 };
const rock_lump = Lump{ .radius = 0.56, .height = solid(.rock).?.height, .jag = 0.17, .peak = 0.4 };

fn lump(sink: anytype, r: std.Random, comptime sides: usize, comptime profile: []const Ring, l: Lump) void {
    var rings: [profile.len][sides]V = undefined;
    const phase = r.float(f32) * tau;
    const step = tau / @as(f32, @floatFromInt(sides));
    for (profile, 0..) |ring, k| for (0..sides) |i| {
        const a = phase + step * (@as(f32, @floatFromInt(i)) + between(r, -0.28, 0.28));
        const radius = l.radius * ring.r * (1 + between(r, -l.jag, l.jag));
        const h = l.height * (if (k == 0) ring.h else ring.h + 0.5 * between(r, -l.jag, l.jag));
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
        if (r.boolean()) {
            facet(sink, r, l.part, a, b, c);
            facet(sink, r, l.part, a, c, d);
        } else {
            facet(sink, r, l.part, a, b, d);
            facet(sink, r, l.part, b, c, d);
        }
    };
    const crown = rings[profile.len - 1];
    for (0..sides) |i| facet(sink, r, l.part, top, crown[i], crown[(i + 1) % sides]);
    if (l.part == .rock) {
        const base = rings[0];
        const center = v(l.center.x, base[0].y, l.center.z);
        for (0..sides) |i| sink.face(l.part, center, base[(i + 1) % sides], base[i], shade(l.part.color(), 0.76));
    }
}

fn pebbles(sink: anytype, r: std.Random) void {
    const turn = r.float(f32) * tau;
    for ([_]f32{ 0.19, 0.14, 0.11 }, 0..) |size, i| {
        const a = turn + @as(f32, @floatFromInt(i)) * tau / 3.0 + between(r, -0.4, 0.4);
        const d = if (i == 0) between(r, 0, 0.08) else between(r, 0.2, 0.3);
        lump(sink, r, 5, &pebble_profile, .{ .part = .pebble, .center = v(@cos(a) * d, 0, @sin(a) * d), .radius = size, .height = size * between(r, 1.0, 1.35), .jag = 0.16, .peak = 0.3 });
    }
    for (0..3) |i| {
        const a = turn + (@as(f32, @floatFromInt(i)) + 0.5) * tau / 3.0;
        const d = between(r, 0.3, 0.4);
        lump(sink, r, 4, &pebble_profile, .{ .part = .pebble, .center = v(@cos(a) * d, 0, @sin(a) * d), .radius = 0.045, .height = 0.06, .jag = 0.2, .peak = 0.2 });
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
    const reach = lean + droop;
    const tip = vec.vector3Add(root, v(out.x * reach * height, height * (1 - droop), out.z * reach * height));
    const narrow = vec.vector3Scale(side, 0.7);
    const b0 = vec.vector3Subtract(root, side);
    const b1 = vec.vector3Add(root, side);
    const m0 = vec.vector3Subtract(mid, narrow);
    const m1 = vec.vector3Add(mid, narrow);
    sink.face(part, b0, b1, m1, color);
    sink.face(part, b0, m1, m0, color);
    sink.face(part, m0, m1, tip, color);
}

fn around(r: std.Random, reach: f32) struct { root: V, out: V } {
    const a = r.float(f32) * tau;
    const out = v(@cos(a), 0, @sin(a));
    return .{ .root = vec.vector3Scale(out, between(r, 0, reach)), .out = out };
}

fn tallGrass(sink: anytype, r: std.Random) void {
    const count = 11 + r.uintLessThan(usize, 5);
    for (0..count) |_| {
        const at = around(r, 0.12);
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
        const height = between(r, 1.1, 1.5);
        const lean = between(r, 0.02, 0.08);
        blade(sink, .reeds, at.root, at.out, lean, height, 0.025, 0, reed);
        const top = v(at.root.x + at.out.x * lean * height, 0, at.root.z + at.out.z * lean * height);
        prism(sink, r, .cattail_heads, top, height - between(r, 0.32, 0.38), height - 0.07, between(r, 0.04, 0.05));
        blade(sink, .reeds, vec.vector3Add(top, v(0, height - 0.07, 0)), at.out, 0.05, between(r, 0.08, 0.14), 0.012, 0, reed);
    }
    const leaves = 4 + r.uintLessThan(usize, 3);
    for (0..leaves) |_| {
        const at = around(r, 0.12);
        blade(sink, .reeds, at.root, at.out, between(r, 0.15, 0.35), between(r, 0.7, 1.25), 0.04, 0, shade(reed, between(r, 0.88, 1.08)));
    }
}

const petal_tones = [_]u24{ Part.petals.pigment(), 0xb9a6e0, 0xa9c6ea, 0xf2ecd8, 0xeeb4c4 };

// A stream of its own, so the tone never moves the patch's shape.
fn petalTone(seed: u64) Color {
    var prng = std.Random.DefaultPrng.init(seed +% calc.seed_mix);
    return wardrobe.hexColor(petal_tones[prng.random().uintLessThan(usize, petal_tones.len)], 255);
}

fn flowers(sink: anytype, r: std.Random, petal: Color, recipe: Flowers) void {
    const stems = 3 + r.uintLessThan(usize, 3);
    for (0..stems) |_| {
        const at = around(r, 0.07);
        const height = between(r, 0.28, 0.5);
        const lean = between(r, 0.1, 0.3);
        blade(sink, .stems, at.root, at.out, lean, height, 0.014, 0, Part.stems.color());
        const head = vec.vector3Add(at.root, v(at.out.x * lean * height, height, at.out.z * lean * height));
        bloom(sink, r, head, at.out, petal, recipe);
    }
    const leaves = 3 + r.uintLessThan(usize, 2);
    for (0..leaves) |_| {
        const at = around(r, 0.05);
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

const Bounds = struct {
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
        for (0..16) |seed| {
            var b = Bounds{};
            build(kind, seed, .{}, &b);
            try std.testing.expect(b.faces > 0 and b.finite);
            try std.testing.expect(b.lo.y > -0.2 and b.reach <= 2 * size.reach + 1.2);
            try std.testing.expect(b.hi.y <= size.height + 0.25);
            var again = Bounds{};
            build(kind, seed, .{}, &again);
            try std.testing.expectEqual(b.hi, again.hi);
        }
    }
}

test "tall grass tips rise more than they bend outward" {
    const Tips = struct {
        upright: bool = true,

        pub fn face(s: *@This(), _: Part, a: V, b: V, tip: V, _: Color) void {
            if (a.y == 0 or b.y == 0) return;
            const mid = vec.vector3Scale(vec.vector3Add(a, b), 0.5);
            const dx = tip.x - mid.x;
            const dz = tip.z - mid.z;
            s.upright = s.upright and tip.y - mid.y > @sqrt(dx * dx + dz * dz);
        }
    };
    var tips = Tips{};
    for (0..64) |seed| build(.tall_grass, seed, .{}, &tips);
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
    for (0..64) |seed| build(.flowers, seed, .{}, &petals);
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
    for ([_]Kind{ .boulder, .rock }) |kind| for (0..4) |seed| {
        shell.faces.clearRetainingCapacity();
        build(kind, seed, .{}, &shell);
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

test "a solid prop's box stands inside its mesh and no taller" {
    for (std.enums.values(Kind)) |kind| {
        const size = solid(kind) orelse continue;
        for (0..32) |seed| {
            var b = Bounds{};
            build(kind, seed, .{}, &b);
            try std.testing.expect(size.half * std.math.sqrt2 <= b.reach);
            try std.testing.expect(size.height <= b.hi.y + 0.15);
        }
    }
}
