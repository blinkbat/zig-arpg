const World = @import("world.zig").World;
const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const map_items = @import("map_items.zig");
const rl = @import("raylib");
const fx = @import("fx.zig");
const arena = @import("arena.zig");
const foe_model = @import("foe.zig");
const foe_ai = @import("foe_ai.zig");
const game_attack = @import("game_attack.zig");
const centipede_ai = @import("centipede_ai.zig");
const projectiles = @import("projectile.zig");
const combat = @import("combat.zig");
const sim_time = @import("sim_time.zig");
const calc = @import("calc.zig");
const melee = @import("melee.zig");
const hero_motion = @import("hero_motion.zig");
const bloat_model = @import("bloat.zig");
const golem_model = @import("golem.zig");
const centipede = @import("twinned_centipede.zig");
const progression = @import("progression.zig");
const hero_action = @import("hero_action.zig");
const ailment_model = @import("ailments.zig");
const loot_model = @import("loot.zig");
const interaction = @import("interaction.zig");
const chest_model = @import("chest.zig");
const crystal_model = @import("crystal.zig");
const game = @import("game.zig");
const game_fixture = @import("game_fixture.zig");

const starting_life_flasks = hero_action.starting_life_flasks;
const starting_mana_flasks = hero_action.starting_mana_flasks;
const BeltItem = @import("consumables.zig").BeltItem;
const drink_time = hero_action.drink_time;
const parry_stun = hero_action.parry_stun;
const cast_mana = hero_action.firebolt.mana;
const LootNotices = loot_model.LootNotices;
const max_hp = hero_action.max_hp;
const light_strike = hero_action.light_strike;
const heavy_strike = hero_action.heavy_strike;
const Input = hero_action.Input;
const Action = hero_action.Action;
const Weapon = hero_action.Weapon;
const V = rl.Vector3;
const v = V.init;
const tick = sim_time.tick;
const ticksOf = sim_time.ticksOf;
const pib_trip_stun = foe_ai.pib_trip_stun;
const pressure_time = foe_model.pressure_time;
const stun_decay = foe_model.stun_decay;
const distXZ = calc.distXZ;
const offset = calc.offsetXZ;
const dot = calc.dotXZ;
const inArc = combat.inArc;
const clearTorso = combat.clearTorso;
const FoeState = foe_model.FoeState;
const FoeKind = foe_model.FoeKind;
const GolemBlow = foe_model.GolemBlow;
const golem_blows = foe_model.golem_blows;
const golemCommit = foe_model.golemCommit;
const spine_blow = foe_model.spine_blow;
const spine_aim_lock = foe_model.spine_aim_lock;
const Spine = projectiles.Spine;
const tuning = foe_model.tuning;
const Centipede = foe_model.Centipede;
const Foe = foe_model.Foe;
const Regal = @import("slime.zig").Regal;
const Warp = @import("slime.zig").Warp;
const Feedback = combat.Feedback;
const Item = map_items.Item;
const Reach = interaction.Reach;
const terrain = arena.terrain;
const zero = calc.zero;
const stamina_flash_time = game.stamina_flash_time;
const Game = game.Game;
const duel = game_fixture.duel;
const sturdy_hp = game_fixture.sturdy_hp;
const sturdy = game_fixture.sturdy;
const gateZ = game_fixture.gateZ;
const advance = game_fixture.advance;
const crystalTestWorld = game_fixture.crystalTestWorld;
const restUntilRenewed = game_fixture.restUntilRenewed;
const loadedArena = game_fixture.loadedArena;
const loneGolem = game_fixture.loneGolem;
const onTerrainMap = game_fixture.onTerrainMap;

test "a turned iron gate opens only from its approach side and lets walkers through once raised" {
    var map = try map_format.parse("version: 5\nat: iron_gate 0 0 90 1\n");
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    const approach = v(-0.75, 0, 0);
    const far = v(0.75, 0, 0);
    try area.loadPlayable(&map, approach);
    var g = Game.with(.{ .pos = far }, area);
    defer g.deinit();

    try std.testing.expectEqual(Reach.inspect_gate, g.reachable(area).?);
    g.update(.{ .interact = true }, area);
    const line = g.script.currentLine(&map.script).?;
    try std.testing.expectEqual(.hero, line.portrait);
    try std.testing.expectEqualStrings("This won't open from this side.", line.text.items());
    try std.testing.expect(area.gates()[0].lift == null);
    try std.testing.expect(area.move(far, approach).x > 0);
    try std.testing.expect(area.move(approach, far).x < 0);
    try std.testing.expect(!area.clearStrike(combat.torso(approach), combat.torso(far)));
    g.script.choose(&map.script, 0);

    g.pos = approach;
    try std.testing.expectEqual(Reach{ .gate = 0 }, g.reachable(area).?);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(?f32, 0), area.gates()[0].lift);
    advance(&g, ticksOf(arena.Gate.lift_time / 2), .{}, area);
    try std.testing.expect(area.gates()[0].panel().?.bottom > arena.floor_y);
    try std.testing.expect(area.move(approach, far).x < 0);
    advance(&g, ticksOf(arena.Gate.lift_time), .{}, area);
    try std.testing.expectEqual(@as(?f32, 1), area.gates()[0].lift);
    try std.testing.expect(g.reachable(area) == null);
    try std.testing.expect(area.clearStrike(combat.torso(approach), combat.torso(far)));
    try std.testing.expectApproxEqAbs(far.x, area.move(approach, far).x, 0.001);
    try std.testing.expectApproxEqAbs(approach.x, area.move(far, approach).x, 0.001);
}

test "interact at the top of a raised ladder drops it within reach of the foot" {
    var map = World{};
    defer map.deinit();
    _ = try game_fixture.ladderCliff(&map, true);
    const ladder = blk: {
        const area = try loadedArena(&map);
        defer area.destroy();
        break :blk area.groundMap().ladders.get(0);
    };
    const foot = ladder.endpoint(.foot);
    const top = ladder.endpoint(.top);
    const area = try arena.Arena.playable(&map, foot);
    defer area.destroy();
    var g = Game.with(.{ .pos = foot }, area);
    defer g.deinit();
    try std.testing.expect(g.reachable(area) == null);

    g.pos = top;
    try std.testing.expectEqual(Reach{ .drop_ladder = 0 }, g.reachable(area).?);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(area.groundMap().ladders.get(0).drop != null);
    try std.testing.expectEqual(v(-ladder.dx, 0, -ladder.dz), g.aimFacing());
    try std.testing.expect(g.reachable(area) == null);
    advance(&g, ticksOf(ladder.dropTime()), .{}, area);
    try std.testing.expectEqual(v(-ladder.dx, 0, -ladder.dz), g.face);
    try std.testing.expectEqual(@as(?f32, 1), area.groundMap().ladders.get(0).drop);
    try std.testing.expect(g.reachable(area).? == .ladder);
    g.pos = foot;
    try std.testing.expect(g.reachable(area).? == .ladder);
}

test "Interact fells a bridge with whichever melee weapon is held" {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    for (std.enums.values(Weapon)) |item| {
        if ((item.attack() orelse continue).kind != .melee) continue;
        area.restoreBridgeFalls(&.{});
        var g = Game.fresh(area);
        defer g.deinit();
        g.clearFoes();
        g.restoreCharacter(.{ .loadout = .{ .right = .{ item, .bow } } });
        try std.testing.expectEqual(Reach{ .bridge = 0 }, g.reachable(area).?);
        g.update(.{ .interact = true }, area);
        try std.testing.expect(g.current.action == .heavy and g.current.weapon == item);
        for (0..ticksOf(g.current.duration)) |_| g.update(.{}, area);
        try std.testing.expect(area.bridges()[0].fall != null);
        try std.testing.expectEqual(@as(f32, 0), g.borrowed.weight);
    }
}

test "a bridge opens from its felling bank after it lands and supports crossing in both directions" {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    const pond = area.bridges()[0];
    const trench = area.bridges()[1];
    try std.testing.expect(pond.usable and trench.usable);
    try std.testing.expect(area.groundMap().wet(0, pond.root.z));
    try std.testing.expect(!area.groundMap().wet(0, trench.root.z));
    try std.testing.expect(trench.root.x > trench.tip.x);

    g.pos = v(pond.tip.x + 0.5, 0, pond.tip.z);
    try std.testing.expect(g.reachable(area) == null);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(area.bridges()[0].fall == null);
    g.pos = area.heroStart();
    try std.testing.expectEqual(Reach{ .bridge = 0 }, g.reachable(area).?);
    g.restoreCharacter(.new_game);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.script.active and g.current.action == .idle and area.bridges()[0].fall == null);
    try std.testing.expectEqual(.hero, g.script.currentLine(&map.script).?.portrait);
    g.script.choose(&map.script, 0);
    try std.testing.expect(!g.script.active and g.script.finished.count() == 0);

    const loadout = progression.Loadout{ .right = .{ .bow, .mace } };
    g.restoreCharacter(.{ .loadout = loadout });
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(Action.heavy, g.current.action);
    try std.testing.expectEqual(Weapon.sword, g.current.weapon);
    try std.testing.expect(g.borrowed.weight > 0 and g.borrowed.weight < 1);
    for (0..ticksOf(g.current.duration)) |_| {
        if (area.bridges()[0].fall != null) break;
        try std.testing.expect(g.actionProgress() < heavy_strike.contact);
        try std.testing.expect(g.feel.motor_low == 0 and g.feel.motor_high == 0);
        g.update(.{ .interact = true }, area);
    } else return error.BridgeChopMissed;
    try std.testing.expectEqual(@as(?f32, 0), area.bridges()[0].fall);
    try std.testing.expect(g.feel.motor_low > 0 and g.feel.motor_high > heavy_strike.rumble);
    try std.testing.expectEqual(@as(f32, 1), g.borrowed.weight);
    try std.testing.expectEqual(loadout, g.traveler.loadout);
    try std.testing.expectEqual(Weapon.bow, g.heldForHand(.right).?.item.?);
    const rig = @import("figure_pose.zig").heroRig(&g, area);
    try std.testing.expect(rig.weapon == .sword and rig.weapon_opacity == 1);
    var fading_back = false;
    for (0..ticksOf(arena.bridge.fall_time / 2)) |_| {
        g.update(.{}, area);
        fading_back = fading_back or (g.borrowed.weight > 0 and g.borrowed.weight < 1);
    }
    try std.testing.expect(fading_back);
    try std.testing.expect(!area.bridges()[0].landed());
    try std.testing.expect(g.feel.motor_low == 0 and g.feel.motor_high == 0);
    try std.testing.expect(g.pos.x < -2.5);
    try std.testing.expect(g.reachable(area) == null);
    try std.testing.expectEqual(@as(f32, 0), g.borrowed.weight);
    try std.testing.expectEqual(@as(?Weapon, .bow), @import("figure_pose.zig").heroRig(&g, area).weapon);
    try std.testing.expectEqual(arena.terrain.levelRise(-1), area.walkingHeight(v(0, 0, pond.root.z)));

    for (0..ticksOf(arena.bridge.fall_time)) |_| g.update(.{}, area);
    try std.testing.expect(area.bridges()[0].landed());
    for ([_]f32{ 1, -1 }) |dir| {
        var crossed = false;
        for (0..ticksOf(4)) |_| {
            g.update(.{ .move = v(dir, 0, 0) }, area);
            if (@abs(g.pos.x) < 0.4) {
                crossed = true;
                try std.testing.expectApproxEqAbs(pond.root.y, g.pos.y, 0.0001);
            }
            if (g.pos.x * dir > pond.tip.x + 0.5) break;
        }
        try std.testing.expect(crossed and g.pos.x * dir > pond.tip.x + 0.5);
    }
    try std.testing.expectEqual(arena.terrain.levelRise(-1), area.walkingHeight(v(0, -2.4, pond.root.z)));

    g.pos = v(trench.root.x + 0.5, 0, trench.root.z);
    try std.testing.expectEqual(Reach{ .bridge = 1 }, g.reachable(area).?);
    g.update(.{ .interact = true }, area);
    advance(&g, ticksOf(g.current.duration + arena.bridge.fall_time) + 1, .{}, area);
    for (0..ticksOf(2)) |_| g.update(.{ .move = v(-1, 0, 0) }, area);
    try std.testing.expect(g.pos.x < trench.tip.x and g.fall == 0);

    const saved = area.bridgeFalls();
    try area.loadPlayable(&map, null);
    try std.testing.expect(!area.bridges()[0].landed());
    area.restoreBridgeFalls(saved.constSlice());
    try std.testing.expect(area.bridges()[0].landed() and area.bridges()[1].landed());
}

test "horizontal and diagonal steps cross the coast snag without snapping to shore" {
    var map = try map_bundle.loadBundled(map_bundle.intro_map);
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    const snag = for (area.bridges(), 0..) |span, i| {
        if (span.snag and span.usable) break i;
    } else return error.MissingCoastBridge;
    area.fellBridge(snag);
    _ = area.advanceBridges(arena.bridge.fall_time);
    const span = area.bridges()[snag];
    try std.testing.expect(span.landed());
    for ([_]bool{ false, true }) |run| for ([_]f32{ -1, 1 }) |dir| for ([_]f32{ 0, dir }) |z| for ([_]f32{ 0, -0.4, 0.4 }) |side| {
        const speed = if (run) hero_motion.sprint_speed else hero_motion.walk_speed;
        const start: f32 = if (side == 0) 0 else 0.04;
        g.pos = span.deck(side, if (dir < 0) start else 1 - start);
        for (0..ticksOf(2)) |_| {
            const before = g.pos;
            g.update(.{ .move = v(dir, 0, z), .run = run }, area);
            try std.testing.expect(calc.distXZ(before, g.pos) <= speed * tick + arena.touch_eps);
            try std.testing.expect((g.pos.x - before.x) * dir > 0);
            try std.testing.expect(area.fitsAt(g.pos, g.bodyRadius()) and g.fall == 0);
            const along = span.local(g.pos.x, g.pos.z).y;
            if (if (dir < 0) along > span.run + 0.2 else along < -0.2) break;
        } else return error.BridgeCrossingBlocked;
    };
}

test "plank bridges carry footsteps between banks and leave the lower path open" {
    var map = try map_bundle.loadBundled(map_bundle.plank_bridges_fixture);
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    try std.testing.expectEqual(@as(usize, 2), area.bridges().len);
    try std.testing.expectEqual(arena.terrain.step, area.bridges()[1].tip.y - area.bridges()[1].root.y);
    for (area.bridges(), 0..) |span, i| {
        try std.testing.expect(span.usable and span.landed());
        area.fellBridge(i);
        try std.testing.expect(area.bridges()[i].fall == null);
        for ([_]f32{ 1, -1 }) |dir| {
            const start = if (dir > 0) span.root else span.tip;
            const end = if (dir > 0) span.tip else span.root;
            g.pos = area.grounded(start.add(v(-0.5 * dir, 0, 0)));
            try std.testing.expect(g.reachable(area) == null);
            var sway: f32 = 0;
            for (0..ticksOf(6)) |_| {
                g.update(.{ .move = v(dir, 0, 0) }, area);
                const current = area.bridges()[i];
                sway = @max(sway, @abs(current.planks.?.flex));
                try std.testing.expect(g.fall == 0 and area.fitsAt(g.pos, g.bodyRadius()));
                if ((g.pos.x - end.x) * dir > 0.25) break;
            } else return error.BridgeCrossingBlocked;
            try std.testing.expect(sway > 0.004);
            try std.testing.expectEqual(area.rise(end.x, end.z), g.pos.y);
        }
    }
    area.restoreBridgeFalls(&.{});
    g.pos = area.grounded(v(0, 0, -5));
    for (0..ticksOf(6)) |_| {
        g.update(.{ .move = v(0, 0, 1) }, area);
        try std.testing.expectEqual(-arena.terrain.step, g.pos.y);
        for (area.bridges()) |span| try std.testing.expect(span.landed() and span.planks.?.flex == 0);
        if (g.pos.z > 5) break;
    } else return error.UnderpassBlocked;
}

test "a melee hit fells a bridge trunk on its marked bank" {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    const span = area.bridges()[0];
    const toward = calc.dirXZ(span.root, span.tip);
    for ([_]struct { pos: V, aim: V, heavy: bool = false, fells: bool = false }{
        .{ .pos = area.heroStart(), .aim = toward.negate() },
        .{ .pos = offset(span.tip, toward, 0.5), .aim = toward.negate() },
        .{ .pos = area.heroStart(), .aim = toward, .fells = true },
        .{ .pos = area.heroStart(), .aim = toward, .heavy = true, .fells = true },
    }) |attempt| {
        var g = Game.fresh(area);
        defer g.deinit();
        g.clearFoes();
        g.pos = attempt.pos;
        g.update(.{ .aim = attempt.aim, .attack = !attempt.heavy, .heavy = attempt.heavy }, area);
        try std.testing.expectEqual(if (attempt.heavy) Action.heavy else Action.swing, g.current.action);
        const strike_at = g.current.action.strike().?.contact;
        for (0..ticksOf(g.current.duration)) |_| {
            if (g.actionProgress() >= strike_at) break;
            try std.testing.expect(area.bridges()[0].fall == null);
            g.update(.{}, area);
        } else return error.BridgeStrikeDidNotReachContact;
        try std.testing.expectEqual(attempt.fells, area.bridges()[0].fall != null);
        try std.testing.expect(g.current.bridge_chop == null);
    }
}

test "contact bounds reject distant foes and keep grazing melee hits at the full body radius" {
    for ([_]FoeKind{ .pib, .sporeling, .great_twinned_toad }) |kind| {
        var foe = Foe.spawn(kind, zero);
        if (kind == .great_twinned_toad) foe.toad_build.size = 1.25;
        var bodies = foe.meleeContacts();
        const reach = bodies.next().?.radius + melee.edge_slop;
        try std.testing.expect(foe.contactsNear(v(-2, 0, reach), v(2, 0, reach), melee.edge_slop));
        try std.testing.expect(!foe.contactsNear(v(reach + 1, 0, -2), v(reach + 1, 0, 2), melee.edge_slop));
    }
}

test "a centipede's contact bounds hold every joint and reject points past its body" {
    const area = try arena.testArena();
    defer area.destroy();
    var foe = Foe.spawn(.twinned_centipede, zero);
    foe.initMotion(area);
    foe.centipede_motion.?.enter(.surface);
    var bodies = foe.contacts();
    var far: f32 = 0;
    while (bodies.next()) |body| {
        const edge = body.pos.add(v(body.radius + melee.edge_slop, 0, 0));
        try std.testing.expect(foe.contactsNear(edge, edge, melee.edge_slop));
        far = @max(far, body.pos.x + body.radius);
    }
    try std.testing.expect(far > 0);
    const distant = v(far + melee.edge_slop + 0.1, 0, 0);
    try std.testing.expect(!foe.contactsNear(distant, distant, melee.edge_slop));
}

test "twinned centipede follows alternating bends and switches its leading head against a wall" {
    var yard = try map_format.parse(
        \\version: 5
        \\floor: 28 28
        \\start: 5 4
        \\at: twinned_centipede -5 0
        \\at: wall -5 2.25 0 w=1.8 d=0.4 top=1.6
    );
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const f = &g.foes[0];
    f.centipede_motion = Centipede.init(f, area);
    f.centipede_motion.?.burrow = .surface;
    f.state = .chase;
    f.recharge = @splat(10);
    const c = &f.centipede_motion.?;
    var switched = false;
    var opposite_bend = false;
    var travel_distance: f32 = 0;
    for (0..ticksOf(2.7)) |_| {
        const before = c.body;
        const turn = if (c.arc) |arc| arc.turn else 0;
        const lead = c.lead;
        centipede_ai.chase(f, g.pos, g.pos, area, g.luck.random());
        c.settle(f, area);
        if (c.lead != lead) {
            try std.testing.expectEqualDeep(before, c.body);
            switched = true;
        } else {
            if (c.arc) |arc| opposite_bend = opposite_bend or (turn == -arc.turn);
            travel_distance += distXZ(before[lead.index(0)], c.body[lead.index(0)]);
        }
        for (c.body) |joint| try std.testing.expect(area.fitsAt(joint, centipede.girth));
        for (c.body[0 .. c.body.len - 1], c.body[1..]) |a, b|
            try std.testing.expect(distXZ(a, b) <= centipede.spacing + 0.0001);
    }
    try std.testing.expect(switched and opposite_bend);
    try std.testing.expect(travel_distance > 6);
}

