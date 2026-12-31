const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const capture_image = @import("capture.zig");
const dialog_view = @import("dialog_view.zig");
const driver = @import("driver.zig");
const EditorSession = @import("editor_session.zig").Session;
const lighting = @import("lighting.zig");
const map_bundle = @import("map_bundle.zig");
const Mood = @import("expression.zig").Mood;
const portraits = @import("portraits.zig");
const render_target = @import("render_target.zig");
const retro = @import("retro.zig");
const shot_scene = @import("shot_scene.zig");
const shot_ui = @import("shot_ui.zig");
const ui = @import("editor_ui.zig");
const vision = @import("vision.zig");
const Viewer = @import("hero_view.zig").Viewer;
const Looks = @import("wardrobe.zig").Looks;
const R = rl.Rectangle.init;

const Shown = struct { figure: portraits.Figure, name: [:0]const u8, style: portraits.Style };

pub fn capture(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    try captureSheets(viewer, font, looks);
    var map = try map_bundle.loadBundled(map_bundle.dialogue_fixture);
    defer map.deinit();
    defer shot_scene.reloadFixture(renderer, area);
    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    const library = viewer.library;
    defer viewer.library = library;
    viewer.library = &session.shelf.library;
    try session.enterFixture(&map, map_bundle.dialogue_fixture, renderer, looks, area);
    session.editor.resetGameView(render_target.windowAspect());

    const shelf = &session.shelf.library;
    var mad = portraits.Style{ .turn = 14, .zoom = 118, .background_top = 0x8a4638, .background_bottom = 0x2b1420 };
    mad.putMood(.angry);
    var happy = portraits.Style{ .turn = -20 };
    happy.putMood(.happy);
    const angry = try shelf.add(.pib, "mad", mad);
    _ = try shelf.add(.pib, "happy", happy);
    const speaker = try shelf.addSpeaker("Gatekeeper", .{ .figure = .pib });
    const line = &session.editor.map.script.lines.items[0];
    line.saved_speaker = .{ .id = speaker, .portrait = .line };
    angry.store(line);

    session.script.shelf = &session.shelf;
    session.script.show(&session.editor);
    try session.shootFixture(renderer, viewer, font, area, "script-saved-speaker.png");
    session.script.page = .speakers;
    session.script.selected = speaker;
    try session.shootFixture(renderer, viewer, font, area, "script-speakers.png");

    inline for (comptime std.enums.values(@TypeOf(session.portraits.tab))) |tab| {
        session.portraits.show(shelf, angry);
        session.portraits.tab = tab;
        if (tab == .filter) session.portraits.draft.filter = portraits.presetFilter(.crt);
        try session.shootFixture(renderer, viewer, font, area, "portraits-" ++ @tagName(tab) ++ ".png");
    }

    renderer.scene = null;
    var g = driver.freshGame(vision.noon, area);
    defer g.deinit();
    const edited = &session.editor.map;
    g.script.tick(edited, 0, 0, true, 0, .{ .hero = &g, .area = area });
    if (!g.script.active) return error.DialogueFixtureDidNotOpen;
    g.script.fade = 1;
    try shot_ui.saveDialogue("dialogue-saved-speaker.png", renderer, viewer, font, looks, &g, vision.noon, &@import("play_view.zig").playing(looks), 0, edited, area);
}

fn captureSheets(viewer: *Viewer, font: rl.Font, looks: Looks) !void {
    var figures = std.BoundedArray(Shown, std.enums.values(portraits.Figure).len){};
    for (std.enums.values(portraits.Figure)) |figure| if (figure != .none) figures.appendAssumeCapacity(.{ .figure = figure, .name = portraits.figureName(figure), .style = .{} });
    try saveSheet("portrait-figures.png", viewer, font, looks, figures.constSlice(), 6);

    const faces = [_]portraits.Figure{ .pib, .luido, .wunda, .hero };
    comptime {
        const covered = std.EnumSet(portraits.Figure).initMany(&faces);
        std.debug.assert(covered.count() == faces.len);
        for (std.enums.values(portraits.Figure)) |figure| {
            if (covered.contains(figure) != portraits.features(figure).mouth) @compileError("Update portrait mood sheet for " ++ @tagName(figure));
        }
    }
    const moods = comptime std.enums.values(Mood);
    var shown: [faces.len * moods.len]Shown = undefined;
    for (faces, 0..) |figure, row| for (moods, 0..) |mood, column| {
        const cell = &shown[row * moods.len + column];
        cell.* = .{ .figure = figure, .name = ui.tagTitle(mood), .style = .{ .zoom = 125 } };
        cell.style.putMood(mood);
    };
    try saveSheet("portrait-moods.png", viewer, font, looks, &shown, moods.len);

    var filtered: [std.enums.values(retro.Filter).len]Shown = undefined;
    for (std.enums.values(retro.Filter), &filtered) |preset, *cell| cell.* = .{ .figure = .luido, .name = preset.displayName(), .style = .{ .filter = portraits.presetFilter(preset) } };
    try saveSheet("portrait-filters.png", viewer, font, looks, &filtered, 4);
}

fn saveSheet(comptime name: []const u8, viewer: *Viewer, font: rl.Font, looks: Looks, shown: []const Shown, columns: usize) !void {
    const side = 280;
    var sheet = capture_image.Sheet.init(shown.len, columns, side, side);
    defer sheet.deinit();
    const box = R(4, 4, side - 8, side - 8);
    for (shown, 0..) |*entry, i| {
        rl.beginDrawing();
        defer rl.endDrawing();
        rl.clearBackground(ui.forest);
        const image = (try viewer.portrait(entry.figure, looks, &entry.style)).?;
        dialog_view.drawPortrait(image, box, 1);
        ui.text(font, entry.name, box.x + 8, box.y + box.height - 26, ui.Size.subject, ui.pen);
        try sheet.addScreen(R(0, 0, side, side), i);
    }
    try sheet.save(name);
}
