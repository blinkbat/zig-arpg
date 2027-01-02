const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const fixture = @import("game_fixture.zig");
const foes = @import("foe.zig");
const fungal = @import("fungal_warden.zig");
const ai = @import("fungal_warden_ai.zig");
const game = @import("game.zig");
const generation = @import("generation.zig");
const game_foes = @import("game_foes.zig");
const game_projectiles = @import("game_projectiles.zig");
const hazards = @import("fungal_hazards.zig");
const hero = @import("hero_action.zig");
const map_bundle = @import("map_bundle.zig");
const paper = @import("paper.zig");
const time = @import("sim_time.zig");
const world = @import("world.zig");
const Move = fungal.Move;

const V = @import("raylib").Vector3;
const v = V.init;
const expect = std.testing.expect;
const tick = time.tick;
const ticksOf = time.ticksOf;

const triangle_budget = 6300;

const Yard = struct {
    area: *arena.Arena,
    g: game.Game,

    fn open() !Yard {
        const area = try arena.testArena();
        var y = Yard{ .area = area, .g = game.Game.fresh(area) };
        y.g.traveler.tips.dodge.seen = true;
        y.meet(4);
        return y;
    }

    fn close(y: *Yard) void {
        y.g.deinit();
        y.area.destroy();
    }

    fn boss(y: *Yard) *foes.Foe {
        return &y.g.foes[0];
    }

    fn meet(y: *Yard, distance: f32) void {
        fixture.resetDuel(&y.g, v(0, 0, distance), v(0, 0, -1));
        const f = y.boss();
        f.* = .spawn(.fungal_warden, calc.zero);
        f.initMotion(y.area);
    }

    fn begin(y: *Yard, move: Move, distance: f32) void {
        y.meet(distance);
        const f = y.boss();
        f.recharge = @splat(60);
        f.windUpMove(Move, move);
    }

    fn step(y: *Yard) void {
        y.g.update(.{}, y.area);
    }

    fn finish(y: *Yard) void {
        while (y.boss().state == .windup) y.step();
    }

    fn lost(y: *const Yard) u32 {
        return fixture.healthLost(&y.g);
    }
};

test "Neruj turns before tipping his cap at idle and releases the glance on pursuit" {
    var y = try Yard.open();
    defer y.close();
    const f = y.boss();
    const m = &f.fungal_motion.?;
    const feet = m.feet;
    f.easeRest(1, 1, 1);
    for (0..ticksOf(2.55)) |_| m.follow(f);
    try expect(m.rig.turn > 0.3 and m.rig.tilt == 0);
    for (0..ticksOf(0.7)) |_| m.follow(f);
    try expect(m.rig.turn > 0.45 and m.rig.tilt > 0.15);
    f.state = .chase;
    for (0..ticksOf(0.3)) |_| {
        const last = m.rig;
        f.easeRest(f.idleBlend(), f.calmBlend(), f.patrolBlend());
        m.follow(f);
        try expect(@abs(m.rig.turn - last.turn) < 0.025 and @abs(m.rig.tilt - last.tilt) < 0.01);
    }
    try expect(m.rig.turn == 0 and m.rig.tilt == 0);
    try std.testing.expectEqualDeep(feet, m.feet);
}

test "his mesh stays inside its bounds, on the ground and within a boss's triangle budget" {
    var y = try Yard.open();
    defer y.close();
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const f = y.boss();
    const moves = [_]?Move{ null, .stomp, .whip, .spores, .sprout, .slaps, .summon, .rile };
    for (moves) |move| for ([_]f32{ 0.3, 0.75, 1 }) |t| {
        f.state = if (move == null) .chase else .windup;
        if (move) |m| {
            f.windUpMove(Move, m);
            f.setWindupProgress(t);
        }
        f.fungal_motion.?.follow(f);
        const pose = fungal.Pose.swinging(f);
        fungal.dress(pose, false, &mesh);
        try expect(try fixture.expectMeshFits(&mesh, pose.bounds(), triangle_budget) > f.pos.y - 0.12);
    };
}

test "every Generator option reshapes him inside his bounds and triangle budget, at any size and seed" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const rows = std.meta.fields(fungal.Recipe).len;
    for (0..rows) |row| for ([_]f32{ 0.7, 1, 1.4 }) |size| {
        var recipes = generation.Recipes{};
        fungal.dress(previewed(.{}, .{ .size = size }), false, &mesh);
        const plain = try std.testing.allocator.dupe(paper.Vertex, mesh.vertices.items);
        defer std.testing.allocator.free(plain);
        for (0..std.enums.values(@FieldType(fungal.Recipe, "pose")).len) |_| {
            recipes.step(.fungal_warden, row, true);
            const recipe = recipes.fungal_warden;
            if (std.meta.eql(recipe, fungal.Recipe{})) break;
            const pose = previewed(recipe, .{ .size = size, .seed = 7 * row });
            fungal.dress(pose, false, &mesh);
            try expect(try fixture.expectMeshFits(&mesh, pose.bounds(), triangle_budget) > -0.12 * size);
            if (mesh.vertices.items.len != plain.len) continue;
            var moved = false;
            for (mesh.vertices.items, plain) |a, b| moved = moved or !std.meta.eql(a.p, b.p) or !std.meta.eql(a.c, b.c);
            try expect(moved);
        }
    };
}

