const std = @import("std");
const rl = @import("raylib");
const sim = @import("game.zig");
const play_camera = @import("play_camera.zig");
const hud = @import("hud.zig");
const hud_play = @import("hud_play.zig");
const hud_tips = @import("hud_tips.zig");
const lighting = @import("lighting.zig");
const menu = @import("menu.zig");
const retro = @import("retro.zig");
const vision = @import("vision.zig");
const arena = @import("arena.zig");
const editor = @import("editor.zig");
const render_target = @import("render_target.zig");
const Looks = @import("wardrobe.zig").Looks;

const V = rl.Vector3;
const v = V.init;

pub fn advanceModal(g: *sim.Game, map: *const @import("world.zig").World, library: *const @import("portraits.zig").Library, frame: @import("controls.zig").Frame, size: rl.Vector2, dt: f32, allow: struct { wake_press: bool = true, overlays: bool = true }, area: *arena.Arena) bool {
    if (g.atCrystal()) return false;
    const wake = allow.wake_press and (frame.any_button or frame.input.moving());
    if (@import("driver.zig").advanceWake(g, dt, wake)) return true;
    if (!allow.overlays) return false;
    if (@import("dialog_view.zig").step(g, map, library, frame, size, dt, area) or
        hud_tips.stepTutorialTip(g, frame.menu, frame.pointer, size, dt)) return true;
    if (g.state == .playing and frame.menu.confirm) g.traveler.loot_notices.dismissPopup();
    return false;
}

pub fn cameraFor(g: *const sim.Game) rl.Camera3D {
    return heroCamera(g, render_target.windowAspect());
}

pub fn filmFor(g: *const sim.Game, chosen: *const retro.Settings) *const retro.Settings {
    return if (g.crystalCloseUp()) &retro.crystal_scene else chosen;
}

fn heroCamera(g: *const sim.Game, aspect: f32) rl.Camera3D {
    if (g.portrait()) |portrait| return portrait.camera(aspect);
    const scale = if (g.ride) |*s| s.cameraScale() else 1;
    var camera = play_camera.at(g.cameraFocus(), scale * play_camera.viewHeight(aspect) + 0.12 * g.feel.shake);
    if (g.cameraKick()) |kick| {
        const frame = render_target.cameraBasis(camera);
        const offset = frame.right.scale(kick.x).add(frame.up.scale(kick.y));
        camera.target = camera.target.add(offset);
        camera.position = camera.position.add(offset);
    }
    return camera;
}

test "the editor opens on the play camera" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.with(.{}, area);
    defer g.deinit();
    g.pos = v(4, 0, -3);
    const play = heroCamera(&g, 16.0 / 9.0);
    const edit = (editor.Orbit{ .target = play.target }).camera();
    try std.testing.expectEqual(play.projection, edit.projection);
    try std.testing.expectApproxEqAbs(play.fovy, edit.fovy, 0.0001);
    inline for (.{ "x", "y", "z" }) |axis| try std.testing.expectApproxEqAbs(@field(play.position, axis), @field(edit.position, axis), 0.0001);
}

test "the noon sight pool fades out near the edges of a wide screen" {
    const aspect = 16.0 / 9.0;
    const half_width = play_camera.viewHeight(aspect) * aspect / 2;
    const half_light = vision.sightReach(vision.noon) * (1 - vision.falloff_fraction / 2);
    try std.testing.expect(half_light > 0.8 * half_width and half_light < half_width);
}

test "the crystal close-up wears its own film and play returns to the chosen filter" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.with(.{}, area);
    defer g.deinit();
    const chosen = retro.Settings.fromPreset(.vhs);
    try std.testing.expectEqual(&chosen, filmFor(&g, &chosen));
    g.resting = .{ .crystal = 0, .from = g.pos, .seat = g.pos, .face_from = g.face, .face_to = g.face };
    const r = &g.resting.?;
    const rest = @import("rest.zig");
    try std.testing.expectEqual(&chosen, filmFor(&g, &chosen));
    r.age = rest.renew_time;
    try std.testing.expect(filmFor(&g, &chosen) == &retro.crystal_scene and r.curtain() > 0.99);
    r.rising = r.age;
    r.age += rest.curtain_down;
    try std.testing.expect(filmFor(&g, &chosen) == &chosen and r.curtain() > 0.99);
}

