const std = @import("std");
const map_placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const world = @import("world.zig");
const scenery = @import("scenery.zig");
const arena = @import("arena.zig");
const buckets = @import("arena_buckets.zig");
const terrain = arena.terrain;
const calc = @import("calc.zig");
const masonry = @import("masonry.zig");
const foe_model = @import("foe.zig");
const foes = @import("foe_kind.zig");
const centipede = @import("twinned_centipede.zig");
const Kind = map_placement.Kind;
const cave = @import("cave.zig");
const Placement = map_placement.Placement;

pub const Range = struct {
    lo: f32,
    hi: f32,

    fn pick(r: Range, random: std.Random) f32 {
        return if (r.lo == r.hi) r.lo else calc.between(random, r.lo, r.hi);
    }
};

pub const Bounds = struct { yaw: Range, lean: Range, scale: Range };

const still = Range{ .lo = 0, .hi = 0 };
const unscaled = Range{ .lo = 1, .hi = 1 };

fn interlocks(kind: Kind) bool {
    return @import("formations.zig").basaltOf(kind) != null;
}

fn leanLimit(kind: Kind) f32 {
    if (!kind.has(.lean) or interlocks(kind)) return 0;
    return switch (kind) {
        .tree, .bush => 4,
        .snag, .fungal_snag, .small_snag => 8,
        .small_tombstone => 9,
        .large_tombstone, .crumbled_tombstone => 4,
        .grass => 12,
        .arch, .pier, .wall => 2,
        .brazier, .frost_bowl => 3,
        .boulder, .rock, .stump, .broadcap, .bellcap, .tablecap, .great_twinned_toad, .stalagmite, .rock_shelf, .crystal_growth => 3,
        .crystal_spire, .crystal_crown, .crystal_cluster, .crystal_ridge => 5,
        .basalt_columns, .basalt_column, .basalt_row, .basalt_trio, .basalt_stubs => unreachable,
        .shipwreck => 2,
        .plank, .crate, .barrel, .explosive_barrel, .floating_plank, .floating_crate, .floating_barrel => 3,
        .luido, .wunda, .wolf, .wagon, .lantern_post, .log_seat, .weapon_rack, .goods_table, .hook_pole, .broken_wagon, .candelabra, .ritual_stand => 2,
        .tent, .campfire, .smoldering_campfire, .bedroll, .candles, .melting_candles => 1,
        .sack => 4,
        .small_rocks => 6,
        .tall_grass, .cattails, .flowers, .mushroom_cluster, .puffballs => 10,
        inline else => |k| if (comptime k.has(.lean)) @compileError("Missing jitter lean limit for " ++ @tagName(k)) else 0,
    };
}

fn scaleRange(kind: Kind) Range {
    return switch (kind) {
        .tree, .bush => .{ .lo = 0.78, .hi = 1.28 },
        .snag, .fungal_snag, .small_snag => .{ .lo = 0.85, .hi = 1.20 },
        .grass => .{ .lo = 0.80, .hi = 1.25 },
        .brazier, .frost_bowl => .{ .lo = 0.95, .hi = 1.05 },
        .stalagmite, .rock_shelf, .crystal_growth, .floor_crystals, .wall_crystals => .{ .lo = 0.8, .hi = 1.16 },
        .crystal_spire, .crystal_crown, .crystal_cluster, .crystal_ridge => .{ .lo = 0.7, .hi = 1.35 },
        .boulder, .rock, .small_rocks => .{ .lo = 0.7, .hi = 1.3 },
        .stump => .{ .lo = 0.8, .hi = 1.2 },
        .tall_grass, .cattails, .flowers => .{ .lo = 0.8, .hi = 1.25 },
        .mushroom_cluster, .puffballs => .{ .lo = 0.68, .hi = 1.28 },
        .broadcap, .bellcap, .tablecap => .{ .lo = 0.82, .hi = 1.12 },
        .bird => .{ .lo = 0.6, .hi = 0.72 },
        .rat => .{ .lo = 0.88, .hi = 1.14 },
        .fish => .{ .lo = 0.8, .hi = 1.2 },
        .jellyfish => .{ .lo = 0.75, .hi = 1.25 },
        .squirrel => .{ .lo = 0.9, .hi = 1.12 },
        .crab => .{ .lo = 0.8, .hi = 1.2 },
        .fireflies => .{ .lo = 0.8, .hi = 1.2 },
        .dragonfly => .{ .lo = 0.9, .hi = 1.12 },
        .shipwreck => .{ .lo = 0.9, .hi = 1.1 },
        .plank, .crate, .barrel, .explosive_barrel, .floating_plank, .floating_crate, .floating_barrel => .{ .lo = 0.75, .hi = 1.25 },
        .log_seat, .sack, .large_tombstone, .small_tombstone, .crumbled_tombstone, .candles, .melting_candles => .{ .lo = 0.85, .hi = 1.15 },
        .basalt_columns, .basalt_column, .basalt_row, .basalt_trio, .basalt_stubs, .standing_torch, .wall_torch, .great_twinned_toad, .fungal_warden, .fungal_oaf, .fungal_ravager, .fungal_shambler, .luido, .wunda, .wolf, .wagon, .tent, .campfire, .smoldering_campfire, .lantern_post, .weapon_rack, .goods_table, .bedroll, .ricochet_stone, .hook_pole, .huddled_corpse, .lying_corpse, .pointing_corpse, .huddled_skeleton, .lying_skeleton, .pointing_skeleton, .broken_wagon, .candelabra, .ritual_stand, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => unscaled,
        inline else => |k| if (comptime k.resizable()) @compileError("Missing jitter scale range for " ++ @tagName(k)) else unscaled,
    };
}

