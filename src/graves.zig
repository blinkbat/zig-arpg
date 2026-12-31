const std = @import("std");
const V = @import("raylib").Vector3;
const v = V.init;
const calc = @import("calc.zig");
const camp = @import("camp.zig");
const gen = @import("generation.zig");
const paper = @import("paper.zig");
const Figure = @import("creature_figure.zig").Figure;
const Part = @import("wardrobe.zig").Part;
const lerp = std.math.lerp;
const tau = std.math.tau;

const Outline = std.BoundedArray([2]f32, 16);

const Slab = struct {
    edge: Outline = .{},
    // Every corner of the edge can be seen from here.
    heart: [2]f32,
    depth: f32,
    bevel: f32,
    border: f32 = 0,
    sink: f32 = 0,

    fn add(s: *Slab, x: f32, y: f32) void {
        s.edge.appendAssumeCapacity(.{ x, y });
    }

    fn arc(s: *Slab, comptime n: usize, half: f32, y: f32, rise: f32, power: f32) void {
        for (0..n) |i| {
            const a = std.math.pi * calc.number(i) / (n - 1);
            s.add(half * @cos(a), y + rise * std.math.pow(f32, @max(0, @sin(a)), power));
        }
    }

    fn inset(s: *const Slab, by: f32) Outline {
        var out = s.edge;
        const n = s.edge.len;
        for (out.slice(), 0..) |*to, i| {
            const at = s.edge.get(i);
            const a = inward(s.edge.get((i + n - 1) % n), at);
            const b = inward(at, s.edge.get((i + 1) % n));
            const reach = by / @max(0.45, 1 + a[0] * b[0] + a[1] * b[1]);
            to.* = .{ at[0] + reach * (a[0] + b[0]), at[1] + reach * (a[1] + b[1]) };
        }
        return out;
    }

    fn chip(s: *Slab, p: Figure, amount: f32, salt: usize) void {
        for (s.edge.slice(), 0..) |*at, i| {
            if (at[1] < 0.1) continue;
            const pull = amount * p.map.noise(salt + i);
            at.* = .{ lerp(at[0], s.heart[0], pull), lerp(at[1], s.heart[1], pull) };
        }
    }

    // Everything past the line is gone, leaving a broken edge.
    fn snap(s: *Slab, p: Figure, at: [2]f32, out: [2]f32, salt: usize) void {
        for (s.edge.slice(), 0..) |*q, i| {
            const past = (q[0] - at[0]) * out[0] + (q[1] - at[1]) * out[1];
            if (past <= 0) continue;
            const back = past + 0.045 * p.map.noise(salt + i);
            q.* = .{ q[0] - out[0] * back, q[1] - out[1] * back };
        }
    }

    fn build(s: *const Slab, stone: camp.Ink(Figure), salt: usize) void {
        const map = stone.p.map;
        const n = s.edge.len;
        const lip = s.inset(s.bevel);
        const shoulder = s.depth - s.bevel;
        for (0..n) |i| {
            const j = (i + 1) % n;
            const shade = map.worn(salt + i, 0.22);
            stone.quad(at3(s.edge.get(i), shoulder), at3(s.edge.get(j), shoulder), at3(s.edge.get(j), -shoulder), at3(s.edge.get(i), -shoulder), 0.94 * shade);
            stone.quad(at3(lip.get(i), s.depth), at3(lip.get(j), s.depth), at3(s.edge.get(j), shoulder), at3(s.edge.get(i), shoulder), 1.12 * shade);
            stone.quad(at3(lip.get(i), -s.depth), at3(lip.get(j), -s.depth), at3(s.edge.get(j), -shoulder), at3(s.edge.get(i), -shoulder), shade);
            stone.tri(at3(s.heart, -s.depth), at3(lip.get(i), -s.depth), at3(lip.get(j), -s.depth), 0.9 * map.worn(salt + 20 + i, 0.1));
        }
        var face = lip;
        if (s.sink > 0) {
            const frame = s.inset(s.bevel + s.border);
            for (0..n) |i| {
                const j = (i + 1) % n;
                stone.quad(at3(lip.get(i), s.depth), at3(lip.get(j), s.depth), at3(frame.get(j), s.depth), at3(frame.get(i), s.depth), map.worn(salt + 40 + i, 0.14));
                stone.quad(at3(frame.get(i), s.depth), at3(frame.get(j), s.depth), at3(frame.get(j), s.front()), at3(frame.get(i), s.front()), 0.72);
            }
            face = frame;
        }
        for (0..n) |i| stone.tri(at3(s.heart, s.front()), at3(face.get(i), s.front()), at3(face.get((i + 1) % n), s.front()), 0.9 * map.worn(salt + 60 + i, 0.09));
    }

    fn front(s: *const Slab) f32 {
        return s.depth - s.sink;
    }

    fn drape(s: *const Slab, moss: camp.Ink(Figure), covered: f32, salt: usize) void {
        const map = moss.p.map;
        const n = s.edge.len;
        for (0..n) |i| {
            const a = s.edge.get(i);
            const b = s.edge.get((i + 1) % n);
            const up = -inward(a, b)[1];
            if (up < 0.35 or map.noise(salt + i) >= covered) continue;
            const z = s.depth + 0.014;
            const crest = 0.026;
            const top = [2]V{ v(a[0], a[1] + crest, 0), v(b[0], b[1] + crest, 0) };
            const lap = [2]V{ v(a[0], a[1] + 0.004, z), v(b[0], b[1] + 0.004, z) };
            const back = [2]V{ v(a[0], a[1] - 0.02, -z), v(b[0], b[1] - 0.02, -z) };
            const shade = map.worn(salt + 20 + i, 0.24);
            moss.quad(top[0], top[1], lap[1], lap[0], 1.08 * shade);
            moss.quad(top[0], top[1], back[1], back[0], shade);
            const hang = 0.05 + 0.13 * map.noise(salt + 40 + i);
            const mid = lap[0].lerp(lap[1], 0.3 + 0.4 * map.noise(salt + 60 + i));
            moss.tri(lap[0], lap[1], mid.add(v(0, -hang, 0.006)), 0.86 * shade);
        }
    }
};

