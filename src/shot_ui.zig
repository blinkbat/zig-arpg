const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_names = @import("map_names.zig");
const placement = @import("placement.zig");
const rl = @import("raylib");
const wardrobe = @import("wardrobe.zig");
const arena = @import("arena.zig");
const armor = @import("armor.zig");
const calc = @import("calc.zig");
const play_view = @import("play_view.zig");
const shot_scene = @import("shot_scene.zig");
const capture_image = @import("capture.zig");
const dialog_view = @import("dialog_view.zig");
const driver = @import("driver.zig");
const editor = @import("editor.zig");
const editor_look = @import("editor_look.zig");
const editor_panel = @import("editor_panel.zig");
const fx = @import("fx.zig");
const generation = @import("generation.zig");
const hero_action = @import("hero_action.zig");
const BeltItem = @import("consumables.zig").BeltItem;
const hud = @import("hud.zig");
const hud_equipment = @import("hud_equipment.zig");
const hud_play = @import("hud_play.zig");
const save_notice = @import("save_notice.zig");
const lighting = @import("lighting.zig");
const loot_model = @import("loot.zig");
const menu = @import("menu.zig");
const pick = @import("pick.zig");
const play_camera = @import("play_camera.zig");
const render_target = @import("render_target.zig");
const retro = @import("retro.zig");
const shot_check = @import("shot_check.zig");
const sim = @import("game.zig");
const vision = @import("vision.zig");
const warp_view = @import("warp_view.zig");
const world = @import("world.zig");
const shot_ui = @import("shot_ui.zig");
const progression = @import("progression.zig");
const sim_time = @import("sim_time.zig");
const foe_model = @import("foe.zig");

const v = rl.Vector3.init;

const EditorSession = @import("editor_session.zig").Session;
const Travel = @import("cave_travel.zig").Travel;
const Viewer = @import("hero_view.zig").Viewer;

const Looks = wardrobe.Looks;
fn bowInHand(_: void, g: *const sim.Game) bool {
    return g.held_main.item == .bow and g.held_main.opacity >= 1;
}
const cameraFor = play_view.cameraFor;
const capture = shot_scene.capture;
const draw = play_view.draw;
const editor_shots = std.enums.EnumFieldStruct(wardrobe.Model, ?[]const u8, @as(?[]const u8, null)){
    .arch = "arch-editor.png",
    .hero = "hero-editor.png",
    .floor = "ground-tile-editor.png",
    .bloat = "caustic-bloat-editor.png",
    .fire_imp = "fire-imp-editor.png",
    .mimic = "mimic-editor.png",
    .quayside_scavenger = "quayside-scavenger-editor.png",
    .corruptor = "corruptor-editor.png",
    .fungal_devourer = "fungal-devourer-editor.png",
    .split_morel = "split-morel-editor.png",
    .fungal_warden = "fungal-warden-editor.png",
    .fungal_oaf = "fungal-oaf-editor.png",
    .fungal_ravager = "fungal-ravager-editor.png",
    .fungal_shambler = "fungal-shambler-editor.png",
    .bandit_lord = "bandit-lord-editor.png",
    .bandit_cutthroat = "bandit-cutthroat-editor.png",
    .bandit_crossbowman = "bandit-crossbowman-editor.png",
    .spine_spitter = "spine-spitter-editor.png",
    .twinned_centipede = "twinned-centipede-editor.png",
    .regal_slime = "regal-slime-editor.png",
    .mother_lantern = "mother-lantern-editor.png",
    .larva = "larva-editor.png",
    .great_twinned_toad = "great-twinned-toad-editor.png",
    .bird = "bird-editor.png",
    .rat = "rat-editor.png",
    .dragonfly = "dragonfly-editor.png",
    .jellyfish = "jellyfish-editor.png",
    .squirrel = "squirrel-editor.png",
    .crab = "crab-editor.png",
    .crystalline_bud = "crystalline-bud-editor.png",
};
const equipment_states = [_]shot_ui.EquipmentState{
    .{ .left = .empty, .right = .empty, .spell = null },
    .{ .left = .buckler, .right = .sword, .spell = .firebolt },
    .{ .left = .bow, .right = .mace, .spell = .firebolt, .mana = 0, .flask = .mana },
    .{ .left = .wand, .right = .bow, .spell = .firebolt, .arrows = 0 },
    .{ .left = .staff, .right = .poleaxe, .spell = .firebolt, .flasks = 0 },
    .{ .left = .empty, .right = .spear, .spell = null, .flask = .mana, .flasks = 0 },
};
fn fallenTo(progress: f32, g: *const sim.Game) bool {
    return g.fallProgress() >= progress;
}
const fixtureSpot = shot_scene.fixtureSpot;
fn glintingOrLoosed(_: void, g: *const sim.Game) bool {
    return g.bowGlint() >= 0.9 or g.current.action != .charged_shot;
}
fn idle(_: void, g: *const sim.Game) bool {
    return g.current.action == .idle;
}
const lookFrom = shot_scene.lookFrom;
const menu_frames = 96;
const menu_margin = 8;
const playing = play_view.playing;
fn quickShotLoosed(_: void, g: *const sim.Game) bool {
    return g.shots.len != 0 or g.current.action != .quick_shot;
}
const reloadFixture = shot_scene.reloadFixture;
const restage = shot_scene.restage;
const saveScene = shot_scene.saveScene;
fn slashLanded(_: void, g: *const sim.Game) bool {
    return g.current.action != .swing or g.actionProgress() >= hero_action.light_strike.contact;
}
const waitFor = shot_scene.waitFor;

pub fn saveDialogue(comptime name: []const u8, renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, g: *sim.Game, phase: f32, ui: *const menu.State, fx_time: f32, map: *const world.World, area: *arena.Arena) !void {
    rl.beginDrawing();
    defer rl.endDrawing();
    _ = try draw(renderer, font, g, phase, false, ui, fx_time, .live, area);
    dialog_view.draw(&g.script, &map.script, viewer, looks, font, .{});
    try capture_image.saveScreen(name);
}

pub fn captureDialogue(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.dialogue_fixture);
    defer map.deinit();
    defer reloadFixture(renderer, area);
    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    try session.enterFixture(&map, map_bundle.dialogue_fixture, renderer, looks, area);
    session.editor.resetGameView(render_target.windowAspect());
    session.script.shelf = &session.shelf;
    session.script.show(&session.editor);
    try session.shootFixture(renderer, viewer, font, area, "script-dialogue.png");
    const script_page = &session.script;
    const e = &session.editor;
    try script_page.apply(e, .{ .text = .{ .kind = .prose } });
    const words = &script_page.edit.?.text;
    words.now.anchor = "The stones ".len;
    words.now.cursor = "The stones remember everyone".len;
    try session.shootFixture(renderer, viewer, font, area, "script-typing.png");
    try script_page.apply(e, .{ .pick = .{ .kind = .choice_branch } });
    try session.shootFixture(renderer, viewer, font, area, "script-dropdown.png");
    try script_page.apply(e, .{ .pick = .{ .kind = .choice_flag } });
    script_page.query.text.insert("Met Luido", true);
    try session.shootFixture(renderer, viewer, font, area, "script-new-flag.png");
    try script_page.apply(e, .dismiss);
    script_page.page = .triggers;
    try session.shootFixture(renderer, viewer, font, area, "script-triggers.png");
    session.script.selected = session.editor.map.script.triggers.getLast().id;
    try session.shootFixture(renderer, viewer, font, area, "script-line-trigger.png");
    renderer.scene = null;
    var g = driver.freshGame(vision.noon, area);
    defer g.deinit();
    g.script.tick(&map, 0, 0, true, 0, .{ .hero = &g, .area = area });
    if (!g.script.active) return error.DialogueFixtureDidNotOpen;
    g.script.fade = 0.55;
    inline for (.{ "dialogue-opening.png", "dialogue-options.png", "dialogue-closing.png" }, 0..) |filename, i| {
        if (i == 1) g.script.fade = 1;
        if (i == 2) {
            g.script.choose(&map.script, 1);
            g.script.fade = 0.55;
        }
        try saveDialogue(filename, renderer, viewer, font, looks, &g, vision.noon, &playing(looks), 0, &map, area);
    }
    g.script.openShop(.luido);
    g.script.fade = 1;
    try saveDialogue("shop.png", renderer, viewer, font, looks, &g, vision.noon, &playing(looks), 0, &map, area);
}

