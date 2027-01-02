const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const map_names = @import("map_names.zig");
const map_placement = @import("placement.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const arena_layout = @import("arena_layout.zig");
const arena_motion = @import("arena_motion.zig");
const arena_props = @import("arena_props.zig");
const Recipes = @import("generation.zig").Recipes;
const wood = @import("trunks.zig");
const terrain = @import("terrain.zig");
const bridge = @import("bridge.zig");
const buckets = @import("arena_buckets.zig");
const calc = @import("calc.zig");
const nav = @import("arena_navigation.zig");
const masonry = @import("masonry.zig");
const Placing = @import("placing.zig").Placing;
const scenery = @import("scenery.zig");
const sim_time = @import("sim_time.zig");
const wardrobe = @import("wardrobe.zig");
const world = @import("world.zig");
const wreck = @import("wreck.zig");

const Arena = arena.Arena;
const Block = masonry.Block;
const max_gates = arena.max_gates;
const DropBoulder = arena_props.DropBoulder;
const Layout = arena_layout.Layout;
const OccupiedLadders = arena.OccupiedLadders;
const Tree = wood.Tree;
const V = rl.Vector3;
const actor_radius = terrain.actor_radius;
const avoidProps = arena_motion.avoidProps;
const blocked_sight: f32 = 0;
const body_clearance = terrain.body_clearance;
const brazier_lip_y = arena_props.brazier_lip_y;
const brazier_radius = arena_props.brazier_radius;
const brazier_sides = arena_props.brazier_sides;
const brazier_y = arena_props.brazier_y;
const clearOfProps = arena_motion.clearOfProps;
const clearWalkIn = nav.clearWalkIn;
const clear_sight: f32 = 1;
const distSquaredXZ = calc.distSquaredXZ;
const distXZ = calc.distXZ;
const floor_y = arena_props.floor_y;
const lengthXZ = calc.lengthXZ;
const lintel_y = arena_props.lintel_y;
const moveStep = arena_motion.moveStep;
const pillar_depth = arena_props.pillar_depth;
const pillar_x = arena_props.pillar_x;
const propOf = arena_props.propOf;
fn rimDistance(p: V, t: Tree) f32 {
    var nearest = std.math.inf(f32);
    for (0..wood.rim.len) |i| nearest = @min(nearest, distXZ(closestPointXZ(t.rimPoint(i), t.rimPoint(i + 1), p, 0, 1), p));
    return if (wood.gauge(p.x - t.x, p.z - t.z) < t.footRadius()) -nearest else nearest;
}
const siteOf = arena_props.siteOf;
const testArena = arena.testArena;
const touch_eps = terrain.touch_eps;
const treeContact = arena_motion.treeContact;
const v = V.init;
const closestPointXZ = calc.closestPointXZ;

test "a reset layout holds only its defaults" {
    const scene = try testArena();
    defer scene.destroy();
    const layout = scene.loaded_layout;
    try std.testing.expect(layout.blocks.len != 0 and layout.trees.len != 0 and layout.tree_cells.built);
    layout.reset();
    inline for (std.meta.fields(Layout)) |field| {
        const slot = &@field(layout, field.name);
        if (comptime @typeInfo(field.type) == .@"struct" and @hasDecl(field.type, "clear")) {
            if (comptime @hasField(field.type, "len")) {
                try std.testing.expectEqual(0, slot.len);
            } else if (field.type == @import("list.zig").Flags) {
                try std.testing.expectEqual(0, slot.count());
            } else if (comptime @hasDecl(field.type, "isEmpty")) {
                try std.testing.expect(slot.isEmpty());
            } else try std.testing.expect(!slot.built);
        } else try std.testing.expect(std.meta.eql(slot.*, field.defaultValue().?));
    }
}

test "location boulders fall once and close movement and strikes at touchdown" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .location, .x = 4, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = map_names.boundedName("collapse") });
    _ = try map.add(.{ .kind = .boulder, .x = 2, .z = 0, .location_name = map_names.boundedName("Collapse") });
    const area = try Arena.create();
    defer area.destroy();
    try area.loadPlayable(&map, null);
    const version_before = area.version();
    const before = v(0, 0, 0);
    const after = v(4, 0, 0);
    const strike = v(0, floor_y + 0.5, 0);
    try std.testing.expect(area.clearStrike(strike, strike.add(after)));
    _ = area.advanceBoulders(before, DropBoulder.fall_time);
    try std.testing.expectEqual(DropBoulder.height, area.dropBoulders()[0].lift());
    _ = area.advanceBoulders(after, DropBoulder.fall_time / 2);
    try std.testing.expectApproxEqAbs(0.75 * DropBoulder.height, area.dropBoulders()[0].lift(), touch_eps);
    try std.testing.expect(nav.clearWalkIn(area.loaded_layout, before, after));
    try std.testing.expectEqual(version_before, area.version());
    _ = area.advanceBoulders(v(2, 0, 0), DropBoulder.fall_time);
    try std.testing.expectEqual(@as(usize, 0), area.landedBoulderBlocks().len);
    try std.testing.expect((area.advanceBoulders(after, DropBoulder.fall_time / 2)).isSet(0));
    try std.testing.expectEqual(@as(f32, 0), area.dropBoulders()[0].lift());
    try std.testing.expect(!nav.clearWalkIn(area.loaded_layout, before, after));
    try std.testing.expect(!area.clearStrike(strike, strike.add(after)));
    try std.testing.expect(!(area.advanceBoulders(after, DropBoulder.fall_time)).isSet(0));
    area.resetBoulders();
    try std.testing.expect(nav.clearWalkIn(area.loaded_layout, before, after));
}

test "solid boulder landings rebuild waypoints only when pursuit needs a detour" {
    var map = world.World{};
    defer map.deinit();
    const name = map_names.boundedName("collapse");
    const group = try map.add(.{ .kind = .location, .x = 0, .z = 4, .shape = .{ .w = 2, .d = 2 }, .location_name = name });
    _ = try map.add(.{ .kind = .boulder, .x = 0, .z = 0, .location_name = name });
    _ = try map.add(.{ .kind = .boulder, .x = 3, .z = 0, .lift = -1, .scale = 0.2, .location_name = name });
    _ = try map.add(.{ .kind = .pib, .x = 8, .z = 8 });
    const area = try Arena.create();
    defer area.destroy();
    try area.load(&map);
    try std.testing.expect(area.startBoulders(group));
    const before = area.version();

    const buried = area.advanceBoulders(v(0, 0, 0), DropBoulder.fall_time);
    try std.testing.expect(buried.isSet(1) and !buried.isSet(0));
    try std.testing.expectEqual(before, area.version());
    try std.testing.expect(!area.navigation.routes_dirty);

    try std.testing.expect(area.advanceBoulders(null, DropBoulder.fall_time).isSet(0));
    try std.testing.expectEqual(before + 1, area.version());
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    const direct = v(4, 0, 4);
    try std.testing.expectEqual(direct, area.pursuitTarget(v(-4, 0, 4), direct, false, null));
    try std.testing.expect(area.navigation.routes_dirty);
    try std.testing.expectEqual(@as(usize, 0), area.navigation.routes.points.len);

    const blocked = v(4, 0, 0);
    try std.testing.expect(!std.meta.eql(blocked, area.pursuitTarget(v(-4, 0, 0), blocked, false, null)));
    try std.testing.expect(!area.navigation.routes_dirty);
    try std.testing.expect(area.navigation.routes.points.len > 0);
}

test "restoring boulder falls seats the start against landed collision" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .location, .x = 4, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = map_names.boundedName("collapse") });
    _ = try map.add(.{ .kind = .boulder, .x = 0, .z = 0, .location_name = map_names.boundedName("collapse") });
    _ = try map.add(.{ .kind = .boulder, .x = 2, .z = 0, .lift = -1, .scale = 0.2, .location_name = map_names.boundedName("collapse") });
    const area = try Arena.create();
    defer area.destroy();
    try area.loadPlayable(&map, null);
    const original = area.heroStart();
    _ = area.advanceBoulders(v(4, 0, 0), DropBoulder.fall_time);
    try std.testing.expectEqual(@as(usize, 1), area.landedBoulderBlocks().len);
    try std.testing.expectEqual(@as(f32, 0), area.dropBoulders()[1].lift());
    const progress = area.layoutProgress();
    _ = try area.loadPlayablePrepared(&map, .{ .progress = &progress }, {}, struct {
        fn run(_: void, _: *const wardrobe.Cuts, _: *const terrain.Ground) !void {}
    }.run);
    try std.testing.expect(!std.meta.eql(original, area.heroStart()));
    try std.testing.expect(area.fitsAt(area.heroStart(), actor_radius));
}

test "only an enabled collapse rule overrides a boulder's location trigger" {
    const scripting = @import("map_script.zig");
    var map = world.World{};
    defer map.deinit();
    const name = map_names.boundedName("collapse");
    _ = try map.add(.{ .kind = .location, .x = 4, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = name });
    _ = try map.add(.{ .kind = .boulder, .x = 2, .z = 0, .location_name = name });
    _ = try map.script.addTrigger();
    const rule = &map.script.triggers.items[0];
    rule.location = try scripting.LocationName.fromSlice(name.constSlice());
    rule.actions.values.appendAssumeCapacity(.{ .kind = .collapse_boulders });

    const area = try Arena.create();
    defer area.destroy();
    try area.loadPlayable(&map, null);
    try std.testing.expect(!area.advanceBoulders(v(4, 0, 0), DropBoulder.fall_time).isSet(0));
    const flag = try map.script.addFlag();
    rule.conditions.values.appendAssumeCapacity(.{ .kind = .flag_on, .target = flag });
    rule.conditions.values.appendAssumeCapacity(.{ .kind = .flag_off, .target = flag });
    try area.loadPlayable(&map, null);
    try std.testing.expect(area.advanceBoulders(v(4, 0, 0), DropBoulder.fall_time).isSet(0));
    rule.conditions.values.len = 0;
    rule.enabled = false;
    try area.loadPlayable(&map, null);
    try std.testing.expect(area.advanceBoulders(v(4, 0, 0), DropBoulder.fall_time).isSet(0));
}

pub fn nearSomething(random: std.Random, scene: *const Arena) V {
    const layout = scene.loaded_layout;
    const center = switch (random.uintLessThan(u8, 4)) {
        0 => if (layout.blocks.len > 0) blk: {
            const box = layout.blocks.constSlice()[random.uintLessThan(usize, layout.blocks.len)];
            break :blk v(box.x, 0, box.z);
        } else v(0, 0, 0),
        1 => if (layout.trees.len > 0) blk: {
            const t = layout.trees.constSlice()[random.uintLessThan(usize, layout.trees.len)];
            break :blk v(t.x, 0, t.z);
        } else v(0, 0, 0),
        2 => if (layout.braziers.len > 0) layout.braziers.constSlice()[random.uintLessThan(usize, layout.braziers.len)].contact else v(0, 0, 0),
        else => v((random.float(f32) * 2 - 1) * scene.halfX(), 0, (random.float(f32) * 2 - 1) * scene.halfZ()),
    };
    const x = center.x + (random.float(f32) * 2 - 1) * 2.5;
    const z = center.z + (random.float(f32) * 2 - 1) * 2.5;
    return v(x, scene.rise(x, z), z);
}

