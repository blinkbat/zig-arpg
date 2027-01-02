const std = @import("std");
const area_map = @import("areas.zig");
const map_bundle = @import("map_bundle.zig");
const camp = @import("camp.zig");
const map_format = @import("map_format.zig");
const map_names = @import("map_names.zig");
const map_placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const world_store = @import("world_store.zig");
const scripting = @import("map_script.zig");
const rl = @import("raylib");
const map_settings = @import("map_settings.zig");
const world = @import("world.zig");
const jitter = @import("jitter.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const gen = @import("generation.zig");
const wardrobe = @import("wardrobe.zig");
const pick = @import("pick.zig");
const message_fade = editor.message_fade;
const message_seconds = editor.message_seconds;
const editor = @import("editor.zig");

const terrain = arena.terrain;
const World = world.World;
const Placement = map_placement.Placement;
const Kind = map_placement.Kind;
const V = rl.Vector3;
const v = V.init;
const gpa = std.heap.page_allocator;
const testing = std.testing;
const start_id = editor.start_id;
const Orbit = editor.Orbit;
const Editor = editor.Editor;
const Action = editor.Action;

test "foe AI survives editor undo, redo and map reload" {
    var e = Editor.init(null);
    defer e.deinit();
    e.arm(.{ .kind = .pib });
    e.rollGhost(4, 0);
    const id = (try e.placeGhost()).?;
    e.select(id, false);
    try testing.expect(e.map.at(id).?.ai == null);
    for ([_]map_placement.FoeAI{ .idle, .idle_neutral }) |ai| {
        const before = e.map.at(id).?;
        try e.beginGesture();
        e.setField(.ai, @floatFromInt(@intFromEnum(ai)));
        try e.endGesture();
        try testing.expectEqual(ai, e.map.at(id).?.ai.?);
        _ = try e.undo();
        try testing.expectEqual(before, e.map.at(id).?);
        _ = try e.redo();
        const data = try map_format.encode(&e.map);
        defer gpa.free(data);
        var loaded = try map_format.parse(data);
        defer loaded.deinit();
        try testing.expectEqual(ai, arena.spawnOf(loaded.placements.items[0]).ai.?);
    }
}

test "plank bridge props support resizing, ricketiness and undo without a felling action" {
    var e = Editor.init(null);
    defer e.deinit();
    for ([_]Kind{ .rope_bridge, .wood_bridge }, [_]f32{ -4, 4 }) |kind, x| {
        e.arm(.{ .kind = kind });
        e.rollGhost(x, 0);
        const id = (try e.placeGhost()).?;
        e.select(id, false);
        const before = e.map.at(id).?;
        const menu = e.menu(.init(0, 0), id, v(x, 0, 0)).?;
        try testing.expect(std.mem.indexOfScalar(Action, menu.actions.constSlice(), .fell_here) == null);
        try e.beginGesture();
        e.setField(.ricketiness, 75);
        try e.endGesture();
        try testing.expectEqual(@as(u8, 75), e.map.at(id).?.ricketiness);
        _ = try e.undo();
        try testing.expectEqual(before, e.map.at(id).?);
        _ = try e.redo();
        try e.beginGesture();
        e.setField(.w, 12);
        try e.endGesture();
        try testing.expectEqual(@as(f32, 12), e.map.at(id).?.shape.w);
        try testing.expectEqual(@as(u8, 75), e.map.at(id).?.ricketiness);
    }
}

test "cliff entrances snap, save a destination and undo destination changes" {
    var e = Editor.init(null);
    defer e.deinit();
    terrain.paint(&e.map, -5, 5, -5, 0, 1);
    e.arm(.{ .kind = .vine_cave });
    e.rollGhost(0, 3);
    try testing.expectEqual(jitter.Refusal.cliff, e.ghost_state);
    e.rollGhost(0, 0.25);
    try testing.expectEqual(@as(f32, 180), e.ghost.?.yaw);
    const id = (try e.placeGhost()).?;
    e.select(id, false);
    try e.editDoor(id, .{ .name = "entrance" });
    try e.editDoor(id, .{ .link = .{ .map = map_bundle.terrain_fixture, .door = "other_end" } });
    try testing.expectEqualStrings(map_bundle.terrain_fixture, e.map.get(id).?.destination.constSlice());
    const data = try map_format.encode(&e.map);
    defer gpa.free(data);
    var reopened = try map_format.parse(data);
    defer reopened.deinit();
    try testing.expectEqualStrings("entrance", reopened.placements.items[0].door_name.constSlice());
    try testing.expectEqualStrings("other_end", reopened.placements.items[0].target_door.constSlice());
    _ = try e.undo();
    try testing.expectEqual(@as(usize, 0), e.map.get(id).?.destination.len);
    _ = try e.redo();
    try testing.expectEqualStrings(map_bundle.terrain_fixture, e.map.get(id).?.destination.constSlice());
}

test "placement history stores only the present side of additions and deletions" {
    var e = Editor.init(null);
    defer e.deinit();
    const id = try e.place(.{ .kind = .pib, .x = 2, .z = 3 });
    try testing.expectEqual(0, e.history.at(0).before.len);
    e.select(id, false);
    try e.deleteSelection();
    try testing.expectEqual(0, e.history.at(1).after.len);
    for ([_]bool{ true, false }) |present| {
        _ = try e.undo();
        try testing.expectEqual(present, e.map.get(id) != null);
    }
    for ([_]bool{ true, false }) |present| {
        _ = try e.redo();
        try testing.expectEqual(present, e.map.get(id) != null);
    }
}

test "duplicating cliff fixtures reuses protected corners and undoes both copies" {
    var e = Editor.init(null);
    defer e.deinit();
    terrain.paint(&e.map, -5, 5, -5, 0, 1);
    const left = try e.place(.{ .kind = .cliff_vines, .x = -0.75, .z = 0.25, .yaw = 180 });
    const right = try e.place(.{ .kind = .cliff_vines, .x = 0.75, .z = 0.25, .yaw = 180 });
    e.select(left, false);
    e.select(right, true);
    const serial = e.groundNow().serial;
    try e.duplicateSelection();
    try testing.expectEqual(@as(usize, 4), e.map.placements.items.len);
    try testing.expectEqual(serial, e.groundNow().serial);
    _ = try e.undo();
    try testing.expectEqual(@as(usize, 2), e.map.placements.items.len);
    try testing.expect(e.map.at(left) != null and e.map.at(right) != null);
}

test "a group rotation keeps cliff entrances facing their cliff" {
    var e = Editor.init(null);
    defer e.deinit();
    terrain.paint(&e.map, -5, 5, -5, 0, 1);
    e.arm(.{ .kind = .vine_cave });
    e.rollGhost(-0.75, 0.25);
    const left = (try e.placeGhost()).?;
    e.arm(.{ .kind = .vine_cave });
    e.rollGhost(0.75, 0.25);
    const right = (try e.placeGhost()).?;
    e.select(left, false);
    e.select(right, true);
    const before = e.map.get(left).?.*;
    try e.transformGroup(.rotate, true);
    try testing.expect(e.map.get(left).?.z != before.z);
    try testing.expectEqual(@as(f32, 180), e.map.get(left).?.yaw);
    try testing.expectEqual(@as(f32, 180), e.map.get(right).?.yaw);
}

test "holding a gauge past the lead's limit offsets the rest of the selection once" {
    var e = Editor.init(null);
    defer e.deinit();
    var wide = jitter.defaultShape(.arch);
    wide.w *= 1.5;
    wide.top = @import("masonry.zig").archMinTop(wide.w);
    var narrow = jitter.defaultShape(.arch);
    narrow.top = @import("masonry.zig").archMinTop(narrow.w) + 1;
    const lead = try e.place(.{ .kind = .arch, .x = 8, .z = 8, .shape = wide });
    const other = try e.place(.{ .kind = .arch, .x = -8, .z = -8, .shape = narrow });
    const skipped = try e.place(.{ .kind = .pib, .x = -8, .z = 8 });
    const original = e.map.at(skipped).?;
    e.select(lead, false);
    e.select(start_id, true);
    e.select(skipped, true);
    e.select(other, true);
    try e.beginGesture();
    for (0..3) |_| e.setField(.top, wide.top - 0.3);
    try testing.expectApproxEqAbs(narrow.top - 0.3, e.map.get(other).?.shape.top, 1e-4);
    try testing.expectEqual(original, e.map.at(skipped).?);
    try testing.expectEqual(map_settings.Start{}, e.map.start);
    e.setField(.top, wide.top);
    try testing.expectEqual(narrow, e.map.at(other).?.shape);
    e.setField(.top, wide.top - 0.3);
    try e.endGesture();
    try testing.expectEqual(wide.top, e.map.get(lead).?.shape.top);
    try testing.expectApproxEqAbs(narrow.top - 0.3, e.map.get(other).?.shape.top, 1e-4);
    const entry = e.history.at(e.history.cursor - 1);
    try testing.expectEqual(@as(usize, 1), entry.before.len);
    try testing.expectEqual(@as(usize, 1), entry.after.len);
    try testing.expectEqual(other, entry.before[0].id);
    _ = try e.undo();
    try testing.expectEqual(narrow, e.map.at(other).?.shape);
    _ = try e.redo();
    try testing.expectApproxEqAbs(narrow.top - 0.3, e.map.get(other).?.shape.top, 1e-4);
    try testing.expectEqual(original, e.map.at(skipped).?);
}

test "returning the arch width slider restores the original height and history" {
    var e = Editor.init(null);
    defer e.deinit();
    const shape = map_placement.Shape{ .w = 1.8, .d = 0.5, .top = 3 };
    const id = try e.place(.{ .kind = .arch, .x = 0, .z = 0, .shape = shape, .yaw = -30 });
    e.select(id, false);
    const entries = e.history.entries.items.len;
    try e.beginGesture();
    e.setField(.w, 6);
    try testing.expect(e.map.at(id).?.shape.top > shape.top);
    e.setField(.w, shape.w);
    try e.endGesture();
    try testing.expectEqual(shape, e.map.at(id).?.shape);
    try testing.expectEqual(@as(f32, -30), e.map.at(id).?.yaw);
    try testing.expectEqual(entries, e.history.entries.items.len);
}

test "resizing the floor updates the ground bounds through undo and redo" {
    var e = Editor.init(null);
    defer e.deinit();
    const old = e.groundNow().hx;
    try e.beginGesture();
    e.setFloor(16, 20);
    try e.endGesture();
    try testing.expectEqual(@as(f32, 8), e.groundNow().hx);
    _ = try e.undo();
    try testing.expectEqual(old, e.groundNow().hx);
    _ = try e.redo();
    try testing.expectEqual(@as(f32, 10), e.groundNow().hz);
}

test "focus follows a lifted placement on raised ground" {
    var e = Editor.init(null);
    defer e.deinit();
    e.map.terrain.levels.put(terrain.cellAt(1.25, 2.25).?, 1);
    const id = try e.place(.{ .kind = .tree, .x = 1.25, .z = 2.25, .lift = 0.4 });
    e.select(id, false);
    e.focus();
    try testing.expectApproxEqAbs(arena.floor_y + terrain.step + 0.4, e.orbit.target.y, 0.0001);
}

test "a smaller floor must include every placement and the hero start" {
    var e = Editor.init(null);
    defer e.deinit();
    const before = e.header();
    const id = try e.place(.{ .kind = .tree, .x = -10, .z = 0 });
    const entries = e.history.entries.items.len;
    try e.beginGesture();
    e.setFloor(18, 18);
    try e.endGesture();
    try testing.expectEqual(entries, e.history.entries.items.len);
    try testing.expectEqual(before, e.header());
    e.map.get(id).?.x = -9;
    e.map.start.z = 10;
    e.setFloor(18, 18);
    try testing.expectEqual(before.floor_d, e.map.floor_d);
    e.setFloor(18, 20);
    try testing.expectEqual(@as(f32, 18), e.map.floor_w);
    try testing.expectEqual(@as(f32, 20), e.map.floor_d);
}

test "placing in a test map writes, reloads and round-trips every field" {
    const area = try arena.testArena();
    defer area.destroy();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap(map_bundle.fixtureName("place"), 30, 24);
    e.armed = .{ .kind = .tree };
    e.rollGhost(3, 4);
    const tree = (try e.placeGhost()).?;
    e.armed = .{ .kind = .arch };
    e.rollGhost(-5, 2);
    _ = (try e.placeGhost()).?;
    e.armed = .{ .kind = .slime };
    e.rollGhost(8, -6);
    _ = (try e.placeGhost()).?;
    e.map.get(tree).?.lift = -0.05;
    e.map.start = .{ .x = 1, .z = 2, .yaw = 45 };
    try e.save();
    try testing.expect(!e.dirty());
    var back = try world_store.readFile(tmp.dir, "worlds/test/test_place.world");
    defer back.deinit();
    try testing.expectEqual(e.map.floor_w, back.floor_w);
    try testing.expectEqual(e.map.floor_d, back.floor_d);
    try testing.expectEqual(e.map.start, back.start);
    try testing.expectEqualStrings(map_bundle.fixtureName("place"), back.name.constSlice());
    try testing.expectEqual(e.map.placements.items.len, back.placements.items.len);
    for (e.map.placements.items, back.placements.items) |a, b| try testing.expect(a.same(b));
    try e.open(map_bundle.fixtureName("place"), area);
    try testing.expectEqual(@as(usize, 3), e.map.placements.items.len);
}

test "each gesture is one undo entry and undo restores deletes at their index" {
    var e = Editor.init(null);
    defer e.deinit();
    const a = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    const b = try e.place(.{ .kind = .tree, .x = 5, .z = 0 });
    const c = try e.place(.{ .kind = .tree, .x = 10, .z = 0 });
    e.select(b, false);
    try e.beginGesture();
    const Shift = struct {
        fn by(dx: f32, p: *Placement) void {
            p.x += dx;
        }
    };
    for (0..30) |_| e.editSelection(@as(f32, 0.1), Shift.by);
    try e.endGesture();
    try testing.expectEqual(@as(usize, 4), e.history.entries.items.len);
    try testing.expectApproxEqAbs(@as(f32, 8), e.map.get(b).?.x, 0.001);
    _ = try e.undo();
    try testing.expectEqual(@as(f32, 5), e.map.get(b).?.x);
    e.select(b, false);
    try e.deleteSelection();
    try testing.expect(e.map.get(b) == null);
    _ = try e.undo();
    try testing.expectEqual(b, e.map.placements.items[1].id);
    _ = try e.redo();
    try testing.expectEqual(@as(usize, 2), e.map.placements.items.len);
    _ = try e.undo();
    _ = try e.undo();
    try testing.expectEqual(@as(usize, 2), e.map.placements.items.len);
    try testing.expectEqual(a, e.map.placements.items[0].id);
    try testing.expectEqual(b, e.map.placements.items[1].id);
    try testing.expect(e.map.get(c) == null);
}

test "deleting a scattered selection and undoing it restores every placement in order" {
    var e = Editor.init(null);
    defer e.deinit();
    for (0..60) |i| _ = try e.map.add(.{ .kind = .grass, .x = @floatFromInt(i % 10), .z = @floatFromInt(i / 10) });
    const original = try gpa.dupe(Placement, e.map.placements.items);
    defer gpa.free(original);
    var prng = std.Random.DefaultPrng.init(3);
    for (original) |p| if (prng.random().boolean()) try e.selection.append(gpa, p.id);
    std.mem.reverse(u32, e.selection.items);
    try e.selection.append(gpa, start_id);
    const doomed = e.selection.items.len - 1;
    try e.deleteSelection();
    try testing.expectEqual(original.len - doomed, e.map.placements.items.len);
    try testing.expectEqualSlices(u32, &.{start_id}, e.selection.items);
    for (e.map.placements.items[1..], e.map.placements.items[0 .. e.map.placements.items.len - 1]) |p, before| try testing.expect(p.id > before.id);
    _ = try e.undo();
    try testing.expectEqualSlices(Placement, original, e.map.placements.items);
    _ = try e.redo();
    try testing.expectEqual(original.len - doomed, e.map.placements.items.len);
}

test "deleting named locations clears their surviving boulder and script links in one undo step" {
    var e = Editor.init(null);
    defer e.deinit();
    const crossing = map_names.boundedName("Crossing");
    const ledge = map_names.boundedName("Ledge");
    const keep = map_names.boundedName("Keep");
    const first = try e.map.add(.{ .kind = .location, .x = -4, .z = 0, .shape = jitter.defaultShape(.location), .location_name = crossing });
    const second = try e.map.add(.{ .kind = .location, .x = 4, .z = 0, .shape = jitter.defaultShape(.location), .location_name = ledge });
    _ = try e.map.add(.{ .kind = .location, .x = 0, .z = -4, .shape = jitter.defaultShape(.location), .location_name = keep });
    const linked = try e.map.add(.{ .kind = .boulder, .x = -3, .z = 1, .location_name = map_names.boundedName("crossing") });
    const also_deleted = try e.map.add(.{ .kind = .boulder, .x = 3, .z = 1, .location_name = ledge });
    const unrelated = try e.map.add(.{ .kind = .boulder, .x = 0, .z = -3, .location_name = keep });
    var authored = scripting.Script{};
    defer authored.deinit();
    _ = try authored.addTrigger();
    const rule = &authored.triggers.items[0];
    rule.location = try scripting.LocationName.fromSlice("Crossing");
    try rule.actions.values.append(.{ .kind = .collapse_boulders, .location = try scripting.LocationName.fromSlice("LEDGE") });
    try rule.actions.values.append(.{ .kind = .face_boulders, .location = try scripting.LocationName.fromSlice("Keep") });
    try e.replaceScript(&authored);

    e.select(first, false);
    e.select(second, true);
    e.select(also_deleted, true);
    e.select(start_id, true);
    try e.deleteSelection();
    try testing.expectEqual(@as(usize, 2), e.history.cursor);
    try testing.expect(e.map.at(first) == null and e.map.at(second) == null and e.map.at(also_deleted) == null);
    try testing.expectEqualSlices(u32, &.{start_id}, e.selection.items);
    try testing.expect(!e.map.at(linked).?.isDropBoulder());
    try testing.expectEqual(keep, e.map.at(unrelated).?.location_name);
    const cleared = &e.map.script.triggers.items[0];
    try testing.expectEqualStrings("", cleared.location.items());
    try testing.expectEqualStrings("", cleared.actions.items()[0].location.items());
    try testing.expectEqualStrings("Keep", cleared.actions.items()[1].location.items());

    _ = try e.undo();
    try testing.expect(e.map.at(first) != null and e.map.at(second) != null and e.map.at(also_deleted) != null);
    try testing.expectEqualStrings("crossing", e.map.at(linked).?.location_name.constSlice());
    try testing.expectEqualStrings("Crossing", e.map.script.triggers.items[0].location.items());
    try testing.expectEqualStrings("LEDGE", e.map.script.triggers.items[0].actions.items()[0].location.items());
    _ = try e.undo();
    try testing.expectEqual(@as(usize, 0), e.map.script.triggers.items.len);
    _ = try e.redo();
    _ = try e.redo();
    try testing.expect(!e.map.at(linked).?.isDropBoulder());
    try testing.expectEqualStrings("", e.map.script.triggers.items[0].actions.items()[0].location.items());
}

test "a rock's menu offers the shape it lacks, and a boulder that drops offers neither" {
    var e = Editor.init(null);
    defer e.deinit();
    const rock = try e.place(.{ .kind = .rock, .x = 0, .z = 0 });
    const falling = try e.map.add(.{ .kind = .boulder, .x = 6, .z = 0, .location_name = map_names.boundedName("Fall") });
    for ([_]Action{ .make_round, .make_angular }, [_]bool{ true, false }) |action, round| {
        try testing.expect(std.mem.indexOfScalar(Action, editor.extras(&e.map.at(rock).?), action) != null);
        e.select(rock, false);
        try e.perform(action, null);
        try testing.expectEqual(round, e.map.at(rock).?.isRound());
    }
    _ = try e.undo();
    try testing.expect(e.map.at(rock).?.isRound());
    try testing.expectEqualSlices(Action, &.{.new_seed}, editor.extras(&e.map.at(falling).?));
}

test "the right-click menu offers what lies under the cursor and each pick is one undo entry" {
    var e = Editor.init(null);
    defer e.deinit();
    const arch = try e.place(.{ .kind = .arch, .x = 8, .z = 8, .shape = jitter.defaultShape(.arch) });
    const tree = try e.place(.{ .kind = .tree, .x = -8, .z = 8 });
    e.select(tree, false);
    const on_arch = e.menu(.{ .x = 0, .y = 0 }, arch, null).?;
    try testing.expectEqualSlices(Action, &.{ .delete, .duplicate, .reroll, .new_seed, .mirror, .add_favorite, .focus }, on_arch.actions.constSlice());
    try testing.expect(e.selected(arch) and !e.selected(tree));
    try testing.expectEqualSlices(Action, &.{.focus}, e.menu(.{ .x = 0, .y = 0 }, start_id, null).?.actions.constSlice());
    terrain.paint(&e.map, -2, 2, -2, 2, -1);
    _ = try e.map.add(.{ .kind = .ramp, .x = 2, .z = 0, .shape = jitter.defaultShape(.ramp) });
    e.ground_state = .lost;
    const dry_pit = e.menu(.{ .x = 0, .y = 0 }, null, v(0, 0, 0)).?;
    try testing.expectEqualSlices(Action, &.{ .fill, .paint, .flatten, .start_here, .play_here }, dry_pit.actions.constSlice());
    const entries = e.history.entries.items.len;
    const shore = terrain.waterlineX(e.groundNow(), 0.25, 2, 5, 0);
    try e.pour(shore + 0.1, 0.25, .clear);
    try testing.expect(!e.groundNow().wet(0, 0));
    try e.perform(.fill, dry_pit.at);
    try testing.expect(e.groundNow().wet(0, 0));
    try testing.expect(e.groundNow().wet(shore - 0.1, 0.25) and !e.groundNow().wet(shore + 0.1, 0.25));
    try e.pour(shore + 0.1, 0.25, null);
    try testing.expect(e.groundNow().wet(0, 0));
    try testing.expectEqual(Action.drain, e.menu(.{ .x = 0, .y = 0 }, null, v(0, 0, 0)).?.actions.get(0));
    try e.perform(.drain, v(0, 0, 0));
    try testing.expect(!e.groundNow().wet(0, 0));
    try e.perform(.start_here, v(5, 0, -5));
    try testing.expectEqual(map_settings.Start{ .x = 5, .z = -5 }, e.map.start);
    try testing.expectEqual(entries + 3, e.history.entries.items.len);
    try testing.expect(e.menu(.{ .x = 0, .y = 0 }, null, null) == null);
}

test "painted shallows offer ground actions without pond commands" {
    var e = Editor.init(null);
    defer e.deinit();
    for (std.enums.values(terrain.WaterKind)) |kind| {
        e.armed = .{ .shallows = kind };
        try e.beginStroke();
        e.paint(2, 2, false);
        try e.endStroke();
        try testing.expectEqual(kind, e.groundNow().shallowsAt(2, 2).?.kind);
        const m = e.menu(.zero(), null, v(2, 0, 2)).?;
        try testing.expectEqualSlices(Action, &.{ .paint, .flatten, .start_here, .play_here }, m.actions.constSlice());
    }
}

test "a right-click on an object removed in the same frame selects nothing" {
    var e = Editor.init(null);
    defer e.deinit();
    const tree = try e.place(.{ .kind = .tree, .x = -8, .z = 8 });
    const other = try e.place(.{ .kind = .tree, .x = 8, .z = 8 });
    e.select(tree, false);
    try e.deleteSelection();
    const ground = e.menu(.{ .x = 0, .y = 0 }, tree, v(0, 0, 0)).?;
    try testing.expect(ground.at != null and !e.selected(tree));
    e.select(other, false);
    e.select(start_id, true);
    try e.transformGroup(.move_x, true);
    try testing.expectEqual(8 + Editor.group_shift, e.map.at(other).?.x);
}

test "a refused ghost does not place and a cancelled drag leaves no entry" {
    var e = Editor.init(null);
    defer e.deinit();
    e.armed = .{ .kind = .tree };
    e.rollGhost(0, 0);
    _ = (try e.placeGhost()).?;
    e.ghost.?.x = 0;
    e.ghost.?.z = 0;
    try testing.expect(try e.placeGhost() == null);
    try testing.expectEqual(jitter.Refusal.overlap, e.ghost_state);
    const id = e.map.placements.items[0].id;
    e.select(id, false);
    e.markSaved();
    const entries = e.history.entries.items.len;
    try e.beginGesture();
    e.map.get(id).?.x = 4;
    try e.cancelGesture();
    try testing.expectEqual(@as(f32, 0), e.map.get(id).?.x);
    try testing.expectEqual(entries, e.history.entries.items.len);
    try testing.expect(!e.dirty());
}

test "an object dragged past the edge stops inside the floor wherever it started" {
    var e = Editor.init(null);
    defer e.deinit();
    e.newMap("edge", 26, 26);
    const id = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    e.select(id, false);
    var prng = std.Random.DefaultPrng.init(5);
    const random = prng.random();
    for (0..64) |_| {
        const p = e.map.get(id).?;
        p.x = random.float(f32) * 24 - 12;
        p.z = random.float(f32) * 24 - 12;
        try e.beginGesture();
        e.dragSelection(100, -100);
        try testing.expect(e.map.floor().contains(e.map.at(id).?.x, e.map.at(id).?.z));
        try testing.expectApproxEqAbs(13, e.map.at(id).?.x, 1e-4);
        try e.cancelGesture();
    }
}

test "full editor history keeps chronological undo, redo and branching across rollover" {
    const history = @import("editor_history.zig");
    try testing.expect(@sizeOf(history.Entry) < @sizeOf(history.LookChange));
    const limit = history.History.limit;
    var e = Editor.init(null);
    defer e.deinit();
    for (0..limit + 3) |i| {
        if (i == limit) e.history.saved_revision = e.history.map_revision;
        if (i == limit + 1) {
            try e.history.pushLooks(&.{ .before = .{}, .after = .{} });
        } else try e.history.push(.{ .title = .{ .before = .{}, .after = .{} } });
    }
    try testing.expectEqual(limit, e.history.cursor);
    _ = try e.undo();
    try testing.expect((try e.undo()) != null);
    _ = try e.undo();
    try testing.expect(!e.dirty());
    for (3..limit) |_| _ = try e.undo();
    try testing.expect(!e.canUndo());
    try testing.expectEqual(@as(u64, 3), e.history.map_revision);
    for (0..limit - 1) |_| _ = try e.redo();
    try testing.expectEqual(limit + 1, e.history.map_revision);
    try e.history.push(.{ .title = .{ .before = .{}, .after = .{} } });
    try testing.expect(!e.canRedo());
    try testing.expectEqual(limit + 3, e.history.map_revision);
    _ = try e.undo();
    try testing.expect((try e.undo()) != null);
    try testing.expectEqual(limit + 1, e.history.map_revision);
}

test "undo and redo track the saved map through look changes and branched history" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap(map_bundle.fixtureName("checkpoint"), 30, 30);
    _ = try e.place(.{ .kind = .tree, .x = 1, .z = 2 });
    _ = try e.undo();
    try testing.expect(e.dirty());
    _ = try e.redo();
    try e.save();
    var changed = wardrobe.Looks{};
    changed.leaves.red = 17;
    e.changeLooks(.{}, changed);
    try e.bankLooks();
    _ = try e.place(.{ .kind = .bird, .x = 0, .z = 0 });
    _ = try e.undo();
    try testing.expect(!e.dirty());
    try testing.expect(try e.undo() != null);
    try testing.expect(!e.dirty());
    _ = try e.undo();
    try testing.expect(e.dirty());
    _ = try e.redo();
    try testing.expect(!e.dirty());
    _ = try e.undo();
    _ = try e.place(.{ .kind = .chest, .x = 0, .z = 0 });
    _ = try e.undo();
    _ = try e.redo();
    try testing.expect(e.dirty());
    try e.save();
    try e.saveAs(map_names.boundedName(map_bundle.fixtureName("renamed")), e.map.floor_w, e.map.floor_d);
    _ = try e.undo();
    _ = try e.redo();
    try testing.expect(!e.dirty());
}

