const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const game = @import("game.zig");
const game_attack = @import("game_attack.zig");
const game_harm = @import("game_harm.zig");
const game_hero = @import("game_hero.zig");
const game_projectiles = @import("game_projectiles.zig");
const hero_action = @import("hero_action.zig");
const hookshot = @import("hookshot.zig");
const interaction = @import("interaction.zig");
const projectiles = @import("projectile.zig");
const tick = @import("sim_time.zig").tick;

const Game = game.Game;
const sparks = game_projectiles.Sparks{ .count = 7, .power = 0.55 };
const level_pitch: f32 = -0.05;

pub fn fireAt(g: *Game, pole: usize, area: *arena.Arena) void {
    const holding = g.traveler.loadout.handHolding(.hookshot);
    game_hero.halt(g);
    g.face = calc.faceToward(g.pos, area.hookPoles()[pole].foot, g.face);
    game_attack.beginAction(g, .hook, .hookshot, holding == .left, null);
    g.current.borrowed = holding == null;
    g.current.hook_pole = pole;
}

pub fn aim(g: *Game, area: *arena.Arena) void {
    const poles = area.hookPoles();
    const pole = g.current.hook_pole orelse
        if (g.target == null) interaction.poleAhead(&g.interactionView(), .aimed, area) else null;
    if (pole) |i| g.face = calc.faceToward(g.pos, poles[i].foot, g.face) else g.face = g.lockedFacing(g.face) orelse g.face;
    const held = hookshot.grip(g.pos, g.face, g.current.left);
    g.hook_direction = if (pole) |i| hookshot.directionTo(held, poles[i].ring) else g.aimProjectile(held, level_pitch);
}

pub fn fire(g: *Game, area: *arena.Arena) void {
    game_harm.jolt(&g.feel, .{ .high = hero_action.hook_shot.rumble });
    @import("sound_bank.zig").emit(.hook_fire);
    const held = hookshot.grip(g.pos, g.face, g.current.left);
    const tip = hookshot.loadedTip(held, g.hook_direction);
    if (!game_projectiles.clearLaunch(&g.fx, .init(g.pos.x, held.y, g.pos.z), tip, g.hook_direction.negate(), sparks, area)) return;
    g.hook = .{ .flight = .{ .tip = tip, .dir = g.hook_direction }, .left = g.current.left };
}

pub fn advance(g: *Game, area: *arena.Arena, can_hit: bool) void {
    const hook = if (g.hook) |*flying| flying else return;
    if (hook.phase == .out and g.current.action != .hook) hook.phase = .back;
    switch (hook.phase) {
        .out => fly(g, hook, area, can_hit),
        .back => if (!hook.recall(hookshot.grip(g.pos, g.face, hook.left))) {
            g.hook = null;
            game_harm.jolt(&g.feel, .{ .high = 0.12 });
        },
        .pulling => {},
    }
}

fn fly(g: *Game, hook: *hookshot.Hook, area: *arena.Arena, can_hit: bool) void {
    const flight = &hook.flight;
    var step = flight.step(hookshot.speed * tick, hookshot.reach);
    const Catch = struct { pole: usize, fraction: f32 };
    var caught: ?Catch = null;
    for (area.hookPoles(), 0..) |*pole, i| {
        const fraction = pole.contact(flight.tip, step.to) orelse continue;
        if (caught == null or fraction < caught.?.fraction) caught = .{ .pole = i, .fraction = fraction };
    }
    if (caught) |ring| step = flight.step(step.distance * ring.fraction, hookshot.reach);
    switch (projectiles.advanceHero(flight, step, if (can_hit) &g.foes else &.{}, area)) {
        .cover => glance(g, hook),
        .foe => |hit| {
            const weight = hero_action.hook_shot;
            hook.phase = .back;
            game_projectiles.sparksAt(&g.fx, flight.tip, flight.dir.negate(), sparks);
            game_attack.landWeaponHit(g, hit.index, weight.hit, g.traveler.stats.weaponDamage(.hookshot, weight.damage), hit.contact.body, flight.headingXZ(), .heavy_hit, area);
        },
        .clear => if (caught) |ring| {
            const pole = &area.hookPoles()[ring.pole];
            const pull = hookshot.landing(pole, g.pos, area, &g.foes, interaction.landingOpen) orelse return glance(g, hook);
            game_projectiles.sparksAt(&g.fx, flight.tip, flight.dir.negate(), sparks);
            game_harm.jolt(&g.feel, .{ .shake = 0.24, .low = 0.42, .high = 0.5 });
            @import("sound_bank.zig").emit(.hook_catch);
            flight.tip = pole.hold(flight.dir);
            hook.phase = .{ .pulling = pull };
            g.velocity = calc.zero;
            g.queue.clear();
        } else if (flight.stopped != null) {
            hook.phase = .back;
        },
    }
}

fn glance(g: *Game, hook: *hookshot.Hook) void {
    hook.phase = .back;
    @import("sound_bank.zig").emit(.hook_glance);
    game_projectiles.sparksAt(&g.fx, hook.flight.tip, hook.flight.dir.negate(), sparks);
    game_harm.jolt(&g.feel, .{ .low = 0.14, .high = 0.3 });
}

pub fn advancePull(g: *Game, pull: *hookshot.Pull) void {
    pull.age += tick;
    g.pos = pull.pos();
    if (pull.progress() < 1) return;
    g.hook = null;
    g.fall = 0;
    @import("sound_bank.zig").emit(.hook_land);
    g.fx.burst(.dust, g.pos, g.face, 9, 0.6);
    game_harm.jolt(&g.feel, .{ .shake = 0.16, .low = 0.36, .high = 0.2 });
}
