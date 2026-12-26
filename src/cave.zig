const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_names = @import("map_names.zig");
const map_placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const wardrobe = @import("wardrobe.zig");
const rl = @import("raylib");
const calc = @import("calc.zig");
const masonry = @import("masonry.zig");
const paper = @import("paper.zig");
const terrain = @import("terrain.zig");
const world = @import("world.zig");
const hero_action = @import("hero_action.zig");
const interaction = @import("interaction.zig");
const sim_time = @import("sim_time.zig");
const V = rl.Vector3;
const v = V.init;

pub const half_width = map_placement.cave_half_width;
pub const height: f32 = 2.15;
pub const reach: f32 = 1.3;
pub const cliff_vines_hp: u8 = 2;
pub const vine_cave_hp: u8 = 1;
pub const vine_fade: f32 = 0.45;
const edge_gap: f32 = 0.035;
const approach: f32 = 0.55;
const recess_depth: f32 = 0.42;
const rim_inset: f32 = 0.89;
const throat_shift: f32 = 0.08;
const throat_shade: f32 = 0.47;

pub fn vinesHp(kind: map_placement.Kind) u8 {
    return switch (kind) {
        .vine_cave => vine_cave_hp,
        .cliff_vines => cliff_vines_hp,
        else => 0,
    };
}

fn framePoint(foot: V, into: V, x: f32, y: f32, out: f32) V {
    const right = calc.rightXZ(into);
    return v(foot.x + right.x * x - into.x * out, foot.y + y, foot.z + right.z * x - into.z * out);
}

pub const Cave = struct {
    at: Site,
    hp: u8,
    hit: ?f32 = null,
    returnable: bool = false,

    pub fn init(at: Site) Cave {
        return .{ .at = at, .hp = vinesHp(at.kind) };
    }

    pub fn age(c: Cave, time: f32) f32 {
        return if (c.hit) |hit| @max(0, time - hit) else std.math.inf(f32);
    }

    pub fn vinesShown(c: Cave, time: f32) f32 {
        if (!c.at.hasVines()) return 0;
        if (c.hp != 0) return 1;
        return 1 - calc.ease(c.age(time), 0, vine_fade);
    }
};

pub const Site = struct {
    id: u32 = map_placement.unplaced_id,
    kind: map_placement.Kind,
    foot: V,
    into: V,
    half: f32,
    seed: u64,
    fitting: wardrobe.Fitting = .{},
    door_name: map_names.Name = map_names.no_name,
    destination: map_names.Name = map_names.no_name,
    target_door: map_names.Name = map_names.no_name,

    pub fn point(s: Site, x: f32, y: f32, out: f32) V {
        return framePoint(s.foot, s.into, x, y, out);
    }

    pub fn across(s: Site, p: V) f32 {
        return calc.dotXZ(p.subtract(s.foot), calc.rightXZ(s.into));
    }

    fn wallFog(s: Site, p: V) rl.Vector2 {
        const at = s.point(s.across(p), 0, edge_gap);
        return .init(at.x, at.z);
    }

    pub fn target(s: Site) V {
        return s.point(0, 0, 0.24);
    }

    pub fn landing(s: Site) V {
        return s.point(0, 0, approach);
    }

    pub fn hasVines(s: Site) bool {
        return vinesHp(s.kind) > 0;
    }

    pub fn hasMouth(s: Site) bool {
        return s.kind.has(.door_name);
    }

    pub fn openingCut(s: Site) OpeningCut {
        return .{ .foot = s.foot, .into = s.into, .half = s.half };
    }

    pub fn hasDestination(s: *const Site) bool {
        return s.destination.len != 0 or s.target_door.len != 0;
    }

    pub fn travels(s: *const Site, returnable: bool) bool {
        return s.hasMouth() and (s.hasDestination() or returnable or (s.kind != .cave_exit and s.door_name.len == 0));
    }
};

pub fn site(p: map_placement.Placement, g: *const terrain.Ground) ?Site {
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
    shadow_opacity: u8 = 255,
    drop: f32 = 0,
    flash: bool = false,
};

pub fn preview(p: Pose, mesh: *paper.Mesh) void {
    if (p.at.kind != .cliff_vines) mouth(p, mesh);
    vines(p, mesh);
}