fn rollsYaw(kind: Kind) bool {
    return kind.turns() and kind != .ricochet_stone and @import("remains.zig").pieceOf(kind) == null and !interlocks(kind) and !kind.affectsTerrain() and !kind.bridge() and kind.base() != .gate;
}

pub fn bounds(kind: Kind) Bounds {
    return .{
        .yaw = if (rollsYaw(kind)) .{ .lo = 0, .hi = 360 } else still,
        .lean = .{ .lo = 0, .hi = leanLimit(kind) },
        .scale = scaleRange(kind),
    };
}

pub fn defaultShape(kind: Kind) map_placement.Shape {
    @setEvalBranchQuota(5000);
    return switch (kind) {
        .arch => .{ .w = 1.7, .d = 0.46, .top = 3.1 },
        .pier => .{ .w = 0.75, .d = 0.7, .top = 2.4 },
        .wall => .{ .w = 1.6, .d = 0.44, .top = 2.0 },
        .ramp => .{ .w = map_placement.limits(.ramp, .w).?[0], .d = 1 },
        .location => .{ .w = 2, .d = 2 },
        .trunk_bridge => .{ .w = 6, .d = 1.25 },
        .snag_bridge => .{ .w = 4, .d = 1 },
        .rope_bridge => .{ .w = 8, .d = 1.6 },
        .wood_bridge => .{ .w = 6, .d = 2.2 },
        .drawbridge => .{ .w = 5, .d = 2 },
        .fog_door => .{ .w = 1.7, .top = 2.4 },
        inline else => |k| if (comptime k.has(.w) or k.has(.d) or k.has(.top)) @compileError("Missing default shape for " ++ @tagName(k)) else .{},
    };
}

pub fn roll(kind: Kind, random: std.Random, x: f32, z: f32) Placement {
    const b = bounds(kind);
    return .{
        .kind = kind,
        .x = x,
        .z = z,
        .yaw = @round(b.yaw.pick(random)),
        .lean = b.lean.pick(random),
        .lean_dir = if (b.lean.hi > 0) @round(random.float(f32) * 360) else 0,
        .scale = b.scale.pick(random),
        .seed = if (kind.seeded()) newSeed(random) else 0,
        .shape = defaultShape(kind),
        .ricketiness = switch (kind) {
            .rope_bridge => 45,
            .wood_bridge => 15,
            else => 0,
        },
    };
}

pub fn newSeed(random: std.Random) u64 {
    return random.int(u32);
}

pub fn reroll(p: Placement, random: std.Random) Placement {
    const fresh = roll(p.kind, random, p.x, p.z);
    var next = p;
    if (rollsYaw(p.kind) and !p.kind.sited()) next.yaw = fresh.yaw;
    if (leanLimit(p.kind) > 0) {
        next.lean = fresh.lean;
        next.lean_dir = fresh.lean_dir;
    }
    if (!std.meta.eql(scaleRange(p.kind), unscaled)) next.scale = fresh.scale;
    next.seed = fresh.seed;
    return next;
}

pub const refusal: f32 = 0.9;