test "a strike across a leaning torch's shaft finds it outside the flame's bucket" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .standing_torch, .x = 0, .z = buckets.cell - 0.1, .lean = map_placement.max_lean, .lean_dir = 0 });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const layout = scene.loaded_layout;
    const torch = layout.braziers.constSlice()[0];
    const flame = torch.catches().?;
    try std.testing.expect(flame.base.z - flame.radius > buckets.cell);
    layout.brazier_cells.build(layout.braziers.constSlice(), Layout.brazierRect);
    try std.testing.expect(layout.brazier_cells.built);
    const a = v(-0.3, 0.1, buckets.cell - 0.05);
    const b = v(0.3, a.y, a.z);
    try std.testing.expect(!scene.clearStrike(a, b));
    layout.brazier_cells.built = false;
    try std.testing.expect(!scene.clearStrike(a, b));
}

test "bucketed collision answers match a full scan on flat and rough maps" {
    for ([_][]const u8{ map_bundle.fixture_map, map_bundle.cliffs_fixture }) |name| {
        var map = try map_bundle.loadBundled(name);
        defer map.deinit();
        const edge = buckets.cell;
        const z = -buckets.cell;
        _ = try map.add(.{ .kind = .brazier, .x = edge - 0.7, .z = z });
        _ = try map.add(.{ .kind = .wall_torch, .x = edge + 0.1, .z = z - 0.05 });
        _ = try map.add(.{ .kind = .standing_torch, .x = edge + 0.1, .z = z + 0.25 });
        const scene = try Arena.create();
        defer scene.destroy();
        try scene.load(&map);
        const indexed = scene.loaded_layout;
        try std.testing.expect(indexed.block_cells.built and indexed.tree_cells.built and indexed.ruin_cells.built);
        indexed.brazier_cells.build(indexed.braziers.constSlice(), Layout.brazierRect);
        try std.testing.expect(indexed.brazier_cells.built);
        const full = try std.testing.allocator.create(Layout);
        defer std.testing.allocator.destroy(full);
        full.* = indexed.*;
        full.block_cells.built = false;
        full.tree_cells.built = false;
        full.brazier_cells.built = false;
        const ground = scene.groundMap();
        const probe = v(edge - 0.5, ground.rise(edge - 0.5, z), z);
        const pushed = avoidProps(indexed, ground, probe, probe, actor_radius);
        try std.testing.expectEqual(avoidProps(full, ground, probe, probe, actor_radius), pushed);
        try std.testing.expect(pushed != null and pushed.?.pos.x > edge and pushed.?.pos.z < z - 0.1);
        var prng = std.Random.DefaultPrng.init(11);
        const random = prng.random();
        for (0..3000) |_| {
            const a = nearSomething(random, scene);
            const b = if (random.boolean()) nearSomething(random, scene) else v(a.x + (random.float(f32) * 2 - 1) * 0.5, a.y, a.z + (random.float(f32) * 2 - 1) * 0.5);
            try std.testing.expectEqual(clearWalkIn(full, a, b), clearWalkIn(indexed, a, b));
            try std.testing.expectEqual(avoidProps(full, ground, a, a, actor_radius), avoidProps(indexed, ground, a, a, actor_radius));
            try std.testing.expectEqual(clearOfProps(full, ground, b), clearOfProps(indexed, ground, b));
            try std.testing.expectEqual(moveStep(full, ground, a, b, actor_radius), moveStep(indexed, ground, a, b, actor_radius));
            try std.testing.expectEqual(nav.Navigation.skirtTrunks(full, a, b), nav.Navigation.skirtTrunks(indexed, a, b));
            const high = v(a.x, a.y + random.float(f32) * 2.5, a.z);
            const low = v(b.x, b.y + random.float(f32) * 2.5, b.z);
            const strike = scene.clearStrike(high, low);
            const floor = scene.flightFloor(high);
            const ruins_built = indexed.ruin_cells.built;
            indexed.block_cells.built = false;
            indexed.tree_cells.built = false;
            indexed.ruin_cells.built = false;
            indexed.brazier_cells.built = false;
            defer {
                indexed.brazier_cells.built = true;
                indexed.block_cells.built = true;
                indexed.tree_cells.built = true;
                indexed.ruin_cells.built = ruins_built;
            }
            try std.testing.expectEqual(strike, scene.clearStrike(high, low));
            try std.testing.expectEqual(floor, scene.flightFloor(high));
        }
    }
}

test "a local change leaves blocks, ladders and sight as a full rebuild would" {
    var map = try map_bundle.loadBundled(map_bundle.startingName() orelse map_bundle.fixture_map);
    defer map.deinit();
    const area = try Arena.create();
    defer area.destroy();
    try area.load(&map);
    for (area.groundMap().ladders.constSlice()) |ladder| {
        const foot = ladder.endpoint(.foot);
        const top = ladder.endpoint(.top);
        _ = try map.add(.{ .kind = .explosive_barrel, .x = foot.x, .z = foot.z });
        _ = try map.add(.{ .kind = .explosive_barrel, .x = top.x + 0.2, .z = top.z });
    }
    _ = try map.add(.{ .kind = .drawbridge, .x = 0, .z = 0, .shape = .{ .w = 8, .d = 2 } });
    try area.load(&map);
    const layout = area.loaded_layout;
    try std.testing.expect(layout.kegs.len > 0 and layout.fragile.len > 0 and layout.drop_boulders.len > 0);
    var prng = std.Random.DefaultPrng.init(3);
    const random = prng.random();
    var blocks = std.ArrayList(Block).init(std.testing.allocator);
    defer blocks.deinit();
    var toggled: usize = 0;
    for (0..160) |_| {
        const version = area.version();
        for (0..random.intRangeAtMost(usize, 1, 3)) |_| switch (random.uintLessThan(u8, 3)) {
            0 => {
                const keg = &layout.kegs.slice()[random.uintLessThan(usize, layout.kegs.len)];
                keg.state = if (keg.stands()) .{ .blown = 0 } else .standing;
            },
            1 => {
                const prop = &layout.fragile.slice()[random.uintLessThan(usize, layout.fragile.len)];
                prop.broken = !prop.broken;
            },
            else => {
                const boulder = &layout.drop_boulders.slice()[random.uintLessThan(usize, layout.drop_boulders.len)];
                boulder.age = if (boulder.drops and boulder.age == null) boulder.duration() else null;
                boulder.drops = true;
            },
        };
        var usable: [terrain.max_ladders]bool = undefined;
        const ladders = area.groundMap().ladders.constSlice();
        for (ladders, usable[0..ladders.len]) |ladder, *was| was.* = ladder.usable;
        area.updateBreakableCollision();
        try std.testing.expectEqual(version + 1, area.version());

        blocks.clearRetainingCapacity();
        try blocks.appendSlice(layout.blocks.constSlice()[0..layout.static_blocks]);
        for (layout.drop_boulders.constSlice()) |*b| if (b.solid and b.stands()) try blocks.append(b.prop.box);
        try std.testing.expectEqual(blocks.items.len - layout.static_blocks, layout.landedBoulderBlocks().len);
        for (layout.kegs.constSlice()) |*k| if (k.solid and k.stands()) try blocks.append(k.box);
        for (layout.fragile.constSlice()) |*p| if (p.solid and !p.broken) try blocks.append(p.box);
        for (layout.bridges.constSlice()) |*span| if (!span.landed()) {
            if (span.raisedBox()) |box| try blocks.append(box);
        };
        try std.testing.expectEqualSlices(Block, blocks.items, area.blocks());

        for (ladders, usable[0..ladders.len]) |ladder, was| {
            var fresh = ladder;
            _ = area.groundMap().closeLadder(&fresh, @as(*const Layout, layout), clearOfProps);
            try std.testing.expectEqual(fresh.usable, ladder.usable);
            toggled += @intFromBool(was != ladder.usable);
        }

        for (0..40) |_| {
            const p = nearSomething(random, area);
            var near = layout.blocksNear(p, p, actor_radius);
            var listed: ?usize = null;
            for (blocks.items, 0..) |box, i| {
                if (!buckets.Rect.around(p.x, p.z, actor_radius, actor_radius).overlaps(Layout.blockRect(box))) continue;
                while (listed == null or listed.? < i) listed = near.next() orelse return error.BlockNotFound;
                try std.testing.expectEqual(i, listed.?);
            }
        }

        const eye = floor_y + random.float(f32) * 3;
        const local = try std.testing.allocator.dupe(Block, area.sightBlocksAt(eye, .observer));
        defer std.testing.allocator.free(local);
        for (&area.observer_sections) |*section| {
            section.generation = null;
            section.layout = null;
        }
        try std.testing.expectEqualSlices(Block, area.sightBlocksAt(eye, .observer), local);
        if (random.boolean()) for (&area.observer_sections) |*section| {
            section.eye = floor_y + terrain.eye_lift;
        };
    }
    try std.testing.expect(toggled > 0);
}

test "descending strikes stop at a flat floor as they do on a level patch of rough ground" {
    var map = world.World{};
    defer map.deinit();
    const scene = try Arena.create();
    defer scene.destroy();
    const far_cell = terrain.cellAt(4, 4).?;
    for ([_]i8{ 0, 1 }) |level| {
        map.terrain.levels.put(far_cell, level);
        try scene.loadEditor(&map);
        try std.testing.expectEqual(level == 0, scene.groundMap().flat);
        const start = v(0, floor_y + 0.5, 0);
        const above = v(0, floor_y + 0.1, 3);
        const below = v(0, floor_y - 0.1, 3);
        try std.testing.expect(scene.clearStrike(start, above));
        try std.testing.expect(!scene.clearStrike(start, below));
        try std.testing.expect(!scene.clearStrike(below, start));
    }
}

test "plank bridge rails block side entry while both ends stay open" {
    var map = try map_format.parse(
        \\version: 9
        \\at: wood_bridge 0 0 0 w=8 d=2
    );
    defer map.deinit();
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const landing = scene.nearestGround(v(0, 0, 0)).?;
    try std.testing.expect(landing.y > 0);
    try std.testing.expectEqual(scene.walkingPoint(landing), landing);
    const below = v(landing.x, -1, landing.z);
    try std.testing.expectEqual(landing, scene.playtestStart(below).?);
    const above_ground = struct {
        fn accept(_: void, p: V) bool {
            return p.y > 0;
        }
    }.accept;
    try std.testing.expectEqual(landing, scene.nearestGroundWhere(below, {}, above_ground).?);
    for ([_]f32{ -1, 1 }) |side| {
        const edge = scene.move(v(side * 1.5, 0, 0), v(0, 0, 1));
        try std.testing.expectApproxEqAbs(side * (1 + actor_radius), edge.x, 0.001);
        try std.testing.expectApproxEqAbs(@as(f32, 1), edge.z, 0.001);
        const end = scene.move(v(0, 0, side * 5), v(0, 0, side * 3));
        try std.testing.expectApproxEqAbs(side * 3, end.z, 0.001);
        const corner = scene.move(v(1.1, 0, side * 4.01), v(0.99, 0, side * 3.97));
        try std.testing.expect(corner.x > 1);
        const open = scene.move(v(1.01, 0, side * 4.1), v(0.9, 0, side * 3.99));
        try std.testing.expect(open.x < 1 and @abs(open.z) < 4);
        const through_end = v(0.95, 0, side * 4.01);
        const through_side = v(1.05, 0, side * 3.95);
        try std.testing.expect(scene.move(through_end, through_side).x < 1);
        try std.testing.expect(scene.move(through_side, through_end).x > 1);
    }
}

