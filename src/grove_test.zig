const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_names = @import("map_names.zig");
const placement = @import("placement.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const scenery = @import("scenery.zig");
const gen = @import("generation.zig");
const world_file = @import("world.zig");
const terrain = @import("terrain.zig");
const wardrobe = @import("wardrobe.zig");
const trunk_mesh = @import("trunks.zig");
const grove = @import("grove.zig");

const gpa = std.heap.page_allocator;
const V = rl.Vector3;
const v = V.init;
const Color = rl.Color;
const Random = std.Random;
const vec = rl.math;
const World = world_file.World;
const Part = wardrobe.Part;
const Item = grove.Item;
const View = @import("scene_view.zig").View;
const Mesh = grove.Mesh;
const anchor_margin = grove.anchor_margin;
const groundOf = grove.groundOf;
const leafTone = grove.leafTone;
const Builder = grove.Builder;
const specimenTree = grove.specimenTree;
const localBatch = grove.localBatch;
const Specimen = grove.Specimen;
const BatchSet = grove.BatchSet;
const anchor_blend = grove.anchor_blend;
const castsShadow = grove.castsShadow;
const Limb = trunk_mesh.Limb;
const Vertex = grove.Vertex;
const footingSig = grove.footingSig;
const fogSamples = grove.fogSamples;
const liveMatrices = grove.liveMatrices;
const preview_seed = grove.preview_seed;
const touchesRim = grove.touchesRim;
const floatingAnchor = grove.floatingAnchor;
const drawLimb = grove.drawLimb;
const anchor = grove.anchor;
const tuft = grove.tuft;

test "portrait and reflected views keep swaying edges and reject scenery behind the eye" {
    const projection = vec.matrixPerspective(std.math.pi / 2.0, 2, 0.1, 100);
    const view = View{ .perspective = .init(projection) };
    const reflection = vec.matrixMultiply(vec.matrixScale(1, -1, 1), vec.matrixTranslate(0, 4, 0));
    const mirror = View{ .perspective = .init(vec.matrixMultiply(reflection, projection)) };
    try std.testing.expect(view.seesSphere(v(8, 0, -4), 0.1));
    try std.testing.expect(!view.seesSphere(v(9, 0, -4), 0.1));
    try std.testing.expect(!view.seesSphere(v(0, 0, 2), 0.1));
    const item = Item{ .center = v(0, 5, -4), .radius = 0.2, .sway = 0.6, .first = 0, .count = 1 };
    try std.testing.expect(!view.seesSphere(item.center, item.radius));
    try std.testing.expect(item.inView(view));
    try std.testing.expect(mirror.seesSphere(item.center, item.radius));
}

test "orthographic culling keeps distant and edge-straddling items inside a wide view" {
    const projection = rl.math.matrixOrtho(-40, 40, -8, 8, 0.1, 100);
    const view = View{ .ortho = .init(projection) };
    var item = Item{ .center = v(35, 0, -1), .radius = 1, .first = 0, .count = 1 };
    try std.testing.expect(item.inView(view));
    item.center.x = 40.5;
    try std.testing.expect(item.inView(view));
    item.center.x = 41.5;
    try std.testing.expect(!item.inView(view));
    item.center = v(0, 9.5, -1);
    try std.testing.expect(!item.inView(view));
    item.sway = 1;
    try std.testing.expect(item.inView(view));
    try std.testing.expect(!view.seesSphere(item.center, item.radius));
}

test "relief widens camera views but not lamp views" {
    const lift = @import("relief.zig").highest;
    const camera = View{ .ortho = .init(rl.math.matrixOrtho(-4, 4, -4, 4, 0.1, 100)) };
    const below = v(0, -4 - 0.5 * lift, -1);
    try std.testing.expect(!camera.seesSphere(below, 0) and camera.seesRaised(below, 0));
    try std.testing.expect(!camera.seesRaised(v(0, -4 - 1.5 * lift, -1), 0));
    const lamp = View{ .lamp = .{ .origin = v(0, 0, 0), .direction = v(0, 0, -1), .near = 0.1, .far = 10 } };
    try std.testing.expect(!lamp.seesRaised(v(0, 0, -10 - 0.5 * lift), 0));
}

test "a fixture-only bake keeps all geometry and a tree edit replaces only the tree batch" {
    var w = World{};
    defer w.deinit();
    const tree = try w.add(.{ .kind = .tree, .x = -3, .z = 0 });
    const chest = try w.add(.{ .kind = .chest, .x = 3, .z = 0 });
    var before = try Mesh.generate(&w, .{}, &.{});
    defer before.deinit();
    var after = try Mesh.snapshot(&w, .{}, &.{});
    defer after.deinit();
    after.world.get(chest).?.x += 1;
    const replacements = before.changedBatches(&after);
    try std.testing.expectEqual(BatchSet.initEmpty(), replacements);

    var live = std.AutoHashMap(u32, void).init(std.testing.allocator);
    defer live.deinit();
    try live.put(tree, {});
    before.hide(&live);
    const items = before.trees.items.ptr;
    after.retainBatches(&before, replacements);
    try std.testing.expectEqual(items, after.trees.items.ptr);
    try std.testing.expect(after.trees.items[0].hidden);
    live.clearRetainingCapacity();
    after.hide(&live);
    try std.testing.expect(!after.trees.items[0].hidden);

    after.world.get(tree).?.seed += 1;
    try std.testing.expectEqual(BatchSet.initOne(.trees), before.changedBatches(&after));
    after.world.terrain.levels[0] = 1;
    try std.testing.expectEqual(BatchSet.initFull(), before.changedBatches(&after));
}

test "a playable map rebuild keeps the equivalent world bake" {
    var w = World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .grass, .x = 1, .z = 0 });
    var mesh = try Mesh.generate(&w, .{}, &.{});
    defer mesh.deinit();
    mesh.ground_matches_world = true;
    const items = mesh.grass.items.ptr;
    try std.testing.expect(mesh.grass.items.len != 0);
    const ground = try groundOf(&w);
    defer gpa.destroy(ground);
    try mesh.rebuildWithRecipes(&w, .{}, &.{}, ground);
    try std.testing.expectEqual(items, mesh.grass.items.ptr);
    try std.testing.expectEqual(ground.serial, mesh.ground_serial);

    var next = try Mesh.snapshot(&w, .{}, &.{});
    defer next.deinit();
    next.world.terrain.levels[0] = 1;
    try std.testing.expect(!mesh.canReuseWorldBake(&next));
    next.world.terrain.levels[0] = 0;
    mesh.grass.items[0].hidden = true;
    try std.testing.expect(!mesh.canReuseWorldBake(&next));
    mesh.grass.items[0].hidden = false;
    try std.testing.expect(mesh.canReuseWorldBake(&next));
    mesh.adoptTerrain(&w);
    try std.testing.expect(!mesh.canReuseWorldBake(&next));
}