test "twinned centipede steers along a wall when its usual crawl arc is blocked" {
    var yard = try map_format.parse(
        \\version: 8
        \\floor: 28 28
        \\at: wall 0 2 0 w=1.5 d=0.4 top=2
    );
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    const face = v(0, 0, 1);
    var head = zero;
    for (0..200) |_| {
        const next = offset(head, face, 0.01);
        const reached = area.moveWithRadius(head, next, centipede.girth);
        if (distXZ(next, reached) > arena.touch_eps) break;
        head = reached;
    }
    var body: centipede.Body = undefined;
    for (&body, 0..) |*joint, i| joint.* = offset(head, face, -centipede.spacing * @as(f32, @floatFromInt(i)));
    var f = Foe.spawn(.twinned_centipede, body[centipede.middle]);
    f.state = .chase;
    f.face = face;
    f.centipede_motion = .{
        .body = body,
        .blocked = true,
        .burrow = .surface,
        .arc = .{ .origin = head, .face = face, .turn = 1, .short = centipede.Arc.min_short, .end = 1 },
    };
    const motion = &f.centipede_motion.?;
    var original = motion.arc.?;
    var probe = motion.*;
    try std.testing.expect(!probe.move(original.advance(f.tune().speed * tick), area));

    var rng = std.Random.DefaultPrng.init(7);
    centipede_ai.crawl(&f, v(0, 0, 4), area, rng.random());
    try std.testing.expect(motion.arc == null and !motion.blocked and !motion.escaping);
    try std.testing.expectEqual(centipede.End.front, motion.lead);
    try std.testing.expect(distXZ(head, motion.body[0]) > arena.touch_eps);
    for (motion.body) |joint| try std.testing.expect(area.fitsAt(joint, centipede.girth));
}

test "a centipede can reverse onto a head with overlapping joints at the map rim" {
    var yard = try map_format.parse(
        \\version: 6
        \\floor: 28 28
        \\at: twinned_centipede 0 -13.6
    );
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const f = &g.foes[0];
    const c = &f.centipede_motion.?;
    const back = centipede.End.back;
    const head = c.body[back.index(0)];
    try std.testing.expectEqual(@as(f32, 0), calc.distSquaredXZ(head, c.body[back.index(1)]));
    g.pos = head;

    g.update(.{}, area);
    try std.testing.expectEqual(back, c.lead);
    try std.testing.expectEqual(centipede.Burrow.breaching, c.burrow);
    try std.testing.expectApproxEqAbs(@as(f32, 1), calc.lengthXZ(f.face), 0.00001);
}

test "a wall blocks twinned centipede eruption damage but the centipede still rises" {
    var yard = try map_format.parse(game_fixture.burrow_yard);
    defer yard.deinit();
    _ = try yard.add(.{ .kind = .wall, .x = 0.9, .z = 0, .yaw = 90, .shape = .{ .w = 3, .d = 0.3, .top = 2 } });
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    g.pos = v(1.8, 0, 0);
    const f = &g.foes[0];
    const start = f.centipede_motion.?.body[centipede.middle];
    try std.testing.expect(distXZ(start, g.pos) < Centipede.eruption.radius);
    try std.testing.expect(!clearTorso(start, g.pos, area));
    const hp = g.traveler.hp;
    advance(&g, 1 + ticksOf(Centipede.breach_tell), .{}, area);
    try std.testing.expectEqual(centipede.Burrow.rising, f.centipede_motion.?.burrow);
    try std.testing.expectEqual(hp, g.traveler.hp);
}

test "a stun during a dive brings the twinned centipede back up without healing or erupting" {
    var yard = try map_format.parse(
        \\version: 8
        \\floor: 28 28
        \\start: 0 3
        \\at: twinned_centipede 0 0
    );
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const f = &g.foes[0];
    const c = &f.centipede_motion.?;
    for ([_]bool{ false, true }) |resting| {
        c.enter(.surface);
        c.dive(false);
        c.resting_dive = resting;
        f.hp = f.max_hp / 2;
        f.stun = f.stunThreshold();
        f.state = .stunned;
        const hp = f.hp;
        for (0..ticksOf(centipede.dive_time + centipede.rise_time)) |_| {
            g.update(.{}, area);
            try std.testing.expect(f.state == .stunned and f.hp == hp and c.burrow != .under and c.burrow != .breaching);
        }
        try std.testing.expectEqual(centipede.Burrow.surface, c.burrow);
    }
}

test "a boxed-in twinned centipede escapes to open ground after using both healing dives" {
    var yard = try map_format.parse(
        \\version: 8
        \\floor: 28 28
        \\start: 5 0
        \\at: twinned_centipede 0 0
        \\at: wall 0 2.1 0 w=2 d=0.4 top=2
        \\at: wall 0 -2.1 0 w=2 d=0.4 top=2
        \\at: wall 1.55 0 90 w=2.25 d=0.4 top=2
        \\at: wall -1.55 0 90 w=2.25 d=0.4 top=2
    );
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    const f = &g.foes[0];
    const c = &f.centipede_motion.?;
    c.enter(.surface);
    c.mends_left = 0;
    c.burrow_wait = ticksOf(Centipede.burrow_cooldown);
    f.state = .chase;
    f.hp = 19;
    const trapped = f.pos;
    const hero_hp = g.traveler.hp;
    try std.testing.expect(!clearTorso(trapped, g.pos, area));

    for (0..ticksOf(4)) |_| {
        g.update(.{}, area);
        if (c.escaping) break;
    }
    try std.testing.expect(c.escaping and c.burrow == .diving);
    var telegraphed = false;
    var fading_out = false;
    var fading_in = false;
    for (0..ticksOf(centipede.dive_time + Centipede.escape_underground + Centipede.breach_tell + centipede.rise_time + 0.1)) |_| {
        g.update(.{}, area);
        telegraphed = telegraphed or (c.burrow == .breaching and f.buried());
        const partial = f.bodyShown() > 0 and f.bodyShown() < 1;
        fading_out = fading_out or (c.burrow == .diving and partial);
        fading_in = fading_in or (c.burrow == .rising and partial);
        if (c.burrow == .surface) break;
    }
    try std.testing.expect(telegraphed and fading_out and fading_in);
    try std.testing.expect(c.burrow == .surface and !f.buried());
    try std.testing.expect(!c.escaping and f.pos.x > 2.5);
    try std.testing.expect(distXZ(f.pos, g.pos) < Centipede.eruption.radius);
    try std.testing.expect(clearTorso(f.pos, g.pos, area));
    try std.testing.expectEqual(hero_hp, g.traveler.hp);
    try std.testing.expectEqual(@as(u8, 19), f.hp);
    try std.testing.expectEqual(@as(u8, 0), c.mends_left);
    for (c.body) |joint| try std.testing.expect(area.fitsAt(joint, centipede.girth));

    const emerged = f.centipedeHead().pos;
    for (0..ticksOf(0.6)) |_| {
        g.update(.{}, area);
        if (f.state == .windup or distXZ(emerged, f.centipedeHead().pos) > 0.3) break;
    }
    try std.testing.expect(f.state == .windup or distXZ(emerged, f.centipedeHead().pos) > 0.3);
}

test "twinned centipede splashes in clear and murky shallows while tunneling and surfacing" {
    var yard = World{ .start = .{ .x = 5, .z = 0 } };
    defer yard.deinit();
    _ = try yard.add(.{ .kind = .twinned_centipede, .x = 0, .z = 0 });
    const area = try arena.Arena.create();
    defer area.destroy();
    for (std.enums.values(terrain.WaterKind)) |kind| {
        var cells = terrain.Window.around(0, 0, 6, 6).cells();
        while (cells.next()) |cell| yard.terrain.water.put(cell, kind.storeShallow());
        try area.load(&yard);
        var g = Game.fresh(area);
        defer g.deinit();
        const f = &g.foes[0];
        const c = &f.centipede_motion.?;
        f.state = .chase;
        const expected: fx.Kind = switch (kind) {
            .clear => .splash,
            .murkwater => .murk_splash,
            .lava => .lava_splash,
            .fungal_soup => .soup_splash,
        };
        c.dive(false);
        c.resting_dive = true;
        for (0..ticksOf(0.25)) |_| g.advanceFoe(f, area);
        var digging_drops: usize = 0;
        for (&g.fx.particles) |*particle| {
            if (particle.life == 0) continue;
            try std.testing.expectEqual(expected, particle.kind);
            digging_drops += 1;
        }
        try std.testing.expect(digging_drops > 3 * centipede_ai.burrow_drops);
        c.resting_dive = false;
        const initial = f.centipedeHead().pos;
        var travel_drops: usize = 0;
        for ([_]centipede.Burrow{ .under, .breaching }) |phase| {
            c.enter(phase);
            c.burrow_ticks = ticksOf(if (phase == .under) 0.07 else Centipede.breach_tell) - 1;
            g.fx = .{};
            g.update(.{}, area);
            var drops: usize = 0;
            for (&g.fx.particles) |*particle| {
                if (particle.life == 0) continue;
                try std.testing.expectEqual(expected, particle.kind);
                try std.testing.expect(particle.pos.y > arena.floor_y);
                drops += 1;
            }
            try std.testing.expect(drops > 0);
            if (kind != .lava) try std.testing.expectEqual(arena.floor_y, g.fx.ripples[0].pos.y);
            if (phase == .under) {
                try std.testing.expect(distXZ(initial, f.centipedeHead().pos) > arena.touch_eps);
                travel_drops = drops;
                try std.testing.expectEqual(@as(usize, centipede_ai.burrow_drops), travel_drops);
            } else {
                try std.testing.expectEqual(centipede.Burrow.rising, c.burrow);
                try std.testing.expect(drops > travel_drops);
            }
        }
    }
}

test "an eruption warning on a landed bridge stays on the deck" {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    _ = try map.add(.{ .kind = .twinned_centipede, .x = 0, .z = -2.5, .yaw = 90 });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    area.fellBridge(0);
    _ = area.advanceBridges(arena.bridge.fall_time);
    const f = &g.foes[0];
    const c = &f.centipede_motion.?;
    for (&c.body) |*joint| joint.* = area.walkingPoint(v(joint.x, arena.terrain.step, joint.z));
    const fold = c.body[centipede.middle];
    try std.testing.expect(fold.y > area.rise(fold.x, fold.z));
    f.state = .chase;
    c.enter(.breaching);
    var warned: usize = 0;
    for (0..ticksOf(Centipede.breach_tell)) |_| {
        g.fx = .{};
        g.update(.{}, area);
        for (&g.fx.particles) |*particle| {
            if (particle.life == 0) continue;
            const onto = area.walkingPoint(v(particle.pos.x, fold.y, particle.pos.z));
            if (onto.y == area.rise(onto.x, onto.z) or distXZ(particle.pos, fold) < 0.7 * Centipede.eruption.radius) continue;
            try std.testing.expect(particle.pos.y > onto.y + arena.floor_y - arena.terrain.climb);
            warned += 1;
        }
    }
    try std.testing.expect(warned > 0);
}

test "the regal slime heals itself and nearby living slimes once per cast" {
    var yard = try map_format.parse(
        \\version: 5
        \\floor: 24 24
        \\start: 0 -7
        \\at: regal_slime 0 0 90
        \\at: slime 1.6 0
        \\at: wall 0 1.4 0 w=2 d=0.45 top=2
    );
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const caster = &g.foes[0];
    const ally = &g.foes[1];
    try std.testing.expectEqual(FoeKind.regal_slime, caster.kind);
    try std.testing.expect(caster.max_hp > ally.max_hp and caster.face.x > 0.99);
    caster.hp -= Regal.heal_amount + 3;
    ally.hp -= 1;
    g.foes[2] = .spawn(.slime_half, v(-1.6, 0, 0));
    g.foes[3] = .spawn(.slime_quarter, v(0, 0, 2.8));
    g.foes[4] = .spawn(.slime, v(5, 0, 1));
    g.foes[5] = .spawn(.pib, v(-1.6, 0, 1.3));
    g.foes[6] = .spawn(.slime_quarter, v(1.6, 0, 1.4));
    g.foes[7] = .spawn(.slime_quarter, v(-1.6, 0, -1.4));
    for (g.foes[2..7]) |*target| target.hp -= 1;
    g.foes[6].hp = 0;
    g.foes[7].hp -= 1;
    const wounded = caster.hp;
    advance(&g, ticksOf(Regal.windup / 2), .{}, area);
    try std.testing.expectEqual(wounded, caster.hp);
    try std.testing.expect(caster.heal_glow > 0 and caster.heal_glow < 1);
    try std.testing.expectEqual(@as(f32, 0), ally.heal_motes);
    advance(&g, ticksOf(Regal.windup / 2) + 2, .{}, area);
    try std.testing.expectEqual(wounded + Regal.heal_amount, caster.hp);
    try std.testing.expectEqual(ally.max_hp, ally.hp);
    try std.testing.expect(caster.heal_motes > 0 and ally.heal_motes > 0);
    try std.testing.expectEqual(g.foes[2].max_hp, g.foes[2].hp);
    try std.testing.expectEqual(g.foes[7].max_hp, g.foes[7].hp);
    for (g.foes[3..6]) |target| {
        try std.testing.expectEqual(target.max_hp - 1, target.hp);
        try std.testing.expectEqual(@as(f32, 0), target.heal_motes);
    }
    try std.testing.expectEqual(@as(u8, 0), g.foes[6].hp);
    const peak = caster.heal_glow;
    advance(&g, ticksOf(Regal.afterglow / 2), .{}, area);
    try std.testing.expect(caster.heal_glow > 0 and caster.heal_glow < peak);
    advance(&g, ticksOf(Regal.windup), .{}, area);
    try std.testing.expectEqual(wounded + Regal.heal_amount, caster.hp);
    try std.testing.expectEqual(@as(f32, 0), caster.heal_glow);
}

test "the regal slime abandons a heal to retreat and lunges when backed against the map edge" {
    var yard = World{};
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = Game.with(.{ .pos = v(0, 0, 4.2) }, area);
    defer g.deinit();
    const f = &g.foes[0];
    f.* = .spawn(.regal_slime, zero);
    f.warp.wait = Warp.cooldown;
    f.hp -= 3;
    const wounded = f.hp;
    advance(&g, ticksOf(Regal.windup / 2), .{}, area);
    try std.testing.expect(f.heal_charge > 0);
    g.pos.z = 1.45;
    advance(&g, ticksOf(Regal.windup), .{}, area);
    try std.testing.expectEqual(wounded, f.hp);
    try std.testing.expectEqual(@as(f32, 0), f.heal_charge);
    try std.testing.expectEqual(FoeState.chase, f.state);
    try std.testing.expect(f.pos.z < -0.45 and f.face.z > 0.99);

    const against_edge = v(0, 0, -area.halfZ() + arena.actor_radius);
    f.* = .spawn(.regal_slime, against_edge);
    f.warp.wait = Warp.cooldown;
    g.pos = f.pos.add(v(2, 0, 0));
    advance(&g, 6, .{}, area);
    try std.testing.expect(f.pos.x < 0);
    try std.testing.expectApproxEqAbs(against_edge.z, f.pos.z, 0.0001);

    f.* = .spawn(.regal_slime, against_edge);
    f.warp.wait = Warp.cooldown;
    g.pos = f.pos.add(v(0, 0, 1.45));
    advance(&g, 2, .{}, area);
    try std.testing.expectEqual(FoeState.windup, f.state);
    advance(&g, ticksOf(f.attack().tell) + 1, .{}, area);
    try std.testing.expectEqual(FoeState.recover, f.state);
    try std.testing.expectEqual(g.traveler.stats.maxHp() - f.attack().damage, g.traveler.hp);
}

fn pressRegal(area: *arena.Arena, hero_face: V) Game {
    var g = Game.with(.{ .pos = v(0, 0, 2.4), .face = hero_face }, area);
    g.foes[0] = .spawn(.regal_slime, zero);
    g.foes[0].state = .chase;
    return g;
}

test "a pressed regal slime winds up slowly, sinks out of reach and surfaces behind the hero" {
    var yard = World{};
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    for ([_]V{ v(0, 0, -1), v(1, 0, 0) }) |facing| {
        var g = pressRegal(area, facing);
        defer g.deinit();
        const f = &g.foes[0];
        for (0..ticksOf(Warp.windup) - 1) |_| {
            g.update(.{}, area);
            try std.testing.expect(f.warp.stage == .draining);
            try std.testing.expectEqual(zero, f.pos);
        }
        try std.testing.expect(f.buried() and f.contacts().plain.len == 0);
        advance(&g, 3, .{}, area);
        try std.testing.expect(f.warp.stage == .under and f.bodyShown() == 0 and f.marksShown() == 0);
        const landed = f.pos;
        try std.testing.expect(calc.dotXZ(g.face, calc.dirXZ(g.pos, landed)) < -0.99);
        for (&g.fx.stains) |*stain| try std.testing.expect(stain.life == 0);
        var motes: usize = 0;
        for (0..ticksOf(Warp.under) - 4) |_| {
            g.update(.{}, area);
            for (&g.fx.particles) |*p| motes += @intFromBool(p.kind == .crystal_mote and p.life > 0 and calc.distXZ(p.pos, landed) < 1.5);
        }
        try std.testing.expect(f.warp.stage == .under and motes > ticksOf(Warp.under));
        var partial = false;
        var shown: f32 = 0;
        for (0..ticksOf(Warp.rise) + 6) |_| {
            g.update(.{}, area);
            try std.testing.expect(f.bodyShown() >= shown);
            shown = f.bodyShown();
            partial = partial or (shown > 0 and shown < 1);
        }
        try std.testing.expect(partial and shown == 1 and !f.warp.active() and f.sink() == 0);
        for (&g.fx.stains) |*stain| try std.testing.expect(stain.life == 0);
        try std.testing.expect(calc.distXZ(landed, f.pos) < 0.2 and f.contacts().plain.len == 1);

        g.pos = f.pos.add(v(0, 0, 2.4));
        advance(&g, ticksOf(Warp.windup), .{}, area);
        try std.testing.expect(!f.warp.active() and f.warp.wait > Warp.cooldown - 2 * Warp.windup);
    }
}

test "a regal slime picks another side when a wall stands behind the hero" {
    var yard = try map_format.parse(
        \\version: 5
        \\floor: 24 24
        \\start: 0 2.4
        \\at: wall 0 4.4 0 w=3 d=0.45 top=2
    );
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = pressRegal(area, v(0, 0, -1));
    defer g.deinit();
    const f = &g.foes[0];
    advance(&g, ticksOf(Warp.windup) + 2, .{}, area);
    try std.testing.expect(f.warp.stage == .under);
    const heading = calc.dotXZ(g.face, calc.dirXZ(g.pos, f.pos));
    try std.testing.expect(heading > -0.99 and heading < 0.5);
    try std.testing.expect(combat.clearTorso(g.pos, f.pos, area) and calc.distXZ(g.pos, f.pos) > 3.5);
}

