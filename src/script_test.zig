const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const map_names = @import("map_names.zig");
const map_script = @import("map_script.zig");
const script = @import("script.zig");
const World = @import("world.zig").World;
const Arena = @import("arena.zig").Arena;
const Game = @import("game.zig").Game;
const V = @import("raylib").Vector3;
const Id = map_script.Id;
const LocationName = map_script.LocationName;
const Portrait = map_script.Portrait;
const Choices = map_script.Choices;
const Trigger = map_script.Trigger;
const label = map_script.label;
const controlsBoulders = script.controlsBoulders;
const Scene = script.Scene;
const Runtime = script.Runtime;

test "dialogue choices stop at the list limit before decoding extra records" {
    try std.testing.expectError(error.LengthMismatch, std.json.parseFromSlice(Choices, std.testing.allocator, "[{},{},{},{},false]", .{}));
}

test "script text rejects embedded nulls and invalid UTF-8 in byte arrays" {
    try std.testing.expectError(error.InvalidScript, map_format.parse(
        \\version: 9
        \\dialog_line: {"id":1,"choices":[{"text":"\u0000Accept"}]}
    ));
    try std.testing.expectError(error.InvalidScript, map_format.parse(
        \\version: 9
        \\dialog_line: {"id":1,"text":[255]}
    ));
}

test "a concave location uses the crossed edge inside its bounding box" {
    var map = try map_format.parse(
        \\version: 9
        \\at: location 0 0 w=8 d=8 locationName=gate path=-1,-1:-1,1:0,1:0,0:1,0:1,-1
        \\trigger: {"id":1,"event":"enter_location","location":"gate","edge":"east","actions":[{"kind":"set_flag","target":1}]}
        \\script_flag: {"id":1,"name":"Entered"}
    );
    defer map.deinit();
    var rt = Runtime{};
    rt.tick(&map, 2, 2, false, 0, null);
    try std.testing.expect(!rt.flags.isSet(0));
    rt.tick(&map, -2, 2, false, 0, null);
    try std.testing.expect(rt.flags.isSet(0));
}

fn directionalMap() !World {
    return map_format.parse(
        \\version: 7
        \\name: Boundary fixture
        \\floor: 16 16
        \\at: location 0 0 0 w=4 d=4 locationName=gate
        \\trigger: {"id":1,"event":"enter_location","location":"gate","edge":"north","settle_ms":500,"repeat":true,"actions":[{"kind":"set_flag","target":1}]}
        \\trigger: {"id":2,"event":"exit_location","location":"gate","edge":"north","settle_ms":500,"repeat":true,"actions":[{"kind":"set_flag","target":2}]}
        \\script_flag: {"id":1,"name":"Entered"}
        \\script_flag: {"id":2,"name":"Exited"}
    );
}

test "directional location triggers debounce both sides of a crossing" {
    var map = try directionalMap();
    defer map.deinit();
    var rt = Runtime{};

    rt.tick(&map, -4, -3, false, 0, null);
    rt.tick(&map, -1, 0, false, 0, null);
    rt.tick(&map, -1, 0, false, 0.5, null);
    rt.tick(&map, -4, -3, false, 0, null);
    rt.tick(&map, -4, -3, false, 0.5, null);
    try std.testing.expectEqual(@as(usize, 0), rt.flags.count());

    rt.tick(&map, 0, -3, false, 0, null);
    rt.tick(&map, 0, -1, false, 0, null);
    rt.tick(&map, 0, -1, false, 0.25, null);
    rt.tick(&map, 0, -3, false, 0, null);
    rt.tick(&map, 0, -3, false, 0.5, null);
    try std.testing.expectEqual(@as(usize, 0), rt.flags.count());

    rt.tick(&map, 0, -1, false, 0, null);
    rt.tick(&map, 0, -1, false, 0.25, null);
    try std.testing.expect(!rt.flags.isSet(0));
    rt.tick(&map, 0, -1, false, 0.25, null);
    try std.testing.expect(rt.flags.isSet(0) and !rt.flags.isSet(1));
    rt.tick(&map, 0, -3, false, 0, null);
    rt.tick(&map, 0, -3, false, 0.25, null);
    try std.testing.expect(!rt.flags.isSet(1));
    rt.tick(&map, 0, -3, false, 0.25, null);
    try std.testing.expect(rt.flags.isSet(1));
}

