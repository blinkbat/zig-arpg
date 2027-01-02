const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const game = @import("game.zig");
const model = @import("creature_figure.zig");
const paper = @import("paper.zig");
const vision = @import("vision.zig");
const wardrobe = @import("wardrobe.zig");
const fissure = @import("fissure.zig");

const V = rl.Vector3;
const v = V.init;
const lerp = std.math.lerp;
const number = calc.number;
const tone = paper.tintHex;
const Fissure = fissure.Fissure;

const earth = wardrobe.Part.cliff;
const lift: f32 = 0.018;
const bank_reach: f32 = 0.35;
const steepest_bank: f32 = 0.7;

const Ring = fissure.Ring;
const Glows = std.BoundedArray(paper.Glow, @max(Ring.max_segments, Fissure.max_points) / Molten.light_stride + 1);

const Molten = struct {
    const edge = [2]u24{ 0x6b2a26, 0xe8481a };
    const core = [2]u24{ 0x9c3a20, 0xffc75c };
    const light: u24 = 0xff7c34;
    const light_stride = 4;
    const light_height: f32 = 0.22;
    const light_reach: f32 = 2.1;
    const light_power: f32 = 0.9;

    fn heat(open: f32, clock: f32, seed: usize) f32 {
        const beat = 1 + 0.10 * @sin(clock * 6.1 + std.math.tau * calc.scatter(seed));
        return std.math.clamp(calc.ease(open, 0, 0.6) * beat, 0, 1);
    }

    fn glow(at: V, hot: f32) paper.Glow {
        return .{ .at = at.add(v(0, light_height, 0)), .color = light, .power = light_power * hot, .reach = light_reach, .halo = 0, .casts = true };
    }
};

const Node = struct { at: V, across: V, bank: f32, open: f32, taper: f32 = 1, hot: f32, shown: f32 };

const Section = struct {
    heart: V,
    across: V,
    wide: f32,

    fn edge(s: Section, out: f32) V {
        return s.heart.add(s.across.scale(out * s.wide));
    }

    fn lip(s: Section, side: f32, out: f32, rise: f32) V {
        return s.heart.add(s.across.scale(side * (s.wide + out))).add(v(0, rise, 0));
    }
};

