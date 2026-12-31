const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const area_map = @import("areas.zig");
const chunk_stream = @import("chunk_stream.zig");
const editor = @import("editor.zig");
const editor_box = @import("editor_box.zig");
const editor_roster = @import("editor_roster.zig");
const jitter = @import("jitter.zig");
const map_names = @import("map_names.zig");
const placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const fixture = @import("editor_tool_fixture.zig");
const World = @import("world.zig").World;

const Editor = editor.Editor;
const Placement = placement.Placement;
const V = rl.Vector3;
const terrain = arena.terrain;
const testing = std.testing;
const v = V.init;
const gpa = testing.allocator;

const chunk = chunk_stream.chunk_size;
const widest = terrain_grid.max_floor;

fn emptyFloor(side: f32) !Editor {
    var e = Editor.init(null);
    e.reset(.{ .floor_w = side, .floor_d = side }, "");
    return e;
}

const Trace = struct {
    out: std.ArrayListUnmanaged(u8) = .{},
    at: V,

    fn note(t: *Trace, comptime format: []const u8, args: anytype) !void {
        try t.out.writer(gpa).print(format ++ "\n", args);
    }

    fn state(t: *Trace, e: *Editor, step: []const u8) !void {
        const g = e.groundNow();
        try t.note("{s}: {d} placed, {d} selected, {d} cells, {s}", .{ step, e.map.placements.items.len, e.selection.items.len, e.selected_cells.items.len, e.message.constSlice() });
        for (e.map.placements.items) |p| {
            const seated = g.seat(p);
            try t.note("  {s} {d:.2} {d:.2} on {d:.3}, cave {}", .{ @tagName(p.kind), p.x - t.at.x, p.z - t.at.z, seated.lift, @import("cave.zig").site(p, g) != null });
        }
        const window = terrain.Window.around(t.at.x, t.at.z, 14, 14);
        var cells = window.cells();
        while (cells.next()) |c| {
            const k = g.cells.at(c);
            if (k.y == 0 and !k.wet and k.cover == .moss) continue;
            const x, const z = terrain.center(c);
            try t.note("  cell {d:.2} {d:.2}: {d:.3} {s} water {d:.3} cut {}", .{ x - t.at.x, z - t.at.z, k.y, @tagName(k.cover), if (k.wet) k.water else 0, g.corners.at(c) != 0 });
        }
        try t.note("  area {s}", .{if (e.map.areas.titleAt(.{ t.at.x, t.at.z })) |title| title.constSlice() else "none"});
    }
};

fn cliffAndPond(e: *Editor, at: V) !void {
    e.arm(.ground);
    e.brush.radius = 3;
    e.brush.level = 1;
    try e.beginStroke();
    e.paint(at.x + 0.25, at.z + 0.25, false);
    e.paint(at.x + 2.25, at.z - 1.75, false);
    try e.endStroke();
    e.brush.radius = 2;
    e.brush.level = -1;
    try e.beginStroke();
    e.paint(at.x - 7.75, at.z + 0.25, false);
    try e.endStroke();
    try e.pour(at.x - 7.75, at.z + 0.25, .clear);
    e.arm(.{ .cover = .sand });
    try e.beginStroke();
    e.paint(at.x + 0.25, at.z + 7.25, false);
    try e.endStroke();
    e.arm(.none);
}