test "the camera centers the hero at the rim, under lock-on and during impacts" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.with(.{ .target = @import("targeting.zig").Target{ .foe = 0 }, .feel = sim.Feel{ .shake = 1 } }, area);
    defer g.deinit();
    for ([_]V{ v(-26, 0, 1), v(0, 0, 0), v(20, 0, 15) }) |pos| {
        g.pos = pos;
        const camera = heroCamera(&g, 16.0 / 9.0);
        try std.testing.expectEqual(v(pos.x, pos.y + play_camera.focus_y, pos.z), camera.target);
    }
}

// Filtered menus keep the scene beneath the live film; direct rendering keeps the final multisampled menu.
pub const FrozenFrame = struct {
    window: rl.Vector2,
    looks: Looks,
    phase: f32,
    content: union(enum) {
        direct: struct { overlay: menu.FrozenOverlay, pad: bool, render_size: [2]i32 },
        filtered: struct { pixelate: f32, multisample: bool },
    },

    pub fn forMenu(ui: *const menu.State, film: *const retro.Settings, window: rl.Vector2, render_size: [2]i32, pad: bool, phase: f32) ?FrozenFrame {
        const overlay = ui.frozenOverlay() orelse return null;
        return .{ .window = window, .looks = ui.looks, .phase = phase, .content = if (film.active())
            .{ .filtered = .{ .pixelate = film.value(.pixelate), .multisample = film.multisample } }
        else
            .{ .direct = .{ .overlay = overlay, .pad = pad, .render_size = render_size } } };
    }
};

pub const MenuView = struct {
    screen: menu.Screen = .playing,
    replace: bool = false,
    picker: bool = false,
    prompt: ?std.meta.Tag(@import("editor_panel.zig").Prompt) = null,
    script: bool = false,
    sounds: ?bool = null,
    modal: ?@import("editor_script.zig").Workspace.Modal = null,
    portraits: ?struct { modal: ?@import("editor_portraits.zig").Desk.Modal } = null,
    favorites: bool = false,
    playtest: bool = false,

    pub fn from(ui: *const menu.State) MenuView {
        return .{
            .screen = ui.screen,
            .replace = ui.screen == .slots and ui.replace_slot != null,
            .picker = ui.screen == .character and ui.character.picking(),
        };
    }

    fn changes(a: MenuView, b: MenuView) bool {
        if ((a.screen == .playing and b.screen == .character) or
            (a.screen == .character and b.screen == .playing)) return false;
        return !std.meta.eql(a, b);
    }
};

pub const MenuFade = struct {
    view: MenuView = .{},
    remaining: f32 = 0,
    outgoing: retro.Screen = .{ .color_only = true },
    latest: retro.Screen = .{ .color_only = true },
    ready: bool = false,

    pub fn deinit(f: *MenuFade) void {
        f.outgoing.deinit();
        f.latest.deinit();
    }

    pub fn begin(f: *MenuFade, view: MenuView) bool {
        const changed = f.view.changes(view);
        f.view = view;
        if (!changed) return false;
        f.remaining = 0;
        if (f.ready) {
            std.mem.swap(retro.Screen, &f.outgoing, &f.latest);
            f.remaining = hud.ui_fade;
            f.ready = false;
            return false;
        }
        return view.screen == .title or view.screen == .paused or view.screen == .controls;
    }

    fn captureBackdrop(f: *MenuFade) void {
        f.outgoing.retainDirect() catch return;
        f.remaining = hud.ui_fade;
    }

    fn advance(f: *MenuFade, dt: f32) f32 {
        f.remaining = @max(0, f.remaining - dt);
        return f.remaining / hud.ui_fade;
    }

    fn blend(f: *MenuFade, dt: f32) void {
        const first = f.remaining == hud.ui_fade;
        const opacity = f.advance(dt);
        if (opacity == 0) return;
        const target = f.outgoing.target.?;
        if (!render_target.matchesExtent(target, rl.getRenderWidth(), rl.getRenderHeight())) {
            f.remaining = 0;
            return;
        }
        if (first) {
            // The snapshot already includes the scrim. Don't apply its alpha twice.
            rl.beginTextureMode(target);
            rl.gl.rlColorMask(false, false, false, true);
            rl.clearBackground(.white);
            rl.gl.rlColorMask(true, true, true, true);
            rl.endTextureMode();
        }
        const size = render_target.windowPixels();
        f.outgoing.presentGraphic(&.{}, 0, rl.Rectangle.init(0, 0, size.x, size.y), opacity);
    }

    pub fn finish(f: *MenuFade, dt: f32) void {
        if (f.remaining > 0) f.blend(dt);
        f.ready = false;
        if (f.view.screen == .playing and f.remaining == 0) return;
        f.latest.retainDirect() catch return;
        f.ready = true;
    }
};