test "an unchanged script records no edit and keeps redo" {
    var e = Editor.init(null);
    defer e.deinit();
    _ = try e.map.script.addFlag();
    var next = try e.map.script.clone();
    defer next.deinit();
    _ = try next.addFlag();
    try e.replaceScript(&next);
    _ = try e.undo();
    var same = try e.map.script.clone();
    defer same.deinit();
    const name = &same.flags.items[0].name;
    name.values.buffer[name.items().len] ^= 1;
    try e.replaceScript(&same);
    try testing.expect(!e.dirty());
    try testing.expectEqual(@as(usize, 0), e.history.cursor);
    try testing.expectEqual(@as(usize, 1), e.history.entries.items.len);
}

test "a script record added after undo gets a new ID" {
    var e = Editor.init(null);
    defer e.deinit();
    var next = try e.map.script.clone();
    defer next.deinit();
    const abandoned_line = try next.addLine(0);
    const abandoned_trigger = try next.addTrigger();
    try e.replaceScript(&next);
    _ = try e.undo();
    try testing.expectEqual(@as(usize, 0), e.map.script.lines.items.len);
    try testing.expectEqual(@as(usize, 0), e.map.script.triggers.items.len);
    next = try e.map.script.clone();
    try testing.expect((try next.addLine(0)) > abandoned_line);
    try testing.expect((try next.addTrigger()) > abandoned_trigger);
}