pub const Shape = union(enum) {
    circle: struct { x: f32, z: f32, r: f32 },
    box: masonry.Block,

    fn contains(s: Shape, x: f32, z: f32) bool {
        return switch (s) {
            .circle => |c| (x - c.x) * (x - c.x) + (z - c.z) * (z - c.z) <= c.r * c.r,
            .box => |b| b.contains(x, z),
        };
    }

    fn extent(s: Shape) Rect {
        const pad = 0.001;
        const x, const z, const ex, const ez = switch (s) {
            .circle => |c| .{ c.x, c.z, c.r, c.r },
            .box => |b| .{ b.x, b.z, b.extentX(), b.extentZ() },
        };
        return Rect.around(x, z, ex, ez).padded(pad, pad);
    }
};

pub const Footprint = struct {
    shapes: [@max(masonry.max_stones, arena.Gate.pillar_count + 1, centipede.joint_count, 1 + @import("wreck.zig").bow_blocks)]Shape = undefined,
    len: usize = 0,

    fn add(f: *Footprint, s: Shape) void {
        f.shapes[f.len] = s;
        f.len += 1;
    }

    pub fn eql(a: *const Footprint, b: *const Footprint) bool {
        return calc.sameItems(Shape, a.slice(), b.slice());
    }

    fn slice(f: *const Footprint) []const Shape {
        return f.shapes[0..f.len];
    }

    // Padded so rounding in a box's turn never drops a point `contains` would accept.
    fn extent(f: *const Footprint) Rect {
        var b = Rect{ .x0 = std.math.inf(f32), .x1 = -std.math.inf(f32), .z0 = std.math.inf(f32), .z1 = -std.math.inf(f32) };
        for (f.shapes[0..f.len]) |s| b = b.covering(s.extent());
        return b;
    }
};

const Rect = terrain.Rect;

pub fn reachOf(p: Placement, floor: terrain_grid.Floor) Rect {
    return footprint(p, floor).extent();
}

pub const tuft_radius: f32 = 0.15;

pub fn footprint(p: Placement, floor: terrain_grid.Floor) Footprint {
    @setEvalBranchQuota(10_000);
    var f = Footprint{};
    switch (p.kind) {
        .tree, .bush, .snag, .fungal_snag => f.add(.{ .circle = .{ .x = p.x, .z = p.z, .r = arena.treeOf(p).footRadius() } }),
        .cracked_fragment => f.add(.{ .circle = .{ .x = p.x, .z = p.z, .r = 0.2 } }),
        .chest => f.add(.{ .box = arena.chestOf(p).block() }),
        .crystal => f.add(.{ .box = arena.crystalOf(p).block() }),
        .bird => f.add(.{ .circle = .{ .x = p.x, .z = p.z, .r = 0.32 * p.scale } }),
        .rat, .squirrel, .crab => f.add(.{ .circle = .{ .x = p.x, .z = p.z, .r = 0.2 * p.scale } }),
        .twinned_centipede => {
            for (centipede.restingBody(.init(p.x, 0, p.z), arena.facingOf(p.yaw))) |joint|
                f.add(.{ .circle = .{ .x = joint.x, .z = joint.z, .r = centipede.girth } });
        },
        .grass => f.add(.{ .circle = .{ .x = p.x, .z = p.z, .r = tuft_radius * p.scale } }),
        .brazier, .standing_torch, .wall_torch, .frost_bowl => {
            const bowl = arena.brazierOf(p);
            f.add(.{ .circle = .{ .x = bowl.contact.x, .z = bowl.contact.z, .r = bowl.radius } });
        },
        .arch, .pier, .wall => {
            const site = arena.siteOf(p);
            if (site.lean.angle != 0) {
                const fabric = masonry.Fabric.build(site);
                for (fabric.stones[0..fabric.count]) |stone| {
                    const box = site.bodyBox(stone, 0) orelse continue;
                    f.add(.{ .box = box });
                }
            } else if (p.kind == .arch) {
                var boxes: std.BoundedArray(arena.Block, masonry.max_stones) = .{};
                arena.addFabric(&boxes, &masonry.Fabric.build(site), p.lift) catch unreachable;
                for (boxes.constSlice()) |box| f.add(.{ .box = box });
            } else f.add(.{ .box = site.bounds() });
        },
        .gate, .iron_gate, .fog_door => {
            const gate = arena.gateOf(p);
            for (gate.pillars().constSlice()) |pillar| f.add(.{ .box = pillar });
            if (gate.panel()) |panel| f.add(.{ .box = panel });
        },
        // Landforms support placements. Swimmers ignore submerged objects.
        .fish, .jellyfish, .fireflies, .dragonfly, .location => {},
        inline else => |k| if (comptime k.prop()) {
            const prop = arena.propOf(p);
            f.add(.{ .box = prop.box });
            if (prop.wings) |wings| for (wings) |box| f.add(.{ .box = box });
        } else if (comptime k.decor()) {
            if (!k.debris()) f.add(.{ .circle = .{ .x = p.x, .z = p.z, .r = scenery.extents(k).reach * p.scale } });
        } else if (comptime k.landform() or k.bridge()) {} else if (comptime k.cliff()) {
            const edge = terrain.cliffCells(p, floor.hx, floor.hz) orelse return f;
            const x, const z = edge.pointAt(p.x, p.z);
            f.add(.{ .box = .{
                .x = x,
                .z = z,
                .w = cave.half_width,
                .d = 0.10,
                .top = cave.height,
                .turn = .{ .s = edge.dx, .c = edge.dz },
            } });
        } else if (comptime arena.foeKind(k)) |foe|
            f.add(.{ .circle = .{ .x = p.x, .z = p.z, .r = foe_model.tuning(foe).girth * (if (comptime k.scaled()) p.scale else 1) } })
        else
            @compileError("no placement footprint for " ++ @tagName(k)),
    }
    return f;
}

