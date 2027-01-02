const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const map_names = @import("map_names.zig");
const map_placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const calc = @import("calc.zig");
const sim = @import("game.zig");
const vision = @import("vision.zig");
const arena = @import("arena.zig");
const navigation = @import("arena_navigation.zig");
const terrain = @import("terrain.zig");
const world = @import("world.zig");
const frame_watch = @import("frame_watch.zig");
const hero_action = @import("hero_action.zig");
const game_fixture = @import("game_fixture.zig");
const sim_time = @import("sim_time.zig");
const progression = @import("progression.zig");
const hazard_model = @import("lantern_hazards.zig");

const V = @import("raylib").Vector3;
const v = V.init;

const Options = @import("map_settings.zig").Options;
pub const frames_per_second = 60;
pub const frame_dt: f32 = 1.0 / @as(f32, frames_per_second);
pub const max_frame_dt: f32 = 0.1;
pub const new_game_phase = vision.phaseAtHour(9);
const continuous_controls = [_]hero_action.Input.Field{ .move, .run, .aim, .guard, .heavy_held };
const ordinary_controls = blk: {
    var fields = continuous_controls ++ hero_action.Input.latched_presses ++ hero_action.Input.toggled_presses ++ [_]hero_action.Input.Field{undefined} ** hero_action.Input.combat_presses.len;
    for (hero_action.Input.combat_presses, fields[fields.len - hero_action.Input.combat_presses.len ..]) |press, *field| field.* = press.field;
    var buffered = std.EnumSet(hero_action.Input.Field).initEmpty();
    for (fields) |field| {
        if (buffered.contains(field)) @compileError("The driver buffers Input." ++ @tagName(field) ++ " more than once");
        buffered.insert(field);
    }
    break :blk buffered;
};

pub const first_cave_in = struct {
    pub const approach = "sword_approach";
    pub const boulders = "cave_in";

    pub fn lookout(entry: map_placement.Placement) V {
        return v(entry.x + 1.8, 0, entry.z + entry.shape.d * 0.5 - 0.25);
    }
};

pub fn startPhase(fallback: f32, area: *const arena.Arena) f32 {
    const options = area.mapOptions();
    if (options.cycle == .fixed) return fallback;
    return vision.phaseAtHour(@floatFromInt(options.hour orelse return fallback));
}

pub fn mapPhase(shared: f32, area: *const arena.Arena) f32 {
    const options = area.mapOptions();
    if (options.cycle == .running) return shared;
    return vision.phaseAtHour(@floatFromInt(options.hour orelse Options.fixed_default_hour));
}

pub fn passTime(phase: f32, dt: f32, advance: bool, options: Options) f32 {
    const start = if (advance and options.cycle == .running) @mod(phase + vision.six_hours, 1) else phase;
    return @mod(start + dt / (options.day_minutes * 60), 1);
}

test "a seated clock just before nightfall keeps night spawns pending" {
    var map = try map_format.parse(
        \\version: 9
        \\at: pib 20 0 spawnTime=night
    );
    defer map.deinit();
    const area = try game_fixture.loadedArena(&map);
    defer area.destroy();
    var phase = vision.phaseAtHour(18.999);
    var g = freshGame(phase, area);
    defer g.deinit();
    var travel = @import("cave_travel.zig").Travel{};
    defer travel.deinit();
    var d = Driver{};
    travel.runSeated(&d, &g, phase, max_frame_dt, &map, area);
    try std.testing.expect(g.time > 0 and g.pending_foes.isSet(0));
    _ = travel.run(&d, &g, &phase, max_frame_dt, .{}, false, &map, area);
    try std.testing.expect(g.foes[0].hp > 0);
}

test "the play clock advances by elapsed time and wraps a six-hour jump" {
    const elapsed = Options.default_minutes * 60 / 8.0;
    const late = passTime(vision.midnight, elapsed, false, .{});
    try std.testing.expectEqual(@as(f32, 0.875), late);
    try std.testing.expectEqual(vision.noon, passTime(late, elapsed, true, .{}));
}

test "map options pin night for sight and spawns while the shared clock keeps running" {
    var map = try map_format.parse(
        \\version: 9
        \\options: cycle=fixed hour=0 dayMinutes=2
        \\at: pib 20 0 spawnTime=night
    );
    defer map.deinit();
    const area = try game_fixture.loadedArena(&map);
    defer area.destroy();
    var phase = startPhase(vision.noon, area);
    try std.testing.expectEqual(vision.noon, phase);
    var g = freshGame(phase, area);
    defer g.deinit();
    var d = Driver{};
    d.run(&g, &phase, max_frame_dt, .{}, true, &map, area);
    try std.testing.expectApproxEqAbs(vision.noon + max_frame_dt / 120, phase, 0.000001);
    try std.testing.expectEqual(vision.midnight, mapPhase(phase, area));
    try std.testing.expect(g.local_weather.night and g.foes[0].hp > 0);
    try std.testing.expectEqual(vision.sightReach(vision.midnight), g.vision.reach);
    map.options = .{ .hour = 6 };
    area.setMapSettings(&map);
    prime(&g, phase, area);
    try std.testing.expect(!g.local_weather.night);
    try std.testing.expectEqual(phase, mapPhase(phase, area));
    try std.testing.expectEqual(vision.phaseAtHour(6), startPhase(vision.noon, area));
}