test "repainting a ladder before moving grass only replaces the grass batch" {
    var w = World{};
    defer w.deinit();
    const ladder = try w.add(.{ .kind = .ladder, .x = 3, .z = 0 });
    const grass = try w.add(.{ .kind = .grass, .x = 1, .z = 0 });
    var before = try Mesh.snapshot(&w, .{}, &.{});
    defer before.deinit();
    var after = try Mesh.snapshot(&w, .{}, &.{});
    defer after.deinit();
    const p = after.world.get(ladder).?;
    p.tailoring.at(.ladder_wood).set.insert(.red);
    after.world.get(grass).?.x += 1;
    try std.testing.expectEqual(BatchSet.initOne(.grass), before.changedBatches(&after));
    p.x += 1;
    try std.testing.expectEqual(BatchSet.initFull(), before.changedBatches(&after));
}

test "moving a cliff attachment can invalidate every scenery footing" {
    var w = world_file.World{};
    defer w.deinit();
    const door = try w.add(.{ .kind = .cave, .x = 0.125, .z = -0.25 });
    var before = try Mesh.snapshot(&w, .{}, &.{});
    defer before.deinit();
    var after = try Mesh.snapshot(&w, .{}, &.{});
    defer after.deinit();
    const p = after.world.get(door).?;
    p.seed += 1;
    try std.testing.expectEqual(BatchSet.initEmpty(), before.changedBatches(&after));
    p.x += 0.5;
    try std.testing.expectEqual(BatchSet.initFull(), before.changedBatches(&after));
}

test "the rim search finds the same nearest edge as reading every rim point" {
    var prng = Random.DefaultPrng.init(7);
    const r = prng.random();
    var rim = std.ArrayListUnmanaged([2]f32){};
    defer rim.deinit(std.testing.allocator);
    var rows = std.BoundedArray(usize, terrain.side + 1){};
    for (0..400) |_| {
        rim.clearRetainingCapacity();
        rows.len = 0;
        const win = terrain.Window.around(r.float(f32) * 20 - 10, r.float(f32) * 20 - 10, 8, 8);
        var cells = win.cells();
        while (cells.next()) |c| {
            if (r.float(f32) > 0.08) continue;
            const at = terrain.center(c);
            if (rim.items.len == 0 or rim.items[rim.items.len - 1][1] != at[1]) rows.appendAssumeCapacity(rim.items.len);
            try rim.append(std.testing.allocator, at);
        }
        if (rim.items.len == 0) continue;
        rows.appendAssumeCapacity(rim.items.len);
        const q = [2]f32{ r.float(f32) * 30 - 15, r.float(f32) * 30 - 15 };
        const reach = anchor_margin + anchor_blend;
        var expected: f32 = reach * reach;
        for (rim.items) |point| {
            const dx = @max(0, @abs(q[0] - point[0]) - terrain.cell / 2);
            const dz = @max(0, @abs(q[1] - point[1]) - terrain.cell / 2);
            expected = @min(expected, dx * dx + dz * dz);
        }
        var squared: f32 = reach * reach;
        const touching = touchesRim(rim.items, rows.constSlice(), q, &squared);
        try std.testing.expectEqual(expected <= anchor_margin * anchor_margin, touching);
        if (!touching) try std.testing.expectEqual(expected, squared);
    }
}