fn previewed(recipe: fungal.Recipe, build: fungal.Build) fungal.Pose {
    var looks = @import("wardrobe.zig").Looks{};
    looks.generators.fungal_warden = recipe;
    var pose = fungal.Pose{ .pos = calc.zero, .face = v(0, 0, 1), .build = build };
    pose.preview(1);
    pose.wear(&.{}, &looks);
    return pose;
}

test "a placed Fungal Warden keeps his own shape, size and seed, and fights at that size" {
    var map = world.World{};
    defer map.deinit();
    const style = generation.Style{ .fungal_warden = .{ .cap = .tall, .legs = .heavy } };
    _ = try map.add(.{ .kind = .fungal_warden, .x = 0, .z = 0, .scale = 1.3, .seed = 13, .style = style });
    var text = std.ArrayList(u8).init(std.testing.allocator);
    defer text.deinit();
    try @import("map_format.zig").write(&map, text.writer());
    var loaded = try @import("map_format.zig").parse(text.items);
    defer loaded.deinit();
    const area = try fixture.loadedArena(&loaded);
    defer area.destroy();
    for ([_]Move{ .whip, .stomp }) |move| for ([_]f32{ ai.blow(.whip).near, 2.5 }) |distance| {
        var g = game.Game.fresh(area);
        defer g.deinit();
        g.traveler.tips.skipPausing();
        g.placeFoes(area.spawns(), area);
        const f = &g.foes[0];
        try std.testing.expectEqual(fungal.Build{ .size = 1.3, .seed = 13, .style = style }, f.fungal_build);
        try expect(f.fungal_motion.?.recipe.cap == .tall and f.fungal_motion.?.recipe.legs == .heavy);
        try std.testing.expectApproxEqAbs(1.3 * fungal.marks.bar, f.marks().bar, 0.001);
        g.pos = f.pos.add(f.face.scale(1.3 * distance));
        f.windUpMove(Move, move);
        while (f.state == .windup) g.update(.{}, area);
        try expect(g.traveler.hp < hero.max_hp);
    };
}

test "his pose never jumps between beats" {
    var y = try Yard.open();
    defer y.close();
    const f = y.boss();
    f.state = .chase;
    var before = fungal.Pose.of(f, false, 0);
    for (std.enums.values(Move)) |move| {
        for (0..ticksOf(0.6)) |_| {
            game_foes.settleFoes(&y.g, y.area);
            before = .of(f, false, 0);
        }
        f.windUpMove(Move, move);
        while (f.state == .windup or f.state == .recover) {
            game_foes.settleFoes(&y.g, y.area);
            const now = fungal.Pose.of(f, false, 0);
            const pace: f32 = if (move == .whip or move == .slaps or move == .summon) 1 else 0.25;
            try expect(before.head().origin.distance(now.head().origin) < 0.2);
            const crown = v(0, 1.6, 0);
            try expect(before.head().point(crown).distance(now.head().point(crown)) < @as(f32, if (move == .spores) 0.4 else 0.25));
            for (before.limbs(), now.limbs()) |past, limb| for (past, limb) |then, here| try expect(then.distance(here) < pace);
            before = now;
            f.timer -= tick;
            if (f.timer <= 0) {
                if (f.state == .windup) f.finishWindup() else f.state = .chase;
            }
        }
    }
}

test "his head never stops lolling and stays on his neck" {
    var y = try Yard.open();
    defer y.close();
    const f = y.boss();
    var low = calc.zero;
    var high = calc.zero;
    for (0..ticksOf(12)) |_| {
        game_foes.settleFoes(&y.g, y.area);
        const crown = fungal.Pose.of(f, false, 0).head().point(v(0, 1.6, 0));
        low = low.min(crown);
        high = high.max(crown);
    }
    try expect(high.x - low.x > 1.6 and high.z - low.z > 1.2);
    try expect(high.x - low.x < 3.6 and high.z - low.z < 3.6);
}

test "he leans away from each lifted leg as he walks and rights himself when he stops" {
    var y = try Yard.open();
    defer y.close();
    y.meet(14);
    const f = y.boss();
    f.recharge = @splat(60);
    f.state = .chase;
    var leant = [1]f32{0} ** fungal.leg_count;
    var back: f32 = 1;
    var forward: f32 = -1;
    for (0..ticksOf(5)) |_| {
        y.g.pos = f.pos.add(v(0, 0, 14));
        const torso = fungal.Pose.of(f, false, 0).torso();
        if (f.fungal_motion.?.step) |s| {
            if (s.progress() > 0.5) leant[s.leg] = @max(leant[s.leg], -std.math.sign(fungal.homes[s.leg].x) * torso.y.x);
        }
        back = @min(back, torso.y.z);
        forward = @max(forward, torso.y.z);
        y.step();
    }
    try expect(leant[0] > 0.12 and leant[1] > 0.12);
    try expect(forward - back > 0.2);
    f.state = .windup;
    f.fungal_motion.?.step = null;
    for (0..ticksOf(1.5)) |_| f.fungal_motion.?.follow(f);
    const rock = f.fungal_motion.?.rock;
    try expect(@abs(rock.list) < 0.01 and @abs(rock.lean) < 0.01);
}

