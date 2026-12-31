const std = @import("std");
const crystalline_bud = @import("crystalline_bud.zig");
const foe_model = @import("foe.zig");
const game_hero = @import("game_hero.zig");
const game_rest = @import("game_rest.zig");
const map_script = @import("map_script.zig");
const tick = @import("sim_time.zig").tick;
const Game = @import("game.zig").Game;

pub const cut_percent = 25;

pub const Robbery = struct {
    stage: enum { none, owed, spoken } = .none,
    age: f32 = 0,
};

pub fn cut(fragments: u16) u16 {
    return @intCast(std.math.divCeil(u32, @as(u32, fragments) * cut_percent, 100) catch unreachable);
}

pub fn mark(g: *Game, killer: ?foe_model.FoeKind) void {
    if (@import("bandit.zig").Breed.of(killer orelse return) == null) return;
    if (game_rest.budOnMap(g) == null or !lordStands(g)) return;
    g.robbery = .{ .stage = .owed };
}

pub fn advance(g: *Game) bool {
    const r = &g.robbery;
    if (r.stage == .none) return false;
    if (g.script.engaged()) return true;
    if (r.stage == .spoken) {
        take(g);
        r.stage = .none;
        return false;
    }
    r.age += tick;
    if (g.slump() < 1) return true;
    r.stage = .spoken;
    game_hero.say(g, &map_script.robbery_line);
    return true;
}

fn take(g: *Game) void {
    const bud = game_rest.budOnMap(g) orelse return;
    const left = bud.fragments - cut(bud.fragments);
    if (left > 0) {
        g.traveler.bud.?.fragments = left;
        return;
    }
    if (!bud.waiting) g.fading_bud = crystalline_bud.Fade.start(bud, g.time, false);
    g.traveler.bud = null;
}

fn lordStands(g: *const Game) bool {
    for (g.foes) |*f| if (f.kind == .bandit_lord and f.hp > 0) return true;
    return false;
}