fn at3(p: [2]f32, z: f32) V {
    return v(p[0], p[1], z);
}

// The edge runs counter-clockwise seen from the front.
fn inward(a: [2]f32, b: [2]f32) [2]f32 {
    const x = b[0] - a[0];
    const y = b[1] - a[1];
    const long = @max(1e-5, @sqrt(x * x + y * y));
    return .{ -y / long, x / long };
}

fn share(moss: gen.Moss) f32 {
    return switch (moss) {
        .bare => 0,
        .patchy => 0.5,
        .overgrown => 1,
    };
}

fn tufts(p: Figure, part: Part, moss: gen.Moss, half: V, salt: usize) void {
    const count: usize = switch (moss) {
        .bare => return,
        .patchy => 4,
        .overgrown => 8,
    };
    const green = camp.ink(p, part);
    for (0..count) |i| {
        const a = calc.goldenTurn(tau * p.map.noise(salt), i);
        const size = 0.075 + 0.05 * p.map.noise(salt + 10 + i);
        const foot = v(half.x * std.math.clamp(1.3 * @cos(a), -1, 1), half.y, half.z * std.math.clamp(1.3 * @sin(a), -1, 1));
        const rim = paper.ringFrom(5, foot, size * 1.25, size, a);
        const crown = paper.ringFrom(5, foot.add(v(0, 0.55 * size, 0)), 0.7 * size, 0.6 * size, a + 0.3);
        const shade = p.map.worn(salt + 30 + i, 0.26);
        green.join(&rim, &crown, 0.88 * shade);
        green.cap(&crown, 1.08 * shade);
    }
}

fn lettering(stone: camp.Ink(Figure), left: V, wide: f32, rows: usize, gap: f32, salt: usize) void {
    const map = stone.p.map;
    const tall = 0.42 * gap;
    for (0..rows) |i| {
        const y = -gap * calc.number(i);
        const split = 0.3 + 0.4 * map.noise(salt + i);
        const end = 0.72 + 0.28 * map.noise(salt + 10 + i);
        for ([_][2]f32{ .{ 0, split - 0.05 }, .{ split + 0.05, end } }) |word| {
            const a = left.add(v(wide * word[0], y, 0));
            const b = left.add(v(wide * word[1], y, 0));
            stone.quad(a, b, b.add(v(0, -tall, 0)), a.add(v(0, -tall, 0)), 0.52);
        }
    }
}