pub const Driver = struct {
    lag: f32 = 0,
    pending: hero_action.Input = .{},

    pub fn pause(d: *Driver, g: *sim.Game) void {
        d.* = .{};
        g.feel.stillMotors();
    }

    pub fn run(d: *Driver, g: *sim.Game, phase: *f32, elapsed: f32, input: hero_action.Input, advance_clock: bool, map: ?*const world.World, area: *arena.Arena) void {
        if (g.tutorialPauses()) return d.pause(g);
        phase.* = passTime(phase.*, elapsed, advance_clock, area.mapOptions());
        d.runAtPhase(g, phase.*, elapsed, input, map, area);
    }

    pub fn runAtPhase(d: *Driver, g: *sim.Game, phase: f32, elapsed: f32, input: hero_action.Input, map: ?*const world.World, area: *arena.Arena) void {
        frame_watch.lap(.update);
        syncPhase(g, phase, elapsed, area);
        const scripted = if (map) |w| if (w.script.triggers.items.len != 0 or w.areas.faces.items.len != 0) w else null else null;
        d.advance(g, elapsed, input, scripted, area);
    }

    pub fn advance(d: *Driver, g: *sim.Game, elapsed: f32, input: hero_action.Input, map: ?*const world.World, area: *arena.Arena) void {
        d.lag += @min(elapsed, max_frame_dt);
        inline for (comptime std.enums.values(hero_action.Input.Field)) |field| {
            if (comptime ordinary_controls.contains(field)) continue;
            switch (field) {
                .heavy_release_aim => if (d.pending.heavy_release_aim == null and d.pending.heavy_held and !input.heavy_held) {
                    d.pending.heavy_release_aim = input.aim;
                },
                .guard_release_aim => if (d.pending.guard_release_aim == null and d.pending.guard and !input.guard) {
                    d.pending.guard_release_aim = input.guard_release_aim orelse input.aim;
                },
                .flick_target => if (input.flick_target) |flick| {
                    d.pending.flick_target = flick;
                },
                .cycle_target => if (input.cycle_target != 0) {
                    d.pending.cycle_target = input.cycle_target;
                },
                .combat_press => if (input.requestedAction() != .idle) {
                    inline for (hero_action.Input.combat_presses) |press| @field(d.pending, @tagName(press.field)) = @field(input, @tagName(press.field));
                    d.pending.combat_press = input.bufferedPress(g.aimFacing(), input.movingRoll());
                },
                .guard_aim_from_move => if (input.guard_pressed) {
                    const press = input.bufferedPress(g.aimFacing(), false);
                    d.pending.aim = press.direction;
                    d.pending.guard_aim_from_move = press.from_move;
                },
                else => @compileError("The driver must buffer Input." ++ @tagName(field)),
            }
        }
        var held = hero_action.Input{};
        inline for (continuous_controls) |field| {
            const name = @tagName(field);
            @field(held, name) = @field(input, name);
            if (field != .aim or !(input.guard_pressed or d.pending.guard_pressed)) @field(d.pending, name) = @field(held, name);
        }
        inline for (hero_action.Input.toggled_presses) |press| {
            const name = @tagName(press);
            if (@field(input, name)) @field(d.pending, name) = !@field(d.pending, name);
        }
        inline for (hero_action.Input.latched_presses) |press| {
            const name = @tagName(press);
            @field(d.pending, name) = @field(d.pending, name) or @field(input, name);
        }
        area.startPursuits();
        var ticks: usize = 0;
        while (d.lag >= sim_time.tick) : (ticks += 1) {
            var hero_held = false;
            if (map) |w| {
                if (g.state == .playing and g.resting == null) {
                    const interact = d.pending.interact and scriptCanInteract(g, w, area);
                    g.script.tick(w, g.pos.x, g.pos.z, interact, sim_time.tick, .{ .hero = g, .area = area });
                    if (g.script.engaged()) {
                        d.* = .{};
                        break;
                    }
                    if (interact) d.pending.interact = false;
                    const hold = g.script.travelerHold(w, g.pos, g.climb, area);
                    hero_held = hold == .hold;
                    if (hold != .none) {
                        d.pending = if (hold == .escape) .{ .move = d.pending.move } else .{};
                        g.holdForScript();
                    }
                }
            }
            const gait = g.motion.gait;
            g.advanceScriptedTick(d.pending, area, map, hero_held);
            if (map) |w| {
                if (g.script.first_movement_pending and g.motion.gait != gait) {
                    g.script.firstMovement(w, .{ .hero = g, .area = area });
                }
            }
            d.pending = held;
            d.lag -= sim_time.tick;
            if (g.cave_request != null or g.echoing or g.script.engaged() or g.tutorialPauses()) {
                ticks += 1;
                d.* = .{};
                break;
            }
            if (d.lag >= sim_time.tick) g.vision.track(g.pos, area);
        }
        g.script.prompt_ready = if (map) |w| scriptCanInteract(g, w, area) else false;
        frame_watch.ticked(ticks);
        frame_watch.count(.route_cells, navigation.search_budget - area.navigation.spare);
        frame_watch.lap(.sim);
        g.vision.reveal(g.pos, area);
        frame_watch.lap(.reveal);
    }
};

fn scriptCanInteract(g: *sim.Game, w: *const world.World, area: *arena.Arena) bool {
    return g.acceptsPlayInput() and g.canInteract() and
        g.script.canInteract(w, g.pos.x, g.pos.z) and g.reachable(area) == null;
}

test "a flask cycle press is buffered until a tick and handled once" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    var d = Driver{};
    g.restoreCharacter(.{ .flask_capacity = 2 });
    g.traveler.mana = 0;

    d.advance(&g, sim_time.tick / 2, .{ .cycle_item = true }, null, area);
    try std.testing.expectEqual(@import("consumables.zig").BeltItem.life, g.traveler.belt.current().?);
    d.advance(&g, 2 * sim_time.tick, .{ .use_item = true }, null, area);
    try std.testing.expectEqual(@import("consumables.zig").BeltItem.mana, g.traveler.belt.current().?);
    try std.testing.expectEqual(@import("consumables.zig").BeltItem.mana, g.drinking.?);
    for (0..sim_time.ticksOf(hero_action.drink_time)) |_| d.advance(&g, sim_time.tick, .{}, null, area);
    try std.testing.expectEqual(0, g.traveler.beltCount(.mana));
}

pub fn startScript(g: *sim.Game, map: *const world.World, area: *arena.Arena) void {
    g.script.startMap(map, .{ .hero = g, .area = area });
}

pub fn initialCharacter(map_name: []const u8) progression.Character {
    return if (map_bundle.isTutorialMap(map_name)) .new_game else .everything;
}