test "breaking a regal slime's poise stops its teleport without a jump in its pose" {
    var yard = World{};
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    var g = pressRegal(area, v(0, 0, -1));
    defer g.deinit();
    const f = &g.foes[0];
    advance(&g, ticksOf(0.75 * Warp.windup), .{}, area);
    try std.testing.expect(f.warp.coil == 1 and f.warp.depth > 0 and !f.buried());
    f.staggerFromHit(f.max_hp);
    try std.testing.expectEqual(FoeState.stagger, f.state);
    var coil = f.warp.coil;
    while (coil > 0) {
        g.update(.{}, area);
        try std.testing.expect(!f.warp.active() and f.warp.wait > 0);
        try std.testing.expect(f.warp.coil < coil and coil - f.warp.coil < 0.05);
        coil = f.warp.coil;
    }
    try std.testing.expect(f.sink() == 0 and calc.distXZ(f.pos, zero) < 1);
}

test "a spitter's committed shot hits a standing hero and a walk or roll can evade it" {
    var yard = World{};
    defer yard.deinit();
    const area = try loadedArena(&yard);
    defer area.destroy();
    for ([_]Input{ .{}, .{ .move = v(1, 0, 0) }, .{ .roll = true, .aim = v(0, 0, -1) } }) |input| {
        var g = Game.with(.{ .pos = v(0, 0, 4.8) }, area);
        defer g.deinit();
        const f = &g.foes[0];
        f.* = .spawn(.spine_spitter, zero);
        advance(&g, ticksOf(spine_blow.tell * spine_aim_lock) + 3, .{}, area);
        try std.testing.expect(f.state == .windup and f.attackProgress() >= spine_aim_lock);
        try std.testing.expectEqual(@as(usize, 0), g.spines.len);
        try std.testing.expectEqual(@as(u16, max_hp), g.traveler.hp);
        if (input.roll) {
            for (0..ticksOf(spine_blow.tell)) |_| {
                g.update(.{}, area);
                if (g.spines.len > 0) break;
            } else return error.MissingSpine;
            try std.testing.expectEqual(f.spitterPose(g.time).muzzle(), g.spines.constSlice()[0].flight.tip);
            try std.testing.expect(g.fx.particles[0].kind == .spark and g.fx.particles[0].life > 0);
            advance(&g, ticksOf(0.07), .{}, area);
        }
        g.update(input, area);
        if (input.moving()) {
            for (0..ticksOf(spine_blow.tell)) |_| {
                g.update(input, area);
                if (g.spines.len > 0) break;
            } else return error.MissingSpine;
            try std.testing.expectEqual(@as(f32, 0), g.spines.constSlice()[0].flight.dir.x);
        }
        advance(&g, ticksOf(spine_blow.reach / Spine.speed + Spine.vanish), if (input.roll) .{} else input, area);
        try std.testing.expectEqual(@as(usize, 0), g.spines.len);
        try std.testing.expectEqual(@as(u16, max_hp) - if (input.roll or input.moving()) @as(u16, 0) else spine_blow.damage, g.traveler.hp);
    }
}

test "a directional parry catches a frontal hit and stuns a fresh pib" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    defer g.deinit();
    game_fixture.parryDuelHit(&g, area);
    try std.testing.expectEqual(Feedback.parry, g.feel.feedback);
    try std.testing.expectEqualStrings("PARRY!", g.feel.feedback.banner().?);
    try std.testing.expectEqual(@as(u16, max_hp), g.traveler.hp);
    try std.testing.expectEqual(FoeState.stunned, g.foes[0].state);
    try std.testing.expectEqual(@as(f32, 1), g.foes[0].stunLevel());
    try std.testing.expect(g.feel.motor_high > 0.9 and g.feel.shake > 0.5);
    while (g.current.action == .parry) g.update(.{}, area);
    g.update(.{ .heavy = true }, area);
    advance(&g, 55, .{}, area);
    try std.testing.expectEqual(Feedback.heavy_hit, g.feel.feedback);
    try std.testing.expectEqual(@as(u8, 0), g.foes[0].hp);
    try std.testing.expectEqual(3 * tuning(.pib).fragments, g.traveler.fragments);
    try std.testing.expect(g.fx.stains[0].size > 0);
}

test "a parried centipede bite still starts its cooldown" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    const f = &g.foes[0];
    f.* = .spawn(.twinned_centipede, zero);
    f.centipede_motion = Centipede.init(f, area);
    f.centipede_motion.?.burrow = .surface;
    f.state = .chase;
    const head = f.centipedeHead();
    g.pos = offset(head.pos, head.face, 0.82);
    g.face = head.face.negate();
    centipede_ai.chase(f, g.pos, g.pos, area, g.luck.random());
    while (f.state == .windup) {
        game_fixture.holdParry(&g);
        g.centipedeStrike(f, area);
    }
    try std.testing.expectEqual(FoeState.stunned, f.state);
    try std.testing.expectEqual(g.traveler.stats.maxHp(), g.traveler.hp);
    try std.testing.expectEqual(Centipede.blows.get(.bite).cooldown, f.recharge[Centipede.index(.bite)]);
}

test "a boss needs more than one parry, and every foe resists each later stun" {
    var golem = Foe.spawn(.golem, zero);
    golem.daze(parry_stun);
    try std.testing.expect(golem.state != .stunned and golem.stunLevel() < 1);
    var parries: usize = 1;
    while (golem.state != .stunned) : (parries += 1) golem.daze(parry_stun);
    try std.testing.expect(parries > 1);

    var pib = Foe.spawn(.pib, zero);
    pib.daze(parry_stun);
    try std.testing.expectEqual(FoeState.stunned, pib.state);
    const first = pib.stunThreshold();
    while (pib.state == .stunned) pib.settleStun();
    pib.daze(parry_stun);
    try std.testing.expect(pib.state != .stunned and pib.stunThreshold() > first);
}

test "built stun holds while pressure lasts, then drains away" {
    var foe = Foe.spawn(.pib, zero);
    foe.daze(light_strike.hit.stun);
    const built = foe.stun;
    for (0..ticksOf(pressure_time) - 1) |_| foe.settleStun();
    try std.testing.expectEqual(built, foe.stun);
    foe.daze(light_strike.hit.stun);
    for (0..ticksOf(pressure_time) - 1) |_| foe.settleStun();
    try std.testing.expectEqual(2 * built, foe.stun);
    for (0..2) |_| foe.settleStun();
    try std.testing.expect(foe.stun < 2 * built);
    for (0..ticksOf(1 / stun_decay)) |_| foe.settleStun();
    try std.testing.expectEqual(@as(f32, 0), foe.stun);
    try std.testing.expectEqual(@as(u8, 0), foe.stuns);
}

test "a turned mimic stays disguised until opened, then fights and pays normal rewards" {
    var map = try map_format.parse("version: 8\nstart: 3 0\nat: mimic 0 0 90 seed=763 chestTrim.blue=180\n");
    defer map.deinit();
    const text = try map_format.encode(&map);
    defer std.heap.page_allocator.free(text);
    var loaded = try map_format.parse(text);
    defer loaded.deinit();
    try std.testing.expect(map.placements.items[0].same(loaded.placements.items[0]));
    const area = try loadedArena(&loaded);
    defer area.destroy();
    var g = Game.with(.{ .pos = v(-0.9, 0, 0) }, area);
    defer g.deinit();
    const f = &g.foes[0];
    try std.testing.expectEqual(763, f.mimic_seed);
    f.pos = v(1.1, 0, 0);
    f.state = .chase;
    f.outside_time = foe_ai.leash_grace;
    g.pos = v(foe_ai.leash_radius + 3, 0, 0);
    f.face = arena.facingOf(-90);
    for (0..ticksOf(1)) |_| {
        const before = f.face;
        g.advanceFoe(f, area);
        try std.testing.expect(@abs(calc.angleXZ(before, f.face)) < 0.06);
    }
    try std.testing.expect(f.disguised());
    try std.testing.expectEqual(arena.facingOf(90), f.face);
    try std.testing.expectEqual(v(1.1, 0, 0), f.pos);
    try std.testing.expectEqual(f.pos, f.home);
    g.pos = v(0.2, 0, 0);
    g.update(.{ .interact = true, .toggle_lock = true }, area);
    try std.testing.expect(g.target == null and g.reachable(area) == null);
    g.pos = v(2, 0, 0);
    advance(&g, ticksOf(2), .{}, area);
    try std.testing.expect(f.disguised() and f.marksShown() == 0 and f.bodyShown() == 1);
    try std.testing.expectEqual(f.home, f.pos);
    var hidden = f.meleeContacts();
    try std.testing.expect(hidden.next() == null);
    try std.testing.expectEqual(Reach{ .mimic = 0 }, g.reachable(area).?);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(!f.disguised() and g.reachable(area) == null);
    try std.testing.expect(g.chests.len == 0 and g.traveler.fragments == 0);
    g.update(.{ .toggle_lock = true }, area);
    try std.testing.expectEqual(0, g.lockedFoe());
    const hp = g.traveler.hp;
    const opening = f.blowFor(@import("mimic.zig").Move, .reveal);
    advance(&g, ticksOf(opening.tell), .{}, area);
    try std.testing.expect(!g.traveler.tips.dodge.seen);
    try std.testing.expect(game_fixture.particles(&g.fx, .splinter) > 0);
    advance(&g, ticksOf(opening.recover) + 2, .{}, area);
    try std.testing.expect(g.traveler.tips.dodge.active);
    try std.testing.expectEqual(hp, g.traveler.hp);
    advance(&g, ticksOf(0.6), .{}, area);
    try std.testing.expectEqual(f.blowFor(@import("mimic.zig").Move, .bite).damage, hp - g.traveler.hp);
    var exposed = f.meleeContacts();
    g.landWeaponHit(0, heavy_strike.hit, @floatFromInt(f.hp), exposed.next().?, v(-1, 0, 0), .heavy_hit, area);
    try std.testing.expect(f.hp == 0 and f.slain != null);
    try std.testing.expectEqual(f.tune().fragments, g.traveler.fragments);
    advance(&g, ticksOf(f.corpseHold() + f.corpseFade() / 2), .{}, area);
    try std.testing.expect(f.bodyShown() > 0 and f.bodyShown() < 1);
    advance(&g, ticksOf(f.corpseFade()), .{}, area);
    try std.testing.expect(f.bodyShown() == 0 and g.reachable(area) == null);
}

test "mimic slaps in sequence and winds up a grab after the bite" {
    const area = try arena.testArena();
    defer area.destroy();
    const Move = @import("mimic.zig").Move;
    var g = game_fixture.loneFoe(.mimic, 2.1, area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    const f = &g.foes[0];
    f.state = .chase;
    const hp = g.traveler.hp;
    g.update(.{}, area);
    try std.testing.expect(f.using(Move, .lash));
    const slap = f.attack();
    advance(&g, ticksOf(slap.tell + slap.recover) + 2, .{}, area);
    try std.testing.expectEqual(slap.damage, hp - g.traveler.hp);
    try std.testing.expect(f.using(Move, .backhand));
    const second = f.attack();
    advance(&g, ticksOf(second.tell) + 1, .{}, area);
    try std.testing.expectEqual(slap.damage + second.damage, hp - g.traveler.hp);
    f.pos = g.pos.add(v(0, 0, -0.95));
    f.state = .chase;
    g.advanceFoe(f, area);
    try std.testing.expect(f.using(Move, .bite));
    const bite = f.attack();
    f.finishWindup();
    for (0..ticksOf(bite.recover) + 2) |_| g.advanceFoe(f, area);
    try std.testing.expect(f.using(Move, .grab) and f.attack().tell > 2 * bite.tell);
    try std.testing.expect(f.attack().damage > bite.damage and bite.damage > slap.damage);
}

test "a mimic waits for bite cooldown when both close attacks are spent" {
    const area = try arena.testArena();
    defer area.destroy();
    const Move = @import("mimic.zig").Move;
    var g = game_fixture.loneFoe(.mimic, 1, area);
    defer g.deinit();
    const f = &g.foes[0];
    f.state = .chase;
    f.wait(Move, .bite).* = 2 * tick;
    f.wait(Move, .grab).* = 3 * tick;
    g.advanceFoe(f, area);
    try std.testing.expect(f.state == .chase);
    g.advanceFoe(f, area);
    try std.testing.expect(f.state == .windup and f.using(Move, .bite));
}

test "breaking a mimic's poise during a grab prevents the squeeze" {
    const area = try arena.testArena();
    defer area.destroy();
    const Move = @import("mimic.zig").Move;
    var g = game_fixture.loneFoe(.mimic, 1, area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    const f = &g.foes[0];
    f.windUpMove(Move, .grab);
    f.timer = tick;
    g.update(.{}, area);
    try std.testing.expect(g.grabber() == f);
    const hp = g.traveler.hp;
    const shot = hero_action.quick_shot.weight;
    var contacts = f.meleeContacts();
    g.landWeaponHit(0, shot.hit, @floatFromInt(shot.damage), contacts.next().?, v(0, 0, -1), .hit, area);
    g.update(.{}, area);
    try std.testing.expect(g.grabber() == null and g.current.action == .idle);
    advance(&g, ticksOf(f.blowFor(Move, .grab).recover), .{}, area);
    try std.testing.expectEqual(hp, g.traveler.hp);
}

test "a mimic grab misses a roll and an interrupted hold returns control" {
    const area = try arena.testArena();
    defer area.destroy();
    const Move = @import("mimic.zig").Move;
    var g = game_fixture.loneFoe(.mimic, 1, area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    const f = &g.foes[0];
    f.windUpMove(Move, .grab);
    f.timer = tick;
    g.start(.roll);
    g.advanceFoe(f, area);
    try std.testing.expect(g.grabber() == null);
    g.current = .{};
    f.windUpMove(Move, .grab);
    f.timer = tick;
    g.update(.{}, area);
    try std.testing.expect(g.grabber() == f);
    f.hp = 0;
    g.update(.{}, area);
    try std.testing.expect(g.grabber() == null and g.current.action == .idle);
}

test "a chest reveals its item before a separate collection from the front" {
    var w = World{};
    defer w.deinit();
    w.start = .{ .x = 6, .z = 6 };
    _ = try w.add(.{ .kind = .chest, .x = 0, .z = 0 });
    _ = try w.add(.{ .kind = .chest, .x = 4, .z = 0, .yaw = 90 });
    const area = try loadedArena(&w);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const stand = chest_model.half_depth + arena.actor_radius + 0.1;
    g.pos = v(0, 0, -stand);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.chests.constSlice()[0].opened == null and g.traveler.loot_notices.popups.len == 0);
    g.pos = v(0, 0, stand);
    const flasks = g.traveler.life_flasks;
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.chests.constSlice()[0].opened != null and g.chests.constSlice()[1].opened == null);
    try std.testing.expectEqual(flasks, g.traveler.life_flasks);
    const began = g.chests.constSlice()[0];
    try std.testing.expectEqual(@as(f32, 0), began.itemOpacity(g.time));
    const revealing = began.itemOpacity(g.time + 0.75 * chest_model.open_time);
    try std.testing.expect(revealing > 0 and revealing < 1);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.reachable(area) == null and g.traveler.pouch.count(.cracked_fragment) == 0 and g.traveler.loot_notices.popups.len == 0);
    advance(&g, ticksOf(chest_model.open_time), .{}, area);
    try std.testing.expectEqual(@as(f32, 1), g.chests.constSlice()[0].lid(g.time));
    try std.testing.expectEqual(@as(f32, 1), g.chests.constSlice()[0].itemOpacity(g.time));
    g.pos = v(0, 0, -stand);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.traveler.pouch.count(.cracked_fragment) == 0 and g.traveler.loot_notices.popups.len == 0);
    g.pos = v(0, 0, stand);
    try std.testing.expectEqual(Reach{ .chest_item = 0 }, g.reachable(area).?);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(u16, 1), g.traveler.pouch.count(.cracked_fragment));
    try std.testing.expectEqual(Item.cracked_fragment, g.traveler.loot_notices.popups.constSlice()[0].what.item);
    const taken = g.chests.constSlice()[0];
    const fading = taken.itemOpacity(g.time + loot_model.collect_fade / 2);
    try std.testing.expect(fading > 0 and fading < 1);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(u16, 1), g.traveler.pouch.count(.cracked_fragment));
    advance(&g, ticksOf(LootNotices.duration) + 1, .{}, area);
    g.advanceNotices(LootNotices.duration);
    try std.testing.expect(g.traveler.loot_notices.popups.len == 0 and taken.itemOpacity(g.time) == 0);
    g.pos = v(4 + stand, 0, 0);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.chests.constSlice()[1].opened != null and g.chests.constSlice()[1].collected == null);
    try std.testing.expectEqual(@as(u16, 1), g.traveler.pouch.count(.cracked_fragment));
    advance(&g, ticksOf(chest_model.open_time) + 1, .{}, area);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(u16, 2), g.traveler.pouch.count(.cracked_fragment));
    g.rise(area);
    g.pos = v(4 + stand, 0, 0);
    try std.testing.expect(g.chests.constSlice()[1].collected != null and g.reachable(area) == null);
    const stopped = area.move(v(0, 0, 2), v(0, 0, 0));
    try std.testing.expectApproxEqAbs(chest_model.half_depth + arena.actor_radius, stopped.z, 0.01);
    try std.testing.expect(!area.clearStrike(v(0, 0.3, 1), v(0, 0.3, -1)));
    try std.testing.expectEqual(@as(f32, 1), area.sight().sightCoverage(v(0, 0, 2), v(0, 0, -3)));
    try std.testing.expectEqual(@as(usize, 0), area.opaqueBlocks().len);
}