const opening = [_]struct { x: f32, y: f32, out: f32, rim: u24, recess: u24 }{
    .{ .x = -0.73, .y = 0, .out = 0.21, .rim = 0x63523f, .recess = 0x3c3329 },
    .{ .x = -0.84, .y = 0.38, .out = 0.22, .rim = 0x594938, .recess = 0x352c25 },
    .{ .x = -0.80, .y = 1.14, .out = 0.25, .rim = 0x473a2e, .recess = 0x28221e },
    .{ .x = -0.52, .y = 1.65, .out = 0.24, .rim = 0x3c322a, .recess = 0x221e1b },
    .{ .x = 0.01, .y = 1.87, .out = 0.27, .rim = 0x362d25, .recess = 0x1e1b18 },
    .{ .x = 0.53, .y = 1.65, .out = 0.22, .rim = 0x3b3129, .recess = 0x231e1a },
    .{ .x = 0.82, .y = 1.21, .out = 0.23, .rim = 0x45382c, .recess = 0x2b241e },
    .{ .x = 0.79, .y = 0.39, .out = 0.25, .rim = 0x504233, .recess = 0x312a23 },
    .{ .x = 0.71, .y = 0, .out = 0.22, .rim = 0x5e4e3b, .recess = 0x393027 },
};

pub const OpeningCut = struct {
    foot: V,
    into: V,
    half: f32,

    pub const vertex_count = opening.len;

    pub fn rim(cut: OpeningCut, out: f32) [vertex_count]V {
        var points: [vertex_count]V = undefined;
        for (opening, &points) |row, *point| {
            const x = row.x * cut.half * rim_inset;
            point.* = framePoint(cut.foot, cut.into, x, row.y * rim_inset + 0.025, out);
            point.y += masonry.floor_y;
        }
        return points;
    }
};

const rock = [_]u24{ 0x554438, 0x685648, 0x7c6751, 0x6f604c, 0x8b7459 };
const vine_colors = [_]u24{ 0x687653, 0x787e56, 0x6c704b, 0x837d56 };

const VineSprig = struct {
    path: [4][2]f32,
    leaves: [3]f32,
};

const cave_sprigs = [_]VineSprig{
    .{ .path = .{ .{ -0.58, 1.84 }, .{ -0.66, 1.45 }, .{ -0.45, 0.91 }, .{ -0.54, 0.33 } }, .leaves = .{ 0.83, -1, 0.72 } },
    .{ .path = .{ .{ -0.18, 2.05 }, .{ -0.15, 1.54 }, .{ 0.16, 0.97 }, .{ 0.04, 0.20 } }, .leaves = .{ 1, -1, 0.86 } },
    .{ .path = .{ .{ 0.63, 1.77 }, .{ 0.49, 1.43 }, .{ 0.27, 1.18 }, .{ -0.16, 0.94 } }, .leaves = .{ 0.85, -0.93, 0 } },
    .{ .path = .{ .{ 0.39, 1.96 }, .{ 0.66, 1.49 }, .{ 0.49, 0.85 }, .{ 0.62, 0.15 } }, .leaves = .{ 0.8, -1, -0.87 } },
    .{ .path = .{ .{ -0.76, 1.60 }, .{ -0.32, 1.35 }, .{ -0.08, 0.86 }, .{ 0.44, 0.52 } }, .leaves = .{ -0.85, 1, -0.83 } },
    .{ .path = .{ .{ 0.03, 2.07 }, .{ -0.29, 1.52 }, .{ -0.22, 0.76 }, .{ -0.29, 0.06 } }, .leaves = .{ 1, -0.91, 0.87 } },
    .{ .path = .{ .{ 0.79, 1.48 }, .{ 0.71, 1.03 }, .{ 0.33, 0.58 }, .{ -0.19, 0.38 } }, .leaves = .{ -0.87, 1, -0.96 } },
    .{ .path = .{ .{ 0.23, 2.04 }, .{ 0.33, 1.60 }, .{ 0.29, 1.06 }, .{ 0.38, 0.12 } }, .leaves = .{ -1, 0.91, -0.84 } },
    .{ .path = .{ .{ -0.75, 1.41 }, .{ -0.58, 1.04 }, .{ -0.75, 0.54 }, .{ -0.49, 0.09 } }, .leaves = .{ 0.91, 0.85, 0.88 } },
};