const Move = struct {
    fn to(x: f32, p: *Placement) void {
        p.x = x;
    }
};

test "a school of fish is refused on dry ground and placed in a pond" {
    var e = Editor.init(null);
    defer e.deinit();
    terrain.paint(&e.map, -3, 3, -3, 3, -1);
    e.ground_state = .lost;
    _ = e.groundNow();
    try testing.expect(e.ground.fill(&e.map.terrain, terrain.cellAt(0.25, 0.25).?));
    e.ground_state = .lost;
    try testing.expectEqual(jitter.Refusal.dry, e.check(.{ .kind = .fish, .x = 5, .z = 0 }, &.{}));
    try testing.expectEqual(jitter.Refusal.ok, e.check(.{ .kind = .fish, .x = 1, .z = 1 }, &.{}));
    const school = try e.place(.{ .kind = .fish, .x = 1, .z = 1 });
    e.select(school, false);
    e.editSelection(@as(f32, 5), Move.to);
    try testing.expectEqual(@as(f32, 1), e.map.get(school).?.x);
    e.editSelection(@as(f32, 1.5), Move.to);
    try testing.expectEqual(@as(f32, 1.5), e.map.get(school).?.x);
}

test "a jellyfish is refused on land and in shallows and is picked where it swims" {
    var e = Editor.init(null);
    defer e.deinit();
    terrain.paint(&e.map, -3, 3, -3, 3, -1);
    e.map.terrain.water.put(terrain.cellAt(5.25, 0.25).?, terrain.WaterKind.clear.storeShallow());
    e.ground_state = .lost;
    try e.pour(0.25, 0.25, .clear);
    try testing.expectEqual(jitter.Refusal.dry, e.check(.{ .kind = .jellyfish, .x = 8, .z = 0 }, &.{}));
    try testing.expectEqual(jitter.Refusal.shallow, e.check(.{ .kind = .jellyfish, .x = 5.25, .z = 0.25 }, &.{}));
    const p = Placement{ .kind = .jellyfish, .x = 0.25, .z = 0.25, .seed = 4 };
    try testing.expectEqual(jitter.Refusal.ok, e.check(p, &.{}));
    const jelly = @import("jellyfish.zig").Jellyfish.spawn(p, .{}, e.groundNow()).?;
    try testing.expectEqual(jelly.y, e.bound(p).center.y);
    try testing.expectEqual(jelly.y, e.groundPoint(p).y);
    const id = try e.place(p);
    e.select(id, false);
    const Grow = struct {
        fn to(scale: f32, at: *Placement, _: []const @import("editor_fields.zig").Field) void {
            at.scale = scale;
        }
    };
    e.editFields(@as(f32, 12), Grow.to);
    try testing.expectEqual(1, e.map.get(id).?.scale);
    e.editFields(@as(f32, 2), Grow.to);
    try testing.expectEqual(2, e.map.get(id).?.scale);
}

test "rolling boulder bounds stay at the rock's authored height" {
    var e = Editor.init(null);
    defer e.deinit();
    const rock = Placement{ .kind = .boulder, .x = 1, .z = 1 };
    var linked = rock;
    linked.location_name = map_names.boundedName("collapse");
    try testing.expectEqual(e.bound(rock).center.y + arena.DropBoulder.height, e.bound(linked).center.y);
    linked.roll_to = .{ 3, 1 };
    try testing.expectEqual(e.bound(rock), e.bound(linked));
}

test "fish are pickable at their swim depth in a deep pond" {
    var e = Editor.init(null);
    defer e.deinit();
    terrain.paint(&e.map, -3, 3, -3, 3, -2);
    e.ground_state = .lost;
    try e.pour(0.25, 0.25, .clear);
    const p = Placement{ .kind = .fish, .x = 0.25, .z = 0.25 };
    const school = @import("fish.zig").School.spawn(p, e.groundNow()).?;
    const direction = v(0, -@sin(0.3), @cos(0.3));
    const bounds = e.bound(p);
    try testing.expectEqual(bounds.center, e.groundPoint(p));
    for (school.fish.constSlice()) |fish| {
        const target = v(fish.pos[0], fish.y, fish.pos[1]);
        const ray = rl.Ray{ .position = target.subtract(direction.scale(10)), .direction = direction };
        try testing.expect(pick.rayHitsSphere(ray, bounds.center, bounds.radius) != null);
    }
}

test "pouring the existing water kind keeps the ground build and history" {
    var e = Editor.init(null);
    defer e.deinit();
    terrain.paint(&e.map, -3, 3, -3, 3, -1);
    e.ground_state = .lost;
    try e.pour(0.25, 0.25, .clear);
    const serial = e.groundNow().serial;
    const edits = e.history.entries.items.len;
    try e.pour(0.25, 0.25, .clear);
    try testing.expectEqual(serial, e.groundNow().serial);
    try testing.expectEqual(edits, e.history.entries.items.len);

    try e.pour(0.25, 0.25, .murkwater);
    try testing.expectEqual(@as(?terrain.WaterKind, .murkwater), e.groundNow().waterKindAt(0.25, 0.25));
    try testing.expectEqual(edits + 1, e.history.entries.items.len);
}

test "converting a pond to lava blocks walking and rejects fish and floating props until undo" {
    var e = Editor.init(null);
    defer e.deinit();
    terrain.paint(&e.map, -3, 3, -3, 3, -1);
    try e.pour(0.25, 0.25, .clear);
    const height = e.groundNow().top(1, 1);
    try e.pour(0.25, 0.25, .lava);
    const ground = e.groundNow();
    try testing.expectEqual(height, ground.top(1, 1));
    try testing.expect(ground.deepWaterAt(1, 1) and ground.waterKindAt(1, 1) == .lava);
    try testing.expect(!ground.submergedSegment(.{ 0, 0 }, .{ 1, 1 }));
    for ([_]Kind{ .fish, .floating_barrel }) |kind| {
        try testing.expectEqual(jitter.Refusal.dry, e.check(.{ .kind = kind, .x = 1, .z = 1 }, &.{}));
    }
    _ = try e.undo();
    try testing.expect(e.groundNow().swimmable(1, 1));
    _ = try e.redo();
    try e.pour(0.25, 0.25, null);
    try testing.expect(!e.groundNow().wet(1, 1));
}

test "undoing a pond refuses a stationary water placement ghost" {
    var e = Editor.init(null);
    defer e.deinit();
    terrain.paint(&e.map, -3, 3, -3, 3, -1);
    e.ground_state = .lost;
    try e.pour(0.25, 0.25, .clear);
    for ([_]Kind{ .fish, .floating_plank, .floating_crate, .floating_barrel }) |kind| {
        e.armed = .{ .kind = kind };
        e.rollGhost(1, 1);
        try testing.expectEqual(jitter.Refusal.ok, e.ghost_state);
        _ = try e.undo();
        e.rollGhost(1, 1);
        try testing.expectEqual(jitter.Refusal.dry, e.ghost_state);
        _ = try e.redo();
        e.rollGhost(1, 1);
        try testing.expectEqual(jitter.Refusal.ok, e.ghost_state);
    }
}

test "floating debris left by a drained pond can only be duplicated after refilling" {
    var e = Editor.init(null);
    defer e.deinit();
    terrain.paint(&e.map, -3, 3, -3, 3, -1);
    e.ground_state = .lost;
    const x = 0.25;
    const z = 0.25;
    try e.pour(x, z, .clear);
    const original = try e.place(.{ .kind = .floating_crate, .x = x, .z = z });
    e.select(original, false);
    try e.pour(x, z, null);
    try e.duplicateSelection();
    try testing.expectEqual(@as(usize, 1), e.map.count(.floating_crate));
    try testing.expect(e.selected(original));

    try e.pour(x, z, .clear);
    try e.duplicateSelection();
    try testing.expectEqual(@as(usize, 2), e.map.count(.floating_crate));
}

test "saving banks an open gesture as one undo step" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap(map_bundle.fixtureName("gesture_checkpoint"), 30, 30);
    const tree = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    e.select(tree, false);
    try e.beginGesture();
    e.map.get(tree).?.x = 2;
    try e.save();
    try testing.expect(e.gesture == null and !e.dirty());
    _ = try e.undo();
    try testing.expect(e.dirty());
    try testing.expectEqual(@as(f32, 0), e.map.at(tree).?.x);
    _ = try e.redo();
    try testing.expect(!e.dirty());
    try testing.expectEqual(@as(f32, 2), e.map.at(tree).?.x);
}

test "open centres the orbit at the hero's ground height" {
    var e = Editor.init(null);
    defer e.deinit();
    var map = World{};
    map.terrain.levels.put(terrain.cellAt(0.25, 0.25).?, 2);
    map.start.x = 0.25;
    map.start.z = 0.25;
    e.reset(map, map_bundle.fixtureName("raised_start"));
    try testing.expectEqual(terrain.levelRise(2), e.orbit.target.y);
}

test "an unsettled look edit precedes the next map action in history" {
    var e = Editor.init(null);
    defer e.deinit();
    const id = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    e.select(id, false);
    const before = wardrobe.Looks{};
    var after = before;
    after.coat.green ^= 1;
    e.changeLooks(before, after);
    try e.deleteSelection();
    try testing.expect((try e.undo()) == null);
    try testing.expect(e.map.at(id) != null);
    try testing.expectEqual(before, (try e.undo()).?.after);
}

test "undo updates a stationary ghost and rebuilds the ground only for landforms" {
    var e = Editor.init(null);
    defer e.deinit();
    e.armed = .{ .kind = .tree };
    const serial = e.groundNow().serial;
    e.rollGhost(0, 0);
    _ = (try e.placeGhost()).?;
    try testing.expectEqual(jitter.Refusal.overlap, e.ghost_state);
    _ = try e.undo();
    e.rollGhost(0, 0);
    try testing.expectEqual(jitter.Refusal.ok, e.ghost_state);
    _ = try e.redo();
    e.rollGhost(0, 0);
    try testing.expectEqual(jitter.Refusal.overlap, e.ghost_state);
    try testing.expectEqual(serial, e.groundNow().serial);
    _ = try e.place(.{ .kind = .ladder, .x = 2, .z = 0 });
    _ = e.groundNow();
    _ = try e.undo();
    try testing.expect(e.groundStale());
    _ = e.groundNow();
    _ = try e.redo();
    try testing.expect(e.groundStale());
}

test "terrain clipboard includes partial cells and the exact positive floor boundary" {
    var e = Editor.init(null);
    defer e.deinit();
    e.newMap("edge", 60.25, 60);
    const source = terrain.cellAt(30.1, 0.25).?;
    e.map.terrain.cover.put(source, .sand);
    try e.selectCells(&.{@intCast(source)});
    try e.copySelection();
    try testing.expectEqual(1, e.clipboard_cells.items.len);
    const target = terrain.cellAt(-30.1, 29.75).?;
    try e.pasteAt(v(-30.1, 0, e.map.halfZ()));
    try testing.expectEqual(terrain.Cover.sand, e.map.terrain.cover.at(target));
    try testing.expect(e.cellSelected(target));
    _ = try e.undo();
    try testing.expectEqual(terrain.Cover.base, e.map.terrain.cover.at(target));
    e.deselect();
    try e.selectCells(&.{ @intCast(source - 1), @intCast(source) });
    try e.copySelection();
    try e.pasteAt(v(-30.75, 0, 0.25));
    try testing.expectEqual(terrain.Cover.sand, e.map.terrain.cover.at(terrain.cellAt(-30.1, 0.25).?));
    try testing.expectEqual(1, e.selected_cells.items.len);
}

test "copied terrain pastes with its objects in one undo step and the menu narrows a selection to objects" {
    var e = Editor.init(null);
    defer e.deinit();
    const source = terrain.cellAt(-4.25, 0.25).?;
    const neighbor = terrain.cellAt(-3.75, 0.25).?;
    e.map.terrain.levels.put(source, 1);
    e.map.terrain.cover.put(neighbor, .sand);
    e.ground_state = .lost;
    const fragment = try e.place(.{ .kind = .cracked_fragment, .x = -3.8, .z = 0.25 });
    e.select(fragment, false);
    try e.selectCells(&.{ @intCast(neighbor), @intCast(source), @intCast(source) });
    try testing.expectEqual(@as(usize, 2), e.selected_cells.items.len);
    try e.copySelection();
    try testing.expectEqual(@as(usize, 2), e.clipboard_cells.items.len);

    try e.pasteAt(v(4.1, 0, 4.4));
    const pasted = terrain.cellAt(4.25, 4.25).?;
    const pasted_neighbor = terrain.cellAt(4.75, 4.25).?;
    try testing.expectEqual(@as(i8, 1), e.map.terrain.levels.at(pasted));
    try testing.expectEqual(terrain.Cover.sand, e.map.terrain.cover.at(pasted_neighbor));
    try testing.expectEqual(@as(usize, 2), e.map.placements.items.len);
    const copy = e.map.placements.items[1];
    try testing.expectApproxEqAbs(@as(f32, 4.7), copy.x, 0.0001);
    try testing.expectApproxEqAbs(@as(f32, 4.25), copy.z, 0.0001);
    try testing.expect(e.cellSelected(pasted) and e.cellSelected(pasted_neighbor) and e.selected(copy.id));

    const m = e.menu(.{ .x = 0, .y = 0 }, null, v(4.25, 0, 4.25)).?;
    try testing.expectEqual(Action.objects_only, m.actions.get(0));
    try m.choose(&e, .objects_only);
    try testing.expectEqual(@as(usize, 0), e.selected_cells.items.len);
    try testing.expect(e.selected(copy.id));
    try testing.expect(e.menu(.{ .x = 0, .y = 0 }, null, v(4.25, 0, 4.25)).?.actions.get(0) != .objects_only);

    _ = try e.undo();
    try testing.expectEqual(@as(i8, 0), e.map.terrain.levels.at(pasted));
    try testing.expectEqual(terrain.Cover.base, e.map.terrain.cover.at(pasted_neighbor));
    try testing.expectEqual(@as(usize, 1), e.map.placements.items.len);
    _ = try e.redo();
    try testing.expectEqual(@as(i8, 1), e.map.terrain.levels.at(pasted));
    try testing.expectEqual(@as(usize, 2), e.map.placements.items.len);
}