test "basalt pieces place upright at one turn and size and a reroll keeps the pose they were locked in" {
    var prng = std.Random.DefaultPrng.init(3);
    for (std.enums.values(@import("formations.zig").Basalt)) |piece| {
        const kind = map_placement.sameTag(Kind, piece).?;
        for (0..16) |_| {
            const p = roll(kind, prng.random(), 1, 2);
            try std.testing.expectEqual([3]f32{ 0, 0, 1 }, [3]f32{ p.yaw, p.lean, p.scale });
        }
        const locked = Placement{ .kind = kind, .x = 1, .z = 2, .yaw = 60, .lean = 4, .lean_dir = 90, .scale = 1.3 };
        const next = reroll(locked, prng.random());
        try std.testing.expect(next.seed != locked.seed);
        try std.testing.expectEqual([4]f32{ locked.yaw, locked.lean, locked.lean_dir, locked.scale }, [4]f32{ next.yaw, next.lean, next.lean_dir, next.scale });
    }
}

test "foe footprints agree with live girth at each placement scale" {
    for ([_]Kind{ .great_twinned_toad, .fungal_warden, .slime, .fungal_oaf, .fungal_ravager }) |kind| {
        for ([_]f32{ 0.75, 1, 2 }) |scale| {
            const p = Placement{ .kind = kind, .x = 0, .z = 0, .scale = scale };
            const foe = foe_model.Foe.fromSpawn(arena.spawnOf(p));
            const foot = footprint(p, terrain_grid.largest_floor);
            try std.testing.expectEqual(foe.girth(), foot.slice()[0].circle.r);
        }
    }
}

test "scenery footprints retain solid boxes, bow sections and decorative reach" {
    for (std.enums.values(Kind)) |kind| {
        if (!kind.scenery() and !kind.bridge()) continue;
        const p = Placement{ .kind = kind, .x = 2, .z = -1, .yaw = 30, .scale = 1.1 };
        const foot = footprint(p, terrain_grid.largest_floor);
        if (scenery.block(p)) |box| {
            try std.testing.expectEqual(box, foot.shapes[0].box);
            if (scenery.wings(p)) |wings| {
                try std.testing.expectEqual(1 + wings.len, foot.len);
                for (wings, foot.slice()[1..]) |part, shape| try std.testing.expectEqual(part, shape.box);
            } else try std.testing.expectEqual(1, foot.len);
        } else if (kind == .plank or kind.floating() or kind.bridge()) {
            try std.testing.expectEqual(0, foot.len);
        } else {
            try std.testing.expectEqual(1, foot.len);
            try std.testing.expectEqual(scenery.extents(kind).reach * p.scale, foot.shapes[0].circle.r);
        }
    }
}

test "cave yaw snaps its overlap check to the same cliff edge as its site" {
    const yaw = [_]f32{ 45, 135, 225, 315 };
    for (yaw) |angle| {
        var map = world.World{};
        defer map.deinit();
        const diagonal = Placement{ .kind = .cave, .x = 0.25, .z = 0.25, .yaw = angle };
        const edge = terrain.cliffCells(diagonal, map.halfX(), map.halfZ()).?;
        var aligned = diagonal;
        aligned.yaw = masonry.Turn.yawFacing(edge.dx, edge.dz);
        _ = try map.add(diagonal);

        try std.testing.expectEqual(Refusal.overlap, check(&map, aligned, &.{}));
    }
}

