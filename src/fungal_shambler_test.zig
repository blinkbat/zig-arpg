const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const fixture = @import("game_fixture.zig");
const foes = @import("foe.zig");
const game = @import("game.zig");
const hero_action = @import("hero_action.zig");
const paper = @import("paper.zig");
const placement = @import("placement.zig");
const shambler = @import("fungal_shambler.zig");
const time = @import("sim_time.zig");
const world = @import("world.zig");
const Blast = @import("keg.zig").Blast;

const Move = shambler.Move;
const Demise = shambler.Demise;
const V = @import("raylib").Vector3;
const v = V.init;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectApproxEqAbs = std.testing.expectApproxEqAbs;
const tick = time.tick;
const far = v(0, 0, 12);

const Yard = struct {
    area: *arena.Arena,
    g: game.Game,

    fn open(placements: []const placement.Placement) !Yard {
        const area = try fixture.arenaWith(placements);
        var y = Yard{ .area = area, .g = game.Game.fresh(area) };
        y.g.traveler.tips.skipPausing();
        return y;
    }

    fn close(y: *Yard) void {
        y.g.deinit();
        y.area.destroy();
    }

    fn meet(y: *Yard, hero: V) *foes.Foe {
        y.g.clearFoes();
        y.g.pos = hero;
        y.g.face = calc.dirXZ(hero, calc.zero);
        y.g.traveler.hp = y.g.traveler.stats.maxHp();
        const f = y.put(0, .fungal_shambler, calc.zero);
        f.face = calc.dirXZ(calc.zero, hero);
        f.state = .chase;
        return f;
    }

    fn put(y: *Yard, slot: usize, kind: foes.FoeKind, at: V) *foes.Foe {
        const f = &y.g.foes[slot];
        f.* = .spawn(kind, at);
        f.initMotion(y.area);
        return f;
    }

    fn step(y: *Yard) void {
        y.g.update(.{}, y.area);
    }

    fn kill(y: *Yard, slot: usize) void {
        const f = &y.g.foes[slot];
        y.g.landWeaponHit(slot, hero_action.light_strike.hit, @floatFromInt(f.hp), f.ownBody(), y.g.face, .hit, y.area);
    }

    fn lost(y: *const Yard) u32 {
        return fixture.healthLost(&y.g);
    }
};

fn dressed(mesh: *paper.Mesh, f: *const foes.Foe, clock: f32) shambler.Pose {
    const pose = shambler.Pose.of(f, clock);
    shambler.dress(pose, false, mesh);
    return pose;
}

test "a shambler's mesh stays on the ground, inside its bounds and near its peers' triangle count through every pose" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var most: usize = 0;
    const Look = struct { move: ?Move = null, state: foes.FoeState = .chase, slain: ?f32 = null };
    const looks = [_]Look{ .{}, .{ .state = .idle }, .{ .move = .volley }, .{ .move = .flail }, .{ .state = .stunned }, .{ .slain = 0 } };
    for (looks) |look| for (0..24) |i| {
        const t = calc.number(i) / 23;
        var f = foes.Foe.spawn(.fungal_shambler, v(2, 0, -1));
        f.idle_weight = @floatFromInt(@intFromBool(look.state == .idle));
        f.pace = if (look.state == .chase) 1 else 0;
        f.stride = std.math.tau * t;
        if (look.move) |move| {
            f.windUpMove(Move, move);
            f.setWindupProgress(t);
        } else f.state = look.state;
        if (look.state == .stunned) f.stun = t * f.stunThreshold();
        if (look.slain != null) {
            f.hp = 0;
            f.slain = t * f.corpseLife();
        }
        const pose = dressed(&mesh, &f, 3 * t);
        const bounds = pose.bounds();
        var lowest: f32 = 1;
        for (mesh.vertices.items) |vertex| {
            lowest = @min(lowest, vertex.p.y);
            try expect(vertex.p.distance(bounds.center) <= bounds.radius);
        }
        if (pose.shattered != null) try expect(lowest > -0.2) else try expect(lowest > -0.03 and lowest < 0.03);
        most = @max(most, mesh.vertices.items.len / 3);
    };
    try expect(most <= shambler.triangle_limit);
}

