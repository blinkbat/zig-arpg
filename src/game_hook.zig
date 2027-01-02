const arena = @import("arena.zig");
const calc = @import("calc.zig");
const game = @import("game.zig");
const game_attack = @import("game_attack.zig");
const bodies = @import("game_bodies.zig");
const game_harm = @import("game_harm.zig");
const game_hero = @import("game_hero.zig");
const game_projectiles = @import("game_projectiles.zig");
const hero_action = @import("hero_action.zig");
const hookshot = @import("hookshot.zig");
const interaction = @import("interaction.zig");
const projectiles = @import("projectile.zig");
const warrior = @import("skeleton_warrior.zig");
const tick = @import("sim_time.zig").tick;

const Game = game.Game;
const sparks = game_projectiles.Sparks{ .count = 7, .power = 0.55 };
const level_pitch: f32 = -0.05;

pub fn fireAt(g: *Game, pole: usize, area: *arena.Arena) void {
    const item = g.traveler.loadout.hook(g.traveler.gear_access) orelse return;
    const holding = g.traveler.loadout.handHolding(item);
    game_hero.halt(g);
    g.aimAt(calc.faceToward(g.pos, area.hookPoles()[pole].foot, g.face));
    game_attack.beginAction(g, .hook, item, holding == .left, null);
    g.current.borrowed = holding == null;
    g.current.hook_pole = pole;
}

pub fn aim(g: *Game, area: *arena.Arena) void {
    const poles = area.hookPoles();
    var view = g.interactionView();
    view.face = g.aimFacing();
    const pole = g.current.hook_pole orelse
        if (g.target == null) interaction.poleAhead(&view, .aimed, area) else null;
    if (pole) |i| g.aimAt(calc.faceToward(g.pos, poles[i].foot, g.face)) else if (g.lockedFacing(g.aimFacing())) |dir| g.aimAt(dir);
    g.advanceTurn();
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
    if (hook.phase != .pulling and g.current.action != .hook) hook.phase = .back;
    switch (hook.phase) {
        .out => fly(g, hook, area, can_hit),
        .reeling => |*reel| if (!can_hit or !reelIn(g, hook, reel, area)) {
            hook.phase = .back;
        },
        .snagged => |index| {
            const f = &g.foes[index];
            if (warrior.hookedCenter(f)) |at| {
                hook.flight.tip = at;
                hook.flight.dir = hookshot.directionTo(hookshot.grip(g.pos, g.face, hook.left), at);
            } else hook.phase = .back;
        },
        .back => if (!hook.recall(hookshot.grip(g.pos, g.face, hook.left))) {
            g.current.hook_catch = 0.42 + 0.58 * calc.ease(hook.flight.distance, 0, 5);
            g.hook = null;
            game_harm.jolt(&g.feel, .{ .high = 0.12 });
        },
        .pulling => {},
    }
}

fn reelIn(g: *Game, hook: *hookshot.Hook, reel: *hookshot.Reel, area: *arena.Arena) bool {
    const f = &g.foes[reel.index];
    if (f.hp == 0 or f.kind != reel.kind or f.diving() or f.burrowing() or f.disguised()) return false;
    const held = hookshot.grip(g.pos, g.face, hook.left);
    const at = f.pos.add(reel.tip);
    if (!area.clearStrike(held, at)) return false;
    const center = f.pos.add(reel.center);
    const gap = calc.distXZ(g.pos, center) - g.bodyRadius() - reel.radius - 0.15;
    const stride = @min(gap, reel.remaining, 14 * tick);
    if (stride <= arena.touch_eps) return false;
    reel.remaining -= stride;
    const toward = calc.dirXZ(g.pos, center);
    const prior = calc.distXZ(g.pos, center);
    switch (reel.kind.hookWeight()) {
        .large => {
            g.velocity = calc.zero;
            g.pos = bodies.moveHero(g, g.pos, calc.offsetXZ(g.pos, toward, stride), area);
        },
        .tiny => {
            if (!bodies.canDisplace(f)) return false;
            f.velocity = calc.zero;
            f.pos = bodies.displace(f.pos, toward, -stride, f.tune().gait, area);
        },
        .medium => unreachable,
    }
    hook.flight.tip = f.pos.add(reel.tip);
    hook.flight.dir = hookshot.directionTo(hookshot.grip(g.pos, g.face, hook.left), hook.flight.tip);
    return calc.distXZ(g.pos, f.pos.add(reel.center)) < prior - arena.touch_eps;
}

fn fly(g: *Game, hook: *hookshot.Hook, area: *arena.Arena, can_hit: bool) void {
    const flight = &hook.flight;
    var step = flight.step(hookshot.speed * tick, hookshot.reach);
    const Catch = struct { pole: usize, fraction: f32 };
    var caught: ?Catch = null;
    for (area.hookPoles(), 0..) |*pole, i| {
        const fraction = pole.contact(flight.tip, step.to) orelse continue;
        if (!g.vision.canSee(g.pos, pole.foot, area)) continue;
        if (caught == null or fraction < caught.?.fraction) caught = .{ .pole = i, .fraction = fraction };
    }
    if (caught) |ring| step = flight.step(step.distance * ring.fraction, hookshot.reach);
    switch (projectiles.advanceHero(flight, step, if (can_hit) g.foes else &.{}, area)) {
        .cover => glance(g, hook),
        .foe => |hit| {
            const weight = hero_action.hook_shot;
            const f = &g.foes[hit.index];
            const held = hookshot.grip(g.pos, g.face, hook.left);
            if (f.kind == .skeleton_warrior and warrior.hookShield(f, flight.headingXZ(), held, g.time, area, &g.fx)) {
                f.sniped = true;
                flight.tip = f.shield_origin;
                flight.dir = hookshot.directionTo(held, flight.tip);
                hook.phase = .{ .snagged = hit.index };
                game_harm.jolt(&g.feel, game_harm.guard_break_jolt);
                @import("sound_bank.zig").emit(.hook_catch);
                return;
            }
            hook.phase = .back;
            game_projectiles.sparksAt(&g.fx, flight.tip, flight.dir.negate(), sparks);
            const item = g.current.weapon;
            const kind = f.kind;
            const body = hit.contact.body;
            var effect = weight.hit;
            effect.lightning = g.current.lightning;
            if (item == .barbed_hookshot) {
                effect.buildup = .bleed;
                effect.knockback = 0;
            }
            game_projectiles.landShot(g, hit, effect, g.traveler.stats.weaponDamage(item, weight.damage), flight.headingXZ(), .heavy_hit, area);
            if (item == .barbed_hookshot and f.hp > 0 and f.kind == kind and kind.hookWeight() != .medium) {
                hook.phase = .{ .reeling = .{
                    .index = hit.index,
                    .kind = kind,
                    .tip = flight.tip.subtract(f.pos),
                    .center = body.pos.subtract(f.pos),
                    .radius = body.radius,
                } };
                @import("sound_bank.zig").emit(.hook_catch);
            }
        },
        .clear => if (caught) |ring| {
            const pole = &area.hookPoles()[ring.pole];
            const pull = hookshot.landing(pole, g.pos, area, g.foes, interaction.landingOpen) orelse return glance(g, hook);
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