test "cliff footprints at the positive floor edge use the last cell on the map" {
    var map = world.World{ .floor_w = terrain_grid.min_floor };
    defer map.deinit();
    const edge = Placement{ .kind = .cave, .x = map.halfX(), .z = 0.25, .yaw = 270 };
    var inside = edge;
    inside.x -= terrain.cell / 2;
    _ = try map.add(edge);
    var standing = try Standing.init(std.testing.allocator, &map, &.{}, 1);
    defer standing.deinit(std.testing.allocator);

    try std.testing.expectEqual(Refusal.overlap, check(&map, inside, &.{}));
    try std.testing.expectEqual(Refusal.overlap, standing.check(inside));
}

const samples = 20;

fn coverage(existing: []const Shape, next: []const Shape) f32 {
    var inside: f64 = 0;
    var total: f64 = 0;
    for (next, 0..) |s, n| {
        const weight = switch (s) {
            .circle => |c| c.r * c.r,
            .box => |b| b.w * b.d,
        };
        for (0..samples) |j| for (0..samples) |i| {
            const u = (@as(f32, @floatFromInt(i)) + 0.5) / samples * 2 - 1;
            const w = (@as(f32, @floatFromInt(j)) + 0.5) / samples * 2 - 1;
            const point: ?[2]f32 = switch (s) {
                .circle => |c| if (u * u + w * w <= 1) .{ c.x + u * c.r, c.z + w * c.r } else null,
                .box => |b| blk: {
                    const at = b.world(u * b.w, w * b.d);
                    break :blk .{ at.x, at.y };
                },
            };
            const at = point orelse continue;
            for (next[0..n]) |previous| {
                if (previous.contains(at[0], at[1])) break;
            } else {
                total += weight;
                for (existing) |shape| {
                    if (!shape.contains(at[0], at[1])) continue;
                    inside += weight;
                    break;
                }
            }
        };
    }
    return if (total == 0) 0 else @floatCast(inside / total);
}

pub const Refusal = enum { ok, overlap, full, dry, shallow, cliff, looks };

pub const Census = arena.PlacementCensus;

const LiveCount = struct {
    map: *const world.World,

    fn full(l: LiveCount, kind: Kind) bool {
        return Census.of(l.map).full(kind);
    }
};

const Candidate = struct {
    id: u32,
    foot: Footprint,
    reach: Rect,

    fn of(crowd: anytype, p: Placement, floor: terrain_grid.Floor) union(enum) { done: Refusal, foot: Candidate } {
        if (p.id == map_placement.unplaced_id and crowd.full(p.kind)) return .{ .done = .full };
        const foot = footprint(p, floor);
        if (foot.len == 0) return .{ .done = .ok };
        return .{ .foot = .{ .id = p.id, .foot = foot, .reach = foot.extent() } };
    }

    fn sitsIn(c: *const Candidate, id: u32, reach: Rect, theirs: []const Shape) bool {
        return id != c.id and c.reach.overlaps(reach) and coverage(theirs, c.foot.slice()) >= refusal;
    }
};

pub fn check(map: *const world.World, candidate: Placement, ignore: []const u32) Refusal {
    const floor = map.floor();
    const mine = switch (Candidate.of(LiveCount{ .map = map }, candidate, floor)) {
        .done => |r| return r,
        .foot => |c| c,
    };
    for (map.placements.items) |p| {
        const theirs = footprint(p, floor);
        if (mine.sitsIn(p.id, theirs.extent(), theirs.slice()) and std.mem.indexOfScalar(u32, ignore, p.id) == null) return .overlap;
    }
    return .ok;
}

pub const Neighbors = struct {
    map: *const world.World,
    census: *const Census,
    ids: []const u32,
    reaches: []const Rect,

    pub fn check(near: Neighbors, candidate: Placement, ignore: []const u32) Refusal {
        const floor = near.map.floor();
        const mine = switch (Candidate.of(near.census, candidate, floor)) {
            .done => |r| return r,
            .foot => |c| c,
        };
        for (near.reaches, near.ids, 0..) |reach, id, i| {
            if (!mine.reach.overlaps(reach) or std.mem.indexOfScalar(u32, ignore, id) != null) continue;
            if (mine.sitsIn(id, reach, footprint(near.map.placements.items[i], floor).slice())) return .overlap;
        }
        return .ok;
    }
};

