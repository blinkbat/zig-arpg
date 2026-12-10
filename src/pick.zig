const std = @import("std");
const rl = @import("raylib");
const world = @import("world.zig");
const arena = @import("arena.zig");
const terrain = arena.terrain;
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const scenery = @import("scenery.zig");
const trunks = @import("trunks.zig");
const sim = @import("game.zig");
const chest_model = @import("chest.zig");
const crystal_model = @import("crystal.zig");
const fish = @import("fish.zig");
const Placement = world.Placement;
const V = rl.Vector3;
const v = V.init;

pub const Bound = struct { center: V, radius: f32 };

// An upright object's sphere reaches this share of the way from its middle to its top.
const upright_share = 0.6;

// `p` is already seated on the ground.
pub fn placementBound(p: Placement) Bound {
    const s = p.scale;
    switch (p.kind) {
        .standing_torch, .wall_torch => {
            const torch = arena.brazierOf(p);
            const head = torch.torchHead();
            const foot = torch.world(torch.torchFoot());
            const flame = torch.world(v(head.x, head.y + torch.fire().flame_rise, head.z));
            return .{ .center = rl.math.vector3Lerp(foot, flame, 0.5), .radius = rl.math.vector3Distance(foot, flame) / 2 * upright_share };
        },
        .pib, .slime, .bloat, .golem, .spine_spitter => {
            const foe = sim.Foe.fromSpawn(arena.spawnOf(p));
            const marks = foe.marks();
            return .{ .center = v(foe.pos.x, foe.pos.y + marks.lock, foe.pos.z), .radius = marks.bar - marks.lock };
        },
        else => {},
    }
    const size: [2]f32 = switch (p.kind) {
        .bush => .{ 1.25 * s, 0.8 * s },
        .tree => .{ 4.6 * s, 1.9 * s },
        .snag => .{ 4.0 * s, 1.4 * s },
        .grass => .{ 0.5 * s, 0.35 * s },
        .cracked_soul => .{ 1.1, 0.36 },
        .chest => .{ chest_model.height, chest_model.half_width },
        .crystal => .{ crystal_model.height, crystal_model.cluster_half },
        .bird => .{ 0.64 * s, 0.54 * s },
        .rat => .{ 0.2 * s, 0.3 * s },
        .fish => .{ 0.3, fish.tether * s },
        .arch, .pier, .wall => .{ p.shape.top, @max(p.shape.w, p.shape.top / 2) },
        .brazier => .{ 0.75 * s, 0.5 * s },
        .gate => .{ arena.lintel_y + arena.lintel_size.y / 2, arena.pillar_x + arena.pillar_width / 2 },
        .ramp => .{ 0.6, @max(p.shape.w, p.shape.d) },
        .ladder => .{ 1.6, 0.45 },
        .trunk_bridge, .snag_bridge => .{ 0, p.shape.w / 2 },
        .cave, .vine_cave, .cliff_vines, .cave_exit => .{ @import("cave.zig").height, @import("cave.zig").half_width },
        .standing_torch, .wall_torch, .pib, .slime, .bloat, .golem, .spine_spitter => unreachable,
        inline else => |k| if (comptime k.scenery())
            .{ scenery.pickHeight(k) * s, scenery.spread(k) * s }
        else
            @compileError("no pick bound for " ++ @tagName(k)),
    };
    const half = size[0] / 2;
    const tipped = trunks.Lean.degrees(p.lean, p.lean_dir).apply(v(0, half, 0));
    return .{ .center = rl.math.vector3Add(v(p.x, arena.floor_y + p.lift, p.z), tipped), .radius = @max(size[1], half * upright_share) };
}

pub fn rayHitsSphere(ray: rl.Ray, center: V, radius: f32) ?f32 {
    const o = rl.math.vector3Subtract(ray.position, center);
    const along = -rl.math.vector3DotProduct(o, ray.direction);
    if (along < 0) return null;
    const closest = rl.math.vector3Add(o, rl.math.vector3Scale(ray.direction, along));
    const miss = rl.math.vector3Length(closest);
    if (miss > radius) return null;
    return miss / radius;
}

pub const Nearest = struct {
    index: ?usize = null,
    score: f32 = std.math.inf(f32),

    pub fn offer(n: *Nearest, ray: rl.Ray, b: Bound, i: usize) void {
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
    if (ground.flat) return heightHit(ray, arena.floor_y);
    if (!calc.descends(ray.direction)) return null;
    const below = struct {
        fn at(g: *const terrain.Ground, p: V) bool {
            return p.y <= g.surfaceY(p.x, p.z);
        }
    }.at;
    var t = @max(0, rayToHeight(ray, arena.floor_y + terrain.levelRise(terrain.max_level)));
    const last = rayToHeight(ray, arena.floor_y + terrain.levelRise(terrain.min_level) - 1);
    var prev = t;
    while (t <= last) : (t += terrain.cell * 0.2) {
        if (below(ground, rayAt(ray, t))) {
            var lo = prev;
            var hi = t;
            for (0..10) |_| {
                const mid = (lo + hi) / 2;
                if (below(ground, rayAt(ray, mid))) hi = mid else lo = mid;
            }
            return rayAt(ray, hi);
        }
        prev = t;
    }
    return heightHit(ray, arena.floor_y);
}

test "a descending ray below the flat datum picks the basin below it" {
    var map = world.World{};
    defer map.deinit();
    terrain.paint(&map, -4, 4, -4, 4, -2);
    const ground = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(ground);
    ground.build(&map);
    const ray = rl.Ray{ .position = v(0.25, arena.floor_y - terrain.step, 0.25), .direction = v(0, -1, 0) };
    const hit = groundHit(ray, ground).?;
    try std.testing.expectApproxEqAbs(ground.surfaceY(hit.x, hit.z), hit.y, 0.001);
}

test "a hovering bloat's pick sphere holds its body and a torch's holds its flame" {
    const bloat = placementBound(.{ .kind = .bloat, .x = 0, .z = 0 });
    const marks = sim.Foe.spawn(.bloat, v(0, 0, 0)).marks();
    try std.testing.expect(bloat.center.y - bloat.radius > 0);
    try std.testing.expect(bloat.center.y + bloat.radius >= sim.Foe.spawn(.bloat, v(0, 0, 0)).pos.y + marks.bar - 1e-4);
    for ([_]world.Kind{ .standing_torch, .wall_torch }) |kind| {
        const p = Placement{ .kind = kind, .x = 0, .z = 0 };
        const torch = arena.brazierOf(p);
        const b = placementBound(p);
        try std.testing.expect(rl.math.vector3Distance(b.center, torch.world(torch.torchHead())) < b.radius);
    }
}