test "a checkpoint resumes only the matching crossing while the hero stays on the new side" {
    var map = try directionalMap();
    defer map.deinit();
    var rt = Runtime{};
    rt.tick(&map, 0, -3, false, 0, null);
    rt.tick(&map, 0, -1, false, 0, null);
    rt.tick(&map, 0, -1, false, 0.25, null);
    const saved = Runtime.Checkpoint.capture(&rt, &map.script, &.{});
    const rules = map.script.triggers.items;
    std.mem.swap(Trigger, &rules[0], &rules[1]);

    saved.restore(&rt, &map.script, &.{});
    rt.tick(&map, 0, -1, false, 0.125, null);
    try std.testing.expectEqual(@as(usize, 0), rt.flags.count());
    rt.tick(&map, 0, -1, false, 0.125, null);
    try std.testing.expect(rt.flags.isSet(0) and !rt.flags.isSet(1));

    saved.restore(&rt, &map.script, &.{});
    rt.tick(&map, 0, -3, false, 0.5, null);
    rt.tick(&map, 0, -3, false, 0.5, null);
    try std.testing.expectEqual(@as(usize, 0), rt.flags.count());
    rt.tick(&map, 0, -1, false, 0, null);
    rt.tick(&map, 0, -1, false, 0.5, null);
    try std.testing.expect(rt.flags.isSet(0) and !rt.flags.isSet(1));

    rules[1].edge = .south;
    saved.restore(&rt, &map.script, &.{});
    rt.tick(&map, 0, -1, false, 0.5, null);
    try std.testing.expectEqual(@as(usize, 0), rt.flags.count());
}

test "a pending crossing and a running action restore independently" {
    var map = try directionalMap();
    defer map.deinit();
    try map.script.triggers.items[0].actions.values.insert(0, .{ .kind = .wait, .seconds = 2 });
    var rt = Runtime{};
    rt.tick(&map, 0, -3, false, 0, null);
    rt.tick(&map, 0, -1, false, 0, null);
    rt.tick(&map, 0, -1, false, 0.5, null);
    rt.tick(&map, 0, -3, false, 0, null);
    rt.tick(&map, 0, -3, false, 0.25, null);
    var saved = Runtime.Checkpoint.capture(&rt, &map.script, &.{});
    saved.restore(&rt, &map.script, &.{});
    try std.testing.expect(!rt.runs[0].boundary.?.pending.?.matches);
    rt.tick(&map, 0, -3, false, 0.25, null);
    try std.testing.expect(!rt.runs[0].boundary.?.inside);
    try std.testing.expect(rt.flags.isSet(1) and !rt.flags.isSet(0));
    rt.tick(&map, 0, -3, false, 1.5, null);
    try std.testing.expect(rt.flags.isSet(0));

    const pending = &saved.crossings[0].?.boundary.pending.?;
    for ([_]f32{ 0, -1, 0.51, std.math.nan(f32) }) |bad| {
        pending.remaining = bad;
        saved.restore(&rt, &map.script, &.{});
        try std.testing.expect(rt.runs[0].boundary == null and rt.runs[0].action != null);
    }
    pending.remaining = 0.25;
    pending.matches = true;
    saved.restore(&rt, &map.script, &.{});
    try std.testing.expect(rt.runs[0].boundary == null);
}

test "a triangle shows its title and the surrounding area's trigger uses the shared side" {
    var map = try map_format.parse(
        \\version: 9
        \\area_title: Coast
        \\area_border: {"title":"Grove","path":[[-4,0],[0,4],[4,0]],"side":"inside"}
        \\trigger: {"id":1,"event":"enter_location","location":"Grove","edge":"north","actions":[{"kind":"set_flag","target":1}]}
        \\trigger: {"id":2,"event":"enter_location","location":"Coast","edge":"south","actions":[{"kind":"set_flag","target":2}]}
        \\script_flag: {"id":1,"name":"Found grove"}
        \\script_flag: {"id":2,"name":"Left grove"}
    );
    defer map.deinit();
    var rt = Runtime{};
    rt.tick(&map, 0, -1, false, 0, null);
    rt.tick(&map, 0, 1, false, 0, null);
    rt.tick(&map, 0, 1, false, Runtime.area_settle_seconds, null);
    try std.testing.expect(rt.flags.isSet(0) and !rt.flags.isSet(1));
    try std.testing.expectEqualStrings("Grove", rt.title.?.text.items());
    rt.advanceTitle(script.Title.fade_out_end);
    rt.tick(&map, 0, -1, false, 0, null);
    rt.tick(&map, 0, -1, false, Runtime.area_settle_seconds, null);
    try std.testing.expect(rt.flags.isSet(1));
    try std.testing.expectEqualStrings("Coast", rt.title.?.text.items());
}