const Crack = struct {
    nodes: []const Node,
    closed: bool,
    steps: usize,
    seed: usize,

    const width = [2]f32{ 0.028, 0.082 };
    const jag: f32 = 0.085;
    const vein: f32 = 0.56;
    const branch_odds: f32 = 0.38;
    const branch_length = [2]f32{ 0.34, 0.95 };
    const branch_joints = 3;
    const crumb_odds: f32 = 0.55;

    const Place = struct { node: Node, slope: f32, along: V, section: Section };

    fn roll(c: Crack, n: usize, salt: usize) f32 {
        return calc.scatter(c.seed + 17 * n + 1009 * salt);
    }

    fn between(c: Crack, n: usize, salt: usize, range: [2]f32) f32 {
        return lerp(range[0], range[1], c.roll(n, salt));
    }

    fn place(c: Crack, at: usize) Place {
        const loop = c.nodes.len * c.steps;
        const n = if (c.closed) at % loop else at;
        const i = n / c.steps;
        const a = c.nodes[i];
        const b = c.nodes[if (c.closed) (i + 1) % c.nodes.len else @min(i + 1, c.nodes.len - 1)];
        const t = number(n % c.steps) / number(c.steps);
        var node = a;
        node.at = a.at.lerp(b.at, t);
        node.across = calc.dirXZ(calc.zero, a.across.lerp(b.across, t));
        inline for (.{ "bank", "open", "taper", "hot" }) |name| @field(node, name) = lerp(@field(a, name), @field(b, name), t);
        node.shown = @min(a.shown, b.shown);
        const run = calc.distXZ(a.at, b.at);
        const stray = jag * (2 * c.roll(n, 1) - 1) * node.taper;
        const heart = node.at.add(node.across.scale(stray)).add(v(0, lift + node.bank * stray, 0));
        return .{
            .node = node,
            .slope = if (run > 0) std.math.clamp((b.at.y - a.at.y) / run, -steepest_bank, steepest_bank) else 0,
            .along = calc.dirXZ(a.at, b.at),
            .section = .{ .heart = heart, .across = node.across, .wide = node.open * node.taper * c.between(n, 2, width) },
        };
    }

    fn draw(c: Crack, mesh: *paper.Mesh) void {
        if (c.nodes.len < 2) return;
        const segments = c.steps * if (c.closed) c.nodes.len else c.nodes.len - 1;
        var last = c.place(0);
        for (0..segments) |n| {
            const next = c.place(n + 1);
            defer last = next;
            const shown = @min(last.node.shown, next.node.shown);
            if (shown <= 0 or last.node.open <= 0) continue;
            const fig = model.Figure{ .mesh = mesh, .map = .{ .frame = .level, .seed = c.seed, .facet_contrast = 0.7 }, .shadow_opacity = shown };
            seam(fig, last.section, next.section, last.node.hot, n);
            c.rim(fig.painted(earth), last, next, n);
            if (c.roll(n, 3) < branch_odds) c.branch(fig, last, n);
        }
    }

    fn seam(fig: model.Figure, a: Section, b: Section, hot: f32, seed: usize) void {
        const lit = fig.banded(wardrobe.eye_glow_band);
        const edge_tone = tone(wardrobe.blendHex(Molten.edge[0], Molten.edge[1], hot), fig.map.worn(seed, 0.2));
        const core_tone = tone(wardrobe.blendHex(Molten.core[0], Molten.core[1], hot), fig.map.worn(seed + 1, 0.1));
        level(lit, a.edge(-1), a.edge(-vein), b.edge(-vein), b.edge(-1), edge_tone);
        level(lit, a.edge(-vein), a.edge(vein), b.edge(vein), b.edge(-vein), core_tone);
        level(lit, a.edge(vein), a.edge(1), b.edge(1), b.edge(vein), edge_tone);
    }

    fn rim(c: Crack, fig: model.Figure, a: Place, b: Place, n: usize) void {
        const pigment = earth.pigment();
        for ([_]f32{ -1, 1 }, 0..) |side, k| {
            const salt = 10 * (k + 1);
            const near = c.lipAt(a, n, side, salt);
            const far = c.lipAt(b, n + 1, side, salt);
            const shade = c.between(n, salt + 2, .{ 0.72, 1.02 });
            level(fig, a.section.edge(side), near[0], far[0], b.section.edge(side), tone(pigment, 0.62 * shade));
            level(fig, near[0], near[1], far[1], far[0], tone(pigment, shade));
            if (c.roll(n, salt + 3) < crumb_odds) c.crumb(fig, a, n, side, salt);
        }
    }

    fn lipAt(c: Crack, p: Place, at: usize, side: f32, salt: usize) [2]V {
        const n = if (c.closed) at % (c.nodes.len * c.steps) else at;
        const grown = p.node.open * p.node.taper;
        const out = grown * c.between(n, salt, .{ 0.025, 0.06 });
        const foot = out + grown * c.between(n, salt + 1, .{ 0.03, 0.12 });
        return .{
            p.section.lip(side, out, grown * 0.035 + p.node.bank * side * out),
            p.section.lip(side, foot, p.node.bank * side * foot - 2 * lift),
        };
    }

    fn crumb(c: Crack, fig: model.Figure, p: Place, n: usize, side: f32, salt: usize) void {
        const size = p.node.open * p.node.taper * c.between(n, salt + 4, .{ 0.03, 0.085 });
        if (size < 0.01) return;
        const out = side * c.between(n, salt + 5, .{ 0.12, 0.34 });
        const at = p.section.heart.add(p.section.across.scale(out)).add(v(0, p.node.bank * out - lift, 0));
        const turn = std.math.tau * c.roll(n, salt + 6);
        const tip = at.add(v(0.25 * size, 1.05 * size, 0));
        var foot: [4]V = undefined;
        for (&foot, 0..) |*corner, i| corner.* = at.add(calc.heading(turn + std.math.tau * number(i) / foot.len, 0).scale(size * c.between(n + i, salt + 7, .{ 0.8, 1.3 })));
        for (foot, 0..) |corner, i| level(fig, corner, foot[(i + 1) % foot.len], tip, tip, tone(earth.pigment(), c.between(n + i, salt + 8, .{ 0.66, 1.08 })));
    }

    fn branch(c: Crack, fig: model.Figure, p: Place, n: usize) void {
        const side: f32 = if (c.roll(n, 4) < 0.5) -1 else 1;
        const heading = calc.dirXZ(calc.zero, p.node.across.scale(side).add(p.along.scale(1.5 * (c.roll(n, 5) - 0.5))));
        const across = calc.rightXZ(heading);
        const reach = p.node.open * p.node.taper * c.between(n, 6, branch_length);
        if (reach < 0.02) return;
        var last = Section{ .heart = p.section.heart, .across = across, .wide = 0.75 * p.section.wide };
        for (1..branch_joints + 1) |k| {
            const t = number(k) / branch_joints;
            const stray = 0.7 * jag * (2 * c.roll(n + k, 7) - 1);
            const offset = heading.scale(reach * t).add(across.scale(stray));
            const climb = p.node.bank * calc.dotXZ(offset, p.node.across) + p.slope * calc.dotXZ(offset, p.along);
            const next = Section{ .heart = p.section.heart.add(offset).add(v(0, climb, 0)), .across = across, .wide = 0.75 * p.section.wide * (1 - t) };
            seam(fig, last, next, p.node.hot * (1 - 0.45 * t), n + 3 * k);
            last = next;
        }
    }
};