const cliff_sprigs = [_]VineSprig{
    .{ .path = .{ .{ -0.35, 1.96 }, .{ -0.45, 1.56 }, .{ -0.23, 1.08 }, .{ -0.34, 0.55 } }, .leaves = .{ -0.81, 1, -0.74 } },
    .{ .path = .{ .{ -0.17, 1.92 }, .{ 0.19, 1.71 }, .{ 0.30, 1.37 }, .{ 0.63, 1.15 } }, .leaves = .{ 0.9, -1, 0 } },
};

fn drawPoint(s: Site, x: f32, y: f32, out: f32) V {
    const p = s.point(x, y, out);
    return v(p.x, masonry.floor_y + p.y, p.z);
}

fn tri(mesh: *paper.Mesh, color: u24, p: Pose, band: wardrobe.Band, a: V, b: V, c: V) void {
    facet(mesh, p, band, .{ a, b, c }, @splat(color));
}

fn facet(mesh: *paper.Mesh, p: Pose, band: wardrobe.Band, points: [3]V, colors: [3]u24) void {
    const uv = [3]rl.Vector2{ .init(0.12, 0.13), .init(0.38, 0.16), .init(0.21, 0.42) };
    for (points, colors, uv) |point, color, texcoord| {
        mesh.tint(color, p.opacity);
        mesh.foggedVertex(.init(wardrobe.bandOffset(band) + texcoord.x, texcoord.y), point, p.at.wallFog(point), p.shadow_opacity);
    }
}

pub fn mouth(p: Pose, mesh: *paper.Mesh) void {
    const s = p.at;
    const band = s.fitting.band(.cave_stone);
    var prng = std.Random.DefaultPrng.init(s.seed);
    const rng = prng.random();
    var outer: [opening.len]V = undefined;
    var lip: [opening.len]V = undefined;
    const placed = s.id != map_placement.unplaced_id;
    const inner = s.openingCut().rim(if (placed) 0 else 0.13);
    const back = if (placed) -recess_depth else edge_gap;
    var throat: [opening.len]V = undefined;
    for (opening, &outer, &lip, &throat) |row, *a, *b, *d| {
        const x = row.x * s.half;
        a.* = drawPoint(s, x * calc.between(rng, 1.06, 1.18), if (row.y == 0) 0 else row.y + calc.between(rng, 0.09, 0.22), edge_gap);
        b.* = drawPoint(s, x, row.y, row.out);
        d.* = drawPoint(s, x * 0.58 + s.half * throat_shift, row.y * 0.62 + 0.10, back);
    }
    const dark = drawPoint(s, s.half * throat_shift, 0.61, back);
    for (opening, 0..) |row, i| {
        const j = (i + 1) % opening.len;
        const next = opening[j];
        if (j != 0) {
            tri(mesh, rock[rng.uintLessThan(usize, rock.len)], p, band, outer[i], outer[j], lip[j]);
            tri(mesh, rock[rng.uintLessThan(usize, rock.len)], p, band, outer[i], lip[j], lip[i]);
        }
        const shade = paper.tintHex(row.recess, throat_shade);
        const next_shade = paper.tintHex(next.recess, throat_shade);
        facet(mesh, p, band, .{ lip[i], lip[j], inner[j] }, .{ row.rim, next.rim, next.recess });
        facet(mesh, p, band, .{ lip[i], inner[j], inner[i] }, .{ row.rim, next.recess, row.recess });
        facet(mesh, p, band, .{ inner[i], inner[j], throat[j] }, .{ row.recess, next.recess, next_shade });
        facet(mesh, p, band, .{ inner[i], throat[j], throat[i] }, .{ row.recess, next_shade, shade });
        facet(mesh, p, band, .{ throat[i], throat[j], dark }, .{ shade, next_shade, 0x0c0b0a });
    }
}

