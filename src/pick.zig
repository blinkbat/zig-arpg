const std = @import("std");
const placement = @import("placement.zig");
const rl = @import("raylib");
const world = @import("world.zig");
const arena = @import("arena.zig");
const terrain = arena.terrain;
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const Bounds = paper.Bounds;
const scenery = @import("scenery.zig");
const trunks = @import("trunks.zig");
const Foe = @import("foe.zig").Foe;
const chest_model = @import("chest.zig");
const crystal_model = @import("crystal.zig");
const fish = @import("fish.zig");
const firefly = @import("firefly.zig");
const cave = @import("cave.zig");
const Placement = placement.Placement;
const V = rl.Vector3;
const v = V.init;

const upright_share = 0.6;
const cave_pick_out: f32 = 0.16;
const cave_pick_radius: f32 = 0.78;

pub fn groundedBound(p: Placement, ground: *const terrain.Ground) Bounds {
    return sitedBound(p, ground) orelse placementBound(ground.seat(p));
}

pub fn sitedBound(p: Placement, ground: *const terrain.Ground) ?Bounds {
    if (p.kind.bridge()) {
        const span = arena.bridge.Span.layout(p, ground, .{});
        const mid = span.deck(0, 0.5);
        return .{ .center = v(mid.x, mid.y + arena.floor_y, mid.z), .radius = span.run / 2 };
    }
    if (p.kind == .ladder and p.raised) if (terrain.Ladder.of(p, ground)) |ladder| {
        const low = ladder.low + ladder.hang();
        const high = ladder.high + terrain.Ladder.lip_rise;
        return .{ .center = v(ladder.x, arena.floor_y + (low + high) / 2, ladder.z), .radius = (high - low) / 2 };
    };
    if (p.kind.cliff()) if (cave.site(p, ground)) |at| {
        return .{ .center = at.point(0, arena.floor_y + cave.height / 2, cave_pick_out), .radius = @max(at.half, cave_pick_radius) };
    };
    return null;
}

// `p` is already seated on the ground.
pub fn placementBound(p: Placement) Bounds {
    const s = p.scale;
    if (p.kind == .great_twinned_toad) if (p.style) |style| if (style.great_twinned_toad.pose) |action| {
        const pose = @import("great_twinned_toad.zig").Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1), .recipe = .{ .pose = action } };
        const bounds = pose.bounds();
        return .{ .center = @import("placing.zig").Placing.of(p).apply(bounds.center), .radius = bounds.radius * s };
    };
    if (p.kind.foe()) {
        const foe = Foe.fromSpawn(arena.spawnOf(p));
        const marks = foe.marks();
        return .{ .center = marks.lockPoint(foe.pos), .radius = marks.radius() };
    }
    switch (p.kind) {
        .standing_torch, .wall_torch => {
            const torch = arena.brazierOf(p);
            const head = torch.torchHead();
            const foot = torch.world(torch.torchFoot());
            const flame = torch.world(v(head.x, head.y + torch.fire().flame_rise, head.z));
            return .{ .center = rl.math.vector3Lerp(foot, flame, 0.5), .radius = rl.math.vector3Distance(foot, flame) / 2 * upright_share };
        },
        else => {},
    }
    const size: [2]f32 = switch (p.kind) {
        .bush => .{ 1.25 * s, 0.8 * s },
        .tree => .{ 4.6 * s, 1.9 * s },
        .snag, .fungal_snag => .{ 4.0 * s, 1.4 * s },
        .grass => .{ 0.5 * s, 0.35 * s },
        .cracked_fragment => .{ 1.1, 0.36 },
        .chest => .{ chest_model.height, chest_model.half_width },
        .crystal => .{ crystal_model.height, crystal_model.cluster_half },
        .bird => .{ 0.64 * s, 0.54 * s },
        .rat => .{ 0.2 * s, 0.3 * s },
        .squirrel => .{ 0.42 * s, 0.32 * s },
        .crab => .{ 0.2 * s, 0.3 * s },
        .jellyfish => .{ 0.3, @import("jellyfish.zig").pick_radius * s },
        .dragonfly => .{ 0.2 * s, @import("dragonfly_perch.zig").wing_length * s },
        .fish => .{ 0.3, fish.tether * s },
        .fireflies => .{ 2 * firefly.flight_height, @max(0.35, firefly.flight_radius * s) },
        .arch, .pier, .wall => .{ p.shape.top, @max(p.shape.w, p.shape.top / 2) },
        .brazier, .frost_bowl => .{ 0.75 * s, 0.5 * s },
        .gate => .{ arena.lintel_y + arena.lintel_size.y / 2, arena.pillar_x + arena.pillar_width / 2 },
        .fog_door => .{ p.shape.top, p.shape.w },
        .iron_gate => .{ arena.Gate.iron_post_height, arena.Gate.iron_half_span },
        .ramp => .{ 0.6, @max(p.shape.w, p.shape.d) },
        .location => .{ 0, 0.3 },
        .ladder => .{ 1.6, 0.45 },
        .trunk_bridge, .snag_bridge, .rope_bridge, .wood_bridge, .drawbridge => .{ 0, p.shape.w / 2 },
        .standing_torch, .wall_torch => unreachable,
        inline else => |k| if (comptime k.foe()) unreachable else if (comptime k.cliff())
            .{ cave.height, cave.half_width }
        else if (comptime k.scenery()) extent: {
            const size = scenery.extents(k);
            break :extent .{ size.height * s, size.reach * s };
        } else @compileError("no pick bound for " ++ @tagName(k)),
    };
    const half = size[0] / 2;
    const tipped = trunks.Lean.degrees(p.lean, p.lean_dir).apply(v(0, half, 0));
    return .{ .center = rl.math.vector3Add(arena.footOf(p), tipped), .radius = @max(size[1], half * upright_share) };
}