test "polygon triggers and titles use the shared border and settle on the destination side" {
    var map = try map_format.parse(
        \\version: 8
        \\floor: 16 16
        \\area_title: Coast
        \\area_border: {"title":"Quarry","path":[[-8,0],[0,-3],[8,0]],"side":"second"}
        \\trigger: {"id":1,"event":"enter_location","location":"Quarry","edge":"south","settle_ms":500,"repeat":true,"actions":[{"kind":"set_flag","target":1}]}
        \\trigger: {"id":2,"event":"exit_location","location":"Quarry","edge":"south","repeat":true,"actions":[{"kind":"clear_flag","target":1}]}
        \\trigger: {"id":3,"event":"interact","location":"Quarry","actions":[{"kind":"set_flag","target":2}]}
        \\script_flag: {"id":1,"name":"In quarry"}
        \\script_flag: {"id":2,"name":"Interacted in quarry"}
    );
    defer map.deinit();
    var rt = Runtime{};

    rt.tick(&map, 1, -1, false, 0, null);
    rt.tick(&map, 1, -4, false, 0, null);
    rt.tick(&map, 1, -4, false, 0.25, null);
    rt.tick(&map, 1, -1, false, 0, null);
    try std.testing.expect(!rt.flags.isSet(0) and rt.title == null);

    rt.tick(&map, 1, -4, false, 0, null);
    rt.tick(&map, 1, -4, false, Runtime.area_settle_seconds, null);
    try std.testing.expect(rt.flags.isSet(0));
    try std.testing.expectEqualStrings("Quarry", rt.title.?.text.items());
    rt.tick(&map, 1, -1, false, 0, null);
    try std.testing.expect(!rt.flags.isSet(0));
    rt.advanceTitle(script.Title.fade_out_end);
    rt.tick(&map, 1, -1, false, Runtime.area_settle_seconds, null);
    try std.testing.expectEqualStrings("Coast", rt.title.?.text.items());
    try std.testing.expect(!rt.canInteract(&map, 1, -1));
    try std.testing.expect(rt.canInteract(&map, 1, -4));
    rt.tick(&map, 1, -4, true, 0, null);
    try std.testing.expect(rt.flags.isSet(1));
    try std.testing.expect(!rt.canInteract(&map, 1, -4));
}

test "an area title plays to its end while the hero wanders across the border" {
    var map = try map_format.parse(
        \\version: 8
        \\floor: 16 16
        \\area_title: Coast
        \\area_border: {"title":"Quarry","path":[[-8,0],[8,0]],"side":"second"}
    );
    defer map.deinit();
    const settle = Runtime.area_settle_seconds;
    const step = settle / 8;
    var rt = Runtime{};
    rt.tick(&map, 0, 1, false, 0, null);
    for (0..64) |i| {
        rt.tick(&map, 0, if (i % 8 < 4) -1 else 1, false, step, null);
        try std.testing.expect(rt.title == null);
    }

    for ([_]struct { last: f32, next: ?[]const u8 }{ .{ .last = 1, .next = "Coast" }, .{ .last = -1, .next = null } }) |case| {
        rt = .{};
        rt.tick(&map, 0, 1, false, 0, null);
        rt.tick(&map, 0, -1, false, 0, null);
        rt.tick(&map, 0, -1, false, settle, null);
        var age: f32 = 0;
        while (age + step < script.Title.fade_out_end) {
            rt.tick(&map, 0, if (age < settle) 1 else case.last, false, step, null);
            rt.advanceTitle(step);
            age += step;
            try std.testing.expectEqualStrings("Quarry", rt.title.?.text.items());
            try std.testing.expectEqual(age, rt.title.?.age);
        }
        rt.advanceTitle(step);
        try std.testing.expect(rt.title == null);
        rt.tick(&map, 0, case.last, false, step, null);
        if (case.next) |next| {
            try std.testing.expectEqualStrings(next, rt.title.?.text.items());
            try std.testing.expectEqual(@as(f32, 0), rt.title.?.age);
        } else try std.testing.expect(rt.title == null);
    }
}