pub fn vines(p: Pose, mesh: *paper.Mesh) void {
    const s = p.at;
    var prng = std.Random.DefaultPrng.init(s.seed ^ 0x76696e6573);
    const rng = prng.random();
    const cover = s.kind == .vine_cave;
    const band = if (p.flash) 0 else s.fitting.band(if (cover) .door_vines else .cliff_vine_leaves);
    const sprigs: []const VineSprig = if (cover) &cave_sprigs else &cliff_sprigs;
    const hand: f32 = if (rng.boolean()) 1 else -1;
    const width_scale = s.half / half_width;
    const offset = calc.between(rng, -0.12, 0.12);
    const stem_color: u24 = if (p.flash) 0x93805a else 0x4f4835;
    for (sprigs, 0..) |sprig, i| {
        const out = (if (cover) @as(f32, 0.32) else 0.065) + @as(f32, @floatFromInt(i % 4)) * 0.025;
        const length = calc.between(rng, 0.88, 1.06);
        const sides = [_]f32{ 0.039, 0.029, 0.018, 0.005 };
        var spine: [sprig.path.len]V = undefined;
        for (&spine, sprig.path, [_]f32{ 0, 0.045, 0.032, 0.012 }) |*point, node, bow| {
            point.* = v(
                s.half * hand * (node[0] + offset + calc.between(rng, -0.11, 0.11)),
                sprig.path[0][1] + (node[1] - sprig.path[0][1]) * length - p.drop,
                out + bow,
            );
        }
        for (sprig.leaves, 0..) |side, j| {
            const root = spine[j];
            const tip = spine[j + 1];
            const a = v(sides[j] * width_scale, 0, 0);
            const b = v(sides[j + 1] * width_scale, 0, 0);
            tri(mesh, stem_color, p, band, vinePoint(s, root.subtract(a)), vinePoint(s, root.add(a)), vinePoint(s, tip.add(b)));
            tri(mesh, stem_color, p, band, vinePoint(s, root.subtract(a)), vinePoint(s, tip.add(b)), vinePoint(s, tip.subtract(b)));
            if (side == 0) continue;
            const t = calc.between(rng, 0.25, 0.68);
            const base = root.add(tip.subtract(root).scale(t));
            leaf(p, mesh, rng, base, hand * side, width_scale, band);
        }
    }
}

fn vinePoint(s: Site, local: V) V {
    return drawPoint(s, local.x, @max(0.025, local.y), local.z);
}

fn leaf(p: Pose, mesh: *paper.Mesh, rng: std.Random, base: V, side: f32, width_scale: f32, band: wardrobe.Band) void {
    const s = p.at;
    const x = side * width_scale * calc.between(rng, 0.27, 0.43);
    const y = calc.between(rng, -0.25, 0.025);
    const breadth = calc.between(rng, 0.23, 0.34) * @abs(side);
    const a = vinePoint(s, base);
    const upper = vinePoint(s, base.add(v(x * 0.39, y * 0.39 + breadth * 0.48, 0.018)));
    const tip = vinePoint(s, base.add(v(x, y, 0.09)));
    const lower = vinePoint(s, base.add(v(x * 0.66, y * 0.66 - breadth * 0.52, 0.07)));
    const tint = vine_colors[rng.uintLessThan(usize, vine_colors.len)];
    const color = if (p.flash) 0xa89b6b else tint;
    const shade = paper.tintHex(color, 0.84);
    if (side > 0) {
        tri(mesh, color, p, band, a, upper, tip);
        tri(mesh, shade, p, band, a, tip, lower);
    } else {
        tri(mesh, color, p, band, a, tip, upper);
        tri(mesh, shade, p, band, a, lower, tip);
    }
}

test "caves need a cliff inside the active floor" {
    var map = world.World{ .floor_w = terrain_grid.min_floor };
    defer map.deinit();
    const edge = map.halfX();
    terrain.paint(&map, edge, edge + terrain.cell, -1, 1.5, 1);
    const placement = map_placement.Placement{ .kind = .cave, .x = edge - terrain.cell / 2, .z = 0.25, .yaw = 90 };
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
    const placement = map_placement.Placement{ .kind = .cave, .x = -terrain.cell / 2, .z = 0.25, .yaw = 90 };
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
        .destination = map_names.no_name,
    }, .opacity = 127, .shadow_opacity = 90 };
    vines(pose, &a);
    vines(pose, &b);
    try std.testing.expect(a.vertices.items.len > 100 * 3);
    try std.testing.expectEqualSlices(paper.Vertex, a.vertices.items, b.vertices.items);
    pose.flash = true;
    vines(pose, b.start());
    try std.testing.expectEqual(a.vertices.items.len, b.vertices.items.len);
    for (a.vertices.items, b.vertices.items) |rest, flash| {
        try std.testing.expectEqual(rest.p, flash.p);
    }
    pose.flash = false;
    pose.at.seed = 17;
    vines(pose, b.start());
    try std.testing.expect(!std.meta.eql(a.vertices.items[0], b.vertices.items[0]));
    pose.at.kind = .cliff_vines;
    pose.drop = 0.21;
    vines(pose, a.start());
    try std.testing.expect(a.vertices.items.len > 0 and a.vertices.items.len < 26 * 3);
    pose.at.kind = .vine_cave;
    pose.at.id = 1;
    mouth(pose, b.start());
    try std.testing.expect(b.vertices.items.len > 0);
    var deepest: f32 = 0;
    for (b.vertices.items) |vertex| {
        deepest = @max(deepest, vertex.p.subtract(pose.at.foot).dotProduct(pose.at.into));
    }
    try std.testing.expect(deepest >= 0.4);
    for ([_][]const paper.Vertex{ a.vertices.items, b.vertices.items }) |vertices| {
        for (vertices) |vertex| {
            try std.testing.expectEqual(pose.opacity, vertex.c.a);
            try std.testing.expectEqual(paper.shadowAnchor(calc.fromByte(pose.shadow_opacity))[2], vertex.anchor[2]);
        }
    }
}