test "each stride covers ground and its footfall hurts whoever stands there" {
    var y = try Yard.open();
    defer y.close();
    y.meet(9);
    const f = y.boss();
    f.recharge = @splat(60);
    f.state = .chase;
    var landings: usize = 0;
    var planted = f.fungal_motion.?.feet;
    for (0..ticksOf(2.6)) |_| {
        const stepping = f.fungal_motion.?.step != null;
        y.step();
        const m = &f.fungal_motion.?;
        if (stepping and m.step == null) landings += 1;
        if (stepping) if (m.step) |s| for (planted, m.feet, 0..) |then, now, i| {
            if (i != s.leg) try expect(then.distance(now) < 0.0001);
        };
        planted = m.feet;
    }
    try expect(landings >= 2);
    try expect(f.pos.z > 3);
    for ([_]bool{ true, false }) |under| {
        y.meet(9);
        f.recharge = @splat(60);
        f.state = .chase;
        while (f.fungal_motion.?.step == null) y.step();
        const to = f.fungal_motion.?.step.?.to;
        while (f.fungal_motion.?.step != null) {
            y.g.pos = if (under) to else to.add(v(ai.footfall.reach + arena.actor_radius + 0.1, 0, 0));
            y.step();
        }
        try std.testing.expectEqual(under, y.lost() > 0);
    }
}

test "a footfall hits the same whatever move came before it" {
    var y = try Yard.open();
    defer y.close();
    var first: ?[2]f32 = null;
    for ([_]Move{ .spores, .whip, .slaps }) |before| {
        y.meet(9);
        const f = y.boss();
        f.recharge = @splat(60);
        f.blow = foes.blowIndex(Move, before);
        f.state = .chase;
        while (y.lost() == 0) {
            if (f.fungal_motion.?.step) |step| y.g.pos = step.to;
            y.g.velocity = calc.zero;
            y.step();
        }
        const felt = [2]f32{ y.g.feel.flash_duration, calc.lengthXZ(y.g.velocity) };
        const expected = first orelse felt;
        for (expected, felt) |a, b| try std.testing.expectApproxEqAbs(a, b, 0.001);
        first = expected;
    }
}

test "a stun or a poise break that stops his attack leaves him waiting to try it again" {
    var y = try Yard.open();
    defer y.close();
    for ([_]Move{ .summon, .sprout, .slaps }) |move| for ([_]bool{ true, false }) |stunned| {
        y.begin(move, 5);
        const f = y.boss();
        f.recharge = @splat(0);
        if (stunned) f.daze(f.stunThreshold()) else f.staggerFromHit(f.max_hp);
        try expect(f.state == if (stunned) foes.FoeState.stunned else .stagger);
        try std.testing.expectEqual(foes.interrupted_wait * ai.blow(move).cooldown, f.wait(Move, move).*);
    };
}

test "riled, he stamps every foot in turn and shakes the ground without tiring" {
    var y = try Yard.open();
    defer y.close();
    y.begin(.rile, 5);
    const f = y.boss();
    f.fungal_motion.?.chain.blows = fungal.Chain.most - 1;
    f.windUpMove(Move, .rile);
    var highest = [_]f32{0} ** fungal.leg_count;
    var shaken: f32 = 0;
    while (f.state == .windup) {
        y.step();
        for (&highest, f.fungal_motion.?.feet) |*high, foot| high.* = @max(high.*, foot.y);
        shaken = @max(shaken, y.g.feel.shake);
    }
    for (highest) |high| try expect(high > 0.8 * fungal.stride_height);
    try expect(shaken > 0 and fungal.Beat.of(f) == .recover);
    try std.testing.expectEqual(0, y.lost());
}

test "a stomp follows the hero until it commits, then lands where it aimed" {
    var y = try Yard.open();
    defer y.close();
    for ([_]bool{ true, false }) |stays| {
        y.begin(.stomp, 1.9);
        const f = y.boss();
        while (f.state == .windup) {
            if (!stays and f.attackProgress() >= fungal.Stomp.commit) y.g.pos = v(-3, 0, 1);
            y.step();
        }
        try std.testing.expectEqual(stays, y.lost() > 0);
        try std.testing.expectEqual(foes.FoeState.recover, f.state);
    }
}

test "a landing foot throws up the ground and leaves a dent, and only splashes in water" {
    var y = try Yard.open();
    defer y.close();
    for ([_]bool{ false, true }) |wet| {
        if (wet) {
            const map = try std.testing.allocator.create(world.World);
            defer std.testing.allocator.destroy(map);
            map.* = .{};
            map.fill(.water, @import("terrain.zig").WaterKind.clear.storeShallow());
            try y.area.loadEditor(map);
        }
        y.meet(2.4);
        y.g.fx = .{};
        y.boss().windUpMove(Move, .stomp);
        y.finish();
        var dents: usize = 0;
        for (y.g.fx.stains) |stain| dents += @intFromBool(stain.mark == .dent and stain.life > 0);
        try expect(dents == @intFromBool(!wet) and (fixture.particles(&y.g.fx, .stone_chip) > 0) == !wet);
    }
}