pub fn captureBow(renderer: *lighting.Renderer, font: rl.Font, play: menu.State, area: *arena.Arena) !void {
    var g = sim.Game.with(.{ .pos = try fixtureSpot(shot_scene.crowd_spot, area), .face = v(1, 0, 0) }, area);
    defer g.deinit();
    g.clearFoes();
    driver.prime(&g, vision.morning, area);
    g.update(.{ .swap_weapon = true }, area);
    try waitFor(&g, area, {}, bowInHand, error.BowCaptureMissedSwap);
    try capture(renderer, font, &g, vision.morning, play, "bow-equipped.png", area);
    g.update(.{ .attack = true }, area);
    try waitFor(&g, area, {}, quickShotLoosed, error.BowCaptureStuckInQuickShot);
    if (g.shots.len == 0) return error.BowCaptureMissedRelease;
    try capture(renderer, font, &g, vision.morning, play, "bow-quick-shot.png", area);
    try waitFor(&g, area, {}, idle, error.BowCaptureMissedRecovery);
    g.update(.{ .heavy = true }, area);
    try waitFor(&g, area, {}, glintingOrLoosed, error.BowCaptureStuckInCharge);
    if (g.bowGlint() < 0.9) return error.BowCaptureMissedGlint;
    try capture(renderer, font, &g, vision.morning, play, "bow-charged-twinkle.png", area);
}

pub fn captureProgression(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var g = sim.Game.with(.{ .pos = try fixtureSpot(shot_scene.crowd_spot, area), .face = v(1, 0, 0) }, area);
    defer g.deinit();
    g.clearFoes();
    var character = progression.Character{ .fragments = 75, .memorized = .firebolt };
    character.loadout.put(.right, 0, .staff);
    const path = [_]progression.NodeId{
        .strength,  .vitality,      .fortitude,    .hardy,      .mending,
        .dexterity, .endurance,     .sure_footed,  .light_step, .open_stride,
        .tumble,    .quickstep,     .soft_landing, .slipstream, .intelligence,
        .luck,      .living_vessel, .conservation, .font,       .deep_well,
        .channel,   .economy,       .wellspring,
    };
    character.tree.unspent = path.len + 1;
    for (path) |id| if (!character.tree.allocate(id)) return error.ProgressionFixture;
    g.restoreCharacter(character);
    driver.prime(&g, vision.morning, area);
    var ui = playing(looks);
    ui.screen = .character;
    ui.character.opacity = 1;
    try capture(renderer, font, &g, vision.morning, ui, "tome-stats.png", area);
    @import("game_fixture.zig").seatedAtCrystal(&g);
    ui.character.page = .crystal;
    try capture(renderer, font, &g, vision.morning, ui, "crystal-menu.png", area);
    try shot_scene.captureDevice(renderer, font, &g, vision.morning, ui, true, "crystal-menu-controller.png", area);
    inline for (.{ "crystal-saving-in.png", "crystal-saving.png", "crystal-saving-out.png" }, [_]f32{ hud.ui_fade / 2, 0.45, save_notice.SaveNotice.duration - hud.ui_fade / 2 }) |name, elapsed| {
        var notice = save_notice.SaveNotice{};
        notice.saved();
        notice.advance(elapsed);
        rl.beginDrawing();
        defer rl.endDrawing();
        _ = try draw(renderer, font, &g, vision.morning, false, &ui, g.time, .live, area);
        notice.draw(font, &g, &ui);
        try capture_image.saveScreen(name);
    }
    {
        var notice = save_notice.SaveNotice{};
        notice.saved();
        notice.advance(0.45);
        const play = playing(looks);
        rl.beginDrawing();
        defer rl.endDrawing();
        _ = try draw(renderer, font, &g, vision.morning, false, &play, g.time, .live, area);
        notice.draw(font, &g, &play);
        try capture_image.saveScreen("play-saving.png");
    }
    ui.character.page = .spells;
    ui.character.openSpellPicker(g.traveler.scrolls, .firebolt);
    try capture(renderer, font, &g, vision.morning, ui, "crystal-memory.png", area);
    ui.character.memory_pick = false;
    ui.character.page = .flasks;
    try capture(renderer, font, &g, vision.morning, ui, "crystal-flasks.png", area);
    ui.character.page = .passives;
    ui.character.focus = .mending;
    try capture(renderer, font, &g, vision.morning, ui, "progression-tree.png", area);
    ui.character.focus = .dexterity_mastery;
    inline for ([_]f32{ 0.5, 1 }, [_][]const u8{ "progression-confirm-fading.png", "progression-confirm.png" }) |opacity, name| {
        ui.character.purchase = .open(.dexterity_mastery, &g);
        ui.character.purchase.?.opacity = opacity;
        try capture(renderer, font, &g, vision.morning, ui, name, area);
    }
    ui.character.purchase = null;
    ui.character.lens = .fit();
    ui.character.focus = .wellspring;
    try capture(renderer, font, &g, vision.morning, ui, "progression-fit.png", area);
    ui.character.lens = .{};
    ui.character.lens.centerOn(.wellspring);
    ui.character.lens.zoom = 2.10;
    try capture(renderer, font, &g, vision.morning, ui, "progression-capstone.png", area);
    ui.character.lens = .{};
    ui.character.lens.magnify(2.10, .init(155, 337));
    ui.character.lens.pan(.init(-95, 60));
    try capture(renderer, font, &g, vision.morning, ui, "progression-zoom.png", area);
    ui.character.lens = .fit();
    ui.character.focus = .archmage;
    try capture(renderer, font, &g, vision.morning, ui, "progression-planned.png", area);
    g.resting = null;
    ui.character.page = .equipment;
    try capture(renderer, font, &g, vision.morning, ui, "progression-equipment.png", area);
    ui.character.gear.pick = ui.character.gear.itemIndex(&g, .wand) orelse return error.ProgressionFixture;
    try shot_scene.captureDevice(renderer, font, &g, vision.morning, ui, true, "progression-equipment-picker.png", area);
    ui.character.gear = .{ .slot = progression.Loadout.slots.len };
    try capture(renderer, font, &g, vision.morning, ui, "progression-equipment-armor-missing.png", area);
    g.traveler.outfit = .every_piece;
    for (std.enums.values(armor.Piece)) |piece| g.traveler.outfit.wear(piece.slot(), piece);
    try capture(renderer, font, &g, vision.morning, ui, "progression-equipment-armor.png", area);
    ui.character.gear = .{ .slot = progression.Loadout.slots.len + 1, .pick = 0 };
    try shot_scene.captureDevice(renderer, font, &g, vision.morning, ui, true, "progression-equipment-armor-picker.png", area);
    var rings = @import("rings.zig").Rings.every_ring;
    for ([_]@import("rings.zig").Ring{ .copper_band, .clouded_glass_ring, .duelists_ring, .mourners_ring }, 0..) |ring, slot| rings.wear(slot, ring);
    g.traveler.editRings(rings);
    const first_ring = @import("equipment_view.zig").first_ring;
    ui.character.gear = .{ .slot = first_ring + 3 };
    try capture(renderer, font, &g, vision.morning, ui, "progression-equipment-rings.png", area);
    inline for (comptime std.enums.values(@import("rings.zig").Ring)) |ring| {
        ui.character.gear = .{ .slot = first_ring, .pick = @intFromEnum(ring) };
        try shot_scene.captureDevice(renderer, font, &g, vision.morning, ui, false, "progression-equipment-ring-" ++ @tagName(ring) ++ ".png", area);
    }
    inline for (.{ progression.Item.flame_bow, progression.Item.barbed_hookshot, progression.Item.moth_lantern }) |item| {
        ui.character.gear = .{ .slot = 2 };
        ui.character.gear.pick = ui.character.gear.itemIndex(&g, item) orelse return error.ProgressionFixture;
        try capture(renderer, font, &g, vision.morning, ui, "progression-equipment-" ++ @tagName(item) ++ ".png", area);
    }
    ui.character.gear = .{ .slot = 1 };
    try capture(renderer, font, &g, vision.morning, ui, "progression-equipment-bow.png", area);
    ui.screen = .playing;
    g.update(.{ .attack = true }, area);
    try shot_scene.waitFor(&g, area, {}, struct {
        fn cast(_: void, scene: *const sim.Game) bool {
            return scene.firebolts.len != 0;
        }
    }.cast, error.ProgressionFixture);
    try capture(renderer, font, &g, vision.morning, ui, "progression-firebolt.png", area);
    g.firebolts.len = 0;
    inline for ([_]hero_action.Weapon{ .mace, .poleaxe }, [_][]const u8{ "progression-mace.png", "progression-poleaxe.png" }) |item, name| {
        character.loadout.put(.right, 0, item);
        g.restoreCharacter(character);
        g.start(.heavy);
        g.current.timer = g.current.duration * 0.44;
        try capture(renderer, font, &g, vision.morning, ui, name, area);
    }
}