test "floating debris seats at its draft and shares its baked and live transform and anchor" {
    var map = try map_bundle.loadBundled(map_bundle.wreck_fixture);
    defer map.deinit();
    const ground = try groundOf(&map);
    defer gpa.destroy(ground);
    var mesh = try Mesh.snapshot(&map, .{}, &.{});
    defer mesh.deinit();
    try mesh.generateOn(ground);
    const testing = std.testing;
    for (map.placements.items) |p| {
        if (p.kind.debris()) try testing.expect(castsShadow(p.kind));
    }
    for (mesh.floating.items) |item| {
        try testing.expect(item.animated);
        const p = map.at(item.id).?;
        const bed = ground.rise(p.x, p.z);
        const water = ground.top(p.x, p.z);
        const draft = p.kind.draft() * p.scale;
        try testing.expect(bed < water - draft);
        try testing.expectApproxEqAbs(water - draft, ground.seat(p).lift, 0.00001);
        const specimen = try localBatch(p, .{}, .{});
        defer specimen.deinit();
        const matrices = liveMatrices(p, ground, .{}, specimen.items);
        const floating = floatingAnchor(p, ground.seat(p), ground);
        const vertices = mesh.floating.vertices[item.first..][0..item.count];
        var lows: f32 = std.math.inf(f32);
        var highs: f32 = -lows;
        for (specimen.vertices, vertices) |local, vertex| {
            const posed = vec.vector3Transform(local.p, matrices.constSlice()[0]);
            try testing.expect(vec.vector3Distance(posed, vertex.p) < 0.00001);
            try testing.expect(vertex.anchor[2] < 0);
            try testing.expectEqual([3]f32{ floating.x, floating.y, floating.z }, vertex.anchor);
            lows = @min(lows, posed.y);
            highs = @max(highs, posed.y);
        }
        try testing.expect(lows < arena.floor_y + water and highs > arena.floor_y + water);
    }
    try testing.expect(mesh.floating.items.len >= 3);

    var drained = try map.clone();
    defer drained.deinit();
    @memset(&drained.terrain.water, terrain.dry);
    ground.buildSurface(&drained);
    try mesh.generateOn(ground);
    for (mesh.floating.vertices) |vertex| try testing.expectEqual(@as(f32, 0), vertex.anchor[2]);
    for (mesh.floating.items) |item| {
        try testing.expect(!item.animated);
        const p = map.at(item.id).?;
        try testing.expectApproxEqAbs(ground.rise(p.x, p.z), ground.seat(p).lift, 0.00001);
        try testing.expectEqual(v(0, 0, 0), floatingAnchor(p, ground.seat(p), ground));
    }

    @memset(&drained.terrain.levels, 3);
    ground.buildSurface(&drained);
    var raised = map.at(mesh.floating.items[0].id).?;
    raised.lift = 1;
    try testing.expectEqual(v(0, 0, 0), floatingAnchor(raised, ground.seat(raised), ground));
}

test "leaf tones keep their base opacity at every warmth" {
    for (0..1001) |i| {
        const warmth = @as(f32, @floatFromInt(i)) / 1000;
        try std.testing.expectEqual(@as(u8, 255), leafTone(Color.init(61, 97, 43, 255), warmth).a);
    }
}

test "limbs close every edge and share the wind motion of their attachment" {
    var b = Builder{};
    defer b.list.deinit(gpa);
    var limb = Limb{};
    limb.add(v(0.3, 0.1, 0.2), 0.08);
    limb.add(v(0.7, 0.3, 0.5), 0.05);
    limb.add(v(0.9, 0.8, 0.6), 0.02);
    inline for (.{ 3, 4 }) |sides| for ([_]bool{ true, false }) |pointed| {
        b.list.clearRetainingCapacity();
        const flex = drawLimb(&b, &limb, sides, Part.bark.color(), pointed, 0.15);
        const vertices = b.list.items;
        var pinned: usize = 0;
        for (vertices, 0..) |a, i| {
            if (vec.vector3Distance(a.p, flex.root) < 0.1) {
                try std.testing.expectEqual(flex.hold, a.arm);
                pinned += 1;
            }
            const next = vertices[i - i % 3 + (i + 1) % 3];
            var reverse: usize = 0;
            for (vertices, 0..) |c, j| {
                const d = vertices[j - j % 3 + (j + 1) % 3];
                if (std.meta.eql(a.p, d.p) and a.arm == d.arm and std.meta.eql(next.p, c.p) and next.arm == c.arm) reverse += 1;
            }
            try std.testing.expectEqual(1, reverse);
        }
        try std.testing.expect(pinned > 0);
    };
}