pub const Standing = struct {
    entries: std.ArrayListUnmanaged(Entry) = .{},
    shapes: std.ArrayListUnmanaged(Shape) = .{},
    ignored: []u32 = &.{},
    census: Census = .{},
    floor: terrain_grid.Floor = terrain_grid.largest_floor,
    grid: buckets.Buckets = .{},

    const min_indexed = 128;
    pub const min_indexed_checks = 16;

    const Entry = struct {
        id: u32,
        reach: Rect,
        first: usize,
        end: usize,

        fn rect(entry: Entry) Rect {
            return entry.reach;
        }
    };

    const Overlap = struct {
        standing: *const Standing,
        mine: *const Candidate,

        fn hit(q: Overlap, i: usize) bool {
            const entry = &q.standing.entries.items[i];
            return q.mine.sitsIn(entry.id, entry.reach, q.standing.shapes.items[entry.first..entry.end]);
        }
    };

    pub fn init(allocator: std.mem.Allocator, map: *const world.World, ignore: []const u32, checks: usize) !Standing {
        var s = Standing{};
        errdefer s.deinit(allocator);
        try s.load(allocator, map, ignore);
        if (checks >= min_indexed_checks) s.buildGrid();
        return s;
    }

    pub fn refill(s: *Standing, allocator: std.mem.Allocator, map: *const world.World, ignore: []const u32) !void {
        try s.load(allocator, map, ignore);
        s.buildGrid();
    }

    fn load(s: *Standing, allocator: std.mem.Allocator, map: *const world.World, ignore: []const u32) !void {
        s.grid.clear();
        try s.entries.ensureTotalCapacity(allocator, map.placements.items.len);
        if (s.ignored.len < ignore.len) {
            allocator.free(s.ignored);
            s.ignored = &.{};
            s.ignored = try allocator.alloc(u32, ignore.len);
        }
        const ignored = s.ignored[0..ignore.len];
        @memcpy(ignored, ignore);
        std.mem.sort(u32, ignored, {}, std.sort.asc(u32));
        s.entries.clearRetainingCapacity();
        s.shapes.clearRetainingCapacity();
        s.census = .{};
        s.floor = map.floor();
        for (map.placements.items) |p| {
            s.census.add(p.kind);
            if (std.sort.binarySearch(u32, ignored, p.id, orderId) != null) continue;
            const foot = footprint(p, s.floor);
            if (foot.len == 0) continue;
            const first = s.shapes.items.len;
            try s.shapes.appendSlice(allocator, foot.slice());
            s.entries.appendAssumeCapacity(.{ .id = p.id, .reach = foot.extent(), .first = first, .end = s.shapes.items.len });
        }
    }

    fn buildGrid(s: *Standing) void {
        if (s.entries.items.len >= min_indexed) s.grid.build(s.entries.items, Entry.rect);
    }

    fn orderId(id: u32, item: u32) std.math.Order {
        return std.math.order(id, item);
    }

    pub fn deinit(s: *Standing, allocator: std.mem.Allocator) void {
        s.entries.deinit(allocator);
        s.shapes.deinit(allocator);
        allocator.free(s.ignored);
        s.grid.deinit();
        s.* = .{};
    }

    pub fn check(s: *const Standing, candidate: Placement) Refusal {
        const mine = switch (Candidate.of(&s.census, candidate, s.floor)) {
            .done => |r| return r,
            .foot => |c| c,
        };
        const overlap = Overlap{ .standing = s, .mine = &mine };
        if (s.grid.built) {
            return if (s.grid.anyNear(mine.reach, 0, s.entries.items.len, overlap, Overlap.hit)) .overlap else .ok;
        }
        for (0..s.entries.items.len) |i| if (overlap.hit(i)) return .overlap;
        return .ok;
    }
};

