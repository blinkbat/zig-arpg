const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const map_names = @import("map_names.zig");
const placement = @import("placement.zig");
const world_store = @import("world_store.zig");
const rl = @import("raylib");
const sim = @import("game.zig");
const controls = @import("controls.zig");
const hud = @import("hud.zig");
const hud_play = @import("hud_play.zig");
const lighting = @import("lighting.zig");
const retro = @import("retro.zig");
const editor_overlay = @import("editor_overlay.zig");
const Viewer = @import("hero_view.zig").Viewer;
const capture_image = @import("capture.zig");
const world = @import("world.zig");
const map_files = @import("map_files.zig");
const arena = @import("arena.zig");
const Chunks = @import("grove_chunks.zig").Chunks;
const editor = @import("editor.zig");
const editor_tool = @import("editor_tool.zig");
const editor_input = @import("editor_input.zig");
const editor_view = @import("editor_view.zig");
const editor_panel = @import("editor_panel.zig");
const Workspace = editor_panel.Workspace;
const editor_look = @import("editor_look.zig");
const editor_ui = @import("editor_ui.zig");
const tips = @import("editor_tip.zig");
const editor_script = @import("editor_script.zig");
const editor_sounds = @import("editor_sounds.zig");
const script_text = @import("editor_script_text.zig");
const dialogue = @import("dialog_view.zig");
const wardrobe = @import("wardrobe.zig");
const looks_store = @import("looks_store.zig");
const foe_kind = @import("foe_kind.zig");
const calc = @import("calc.zig");
const cave_model = @import("cave.zig");

const V = rl.Vector3;
const v = V.init;
const Looks = wardrobe.Looks;
const driver = @import("driver.zig");
const Driver = driver.Driver;
const play_view = @import("play_view.zig");
const cameraFor = play_view.cameraFor;

test "fog door Look previews only the selected state and saves its two dyes independently" {
    var s = Session.init(null);
    defer s.deinit();
    const e = &s.editor;
    const shape = @import("jitter.zig").defaultShape(.fog_door);
    const id = try e.place(.{ .kind = .fog_door, .x = 4, .z = 0, .shape = shape });
    _ = try e.place(.{ .kind = .fog_door, .x = -4, .z = 0, .shape = shape });
    for (e.map.placements.items) |p| try s.view.gates.append(arena.gateOf(p));
    e.select(id, false);
    s.followSelection();
    s.panel.tab = .look;
    try std.testing.expectEqual(wardrobe.Part.fog_mist, s.look.slot);
    try std.testing.expect(try e.tailor(s.look.slot, s.draft.fog_mist, .{ .slider = .{ .which = .red, .value = 33 } }));
    try e.endGesture();
    s.look.selectSlot(.fog_sealed);
    s.previewFogDoors();
    const gates = s.view.gates.constSlice();
    try std.testing.expectEqual(@as(f32, 1), gates[0].fog.?.mist.warmth);
    try std.testing.expectEqual(@as(f32, 0), gates[1].fog.?.mist.warmth);
    try std.testing.expect(!gates[0].fog.?.mist.locked);
    try std.testing.expect(try e.tailor(s.look.slot, s.draft.fog_sealed, .{ .slider = .{ .which = .red, .value = 77 } }));
    try e.endGesture();
    const text = try map_format.placementText(std.testing.allocator, e.map.at(id).?);
    defer std.testing.allocator.free(text);
    const loaded = try map_format.parsePlacementText(text, map_format.version);
    const worn = loaded.tailoring.over(s.draft, .fog_door);
    try std.testing.expectEqual(@as(u8, 33), worn.fog_mist.red);
    try std.testing.expectEqual(@as(u8, 77), worn.fog_sealed.red);
    _ = try e.undo();
    try std.testing.expect(e.map.at(id).?.tailoring.of(.fog_sealed).empty());
    try std.testing.expect(!e.map.at(id).?.tailoring.of(.fog_mist).empty());
    s.panel.tab = .object;
    s.previewFogDoors();
    try std.testing.expectEqual(@as(f32, 0), gates[0].fog.?.mist.warmth);
}

test "saving only looks preserves the on-disk map, and discard restores the last map and name" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.makePath(looks_store.asset_dir);
    var store = looks_store.Store{ .root = tmp.dir };
    var session = Session.init(tmp.dir);
    defer session.deinit();
    var saved = Looks{};
    session.editor.newMap(map_bundle.fixtureName("saved"), 28, 30);
    try std.testing.expect(try session.save(&store, &saved, .{}));
    var external = world.World{ .floor_w = 48 };
    defer external.deinit();
    try session.editor.store.save(&external, map_bundle.fixtureName("saved"));
    session.draft.cape.green ^= 1;
    try std.testing.expect(try session.save(&store, &saved, .{}));
    try std.testing.expectEqual(session.draft, try store.load());
    var disk = try session.editor.store.load(map_bundle.fixtureName("saved"));
    defer disk.deinit();
    try std.testing.expectEqual(external.floor_w, disk.floor_w);
    session.editor.newMap(map_bundle.fixtureName("unsaved"), 40, 40);
    try session.discard(saved);
    try std.testing.expectEqualStrings(map_bundle.fixtureName("saved"), session.editor.name.constSlice());
    try std.testing.expectEqual(@as(f32, 28), session.editor.map.floor_w);
}

test "a map saved by another session before the first save prompts for a new name" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var store = looks_store.Store{ .root = tmp.dir };
    var session = Session.init(tmp.dir);
    defer session.deinit();
    var saved = Looks{};
    const name = map_bundle.fixtureName("occupied_draft");
    session.editor.newMap(name, 28, 30);
    var external = world.World{ .floor_w = 48 };
    defer external.deinit();
    try session.editor.store.save(&external, name);
    try std.testing.expect(!try session.save(&store, &saved, .{}));
    try std.testing.expectEqual(@as(?anyerror, error.MapNameInUse), session.panel.prompt.?.new.name_error);
    try std.testing.expectEqualStrings(name, session.panel.prompt.?.new.name.constSlice());
    try std.testing.expect(session.editor.dirty());
    var disk = try session.editor.store.load(name);
    defer disk.deinit();
    try std.testing.expectEqual(external.floor_w, disk.floor_w);
}

test "quitting protects both editor files and does not require a playable map" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.makePath(looks_store.asset_dir);
    var store = looks_store.Store{ .root = tmp.dir };
    var saved = Looks{};
    var session = Session.init(tmp.dir);
    defer session.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    const context = Session.Context{ .store = &store, .saved = &saved, .renderer = undefined, .viewer = undefined };

    try std.testing.expect(try session.requestQuit(saved));
    session.draft.cape.green ^= 1;
    try std.testing.expect(!try session.requestQuit(saved));
    try std.testing.expectEqual(editor_panel.Destination.quit, session.panel.prompt.?.unsaved);
    session.panel.deinit();
    try std.testing.expect(!session.quit);
    try std.testing.expect(!std.meta.eql(saved, session.draft));

    const name = map_bundle.fixtureName("quit");
    session.editor.newMap(name, 28, 30);
    session.playtest = sim.Game{};
    session.playtest.?.time = 17;
    try std.testing.expect(!try session.requestQuit(saved));
    try std.testing.expectEqual(@as(f32, 17), session.playtest.?.time);
    _ = try session.handle(.{ .save = .{ .then = .quit } }, context, area);
    try std.testing.expect(session.quit);
    try std.testing.expectEqual(session.draft, try store.load());
    var written = try session.editor.store.load(name);
    defer written.deinit();
    try std.testing.expectEqual(@as(f32, 28), written.floor_w);
}

test "closing the window keeps a script field open while its text is refused" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.makePath(looks_store.asset_dir);
    const saved = Looks{};
    var session = Session.init(tmp.dir);
    defer session.deinit();
    const s = &session.script;
    s.shelf = &session.shelf;
    s.show(&session.editor);
    try s.apply(&session.editor, .{ .page = .speakers });
    try s.apply(&session.editor, .add);
    s.edit = script_text.Edit.init(.{ .kind = .name }, "");
    try std.testing.expect(!try session.requestQuit(saved));
    try std.testing.expect(s.edit != null and s.notice != null);
    s.edit = script_text.Edit.init(.{ .kind = .name }, "Captain");
    try std.testing.expect(try session.requestQuit(saved));
    try std.testing.expectEqualStrings("Captain", session.shelf.library.speakers.get(0).name.constSlice());
}