test "the whip only lashes at close range and a shield stops it" {
    var y = try Yard.open();
    defer y.close();
    for ([_]f32{ 1.6, 2.6, 3.4, 5.2 }, [_]bool{ true, true, true, false }) |distance, hits| {
        y.begin(.whip, distance);
        y.finish();
        try std.testing.expectEqual(hits, y.lost() > 0);
    }
    y.begin(.whip, 2.6);
    const f = y.boss();
    while (f.state == .windup) y.g.update(.{ .guard = true }, y.area);
    try std.testing.expectEqual(0, y.lost());
    try expect(y.g.traveler.stamina < hero.max_stamina);
}

test "from as close as he picks them the whip and stomp land on a hero who stands still, however he walked up" {
    var y = try Yard.open();
    defer y.close();
    for (0..fixture.compass_points) |i| for ([_]Move{ .whip, .stomp }) |move| {
        y.meet(0);
        y.g.pos = calc.heading(fixture.compassAngle(i), 0).scale(6);
        const f = y.boss();
        f.state = .chase;
        for (0..ticksOf(12)) |_| {
            if (calc.distXZ(f.pos, y.g.pos) <= 1.8 and f.fungal_motion.?.step == null) break;
            f.recharge = @splat(60);
            y.g.traveler.hp = hero.max_hp;
            y.step();
        } else return error.ApproachStalled;
        const nearest = ai.blow(move).near;
        if (calc.distXZ(f.pos, y.g.pos) < nearest) y.g.pos = calc.offsetXZ(f.pos, calc.dirXZ(f.pos, y.g.pos), nearest);
        y.g.velocity = calc.zero;
        y.g.traveler.hp = hero.max_hp;
        y.g.feel.flash = 0;
        f.windUpMove(Move, move);
        y.finish();
        try expect(y.lost() >= foes.fungal_blows.get(move).damage);
    };
}

test "his limbs never sink into his body or each other, whatever he does" {
    var y = try Yard.open();
    defer y.close();
    const f = y.boss();
    var worst: f32 = 0;
    for (std.enums.values(Move)) |move| {
        y.begin(move, 2.8);
        while (f.state == .windup or f.state == .recover) {
            y.g.traveler.hp = hero.max_hp;
            y.step();
            const pose = fungal.Pose.of(f, false, 0);
            worst = @max(worst, pose.sunk());
            for (pose.limbs()) |arm| for (1..arm.len - 1) |j| {
                const incoming = arm[j].subtract(arm[j - 1]);
                const outgoing = arm[j + 1].subtract(arm[j]);
                try expect(incoming.dotProduct(outgoing) > 0);
            };
        }
    }
    for (std.enums.values(Move)) |move| {
        y.begin(move, 2.8);
        f.fungal_motion.?.strain = 1;
        y.finish();
        while (f.state == .recover) {
            y.step();
            worst = @max(worst, fungal.Pose.of(f, false, 0).sunk());
        }
    }
    y.meet(5);
    f.state = .chase;
    var previous = fungal.Pose.of(f, false, 0);
    for (0..ticksOf(24)) |i| {
        const a = 0.55 * @as(f32, @floatFromInt(i)) * tick * @as(f32, if (i > ticksOf(12)) -1 else 1);
        y.g.pos = calc.heading(a, 0).scale(5);
        y.g.traveler.hp = hero.max_hp;
        f.recharge = @splat(60);
        y.step();
        const pose = fungal.Pose.of(f, false, 0);
        worst = @max(worst, pose.sunk());
        for (previous.shanks(), pose.shanks()) |before, now| {
            for (before, now) |a0, a1| try expect(a0.at.distance(a1.at) < 0.36);
        }
        for (previous.limbs(), pose.limbs()) |before, now| {
            for (before, now) |a0, a1| try expect(a0.distance(a1) < 0.3);
        }
        previous = pose;
    }
    try expect(worst < 0.01);
}

test "his strides trample a hero who stands in the way, from any side" {
    var y = try Yard.open();
    defer y.close();
    for (0..fixture.compass_points) |i| {
        y.meet(0);
        y.g.pos = calc.heading(fixture.compassAngle(i), 0).scale(6);
        const f = y.boss();
        f.state = .chase;
        for (0..ticksOf(6)) |_| {
            f.recharge = @splat(60);
            y.step();
            if (y.lost() > 0) break;
        }
        try expect(y.lost() >= ai.footfall.damage);
    }
}

