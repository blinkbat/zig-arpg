const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const Game = @import("game.zig").Game;
const Foe = @import("foe.zig").Foe;
const harm = @import("game_harm.zig");
const sim = @import("sim_time.zig");
const V = @import("raylib").Vector3;
const v = V.init;
const Patch = @This();

pub const seconds = 15;
pub const radius = 2.2;
const life = sim.ticksOf(seconds);
const burn_ticks = sim.ticksOf(4);
const coat_ticks = sim.ticksOf(6);
pub const List = std.BoundedArray(Patch, @import("firebomb.zig").capacity);

pos: V,
left: u16 = life,
lit: bool = false,
age: u16 = 0,

pub fn opacity(p: Patch) f32 {
    return calc.ease(calc.number(@min(p.age, p.left)), 0, comptime sim.ticksOf(0.3));
}

pub fn spill(g: *Game, at: V, area: *arena.Arena) void {
    const pos = v(at.x, area.floorBelow(at) - arena.floor_y, at.z);
    if (g.pitch.len == g.pitch.capacity()) _ = g.pitch.orderedRemove(0);
    g.pitch.appendAssumeCapacity(.{ .pos = pos });
    g.fx.burstAt(.stone_chip, at, calc.zero, 9, 0.7);
}

pub fn light(p: *Patch, g: *Game, area: *arena.Arena) void {
    if (p.lit) return;
    p.lit = true;
    p.left = burn_ticks;
    g.fx.cinders(p.pos, calc.zero, 18, 1.5);
    @import("game_surroundings.zig").catchKegs(p.pos, radius, area);
}

pub fn spark(g: *Game, from: V, to: V, area: *arena.Arena) void {
    for (g.pitch.slice()) |*p| {
        if (p.lit) continue;
        const at = calc.closestPointXZ(from, to, p.pos, 0, 1);
        if (calc.distXZ(at, p.pos) <= radius and @abs(at.y - p.pos.y) <= 1.5 and area.clearStrike(at, combat.torso(p.pos))) p.light(g, area);
    }
}

pub fn burnCoat(foe: *Foe) void {
    if (foe.pitch_ticks == 0) return;
    foe.pitch_ticks = 0;
    foe.rest = .{};
    foe.weapon_ailments.applyDose(.burning, 1, &foe.indicators);
}

fn openFire(p: Patch, area: *arena.Arena) bool {
    const span = v(radius, 0, radius);
    var fires = area.firesNear(p.pos.subtract(span), p.pos.add(span));
    while (fires.next()) |i| {
        const fire = &area.braziers()[i];
        if (fire.source() != .fire) continue;
        const at = fire.flameBase();
        if (calc.distXZ(at, p.pos) <= radius and @abs(at.y - p.pos.y) < 2 and area.clearStrike(at, combat.torso(p.pos))) return true;
    }
    return false;
}

fn touches(p: Patch, f: *const Foe, area: *arena.Arena) bool {
    if (f.hp == 0 or f.buried() or !f.contactsNear(p.pos, p.pos, radius)) return false;
    var bodies = f.contacts();
    while (bodies.next()) |body| {
        if (body.withinBodyAt(p.pos.y) and combat.radialReach(p.pos, body.pos, radius + body.radius, area)) return true;
    }
    return false;
}

pub fn advance(g: *Game, area: *arena.Arena, can_hit: bool) void {
    var i = g.pitch.len;
    const foes = @import("game_projectiles.zig").hazardFoes(g, can_hit, i);
    while (i > 0) {
        i -= 1;
        const p = &g.pitch.slice()[i];
        p.age += 1;
        p.left -= 1;
        if (p.left == 0) {
            _ = g.pitch.swapRemove(i);
            continue;
        }
        if (!p.lit and p.openFire(area)) p.light(g, area);
        if (!can_hit) continue;
        if (combat.radialReach(p.pos, g.pos, radius, area) and !harm.protected(g)) {
            if (g.traveler.ailments.burning.active()) p.light(g, area);
            if (p.lit) harm.ignite(&g.traveler, sim.tick * 2);
        }
        for (foes) |*f| {
            if (!p.touches(f, area)) continue;
            if (f.weapon_ailments.burning.active()) p.light(g, area);
            f.pitch_ticks = coat_ticks;
            if (p.lit) burnCoat(f);
        }
        if (p.lit) {
            for (g.pitch.slice()) |*other| {
                if (!other.lit and combat.radialReach(p.pos, other.pos, 2 * radius, area)) other.light(g, area);
            }
            if (p.left % 4 == 0) {
                const at = p.pos.add(calc.randomHeading(g.fx.random()).scale(radius * g.fx.random().float(f32)));
                if (combat.clearTorso(p.pos, at, area)) g.fx.cinders(at, calc.zero, 3, 0.75);
            }
        }
    }
}

const testing = std.testing;
const fixture = @import("game_fixture.zig");

test "pitch coats a foe, burns after it leaves and fades at both ends" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    var g = fixture.loneFoe(.pib, 4, area);
    defer g.deinit();
    const foe = &g.foes[0];
    spill(&g, foe.pos, area);
    const patch = &g.pitch.slice()[0];
    try testing.expectEqual(0, patch.opacity());
    for (0..sim.ticksOf(0.15)) |_| advance(&g, area, true);
    try testing.expect(foe.pitch_ticks > 0 and patch.opacity() > 0 and patch.opacity() < 1);
    foe.pos.x += 5;
    _ = @import("game_foes.zig").hurtFoeFrom(&g, 0, 1, .fire, g.pos, true, area);
    try testing.expect(foe.weapon_ailments.burning.active() and foe.pitch_ticks == 0 and !patch.lit);
    spark(&g, v(0, 1, -1), v(0, 1, -7), area);
    try testing.expect(patch.lit);
    for (0..burn_ticks - 10) |_| advance(&g, area, true);
    try testing.expect(patch.opacity() > 0 and patch.opacity() < 1);
    for (0..10) |_| advance(&g, area, true);
    try testing.expectEqual(0, g.pitch.len);
}

test "multiple patches reach live slots beyond gaps only when hits are enabled" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    var g = fixture.loneFoe(.pib, 4, area);
    defer g.deinit();
    g.foes[2] = .spawn(.pib, v(6, 0, -4));
    spill(&g, g.foes[0].pos, area);
    spill(&g, g.foes[2].pos, area);
    advance(&g, area, false);
    try testing.expect(g.foes[0].pitch_ticks == 0 and g.foes[2].pitch_ticks == 0);
    advance(&g, area, true);
    try testing.expect(g.foes[0].pitch_ticks > 0 and g.foes[2].pitch_ticks > 0);
    try testing.expectEqual(0, g.foes[1].pitch_ticks);
}

test "solid cover shields foes and stops pitch catching through a wall" {
    const area = try fixture.arenaWith(&.{.{ .kind = .wall, .x = 0, .z = -3, .shape = .{ .w = 4, .d = 0.15, .top = 4 } }});
    defer area.destroy();
    var g = fixture.loneFoe(.pib, 3.7, area);
    defer g.deinit();
    spill(&g, v(0, 0, -2.3), area);
    spark(&g, v(-1, 1, -3.7), v(1, 1, -3.7), area);
    advance(&g, area, true);
    try testing.expect(!g.pitch.constSlice()[0].lit);
    try testing.expectEqual(0, g.foes[0].pitch_ticks);
    @import("game_surroundings.zig").blowFirebomb(&g, v(0, 0, -1.6), false, area);
    try testing.expect(g.pitch.constSlice()[0].lit);
    advance(&g, area, true);
    try testing.expect(!g.foes[0].weapon_ailments.burning.active());
}