test "plank bridge rails, strikes and returning footsteps respect the upper and lower routes" {
    var map = try map_bundle.loadBundled(map_bundle.plank_bridges_fixture);
    defer map.deinit();
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const s = scene.bridges()[0];
    const at = s.deck(0, 0.5);
    const edge = scene.move(at, s.deck(2, 0.5));
    try std.testing.expectApproxEqAbs(s.half_width - actor_radius, s.local(edge.x, edge.z).x, 0.001);
    const low = scene.grounded(at);
    try std.testing.expect(scene.clearStrike(low.add(v(0, 1, -2)), low.add(v(0, 1, 2))));
    try std.testing.expect(!scene.clearStrike(at.add(v(0, 1, 0)), low.add(v(0, 1, 0))));
    scene.bridgeFootfall(at);
    _ = scene.advanceBridges(0.1);
    const saved = scene.walkingPoint(at);
    try std.testing.expect(saved.y < at.y);
    scene.restoreBridges(&.{});
    try std.testing.expectEqual(at, scene.playtestStart(saved).?);
    try std.testing.expectEqual(low, scene.playtestStart(low).?);
}

test "standing and landed bridges obstruct strikes and flight through the trunk" {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const span = scene.bridges()[0];
    const upright_pose = bridge.Pose.of(span, 0);
    try std.testing.expectApproxEqAbs(upright_pose.point(0, 0, 1).y - floor_y, scene.flightFloor(span.trunkCenter()), touch_eps);
    scene.fellBridge(0);
    _ = scene.advanceBridges(bridge.fall_time / 2);
    const falling = scene.bridges()[0];
    const falling_pose = bridge.Pose.of(falling, falling.fall.?);
    const above_bank = falling_pose.point(0, 0, 0.5);
    try std.testing.expect(scene.flightFloor(above_bank) >= above_bank.y - floor_y);
    try scene.load(&map);
    const x = span.trunkCenter().x;
    const y = floor_y + span.root.y + masonry.body_height / 2;
    const a = v(x, y, span.root.z - 1);
    const b = v(x, y, span.root.z + 1);
    try std.testing.expect(!scene.clearStrike(a, b));
    try std.testing.expect(!scene.clearStrike(b, a));
    try std.testing.expect(scene.clearStrikeExceptBridge(a, b, 0));
    try std.testing.expect(scene.clearStrike(v(x + 2, y, a.z), v(x + 2, y, b.z)));

    scene.fellBridge(0);
    _ = scene.advanceBridges(bridge.fall_time);
    const middle = span.deck(0, 0.5);
    const deck_y = floor_y + middle.y;
    try std.testing.expectApproxEqAbs(middle.y, scene.flightFloor(middle), touch_eps);
    try std.testing.expect(scene.clearStrike(v(middle.x, deck_y + 0.1, middle.z), v(middle.x, deck_y + 1, middle.z)));
    try std.testing.expect(!scene.clearStrike(v(middle.x, deck_y + 1, middle.z), v(middle.x, deck_y - 0.1, middle.z)));
}

test "gate openings block raised walkers where the lintel meets the body" {
    var map = world.World{};
    defer map.deinit();
    terrain.paint(&map, 0.5, 5, -3, 3, 1);
    _ = try map.add(.{ .kind = .gate, .x = 0, .z = 0 });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);

    const low = v(0, 0, 1);
    try std.testing.expect(scene.fitsAt(v(0, 0, 0), actor_radius));
    try std.testing.expectApproxEqAbs(low.z, scene.move(v(0, 0, -1), low).z, touch_eps);

    const high = v(0.65, terrain.step, 1);
    try std.testing.expect(!scene.fitsAt(v(high.x, high.y, 0), actor_radius));
    try std.testing.expect(scene.move(v(high.x, high.y, -1), high).z < 0);
}

test "an uphill step stops before the raised body reaches arch stones" {
    var map = world.World{};
    defer map.deinit();
    terrain.paint(&map, -0.5, 0.5, 0, 5, 1);
    _ = try map.add(.{ .kind = .ramp, .x = 0, .z = 0, .yaw = 90, .shape = .{ .w = 2, .d = 0.5 } });
    _ = try map.add(.{ .kind = .arch, .x = -0.55, .z = 0, .shape = .{ .w = 3, .d = 0.44, .top = 3.7 } });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);

    const from = v(0, scene.rise(0, -0.77), -0.77);
    const to = v(0, scene.rise(0, -0.72), -0.72);
    try std.testing.expect(to.y > from.y);
    try std.testing.expect(scene.fitsAt(from, actor_radius));
    try std.testing.expect(!scene.fitsAt(to, actor_radius));
    try std.testing.expectEqual(from, scene.move(from, v(to.x, from.y, to.z)));
}

test "an overhead wall leaves the low bank open to movement and sight" {
    var map = world.World{};
    defer map.deinit();
    terrain.paint(&map, -4, 0, -3, 3, 1);
    _ = try map.add(.{ .kind = .wall, .x = -0.25, .z = 0, .shape = .{ .w = 2, .d = 0.44, .top = 2 } });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);

    const from = v(1, 0, -1);
    const to = v(1, 0, 1);
    try std.testing.expect(scene.fitsAt(v(1, 0, 0), actor_radius));
    try std.testing.expectApproxEqAbs(to.z, scene.move(from, to).z, touch_eps);
    try std.testing.expectEqual(to, scene.pursuitTarget(from, to, false, null));
    try std.testing.expectEqual(@as(usize, 0), scene.sightBlocksAt(masonry.body_height, .observer).len);
}

test "a prop beyond a clear dry bank does not steer a step back onto the bridge" {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    _ = try map.add(.{ .kind = .chest, .x = 4.2, .z = -1.75 });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    scene.fellBridge(0);
    _ = scene.advanceBridges(bridge.fall_time);
    const pond = scene.bridges()[0];
    const from = v(3.12, pond.tip.y, -1.97);
    const to = from.add(v(0.03, 0, 0.02));
    try std.testing.expect(pond.support(from.x, from.z, from.y) != null);
    try std.testing.expect(pond.support(to.x, to.z, to.y) == null);
    try std.testing.expectEqual(to, scene.move(from, to));
}

test "a bridge allows a shore slide off the end and a drop into a dry trench" {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    for ([_]f32{ 2.75, 3.25, 3.75, 4.25 }) |x| {
        const cell = terrain.cellAt(x, -1.75).?;
        map.terrain.levels.put(cell, -1);
        map.terrain.water.put(cell, 0);
    }
    const scene = try Arena.create();
    defer scene.destroy();
    map.placements.items[0].z = -2.875;
    try scene.load(&map);
    scene.fellBridge(0);
    scene.fellBridge(1);
    _ = scene.advanceBridges(bridge.fall_time);
    const pond = scene.bridges()[0];
    const trench = scene.bridges()[1];
    try std.testing.expect(pond.landed() and trench.landed());
    const foot = pond.tip.add(v(-0.01, 0, 0.515));
    const toward = foot.add(v(0.03, 0, 0.02));
    const exit = scene.move(foot, toward);
    try std.testing.expect(exit.x > pond.tip.x and scene.fitsAt(exit, actor_radius));
    try std.testing.expect(distXZ(foot, exit) <= distXZ(foot, toward) + touch_eps);
    const rim = trench.deck(trench.widthAt(0.5) - 0.01, 0.5);
    const drop = scene.move(rim, rim.add(v(0, 0, 0.03)));
    try std.testing.expect(scene.walkingHeight(drop) < rim.y - terrain.climb);
}

test "a landed bridge clears a chest below the deck but still meets one on the deck" {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const trench = scene.bridges()[1];
    const center = trench.deck(0, 0.5);
    const id = try map.add(.{ .kind = .chest, .x = center.x, .z = center.z });
    for ([_]bool{ false, true }) |raised| {
        map.get(id).?.lift = if (raised) terrain.step else 0;
        try scene.load(&map);
        scene.fellBridge(1);
        _ = scene.advanceBridges(bridge.fall_time);
        for ([_]V{ trench.root, trench.tip }) |bank| {
            const toward = v(center.x, bank.y, center.z);
            const reached = scene.move(bank, toward);
            if (raised) {
                try std.testing.expect(distXZ(reached, toward) >= @import("chest.zig").half_width);
            } else try std.testing.expectApproxEqAbs(center.x, reached.x, touch_eps);
        }
    }
}

test "landed bridges ignore fire fixtures below the deck" {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const span = scene.bridges()[1];
    const middle = span.deck(0, 0.5);
    const id = try map.add(.{ .kind = .brazier, .x = middle.x, .z = middle.z });
    for ([_]map_placement.Kind{ .brazier, .standing_torch }) |kind| {
        map.get(id).?.kind = kind;
        for ([_]bool{ false, true }) |raised| {
            terrain.paint(&map, middle.x - terrain.cell, middle.x + terrain.cell, middle.z - terrain.cell, middle.z + terrain.cell, if (raised) 0 else -1);
            try scene.load(&map);
            scene.fellBridge(1);
            _ = scene.advanceBridges(bridge.fall_time);
            try std.testing.expect(scene.bridges()[1].landed());
            const fixture = scene.loaded_layout.braziers.constSlice()[0];
            try std.testing.expectEqual(raised, fixture.blocksWalk(.{ .deck = middle.y }));
            try std.testing.expectEqual(!raised, scene.fitsAt(middle, actor_radius));
            const reached = scene.move(span.root, middle);
            try std.testing.expectEqual(!raised, distXZ(reached, middle) <= touch_eps);
        }
    }
}

test "the higher path under an arch meets stone while the lower opening stays clear" {
    var map = world.World{};
    defer map.deinit();
    terrain.paint(&map, 0.5, 5, -3, 3, 1);
    terrain.paint(&map, -3, -0.5, -5, -2.5, 1);
    _ = try map.add(.{ .kind = .arch, .x = 0, .z = 0, .shape = .{ .w = 3, .d = 0.44, .top = 4.8 } });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const upper_end = v(1, terrain.step, 1.25);
    const upper_start = v(1, terrain.step, -1.25);
    const lower_end = v(-1, 0, 1.25);
    try std.testing.expect(!scene.fitsAt(v(1, terrain.step, 0), actor_radius));
    try std.testing.expect(scene.move(upper_start, upper_end).z < 0);
    try std.testing.expectApproxEqAbs(lower_end.z, scene.move(v(-1, 0, -1.25), lower_end).z, touch_eps);
    const detour = scene.pursuitTarget(upper_start, upper_end, false, null);
    try std.testing.expect(@abs(detour.x - upper_start.x) > touch_eps and detour.z < 0);
    var walker = upper_start;
    for (0..8) |_| {
        const next = scene.pursuitTarget(walker, upper_end, false, null);
        walker = scene.move(walker, v(next.x, walker.y, next.z));
        if (distXZ(walker, upper_end) <= touch_eps) break;
    }
    try std.testing.expect(distXZ(walker, upper_end) <= touch_eps);
    walker = v(-1, terrain.step, -4);
    for (0..8) |_| {
        const next = scene.pursuitTarget(walker, lower_end, false, null);
        walker = scene.move(walker, v(next.x, walker.y, next.z));
        walker.y = scene.walkingHeight(walker);
        if (distXZ(walker, lower_end) <= touch_eps) break;
    }
    try std.testing.expect(distXZ(walker, lower_end) <= touch_eps);
}

test "observers at two eye heights keep both sight sections between calls" {
    var map = try map_bundle.loadBundled(map_bundle.cliffs_fixture);
    defer map.deinit();
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const low = scene.loaded_layout.lowest_sight_block + 0.1;
    const high = low + 1.7;
    const first = scene.sightBlocksAt(low, .observer);
    const second = scene.sightBlocksAt(high, .observer);
    try std.testing.expect(std.math.isFinite(low) and first.ptr != second.ptr);
    for (0..3) |_| {
        try std.testing.expectEqual(first.ptr, scene.sightBlocksAt(low, .observer).ptr);
        try std.testing.expectEqual(second.ptr, scene.sightBlocksAt(high, .observer).ptr);
    }
    try std.testing.expectEqual(first.ptr, scene.sightBlocksAt(high + 0.5, .observer).ptr);
    try std.testing.expectEqual(second.ptr, scene.sightBlocksAt(high, .observer).ptr);
}