test "pause, nested menus and resume crossfade from the last visible frame" {
    var fade: MenuFade = .{};
    const paused = MenuView{ .screen = .paused };
    try std.testing.expect(!fade.begin(.{}));
    try std.testing.expect(fade.begin(paused));
    fade.remaining = hud.ui_fade;
    try std.testing.expectEqual(@as(f32, 0.5), fade.advance(hud.ui_fade / 2));
    try std.testing.expect(!fade.begin(paused));
    try std.testing.expectEqual(@as(f32, 0), fade.advance(hud.ui_fade / 2));
    for ([_]menu.Screen{ .controls, .paused, .options, .paused, .debug, .filters, .debug, .warp, .paused, .playing }) |screen| {
        fade.ready = true;
        try std.testing.expect(!fade.begin(.{ .screen = screen }));
        try std.testing.expect(!fade.ready);
        try std.testing.expectEqual(@as(f32, 1), fade.advance(0));
        try std.testing.expectEqual(@as(f32, 0.5), fade.advance(hud.ui_fade / 2));
    }
    try std.testing.expectEqual(@as(f32, 0), fade.advance(1));
}

test "menu fades follow confirmations and pickers without doubling the Tome fade" {
    var ui = menu.State{ .screen = .slots };
    const slots = MenuView.from(&ui);
    ui.slot_row += 1;
    try std.testing.expect(!slots.changes(MenuView.from(&ui)));
    ui.replace_slot = @enumFromInt(0);
    try std.testing.expect(slots.changes(MenuView.from(&ui)));
    ui.screen = .character;
    const tome = MenuView.from(&ui);
    try std.testing.expect(!tome.changes(.{}));
    ui.character.memory_pick = true;
    try std.testing.expect(tome.changes(MenuView.from(&ui)));
}

pub const SceneDraw = union(enum) { live, freeze, reuse, checkpoint: *[]const u8, opening: *MenuFade };

fn drawPlayHud(renderer: *lighting.Renderer, font: rl.Font, g: *const sim.Game, phase: f32, pad: bool, ui: *const menu.State, camera: rl.Camera3D, film: *const retro.Settings, area: *arena.Arena) !void {
    try hud_play.draw(font, g, phase, .{ .pad = pad, .performance = ui.debug_options.contains(.performance) }, camera, film, renderer.hudActors(), .play, area, &renderer.death_title);
}

pub fn draw(renderer: *lighting.Renderer, font: rl.Font, g: *const sim.Game, phase: f32, pad: bool, ui: *const menu.State, fx_time: f32, mode: SceneDraw, area: *arena.Arena) !bool {
    rl.clearBackground(.black);
    // A checkpoint pictures the crystal scene even when it is saved before the close-up shows.
    const seated = if (mode == .checkpoint) (if (g.resting) |r| r.view() else null) else null;
    const film = if (seated != null) &retro.crystal_scene else filmFor(g, &ui.filter);
    if (mode == .reuse and !film.active()) {
        renderer.screen.presentDirect();
        try ui.drawCursor(&renderer.menu_icon, fx_time);
        return true;
    }
    const camera = if (seated) |portrait| portrait.camera(render_target.windowAspect()) else cameraFor(g);
    if (mode == .reuse) {
        try renderer.presentFrozen(film, fx_time, g);
    } else {
        try renderer.draw(g, camera, phase, film, .{ .scene = g.time, .film = fx_time }, ui.looks, area);
        if (mode == .checkpoint) {
            mode.checkpoint.* = @import("save_preview.zig").capture(seated, film) catch |err| missing: {
                std.log.warn("Could not capture save preview ({s})", .{@errorName(err)});
                break :missing "";
            };
        }
    }
    if (mode == .opening) {
        const fade = mode.opening;
        if (ui.screen == .title) {
            fade.captureBackdrop();
        } else if (fade.latest.retainDirect()) {
            try drawPlayHud(renderer, font, g, phase, pad, ui, camera, film, area);
            fade.captureBackdrop();
            fade.latest.presentDirect();
        } else |_| {}
    }
    switch (ui.screen) {
        .playing => try drawPlayHud(renderer, font, g, phase, pad, ui, camera, film, area),
        .character => try ui.character.draw(font, g, pad, &renderer.passive_board, &ui.filter, fx_time),
        else => ui.draw(font, pad, phase),
    }
    var retained = mode == .freeze or mode == .reuse;
    if (mode == .freeze and !film.active()) {
        renderer.screen.retainDirect() catch {
            retained = false;
        };
        if (retained) renderer.screen.presentDirect();
    }
    try ui.drawCursor(&renderer.menu_icon, fx_time);
    try ui.drawTitle(&renderer.menu_title, font, fx_time);
    return retained;
}