test "in death he dries into a snag, his cap falls off him and lies still, then he fades" {
    var y = try Yard.open();
    defer y.close();
    y.meet(9);
    const f = y.boss();
    game_foes.defeat(&y.g, f, y.area);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const standing = fungal.Pose.of(f, false, 0).trunkParts();
    var shaken = false;
    while (f.slain.? < fungal.corpse_hold - tick) {
        y.step();
        shaken = shaken or (y.g.feel.shake > 0 and f.slain.? >= fungal.cap_lands - tick);
    }
    const pose = fungal.Pose.of(f, false, 0);
    const now = pose.trunkParts();
    try std.testing.expectEqual(1, pose.rig.wither);
    try expect(now[0].at.y > 0.75 * standing[0].at.y and now[1].at.y < 0.3 * standing[1].at.y);
    try expect(calc.distXZ(now[1].at, f.pos) > 1.2 and shaken);
    fungal.dress(pose, false, &mesh);
    var lowest: f32 = 1;
    for (mesh.vertices.items) |vertex| lowest = @min(lowest, vertex.p.y);
    try expect(lowest > -0.12);
    try expect(f.bodyShown() == 1);
    f.slain = f.corpseHold() + 0.5 * f.corpseFade();
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), f.bodyShown(), 0.001);
}

test "one stomp lands once, even when his foot is down before the wind-up ends" {
    var y = try Yard.open();
    defer y.close();
    y.begin(.stomp, 2);
    const f = y.boss();
    y.step();
    f.fungal_motion.?.step.?.time -= 0.1;
    var landings: usize = 0;
    while (f.state == .windup) {
        const lifted = f.fungal_motion.?.step != null;
        y.step();
        if (lifted and f.fungal_motion.?.step == null) landings += 1;
    }
    try std.testing.expectEqual(1, landings);
    try std.testing.expectEqual(ai.blow(.stomp).damage, y.lost());
}

test "a burst leaves light behind that dies away" {
    var y = try Yard.open();
    defer y.close();
    const h = &y.g.fungi;
    y.g.foes[0].hp = 0;
    h.shrooms.appendAssumeCapacity(.{ .pos = v(0, 0, 4), .seed = 1, .fuse = 1, .age = 1 });
    _ = h.step(null, y.area, &y.g.fx);
    try std.testing.expectEqual(1, h.flares.len);
    for (0..ticksOf(1)) |_| _ = h.step(null, y.area, &y.g.fx);
    try std.testing.expectEqual(0, h.flares.len);
}

test "his feet gather under him while he stands to attack, one at a time" {
    var y = try Yard.open();
    defer y.close();
    y.begin(.sprout, 5);
    const f = y.boss();
    const m = &f.fungal_motion.?;
    m.feet[0] = v(-1.4, 0, -1.8);
    while (f.state == .windup) {
        var down: usize = 0;
        for (m.feet) |foot| down += @intFromBool(foot.y <= y.area.walkingHeight(f.pos) + 0.01);
        try expect(down >= fungal.leg_count - 1);
        y.step();
    }
    for (m.feet, fungal.planted(f.pos, f.face, 1)) |foot, home| try expect(calc.distXZ(foot, home) < 0.45);
}

test "his spore balls hurt and burst into confusing gas" {
    var y = try Yard.open();
    defer y.close();
    y.begin(.spores, 5);
    const f = y.boss();
    var most: usize = 0;
    var clouds: usize = 0;
    while (f.state == .windup or y.g.fungi.balls.len != 0) {
        y.step();
        most = @max(most, y.g.fungi.balls.len);
    }
    for (y.g.gas) |cloud| {
        if (cloud.remaining == 0) continue;
        clouds += 1;
        try std.testing.expectEqual(.spores, cloud.kind);
    }
    try expect(most > 0);
    try std.testing.expectEqual(fungal.Spores.releases.len, clouds);
    try expect(y.lost() >= foes.fungal_blows.get(.spores).damage);
    try expect(y.g.traveler.ailments.confused.buildup.fraction > 0 or y.g.traveler.ailments.confused.active());
}

test "he channels puffy shrooms around himself, never under the hero, and they burst on touch or in time" {
    var y = try Yard.open();
    defer y.close();
    y.begin(.sprout, 4);
    y.finish();
    const h = &y.g.fungi;
    try expect(h.shrooms.len >= 14);
    var farthest: f32 = 0;
    var sizes = [2]f32{ 9, 0 };
    for (h.shrooms.constSlice(), 0..) |s, i| {
        try expect(calc.distXZ(s.pos, calc.zero) <= hazards.Fungi.field + 0.01);
        try expect(calc.distXZ(s.pos, y.g.pos) > s.size * hazards.Shroom.girth);
        farthest = @max(farthest, calc.distXZ(s.pos, calc.zero));
        sizes = .{ @min(sizes[0], s.size), @max(sizes[1], s.size) };
        for (h.shrooms.constSlice()[0..i]) |other| try expect(calc.distXZ(s.pos, other.pos) >= 0.5 * (s.size + other.size) * hazards.Shroom.gap);
    }
    try expect(farthest > 0.7 * hazards.Fungi.field and sizes[1] > 1.6 * sizes[0]);
    y.begin(.sprout, 4);
    y.boss().fungal_build.size = 0.5;
    y.g.fungi = .{};
    y.finish();
    try expect(h.shrooms.len > 0);
    for (h.shrooms.constSlice()) |s| try expect(calc.distXZ(s.pos, y.boss().pos) <= 0.5 * hazards.Fungi.field + 0.01);
    for ([_]bool{ true, false }) |touches| {
        y.meet(4);
        y.g.foes[0].hp = 0;
        y.g.fungi = .{};
        const at = v(0, 0, 4);
        y.g.pos = if (touches) at else at.add(v(1.4, 0, 0));
        h.shrooms.appendAssumeCapacity(.{ .pos = at, .seed = 1, .fuse = 4 });
        var seconds: f32 = 0;
        var swelled: f32 = 0;
        while (h.shrooms.constSlice()[0].ended == null) : (seconds += tick) {
            y.step();
            const heat = h.shrooms.constSlice()[0].heat();
            try expect(heat >= swelled);
            swelled = heat;
        }
        if (touches) try expect(seconds < 1) else try std.testing.expectApproxEqAbs(4, seconds, 0.05);
        try expect(y.lost() > 0);
        for (0..ticksOf(hazards.Shroom.flash) + 2) |_| y.step();
        try std.testing.expectEqual(0, h.shrooms.len);
    }
}