test "group paste preserves recipes and spacing, refuses a partial paste, and rotates about the center" {
    var e = Editor.init(null);
    defer e.deinit();
    const left = try e.place(.{ .kind = .bush, .x = -2, .z = 0, .seed = 37, .style = .{ .bush = .{ .bough_height = .low } } });
    const right = try e.place(.{ .kind = .cracked_fragment, .x = 2, .z = 0 });
    e.select(left, false);
    e.select(right, true);
    try e.copySelection();
    try e.pasteAt(v(e.map.halfX(), 0, 6));
    try testing.expectEqual(@as(usize, 2), e.map.placements.items.len);
    try e.pasteAt(v(0, 0, 6));
    const copies = [2]u32{ e.selection.items[0], e.selection.items[1] };
    try testing.expect(copies[0] != left and copies[1] != right);
    const bush = e.map.at(copies[0]).?;
    try testing.expectEqual(@as(u64, 37), bush.seed);
    try testing.expectEqual(e.map.at(left).?.style, bush.style);
    try testing.expectEqual(@as(f32, 6), bush.z);
    try e.transformGroup(.rotate, true);
    const a = e.map.at(copies[0]).?;
    const b = e.map.at(copies[1]).?;
    try testing.expectApproxEqAbs(@as(f32, 12), a.z + b.z, 0.0001);
    try testing.expectApproxEqAbs(@as(f32, 4), calc.distXZ(v(a.x, 0, a.z), v(b.x, 0, b.z)), 0.0001);
    try testing.expect(a.z > 6 and a.yaw == Editor.group_turn);
    _ = try e.undo();
    try testing.expectEqual(bush, e.map.at(copies[0]).?);
    _ = try e.undo();
    try testing.expectEqual(@as(usize, 2), e.map.placements.items.len);
    _ = try e.redo();
    try testing.expectEqual(bush, e.map.at(copies[0]).?);
    e.select(copies[0], false);
    e.select(copies[1], true);
    try e.transformGroup(.move_x, true);
    try testing.expectEqual(bush.x + Editor.group_shift, e.map.at(copies[0]).?.x);
    try e.transformGroup(.scale, true);
    try testing.expectApproxEqAbs(4 * Editor.group_scale, e.map.at(copies[1]).?.x - e.map.at(copies[0]).?.x, 0.0001);
    try testing.expectApproxEqAbs(Editor.group_scale, e.map.at(copies[0]).?.scale, 0.0001);
    e.select(copies[0], false);
    try e.copySelection();
    try e.deleteSelection();
    try e.pasteAt(v(-5, 0, -3));
    try testing.expectEqual(@as(usize, 1), e.selection.items.len);
    const single = e.map.at(e.selection.items[0]).?;
    try testing.expectEqual(@as(f32, -5), single.x);
    try testing.expectEqual(@as(f32, -3), single.z);
    try testing.expectEqual(bush.style, single.style);
    e.deselect();
    try e.copySelection();
    try testing.expectEqual(@as(usize, 1), e.clipboard.items.len);
}

test "a group move seats a cliff fixture against the moved ramp in either selection order" {
    for ([_]bool{ false, true }) |ramp_first| {
        var e = Editor.init(null);
        defer e.deinit();
        terrain.paint(&e.map, -5, 5, 0, 5, 1);
        terrain.paint(&e.map, 0, 5, -5, 5, 1);
        const vines = try e.map.add(.{ .kind = .cliff_vines, .x = -1.75, .z = -0.25 });
        const ramp = try e.map.add(.{ .kind = .ramp, .x = 0.25, .z = -0.25, .shape = .{ .w = 1.5, .d = 0.75 } });
        _ = e.groundNow();
        e.select(if (ramp_first) ramp else vines, false);
        e.select(if (ramp_first) vines else ramp, true);
        try e.transformGroup(.move_x, true);
        try testing.expectEqual(@as(f32, -1.25), e.map.at(vines).?.x);
        try testing.expectEqual(@as(f32, 0), e.map.at(vines).?.yaw);
        try testing.expectEqual(@as(f32, 0.75), e.map.at(ramp).?.x);
    }
}

test "pasting a linked boulder requires its location in the paste or on the destination map" {
    var e = Editor.init(null);
    defer e.deinit();
    const name = map_names.boundedName("collapse");
    const boulder = try e.map.add(.{ .kind = .boulder, .x = 1, .z = 0, .location_name = name });
    const location = try e.map.add(.{ .kind = .location, .x = -1, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = name });
    var original = try e.map.clone();
    defer original.deinit();
    e.select(boulder, false);
    try e.copySelection();
    e.reset(.{}, "test_destination");
    try e.pasteAt(v(0, 0, 3));
    try testing.expectEqual(@as(usize, 0), e.map.placements.items.len);
    try testing.expect(!e.dirty());
    _ = try e.map.add(.{ .kind = .location, .x = -1, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = name });
    try e.pasteAt(v(0, 0, 3));
    try testing.expectEqual(@as(usize, 2), e.map.placements.items.len);

    e.reset(original, "test_source");
    original = .{};
    e.select(boulder, false);
    e.select(location, true);
    try e.copySelection();
    e.reset(.{}, "test_destination");
    try e.pasteAt(v(0, 0, 3));
    try testing.expectEqual(@as(usize, 2), e.map.placements.items.len);
    try testing.expectEqualStrings(name.constSlice(), e.map.placements.items[0].location_name.constSlice());
    try testing.expect(e.map.namedLocation(name.constSlice()) != null);
}

test "naming the unnamed floor keeps a copied fog door linked to its boss" {
    var e = Editor.init(null);
    defer e.deinit();
    e.reset(.{}, "");
    _ = try e.map.add(.{ .kind = .mother_lantern, .x = -6, .z = -6, .boss = 1 });
    const door = try e.map.add(.{ .kind = .fog_door, .x = 0, .z = 0, .boss = 1, .shape = jitter.defaultShape(.fog_door) });
    e.select(door, false);
    try e.copySelection();
    e.rebaseName("test_named", false);
    try e.pasteAt(v(6, 0, 6));
    try testing.expectEqual(@as(u32, 1), e.map.at(e.selection.items[0]).?.boss);
}

test "a pasted rolling boulder rolls the same way from its new place and stays on the floor" {
    var e = Editor.init(null);
    defer e.deinit();
    const name = map_names.boundedName("collapse");
    _ = try e.map.add(.{ .kind = .location, .x = 0, .z = -4, .shape = .{ .w = 2, .d = 2 }, .location_name = name });
    const boulder = try e.map.add(.{ .kind = .boulder, .x = 1, .z = 0, .location_name = name, .roll_to = .{ 4, 2 } });
    e.select(boulder, false);
    try e.copySelection();
    try e.pasteAt(v(-5, 0, 3));
    try testing.expectEqual([2]f32{ -2, 5 }, e.map.at(e.selection.items[0]).?.roll_to.?);
    const edge = e.map.floor().hx;
    try e.pasteAt(v(edge - 1, 0, -3));
    try testing.expectEqual(edge, e.map.at(e.selection.items[0]).?.roll_to.?[0]);
}

test "pasting a linked door keeps its local link only while the target door exists" {
    var e = Editor.init(null);
    defer e.deinit();
    terrain.paint(&e.map, -10, 10, 0, 3, 4);
    const foot: f32 = -0.25;
    const source = try e.map.add(.{ .kind = .cave, .x = -6.25, .z = foot, .target_door = map_names.boundedName("east") });
    const target = try e.map.add(.{ .kind = .cave, .x = -2.25, .z = foot, .door_name = map_names.boundedName("east") });
    e.select(source, false);
    try e.copySelection();
    try e.pasteAt(v(1.75, 0, foot));
    const placed = &e.map.placements;
    try testing.expectEqual(@as(usize, 3), placed.items.len);
    try testing.expectEqualStrings("east", placed.items[2].target_door.constSlice());
    e.select(target, false);
    try e.deleteSelection();
    try e.pasteAt(v(5.75, 0, foot));
    try testing.expectEqual(@as(usize, 3), placed.items.len);
    try testing.expectEqual(@as(usize, 0), placed.items[2].target_door.len);
}

test "a refused mixed paste leaves the ground at its original height" {
    var e = Editor.init(null);
    defer e.deinit();
    terrain.paint(&e.map, 0, 5, -2, 2, 1);
    try e.clipboard.appendSlice(gpa, &.{
        .{ .kind = .ramp, .x = 0, .z = 0, .shape = .{ .w = 1.5, .d = 1 } },
        .{ .kind = .fish, .x = 0, .z = 3 },
    });

    try e.pasteAt(v(0, 0, 0));
    try testing.expectEqual(@as(usize, 0), e.map.placements.items.len);
    try testing.expectEqual(terrain.step, e.groundNow().rise(0.25, 0.25));
}

test "group moves and pastes check cave footing against the final ramp layout" {
    var e = Editor.init(null);
    defer e.deinit();
    terrain.paint(&e.map, -8, 8, 0, 8, 1);
    const cave = Placement{ .kind = .cave, .x = 0.25, .z = -0.25 };
    const ramp = Placement{ .kind = .ramp, .x = 1.75, .z = 0, .yaw = 90, .shape = .{ .w = 1.5, .d = 0.25 } };
    const cave_id = try e.place(cave);
    const ramp_id = try e.place(ramp);
    e.select(cave_id, false);
    e.select(ramp_id, true);
    try e.transformGroup(.move_x, true);
    try testing.expectEqual(cave.x + Editor.group_shift, e.map.at(cave_id).?.x);
    try testing.expectEqual(ramp.x + Editor.group_shift, e.map.at(ramp_id).?.x);
    _ = try e.undo();
    try testing.expectEqual(cave.x, e.map.at(cave_id).?.x);
    try testing.expectEqual(ramp.x, e.map.at(ramp_id).?.x);

    try e.deleteSelection();
    var shifted_cave = cave;
    shifted_cave.x += Editor.group_shift;
    try testing.expectEqual(jitter.Refusal.ok, e.check(shifted_cave, &.{}));
    try e.clipboard.appendSlice(gpa, &.{ shifted_cave, ramp });
    try e.pasteAt(v(0, 0, 0));
    try testing.expectEqual(@as(usize, 0), e.map.placements.items.len);
    try testing.expectEqual(jitter.Refusal.ok, e.check(shifted_cave, &.{}));
}

test "the gesture footprint cache follows selected edits and refreshes for other edits and selections" {
    var e = Editor.init(null);
    defer e.deinit();
    const moving = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    const blocker = try e.place(.{ .kind = .tree, .x = 5, .z = 0 });
    e.select(moving, false);
    for (1..jitter.Standing.min_indexed_checks) |i| {
        e.select(try e.place(.{ .kind = .grass, .x = 0, .z = @floatFromInt(4 + i) }), true);
    }
    try e.beginGesture();
    e.editSelection(@as(f32, 1), Move.to);
    const gesture = e.footing_of.?.gesture;
    e.editSelection(@as(f32, 2), Move.to);
    try testing.expectEqual(gesture, e.footing_of.?.gesture);
    try testing.expectEqual(e.placement_serial, e.footing_of.?.map.placements);

    e.map.get(blocker).?.x = 3;
    e.touchGeometry(blocker, .tree);
    e.editSelection(@as(f32, 3), Move.to);
    try testing.expectEqual(@as(f32, 2), e.map.at(moving).?.x);

    e.select(blocker, false);
    e.editSelection(@as(f32, 2), Move.to);
    try testing.expectEqual(@as(f32, 3), e.map.at(blocker).?.x);
    try e.endGesture();
}

test "resizing during a gesture refreshes the surrounding cliff footprints" {
    var e = Editor.init(null);
    defer e.deinit();
    e.map.floor_w = terrain_grid.min_floor + 1;
    const edge = terrain_grid.min_floor / 2;
    terrain.paint(&e.map, -edge, edge - terrain.cell, -edge, edge, 1);
    _ = try e.place(.{ .kind = .cliff_vines, .x = edge, .z = 0.25, .yaw = 270 });
    const moving = try e.place(.{ .kind = .cliff_vines, .x = edge - terrain.cell / 2, .z = 3, .yaw = 270 });
    const MoveDepth = struct {
        fn to(z: f32, p: *Placement) void {
            p.z = z;
        }
    };
    e.select(moving, false);
    try e.beginGesture();
    e.editSelection(@as(f32, 2.75), MoveDepth.to);
    try testing.expectEqual(@as(f32, 2.75), e.map.at(moving).?.z);
    e.setFloor(terrain_grid.min_floor, e.map.floor_d);
    e.editSelection(@as(f32, 0.25), MoveDepth.to);
    try testing.expectEqual(@as(f32, 2.75), e.map.at(moving).?.z);
    try e.endGesture();
}

test "an edit that leaves a placement unchanged marks nothing for rebaking" {
    var e = Editor.init(null);
    defer e.deinit();
    const id = try e.place(jitter.roll(.arch, e.prng.random(), 1, 1));
    e.select(id, false);
    e.changes.clearRetainingCapacity();
    const Same = struct {
        fn apply(_: void, _: *Placement) void {}
    };
    e.editSelection({}, Same.apply);
    try testing.expectEqual(@as(usize, 0), e.changes.count());
}