test "a walking shambler plants each foot, and drags the rotten one low" {
    var y = try Yard.open(&.{});
    defer y.close();
    const f = y.meet(v(0, 0, 40));
    f.idle_weight = 0;
    f.pace = 1;
    var last: [2]?V = .{ null, null };
    var lift: [2]f32 = .{ 0, 0 };
    var slip: f32 = 0;
    var planted: usize = 0;
    for (0..time.ticksOf(3)) |_| {
        const from = f.pos;
        f.pos.z += shambler.speed * tick;
        f.stride += shambler.cadence * calc.distXZ(from, f.pos) / shambler.speed;
        const soles = shambler.Pose.of(f, 0).soles();
        for (soles, 0..) |sole, i| {
            lift[i] = @max(lift[i], sole.y);
            if (sole.y < 0.00001) {
                if (last[i]) |before| {
                    slip = @max(slip, calc.distXZ(before, sole));
                    planted += 1;
                }
                last[i] = sole;
            } else last[i] = null;
        }
    }
    try expect(planted > time.ticksOf(3));
    try expect(slip < 0.1 * shambler.speed * tick);
    try expect(lift[0] < 0.4 * lift[1]);
}

test "a volley lobs its pods in quick order, then cools down, and is held back up close" {
    var y = try Yard.open(&.{});
    defer y.close();
    const f = y.meet(v(0, 0, 6));
    f.windUpMove(Move, .volley);
    var launches: [shambler.Volley.count]f32 = undefined;
    var fired: usize = 0;
    var known: usize = 0;
    while (f.state == .windup) {
        y.step();
        if (y.g.pods.pods.len > known and fired < launches.len) {
            launches[fired] = f.attackElapsed();
            fired += 1;
        }
        known = y.g.pods.pods.len;
    }
    try expectEqual(shambler.Volley.count, fired);
    for (launches, 0..) |at, i| try expectApproxEqAbs(shambler.Volley.shot(i), at, 1.5 * tick);
    try expect(f.wait(Move, .volley).* > 3);
    for (0..time.ticksOf(1.5)) |_| y.step();
    try expect(y.lost() > 0);
    try expect(foes.shambler_blows.get(.volley).near > foes.shambler_blows.get(.flail).trigger);
}

test "a shambler killed on a volley shot loses its muzzle flash with the charge" {
    var f = foes.Foe.spawn(.fungal_shambler, calc.zero);
    f.windUpMove(Move, .volley);
    f.setWindupProgress((shambler.Volley.shot(0) + tick) / f.attack().tell);
    const live = shambler.Pose.of(&f, 0);
    try expect(live.kick > 0.5 and live.charge > 0.5);
    f.hp = 0;
    f.slain = 0;
    try expectEqual(live.kick, shambler.Pose.of(&f, 0).kick);
    f.slain = 0.2;
    const dead = shambler.Pose.of(&f, 0);
    try expectEqual(0, dead.kick);
    try expectEqual(0, dead.charge);
}

test "an exploding pod hurts the hero and foes, spares its thrower and lights a barrel" {
    var y = try Yard.open(&.{.{ .kind = .explosive_barrel, .x = 0, .z = 9, .seed = 7 }});
    defer y.close();
    const thrower = y.meet(v(4, 0, 0));
    thrower.ai = .idle_neutral;
    const other = y.put(1, .golem, v(4, 0, 1.2));
    other.ai = .idle_neutral;
    y.g.pods.lob(v(3, 1.5, 0), v(4, 0, 0), 0, .{ .slot = 0 });
    y.g.pods.lob(v(1, 1.5, 0), calc.zero, 0, .{ .slot = 0 });
    for (0..time.ticksOf(1.2)) |_| y.step();
    try expect(y.lost() > 0);
    try expectEqual(other.max_hp - foes.shambler_blows.get(.volley).damage, other.hp);
    try expectEqual(thrower.max_hp, thrower.hp);
    try expect(y.area.kegs()[0].stands());
    y.g.clearFoes();
    y.g.pos = v(-12, 0, 0);
    y.g.pods.lob(v(0, 1, 7), v(0, 0, 9), 0, .{});
    for (0..time.ticksOf(2)) |_| y.step();
    try expect(!y.area.kegs()[0].stands());
}