test "sight follows the arch opening below standing body height" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .arch, .x = 0, .z = 0, .shape = .{ .w = 1.7, .d = 0.46, .top = 2.2 } });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.loadEditor(&map);
    const from = v(0, 0, -3);
    const to = v(0, 0, 3);
    const sight = scene.sight();
    try std.testing.expectEqual(@as(f32, 1), sight.sightTransmission(from, to).object);
    try std.testing.expectEqual(@as(f32, 0), sight.atEye(1.9, .observer).transmission(from, to).object);
}

test "a ladder needs room to step off on the floor before a body can mount or route over it" {
    const scene = try testArena();
    defer scene.destroy();
    var w = world.World{ .floor_w = 8, .floor_d = 8 };
    defer w.deinit();
    _ = try w.add(.{ .kind = .ladder, .x = 3.25, .z = 0.25, .yaw = 90 });
    for (0..terrain.side) |j| for (0..terrain.side) |i| {
        const c = terrain.index(i, j);
        if (terrain.center(c)[0] >= 3.5) w.terrain.levels.put(c, 1);
    };
    try scene.load(&w);
    const from = v(3.5 - actor_radius, 0, 0.25);
    const goal = v(4 - actor_radius, terrain.step, 0.25);
    try std.testing.expect(scene.ladderStart(from, v(1, 0, 0)) == null);
    try std.testing.expectEqual(from, scene.pursuitTarget(from, goal, true, null));
    w.floor_w = 9;
    try scene.load(&w);
    try std.testing.expect(scene.ladderStart(from, v(1, 0, 0)) != null);
    try std.testing.expect(!std.meta.eql(from, scene.pursuitTarget(from, goal, true, null)));
    const ladder = scene.groundMap().ladders.constSlice()[0];
    for ([_]V{ ladder.endpoint(.foot), ladder.endpoint(.top) }) |at| {
        _ = try w.add(.{ .kind = .pier, .x = at.x, .z = at.z, .shape = .{ .w = 0.5, .d = 0.4, .top = 2 } });
        try scene.load(&w);
        try std.testing.expect(scene.ladderStart(from, v(1, 0, 0)) == null);
        try std.testing.expectEqual(from, scene.pursuitTarget(from, goal, true, null));
        _ = w.placements.pop();
    }
}

test "a rising iron gate frees a ladder on the tick it clears the landing" {
    const fixture = @import("game_fixture.zig");
    var map = world.World{};
    defer map.deinit();
    _ = try fixture.ladderCliff(&map, false);
    const area = try fixture.loadedArena(&map);
    defer area.destroy();
    const foot = area.groundMap().ladders.constSlice()[0].endpoint(.foot);
    _ = try map.add(.{ .kind = .iron_gate, .x = foot.x, .z = foot.z, .yaw = 90 });
    try area.load(&map);
    const ladder = &area.groundMap().ladders.constSlice()[0];
    try std.testing.expect(!ladder.usable);
    area.openGate(0);
    for (0..120) |_| {
        area.advanceGates(sim_time.tick);
        const box = area.gates()[0].overhead().?;
        try std.testing.expectEqual(!arena.Gate.spansBody(box, foot.y), ladder.usable);
    }
    try std.testing.expect(ladder.usable);
}

test "a landed boulder closes a ladder and a climber returns to its clear end" {
    var map = world.World{};
    defer map.deinit();
    const fixture = @import("game_fixture.zig");
    const z = fixture.cliff_ladder.z;
    _ = try fixture.ladderCliff(&map, false);
    _ = try map.add(.{ .kind = .location, .x = -3, .z = 0, .shape = .{ .w = 1, .d = 1 }, .location_name = map_names.boundedName("collapse") });
    _ = try map.add(.{ .kind = .boulder, .x = terrain.Ladder.top_standoff, .z = z, .scale = 0.5, .location_name = map_names.boundedName("collapse") });
    _ = try map.add(.{ .kind = .boulder, .x = -terrain.Ladder.foot_standoff, .z = z, .scale = 0.5, .location_name = map_names.boundedName("collapse") });
    const area = try Arena.create();
    defer area.destroy();
    try area.load(&map);
    const heading = v(1, 0, 0);
    const from = v(-terrain.Ladder.foot_standoff, 0, z);
    var climb = area.ladderStart(from, heading).?;
    var pos = from;
    var face = heading;
    try std.testing.expect(!area.climbStep(&climb, &pos, &face, 0.1));
    var occupied = OccupiedLadders.initEmpty();
    occupied.set(climb.ladder);
    const landings = area.advanceBouldersWithClimbers(.{ .hero = v(-3, 0, 0), .ladders = occupied }, DropBoulder.fall_time);
    try std.testing.expect(!area.dropBoulders()[1].landed());
    try std.testing.expect(landings.isSet(0) and !landings.isSet(1));
    try std.testing.expect(area.ladderStart(from, heading) == null);
    const full_climb = terrain.step / terrain.climb_speed;
    try std.testing.expect(!area.climbStep(&climb, &pos, &face, full_climb));
    try std.testing.expect(area.climbStep(&climb, &pos, &face, full_climb));
    try std.testing.expectEqual(from, pos);
    try std.testing.expect(area.advanceBoulders(v(-3, 0, 0), DropBoulder.fall_time).isSet(1));
    for (area.dropBoulders()) |*boulder| try std.testing.expect(boulder.landed());
    area.resetBoulders();
    for (area.dropBoulders()) |*boulder| try std.testing.expect(!boulder.landed());
    try std.testing.expect(area.ladderStart(from, heading) != null);
}

test "a raised ladder drops from its top, then carries climbers and routes and stays down on return" {
    var map = world.World{};
    defer map.deinit();
    const fixture = @import("game_fixture.zig");
    const placed = try fixture.ladderCliff(&map, true);
    const area = try Arena.create();
    defer area.destroy();
    try area.load(&map);
    const ladder = area.groundMap().ladders.constSlice()[0];
    const foot = ladder.endpoint(.foot);
    const top = ladder.endpoint(.top);
    const below = v(-3, 0, fixture.cliff_ladder.z);
    const above = v(3, terrain.step, fixture.cliff_ladder.z);
    try std.testing.expectEqual(placed, ladder.id);
    const stowed = ladder.hang();
    try std.testing.expect(stowed > terrain.Ladder.first_rung + terrain.Ladder.section_rungs * terrain.Ladder.rung_spacing);
    try std.testing.expect(area.ladderReach(foot) == null and area.ladderReach(top) == null);
    try std.testing.expect(area.ladderToDrop(foot) == null);
    try std.testing.expectEqual(@as(?usize, 0), area.ladderToDrop(top));
    try std.testing.expectEqual(below, area.pursuitTarget(below, above, true, null));

    area.dropLadder(0);
    try std.testing.expect(area.ladderToDrop(top) == null);
    try std.testing.expect(!area.advanceLadders(ladder.dropTime() / 2));
    try std.testing.expectApproxEqAbs(stowed * 0.75, area.groundMap().ladders.constSlice()[0].hang(), 1e-5);
    try std.testing.expect(area.ladderReach(foot) == null);
    try std.testing.expect(area.advanceLadders(ladder.dropTime() / 2));
    try std.testing.expectEqual(@as(f32, 0), area.groundMap().ladders.constSlice()[0].hang());
    try std.testing.expect(area.ladderReach(foot) != null and area.ladderReach(top) != null);
    try std.testing.expect(!std.meta.eql(below, area.pursuitTarget(below, above, true, null)));

    const progress = area.layoutProgress();
    try area.load(&map);
    try std.testing.expect(area.ladderReach(foot) == null);
    _ = try area.loadPlayablePrepared(&map, .{ .target = below, .progress = &progress }, {}, Arena.noMapPrepare);
    try std.testing.expect(area.ladderReach(foot) != null);
    try std.testing.expect(area.ladderToDrop(top) == null);
    area.resetLadders();
    try std.testing.expect(area.ladderReach(foot) == null);
    try std.testing.expectEqual(@as(?usize, 0), area.ladderToDrop(top));
}

test "a raised ladder folds at the lip, reaches the ground and carries a climber at every cliff height" {
    const fixture = @import("game_fixture.zig");
    const area = try Arena.create();
    defer area.destroy();
    var previous_time: f32 = 0;
    for (1..terrain.level_count) |levels| {
        var map = world.World{};
        defer map.deinit();
        _ = try fixture.ladderCliff(&map, true);
        const base = terrain.min_level;
        const plateau = base + @as(i8, @intCast(levels));
        var painted = map.cells();
        while (painted.next()) |c| {
            map.terrain.levels.put(c, if (map.terrain.levels.at(c) == 0) base else plateau);
        }
        try area.load(&map);
        const ladder = area.groundMap().ladders.constSlice()[0];
        const stack = ladder.stack();
        const last = stack.sections() - 1;
        try std.testing.expectApproxEqAbs(calc.number(levels) * terrain.step, ladder.high - ladder.low, 1e-3);
        try std.testing.expectApproxEqAbs(terrain.Ladder.stow_depth, ladder.high - (ladder.low + ladder.hang()), terrain.Ladder.rung_spacing / 2 + 1e-3);
        try std.testing.expectEqual(ladder.low, stack.foot(last));
        for (0..last + 1) |i| try std.testing.expectApproxEqAbs(stack.foot(0), stack.foot(i) + stack.lift(i), 1e-3);
        try std.testing.expect(ladder.dropTime() > previous_time);
        previous_time = ladder.dropTime();

        area.dropLadder(0);
        for (0..8) |step| {
            const landed = area.advanceLadders(ladder.dropTime() / 8);
            const falling = area.groundMap().ladders.constSlice()[0].stack();
            for (1..last + 1) |i| {
                const gap = falling.foot(i - 1) + falling.lift(i - 1) - falling.foot(i) - falling.lift(i);
                try std.testing.expect(gap >= -1e-3 and gap <= terrain.Ladder.section_rungs * terrain.Ladder.rung_spacing + 1e-3);
            }
            if (landed) break;
            try std.testing.expect(step < 7);
        }
        const down = area.groundMap().ladders.constSlice()[0].stack();
        for (0..last + 1) |i| try std.testing.expectEqual(@as(f32, 0), down.lift(i));

        var pos = ladder.endpoint(.foot);
        var face = v(ladder.dx, 0, ladder.dz);
        var climb = area.ladderReach(pos).?;
        const dt = sim_time.tick;
        var elapsed: f32 = 0;
        while (!area.climbStep(&climb, &pos, &face, dt)) elapsed += dt;
        try std.testing.expectEqual(ladder.endpoint(.top), pos);
        try std.testing.expectApproxEqAbs((ladder.high - ladder.low) / terrain.climb_speed, elapsed, 4 * dt);
    }
}