pub fn restoreStartingCharacter(g: *sim.Game, character: progression.Character) void {
    g.restoreCharacter(character);
    g.traveler.lantern = true;
    g.traveler.arrows = if (character.gear_access == .all) hero_action.starting_arrows else 0;
}

pub fn freshGame(phase: f32, area: *arena.Arena) sim.Game {
    var g = sim.Game{};
    restart(&g, phase, area);
    return g;
}

pub fn restart(g: *sim.Game, phase: f32, area: *arena.Arena) void {
    g.reset(area);
    prime(g, phase, area);
}

pub fn beginNewGame(g: *sim.Game, map: *const world.World, character: progression.Character, phase: f32, area: *arena.Arena) void {
    restart(g, phase, area);
    restoreStartingCharacter(g, character);
    startScript(g, map, area);
    g.script.newGame(map, .{ .hero = g, .area = area });
}

pub fn advanceWake(g: *sim.Game, dt: f32, pressed: bool) bool {
    const wake = if (g.script.wake) |*wake| wake else return false;
    g.time += dt;
    if (wake.advance(dt, pressed)) g.script.wake = null;
    return true;
}

pub fn rise(g: *sim.Game, phase: f32, area: *arena.Arena) void {
    g.rise(area);
    prime(g, phase, area);
}

pub fn lightPhase(phase: f32, area: *const arena.Arena) f32 {
    return if (area.underground()) vision.midnight else phase;
}

test "a new game wakes by the wreck and reveals the coast on the first step" {
    const name = map_bundle.startingName().?;
    try std.testing.expectEqualStrings(map_bundle.intro_map, name);
    var map = try map_bundle.loadBundled(name);
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayableWithRecipes(&map, null, (@import("wardrobe.zig").Looks{}).generators);
    var phase = new_game_phase;
    try std.testing.expectEqual(@as(f32, 9), vision.hourOf(phase));
    var g = freshGame(phase, area);
    defer g.deinit();
    restoreStartingCharacter(&g, initialCharacter(name));
    const start = g.pos;
    for (map.placements.items) |placement| {
        if (placement.kind != .shipwreck) continue;
        try std.testing.expect(calc.distSquaredXZ(start, v(placement.x, 0, placement.z)) < 36);
        break;
    } else return error.MissingShipwreck;
    try std.testing.expectEqual(map.start.x, start.x);
    try std.testing.expectEqual(map.start.z, start.z);
    startScript(&g, &map, area);
    try std.testing.expectEqual(progression.Character.new_game, g.character());
    try std.testing.expect(g.traveler.lantern and g.traveler.arrows == 0);
    try std.testing.expect(g.script.wake == null);
    try std.testing.expect(g.script.title == null);

    g.script.newGame(&map, .{ .hero = &g, .area = area });
    try std.testing.expectEqual(@as(f32, 1), g.script.wake.?.darkness());
    try std.testing.expect(advanceWake(&g, 0.5, false));
    try std.testing.expect(g.script.wake.?.darkness() > 0 and g.script.wake.?.darkness() < 1);
    try std.testing.expect(advanceWake(&g, 2, false));
    try std.testing.expect(g.script.wake.?.rise == null);
    try std.testing.expectEqual(@as(f32, 0), g.script.wake.?.darkness());
    try std.testing.expect(advanceWake(&g, frame_dt, true));
    try std.testing.expect(advanceWake(&g, 0.13, false));
    try std.testing.expect(g.script.wake.?.rise.? > 0);
    try std.testing.expect(advanceWake(&g, @import("hero_motion.zig").Wake.rise_time, false));
    try std.testing.expect(!advanceWake(&g, frame_dt, false));
    try std.testing.expectEqual(start, g.pos);
    try std.testing.expectEqual(@as(u8, 1), g.traveler.flask_capacity);
    try std.testing.expectEqual(@as(u8, 1), g.traveler.life_flasks);
    try std.testing.expectEqual(@as(u8, 0), g.traveler.mana_flasks);

    var d = Driver{};
    d.run(&g, &phase, frame_dt, .{}, false, &map, area);
    try std.testing.expect(g.script.title == null);
    d.run(&g, &phase, frame_dt, .{ .move = v(-1, 0, 0) }, false, &map, area);
    try std.testing.expect(calc.distSquaredXZ(start, g.pos) > 0);
    try std.testing.expectEqualStrings("Brinewake Coast", g.script.title.?.text.items());
    try std.testing.expectEqual(@as(f32, 0), g.script.title.?.opacity());
    g.advanceNotices(0.4);
    try std.testing.expect(g.script.title.?.opacity() > 0 and g.script.title.?.opacity() < 1);
    d.run(&g, &phase, frame_dt, .{ .move = v(-1, 0, 0) }, false, &map, area);
    try std.testing.expectEqual(@as(f32, 0.4), g.script.title.?.age);

    d.pause(&g);
    const paused_time = g.time;
    const paused_phase = phase;
    const paused_pos = g.pos;
    g.advanceNotices(1.6);
    try std.testing.expectEqual(@as(f32, 1), g.script.title.?.opacity());
    try std.testing.expectEqual(@as(f32, 0), g.script.title.?.dissolve());
    g.advanceNotices(1.5);
    const fading = g.script.title.?;
    try std.testing.expect(fading.opacity() > 0 and fading.opacity() < 1);
    try std.testing.expect(fading.dissolve() > 0 and fading.dissolve() < 1);
    g.advanceNotices(1.5);
    try std.testing.expect(g.script.title == null);
    try std.testing.expectEqual(paused_time, g.time);
    try std.testing.expectEqual(paused_phase, phase);
    try std.testing.expectEqual(paused_pos, g.pos);
}