test "re-roll changes jitter as one entry and duplicates land in place with fresh seeds" {
    var e = Editor.init(null);
    defer e.deinit();
    var tree = jitter.roll(.tree, e.prng.random(), 2, 2);
    tree.tailoring.at(.leaves).set.insert(.red);
    const id = try e.place(tree);
    e.select(id, false);
    const before = e.map.get(id).?.*;
    try e.rerollSelection();
    const after = e.map.get(id).?.*;
    try testing.expect(after.seed != before.seed and after.x == before.x and after.z == before.z);
    try testing.expectEqual(before.tailoring, after.tailoring);
    try testing.expectEqual(@as(usize, 2), e.history.entries.items.len);
    try e.duplicateSelection();
    try testing.expectEqual(@as(usize, 2), e.map.placements.items.len);
    const copy = e.map.get(e.selection.items[0]).?.*;
    try testing.expect(copy.id != id and copy.x == after.x and copy.seed != after.seed);
    try testing.expectEqual(after.tailoring, copy.tailoring);
}

test "duplicating a named door and location keeps the map reloadable" {
    var e = Editor.init(null);
    defer e.deinit();
    terrain.paint(&e.map, -8, 8, 0, 8, 1);
    const door = try e.map.add(.{
        .kind = .cave,
        .x = 0.25,
        .z = -0.25,
        .door_name = map_names.boundedName("entrance"),
        .destination = map_names.boundedName("other"),
    });
    const location = try e.map.add(.{
        .kind = .location,
        .x = -2,
        .z = -2,
        .shape = .{ .w = 2, .d = 2 },
        .location_name = map_names.boundedName("crossing"),
    });
    e.select(door, false);
    e.select(location, true);
    try e.duplicateSelection();
    const bytes = try map_format.encode(&e.map);
    defer gpa.free(bytes);
    var reloaded = try map_format.parse(bytes);
    defer reloaded.deinit();
    try testing.expectEqual(@as(usize, 4), reloaded.placements.items.len);
    try testing.expectEqual(door, reloaded.namedDoor("entrance").?);
    try testing.expectEqual(location, reloaded.namedLocation("crossing").?.id);
    try testing.expectEqualStrings("other", reloaded.placements.items[2].destination.constSlice());
}

test "area edits preserve trigger references through resize, undo, redo and reload" {
    var e = Editor.init(null);
    defer e.deinit();
    const map = try map_format.parse(
        \\version: 8
        \\name: Coast
        \\floor: 20 20
        \\at: location 0 0 w=2 d=2 locationName=Coast
        \\script_flag: {"id":1,"name":"In quarry"}
        \\trigger: {"id":1,"event":"enter_location","location":"Quarry","actions":[{"kind":"set_flag","target":1}]}
    );
    e.reset(map, "test_areas");
    const path = try area_map.Path.fromSlice(&.{ .{ -10, 0 }, .{ 0, -3 }, .{ 10, 0 } });
    try e.editArea(.{ .add = .{ .path = path, .side = .second } }, map_names.boundedName("Quarry"));
    try std.testing.expectEqualStrings(editor.untitled_area, e.map.areas.titleAt(.{ 0, 4 }).?.constSlice());
    try e.editArea(.{ .rename = 1 }, map_names.boundedName("Mine"));
    const trigger = struct {
        fn location(edited: *const Editor) []const u8 {
            return edited.map.script.triggers.items[0].location.items();
        }
    }.location;
    try std.testing.expectEqualStrings("Mine", trigger(&e));
    _ = try e.undo();
    try std.testing.expectEqualStrings("Quarry", trigger(&e));
    try std.testing.expectEqualStrings("Quarry", e.map.areas.titleAt(.{ 0, -4 }).?.constSlice());
    _ = try e.redo();
    try std.testing.expectEqualStrings("Mine", trigger(&e));
    e.setFloor(24, 24);
    try std.testing.expectEqualStrings("Mine", e.map.areas.titleAt(.{ 11, -1 }).?.constSlice());
    const encoded = try map_format.encode(&e.map);
    defer std.heap.page_allocator.free(encoded);
    var decoded = try map_format.parse(encoded);
    defer decoded.deinit();
    try std.testing.expectEqualStrings("Mine", decoded.areas.titleAt(.{ 11, -1 }).?.constSlice());
}

test "saving door renames and renaming a map file retarget incoming doors" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const source = map_bundle.fixtureName("rename_source");
    const incoming = map_bundle.fixtureName("rename_incoming");
    const renamed = map_bundle.fixtureName("rename_result");
    var e = Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap(source, 40, 40);
    const target = try e.place(.{ .kind = .cave, .x = 1, .z = 0, .door_name = map_names.boundedName("entry") });
    const local = try e.place(.{ .kind = .cave, .x = 4, .z = 0, .destination = map_names.boundedName(source), .target_door = map_names.boundedName("entry") });
    try e.save();
    var external = World{};
    defer external.deinit();
    _ = try external.add(.{ .kind = .cave, .x = 1, .z = 1, .destination = map_names.boundedName(source), .target_door = map_names.boundedName("ENTRY") });
    _ = try external.add(.{ .kind = .cave, .x = 4, .z = 1, .destination = map_names.boundedName(source) });
    _ = try external.add(.{ .kind = .cave, .x = 7, .z = 1, .target_door = map_names.boundedName("entry") });
    try e.store.saveNew(&external, incoming);

    e.select(target, false);
    try e.editDoor(target, .{ .name = "temporary" });
    _ = try e.undo();
    try e.editDoor(target, .{ .name = "arrival" });
    try e.save();
    var linked = try e.store.load(incoming);
    defer linked.deinit();
    try testing.expectEqualStrings("arrival", linked.placements.items[0].target_door.constSlice());
    try testing.expectEqualStrings("entry", linked.placements.items[2].target_door.constSlice());
    try testing.expectEqualStrings("arrival", e.map.at(local).?.target_door.constSlice());

    _ = try e.undo();
    try testing.expectError(error.MapNameInUse, e.renameFile(incoming));
    try testing.expect(e.dirty());
    try testing.expectEqualStrings(source, e.name.constSlice());
    try e.renameFile(renamed);
    try testing.expect(!e.dirty());
    try testing.expect(!try e.store.contains(source));
    try testing.expectEqualStrings(renamed, e.map.at(local).?.destination.constSlice());
    var reopened = try e.store.load(renamed);
    defer reopened.deinit();
    try testing.expectEqualStrings(renamed, reopened.name.constSlice());
    try testing.expectEqualStrings(renamed, reopened.placements.items[1].destination.constSlice());
    linked.deinit();
    linked = try e.store.load(incoming);
    try testing.expectEqualStrings(renamed, linked.placements.items[0].destination.constSlice());
    try testing.expectEqualStrings("entry", linked.placements.items[0].target_door.constSlice());
    try testing.expectEqualStrings(renamed, linked.placements.items[1].destination.constSlice());
    try testing.expectEqual(@as(usize, 0), linked.placements.items[1].target_door.len);
    try testing.expectEqual(@as(usize, 0), linked.placements.items[2].destination.len);
    _ = try e.redo();
    try testing.expectEqualStrings(renamed, e.map.at(local).?.destination.constSlice());
    try e.save();
    linked.deinit();
    linked = try e.store.load(incoming);
    try testing.expectEqualStrings("arrival", linked.placements.items[0].target_door.constSlice());
}

test "a generator row step sets the lead's choice on each selected tree as one entry, keeps their other rows and survives a re-roll" {
    var e = Editor.init(null);
    defer e.deinit();
    const crown = std.meta.fieldIndex(gen.Override(gen.Tree), "crown").?;
    const lead = try e.place(.{ .kind = .tree, .x = 0, .z = 0, .seed = 1 });
    const other = try e.place(.{ .kind = .tree, .x = 5, .z = 0, .seed = 2, .style = .{ .tree = .{ .fullness = .dense } } });
    const snag = try e.place(.{ .kind = .snag, .x = -5, .z = 0, .seed = 3 });
    for ([_]u32{ lead, other, snag }) |id| e.select(id, true);
    const entries = e.history.entries.items.len;
    try e.stepStyle(crown, true);
    try testing.expectEqual(entries + 1, e.history.entries.items.len);
    try testing.expectEqual(@as(?gen.Style, .{ .tree = .{ .crown = .natural } }), e.map.at(lead).?.style);
    try testing.expectEqual(@as(?gen.Style, .{ .tree = .{ .crown = .natural, .fullness = .dense } }), e.map.at(other).?.style);
    try testing.expectEqual(@as(?gen.Style, null), e.map.at(snag).?.style);
    try testing.expect(e.changes.contains(lead) and e.changes.contains(other));
    try e.rerollSelection();
    try testing.expectEqual(@as(?gen.Style, .{ .tree = .{ .crown = .natural } }), e.map.at(lead).?.style);
    _ = try e.undo();
    _ = try e.undo();
    try testing.expectEqual(@as(?gen.Style, null), e.map.at(lead).?.style);
    try testing.expectEqual(@as(?gen.Style, .{ .tree = .{ .fullness = .dense } }), e.map.at(other).?.style);
}

test "mushroom shape and dye stay with the selected species through undo and storage" {
    var e = Editor.init(null);
    defer e.deinit();
    const a = try e.place(.{ .kind = .bellcap, .x = -2, .z = 1 });
    const b = try e.place(.{ .kind = .tablecap, .x = 3, .z = 1 });
    e.select(a, false);
    e.select(b, true);
    const cap = (wardrobe.Looks{}).bellcap_cap;
    try testing.expect(try e.tailor(.bellcap_cap, cap, .{ .slider = .{ .which = .red, .value = 13 } }));
    try e.endGesture();
    try e.stepStyle(std.meta.fieldIndex(gen.Mushroom, "stem_shape").?, true);
    const text = try map_format.placementText(testing.allocator, e.map.at(a).?);
    defer testing.allocator.free(text);
    const loaded = try map_format.parsePlacementText(text, map_format.version);
    try testing.expect(loaded.style.?.bellcap.stem_shape != null);
    try testing.expectEqual(@as(u8, 13), loaded.tailoring.of(.bellcap_cap).over(cap).red);
    try testing.expect(e.map.at(b).?.style == null and e.map.at(b).?.tailoring.empty());
    _ = try e.undo();
    try testing.expect(e.map.at(a).?.style == null);
    _ = try e.undo();
    try testing.expect(e.map.at(a).?.tailoring.empty());
}

test "every camp generator row and dye stays with its object through undo and map storage" {
    for (std.enums.values(camp.Piece)) |piece| {
        var e = Editor.init(null);
        defer e.deinit();
        const kind = std.meta.stringToEnum(map_placement.Kind, @tagName(piece)).?;
        const id = try e.place(.{ .kind = kind, .x = 1, .z = 1, .seed = 4 });
        e.select(id, false);
        const rows = gen.Style.rows(std.meta.stringToEnum(gen.Style.Model, @tagName(piece)).?).len;
        for (0..rows) |row| try e.stepStyle(row, true);
        const part = std.meta.stringToEnum(wardrobe.Model, @tagName(piece)).?.parts()[0];
        const own = wardrobe.materialOf(.{}, part);
        try testing.expect(try e.tailor(part, own, .{ .slider = .{ .which = .red, .value = 13 } }));
        try e.endGesture();
        const changed = e.map.at(id).?;
        const text = try map_format.placementText(testing.allocator, changed);
        defer testing.allocator.free(text);
        const loaded = try map_format.parsePlacementText(text, map_format.version);
        try testing.expectEqual(changed.style, loaded.style);
        try testing.expectEqual(@as(u8, 13), loaded.tailoring.of(part).over(own).red);
        for (0..rows + 1) |_| _ = try e.undo();
        try testing.expect(e.map.at(id).?.style == null and e.map.at(id).?.tailoring.empty());
    }
}

test "the Great Twinned Toad keeps its static pose and shape through undo and map storage" {
    var e = Editor.init(null);
    defer e.deinit();
    const id = try e.place(.{ .kind = .great_twinned_toad, .x = 3, .z = 1, .scale = 0.85, .seed = 13, .style = .{ .great_twinned_toad = .{ .pose = .rest, .eyes = .huge } } });
    e.select(id, false);
    const row = std.meta.fieldIndex(gen.Override(gen.GreatTwinnedToad), "pose").?;
    try e.stepStyle(row, true);
    const changed = e.map.at(id).?;
    const text = try map_format.placementText(testing.allocator, changed);
    defer testing.allocator.free(text);
    const loaded = try map_format.parsePlacementText(text, map_format.version);
    try testing.expectEqual(@as(?gen.Style, .{ .great_twinned_toad = .{ .pose = .lash, .eyes = .huge } }), loaded.style);
    try testing.expectEqual(@as(f32, 0.85), loaded.scale);
    _ = try e.undo();
    try testing.expectEqual(@as(?gen.Style, .{ .great_twinned_toad = .{ .pose = .rest, .eyes = .huge } }), e.map.at(id).?.style);
}

test "naming an unsaved map keeps its placements and a look-only edit leaves the map clean" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = Editor.init(tmp.dir);
    defer e.deinit();
    const name = map_bundle.fixtureName("meadow");
    _ = try e.place(jitter.roll(.tree, e.prng.random(), 2, 2));
    try e.saveAs(map_names.boundedName(name), e.map.floor_w, e.map.floor_d);
    try testing.expectEqual(@as(usize, 1), e.map.placements.items.len);
    try testing.expectEqualStrings(name, e.map.name.constSlice());
    try testing.expectEqualStrings(name, e.name.constSlice());
    var after = wardrobe.Looks{};
    after.leaves.red = 17;
    e.changeLooks(.{}, after);
    try e.bankLooks();
    _ = try e.undo();
    _ = try e.redo();
    try testing.expect(!e.dirty());
}

test "an edit pulls every bounded field back to its load limits" {
    var e = Editor.init(null);
    defer e.deinit();
    const ramp = try e.place(.{ .kind = .ramp, .x = 0, .z = 0, .shape = jitter.defaultShape(.ramp) });
    const tree = try e.place(.{ .kind = .tree, .x = 6, .z = 0 });
    for ([_]u32{ ramp, tree }) |id| e.select(id, true);
    const Push = struct {
        fn far(_: void, p: *Placement) void {
            p.lean += 1000;
            p.lift += 1000;
            p.shape.w += 1000;
        }
    };
    e.editSelection({}, Push.far);
    try testing.expectEqual(map_placement.limits(.tree, .lean).?[1], e.map.get(tree).?.lean);
    try testing.expectEqual(map_placement.limits(.tree, .lift).?[1], e.map.get(tree).?.lift);
    try testing.expectEqual(map_placement.limits(.ramp, .w).?[1], e.map.get(ramp).?.shape.w);
}