pub fn rayHitsSphere(ray: rl.Ray, center: V, radius: f32) ?f32 {
    const ox = ray.position.x - center.x;
    const oy = ray.position.y - center.y;
    const oz = ray.position.z - center.z;
    const direction = ray.direction;
    const along = @max(0, -(ox * direction.x + oy * direction.y + oz * direction.z));
    const x = ox + direction.x * along;
    const y = oy + direction.y * along;
    const z = oz + direction.z * along;
    const squared = x * x + y * y + z * z;
    if (squared > 2 * radius * radius) return null;
    const miss = @sqrt(squared);
    if (miss > radius) return null;
    return miss / radius;
}

test "sphere picking preserves the forward ray and includes tangent hits" {
    const center = v(0, 0, 0);
    const direction = v(0, 1, 0);
    try std.testing.expectEqual(@as(?f32, 0.5), rayHitsSphere(.{ .position = v(0, 0.5, 0), .direction = direction }, center, 1));
    try std.testing.expectEqual(@as(?f32, null), rayHitsSphere(.{ .position = v(0, 1.5, 0), .direction = direction }, center, 1));
    try std.testing.expectEqual(@as(?f32, 1), rayHitsSphere(.{ .position = v(1, -2, 0), .direction = direction }, center, 1));
    try std.testing.expectEqual(@as(?f32, 1), rayHitsSphere(.{ .position = v(1, -2, 0.0003), .direction = direction }, center, 1));
    try std.testing.expectEqual(@as(?f32, 0), rayHitsSphere(.{ .position = v(0, -2, 0), .direction = direction }, center, 1));
}

test "a folded ladder is picked at the lip where it hangs" {
    var map = world.World{};
    defer map.deinit();
    const id = try @import("game_fixture.zig").ladderCliff(&map, true);
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    ground.buildEditorSurface(&map);
    const p = map.get(id).?;
    const ladder = ground.ladders.get(0);
    const lip = v(ladder.x, arena.floor_y + ladder.high, ladder.z);
    const folded = groundedBound(p.*, ground);
    try std.testing.expect(folded.center.distance(lip) < folded.radius);
    try std.testing.expect(folded.center.y - folded.radius > arena.floor_y + ladder.low + terrain.climb);
    p.raised = false;
    const lowered = groundedBound(p.*, ground);
    try std.testing.expect(lowered.center.y < folded.center.y);
}

test "a boulder can be picked on the exposed mesh beyond its collision width" {
    const Probe = struct {
        outer: V = v(0, 0, 0),

        pub fn face(p: *@This(), _: @import("wardrobe.zig").Part, a: V, b: V, c: V, _: rl.Color) void {
            for ([_]V{ a, b, c }) |point| if (calc.lengthXZ(point) > calc.lengthXZ(p.outer)) {
                p.outer = point;
            };
        }
    };
    var probe = Probe{};
    scenery.build(.boulder, 1, false, .{}, &probe);
    try std.testing.expect(calc.lengthXZ(probe.outer) > scenery.solid(.boulder).?.half);
    const bound = placementBound(.{ .kind = .boulder, .x = 0, .z = 0 });
    const ray = rl.Ray{ .position = probe.outer.add(v(0, 5, 0)), .direction = v(0, -1, 0) };
    try std.testing.expect(rayHitsSphere(ray, bound.center, bound.radius) != null);
}

pub const Nearest = struct {
    index: ?usize = null,
    score: f32 = std.math.inf(f32),

    pub fn offer(n: *Nearest, ray: rl.Ray, b: Bounds, i: usize) void {
        const s = rayHitsSphere(ray, b.center, b.radius) orelse return;
        if (s >= n.score) return;
        n.score = s;
        n.index = i;
    }
};

fn rayAt(ray: rl.Ray, t: f32) V {
    return paper.along(ray.position, ray.direction, t);
}

fn rayToHeight(ray: rl.Ray, y: f32) f32 {
    return calc.heightT(ray.position, ray.direction, y);
}

pub fn heightHit(ray: rl.Ray, y: f32) ?V {
    return calc.heightHit(ray.position, ray.direction, y);
}

pub fn groundHit(ray: rl.Ray, ground: *const terrain.Ground) ?V {
    return terrainHit(ray, ground, .surface);
}

pub const TerrainTarget = enum { surface, bed };