// An empty store excludes user maps from the overview.
pub fn captureWarp(font: rl.Font) !void {
    const folder = ".zig-cache/warp-shot-store";
    var root = try std.fs.cwd().makeOpenPath(folder, .{});
    defer root.close();
    const name = map_bundle.startingName() orelse return error.NoStartingMap;
    var map = try map_bundle.loadBundled(name);
    defer map.deinit();
    const ground = try arena.terrain.Ground.create();
    defer ground.destroy();
    ground.buildEditorSurface(&map);
    inline for (.{ false, true }, .{ "warp-map.png", "warp-map-pad.png" }) |pad, shot_name| {
        var w = try warp_view.Warp.open(name, name, &map, ground, .{ map.start.x, map.start.z }, .{ .root = root }, pad);
        defer w.deinit();
        if (pad) w.zoom = 3;
        rl.beginDrawing();
        defer rl.endDrawing();
        rl.clearBackground(.black);
        w.draw(font, pad);
        try capture_image.saveScreen(shot_name);
    }
}

pub fn captureSounds(font: rl.Font) !void {
    const sounds = @import("editor_sounds.zig");
    const files = @import("sound_project.zig");
    const bank_mod = @import("sound_bank.zig");
    const mix = @import("sound_mix.zig");
    const folder = ".zig-cache/sound-shot-store";
    try std.fs.cwd().deleteTree(folder);
    var root = try std.fs.cwd().makeOpenPath(folder, .{});
    defer root.close();
    var bank = bank_mod.Bank{ .root = root };
    defer bank.deinit();
    const desk = try sounds.Desk.create(&bank);
    defer desk.destroy();
    const Theme = @import("sound_theme.zig").Theme;
    const Sample = struct { []const u8, Theme };
    const parry = bank_mod.cueKey(.parry);
    for ([_]Sample{
        .{ "Axe norse sword blade on blade 1 - Still North", .blades },
        .{ "Cannon 2 - rubberduck bangs", .explosions },
        .{ "Punch heavy 1 - Kenney impact", .body_hits },
        .{ "Punch heavy 2 - Kenney impact", .body_hits },
        .{ "Stones 1 - rubberduck RPG", .stone_hits },
    }) |sample| {
        const name, const theme = sample;
        const data = try mix.alloc.alloc(f32, mix.rate / 2);
        for (data, 0..) |*value, i| value.* = @sin(mix.float(i) * 0.09) * @exp(-mix.float(i) / 4000);
        var p = files.Project{};
        defer p.deinit();
        try p.addOwned(data, 0, 0);
        p.state.name = try mix.Name.fromSlice(name);
        p.theme = theme;
        try p.save(root, false);
        for ([_]bank_mod.Key{ parry, bank_mod.foeKey(.pib, .hurt) }) |key| try bank.change(p.id, p.state.name, data, key);
    }
    try bank.change(1, try mix.Name.fromSlice("Greeting"), &.{0.5}, bank_mod.lineKey("cellar", 4));
    @import("sound_actions.zig").gather(&desk.events, "", &.{}, &bank);
    try desk.library.scan(root);
    const Page = enum { actions, foes, sound, effects, more, presets, picker, layers, layer, master, library, silent };
    inline for (comptime std.enums.values(Page)) |page| {
        switch (page) {
            .actions => {},
            .foes => desk.filter = .{ .group = .foes },
            .sound => {
                try desk.pick(for (desk.events.constSlice()) |action| {
                    if (bank_mod.sameEvent(action.key.items(), parry.items())) break action;
                } else return error.MissingParryAction);
            },
            .effects => {
                const style = &desk.project.state.blocks.slice()[0].style;
                style.* = .{ .pitch = -5, .stretch = 140, .bass = 4, .reverb = 35, .fade_out = 120 };
                desk.opened = .{ .effect = .reverb };
                desk.revealing = true;
            },
            .more => desk.menu = .block,
            .presets => desk.menu = .presets,
            .picker => desk.menu = .effects,
            .layers => {
                desk.menu = null;
                const first = desk.project.state.blocks.constSlice()[0];
                for (1..4) |i| {
                    var extra = first;
                    extra.track = @intCast(i);
                    extra.at = @intCast(i * mix.rate / 5);
                    extra.style = .{ .speed = 70 + 20 * mix.float(i) };
                    try desk.project.addBlock(null, extra);
                }
                desk.project.state.lanes[1].gain = -6;
                desk.project.state.lanes[2].mute = true;
                desk.project.state.gain = 2;
                desk.selected = 1;
                desk.track = 1;
                desk.kept = .initEmpty();
                desk.opened = .trim;
                desk.revealing = true;
                desk.span = mix.rate * 2;
            },
            .layer => desk.scope = .layer,
            .master => desk.scope = .sound,
            .library => {
                desk.browsing = .layer;
                desk.place = .{ .theme = .body_hits };
            },
            .silent => {
                desk.browsing = null;
                desk.project.state = desk.project.saved;
                try desk.pick(for (desk.events.constSlice()) |action| {
                    if (bank.variations(action.key.items()).len == 0) break action;
                } else return error.MissingSilentAction);
            },
        }
        rl.beginDrawing();
        defer rl.endDrawing();
        rl.clearBackground(.black);
        var hover = @import("editor_tip.zig").Hover{};
        desk.draw(font, false, &hover);
        try capture_image.saveScreen("sounds-" ++ @tagName(page) ++ ".png");
    }
}

pub fn captureCoordinates(renderer: *lighting.Renderer, font: rl.Font, play: menu.State, area: *arena.Arena) !void {
    var map = try map_bundle.loadBundled(map_bundle.fixture_map);
    defer map.deinit();
    const index = editor.firstOfKind(map.placements.items, .tree) orelse return error.FixtureMissingTree;
    const tree = map.placements.items[index];
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.pos = area.grounded(shot_scene.infront(tree.x, tree.z));
    driver.prime(&g, vision.morning, area);
    rl.beginDrawing();
    defer rl.endDrawing();
    _ = try draw(renderer, font, &g, vision.morning, false, &play, 0, .live, area);
    const camera = cameraFor(&g);
    const ground = area.groundMap();
    const x = g.pos.x + 2;
    const z = g.pos.z - 1;
    const spot = v(x, ground.surfaceY(x, z), z);
    const size = render_target.windowPixels();
    const marker = play.filter.projectWorld(spot, camera, size);
    const hit = pick.mapGroundHit(play.filter.rayAt(camera, marker, size), ground) orelse return error.CoordinateMarkerMissed;
    if (rl.math.vector3Distance(hit, spot) > 0.03) return error.CoordinateMarkerMismatch;
    const crown = pick.placementBound(ground.seat(tree)).center;
    const pointer = play.filter.projectWorld(crown, camera, size);
    const selected = @import("debug_view.zig").draw(font, .play, map_bundle.fixture_map, map.placements.items, g.pos, camera, &play.filter, area, pointer, 1);
    if (selected != index) return error.WrongTreeLabel;
    try capture_image.saveScreen("debug-coordinates.png");
}