test "boughs and snag prongs meet the posed trunk even at maximum lean" {
    const canopy = gen.Tree{ .branching = .whorled, .trunk = .windswept, .leaf_shape = .oval, .bough_height = .high };
    const recipes = gen.Recipes{
        .tree = canopy,
        .bush = canopy,
        .snag = .{ .trunk = .leaning, .crown = .splintered },
        .fungal_snag = .{ .trunk = .leaning, .crown = .splintered },
    };
    var b = Builder{ .recipes = recipes };
    defer b.list.deinit(gpa);
    for ([_]placement.Kind{ .tree, .bush, .snag, .fungal_snag }) |kind| for ([_]f32{ placement.min_scale, 1, placement.max_scale }) |scale| {
        const t = arena.treeOf(.{ .kind = kind, .x = 7, .z = -4, .seed = 51, .scale = scale, .yaw = 35, .lean = placement.max_lean, .lean_dir = 135, .lift = -0.3 });
        const trunk = trunk_mesh.grow(t, recipes).trunk;
        b.list.clearRetainingCapacity();
        b.tree(t);
        const start: usize = if (t.snag) 1 else 2;
        const end = if (t.snag) trunk.len else trunk.len - 1;
        for (trunk.nodes[start..end], start..) |node, i| {
            const joint = v(node.p.x, node.p.y + t.lift, node.p.z);
            var joins: usize = 0;
            for (b.list.items) |vertex| {
                if (vec.vector3Distance(vertex.p, joint) > 0.0001) continue;
                try std.testing.expectEqual(0, vertex.arm);
                joins += 1;
            }
            if (!t.snag) {
                try std.testing.expectEqual(3 * 4, joins);
            } else if (i + 1 == trunk.len) {
                try std.testing.expectEqual(6 * 4 + trunk_mesh.rim.len, joins);
            } else {
                try std.testing.expect(joins == 4 or joins == 8);
            }
        }
    };
}

test "every tree and snag has geometry around its trunk and every tuft stands where it was placed" {
    const recipes = gen.Recipes{ .tree = .{ .leaf_shape = .oval } };
    var w = try map_bundle.loadBundled(map_bundle.fixture_map);
    defer w.deinit();
    const tufts = [_]placement.Placement{
        .{ .kind = .grass, .x = 3.1, .z = -2.2, .yaw = 75, .scale = 0.92, .seed = 120 },
        .{ .kind = .grass, .x = -4, .z = 6, .yaw = 200, .scale = 1.2, .seed = 99 },
    };
    for (tufts) |p| _ = try w.add(p);
    var specimen = specimenTree(.tree);
    specimen.x = 7;
    specimen.z = -3;
    _ = try w.add(.{ .kind = .tree, .x = 7, .z = -3, .scale = specimen.scale, .seed = specimen.seed });
    const ground = try groundOf(&w);
    defer gpa.destroy(ground);
    var mesh = try Mesh.snapshot(&w, recipes, &.{});
    defer mesh.deinit();
    try mesh.generateOn(ground);
    try std.testing.expect(!try mesh.apply(recipes, ground));
    const preview = try Specimen.init(.tree, recipes);
    defer preview.deinit();
    try std.testing.expectEqual(preview.vertices.len, mesh.trees.items[mesh.trees.items.len - 1].count);
    var index: usize = 0;
    for (w.placements.items) |p| {
        if (!p.kind.trunked()) continue;
        const t = arena.treeOf(p);
        const item = mesh.trees.items[index];
        index += 1;
        try std.testing.expect(item.count > 0 and item.count % 3 == 0);
        try std.testing.expect(calc.distXZ(item.center, v(t.x, 0, t.z)) < item.radius);
        var top: f32 = 0;
        for (mesh.trees.vertices[item.first..][0..item.count]) |vertex| top = @max(top, vertex.p.y);
        try std.testing.expect(top > (if (t.snag) @as(f32, 2.6) else 2.5) * t.scale);
    }
    var grass_count: usize = 0;
    for (w.placements.items) |p| grass_count += @intFromBool(p.kind.tuft() or p.kind.decor());
    try std.testing.expectEqual(grass_count, mesh.grass.items.len);
    for (mesh.grass.items[mesh.grass.items.len - tufts.len ..], tufts) |item, p| {
        try std.testing.expect(item.count % 3 == 0);
        for (mesh.grass.vertices[item.first..][0..item.count]) |vertex| {
            try std.testing.expect(vertex.p.y < 0.7 * p.scale + arena.floor_y + 0.01);
            try std.testing.expect(calc.distXZ(vertex.p, v(p.x, 0, p.z)) < 0.6 * p.scale);
        }
    }
}