test "every melee weapon clears vines and only cave entrances can request travel" {
    const arena = @import("arena.zig");
    const sim = @import("game.zig");
    var map = try map_bundle.loadBundled(map_bundle.cave_fixture);
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = sim.Game.fresh(area);
    try std.testing.expectEqual(@as(usize, 4), g.caves.len);
    try std.testing.expectEqual(interaction.Reach.inspect_vines, g.reachable(area).?);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.cave_request == null and g.script.active);
    g.script.choose(&map.script, 0);
    const aim = v(0, 0, -1);
    g.update(.{ .attack = true, .aim = aim }, area);
    for (0..sim_time.ticksOf(hero_action.attack_time) + 1) |_| g.update(.{}, area);
    const vine = try @import("game_fixture.zig").vineIndex(&g, &map);
    const entrance = g.caves.constSlice()[vine];
    try std.testing.expectEqual(@as(u8, 0), entrance.hp);
    const intermediate = entrance.vinesShown(entrance.hit.? + vine_fade / 2);
    try std.testing.expect(intermediate > 0 and intermediate < 1);
    try std.testing.expectEqual(@as(f32, 0), entrance.vinesShown(entrance.hit.? + vine_fade + sim_time.tick));
    try std.testing.expectEqual(interaction.Reach{ .cave = vine }, g.reachable(area).?);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(?usize, vine), g.cave_request);

    for (std.enums.values(hero_action.Weapon)) |weapon| {
        if ((weapon.attack() orelse continue).kind != .melee) continue;
        g.reset(area);
        g.traveler.loadout.put(.right, 0, weapon);
        g.update(.{ .attack = true, .aim = aim }, area);
        for (0..sim_time.ticksOf(hero_action.strikeWeight(weapon, .swing).?.time) + 1) |_| g.update(.{}, area);
        try std.testing.expectEqual(@as(u8, 0), g.caves.constSlice()[vine].hp);
    }

    g.reset(area);
    const cliff = for (g.caves.constSlice(), 0..) |*c, i| {
        if (c.at.kind == .cliff_vines) break i;
    } else return error.MissingCliffVines;
    g.pos = g.caves.constSlice()[cliff].at.landing();
    g.update(.{ .heavy = true, .aim = aim }, area);
    for (0..sim_time.ticksOf(hero_action.heavy_time) + 1) |_| g.update(.{}, area);
    try std.testing.expectEqual(@as(u8, 0), g.caves.constSlice()[cliff].hp);
    try std.testing.expect(g.reachable(area) == null);

    for ([_]hero_action.Weapon{ .sword, .poleaxe }, [_]u8{ cliff_vines_hp, cliff_vines_hp - 1 }) |weapon, left| {
        g.reset(area);
        g.traveler.loadout.put(.right, 0, weapon);
        const growth = g.caves.constSlice()[cliff].at;
        g.pos = area.grounded(growth.target().subtract(growth.into.scale(hero_action.light_reach + 0.4)));
        g.update(.{ .attack = true, .aim = growth.into }, area);
        for (0..sim_time.ticksOf(hero_action.strikeWeight(weapon, .swing).?.time) + 1) |_| g.update(.{}, area);
        try std.testing.expectEqual(left, g.caves.constSlice()[cliff].hp);
    }
}
