const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const capture_image = @import("capture.zig");
const consumables = @import("consumables.zig");
const firebomb = @import("firebomb.zig");
const foe_model = @import("foe.zig");
const lighting = @import("lighting.zig");
const play_view = @import("play_view.zig");
const shot_scene = @import("shot_scene.zig");
const sim = @import("game.zig");
const sim_time = @import("sim_time.zig");
const vision = @import("vision.zig");
const world = @import("world.zig");
const Looks = @import("wardrobe.zig").Looks;

const Consumable = consumables.Consumable;
const V = rl.Vector3;
const v = V.init;
const lookFrom = shot_scene.lookFrom;
const field_items = [_]Consumable{ .rancid_meat, .glowcap_morsel, .smokebomb, .firefly_wax, .duskroot, .crystal_echo };
const stages = [_]f32{ 0.2, 0.42, 0.56, 0.9 };

pub fn capture(renderer: *lighting.Renderer, font: rl.Font, looks: Looks, area: *arena.Arena) !void {
    defer shot_scene.reloadFixture(renderer, area);
    var map = world.World{};
    defer map.deinit();
    var g = try shot_scene.sceneOn(renderer, &map, area, true);
    defer g.deinit();
    g.clearFoes();
    g.traveler.rested = true;
    try capturePages(renderer, font, &g, looks, area);
    try captureUse(renderer, &g, looks, area);
    try captureSmoke(renderer, &g, looks, area);
    try captureLight(renderer, &g, looks, area);
    try captureMeal(renderer, &g, looks, area);
}

fn beginUse(g: *sim.Game, item: Consumable, area: *arena.Arena) !void {
    _ = g.traveler.pouch.add(item, 1);
    g.traveler.belt.put(0, .of(item));
    g.traveler.belt.index = 0;
    g.face = v(0.6, 0, 0.8);
    g.update(.{ .use_item = true }, area);
    if (g.drinking != consumables.BeltItem.of(item)) return error.DrinkStageMissed;
}

test "field item captures reach every use stage" {
    const area = try arena.testArena();
    defer area.destroy();
    for (field_items) |item| {
        var g = @import("driver.zig").freshGame(vision.noon, area);
        defer g.deinit();
        g.clearFoes();
        g.traveler.rested = true;
        try beginUse(&g, item, area);
        for (stages) |stage| try shot_scene.waitForDrink(&g, area, stage);
    }
}

fn captureUse(renderer: *lighting.Renderer, source: *const sim.Game, looks: Looks, area: *arena.Arena) !void {
    const tiles = field_items.len * stages.len;
    var close = capture_image.Sheet.init(tiles, stages.len, 360, 360);
    defer close.deinit();
    var play = capture_image.Sheet.init(tiles, stages.len, 360, 360);
    defer play.deinit();
    for (field_items, 0..) |item, row| {
        var g = try source.clone();
        defer g.deinit();
        try beginUse(&g, item, area);
        for (stages, 0..) |stage, column| {
            try shot_scene.waitForDrink(&g, area, stage);
            const index = row * stages.len + column;
            const eye = g.pos.add(g.face.scale(4)).add(calc.rightXZ(g.face).scale(1.6)).add(v(0, 1.9, 0));
            try shot_scene.sceneTile(&close, index, renderer, &g, lookFrom(eye, g.pos.add(v(0, 1.05, 0)), 2.6), vision.noon, g.time, looks, area);
            try shot_scene.heroTile(&play, index, renderer, &g, looks, area);
        }
    }
    try close.save("field-items-use.png");
    try play.save("field-items-use-play.png");
}

fn captureSmoke(renderer: *lighting.Renderer, source: *const sim.Game, looks: Looks, area: *arena.Arena) !void {
    var g = try source.clone();
    defer g.deinit();
    const moments = [_]f32{ 0.12, 0.6, 3, 5.7 };
    var sheet = capture_image.Sheet.init(moments.len, 2, 700, 700);
    defer sheet.deinit();
    @import("game_surroundings.zig").releaseGas(&g, .smoke, g.pos, area);
    var ticks: usize = 0;
    for (moments, 0..) |moment, i| {
        while (ticks < ticksOfMoment(moment)) : (ticks += 1) g.update(.{}, area);
        try shot_scene.sceneTile(&sheet, i, renderer, &g, play_view.cameraFor(&g), vision.noon, g.time, looks, area);
    }
    try sheet.save("field-items-smoke.png");
}