pub fn captureMenuMotion(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var g = sim.Game.fresh(area);
    defer g.deinit();
    driver.prime(&g, vision.morning, area);
    const ui = menu.State{ .looks = looks };
    const view = hud.View.screen();
    const head = hud.outset(menu.headFrame(view), menu_margin);
    const crop = view.toPixels(head);
    var sheet = capture_image.Sheet.init(menu_frames, 8, @intFromFloat(crop.width), @intFromFloat(crop.height));
    defer sheet.deinit();
    try capture(renderer, font, &g, vision.morning, .{ .screen = .debug, .debug_row = .filter, .looks = looks }, "debug-menu.png", area);
    for (0..menu_frames) |i| {
        rl.beginDrawing();
        defer rl.endDrawing();
        const seconds = @as(f32, @floatFromInt(i)) / 12;
        _ = try draw(renderer, font, &g, vision.morning, false, &ui, seconds, if (i == 0) .freeze else .reuse, area);
        try sheet.addScreen(crop, i);
    }
    try sheet.save("menu-motion.png");
}

pub fn captureMapEditor(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    const arch = try session.openFixture(renderer, looks, .arch, area);
    const e = &session.editor;
    e.orbit.dist = 16;
    e.armed = .{ .kind = .tree };
    e.rollGhost(arch.x + 3, arch.z + 2);
    inline for (.{ .{ editor_panel.Tab.object, "map-editor.png" }, .{ editor_panel.Tab.look, "map-editor-look.png" } }) |shot| {
        session.panel.tab = shot[0];
        session.followSelection();
        try session.shootFixture(renderer, viewer, font, area, shot[1]);
    }
    for (e.map.placements.items) |p| {
        if (p.id == arch.id) continue;
        e.select(p.id, true);
        break;
    }
    session.panel.tab = .object;
    try session.shootFixture(renderer, viewer, font, area, "editor-group.png");

    e.select(arch.id, false);
    var cells = std.ArrayListUnmanaged(arena.terrain.CellId){};
    defer cells.deinit(std.heap.page_allocator);
    var box = arena.terrain.Window.around(arch.x, arch.z, 3, 2).cells();
    while (box.next()) |c| try cells.append(std.heap.page_allocator, @intCast(c));
    try e.selectCells(cells.items);
    try session.shootFixture(renderer, viewer, font, area, "editor-terrain-selection.png");

    e.deselect();
    session.panel.favorites = true;
    try session.shootFixture(renderer, viewer, font, area, "editor-favorites-empty.png");
    var willow = placement.Placement{ .kind = .tree, .x = 0, .z = 0, .yaw = 40, .scale = 1.1, .seed = 71, .style = .{ .tree = .{ .crown = .weeping } } };
    willow.tailoring.at(.leaves).set.insert(.red);
    willow.tailoring.at(.leaves).values.red = 210;
    try e.favorites.add("Autumn willow", willow);
    try e.favorites.add("Tall gateway beside the flooded northern quarry road", arch);
    for (0..18) |i| {
        var name: [16]u8 = undefined;
        try e.favorites.add(try std.fmt.bufPrint(&name, "Rock {d}", .{i + 1}), .{ .kind = .rock, .x = 0, .z = 0, .seed = i });
    }
    e.arm(.{ .favorite = 0 });
    e.rollGhost(arch.x + 3, arch.z + 2);
    try session.shootFixture(renderer, viewer, font, area, "editor-favorites.png");
    session.panel.prompt = .{ .favorite_name = .{ .target = .{ .add = arch.id }, .name = map_names.boundedName("Autumn Willow"), .failure = error.FavoriteNameInUse } };
    try session.shootFixture(renderer, viewer, font, area, "editor-favorite-name.png");
    session.panel.prompt = .{ .favorite_menu = .{ .screen = .init(150, 330), .index = 2 } };
    try session.shootFixture(renderer, viewer, font, area, "editor-favorite-menu.png");

    const ItemPick = @import("editor_prompt.zig").ItemPick;
    var contents = ItemPick{ .id = null, .action = .set_contents, .loot = .{ .counts = .{ .bow = 1, .arrows = 12, .moss_ring = 1 } } };
    contents.initial = contents.loot;
    session.panel.openPrompt(.{ .item = contents });
    const picker = &session.panel.prompt.?.item;
    try picker.add(.{ .item = .sword, .id = 1, .kind = .chest, .map = map_names.boundedName("test_cave"), .x = 6, .z = -3 });
    try picker.add(.{ .item = .sword, .id = 2, .kind = .cracked_fragment, .x = -1, .z = -2 });
    try picker.add(.{ .item = .arrows, .id = 2, .kind = .cracked_fragment, .x = -1, .z = -2 });
    picker.selected = .sword;
    const view = @import("editor_ui.zig").screen();
    const tipped = [_]struct { @import("map_items.zig").Item, []const u8 }{ .{ .sword, "editor-loot-sword.png" }, .{ .mourners_ring, "editor-loot-ring.png" } };
    inline for (tipped) |shot| {
        const row = ItemPick.itemButton(ItemPick.box(view), @intFromEnum(shot[0]));
        session.tooltip = .{};
        session.tip_pointer = .init((row.x + 20) * view.scale, (row.y + row.height / 2) * view.scale);
        session.tip_dt = 0.6;
        try session.shootFixture(renderer, viewer, font, area, shot[1]);
        if (session.tooltip.alpha != 1) return error.MissingLootTip;
    }
    session.tip_pointer = null;
    session.tooltip = .{};
    picker.loot.note = try .of("Prisoner's Diary", sample_note);
    try session.shootFixture(renderer, viewer, font, area, "editor-loot-note.png");
    picker.writing = try .open(picker.loot.note);
    try session.shootFixture(renderer, viewer, font, area, "editor-note.png");
    picker.dropWriter();
    picker.writing = try .open(null);
    try session.shootFixture(renderer, viewer, font, area, "editor-note-empty.png");
    session.panel.closePrompt();
    session.panel.favorites = false;
    session.look.selectModel(.floor);
    e.arm(.map_options);
    try e.beginGesture();
    var header = e.header();
    header.climate = .showers;
    header.options = .{ .weather = .acid_rain, .night_weather = .moonbeams, .cycle = .fixed, .hour = 17 };
    e.applyHeader(header);
    try e.endGesture();
    try session.shootFixture(renderer, viewer, font, area, "editor-map-options.png");
    if (session.view.phase != vision.phaseAtHour(17) or !std.meta.eql(area.mapOptions(), header.options)) return error.MapOptionsPreviewMismatch;
    header.options = .{ .weather = .fog, .weather_strength = .heavy, .night_weather = .custom, .weather_cycle = .{ .shares = .{ .fair = 30, .light_fog = 30, .heavy_fog = 25, .storm = 15 } } };
    try e.beginGesture();
    e.applyHeader(header);
    try e.endGesture();
    e.weather_page = true;
    inline for (.{ .day, .night }) |mode| {
        e.weather_preview.mode = mode;
        try session.shootFixture(renderer, viewer, font, area, "editor-weather-" ++ @tagName(mode) ++ ".png");
        if (!@import("editor_weather.zig").previewing(e)) return error.MissingWeatherPreview;
    }
    e.weather_preview.mode = .off;
    e.weather_page = false;
}