test "duplicating at a cap is refused" {
    var e = Editor.init(null);
    defer e.deinit();
    for (0..arena.max_braziers) |i| _ = try e.place(.{ .kind = .brazier, .x = @as(f32, @floatFromInt(i)) * 2, .z = 0 });
    e.select(e.map.placements.items[0].id, false);
    try e.duplicateSelection();
    try testing.expectEqual(@as(usize, arena.max_braziers), e.map.count(.brazier));
}

test "undoing a Color slider gesture restores the looks exactly, on the same stack as map edits" {
    var e = Editor.init(null);
    defer e.deinit();
    const before = wardrobe.Looks{};
    var after = before;
    after.leaves.red = 17;
    after.leaves.hue = 201;
    _ = try e.place(.{ .kind = .tree, .x = 1, .z = 1 });
    e.changeLooks(before, after);
    try e.bankLooks();
    e.changeLooks(after, after);
    try e.bankLooks();
    try testing.expectEqual(@as(usize, 2), e.history.entries.items.len);
    const undone = (try e.undo()).?;
    try testing.expectEqual(before, undone.after);
    try testing.expectEqual(@as(usize, 1), e.map.placements.items.len);
    const redone = (try e.redo()).?;
    try testing.expectEqual(after, redone.after);
    _ = try e.undo();
    try testing.expect(try e.undo() == null);
    try testing.expectEqual(@as(usize, 0), e.map.placements.items.len);
}

test "the orbit camera keeps its pitch inside the clamp and zooms by one step a notch" {
    var o = Orbit{};
    o.look(0, -10000);
    try testing.expectEqual(Orbit.max_pitch, o.pitch);
    o.look(0, 10000);
    try testing.expectEqual(Orbit.min_pitch, o.pitch);
    const d = o.dist;
    o.zoom(1, .of(32, 32));
    try testing.expectApproxEqAbs(d * (1 - Orbit.zoom_step), o.dist, 0.0001);
    try testing.expect(o.eye().y > o.target.y);
    o.look(0, -10000);
    const c = o.camera();
    try testing.expect(o.dist * @sin(-o.pitch) > @cos(o.pitch) * c.fovy / 2);
}

test "camera pan travels the same distance over one second at different frame rates" {
    for ([_]usize{ 30, 60, 120 }) |fps| {
        var orbit = Orbit{ .yaw = 0, .dist = 10 };
        const dt = 1 / @as(f32, @floatFromInt(fps));
        for (0..fps) |_| orbit.pan(1, 1, dt);
        try testing.expectApproxEqAbs(-orbit.dist * Orbit.pan_speed, orbit.target.x, 0.0001);
        try testing.expectApproxEqAbs(orbit.dist * Orbit.pan_speed, orbit.target.z, 0.0001);
    }
}

test "a ground brush paints the visible part of an edge cell and skips cells beyond the floor" {
    var e = Editor.init(null);
    defer e.deinit();
    e.setFloor(8.25, 8);
    try e.beginStroke();
    e.paint(4.2, 0, false);
    try e.endStroke();
    try testing.expect(!e.dirty());
    try e.beginStroke();
    e.paint(4.1, 3.9, false);
    try e.endStroke();
    const levels = &e.map.terrain.levels;
    try testing.expectEqual(e.brush.level, levels.at(terrain.cellAt(4.1, 3.9).?));
    try testing.expectEqual(@as(i8, 0), levels.at(terrain.cellAt(4.6, 3.9).?));
    try testing.expectEqual(@as(i8, 0), levels.at(terrain.cellAt(4.1, 4.1).?));
}

test "the relief brush keeps heights and paint, saves with the map and undoes in one stroke" {
    var e = Editor.init(null);
    defer e.deinit();
    const cell = terrain.cellAt(0.25, 0.25).?;
    e.map.terrain.levels.put(cell, 1);
    const serial = e.groundNow().serial;
    e.setCell(.cover, cell, @intFromEnum(terrain.Cover.sand));
    e.arm(.{ .relief = .smooth });
    e.brush.radius = 2;
    const before = e.groundNow().reliefAt(0.4, 0.3);
    try testing.expect(before != 0);
    try e.beginStroke();
    e.paint(0.25, 0.25, false);
    try e.endStroke();
    try testing.expectEqual(terrain.Relief.smooth, e.map.terrain.relief.at(cell));
    try testing.expectEqual(0, e.groundNow().reliefAt(0.4, 0.3));
    try testing.expect(e.ground.serial != serial);
    try testing.expectEqual(serial, e.ground.shape_serial);
    try testing.expectEqual(1, e.ground.cover_version);
    const full = try terrain.Ground.create();
    defer full.destroy();
    full.buildEditorSurface(&e.map);
    try testing.expectEqualDeep(full.relief_heights, e.ground.relief_heights);
    try testing.expectEqual(1, e.map.terrain.levels.at(cell));
    try testing.expectEqual(terrain.Cover.sand, e.map.terrain.cover.at(cell));

    var text = std.ArrayList(u8).init(testing.allocator);
    defer text.deinit();
    try map_format.write(&e.map, text.writer());
    var loaded = try map_format.parse(text.items);
    defer loaded.deinit();
    try testing.expect(e.map.terrain.relief.eql(&loaded.terrain.relief));

    _ = try e.undo();
    try testing.expectEqual(before, e.groundNow().reliefAt(0.4, 0.3));
    _ = try e.redo();
    try e.beginStroke();
    e.paint(0.25, 0.25, true);
    try e.endStroke();
    try testing.expectEqual(terrain.Relief.natural, e.map.terrain.relief.at(cell));
    try e.beginStroke();
    e.paint(0.25, 0.25, false);
    _ = e.groundNow();
    e.cancelStroke();
    try testing.expectEqual(before, e.groundNow().reliefAt(0.4, 0.3));
    const prior = e.ground.shape_serial;
    e.setCell(.relief, cell, @intFromEnum(terrain.Relief.smooth));
    e.setCell(.levels, cell, 2);
    try testing.expect(e.groundNow().shape_serial != prior);
    try testing.expect(e.relief_edits.isEmpty());
    full.buildEditorSurface(&e.map);
    try testing.expectEqualDeep(full.relief_heights, e.ground.relief_heights);
}

test "a brush remembers only edited rows and retains their first values" {
    var e = Editor.init(null);
    defer e.deinit();
    e.arm(.{ .cover = .dirt });
    e.brush.radius = 0.25;
    const cell = terrain.cellAt(0.25, 0.25).?;
    e.map.terrain.cover.put(cell, .loam);
    try e.beginStroke();
    e.paint(0.25, 0.25, false);
    e.paint(0.25, 0.25, true);
    e.paint(0.25, 0.25, false);
    const rows = &e.stroke.?.rows;
    try testing.expectEqual(@as(usize, 1), rows.get(.cover).count());
    try testing.expectEqual(@as(usize, 1), rows.get(.border).count());
    try testing.expectEqual(@as(usize, 0), rows.get(.levels).count() + rows.get(.water).count());
    try e.endStroke();
    _ = try e.undo();
    try testing.expectEqual(terrain.Cover.loam, e.map.terrain.cover.at(cell));
    try testing.expectEqual(terrain.Border.inherit, e.map.terrain.border.at(cell));
    _ = try e.redo();
    try testing.expectEqual(terrain.Cover.dirt, e.map.terrain.cover.at(cell));
    try testing.expectEqual(e.brush.border, e.map.terrain.border.at(cell));
    const buffer = e.stroke_buffer.?;
    try e.beginStroke();
    try testing.expect(e.stroke.?.before == buffer);
    try testing.expectEqual(@as(usize, 0), e.stroke.?.rows.get(.cover).count());
}

test "the ground menu's Paint ground changes levels while a cover is armed" {
    var e = Editor.init(null);
    defer e.deinit();
    e.armed = .{ .cover = .dirt };
    e.brush = .{ .level = 2, .radius = 0.25 };
    try e.perform(.paint, v(1.25, 0, 2.25));
    const c = terrain.cellAt(1.25, 2.25).?;
    try testing.expectEqual(@as(i8, 2), e.map.terrain.levels.at(c));
    try testing.expectEqual(terrain.Cover.base, e.map.terrain.cover.at(c));
}

test "a sculpt stroke rounds a terrace junction and undo restores the old ground" {
    var e = Editor.init(null);
    defer e.deinit();
    e.brush.radius = 0.25;
    for ([_]struct { x: f32, z: f32, level: i8 }{
        .{ .x = 0.25, .z = -0.25, .level = 2 },
        .{ .x = 0.25, .z = 0.25, .level = 3 },
    }) |stroke| {
        e.brush.level = stroke.level;
        try e.perform(.paint, v(stroke.x, 0, stroke.z));
    }
    const tip = terrain.cellAt(0.25, 0.25).?;
    try std.testing.expectEqual(@as(i8, 3), e.map.terrain.levels.at(tip));
    try std.testing.expectEqual(2 * terrain.step, e.groundNow().rise(0.01, 0.01));
    try std.testing.expectEqual(3 * terrain.step, e.groundNow().rise(0.25, 0.25));
    _ = try e.undo();
    try std.testing.expectEqual(@as(f32, 0), e.groundNow().rise(0.01, 0.01));
    _ = try e.redo();
    try std.testing.expectEqual(2 * terrain.step, e.groundNow().rise(0.01, 0.01));
}

test "a map edit drains leaked and buried water together and undo restores both" {
    var e = Editor.init(null);
    defer e.deinit();
    const buried = terrain.cellAt(0.25, 0.25).?;
    const leaked = terrain.cellAt(2.25, 0.25).?;
    const pond = terrain.cellAt(4.25, 0.25).?;
    e.map.terrain.water.put(buried, 0);
    e.map.terrain.water.put(leaked, 1);
    e.map.terrain.levels.put(pond, -1);
    e.map.terrain.water.put(pond, 0);
    try testing.expect(e.groundNow().stranded_water);
    _ = try e.place(.{ .kind = .grass, .x = 0, .z = 0 });
    try testing.expect(!e.groundNow().stranded_water);
    try testing.expectEqual(terrain.dry, e.map.terrain.water.at(buried));
    try testing.expectEqual(terrain.dry, e.map.terrain.water.at(leaked));
    try testing.expectEqual(@as(i8, 0), e.map.terrain.water.at(pond));
    _ = try e.undo();
    try testing.expect(e.groundNow().stranded_water);
    try testing.expectEqual(@as(i8, 0), e.map.terrain.water.at(buried));
    try testing.expectEqual(@as(i8, 1), e.map.terrain.water.at(leaked));
}

test "skybox, title and script edits leave authored water alone" {
    var e = Editor.init(null);
    defer e.deinit();
    const leaked = terrain.cellAt(2.25, 0.25).?;
    e.map.terrain.water.put(leaked, 1);
    try testing.expect(e.groundNow().stranded_water);

    try e.beginGesture();
    e.setSkybox(.{ .red = 145 });
    try e.endGesture();
    try testing.expect(e.dirty());
    try testing.expectEqual(@as(i8, 1), e.map.terrain.water.at(leaked));
    try e.setMapTitle("New title");
    var script = scripting.Script{};
    defer script.deinit();
    _ = try script.addFlag();
    try e.replaceScript(&script);
    try testing.expectEqual(@as(i8, 1), e.map.terrain.water.at(leaked));

    _ = try e.undo();
    _ = try e.undo();
    try testing.expectEqual(@as(i8, 1), e.map.terrain.water.at(leaked));
    try testing.expectEqual(@as(usize, 0), e.map.script.flags.items.len);
    try testing.expectEqual(@as(usize, 0), e.map.name.len);
    _ = try e.undo();
    try testing.expect(!e.dirty());
    try testing.expectEqual(@as(i8, 1), e.map.terrain.water.at(leaked));
    _ = try e.redo();
    try testing.expect(e.dirty());
    try testing.expectEqual(@as(f32, 145), e.map.skybox.red);
    try testing.expectEqual(@as(i8, 1), e.map.terrain.water.at(leaked));
}

test "wall crystals face out from terrain and masonry and survive undo and redo" {
    var e = Editor.init(null);
    defer e.deinit();
    terrain.paint(&e.map, -3, 3, -3, 0, 1);
    e.arm(.{ .kind = .wall_crystals });
    e.rollGhost(0.25, 0.35);
    const cliff = e.ghost.?;
    try testing.expectApproxEqAbs(0.02, cliff.z, 0.001);
    try testing.expectEqual(1, arena.masonry.Turn.of(cliff.yaw).forward().y);
    const id = (try e.placeGhost()).?;
    _ = try e.undo();
    try testing.expect(e.map.at(id) == null);
    _ = try e.redo();
    try testing.expectEqual(cliff.yaw, e.map.at(id).?.yaw);
    _ = try e.place(.{ .kind = .wall, .x = 2, .z = 3, .yaw = 90, .shape = .{ .w = 1.6, .d = 0.4, .top = 2 } });
    e.arm(.{ .kind = .wall_crystals });
    e.rollGhost(2.51, 3);
    try testing.expectEqual(jitter.Refusal.ok, e.ghost_state);
    const mounted = e.ghost.?;
    try testing.expectApproxEqAbs(2.4, mounted.x, 0.001);
    try testing.expectEqual(1, arena.masonry.Turn.of(mounted.yaw).forward().x);
}

