const std = @import("std");
const calc = @import("calc.zig");
const sim = @import("game.zig");
const vision = @import("vision.zig");
const arena = @import("arena.zig");
const navigation = @import("arena_navigation.zig");
const terrain = @import("terrain.zig");
const world = @import("world.zig");
const frame_watch = @import("frame_watch.zig");

const cycle_seconds = 10 * 60;
pub const frames_per_second = 60;
pub const frame_dt: f32 = 1.0 / @as(f32, frames_per_second);
pub const max_frame_dt: f32 = 0.1;
const continuous_controls = [_]sim.Input.Field{ .move, .run, .aim, .guard, .heavy_held };

pub fn passTime(phase: f32, dt: f32, advance: bool) f32 {
    const start = if (advance) @mod(phase + vision.six_hours, 1) else phase;
    return @mod(start + dt / cycle_seconds, 1);
}

test "the play clock advances by elapsed time and wraps a six-hour jump" {
    const elapsed = cycle_seconds / 8;
    const late = passTime(vision.midnight, elapsed, false);
    try std.testing.expectEqual(@as(f32, 0.875), late);
    try std.testing.expectEqual(vision.noon, passTime(late, elapsed, true));
}

pub const Driver = struct {
    lag: f32 = 0,
    pending: sim.Input = .{},

    pub fn run(d: *Driver, g: *sim.Game, phase: *f32, elapsed: f32, input: sim.Input, advance_clock: bool, area: *arena.Arena) void {
        phase.* = passTime(phase.*, elapsed, advance_clock);
        g.vision.setPhase(lightPhase(phase.*, area), elapsed);
        d.advance(g, elapsed, input, area);
    }

    fn advance(d: *Driver, g: *sim.Game, elapsed: f32, input: sim.Input, area: *arena.Arena) void {
        d.lag += @min(elapsed, max_frame_dt);
        if (d.pending.heavy_release_aim == null and d.pending.heavy_held and !input.heavy_held) d.pending.heavy_release_aim = input.aim;
        if (d.pending.guard_release_aim == null and d.pending.guard and !input.guard) d.pending.guard_release_aim = input.guard_release_aim orelse input.aim;
        var held = sim.Input{};
        inline for (continuous_controls) |field| {
            const name = @tagName(field);
            @field(held, name) = @field(input, name);
            if (field != .aim or !d.pending.guard_pressed) @field(d.pending, name) = @field(held, name);
        }
        if (input.toggle_lock) d.pending.toggle_lock = !d.pending.toggle_lock;
        if (input.swap_weapon) d.pending.swap_weapon = !d.pending.swap_weapon;
        if (input.swap_left) d.pending.swap_left = !d.pending.swap_left;
        if (input.flick_target) |flick| d.pending.flick_target = flick;
        if (input.cycle_target != 0) d.pending.cycle_target = input.cycle_target;
        if (input.guard_pressed) {
            const aim = input.facingDirection();
            d.pending.aim = calc.directionOrFacing(aim, g.face);
        }
        if (input.requestedAction() != .idle) {
            inline for (sim.Input.combat_presses) |press| @field(d.pending, @tagName(press.field)) = @field(input, @tagName(press.field));
            d.pending.combat_press = .{
                .direction = calc.directionOrFacing(input.combatDirection(), g.face),
                .moving_roll = input.movingRoll(),
            };
        }
        inline for (sim.Input.latched_presses) |press| {
            const name = @tagName(press);
            @field(d.pending, name) = @field(d.pending, name) or @field(input, name);
        }
        area.startPursuits();
        var ticks: usize = 0;
        while (d.lag >= sim.tick) : (ticks += 1) {
            g.advanceTick(d.pending, area);
            d.pending = held;
            d.lag -= sim.tick;
            if (g.cave_request != null) {
                ticks += 1;
                d.* = .{};
                break;
            }
            if (d.lag >= sim.tick) g.vision.track(g.pos, area);
        }
        frame_watch.ticked(ticks);
        frame_watch.count(.route_cells, navigation.search_budget - area.navigation.spare);
        frame_watch.lap(.sim);
        g.vision.reveal(g.pos, area);
        frame_watch.lap(.reveal);
    }
};