fn workAt(at: V, side: f32) ![]u8 {
    var e = try emptyFloor(side);
    defer e.deinit();
    e.map.start = .{ .x = at.x + 11, .z = at.z + 11 };
    var t = Trace{ .at = at };
    errdefer t.out.deinit(gpa);
    try cliffAndPond(&e, at);
    try t.state(&e, "ground");
    _ = try e.place(.{ .kind = .crate, .x = at.x + 1, .z = at.z + 0.5 });
    _ = try e.place(.{ .kind = .cave, .x = at.x + 0.25, .z = at.z + 3.25, .yaw = 0 });
    _ = try e.place(.{ .kind = .floating_barrel, .x = at.x - 7.5, .z = at.z });
    const tree = try e.place(.{ .kind = .tree, .x = at.x - 3.5, .z = at.z - 3.5, .seed = 7 });
    _ = try e.place(.{ .kind = .ramp, .x = at.x - 0.25, .z = at.z + 6.25, .shape = jitter.defaultShape(.ramp) });
    try t.state(&e, "placed");
    try t.note("  beside {s} {s}", .{ @tagName(e.checkGhost(.{ .kind = .crate, .x = at.x + 1.2, .z = at.z + 0.5 })), @tagName(e.checkGhost(.{ .kind = .crate, .x = at.x + 4, .z = at.z + 0.5 })) });
    e.select(tree, false);
    try e.beginGesture();
    e.dragSelection(4.25, 0);
    e.dragSelection(7, 1.25);
    try e.finishPlacementGesture();
    try t.state(&e, "dragged");

    e.orbit = .{ .target = v(at.x, arena.floor_y, at.z), .dist = 60 };
    var in = fixture.frameAt(at.x, at.z, .init(0, 0));
    in.camera = e.orbit.camera();
    try editor_box.selectBox(&e, .{ .from = .init(260, 200), .to = .init(500, 400), .add = false }, in, .init(800, 600));
    try testing.expect(e.selection.items.len > 2 and e.selected_cells.items.len > 100);
    try t.state(&e, "boxed");
    for (e.selected_cells.items) |c| try t.note("  cell {d:.2} {d:.2}", .{ terrain.center(c)[0] - at.x, terrain.center(c)[1] - at.z });
    try e.copySelection();
    try e.pasteAt(v(at.x + 0.25, 0, at.z - 11.75));
    try t.state(&e, "pasted");
    const steps = e.history.cursor;
    for (0..3) |_| {
        _ = try e.undo();
        try t.state(&e, "undone");
    }
    for (0..3) |_| _ = try e.redo();
    try testing.expectEqual(steps, e.history.cursor);
    try t.state(&e, "redone");

    const border = try area_map.Path.fromSlice(&.{ .{ at.x - 6, at.z - 6 }, .{ at.x + 6, at.z - 6 }, .{ at.x + 1, at.z + 9 } });
    try e.editArea(.{ .add = .{ .path = border, .side = .inside } }, map_names.boundedName("Quarry"));
    try t.state(&e, "bordered");
    _ = try e.undo();
    try t.state(&e, "opened");
    try expectSameAsRebuilt(&e);
    return t.out.toOwnedSlice(gpa);
}

fn expectSameAsRebuilt(e: *Editor) !void {
    const g = e.groundNow();
    const whole = try terrain.Ground.create();
    defer whole.destroy();
    whole.buildEditorSurface(&e.map);
    var cells = g.floorWindow().cells();
    while (cells.next()) |c| {
        try testing.expectEqual(whole.cells.at(c), g.cells.at(c));
        try testing.expectEqual(whole.corners.at(c), g.corners.at(c));
    }
    try expectRosterRebuilt(e);
}

fn expectRosterRebuilt(e: *Editor) !void {
    _ = e.groundNow();
    try e.roster.sync(e);
    try e.roster.seat(e);
    var fresh = editor_roster.Roster{};
    defer fresh.deinit();
    try fresh.sync(e);
    try fresh.seat(e);
    try testing.expectEqual(fresh.rows.len, e.roster.rows.len);
    try testing.expectEqual(fresh.seats, e.roster.seats);
    try testing.expectEqual(fresh.census, e.roster.census);
    for (0..fresh.rows.len) |i| try testing.expectEqual(fresh.rows.get(i), e.roster.rows.get(i));
}