test "a prop at a cliff foot blocks the low side and leaves the rim above it open" {
    const low = terrain.levelRise(-1);
    for ([_]map_placement.Kind{ .crate, .brazier }) |kind| {
        var map = world.World{ .floor_w = 16, .floor_d = 16 };
        defer map.deinit();
        terrain.paint(&map, -8, 8, -8, 0, -1);
        _ = try map.add(.{ .kind = kind, .x = 0, .z = -0.3 });
        const scene = try Arena.create();
        defer scene.destroy();
        try scene.load(&map);
        try std.testing.expect(!scene.fitsAt(v(0, low, -0.7), actor_radius));
        try std.testing.expect(scene.fitsAt(v(0, 0, 0.1), actor_radius));
        const along = v(2, 0, 0.1);
        try std.testing.expect(distXZ(along, scene.move(v(-2, 0, 0.1), along)) < touch_eps);
        const rim = v(-0.05, 0, 0.05);
        try std.testing.expectEqual(rim, scene.move(rim, v(rim.x, 0, -0.05)));
        try std.testing.expectEqual(v(0.05, 0, rim.z), scene.move(rim, v(0.05, 0, -0.05)));
        var pos = v(-2, low, -0.75);
        for (0..120) |_| {
            pos = scene.move(pos, v(pos.x + 0.04, low, pos.z));
            try std.testing.expect(scene.fitsAt(pos, actor_radius));
        }
    }
}

test "walking into a narrow gap keeps the body clear of both walls in either placement order" {
    const scene = try Arena.create();
    defer scene.destroy();
    for ([_]f32{ -1, 1 }) |side| {
        var w = world.World{};
        defer w.deinit();
        for ([_]f32{ side, -side }) |sign| {
            _ = try w.add(.{ .kind = .wall, .x = sign * 0.8, .z = 0, .shape = .{ .w = 0.5, .d = 1, .top = 2 } });
        }
        try scene.loadEditor(&w);
        var p = v(0, 0, -1.25);
        for (0..3) |_| {
            p = scene.move(p, v(p.x, p.y, p.z + 0.15));
            for ([_]f32{ -0.3, 0.3 }) |x| try std.testing.expect(distXZ(p, v(x, 0, -1)) >= body_clearance);
            try std.testing.expect(p.z <= -1);
        }
    }
}

test "the floor edge cannot squeeze a moving body into a cliff" {
    const scene = try testArena();
    defer scene.destroy();
    var w = world.World{ .floor_w = 8, .floor_d = 8 };
    defer w.deinit();
    w.terrain.levels.put(terrain.cellAt(3.25, 0.25).?, 1);
    _ = try w.add(.{ .kind = .ladder, .x = 3.25, .z = -0.25 });
    try scene.load(&w);
    const from = v(w.halfX() - actor_radius, 0, -0.34);
    const ground = scene.groundMap();
    try std.testing.expect(ground.clear(from.x, from.z, actor_radius, terrain.climb));
    const to = scene.move(from, v(from.x + 0.11, 0, from.z + 0.11));
    try std.testing.expect(ground.fitsBody(to.x, to.z, 0));
}

test "a body walks off a ledge into a pit it fits but never wedges into a narrower slot" {
    const scene = try testArena();
    defer scene.destroy();
    var w = world.World{ .floor_w = 8, .floor_d = 8 };
    defer w.deinit();
    for (0..terrain.side) |j| for (0..terrain.side) |i| {
        const m = terrain.center(terrain.index(i, j));
        if (@abs(m[0]) > w.halfX() or @abs(m[1]) > w.halfZ()) continue;
        const slot = m[0] > 0 and m[0] < terrain.cell and @abs(m[1]) < 2;
        const pit = m[0] < -1.5;
        w.terrain.levels.put(terrain.index(i, j), if (slot or pit) 0 else 1);
    };
    try std.testing.expect(terrain.cell < 2 * actor_radius);
    try scene.load(&w);
    const ground = scene.groundMap();
    const dt: f32 = @import("driver.zig").frame_dt;
    for ([_]V{ v(1.2, terrain.step, 0), v(-0.8, terrain.step, 3) }, [_]f32{ terrain.step, 0 }) |start, rest| {
        var pos = start;
        var fall: f32 = 0;
        for (0..240) |_| {
            pos = scene.move(pos, v(pos.x - 0.04, pos.y, pos.z));
            scene.settle(&pos, &fall, dt);
        }
        try std.testing.expectEqual(rest, pos.y);
        try std.testing.expect(ground.fitsBody(pos.x, pos.z, pos.y));
    }
}

test "on rough ground a walking body always ends its step standing where it fits" {
    const scene = try testArena();
    defer scene.destroy();
    var prng = std.Random.DefaultPrng.init(7);
    const rand = prng.random();
    const dt: f32 = @import("driver.zig").frame_dt;
    const levels = [_]i8{ -1, 0, 0, 0, 1, 1 };
    for (0..48) |case| {
        var w = world.World{ .floor_w = 8, .floor_d = 8 };
        defer w.deinit();
        for (0..terrain.side) |j| for (0..terrain.side) |i| {
            const m = terrain.center(terrain.index(i, j));
            if (@abs(m[0]) > w.halfX() or @abs(m[1]) > w.halfZ()) continue;
            w.terrain.levels.put(terrain.index(i, j), levels[rand.uintLessThan(usize, levels.len)]);
        };
        for (0..3) |_| {
            const yaw: f32 = @floatFromInt(90 * rand.uintLessThan(u32, 4));
            _ = try w.add(.{ .kind = .ramp, .x = rand.float(f32) * 5 - 2.5, .z = rand.float(f32) * 5 - 2.5, .yaw = yaw, .shape = .{ .w = 1.5, .d = 1 } });
        }
        try scene.load(&w);
        const ground = scene.groundMap();
        for (0..6) |_| {
            var pos = v(rand.float(f32) * 7 - 3.5, 0, rand.float(f32) * 7 - 3.5);
            pos.y = ground.rise(pos.x, pos.z);
            if (!ground.fitsBody(pos.x, pos.z, pos.y)) continue;
            var fall: f32 = 0;
            for (0..120) |frame| {
                pos = scene.move(pos, calc.offsetXZ(pos, calc.randomHeading(rand), 0.07));
                scene.settle(&pos, &fall, dt);
                if (fall != 0) continue;
                if (!ground.fitsBody(pos.x, pos.z, pos.y)) {
                    std.debug.print("wedged: case {d} frame {d} at {d:.3} {d:.3} {d:.3}\n", .{ case, frame, pos.x, pos.y, pos.z });
                    return error.Wedged;
                }
            }
        }
    }
}

test "landing searches keep the first tied cell and fall back beyond the local window" {
    const scene = try testArena();
    defer scene.destroy();
    var map = world.World{};
    defer map.deinit();
    try scene.load(&map);
    const half = terrain.cell / 2;
    try std.testing.expectEqual(v(-half, 0, -half), scene.nearestGround(v(0, 0, 0)).?);
    const far = v(map.floor().hx + 10, 0, 0);
    const spot = scene.nearestGround(far).?;
    try std.testing.expectEqual(-half, spot.z);
    try std.testing.expect(scene.fitsAt(spot, actor_radius));
    try std.testing.expect(!scene.fitsAt(v(spot.x + terrain.cell, 0, spot.z), actor_radius));
}

test "a playtest can start on a raised step but cannot start in the pond" {
    const scene = try testArena();
    defer scene.destroy();
    var w = try map_bundle.loadBundled(map_bundle.terrain_fixture);
    defer w.deinit();
    try scene.load(&w);
    try std.testing.expect(scene.groundMap().wet(0, -7));
    try std.testing.expect(scene.playtestStart(v(0, 0, -7)) == null);
    try std.testing.expectEqual(v(3, terrain.step, 4), scene.playtestStart(v(3, 0, 4)).?);

    const previous = scene.version();
    w.start = .{ .x = 0, .z = -7 };
    try std.testing.expectError(error.BlockedStart, scene.loadPlayable(&w, null));
    try std.testing.expectEqual(previous, scene.version());
    w.start = .{ .x = 3, .z = 4 };
    try scene.loadPlayable(&w, null);
    try std.testing.expectEqual(v(3, terrain.step, 4), scene.heroStart());
}

test "the title validates and seats the hero before gameplay prepares routes" {
    const scene = try Arena.create();
    defer scene.destroy();
    var map = try map_bundle.loadBundled(map_bundle.terrain_fixture);
    defer map.deinit();
    _ = try map.add(.{ .kind = .pib, .x = 4, .z = 4 });
    map.start = .{ .x = 0, .z = -7 };
    try std.testing.expectError(error.BlockedStart, scene.loadTitle(&map, .{}));
    map.start = .{ .x = 3, .z = 4 };
    try scene.loadTitle(&map, .{});
    const title_start = scene.heroStart();
    try std.testing.expectEqual(v(3, terrain.step, 4), title_start);
    try std.testing.expectEqual(@as(usize, 0), scene.navigation.routes.points.len);

    try scene.loadPlayable(&map, null);
    try std.testing.expectEqual(title_start, scene.heroStart());
    try std.testing.expect(scene.navigation.routes.points.len > 0);
}

test "a foe-free playable map builds waypoints only when needed for a detour" {
    var map = world.World{ .start = .{ .x = -4 } };
    defer map.deinit();
    _ = try map.add(.{ .kind = .brazier, .x = 0, .z = 0 });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.loadPlayable(&map, null);
    try std.testing.expect(scene.navigation.routes_dirty and scene.navigation.routes.points.len == 0);

    const clear = v(4, 0, 4);
    try std.testing.expectEqual(clear, scene.pursuitTarget(v(-4, 0, 4), clear, false, null));
    try std.testing.expect(scene.navigation.routes_dirty and scene.navigation.routes.points.len == 0);

    const blocked = v(4, 0, 0);
    try std.testing.expect(!std.meta.eql(blocked, scene.pursuitTarget(scene.heroStart(), blocked, false, null)));
    try std.testing.expect(!scene.navigation.routes_dirty and scene.navigation.routes.points.len > 0);
}

test "arches admit a standing body, sight and blade through the doorway and block each at the jamb" {
    const scene = try testArena();
    defer scene.destroy();
    const arch = scene.ruins()[0].site;
    const jamb = arch.x - masonry.archPost(arch.w);
    const near = v(arch.x, 0, arch.z - 1.5);
    const far = v(arch.x, 0, arch.z + 1.5);
    try std.testing.expect(scene.clearWalk(near, far));
    try std.testing.expectApproxEqAbs(far.z, scene.move(near, far).z, 0.0001);
    try std.testing.expectEqual(far, scene.pursuitTarget(near, far, false, null));
    try std.testing.expectEqual(clear_sight, scene.sight().sightCoverage(near, far));
    try std.testing.expect(scene.clearStrike(v(near.x, 1.2, near.z), v(far.x, 1.2, far.z)));
    const crown_y = arch.top - 0.1;
    try std.testing.expect(!scene.clearStrike(v(near.x, crown_y, near.z), v(far.x, crown_y, far.z)));
    const a = v(jamb, 0, near.z);
    const b = v(jamb, 0, far.z);
    try std.testing.expect(!scene.clearWalk(a, b));
    try std.testing.expectApproxEqAbs(arch.z - arch.d - actor_radius, scene.move(a, b).z, 0.0001);
    try std.testing.expectEqual(blocked_sight, scene.sight().sightCoverage(a, b));
    try std.testing.expect(!scene.clearStrike(v(jamb, 0.8, a.z), v(jamb, 0.8, b.z)));
    try std.testing.expect(scene.clearWalk(a, scene.pursuitTarget(a, b, false, null)));
    const broken = scene.ruins()[3].site;
    const stump = broken.x + masonry.archPost(broken.w);
    try std.testing.expect(!scene.clearStrike(v(stump, 0.3, broken.z - 1), v(stump, 0.3, broken.z + 1)));
    try std.testing.expect(scene.clearStrike(v(stump, 1.3, broken.z - 1), v(stump, 1.3, broken.z + 1)));
}