pub fn captureCombatTips(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var g = driver.freshGame(vision.noon, area);
    defer g.deinit();
    g.clearFoes();
    const play = playing(looks);
    inline for (.{ "keyboard", "controller" }, 0..) |device, i| {
        inline for (.{ "found", "left", "right" }, 0..) |state, j| {
            g.traveler.tips.sword = .{ .active = true, .opacity = 1, .hand = if (j == 0) null else if (j == 1) .left else .right };
            try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, i == 1, "sword-" ++ state ++ "-" ++ device ++ ".png", area);
        }
        g.traveler.tips.sword = .{};
        inline for (.{ "bow", "buckler", "empty_flask" }) |item| {
            const tip = &@field(g.traveler.tips, item);
            tip.* = .{ .active = true, .opacity = 1 };
            try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, i == 1, item ++ "-found-" ++ device ++ ".png", area);
            tip.* = .{};
        }
    }
    g.traveler.tips.dodge = .{ .seen = true, .active = true, .opacity = 1 };
    inline for (.{ "dodge-keyboard.png", "dodge-controller.png" }, 0..) |name, i| try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, i == 1, name, area);
    g.traveler.tips.dodge = .{};
    g.traveler.hp = g.traveler.stats.maxHp() / 2;
    try selectFlask(&g, .life);
    g.traveler.tips.damage = .{ .seen = true, .active = true, .opacity = 1 };
    try capture(renderer, font, &g, vision.noon, play, "damage-life-flask.png", area);
    try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, true, "damage-life-flask-controller.png", area);
    try selectFlask(&g, .mana);
    try capture(renderer, font, &g, vision.noon, play, "damage-switch-flask.png", area);
    try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, true, "damage-switch-flask-controller.png", area);
    g.traveler.tips.damage = .{};
    try selectFlask(&g, .life);
    g.traveler.fragments = std.math.maxInt(u16);
    g.script.prompt_ready = true;
    try g.traveler.loot_notices.toasts.append(.init(.cracked_fragment, 0));
    try g.traveler.loot_notices.toasts.append(.init(.arrows, 0));
    g.advanceNotices(1);
    try capture(renderer, font, &g, vision.noon, play, "hud-loot-keyboard.png", area);
    try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, true, "hud-loot-controller.png", area);
    try g.traveler.loot_notices.popups.append(.init(.sword, 0));
    try capture(renderer, font, &g, vision.noon, play, "hud-loot-banner.png", area);
    try shot_scene.captureDevice(renderer, font, &g, vision.noon, play, true, "hud-loot-banner-controller.png", area);
    try captureDrink(renderer, &g, looks, area);
    g.update(.{ .use_item = true }, area);
    try shot_scene.waitForDrink(&g, area, 0.5);
    const eye = g.pos.add(v(2.5, 1.9, 4));
    const camera = lookFrom(eye, g.pos.add(v(0, 1.1, 0)), 2.4);
    try saveScene(renderer, &g, camera, looks, area, "drinking-life-flask.png");
    g.motion.look_up = 0.5;
    try saveScene(renderer, &g, camera, looks, area, "drinking-looking-up.png");
}

const drink_stages = [_]f32{ 0.06, 0.14, 0.24, 0.32, 0.45, 0.60, 0.76, 0.84, 0.94 };

test "drink capture reaches every stage and ignores other actions" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = driver.freshGame(vision.noon, area);
    defer g.deinit();
    g.clearFoes();
    g.traveler.hp = g.traveler.stats.maxHp() / 2;
    try selectFlask(&g, .life);
    g.update(.{ .use_item = true }, area);
    for (drink_stages) |stage| try shot_scene.waitForDrink(&g, area, stage);
    g.current.action = .stagger;
    try std.testing.expectError(error.DrinkStageMissed, shot_scene.waitForDrink(&g, area, drink_stages[0]));
}

fn captureDrink(renderer: *lighting.Renderer, source: *const sim.Game, looks: Looks, area: *arena.Arena) !void {
    var g = try source.clone();
    defer g.deinit();
    g.face = v(0.8, 0, 0.6);
    g.update(.{ .use_item = true }, area);
    var close = capture_image.Sheet.init(drink_stages.len, 3, 420, 420);
    defer close.deinit();
    var play = capture_image.Sheet.init(drink_stages.len, 3, 420, 420);
    defer play.deinit();
    const eye = g.pos.add(g.face.scale(4)).add(calc.rightXZ(g.face).scale(2.5)).add(v(0, 1.9, 0));
    for (drink_stages, 0..) |stage, i| {
        try shot_scene.waitForDrink(&g, area, stage);
        try shot_scene.sceneTile(&close, i, renderer, &g, lookFrom(eye, g.pos.add(v(0, 1.0, 0)), 2.6), vision.noon, g.time, looks, area);
        try shot_scene.heroTile(&play, i, renderer, &g, looks, area);
    }
    try close.save("drinking-stages.png");
    try play.save("drinking-stages-play.png");
}

fn selectFlask(g: *sim.Game, flask: BeltItem) !void {
    const belt = &g.traveler.belt;
    if (belt.slotOf(flask) == null) belt.add(flask);
    belt.index = @intCast(belt.slotOf(flask) orelse return error.MissingFlask);
}

pub const EquipmentState = struct {
    left: progression.Item,
    right: progression.Item,
    spell: ?progression.Spell,
    mana: f32 = 1,
    flask: BeltItem = .life,
    flasks: u8 = 3,
    arrows: u8 = 24,
};

pub fn captureEquipmentStates(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var g = sim.Game.with(.{}, area);
    defer g.deinit();
    g.clearFoes();
    driver.prime(&g, vision.noon, area);
    const ui = playing(looks);
    const h: f32 = @floatFromInt(rl.getScreenHeight());
    const cross = hud_equipment.equipmentArea(h);
    const crop = rl.Rectangle.init(0, cross.y - cross.x, cross.width + 2 * cross.x, h - cross.y + cross.x);
    var sheet = capture_image.Sheet.init(equipment_states.len + 1, 4, @intFromFloat(crop.width), @intFromFloat(crop.height));
    defer sheet.deinit();
    for (equipment_states ++ [_]EquipmentState{equipment_states[1]}, 0..) |state, i| {
        var loadout = progression.Loadout.unarmed;
        loadout.put(.left, 0, state.left);
        loadout.put(.right, 0, state.right);
        g.editLoadout(loadout);
        g.traveler.memorized = state.spell;
        try selectFlask(&g, state.flask);
        g.traveler.life_flasks = state.flasks;
        g.traveler.mana_flasks = state.flasks;
        g.traveler.arrows = state.arrows;
        const swapping = i == equipment_states.len;
        if (swapping) g.editLoadout(.{ .left = .{ .bow, .empty }, .right = .{ .staff, .empty } });
        for (0..sim_time.ticksOf(if (swapping) 0.04 else 0.5)) |_| g.update(.{}, area);
        g.traveler.mana = state.mana * g.traveler.stats.maxMana();
        hud_play.resetTransitions();
        rl.beginDrawing();
        defer rl.endDrawing();
        _ = try draw(renderer, font, &g, vision.noon, false, &ui, g.time, .live, area);
        try sheet.addScreen(crop, i);
    }
    try sheet.save("hud-equipment-states.png");
}

pub fn captureEquipmentHud(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    try captureEquipmentStates(renderer, font, looks, area);
    var g = sim.Game.with(.{ .loadout = progression.Loadout{ .left = .{ .bow, .empty } }, .memorized = .firebolt }, area);
    defer g.deinit();
    g.clearFoes();
    g.traveler.fragments = 120;
    g.traveler.arrows = 24;
    g.time = 1;
    var toast = loot_model.LootNotices.Entry.init(.cracked_fragment, 0);
    toast.count = 3;
    try g.traveler.loot_notices.toasts.append(toast);
    try g.traveler.loot_notices.toasts.append(.init(.sword, 0.25));
    g.advanceNotices(1);
    const ui = playing(looks);
    inline for ([_]bool{ false, true }, [_]f32{ vision.noon, vision.midnight }, [_][:0]const u8{ "hud-equipment-keyboard.png", "hud-equipment-controller.png" }) |pad, phase, name| {
        driver.prime(&g, phase, area);
        rl.beginDrawing();
        defer rl.endDrawing();
        _ = try draw(renderer, font, &g, phase, pad, &ui, g.time, .live, area);
        try capture_image.saveScreen(name);
        if (!pad) {
            g.editLoadout(.{});
            try selectFlask(&g, .mana);
            for (0..sim_time.ticksOf(0.4)) |_| g.update(.{}, area);
        }
    }
    g.feel.stamina_flash = sim.stamina_flash_time * 0.65;
    g.feel.mana_flash = g.feel.stamina_flash;
    try capture(renderer, font, &g, vision.noon, ui, "hud-resource-flash.png", area);
    g.feel = .{};
    g.foes[0] = .spawn(.pib, g.pos.add(v(1.6, 0, 1.2)));
    g.target = .{ .foe = 0 };
    driver.prime(&g, vision.noon, area);
    hud_play.resetTransitions();
    for ([_]bool{ false, true }) |spent| {
        if (spent) {
            g.time += 0.1;
            g.traveler.hp = g.traveler.stats.maxHp() * 3 / 5;
            g.traveler.stamina = 0.35 * g.traveler.stats.maxStamina();
            g.traveler.mana = 0.3 * g.traveler.stats.maxMana();
            g.foes[0].hp /= 3;
        }
        rl.beginDrawing();
        defer rl.endDrawing();
        _ = try draw(renderer, font, &g, vision.noon, false, &ui, g.time, .live, area);
        if (spent) try capture_image.saveScreen("hud-spent-shadows.png");
    }
}