test "a flail beats the hero with one arm after the other" {
    var y = try Yard.open(&.{});
    defer y.close();
    const f = y.meet(v(0, 0, 1.2));
    f.recharge = @splat(60);
    f.windUpMove(Move, .flail);
    var hits: usize = 0;
    var arms: [2]usize = .{ 0, 0 };
    while (f.state == .windup) {
        y.g.pos = f.pos.add(f.face.scale(1.2));
        y.g.current = .{};
        y.g.velocity = calc.zero;
        const hp = y.g.traveler.hp;
        const landed = f.landed;
        y.step();
        if (f.landed and !landed) {
            hits += 1;
            arms[shambler.Flail.swinging(f.attackElapsed())] += 1;
        }
        if (y.g.traveler.hp < hp) y.g.traveler.hp = y.g.traveler.stats.maxHp();
    }
    try expect(hits >= 3);
    try expect(arms[0] > 0 and arms[1] > 0);
}

test "a dying shambler curls up and heats, then bursts once on hero, foes and barrels alike" {
    var y = try Yard.open(&.{.{ .kind = .explosive_barrel, .x = -2, .z = 0, .seed = 7 }});
    defer y.close();
    const f = y.meet(v(0, 0, 1.4));
    const near = y.put(1, .golem, v(2, 0, 0));
    const away = y.put(2, .golem, v(9, 0, 0));
    for ([_]*foes.Foe{ near, away }) |other| other.state = .idle;
    const standing = shambler.Pose.of(f, 0);
    y.kill(0);
    try expectEqual(0, f.hp);
    var heat: f32 = 0;
    while (f.slain.? < Demise.burst - 2 * tick) {
        near.pos = v(2, 0, 0);
        near.state = .idle;
        y.g.pos = v(0, 0, 1.4);
        y.g.traveler.hp = y.g.traveler.stats.maxHp();
        y.step();
        const pose = shambler.Pose.of(f, y.g.time);
        try expect(pose.heat >= heat);
        heat = pose.heat;
        try expectEqual(near.max_hp, near.hp);
    }
    const curled = shambler.Pose.of(f, 0);
    try expect(heat > 0.95);
    try expect(curled.capHeart().y < 0.62 * standing.capHeart().y);
    try expect(curled.glows()[0].power > 5 * standing.glows()[0].power);
    try expect(y.area.kegs()[0].stands());
    for (0..4) |_| y.step();
    try expect(y.lost() > Blast.spores.hero_damage / 3);
    const spared = near.hp;
    try expect(spared < near.max_hp);
    try expectEqual(away.max_hp, away.hp);
    try expect(f.slain != null);
    try expect(y.area.kegs()[0].state != .standing);
    for (0..time.ticksOf(Demise.scatter + 0.2)) |_| y.step();
    try expectEqual(spared, near.hp);
    try expectEqual(null, f.slain);
}

test "a shambler killed by a blast burns its own fuse before it bursts" {
    var y = try Yard.open(&.{});
    defer y.close();
    _ = y.meet(far);
    const second = y.put(1, .fungal_shambler, v(1.6, 0, 0));
    second.hp = 1;
    y.kill(0);
    for (0..time.ticksOf(Demise.burst + 0.1)) |_| y.step();
    try expectEqual(0, second.hp);
    try expect(second.slain.? < 0.3);
    for (0..time.ticksOf(Demise.burst)) |_| y.step();
    try expect(second.slain.? > Demise.burst);
}

test "gas and spores drift off the horn and trumpet, and faster while he dies" {
    var y = try Yard.open(&.{});
    defer y.close();
    const f = y.meet(far);
    const counted = struct {
        fn over(yard: *Yard, foe: *foes.Foe) !usize {
            var count: usize = 0;
            for (0..time.ticksOf(1)) |_| {
                yard.g.fx.particles = @splat(.{});
                shambler.shedSpores(foe, yard.g.time, &yard.g.fx);
                const pose = shambler.Pose.of(foe, yard.g.time);
                for (&yard.g.fx.particles) |*particle| {
                    if (particle.life <= 0) continue;
                    if (foe.slain == null) try expect(particle.size < if (particle.kind == .volatile_spore) @as(f32, 0.04) else 0.3);
                    try expect(@min(particle.pos.distance(pose.capHeart()), particle.pos.distance(pose.muzzle().at)) < 1.4);
                    count += 1;
                }
            }
            return count;
        }
    }.over;
    const calm = try counted(&y, f);
    try expect(calm > 0 and calm < 18);
    f.hp = 0;
    f.slain = 1.5;
    try expect(try counted(&y, f) > 2 * @max(8, calm));
}