test "script records survive a map round trip with UTF-8, paragraph breaks and links" {
    var source = try map_bundle.loadBundled(map_bundle.dialogue_fixture);
    defer source.deinit();
    const encoded = try map_format.encode(&source);
    defer std.heap.page_allocator.free(encoded);
    var result = try map_format.parse(encoded);
    defer result.deinit();
    const line = result.script.line(1).?;
    try std.testing.expectEqualStrings(source.script.line(1).?.text.items(), line.text.items());
    try std.testing.expectEqualStrings("I’m looking for the old road.", line.choices.items()[0].text.items());
    try std.testing.expectEqual(Portrait.golem, line.portrait);
    try std.testing.expectEqual(@as(Id, 2), line.choices.items()[0].next);
    try std.testing.expectEqualStrings("crossing", result.script.triggers.items[0].location.items());
    try std.testing.expectError(error.InvalidScript, map_format.parse("version: 5\ndialog_line: {\"id\":1,\"next\":2}\n"));
}

test "script IDs above the old limit survive save and reload without reusing deleted IDs" {
    var map = try map_format.parse("version: 5\ndialog_line: {\"id\":65535}\ndialog_line: {\"id\":1}\n");
    defer map.deinit();
    map.script.removeLine(1);
    const id = try map.script.addLine(0);
    try std.testing.expectEqual(@as(Id, 65536), id);
    map.script.removeLine(id);
    const encoded = try map_format.encode(&map);
    defer std.heap.page_allocator.free(encoded);
    var reopened = try map_format.parse(encoded);
    defer reopened.deinit();
    try std.testing.expectEqual(@as(Id, 65537), try reopened.script.addLine(0));
}

test "deleted script IDs remain reserved after a map round trip" {
    var map = try map_format.parse(
        \\version: 5
        \\dialog_line: {"id":4}
        \\trigger: {"id":7,"event":"map_start","actions":[{"kind":"set_flag","target":12}]}
        \\script_flag: {"id":12}
    );
    defer map.deinit();
    var runtime = Runtime{};
    runtime.startMap(&map, null);
    runtime.open(4);
    runtime.choose(&map.script, 0);
    const checkpoint = Runtime.Checkpoint.capture(&runtime, &map.script, &.{});
    try std.testing.expect(checkpoint.flags[0] == 12 and checkpoint.conversations[0] == 4 and checkpoint.triggers[0] == 7);

    const before = try map_format.encode(&map);
    defer std.heap.page_allocator.free(before);
    try std.testing.expect(std.mem.indexOf(u8, before, "script_ids:") == null);
    map.script.removeLine(4);
    map.script.removeFlag(12);
    _ = map.script.triggers.orderedRemove(0);
    const encoded = try map_format.encode(&map);
    defer std.heap.page_allocator.free(encoded);
    try std.testing.expect(std.mem.indexOf(u8, encoded, "script_ids:") != null);
    var reopened = try map_format.parse(encoded);
    defer reopened.deinit();
    try std.testing.expectEqual(@as(Id, 5), try reopened.script.addLine(0));
    try std.testing.expectEqual(@as(Id, 8), try reopened.script.addTrigger());
    try std.testing.expectEqual(@as(Id, 13), try reopened.script.addFlag());

    var restored = Runtime{};
    checkpoint.restore(&restored, &reopened.script, &.{});
    try std.testing.expect(!restored.flags.isSet(0));
    try std.testing.expect(!restored.finished.isSet(0));
    try std.testing.expect(!restored.runs[0].fired);
}

test "clearing an explicit boulder location does not fall back to the trigger location" {
    var rule = Trigger{ .location = try LocationName.fromSlice("approach") };
    try rule.actions.values.append(.{ .kind = .collapse_boulders, .location = try LocationName.fromSlice("collapse") });
    try std.testing.expectEqualStrings("collapse", rule.actions.items()[0].boulderLocation(&rule));
    rule.renameLocation("collapse", .{});
    try std.testing.expectEqualStrings("", rule.actions.items()[0].boulderLocation(&rule));
    try rule.actions.values.append(.{ .kind = .collapse_boulders });
    try std.testing.expectEqualStrings("approach", rule.actions.items()[1].boulderLocation(&rule));
}