test "walking collision includes a lowered arch crown and excludes a buried wall" {
    const scene = try Arena.create();
    defer scene.destroy();
    var w = world.World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .arch, .x = 0, .z = 0, .lift = -map_placement.max_lift, .shape = .{ .w = 1.7, .d = 0.46, .top = 3.1 } });
    _ = try w.add(.{ .kind = .wall, .x = 5, .z = 0, .lift = -map_placement.max_lift, .shape = .{ .w = 1.7, .d = 0.46, .top = 0.8 } });
    try scene.load(&w);
    try std.testing.expect(!scene.clearWalk(v(0, 0, -1.5), v(0, 0, 1.5)));
    try std.testing.expect(!scene.clearStrike(v(0, 1.65, -1.5), v(0, 1.65, 1.5)));
    try std.testing.expect(scene.clearWalk(v(5, 0, -1.5), v(5, 0, 1.5)));
}

test "a sunk wall still blocks the low bank it extends over" {
    const scene = try Arena.create();
    defer scene.destroy();
    var w = world.World{};
    defer w.deinit();
    terrain.paint(&w, 0, terrain.cell, 0, terrain.cell, 1);
    _ = try w.add(.{ .kind = .wall, .x = 0.25, .z = 0.25, .lift = -map_placement.max_lift, .shape = .{ .w = 2, .d = 0.45, .top = 0.8 } });
    terrain.paint(&w, -4, -3, -1, 1, 1);
    _ = try w.add(.{ .kind = .arch, .x = -5, .z = 0, .shape = .{ .w = 1.7, .d = 0.46, .top = 3.1 } });
    try scene.loadEditor(&w);
    try std.testing.expect(!scene.fitsAt(v(1.5, 0, 0.25), actor_radius));
    try std.testing.expect(!scene.clearStrike(v(1.5, 1.5, -1), v(1.5, 1.5, 1.5)));
    try std.testing.expect(scene.clearWalk(v(-5, 0, -1.5), v(-5, 0, 1.5)));
}

test "a fully buried trunk leaves the start and pursuit path clear" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .bush, .x = 0, .z = 0, .lift = -map_placement.max_lift, .scale = map_placement.min_scale });
    const area = try Arena.create();
    defer area.destroy();
    try area.loadPlayableWithRecipes(&map, null, .{ .tree = .{ .trunk_height = .tall } });
    const center = v(0, 0, 0);
    const from = v(-1, 0, 0);
    const to = v(1, 0, 0);
    try std.testing.expectEqual(center, area.heroStart());
    try std.testing.expect(distSquaredXZ(center, area.move(from, center)) < touch_eps * touch_eps);
    try std.testing.expectEqual(to, nav.Navigation.skirtTrunks(area.loaded_layout, from, to));

    terrain.paint(&map, 0, 3, -2, 2, 1);
    map.placements.items[0].x = 0.005;
    try area.load(&map);
    try std.testing.expectEqual(terrain.step, area.rise(0.005, 0));
    try std.testing.expect(!area.loaded_layout.buried_trunks.isSet(0));

    map.fill(.levels, 0);
    map.placements.items[0].x = 0;
    map.placements.items[0].lift = 0;
    try area.load(&map);
    try std.testing.expect(distSquaredXZ(center, area.move(from, center)) > touch_eps * touch_eps);
    try std.testing.expect(!std.meta.eql(to, nav.Navigation.skirtTrunks(area.loaded_layout, from, to)));
}

test "trees block strikes below the crown, block sight and divert pursuit" {
    const scene = try testArena();
    defer scene.destroy();
    scene.applyTrunks(.{});
    try std.testing.expect(scene.trees().len >= 20);
    for (scene.trees(), 0..) |t, i| {
        const side = v(t.x - t.radius() - actor_radius - 0.3, 0, t.z);
        const far = v(t.x + t.radius() + actor_radius + 0.3, 0, t.z);
        const trunk = &scene.trunk_profiles[i];
        const chest = trunk.nodes[2].p;
        try std.testing.expect(!scene.clearStrike(v(side.x, chest.y, chest.z), v(far.x, chest.y, chest.z)));
        try std.testing.expect(scene.clearStrike(v(side.x, scene.trunk_profiles[i].tip().y + 0.1, side.z), v(far.x, scene.trunk_profiles[i].tip().y + 0.1, far.z)));
        try std.testing.expectEqual(blocked_sight, scene.sight().sightCoverage(side, far));
        try std.testing.expectEqual(clear_sight, scene.sight().sightCoverage(side, v(t.x, 0, t.z)));
        const r = t.footRadius();
        const grazing = v(t.x + r * 0.84, 0, t.z + r * 0.84);
        try std.testing.expectEqual(clear_sight, scene.sight().sightCoverage(grazing, v(grazing.x + 0.05, 0, grazing.z - 0.05)));
        const stopped = scene.move(side, v(t.x, 0, t.z + 0.001));
        try std.testing.expect(distXZ(stopped, v(t.x, 0, t.z)) >= t.radius() + actor_radius - 0.0001);
        const detour = scene.pursuitTarget(side, far, false, null);
        try std.testing.expect(!calc.segmentCrossesXZ(side, detour, v(t.x, 0, t.z), t.radius() + actor_radius) and distXZ(detour, far) > 0.1);
    }
}

test "solid scenery stops blades and sets flight clearance" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .boulder, .x = 4, .z = 0, .yaw = 30 });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const box = scene.loaded_layout.props.constSlice()[0].box;
    const mid = (box.bottom + box.top) / 2;
    try std.testing.expect(!scene.clearStrike(v(2, mid, 0), v(6, mid, 0)));
    try std.testing.expect(scene.clearStrike(v(2, box.top + 0.1, 0), v(6, box.top + 0.1, 0)));
    try std.testing.expectApproxEqAbs(box.top - floor_y, scene.flightFloor(v(4, 0, 0)), 0.0001);
}

test "a solid prop buried in raised ground leaves the path open" {
    var map = world.World{};
    defer map.deinit();
    terrain.paint(&map, -4, 4, -4, 4, 1);
    const id = try map.add(.{ .kind = .rock, .x = 0, .z = 0, .yaw = 30, .scale = 0.8, .lift = -map_placement.max_lift });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const from = v(-2, terrain.step, 0);
    const to = v(2, terrain.step, 0);
    try std.testing.expectEqual(v(0, terrain.step, 0), scene.playtestStart(v(0, 0, 0)).?);
    const reached = scene.move(from, to);
    try std.testing.expectApproxEqAbs(to.x, reached.x, touch_eps);
    try std.testing.expectEqual(to.y, reached.y);
    try std.testing.expectEqual(to.z, reached.z);
    try std.testing.expectEqual(to, scene.pursuitTarget(from, to, true, null));
    map.get(id).?.lift = 0;
    try scene.load(&map);
    try std.testing.expect(!scene.fitsAt(v(0, terrain.step, 0), actor_radius));
}

test "a leaned shipwreck blocks movement through its lower bow and leaves room beneath the stem" {
    var map = world.World{};
    defer map.deinit();
    const p = map_placement.Placement{ .kind = .shipwreck, .x = 3, .z = 2, .yaw = 300, .scale = 1.42, .lean = 28.5, .lean_dir = 28, .lift = -0.18 };
    _ = try map.add(p);
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const prop = propOf(p);
    const bow = prop.wings.?[wreck.bow_blocks - 1];
    const center = v(bow.x, 0, bow.z);
    const front = bow.world(0, bow.d + actor_radius + 0.5);
    const from = v(front.x, 0, front.y);
    try std.testing.expect(!prop.box.within(center.x, center.z, actor_radius));
    try std.testing.expect(scene.fitsAt(from, actor_radius));
    try std.testing.expect(!scene.fitsAt(center, actor_radius));
    try std.testing.expect(distSquaredXZ(scene.move(from, center), center) > actor_radius * actor_radius);
    const stem = v(-0.18, 0, 5.3);
    const left = v(-1.1, 0, stem.z);
    const right = v(0.8, 0, stem.z);
    try std.testing.expect(scene.fitsAt(stem, actor_radius));
    try std.testing.expectApproxEqAbs(right.x, scene.move(left, right).x, touch_eps);
}

test "a leaned tent's eaves lean with it" {
    const upright = map_placement.Placement{ .kind = .tent, .x = 3, .z = 2, .yaw = 40, .scale = 1.3 };
    var leaned = upright;
    leaned.lean = 25;
    leaned.lean_dir = 65;
    for (propOf(upright).wings.?, propOf(leaned).wings.?) |eave, got| {
        const lean = @import("trunks.zig").Lean.degrees(leaned.lean, leaned.lean_dir);
        for (eave.corners()) |corner| for ([_]f32{ eave.bottom, eave.top }) |y| {
            const offset = lean.apply(v(corner.x - upright.x, y - masonry.floor_y, corner.y - upright.z));
            try std.testing.expect(got.within(upright.x + offset.x, upright.z + offset.z, touch_eps));
            try std.testing.expect(masonry.floor_y + offset.y <= got.top + touch_eps);
        };
    }
}

test "grounded crates and barrels are solid props with no chest state" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .crate, .x = 4, .z = 0, .yaw = 30 });
    _ = try map.add(.{ .kind = .barrel, .x = 4, .z = 3, .scale = 1.2 });
    _ = try map.add(.{ .kind = .plank, .x = 4, .z = -3 });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    try std.testing.expectEqual(@as(usize, 0), scene.chests().len);
    try std.testing.expectEqual(@as(usize, 2), scene.blocks().len);
    for (scene.blocks()) |box| {
        const mid = (box.bottom + box.top) * 0.5;
        try std.testing.expect(!scene.clearStrike(v(2, mid, box.z), v(6, mid, box.z)));
        try std.testing.expect(!scene.fitsAt(v(box.x, 0, box.z), actor_radius));
    }
}

test "flight clears a leaning trunk above its displaced tip" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .tree, .x = 0, .z = 0, .scale = 2, .seed = 77, .lean = 30, .lean_dir = 90 });
    const scene = try Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    scene.applyTrunks(.{ .tree = .{ .trunk_height = .tall } });
    const tip = scene.trunk_profiles[0].tip();
    try std.testing.expect(lengthXZ(tip) > scene.trees()[0].footRadius() + actor_radius);
    try std.testing.expectApproxEqAbs(tip.y - floor_y, scene.flightFloor(tip), 0.0001);
    try std.testing.expectEqual(@as(f32, 0), scene.flightFloor(v(scene.trunk_reach[0] + actor_radius + 1, 0, 0)));
}

test "a body pushed off a trunk clears its octagonal foot by its radius and a clear body stays put" {
    const t = Tree{ .x = 1, .z = -2, .scale = 1.1, .seed = 0, .snag = false };
    for (0..24) |ring| for (0..64) |step| {
        const angle = @as(f32, @floatFromInt(step)) * (std.math.tau / 64.0) + 0.01;
        const reach = (t.footRadius() + actor_radius) * @as(f32, @floatFromInt(ring)) / 20;
        const p = v(t.x + reach * @cos(angle), 0, t.z + reach * @sin(angle));
        const out = treeContact(p, t, actor_radius);
        if (rimDistance(p, t) >= actor_radius) try std.testing.expectEqual(p, out) else try std.testing.expectApproxEqAbs(actor_radius, rimDistance(out, t), 0.0001);
    };
}