test "a failed edit drops the gesture and keeps the unsaved map open to save" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var store = looks_store.Store{ .root = tmp.dir };
    var saved = Looks{};
    var session = Session.init(tmp.dir);
    defer session.deinit();
    const e = &session.editor;
    const name = map_bundle.fixtureName("survives");
    e.newMap(name, 28, 30);
    const id = try e.map.add(.{ .kind = .rock, .x = 2, .z = 3 });
    e.select(id, false);
    try e.beginGesture();
    e.dragSelection(4, 0);
    try std.testing.expect(e.map.get(id).?.x != 2);

    try std.testing.expect(!session.survive(error.OutOfMemory));
    try std.testing.expect(e.gesture == null and !session.quit);
    try std.testing.expectEqual(@as(f32, 2), e.map.get(id).?.x);
    try std.testing.expect(std.mem.indexOf(u8, e.message.constSlice(), "OutOfMemory") != null);
    try std.testing.expect(try session.save(&store, &saved, .{}));
    var disk = try e.store.load(name);
    defer disk.deinit();
    try std.testing.expectEqual(@as(usize, 1), disk.placements.items.len);
}

test "leaving the editor asks for confirmation without requiring a playable start" {
    const area = try arena.testArena();
    defer area.destroy();
    var store = looks_store.Store{ .root = null };
    var saved = Looks{};
    var session = Session.init(null);
    defer session.deinit();
    const context = Session.Context{ .store = &store, .saved = &saved, .renderer = undefined, .viewer = undefined };
    session.editor.reset(try map_bundle.loadBundled(map_bundle.terrain_fixture), map_bundle.terrain_fixture);
    session.editor.map.start = .{ .x = 0, .z = -7 };
    try std.testing.expectError(error.BlockedStart, area.loadPlayable(&session.editor.map, null));
    try std.testing.expect(!try session.handle(.{ .transition = .leave }, context, area));
    try std.testing.expectEqual(.leave, std.meta.activeTag(session.panel.prompt.?));
    session.panel.deinit();
    try std.testing.expect(try session.handle(.leave, context, area));
    session.draft.cape.green ^= 1;
    try std.testing.expect(!try session.handle(.{ .transition = .leave }, context, area));
    try std.testing.expectEqual(.leave, session.panel.prompt.?.unsaved);
}

test "losing editor focus banks the stroke and clears held interactions" {
    var session = Session.init(null);
    defer session.deinit();
    const e = &session.editor;
    e.armed = .ground;
    e.brush.level = 1;
    const x: f32 = 2.25;
    const z: f32 = 2.25;
    const ray = rl.Ray{ .position = v(x, 10, z), .direction = v(0, -1, 0) };
    _ = try session.tool.update(e, .{ .camera = e.orbit.camera(), .ray = ray, .pressed = true, .down = true });
    try std.testing.expect(session.tool.painting);

    try session.cancelInteraction();
    try std.testing.expect(!session.tool.painting);
    _ = try session.tool.update(e, .{ .camera = e.orbit.camera(), .ray = ray, .down = true });
    try std.testing.expect(!session.tool.painting);
    _ = try e.stepHistory(.{ .undo = true });
    try std.testing.expectEqual(@as(f32, 0), e.groundNow().rise(x, z));
}

test "fire imp placed from Units survives a map round trip and spawns in play" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    e.arm(.{ .kind = .fire_imp });
    const id = try e.place(.{ .kind = e.armed.kind, .x = 4, .z = 2, .yaw = 90, .ai = .idle });
    const written = try map_format.encode(&e.map);
    defer std.heap.page_allocator.free(written);
    var loaded = try map_format.parse(written);
    defer loaded.deinit();
    try std.testing.expect(e.map.get(id).?.same(loaded.placements.items[0]));
    try area.loadPlayable(&loaded, null);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    const foe = &g.foes[0];
    try std.testing.expect(foe.kind == .fire_imp and foe.hp > 0 and foe.ai == .idle);
    try std.testing.expectEqual(v(4, 0, 2), foe.pos);
}

test "editor fight can start with every placeable enemy including bosses" {
    const area = try arena.testArena();
    defer area.destroy();
    for (@import("foe_kind.zig").placeable) |kind| {
        const fight = try Fight.create(kind, null);
        defer fight.destroy();
        try area.loadPlayable(&fight.map, null);
        var g = sim.Game{};
        defer g.deinit();
        g.holdFoes(0);
        fight.reset(&g, area);
        try std.testing.expectEqual(kind, g.foes[0].kind);
        try std.testing.expect(g.foes[0].state == .chase and g.foes[0].hp > 0);
    }
}

test "leaving an isolated Look follows the same selected placement again" {
    var s = Session.init(null);
    defer s.deinit();
    const id = try s.editor.place(.{ .kind = .pib, .x = 4, .z = 0 });
    s.editor.select(id, false);
    s.syncSelection();
    s.look.setIsolated(true);
    s.look.selectModel(.fire_imp);
    s.syncSelection();
    try std.testing.expectEqual(.fire_imp, s.look.model);
    s.look.setIsolated(false);
    s.syncSelection();
    try std.testing.expectEqual(.pib, s.look.model);
    try std.testing.expect(s.look.wearer(&s.editor) != null);
}

test "editor fight retries a lone foe and returns to the same preview, selection and undo" {
    const area = try arena.testArena();
    defer area.destroy();
    var s = Session.init(null);
    defer s.deinit();
    const e = &s.editor;
    const id = try e.place(.{ .kind = .pib, .x = 4, .z = 0, .ai = .idle_neutral, .spawn_time = .night, .seed = 73 });
    e.select(id, false);
    var renderer = editor_view.testRenderer(try Chunks.generate(&e.map, s.draft.generators, &.{}));
    defer renderer.grove.deinit();
    try s.view.adopt(e, &renderer, area);
    const size = rl.Vector2.init(1280, 720);
    const orbit = e.orbit;
    const editor_scenery = renderer.grove.source;
    const editor_cuts = area.cuts().*;
    for ([_]foe_kind.Kind{ .fire_imp, .pib }) |kind| {
        const isolated = kind == .fire_imp;
        s.panel.tab = if (isolated) .look else .object;
        s.look.selectModel(if (isolated) .fire_imp else .pib);
        s.look.setIsolated(isolated);
        try s.startFight(kind, &renderer, area);
        const g = &s.playtest.?;
        try std.testing.expect(s.playtestRoot() != &e.map and s.playtestRoot().floor_w == Fight.width);
        try std.testing.expect(g.foes[0].kind == kind and g.foes[0].state == .chase and g.foes[1].hp == 0);
        try std.testing.expectApproxEqAbs(@as(f32, 2 * Fight.distance), g.pos.z - g.foes[0].pos.z, 0.001);
        try std.testing.expect(g.face.z < -0.99 and g.foes[0].face.z > 0.99);
        if (!isolated) try std.testing.expectEqual(e.map.get(id).?.seed, s.playtestRoot().placements.items[0].seed);
        g.foes[0].hp = 0;
        g.state = .dead;
        _ = try s.update(&renderer, undefined, undefined, undefined, size, 0, .{ .restart = true }, undefined, area);
        try std.testing.expect(g.foes[0].kind == kind and g.foes[0].hp > 0 and g.state != .dead);
        const arrows = g.traveler.arrows;
        g.traveler.arrows = 0;
        g.state = .dead;
        g.death_age = sim.fall_time + sim.death_hold;
        _ = try s.update(&renderer, undefined, undefined, undefined, size, 0, .{}, undefined, area);
        try std.testing.expect(s.travel.busy());
        for (0..2) |_| _ = try s.update(&renderer, undefined, undefined, undefined, size, 1, .{}, undefined, area);
        try std.testing.expect(s.travel.busy() and g.state == .playing and g.foes[0].state == .chase);
        try std.testing.expectEqual(arrows, g.traveler.arrows);
        _ = try s.update(&renderer, undefined, undefined, undefined, size, 1, .{}, undefined, area);
        try std.testing.expect(!s.travel.busy());
        _ = try s.update(&renderer, undefined, undefined, undefined, size, 0, .{ .menu = .{ .pause = true } }, undefined, area);
        try std.testing.expect(s.fight == null and s.playtest == null and s.look.isolated == isolated);
        try std.testing.expectEqual(editor_scenery, renderer.grove.source);
        try std.testing.expect(std.meta.eql(editor_cuts, area.cuts().*));
        try std.testing.expect(e.selected(id) and e.map.get(id).?.spawn_time == .night);
        try std.testing.expectEqual(orbit, e.orbit);
    }
    _ = try e.undo();
    try std.testing.expect(e.map.get(id) == null);
}