test "a new traveler equips the sword through the Tome and cuts the inspected vines in one swing" {
    const driver = @import("driver.zig");
    var map = try map_bundle.loadBundled(map_bundle.first_cave);
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    var initial = driver.initialCharacter(map_bundle.first_cave);
    initial.fragments = 11;
    driver.restoreStartingCharacter(&g, initial);
    g.script.startMap(&map, .{ .hero = &g, .area = area });
    try std.testing.expectEqual(Weapon.empty, g.weapon());
    try std.testing.expect(g.heldForHand(.left) == null and g.heldForHand(.right) == null);
    try std.testing.expect(g.traveler.arrows == 0 and g.traveler.lantern and g.traveler.memorized == null);
    try std.testing.expectEqual(starting_life_flasks, g.traveler.life_flasks);
    try std.testing.expectEqual(starting_mana_flasks, g.traveler.mana_flasks);
    try std.testing.expectEqual(@as(u16, 11), g.traveler.fragments);
    g.update(.{ .attack = true, .swap_weapon = true }, area);
    try std.testing.expectEqual(Action.idle, g.current.action);

    for (g.caves.constSlice(), 0..) |c, i| {
        if (!std.mem.eql(u8, c.at.door_name.constSlice(), "entrance")) continue;
        g.pos = area.grounded(c.at.landing());
        g.update(.{ .interact = true }, area);
        try std.testing.expectEqual(@as(?usize, i), g.cave_request);
        g.cave_request = null;
        break;
    } else return error.MissingTutorialEntrance;

    const chest = g.chests.constSlice()[0].at;
    const box = chest.block();
    const approach = map.namedLocation(driver.first_cave_in.approach).?.region();
    for ([_]f32{ -1, 1 }) |side| {
        for ([_]f32{ box.d, box.d + loot_model.chest_reach }) |depth| {
            const corner = box.world(side * (box.w + loot_model.chest_side_reach), depth);
            try std.testing.expect(approach.contains(corner.x, corner.y));
        }
    }
    const front = box.world(0, box.d + arena.actor_radius + 0.12);
    g.pos = area.grounded(v(front.x, chest.y, front.y));
    try std.testing.expectEqual(Reach{ .chest = 0 }, g.reachable(area).?);
    const before = g.configuredLoadout();
    g.advanceScriptedTick(.{ .interact = true }, area, &map, false);
    try std.testing.expect(g.chests.constSlice()[0].opened != null and g.chests.constSlice()[0].collected == null);
    try std.testing.expect(g.reachable(area) == null);
    try std.testing.expect(!g.traveler.tips.sword.active);
    for (0..ticksOf(chest_model.open_time) + 1) |_| g.advanceScriptedTick(.{}, area, &map, false);
    try std.testing.expectEqual(@as(f32, 1), g.chests.constSlice()[0].itemOpacity(g.time));
    try std.testing.expect(!g.traveler.tips.sword.active);
    try std.testing.expectEqual(progression.GearAccess.unarmed, g.character().gear_access);
    try std.testing.expectEqual(Reach{ .chest_item = 0 }, g.reachable(area).?);

    g.advanceScriptedTick(.{ .interact = true }, area, &map, false);
    try std.testing.expect(g.chests.constSlice()[0].collected != null and g.reachable(area) == null);
    try std.testing.expectEqual(Weapon.empty, g.weapon());
    try std.testing.expectEqual(before, g.configuredLoadout());
    try std.testing.expectEqual(progression.GearAccess.sword, g.character().gear_access);
    try std.testing.expect(g.traveler.tips.sword.active);
    try std.testing.expectEqual(Item.sword, g.traveler.loot_notices.popups.constSlice()[0].what.item);

    const hud = @import("hud.zig");
    const hud_tips = @import("hud_tips.zig");
    const size = hud.View.reference;
    const pointer = rl.Vector2.init(0, 0);
    try std.testing.expect(hud_tips.stepSwordTip(&g, .{}, pointer, size, 0.075));
    try std.testing.expect(g.traveler.tips.sword.opacity > 0 and g.traveler.tips.sword.opacity < 1);
    _ = hud_tips.stepSwordTip(&g, .{}, pointer, size, LootNotices.duration + 1);
    try std.testing.expect(g.traveler.tips.sword.active and g.traveler.tips.sword.opacity == 1);
    try std.testing.expect(hud_tips.stepSwordTip(&g, .{ .confirm = true }, pointer, size, 0.075));
    try std.testing.expect(!g.traveler.tips.sword.active and g.traveler.tips.sword.opacity > 0 and g.traveler.tips.sword.opacity < 1);
    try std.testing.expect(!hud_tips.stepSwordTip(&g, .{}, pointer, size, 0.2));
    try std.testing.expectEqual(@as(f32, 0), g.traveler.tips.sword.opacity);

    const cave_index = for (g.caves.constSlice(), 0..) |c, i| {
        if (c.at.kind == .vine_cave) break i;
    } else return error.MissingTutorialVines;
    const door = g.caves.constSlice()[cave_index].at;
    g.clearFoes();
    g.pos = area.grounded(door.point(0, 0, 1.08));
    g.face = door.into;
    try std.testing.expectEqual(Reach.inspect_vines, g.reachable(area).?);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.cave_request == null and g.script.active);
    const thought = g.script.currentLine(&map.script).?;
    try std.testing.expectEqual(.hero, thought.portrait);
    try std.testing.expectEqualStrings("Dense vines block the way. Hmm...", thought.text.items());
    g.script.choose(&map.script, 0);

    var menu = @import("menu.zig").State{ .screen = .playing };
    _ = menu.update(.{ .tome = true }, false, pointer, size, 0.2);
    try std.testing.expectEqual(.character, menu.screen);
    menu.updateCharacter(&g, .{ .menu = .{ .part = true }, .pointer = pointer }, size, 0.2);
    menu.updateCharacter(&g, .{ .pointer = pointer }, size, 0.2);
    menu.updateCharacter(&g, .{ .menu = .{ .confirm = true }, .pointer = pointer }, size, 0.2);
    try std.testing.expectEqual(Weapon.empty, g.weapon());
    menu.updateCharacter(&g, .{ .menu = .{ .confirm = true }, .pointer = pointer }, size, 0.2);
    try std.testing.expectEqual(Weapon.sword, g.weapon());
    try std.testing.expect(!g.traveler.tips.sword.active and g.traveler.tips.sword.waiting_for_equip);
    menu.updateCharacter(&g, .{ .menu = .{ .tome = true }, .pointer = pointer }, size, 0.2);
    try std.testing.expectEqual(.playing, menu.screen);
    try std.testing.expect(g.traveler.tips.sword.active and !g.traveler.tips.sword.waiting_for_equip);
    try std.testing.expectEqual(progression.Hand.right, g.traveler.tips.sword.hand.?);
    try std.testing.expect(hud_tips.stepSwordTip(&g, .{ .back = true }, pointer, size, 0.2));

    g.update(.{ .attack = true, .aim = door.into }, area);
    advance(&g, ticksOf(hero_action.attack_time) + 1, .{}, area);
    try std.testing.expectEqual(@as(u8, 0), g.caves.constSlice()[cave_index].hp);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(?usize, cave_index), g.cave_request);
}

test "a pickup beside an opening chest is gathered immediately and the repeat pickup toasts" {
    var w = World{};
    defer w.deinit();
    w.start = .{ .x = 0, .z = 1 };
    _ = try w.add(.{ .kind = .chest, .x = 0, .z = 0 });
    _ = try w.add(.{ .kind = .cracked_fragment, .x = 0, .z = 1.5 });
    const area = try loadedArena(&w);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.update(.{ .interact = true }, area);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(u16, 1), g.traveler.pouch.count(.cracked_fragment));
    try std.testing.expect(g.traveler.loot_notices.popups.len == 1 and g.traveler.loot_notices.toasts.len == 0);
    advance(&g, ticksOf(chest_model.open_time) + 1, .{}, area);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(u16, 2), g.traveler.pouch.count(.cracked_fragment));
    try std.testing.expect(g.traveler.loot_notices.popups.len == 1 and g.traveler.loot_notices.toasts.len == 1);
    try std.testing.expectEqual(Item.cracked_fragment, g.traveler.loot_notices.toasts.constSlice()[0].what.item);
}

test "a wall between the hero and a chest blocks its prompt and interaction" {
    var w = World{};
    defer w.deinit();
    w.start = .{ .x = 0, .z = 1.14 };
    _ = try w.add(.{ .kind = .chest, .x = 0, .z = 0 });
    const wall = try w.add(.{ .kind = .wall, .x = 0, .z = 0.55, .shape = .{ .w = 1, .d = 0.2, .top = 2 } });
    const area = try loadedArena(&w);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    try std.testing.expect(g.reachable(area) == null);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.chests.constSlice()[0].opened == null);
    w.get(wall).?.x = 4;
    try area.load(&w);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.chests.constSlice()[0].opened != null);
}

test "bow quick and charged shots spend ammo at release and an empty quiver refuses both" {
    var map = World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.with(.{ .arrows = 2 }, area);
    defer g.deinit();
    g.update(.{ .swap_weapon = true, .guard = true }, area);
    try std.testing.expect(g.weapon() == .bow and !g.guard);
    g.update(.{ .attack = true }, area);
    try std.testing.expectEqual(Action.quick_shot, g.current.action);
    try std.testing.expectEqual(@as(u8, 2), g.traveler.arrows);
    advance(&g, ticksOf(hero_action.quick_shot.weight.time) + 1, .{}, area);
    try std.testing.expectEqual(@as(u8, 1), g.traveler.arrows);

    g.update(.{ .heavy = true }, area);
    try std.testing.expectEqual(Action.charged_shot, g.current.action);
    var saw_rise = false;
    var saw_fall = false;
    var saw_peak = false;
    while (g.current.action == .charged_shot) {
        const alpha = g.bowGlint();
        if (alpha == 1) saw_peak = true;
        if (alpha > 0 and alpha < 1) {
            if (saw_peak) saw_fall = true else saw_rise = true;
        }
        if (g.actionProgress() < hero_action.charged_shot.weight.contact) try std.testing.expectEqual(@as(u8, 1), g.traveler.arrows);
        g.update(.{}, area);
    }
    try std.testing.expect(saw_rise and saw_peak and saw_fall);
    try std.testing.expectEqual(@as(u8, 0), g.traveler.arrows);
    const stamina = g.traveler.stamina;
    g.update(.{ .attack = true }, area);
    g.update(.{ .heavy = true }, area);
    try std.testing.expect(g.current.action == .idle and g.traveler.arrows == 0 and g.feel.dry_bow > 0 and g.traveler.stamina >= stamina);
    g.update(.{ .swap_weapon = true, .attack = true }, area);
    try std.testing.expect(g.weapon() == .sword and g.current.action == .swing);
}

test "a left-hand Firebolt request checks both resources before spending" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    g.traveler.loadout.cycle(.left);
    g.traveler.memorized = .firebolt;
    g.traveler.mana = cast_mana - 1;
    g.update(.{ .guard_pressed = true }, area);
    try std.testing.expectEqual(Action.idle, g.current.action);
    try std.testing.expectEqual(g.traveler.stats.maxStamina(), g.traveler.stamina);
    try std.testing.expectEqual(cast_mana - 1, g.traveler.mana);
    g.traveler.mana = cast_mana;
    g.traveler.stamina = hero_action.cast_stamina - 1;
    g.traveler.rest = 1;
    g.update(.{ .guard_pressed = true }, area);
    try std.testing.expectEqual(Action.idle, g.current.action);
    try std.testing.expectEqual(cast_mana, g.traveler.mana);
    g.traveler.stamina = hero_action.cast_stamina;
    g.update(.{ .guard_pressed = true }, area);
    try std.testing.expectEqual(Action.cast, g.current.action);
    try std.testing.expect(g.current.left and g.current.weapon == .wand);
    try std.testing.expectEqual(@as(f32, 0), g.traveler.mana);
    try std.testing.expectEqual(@as(f32, 0), g.traveler.stamina);
}

test "heavy bow and Firebolt hold their charge, move slowly, and fire once on release" {
    var map = World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    for ([_]Weapon{ .bow, .wand, .staff }) |item| {
        const projectile: Action = if (item == .bow) .charged_shot else .cast;
        var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1), .arrows = @as(u8, 2), .memorized = @as(?progression.Spell, .firebolt), .loadout = progression.Loadout{ .right = .{ item, .sword } } }, area);
        defer g.deinit();
        g.update(.{ .heavy = true, .heavy_held = true }, area);
        advance(&g, ticksOf(1), .{ .heavy_held = true }, area);
        try std.testing.expectEqual(projectile, g.current.action);
        try std.testing.expectEqual(hero_action.Charge.Phase.held, g.current.charge.?.phase);
        try std.testing.expectEqual(@as(u8, 2), g.traveler.arrows);
        try std.testing.expectEqual(@as(usize, 0), g.firebolts.len);
        const timer = g.current.timer;
        const stamina = g.traveler.stamina;
        const mana = g.traveler.mana;
        const travel_ticks = 24;
        advance(&g, travel_ticks, .{ .heavy_held = true, .move = v(1, 0, 0) }, area);
        try std.testing.expectEqual(timer, g.current.timer);
        try std.testing.expectEqual(stamina, g.traveler.stamina);
        try std.testing.expectEqual(mana, g.traveler.mana);
        try std.testing.expectApproxEqAbs(hero_motion.guard_speed * tick * travel_ticks, g.pos.x, 0.001);
        try std.testing.expectEqual(v(0, 0, 1), g.face);
        if (item == .bow) {
            var pose = @import("art.zig").Actors.init(&g, area);
            defer pose.deinit();
            try std.testing.expect(g.bowGlint() >= 0.99 and pose.rig.nock_opacity == 1);
        } else {
            try std.testing.expect(g.current.cast_origin == null);
        }
        g.update(.{ .aim = v(1, 0, 0) }, area);
        try std.testing.expect(g.face.x > 0 and g.face.x < 1);
        if (item != .bow) {
            try std.testing.expect(!g.holdsCharge() and g.current.cast_origin == null);
            for (0..ticksOf(g.current.duration * (hero_action.cast_release - hero_action.cast_channel))) |_| {
                if (g.current.cast_origin != null) break;
                try std.testing.expect(g.firebolts.len == 0);
                g.update(.{ .aim = v(-1, 0, 0) }, area);
            }
            try std.testing.expect(g.current.cast_origin != null and g.actionProgress() >= hero_action.cast_release);
            const bolt = g.firebolts.constSlice()[0];
            if (item == .staff) {
                try std.testing.expect(g.current.cast_origin.?.y > g.pos.y + 2.1);
                try std.testing.expect(bolt.emergence > bolt.flight.distance and bolt.emergence < 0.25);
            } else try std.testing.expect(bolt.emergence > 0.25);
            try std.testing.expectEqual(0, bolt.opacity());
            const focus = @import("figure_pose.zig").heroRig(&g, area).spellFocus();
            try std.testing.expect(focus.distance(g.current.cast_origin.?) < 0.001);
            try std.testing.expect(focus.distance(bolt.visiblePoint(0)) < 0.001);
        }
        try std.testing.expect(g.current.charge == null);
        const fired = if (item == .bow) g.shots.constSlice()[0].flight.dir else g.firebolts.constSlice()[0].flight.dir;
        try std.testing.expect(fired.x > 0.98);
        try std.testing.expectEqual(if (item == .bow) @as(u8, 1) else @as(u8, 2), g.traveler.arrows);
        if (item == .bow) try std.testing.expectEqual(@as(usize, 1), g.shots.len) else try std.testing.expectEqual(@as(usize, 1), g.firebolts.len);
        advance(&g, 8, .{ .heavy_held = true }, area);
        try std.testing.expectEqual(v(1, 0, 0), g.face);
        if (item == .bow) try std.testing.expectEqual(@as(u8, 1), g.traveler.arrows) else try std.testing.expectEqual(@as(usize, 1), g.firebolts.len);
    }
}

test "sprinting and rolling cancel a draw or held charge on the same tick" {
    var map = World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    for ([_]Weapon{ .bow, .staff, .wand }) |item| {
        const off_hand = item == .wand;
        const loadout = if (off_hand) progression.Loadout{ .left_slot = 1 } else progression.Loadout{ .right = .{ item, .sword } };
        for ([_]bool{ false, true }) |held| {
            for ([_]bool{ false, true }) |roll| {
                var g = Game.with(.{ .pos = zero, .arrows = @as(u8, 2), .memorized = @as(?progression.Spell, .firebolt), .loadout = loadout }, area);
                defer g.deinit();
                g.update(.{ .heavy = !off_hand, .heavy_held = !off_hand, .guard_pressed = off_hand, .guard = off_hand }, area);
                if (held) advance(&g, ticksOf(1), .{ .heavy_held = !off_hand, .guard = off_hand }, area);
                const move = v(1, 0, 0);
                g.update(.{ .move = move, .heavy_held = !off_hand, .guard = off_hand }, area);
                try std.testing.expectEqual(if (held) hero_action.Charge.Phase.held else .drawing, g.current.charge.?.phase);
                try std.testing.expectApproxEqAbs(hero_motion.guard_speed * tick, g.pos.x, 0.00001);
                try std.testing.expect(g.pos.x <= 0.7 * hero_motion.walk_speed * tick);
                const before = g.pos.x;
                g.update(.{ .move = move, .roll = roll, .run = true, .heavy_held = !off_hand, .guard = off_hand }, area);
                try std.testing.expect(g.current.charge == null and g.queue.action == .idle);
                try std.testing.expectEqual(if (roll) Action.roll else .idle, g.current.action);
                if (roll) {
                    try std.testing.expect(g.pos.x - before > hero_motion.sprint_speed * tick);
                } else {
                    try std.testing.expectApproxEqAbs(hero_motion.sprint_speed * tick, g.pos.x - before, 0.00001);
                }
                advance(&g, ticksOf(1), .{}, area);
                try std.testing.expect(g.traveler.arrows == 2 and g.shots.len == 0 and g.firebolts.len == 0);
            }
        }
    }
}

test "letting go of a heavy bow shot early commits the original release" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .arrows = @as(u8, 2), .loadout = progression.Loadout{ .right_slot = 1 } }, area);
    defer g.deinit();
    g.clearFoes();
    g.update(.{ .heavy = true, .heavy_held = true }, area);
    const release = v(1, 0, 0);
    g.update(.{ .heavy_release_aim = release }, area);
    try std.testing.expectEqual(hero_action.Charge.Phase.committed, g.current.charge.?.phase);
    try std.testing.expectEqual(@as(u8, 2), g.traveler.arrows);
    for (0..ticksOf(hero_action.charged_shot.weight.time)) |_| {
        g.update(.{ .heavy_held = true, .aim = release.negate() }, area);
        if (g.shots.len != 0) break;
    }
    try std.testing.expectEqual(@as(u8, 1), g.traveler.arrows);
    try std.testing.expectEqual(@as(usize, 1), g.shots.len);
    try std.testing.expect(g.shots.constSlice()[0].flight.dir.x > 0.99);
}

test "the left-hand action can hold Firebolt while the right hand keeps a sword" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .memorized = @as(?progression.Spell, .firebolt), .loadout = progression.Loadout{ .left_slot = 1 } }, area);
    defer g.deinit();
    g.clearFoes();
    g.update(.{ .guard_pressed = true, .guard = true }, area);
    advance(&g, ticksOf(1), .{ .guard = true }, area);
    try std.testing.expect(g.current.action == .cast and g.current.left and g.firebolts.len == 0 and g.holdsCharge());
    g.update(.{}, area);
    try std.testing.expect(g.firebolts.len == 0 and !g.holdsCharge());
    advance(&g, ticksOf(g.current.duration * (hero_action.cast_release - hero_action.cast_channel)), .{}, area);
    try std.testing.expect(g.firebolts.len == 1 and !g.holdsCharge());
}

test "hand swap inputs skip empty slots and can select gear from a saved empty slot" {
    const area = try arena.testArena();
    defer area.destroy();
    const loadout = progression.Loadout{ .right = .{ .sword, .empty }, .left = .{ .empty, .buckler } };
    var g = Game.with(.{ .loadout = loadout }, area);
    defer g.deinit();
    g.clearFoes();
    g.traveler.stamina = 0;
    g.update(.{ .attack = true }, area);
    try std.testing.expectEqual(Action.swing, g.queue.action);
    g.update(.{ .swap_weapon = true }, area);
    try std.testing.expectEqual(loadout, g.traveler.loadout);
    try std.testing.expectEqual(Action.swing, g.queue.action);
    g.update(.{ .swap_left = true }, area);
    try std.testing.expectEqual(Weapon.buckler, g.traveler.loadout.wielded(.left).?);
    g.update(.{ .swap_weapon = true, .swap_left = true }, area);
    try std.testing.expectEqual(Weapon.sword, g.traveler.loadout.wielded(.right).?);
    try std.testing.expectEqual(Weapon.buckler, g.traveler.loadout.wielded(.left).?);
    try std.testing.expectEqual(progression.Hand.left, g.traveler.loadout.last_swapped);
}

test "equipment keeps its owning hand while fading and recognizes identical gear swapped between hands" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .loadout = progression.Loadout{ .left = .{ .buckler, .staff } } }, area);
    defer g.deinit();
    g.clearFoes();
    try std.testing.expectEqual(Weapon.sword, g.heldForHand(.right).?.item.?);
    try std.testing.expectEqual(Weapon.buckler, g.heldForHand(.left).?.item.?);

    g.update(.{ .swap_left = true }, area);
    g.update(.{}, area);
    const departing = g.heldForHand(.right).?;
    try std.testing.expect(departing.item == .sword and departing.opacity > 0 and departing.opacity < 1);
    for (0..ticksOf(0.5)) |_| g.update(.{}, area);
    try std.testing.expectEqual(Weapon.staff, g.heldForHand(.left).?.item.?);
    try std.testing.expectEqual(@as(f32, 1), g.heldForHand(.left).?.opacity);
    try std.testing.expect(g.heldForHand(.right) == null);

    g.traveler.loadout.put(.right, 0, .staff);
    g.update(.{}, area);
    try std.testing.expectEqual(Weapon.staff, g.heldForHand(.right).?.item.?);
    try std.testing.expectEqual(@as(f32, 1), g.heldForHand(.right).?.opacity);
    try std.testing.expect(g.heldForHand(.left) == null);
}