test "edited tree recipes move the blade contact with the visible octagonal rings" {
    const scene = try testArena();
    defer scene.destroy();
    scene.applyTrunks(.{ .tree = .{ .trunk = .windswept, .seed_variation = 471 }, .snag = .{ .trunk = .leaning, .seed_variation = 53 } });
    defer scene.applyTrunks(.{});
    for (scene.trunk_profiles[0..scene.trees().len]) |*trunk| {
        for (trunk.nodes[0 .. trunk.len - 1], trunk.nodes[1..trunk.len]) |low, high| {
            const center = v((low.p.x + high.p.x) / 2, (low.p.y + high.p.y) / 2, (low.p.z + high.p.z) / 2);
            const radius = (low.r + high.r) / 2;
            const face = center.x + radius;
            try std.testing.expect(scene.clearStrike(v(face + 0.003, center.y, center.z - 0.01), v(face + 0.003, center.y, center.z + 0.01)));
            try std.testing.expect(!scene.clearStrike(v(face - 0.003, center.y, center.z - 0.01), v(face - 0.003, center.y, center.z + 0.01)));
        }
    }
}

test "a trunk segment stops the blade whichever way it runs" {
    const scene = try testArena();
    defer scene.destroy();
    scene.applyTrunks(.{});
    for (scene.trunk_profiles[0..scene.trees().len]) |*trunk| std.mem.reverse(@TypeOf(trunk.nodes[0]), trunk.nodes[0..trunk.len]);
    for (scene.trunk_profiles[0..scene.trees().len]) |*trunk| {
        for (trunk.nodes[0 .. trunk.len - 1], trunk.nodes[1..trunk.len]) |high, low| {
            const center = v((low.p.x + high.p.x) / 2, (low.p.y + high.p.y) / 2, (low.p.z + high.p.z) / 2);
            const face = center.x + (low.r + high.r) / 2;
            try std.testing.expect(scene.clearStrike(v(face + 0.003, center.y, center.z - 0.01), v(face + 0.003, center.y, center.z + 0.01)));
            try std.testing.expect(!scene.clearStrike(v(face - 0.003, center.y, center.z - 0.01), v(face - 0.003, center.y, center.z + 0.01)));
        }
    }
}

test "trunk profiles keep the applied recipes across a reload" {
    const scene = try testArena();
    defer scene.destroy();
    const edited = Recipes{ .tree = .{ .trunk = .windswept, .seed_variation = 471 } };
    scene.applyTrunks(edited);
    defer scene.applyTrunks(.{});
    const before = scene.trunk_profiles[0];
    var w = try map_bundle.loadBundled(map_bundle.fixture_map);
    defer w.deinit();
    try scene.load(&w);
    try std.testing.expect(scene.clearStrike(v(-100, 1, -100), v(-99, 1, -100)));
    try std.testing.expectEqual(before.len, scene.trunk_profiles[0].len);
    for (before.nodes[0..before.len], scene.trunk_profiles[0].nodes[0..before.len]) |a, b| try std.testing.expectEqual(a.p, b.p);
}

test "a failed map preparation keeps the live layout and trunk recipes" {
    const scene = try testArena();
    defer scene.destroy();
    const before = scene.version();
    const recipes = scene.trunk_recipes;
    const changed = Recipes{ .tree = .{ .trunk = .windswept, .seed_variation = 471 } };
    var w = try map_bundle.loadBundled(map_bundle.fixture_map);
    defer w.deinit();
    const Preparation = struct {
        fn fail(_: void, _: *const wardrobe.Cuts, _: *const terrain.Ground) error{PreparationFailed}!void {
            return error.PreparationFailed;
        }
    };
    try std.testing.expectError(error.PreparationFailed, scene.loadPrepared(&w, changed, {}, Preparation.fail));
    try std.testing.expectEqual(before, scene.version());
    try std.testing.expectEqualDeep(recipes, scene.trunk_recipes);
    try scene.loadPrepared(&w, changed, {}, Arena.noMapPrepare);
    try std.testing.expect(scene.version() != before);
    try std.testing.expectEqualDeep(changed, scene.trunk_recipes);
}

test "a blocker below the eye hides nothing past it, while one rising above the eye still does" {
    const scene = try testArena();
    defer scene.destroy();
    var w = try map_bundle.loadBundled(map_bundle.cliffs_fixture);
    defer w.deinit();
    try scene.load(&w);
    scene.applyTrunks(.{});
    var wall_top = -std.math.inf(f32);
    for (scene.blocks()) |box| wall_top = @max(wall_top, box.top);
    const above = v(2.5, terrain.step, -1);
    const eye = scene.sight().forSource(above, .observer).eye;
    try std.testing.expect(wall_top < eye);
    try std.testing.expectEqual(clear_sight, scene.sight().sightCoverage(above, v(-4, 0, -1)));
    try std.testing.expectEqual(blocked_sight, scene.sight().sightCoverage(v(-0.5, 0, -1), v(-4, 0, -1)));
    const trunk = scene.trees()[1];
    try std.testing.expect(scene.trunk_tops[1] > eye);
    try std.testing.expectEqual(blocked_sight, scene.sight().sightCoverage(v(2.5, terrain.step, trunk.z), v(-3.5, 0, trunk.z)));
}

test "a merged ruin box stands as tall as the tallest stone it covers below body height" {
    const scene = try testArena();
    defer scene.destroy();
    var w = world.World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .wall, .x = 0, .z = 0, .shape = .{ .w = 1.6, .d = 0.45, .top = 2.2 } });
    try scene.load(&w);
    const fabric = masonry.Fabric.build(siteOf(w.placements.items[0]));
    var tallest: f32 = masonry.floor_y;
    for (fabric.stones[0..fabric.count]) |stone| if (stone.localFootprint(masonry.body_height)) |foot| {
        tallest = @max(tallest, foot.top);
    };
    var top: f32 = masonry.floor_y;
    for (scene.blocks()) |box| top = @max(top, box.top);
    try std.testing.expectEqual(tallest, top);
}

test "flight clears a gate lintel and the remaining upper courses of a turned wall" {
    const scene = try Arena.create();
    defer scene.destroy();
    var w = world.World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .gate, .x = 7, .z = 2 });
    _ = try w.add(.{ .kind = .wall, .x = 0, .z = 0, .yaw = 90, .lift = 0.5, .shape = .{ .w = 2, .d = 0.45, .top = 5 } });
    try scene.loadEditor(&w);
    try std.testing.expectApproxEqAbs(scene.gates()[0].lintel().?.top - floor_y, scene.flightFloor(v(7, 0, 2)), 0.0001);
    try std.testing.expectApproxEqAbs(@as(f32, 5.5) - floor_y, scene.flightFloor(v(0, 0, 1.5)), 0.0001);
    try std.testing.expect(scene.flightFloor(v(0, 0, -1.5)) < 3);
    try std.testing.expectEqual(@as(f32, 0), scene.flightFloor(v(2, 0, 1.5)));
}

test "gate reach covers turned posts, lintels, lifted iron and wide fog" {
    var w = world.World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .gate, .x = -12, .z = 0 });
    _ = try w.add(.{ .kind = .iron_gate, .x = 0, .z = 0, .yaw = 87 });
    _ = try w.add(.{ .kind = .fog_door, .x = 12, .z = 0, .yaw = 5, .shape = .{ .w = 4, .top = 5 } });
    const scene = try Arena.loaded(&w);
    defer scene.destroy();
    scene.openGate(1);
    scene.advanceGates(arena.Gate.lift_time);
    try std.testing.expect(scene.clearStrike(v(0, 1, -0.1), v(0, 1, 0.1)));
    const beside = v(0, 1, 1.5);
    try std.testing.expect(scene.clearStrike(beside, beside));
    try std.testing.expect(scene.flightFloor(beside) >= arena.Gate.iron_post_height);
    for (scene.gates()) |gate| {
        const reach = gate.collisionReach();
        const far = v(gate.x, 1, gate.z + 8);
        try std.testing.expect(!arena.segmentNear(far, far, gate.x, gate.z, reach, reach));
        for (gate.solids().constSlice()) |box| {
            for ([_]f32{ -1, 1 }) |side| {
                const corner = box.world(side * (box.w - 0.001), box.d - 0.001);
                const p = v(corner.x, (box.bottom + box.top) / 2, corner.y);
                try std.testing.expect(!scene.clearStrike(p, p));
                try std.testing.expect(scene.flightFloor(p) >= box.top - floor_y);
            }
        }
    }
}

test "strikes can skim the gatepost face and cross over brazier rims" {
    const scene = try testArena();
    defer scene.destroy();
    const gate = scene.gates()[0];
    const front = gate.z + pillar_depth / 2;
    try std.testing.expect(!scene.clearStrike(v(0, lintel_y, gate.z - 1), v(0, lintel_y, gate.z + 1)));
    try std.testing.expect(!scene.clearStrike(v(0.7, 1, front - 0.002), v(2.1, 1, front - 0.002)));
    try std.testing.expect(scene.clearStrike(v(0.7, 1, front + 0.002), v(2.1, 1, front + 0.002)));
    const b = scene.braziers()[0].pos;
    try std.testing.expect(!scene.clearStrike(v(b.x - 1, 0.3, b.z), v(b.x + 1, 0.3, b.z)));
    try std.testing.expect(scene.clearStrike(v(b.x - 1, b.y, b.z), v(b.x + 1, b.y, b.z)));
    try std.testing.expect(scene.clearStrike(v(b.x - 1, 0.05, b.z + 0.36), v(b.x + 1, 0.05, b.z + 0.36)));
}

test "a seated brazier carries its light, strikes and walking footprint through its pose" {
    const scene = try testArena();
    defer scene.destroy();
    var w = world.World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .brazier, .x = 3, .z = 2, .yaw = 45, .lean = 30, .lean_dir = 90, .scale = 2, .lift = 1 });
    try scene.load(&w);
    const bowl = scene.braziers()[0];
    try std.testing.expectApproxEqAbs(@as(f32, 3 + (brazier_y - floor_y)), bowl.pos.x, 0.0001);
    try std.testing.expectApproxEqAbs(@as(f32, 2), bowl.pos.z, 0.0001);
    const p = v(0.12, 0.35, -0.21);
    const back = bowl.local(bowl.world(p));
    try std.testing.expectApproxEqAbs(p.x, back.x, 0.0001);
    try std.testing.expectApproxEqAbs(p.y, back.y, 0.0001);
    try std.testing.expectApproxEqAbs(p.z, back.z, 0.0001);
    try std.testing.expect(!scene.clearStrike(bowl.world(v(-1, 0.3, 0)), bowl.world(v(1, 0.3, 0))));
    try std.testing.expect(scene.clearStrike(bowl.world(v(-1, brazier_y, 0)), bowl.world(v(1, brazier_y, 0))));
    const rim = @import("paper.zig").ring(brazier_sides, v(0, brazier_lip_y, 0), brazier_radius, brazier_radius);
    for (rim, 0..) |a, i| {
        const b = rim[(i + 1) % rim.len];
        const x = (a.x + b.x) / 2;
        const z = (a.z + b.z) / 2;
        for ([_]f32{ 0.99, 1.01 }) |scale| {
            const from = bowl.world(v(x * scale, brazier_lip_y + 0.01, z * scale));
            const to = bowl.world(v(x * scale, brazier_lip_y - 0.001, z * scale));
            try std.testing.expectEqual(scale > 1, scene.clearStrike(from, to));
        }
    }
    const contact = scene.move(v(bowl.contact.x, 0, 5), bowl.contact);
    try std.testing.expectApproxEqAbs(actor_radius + bowl.radius, distXZ(contact, bowl.contact), 0.0001);
}

const lit_scenery = [_]struct { kind: map_placement.Kind, holder: wardrobe.Part }{
    .{ .kind = .campfire, .holder = .campfire_logs },
    .{ .kind = .smoldering_campfire, .holder = .smoldering_logs },
    .{ .kind = .lantern_post, .holder = .lantern_post_iron },
    .{ .kind = .wagon, .holder = .wagon_brass },
    .{ .kind = .wunda, .holder = .wunda_staff },
};