test "a styled tree grows, bakes and stands exactly as the shared recipe with its rows would grow it" {
    const shared = gen.Recipes{ .tree = .{ .leaf_shape = .oval, .seed_variation = 3 }, .snag = .{ .roots = .shallow }, .fungal_snag = .{ .caps = .bare } };
    inline for (.{ placement.Kind.tree, placement.Kind.snag, placement.Kind.fungal_snag }) |kind| {
        var own: @FieldType(gen.Style, @tagName(kind)) = .{};
        inline for (std.meta.fields(@TypeOf(own))) |f| {
            const options = std.enums.values(@typeInfo(f.type).optional.child);
            @field(own, f.name) = options[options.len - 1];
        }
        const style = @unionInit(gen.Style, @tagName(kind), own);
        const plain = placement.Placement{ .kind = kind, .x = 2, .z = -1, .yaw = 40, .lean = 6, .lean_dir = 70, .scale = 1.1, .seed = 515 };
        var styled = plain;
        styled.style = style;
        const resolved = shared.with(style);
        try std.testing.expect(!std.meta.eql(resolved, shared));

        const expected = try localBatch(plain, resolved, .{});
        defer expected.deinit();
        const got = try localBatch(styled, shared, .{});
        defer got.deinit();
        try std.testing.expect(calc.sameItems(Vertex, expected.vertices, got.vertices));
        const unstyled = try localBatch(plain, shared, .{});
        defer unstyled.deinit();
        try std.testing.expect(!calc.sameItems(Vertex, expected.vertices, unstyled.vertices));

        const profile = trunk_mesh.grow(arena.treeOf(styled), shared).trunk;
        const want = trunk_mesh.grow(arena.treeOf(plain), resolved).trunk;
        try std.testing.expectEqual(want.len, profile.len);
        for (want.nodes[0..want.len], profile.nodes[0..profile.len]) |a, b| try std.testing.expect(std.meta.eql(a, b));

        var w = World{};
        defer w.deinit();
        _ = try w.add(styled);
        _ = try w.add(plain);
        var mesh = try Mesh.generate(&w, shared, &.{});
        defer mesh.deinit();
        const first = mesh.trees.items[0];
        var reference = World{};
        defer reference.deinit();
        _ = try reference.add(plain);
        var alone = try Mesh.generate(&reference, resolved, &.{});
        defer alone.deinit();
        try std.testing.expect(calc.sameItems(Vertex, alone.trees.vertices, mesh.trees.vertices[first.first..][0..first.count]));
    }
}

test "a footing changes only when the departure mask in its window changes" {
    var w = World{};
    const ground = try groundOf(&w);
    defer gpa.destroy(ground);
    const win = terrain.Window.around(0, 0, 4, 4);
    const flat = footingSig(ground, win, 0);
    w.terrain.levels[terrain.cellAt(8, 0).?] = 1;
    ground.build(&w);
    try std.testing.expectEqual(flat, footingSig(ground, win, 0));

    const first = terrain.index(win.i0, win.j0);
    w.terrain.levels[first] = -1;
    ground.build(&w);
    const low = footingSig(ground, win, 0);
    try std.testing.expect(low != flat);
    w.terrain.levels[first] = 0;
    w.terrain.levels[terrain.index(win.i1, win.j1)] = 1;
    ground.build(&w);
    const high = footingSig(ground, win, 0);
    try std.testing.expect(high != flat and high != low);
}

test "footing change bounds include old off-floor terrain and fall back when the global rise changes" {
    var w = World{ .floor_w = 12, .floor_d = 12 };
    const hill = terrain.cellAt(1.25, 0.25).?;
    const outside = terrain.cellAt(8.25, 0.25).?;
    w.terrain.levels[hill] = 2;
    w.terrain.levels[outside] = 1;
    const previous = try groundOf(&w);
    defer gpa.destroy(previous);
    const current = try groundOf(&w);
    defer gpa.destroy(current);
    const budget = terrain.side * terrain.side;
    try std.testing.expect(current.footingChanges(previous, budget).?.isEmpty());

    w.terrain.levels[outside] = 0;
    current.build(&w);
    const at = terrain.Window.around(8.25, 0.25, 0, 0);
    try std.testing.expectEqual(at, current.footingChanges(previous, budget).?);
    try std.testing.expect(current.footingChanges(previous, 0) == null);

    w.terrain.levels[hill] = 0;
    current.build(&w);
    try std.testing.expect(current.footingChanges(previous, budget) == null);
}

test "a fog anchor saturates at the near and far cliff margins" {
    var w = World{};
    w.terrain.levels[terrain.cellAt(0.25, 0.25).?] = 1;
    const ground = try groundOf(&w);
    defer gpa.destroy(ground);
    const reach = anchor_margin + anchor_blend;
    var rim = std.ArrayListUnmanaged([2]f32){};
    defer rim.deinit(gpa);
    for ([_]f32{ 0, anchor_margin, anchor_margin + anchor_blend * 0.5, reach, reach + 0.25 }) |distance| {
        var vertices = [_]Vertex{.{ .p = v(terrain.cell + distance, arena.floor_y, 0.25), .c = .white, .uv = .{ .x = 0, .y = 0 } }};
        _ = try anchor(&vertices, ground, 1, 0.25, &rim);
        try std.testing.expectEqual(1 - calc.ease(distance, anchor_margin, reach), vertices[0].anchor[2]);
    }
}

