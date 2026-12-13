const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const masonry = @import("masonry.zig");
const paper = @import("paper.zig");
const terrain = @import("terrain.zig");
const world = @import("world.zig");
const V = rl.Vector3;
const v = V.init;

pub const half_width: f32 = 0.84;
pub const height: f32 = 2.15;
pub const reach: f32 = 1.3;
pub const vines_hp: u8 = 2;
pub const vine_fade: f32 = 0.45;
const edge_gap: f32 = 0.035;
const approach: f32 = 0.55;

pub const Site = struct {
    id: u32 = world.unplaced_id,
    kind: world.Kind,
    foot: V,
    into: V,
    half: f32,
    seed: u64,
    door_name: world.Name = .{},
    destination: world.Name = .{},
    target_door: world.Name = .{},

    pub fn point(s: Site, x: f32, y: f32, out: f32) V {
        return v(s.foot.x + s.into.z * x - s.into.x * out, s.foot.y + y, s.foot.z - s.into.x * x - s.into.z * out);
    }

    pub fn target(s: Site) V {
        return s.point(0, 0, 0.24);
    }

    pub fn landing(s: Site) V {
        return s.point(0, 0, approach);
    }

    pub fn hasVines(s: Site) bool {
        return s.kind == .vine_cave or s.kind == .cliff_vines;
    }

    pub fn hasMouth(s: Site) bool {
        return s.kind != .cliff_vines;
    }

    pub fn hasDestination(s: *const Site) bool {
        return s.destination.len != 0 or s.target_door.len != 0;
    }

    pub fn travels(s: *const Site, returnable: bool) bool {
        return s.hasMouth() and (s.hasDestination() or returnable or (s.kind != .cave_exit and s.door_name.len == 0));
    }
};

pub fn site(p: world.Placement, g: *const terrain.Ground) ?Site {
    const edge = terrain.cliffCells(p, g.hx, g.hz) orelse return null;
    const x, const z = edge.pointAt(p.x, p.z);
    const low = g.cells[edge.foot].y;
    var s = Site{
        .id = p.id,
        .kind = p.kind,
        .foot = v(x, low, z),
        .into = v(edge.dx, 0, edge.dz),
        .half = half_width,
        .seed = p.seed,
        .door_name = p.door_name,
        .destination = p.destination,
        .target_door = p.target_door,
    };
    const min_half: f32 = if (s.hasMouth()) half_width else 0.15;
    while (s.half >= min_half) : (s.half -= 0.17) {
        if (!fitsWall(s, g)) continue;
        if (s.hasMouth() and !g.supportsLanding(s.landing(), terrain.stride_reach)) return null;
        return s;
    }
    return null;
}

fn fitsWall(s: Site, g: *const terrain.Ground) bool {
    const floor = g.floor();
    for (0..9) |i| {
        const across = s.half * (@as(f32, @floatFromInt(i)) / 4 - 1);
        const front = s.point(across, 0, edge_gap);
        const back = s.point(across, 0, -edge_gap);
        if (!floor.contains(front.x, front.z) or !floor.contains(back.x, back.z)) return false;
        const a = g.sample(front.x, front.z) orelse return false;
        const b = g.sample(back.x, back.z) orelse return false;
        if (@abs(a.y - s.foot.y) > edge_gap or b.y - s.foot.y < height) return false;
    }
    return true;
}

pub const Pose = struct {
    at: Site,
    opacity: u8,
    drop: f32 = 0,
    flash: bool = false,
};

const opening = [_][3]f32{
    .{ -0.73, 0, 0.21 },    .{ -0.84, 0.38, 0.22 }, .{ -0.80, 1.14, 0.25 },
    .{ -0.52, 1.65, 0.24 }, .{ 0.01, 1.87, 0.27 },  .{ 0.53, 1.65, 0.22 },
    .{ 0.82, 1.21, 0.23 },  .{ 0.79, 0.39, 0.25 },  .{ 0.71, 0, 0.22 },
};
const rock = [_]u24{ 0x554438, 0x685648, 0x7c6751, 0x6f604c, 0x8b7459 };
const moss = [_]u24{ 0x394d27, 0x527139, 0x648649, 0x78964d, 0x92a956, 0x45642d };

fn drawPoint(s: Site, x: f32, y: f32, out: f32) V {
    const p = s.point(x, y, out);
    return v(p.x, masonry.floor_y + p.y, p.z);
}

fn tri(mesh: *paper.Mesh, color: u24, alpha: u8, a: V, b: V, c: V) void {
    mesh.tint(color, alpha);
    mesh.coveredVertex(.init(0.12, 0.13), a);
    mesh.coveredVertex(.init(0.38, 0.16), b);
    mesh.coveredVertex(.init(0.21, 0.42), c);
}

