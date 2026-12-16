const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const foe_model = @import("foe.zig");
const sim_time = @import("sim_time.zig");
const hero_action = @import("hero_action.zig");
const crystal_model = @import("crystal.zig");
const game = @import("game.zig");

const V = rl.Vector3;
const v = V.init;
const tick = sim_time.tick;
const FoeKind = foe_model.FoeKind;
const Foe = foe_model.Foe;
const zero = game.zero;
const Game = game.Game;

pub const burrow_yard =
    \\version: 5
    \\floor: 28 28
    \\start: 8 0
    \\at: twinned_centipede 0 0
;

// A pib that survives one heavy, so partial damage stays observable.
pub const sturdy_hp = 5;
pub fn sturdy(f: *Foe) void {
    f.hp = sturdy_hp;
    f.max_hp = sturdy_hp;
}

pub fn gateZ(area: *arena.Arena) f32 {
    return area.gates()[0].z;
}

pub fn advance(g: *Game, count: usize, input: hero_action.Input, area: *arena.Arena) void {
    for (0..count) |_| g.update(input, area);
}

pub fn parryDuelHit(g: *Game, area: *arena.Arena) void {
    for (&g.foes) |*f| if (f.state == .windup) {
        f.timer = 10 * tick;
    };
    g.update(.{ .parry = true }, area);
    advance(g, 10, .{}, area);
}

pub fn crystalTestWorld(w: *@import("world.zig").World) !void {
    w.start = .{ .x = 0, .z = crystal_model.seat_gap + 0.3 };
    _ = try w.add(.{ .kind = .crystal, .x = 0, .z = 0 });
    _ = try w.add(.{ .kind = .pib, .x = 9, .z = 0 });
    _ = try w.add(.{ .kind = .chest, .x = -6, .z = 0 });
    _ = try w.add(.{ .kind = .cracked_soul, .x = -6, .z = 4 });
}

pub fn restUntilRenewed(g: *Game, area: *arena.Arena) !void {
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.resting != null);
    while (!g.resting.?.renewed) g.update(.{}, area);
}

pub fn loadedArena(map: *@import("world.zig").World) !*arena.Arena {
    const area = try arena.Arena.create();
    errdefer area.destroy();
    try area.load(map);
    return area;
}

pub fn loneSlime(kind: FoeKind, area: *arena.Arena) Game {
    var g = Game.with(.{ .pos = zero }, area);
    g.clearFoes();
    g.foes[0] = .spawn(kind, v(0, 0, -1.2));
    return g;
}

pub fn living(g: *const Game) usize {
    var count: usize = 0;
    for (g.foes) |f| count += @intFromBool(f.hp > 0);
    return count;
}

pub fn loneGolem(distance: f32, area: *arena.Arena) Game {
    var g = Game.with(.{ .pos = zero, .face = v(0, 0, -1) }, area);
    g.clearFoes();
    g.foes[0] = .spawn(.golem, v(0, 0, -distance));
    g.foes[0].state = .chase;
    return g;
}

pub fn onTerrainMap(area: *arena.Arena) !void {
    const world = @import("world.zig");
    var w = try world.loadBundled(world.terrain_fixture);
    defer w.deinit();
    try area.load(&w);
}