test "an immediate left-hand swing has its blade by the start of the swipe" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]Weapon{ .wand, .staff }) |prior| {
        var g = Game.with(.{ .loadout = progression.Loadout{ .right = .{ .buckler, .bow }, .left = .{ prior, .sword }, .last_swapped = .left } }, area);
        defer g.deinit();
        g.clearFoes();
        g.update(.{ .swap_left = true, .attack = true }, area);
        try std.testing.expect(g.current.action == .swing and g.current.left);
        for (0..ticksOf(light_strike.time)) |_| {
            if (g.actionProgress() >= melee.light_start) break;
            g.update(.{}, area);
        }
        try std.testing.expectEqual(Weapon.sword, g.held_off.item.?);
        try std.testing.expectEqual(@as(f32, 1), g.held_off.opacity);
    }
}

test "the off-hand attack gets the hero up from a crystal" {
    var map = World{};
    defer map.deinit();
    try crystalTestWorld(&map);
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    try restUntilRenewed(&g, area);
    while (!g.atCrystal()) g.update(.{}, area);
    g.update(.{ .guard_pressed = true }, area);
    try std.testing.expect(g.resting.?.rising == null);
    g.traveler.loadout.put(.left, 0, .wand);
    g.update(.{ .guard_pressed = true }, area);
    try std.testing.expect(g.resting.?.rising != null);
}

test "death rises at the last crystal with fragments lost and opened chests, gathered items and dropped loot kept in bounds" {
    var w = World{};
    defer w.deinit();
    try crystalTestWorld(&w);
    const area = try loadedArena(&w);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.traveler.fragments = 40;
    g.traveler.hp = 0;
    g.traveler.life_flasks = 0;
    g.traveler.mana_flasks = 0;
    g.traveler.belt.add(.mana);
    g.traveler.belt.index = 1;
    g.pos = v(-3, 0, -3);
    @import("game_harm.zig").die(&g, area);
    g.rise(area);
    try std.testing.expectEqual(area.heroStart(), g.pos);
    try std.testing.expectEqual(@as(u32, 0), g.traveler.fragments);
    try std.testing.expectEqual(starting_life_flasks, g.traveler.life_flasks);
    try std.testing.expectEqual(starting_mana_flasks, g.traveler.mana_flasks);
    try std.testing.expectEqual(BeltItem.mana, g.traveler.belt.current().?);

    try restUntilRenewed(&g, area);
    const spot = g.respawn.?;
    g.chests.slice()[0].opened = g.time;
    g.items.slice()[0].collected = g.time;
    const placed = g.items.len;
    for (0..1000) |_| {
        g.items.add(.{ .pos = v(3, 0, 3), .born = g.time, .dropped = true });
        g.traveler.fragments = 25;
        g.traveler.hp = 0;
        g.pos = v(5, 0, 5);
        g.foes[0].hp = 0;
        @import("game_harm.zig").die(&g, area);
        g.rise(area);
    }
    try std.testing.expectEqual(spot.pos, g.pos);
    try std.testing.expectEqual(spot.face, g.face);
    try std.testing.expectEqual(@as(u32, 0), g.traveler.fragments);
    try std.testing.expectEqual(g.traveler.stats.maxHp(), g.traveler.hp);
    try std.testing.expect(g.resting == null and g.crystals.constSlice()[0].glow == 0);
    try std.testing.expectEqual(placed, g.items.len);
    try std.testing.expect(g.chests.constSlice()[0].opened != null and g.items.constSlice()[0].collected != null);
    try std.testing.expect(g.foes[0].hp > 0);
}

test "a crystal at a cliff edge keeps the resting hero on the supported tier" {
    var w = World{};
    defer w.deinit();
    arena.terrain.paint(&w, -5, 0, -4, 4, 1);
    w.start = .{ .x = -0.19, .z = 0.25 };
    _ = try w.add(.{ .kind = .crystal, .x = -1.5, .z = 0.25 });
    const area = try loadedArena(&w);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    try std.testing.expectEqual(arena.terrain.step, g.pos.y);
    const from = g.pos;
    try restUntilRenewed(&g, area);
    try std.testing.expectEqual(from, g.resting.?.seat);
    try std.testing.expectEqual(area.grounded(g.pos), g.respawn.?.pos);
}

test "resting at a crystal from a fallen bridge keeps the seat and respawn on the deck" {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    _ = try map.add(.{ .kind = .crystal, .x = -4.1, .z = -2.5 });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    area.fellBridge(0);
    _ = area.advanceBridges(arena.bridge.fall_time);
    const span = area.bridges()[0];
    g.pos = span.deck(0, (-2.4 - span.root.x) / span.run);
    try std.testing.expect(area.rise(g.pos.x, g.pos.z) < g.pos.y);
    try restUntilRenewed(&g, area);
    const seat = g.resting.?.seat;
    try std.testing.expect(area.rise(seat.x, seat.z) < seat.y);
    try std.testing.expectEqual(area.walkingHeight(seat), seat.y);
    try std.testing.expectEqual(seat, g.respawn.?.pos);
    g.rise(area);
    try std.testing.expectEqual(seat, g.pos);
}

test "vitality and endurance set resource pools, healing and guarded recovery" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .stats = hero_action.Stats{ .vitality = 50, .endurance = 20 } }, area);
    defer g.deinit();
    g.clearFoes();
    const stats = g.traveler.stats;
    const base = hero_action.Stats{};
    try std.testing.expect(stats.maxHp() > base.maxHp() and stats.maxStamina() > base.maxStamina());
    for ([_]bool{ false, true }) |guarding| try std.testing.expect(stats.staminaRegen(guarding) > base.staminaRegen(guarding));
    try std.testing.expectEqual(stats.maxHp(), g.traveler.hp);
    try std.testing.expectEqual(stats.maxStamina(), g.traveler.stamina);
    g.traveler.hp -= 1;
    g.update(.{ .use_item = true }, area);
    advance(&g, ticksOf(drink_time), .{}, area);
    try std.testing.expectEqual(stats.maxHp(), g.traveler.hp);
    try std.testing.expectEqual(starting_life_flasks - 1, g.traveler.life_flasks);
    g.traveler.stamina = 150;
    g.update(.{}, area);
    try std.testing.expectApproxEqAbs(150 + stats.staminaRegen(false) * tick, g.traveler.stamina, 0.0001);
    const before = g.traveler.stamina;
    g.update(.{ .guard = true }, area);
    try std.testing.expectApproxEqAbs(before + stats.staminaRegen(true) * tick, g.traveler.stamina, 0.0001);
}

test "weighted swings hit in front through both cuts without reaching beyond the head" {
    var map = World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    for ([_]Weapon{ .mace, .poleaxe }) |weapon| {
        for ([_]Action{ .swing, .heavy }) |action| {
            for ([_]melee.Cut{ .fore, .back }) |cut| {
                var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1), .loadout = progression.Loadout{ .right = .{ weapon, .empty } } }, area);
                defer g.deinit();
                g.clearFoes();
                const weight = hero_action.strikeWeight(weapon, action).?;
                const reach: f32 = if (weapon == .mace) 1.25 else 1.82;
                g.foes[0] = .spawn(.slime_quarter, v(0, 0, reach));
                g.foes[1] = .spawn(.slime_quarter, v(0, 0, reach + weight.advance + 0.78));
                g.start(action);
                g.current.cut = cut;
                var walking = false;
                errdefer std.debug.print("{s} {s} {s} hero={any} near={any} far={any}\n", .{ @tagName(weapon), @tagName(action), @tagName(cut), g.pos, g.foes[0].pos, g.foes[1].pos });
                for (0..ticksOf(weight.time * 0.72)) |_| {
                    game_attack.advanceAction(&g, .{}, &walking, area);
                    if (g.actionProgress() < melee.swing(action == .heavy).start) try std.testing.expect(!g.current.struck.isSet(0));
                }
                try std.testing.expect(g.current.struck.isSet(0));
                try std.testing.expect(!g.current.struck.isSet(1));
            }
        }
    }
}

test "the spear reaches down its point and leaves foes beside the thrust alone" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]Action{ .swing, .heavy }) |action| {
        var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1), .loadout = progression.Loadout{ .right = .{ .spear, .empty } } }, area);
        defer g.deinit();
        g.clearFoes();
        const weight = hero_action.strikeWeight(.spear, action).?;
        g.foes[0] = .spawn(.slime_quarter, v(0, 0, 2.2));
        g.foes[1] = .spawn(.slime_quarter, v(0.9, 0, 1.4));
        for (g.foes[0..2]) |*foe| {
            foe.state = .stunned;
            foe.timer = weight.time;
        }
        g.update(.{ .attack = action == .swing, .heavy = action == .heavy }, area);
        try std.testing.expectEqual(action, g.current.action);
        advance(&g, ticksOf(weight.time * weight.contact), .{}, area);
        try std.testing.expect(g.current.struck.isSet(0));
        try std.testing.expect(!g.current.struck.isSet(1));
    }
}

test "collecting a partially revealed pickup fades from its current brightness" {
    const duration = loot_model.collect_fade;
    var pickup = loot_model.GroundPickup{ .pos = zero, .born = 0 };
    try std.testing.expectEqual(@as(f32, 0), pickup.opacity(0));
    try std.testing.expectEqual(@as(f32, 1), pickup.opacity(duration));
    const mid = duration / 2;
    pickup.collected = mid;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), pickup.opacity(mid), 0.0001);
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), pickup.opacity(duration), 0.0001);
    try std.testing.expectEqual(@as(f32, 0), pickup.opacity(2 * duration));
}

test "a placed Cracked Fragment waits for a nearby interact press and pays once" {
    var map = World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .cracked_fragment, .x = 3, .z = 0 });
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(usize, 1), g.items.len);
    g.pos = v(3, 0, 0);
    g.update(.{}, area);
    try std.testing.expectEqual(@as(u16, 0), g.traveler.fragments);
    g.update(.{ .interact = true }, area);
    g.update(.{ .interact = true }, area);
    try std.testing.expectEqual(@as(?usize, null), g.nearbyItem(area));
    try std.testing.expect(g.items.constSlice()[0].opacity(g.time) > 0);
    advance(&g, ticksOf(loot_model.collect_fade), .{}, area);
    try std.testing.expectEqual(@as(f32, 0), g.items.constSlice()[0].opacity(g.time));
    try std.testing.expect(g.nearbyItem(area) == null);
    try std.testing.expectEqual(@as(u16, 1), g.traveler.pouch.count(.cracked_fragment));
}

test "a lethal blow awards the foe's fragments and play carries on" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    defer g.deinit();
    g.traveler.fragments = 0;
    g.foes[0].hp = 2;
    g.foes[0].timer = tuning(.pib).blows[0].tell;
    g.update(.{ .attack = true }, area);
    advance(&g, 40, .{}, area);
    try std.testing.expectEqual(.playing, g.state);
    for (g.foes) |f| try std.testing.expectEqual(@as(u8, 0), f.hp);
    try std.testing.expectEqual(tuning(.pib).fragments, g.traveler.fragments);
}

test "holding guard spends stamina, depleted guard breaks and back attacks bypass it" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    defer g.deinit();
    g.foes[0].timer = 0.25;
    advance(&g, 32, .{ .guard = true }, area);
    try std.testing.expectEqual(Feedback.block, g.feel.feedback);
    try std.testing.expectApproxEqAbs(hero_action.max_stamina - hero_action.block_cost, g.traveler.stamina, 0.01);
    try std.testing.expect(g.velocity.z > 0 and g.traveler.hp == max_hp);
    g.foes[0].state = .windup;
    g.foes[0].timer = 0.001;
    g.traveler.stamina = 4;
    g.update(.{ .guard = true }, area);
    try std.testing.expectEqual(Feedback.break_guard, g.feel.feedback);
    try std.testing.expectEqualStrings("GUARD BROKEN!", g.feel.feedback.banner().?);
    try std.testing.expect(!g.guard and g.current.action == .idle);
    try std.testing.expect(g.traveler.hp == max_hp - tuning(.pib).blows[0].damage and g.traveler.stamina == 0);
    g.update(.{ .guard = true }, area);
    try std.testing.expect(g.guard and g.current.action == .idle);
    try std.testing.expectApproxEqAbs(g.traveler.stats.staminaRegen(true) * tick, g.traveler.stamina, 0.0001);

    var back = duel(area);
    defer back.deinit();
    back.face = v(0, 0, 1);
    back.update(.{ .guard = true, .aim = v(0, 0, -1) }, area);
    try std.testing.expect(back.face.z > 0 and back.face.z < 1);
    try std.testing.expectEqual(Feedback.hurt, back.feel.feedback);
    try std.testing.expectEqual(@as(u16, max_hp - tuning(.pib).blows[0].damage), back.traveler.hp);
}

test "a successful block recovers immediately only when it spends the last stamina" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]f32{ 0, 1 }) |left| {
        var g = duel(area);
        defer g.deinit();
        g.traveler.stamina = hero_action.block_cost + left;
        g.traveler.rest = 1;
        g.update(.{ .guard = true }, area);
        try std.testing.expectEqual(Feedback.block, g.feel.feedback);
        try std.testing.expectEqual(left, g.traveler.stamina);
        g.update(.{ .guard = true }, area);
        const expected = if (left == 0) g.traveler.stats.staminaRegen(true) * tick else left;
        try std.testing.expectApproxEqAbs(expected, g.traveler.stamina, 0.0001);
    }
}

test "early roll avoids contact but roll recovery can be punished" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    defer g.deinit();
    g.update(.{ .roll = true, .move = v(1, 0, 0) }, area);
    try std.testing.expect(g.traveler.hp == max_hp and g.pos.x > 0 and g.traveler.stamina == hero_action.max_stamina - hero_action.roll_cost);
    g.current.action = .roll;
    g.current.timer = hero_action.roll_time * 0.2;
    g.foes[0].state = .windup;
    g.foes[0].timer = tick;
    g.update(.{}, area);
    try std.testing.expect(g.traveler.hp == max_hp - tuning(.pib).blows[0].damage);
}

test "a heavy on a recovering foe leaves its recovery alone" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    defer g.deinit();
    sturdy(&g.foes[0]);
    g.foes[0].state = .recover;
    g.foes[0].timer = 2;
    g.update(.{ .heavy = true }, area);
    var ticks: usize = 1;
    for (0..60) |_| {
        g.update(.{}, area);
        ticks += 1;
        if (g.foes[0].hp < sturdy_hp) break;
    }
    try std.testing.expect(g.foes[0].hp < sturdy_hp);
    try std.testing.expectEqual(FoeState.recover, g.foes[0].state);
    try std.testing.expectApproxEqAbs(2 - @as(f32, @floatFromInt(ticks)) * tick, g.foes[0].timer, 1e-4);
}

test "breaking poise interrupts a tell, a light attack hits once, hits respect facing" {
    const area = try arena.testArena();
    defer area.destroy();
    var heavy = duel(area);
    defer heavy.deinit();
    sturdy(&heavy.foes[0]);
    heavy.foes[0].timer = tuning(.pib).blows[0].tell;
    heavy.update(.{ .heavy = true }, area);
    for (0..60) |_| {
        heavy.update(.{}, area);
        if (heavy.foes[0].hp < sturdy_hp) break;
    }
    try std.testing.expectEqual(@as(u8, sturdy_hp - heavy_strike.damage), heavy.foes[0].hp);
    try std.testing.expectEqual(FoeState.stagger, heavy.foes[0].state);
    try std.testing.expect(heavy.foes[0].velocity.z < -5);
    var light = duel(area);
    defer light.deinit();
    sturdy(&light.foes[0]);
    light.foes[0].timer = tuning(.pib).blows[0].tell;
    light.update(.{ .attack = true }, area);
    advance(&light, 20, .{}, area);
    try std.testing.expectEqual(FoeState.stagger, light.foes[0].state);
    advance(&light, 25, .{}, area);
    try std.testing.expectEqual(@as(u8, sturdy_hp - light_strike.damage), light.foes[0].hp);
    try std.testing.expect(light.foes[0].state != .stagger);
    var miss = duel(area);
    defer miss.deinit();
    sturdy(&miss.foes[0]);
    miss.foes[0].timer = tuning(.pib).blows[0].tell;
    miss.update(.{ .attack = true, .aim = v(0, 0, 1) }, area);
    advance(&miss, 45, .{}, area);
    try std.testing.expectEqual(@as(u8, sturdy_hp), miss.foes[0].hp);
}

test "knockback decays into the floor edge and blood lands as finite decals" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    g.pos = v(area.halfX() - arena.actor_radius - 0.04, 0, 0);
    g.velocity = v(12, 0, 1);
    g.fx.burst(.blood, zero, v(1, 0, 0), 48, 0.7);
    advance(&g, 120, .{}, area);
    const clearance = area.floorClearance(g.pos);
    try std.testing.expect(clearance >= arena.actor_radius - 0.00001 and clearance < arena.actor_radius + 0.002);
    try std.testing.expect(distXZ(g.velocity, zero) < 0.01);
    try std.testing.expect(g.fx.next_stain > 0);
    for (g.fx.particles) |p| try std.testing.expectEqual(@as(f32, 0), p.life);
    advance(&g, 600, .{}, area);
    try std.testing.expectEqual(zero, g.velocity);
}

test "fatal hit freezes combat while its impact decays, and a fresh game restores resources" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    defer g.deinit();
    g.traveler.hp = tuning(.pib).blows[0].damage;
    g.update(.{}, area);
    try std.testing.expectEqual(.dead, g.state);
    try std.testing.expectEqual(.idle, g.current.action);
    try std.testing.expectEqual(.idle, g.queue.action);
    try std.testing.expect(g.feel.motor_low > 0);
    advance(&g, 160, .{ .use_item = true, .cycle_item = true, .heavy = true }, area);
    try std.testing.expect(g.traveler.hp == 0 and g.feel.motor_low == 0 and g.feel.shake == 0 and g.traveler.life_flasks == starting_life_flasks and g.traveler.mana_flasks == starting_mana_flasks);
    g.deinit();
    g = Game.fresh(area);
    try std.testing.expect(g.state == .playing and g.traveler.hp == max_hp and g.traveler.fragments == 0 and g.traveler.life_flasks == starting_life_flasks and g.traveler.mana_flasks == starting_mana_flasks);
}

test "a hero reversal takes several bounded ticks and finishes even after a tap" {
    const area = try arena.testArena();
    defer area.destroy();
    const back = v(0, 0, 1);
    for ([_]Input{
        .{ .move = back },
        .{ .aim = back, .guard = true },
        .{ .aim = back, .attack = true },
        .{ .move = back, .roll = true },
    }) |input| {
        var g = Game.with(.{ .pos = zero, .face = back.negate() }, area);
        defer g.deinit();
        g.clearFoes();
        for (0..ticksOf(0.1)) |i| {
            const before = g.face;
            g.update(if (i == 0) input else .{}, area);
            const angle = @abs(calc.angleXZ(before, g.face));
            try std.testing.expect(angle <= hero_motion.turn_rate * tick + 0.00001);
            try std.testing.expectApproxEqAbs(@as(f32, 1), calc.lengthXZ(g.face), 0.00001);
            if (i == 0) {
                try std.testing.expect(angle > 0 and dot(g.face, back) < 0);
                if (input.moving()) try std.testing.expect(g.pos.z > 0);
            }
        }
        try std.testing.expectEqual(back, g.face);
    }
}