test "F5 refuses water, starts on edited ground, and Esc restores the editor and its undo" {
    const area = try arena.testArena();
    defer area.destroy();
    var session = Session.init(null);
    defer session.deinit();
    const e = &session.editor;
    e.reset(try map_bundle.loadBundled(map_bundle.terrain_fixture), map_bundle.terrain_fixture);
    var renderer = editor_view.testRenderer(try Chunks.generate(&e.map, session.draft.generators, &.{}));
    defer renderer.grove.deinit();
    try session.view.adopt(e, &renderer, area);
    const id = e.map.placements.items[0].id;
    e.select(id, false);
    try e.beginStroke();
    e.paint(-11, -11, false);
    try e.endStroke();
    try session.view.frame(e, &renderer, session.draft, 0, area);
    const version = area.version();
    e.orbit.target = v(0, 0, -7);
    session.startPlaytest(&renderer, area);
    try std.testing.expect(session.playtest == null and renderer.scene != null);
    try std.testing.expectEqual(version, area.version());

    e.orbit.target = v(-11, 0, -11);
    session.startPlaytest(&renderer, area);
    try std.testing.expect(renderer.scene == null);
    const play_start = v(-11, arena.terrain.step, -11);
    try std.testing.expectEqual(play_start, session.playtest.?.pos);
    const play_version = area.version();
    session.playtest.?.pos = calc.zero;
    session.playtest.?.state = .dead;
    session.playtest.?.time = 25;
    try std.testing.expect(!try session.update(&renderer, undefined, undefined, undefined, rl.Vector2.init(1280, 720), 0, .{ .restart = true }, undefined, area));
    try std.testing.expectEqual(play_version, area.version());
    try std.testing.expectEqual(play_start, session.playtest.?.pos);
    try std.testing.expectEqual(@as(f32, 25), session.playtest.?.time);
    try std.testing.expect(!try session.update(&renderer, undefined, undefined, undefined, rl.Vector2.init(1280, 720), 0, .{ .menu = .{ .pause = true } }, undefined, area));
    try std.testing.expect(area.version() > play_version);
    try std.testing.expect(session.playtest == null and renderer.scene.?.props.ground == &e.ground);
    try std.testing.expect(e.selected(id));
    try std.testing.expectEqual(arena.terrain.step, area.rise(-11, -11));

    e.orbit.target = v(7, 0, -7);
    const stored_start = e.map.start;
    const orbit = e.orbit;
    const point = v(-11, 0, -11);
    _ = try session.handle(.{ .play_here = point }, .{
        .renderer = &renderer,
        .store = undefined,
        .saved = undefined,
        .viewer = undefined,
    }, area);
    try std.testing.expectEqual(play_start, session.playtest.?.pos);
    try std.testing.expectEqual(editor_view.day_phase, session.playtest_phase);
    try std.testing.expectEqual(@as(f32, 0), session.playtest.?.time);
    try std.testing.expect(session.playtest.?.script.wake == null);
    try session.endPlaytest(&renderer, 0, area);
    try std.testing.expectEqual(stored_start, e.map.start);
    try std.testing.expectEqual(orbit, e.orbit);
    _ = try e.undo();
    try std.testing.expectEqual(@as(f32, 0), e.groundNow().rise(-11, -11));
}

test "F5 flushes a pending bake and Esc preserves the selected edit" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var session = Session.init(null);
    defer session.deinit();
    const e = &session.editor;
    var renderer = editor_view.testRenderer(try Chunks.generate(&e.map, .{}, &.{}));
    defer renderer.grove.deinit();
    try session.view.adopt(e, &renderer, area);
    const id = try e.place(.{ .kind = .brazier, .x = 5, .z = 3 });
    e.select(id, false);
    try session.view.frame(e, &renderer, session.draft, editor_view.bake_delay, area);
    try std.testing.expect(session.view.bake != null);
    e.orbit.target = calc.zero;
    session.startPlaytest(&renderer, area);
    try std.testing.expect(session.playtest != null and session.view.bake == null);
    try std.testing.expectEqual(@as(usize, 1), session.view.bakes);
    try session.endPlaytest(&renderer, 0, area);
    try std.testing.expect(e.selected(id));
    _ = try e.undo();
    try std.testing.expect(e.map.get(id) == null);
}

test "Esc from a playtest cave restores the editor's grove and selection" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var session = Session.init(tmp.dir);
    defer session.deinit();
    const source = &session.editor.map;
    const id = try source.add(.{ .kind = .crate, .x = 4, .z = 0 });
    session.editor.select(id, false);
    const name = map_bundle.fixtureName("editor_cave");
    try session.editor.store.save(&.{ .climate = .cave, .floor_w = 16 }, name);
    var renderer = editor_view.testRenderer(try Chunks.generate(source, .{}, &.{}));
    defer renderer.grove.deinit();
    try session.view.adopt(&session.editor, &renderer, area);
    session.startPlaytest(&renderer, area);
    const g = &session.playtest.?;
    try g.caves.append(cave_model.Cave.init(.{
        .kind = .cave,
        .foot = calc.zero,
        .into = v(0, 0, 1),
        .half = 1,
        .seed = 0,
        .destination = map_names.boundedName(name),
    }));
    g.cave_request = 0;
    session.travel.begin(g);
    for (0..2) |_| _ = session.travel.step(g, 1, editor_view.day_phase, source, "", session.editor.store, &renderer, area);
    try std.testing.expect(area.underground());
    try std.testing.expectEqual(@as(usize, 0), renderer.grove.source.count());
    try session.endPlaytest(&renderer, 0, area);
    try std.testing.expect(!area.underground());
    try std.testing.expect(session.playtest == null and session.editor.selected(id));
    try std.testing.expectEqual(id, renderer.grove.source.picks(.of(4, 0))[0].id);
}