test "a boulder settle rule leaves its prerequisite group free to fall" {
    var map = World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .location, .x = 0, .z = 0, .location_name = map_names.boundedName("approach") });
    _ = try map.script.addTrigger();
    const rule = &map.script.triggers.items[0];
    rule.event = .boulders_landed;
    rule.location = try LocationName.fromSlice("approach");
    try rule.actions.values.append(.{ .kind = .collapse_boulders });
    try rule.actions.values.append(.{ .kind = .collapse_boulders, .location = try LocationName.fromSlice("exit") });
    try std.testing.expect(!controlsBoulders(&map, "approach"));
    try std.testing.expect(controlsBoulders(&map, "exit"));
    try rule.conditions.values.append(.{ .kind = .flag_on, .target = 0 });
    try std.testing.expect(!controlsBoulders(&map, "exit"));
    rule.conditions.values.len = 0;
    rule.renameLocation("approach", .{});
    try std.testing.expect(!controlsBoulders(&map, "exit"));
    rule.event = .conditions_match;
    try std.testing.expect(!controlsBoulders(&map, "exit"));
}

test "interact requires an action that can run for the trigger" {
    var map = World{};
    defer map.deinit();
    const name = "approach";
    _ = try map.add(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = map_names.boundedName(name) });
    _ = try map.script.addTrigger();
    const rule = &map.script.triggers.items[0];
    rule.event = .interact;
    rule.location = try LocationName.fromSlice(name);
    try rule.actions.values.append(.{ .kind = .show_title });
    try rule.actions.values.append(.{ .kind = .collect_chest_item });
    try rule.actions.values.append(.{ .kind = .collapse_boulders });
    var rt = Runtime{};
    try std.testing.expect(!rt.canInteract(&map, 0, 0));

    rule.actions.values.slice()[0].text = label("Coast");
    rt = .{};
    try std.testing.expect(rt.canInteract(&map, 0, 0));

    rule.actions.values.slice()[0].text = .{};
    _ = try map.add(.{ .kind = .boulder, .x = 3, .z = 0, .location_name = map_names.boundedName(name) });
    rt = .{};
    try std.testing.expect(rt.canInteract(&map, 0, 0));
}

test "interaction opens a branch and ordered actions resume after dialogue and wait" {
    var map = try map_bundle.loadBundled(map_bundle.dialogue_fixture);
    defer map.deinit();
    const data = &map.script;
    var rt = Runtime{};
    rt.tick(&map, 5, 0, true, 0, null);
    try std.testing.expect(!rt.active);
    try std.testing.expect(rt.canInteract(&map, 0, 0));
    rt.tick(&map, 0, 0, true, 0, null);
    try std.testing.expectEqual(@as(Id, 1), rt.shown);
    rt.choose(data, 0);
    try std.testing.expectEqual(@as(Id, 2), rt.shown);
    try std.testing.expect(rt.flags.isSet(0));
    try std.testing.expect(!rt.finished.isSet(0));
    rt.choose(data, 0);
    try std.testing.expect(!rt.active);
    try std.testing.expect(!rt.canInteract(&map, 0, 0));
    rt.tick(&map, 0, 0, false, 0, null);
    rt.tick(&map, 0, 0, false, 0.5, null);
    try std.testing.expect(!rt.active);
    rt.tick(&map, 0, 0, false, 0.5, null);
    try std.testing.expectEqual(@as(Id, 3), rt.shown);
    rt.choose(data, 0);
    rt.tick(&map, 0, 0, false, 10, null);
    try std.testing.expect(!rt.active);
}