test "movement respects analog magnitude and a flask restores health" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.update(.{ .move = v(0.4, 0, 0) }, area);
    try std.testing.expectApproxEqAbs(0.4 * hero_motion.walk_speed * tick, g.pos.x, 0.0001);
    try std.testing.expectApproxEqAbs(@sin(hero_motion.turn_rate * tick), g.face.x, 0.0001);
    const before_run = g.pos.x;
    g.update(.{ .move = v(0.4, 0, 0), .run = true }, area);
    try std.testing.expectApproxEqAbs(0.4 * hero_motion.sprint_speed * tick, g.pos.x - before_run, 0.0001);
    g.traveler.hp = 30;
    g.update(.{ .use_item = true }, area);
    try std.testing.expect(g.traveler.hp == 30 and g.traveler.life_flasks == starting_life_flasks);
    advance(&g, ticksOf(drink_time), .{}, area);
    try std.testing.expect(g.traveler.hp == 30 + hero_action.flask_heal and g.traveler.life_flasks == starting_life_flasks - 1);
    for (g.fx.particles) |p| {
        if (p.life > 0 and p.kind == .heal) break;
    } else return error.MissingHealingEffect;
}

test "cycling changes which flask the drink control uses" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.restoreCharacter(.{ .flask_capacity = 2 });
    try std.testing.expectEqual(BeltItem.life, g.traveler.belt.current().?);
    g.traveler.hp = 30;
    g.update(.{ .cycle_item = true, .use_item = true }, area);
    try std.testing.expectEqual(BeltItem.mana, g.traveler.belt.current().?);
    try std.testing.expectEqual(@as(u8, 1), g.traveler.mana_flasks);
    try std.testing.expectEqual(@as(u8, 30), g.traveler.hp);

    g.traveler.mana = 0;
    g.update(.{ .use_item = true }, area);
    const regen = g.traveler.stats.manaRegen() * tick;
    const recovered = g.traveler.stats.maxMana() * hero_action.flask_mana_fraction;
    try std.testing.expectApproxEqAbs(regen, g.traveler.mana, 0.0001);
    try std.testing.expectEqual(@as(u8, 1), g.traveler.mana_flasks);
    var ticks: f32 = 1;
    while (g.current.action == .drink) : (ticks += 1) g.update(.{}, area);
    try std.testing.expectApproxEqAbs(recovered + ticks * regen, g.traveler.mana, 0.0001);
    try std.testing.expectEqual(@as(u8, 0), g.traveler.mana_flasks);
    try std.testing.expectEqual(starting_life_flasks, g.traveler.life_flasks);

    g.update(.{ .use_item = true }, area);
    try std.testing.expectApproxEqAbs(recovered + (ticks + 1) * regen, g.traveler.mana, 0.0001);
    try std.testing.expectEqual(@as(u8, 30), g.traveler.hp);

    g.update(.{ .cycle_item = true, .use_item = true }, area);
    try std.testing.expectEqual(BeltItem.life, g.traveler.belt.current().?);
    advance(&g, ticksOf(drink_time), .{}, area);
    try std.testing.expectEqual(starting_life_flasks - 1, g.traveler.life_flasks);
    try std.testing.expectEqual(@as(u8, 30) + hero_action.flask_heal, g.traveler.hp);
}

test "heavy contacts a body's width along the visible overhead sweep once" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]f32{ -1.5, 0, 1.5 }) |x| {
        var g = duel(area);
        defer g.deinit();
        g.foes[0] = .spawn(.pib, v(x, 0, -1.3));
        sturdy(&g.foes[0]);
        g.foes[0].state = .recover;
        g.foes[0].timer = 3;
        g.update(.{ .heavy = true }, area);
        advance(&g, 95, .{}, area);
        try std.testing.expectEqual(@as(u8, if (x == 0) sturdy_hp - heavy_strike.damage else sturdy_hp), g.foes[0].hp);
    }
}

test "a simultaneous hurt or heavy hit cannot erase a parry cue, and a stunned foe takes a heavy's extra damage" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    defer g.deinit();
    g.traveler.fragments = tuning(.pib).fragments;
    g.foes[1] = g.foes[0];
    g.foes[1].pos.x = 0.22;
    sturdy(&g.foes[1]);
    game_fixture.parryDuelHit(&g, area);
    try std.testing.expectEqual(Feedback.parry, g.feel.feedback);
    try std.testing.expect(g.foes[0].state == .stunned and g.traveler.hp < max_hp);

    g.foes[0].pos = v(0.05, 0, -1.3);
    g.foes[1].pos = v(-0.05, 0, -1.3);
    g.start(.heavy);
    g.current.timer = hero_action.heavy_time * (1 - heavy_strike.contact) - tick;
    g.update(.{}, area);
    try std.testing.expectEqual(Feedback.parry, g.feel.feedback);
    try std.testing.expect(g.foes[0].hp == 0 and g.foes[1].hp == sturdy_hp - heavy_strike.damage);
}

test "a foe keeps its last heading when a roll crosses its center" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = duel(area);
    defer g.deinit();
    g.foes[0] = .spawn(.pib, g.pos);
    g.foes[0].face = v(1, 0, 0);
    g.foes[0].state = .chase;
    g.update(.{}, area);
    try std.testing.expectEqual(FoeState.windup, g.foes[0].state);
    try std.testing.expectEqual(v(1, 0, 0), g.foes[0].face);
}

test "gateposts stop player and enemy strikes while a clear stroke beside a post connects" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }) |clear| {
        const z = gateZ(area) + (if (clear) @as(f32, 1.0) else 0);
        const hero = v(0.70, 0, z);
        const foe = v(2.10, 0, z);
        for ([_]bool{ false, true }) |heavy| {
            var g = duel(area);
            defer g.deinit();
            g.pos = hero;
            g.foes[0] = .spawn(.pib, foe);
            g.foes[0].state = .recover;
            g.foes[0].timer = 5;
            g.update(.{ .attack = !heavy, .heavy = heavy, .aim = v(1, 0, 0) }, area);
            advance(&g, 86, .{}, area);
            try std.testing.expectEqual(clear, g.foes[0].hp != tuning(.pib).hp);
        }
        var g = duel(area);
        defer g.deinit();
        g.pos = hero;
        g.foes[0].pos = foe;
        g.foes[0].face = v(-1, 0, 0);
        g.update(.{}, area);
        try std.testing.expectEqual(clear, g.traveler.hp < max_hp);
    }
}

test "a trunk screens an idle foe from aggro and lock-on until the hero steps aside" {
    const area = try arena.testArena();
    defer area.destroy();
    const t = area.trees()[0];
    var g = duel(area);
    defer g.deinit();
    g.pos = v(t.x - 1.5, 0, t.z);
    g.foes[0] = .spawn(.pib, v(t.x + 1.5, 0, t.z));
    g.update(.{ .toggle_lock = true }, area);
    try std.testing.expect(g.target == null and g.foes[0].state == .idle);
    g.pos.z += 1.8;
    g.update(.{ .toggle_lock = true }, area);
    try std.testing.expect(g.lockedFoe() == 0 and g.foes[0].state == .chase);
}

test "slimes pursue a stationary opponent around posts and braziers from either side" {
    const area = try arena.testArena();
    defer area.destroy();
    const bowl = area.braziers()[1].contact;
    const contact_radius = area.braziers()[1].radius + arena.actor_radius;
    const rim_angle: f32 = std.math.pi / 20.0;
    for ([_][2]V{
        .{ v(0.70, 0, gateZ(area)), v(2.10, 0, gateZ(area)) },
        .{ v(bowl.x - 0.866, 0, bowl.z - 0.5), v(bowl.x + 0.866, 0, bowl.z + 0.5) },
        .{ v(0, 0, gateZ(area)), v(bowl.x + contact_radius * @cos(rim_angle), 0, bowl.z + contact_radius * @sin(rim_angle)) },
    }) |pair| {
        for (0..2) |i| {
            var g = duel(area);
            defer g.deinit();
            g.pos = pair[i];
            g.foes[0] = .spawn(.slime, pair[1 - i]);
            g.foes[0].state = .chase;
            for (0..ticksOf(5)) |_| {
                g.update(.{}, area);
                if (g.traveler.hp < max_hp) break;
            }
            try std.testing.expect(g.traveler.hp < max_hp);
        }
    }
}

test "walk, dodge and impulses stop at arena solids and at the marked platform edge" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    const brazier = area.braziers()[0].contact;
    g.pos = v(brazier.x, 0, brazier.z + 1.4);
    g.update(.{ .roll = true, .move = v(0, 0, -1) }, area);
    advance(&g, 60, .{ .move = v(0, 0, -1) }, area);
    try std.testing.expectApproxEqAbs(arena.actor_radius + area.braziers()[0].radius, distXZ(g.pos, brazier), 0.0001);
    g.pos = v(arena.pillar_x, 0, gateZ(area) + 1);
    g.velocity = v(0, 0, -12);
    advance(&g, 100, .{ .move = v(0, 0, -1) }, area);
    try std.testing.expectApproxEqAbs(gateZ(area) + arena.pillar_depth / 2 + arena.actor_radius, g.pos.z, 0.0001);
    g.pos = zero;
    advance(&g, ticksOf((area.halfX() + 1) / hero_motion.sprint_speed), .{ .move = v(1, 0, 0), .run = true }, area);
    try std.testing.expectApproxEqAbs(arena.actor_radius, area.floorClearance(g.pos), 0.0001);
}

test "a rolling hero can clear a foe's flank or pass through with Slipstream" {
    var map = World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    const girth = tuning(.golem).girth;
    for ([_]enum { blocked, flanking, slipstream }{ .blocked, .flanking, .slipstream }) |route| {
        const flank = route == .flanking;
        const x = if (flank) girth + (arena.actor_radius + hero_action.roll_radius) / 2 else 0;
        var g = Game.with(.{ .pos = v(x, 0, -1.6) }, area);
        defer g.deinit();
        if (route == .slipstream) try game_fixture.withNodes(&g, &.{.slipstream});
        g.foes[0] = .spawn(.golem, zero);
        g.foes[0].state = .recover;
        g.foes[0].timer = 2;
        g.update(.{ .roll = true, .move = v(0, 0, 1) }, area);
        var crossed_body = false;
        for (0..ticksOf(hero_action.roll_time)) |_| {
            const clear = distXZ(g.pos, g.foes[0].pos) >= hero_action.roll_radius + girth - 2 * arena.touch_eps;
            if (route != .slipstream) try std.testing.expect(clear);
            if (route == .blocked) try std.testing.expect(g.pos.z < g.foes[0].pos.z);
            crossed_body = crossed_body or !clear;
            g.update(.{ .move = v(0, 0, 1) }, area);
        }
        if (route != .blocked) try std.testing.expect(g.pos.z > g.foes[0].pos.z);
        try std.testing.expectEqual(route == .slipstream, crossed_body);
    }
}

test "a hero anywhere around a crystal, even pressed against it, can rest there" {
    var w = World{};
    defer w.deinit();
    try crystalTestWorld(&w);
    const area = try loadedArena(&w);
    defer area.destroy();
    var g = Game.fresh(area);
    defer g.deinit();
    const foot = g.crystals.constSlice()[0].at.site().foot;
    for (0..16) |k| {
        const a = @as(f32, @floatFromInt(k)) * std.math.tau / 16;
        var d: f32 = crystal_model.cluster_half;
        while (d < crystal_model.reach - 0.05) : (d += 0.1) {
            const want = v(foot.x + d * @cos(a), foot.y, foot.z + d * @sin(a));
            g.pos = area.move(want, want);
            if (distXZ(g.pos, foot) > crystal_model.reach) continue;
            try std.testing.expectEqual(Reach{ .crystal = 0 }, g.reachable(area).?);
        }
    }
}

fn lonePib(distance: f32, area: *arena.Arena) Game {
    var g = game_fixture.loneFoe(.pib, distance, area);
    g.foes[0].state = .chase;
    return g;
}

test "a pib in lunge range crouches, charges along the locked heading and lands a hit" {
    const area = try arena.testArena();
    defer area.destroy();
    const dash = tuning(.pib).dash.?;
    var g = lonePib(4, area);
    defer g.deinit();
    const i = 0;
    g.update(.{}, area);
    try std.testing.expectEqual(FoeState.crouch, g.foes[i].state);
    try std.testing.expectApproxEqAbs(dash.cooldown, g.foes[i].dash_cooldown, tick);
    advance(&g, ticksOf(dash.tell), .{}, area);
    try std.testing.expectEqual(FoeState.dash, g.foes[i].state);
    advance(&g, ticksOf(dash.duration), .{}, area);
    try std.testing.expectEqual(@as(u16, max_hp - dash.finish.charge.damage), g.traveler.hp);
    try std.testing.expect(g.foes[i].state == .recover);
    try std.testing.expectEqual(@as(f32, 0), g.foes[i].stun);
}

test "a dodged lunge sometimes trips the pib, which then lies still until it gets up" {
    const area = try arena.testArena();
    defer area.destroy();
    const dash = tuning(.pib).dash.?;
    const i = 0;
    var trips: usize = 0;
    var skids: usize = 0;
    for (0..24) |seed| {
        var g = lonePib(4, area);
        defer g.deinit();
        g.luck = std.Random.DefaultPrng.init(seed);
        g.update(.{}, area);
        advance(&g, ticksOf(dash.tell), .{}, area);
        g.pos = v(3, 0, 0);
        advance(&g, ticksOf(dash.duration) + 1, .{}, area);
        try std.testing.expectEqual(@as(u16, max_hp), g.traveler.hp);
        switch (g.foes[i].state) {
            .fallen => {
                trips += 1;
                try std.testing.expectEqual(pib_trip_stun, g.foes[i].stun);
                try std.testing.expectEqual(g.foes[i].max_hp, g.foes[i].hp);
                const lying = g.foes[i].pos;
                advance(&g, @intFromFloat(dash.finish.charge.fallen_time / tick - 2), .{}, area);
                try std.testing.expect(g.foes[i].state == .fallen and distXZ(lying, g.foes[i].pos) < 0.4);
                advance(&g, 4, .{}, area);
                try std.testing.expect(g.foes[i].state != .fallen);
            },
            .recover => {
                skids += 1;
                try std.testing.expectEqual(@as(f32, 0), g.foes[i].stun);
            },
            else => return error.LungeDidNotEnd,
        }
    }
    try std.testing.expect(trips > 0 and skids > 0);
}

test "a lunge waits out its cooldown before the next charge" {
    const area = try arena.testArena();
    defer area.destroy();
    const dash = tuning(.pib).dash.?;
    var g = lonePib(4, area);
    defer g.deinit();
    const i = 0;
    g.foes[i].dash_cooldown = 1;
    g.update(.{}, area);
    try std.testing.expectEqual(FoeState.chase, g.foes[i].state);
    g.deinit();
    g = lonePib(dash.max_range + 0.5, area);
    g.update(.{}, area);
    try std.testing.expectEqual(FoeState.chase, g.foes[i].state);
}

test "a pib winds up inside its trigger range and keeps chasing just beyond it" {
    const area = try arena.testArena();
    defer area.destroy();
    const pib_index = 0;
    var g = lonePib(1.0, area);
    defer g.deinit();
    try std.testing.expectEqual(FoeKind.pib, g.foes[pib_index].kind);
    try std.testing.expectEqual(tuning(.pib).hp, g.foes[pib_index].hp);
    g.update(.{}, area);
    try std.testing.expectEqual(FoeState.windup, g.foes[pib_index].state);
    advance(&g, ticksOf(tuning(.pib).blows[0].tell) + 2, .{}, area);
    try std.testing.expectEqual(@as(u16, max_hp - tuning(.pib).blows[0].damage), g.traveler.hp);
    g.deinit();
    g = lonePib(1.3, area);
    g.update(.{}, area);
    try std.testing.expectEqual(FoeState.chase, g.foes[pib_index].state);
}

test "each slime winds up at its new range and reaches a retreating hero" {
    const area = try arena.testArena();
    defer area.destroy();
    const margin = 0.03;
    for ([_]FoeKind{ .slime, .slime_half, .slime_quarter }) |kind| {
        const blow = tuning(kind).blows[0];
        const trigger = blow.trigger - margin;
        var g = game_fixture.loneSlime(kind, area);
        defer g.deinit();
        const foe = &g.foes[0];
        foe.pos = v(0, 0, -trigger);
        foe.state = .chase;
        g.update(.{}, area);
        try std.testing.expectEqual(FoeState.windup, foe.state);
        g.pos.z = blow.reach - margin - trigger;
        advance(&g, ticksOf(blow.tell) + 1, .{}, area);
        try std.testing.expectEqual(FoeState.recover, foe.state);
        try std.testing.expectEqual(max_hp - foe.attack().damage, g.traveler.hp);
    }
}

test "a split half cannot be struck again by the swing that split it" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game_fixture.loneSlime(.slime, area);
    defer g.deinit();
    const whole: u8 = 40;
    g.foes[0].hp = whole;
    g.foes[0].state = .stagger;
    g.foes[0].timer = 5;
    g.update(.{ .attack = true, .aim = v(0, 0, -1) }, area);
    advance(&g, 45, .{}, area);
    try std.testing.expectEqual(@as(usize, 2), game_fixture.living(&g));
    for (g.foes) |f| if (f.hp > 0) try std.testing.expectEqual(@as(u8, (whole - light_strike.damage) / 2), f.hp);
}

const golem_swing_distance: f32 = 4;

fn golemSwings(blow: GolemBlow, hero: V, input: Input, area: *arena.Arena) Game {
    var g = loneGolem(golem_swing_distance, area);
    g.foes[0].face = v(0, 0, 1);
    g.foes[0].windUp(blow.index());
    const tell = golem_blows.get(blow).tell;
    advance(&g, ticksOf(tell * golemCommit(blow)) + 1, input, area);
    g.pos = hero;
    advance(&g, ticksOf(g.foes[0].timer) + 1, input, area);
    return g;
}

test "a golem picks its slam from afar and its sweep up close" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]f32{ 4.2, 2.0 }, [_]GolemBlow{ .slam, .sweep }) |distance, blow| {
        var g = loneGolem(distance, area);
        defer g.deinit();
        g.update(.{}, area);
        try std.testing.expectEqual(FoeState.windup, g.foes[0].state);
        try std.testing.expectEqual(blow.index(), g.foes[0].blow);
    }
    var far = loneGolem(golem_blows.get(.slam).trigger + 0.2, area);
    defer far.deinit();
    far.update(.{}, area);
    try std.testing.expectEqual(FoeState.chase, far.foes[0].state);
}

test "the golem lands forward by the end of each attack" {
    const area = try arena.testArena();
    defer area.destroy();
    for (std.enums.values(GolemBlow)) |blow| {
        var g = golemSwings(blow, v(5, 0, 0), .{}, area);
        defer g.deinit();
        try std.testing.expectApproxEqAbs(-golem_swing_distance + blow.move().leap, g.foes[0].pos.z, 0.001);
    }
}

test "a golem dash closes the gap and only the quick punch deals damage" {
    const area = try arena.testArena();
    defer area.destroy();
    const dash = tuning(.golem).dash.?;
    const punch = golem_blows.get(.punch);
    var g = loneGolem(dash.max_range, area);
    defer g.deinit();
    const foe = &g.foes[0];
    g.update(.{}, area);
    try std.testing.expectEqual(FoeState.crouch, foe.state);
    try std.testing.expectEqual(dash.cooldown, foe.dash_cooldown);
    advance(&g, ticksOf(dash.tell), .{}, area);
    try std.testing.expectEqual(FoeState.dash, foe.state);
    for (0..ticksOf(dash.duration) + 1) |_| {
        if (foe.state != .dash) break;
        g.update(.{}, area);
    }
    try std.testing.expectEqual(FoeState.windup, foe.state);
    try std.testing.expectEqual(GolemBlow.punch, foe.golemBlow().?);
    try std.testing.expect(distXZ(foe.pos, g.pos) <= punch.trigger);
    try std.testing.expectEqual(max_hp, g.traveler.hp);
    advance(&g, ticksOf(punch.tell) + 1, .{}, area);
    try std.testing.expectEqual(@as(u16, max_hp - punch.damage), g.traveler.hp);
    try std.testing.expect(foe.dash_cooldown > 0);
}