test "the driver shows area titles on a map without script triggers" {
    var map = try map_format.parse(
        \\version: 8
        \\area_title: Coast
        \\area_border: {"title":"Quarry","path":[[-27,0],[27,0]],"side":"second","atmosphere":"murkwater"}
    );
    defer map.deinit();
    const area = try arena.testArena();
    defer area.destroy();
    try area.loadPlayable(&map, null);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    var d = Driver{};
    var phase = new_game_phase;
    g.pos = v(0, 0, 2);
    d.run(&g, &phase, sim_time.tick, .{}, false, &map, area);
    try std.testing.expect(g.script.title == null);
    g.pos.z = -2;
    try std.testing.expectEqual(@as(f32, 0), g.local_weather.basin);
    d.run(&g, &phase, sim_time.tick, .{}, false, &map, area);
    try std.testing.expect(g.local_weather.basin > 0 and g.local_weather.basin < 1);
    g.script.first_movement_pending = true;
    g.script.firstMovement(&map, .{ .hero = &g, .area = area });
    try std.testing.expectEqualStrings("Coast", g.script.title.?.text.items());
    const settle_ticks = sim_time.ticksOf(@import("script.zig").Runtime.area_settle_seconds) + 3;
    for (0..settle_ticks) |_| d.run(&g, &phase, sim_time.tick, .{}, false, &map, area);
    try std.testing.expectEqualStrings("Coast", g.script.title.?.text.items());
    g.advanceNotices(@import("script.zig").Title.fade_out_end);
    d.run(&g, &phase, sim_time.tick, .{}, false, &map, area);
    try std.testing.expectEqualStrings("Quarry", (g.script.title orelse return error.MissingAreaTitle).text.items());
    g.script.resetLocationTracking();
    try std.testing.expect(g.script.title == null);
    g.script.title = .{ .text = try @import("map_script.zig").Label.fromSlice("A scripted title") };
    g.script.resetLocationTracking();
    try std.testing.expectEqualStrings("A scripted title", g.script.title.?.text.items());
}

test "a ladder across an area border shows the destination title after each crossing settles" {
    var map = try map_bundle.loadBundled(map_bundle.startingName().?);
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayableWithRecipes(&map, null, (@import("wardrobe.zig").Looks{}).generators);
    const Ends = struct { foot: map_names.Name, top: map_names.Name };
    const ladder, const titles = for (area.groundMap().ladders.constSlice()) |l| {
        const foot = l.endpoint(.foot);
        const top = l.endpoint(.top);
        const ends = Ends{
            .foot = map.areas.titleAt(.{ foot.x, foot.z }) orelse continue,
            .top = map.areas.titleAt(.{ top.x, top.z }) orelse continue,
        };
        if (l.usable and !map_names.sameLabel(ends.foot.constSlice(), ends.top.constSlice())) break .{ l, ends };
    } else return error.MissingBorderLadder;

    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    g.pos = ladder.endpoint(.top);
    var d = Driver{};
    const up = hero_action.Input{ .move = v(0, 0, -1) };
    const down = hero_action.Input{ .move = v(0, 0, 1) };

    d.advance(&g, sim_time.tick, .{ .interact = true }, &map, area);
    try std.testing.expect(g.climb != null);
    d.advance(&g, sim_time.tick, down, &map, area);
    d.advance(&g, sim_time.tick, up, &map, area);
    try std.testing.expect(g.climb == null and g.script.title == null);

    const climb_ticks = sim_time.ticksOf((ladder.high - ladder.low) / terrain.climb_speed) + 2;
    const settle_ticks = sim_time.ticksOf(@import("script.zig").Runtime.area_settle_seconds);
    for ([_]bool{ false, true, false, true }) |ascending| {
        d.advance(&g, sim_time.tick, .{}, &map, area);
        try std.testing.expect(g.script.title == null);
        d.advance(&g, sim_time.tick, .{ .interact = true }, &map, area);
        try std.testing.expect(g.climb != null);
        for (0..climb_ticks) |_| {
            try std.testing.expect(g.script.title == null);
            d.advance(&g, sim_time.tick, if (ascending) up else down, &map, area);
            if (g.climb == null) break;
        }
        try std.testing.expect(g.climb == null);
        for (0..settle_ticks) |_| {
            d.advance(&g, sim_time.tick, .{}, &map, area);
            try std.testing.expect(g.script.title == null);
        }
        for (0..3) |_| d.advance(&g, sim_time.tick, .{}, &map, area);
        const title = g.script.title orelse return error.MissingLandingTitle;
        try std.testing.expectEqualStrings((if (ascending) titles.top else titles.foot).constSlice(), title.text.items());
        g.script.title = null;
    }
}

fn syncPhase(g: *sim.Game, shared: f32, elapsed: ?f32, area: *arena.Arena) void {
    const phase = mapPhase(shared, area);
    g.vision.blindness = g.traveler.ailments.sightLoss();
    const lamp = if (g.traveler.loadout.wielded(.left) == .moth_lantern) vision.moth_radius else vision.lantern_radius;
    g.vision.setLampLighting(lightPhase(phase, area), phase, elapsed, lamp + g.traveler.buffs.light());
    g.local_weather.night = g.vision.night_weight > 0;
    g.advanceTimedUnits(phase, area);
}

pub fn prime(g: *sim.Game, phase: f32, area: *arena.Arena) void {
    syncPhase(g, phase, null, area);
    g.vision.reveal(g.pos, area);
}

test "a cave stays dark while a night light extends sight only during its hours" {
    var map = world.World{ .climate = .cave };
    defer map.deinit();
    _ = try map.add(.{ .kind = .location, .x = 8, .z = 0, .shape = .{ .w = 6, .d = 6 }, .light = 70, .light_night = 1, .light_sight = 1 });
    const area = try game_fixture.loadedArena(&map);
    defer area.destroy();
    var g = sim.Game.with(.{ .pos = v(0, 0, 0) }, area);
    defer g.deinit();
    const at = v(8, 0, 0);
    prime(&g, vision.noon, area);
    try std.testing.expectEqual(vision.sightReach(vision.midnight), g.vision.reach);
    try std.testing.expectEqual(@as(f32, 0), g.vision.groundVisibility(at));
    prime(&g, vision.midnight, area);
    const full = g.vision.groundVisibility(at);
    try std.testing.expect(full > 0.8);
    prime(&g, vision.phaseAtHour(4.825), area);
    try std.testing.expectApproxEqAbs(0.5 * full, g.vision.groundVisibility(at), 0.01);
    prime(&g, vision.noon, area);
    try std.testing.expectEqual(@as(f32, 0), g.vision.groundVisibility(at));
}