pub fn captureCurtain(renderer: *lighting.Renderer, font: rl.Font, g: *const sim.Game, play: menu.State, travel: *const Travel, comptime name: []const u8, area: *arena.Arena) !void {
    rl.beginDrawing();
    defer rl.endDrawing();
    _ = try draw(renderer, font, g, vision.noon, false, &play, g.time, .live, area);
    travel.draw(font);
    try capture_image.saveScreen(name);
}

pub fn capturePlayerDeath(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    const presets = [_]retro.Filter{ .original, .vhs };
    const falls = [_]f32{ 0.075, 0.17, 0.7, 1 };
    const frames = 1 + falls.len + 2;
    var sheet = capture_image.Sheet.init(presets.len * frames, frames, 480, 270);
    defer sheet.deinit();
    for (presets, 0..) |preset, row| {
        var play = shot_scene.unmetered(looks);
        play.filter.selectPreset(preset);
        var g = sim.Game.fresh(area);
        defer g.deinit();
        g.clearFoes();
        g.vision.revealAll();
        driver.prime(&g, vision.noon, area);
        for (0..frames) |col| {
            switch (col) {
                0 => {},
                1...falls.len => {
                    g.traveler.hp = 0;
                    g.state = .dead;
                    try waitFor(&g, area, falls[col - 1], fallenTo, error.DeathCaptureMissedFall);
                },
                falls.len + 1 => {
                    g.rise(area);
                    g.clearFoes();
                    for (0..sim_time.ticksOf(0.075)) |_| g.update(.{}, area);
                },
                else => for (0..sim_time.ticksOf(0.15)) |_| g.update(.{}, area),
            }
            rl.beginDrawing();
            defer rl.endDrawing();
            _ = try draw(renderer, font, &g, vision.noon, false, &play, 0, .live, area);
            try sheet.addScreen(null, row * frames + col);
        }
    }
    try sheet.save("player-death.png");
}

pub fn captureEditors(viewer: *Viewer, font: rl.Font, looks: Looks) !void {
    const models = std.enums.values(wardrobe.Model);
    var sheet = capture_image.Sheet.thumbnails(models.len);
    defer sheet.deinit();
    var model_ui = editor_look.Look{ .isolated = true };
    const draft = looks;
    for (models, 0..) |model, i| {
        model_ui.selectModel(model);
        rl.beginDrawing();
        defer rl.endDrawing();
        try viewer.draw(model, model_ui.slot, model_ui.orbit, draft, model_ui.shoot_detail);
        editor_panel.drawLook(&model_ui, draft, font);
        {
            const frame = try capture_image.readScreen();
            defer rl.unloadImage(frame);
            switch (model) {
                inline else => |m| if (comptime @field(editor_shots, @tagName(m))) |name| try capture_image.saveImage(frame, name),
            }
            sheet.addImage(frame, null, i);
        }
        if (model == .tree) {
            model_ui.slot = .leaves;
            inline for (.{ .{ editor_look.Panel.texture, "material-texture.png" }, .{ editor_look.Panel.variation, "material-variation.png" } }) |shot| {
                model_ui.selectPanel(shot[0]);
                try viewer.draw(model, model_ui.slot, model_ui.orbit, draft, false);
                editor_panel.drawLook(&model_ui, draft, font);
                try capture_image.saveScreen(shot[1]);
            }
            model_ui.selectPanel(.color);
        }
        // Use a responsive test dye since authored colors can be gray or have zero contrast.
        const preview = shot_check.PreviewProbe{ .viewer = viewer, .model = model, .orbit = model_ui.orbit };
        if (model == .floor) {
            try shot_check.checkFloorPatterns(preview);
            for (model.parts()) |part| {
                var tile = preview;
                tile.part = part;
                const normal = try tile.hash(.{});
                if (normal == try tile.hash(shot_check.PartEdit.invert_red.apply(part).?)) return error.InactivePreviewPart;
                const other: wardrobe.Part = if (part == .moss) .dirt else .moss;
                if (normal != try tile.hash(shot_check.PartEdit.invert_red.apply(other).?)) return error.UnselectedPreviewPart;
            }
            continue;
        }
        const normal = try preview.hash(.{});
        if (normal != try preview.hash(.{})) return error.UnstablePreview;
        try shot_check.expectPartsRespond(preview, model, normal, .vary, "Variation", error.InactiveVariation);
        try shot_check.expectPartsRespond(preview, model, normal, .invert_red, "Preview dye", error.InactivePreviewPart);
    }
    try sheet.save("model-editor.png");
}

pub fn captureGenerators(viewer: *Viewer, font: rl.Font, looks: Looks) !void {
    const Model = wardrobe.Model;
    const canopy = generation.Tree{ .branching = .whorled, .leaf_shape = .fan, .arrangement = .whorled, .crown = .spreading };
    const samples = [_]struct { model: Model, detail: bool = false, recipes: generation.Recipes }{
        .{ .model = .tree, .recipes = .{ .tree = canopy } },
        .{ .model = .tree, .detail = true, .recipes = .{ .tree = canopy } },
        .{ .model = .tree, .detail = true, .recipes = .{ .tree = .{ .leaf_shape = .lobed, .arrangement = .opposite } } },
        .{ .model = .tree, .detail = true, .recipes = .{ .tree = .{ .leaf_shape = .lance, .arrangement = .alternate, .crown = .weeping } } },
        .{ .model = .snag, .recipes = .{ .snag = .{ .crown = .splintered, .limbs = .reaching, .trunk = .leaning, .roots = .buttressed } } },
        .{ .model = .fungal_snag, .recipes = .{ .fungal_snag = .{ .spread = .engulfed, .caps = .crowded, .trunk = .leaning } } },
        .{ .model = .grass, .recipes = .{ .grass = .{ .tuft = .clumps, .blade = .broad, .bend = .arching, .arrangement = .swept } } },
        .{ .model = .flowers, .recipes = .{ .flowers = .{ .petal_shape = .pointed, .bloom_size = .large } } },
        .{ .model = .flowers, .recipes = .{ .flowers = .{ .petal_shape = .rounded, .bloom_size = .large } } },
        .{ .model = .flowers, .recipes = .{ .flowers = .{ .petal_shape = .notched, .bloom_size = .large } } },
        .{ .model = .mother_lantern, .recipes = .{} },
        .{ .model = .mother_lantern, .recipes = .{ .mother_lantern = .{ .neck = .craning, .head = .heavy, .antennae = .lush, .legs = .massive, .claws = .heavy, .tail = .ringed, .bulbs = .swollen, .wear = .ruined, .seed_variation = 7 } } },
        .{ .model = .mother_lantern, .recipes = .{ .mother_lantern = .{ .neck = .short, .head = .narrow, .antennae = .sparse, .legs = .spindly, .claws = .slender, .tail = .gaunt, .bulbs = .smooth, .wear = .worn, .seed_variation = 3 } } },
    };
    var sheet = capture_image.Sheet.thumbnails(samples.len);
    defer sheet.deinit();
    var model_ui = editor_look.Look{ .isolated = true };
    var draft = looks;
    for (samples, 0..) |sample, i| {
        model_ui.selectModel(sample.model);
        model_ui.selectGenerator();
        model_ui.shoot_detail = sample.detail;
        model_ui.orbit.pitch = if (sample.detail) editor_look.leaf_spray_pitch else 0.26;
        draft.generators = sample.recipes;
        rl.beginDrawing();
        defer rl.endDrawing();
        try viewer.draw(sample.model, model_ui.slot, model_ui.orbit, draft, sample.detail);
        editor_panel.drawLook(&model_ui, draft, font);
        try sheet.addScreen(null, i);
    }
    try sheet.save("model-generators.png");
}