test "go to placement uses the live draft, protects edits and opens the matching saved chest" {
    const ItemPick = @import("editor_prompt.zig").ItemPick;
    const area = try arena.testArena();
    defer area.destroy();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var store = looks_store.Store{ .root = tmp.dir };
    var saved = Looks{};
    var session = Session.init(tmp.dir);
    defer session.deinit();
    const c = Session.Context{ .store = &store, .saved = &saved, .renderer = undefined, .viewer = undefined };
    const e = &session.editor;
    const remote = map_bundle.fixtureName("loot_remote");
    const source = map_bundle.fixtureName("loot_source");
    e.newMap(remote, 40, 40);
    _ = try e.place(.{ .kind = .chest, .x = -7, .z = 3, .loot = .one(.sword) });
    try e.save();
    e.newMap(source, 40, 40);
    const id = try e.place(.{ .kind = .cracked_fragment, .x = 2, .z = 1, .loot = .one(.sword) });
    try e.save();
    const local = try e.place(.{ .kind = .cracked_fragment, .x = 5, .z = 1, .loot = .one(.sword) });
    e.select(id, false);
    const panel = &session.panel;
    const view = editor_ui.view(hud.View.reference);
    const box = ItemPick.box(view);
    const go = editor_panel.clickAt(view, ItemPick.goButton(box));
    panel.openPrompt(.{ .item = try ItemPick.init(e, id, .set_item, .one(.sword)) });
    const pick = &panel.prompt.?.item;
    const targets = pick.matches(.sword);
    try std.testing.expect(targets[0].map.len == 0 and targets[0].id == local);
    var found: ?usize = null;
    for (targets, 0..) |target, i| {
        try std.testing.expect(!map_files.sameName(source, target.map.constSlice()));
        if (map_files.sameName(remote, target.map.constSlice())) found = i;
    }
    try std.testing.expect(found != null);
    const previous = editor_panel.clickAt(view, ItemPick.placementStep(box, false));
    _ = try panel.updatePrompt(e, view, previous, area);
    try std.testing.expectEqual(targets.len - 1, pick.index);
    const next = editor_panel.clickAt(view, ItemPick.placementStep(box, true));
    _ = try panel.updatePrompt(e, view, next, area);
    try std.testing.expectEqual(0, pick.index);
    try std.testing.expect(try panel.updatePrompt(e, view, go, area) == .none);
    try std.testing.expect(panel.prompt == null and e.lead().? == local and e.orbit.target.x == 5 and e.dirty());

    e.select(id, false);
    panel.openPrompt(.{ .item = try ItemPick.init(e, id, .set_item, .one(.sword)) });
    const sword = ItemPick.itemButton(box, @intFromEnum(@import("map_items.zig").Item.sword));
    _ = try panel.updatePrompt(e, view, editor_panel.clickAt(view, @import("editor_prompt.zig").lootStep(sword, true)), area);
    for (0..found.?) |_| _ = try panel.updatePrompt(e, view, next, area);
    const request = try panel.updatePrompt(e, view, go, area);
    try std.testing.expect(request == .transition and request.transition == .placement);
    try std.testing.expectEqual(2, e.map.at(id).?.loot.count(.sword));
    _ = try session.handle(request, c, area);
    const dest = panel.prompt.?.unsaved;
    try std.testing.expect(map_files.sameName(source, e.name.constSlice()));
    panel.closePrompt();
    var stale = dest;
    stale.placement.x += 1;
    _ = try session.handle(.{ .discard = stale }, c, area);
    try std.testing.expect(e.dirty() and map_files.sameName(source, e.name.constSlice()));
    _ = try session.handle(.{ .save = .{ .then = dest } }, c, area);
    try std.testing.expect(map_files.sameName(remote, e.name.constSlice()) and !e.dirty());
    try std.testing.expect(e.leadKind().? == .chest and e.orbit.target.x == -7 and e.orbit.target.z == 3);
    var original = try e.store.load(source);
    defer original.deinit();
    try std.testing.expectEqual(2, original.placements.items[0].loot.count(.sword));
}

test "open and new protect pending map edits while keeping look edits in the draft" {
    const area = try arena.testArena();
    defer area.destroy();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var store = looks_store.Store{ .root = tmp.dir };
    var saved = Looks{};
    var session = Session.init(tmp.dir);
    defer session.deinit();
    const c = Session.Context{ .store = &store, .saved = &saved, .renderer = undefined, .viewer = undefined };
    session.draft.cape.green ^= 1;
    _ = try session.handle(.{ .transition = .open }, c, area);
    try std.testing.expect(session.panel.prompt.? == .open);
    session.panel.deinit();

    try session.editor.beginGesture();
    session.editor.setFloor(30, 32);
    _ = try session.handle(.{ .transition = .new }, c, area);
    try std.testing.expectEqual(editor_panel.Destination.new, session.panel.prompt.?.unsaved);
    session.panel.deinit();
    _ = try session.handle(.{ .discard = .new }, c, area);
    session.panel.deinit();
    try std.testing.expect(session.editor.dirty() and session.editor.map.floor_w == 30);
    const terrain = arena.terrain;
    const pond = terrain.cellAt(11.75, 0.25).?;
    session.editor.map.terrain.levels.put(pond, -1);
    session.editor.map.terrain.water.put(pond, 0);
    _ = try session.handle(.{ .save = .{ .then = .open } }, c, area);
    const save_as = session.panel.prompt.?.new.save_as.?;
    try std.testing.expect(save_as.then.? == .open);
    session.panel.deinit();
    _ = try session.handle(.{ .save = .{ .then = save_as.then, .copy = .{ .name = map_names.boundedName("forbidden_in_tests"), .w = 24, .d = 26 } } }, c, area);
    try std.testing.expect(session.editor.dirty() and session.panel.prompt == null);
    try std.testing.expectEqual(@as(usize, 0), session.editor.name.len);
    try std.testing.expectEqual(@as(f32, 30), session.editor.map.floor_w);
    try std.testing.expectEqual(@as(i8, 0), session.editor.map.terrain.water.at(pond));
    _ = try session.handle(.{ .save = .{ .then = save_as.then, .copy = .{ .name = map_names.boundedName(map_bundle.fixtureName("before_open")), .w = 24, .d = 26 } } }, c, area);
    try std.testing.expect(!session.editor.dirty() and session.panel.prompt.? == .open);
    try std.testing.expect(!std.meta.eql(saved, session.draft));
    var written = try session.editor.store.load(map_bundle.fixtureName("before_open"));
    defer written.deinit();
    try std.testing.expectEqual(@as(f32, 24), written.floor_w);
    try std.testing.expectEqual(terrain.dry, written.terrain.water.at(pond));
    _ = try session.editor.undo();
    try std.testing.expectEqual(@as(f32, 30), session.editor.map.floor_w);
    try std.testing.expectEqual(@as(i8, 0), session.editor.map.terrain.water.at(pond));
}

const Fight = struct {
    const width = 24;
    const distance = 3.25;
    map: world.World = .{ .floor_w = width, .floor_d = width, .start = .{ .z = distance, .yaw = 180 } },
    parked: ?Parked = null,

    const Parked = struct { grove: Chunks, cuts: wardrobe.Cuts };

    fn park(fight: *Fight, renderer: *lighting.Renderer, area: *const arena.Arena) !void {
        const bare = try Chunks.empty(renderer.grove.source.recipes);
        fight.parked = .{ .grove = renderer.grove, .cuts = area.cuts().* };
        renderer.grove = bare;
    }

    fn unpark(fight: *Fight, renderer: *lighting.Renderer, area: *arena.Arena) void {
        const parked = fight.parked orelse return;
        renderer.grove.deinit();
        renderer.grove = parked.grove;
        area.restoreCuts(&parked.cuts);
        fight.parked = null;
    }

    fn create(kind: foe_kind.Kind, selected: ?placement.Placement) !*Fight {
        const fight = try std.heap.page_allocator.create(Fight);
        fight.* = .{};
        errdefer fight.destroy();
        const unit = placement.sameTag(placement.Kind, kind) orelse return error.InvalidOpponent;
        const bare = placement.Placement{ .kind = unit, .x = 0, .z = 0 };
        var p = if (selected) |source| (if (source.kind == unit) try source.detached() else bare) else bare;
        p.z = -distance;
        p.yaw = 0;
        p.lift = 0;
        p.ai = .idle;
        p.spawn_time = null;
        _ = try fight.map.add(p);
        return fight;
    }

    fn destroy(fight: *Fight) void {
        if (fight.parked) |*parked| parked.grove.deinit();
        fight.map.deinit();
        std.heap.page_allocator.destroy(fight);
    }

    fn reset(_: *const Fight, g: *sim.Game, area: *arena.Arena) void {
        driver.restart(g, editor_view.day_phase, area);
        driver.restoreStartingCharacter(g, .everything);
        g.traveler.tips.skipPausing();
        g.foes[0].restartPursuit(.chase);
    }
};