test "with brawlers out his shrooms cover the whole fight, as thick as ever, even if the last brawler falls mid-cast" {
    var y = try Yard.open();
    defer y.close();
    const leash = @import("foe_ai.zig").leash_radius;
    const h = &y.g.fungi;
    for ([_]bool{ false, true }) |bereft| {
        y.meet(4);
        h.* = .{};
        const f = y.boss();
        f.pos = v(4, 0, 0);
        f.initMotion(y.area);
        f.hp = f.max_hp / 2;
        f.recharge = @splat(60);
        const minion = &y.g.foes[1];
        minion.* = .spawn(.fungal_oaf, v(-6, 0, -6));
        minion.summoner = 0;
        minion.initMotion(y.area);
        ai.muster(f, 1);
        f.windUpMove(Move, .sprout);
        var most: usize = 0;
        var farthest: f32 = 0;
        while (f.state == .windup) {
            y.g.traveler.hp = hero.max_hp;
            minion.hp = if (bereft and f.attackProgress() > 0.5) 0 else minion.max_hp;
            y.step();
            most = @max(most, h.shrooms.len);
            for (h.shrooms.constSlice()) |s| farthest = @max(farthest, calc.distXZ(s.pos, f.home));
        }
        try expect(most > 2 * fungal.Sprout.fury);
        try expect(farthest > 0.9 * leash and farthest <= leash + 0.01);
    }
}

test "each swarm is gone before the next one comes up" {
    const cast = ai.blow(.sprout).tell;
    const Shroom = hazards.Shroom;
    try expect(ai.swarm_wait + fungal.Sprout.opens * cast > (fungal.Sprout.closes - 1) * cast + Shroom.fuses[1] + Shroom.flash);
}

fn flurry(y: *Yard, move: V) !struct { swats: usize, slam: bool } {
    var swats: usize = 0;
    var slam = false;
    while (y.boss().state == .windup) {
        y.g.traveler.hp = hero.max_hp;
        y.g.update(.{ .move = move }, y.area);
        if (y.lost() == 0) continue;
        if (y.lost() >= fungal.Slaps.slam_damage) slam = true else swats += 1;
    }
    return .{ .swats = swats, .slam = slam };
}

test "the last slam keeps the slap profile except for damage and crushing" {
    var y = try Yard.open();
    defer y.close();
    y.begin(.slaps, 2.4);
    const f = y.boss();
    f.timer = tick;
    const outcome = ai.strike(f, .{ .pos = y.g.pos, .radius = 0.3, .vulnerable = true }, y.area, &y.g.fx);
    const hit = outcome.strike.hit orelse return error.MissingSlam;
    var expected = f.hitOf(ai.blow(.slaps), hit.away);
    expected.damage = fungal.Slaps.slam_damage;
    expected.crushing = true;
    try std.testing.expectEqualDeep(expected, hit);
}

test "his slaps land from alternate arms on a hero who stands there, and the slam finishes them" {
    var y = try Yard.open();
    defer y.close();
    for (fungal.Slaps.starts, 0..) |start, i| {
        const beat = fungal.Slaps.at((start + 0.01) / fungal.Slaps.tell).?;
        try std.testing.expectEqual(i, beat.index);
        if (i > 0) try expect(beat.side.? != fungal.Slaps.side(i - 1));
    }
    for ([_]f32{ 1.2, 1.5, 2.4, 3.1 }) |distance| {
        y.begin(.slaps, distance);
        const met = try flurry(&y, calc.zero);
        try std.testing.expectEqual(fungal.Slaps.starts.len, met.swats);
        try expect(met.slam);
    }
    y.begin(.slaps, 2.8);
    const fled = try flurry(&y, v(0, 0, 1));
    try expect(fled.swats <= 1 and !fled.slam);
}