test "chest rules resume in priority order after a wake action" {
    var map = World{};
    defer map.deinit();
    const name = map_names.boundedName("chest");
    _ = try map.add(.{ .kind = .location, .x = 4, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = name });
    _ = try map.add(.{ .kind = .chest, .x = 4, .z = 0 });
    const flag = try map.script.addFlag();
    _ = try map.script.addTrigger();
    _ = try map.script.addTrigger();
    const rules = map.script.triggers.items;
    for (rules) |*rule| {
        rule.event = .chest_opened;
        rule.location = try LocationName.fromSlice(name.constSlice());
    }
    rules[0].actions.values.appendAssumeCapacity(.{ .kind = .set_flag, .target = flag });
    rules[1].priority = 1;
    rules[1].actions.values.appendAssumeCapacity(.{ .kind = .wake_hero });
    const area = try Arena.create();
    defer area.destroy();
    try area.loadPlayable(&map, null);
    var g = Game.fresh(area);
    defer g.deinit();
    g.start(.heavy);
    g.motion.guard = 1;
    const scene = Scene{ .hero = &g, .area = area };
    g.script.chestOpened(&map, 0, scene);
    try std.testing.expect(g.script.wake != null and !g.script.flags.isSet(0));
    try std.testing.expect(g.current.action == .idle and g.motion.guard == 0);
    g.script.wake = null;
    g.script.tick(&map, g.pos.x, g.pos.z, false, 0, scene);
    try std.testing.expect(g.script.flags.isSet(0));
}

test "a held wait runs without another action" {
    var map = World{};
    defer map.deinit();
    _ = try map.script.addTrigger();
    const rule = &map.script.triggers.items[0];
    rule.event = .map_start;
    rule.hold_for_boulders = true;
    rule.actions.values.appendAssumeCapacity(.{ .kind = .wait, .seconds = 1 });
    const area = try Arena.create();
    defer area.destroy();
    var rt = Runtime{};
    const pos = V{ .x = 0, .y = 0, .z = 0 };
    rt.startMap(&map, null);
    try std.testing.expectEqual(.hold, rt.travelerHold(&map, pos, null, area));
    rt.tick(&map, 0, 0, false, 1, null);
    try std.testing.expectEqual(.none, rt.travelerHold(&map, pos, null, area));
}

test "a checkpoint resumes the next action of a one-shot script after its remaining wait" {
    var map = World{};
    defer map.deinit();
    const flag = try map.script.addFlag();
    _ = try map.script.addTrigger();
    const rule = &map.script.triggers.items[0];
    rule.event = .map_start;
    rule.actions.values.appendAssumeCapacity(.{ .kind = .wait, .seconds = 2 });
    rule.actions.values.appendAssumeCapacity(.{ .kind = .set_flag, .target = flag });
    var original = Runtime{};
    original.startMap(&map, null);
    original.tick(&map, 0, 0, false, 0.5, null);
    const saved = Runtime.Checkpoint.capture(&original, &map.script, &.{});
    var resumed = Runtime{};
    saved.restore(&resumed, &map.script, &.{});
    resumed.tick(&map, 0, 0, false, 1, null);
    try std.testing.expect(!resumed.flags.isSet(0));
    resumed.tick(&map, 0, 0, false, 0.5, null);
    try std.testing.expect(resumed.flags.isSet(0));

    var invalid = saved;
    invalid.steps[0].?.signature = null;
    invalid.steps[0].?.delay = 1_000_000;
    invalid.restore(&resumed, &map.script, &.{});
    try std.testing.expect(resumed.runs[0].action == null);
    invalid.steps[0].?.delay = 1;
    for ([_]usize{ 0, 2 }) |action| {
        invalid.steps[0].?.action = action;
        invalid.restore(&resumed, &map.script, &.{});
        try std.testing.expect(resumed.runs[0].action == null);
    }

    try rule.actions.values.insert(0, .{ .kind = .wait });
    var revised = Runtime{};
    saved.restore(&revised, &map.script, &.{});
    revised.tick(&map, 0, 0, false, 10, null);
    try std.testing.expect(!revised.flags.isSet(0));
    try std.testing.expect(revised.runs[0].action == null);
}

test "equal priority triggers run in file order and observe earlier actions" {
    var map = World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = map_names.boundedName("gate") });
    const flag = try map.script.addFlag();
    const line = try map.script.addLine(0);
    _ = try map.script.addTrigger();
    _ = try map.script.addTrigger();
    const rules = map.script.triggers.items;
    rules[0].event = .interact;
    rules[0].location = try LocationName.fromSlice("GATE");
    rules[0].actions.values.appendAssumeCapacity(.{ .kind = .set_flag, .target = flag });
    rules[1].event = .conditions_match;
    rules[1].conditions.values.appendAssumeCapacity(.{ .target = flag });
    rules[1].actions.values.appendAssumeCapacity(.{ .target = line });

    var rt = Runtime{};
    try std.testing.expect(rt.canInteract(&map, 0, 0));
    rt.tick(&map, 0, 0, true, 0, null);
    try std.testing.expect(rt.flags.isSet(0));
    try std.testing.expectEqual(line, rt.shown);
}