test "a golem skips the dash during cooldown and skips the punch when the hero sidesteps" {
    const area = try arena.testArena();
    defer area.destroy();
    const dash = tuning(.golem).dash.?;
    var g = loneGolem(dash.min_range, area);
    defer g.deinit();
    const foe = &g.foes[0];
    foe.dash_cooldown = 2 * tick;
    g.update(.{}, area);
    try std.testing.expectEqual(FoeState.windup, foe.state);
    try std.testing.expectEqual(GolemBlow.sweep, foe.golemBlow().?);
    foe.state = .chase;
    g.update(.{}, area);
    try std.testing.expectEqual(FoeState.crouch, foe.state);
    advance(&g, ticksOf(dash.tell), .{}, area);
    try std.testing.expectEqual(FoeState.dash, foe.state);
    g.pos = v(2.5, 0, -dash.min_range + 0.8);
    advance(&g, ticksOf(dash.duration) + 1, .{}, area);
    try std.testing.expectEqual(FoeState.recover, foe.state);
    try std.testing.expect(foe.dash_recovery);
    try std.testing.expectApproxEqAbs(@as(f32, 0), foe.pos.x, 0.001);
    try std.testing.expectEqual(max_hp, g.traveler.hp);
}

test "a sweep can stop after one hit or cross back once before recovery" {
    const area = try arena.testArena();
    defer area.destroy();
    var single = false;
    var double = false;
    for (0..32) |seed| {
        var g = loneGolem(3, area);
        defer g.deinit();
        const f = &g.foes[0];
        f.windUp(GolemBlow.sweep.index());
        g.luck = std.Random.DefaultPrng.init(seed);
        while (f.state == .windup and !f.return_sweep) g.update(.{}, area);
        if (f.return_sweep) {
            const end = golem_model.of(f.*, g.time);
            const hp = g.traveler.hp;
            while (f.state == .windup) g.update(.{}, area);
            const crossed = golem_model.of(f.*, g.time);
            const swept = calc.yawOf(rl.math.vector3Subtract(end.worldFist(), end.pos)) - calc.yawOf(end.face) -
                (calc.yawOf(rl.math.vector3Subtract(crossed.worldFist(), crossed.pos)) - calc.yawOf(crossed.face));
            try std.testing.expectApproxEqAbs(2 * golem_model.sweep_edge, @abs(swept), 0.001);
            try std.testing.expect(g.traveler.hp < hp);
            double = true;
        } else single = true;
        try std.testing.expectEqual(FoeState.recover, f.state);
        if (single and double) break;
    }
    try std.testing.expect(single and double);
}

test "the sweep strikes a hero once, as the arm passes over them" {
    const area = try arena.testArena();
    defer area.destroy();
    const landed = -4 + GolemBlow.sweep.move().leap;
    var struck_at: [2]f32 = undefined;
    for ([_]f32{ 1, -1 }, &struck_at) |side, *when| {
        var g = loneGolem(4, area);
        defer g.deinit();
        const f = &g.foes[0];
        f.face = v(0, 0, 1);
        f.windUp(GolemBlow.sweep.index());
        advance(&g, ticksOf(golem_blows.get(.sweep).tell * golemCommit(.sweep)) - 1, .{}, area);
        g.pos = v(side * 2.5, 0, landed + 1.5);
        var hits: usize = 0;
        while (f.state == .windup and !f.return_sweep) {
            const hp = g.traveler.hp;
            const before = f.attackProgress();
            g.update(.{}, area);
            if (g.traveler.hp == hp) continue;
            hits += 1;
            when.* = before;
        }
        try std.testing.expectEqual(@as(usize, 1), hits);
        try std.testing.expect(when.* >= golemCommit(.sweep) and when.* < 1);
    }
    try std.testing.expect(struck_at[0] < struck_at[1]);
}

test "a moving golem sheds spaced drops that leave mud on the ground" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneGolem(8, area);
    defer g.deinit();
    advance(&g, ticksOf(1.25), .{}, area);
    try std.testing.expect(g.fx.next_particle >= 2 and g.fx.next_particle <= 3);
    try std.testing.expect(g.fx.next_stain >= 1);
    for (g.fx.stains[0..g.fx.next_stain]) |mark| {
        try std.testing.expectEqual(.mud, mark.fluid);
        try std.testing.expect(mark.pos.z < g.foes[0].pos.z);
    }
}

test "the slam crushes down its lane, a step aside escapes it, and it recharges before the next" {
    const area = try arena.testArena();
    defer area.destroy();
    const slam = golem_blows.get(.slam);
    var g = golemSwings(.slam, zero, .{}, area);
    defer g.deinit();
    try std.testing.expectEqual(@as(u16, max_hp - slam.damage), g.traveler.hp);
    try std.testing.expectEqual(FoeState.recover, g.foes[0].state);
    var aside = golemSwings(.slam, v(-1.2, 0, 0), .{}, area);
    defer aside.deinit();
    try std.testing.expectEqual(@as(u16, max_hp), aside.traveler.hp);
    var beyond = golemSwings(.slam, v(0, 0, slam.reach + GolemBlow.slam.move().leap - golem_swing_distance + 0.2), .{}, area);
    defer beyond.deinit();
    try std.testing.expectEqual(@as(u16, max_hp), beyond.traveler.hp);
    g.traveler.hp = max_hp;
    g.foes[0].dash_cooldown = tuning(.golem).dash.?.cooldown;
    advance(&g, ticksOf(slam.recover) + 1, .{}, area);
    const before = distXZ(g.pos, g.foes[0].pos);
    advance(&g, 10, .{}, area);
    try std.testing.expectEqual(FoeState.chase, g.foes[0].state);
    try std.testing.expect(distXZ(g.pos, g.foes[0].pos) < before);
}

test "the sweep catches a hero out at the golem's flank that the whack can't reach, but not one just behind" {
    const area = try arena.testArena();
    defer area.destroy();
    const landed = -golem_swing_distance + GolemBlow.sweep.move().leap;
    const flank = v(3, 0, landed + 0.2);
    var sweep = golemSwings(.sweep, flank, .{}, area);
    defer sweep.deinit();
    try std.testing.expectEqual(@as(u16, max_hp - golem_blows.get(.sweep).damage), sweep.traveler.hp);
    var whack = golemSwings(.whack, flank, .{}, area);
    defer whack.deinit();
    try std.testing.expectEqual(@as(u16, max_hp), whack.traveler.hp);
    var behind = golemSwings(.sweep, v(3, 0, -golem_swing_distance - 0.2), .{}, area);
    defer behind.deinit();
    try std.testing.expectEqual(@as(u16, max_hp), behind.traveler.hp);
    var front = golemSwings(.whack, v(0, 0, -2.6), .{}, area);
    defer front.deinit();
    try std.testing.expectEqual(@as(u16, max_hp - golem_blows.get(.whack).damage), front.traveler.hp);
}

test "a golem tracks a sidestep during the windup and a timed dodge escapes its committed slam" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = loneGolem(4, area);
    defer g.deinit();
    g.foes[0].windUp(GolemBlow.slam.index());
    g.pos.x = 1.4;
    const tell = g.foes[0].attack().tell;
    advance(&g, ticksOf(tell * golemCommit(.slam)) + 1, .{}, area);
    const face = g.foes[0].face;
    try std.testing.expect(dot(face, calc.dirXZ(g.foes[0].pos, g.pos)) > 0.999);
    g.update(.{ .roll = true, .move = v(1, 0, 0) }, area);
    advance(&g, ticksOf(g.foes[0].timer) + 1, .{}, area);
    try std.testing.expectEqual(face, g.foes[0].face);
    try std.testing.expectEqual(@as(u16, max_hp), g.traveler.hp);
}

test "a roll passes through a committed golem sweep while the arm actually intersects it" {
    var map = World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    var g = loneGolem(4, area);
    defer g.deinit();
    const foe = &g.foes[0];
    foe.face = v(0, 0, 1);
    foe.windUp(GolemBlow.sweep.index());
    foe.setWindupProgress(0.90);
    const before = foe.attackProgress();
    var next = foe.*;
    next.timer -= tick;
    next.pos = offset(next.pos, next.face, (foe_model.golemFlight(.sweep, next.attackProgress()) - foe_model.golemFlight(.sweep, before)) * GolemBlow.sweep.move().leap);
    const fist = golem_model.of(next, g.time + tick).worldFist();
    g.pos = v(fist.x - 0.1, 0, fist.z);
    const health = g.traveler.hp;
    g.update(.{ .roll = true, .move = v(1, 0, 0) }, area);
    try std.testing.expect(inArc(foe.pos, foe.face, g.pos, foe.attack().reach, foe.attack().zone.sweep));
    try std.testing.expect(golem_model.sweepContact(foe.*, before, g.time, g.pos));
    advance(&g, 6, .{ .move = v(1, 0, 0) }, area);
    try std.testing.expect(g.pos.x > fist.x and g.traveler.hp == health);
}

test "the overhead golem slam breaks a held guard" {
    const area = try arena.testArena();
    defer area.destroy();
    const slam = golem_blows.get(.slam);
    const outer_edge = slam.reach + GolemBlow.slam.move().leap - golem_swing_distance + 0.06;
    for ([_]V{ zero, v(0, 0, outer_edge) }) |pos| {
        var g = golemSwings(.slam, pos, .{ .guard = true, .aim = v(0, 0, -1) }, area);
        defer g.deinit();
        try std.testing.expectEqual(@as(u16, max_hp - slam.damage), g.traveler.hp);
        try std.testing.expectEqual(Feedback.break_guard, g.feel.feedback);
    }
}

test "a light swing reaches the golem's wide body where it would miss a pib" {
    const area = try arena.testArena();
    defer area.destroy();
    const distance = hero_action.light_reach + light_strike.advance + (tuning(.golem).girth - arena.actor_radius) / 2;
    for ([_]FoeKind{ .golem, .pib }, [_]bool{ true, false }) |kind, hits| {
        var g = loneGolem(distance, area);
        defer g.deinit();
        g.foes[0] = .spawn(kind, v(0, 0, -distance));
        sturdy(&g.foes[0]);
        g.foes[0].state = .stagger;
        g.foes[0].timer = 1;
        g.update(.{ .attack = true, .aim = v(0, 0, -1) }, area);
        advance(&g, 45, .{}, area);
        try std.testing.expectEqual(hits, g.foes[0].hp < sturdy_hp);
    }
}

test "foe spawns stand clear of trunks and props" {
    const area = try arena.testArena();
    defer area.destroy();
    for (area.spawns()) |spawn| {
        try std.testing.expectEqual(spawn.pos, area.move(spawn.pos, spawn.pos));
        for (area.trees()) |t| try std.testing.expect(distXZ(spawn.pos, v(t.x, 0, t.z)) >= 2);
    }
}

test "a sword hit bursts a bloat at impact and its last cloud can kill the hero" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero, .hp = 4 }, area);
    defer g.deinit();
    g.clearFoes();
    const at = v(0, 0, -1.25);
    g.foes[0] = .spawn(.bloat, at);
    g.foes[0].pos = at;
    g.foes[0].state = .stagger;
    g.foes[0].timer = 1;
    g.update(.{ .attack = true, .aim = v(0, 0, -1) }, area);
    for (0..60) |_| {
        if (g.gas[0].remaining != 0) break;
        g.update(.{}, area);
    }
    try std.testing.expectEqual(at, g.gas[0].pos);
    try std.testing.expectEqual(@as(u8, 0), g.foes[0].hp);
    try std.testing.expectEqual(tuning(.bloat).fragments, g.traveler.fragments);
    try std.testing.expectEqual(.playing, g.state);
    advance(&g, 240, .{ .guard = true }, area);
    try std.testing.expectEqual(.dead, g.state);
}

test "a bloat popped above the hero's level drops its gas onto the ground below" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero }, area);
    defer g.deinit();
    g.clearFoes();
    const at = v(0, combat.level_reach + 0.3, -1.25);
    g.foes[0] = .spawn(.bloat, at);
    g.foes[0].pos = at;
    g.foes[0].state = .stagger;
    g.foes[0].timer = 1;
    for (0..60) |_| {
        if (g.gas[0].remaining != 0) break;
        g.update(.{ .heavy = true, .aim = v(0, 0, -1) }, area);
    }
    try std.testing.expect(g.gas[0].remaining != 0);
    try std.testing.expectEqual(area.groundMap().top(at.x, at.z), g.gas[0].pos.y);
    var spread = g.gas[0];
    spread.remaining -= comptime ticksOf(1);
    try std.testing.expect(spread.covers(g.pos, area));
}

test "a proximity burst poisons nearby foes, chains another sac, and dissipates" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero }, area);
    defer g.deinit();
    g.clearFoes();
    g.foes[0] = .spawn(.bloat, v(0, 0, -1));
    g.foes[0].pos.y = 0;
    g.foes[0].state = .windup;
    g.foes[0].timer = tick;
    g.foes[1] = .spawn(.bloat, v(0, 0, -2.1));
    g.foes[1].pos.y = 0;
    g.foes[1].state = .stagger;
    g.foes[1].timer = 1;
    g.foes[2] = .spawn(.pib, v(1.1, 0, -1));
    g.foes[2].state = .stagger;
    g.foes[2].timer = 8;
    g.update(.{}, area);
    try std.testing.expectEqual(@as(u16, max_hp), g.traveler.hp);
    g.pos = v(0, 0, 8);
    advance(&g, ailment_model.GasCloud.interval + 1, .{}, area);
    try std.testing.expectEqual(@as(u8, 0), g.foes[1].hp);
    try std.testing.expect(g.gas[1].remaining > 0);
    try std.testing.expect(g.foes[2].hp < tuning(.pib).hp);
    advance(&g, ailment_model.GasCloud.lifetime + 1, .{}, area);
    try std.testing.expectEqual(@as(u16, max_hp), g.traveler.hp);
    for (g.gas) |cloud| try std.testing.expectEqual(@as(u16, 0), cloud.remaining);
    for (g.foes) |f| try std.testing.expectEqual(@as(u8, 0), f.hp);
}

test "a traveling bloat leaves a small falling drip behind its path" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero }, area);
    defer g.deinit();
    g.clearFoes();
    g.foes[0] = .spawn(.bloat, v(0, 0, -4));
    const drop = for (0..80) |_| {
        g.update(.{}, area);
        if (g.fx.next_particle > 0) break g.fx.particles[0];
    } else return error.MissingDrip;
    try std.testing.expectEqual(.ichor, drop.kind);
    try std.testing.expect(drop.velocity.y < 0 and drop.pos.y < g.foes[0].pos.y + bloat_model.drip_height);
    try std.testing.expect(drop.pos.z < g.foes[0].pos.z);
    advance(&g, 120, .{}, area);
    for (g.fx.stains) |stain| if (stain.life > 0 and stain.fluid == .ichor) return;
    return error.MissingDripMark;
}

test "lock tracks a living foe through strafes, switches in screen order, and releases" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero }, area);
    defer g.deinit();
    g.clearFoes();
    const positions = [_]V{ v(-3, 0, -2), v(0, 0, -2), v(3, 0, -2) };
    for (g.foes[0..positions.len], positions) |*f, pos| f.* = .spawn(.slime, pos);
    g.update(.{ .toggle_lock = true, .move = v(1, 0, 0) }, area);
    try std.testing.expectEqual(1, g.lockedFoe());
    try std.testing.expect(g.pos.x > 0 and g.face.z < -0.99);
    g.update(.{ .cycle_target = 1, .attack = true, .aim = v(0, 0, 1) }, area);
    try std.testing.expectEqual(2, g.lockedFoe());
    try std.testing.expect(g.face.x > 0 and g.face.z < 0);
    g.foes[2].hp = 0;
    g.update(.{}, area);
    try std.testing.expectEqual(1, g.lockedFoe());
    g.update(.{ .cycle_target = -1 }, area);
    try std.testing.expectEqual(0, g.lockedFoe());
    g.update(.{ .toggle_lock = true }, area);
    try std.testing.expectEqual(null, g.target);
    g.update(.{ .toggle_lock = true }, area);
    g.foes[g.lockedFoe().?].pos = v(25, 0, 0);
    g.update(.{}, area);
    try std.testing.expectEqual(null, g.target);
}

test "locking a high bloat raises the head and keeps a stable horizontal facing overhead" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1) }, area);
    defer g.deinit();
    g.clearFoes();
    g.foes[0] = .spawn(.bloat, v(2, 3.4, 0));
    g.update(.{ .toggle_lock = true }, area);
    try std.testing.expectEqual(0, g.lockedFoe());
    try std.testing.expect(g.face.x > 0 and g.face.x < 1);
    const entering = g.motion.look_up;
    try std.testing.expect(entering > 0);
    g.foes[0].pos.x = -arena.actor_radius / 2;
    g.foes[0].home.x = g.foes[0].pos.x;
    advance(&g, 12, .{}, area);
    try std.testing.expectEqual(v(1, 0, 0), g.face);
    const tracked = g.motion.look_up;
    try std.testing.expect(tracked > entering);
    g.update(.{ .toggle_lock = true }, area);
    try std.testing.expect(g.target == null and g.motion.look_up > 0 and g.motion.look_up < tracked);
    advance(&g, 24, .{}, area);
    try std.testing.expectEqual(@as(f32, 0), g.motion.look_up);
}

test "attack weight controls forward travel through impact" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }, [_]f32{ light_strike.advance, heavy_strike.advance }) |heavy, distance| {
        var g = Game.with(.{ .pos = zero, .face = v(1, 0, 0) }, area);
        defer g.deinit();
        g.update(.{ .attack = !heavy, .heavy = heavy, .aim = g.face }, area);
        while (g.current.action != .idle) g.update(.{}, area);
        try std.testing.expectApproxEqAbs(distance, g.pos.x, 0.001);
        try std.testing.expectApproxEqAbs(@as(f32, 0), g.pos.z, 0.001);
    }
}

test "each light strike flows into either follow-up without resetting the weapon or shoulder" {
    var map = World{};
    defer map.deinit();
    const area = try loadedArena(&map);
    defer area.destroy();
    const figure = @import("figure_pose.zig");
    for ([_]Weapon{ .sword, .mace, .poleaxe, .spear }) |weapon| {
        for ([_]Action{ .swing, .heavy }) |follow| {
            var g = Game.with(.{ .pos = zero, .face = v(0, 0, 1), .loadout = progression.Loadout{ .right = .{ weapon, .empty }, .left = @splat(.empty) } }, area);
            defer g.deinit();
            g.start(.swing);
            var walking = false;
            while (g.current.timer > tick) game_attack.advanceAction(&g, .{}, &walking, area);
            const end = figure.heroRig(&g, area);
            game_attack.advanceAction(&g, .{}, &walking, area);
            const ready = figure.heroRig(&g, area);
            g.start(follow);
            game_attack.advanceAction(&g, .{}, &walking, area);
            const next = figure.heroRig(&g, area);
            errdefer std.debug.print("link {s} to {s}\n", .{ @tagName(weapon), @tagName(follow) });
            for ([_]*const @import("hero.zig").Rig{ &ready, &next }) |rig| {
                try std.testing.expect(end.point(end.bladePoint(1)).distance(rig.point(rig.bladePoint(1))) < 0.10);
                try std.testing.expect(end.grip.distance(rig.grip) < 0.04);
                try std.testing.expect(@abs(end.twist.s - rig.twist.s) < 0.07);
            }
            if (weapon.twoHanded()) try std.testing.expect(next.hand.subtract(next.grip).crossProduct(next.axis).length() < 0.002);
        }
    }
}