fn level(fig: model.Figure, a: V, b: V, c: V, d: V, color: u24) void {
    for ([_][3]V{ .{ a, b, c }, .{ a, c, d } }) |corner| {
        const facing = corner[1].subtract(corner[0]).crossProduct(corner[2].subtract(corner[0])).y;
        if (facing > 0) fig.tri(corner[0], corner[1], corner[2], color) else if (facing < 0) fig.tri(corner[0], corner[2], corner[1], color);
    }
}

fn bankAt(at: V, across: V, area: *const arena.Arena) f32 {
    const high = area.walkingPoint(calc.offsetXZ(at, across, bank_reach));
    const low = area.walkingPoint(calc.offsetXZ(at, across, -bank_reach));
    return std.math.clamp((high.y - low.y) / (2 * bank_reach), -steepest_bank, steepest_bank);
}

const RingPose = struct {
    ring: Ring,
    clock: f32 = 0,
    heights: [Ring.max_segments]f32 = @splat(0),
    banks: [Ring.max_segments]f32 = @splat(0),
    shown: [Ring.max_segments]f32 = @splat(0),

    fn node(p: *const RingPose, i: usize) Node {
        const r = p.ring;
        const open = r.opening();
        const dir = r.direction(i);
        return .{
            .at = calc.offsetXZ(v(r.center.x, p.heights[i], r.center.z), dir, r.radius(i)),
            .across = dir,
            .bank = p.banks[i],
            .open = open,
            .hot = Molten.heat(open, p.clock, r.seed + i),
            .shown = p.shown[i],
        };
    }

    fn append(p: *const RingPose, mesh: *paper.Mesh) void {
        var nodes: [Ring.max_segments]Node = undefined;
        for (nodes[0..p.ring.count()], 0..) |*n, i| n.* = p.node(i);
        (Crack{ .nodes = nodes[0..p.ring.count()], .closed = true, .steps = 3, .seed = p.ring.seed }).draw(mesh);
    }
};

const LinePose = struct {
    crack: Fissure,
    shown: [Fissure.max_points]f32 = @splat(0),
    clock: f32 = 0,
    banks: [Fissure.max_points]f32 = @splat(0),

    fn node(p: *const LinePose, i: usize) Node {
        const c = &p.crack;
        const along = Fissure.alongAt(i);
        const reach = Fissure.alongAt(c.points.len - 1);
        const open = c.open(along);
        return .{
            .at = c.points.constSlice()[i],
            .across = calc.rightXZ(c.dir),
            .bank = p.banks[i],
            .open = open,
            .taper = calc.ease(along, -0.35, 0.5) * (1 - 0.9 * calc.ease(along, reach - 1.1, reach)),
            .hot = Molten.heat(open, p.clock, c.seed + i),
            .shown = p.shown[i],
        };
    }

    fn append(p: *const LinePose, mesh: *paper.Mesh) void {
        var nodes: [Fissure.max_points]Node = undefined;
        for (nodes[0..p.crack.points.len], 0..) |*n, i| n.* = p.node(i);
        (Crack{ .nodes = nodes[0..p.crack.points.len], .closed = false, .steps = 2, .seed = p.crack.seed }).draw(mesh);
    }
};

pub const Pose = union(enum) {
    line: LinePose,
    ring: RingPose,

    pub fn append(pose: Pose, mesh: *paper.Mesh) void {
        switch (pose) {
            inline else => |*p| p.append(mesh),
        }
    }

    pub fn glows(pose: *const Pose) Glows {
        var out = Glows{};
        switch (pose.*) {
            inline else => |*p| {
                const count = if (@TypeOf(p.*) == RingPose) p.ring.count() else p.crack.points.len;
                var i: usize = 0;
                while (i < count) : (i += Molten.light_stride) {
                    const n = p.node(i);
                    const hot = n.hot * n.shown;
                    if (hot > 0) out.appendAssumeCapacity(Molten.glow(n.at, hot));
                }
            },
        }
        return out;
    }
};

test "ring shadows follow sight while the surface shader handles color coverage" {
    var pose = RingPose{ .ring = .{ .center = calc.zero, .index = 0, .impact = 50, .ticks = 60, .seed = 17 } };
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]f32{ 0, 0.5, 1, 0.5, 0 }) |opacity| {
        @memset(&pose.shown, opacity);
        pose.append(mesh.start());
        try std.testing.expectEqual(opacity > 0, mesh.vertices.items.len > 0);
        for (mesh.vertices.items) |vertex| {
            try std.testing.expectEqual(255, vertex.c.a);
            try std.testing.expectEqual(paper.shadowAnchor(opacity), vertex.anchor);
        }
    }
}