test "higher-priority entry runs first and a repeat needs a fresh entry" {
    var map = World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 2, .d = 2 }, .location_name = map_names.boundedName("gate") });
    const first = try map.script.addLine(0);
    const second = try map.script.addLine(0);
    _ = try map.script.addTrigger();
    _ = try map.script.addTrigger();
    for (map.script.triggers.items, [_]Id{ first, second }, 0..) |*rule, id, i| {
        rule.location = try LocationName.fromSlice("Gate");
        rule.repeat = true;
        rule.priority = @intCast(i);
        rule.actions.values.appendAssumeCapacity(.{ .target = id });
    }
    var rt = Runtime{};
    rt.tick(&map, 0, 0, false, 0, null);
    try std.testing.expectEqual(second, rt.shown);
    rt.choose(&map.script, 0);
    rt.tick(&map, 0, 0, false, 0, null);
    try std.testing.expectEqual(first, rt.shown);
    rt.choose(&map.script, 0);
    rt.tick(&map, 0, 0, false, 0, null);
    try std.testing.expect(!rt.active);
    rt.tick(&map, 5, 0, false, 0, null);
    rt.tick(&map, 0, 0, false, 0, null);
    try std.testing.expectEqual(second, rt.shown);
}

test "a response shows only while its conditions hold and a line with none left continues" {
    var map = try map_format.parse(
        \\version: 9
        \\dialog_line: {"id":1,"next":3,"choices":[{"text":"Plague","next":2,"set_flag":1,"conditions":[{"kind":"flag_off","target":1}]},{"text":"Town","next":2,"set_flag":2,"conditions":[{"kind":"flag_off","target":2}]},{"text":"Unfinished","conditions":[{"kind":"flag_on"}]}]}
        \\dialog_line: {"id":2,"dialog":1,"next":1}
        \\dialog_line: {"id":3,"dialog":1}
        \\script_flag: {"id":1}
        \\script_flag: {"id":2}
    );
    defer map.deinit();
    const s = &map.script;
    var rt = Runtime{};
    rt.open(1);
    try std.testing.expectEqual(@as(usize, 2), rt.options(s).len);
    rt.choose(s, 1);
    rt.choose(s, 0);
    try std.testing.expectEqual(@as(Id, 1), rt.shown);
    try std.testing.expectEqual(@as(usize, 1), rt.options(s).len);
    try std.testing.expectEqualStrings("Plague", rt.options(s).buffer[0].text.items());
    rt.choose(s, 1);
    try std.testing.expectEqual(@as(Id, 1), rt.shown);
    rt.choose(s, 0);
    rt.choose(s, 0);
    try std.testing.expectEqual(@as(usize, 0), rt.options(s).len);
    rt.choose(s, 0);
    try std.testing.expectEqual(@as(Id, 3), rt.shown);
}

test "a closing dialogue keeps the responses it offered while it fades" {
    var map = try map_format.parse(
        \\version: 9
        \\dialog_line: {"id":1,"choices":[{"text":"Farewell","set_flag":1,"conditions":[{"kind":"flag_off","target":1}]},{"text":"Secret","conditions":[{"kind":"flag_on","target":1}]}]}
        \\script_flag: {"id":1}
    );
    defer map.deinit();
    const s = &map.script;
    for ([_]bool{ false, true }) |leave| {
        var rt = Runtime{};
        rt.open(1);
        if (leave) rt.close(s) else rt.choose(s, 0);
        rt.flags.set(0);
        try std.testing.expect(!rt.active);
        try std.testing.expectEqual(@as(usize, 1), rt.options(s).len);
        try std.testing.expectEqualStrings("Farewell", rt.options(s).buffer[0].text.items());
        rt.open(1);
        try std.testing.expectEqualStrings("Secret", rt.options(s).buffer[0].text.items());
    }
}