pub const Session = struct {
    editor: editor.Editor,
    tool: editor_tool.Tool = .{},
    panel: editor_panel.Panel = .{},
    tooltip: tips.Tooltip = .{},
    tip_layer: TipLayer = .hidden,
    sky_preview_error: ?anyerror = null,
    tip_pointer: ?rl.Vector2 = null,
    tip_dt: f32 = 0,
    script: editor_script.Workspace = .{},
    studio: ?*editor_sounds.Desk = null,
    sounds: @import("sound_bank.zig").Bank = .{},
    shelf: @import("portraits.zig").Shelf = .{},
    portraits: @import("editor_portraits.zig").Desk = .{},
    view: editor_view.View = .{},
    look: editor_look.Look = .{},
    followed: ?u32 = null,
    // Draft edits leave saved looks in sync with looks.json.
    draft: Looks = .{},
    look_idle: f32 = 0,
    started: bool = false,
    quit: bool = false,
    route: ?struct { to: Workspace, leaving: Workspace } = null,
    saved_map: world.World = .{},
    saved_name: map_names.Name = map_names.no_name,
    renamed_map: ?editor_panel.MapRename = null,
    playtest: ?sim.Game = null,
    fight: ?*Fight = null,
    character: ?@import("character_view.zig").State = null,
    playtest_phase: f32 = 0,
    travel: @import("cave_travel.zig").Travel = .{},
    driver: Driver = .{},

    pub fn init(store_root: ?std.fs.Dir) Session {
        return .{ .editor = .init(store_root) };
    }

    pub fn deinit(s: *Session) void {
        if (s.studio) |studio| studio.destroy();
        s.sounds.deinit();
        if (s.playtest) |*playtest| playtest.deinit();
        if (s.fight) |fight| fight.destroy();
        s.travel.deinit();
        s.saved_map.deinit();
        s.editor.deinit();
        s.tool.deinit();
        s.panel.deinit();
        s.view.deinit();
    }

    fn finishGesture(s: *Session) !void {
        try s.tool.finishGesture(&s.editor);
        s.panel.dropGauge();
    }

    pub fn cancelInteraction(s: *Session) !void {
        s.tip_pointer = null;
        if (s.character) |*panel| panel.cancelInteraction();
        if (s.soundDesk()) |studio| studio.cancel();
        s.portraits.cancelInteraction();
        try s.finishGesture();
        try s.look.settle(&s.editor);
        s.look.cancelInteraction();
        try s.editor.bankLooks();
    }

    pub fn loseFocus(s: *Session, renderer: *lighting.Renderer, dt: f32, area: *arena.Arena) !void {
        try s.cancelInteraction();
        try s.view.frame(&s.editor, renderer, s.draft, dt, area);
    }

    pub fn survive(s: *Session, err: anyerror) bool {
        s.editor.cancelGesture() catch {};
        s.tool.drag = null;
        s.panel.dropGauge();
        s.editor.say("Can't finish that: {s}", .{@errorName(err)});
        return false;
    }

    pub fn closeFixture(s: *Session, renderer: *lighting.Renderer) void {
        renderer.scene = null;
        s.deinit();
    }

    pub fn enterFixture(s: *Session, map: *const world.World, name: []const u8, renderer: *lighting.Renderer, saved: Looks, area: *arena.Arena) !void {
        try renderer.loadMap(map, area);
        try s.enter(map, name, renderer, saved, area, false);
    }

    pub fn enter(s: *Session, map: *const world.World, name: []const u8, renderer: *lighting.Renderer, saved: Looks, area: *arena.Arena, from_cave: bool) !void {
        s.tip_pointer = null;
        const rebuild = from_cave or s.started;
        if (!s.started) {
            s.editor.reset(try map.clone(), name);
            try s.rememberMap();
            s.draft = saved;
            s.started = true;
        }
        if (rebuild) {
            try s.view.rebuildMap(&s.editor, renderer, area);
        } else try s.view.adopt(&s.editor, renderer, area);
    }

    fn unsaved(s: *const Session, saved: Looks) bool {
        return s.editor.dirty() or !std.meta.eql(s.draft, saved);
    }

    pub fn requestQuit(s: *Session, saved: Looks) !bool {
        if (s.soundDesk()) |studio| if (!studio.requestQuit()) return false;
        if (s.script.open and !s.script.commitDraft(&s.editor)) return false;
        try s.cancelInteraction();
        if (s.portraits.unsaved(&s.shelf.library)) {
            s.portraits.askToQuit();
            return false;
        }
        if (!s.unsaved(saved)) return true;
        if (s.panel.askingToQuit()) return false;
        s.panel.openPrompt(.{ .unsaved = .quit });
        return false;
    }

    fn flushEditor(s: *Session, renderer: *lighting.Renderer, area: *arena.Arena) bool {
        s.view.flush(&s.editor, renderer, s.draft.generators, area) catch |err| {
            s.editor.say("Can't finish the map: {s}", .{@errorName(err)});
            return false;
        };
        return true;
    }

    fn rememberMap(s: *Session) !void {
        const next = try s.editor.map.clone();
        s.saved_map.deinit();
        s.saved_map = next;
        s.saved_name = s.editor.name;
    }

    fn discard(s: *Session, saved: Looks) !void {
        s.editor.reset(try s.saved_map.clone(), s.saved_name.constSlice());
        s.draft = saved;
    }

    fn askMapName(s: *Session, request: editor_panel.Save, name_error: ?anyerror) void {
        const copy = request.copy orelse editor_panel.Save.Copy{ .name = s.editor.name, .w = s.editor.map.floor_w, .d = s.editor.map.floor_d };
        var prompt = editor_panel.Prompt.NewMap{
            .name = copy.name,
            .w = copy.w,
            .d = copy.d,
            .save_as = .{ .then = request.then },
            .name_error = name_error,
        };
        prompt.refreshFit(&s.editor);
        s.panel.openPrompt(.{ .new = prompt });
    }

    fn save(s: *Session, store: *looks_store.Store, saved: *Looks, request: editor_panel.Save) !bool {
        try s.editor.bankLooks();
        const looks_dirty = (request.then == null or request.then.?.includesLooks()) and !std.meta.eql(s.draft, saved.*);
        // Save independently because the paths can fail separately.
        var looks_failed: ?anyerror = null;
        if (looks_dirty) {
            if (store.save(s.draft)) |_| saved.* = s.draft else |err| {
                looks_failed = err;
                s.editor.say("Saving looks failed: {s}", .{@errorName(err)});
            }
        }
        if (!s.editor.dirty() and request.copy == null) {
            if (looks_failed != null) return false;
            if (looks_dirty) s.editor.say("Saved the models", .{}) else s.editor.say("No changes to save", .{});
            return true;
        }
        if (s.editor.name.len == 0 and request.copy == null) {
            s.askMapName(request, null);
            return false;
        }
        const result = if (request.copy) |copy| s.editor.saveAs(copy.name, copy.w, copy.d) else s.editor.save();
        result catch |err| {
            if (err == error.MapNameInUse) s.askMapName(request, err) else s.editor.say("Save failed: {s}", .{@errorName(err)});
            return false;
        };
        try s.rememberMap();
        var path: world_store.Store.Path = undefined;
        const saved_path = world_store.Store.relative(&path, s.editor.name.constSlice()) catch s.editor.name.constSlice();
        if (looks_failed) |err| {
            s.editor.say("Saved {s}; saving looks failed: {s}", .{ saved_path, @errorName(err) });
            return false;
        }
        s.editor.say("Saved {s}", .{saved_path});
        return true;
    }

    fn startPlaytest(s: *Session, renderer: *lighting.Renderer, area: *arena.Arena) void {
        s.playFrom(renderer, area, s.editor.orbit.target);
    }

    fn playFrom(s: *Session, renderer: *lighting.Renderer, area: *arena.Arena, target: V) void {
        if (!s.flushEditor(renderer, area)) return;
        area.loadPlayableWithRecipes(&s.editor.map, target, s.draft.generators) catch |err| {
            if (err == error.BlockedStart) return s.editor.say("Choose open ground to playtest", .{});
            return s.editor.say("Can't playtest: {s}", .{@errorName(err)});
        };
        renderer.resetMapEffects();
        area.applyTrunks(s.draft.generators);
        s.look.setIsolated(false);
        s.beginRun(renderer);
        s.playtest_phase = driver.startPhase(s.playtest_phase, area);
        s.playtest = driver.freshGame(s.playtest_phase, area);
        driver.restoreStartingCharacter(&s.playtest.?, driver.initialCharacter(s.editor.name.constSlice()));
        driver.startScript(&s.playtest.?, &s.editor.map, area);
    }

    fn beginRun(s: *Session, renderer: *lighting.Renderer) void {
        renderer.scene = null;
        s.playtest_phase = editor_view.day_phase;
        s.driver = .{};
    }

    pub fn playtestRoot(s: *const Session) *const world.World {
        return if (s.fight) |fight| &fight.map else &s.editor.map;
    }

    fn startFight(s: *Session, kind: foe_kind.Kind, renderer: *lighting.Renderer, area: *arena.Arena) !void {
        try s.cancelInteraction();
        if (!s.flushEditor(renderer, area)) return;
        const fight = if (s.look.isolated)
            try Fight.create(kind, null)
        else
            try Fight.create(kind, s.editor.firstPlacement());
        errdefer fight.destroy();
        try fight.park(renderer, area);
        errdefer fight.unpark(renderer, area);
        _ = try lighting.Renderer.loadPlayableMap(renderer, &fight.map, .{ .recipes = s.draft.generators }, area);
        s.fight = fight;
        s.playtest = .{};
        s.resetFight(renderer, area);
    }

    fn resetFight(s: *Session, renderer: *lighting.Renderer, area: *arena.Arena) void {
        s.beginRun(renderer);
        s.fight.?.reset(&s.playtest.?, area);
        renderer.tracks.reset();
    }

    fn endPlaytest(s: *Session, renderer: *lighting.Renderer, dt: f32, area: *arena.Arena) !void {
        if (s.fight) |fight| fight.unpark(renderer, area);
        if (s.travel.visits.items.len > 0) {
            try s.view.rebuildMap(&s.editor, renderer, area);
        } else _ = try s.view.loadLayout(&s.editor.map, s.editor.groundNow(), area, .sync);
        renderer.dropCachedShadows();
        s.playtest.?.deinit();
        s.playtest = null;
        if (s.fight) |fight| fight.destroy();
        s.fight = null;
        s.character = null;
        s.travel.deinit();
        try s.view.frame(&s.editor, renderer, s.draft, dt, area);
    }

    pub fn openFixture(s: *Session, renderer: *lighting.Renderer, looks: Looks, kind: placement.Kind, area: *arena.Arena) !placement.Placement {
        var map = try map_bundle.loadBundled(map_bundle.fixture_map);
        defer map.deinit();
        try s.enter(&map, map_bundle.fixture_map, renderer, looks, area, false);
        return s.selectFixture(kind) orelse error.FixtureMissingKind;
    }

    pub fn focusFixture(s: *Session, kind: placement.Kind, distance: f32, missing: anyerror) !void {
        _ = s.selectFixture(kind) orelse return missing;
        s.editor.orbit.dist = distance;
        s.followSelection();
    }

    fn selectFixture(s: *Session, kind: placement.Kind) ?placement.Placement {
        const e = &s.editor;
        const p = e.map.placements.items[editor.firstOfKind(e.map.placements.items, kind) orelse return null];
        e.select(p.id, false);
        e.focus();
        return p;
    }

    pub fn drawFixture(s: *Session, renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, area: *arena.Arena) !void {
        try s.view.frame(&s.editor, renderer, s.draft, driver.frame_dt, area);
        try s.draw(renderer, viewer, font, &.{}, .{ .performance = true }, area);
        if (s.sky_preview_error) |err| return err;
    }

    pub fn shootFixture(s: *Session, renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, area: *arena.Arena, comptime name: []const u8) !void {
        rl.beginDrawing();
        defer rl.endDrawing();
        try s.drawFixture(renderer, viewer, font, area);
        try capture_image.saveScreen(name);
    }

    fn syncSelection(s: *Session) void {
        if (s.look.isolated) {
            s.followed = null;
        } else if (s.editor.lead() != s.followed) s.followSelection();
    }

    pub fn followSelection(s: *Session) void {
        s.followed = s.editor.lead();
        const first = s.followed orelse return;
        if (first == editor.start_id) return s.look.selectModel(.hero);
        const p = s.editor.map.get(first) orelse return;
        s.look.selectModel(.of(p.kind));
    }

    pub fn update(s: *Session, renderer: *lighting.Renderer, store: *looks_store.Store, saved: *Looks, viewer: *Viewer, size: rl.Vector2, dt: f32, frame: controls.Frame, filter: *const retro.Settings, area: *arena.Arena) !bool {
        s.tip_dt = dt;
        s.tip_pointer = if (frame.menu.mouse_down or frame.menu.mouse_pressed or frame.wheel != 0 or frame.right_mouse.down) null else frame.pointer;
        if (s.playtest != null and s.panel.prompt == null) {
            const g = &s.playtest.?;
            const root = s.playtestRoot();
            if (s.fight != null and s.travel.busy()) {
                if (s.travel.curtain.step(dt)) s.resetFight(renderer, area);
                s.driver.pause(g);
                return false;
            }
            if (s.travel.step(g, dt, s.playtest_phase, root, s.editor.name.constSlice(), s.editor.store, renderer, area) or
                play_view.advanceModal(g, s.travel.map(root), &s.shelf.library, frame, size, dt, .{ .overlays = s.character == null }, area))
            {
                s.driver.pause(g);
                return false;
            }
            if (s.character) |*panel| {
                if (panel.update(g, frame, size, filter, dt)) {
                    s.character = null;
                } else if (panel.runsSeated(g)) {
                    s.travel.runSeated(&s.driver, g, s.playtest_phase, dt, root, area);
                }
                return false;
            }
            const tome = frame.menu.tome or frame.menu.help;
            if (g.atCrystal() or tome) {
                s.character = .open(if (g.atCrystal()) .crystal else .stats);
                s.driver.pause(g);
                return false;
            }
            if (frame.menu.pause) {
                try s.endPlaytest(renderer, dt, area);
                return false;
            }
            if (frame.restart and g.canRise()) {
                if (s.fight != null) {
                    s.resetFight(renderer, area);
                    return false;
                }
                s.travel.rise(g, s.playtest_phase, root, renderer, area);
                s.driver = .{};
                return false;
            }
            if (s.travel.run(&s.driver, g, &s.playtest_phase, dt, frame.input, frame.advance, root, area) == .renewed) renderer.tracks.reset();
            return false;
        }
        s.editor.fadeMessage(dt);
        const menu_input = frame.menu;
        const prompt_was_open = s.panel.prompt != null;
        const context = Context{ .renderer = renderer, .store = store, .saved = saved, .viewer = viewer };
        if (menu_input.mouse_pressed and !prompt_was_open and s.covered() and !s.asking()) {
            if (editor_panel.workspaceAt(editor_ui.view(size).toView(frame.pointer))) |to| {
                try s.head(to);
                try s.view.frame(&s.editor, renderer, s.draft, dt, area);
                return false;
            }
        }
        defer s.followRoute();
        if (s.soundDesk()) |studio| {
            studio.update(frame, size, dt);
            if (studio.quit) {
                studio.quit = false;
                s.quit = try s.requestQuit(saved.*);
            }
            if (!s.quit) try s.view.frame(&s.editor, renderer, s.draft, dt, area);
            return false;
        }
        if (s.portraits.open and !prompt_was_open) {
            switch (s.portraits.update(&s.shelf, frame, size, dt)) {
                .none => {},
                .quit => s.quit = try s.requestQuit(saved.*),
            }
            if (!s.quit) try s.view.frame(&s.editor, renderer, s.draft, dt, area);
            return false;
        }
        if (s.script.open and !prompt_was_open) {
            switch (try s.script.update(&s.editor, &s.draft, frame, size, dt)) {
                .none => {},
                .portrait => |ref| s.portraits.show(&s.shelf.library, ref),
                .save => _ = try s.handle(.{ .save = .{} }, context, area),
                .playtest => {
                    s.startPlaytest(renderer, area);
                    if (s.playtest == null) s.script.open = false;
                },
            }
            if (s.playtest == null) try s.view.frame(&s.editor, renderer, s.draft, dt, area);
            return false;
        }
        if (menu_input.mouse_pressed) {
            try s.tool.endWheel(&s.editor);
            try s.editor.bankLooks();
        }
        const was_adjusting_liquid = s.panel.adjustingLiquid();
        const before_draft: ?Looks = if (was_adjusting_liquid or s.look.isolated or menu_input.mouse_pressed) s.draft else null;
        const playtest_save_as = s.playtest != null and s.panel.prompt != null and s.panel.prompt.? == .new;
        const request = try s.panel.update(&s.editor, &s.look, &s.draft, frame, size, dt, area);
        const look_changed = before_draft != null and !std.meta.eql(before_draft.?, s.draft);
        if (look_changed) s.editor.changeLooks(before_draft.?, s.draft);
        if (was_adjusting_liquid and !s.panel.adjustingLiquid()) try s.editor.bankLooks();
        if (try s.handle(request, context, area)) return true;
        if (playtest_save_as and request == .save and !s.editor.dirty() and !s.quit) try s.endPlaytest(renderer, dt, area);
        if (s.playtest != null or s.quit) return false;
        const view = editor_ui.view(size);
        const modal = prompt_was_open or s.panel.prompt != null;
        if (!modal) {
            const in = editor_input.Input.sample(s.editor.orbit.camera(), s.view.filter(filter).*, frame, size, s.panel.overUi(view, frame.pointer), dt);
            if (s.look.isolated) {
                if (in.escape or menu_input.back or in.has(.isolate)) {
                    s.look.setIsolated(false);
                } else if (editor_tool.sessionKey(in)) |r| {
                    if (try s.handle(r, context, area)) return true;
                } else if (in.has(.undo) or in.has(.redo)) {
                    if (try s.editor.stepHistory(.{ .undo = in.has(.undo), .redo = in.has(.redo) })) |looks| s.draft = looks;
                } else {
                    s.look.orbitIsolated(menu_input, in.pan, view.toView(frame.pointer), view, dt);
                    viewer.animate(s.look.model, s.look.clip, dt);
                }
            } else switch (try s.tool.update(&s.editor, in)) {
                .none => {},
                .looks => |after| s.draft = after,
                .preview => s.view.preview = !s.view.preview,
                .menu => |m| s.panel.openPrompt(.{ .menu = m }),
                .area => |edit| s.panel.openPrompt(.{ .area = .{
                    .edit = edit,
                    .title = edit.initialTitle(&s.editor.map),
                } }),
                .session => |r| if (try s.handle(r, context, area)) return true,
            }
        }
        s.syncSelection();
        s.look_idle = if (look_changed) 0 else s.look_idle + dt;
        if (!s.look.dragging() and !s.panel.adjustingLiquid() and s.look_idle > editor.settle_seconds) try s.editor.bankLooks();
        if (s.playtest == null) try s.view.frame(&s.editor, renderer, s.draft, dt, area);
        return false;
    }

    fn isolate(s: *Session, viewer: *Viewer) !void {
        try s.look.settle(&s.editor);
        s.panel.tab = .look;
        s.look.setIsolated(true);
        viewer.reset(s.look.clip);
    }

    const Context = struct { renderer: *lighting.Renderer, store: *looks_store.Store, saved: *Looks, viewer: *Viewer };

    fn handle(s: *Session, request: editor_panel.Request, c: Context, area: *arena.Arena) !bool {
        switch (request) {
            .none, .opened, .renamed, .fight => {},
            .workspace => {},
            .save, .save_as, .leave, .transition, .discard, .playtest, .play_here, .isolate => try s.finishGesture(),
        }
        switch (request) {
            .none => {},
            .opened => try s.rememberMap(),
            .renamed => |rename| {
                s.renamed_map = rename;
                try s.rememberMap();
            },
            .save_as => s.askMapName(.{}, null),
            .leave => return s.proceed(.leave, area),
            .save => |req| {
                if (try s.save(c.store, c.saved, req)) {
                    if (req.then) |dest| return s.proceed(dest, area);
                } else if (req.then != null and req.then.? == .quit and s.panel.prompt == null) {
                    s.panel.openPrompt(.{ .unsaved = .quit });
                }
            },
            .playtest => s.startPlaytest(c.renderer, area),
            .fight => |kind| try s.startFight(kind, c.renderer, area),
            .play_here => |target| s.playFrom(c.renderer, area, target),
            .workspace => |to| try s.head(to),
            .isolate => try s.isolate(c.viewer),
            .transition => |dest| {
                const dirty = if (dest.includesLooks()) s.unsaved(c.saved.*) else s.editor.dirty();
                if (dirty) {
                    s.panel.openPrompt(.{ .unsaved = dest });
                } else if (dest == .leave) {
                    s.panel.openPrompt(.leave);
                } else return s.proceed(dest, area);
            },
            .discard => |dest| {
                if (dest == .leave) try s.discard(c.saved.*);
                return s.proceed(dest, area);
            },
        }
        return false;
    }

    fn proceed(s: *Session, destination: editor_panel.Destination, area: *arena.Arena) !bool {
        switch (destination) {
            .leave => {
                s.view.dropBake();
                s.look.setIsolated(false);
                return true;
            },
            .quit => s.quit = true,
            .new, .open => s.panel.chooseMap(&s.editor, destination),
            .placement => |target| {
                target.open(&s.editor, area) catch |err| {
                    s.editor.say("Could not open placement ({s})", .{@errorName(err)});
                    return false;
                };
                try s.rememberMap();
                target.focus(&s.editor, &s.panel);
                s.followSelection();
            },
        }
        return false;
    }

    fn soundDesk(s: *const Session) ?*editor_sounds.Desk {
        const studio = s.studio orelse return null;
        return if (studio.open) studio else null;
    }

    fn workspace(s: *const Session) Workspace {
        if (s.soundDesk() != null) return .sounds;
        if (s.portraits.open) return .portraits;
        return if (s.script.open) .script else .map;
    }

    pub fn covered(s: *const Session) bool {
        return s.workspace() != .map;
    }

    fn asking(s: *const Session) bool {
        return switch (s.workspace()) {
            .map => false,
            .script => s.script.modal() != null or s.script.preview != null,
            .portraits => s.portraits.modal() != null,
            .sounds => s.soundDesk().?.asking(),
        };
    }

    fn head(s: *Session, to: Workspace) !void {
        try s.cancelInteraction();
        if (to == .sounds and s.studio == null) s.studio = try editor_sounds.Desk.create(&s.sounds);
        s.advance(to);
    }

    fn advance(s: *Session, to: Workspace) void {
        s.route = null;
        while (s.workspace() != to) {
            const at = s.workspace();
            switch (at) {
                .map => {
                    switch (to) {
                        .map => unreachable,
                        .script => {
                            s.script.shelf = &s.shelf;
                            s.script.show(&s.editor);
                        },
                        .portraits => s.portraits.show(&s.shelf.library, null),
                        .sounds => s.studio.?.show(&s.editor),
                    }
                    return;
                },
                .script => s.script.requestClose(&s.editor),
                .portraits => s.portraits.requestClose(&s.shelf),
                .sounds => s.soundDesk().?.requestClose(),
            }
            if (s.workspace() == at) {
                if (s.asking()) s.route = .{ .to = to, .leaving = at };
                return;
            }
        }
    }

    fn followRoute(s: *Session) void {
        const route = s.route orelse return;
        if (s.workspace() == route.leaving) {
            if (!s.asking()) s.route = null;
        } else s.advance(route.to);
    }

    const TipLayer = enum { map, menu, script, picker, hidden };

    fn tipLayer(s: *const Session, pad: bool) TipLayer {
        if (s.playtest != null or pad or s.tip_pointer == null or s.script.preview != null) return .hidden;
        if (s.panel.prompt) |*pr| return switch (pr.*) {
            .menu, .favorite_menu, .item => .menu,
            else => .hidden,
        };
        if (s.soundDesk()) |desk| return if (desk.typing == null and desk.modal == null) .script else .hidden;
        if (s.portraits.open) return if (s.portraits.modal() == null and !s.portraits.finding) .script else .hidden;
        if (!s.script.open) return .map;
        if (s.script.edit != null) return .hidden;
        return switch (s.script.modal() orelse return .script) {
            .deletion => .hidden,
            .picker => .picker,
        };
    }

    pub fn draw(s: *Session, renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, settings: *const retro.Settings, display: hud_play.Display, area: *arena.Arena) !void {
        const pad = display.pad;
        rl.clearBackground(.black);
        const layer = s.tipLayer(pad);
        if (layer != s.tip_layer) s.tooltip = .{};
        s.tip_layer = layer;
        const preview_failed = s.sky_preview_error != null;
        s.sky_preview_error = null;
        if (s.playtest != null) return s.drawPlaytest(renderer, viewer, font, settings, display, area);
        const view = if (layer == .script or layer == .picker) hud.View.screen() else editor_ui.screen();
        var hover = tips.Hover{ .pointer = if (layer == .hidden) null else view.toView(s.tip_pointer.?) };
        var ignored = tips.Hover{};
        // Keep Save accessible after scene errors.
        const scene = s.drawScene(renderer, viewer, settings, area);
        if (s.script.preview == null) {
            const sky = if (s.panel.tab == .object and s.editor.armed == .skybox and s.editor.lead() == null)
                renderer.previewSky(area, s.editor.sky_preview_night) catch |err| missing: {
                    if (!preview_failed) std.log.warn("Skybox preview unavailable ({s})", .{@errorName(err)});
                    s.sky_preview_error = err;
                    break :missing null;
                }
            else
                null;
            s.panel.draw(&s.editor, &s.tool, &s.look, s.draft, font, .{ .pad = pad, .workspace = s.workspace() }, if (layer == .map) &hover else &ignored, sky);
        } else {
            s.panel.drawModal(&s.editor, font);
        }
        if (layer == .menu) s.panel.menuTip(view, &hover);
        if (layer == .script) editor_panel.barTips(&hover, editor_ui.zoom);
        if (s.panel.prompt == null) {
            if (s.soundDesk()) |studio|
                studio.draw(font, pad, &hover)
            else if (s.portraits.open)
                s.portraits.draw(&s.shelf.library, font, viewer, s.draft, pad, &hover)
            else if (s.script.open)
                s.script.draw(&s.editor, font, viewer, s.draft, pad, &hover);
        }
        s.tooltip.draw(&hover, view, s.tip_dt);
        return scene;
    }

    test "the top bar switches workspaces and waits for an unsaved portrait" {
        var s = Session.init(null);
        defer s.deinit();
        try std.testing.expectEqual(Workspace.map, s.workspace());
        try s.head(.script);
        try std.testing.expectEqual(Workspace.script, s.workspace());
        try s.head(.sounds);
        try std.testing.expectEqual(Workspace.sounds, s.workspace());
        try std.testing.expect(!s.script.open);
        try s.head(.portraits);
        try std.testing.expectEqual(Workspace.portraits, s.workspace());

        s.portraits.draft.turn += 5;
        try s.head(.script);
        try std.testing.expectEqual(Workspace.portraits, s.workspace());
        try std.testing.expect(s.asking());
        s.followRoute();
        try std.testing.expect(s.route != null);
        s.portraits.leaving = null;
        s.followRoute();
        try std.testing.expect(s.route == null);
        try std.testing.expectEqual(Workspace.portraits, s.workspace());

        try s.head(.script);
        s.portraits.leaving = null;
        s.portraits.open = false;
        s.followRoute();
        try std.testing.expectEqual(Workspace.script, s.workspace());

        s.portraits.show(&s.shelf.library, null);
        try s.head(.map);
        try std.testing.expectEqual(Workspace.map, s.workspace());
    }

    test "editor tooltip follows only the active panel, context menu or Script picker" {
        var s = Session.init(null);
        defer s.deinit();
        try std.testing.expect(s.tipLayer(false) == .hidden);
        s.tip_pointer = .init(32, 52);
        try std.testing.expect(s.tipLayer(false) == .map);
        try std.testing.expect(s.tipLayer(true) == .hidden);
        s.panel.openPrompt(.{ .menu = .{ .screen = s.tip_pointer.?, .at = null } });
        try std.testing.expect(s.tipLayer(false) == .menu);
        s.panel.openPrompt(.{ .item = .{ .id = null, .action = .set_item, .loot = .default } });
        try std.testing.expect(s.tipLayer(false) == .menu);
        s.panel.openPrompt(.leave);
        try std.testing.expect(s.tipLayer(false) == .hidden);
        s.panel.deinit();
        s.portraits.open = true;
        try std.testing.expect(s.tipLayer(false) == .script);
        s.portraits.finding = true;
        try std.testing.expect(s.tipLayer(false) == .hidden);
        s.portraits.open = false;
        s.studio = try editor_sounds.Desk.create(&s.sounds);
        const desk = s.studio.?;
        desk.open = true;
        try std.testing.expect(s.tipLayer(false) == .script);
        desk.typing = .library_search;
        try std.testing.expect(s.tipLayer(false) == .hidden);
        desk.typing = null;
        desk.modal = .shelve;
        try std.testing.expect(s.tipLayer(false) == .hidden);
        desk.open = false;
        s.script.open = true;
        try std.testing.expect(s.tipLayer(false) == .script);
        s.script.picker = .{ .kind = .event };
        try std.testing.expect(s.tipLayer(false) == .picker);
        s.script.picker = null;
        s.script.deletion = 1;
        try std.testing.expect(s.tipLayer(false) == .hidden);
    }

    fn drawPlaytest(s: *Session, renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, settings: *const retro.Settings, display: hud_play.Display, area: *arena.Arena) !void {
        const pad = display.pad;
        const g = &s.playtest.?;
        const camera = cameraFor(g);
        const film = play_view.filmFor(g, settings);
        const phase = driver.mapPhase(s.playtest_phase, area);
        try renderer.draw(g, camera, phase, film, .{ .scene = g.time, .film = @floatCast(rl.getTime()) }, s.draft, area);
        if (s.panel.prompt != null) return;
        if (s.character) |*panel| return panel.draw(font, g, pad, &renderer.passive_board, settings, @floatCast(rl.getTime()));
        try hud_play.draw(font, g, phase, display, camera, film, renderer.hudActors(), .playtest, area, &renderer.death_title);
        try dialogue.drawPlay(g, s.travel.map(s.playtestRoot()), viewer, s.draft, font, pad, &renderer.menu_title);
    }

    fn previewFogDoors(s: *Session) void {
        const sealed = s.panel.tab == .look and s.look.model == .fog_door and s.look.slot == .fog_sealed;
        for (s.view.gates.slice()) |*gate| {
            const mist = gate.mist() orelse continue;
            mist.warmth = if (sealed and s.editor.selected(gate.id)) 1 else 0;
        }
    }

    fn drawScene(s: *Session, renderer: *lighting.Renderer, viewer: *Viewer, settings: *const retro.Settings, area: *arena.Arena) !void {
        if (s.look.isolated) return viewer.draw(s.look.model, s.look.slot, s.look.orbit, s.draft, s.look.shoot_detail);
        const scene = if (renderer.scene) |*scene| scene else return;
        s.previewFogDoors();
        try s.view.outlines.track(&s.editor, s.tool.hover, scene.bridges);
        try s.view.outlines.draft.track(&s.editor, &s.tool);
        scene.overlay = .{ .ctx = s, .draw = drawOverlays };
        defer scene.overlay = null;
        try s.view.draw(renderer, s.editor.orbit.camera(), s.draft, settings, @floatCast(rl.getTime()), area);
    }

    fn drawOverlays(ctx: *const anyopaque) void {
        const s: *const Session = @ptrCast(@alignCast(ctx));
        editor_overlay.drawOverlays(&s.view, &s.editor, &s.tool);
    }
};