test "a slow frame's catch-up ticks share one pursuit search budget" {
    var w = world.World{ .floor_w = terrain_grid.max_floor, .floor_d = terrain_grid.max_floor };
    defer w.deinit();
    terrain.paint(&w, -2, 2, -40, 40, 1);
    const area = try game_fixture.loadedArena(&w);
    defer area.destroy();
    var g = sim.Game.with(.{ .pos = v(60, 0, 0.25) }, area);
    defer g.deinit();
    g.clearFoes();
    g.foes[0] = .spawn(.pib, v(-60, 0, 0.25));
    g.foes[0].state = .chase;
    var d = Driver{};
    d.advance(&g, max_frame_dt, .{}, null, area);
    try std.testing.expect(max_frame_dt / sim_time.tick > 2);
    const search = &area.navigation.searches[1].paths;
    try std.testing.expect(search.frontier.count() > 0);
    try std.testing.expectEqual(navigation.search_budget, search.final.count());
}

test "a catch-up frame detects a location crossed between its endpoints" {
    const scripting = @import("map_script.zig");
    var map = world.World{ .start = .{ .x = -0.2 } };
    defer map.deinit();
    _ = try map.add(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 0.25, .d = 1 }, .location_name = map_names.boundedName("gate") });
    const flag = try map.script.addFlag();
    _ = try map.script.addTrigger();
    const rule = &map.script.triggers.items[0];
    rule.location = try scripting.LocationName.fromSlice("gate");
    rule.actions.values.appendAssumeCapacity(.{ .kind = .set_flag, .target = flag });
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    var d = Driver{};
    const region = map.namedLocation("gate").?.region();
    try std.testing.expect(!region.contains(g.pos.x, g.pos.z));
    d.advance(&g, max_frame_dt, .{ .move = v(1, 0, 0), .run = true }, &map, area);
    try std.testing.expect(g.pos.x > 0.125);
    try std.testing.expect(g.script.flags.isSet(0));
}

test "a Mimic grab blocks the location prompt and interaction until release" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 6, .d = 6 }, .location_name = map_names.boundedName("hall") });
    const flag = try map.script.addFlag();
    _ = try map.script.addTrigger();
    const rule = &map.script.triggers.items[0];
    rule.event = .interact;
    rule.location = try @import("map_script.zig").LocationName.fromSlice("hall");
    try rule.actions.values.append(.{ .kind = .set_flag, .target = flag });

    const area = try game_fixture.loadedArena(&map);
    defer area.destroy();
    var g = game_fixture.loneFoe(.mimic, 1, area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    const f = &g.foes[0];
    f.windUpMove(@import("mimic.zig").Move, .grab);
    f.timer = sim_time.tick;
    var d = Driver{};
    d.advance(&g, sim_time.tick, .{}, &map, area);
    try std.testing.expect(g.grabber() == f and !g.script.prompt_ready);
    d.advance(&g, sim_time.tick, .{ .interact = true }, &map, area);
    try std.testing.expect(!g.script.flags.isSet(0));
    f.hp = 0;
    d.advance(&g, sim_time.tick, .{}, &map, area);
    try std.testing.expect(g.script.prompt_ready);
    d.advance(&g, sim_time.tick, .{ .interact = true }, &map, area);
    try std.testing.expect(g.script.flags.isSet(0));
}

test "a held cave-in allows just enough movement to clear a blocked landing" {
    const scripting = @import("map_script.zig");
    var map = world.World{};
    defer map.deinit();
    const location = try scripting.LocationName.fromSlice("collapse");
    const name = map_names.boundedName(location.items());
    const id = try map.add(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 6, .d = 6 }, .location_name = name });
    _ = try map.add(.{ .kind = .boulder, .x = 0, .z = 0, .location_name = name });
    const flag = try map.script.addFlag();
    _ = try map.script.addTrigger();
    _ = try map.script.addTrigger();
    const collapse, const reacted = .{ &map.script.triggers.items[0], &map.script.triggers.items[1] };
    collapse.event = .interact;
    collapse.location = location;
    collapse.hold_for_boulders = true;
    collapse.actions.values.appendAssumeCapacity(.{ .kind = .collapse_boulders });
    reacted.event = .boulders_landed;
    reacted.location = location;
    reacted.hold_for_boulders = true;
    reacted.actions.values.appendAssumeCapacity(.{ .kind = .set_flag, .target = flag });

    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    var d = Driver{};
    const start = g.pos;
    const move = v(1, 0, 0);
    d.advance(&g, sim_time.tick, .{ .move = move }, &map, area);
    try std.testing.expect(g.pos.x > start.x);
    try std.testing.expect(area.dropBoulders()[0].age == null);

    g.hazards.root = hazard_model.root_time;
    d.advance(&g, sim_time.tick, .{ .interact = true }, &map, area);
    try std.testing.expect(g.hazards.root < hazard_model.root_time - sim_time.tick);
    try std.testing.expect(!g.script.prompt_ready and area.dropBoulders()[0].age == null);
    g.hazards.tear();

    d.advance(&g, sim_time.tick, .{ .interact = true }, &map, area);
    for (0..sim_time.ticksOf(arena.DropBoulder.fall_time + 0.1)) |_| d.advance(&g, sim_time.tick, .{}, &map, area);
    try std.testing.expectEqual(.pending, area.boulderState(id));
    try std.testing.expect(!g.script.flags.isSet(0));
    g.current.action = .roll;
    d.advance(&g, sim_time.tick, .{ .move = move, .roll = true }, &map, area);
    try std.testing.expectEqual(.idle, g.current.action);
    for (0..sim_time.ticksOf(2)) |_| {
        d.advance(&g, sim_time.tick, .{ .move = move }, &map, area);
        if (g.script.flags.isSet(0)) break;
    }
    try std.testing.expectEqual(.landed, area.boulderState(id));
    try std.testing.expect(g.script.flags.isSet(0));
}