test "editing leaves the same result across chunk edges, at negative coordinates and in the far corners" {
    const inner = widest / 2 - 20;
    const expected = try workAt(v(0, 0, 0), widest);
    defer gpa.free(expected);
    try testing.expect(std.mem.count(u8, expected, "crate") > 4);
    const spots = [_]V{ v(16, 0, 16), v(chunk, 0, -chunk), v(-3 * chunk + 1, 0, -chunk - 4), v(inner, 0, inner), v(-inner, 0, -inner), v(inner, 0, -inner) };
    for (spots) |at| {
        const found = try workAt(at, widest);
        defer gpa.free(found);
        try testing.expectEqualStrings(expected, found);
    }
    const small = try workAt(v(0, 0, 0), 64);
    defer gpa.free(small);
    try testing.expectEqualStrings(expected, small);
}

test "a refused second resize leaves the last accepted footprint in the roster" {
    var e = Editor.init(null);
    defer e.deinit();
    _ = try e.place(.{ .kind = .wall, .x = 0, .z = 0, .shape = .{ .w = 1, .d = 1, .top = 2 } });
    const wall = try e.place(.{ .kind = .wall, .x = 0, .z = 0, .shape = .{ .w = 5, .d = 1, .top = 2 } });
    e.select(wall, false);
    try e.beginGesture();
    e.setField(.w, 6);
    e.setField(.w, 0.5);
    try e.endGesture();
    try testing.expectEqual(6, e.map.at(wall).?.shape.w);
    try expectRosterRebuilt(&e);
}

test "a paste across the edge of the largest floor is refused whole" {
    var e = try emptyFloor(widest);
    defer e.deinit();
    const a = try e.place(.{ .kind = .crate, .x = -2, .z = 0 });
    const b = try e.place(.{ .kind = .crate, .x = 2, .z = 0 });
    e.select(a, false);
    e.select(b, true);
    try e.copySelection();
    const steps = e.history.cursor;
    try e.pasteAt(v(-widest / 2 + 1, 0, 0));
    try testing.expectEqualStrings("Paste would cross the map edge", e.message.constSlice());
    try testing.expectEqual(steps, e.history.cursor);
    try testing.expectEqual(2, e.map.placements.items.len);
    try expectRosterRebuilt(&e);
}

test "a floor grows to the largest size and back, keeping every coordinate, and undo restores it" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var e = Editor.init(tmp.dir);
    defer e.deinit();
    e.newMap(@import("map_bundle.zig").fixtureName("grows"), 64, 48);
    const at = v(-20, 0, 12);
    try cliffAndPond(&e, at);
    const tree = try e.place(.{ .kind = .tree, .x = -30, .z = 20 });
    const kept = try e.map.clone();
    defer {
        var copy = kept;
        copy.deinit();
    }
    const Check = struct {
        fn same(target: *Editor, before: *const World) !void {
            var cells = terrain.Window.floor(before.halfX(), before.halfZ()).cells();
            while (cells.next()) |c| for (std.enums.values(terrain.Grid.Layer)) |layer| {
                try testing.expectEqual(before.terrain.get(layer, c), target.map.terrain.get(layer, c));
            };
            for (before.placements.items) |p| try testing.expectEqual(p, target.map.at(p.id).?);
            try testing.expectEqual(before.start, target.map.start);
            try expectSameAsRebuilt(target);
        }

        fn resize(target: *Editor, w: f32, d: f32) !void {
            try target.beginGesture();
            target.setFloor(w, d);
            try target.endGesture();
        }
    };
    for ([_][2]f32{ .{ widest, 48 }, .{ widest, widest }, .{ 512, widest }, .{ 64, 48 } }) |size| {
        const steps = e.history.cursor;
        try Check.resize(&e, size[0], size[1]);
        try testing.expectEqual(steps + 1, e.history.cursor);
        try testing.expectEqual(size, [2]f32{ e.map.floor_w, e.map.floor_d });
        try Check.same(&e, &kept);
    }
    for (0..3) |_| _ = try e.undo();
    try testing.expectEqual([2]f32{ widest, 48 }, [2]f32{ e.map.floor_w, e.map.floor_d });
    try Check.same(&e, &kept);
    _ = try e.redo();

    try Check.resize(&e, 4 * widest, widest);
    try testing.expectEqual(widest, e.map.floor_w);
    const far = try e.place(.{ .kind = .crate, .x = widest / 2 - 1, .z = 1 - widest / 2 });
    const steps = e.history.cursor;
    try Check.resize(&e, 512, 512);
    try testing.expectEqualStrings("Move the objects and hero start inside the smaller floor first", e.message.constSlice());
    try testing.expectEqual(widest, e.map.floor_w);
    try testing.expectEqual(steps, e.history.cursor);
    try e.save();
    var saved = try e.store.load(e.name.constSlice());
    defer saved.deinit();
    try testing.expectEqual(e.map.at(far).?, saved.at(far).?);
    try testing.expectEqual(e.map.at(tree).?, saved.at(tree).?);

    e.select(far, false);
    try e.deleteSelection();
    const border = try area_map.Path.fromSlice(&.{ .{ 300, 300 }, .{ 320, 300 }, .{ 310, 330 } });
    try e.editArea(.{ .add = .{ .path = border, .side = .inside } }, map_names.boundedName("Quarry"));
    try Check.resize(&e, 512, 512);
    try testing.expectEqualStrings("Area borders must fit inside the floor", e.message.constSlice());
    _ = try e.undo();
    try Check.resize(&e, 512, 512);
    try testing.expectEqual(512, e.map.floor_w);
    try Check.same(&e, &kept);
}