pub fn terrainHit(ray: rl.Ray, ground: *const terrain.Ground, target: TerrainTarget) ?V {
    if (ground.flat) return heightHit(ray, arena.floor_y);
    if (!calc.descends(ray.direction)) return null;
    const below = struct {
        fn at(g: *const terrain.Ground, p: V, mode: TerrainTarget) bool {
            if (!g.floor().contains(p.x, p.z)) return false;
            const y = if (mode == .bed) arena.floor_y + g.rise(p.x, p.z) else g.surfaceY(p.x, p.z);
            return p.y <= y;
        }
    }.at;
    var t = @max(0, rayToHeight(ray, arena.floor_y + terrain.levelRise(terrain.max_level)));
    const last = rayToHeight(ray, arena.floor_y + terrain.levelRise(terrain.min_level) - 1);
    var prev = t;
    while (t <= last) : (t += terrain.cell * 0.2) {
        if (below(ground, rayAt(ray, t), target)) {
            var lo = prev;
            var hi = t;
            for (0..10) |_| {
                const mid = (lo + hi) / 2;
                if (below(ground, rayAt(ray, mid), target)) hi = mid else lo = mid;
            }
            return rayAt(ray, hi);
        }
        prev = t;
    }
    const datum = heightHit(ray, arena.floor_y) orelse return null;
    return if (ground.floor().contains(datum.x, datum.z)) null else datum;
}

pub fn mapGroundHit(ray: rl.Ray, ground: *const terrain.Ground) ?V {
    const hit = groundHit(ray, ground) orelse return null;
    return if (ground.floor().contains(hit.x, hit.z)) hit else null;
}

test "a map ray ignores retained terrain beyond the resized floor" {
    var map = world.World{ .floor_w = 8, .floor_d = 8 };
    defer map.deinit();
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    ground.build(&map);
    const outside = rl.Ray{ .position = v(5, 4, 0), .direction = v(0, -1, 0) };
    try std.testing.expect(mapGroundHit(outside, ground) == null);
    try std.testing.expect(groundHit(outside, ground) != null);

    terrain.paint(&map, -3, -2, -3, -2, 1);
    terrain.paint(&map, 4, 6, -0.5, 0.5, 2);
    ground.build(&map);
    try std.testing.expect(!ground.flat);
    const through = rl.Ray{ .position = v(6, 4, 0.1), .direction = v(-0.5, -@sqrt(@as(f32, 0.75)), 0) };
    const hit = mapGroundHit(through, ground).?;
    const expected = heightHit(through, arena.floor_y).?;
    try std.testing.expectApproxEqAbs(expected.x, hit.x, 0.001);
    try std.testing.expectApproxEqAbs(expected.y, hit.y, 0.001);
}

test "a descending ray below the flat datum picks the basin below it" {
    var map = world.World{};
    defer map.deinit();
    terrain.paint(&map, -4, 4, -4, 4, -2);
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    ground.build(&map);
    const ray = rl.Ray{ .position = v(0.25, arena.floor_y - terrain.step, 0.25), .direction = v(0, -1, 0) };
    const hit = groundHit(ray, ground).?;
    try std.testing.expectApproxEqAbs(ground.surfaceY(hit.x, hit.z), hit.y, 0.001);
}

test "a ray through the datum can miss a lowered floor edge" {
    var map = world.World{ .floor_w = 8, .floor_d = 8 };
    defer map.deinit();
    terrain.paint(&map, 2, 6, -2, 2, -1);
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    ground.build(&map);
    const diagonal = @sqrt(@as(f32, 0.5));
    const ray = rl.Ray{ .position = v(2.75, arena.floor_y + 1, 0.25), .direction = v(diagonal, -diagonal, 0) };
    try std.testing.expect(ground.floor().contains(heightHit(ray, arena.floor_y).?.x, ray.position.z));
    try std.testing.expect(groundHit(ray, ground) == null);
    try std.testing.expect(mapGroundHit(ray, ground) == null);
}

test "a toad without a pose override has a pick sphere" {
    const bound = placementBound(.{ .kind = .great_twinned_toad, .x = 2, .z = 1 });
    try std.testing.expect(bound.radius > 0);
    try std.testing.expect(rayHitsSphere(.{ .position = v(2, 20, 1), .direction = v(0, -1, 0) }, bound.center, bound.radius) != null);
}

test "a hovering bloat's pick sphere holds its body and a torch's holds its flame" {
    const bloat = placementBound(.{ .kind = .bloat, .x = 0, .z = 0 });
    const marks = Foe.spawn(.bloat, v(0, 0, 0)).marks();
    try std.testing.expect(bloat.center.y - bloat.radius > 0);
    try std.testing.expect(bloat.center.y + bloat.radius >= Foe.spawn(.bloat, v(0, 0, 0)).pos.y + marks.bar - 1e-4);
    for ([_]placement.Kind{ .standing_torch, .wall_torch }) |kind| {
        const p = Placement{ .kind = kind, .x = 0, .z = 0 };
        const torch = arena.brazierOf(p);
        const b = placementBound(p);
        try std.testing.expect(rl.math.vector3Distance(b.center, torch.world(torch.torchHead())) < b.radius);
    }
}