pub fn freshGame(phase: f32, area: *arena.Arena) sim.Game {
    var g: sim.Game = undefined;
    restart(&g, phase, area);
    return g;
}

pub fn restart(g: *sim.Game, phase: f32, area: *arena.Arena) void {
    g.reset(area);
    prime(g, phase, area);
}

pub fn rise(g: *sim.Game, phase: f32, area: *arena.Arena) void {
    g.rise(area);
    prime(g, phase, area);
}

pub fn lightPhase(phase: f32, area: *const arena.Arena) f32 {
    return if (area.underground()) vision.midnight else phase;
}

pub fn prime(g: *sim.Game, phase: f32, area: *arena.Arena) void {
    g.vision.setPhase(lightPhase(phase, area), null);
    g.vision.reveal(g.pos, area);
}

test "a slow frame's catch-up ticks share one pursuit search budget" {
    var w = world.World{ .floor_w = world.max_floor, .floor_d = world.max_floor };
    defer w.deinit();
    terrain.paint(&w, -2, 2, -40, 40, 1);
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.load(&w);
    var g = sim.Game.with(.{ .pos = sim.v(60, 0, 0.25) }, area);
    g.clearFoes();
    g.foes[0] = .spawn(.pib, sim.v(-60, 0, 0.25));
    g.foes[0].state = .chase;
    var d = Driver{};
    d.advance(&g, max_frame_dt, .{}, area);
    try std.testing.expect(max_frame_dt / sim.tick > 2);
    const search = &area.navigation.searches[1].paths;
    try std.testing.expect(search.frontier.count() > 0);
    try std.testing.expectEqual(navigation.search_budget, search.final.bits.count());
}

test "a sub-tick attack preserves its direction and is spent once" {
    const area = try arena.testArena();
    defer area.destroy();
    var d = Driver{};
    var g = sim.Game.fresh(area);
    d.advance(&g, sim.tick * 0.4, .{ .attack = true, .aim = sim.v(1, 0, 0) }, area);
    try std.testing.expectEqual(.idle, g.action);
    d.advance(&g, sim.tick * 0.7, .{}, area);
    try std.testing.expectEqual(.swing, g.action);
    try std.testing.expect(g.face.x > 0.99 and !d.pending.attack);
}

test "a sub-tick bow swap reaches the next attack once across catch-up ticks" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.fresh(area);
    var d = Driver{};
    d.advance(&g, sim.tick * 0.3, .{ .swap_weapon = true }, area);
    try std.testing.expectEqual(sim.Weapon.sword, g.weapon());
    d.advance(&g, sim.tick * 2.2, .{ .attack = true }, area);
    try std.testing.expect(g.weapon() == .bow and g.action == .quick_shot and !d.pending.swap_weapon);
}

test "a charged bow sees held input on every catch-up tick and fires on release" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.with(.{ .arrows = @as(u8, 2), .loadout = sim.progression.Loadout{ .right_slot = 1 } }, area);
    g.clearFoes();
    var d = Driver{};
    d.advance(&g, sim.tick / 2, .{ .heavy = true, .heavy_held = true }, area);
    for (0..20) |_| d.advance(&g, max_frame_dt, .{ .heavy_held = true }, area);
    try std.testing.expect(g.action == .charged_shot and g.holdsCharge() and g.arrows == 2);
    d.lag = 0;
    d.advance(&g, sim.tick * 0.35, .{ .aim = sim.v(1, 0, 0) }, area);
    try std.testing.expect(g.arrows == 2);
    d.advance(&g, sim.tick * 0.8, .{ .heavy = true, .heavy_held = true }, area);
    try std.testing.expect(!g.holdsCharge() and g.arrows == 1 and g.queued == .charged_shot);
    try std.testing.expectApproxEqAbs(@as(f32, 1), g.face.x, 0.001);
}