test "he uses every move that suits the hero's distance and never neglects one" {
    var y = try Yard.open();
    defer y.close();
    for ([_]f32{ 0.7, 1.4, 2.4, 3.1, 5, 8 }) |distance| {
        y.meet(distance);
        const f = y.boss();
        f.state = .chase;
        var used = std.EnumArray(Move, usize).initFill(0);
        var longest = std.EnumArray(Move, f32).initFill(0);
        var strides: usize = 0;
        var winding = false;
        var stepping = false;
        for (0..ticksOf(120)) |_| {
            const out = if (calc.distXZ(f.pos, calc.zero) > 5) calc.dirXZ(f.pos, calc.zero) else calc.faceToward(f.pos, y.g.pos, f.face);
            const settled = f.state == .chase and f.fungal_motion.?.step == null;
            if (settled and (distance >= ai.blow(.whip).near or calc.distXZ(f.pos, y.g.pos) > ai.blow(.whip).trigger)) y.g.pos = y.area.walkingPoint(f.pos.add(out.scale(distance)));
            y.g.traveler.hp = hero.max_hp;
            y.g.traveler.ailments = .{};
            y.step();
            for (std.enums.values(Move)) |move| longest.set(move, @max(longest.get(move), f.fungal_motion.?.idle.get(move)));
            try expect(f.blow < std.enums.values(Move).len);
            if (f.state == .windup and !winding) used.getPtr(f.currentMove(Move)).* += 1;
            winding = f.state == .windup;
            const mid = f.state == .chase and f.fungal_motion.?.step != null;
            if (mid and !stepping) strides += 1;
            stepping = mid;
        }
        for (std.enums.values(Move)) |move| {
            if (move == .summon or move == .rile or distance > ai.blow(move).trigger) continue;
            try expect(used.get(move) >= 3);
            try expect(longest.get(move) < 2 * ai.patience + fungal.Chain.breather);
        }
        if (distance > ai.blow(.stomp).trigger) try expect(strides > 20);
    }
}

test "he tires with each attack, and after enough of them or long enough he stands winded" {
    var y = try Yard.open();
    defer y.close();
    const f = y.boss();
    const Chain = fungal.Chain;
    const own = ai.blow(.whip).recover;
    for ([_]bool{ false, true }) |stalls| {
        y.meet(9);
        f.state = .chase;
        var last: f32 = own;
        for (1..Chain.most + 1) |thrown| {
            if (stalls and thrown == 2) f.fungal_motion.?.chain.seconds = Chain.longest;
            f.recharge = @splat(60);
            f.windUpMove(Move, .whip);
            y.finish();
            try std.testing.expectEqual(foes.FoeState.recover, f.state);
            var seconds: f32 = 0;
            var panted = false;
            while (f.state == .recover) : (seconds += tick) {
                panted = panted or fungal.Beat.of(f) == .winded;
                y.step();
            }
            const over = thrown == Chain.most or (stalls and thrown == 2);
            try std.testing.expectEqual(over, panted);
            try expect(seconds > last - tick);
            last = seconds;
            if (!over) continue;
            try expect(seconds > Chain.breather);
            break;
        }
        try expect(f.fungal_motion.?.chain.blows == 0);
        f.windUpMove(Move, .whip);
        try expect(f.attack().recover < 1.2 * own);
    }
}

test "he closes in for the moves a hero circling out of reach would never see" {
    var y = try Yard.open();
    defer y.close();
    for ([_]f32{ 3.5, 4.6, 6 }) |ring| {
        y.meet(ring);
        const f = y.boss();
        f.state = .chase;
        var used = std.EnumArray(Move, usize).initFill(0);
        var winding = false;
        var sunk: f32 = 0;
        for (0..ticksOf(90)) |_| {
            const away = calc.dirXZ(f.pos, y.g.pos);
            y.g.traveler.hp = hero.max_hp;
            y.g.traveler.ailments = .{};
            y.g.update(.{ .move = calc.dirXZ(calc.zero, calc.leftXZ(away).add(away.scale(0.8 * (ring - calc.distXZ(f.pos, y.g.pos))))) }, y.area);
            if (f.state == .windup and !winding) used.getPtr(f.currentMove(Move)).* += 1;
            winding = f.state == .windup;
            sunk = @max(sunk, fungal.Pose.of(f, false, 0).sunk());
        }
        try expect(sunk < 0.01);
        for (std.enums.values(Move)) |move| if (move != .summon and move != .rile) try expect(used.get(move) > 0);
    }
}

test "his hazards end with him and do no more harm" {
    var y = try Yard.open();
    defer y.close();
    const h = &y.g.fungi;
    h.shrooms.appendAssumeCapacity(.{ .pos = v(0, 0, 4), .seed = 1, .fuse = 4, .age = 3.9 });
    h.spit(v(0, 5, 0), v(0, 0, 4), 1, .{});
    game_foes.defeat(&y.g, y.boss(), y.area);
    game_projectiles.advanceFungi(&y.g, y.area, true);
    try expect(h.shrooms.constSlice()[0].shown() < 1 and h.shrooms.constSlice()[0].shown() > 0);
    for (0..ticksOf(1)) |_| y.step();
    try std.testing.expectEqual(0, h.shrooms.len + h.balls.len);
    try std.testing.expectEqual(0, y.lost());
    for (fungal.Pose.of(y.boss(), false, 0).glows()) |glow| try expect(glow.power < 2.2);
    for (0..ticksOf(1)) |_| y.step();
    for (fungal.Pose.of(y.boss(), false, 0).glows()) |glow| try std.testing.expectEqual(0, glow.power);
}