test "a ghost's jitter stays inside its kind's bounds and the map's load limits" {
    var prng = std.Random.DefaultPrng.init(5);
    for (std.enums.values(Kind)) |kind| {
        const b = bounds(kind);
        for (0..200) |_| {
            const p = roll(kind, prng.random(), 1, 2);
            try std.testing.expect(p.yaw >= b.yaw.lo and p.yaw <= b.yaw.hi);
            try std.testing.expect(p.lean >= b.lean.lo and p.lean <= b.lean.hi);
            try std.testing.expect(p.scale >= b.scale.lo and p.scale <= b.scale.hi);
            try std.testing.expect(p.lean_dir >= 0 and p.lean_dir <= 360);
            if (kind.foe() and !kind.scaled()) try std.testing.expect(p.lean == 0 and p.scale == 1);
            if (!kind.seeded()) try std.testing.expect(p.seed == 0);
            try std.testing.expect(map_placement.accepted(p));
        }
        for ([_]f32{ b.scale.lo, b.scale.hi }) |scale| {
            var edge = roll(kind, prng.random(), 1, 2);
            edge.lean = b.lean.hi;
            edge.scale = scale;
            try std.testing.expect(map_placement.accepted(edge));
        }
    }
}

test "a re-roll keeps the authored scale of every kind placement never sizes at random" {
    var prng = std.Random.DefaultPrng.init(9);
    for (std.enums.values(Kind)) |kind| {
        if (!std.meta.eql(scaleRange(kind), unscaled)) continue;
        try std.testing.expectEqual(@as(f32, 1.5), reroll(.{ .kind = kind, .x = 1, .z = 2, .scale = 1.5 }, prng.random()).scale);
    }
}

test "a re-roll keeps the yaw of every kind placement never turns at random" {
    var prng = std.Random.DefaultPrng.init(9);
    for (std.enums.values(Kind)) |kind| {
        if (rollsYaw(kind) and !kind.sited()) continue;
        const p = Placement{ .kind = kind, .x = 1, .z = 2, .yaw = 90 };
        try std.testing.expectEqual(@as(f32, 90), reroll(p, prng.random()).yaw);
    }
}

test "a kind leans or scales by jitter only when its record saves that field and it stands alone" {
    for (std.enums.values(Kind)) |kind| {
        const b = bounds(kind);
        try std.testing.expectEqual(kind.has(.lean) and !interlocks(kind), b.lean.hi > 0);
        if (!kind.resizable()) try std.testing.expectEqual(unscaled, b.scale);
    }
}

test "placement is refused only when one footprint covers the refusal share of the new one" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .tree, .x = 0, .z = 0 });
    const r = arena.treeOf(.{ .kind = .tree, .x = 0, .z = 0 }).footRadius();
    try std.testing.expectEqual(Refusal.overlap, check(&map, .{ .kind = .tree, .x = 0.01, .z = 0 }, &.{}));
    try std.testing.expectEqual(Refusal.ok, check(&map, .{ .kind = .tree, .x = r * 0.4, .z = 0 }, &.{}));
    try std.testing.expectEqual(Refusal.overlap, check(&map, .{ .kind = .grass, .x = 0.05, .z = 0, .scale = 0.5 }, &.{}));
    try std.testing.expectEqual(Refusal.ok, check(&map, .{ .kind = .grass, .x = 1.5, .z = 0 }, &.{}));
    try std.testing.expectEqual(Refusal.ok, check(&map, .{ .kind = .tree, .x = 0, .z = 0 }, &.{map.placements.items[0].id}));
    var same = Footprint{};
    same.add(.{ .circle = .{ .x = 0, .z = 0, .r = 1 } });
    try std.testing.expectApproxEqAbs(@as(f32, 1), coverage(same.slice(), same.slice()), 0.001);
    var half = Footprint{};
    half.add(.{ .box = .{ .x = 0.5, .z = 0, .w = 0.5, .d = 1, .top = 1 } });
    var whole = Footprint{};
    whole.add(.{ .box = .{ .x = 0, .z = 0, .w = 1, .d = 1, .top = 1 } });
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), coverage(half.slice(), whole.slice()), 0.001);
}