fn emblem(stone: camp.Ink(Figure), at: V, size: f32) void {
    const disc = paper.section(8, at, v(1, 0, 0), v(0, 1, 0), 0.42 * size, 0.42 * size);
    stone.cap(&disc, 0.56);
    for (0..8) |i| {
        const a = tau * calc.number(i) / 8;
        const out = v(@cos(a), @sin(a), 0);
        const side = v(-out.y, out.x, 0).scale(0.11 * size);
        const root = at.add(out.scale(0.55 * size));
        stone.tri(root.add(side), root.subtract(side), at.add(out.scale(if (i % 2 == 0) size else 0.8 * size)), 0.56);
    }
}

const plinth = [_]struct { half: V, top: f32 }{
    .{ .half = v(0.5, 0.08, 0.25), .top = 0.11 },
    .{ .half = v(0.42, 0.06, 0.18), .top = 0.22 },
};
pub const large_height: f32 = 1.42;

pub fn large(p: Figure, r: gen.LargeTombstone) void {
    for (plinth, 0..) |step, i| {
        const block = camp.turned(p, v(0, step.top - step.half.y, 0), 0.03 * (p.map.noise(200 + i) - 0.5), 0, 0);
        camp.box(camp.ink(block, .large_tombstone_stone), calc.zero, step.half, if (i == 0) 0.86 else 1, 210 + 10 * i);
    }
    const q = camp.turned(p, v(0, plinth[1].top - 0.02, 0), 0, 0, 0.012 * (p.map.noise(205) - 0.5));
    const slab = largeSlab(p, r);
    const face = camp.ink(q, .large_tombstone_stone);
    slab.build(face, 250);
    slab.drape(camp.ink(q, .large_tombstone_moss), share(r.moss), 330);
    const z = slab.front() + 0.01;
    const middle: f32 = slab.heart[1];
    switch (r.face) {
        .blank => {},
        .lettered => if (r.shape == .cross) lettering(face, v(-0.27, middle + 0.07, z), 0.54, 2, 0.1, 400) else lettering(face, v(-0.21, middle + 0.13, z), 0.42, 5, 0.1, 400),
        .emblem => {
            emblem(face, v(0, middle + @as(f32, if (r.shape == .cross) 0 else 0.1), z), if (r.shape == .cross) 0.11 else 0.17);
            if (r.shape != .cross) lettering(face, v(-0.17, middle - 0.16, z), 0.34, 2, 0.1, 400);
        },
    }
    tufts(p, .large_tombstone_moss, r.moss, v(0.5, 0, 0.27), 420);
}

fn largeSlab(p: Figure, r: gen.LargeTombstone) Slab {
    const crown = large_height - plinth[1].top;
    var slab = Slab{ .heart = .{ 0, 0.6 * crown }, .depth = 0.105, .bevel = 0.028, .border = 0.055, .sink = 0.032 };
    const half: f32 = 0.34;
    slab.add(-half, 0);
    slab.add(half, 0);
    switch (r.shape) {
        .rounded => {
            slab.add(half, crown - 0.4);
            slab.arc(7, 0.85 * half, crown - 0.36, 0.36, 0.9);
            slab.add(-half, crown - 0.4);
        },
        .pointed => {
            slab.add(1.06 * half, crown - 0.52);
            for ([_][2]f32{ .{ 0.86, 0.3 }, .{ 0.5, 0.12 }, .{ 0, 0 }, .{ -0.5, 0.12 }, .{ -0.86, 0.3 } }) |at| slab.add(at[0] * half, crown - at[1]);
            slab.add(-1.06 * half, crown - 0.52);
        },
        .cross => {
            slab = .{ .heart = .{ 0, crown - 0.4 }, .depth = 0.1, .bevel = 0.026 };
            const trunk = 0.125;
            const arm = 0.39;
            for ([_][2]f32{ .{ -0.14, 0 }, .{ 0.14, 0 }, .{ trunk, 0.16 }, .{ trunk, crown - 0.52 }, .{ arm, crown - 0.55 }, .{ arm, crown - 0.25 }, .{ trunk, crown - 0.28 }, .{ 1.2 * trunk, crown }, .{ -1.2 * trunk, crown }, .{ -trunk, crown - 0.28 }, .{ -arm, crown - 0.25 }, .{ -arm, crown - 0.55 }, .{ -trunk, crown - 0.52 }, .{ -trunk, 0.16 } }) |at| slab.add(at[0], at[1]);
        },
    }
    slab.chip(p, if (r.wear == .sound) 0.015 else 0.055, 220);
    if (r.wear == .broken) slab.snap(p, .{ 0.17, crown - 0.13 }, .{ 0.62, 0.785 }, 240);
    return slab;
}