test "a wall torch snaps outward on a rotated wall and both torch lights survive a map round trip" {
    var e = Editor.init(null);
    defer e.deinit();
    const wall = Placement{ .kind = .wall, .x = 2, .z = 3, .yaw = 90, .shape = .{ .w = 1.6, .d = 0.4, .top = 2 } };
    _ = try e.place(wall);
    const box = arena.siteOf(wall).bounds();
    const at = box.world(0.5, box.d + 0.15);
    e.arm(.{ .kind = .wall_torch });
    e.rollGhost(at.x, at.y);
    const mount = e.ghost.?;
    const next = arena.brazierOf(mount);
    try testing.expectEqual(jitter.Refusal.ok, e.ghost_state);
    try testing.expectApproxEqAbs(box.d, box.local(mount.x, mount.z).y, 0.0001);
    try testing.expect(box.local(next.pos.x, next.pos.z).y > box.d + 0.25);
    _ = try e.place(mount);
    _ = try e.place(.{ .kind = .standing_torch, .x = -2, .z = -2 });
    const saved = try map_format.encode(&e.map);
    defer gpa.free(saved);
    var loaded = try map_format.parse(saved);
    defer loaded.deinit();
    const area = try arena.testArena();
    defer area.destroy();
    try area.load(&loaded);
    try testing.expectEqual(@as(usize, 2), area.braziers().len);
    try testing.expectEqual(arena.FireKind.wall_torch, area.braziers()[0].kind);
    try testing.expectEqual(arena.FireKind.standing_torch, area.braziers()[1].kind);
}

test "a cave ghost gets the same cliff corner as the placed mouth" {
    const cave = @import("cave.zig");
    var e = Editor.init(null);
    defer e.deinit();
    terrain.paint(&e.map, -2, 1, 0, 2, 1);
    terrain.paint(&e.map, 1, 2, 0, 2, -1);
    e.arm(.{ .kind = .cave });
    e.rollGhost(0.125, -0.25);
    const ghost = e.ghost.?;
    const before = e.builtGround().rise(0.965, 0.035);
    try testing.expect(cave.site(ghost, e.builtGround()) == null);
    try testing.expectEqual(jitter.Refusal.ok, e.ghost_state);
    var preview = e.prospectiveCliff(ghost).?;
    try testing.expectEqual(before, e.builtGround().rise(0.965, 0.035));
    const id = (try e.placeGhost()).?;
    const placed = cave.site(e.map.at(id).?, e.groundNow()).?;
    preview.id = id;
    try testing.expectEqual(preview, placed);
}

test "a wall torch plate rests against a leaned wall" {
    var e = Editor.init(null);
    defer e.deinit();
    const wall = Placement{ .kind = .wall, .x = 0, .z = 0, .lean = 30, .shape = .{ .w = 1.6, .d = 0.35, .top = 2.5 } };
    _ = try e.place(wall);
    const site = arena.siteOf(wall);
    const plate = site.pose(v(0, arena.Brazier.wall_plate_height, site.d));
    e.arm(.{ .kind = .wall_torch });
    e.rollGhost(plate.x, plate.z + 0.1);
    const torch = arena.brazierOf(e.ghost.?);
    const contact = torch.world(v(0, arena.Brazier.wall_plate_height, 0));
    const unposed = site.unpose(contact);
    try testing.expectApproxEqAbs(site.d, unposed.z, 0.0001);
    try testing.expectApproxEqAbs(arena.Brazier.wall_plate_height, unposed.y, 0.0001);
}

test "re-rolling or duplicating a mounted wall torch keeps it facing out from the wall" {
    var e = Editor.init(null);
    defer e.deinit();
    const wall = Placement{ .kind = .wall, .x = 2, .z = 3, .yaw = 90, .shape = .{ .w = 1.6, .d = 0.4, .top = 2 } };
    _ = try e.place(wall);
    const box = arena.siteOf(wall).bounds();
    const at = box.world(0.5, box.d + 0.15);
    e.arm(.{ .kind = .wall_torch });
    e.rollGhost(at.x, at.y);
    const mount = e.ghost.?;
    const torch = try e.place(mount);
    e.select(torch, false);
    try e.rerollSelection();
    try testing.expectEqual(mount.yaw, e.map.get(torch).?.yaw);
    try e.duplicateSelection();
    try testing.expectEqual(mount.yaw, e.map.get(e.selection.items[0]).?.yaw);
}

test "wall torch targets follow undo and replacement at the same index" {
    var e = Editor.init(null);
    defer e.deinit();
    _ = try e.place(.{ .kind = .wall, .x = 0, .z = 0, .shape = .{ .w = 1.6, .d = 0.4, .top = 2 } });
    e.arm(.{ .kind = .wall_torch });
    e.rollGhost(0, 0.6);
    try testing.expectApproxEqAbs(@as(f32, 0.4), e.ghost.?.z, 0.0001);
    _ = try e.undo();
    _ = try e.place(.{ .kind = .rock, .x = 0, .z = 0 });
    e.arm(.{ .kind = .wall_torch });
    e.rollGhost(0, 0.65);
    try testing.expectEqual(@as(f32, 0.65), e.ghost.?.z);
}

test "wall torch snapping stays on the floor and releases the wall's pose" {
    var e = Editor.init(null);
    defer e.deinit();
    e.map.floor_d = terrain_grid.max_floor;
    const edge = e.map.halfZ();
    _ = try e.place(.{ .kind = .wall, .x = 0, .z = edge - 0.1, .lift = 0.75, .shape = .{ .w = 1.6, .d = 0.4, .top = 2 } });
    e.arm(.{ .kind = .wall_torch });
    e.rollGhost(0, 0);
    const free_yaw = e.ghost.?.yaw;
    e.rollGhost(0, edge - 0.6);
    try testing.expectEqual(@as(f32, 0.75), e.ghost.?.lift);
    e.rollGhost(0, edge);
    try testing.expectEqual(edge, e.ghost.?.z);
    try testing.expectEqual(@as(f32, 0), e.ghost.?.lift);
    try testing.expectEqual(free_yaw, e.ghost.?.yaw);
    try testing.expect(map_placement.accepted(e.ghost.?));
}

test "restyling a dirt border without changing its cover supports undo and redo" {
    var e = Editor.init(null);
    defer e.deinit();
    e.armed = .{ .cover = .dirt };
    const c = terrain.cellAt(0.25, 0.25).?;
    for ([_]terrain.Border{ .straight, .frayed }) |border| {
        e.brush.border = border;
        try e.beginStroke();
        e.paint(0.25, 0.25, false);
        try e.endStroke();
    }
    _ = try e.undo();
    try testing.expectEqual(terrain.Border.straight, e.groundNow().cells.at(c).border);
    _ = try e.redo();
    try testing.expectEqual(terrain.Border.frayed, e.groundNow().cells.at(c).border);
    try testing.expectEqual(terrain.Cover.dirt, e.groundNow().cells.at(c).cover);
}

test "recoloring a cave keeps the ground while ladder wood updates the cached ladder" {
    var e = Editor.init(null);
    defer e.deinit();
    const cave = try e.place(.{ .kind = .cave, .x = 1, .z = 0 });
    const ladder = try e.place(.{ .kind = .ladder, .x = 5, .z = 0 });
    const serial = e.groundNow().serial;
    const before = e.cuts_serial;
    const looks = wardrobe.Looks{};
    e.select(cave, false);
    try std.testing.expect(try e.tailor(.cave_stone, looks.cave_stone, .{ .slider = .{ .which = .red, .value = 9 } }));
    try e.endGesture();
    try std.testing.expect(e.cuts_serial != before);
    try std.testing.expectEqual(serial, e.groundNow().serial);
    _ = try e.undo();
    try std.testing.expectEqual(serial, e.groundNow().serial);
    _ = try e.redo();
    try e.untailor(.cave_stone);
    try std.testing.expectEqual(serial, e.groundNow().serial);
    const cuts = e.cuts_serial;
    try e.beginGesture();
    e.editSelection({}, struct {
        fn turn(_: void, p: *Placement) void {
            p.yaw = 90;
        }
    }.turn);
    try e.endGesture();
    try std.testing.expectEqual(@as(f32, 90), e.map.at(cave).?.yaw);
    try std.testing.expectEqual(cuts, e.cuts_serial);
    try std.testing.expectEqual(serial, e.groundNow().serial);
    e.select(ladder, false);
    try std.testing.expect(try e.tailor(.ladder_wood, looks.ladder_wood, .{ .slider = .{ .which = .red, .value = 9 } }));
    try e.endGesture();
    try testing.expect(!e.groundStale());
    try testing.expectEqual(serial, e.groundNow().serial);
    const revision = e.groundNow().ladder_version;
    const painted = e.map.at(ladder).?.tailoring.of(.ladder_wood);
    try testing.expectEqualDeep(painted, e.groundNow().ladders.constSlice()[0].look);
    _ = try e.undo();
    try testing.expect(!e.groundStale());
    try testing.expectEqualDeep(wardrobe.Tailor{}, e.groundNow().ladders.constSlice()[0].look);
    try testing.expect(e.groundNow().ladder_version != revision);
    _ = try e.redo();
    try testing.expectEqual(serial, e.groundNow().serial);
    try testing.expectEqualDeep(painted, e.groundNow().ladders.constSlice()[0].look);
}

test "an own look reaches the selected objects of the lead's model as one undo step" {
    var e = Editor.init(null);
    defer e.deinit();
    const a = try e.place(.{ .kind = .tree, .x = 0, .z = 0 });
    const b = try e.place(.{ .kind = .tree, .x = 6, .z = 0 });
    const snag = try e.place(.{ .kind = .snag, .x = -6, .z = 0 });
    e.select(a, false);
    e.select(b, true);
    e.select(snag, true);
    const before = (wardrobe.Looks{}).leaves;
    for ([_]u8{ 9, 11 }) |red| {
        try std.testing.expect(try e.tailor(.leaves, before, .{ .slider = .{ .which = .red, .value = red } }));
    }
    try e.endGesture();
    for ([_]u32{ a, b }) |id| {
        const own = e.map.at(id).?.tailoring.of(.leaves);
        try std.testing.expectEqual(@as(usize, 1), own.set.count());
        try std.testing.expectEqual(@as(u8, 11), own.over(before).red);
    }
    try std.testing.expect(e.map.at(snag).?.tailoring.empty());
    _ = try e.undo();
    for ([_]u32{ a, b }) |id| try std.testing.expect(e.map.at(id).?.tailoring.empty());
    _ = try e.redo();
    try std.testing.expect(!e.map.at(b).?.tailoring.empty());
    try e.untailor(.leaves);
    for ([_]u32{ a, b }) |id| try std.testing.expect(e.map.at(id).?.tailoring.empty());
}

test "a favorite whose own look the shader has no room for is refused" {
    var e = Editor.init(null);
    defer e.deinit();
    try fillLooks(&e);
    var own = Placement{ .kind = .grass, .x = 0, .z = 0 };
    own.tailoring.at(.blades).set.insert(.blue);
    own.tailoring.at(.blades).values.blue = 9;
    try e.favorites.add("Own", own);
    e.arm(.{ .favorite = 0 });
    e.rollGhost(5, 5);
    const placed = e.map.placements.items.len;
    try std.testing.expectEqual(@as(?u32, null), try e.placeGhost());
    try std.testing.expectEqual(jitter.Refusal.looks, e.ghost_state);
    try std.testing.expectEqual(placed, e.map.placements.items.len);
    _ = e.map.placements.pop();
    try std.testing.expect(try e.placeGhost() != null);
}

fn fillLooks(e: *Editor) !void {
    for (0..wardrobe.max_cuts) |i| {
        var p = Placement{ .kind = .grass, .x = 0, .z = 0 };
        const own = p.tailoring.at(.blades);
        own.set = .initMany(&.{ .red, .green });
        own.values.red = @intCast(i % 256);
        own.values.green = @intCast(i / 256);
        _ = try e.map.add(p);
    }
}

test "a selection sharing cuts rechecks capacity on the next gesture" {
    var e = Editor.init(null);
    defer e.deinit();
    try fillLooks(&e);
    const last = e.map.placements.pop().?;
    const next = e.map.placements.pop().?;
    const shared = e.map.placements.items[0];
    const a = try e.map.add(shared);
    const b = try e.map.add(shared);
    e.select(a, false);
    e.select(b, true);
    const base = (wardrobe.Looks{}).blades;
    for ([_]u8{ 1, 2 }) |red| {
        try testing.expect(try e.tailor(.blades, base, .{ .slider = .{ .which = .red, .value = red } }));
        try testing.expect(e.gesture.?.look_room != null);
    }
    try e.endGesture();
    _ = try e.map.add(next);
    _ = try e.map.add(last);
    try testing.expect(try e.tailor(.blades, base, .{ .slider = .{ .which = .red, .value = 3 } }));
    try testing.expect(e.gesture.?.look_room == null);
    try testing.expect(!try e.tailor(.blades, base, .{ .slider = .{ .which = .red, .value = 255 } }));
    try testing.expect(e.gesture == null);
    for ([_]u32{ a, b }) |id| try testing.expectEqual(2, e.map.at(id).?.tailoring.of(.blades).over(base).red);
}

test "an own look the shader has no room for is refused and leaves the map as it was" {
    var e = Editor.init(null);
    defer e.deinit();
    try fillLooks(&e);
    const plain = try e.map.add(.{ .kind = .grass, .x = 1, .z = 0 });
    e.select(plain, false);
    const before = (wardrobe.Looks{}).blades;
    try std.testing.expect(!try e.tailor(.blades, before, .{ .slider = .{ .which = .blue, .value = before.blue +% 1 } }));
    try std.testing.expect(e.map.at(plain).?.tailoring.empty() and e.gesture == null);
    try std.testing.expect(std.mem.startsWith(u8, e.message.constSlice(), "Refused"));
}

test "resizing the floor refreshes the cliff footprints used by the ghost" {
    var e = Editor.init(null);
    defer e.deinit();
    e.map.floor_w = terrain_grid.min_floor + 1;
    const edge = terrain_grid.min_floor / 2;
    const cliff = edge - terrain.cell;
    terrain.paint(&e.map, -edge, cliff, -edge, edge, 1);
    _ = try e.place(.{ .kind = .cliff_vines, .x = edge, .z = 0.25, .yaw = 270 });
    const next = Placement{ .kind = .cliff_vines, .x = edge - terrain.cell / 2, .z = 0.25, .yaw = 270 };
    try testing.expectEqual(jitter.Refusal.ok, e.checkGhost(next));
    e.arm(.{ .kind = .standing_torch });
    e.rollGhost(cliff, 0.25);
    try testing.expectEqual(jitter.Refusal.ok, e.ghost_state);

    e.setFloor(terrain_grid.min_floor, e.map.floor_d);
    e.rollGhost(cliff, 0.25);
    try testing.expectEqual(jitter.Refusal.overlap, e.ghost_state);
    try testing.expectEqual(jitter.Refusal.overlap, e.checkGhost(next));
}