test "a held cave-in lets a climber release a reserved ladder foot" {
    var map = world.World{};
    defer map.deinit();
    const ladder_z = game_fixture.cliff_ladder.z;
    _ = try game_fixture.ladderCliff(&map, false);
    const name = map_names.boundedName("collapse");
    const foot = -terrain.Ladder.foot_standoff;
    const id = try map.add(.{ .kind = .location, .x = foot, .z = ladder_z, .shape = .{ .w = 1, .d = 1 }, .location_name = name });
    _ = try map.add(.{ .kind = .boulder, .x = foot, .z = ladder_z, .scale = 0.5, .location_name = name });
    _ = try map.script.addTrigger();
    const collapse = &map.script.triggers.items[0];
    collapse.event = .boulders_landed;
    collapse.location = try @import("map_script.zig").LocationName.fromSlice(name.constSlice());
    collapse.hold_for_boulders = true;
    const flag = try map.script.addFlag();
    collapse.actions.values.appendAssumeCapacity(.{ .kind = .set_flag, .target = flag });

    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.pos = v(foot, 0, ladder_z);
    g.face = v(1, 0, 0);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.climb != null);
    var d = Driver{};
    for (0..sim_time.ticksOf(4)) |_| {
        d.advance(&g, sim_time.tick, .{ .move = v(0, 0, -1) }, &map, area);
        if (g.script.flags.isSet(0)) break;
    }
    try std.testing.expect(g.climb == null and g.pos.y >= terrain.step);
    try std.testing.expectEqual(.landed, area.boulderState(id));
    try std.testing.expect(g.script.flags.isSet(0));
}

test "the first cave seals the approach before the Wanderer reacts" {
    var map = try map_bundle.loadBundled(map_bundle.first_cave);
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    const trigger = map.namedLocation(first_cave_in.approach).?;
    const cave_in = map.namedLocation(first_cave_in.boulders).?;
    try std.testing.expectEqual(@as(usize, 4), area.dropBoulders().len);
    for (area.dropBoulders()) |*boulder| {
        const start = boulder.pose(area.groundMap()).foot;
        const end = boulder.impactPoint();
        try std.testing.expect(cave_in.region().contains(start.x, start.z) and cave_in.region().contains(end.x, end.z));
        try std.testing.expect(start.y > end.y);
    }

    const radius = arena.actor_radius / 2;
    const gap = v(-6.7, 0, 17.25);
    try std.testing.expect(area.fitsAt(gap, radius));
    var d = Driver{};
    d.advance(&g, sim_time.tick, .{}, &map, area);
    try std.testing.expect(area.dropBoulders()[0].age == null);
    g.pos = area.grounded(first_cave_in.lookout(trigger.*));
    g.face = v(0, 0, -1);
    const observation = g.pos;
    const initial_face = g.face;
    const toward = calc.dirXZ(g.pos, area.boulderCenter(cave_in.id).?);
    try std.testing.expect(trigger.region().contains(g.pos.x, g.pos.z));
    const ramp_foot = v(-4, 0, 18);
    try std.testing.expect(try canWalkBetween(area, g.pos, ramp_foot, radius));
    var saw_motion = false;
    var felt_impact = false;
    var effects: std.EnumSet(@import("fx.zig").Kind) = .initEmpty();
    var settle_tick: ?usize = null;
    var saw_turn = false;
    for (0..sim_time.ticksOf(3)) |i| {
        d.advance(&g, sim_time.tick, .{ .move = v(0, 0, 1), .run = true, .roll = true, .interact = true }, &map, area);
        const boulder = &area.dropBoulders()[0];
        try std.testing.expectEqual(observation, g.pos);
        if (area.boulderState(cave_in.id) == .landed and settle_tick == null) settle_tick = i;
        if (settle_tick == null or settle_tick.? == i) {
            try std.testing.expectEqual(initial_face, g.face);
            try std.testing.expectEqual(@as(f32, 0), g.startled);
            try std.testing.expect(!g.script.active);
        } else if (i == settle_tick.? + 1) {
            try std.testing.expect(!std.meta.eql(initial_face, g.face) and g.startled > 0);
            saw_turn = true;
        }
        if (!boulder.landed() and boulder.pose(area.groundMap()).foot.x > -9.45) saw_motion = true;
        felt_impact = felt_impact or g.feel.shake > 0.3;
        for (&g.fx.particles) |*p| if (p.life > 0) {
            effects.insert(p.kind);
        };
        if (g.script.active) break;
    } else return error.MissingCaveInDialogue;
    try std.testing.expect(saw_motion and felt_impact and saw_turn);
    try std.testing.expect(effects.supersetOf(.initMany(&.{ .landing_dust, .cave_smoke, .stone_chip })));
    try std.testing.expect(calc.dotXZ(g.face, toward) > 0.999);
    try std.testing.expect(calc.distSquaredXZ(g.cameraFocus(), g.focusPoint()) > 1);
    try std.testing.expectEqual(arena.Arena.BoulderState.landed, area.boulderState(cave_in.id));
    try std.testing.expectEqual(@as(usize, 4), area.landedBoulderBlocks().len);
    if (try canWalkBetween(area, observation, ramp_foot, radius)) return error.RampStillReachableAfterCaveIn;
    const chest = g.chests.constSlice()[0].at.block();
    const chest_front = chest.world(0, chest.d + arena.actor_radius + 0.12);
    const chest_access = area.grounded(v(chest_front.x, 0, chest_front.y));
    const exit_door = for (g.caves.constSlice()) |c| {
        if (c.at.kind == .vine_cave) break c.at;
    } else return error.MissingTutorialExit;
    if (!try canWalkBetween(area, observation, chest_access, arena.actor_radius)) return error.SwordChestBlockedByCaveIn;
    if (!try canWalkBetween(area, chest_access, exit_door.landing(), arena.actor_radius)) return error.VineExitUnreachable;
    for (0..231) |i| {
        const x = -9 + @as(f32, @floatFromInt(i)) * 0.02;
        if (area.fitsAt(v(x, 0, gap.z), radius)) {
            std.debug.print("open retreat at x={d}\n", .{x});
            return error.CaveInLeavesGap;
        }
    }
    const line = map.script.line(g.script.shown).?;
    try std.testing.expectEqualStrings("...!", line.text.items());
    try std.testing.expectEqual(@as(@import("map_script.zig").Portrait, .hero), line.portrait);
    g.script.choose(&map.script, 0);
    d.advance(&g, sim_time.tick, .{ .move = v(0, 0, -1) }, &map, area);
    try std.testing.expect(g.pos.z < observation.z);
    for (0..sim_time.ticksOf(0.5)) |_| d.advance(&g, sim_time.tick, .{}, &map, area);
    try std.testing.expectEqual(g.focusPoint(), g.cameraFocus());
}