pub const small_height: f32 = 0.74;

pub fn small(p: Figure, r: gen.SmallTombstone) void {
    const q = camp.turned(p, v(0, -0.035, 0), 0, -0.03 * p.map.noise(1), 0.09 * (p.map.noise(2) - 0.5));
    const slab = smallSlab(p, r);
    const stone = camp.ink(q, .small_tombstone_stone);
    slab.build(stone, 50);
    slab.drape(camp.ink(q, .small_tombstone_moss), share(r.moss), 130);
    const z = slab.front() + 0.01;
    switch (r.face) {
        .blank => {},
        .lettered => lettering(stone, v(-0.13, 0.5, z), 0.26, 3, 0.09, 150),
        .emblem => emblem(stone, v(0, 0.44, z), 0.11),
    }
    tufts(p, .small_tombstone_moss, r.moss, v(0.22, 0, 0.1), 170);
}

fn smallSlab(p: Figure, r: gen.SmallTombstone) Slab {
    var slab = Slab{ .heart = .{ 0, 0.42 }, .depth = 0.07, .bevel = 0.022, .border = 0.04, .sink = 0.022 };
    const half: f32 = 0.235;
    const top = small_height;
    slab.add(-0.92 * half, 0);
    slab.add(0.92 * half, 0);
    switch (r.shape) {
        .rounded => {
            slab.add(half, top - 0.24);
            slab.arc(5, 0.84 * half, top - 0.17, 0.17, 0.9);
            slab.add(-half, top - 0.24);
        },
        .square => for ([_][2]f32{ .{ half, top - 0.07 }, .{ 0.72 * half, top }, .{ -0.72 * half, top }, .{ -half, top - 0.07 } }) |at| slab.add(at[0], at[1]),
        .notched => {
            for ([_][2]f32{ .{ half, top - 0.23 }, .{ 0.72 * half, top - 0.21 }, .{ 0.62 * half, top - 0.09 }, .{ 0, top }, .{ -0.62 * half, top - 0.09 }, .{ -0.72 * half, top - 0.21 }, .{ -half, top - 0.23 } }) |at| slab.add(at[0], at[1]);
        },
    }
    slab.chip(p, if (r.wear == .sound) 0.02 else 0.08, 10);
    if (r.wear == .broken) slab.snap(p, .{ -0.12, top - 0.09 }, .{ -0.6, 0.8 }, 30);
    return slab;
}

const crumbled_half: f32 = 0.33;

pub fn crumbled(p: Figure, r: gen.CrumbledTombstone) void {
    const stump = camp.turned(p, v(0, -0.03, -0.17), 0, -0.06, 0.05 * (p.map.noise(1) - 0.5));
    const root = stumpSlab(p, r);
    root.build(camp.ink(stump, .crumbled_tombstone_stone), 20);
    root.drape(camp.ink(stump, .crumbled_tombstone_moss), share(r.moss), 100);
    const fallen = fallenSlab(p);
    const turn = 0.5 * (p.map.noise(3) - 0.5);
    const at: struct { origin: V, yaw: f32, pitch: f32, roll: f32 } = switch (r.fallen) {
        .flat => .{ .origin = v(0.04, 0.09, 0.62), .yaw = 0.12 + turn, .pitch = 1.5, .roll = 0 },
        .leaning => .{ .origin = v(-0.05, 0.05, 0.3), .yaw = -0.14 + 0.4 * turn, .pitch = 0.62, .roll = 0.12 },
        .on_edge => .{ .origin = v(0.27, 0.33, 0.24), .yaw = -0.3 + turn, .pitch = 0.3, .roll = 1.45 },
    };
    const lying = camp.turned(p, at.origin, at.yaw, at.pitch, at.roll);
    const stone = camp.ink(lying, .crumbled_tombstone_stone);
    fallen.build(stone, 140);
    fallen.drape(camp.ink(lying, .crumbled_tombstone_moss), 0.6 * share(r.moss), 220);
    lettering(stone, v(-0.18, 0.4, fallen.front() + 0.01), 0.36, 3, 0.09, 240);
    rubble(p, r);
    tufts(camp.turned(p, v(0, 0, -0.17), 0, 0, 0), .crumbled_tombstone_moss, r.moss, v(0.32, 0, 0.13), 260);
}