pub fn mouth(p: Pose, mesh: *paper.Mesh) void {
    const s = p.at;
    var prng = std.Random.DefaultPrng.init(s.seed);
    const rng = prng.random();
    var outer: [opening.len]V = undefined;
    var lip: [opening.len]V = undefined;
    var inner: [opening.len]V = undefined;
    for (opening, &outer, &lip, &inner) |row, *a, *b, *c| {
        const x = row[0] * s.half;
        const y = row[1];
        a.* = drawPoint(s, x * calc.between(rng, 1.06, 1.18), if (y == 0) 0 else y + calc.between(rng, 0.09, 0.22), edge_gap);
        b.* = drawPoint(s, x, y, row[2]);
        c.* = drawPoint(s, x * 0.90, y * 0.94, edge_gap * 2);
    }
    const dark = drawPoint(s, 0, 0.82, edge_gap * 1.4);
    for (0..opening.len) |i| {
        const j = (i + 1) % opening.len;
        tri(mesh, 0x080706, p.opacity, inner[i], inner[j], dark);
        if (j == 0) {
            tri(mesh, 0x3b3026, p.opacity, lip[i], lip[j], inner[j]);
            tri(mesh, 0x493a2d, p.opacity, lip[i], inner[j], inner[i]);
            continue;
        }
        tri(mesh, rock[rng.uintLessThan(usize, rock.len)], p.opacity, outer[i], outer[j], lip[j]);
        tri(mesh, rock[rng.uintLessThan(usize, rock.len)], p.opacity, outer[i], lip[j], lip[i]);
        tri(mesh, 0x3a3028, p.opacity, lip[i], lip[j], inner[j]);
        tri(mesh, 0x443a2e, p.opacity, lip[i], inner[j], inner[i]);
    }
}

pub fn vines(p: Pose, mesh: *paper.Mesh) void {
    const s = p.at;
    var prng = std.Random.DefaultPrng.init(s.seed ^ 0x76696e6573);
    const rng = prng.random();
    const cover = s.kind == .vine_cave;
    const spread = s.half * calc.between(rng, 0.79, 0.98);
    const strands: usize = if (cover) 11 else rng.intRangeAtMost(usize, 5, 9);
    const out: f32 = if (cover) 0.34 else 0.12;
    for (0..strands) |i| {
        const lane = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(strands - 1)) * 2 - 1;
        const root = lane * spread;
        const top = 1.99 - 0.36 * @abs(lane) + calc.between(rng, -0.04, 0.09);
        const end = if (cover) calc.between(rng, 0, 0.38) else calc.between(rng, 0.15, 1.12);
        const sway = @min(s.half * 0.22, calc.between(rng, 0.09, 0.20));
        const drift = calc.between(rng, -0.09, 0.10);
        var prior = drawPoint(s, root, @max(0, top - p.drop), out - 0.035);
        for (1..8) |part| {
            const t = @as(f32, @floatFromInt(part)) / 7;
            const x = std.math.clamp(root + drift * t + @sin(7 * t + lane * 2) * sway * t, -s.half, s.half);
            const y = @max(0.025, std.math.lerp(top, end, t) - p.drop);
            const depth = out + calc.between(rng, -0.04, 0.07);
            const next = drawPoint(s, x, y, depth);
            const stem = v(s.into.z * 0.028 * (1 - 0.65 * t), 0, -s.into.x * 0.028 * (1 - 0.65 * t));
            tri(mesh, 0x3d4226, p.opacity, prior.subtract(stem), prior.add(stem), next.add(stem));
            tri(mesh, 0x474a2a, p.opacity, prior.subtract(stem), next.add(stem), next.subtract(stem));
            leaf(p, mesh, rng, x, y, depth, if ((part + i) % 2 == 0) 1 else -1);
            if (cover or rng.boolean()) leaf(p, mesh, rng, x, y, depth, if ((part + i) % 2 == 0) -1 else 1);
            prior = next;
        }
    }
}

fn leaf(p: Pose, mesh: *paper.Mesh, rng: std.Random, x: f32, y: f32, depth: f32, side: f32) void {
    const s = p.at;
    const width = calc.between(rng, 0.08, 0.23) * @min(1, 0.6 + s.half);
    const slant = calc.between(rng, -0.11, 0.09);
    const a = drawPoint(s, x, y, depth);
    const b = drawPoint(s, x + side * width * 0.49, y + 0.062 + slant, depth + 0.032);
    const c = drawPoint(s, x + side * width, @max(0.025, y + slant * 1.5), depth + 0.075);
    const d = drawPoint(s, x + side * width * 0.53, @max(0.025, y - 0.073 + slant), depth + 0.025);
    const rib = drawPoint(s, x + side * width * 0.46, y + slant, depth + 0.09);
    const tint = rng.uintLessThan(usize, moss.len);
    const light = if (p.flash) 0xc2c484 else moss[tint];
    const shade = if (p.flash) 0x929958 else moss[(tint + 1) % moss.len];
    tri(mesh, light, p.opacity, a, b, rib);
    tri(mesh, light, p.opacity, b, c, rib);
    tri(mesh, shade, p.opacity, c, d, rib);
    tri(mesh, shade, p.opacity, d, a, rib);
}