fn canWalkBetween(area: *const arena.Arena, start: V, finish: V, radius: f32) !bool {
    const first = terrain.cellAt(start.x, start.z).?;
    const last = terrain.cellAt(finish.x, finish.z).?;
    var visited: terrain.CellSet = .empty;
    defer visited.deinit();
    var queue = std.ArrayList(usize).init(std.testing.allocator);
    defer queue.deinit();
    try queue.append(first);
    visited.set(first);
    var next: usize = 0;
    while (next < queue.items.len) : (next += 1) {
        const cell = queue.items[next];
        if (cell == last) return true;
        const point = caveRoutePoint(area, cell);
        for (terrain.grid_steps ++ terrain.turns) |step| {
            const neighbor = terrain.neighbor(cell, step[0], step[1]) orelse continue;
            if (visited.isSet(neighbor)) continue;
            const dest = caveRoutePoint(area, neighbor);
            if (!area.fitsAt(dest, radius)) continue;
            const got = area.moveWithRadius(point, dest, radius);
            if (calc.distSquaredXZ(got, dest) > 0.00001) continue;
            try queue.append(neighbor);
            visited.set(neighbor);
        }
        for (area.groundMap().ladders.constSlice()) |ladder| {
            if (!ladder.usable) continue;
            const foot = ladder.endpoint(.foot);
            const top = ladder.endpoint(.top);
            const low = terrain.cellAt(foot.x, foot.z) orelse continue;
            const high = terrain.cellAt(top.x, top.z) orelse continue;
            const neighbor = if (cell == low) high else if (cell == high) low else continue;
            if (visited.isSet(neighbor)) continue;
            try queue.append(neighbor);
            visited.set(neighbor);
        }
    }
    return false;
}

fn caveRoutePoint(area: *const arena.Arena, cell: usize) V {
    const ground = area.groundMap();
    for (ground.ladders.constSlice()) |ladder| {
        if (!ladder.usable) continue;
        for ([_]V{ ladder.endpoint(.foot), ladder.endpoint(.top) }) |point| {
            if (terrain.cellAt(point.x, point.z) == cell) return point;
        }
    }
    const at = ground.routePoint(cell);
    return area.grounded(v(at[0], 0, at[1]));
}

test "a sub-tick attack preserves its direction and is spent once" {
    const area = try arena.testArena();
    defer area.destroy();
    var d = Driver{};
    var g = sim.Game.fresh(area);
    defer g.deinit();
    d.advance(&g, sim_time.tick * 0.4, .{ .attack = true, .aim = v(1, 0, 0) }, null, area);
    try std.testing.expectEqual(.idle, g.current.action);
    d.advance(&g, sim_time.tick * 0.7, .{}, null, area);
    try std.testing.expectEqual(.swing, g.current.action);
    try std.testing.expect(g.aimFacing().x > 0.99 and !d.pending.attack);
    d.advance(&g, sim_time.tick * 5, .{}, null, area);
    try std.testing.expect(g.face.x > 0.99);
}

test "a sub-tick bow swap reaches the next attack once across catch-up ticks" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    var d = Driver{};
    d.advance(&g, sim_time.tick * 0.3, .{ .swap_weapon = true }, null, area);
    try std.testing.expectEqual(hero_action.Weapon.sword, g.weapon());
    d.advance(&g, sim_time.tick * 2.2, .{ .attack = true }, null, area);
    try std.testing.expect(g.weapon() == .bow and g.current.action == .quick_shot and !d.pending.swap_weapon);
}

test "a charged bow sees held input on every catch-up tick and fires on release" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.with(.{ .arrows = @as(u8, 2), .loadout = progression.Loadout{ .right_slot = 1 } }, area);
    defer g.deinit();
    g.clearFoes();
    var d = Driver{};
    d.advance(&g, sim_time.tick / 2, .{ .heavy = true, .heavy_held = true }, null, area);
    for (0..20) |_| d.advance(&g, max_frame_dt, .{ .heavy_held = true }, null, area);
    try std.testing.expect(g.current.action == .charged_shot and g.holdsCharge() and g.traveler.arrows == 2);
    d.lag = 0;
    d.advance(&g, sim_time.tick * 0.35, .{ .aim = v(1, 0, 0) }, null, area);
    try std.testing.expect(g.traveler.arrows == 2);
    d.advance(&g, sim_time.tick * 0.8, .{ .heavy = true, .heavy_held = true }, null, area);
    try std.testing.expect(!g.holdsCharge() and g.traveler.arrows == 1 and g.queue.action == .charged_shot);
    try std.testing.expectEqual(hero_action.Charge.Phase.drawing, g.queue.charge.?.phase);
    try std.testing.expectApproxEqAbs(@as(f32, 1), g.aimFacing().x, 0.001);
}