test "open cracks glow along their length, light the ground and go dark with sight" {
    var ring = RingPose{ .ring = .{ .center = calc.zero, .index = Ring.radii.len - 1, .impact = 50, .ticks = 60, .seed = 17 } };
    var crack = Fissure{ .dir = v(0, 0, 1), .front = calc.zero, .seed = 9, .reached = fissure.length, .halted = 0.2 };
    for (0..Fissure.max_points) |i| crack.points.appendAssumeCapacity(v(0, 0, Fissure.alongAt(i)));
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]f32{ 0, 0.5, 1 }) |shown| {
        @memset(&ring.shown, shown);
        for ([_]Pose{ .{ .ring = ring }, .{ .line = .{ .crack = crack, .shown = @splat(shown) } } }) |pose| {
            const lights = pose.glows();
            pose.append(mesh.start());
            var lit: usize = 0;
            for (mesh.vertices.items) |vertex| {
                if (wardrobe.bandAt(vertex.uv.x) != wardrobe.eye_glow_band) continue;
                try std.testing.expectEqual(wardrobe.own_glow, vertex.uv.y);
                lit += 1;
            }
            try std.testing.expectEqual(shown > 0, lights.len > 0);
            try std.testing.expectEqual(shown > 0, lit > 0);
            for (lights.constSlice()) |glow| try std.testing.expect(glow.casts and glow.power <= Molten.light_power * shown + 1e-5);
        }
    }
    ring.ring.ticks = ring.ring.impact + 1000;
    try std.testing.expectEqual(0, (Pose{ .ring = ring }).glows().len);
}

pub const Poses = [fissure.capacity * (1 + Ring.radii.len)]?Pose;

pub fn posesOf(g: *const game.Game, fade: ?*const vision.TerrainFade, area: *arena.Arena) Poses {
    var out: Poses = @splat(null);
    for (g.fissures.constSlice(), out[0..g.fissures.len]) |crack, *pose| {
        var line = LinePose{ .crack = crack, .clock = g.time };
        var visible = false;
        for (crack.points.constSlice(), 0..) |at, i| {
            line.shown[i] = g.vision.renderOpacity(g.pos, at, fade, area);
            if (line.shown[i] <= 0) continue;
            line.banks[i] = bankAt(at, calc.rightXZ(crack.dir), area);
            visible = true;
        }
        if (visible) pose.* = .{ .line = line };
    }
    for (g.fissure_rings.constSlice(), 0..) |r, slot| {
        if (r.opening() <= 0) continue;
        var ring = RingPose{ .ring = r, .clock = g.time };
        var visible = false;
        for (0..r.count()) |i| {
            if (!r.clear.isSet(i)) continue;
            const at = r.point(i, area);
            ring.heights[i] = at.y;
            ring.banks[i] = bankAt(at, r.direction(i), area);
            ring.shown[i] = g.vision.renderOpacity(g.pos, at, fade, area);
            visible = visible or ring.shown[i] > 0;
        }
        if (visible) out[g.fissures.len + slot] = .{ .ring = ring };
    }
    return out;
}

test "a straight fissure glows inside the lantern pool even when both ends are hidden" {
    const area = try @import("game_fixture.zig").arenaWith(&.{});
    defer area.destroy();
    var g = game.Game.with(.{ .pos = calc.zero }, area);
    defer g.deinit();
    g.vision.setPhase(vision.midnight, null);
    const half = fissure.length / 2;
    var crack = Fissure{ .dir = v(1, 0, 0), .front = v(half, 0, 5), .seed = 9, .reached = fissure.length, .halted = 0.2 };
    for (0..Fissure.max_points) |i| {
        const along = Fissure.alongAt(i);
        if (along > fissure.length) break;
        try crack.points.append(v(along - half, 0, 5));
    }
    try g.fissures.append(crack);
    const poses = posesOf(&g, null, area);
    try std.testing.expect(poses[0] != null);
    const line = &poses[0].?.line;
    try std.testing.expectEqual(0, line.shown[0]);
    try std.testing.expectEqual(0, line.shown[crack.points.len - 1]);
    const glows = poses[0].?.glows();
    try std.testing.expect(glows.len > 0);
    for (glows.constSlice()) |glow| try std.testing.expect(calc.distXZ(g.pos, glow.at) < vision.lantern_radius);
    g.pos.z = -4;
    try std.testing.expect(posesOf(&g, null, area)[0] == null);
}