const candlelit = [_]map_placement.Kind{ .candles, .melting_candles, .candelabra, .ritual_stand };

test "scenery fires burn inside the part that holds them, however the prop is posed" {
    const scene = try testArena();
    defer scene.destroy();
    for (lit_scenery) |lit| for ([_]f32{ 0, 40 }) |yaw| for ([_]f32{ 0, 15 }) |lean| {
        const p = map_placement.Placement{ .kind = lit.kind, .x = 3, .z = -2, .yaw = yaw, .lean = lean, .lean_dir = 70, .scale = 1.3, .lift = 0.4, .seed = 5 };
        var w = world.World{};
        defer w.deinit();
        _ = try w.add(p);
        try scene.load(&w);
        try std.testing.expectEqual(@as(usize, 1), scene.braziers().len);
        const fire = scene.braziers()[0];
        const flame = fire.flameBase();
        const Holder = struct {
            part: wardrobe.Part,
            placing: Placing,
            flame: V,
            sides: [4]bool = @splat(false),

            pub fn face(h: *@This(), part: wardrobe.Part, a: V, b: V, c: V, _: rl.Color) void {
                if (part != h.part) return;
                for ([_]V{ a, b, c }) |corner| {
                    const d = h.placing.apply(corner).subtract(h.flame);
                    if (rl.math.vector3Length(d) > 0.55) continue;
                    h.sides[@as(usize, @intFromBool(d.x > 0)) + 2 * @as(usize, @intFromBool(d.z > 0))] = true;
                }
            }
        };
        var holder = Holder{ .part = lit.holder, .placing = .of(p), .flame = flame };
        scenery.build(lit.kind, p.seed, true, .{}, &holder);
        try std.testing.expectEqual(@as([4]bool, @splat(true)), holder.sides);
        try std.testing.expect(rl.math.vector3Distance(fire.pos, flame) < 0.5);
        try std.testing.expect(fire.fire().light > 0);
    };
}

test "a wagon and a tent hide what stands behind them while lit scenery lights the open side" {
    const scene = try testArena();
    defer scene.destroy();
    for ([_]struct { kind: map_placement.Kind, sight: f32 }{
        .{ .kind = .wagon, .sight = blocked_sight },
        .{ .kind = .tent, .sight = blocked_sight },
        .{ .kind = .campfire, .sight = clear_sight },
        .{ .kind = .smoldering_campfire, .sight = clear_sight },
        .{ .kind = .lantern_post, .sight = clear_sight },
        .{ .kind = .luido, .sight = clear_sight },
        .{ .kind = .wunda, .sight = clear_sight },
        .{ .kind = .wolf, .sight = clear_sight },
        .{ .kind = .candles, .sight = clear_sight },
        .{ .kind = .melting_candles, .sight = clear_sight },
        .{ .kind = .candelabra, .sight = clear_sight },
        .{ .kind = .ritual_stand, .sight = clear_sight },
        .{ .kind = .small_snag, .sight = clear_sight },
        .{ .kind = .large_tombstone, .sight = clear_sight },
        .{ .kind = .small_tombstone, .sight = clear_sight },
        .{ .kind = .crumbled_tombstone, .sight = clear_sight },
        .{ .kind = .broken_wagon, .sight = clear_sight },
    }) |case| {
        var w = world.World{};
        defer w.deinit();
        _ = try w.add(.{ .kind = case.kind, .x = 0, .z = 0 });
        try scene.load(&w);
        try std.testing.expectEqual(case.sight, scene.sight().sightTransmission(v(-4, 0, 0.2), v(4, 0, 0.2)).object);
        try std.testing.expectEqual(@intFromBool(arena.litKind(case.kind)), scene.braziers().len);
        for (scene.braziers()) |fire| {
            const ahead = v(fire.pos.x, 0, fire.pos.z + 4);
            try std.testing.expectEqual(clear_sight, scene.sight().sightTransmission(v(fire.pos.x, 0, fire.pos.z), ahead).object);
            try std.testing.expect(scene.clearStrike(fire.pos.add(v(0, 0, 0.1)), fire.pos.add(v(0, 0, 2))));
        }
    }
}

test "a smoldering campfire blocks feet but cannot kindle arrows or be lit or extinguished" {
    const scene = try testArena();
    defer scene.destroy();
    var w = world.World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .smoldering_campfire, .x = 0, .z = 0 });
    try scene.load(&w);
    try std.testing.expectEqual(wardrobe.Model.Group.props, wardrobe.Model.smoldering_campfire.group());
    try std.testing.expect(!scene.clearWalk(v(-2, 0, 0), v(2, 0, 0)));
    const fire = scene.braziers()[0];
    try std.testing.expect(!fire.switchable() and fire.source() == null and fire.catches() == null);
    try std.testing.expect(!fire.reacts(null) and !fire.reacts(.fire) and !fire.reacts(.frost));
    try std.testing.expect(!fire.flames() and fire.fire().smoke > 0);
    try std.testing.expect(fire.sightShare() > 0 and fire.sightShare() < 1);
}

test "candle flames follow their wicks however the prop is posed" {
    const candles = @import("candles.zig");
    for (candlelit) |kind| {
        const p = map_placement.Placement{ .kind = kind, .x = 3, .z = -2, .yaw = 40, .lean = 15, .lean_dir = 70, .scale = 1.3, .lift = 0.4, .seed = 5 };
        const fire = arena.brazierOf(p);
        for (candles.row(candles.holderOf(kind).?, .{}, p.seed).constSlice()) |candle| {
            try std.testing.expect(fire.onMesh(candle.wick()).distance(Placing.of(p).apply(candle.wick())) < 0.001);
        }
    }
}

test "candles light the ground but arrows neither catch, light nor snuff them, and only those on the floor let feet through" {
    const scene = try testArena();
    defer scene.destroy();
    for (candlelit) |kind| {
        var w = world.World{};
        defer w.deinit();
        _ = try w.add(.{ .kind = kind, .x = 0, .z = 0, .scale = 1.2, .lift = 0.3 });
        try scene.load(&w);
        const fire = scene.braziers()[0];
        try std.testing.expect(fire.flames() and fire.fire().light > 0 and fire.fire().smoke == 0);
        try std.testing.expect(!fire.switchable() and fire.source() == null and fire.catches() == null);
        try std.testing.expect(!fire.reacts(null) and !fire.reacts(.fire) and !fire.reacts(.frost));
        try std.testing.expectEqual(kind.decor(), scene.clearWalk(v(-2, 0, 0), v(2, 0, 0)));
    }
}

test "lit scenery counts toward the fires a map can hold" {
    var census = arena.PlacementCensus{};
    for (0..arena.max_braziers) |i| census.add(if (i % 2 == 0) candlelit[i / 2 % candlelit.len] else lit_scenery[i / 2 % lit_scenery.len].kind);
    try std.testing.expectEqual(arena.max_braziers, census.counts.get(.braziers));
    try std.testing.expect(census.full(.wunda) and census.full(.brazier) and !census.full(.tent));
}

test "campers count toward the props a map can hold" {
    var census = arena.PlacementCensus{};
    census.add(.wolf);
    for (1..arena.max_props) |_| census.add(.tent);
    try std.testing.expect(census.full(.tent) and census.full(.wolf) and !census.full(.brazier));
}

test "a wall at yaw 30 blocks a segment through its centre and admits one just past its rotated end" {
    const scene = try testArena();
    defer scene.destroy();
    var w = world.World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .wall, .x = 2, .z = -1, .yaw = 30, .shape = .{ .w = 1.6, .d = 0.45, .top = 2.2 } });
    try scene.load(&w);
    const turn = masonry.Turn.of(30);
    const run = turn.apply(1, 0);
    const through = turn.apply(0, 1);
    const center = v(2, 0, -1);
    const offsetAlong = struct {
        fn at(c: V, r: @TypeOf(run), t: @TypeOf(through), along: f32, across: f32) V {
            return v(c.x + r.x * along + t.x * across, 0, c.z + r.y * along + t.y * across);
        }
    }.at;
    const a = offsetAlong(center, run, through, 0, -2);
    const b = offsetAlong(center, run, through, 0, 2);
    try std.testing.expect(!scene.clearWalk(a, b));
    try std.testing.expectEqual(blocked_sight, scene.sight().sightCoverage(a, b));
    try std.testing.expect(!scene.clearStrike(v(a.x, 0.8, a.z), v(b.x, 0.8, b.z)));
    const stopped = scene.move(a, b);
    try std.testing.expectApproxEqAbs(@as(f32, 0.45 + actor_radius), -(through.x * (stopped.x - center.x) + through.y * (stopped.z - center.z)), 0.001);
    const past = 1.6 + actor_radius + 0.05;
    const c = offsetAlong(center, run, through, past, -2);
    const d = offsetAlong(center, run, through, past, 2);
    try std.testing.expect(scene.clearWalk(c, d));
    try std.testing.expectEqual(clear_sight, scene.sight().sightCoverage(c, d));
    try std.testing.expect(scene.clearStrike(v(c.x, 0.8, c.z), v(d.x, 0.8, d.z)));
    try std.testing.expectApproxEqAbs(d.x, scene.move(c, d).x, 0.0001);
    const detour = scene.pursuitTarget(a, b, false, null);
    try std.testing.expect(scene.clearWalk(a, detour) and distXZ(detour, b) > 0.1);
}

test "a loaded map's floor rectangle clamps movement at its own edge" {
    const scene = try testArena();
    defer scene.destroy();
    var w = world.World{ .floor_w = 20, .floor_d = 12 };
    defer w.deinit();
    try scene.load(&w);
    const stopped = scene.move(v(0, 0, 0), v(30, 0, 30));
    try std.testing.expectApproxEqAbs(@as(f32, 10 - actor_radius), stopped.x, 0.0001);
    try std.testing.expectApproxEqAbs(@as(f32, 6 - actor_radius), stopped.z, 0.0001);
    try std.testing.expectEqual(@as(usize, 0), scene.blocks().len);
}

test "independent arenas publish only successful loads" {
    const play = try testArena();
    defer play.destroy();
    const editor = try Arena.create();
    defer editor.destroy();
    var wet = try map_bundle.loadBundled(map_bundle.terrain_fixture);
    defer wet.deinit();
    try editor.loadEditor(&wet);
    try std.testing.expectEqual(play.version(), editor.version());
    try std.testing.expect(play.groundMap().serial != editor.groundMap().serial);
    const ground = play.groundMap();
    const graph = play.navigation.routes.points.ptr;
    const gate = play.gates()[0];
    const from = v(gate.x + pillar_x, 0, gate.z - 2);
    const target = v(from.x, 0, gate.z + 2);
    const detour = play.pursuitTarget(from, target, false, null);
    const revision = play.groundMap().serial;
    const start = play.heroStart();
    try std.testing.expect(editor.groundMap().wet(0, -7));
    try std.testing.expectError(error.BlockedStart, play.loadPlayable(&wet, v(0, 0, -7)));
    var invalid = world.World{};
    defer invalid.deinit();
    for (0..max_gates + 1) |_| _ = try invalid.add(.{ .kind = .gate, .x = 0, .z = 0 });
    try std.testing.expectError(error.TooManyGates, play.load(&invalid));
    try std.testing.expect(play.groundMap() == ground and play.navigation.routes.points.ptr == graph);
    try std.testing.expectEqual(start, play.heroStart());
    try std.testing.expectEqual(detour, play.pursuitTarget(from, target, false, null));
    try std.testing.expectEqual(revision, play.groundMap().serial);
    try std.testing.expectEqual(editor.version(), play.version());
    try play.loadEditor(&wet);
    try std.testing.expectEqual(editor.version() + 1, play.version());
}