test "plants that reach other ground levels take their whole fog from their foot, and flat ground anchors none" {
    var cliffs = try map_bundle.loadBundled(map_bundle.cliffs_fixture);
    defer cliffs.deinit();
    var mesh = try Mesh.generate(&cliffs, .{}, &.{});
    defer mesh.deinit();
    const ground = try groundOf(&cliffs);
    defer gpa.destroy(ground);
    var index: usize = 0;
    for (cliffs.placements.items) |p| {
        if (!p.kind.trunked()) continue;
        const item = mesh.trees.items[index];
        index += 1;
        const level = ground.rise(p.x, p.z);
        var strongest: f32 = 0;
        for (mesh.trees.vertices[item.first..][0..item.count]) |vertex| {
            strongest = @max(strongest, vertex.anchor[2]);
            try std.testing.expect(vertex.anchor[2] >= 0 and vertex.anchor[2] <= 1);
            for (fogSamples(vertex.p, arena.floor_y + level)) |q| {
                if (ground.departs(terrain.cellAt(q[0], q[1]).?, level)) try std.testing.expectEqual([3]f32{ p.x, p.z, 1 }, vertex.anchor);
            }
        }
        if (p.x == 6 and p.z == 3) try std.testing.expect(strongest < 1) else try std.testing.expectEqual(@as(f32, 1), strongest);
    }
    var flat = try map_bundle.loadBundled(map_bundle.fixture_map);
    defer flat.deinit();
    var plain = try Mesh.generate(&flat, .{}, &.{});
    defer plain.deinit();
    for ([_][]const Vertex{ plain.trees.vertices, plain.grass.vertices }) |list| {
        for (list) |vertex| try std.testing.expectEqual(@as(f32, 0), vertex.anchor[2]);
    }
}

test "a tall object shares sight from its foot past the floor its top covers, and low or wide ones do not" {
    const Expect = enum { foot, columns, none };
    for ([_]placement.Kind{ .tree, .snag, .fungal_snag, .pier, .hook_pole, .bellcap, .basalt_column, .wall, .grass, .small_rocks }, [_]Expect{ .foot, .foot, .foot, .foot, .foot, .foot, .foot, .columns, .none, .none }) |kind, expected| {
        var w = World{};
        defer w.deinit();
        const shape = if (kind == .wall) placement.Shape{ .w = 4, .d = 0.44, .top = 2 } else @import("jitter.zig").defaultShape(kind);
        _ = try w.add(.{ .kind = kind, .x = 3, .z = -2, .seed = 7, .shape = shape });
        var mesh = try Mesh.generate(&w, .{}, &.{});
        defer mesh.deinit();
        const vertices = for (mesh.batches()) |batch| {
            if (batch.vertices.len != 0) break batch.vertices;
        } else return error.MissingGeometry;
        for (vertices) |vertex| {
            const reach = -vertex.negative_reach;
            if (expected == .none) {
                try std.testing.expectEqual(@as(f16, 0), reach);
                continue;
            }
            const foot = if (expected == .foot) [2]f32{ 3, -2 } else [2]f32{ vertex.p.x, vertex.p.z };
            try std.testing.expectEqual(foot, vertex.anchor[0..2].*);
            const covered = fogSamples(vertex.p, arena.floor_y)[1];
            try std.testing.expect(foot[1] - covered[1] <= reach + 0.01);
        }
    }
}

test "a collapsing boulder and its fissures stay inside their moving bounds" {
    var map = World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .boulder, .x = 0, .z = 0, .seed = 1185, .yaw = 210, .lean = 30, .lean_dir = 90, .brittle = 2 });
    var mesh = try Mesh.generate(&map, .{}, &.{});
    defer mesh.deinit();
    const ground = try groundOf(&map);
    defer gpa.destroy(ground);
    var rock = arena.DropBoulder.of(map.placements.items[0], ground, null);
    try std.testing.expectEqual(.cracked, rock.crack(.{}));
    try std.testing.expectEqual(.broke, rock.crack(.{}));
    try std.testing.expect(mesh.falling.items.len > 1);
    while (rock.presence > 0) : (rock.weather(@import("sim_time.zig").tick)) {
        const motion = rock.pose(ground);
        const pose = Mesh.LoosePose{ .radius_scale = motion.radius_scale };
        for (mesh.falling.items) |item| {
            const bounds = pose.bounds(item, motion.transform);
            for (mesh.falling.vertices[item.first..][0..item.count]) |vertex| {
                try std.testing.expect(vec.vector3Distance(bounds.center, vec.vector3Transform(vertex.p, motion.transform)) <= bounds.radius + arena.touch_eps);
            }
        }
    }
}