pub fn playing(looks: Looks) menu.State {
    return .{ .screen = .playing, .looks = looks };
}

test "frozen menu frames reuse the scene across film edits and invalidate on scene changes" {
    const size = rl.Vector2.init(1280, 720);
    const framebuffer = [2]i32{ 1280, 720 };
    var ui = menu.State{ .screen = .paused };
    const initial = FrozenFrame.forMenu(&ui, &ui.filter, size, framebuffer, false, vision.noon).?;
    try std.testing.expect(!std.meta.eql(initial, FrozenFrame.forMenu(&ui, &ui.filter, size, framebuffer, false, vision.dusk).?));
    ui.filter.set(.grain, 0.7);
    try std.testing.expectEqual(initial, FrozenFrame.forMenu(&ui, &ui.filter, size, framebuffer, false, vision.noon).?);
    try std.testing.expect(!std.meta.eql(initial, FrozenFrame.forMenu(&ui, &ui.filter, rl.Vector2.init(1440, 720), framebuffer, false, vision.noon).?));
    ui.filter.set(.pixelate, 0.8);
    try std.testing.expect(!std.meta.eql(initial, FrozenFrame.forMenu(&ui, &ui.filter, size, framebuffer, false, vision.noon).?));
    ui.filter = retro.Settings.fromPreset(.pixel);
    const pixel = FrozenFrame.forMenu(&ui, &ui.filter, size, framebuffer, false, vision.noon).?;
    ui.filter = retro.Settings.fromPreset(.hard_pixel);
    try std.testing.expect(!std.meta.eql(pixel, FrozenFrame.forMenu(&ui, &ui.filter, size, framebuffer, false, vision.noon).?));
    ui.filter = retro.Settings.fromPreset(.default);
    ui.looks.cape.green -= 1;
    try std.testing.expect(!std.meta.eql(initial, FrozenFrame.forMenu(&ui, &ui.filter, size, framebuffer, false, vision.noon).?));
    ui.looks = .{};
    ui.screen = .controls;
    try std.testing.expectEqual(initial, FrozenFrame.forMenu(&ui, &ui.filter, size, framebuffer, false, vision.noon).?);
    ui.screen = .playing;
    try std.testing.expect(FrozenFrame.forMenu(&ui, &ui.filter, size, framebuffer, false, vision.noon) == null);
    ui.screen = .paused;
    ui.filter = .{};
    const direct = FrozenFrame.forMenu(&ui, &ui.filter, size, framebuffer, false, vision.noon).?;
    try std.testing.expect(!std.meta.eql(direct, FrozenFrame.forMenu(&ui, &ui.filter, size, .{ 2560, 1440 }, false, vision.noon).?));
    ui.dial_held += 0.1;
    try std.testing.expectEqual(direct, FrozenFrame.forMenu(&ui, &ui.filter, size, framebuffer, false, vision.noon).?);
    try std.testing.expect(!std.meta.eql(direct, FrozenFrame.forMenu(&ui, &ui.filter, size, framebuffer, true, vision.noon).?));
    ui.selected = .debug;
    try std.testing.expect(!std.meta.eql(direct, FrozenFrame.forMenu(&ui, &ui.filter, size, framebuffer, false, vision.noon).?));
    ui.selected = .start;
    ui.filter.set(.grain, 0.5);
    try std.testing.expect(!std.meta.eql(direct, FrozenFrame.forMenu(&ui, &ui.filter, size, framebuffer, false, vision.noon).?));
}