test "the rows stay equal to rebuilt ones through random edits, undo and direct changes" {
    var e = try emptyFloor(512);
    defer e.deinit();
    var prng = std.Random.DefaultPrng.init(41);
    const random = prng.random();
    const kinds = [_]placement.Kind{ .crate, .tree, .cattails, .dragonfly, .floating_barrel, .wall, .ramp, .pib, .location, .iron_gate, .campfire, .trunk_bridge, .twinned_centipede };
    var ids = std.ArrayListUnmanaged(u32){};
    defer ids.deinit(gpa);
    const Spot = struct {
        fn near(r: std.Random) [2]f32 {
            return .{ @round(4 * (r.float(f32) * 40 - 84)) / 4, @round(4 * (r.float(f32) * 40 - 20)) / 4 };
        }
    };
    for (0..160) |round| {
        const x, const z = Spot.near(random);
        switch (random.uintLessThan(u8, 9)) {
            0, 1, 2 => try ids.append(gpa, try e.place(jitter.roll(kinds[random.uintLessThan(usize, kinds.len)], random, x, z))),
            3 => {
                e.arm(.ground);
                e.brush.level = random.intRangeAtMost(i8, -2, 2);
                try e.beginStroke();
                e.paint(x, z, false);
                try e.endStroke();
            },
            4 => {
                e.deselect();
                for (ids.items) |id| if (e.map.at(id) != null and random.uintLessThan(u8, 4) == 0) e.select(id, true);
                try e.beginGesture();
                e.dragSelection(random.float(f32) * 6 - 3, random.float(f32) * 6 - 3);
                try e.endGesture();
            },
            5 => {
                e.deselect();
                for (ids.items) |id| if (e.map.at(id) != null and random.uintLessThan(u8, 6) == 0) e.select(id, true);
                try e.deleteSelection();
            },
            6 => _ = try e.undo(),
            7 => _ = try e.redo(),
            else => {
                e.arm(.eraser);
                e.brush.radius = 3;
                try e.beginStroke();
                e.paint(x, z, false);
                try e.endStroke();
            },
        }
        if (round % 3 == 0) try expectRosterRebuilt(&e);
    }
    try testing.expect(ids.items.len > 20 and e.map.placements.items.len > 4);
}