test "a line trigger sets flags during dialogue and holds other actions until it closes" {
    var map = try map_format.parse(
        \\version: 9
        \\dialog_line: {"id":1,"next":2}
        \\dialog_line: {"id":2,"dialog":1,"next":1}
        \\trigger: {"id":1,"event":"line_shown","line":2,"actions":[{"kind":"set_flag","target":2},{"kind":"open_shop","shop":"luido"}]}
        \\trigger: {"id":2,"event":"map_start","actions":[{"kind":"open_dialog","target":2},{"kind":"set_flag","target":1}]}
        \\script_flag: {"id":1}
        \\script_flag: {"id":2}
    );
    defer map.deinit();
    var rt = Runtime{};
    rt.tick(&map, 0, 0, false, 0, null);
    try std.testing.expectEqual(@as(Id, 2), rt.shown);
    try std.testing.expect(!rt.flags.isSet(1));
    rt.tickDialogue(&map, 0.1, null);
    try std.testing.expect(rt.flags.isSet(1) and !rt.flags.isSet(0) and rt.shop == null);
    rt.choose(&map.script, 0);
    rt.tickDialogue(&map, 0.1, null);
    try std.testing.expect(rt.shop == null and rt.active);
    rt.active = false;
    rt.tick(&map, 0, 0, false, 0.1, null);
    try std.testing.expect(rt.shop == .luido and rt.active);
    rt.active = false;
    rt.tick(&map, 0, 0, false, 0.1, null);
    try std.testing.expect(!rt.active and rt.flags.isSet(0));
}

test "the highlight follows its response when others appear or leave" {
    var map = try map_format.parse(
        \\version: 9
        \\dialog_line: {"id":1,"choices":[{"conditions":[{"kind":"flag_on","target":1}]},{},{"conditions":[{"kind":"flag_off","target":2}]}]}
        \\trigger: {"id":1,"event":"line_shown","line":1,"actions":[{"kind":"wait","seconds":1},{"kind":"set_flag","target":1},{"kind":"wait","seconds":1},{"kind":"set_flag","target":2}]}
        \\script_flag: {"id":1}
        \\script_flag: {"id":2}
    );
    defer map.deinit();
    const s = &map.script;
    const last = &s.line(1).?.choices.items()[2];
    var rt = Runtime{};
    rt.open(1);
    rt.tickDialogue(&map, 0, null);
    rt.cursor = 1;
    try std.testing.expectEqual(last, rt.options(s).constSlice()[rt.cursor]);
    rt.tickDialogue(&map, 1, null);
    try std.testing.expectEqual(@as(usize, 3), rt.options(s).len);
    try std.testing.expectEqual(last, rt.options(s).constSlice()[rt.cursor]);
    rt.tickDialogue(&map, 1, null);
    try std.testing.expectEqual(@as(usize, 2), rt.options(s).len);
    try std.testing.expect(rt.cursor < rt.options(s).len);
}

test "deleting a flag or line clears the responses and triggers that used it" {
    var map = try map_format.parse(
        \\version: 9
        \\dialog_line: {"id":1,"choices":[{"set_flag":1,"conditions":[{"kind":"flag_on","target":1},{"kind":"finished_dialog","target":2}]}]}
        \\dialog_line: {"id":2}
        \\dialog_line: {"id":3,"dialog":2}
        \\trigger: {"id":1,"event":"line_shown","line":3,"actions":[{"kind":"open_dialog","target":3}]}
        \\script_flag: {"id":1}
    );
    defer map.deinit();
    map.script.removeFlag(1);
    map.script.removeLine(2);
    const choice = &map.script.line(1).?.choices.items()[0];
    try std.testing.expectEqual(@as(Id, 0), choice.set_flag);
    for (choice.conditions.items()) |condition| try std.testing.expectEqual(@as(Id, 0), condition.target);
    const rule = &map.script.triggers.items[0];
    try std.testing.expect(rule.line == null and rule.actions.items()[0].target == 0);
    try map.script.validate();
    try std.testing.expectError(error.InvalidScript, map_format.parse("version: 9\ntrigger: {\"id\":1,\"event\":\"line_shown\",\"line\":4}\n"));
    try std.testing.expectError(error.InvalidScript, map_format.parse("version: 9\ntrigger: {\"id\":1,\"event\":\"line_shown\",\"line\":0}\n"));
    try std.testing.expectError(error.InvalidScript, map_format.parse("version: 9\ndialog_line: {\"id\":1,\"choices\":[{\"conditions\":[{\"target\":4}]}]}\n"));
}