fn stumpSlab(p: Figure, r: gen.CrumbledTombstone) Slab {
    var root = Slab{ .heart = .{ 0, 0.07 }, .depth = 0.095, .bevel = 0.024 };
    root.add(-crumbled_half, 0);
    root.add(crumbled_half, 0);
    const breaks: [5]f32 = switch (r.stump) {
        .low => .{ 0.2, 0.27, 0.19, 0.3, 0.24 },
        .slanted => .{ 0.2, 0.29, 0.36, 0.5, 0.56 },
        .split => .{ 0.47, 0.42, 0.25, 0.42, 0.52 },
    };
    for (breaks, 0..) |y, i| root.add(crumbled_half * (1 - 0.5 * calc.number(i)), y + 0.06 * (p.map.noise(10 + i) - 0.5));
    return root;
}

fn fallenSlab(p: Figure) Slab {
    const half = crumbled_half;
    var fallen = Slab{ .heart = .{ 0, 0.3 }, .depth = 0.085, .bevel = 0.024, .border = 0.05, .sink = 0.024 };
    for ([_][2]f32{ .{ -half, 0.09 }, .{ -0.4 * half, 0.0 }, .{ 0.15 * half, 0.08 }, .{ half, 0.03 } }) |at| fallen.add(at[0], at[1]);
    fallen.add(half, 0.32);
    fallen.arc(5, 0.86 * half, 0.36, 0.22, 0.9);
    fallen.add(-half, 0.32);
    fallen.chip(p, 0.04, 120);
    return fallen;
}

fn rubble(p: Figure, r: gen.CrumbledTombstone) void {
    const count: usize = switch (r.rubble) {
        .sparse => 4,
        .scattered => 7,
        .heaped => 11,
    };
    for (0..count) |i| {
        const a = calc.goldenTurn(0.6 + tau * p.map.noise(300), i);
        const far = 0.36 + 0.24 * p.map.noise(310 + i);
        const size = (0.05 + 0.065 * p.map.noise(330 + i)) * @as(f32, if (i < 2) 1.35 else 1);
        const chunk = camp.turned(p, v(1.05 * far * @cos(a), 0.55 * size, 0.85 * far * @sin(a)), 7 * p.map.noise(350 + i), 0.3 * (p.map.noise(370 + i) - 0.5), 0.3 * (p.map.noise(390 + i) - 0.5));
        const stone = camp.ink(chunk, .crumbled_tombstone_stone);
        const low = paper.ring(5, v(0, -0.62 * size, 0), 1.2 * size, 0.95 * size);
        const high = paper.ring(4, v(0.16 * size, 0.52 * size, 0), 0.8 * size, 0.62 * size);
        const shade = p.map.worn(410 + i, 0.24);
        for (0..5) |k| stone.tri(low[k], low[(k + 1) % 5], high[k % 4], shade * p.map.worn(430 + 5 * i + k, 0.14));
        for (0..4) |k| stone.tri(high[k], high[(k + 1) % 4], low[(k + 1) % 5], shade * p.map.worn(430 + 5 * i + k, 0.14));
        stone.cap(&high, 1.1 * shade);
    }
}

fn expectFilled(slab: Slab) !void {
    for ([_]Outline{ slab.edge, slab.inset(slab.bevel), slab.inset(slab.bevel + slab.border) }) |edge| for (edge.constSlice(), 0..) |a, i| {
        const b = edge.get((i + 1) % edge.len);
        const swept = (a[0] - slab.heart[0]) * (b[1] - slab.heart[1]) - (a[1] - slab.heart[1]) * (b[0] - slab.heart[0]);
        try std.testing.expect(swept > 0);
    };
}

test "no tombstone's face folds over itself, however worn" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for (0..64) |seed| {
        const p = Figure{ .map = .{ .frame = paper.Frame.turned(calc.zero, 0, 0, 0), .seed = seed }, .mesh = &mesh };
        for (std.enums.values(gen.StoneWear)) |wear| {
            for (std.enums.values(@FieldType(gen.LargeTombstone, "shape"))) |shape| try expectFilled(largeSlab(p, .{ .shape = shape, .wear = wear }));
            for (std.enums.values(@FieldType(gen.SmallTombstone, "shape"))) |shape| try expectFilled(smallSlab(p, .{ .shape = shape, .wear = wear }));
        }
        for (std.enums.values(@FieldType(gen.CrumbledTombstone, "stump"))) |stump| try expectFilled(stumpSlab(p, .{ .stump = stump }));
        try expectFilled(fallenSlab(p));
    }
}