const sample_note = "Day 1. They took my boots and left me the pen. I count that a fair trade.\n\n" ++
    "Day 9. Rain through the grate again. The keeper hums when he thinks nobody is awake.\n\n" ++
    "Day 23. " ++ "The wall by the cot is softer than it was. " ** 30 ++ "\n\nDay 24. Quiet.";

pub fn captureItems(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.traveler.fragments = 140;
    g.traveler.pouch.counts = .{ .cracked_fragment = 12, .chipped_fragment = 5, .balanced_fragment = 3, .prismatic_fragment = 1 };
    driver.prime(&g, vision.morning, area);
    var ui = playing(looks);
    ui.screen = .character;
    ui.character.opacity = 1;
    ui.character.page = .items;
    const items = &ui.character.items;
    try capture(renderer, font, &g, vision.morning, ui, "items.png", area);
    items.menu = .{ .item = .cracked_fragment, .most = 12, .row = 1, .opacity = 1 };
    try capture(renderer, font, &g, vision.morning, ui, "items-menu.png", area);
    items.amount = .{ .item = .cracked_fragment, .count = 5, .most = 12, .purse = 140, .opacity = 1 };
    try shot_scene.captureDevice(renderer, font, &g, vision.morning, ui, true, "items-amount.png", area);
    items.amount.?.opacity = 0.5;
    items.menu.?.opacity = 0.5;
    items.spent = .{ .stack = .{ .item = .cracked_fragment, .count = 12 }, .opacity = 0.5 };
    g.traveler.pouch = .{};
    try capture(renderer, font, &g, vision.morning, ui, "items-spent-fading.png", area);
    ui.character.items = .{};
    try capture(renderer, font, &g, vision.morning, ui, "items-empty.png", area);
    const Note = @import("notes.zig").Note;
    g.traveler.pouch.counts.cracked_fragment = 12;
    const diary = try Note.of("Prisoner's Diary", sample_note);
    const longest = try Note.of("W" ** @import("notes.zig").max_title, "");
    for ([_]Note{ try .of("Frayed Note", "Do not follow the bell."), diary, longest }) |note| _ = g.traveler.notes.collect(note);
    try items.selectEntry(&g, .{ .note = diary });
    try capture(renderer, font, &g, vision.morning, ui, "items-notes.png", area);
    try items.selectEntry(&g, .{ .note = longest });
    try capture(renderer, font, &g, vision.morning, ui, "items-note-long-title.png", area);
    try items.selectEntry(&g, .{ .note = diary });
    items.reading = .{ .note = diary, .opacity = 1 };
    try capture(renderer, font, &g, vision.morning, ui, "items-note-reading.png", area);
    items.reading.?.first = 3;
    items.reading.?.opacity = 0.5;
    try shot_scene.captureDevice(renderer, font, &g, vision.morning, ui, true, "items-note-fading.png", area);
    items.reading = null;
    var name: [16]u8 = undefined;
    for (0..40) |i| _ = g.traveler.notes.collect(try .of(try std.fmt.bufPrint(&name, "Page {d}", .{i + 1}), ""));
    items.index = 30;
    items.update(&g, .{}, .init(0, 0), .init(0, 0));
    try capture(renderer, font, &g, vision.morning, ui, "items-notes-scrolled.png", area);
    items.* = .{};
    g.traveler.loot_notices = .{};
    g.traveler.loot_notices.gainNote(diary);
    g.advanceNotices(1);
    ui.screen = .playing;
    try capture(renderer, font, &g, vision.morning, ui, "hud-loot-note.png", area);
    g.traveler.loot_notices = .{};
    g.traveler.loot_notices.gainNote(longest);
    g.advanceNotices(1);
    try capture(renderer, font, &g, vision.morning, ui, "hud-loot-note-long-title.png", area);
    g.traveler.loot_notices = .{};
    g.traveler.loot_notices.gainFoe(.pib, .new);
    g.traveler.loot_notices.gainFoe(.great_twinned_toad, .updated);
    g.advanceNotices(1);
    try capture(renderer, font, &g, vision.morning, ui, "hud-bestiary-toasts.png", area);
    ui.screen = .character;
    ui.character.page = .bestiary;
    try capture(renderer, font, &g, vision.morning, ui, "bestiary-empty.png", area);
    g.traveler.bestiary.slain.pib = 1;
    try capture(renderer, font, &g, vision.morning, ui, "bestiary-first-kill.png", area);
    inline for (std.meta.fields(@TypeOf(g.traveler.bestiary.slain))) |field| @field(g.traveler.bestiary.slain, field.name) = 400;
    ui.character.bestiary = .{ .index = 9, .first = 4 };
    try capture(renderer, font, &g, vision.morning, ui, "bestiary-full.png", area);
    ui.character.page = .equipment;
    ui.character.gear = .{};
    ui.character.gear.pick = ui.character.gear.itemIndex(&g, .mace) orelse return error.ProgressionFixture;
    try capture(renderer, font, &g, vision.morning, ui, "equipment-grid.png", area);
    ui.character.gear.motion.crossing = 0.5;
    try capture(renderer, font, &g, vision.morning, ui, "equipment-grid-crossing.png", area);
}

pub fn captureMenus(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    var g = sim.Game.fresh(area);
    defer g.deinit();
    try capture(renderer, font, &g, vision.morning, .{ .looks = looks }, "menu.png", area);
    var ui = menu.State{ .looks = looks, .screen = .paused, .selected = .debug, .filter = retro.Settings.fromPreset(.crt) };
    var fade = play_view.MenuFade{};
    defer fade.deinit();
    area.applyTrunks(looks.generators);
    driver.prime(&g, vision.late_night, area);
    hud_play.resetTransitions();
    inline for (.{ "pause-in.png", "pause.png", "pause-out.png", "pause-resumed.png" }, 0..) |name, i| {
        rl.beginDrawing();
        defer rl.endDrawing();
        if (i == 2) ui.screen = .playing;
        const opening = fade.begin(.from(&ui));
        _ = try draw(renderer, font, &g, vision.late_night, false, &ui, g.time, if (opening) .{ .opening = &fade } else .live, area);
        fade.finish(hud.ui_fade / 2);
        if (i == 1) {
            for ([_]?rl.RenderTexture2D{ fade.outgoing.target, fade.latest.target }) |snapshot| {
                const target = snapshot orelse return error.MissingMenuSnapshot;
                if (target.texture.id == 0 or target.depth.id != 0) return error.InvalidMenuSnapshot;
            }
        }
        try capture_image.saveScreen(name);
    }
    try capture(renderer, font, &g, vision.morning, .{ .looks = looks, .screen = .filters, .filter = retro.Settings.fromPreset(.default) }, "filters.png", area);
    try capture(renderer, font, &g, vision.morning, .{ .looks = looks, .screen = .options, .options = .{ .volume = 0.6 } }, "options.png", area);
    try capture(renderer, font, &g, vision.late_night, .{ .looks = looks, .screen = .controls, .return_to = .paused }, "controls.png", area);
}