test "the hero can run in between any two of his legs and out again, but not through a planted foot" {
    var y = try Yard.open();
    defer y.close();
    const f = y.boss();
    for (0..fungal.leg_count) |i| for (fungal.homes, 0..) |home, k| {
        y.meet(2);
        f.recharge = @splat(60);
        f.state = .recover;
        f.timer = 60;
        const gap = home.lerp(fungal.homes[(k + 1) % fungal.leg_count], 0.5);
        const blocked = i == k;
        const way = calc.dirXZ(calc.zero, if (blocked) home else gap);
        y.g.pos = way.scale(if (blocked) 2.4 else 0);
        for (0..ticksOf(0.7)) |_| y.g.update(.{ .move = if (blocked) way.negate() else way }, y.area);
        if (blocked) {
            try expect(calc.distXZ(y.g.pos, home) > arena.actor_radius);
            try expect(calc.dotXZ(y.g.pos, way) > calc.lengthXZ(home) or calc.lengthXZ(y.g.pos.subtract(way.scale(calc.dotXZ(y.g.pos, way)))) > 0.3);
        } else try expect(calc.dotXZ(y.g.pos, way) > 1.6);
    };
}

test "a foot stops the hero until it has lifted clear for his size" {
    var y = try Yard.open();
    defer y.close();
    const f = y.boss();
    for ([_]f32{ 0.6, 1, 2 }) |size| for ([_]f32{ 0.3, 0.45 }) |lift| {
        y.meet(12);
        f.fungal_build.size = size;
        f.fungal_motion = null;
        f.initMotion(y.area);
        for (&f.fungal_motion.?.feet) |*foot| foot.y = lift * size;
        var bodies = f.contactsFor(.solid);
        try std.testing.expectEqual(lift < 0.4, bodies.next() != null);
    };
}

test "his shins, torso and cap can be struck from every side" {
    var y = try Yard.open();
    defer y.close();
    const f = y.boss();
    const projectile = @import("projectile.zig");
    for (0..fixture.compass_points) |i| {
        const out = calc.heading(fixture.compassAngle(i), 0).scale(4);
        for ([_]f32{ 1.2, 5.4, 7.8 }) |high| {
            const at = v(0, high, 0);
            const aimed = if (high < 2) f.fungal_motion.?.feet[i % fungal.leg_count].add(at) else at;
            try expect(projectile.foeContact(aimed.add(out), aimed.subtract(out), f, y.area) != null);
        }
        try std.testing.expectEqual(null, projectile.foeContact(v(0, 10.6, 0).add(out), v(0, 10.6, 0).subtract(out), f, y.area));
    }
}

test "a blow or shot anywhere among his legs lands, gaps included, without blocking the hero" {
    var y = try Yard.open();
    defer y.close();
    const f = y.boss();
    const projectile = @import("projectile.zig");
    for ([_]f32{ 0.7, 1, 1.4 }) |size| {
        y.meet(12);
        f.fungal_build.size = size;
        f.initMotion(y.area);
        const across = fungal.stance * size;
        for (0..fixture.compass_points) |i| {
            const angle = fixture.compassAngle(i);
            const out = calc.heading(angle, 0).scale(5 * size);
            const beside = calc.heading(angle + std.math.pi / 2.0, 0);
            for ([_]f32{ -1, -0.5, 0, 0.5, 1 }) |aside| for ([_]f32{ 0.3, 1.2, 2.6, 3.8 }) |high| {
                const at = beside.scale(aside * across).add(v(0, high * size, 0));
                try expect(projectile.foeContact(at.add(out), at.subtract(out), f, y.area) != null);
            };
            const past = beside.scale(across + 1.2 * size).add(v(0, 1.2 * size, 0));
            try std.testing.expectEqual(null, projectile.foeContact(past.add(out), past.subtract(out), f, y.area));
        }
        var solid = f.contactsFor(.solid);
        var stops: usize = 0;
        while (solid.next()) |_| stops += 1;
        try std.testing.expectEqual(fungal.leg_count, stops);
    }
    for (0..fixture.compass_points) |i| {
        y.meet(12);
        const way = calc.heading(fixture.compassAngle(i), 0);
        y.g.pos = way.scale(fungal.stance + hero.strikeReach(.sword) - 0.05);
        y.g.face = way.negate();
        f.recharge = @splat(60);
        y.g.update(.{ .attack = true }, y.area);
        for (0..ticksOf(hero.light_strike.time)) |_| y.step();
        try expect(f.hp < f.max_hp);
    }
}

test "his map loads him with fog doors able to bind to him" {
    var map = try map_bundle.loadBundled(map_bundle.fungal_fixture);
    defer map.deinit();
    const area = try fixture.loadedArena(&map);
    defer area.destroy();
    try std.testing.expectEqual(foes.FoeKind.fungal_warden, area.spawns()[0].kind);
    var g = game.Game.fresh(area);
    defer g.deinit();
    try expect(g.foes[0].tune().boss);
    try std.testing.expectEqualStrings("Neruj, Fungal Warden", @import("wardrobe.zig").Model.fungal_warden.fullName());
}