test "live object matrices reproduce baked vertices and pin each tree ring to its collision profile" {
    const cases = [_]placement.Placement{
        .{ .kind = .grass, .x = 3, .z = -2, .yaw = 75, .scale = 1.1, .lean = 9, .lean_dir = 40, .lift = 0.02, .seed = 120 },
        .{ .kind = .arch, .x = -4, .z = 5, .yaw = 37, .lean = 1.5, .lean_dir = 200, .seed = 4, .shape = .{ .w = 1.7, .d = 0.46, .top = 3.1, .missing = 3 } },
        .{ .kind = .wall, .x = 1, .z = 1, .yaw = 270, .shape = .{ .w = 1.6, .d = 0.44, .top = 2 } },
        .{ .kind = .tree, .x = 6, .z = 2, .seed = 99 },
        .{ .kind = .tree, .x = -6, .z = 2, .lift = -0.3, .seed = 98 },
        .{ .kind = .tree, .x = 32, .z = -12, .yaw = 22.5, .lean = 21, .lean_dir = 127, .scale = 0.43, .lift = 0.4, .seed = 51, .style = .{ .tree = .{ .trunk = .windswept } } },
        .{ .kind = .snag, .x = -9, .z = -7, .yaw = 63, .lean = -13, .lean_dir = 49, .scale = 1.8, .lift = -0.7, .seed = 75 },
        .{ .kind = .pier, .x = 2, .z = -6, .scale = 2, .shape = .{ .w = 0.5, .d = 0.5, .top = 2.4 } },
        .{ .kind = .rock, .x = 3, .z = 2, .yaw = 40, .scale = 1.3, .seed = 4, .round = true },
        .{ .kind = .boulder, .x = -3, .z = 2, .yaw = 70, .scale = 1.2, .seed = 9, .brittle = 1 },
        .{ .kind = .boulder, .x = -3, .z = 5, .seed = 9, .location_name = map_names.boundedName("collapse"), .roll_to = .{ 3, 5 } },
    };
    const recipes = gen.Recipes{ .tree = .{ .leaf_shape = .oval }, .snag = .{ .roots = .shallow } };
    for (cases) |p| {
        var w = World{};
        defer w.deinit();
        _ = try w.add(p);
        var mesh = try Mesh.generate(&w, recipes, &.{});
        defer mesh.deinit();
        const batch = switch (p.kind) {
            .grass => &mesh.grass,
            .tree, .snag => &mesh.trees,
            else => if (p.isLooseBoulder()) &mesh.falling else &mesh.ruins,
        };
        const local = try localBatch(p, recipes, .{});
        defer local.deinit();
        try std.testing.expectEqual(local.vertices.len, batch.vertices.len);
        const ground = try groundOf(&w);
        defer gpa.destroy(ground);
        const matrices = liveMatrices(p, ground, recipes, local.items);
        var worst: f32 = 0;
        var end: usize = 0;
        for (local.items, matrices.constSlice()) |part, m| {
            try std.testing.expectEqual(end, part.first);
            end += part.count;
            for (local.vertices[part.first..end], batch.vertices[part.first..end]) |a, b| {
                worst = @max(worst, vec.vector3Distance(vec.vector3Transform(a.p, m), b.p));
            }
            if (part.joint == .segment) {
                const limb = trunk_mesh.grow(arena.treeOf(p), recipes).trunk;
                const node = limb.nodes[part.joint.segment];
                const point = vec.vector3Transform(local.vertices[part.first].p, m);
                const expected = vec.vector3Add(v(node.p.x, node.p.y + p.lift, node.p.z), vec.vector3Scale(trunk_mesh.rim[0], node.r));
                try std.testing.expect(vec.vector3Distance(point, expected) < 0.0001);
            } else if (part.joint == .crown) {
                const limb = trunk_mesh.grow(arena.treeOf(p), recipes).trunk;
                const node = limb.nodes[part.joint.crown].p;
                try std.testing.expectEqual(v(node.x, node.y + p.lift, node.z), vec.vector3Transform(v(0, 0, 0), m));
            }
        }
        try std.testing.expectEqual(local.vertices.len, end);
        try std.testing.expect(worst < 0.0005);
    }
}

test "an object's own look bakes into its cut's band, and a ruin's into its stone alpha" {
    var w = World{};
    defer w.deinit();
    var tree = placement.Placement{ .kind = .tree, .x = 6, .z = 2, .seed = 99 };
    tree.tailoring.at(.leaves).set.insert(.red);
    var wall = placement.Placement{ .kind = .wall, .x = 1, .z = 1, .shape = .{ .w = 1.6, .d = 0.44, .top = 2 } };
    wall.tailoring.at(.wall_stone).set.insert(.blue);
    _ = try w.add(tree);
    _ = try w.add(wall);
    var cuts = wardrobe.Cuts{};
    try cuts.sync(w.placements.items);
    var mesh = try Mesh.generate(&w, .{}, &cuts);
    defer mesh.deinit();
    const own_leaves = cuts.fitting(w.placements.items[0]).band(.leaves);
    try std.testing.expect(own_leaves != Part.leaves.band());
    var counts = [2]usize{ 0, 0 };
    for (mesh.trees.vertices) |vertex| {
        const band: wardrobe.Band = @intCast(wardrobe.bandAt(vertex.uv.x));
        try std.testing.expect(band != Part.leaves.band());
        if (band == own_leaves) counts[0] += 1;
        if (band == Part.bark.band()) counts[1] += 1;
    }
    try std.testing.expect(counts[0] > 0 and counts[1] > 0);
    const alpha = cuts.fitting(w.placements.items[1]).solidAlpha(.wall_stone);
    try std.testing.expect(alpha != wardrobe.uncut_alpha);
    for (mesh.ruins.vertices) |vertex| try std.testing.expectEqual(alpha, vertex.c.a);
}

test "each ruin and sight-blocking material has a unique solid alpha" {
    var solids = std.EnumSet(Part).initEmpty();
    for (wardrobe.solid_parts, 0..) |part, index| {
        try std.testing.expectEqual(wardrobe.uncut_alpha - @as(u8, @intCast(index)), (wardrobe.Fitting{}).solidAlpha(part));
        solids.insert(part);
    }
    for (std.enums.values(placement.Kind)) |kind| {
        if (!kind.ruin() and kind != .gate and !scenery.hidesSight(kind)) continue;
        for (wardrobe.Model.of(kind).parts()) |part| try std.testing.expect(solids.contains(part));
    }
}