pub fn capturePlayScenes(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, play: menu.State, area: *arena.Arena) !void {
    const slime = try shot_scene.fixtureSpawn(.slime, area);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    var scene = try g.clone();
    defer scene.deinit();
    scene.traveler.stamina = 0;
    scene.update(.{ .attack = true }, area);
    try capture(renderer, font, &scene, vision.morning, play, "stamina-denied.png", area);
    restage(&scene, try g.clone());
    scene.update(.{ .toggle_lock = true }, area);
    for (0..45) |_| scene.update(.{ .move = v(-1, 0, 0) }, area);
    try capture(renderer, font, &scene, vision.morning, play, "lock-on.png", area);
    restage(&scene, try g.clone());
    scene.update(.{ .attack = true, .aim = v(1, 0, 0) }, area);
    try waitFor(&scene, area, {}, slashLanded, error.SlashCaptureStuckInSwing);
    try capture(renderer, font, &scene, vision.morning, play, "slash.png", area);
    restage(&scene, try g.clone());
    scene.pos = v(0, 0, 0);
    scene.foes[slime].pos = v(4.84, 0, 0);
    try capture(renderer, font, &scene, vision.midnight, play, "lantern-edge-night.png", area);
    var explored = sim.Game.with(.{ .pos = try fixtureSpot(v(1.4, 0, -4.6), area) }, area);
    defer explored.deinit();
    explored.vision.reveal(v(0, 0, -10), area);
    try capture(renderer, font, &explored, vision.midnight, play, "fog-of-war.png", area);
    var lens = play;
    lens.filter = .{};
    lens.filter.set(.depth_blur, 0.8);
    lens.filter.set(.bloom, 0.75);
    lens.filter.set(.vignette, 0.45);
    try capture(renderer, font, &scene, vision.afternoon, lens, "lens.png", area);
    restage(&scene, sim.Game.with(.{ .pos = try fixtureSpot(v(6.8, 0, 2.2), area) }, area));
    for (0..18) |_| scene.update(.{ .move = v(-0.55, 0, 0.75) }, area);
    try capture(renderer, font, &scene, vision.morning, play, "hero-in-game.png", area);
    restage(&scene, sim.Game.with(.{ .pos = try fixtureSpot(shot_scene.grove_view, area) }, area));
    scene.clearFoes();
    try capture(renderer, font, &scene, vision.morning, play, "grove.png", area);
    var edited = play;
    edited.looks.generators = .{
        .tree = .{ .branching = .opposite_pairs, .leaf_shape = .lobed, .arrangement = .opposite, .crown = .spreading },
        .grass = .{ .tuft = .clumps, .bend = .arching },
        .snag = .{ .trunk = .leaning, .crown = .splintered },
    };
    try capture(renderer, font, &scene, vision.morning, edited, "grove-edited.png", area);
    restage(&scene, sim.Game.fresh(area));
    scene.clearFoes();
    const attacker = &scene.foes[0];
    attacker.* = .spawn(.pib, v(1.2, 0, 2.5));
    attacker.state = .windup;
    attacker.timer = 0.22;
    attacker.face = calc.dirXZ(attacker.pos, scene.pos);
    const walker = &scene.foes[1];
    walker.* = .spawn(.pib, v(-1.6, 0, 2.6));
    walker.stride = 0.9;
    walker.face = v(0.6, 0, 0.8);
    try capture(renderer, font, &scene, vision.morning, play, "pib.png", area);
    restage(&scene, sim.Game.fresh(area));
    scene.clearFoes();
    scene.foes[0] = .spawn(.slime, v(1.2, 0, 2.3));
    scene.foes[0].face = calc.dirXZ(scene.foes[0].pos, scene.pos);
    scene.foes[0].state = .windup;
    scene.foes[0].timer = 0.25;
    scene.foes[1] = .spawn(.slime_half, v(-1.5, 0, 2.6));
    scene.foes[1].state = .chase;
    scene.foes[1].stride = 1.4;
    scene.foes[1].face = v(0.6, 0, 0.8);
    scene.foes[2] = .spawn(.slime_quarter, v(-0.4, 0, 1.7));
    scene.traveler.ailments.poison = .{ .remaining = 2, .tuning = foe_model.tuning(.slime_quarter).poison.? };
    for (0..6) |_| scene.fx.burst(.spore, scene.foes[0].pos, calc.zero, 1, 0.2);
    scene.fx.burst(.goo, scene.foes[2].pos, v(1, 0, 0), 6, 0.6);
    try capture(renderer, font, &scene, vision.morning, play, "slime.png", area);
    const splash_at = scene.foes[2].pos;
    for ([_]fx.Kind{ .goo, .mud, .blood, .violet_spore }, 0..) |kind, row| for (0..6) |i| {
        const k: f32 = @floatFromInt(i);
        scene.fx.particles[row * 6 + i] = .{
            .kind = kind,
            .pos = v(splash_at.x - 0.9 + 0.36 * k, splash_at.y + 0.35 + 0.3 * @as(f32, @floatFromInt(row)), splash_at.z + 0.6),
            .velocity = v(0.8 * k, 1.5 - 0.6 * k, 0.3),
            .size = if (kind == .violet_spore) 0.05 else 0.16,
            .life = 0.8,
            .max_life = 1,
            .seed = 1.3 * k + 0.7 * @as(f32, @floatFromInt(row)),
        };
    };
    scene.vision.revealAll();
    var splash_camera = play_camera.at(splash_at, 3);
    splash_camera.target.y += 0.5;
    try saveScene(renderer, &scene, splash_camera, looks, area, "slime-particles.png");
    const arch = try shot_scene.firstRuin(.arch, false, area);
    restage(&scene, sim.Game.with(.{ .pos = v(arch.x - arch.w + 0.3, 0, arch.z - arch.d - 0.45) }, area));
    scene.clearFoes();
    try capture(renderer, font, &scene, vision.morning, play, "hidden-hero.png", area);
    const broken_arch = try shot_scene.firstRuin(.arch, true, area);
    scene.pos = v(broken_arch.x, 0, broken_arch.z + 2.5);
    try capture(renderer, font, &scene, vision.noon, play, "broken-arch.png", area);
    const trunk = try shot_scene.firstTree(false, area);
    scene.pos = v(trunk.x, 0, trunk.z + 2.5);
    try capture(renderer, font, &scene, vision.noon, play, "trunk-blocker.png", area);
    inline for (comptime std.enums.values(retro.Filter)) |preset| {
        const suffix = switch (preset) {
            .original => "day",
            .game_boy => "game-boy",
            .hard_pixel => "hard-pixel",
            else => @tagName(preset),
        };
        try capture(renderer, font, &g, vision.morning, .{ .looks = looks, .screen = .playing, .filter = retro.Settings.fromPreset(preset) }, "filter-" ++ suffix ++ ".png", area);
    }
    try capture(renderer, font, &g, vision.late_night, play, "night.png", area);
    const duel = struct {
        fn stage(game: *sim.Game, foe: usize) void {
            game.pos = v(-0.5, 0, 0.9);
            game.foes[foe].pos = v(0.5, 0, 0);
        }
    };
    duel.stage(&g, slime);
    const aim = calc.dirXZ(g.pos, g.foes[slime].pos);
    g.update(.{ .heavy = true, .aim = aim }, area);
    for (0..120) |_| {
        g.update(.{ .aim = aim }, area);
        if (g.foes[slime].hp < g.foes[slime].max_hp) break;
    }
    if (g.foes[slime].hp == g.foes[slime].max_hp) return error.HeavyCaptureMissed;
    for (0..5) |_| g.update(.{}, area);
    try capture(renderer, font, &g, vision.afternoon, play, "heavy-impact.png", area);

    restage(&g, sim.Game.fresh(area));
    duel.stage(&g, slime);
    for (0..150) |_| {
        const incoming = g.foes[slime].state == .windup and g.foes[slime].timer < 0.08;
        g.update(.{ .aim = calc.dirXZ(g.pos, g.foes[slime].pos), .parry = incoming and g.current.action == .idle }, area);
        if (g.feel.feedback == .parry) break;
    }
    if (g.feel.feedback != .parry) return error.ParryCaptureMissed;
    for (0..9) |_| g.update(.{}, area);
    try capture(renderer, font, &g, vision.evening, play, "parry.png", area);
}