test "editor messages fade in and out before expiring" {
    var e = Editor.init(null);
    defer e.deinit();
    try std.testing.expectEqual(@as(f32, 0), e.messageOpacity());
    e.say("Saved", .{});
    try std.testing.expectEqual(@as(f32, 0), e.messageOpacity());
    e.fadeMessage(message_fade / 2);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), e.messageOpacity(), 0.001);
    e.fadeMessage(message_fade);
    try std.testing.expectEqual(@as(f32, 1), e.messageOpacity());
    e.fadeMessage(message_seconds - 2 * message_fade);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), e.messageOpacity(), 0.001);
    e.fadeMessage(message_fade);
    try std.testing.expectEqual(@as(f32, 0), e.messageOpacity());
}

test "eraser respects the footprint and keeps height, deep water, structures and gameplay objects" {
    var e = Editor.init(null);
    defer e.deinit();
    const pond = terrain.cellAt(0.25, 0.25).?;
    e.map.terrain.levels.put(pond, -1);
    e.map.terrain.water.put(pond, terrain.WaterKind.murkwater.store(0));
    e.map.terrain.cover.put(pond, .dirt);
    for ([_]Kind{ .shipwreck, .arch, .ladder, .slime, .gate, .cave, .crystal, .chest, .location, .fish, .trunk_bridge, .standing_torch }) |kind| {
        try testing.expect(!Editor.erasable(&.{ .kind = kind, .x = 0, .z = 0 }));
    }
    for (std.enums.values(Kind)) |kind| {
        const group = wardrobe.Model.of(kind).group();
        if (group == .units or group == .interactables or camp.pieceOf(kind) != null) try testing.expect(!Editor.erasable(&.{ .kind = kind, .x = 0, .z = 0 }));
    }
    const brittle = try e.map.add(.{ .kind = .boulder, .x = 0.25, .z = 0.25, .brittle = 1 });
    const linked = try e.map.add(.{ .kind = .boulder, .x = 0.25, .z = 0.25, .location_name = map_names.boundedName("drop") });
    const rock = try e.map.add(.{ .kind = .rock, .x = 1, .z = 1 });
    e.arm(.eraser);
    e.brush = .{ .shape = .diamond, .radius = 1 };
    try e.beginStroke();
    e.paint(0.25, 0.25, false);
    try testing.expect(e.map.at(rock) != null);
    e.brush.shape = .square;
    e.paint(0.25, 0.25, false);
    try testing.expect(e.map.at(rock) == null);
    e.cancelStroke();
    try testing.expect(e.map.at(rock) != null and !e.canUndo());
    try testing.expectEqual(terrain.Cover.dirt, e.map.terrain.cover.at(pond));
    try e.beginStroke();
    e.paint(0.25, 0.25, false);
    try e.endStroke();
    try testing.expect(e.map.at(rock) == null);
    try testing.expect(e.map.at(brittle) != null and e.map.at(linked) != null);
    try testing.expectEqual(-1, e.map.terrain.levels.at(pond));
    try testing.expectEqual(terrain.WaterKind.murkwater.store(0), e.map.terrain.water.at(pond));
    try testing.expectEqual(terrain.Cover.base, e.map.terrain.cover.at(pond));
}

test "erasing the shallows that hold a pond drains it in the same undo step" {
    var e = Editor.init(null);
    defer e.deinit();
    const lower = terrain.cellAt(0.25, 0.25).?;
    const upper = terrain.cellAt(0.75, 0.25).?;
    const grid = &e.map.terrain;
    grid.levels.put(lower, -1);
    grid.levels.put(upper, -1);
    grid.water.put(lower, terrain.WaterKind.clear.storeShallow());
    grid.water.put(upper, terrain.WaterKind.clear.store(0));
    try testing.expect(e.groundNow().cells.at(upper).flooded());
    e.arm(.eraser);
    e.brush.radius = 0.25;
    try e.beginStroke();
    e.paint(0.25, 0.25, false);
    try e.endStroke();
    try testing.expectEqual(terrain.dry, grid.water.at(lower));
    try testing.expectEqual(terrain.dry, grid.water.at(upper));
    _ = try e.undo();
    try testing.expectEqual(terrain.WaterKind.clear.storeShallow(), grid.water.at(lower));
    try testing.expectEqual(terrain.WaterKind.clear.store(0), grid.water.at(upper));
    _ = try e.redo();
    try testing.expectEqual(terrain.dry, grid.water.at(lower));
    try testing.expectEqual(terrain.dry, grid.water.at(upper));
}

test "an eraser stroke drops what it erases from the selection" {
    var e = Editor.init(null);
    defer e.deinit();
    const rock = try e.map.add(.{ .kind = .rock, .x = 0.25, .z = 0.25 });
    const far = try e.map.add(.{ .kind = .rock, .x = 5, .z = 5 });
    e.arm(.eraser);
    e.select(rock, false);
    e.select(far, true);
    try e.beginStroke();
    e.paint(0.25, 0.25, false);
    try e.endStroke();
    try testing.expect(e.map.at(rock) == null);
    try testing.expectEqualSlices(u32, &.{far}, e.selection.items);
}

test "canceling an unrecorded stroke restores the map and its live surface" {
    var e = Editor.init(null);
    defer e.deinit();
    const cell = terrain.cellAt(0.25, 0.25).?;
    try e.beginStroke();
    e.setCell(.levels, cell, 1);
    e.setCell(.cover, cell, @intFromEnum(terrain.Cover.dirt));
    try testing.expectEqual(terrain.Cover.dirt, e.groundNow().cells.at(cell).cover);
    e.cancelStroke();
    try testing.expect(e.stroke == null and !e.dirty() and e.history.cursor == 0);
    try testing.expectEqual(0, e.map.terrain.levels.at(cell));
    try testing.expectEqual(terrain.Cover.base, e.groundNow().cells.at(cell).cover);
}

test "renaming a door retargets both local link forms and undoes together" {
    var e = Editor.init(null);
    defer e.deinit();
    e.setName("mine");
    const old = map_names.boundedName("OldDoor");
    const upper = map_names.boundedName("OLDDOOR");
    const target = try e.map.add(.{ .kind = .cave, .x = 1, .z = 0, .door_name = old });
    const local = try e.map.add(.{ .kind = .cave, .x = 2, .z = 0, .target_door = upper });
    const same_map = try e.map.add(.{ .kind = .cave, .x = 3, .z = 0, .destination = e.name, .target_door = old });
    const remote = try e.map.add(.{ .kind = .cave, .x = 4, .z = 0, .destination = map_names.boundedName("other"), .target_door = old });
    e.select(target, false);

    try e.editDoor(target, .{ .name = "new" });
    try testing.expectEqual(@as(usize, 1), e.history.cursor);
    try testing.expectEqual(target, e.map.namedDoor("new").?);
    try testing.expectEqualStrings("new", e.map.at(local).?.target_door.constSlice());
    try testing.expectEqualStrings("new", e.map.at(same_map).?.target_door.constSlice());
    try testing.expectEqual(old, e.map.at(remote).?.target_door);
    try testing.expectEqualSlices(u32, &.{target}, e.selection.items);

    _ = try e.undo();
    try testing.expectEqual(target, e.map.namedDoor("OldDoor").?);
    try testing.expectEqual(upper, e.map.at(local).?.target_door);
    try testing.expectEqual(old, e.map.at(same_map).?.target_door);
    _ = try e.redo();
    try testing.expectEqualStrings("new", e.map.at(local).?.target_door.constSlice());
    try testing.expectEqualStrings("new", e.map.at(same_map).?.target_door.constSlice());

    try e.editDoor(target, .{ .name = "" });
    for ([_]u32{ local, same_map }) |id| {
        try testing.expectEqual(@as(usize, 0), e.map.at(id).?.target_door.len);
        try testing.expectEqual(@as(usize, 0), e.map.at(id).?.destination.len);
    }
    _ = try e.undo();
    try e.deleteSelection();
    try testing.expect(e.map.at(target) == null);
    for ([_]u32{ local, same_map }) |id| {
        try testing.expectEqual(@as(usize, 0), e.map.at(id).?.target_door.len);
        try testing.expectEqual(@as(usize, 0), e.map.at(id).?.destination.len);
    }
    try testing.expectEqual(old, e.map.at(remote).?.target_door);
    _ = try e.undo();
    try testing.expectEqual(target, e.map.namedDoor("new").?);
    try testing.expectEqualStrings("new", e.map.at(same_map).?.target_door.constSlice());
    try testing.expectEqualStrings("mine", e.map.at(same_map).?.destination.constSlice());
}

test "Save As rebases qualified local doors through undo and redo" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = Editor.init(tmp.dir);
    defer e.deinit();
    const name = map_bundle.fixtureName("rebase_doors");
    e.setName("old");
    const target = map_names.boundedName("ending");
    _ = try e.place(.{ .kind = .cave, .x = 1, .z = 0, .door_name = target });
    const linked = try e.place(.{ .kind = .cave, .x = 2, .z = 0, .destination = e.name, .target_door = target });
    const remote = try e.place(.{ .kind = .cave, .x = 3, .z = 0, .destination = map_names.boundedName("other") });
    e.select(linked, false);
    try e.editDoor(linked, .{ .link = .{ .map = "old", .door = "" } });
    try e.copySelection();
    try e.saveAs(map_names.boundedName(name), e.map.floor_w, e.map.floor_d);
    var written = try e.store.load(name);
    defer written.deinit();
    try testing.expectEqualStrings(name, written.placements.items[1].destination.constSlice());
    try testing.expectEqualStrings(name, e.map.at(linked).?.destination.constSlice());
    try testing.expectEqualStrings(name, e.clipboard.items[0].destination.constSlice());
    try testing.expectEqualStrings("other", e.map.at(remote).?.destination.constSlice());
    try testing.expectEqual(@as(usize, 0), e.map.at(linked).?.target_door.len);
    _ = try e.undo();
    try testing.expectEqualStrings(name, e.map.at(linked).?.destination.constSlice());
    try testing.expectEqual(target, e.map.at(linked).?.target_door);
    _ = try e.redo();
    try testing.expectEqualStrings(name, e.map.at(linked).?.destination.constSlice());
    try testing.expectEqual(@as(usize, 0), e.map.at(linked).?.target_door.len);
}

test "Save As preserves a copied door's destination in another map" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = Editor.init(tmp.dir);
    defer e.deinit();
    e.setName("source");
    const linked = try e.place(.{ .kind = .cave, .x = 2, .z = 0, .destination = map_names.boundedName("target") });
    e.select(linked, false);
    try e.copySelection();
    e.reset(.{}, "target");
    try e.saveAs(map_names.boundedName(map_bundle.fixtureName("target_copy")), e.map.floor_w, e.map.floor_d);
    try testing.expectEqualStrings("target", e.clipboard.items[0].destination.constSlice());
}

test "a wall torch matches a wall on a ramp and skips an unreachable mount across a step" {
    var e = Editor.init(null);
    defer e.deinit();
    const wall = Placement{ .kind = .wall, .x = 1.25, .z = 2.25, .lift = -0.9, .shape = .{ .w = 1.6, .d = 0.5, .top = 2 } };
    e.map.terrain.levels.put(terrain.cellAt(wall.x, wall.z).?, 1);
    _ = try e.place(wall);
    e.arm(.{ .kind = .wall_torch });
    e.rollGhost(1.25, 2.85);
    try testing.expectEqual(@as(f32, 2.85), e.ghost.?.z);
    try testing.expectEqual(@as(f32, 0), e.ghost.?.lift);
    try testing.expectEqual(terrain.step, e.riseAt(wall.x, wall.z));
    const under_wall = terrain.cellAt(wall.x, wall.z).?;
    e.setCell(.levels, under_wall, 0);
    e.rollGhost(1.25, 2.85);
    try testing.expectEqual(@as(f32, 2.75), e.ghost.?.z);
    try testing.expectEqual(wall.lift, e.ghost.?.lift);
    e.setCell(.levels, under_wall, 1);
    e.map.terrain.levels.put(terrain.cellAt(wall.x, 4).?, 1);
    _ = try e.place(.{ .kind = .ramp, .x = wall.x, .z = wall.z, .yaw = 90, .shape = .{ .w = 1.5, .d = 1 } });
    e.rollGhost(wall.x, 1.65);
    const torch = e.ghost.?;
    try testing.expectEqual(@as(f32, 1.75), torch.z);
    try testing.expect(e.riseAt(wall.x, wall.z) > e.riseAt(torch.x, torch.z));
    try testing.expectApproxEqAbs(e.seated(wall).lift, e.seated(torch).lift, 0.0001);
    try testing.expect(map_placement.accepted(torch));
}

test "cover updates accumulate dirty rows until upload and survive a pending ground rebuild" {
    var e = Editor.init(null);
    defer e.deinit();
    const serial = e.groundNow().serial;
    const first = terrain.cellAt(0, 0).?;
    const last = terrain.cellAt(0, 3).?;
    e.setCell(.cover, last, @intFromEnum(terrain.Cover.loam));
    const version = e.ground.cover_version;
    e.setCell(.cover, first, @intFromEnum(terrain.Cover.dirt));
    const both = e.ground.coverRowsSince(0).?;
    try testing.expectEqual(first / terrain.side, both.first);
    try testing.expectEqual(last / terrain.side + 1, both.end);
    const recent = e.ground.coverRowsSince(version).?;
    try testing.expectEqual(first / terrain.side, recent.first);
    try testing.expectEqual(first / terrain.side + 1, recent.end);
    try testing.expect(e.ground.coverRowsSince(e.ground.cover_version) == null);
    try testing.expectEqual(serial, e.groundNow().serial);
    e.setCell(.levels, first, 1);
    e.setCell(.cover, last, @intFromEnum(terrain.Cover.sand));
    const rebuilt = e.groundNow();
    try testing.expect(rebuilt.serial != serial and rebuilt.cover_version > version);
    try testing.expectEqual(terrain.levelRise(1), rebuilt.cells.at(first).y);
    try testing.expectEqual(terrain.Cover.dirt, rebuilt.cells.at(first).cover);
    try testing.expectEqual(terrain.Cover.sand, rebuilt.cells.at(last).cover);
}