fn ticksOfMoment(seconds: f32) usize {
    return @intFromFloat(@round(seconds / sim_time.tick));
}

fn captureLight(renderer: *lighting.Renderer, source: *const sim.Game, looks: Looks, area: *arena.Arena) !void {
    var sheet = capture_image.Sheet.init(4, 2, 700, 700);
    defer sheet.deinit();
    for ([_]?consumables.Buff{ null, .glowcap, .wax, .glowcap }, [_]f32{ 2, 2, 2, 0.5 }, 0..) |lit, age, i| {
        var g = try source.clone();
        defer g.deinit();
        g.face = v(0.6, 0, 0.8);
        if (lit) |buff| g.traveler.buffs.start(buff);
        for (0..ticksOfMoment(age)) |_| {
            g.update(.{}, area);
            g.vision.setLampLighting(vision.midnight, vision.midnight, null, vision.lantern_radius + g.traveler.buffs.light());
        }
        try shot_scene.sceneTile(&sheet, i, renderer, &g, play_view.cameraFor(&g), vision.midnight, g.time, looks, area);
    }
    try sheet.save("field-items-night.png");
}

fn captureMeal(renderer: *lighting.Renderer, source: *const sim.Game, looks: Looks, area: *arena.Arena) !void {
    var g = try source.clone();
    defer g.deinit();
    const at = g.pos.add(v(1.8, 0, -1.2));
    for (g.foes[0..2], [_]foe_model.FoeKind{ .pib, .larva }, [_]V{ v(3.2, 0, -2), v(1.2, 0, -4) }) |*f, kind, from| {
        f.* = .spawn(kind, g.pos.add(from));
        f.initMotion(area);
    }
    try g.firebombs.append(.{ .kind = .rancid_meat, .bait = firebomb.Bait.available(g.firebombs.constSlice()), .center = at.add(v(0, firebomb.radius + arena.floor_y, 0)), .heading = v(0.7, 0, 0.7), .speed = 0, .lift = 0, .remaining = 0, .settled = 0, .spin = 1.4 });
    var sheet = capture_image.Sheet.init(4, 2, 700, 700);
    defer sheet.deinit();
    for (0..2) |i| {
        for (0..ticksOfMoment(if (i == 0) 0.2 else 6)) |_| g.update(.{}, area);
        try shot_scene.sceneTile(&sheet, 2 * i, renderer, &g, play_view.cameraFor(&g), vision.noon, g.time, looks, area);
        try shot_scene.sceneTile(&sheet, 2 * i + 1, renderer, &g, lookFrom(at.add(v(0, 3, 5)), at.add(v(0, 0.3, 0)), 2.4), vision.noon, g.time, looks, area);
    }
    try sheet.save("field-items-meal.png");
}

fn capturePages(renderer: *lighting.Renderer, font: rl.Font, source: *const sim.Game, looks: Looks, area: *arena.Arena) !void {
    var g = try source.clone();
    defer g.deinit();
    for (field_items) |item| _ = g.traveler.pouch.add(item, 3);
    var ui = play_view.playing(looks);
    ui.screen = .character;
    ui.character.opacity = 1;
    ui.character.page = .items;
    inline for (field_items) |item| {
        try ui.character.items.selectEntry(&g, .{ .item = item });
        try shot_scene.capture(renderer, font, &g, vision.morning, ui, "field-items-page-" ++ @tagName(item) ++ ".png", area);
    }
    ui.screen = .playing;
    const pages = .{ "a", "b" };
    const per_page = @divExact(field_items.len, pages.len);
    inline for (pages, 0..) |name, page| {
        const items = field_items[page * per_page ..][0..per_page];
        g.traveler.loot_notices = .{};
        inline for (items, 0..) |item, i| {
            g.traveler.belt.put(i, .of(item));
            g.traveler.loot_notices.gain(@field(@import("map_items.zig").Item, @tagName(item)), 1);
        }
        g.traveler.belt.index = 1;
        g.advanceNotices(1);
        try shot_scene.capture(renderer, font, &g, vision.morning, ui, "field-items-hud-" ++ name ++ ".png", area);
    }
}
