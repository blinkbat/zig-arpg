const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const capture_image = @import("capture.zig");
const generation = @import("generation.zig");
const lighting = @import("lighting.zig");
const map_bundle = @import("map_bundle.zig");
const play_camera = @import("play_camera.zig");
const progression = @import("progression.zig");
const shot_scene = @import("shot_scene.zig");
const sim = @import("game.zig");
const vision = @import("vision.zig");
const world = @import("world.zig");
const EditorSession = @import("editor_session.zig").Session;
const Looks = @import("wardrobe.zig").Looks;
const Viewer = @import("hero_view.zig").Viewer;

const V = rl.Vector3;
const v = V.init;
const lookFrom = shot_scene.lookFrom;

pub fn captureHookshot(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    defer shot_scene.reloadFixture(renderer, area);
    var map = try map_bundle.loadBundled(map_bundle.hookshot_fixture);
    defer map.deinit();
    try renderer.loadMap(&map, area);
    try captureGrapple(renderer, looks, area);
    try captureScreen(renderer, font, looks, area);
    try capturePoles(renderer, looks, area);
    try captureEditor(renderer, viewer, font, &map, looks, area);
}

fn stand(left: bool, area: *arena.Arena) sim.Game {
    var g = shot_scene.freshScene(area, true);
    const gear: progression.Loadout = if (left) .{ .right = .{ .sword, .bow }, .left = .{ .hookshot, .empty } } else .{ .right = .{ .hookshot, .bow } };
    g.restoreCharacter(.{ .loadout = gear });
    g.pos = area.walkingPoint(v(-4, 0, -1));
    g.face = calc.dirXZ(g.pos, v(4.6, 0, 0));
    for (0..30) |_| g.update(.{}, area);
    return g;
}

const Moment = enum {
    held,
    raised,
    out,
    pulled,

    fn reached(wanted: Moment, scene: *const sim.Game) bool {
        return switch (wanted) {
            .held => true,
            .raised => scene.hookRaise() == 1,
            .out => if (scene.hook) |*hook| hook.flight.distance > 4 else false,
            .pulled => if (scene.pull()) |pull| pull.progress() > 0.5 else false,
        };
    }

    fn stage(moment: Moment, g: *sim.Game, area: *arena.Arena) !void {
        if (moment != .held) g.update(.{ .interact = true }, area);
        try shot_scene.waitForTicks(g, area, 240, moment, reached, error.GrappleMomentMissed);
    }
};
const moments = std.enums.values(Moment);
const hands = [_]bool{ false, true };

test "grapple capture reaches every pose with either hand" {
    var map = try map_bundle.loadBundled(map_bundle.hookshot_fixture);
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    for (hands) |left| {
        for (moments) |moment| {
            var g = stand(left, area);
            defer g.deinit();
            try moment.stage(&g, area);
            try std.testing.expectEqual(if (left) progression.Hand.left else progression.Hand.right, g.traveler.loadout.handHolding(.hookshot).?);
        }
    }
}

fn captureGrapple(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var sheet = capture_image.Sheet.init(hands.len * moments.len, moments.len, 480, 480);
    defer sheet.deinit();
    for (hands, 0..) |left, row| {
        for (moments, 0..) |moment, column| {
            renderer.resetMapEffects();
            var g = stand(left, area);
            defer g.deinit();
            try moment.stage(&g, area);
            const focus = g.pos.add(v(0.3, 0.9, 0));
            try shot_scene.sceneTile(&sheet, row * moments.len + column, renderer, &g, lookFrom(focus.add(v(-2, 4.5, 8)), focus, 3.2), vision.noon, 0, looks, area);
            if (left) continue;
            const middle = v(0.4, 0.9, 0);
            const play = play_camera.at(middle, play_camera.height);
            switch (moment) {
                .held, .raised => {},
                .out => try shot_scene.saveScene(renderer, &g, play, looks, area, "hookshot-play-out.png"),
                .pulled => {
                    try shot_scene.saveScene(renderer, &g, play, looks, area, "hookshot-play-pull.png");
                    const near = g.pos.add(v(1.4, 0.7, 0));
                    try shot_scene.saveScene(renderer, &g, lookFrom(near.add(v(-1, 3, 8)), near, 3.4), looks, area, "hookshot-pull-close.png");
                },
            }
        }
    }
    try sheet.save("hookshot-poses.png");
}

fn captureScreen(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    renderer.resetMapEffects();
    var g = stand(false, area);
    defer g.deinit();
    try shot_scene.capture(renderer, font, &g, vision.noon, shot_scene.unmetered(looks), "hookshot-prompt.png", area);
    var ui = shot_scene.unmetered(looks);
    ui.screen = .character;
    ui.character.opacity = 1;
    ui.character.page = .equipment;
    ui.character.gear.pick = @import("equipment_view.zig").itemIndex(g.traveler.gear_access, .hookshot) orelse return error.HookshotMissing;
    try shot_scene.capture(renderer, font, &g, vision.noon, ui, "hookshot-equipment.png", area);
}

fn capturePoles(renderer: *lighting.Renderer, looks: Looks, area: *arena.Arena) !void {
    var map = world.World{ .start = .{ .x = 0, .z = 9 } };
    defer map.deinit();
    for (0..3) |i| _ = try map.add(.{ .kind = .hook_pole, .x = 1.1 * (calc.number(i) - 1), .z = 0, .yaw = 40 * calc.number(i), .seed = 5 + i });
    var g = try shot_scene.sceneOn(renderer, &map, area, true);
    defer g.deinit();
    const recipes = [_]generation.HookPole{
        .{},
        .{ .post = .tapered, .ring = .double, .wrap = .cloth, .footing = .stones },
        .{ .post = .slim, .ring = .toothed, .wrap = .bare },
        .{ .post = .stout, .ring = .hoop, .wrap = .cloth, .footing = .stones },
    };
    var sheet = capture_image.Sheet.init(recipes.len, 2, 640, 640);
    defer sheet.deinit();
    const focus = v(0, 0.85, 0);
    for (recipes, 0..) |recipe, i| {
        var dressed = looks;
        dressed.generators.hook_pole = recipe;
        try shot_scene.sceneTile(&sheet, i, renderer, &g, lookFrom(focus.add(v(0, 3, 8)), focus, 3), vision.noon, 0, dressed, area);
    }
    try sheet.save("hookshot-poles.png");
}

fn captureEditor(renderer: *lighting.Renderer, viewer: *Viewer, font: rl.Font, map: *world.World, looks: Looks, area: *arena.Arena) !void {
    try renderer.loadMap(map, area);
    var session = EditorSession.init(null);
    defer session.closeFixture(renderer);
    try session.enter(map, map_bundle.hookshot_fixture, renderer, looks, area, false);
    try session.focusFixture(.hook_pole, 7, error.MissingHookPole);
    session.panel.tab = .look;
    session.look.setIsolated(true);
    session.look.selectGenerator();
    try session.shootFixture(renderer, viewer, font, area, "hookshot-editor.png");
}