test "an off-hand tap commits the cast even if the next press is held" {
    const area = try arena.testArena();
    defer area.destroy();
    var loadout = sim.progression.Loadout{};
    loadout.put(.left, 0, .wand);
    var g = sim.Game.with(.{ .pos = sim.zero, .loadout = loadout, .memorized = sim.progression.Spell.firebolt }, area);
    g.clearFoes();
    var d = Driver{};
    d.advance(&g, sim.tick * 0.4, .{ .guard = true, .guard_pressed = true }, area);
    d.advance(&g, sim.tick * 0.7, .{ .guard_release_aim = sim.v(1, 0, 0) }, area);
    try std.testing.expect(g.action == .cast and !g.holdsCharge());
    try std.testing.expectApproxEqAbs(@as(f32, 1), g.face.x, 0.001);
    d.advance(&g, sim.tick, .{ .guard = true, .guard_pressed = true }, area);
    d.advance(&g, max_frame_dt, .{ .guard = true }, area);
    for (0..sim.ticksOf(0.5)) |_| {
        if (g.firebolts.len != 0) break;
        d.advance(&g, sim.tick, .{ .guard = true }, area);
    }
    try std.testing.expect(g.firebolts.len == 1);
}

test "a later guard press leaves a buffered strike aimed at its target" {
    const area = try arena.testArena();
    defer area.destroy();
    var d = Driver{};
    var g = sim.Game.fresh(area);
    d.advance(&g, sim.tick * 0.3, .{ .attack = true, .aim = sim.v(1, 0, 0) }, area);
    d.advance(&g, sim.tick * 0.8, .{ .guard_pressed = true, .aim = sim.v(0, 0, -1) }, area);
    try std.testing.expectEqual(.swing, g.action);
    try std.testing.expect(g.face.x > 0.99);
}

test "an unaffordable strike stays queued toward its target while guarding elsewhere" {
    const area = try arena.testArena();
    defer area.destroy();
    var d = Driver{};
    var g = sim.Game.with(.{ .stamina = 0 }, area);
    d.advance(&g, sim.tick * 0.3, .{ .attack = true, .aim = sim.v(1, 0, 0) }, area);
    d.advance(&g, sim.tick * 0.8, .{ .guard_pressed = true, .aim = sim.v(0, 0, -1) }, area);
    try std.testing.expectEqual(.idle, g.action);
    try std.testing.expectEqual(.swing, g.queued);
    try std.testing.expect(g.queue_direction.x > 0.99 and g.guard and g.face.z < -0.99);
}

test "latest combat sample wins and simultaneous attacks keep simulation priority" {
    const area = try arena.testArena();
    defer area.destroy();
    var d = Driver{};
    var g = sim.Game.fresh(area);
    d.advance(&g, sim.tick * 0.3, .{ .roll = true, .move = sim.v(1, 0, 0) }, area);
    d.advance(&g, sim.tick * 0.8, .{ .heavy = true, .attack = true, .aim = sim.v(0, 0, -1) }, area);
    try std.testing.expectEqual(.heavy, g.action);
    try std.testing.expect(g.face.z < -0.99);
}

test "a stationary roll uses the target acquired in the same tick" {
    const area = try arena.testArena();
    defer area.destroy();
    var d = Driver{};
    var g = sim.Game.with(.{ .pos = sim.zero }, area);
    g.foes[0].pos = sim.v(2, 0, 0);
    d.advance(&g, sim.tick, .{ .toggle_lock = true, .roll = true }, area);
    try std.testing.expect(g.target == 0 and g.action == .roll and g.roll_heading.x > 0.99);
}

test "a sub-tick sideways dodge keeps its direction under lock" {
    const area = try arena.testArena();
    defer area.destroy();
    var d = Driver{};
    var g = sim.Game.with(.{ .target = 0 }, area);
    d.advance(&g, sim.tick * 0.4, .{ .roll = true, .move = sim.v(1, 0, 0) }, area);
    d.advance(&g, sim.tick * 0.7, .{}, area);
    try std.testing.expectEqual(.roll, g.action);
    try std.testing.expect(g.face.x > 0.99);
}