test "chained light swings alternate forehand and backhand, and a fresh swing is a forehand" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero, .face = v(1, 0, 0) }, area);
    defer g.deinit();
    g.clearFoes();
    g.update(.{ .attack = true, .aim = g.face }, area);
    for ([_]melee.Cut{ .fore, .back, .fore }, 0..) |cut, i| {
        try std.testing.expectEqual(Action.swing, g.current.action);
        try std.testing.expectEqual(cut, g.current.cut);
        try std.testing.expectEqual(i != 0, g.current.strike_link > 0.95);
        while (g.current.timer > tick) g.update(.{}, area);
        const pose = @import("figure_pose.zig");
        const finish = pose.heroStroke(&g, g.actionProgress());
        g.update(.{ .attack = i < 2, .aim = g.face }, area);
        const resting = pose.heroStroke(&g, g.actionProgress());
        try std.testing.expect(finish.localEdge(1).distance(resting.localEdge(1)) < 0.06);
        try std.testing.expect(resting.grip().distance(melee.carry.grip()) > 0.18);
        g.update(.{}, area);
        const next = pose.heroStroke(&g, g.actionProgress());
        try std.testing.expect(resting.localEdge(1).distance(next.localEdge(1)) < 0.12);
        try std.testing.expect(@abs(resting.twist - next.twist) < 0.08);
    }
    try std.testing.expectEqual(Action.idle, g.current.action);
    advance(&g, ticksOf(hero_action.chain_window), .{}, area);
    g.update(.{ .attack = true, .aim = g.face }, area);
    try std.testing.expectEqual(Action.swing, g.current.action);
    try std.testing.expectEqual(melee.Cut.fore, g.current.cut);
}

test "a light press early in a swing or just after it still chains the backhand" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ true, false }) |early| {
        var g = Game.with(.{ .pos = zero, .face = v(1, 0, 0) }, area);
        defer g.deinit();
        g.clearFoes();
        g.update(.{ .attack = true, .aim = g.face }, area);
        if (early) g.update(.{ .attack = true, .aim = g.face }, area);
        while (g.current.action == .swing) g.update(.{}, area);
        if (early) g.update(.{}, area) else {
            advance(&g, ticksOf(hero_action.chain_window) - 2, .{}, area);
            g.update(.{ .attack = true, .aim = g.face }, area);
        }
        try std.testing.expectEqual(Action.swing, g.current.action);
        try std.testing.expectEqual(melee.Cut.back, g.current.cut);
    }
}

test "sprinting spends stamina according to ground covered and exhaustion returns to a walk" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero, .stamina = hero_action.run_cost }, area);
    defer g.deinit();
    g.clearFoes();
    const run = Input{ .move = v(1, 0, 0), .run = true };
    const half = ticksOf(0.5);
    advance(&g, half, run, area);
    try std.testing.expectApproxEqAbs(hero_action.run_cost / 2, g.traveler.stamina, 0.01);
    advance(&g, half + 4, run, area);
    try std.testing.expect(g.traveler.sprint_exhausted);
    const before = g.pos;
    const recovering = g.traveler.stamina;
    g.update(run, area);
    try std.testing.expectApproxEqAbs(hero_motion.walk_speed * tick, g.pos.x - before.x, 0.00001);
    try std.testing.expectApproxEqAbs(recovering + g.traveler.stats.staminaRegen(false) * tick, g.traveler.stamina, 0.0001);
    const spent = g.traveler.stamina;
    g.update(.{ .run = true }, area);
    try std.testing.expect(g.traveler.stamina >= spent);
    advance(&g, 170, .{ .run = true }, area);
    try std.testing.expect(!g.traveler.sprint_exhausted and g.traveler.stamina > hero_action.sprint_recovery);
}

test "locked directional switching skips distant or opposite targets and preserves free aim" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .pos = zero }, area);
    defer g.deinit();
    g.foes[0].pos = v(0, 0, -3);
    g.foes[1].pos = v(3, 0, -2.5);
    g.foes[2].pos = v(-2, 0, -3);
    const right = Input{ .flick_target = v(1, 0, 0) };
    g.update(right, area);
    try std.testing.expect(g.target == null);
    g.target = .{ .foe = 0 };
    g.update(right, area);
    try std.testing.expectEqual(1, g.lockedFoe());
    g.update(right, area);
    try std.testing.expectEqual(1, g.lockedFoe());
    g.target = .{ .foe = 0 };
    g.foes[1].pos = v(12, 0, -2.5);
    g.update(right, area);
    try std.testing.expectEqual(0, g.lockedFoe());
}

test "roll launches on input and lands at the requested walking velocity" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]V{ zero, v(1, 0, 0), v(0, 0, 0.5) }) |exit| {
        var g = Game.with(.{ .pos = zero, .face = v(1, 0, 0) }, area);
        defer g.deinit();
        g.update(.{ .roll = true, .move = v(1, 0, 0) }, area);
        try std.testing.expect(g.pos.x / tick > 11);
        var last = zero;
        while (g.current.action == .roll) {
            const before = g.pos;
            g.update(.{ .move = exit }, area);
            last = rl.math.vector3Subtract(g.pos, before);
        }
        try std.testing.expect(g.pos.x > 3);
        const landing = g.pos;
        g.update(.{ .move = exit }, area);
        try std.testing.expect(distXZ(rl.math.vector3Subtract(g.pos, landing), last) < 0.0001);
    }
}

test "a roll kicks up every scuff once behind the hero and splashes in shallows" {
    var yard = World{ .start = .{ .x = 0, .z = 0 } };
    defer yard.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    for ([_]bool{ false, true }) |wet| {
        if (wet) {
            var cells = terrain.Window.around(0, 0, 6, 6).cells();
            while (cells.next()) |cell| yard.terrain.water.put(cell, terrain.WaterKind.clear.storeShallow());
        }
        try area.load(&yard);
        var g = Game.fresh(area);
        defer g.deinit();
        const start = g.pos;
        var scuffs: usize = 0;
        var drift: f32 = 0;
        g.update(.{ .roll = true, .move = v(1, 0, 0) }, area);
        while (g.current.action == .roll) {
            var kicked: usize = 0;
            for (&g.fx.particles) |*particle| {
                if (particle.life == 0) continue;
                try std.testing.expectEqual(wet, particle.kind == .splash);
                drift += particle.velocity.x;
                kicked += 1;
            }
            if (!wet and kicked != 0) {
                if (scuffs == 0) try std.testing.expect(kicked >= 15);
                if (scuffs >= 3) try std.testing.expect(kicked <= 4);
                if (scuffs == 4) try std.testing.expect(kicked <= 2);
            }
            scuffs += @intFromBool(kicked > 0);
            g.fx = .{};
            g.update(.{}, area);
        }
        try std.testing.expect(g.pos.x > start.x + 1);
        if (wet) {
            try std.testing.expect(scuffs >= game_attack.roll_scuffs.len);
        } else {
            try std.testing.expectEqual(game_attack.roll_scuffs.len, scuffs);
            try std.testing.expect(drift < 0);
        }
    }
}

test "a roll off a ledge raises no dust until the hero lands" {
    var yard = World{ .start = .{ .x = 0, .z = 0 } };
    defer yard.deinit();
    var low = terrain.Window.around(6, 0, 5, 4).cells();
    while (low.next()) |cell| yard.terrain.levels.put(cell, -4);
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.load(&yard);
    var g = Game.fresh(area);
    defer g.deinit();
    g.update(.{ .roll = true, .move = v(1, 0, 0) }, area);
    var fell = false;
    while (g.current.action == .roll) {
        const airborne = g.fall != 0;
        fell = fell or airborne;
        g.fx = .{};
        g.update(.{}, area);
        if (airborne) for (&g.fx.particles) |*particle| try std.testing.expectEqual(0, particle.life);
    }
    try std.testing.expect(fell);
}

test "insufficient stamina pulses once per action press or exhausted sprint attempt" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]Input{ .{ .attack = true }, .{ .heavy = true }, .{ .roll = true } }) |press| {
        var g = Game.with(.{ .stamina = 0, .rest = 1 }, area);
        defer g.deinit();
        g.update(press, area);
        try std.testing.expectEqual(Action.idle, g.current.action);
        try std.testing.expectApproxEqAbs(g.traveler.stats.staminaRegen(false) * tick, g.traveler.stamina, 0.0001);
        try std.testing.expectEqual(stamina_flash_time, g.feel.stamina_flash);
        try std.testing.expect(g.feel.motor_low > 0 and g.feel.motor_low < 0.25);
        g.update(.{}, area);
        try std.testing.expect(g.feel.stamina_flash < stamina_flash_time);
    }
    var g = Game.with(.{ .stamina = 0, .rest = 1 }, area);
    defer g.deinit();
    const run = Input{ .move = v(1, 0, 0), .run = true };
    g.update(run, area);
    try std.testing.expectEqual(stamina_flash_time, g.feel.stamina_flash);
    try std.testing.expectApproxEqAbs(g.traveler.stats.staminaRegen(false) * tick, g.traveler.stamina, 0.0001);
    for (0..32) |_| g.update(run, area);
    try std.testing.expectEqual(@as(f32, 0), g.feel.stamina_flash);
    g.update(.{}, area);
    g.update(run, area);
    try std.testing.expectEqual(stamina_flash_time, g.feel.stamina_flash);
}

test "a buffered dodge starts when stamina recovers enough to pay for it" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game.with(.{ .stamina = hero_action.roll_cost - 0.1, .rest = 1 }, area);
    defer g.deinit();
    g.clearFoes();
    g.update(.{ .roll = true }, area);
    try std.testing.expectEqual(Action.idle, g.current.action);
    try std.testing.expectEqual(Action.roll, g.queue.action);
    const recovered = g.traveler.stamina;
    g.update(.{}, area);
    try std.testing.expectEqual(Action.roll, g.current.action);
    try std.testing.expectApproxEqAbs(recovered - hero_action.roll_cost, g.traveler.stamina, 0.0001);
}

test "body separation leaves a mounted hero on the ladder" {
    const area = try arena.testArena();
    defer area.destroy();
    try onTerrainMap(area);
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    g.pos = v(0.25, 0, 1.55);
    g.update(.{ .interact = true }, area);
    advance(&g, 12, .{ .move = v(0, 0, -1) }, area);
    try std.testing.expect(g.climb != null and g.pos.y > 0);
    const on_rung = g.pos;
    const at = v(on_rung.x + 0.45, 0, on_rung.z);
    g.foes[0] = .spawn(.pib, at);
    g.foes[0].state = .recover;
    g.foes[0].timer = 1;
    g.update(.{}, area);
    try std.testing.expectEqual(on_rung, g.pos);
    try std.testing.expect(g.climb != null and g.foes[0].pos.x > at.x);
}

test "the hero is walled by the cliff, climbs its ladder, drops off its lip and is stopped by water" {
    const area = try arena.testArena();
    defer area.destroy();
    try onTerrainMap(area);
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    g.pos = v(3, 0, 0);
    advance(&g, 120, .{ .move = v(0, 0, 1) }, area);
    try std.testing.expectApproxEqAbs(2 - arena.actor_radius, g.pos.z, 0.001);
    try std.testing.expectEqual(@as(f32, 0), g.pos.y);
    g.pos = v(0.25, 0, 1.55);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.climb != null);
    var topped: ?usize = null;
    for (0..240) |i| {
        g.update(.{ .move = v(0, 0, -1) }, area);
        if (g.climb == null and g.pos.y >= terrain.step - 0.001) {
            topped = i + 1;
            break;
        }
    }
    const ticks: f32 = @floatFromInt(topped.?);
    try std.testing.expectApproxEqAbs(terrain.step / terrain.climb_speed / tick, ticks, 2);
    try std.testing.expectApproxEqAbs(terrain.step, g.pos.y, 0.001);
    try std.testing.expect(g.pos.z > 2 + arena.actor_radius);
    g.pos = v(3, terrain.step, 4);
    var airborne = false;
    for (0..180) |_| {
        g.update(.{ .move = v(0, 0, -1) }, area);
        if (g.pos.y > 0.001 and g.pos.y < terrain.step - 0.001) airborne = true;
    }
    try std.testing.expect(airborne and g.pos.y == 0 and g.pos.z < 2);
    advance(&g, 240, .{ .move = v(0, 0, -1) }, area);
    try std.testing.expectApproxEqAbs(-4 + arena.actor_radius, g.pos.z, 0.001);
}

test "ladder traversal needs a mount press and follows reversible up and down input" {
    const area = try arena.testArena();
    defer area.destroy();
    try onTerrainMap(area);
    const ladder = area.groundMap().ladders.constSlice()[0];
    const heading = v(ladder.dx, 0, ladder.dz);
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    g.pos = ladder.endpoint(.foot);
    g.face = heading;
    g.update(.{ .move = heading.scale(-0.04) }, area);
    try std.testing.expect(g.climb == null);
    g.face = heading.scale(-1);
    g.update(.{ .move = heading.scale(0.04) }, area);
    try std.testing.expect(g.climb == null);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.climb != null and g.climb.?.up);
    const mounted = g.pos;
    advance(&g, 10, .{}, area);
    try std.testing.expectEqual(mounted, g.pos);
    advance(&g, 10, .{ .move = v(0, 0, -1) }, area);
    const rung = g.pos;
    try std.testing.expect(rung.y > mounted.y);
    const cape = @import("figure_pose.zig").heroRig(&g, area).folds[1][1];
    advance(&g, 10, .{}, area);
    try std.testing.expectEqual(rung, g.pos);
    try std.testing.expect(rl.math.vector3Distance(cape, @import("figure_pose.zig").heroRig(&g, area).folds[1][1]) > 0.0005);
    g.update(.{ .move = v(0, 0, 1) }, area);
    try std.testing.expect(g.pos.y < rung.y);
    advance(&g, ticksOf(terrain.step / terrain.climb_speed) + 1, .{ .move = v(0, 0, 1) }, area);
    try std.testing.expect(g.climb == null);
    g.pos = ladder.endpoint(.top);
    g.update(.{ .interact = true }, area);
    try std.testing.expect(g.climb != null and !g.climb.?.up);
    g.update(.{ .move = v(0, 0, 1) }, area);
    try std.testing.expect(g.pos.y < ladder.high);
}

test "humanoid ladder poses alternate with height and blend out at either end" {
    const area = try arena.testArena();
    defer area.destroy();
    try onTerrainMap(area);
    var climb = arena.Climb{ .ladder = 0, .t = 0, .up = true };
    try std.testing.expectEqual(@as(f32, 0), arena.Climb.pose(climb, area).weight);
    const l = area.groundMap().ladders.constSlice()[0];
    climb.t = 0.30 / (l.high - l.low);
    const first = arena.Climb.pose(climb, area);
    try std.testing.expectEqual(@as(f32, 1), first.weight);
    const spacing = arena.terrain.Ladder.rung_spacing;
    climb.up = false;
    try std.testing.expectEqual(first, arena.Climb.pose(climb, area));
    for ([_]f32{ 1, -1 }, 0..) |side, i| {
        const start = spacing * @as(f32, @floatFromInt(i + 1));
        const rung = arena.floor_y + l.low + arena.terrain.Ladder.first_rung + arena.terrain.Ladder.rung_thickness / 2 + start;
        for (0..11) |sample| {
            climb.t = (start - spacing / 4 + spacing * @as(f32, @floatFromInt(sample)) / 10) / (l.high - l.low);
            const pose = arena.Climb.pose(climb, area);
            try std.testing.expectApproxEqAbs(rung, l.low + pose.travel + pose.rungOffset(side), 0.0001);
        }
    }
    climb.t = 1;
    try std.testing.expectEqual(@as(f32, 0), arena.Climb.pose(climb, area).weight);
}

test "a bloat holds altitude over the flooded pit and flies straight up a cliff" {
    const area = try arena.testArena();
    defer area.destroy();
    try onTerrainMap(area);
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    g.pos = v(3, terrain.step, 6);
    const f = &g.foes[0];
    f.* = .spawn(.bloat, v(3, 0, -12));
    f.state = .chase;
    var over_water = false;
    var on_plateau = false;
    for (0..1600) |_| {
        g.update(.{}, area);
        if (area.groundMap().wet(f.pos.x, f.pos.z)) {
            over_water = true;
            try std.testing.expect(f.pos.y >= bloat_model.cruise_height);
        }
        if (f.pos.z > 2.5) {
            on_plateau = true;
            try std.testing.expect(f.pos.y >= terrain.step);
            break;
        }
        try std.testing.expectApproxEqAbs(@as(f32, 3), f.pos.x, 0.001);
    }
    try std.testing.expect(over_water and on_plateau);
}

test "a pib climbs the ladder to the hero, a slime takes the ramp, and both walk around the pit" {
    const area = try arena.testArena();
    defer area.destroy();
    try onTerrainMap(area);
    for ([_]FoeKind{ .pib, .slime }) |kind| {
        var g = Game.fresh(area);
        defer g.deinit();
        g.clearFoes();
        g.pos = v(0, terrain.step, 6);
        g.foes[0] = .spawn(kind, v(0.25, 0, -1));
        g.foes[0].state = .chase;
        var climbed = false;
        var rose_at: ?f32 = null;
        for (0..ticksOf(20)) |_| {
            g.update(.{}, area);
            const f = g.foes[0];
            climbed = climbed or f.climb != null;
            if (rose_at == null and f.pos.y > terrain.step / 2) rose_at = f.pos.x;
            if (f.pos.y >= terrain.step - 0.001 and distXZ(f.pos, g.pos) < 3) break;
        }
        try std.testing.expectApproxEqAbs(terrain.step, g.foes[0].pos.y, 0.001);
        try std.testing.expectEqual(kind == .pib, climbed);
        try std.testing.expectApproxEqAbs(@as(f32, if (kind == .pib) 0.25 else 6), rose_at.?, 1);
    }
    var g = Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    g.pos = v(0, 0, -12);
    g.foes[0] = .spawn(.pib, v(0, 0, -2));
    g.foes[0].state = .chase;
    var closest: f32 = std.math.inf(f32);
    for (0..ticksOf(20)) |_| {
        g.update(.{}, area);
        try std.testing.expect(!area.groundMap().wet(g.foes[0].pos.x, g.foes[0].pos.z));
        closest = @min(closest, distXZ(g.foes[0].pos, g.pos));
    }
    try std.testing.expect(closest < 2);
}

test "high ground hides itself and the low ground past it, from the fog and from a foe's eye" {
    const area = try arena.testArena();
    defer area.destroy();
    try onTerrainMap(area);
    const vision = @import("vision.zig");
    var fog = vision.Vision{};
    defer fog.deinit();
    fog.setPhase(vision.noon, null);
    const low = v(3, 0, 0);
    fog.reveal(low, area);
    try std.testing.expect(!fog.canSee(low, v(3, terrain.step, 4), area));
    try std.testing.expect(fog.canSee(low, v(3, 0, 1.75), area));
    const past_block = v(-10.5, 0, -5);
    fog.reveal(past_block, area);
    try std.testing.expect(!fog.canSee(past_block, v(-10.5, 0, 1.25), area));
    try std.testing.expect(fog.canSee(past_block, v(-10.5, 0, -3), area));
    const high = v(3, terrain.step, 5);
    fog.reveal(high, area);
    try std.testing.expect(fog.canSee(high, low, area));
    try std.testing.expect(area.sight().sightCoverage(high, low) > 0);
    try std.testing.expectEqual(@as(f32, 0), area.sight().sightCoverage(low, high));
}