test "specimens tag whole triangles and include every editable part" {
    for (std.enums.values(wardrobe.Model)) |model| {
        const kind = model.generator() orelse continue;
        if (!gen.specimen(kind)) continue;
        const plant = try Specimen.init(kind, .{ .great_twinned_toad = .{ .pose = .lash } });
        defer plant.deinit();
        try std.testing.expectEqual(@as(usize, plant.bounds.count), plant.vertices.len);
        if (plant.shoot) |shoot| {
            try std.testing.expect(shoot.count > 0);
            try std.testing.expect(shoot.first + shoot.count <= plant.bounds.count);
        }
        var found = std.EnumSet(Part).initEmpty();
        var triangles = std.mem.window(Vertex, plant.vertices, 3, 3);
        while (triangles.next()) |tri| {
            try std.testing.expectEqual(@as(usize, 3), tri.len);
            try std.testing.expectEqual(tri[0].uv, tri[1].uv);
            try std.testing.expectEqual(tri[1].uv, tri[2].uv);
            for (model.parts()) |p| {
                if (tri[0].uv.x >= p.texCoord() and tri[0].uv.x <= p.texCoord() + 1) {
                    found.insert(p);
                    break;
                }
            } else return error.UnexpectedSpecimenMaterial;
        }
        for (model.parts()) |p| if (!found.contains(p)) {
            std.debug.print("{s} never shows {s}\n", .{ @tagName(model), @tagName(p) });
            return error.MissingPart;
        };
    }
}

test "an independently seeded tuft matches the preview stream at the same state" {
    const origin = v(0, arena.floor_y, 0);
    const color = Part.blades.color();
    for ([_]u16{ 0, 59 }) |seed_variation| {
        var placed = Builder{ .recipes = .{ .grass = .{ .tuft = .clumps, .seed_variation = seed_variation } } };
        defer placed.list.deinit(gpa);
        var preview = Builder{ .recipes = placed.recipes };
        defer preview.list.deinit(gpa);
        var shared = Random.DefaultPrng.init(preview_seed);
        for (0..4) |_| {
            var independent = shared;
            tuft(false, &placed, &independent, origin, color);
            tuft(true, &preview, &shared, origin, color);
        }
        try std.testing.expectEqualSlices(Vertex, preview.list.items, placed.list.items);
    }
}

fn sideLimbVertices(recipes: gen.Recipes) usize {
    var b = Builder{ .recipes = recipes };
    defer b.list.deinit(gpa);
    const parts = b.treeParts(specimenTree(.snag));
    var tip: usize = 0;
    var top: u8 = 0;
    for (parts.constSlice(), 0..) |part, i| switch (part.joint) {
        .crown => |c| if (c > top) {
            top = c;
            tip = i;
        },
        else => {},
    };
    return b.list.items.len - parts.get(tip + 1).first;
}

test "a snag's crown choice leaves its side limbs where they were" {
    const base = try Specimen.init(.snag, .{});
    defer base.deinit();
    const limbs = sideLimbVertices(.{});
    try std.testing.expect(limbs > 0);
    for (std.enums.values(@FieldType(gen.Snag, "crown"))) |crown| {
        const recipes = gen.Recipes{ .snag = .{ .crown = crown } };
        const edited = try Specimen.init(.snag, recipes);
        defer edited.deinit();
        try std.testing.expectEqual(limbs, sideLimbVertices(recipes));
        try std.testing.expectEqualSlices(Vertex, base.vertices[base.vertices.len - limbs ..], edited.vertices[edited.vertices.len - limbs ..]);
    }
}

test "generator rules change model geometry reproducibly" {
    for (std.enums.values(gen.Kind)) |kind| {
        if (!gen.specimen(kind)) continue;
        const initial = gen.Recipes{ .great_twinned_toad = .{ .pose = .lash } };
        const base = try Specimen.init(kind, initial);
        defer base.deinit();
        for (gen.rows(kind), 0..) |_, i| {
            var recipes = initial;
            recipes.step(kind, i, true);
            const edited = try Specimen.init(kind, recipes);
            defer edited.deinit();
            const repeat = try Specimen.init(kind, recipes);
            defer repeat.deinit();
            try std.testing.expect(!calc.sameItems(Vertex, base.vertices, edited.vertices));
            try std.testing.expectEqualSlices(Vertex, edited.vertices, repeat.vertices);
        }
    }
}

test "previewing Luido's stool draws it outside his coat" {
    var reach: [2]f32 = undefined;
    for ([_]bool{ false, true }, &reach) |out, *widest| {
        const subject = try Specimen.initShowing(.luido, .{}, out);
        defer subject.deinit();
        widest.* = 0;
        for (subject.vertices) |vertex| {
            const part = wardrobe.partAt(vertex.uv.x) orelse continue;
            if (part.stool()) widest.* = @max(widest.*, @abs(vertex.p.x));
        }
    }
    try std.testing.expect(reach[0] < 0.3);
    try std.testing.expect(reach[1] > 0.5);
}