test "an off-hand tap commits the cast even if the next press is held" {
    const area = try arena.testArena();
    defer area.destroy();
    var loadout = progression.Loadout{};
    loadout.put(.left, 0, .wand);
    var g = sim.Game.with(.{ .pos = calc.zero, .loadout = loadout, .memorized = progression.Spell.firebolt }, area);
    defer g.deinit();
    g.clearFoes();
    var d = Driver{};
    d.advance(&g, sim_time.tick * 0.3, .{ .guard = true, .guard_pressed = true }, null, area);
    d.advance(&g, sim_time.tick * 0.3, .{ .guard_release_aim = v(1, 0, 0) }, null, area);
    d.advance(&g, sim_time.tick * 0.5, .{ .guard = true, .guard_pressed = true, .aim = v(0, 0, -1) }, null, area);
    try std.testing.expect(g.current.action == .cast and g.current.charge.?.phase == .committed);
    try std.testing.expectApproxEqAbs(@as(f32, 1), g.aimFacing().x, 0.001);
    d.advance(&g, max_frame_dt, .{ .guard = true }, null, area);
    for (0..sim_time.ticksOf(0.5)) |_| {
        if (g.firebolts.len != 0) break;
        d.advance(&g, sim_time.tick, .{ .guard = true }, null, area);
    }
    try std.testing.expect(g.firebolts.len == 1);
}

test "a later guard press leaves a buffered strike aimed at its target" {
    const area = try arena.testArena();
    defer area.destroy();
    var d = Driver{};
    var g = sim.Game.fresh(area);
    defer g.deinit();
    d.advance(&g, sim_time.tick * 0.3, .{ .attack = true, .aim = v(1, 0, 0) }, null, area);
    d.advance(&g, sim_time.tick * 0.8, .{ .guard_pressed = true, .aim = v(0, 0, -1) }, null, area);
    try std.testing.expectEqual(.swing, g.current.action);
    try std.testing.expect(g.aimFacing().x > 0.99);
}

test "an unaffordable strike stays queued toward its target while guarding elsewhere" {
    const area = try arena.testArena();
    defer area.destroy();
    var d = Driver{};
    var g = sim.Game.with(.{ .stamina = 0 }, area);
    defer g.deinit();
    d.advance(&g, sim_time.tick * 0.3, .{ .attack = true, .aim = v(1, 0, 0) }, null, area);
    d.advance(&g, sim_time.tick * 0.8, .{ .guard_pressed = true, .aim = v(0, 0, -1) }, null, area);
    try std.testing.expectEqual(.idle, g.current.action);
    try std.testing.expectEqual(.swing, g.queue.action);
    try std.testing.expect(g.queue.direction.x > 0.99 and g.guard and g.face.z < -0.99);
}

test "latest combat sample wins and simultaneous attacks keep simulation priority" {
    const area = try arena.testArena();
    defer area.destroy();
    var d = Driver{};
    var g = sim.Game.fresh(area);
    defer g.deinit();
    d.advance(&g, sim_time.tick * 0.3, .{ .roll = true, .move = v(1, 0, 0) }, null, area);
    d.advance(&g, sim_time.tick * 0.8, .{ .heavy = true, .attack = true, .aim = v(0, 0, -1) }, null, area);
    try std.testing.expectEqual(.heavy, g.current.action);
    try std.testing.expect(g.face.z < -0.99);
}

test "a stationary roll uses the target acquired in the same tick" {
    const area = try arena.testArena();
    defer area.destroy();
    var d = Driver{};
    var g = sim.Game.with(.{ .pos = calc.zero }, area);
    defer g.deinit();
    g.foes[0].pos = v(2, 0, 0);
    d.advance(&g, sim_time.tick, .{ .toggle_lock = true, .roll = true }, null, area);
    try std.testing.expect(g.lockedFoe() == 0 and g.current.action == .roll and g.current.roll_heading.x > 0.99);
}

test "confusion preserves explicit attack aim and idle facing" {
    const facing = v(0, 0, 1);
    for ([_]hero_action.Input{
        .{ .aim = facing, .move = v(1, 0, 0) },
        .{ .move = v(0.01, 0, 0) },
    }) |initial| {
        var input = initial;
        input.combat_press = input.bufferedPress(facing, false);
        input.reverseMovement();
        try std.testing.expectEqual(facing, input.combat_press.?.direction);
    }
}

test "a confused off-hand attack remembers that guard aim came from movement" {
    const area = try arena.testArena();
    defer area.destroy();
    var loadout = progression.Loadout{};
    loadout.put(.left, 0, .mace);
    var g = sim.Game.with(.{ .loadout = loadout }, area);
    defer g.deinit();
    g.traveler.ailments.confused.remaining = 1;
    var d = Driver{};
    d.advance(&g, sim_time.tick * 0.4, .{ .guard_pressed = true, .move = v(1, 0, 0) }, null, area);
    d.advance(&g, sim_time.tick * 0.7, .{}, null, area);
    try std.testing.expectEqual(.swing, g.current.action);
    try std.testing.expect(g.aimFacing().x < -0.99);
}

test "confusion reverses a moving dodge equally for direct and buffered presses" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ true, false }) |buffered| {
        var g = sim.Game.with(.{ .target = @import("targeting.zig").Target{ .foe = 0 } }, area);
        defer g.deinit();
        g.traveler.ailments.confused.remaining = 1;
        const input = hero_action.Input{ .roll = true, .move = v(1, 0, 0) };
        if (buffered) {
            var d = Driver{};
            d.advance(&g, sim_time.tick * 0.4, input, null, area);
            d.advance(&g, sim_time.tick * 0.7, .{}, null, area);
        } else g.update(input, area);
        try std.testing.expectEqual(.roll, g.current.action);
        try std.testing.expect(g.current.roll_heading.x < -0.99);
    }
}

test "a sub-tick sideways dodge keeps its direction under lock" {
    const area = try arena.testArena();
    defer area.destroy();
    var d = Driver{};
    var g = sim.Game.with(.{ .target = @import("targeting.zig").Target{ .foe = 0 } }, area);
    defer g.deinit();
    d.advance(&g, sim_time.tick * 0.4, .{ .roll = true, .move = v(1, 0, 0) }, null, area);
    d.advance(&g, sim_time.tick * 0.7, .{}, null, area);
    try std.testing.expectEqual(.roll, g.current.action);
    try std.testing.expect(g.current.roll_heading.x > 0.99);
}