test "caves need a cliff inside the active floor" {
    var map = world.World{ .floor_w = world.min_floor };
    defer map.deinit();
    const edge = map.floor_w / 2;
    terrain.paint(&map, edge, edge + terrain.cell, -1, 1.5, 1);
    const placement = world.Placement{ .kind = .cave, .x = edge - terrain.cell / 2, .z = 0.25, .yaw = 90 };
    const ground = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(ground);

    ground.buildSurface(&map);
    try std.testing.expect(site(placement, ground) == null);
    map.floor_w += 4 * terrain.cell;
    ground.buildSurface(&map);
    try std.testing.expect(site(placement, ground) != null);
}

test "a cave landing needs support at the height of its mouth" {
    var map = world.World{};
    defer map.deinit();
    terrain.paint(&map, -terrain.cell, 0, -2, 2, 1);
    terrain.paint(&map, 0, 1, -2, 2, 2);
    const placement = world.Placement{ .kind = .cave, .x = -terrain.cell / 2, .z = 0.25, .yaw = 90 };
    const ground = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(ground);
    ground.buildSurface(&map);
    try std.testing.expect(site(placement, ground) == null);

    terrain.paint(&map, -2 * terrain.cell, -terrain.cell, -2, 2, 1);
    ground.buildSurface(&map);
    try std.testing.expect(site(placement, ground) != null);
}

test "cave geometry replays a seed and carries fade opacity into shadows" {
    var a = paper.Mesh{};
    defer a.deinit();
    var b = paper.Mesh{};
    defer b.deinit();
    var pose = Pose{ .at = .{
        .kind = .vine_cave,
        .foot = v(0, 0, 0),
        .into = v(0, 0, 1),
        .half = half_width,
        .seed = 8,
        .destination = .{},
    }, .opacity = 127 };
    vines(pose, &a);
    vines(pose, &b);
    try std.testing.expect(a.vertices.items.len > 0);
    try std.testing.expect(std.meta.eql(a.vertices.items[0], b.vertices.items[0]));
    pose.at.seed = 17;
    vines(pose, b.start());
    try std.testing.expect(!std.meta.eql(a.vertices.items[0], b.vertices.items[0]));
    mouth(pose, b.start());
    try std.testing.expect(b.vertices.items.len > 0);
    for ([_][]const paper.Vertex{ a.vertices.items, b.vertices.items }) |vertices| {
        for (vertices) |vertex| {
            try std.testing.expectEqual(pose.opacity, vertex.c.a);
            try std.testing.expectEqual(paper.shadowAnchor(calc.fromByte(pose.opacity)), vertex.anchor);
        }
    }
}

test "sword swings clear vines and only cave entrances can request travel" {
    const arena = @import("arena.zig");
    const sim = @import("game.zig");
    var map = try world.loadBundled(world.cave_fixture);
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayable(&map, null);
    var g = sim.Game.fresh(area);
    try std.testing.expectEqual(@as(usize, 4), g.caves.len);
    try std.testing.expect(g.reachable(area) == null);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.cave_request == null);
    const aim = v(0, 0, -1);
    g.update(.{ .attack = true, .aim = aim }, area);
    for (0..sim.ticksOf(sim.attack_time) + 1) |_| g.update(.{}, area);
    try std.testing.expectEqual(@as(u8, 1), g.caves.constSlice()[1].hp);
    try std.testing.expect(g.reachable(area) == null);
    g.update(.{ .attack = true, .aim = aim }, area);
    for (0..sim.ticksOf(sim.attack_time) + 1) |_| g.update(.{}, area);
    const entrance = g.caves.constSlice()[1];
    try std.testing.expectEqual(@as(u8, 0), entrance.hp);
    const intermediate = entrance.vinesShown(entrance.hit.? + vine_fade / 2);
    try std.testing.expect(intermediate > 0 and intermediate < 1);
    try std.testing.expectEqual(sim.Reach{ .cave = 1 }, g.reachable(area).?);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(?usize, 1), g.cave_request);

    g.reset(area);
    g.pos = g.caves.constSlice()[2].at.landing();
    g.update(.{ .heavy = true, .aim = aim }, area);
    for (0..sim.ticksOf(sim.heavy_time) + 1) |_| g.update(.{}, area);
    try std.testing.expectEqual(@as(u8, 0), g.caves.constSlice()[2].hp);
    try std.testing.expect(g.reachable(area) == null);
}