test "footprints built once for a moving group refuse exactly what a fresh check refuses" {
    var map = world.World{};
    defer map.deinit();
    var prng = std.Random.DefaultPrng.init(11);
    const random = prng.random();
    const kinds = [_]Kind{ .tree, .arch, .grass, .rock, .pier, .gate, .brazier, .bush };
    var moving: std.ArrayListUnmanaged(u32) = .{};
    defer moving.deinit(std.testing.allocator);
    for (0..180) |i| {
        const at = [2]f32{ random.float(f32) * 16 - 8, random.float(f32) * 16 - 8 };
        const id = try map.add(roll(kinds[i % kinds.len], random, at[0], at[1]));
        if (i % 5 == 0) try moving.append(std.testing.allocator, id);
    }
    var standing = try Standing.init(std.testing.allocator, &map, &.{}, 400);
    defer standing.deinit(std.testing.allocator);
    try standing.refill(std.testing.allocator, &map, moving.items);
    try std.testing.expect(standing.grid.built);
    var still_standing = try Standing.init(std.testing.allocator, &map, &.{}, 1);
    defer still_standing.deinit(std.testing.allocator);
    try std.testing.expect(!still_standing.grid.built);
    var refused: usize = 0;
    for (0..400) |i| {
        var p = roll(kinds[i % kinds.len], random, random.float(f32) * 16 - 8, random.float(f32) * 16 - 8);
        if (i % 2 == 0) p.id = moving.items[i % moving.items.len];
        const fresh = check(&map, p, moving.items);
        try std.testing.expectEqual(fresh, standing.check(p));
        if (fresh == .overlap) refused += 1;
        p.id = map_placement.unplaced_id;
        try std.testing.expectEqual(check(&map, p, &.{}), still_standing.check(p));
    }
    try std.testing.expect(refused > 0);
    const crowd = 5000;
    for (0..crowd) |_| {
        _ = try map.add(.{ .kind = .grass, .x = 15, .z = 15 });
    }
    try standing.refill(std.testing.allocator, &map, &.{});
    try std.testing.expect(standing.grid.built);
    try std.testing.expectEqual(Refusal.overlap, standing.check(.{ .kind = .grass, .x = 15, .z = 15 }));
}

test "a census refuses exactly what counting the map refuses" {
    var map = world.World{};
    defer map.deinit();
    for (0..arena.max_braziers - 1) |i| _ = try map.add(.{ .kind = .brazier, .x = @as(f32, @floatFromInt(i)) * 2, .z = 0 });
    var spawns: usize = 0;
    const slime_slots = foes.Kind.slime.slotsNeeded();
    while (spawns + slime_slots <= foes.max_slots - 1) : (spawns += slime_slots) _ = try map.add(.{ .kind = .slime, .x = 0, .z = 4 });
    var census = Census.of(&map);
    for (std.enums.values(Kind)) |kind| {
        var counted = map.placements.items.len;
        for (map.placements.items) |p| counted -= @intFromBool(arena.PlacementCap.of(p.kind) != arena.PlacementCap.of(kind) or arena.PlacementCap.of(kind) == null);
        const by_hand = if (arena.PlacementCap.of(kind)) |cap| counted + 1 > cap.limit() or (cap == .spawns and spawns + arena.foeKind(kind).?.slotsNeeded() > foes.max_slots) else false;
        try std.testing.expectEqual(by_hand, census.full(kind));
    }
    _ = try map.add(.{ .kind = .brazier, .x = 40, .z = 0 });
    census.add(.brazier);
    try std.testing.expectEqual(Census.of(&map), census);
    try std.testing.expect(census.full(.standing_torch) and !census.full(.gate));
}

test "a brazier past the cap is refused" {
    var map = world.World{};
    defer map.deinit();
    for (0..arena.max_braziers) |i| _ = try map.add(.{ .kind = .brazier, .x = @as(f32, @floatFromInt(i)) * 2, .z = 0 });
    try std.testing.expectEqual(Refusal.full, check(&map, .{ .kind = .brazier, .x = 0, .z = 9 }, &.{}));
}

test "a rotated arch admits grass in its doorway and refuses grass inside a post" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .arch, .x = 3, .z = -1, .yaw = 90, .shape = defaultShape(.arch) });
    try std.testing.expectEqual(Refusal.ok, check(&map, .{ .kind = .grass, .x = 3, .z = -1 }, &.{}));
    try std.testing.expectEqual(Refusal.overlap, check(&map, .{ .kind = .grass, .x = 3, .z = 0.35 }, &.{}));
}

test "foes are refused once their splits would overflow the foe slots" {
    var map = world.World{};
    defer map.deinit();
    while (!Census.of(&map).full(.slime)) _ = try map.add(.{ .kind = .slime, .x = 0, .z = 0 });
    var spawns: std.BoundedArray(arena.Spawn, arena.max_spawns) = .{};
    for (map.placements.items) |p| try spawns.append(arena.spawnOf(p));
    try std.testing.expect(arena.spawnSlotsNeeded(spawns.constSlice()) <= foes.max_slots);
    try std.testing.expect(arena.spawnSlotsNeeded(spawns.constSlice()) + spawns.get(0).kind.slotsNeeded() > foes.max_slots);
}
