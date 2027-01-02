const std = @import("std");
const V = @import("raylib").Vector3;
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const cave_travel = @import("cave_travel.zig");
const consumables = @import("consumables.zig");
const driver = @import("driver.zig");
const firebomb = @import("firebomb.zig");
const fixture = @import("game_fixture.zig");
const foe_ai = @import("foe_ai.zig");
const game_foes = @import("game_foes.zig");
const game_harm = @import("game_harm.zig");
const map_bundle = @import("map_bundle.zig");
const terrain = @import("terrain.zig");
const vision = @import("vision.zig");
const world_file = @import("world.zig");
const world_store = @import("world_store.zig");
const GasCloud = @import("ailments.zig").GasCloud;
const Foe = @import("foe.zig").Foe;
const FoeKind = @import("foe.zig").FoeKind;
const Consumable = consumables.Consumable;
const Game = @import("game.zig").Game;
const advance = fixture.advance;
const ticksOf = @import("sim_time.zig").ticksOf;
const testing = std.testing;
const v = V.init;
const zero = calc.zero;

fn noticed(kind: FoeKind, distance: f32, phase: f32, lamp: f32, area: *arena.Arena) bool {
    var g = fixture.loneFoe(kind, distance, area);
    defer g.deinit();
    g.vision.setLampLighting(phase, phase, null, lamp);
    g.notice_reach = g.vision.noticeReach(g.pos, area);
    g.advanceFoe(&g.foes[0], area);
    return g.foes[0].state != .idle;
}

test "darkness shortens every foe's notice to the hero's own light except a boss's" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    for (std.enums.values(FoeKind)) |kind| {
        const tune = @import("foe.zig").tuning(kind);
        const distance = vision.lantern_radius + 0.8;
        if (tune.aggro <= distance + 0.1) continue;
        switch (kind) {
            .mimic, .mother_lantern, .corruptor => continue,
            else => {},
        }
        errdefer std.debug.print("{s}\n", .{@tagName(kind)});
        try testing.expect(noticed(kind, distance, vision.noon, vision.lantern_radius, area));
        try testing.expectEqual(tune.boss, noticed(kind, distance, vision.midnight, vision.lantern_radius, area));
        try testing.expect(noticed(kind, distance, vision.midnight, vision.moth_radius, area));
        try testing.expect(noticed(kind, distance, vision.midnight, vision.lantern_radius + consumables.glowcap_light, area));
    }
    try testing.expect(noticed(.bandit_crossbowman, vision.lantern_radius - 0.3, vision.midnight, vision.lantern_radius, area));
}

test "standing in firelight restores a foe's full notice and a wall before the fire does not" {
    const lit = try fixture.arenaWith(&.{.{ .kind = .brazier, .x = 1.1, .z = 0 }});
    defer lit.destroy();
    const snuffed = try fixture.arenaWith(&.{.{ .kind = .brazier, .x = 1.1, .z = 0, .unlit = true }});
    defer snuffed.destroy();
    var eyes = vision.Vision{};
    defer eyes.deinit();
    eyes.setPhase(vision.midnight, null);
    try testing.expectEqual(vision.lantern_radius, eyes.noticeReach(zero, snuffed));
    const near = eyes.noticeReach(zero, lit);
    const edge = eyes.noticeReach(v(1.1 - 0.8 * vision.fire_reach, 0, 0), lit);
    try testing.expect(near > 8 and edge < near and edge > vision.lantern_radius);
    try testing.expectEqual(vision.lantern_radius, eyes.noticeReach(v(1.1 - vision.fire_reach - 0.1, 0, 0), lit));
    eyes.setPhase(vision.noon, null);
    try testing.expectEqual(vision.day_radius, eyes.noticeReach(zero, snuffed));
}

fn smokeAt(g: *Game, at: V) void {
    g.putGas(0, .{ .pos = at, .kind = .smoke, .remaining = GasCloud.Kind.smoke.duration() / 2 });
}

test "smoke breaks a chase, the foe searches where it last saw the hero and then goes home" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    const dart = @import("foe.zig").knife_blows.get(.dart);
    var g = fixture.loneFoe(.bandit_cutthroat, dart.trigger + 1, area);
    defer g.deinit();
    const f = &g.foes[0];
    f.initMotion(area);
    f.state = .chase;
    g.advanceFoe(f, area);
    try testing.expectEqual(.chase, f.state);
    smokeAt(&g, g.pos);
    g.advanceFoe(f, area);
    try testing.expectEqual(.returning, f.state);
    try testing.expectEqual(zero, f.lead.?.at);
    g.pos = v(0, 0, 11);
    g.notice_reach = vision.lantern_radius;
    g.gas[0] = .{};
    var arrived: ?usize = null;
    for (0..ticksOf(20)) |i| {
        g.advanceFoe(f, area);
        const lead = if (f.lead) |*lead| lead else {
            try testing.expect(arrived != null);
            try testing.expectApproxEqAbs(foe_ai.Lead.search_time, @as(f32, @floatFromInt(i - arrived.?)) * @import("sim_time.zig").tick, 0.05);
            break;
        };
        if (arrived == null and lead.reachedBy(f)) arrived = i;
    }
    try testing.expect(arrived != null and f.lead == null);
    for (0..ticksOf(20)) |_| g.advanceFoe(f, area);
    try testing.expectEqual(.idle, f.state);
    try testing.expect(calc.distXZ(f.pos, f.home) < foe_ai.Wander.radius + 0.1);
}

test "a Bloat searches at cruise height above the trail lost in smoke" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    var g = fixture.loneFoe(.bloat, 5, area);
    defer g.deinit();
    const f = &g.foes[0];
    f.state = .chase;
    smokeAt(&g, g.pos);
    g.advanceFoe(f, area);
    try testing.expect(f.lead != null);
    g.pos = v(0, 0, 11);
    g.notice_reach = vision.lantern_radius;
    g.gas[0] = .{};
    for (0..ticksOf(5)) |_| {
        if (f.lead.?.reachedBy(f)) break;
        g.advanceFoe(f, area);
    } else return error.NeverReachedTrail;
    for (0..ticksOf(foe_ai.Lead.search_time) - 1) |_| {
        g.advanceFoe(f, area);
        try testing.expect(f.lead != null);
        try testing.expectApproxEqAbs(@import("bloat.zig").cruise_height, f.pos.y, 0.001);
    }
    for (0..2) |_| g.advanceFoe(f, area);
    try testing.expect(f.lead == null and f.state == .returning);
}

test "smoke leaves a boss's chase alone and shows the hero to a foe that reaches him" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    for ([_]struct { kind: FoeKind, distance: f32, sees: bool }{
        .{ .kind = .bandit_lord, .distance = 4, .sees = true },
        .{ .kind = .bandit_cutthroat, .distance = 4, .sees = false },
        .{ .kind = .bandit_cutthroat, .distance = 1.3, .sees = true },
    }) |case| {
        var g = fixture.loneFoe(case.kind, case.distance, area);
        defer g.deinit();
        g.foes[0].state = .chase;
        smokeAt(&g, zero);
        g.advanceFoe(&g.foes[0], area);
        try testing.expectEqual(!case.sees, g.foes[0].state == .returning);
    }
}

test "a smokebomb drops at the hero's feet, hides him for six seconds and hurts nobody" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    var g = stocked(area, .smokebomb);
    defer g.deinit();
    g.update(.{ .use_item = true }, area);
    for (0..ticksOf(2)) |_| {
        if (g.gas[0].remaining > 0) break;
        g.update(.{}, area);
    }
    try testing.expectEqual(GasCloud.Kind.smoke, g.gas[0].kind);
    try testing.expect(calc.distXZ(g.gas[0].pos, g.pos) < 1);
    try testing.expectEqual(0, g.traveler.beltCount(.smokebomb));
    const life = g.traveler.hp;
    const calm = g.traveler.ailments;
    var hidden: usize = 0;
    for (0..ticksOf(8)) |_| {
        g.update(.{}, area);
        hidden += @intFromBool(g.gas[0].remaining > 0 and g.gas[0].hides(v(0, 0, -6), g.pos));
    }
    try testing.expectApproxEqAbs(@as(f32, @floatFromInt(ticksOf(6))), @as(f32, @floatFromInt(hidden)), @as(f32, @floatFromInt(ticksOf(0.7))));
    try testing.expectEqual(life, g.traveler.hp);
    try testing.expectEqual(calm, g.traveler.ailments);
}

fn stocked(area: *arena.Arena, item: Consumable) Game {
    var g = Game.with(.{ .pos = zero }, area);
    g.clearFoes();
    g.face = v(0, 0, -1);
    g.traveler.tips.skipPausing();
    _ = g.traveler.pouch.add(item, 2);
    g.traveler.pouch.remove(item, 1);
    g.traveler.belt.put(0, .of(item));
    g.traveler.belt.index = 0;
    return g;
}

fn servePlate(g: *Game, at: V) *firebomb {
    g.firebombs.appendAssumeCapacity(.{
        .kind = .rancid_meat,
        .bait = firebomb.Bait.available(g.firebombs.constSlice()),
        .center = at.add(v(0, firebomb.radius + arena.floor_y, 0)),
        .heading = v(0, 0, 1),
        .speed = 0,
        .lift = 0,
        .remaining = 0,
        .settled = 0,
    });
    return &g.firebombs.slice()[g.firebombs.len - 1];
}

test "rancid meat draws beasts off the hero until it is eaten and nothing else looks up" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    for (std.enums.values(FoeKind)) |kind| {
        var g = fixture.loneFoe(kind, 20, area);
        defer g.deinit();
        const f = &g.foes[0];
        f.pos = v(0, 0, -6);
        f.home = f.pos;
        f.initMotion(area);
        g.pos = v(0, 0, 14);
        _ = servePlate(&g, zero);
        firebomb.advance(&g, area, true);
        errdefer std.debug.print("{s}\n", .{@tagName(kind)});
        try testing.expectEqual(kind.eatsMeat(), if (f.lead) |lead| lead.bait != null else false);
    }
    var g = fixture.loneFoe(.larva, 6, area);
    defer g.deinit();
    const f = &g.foes[0];
    g.pos = v(0, 0, 9);
    const b = servePlate(&g, zero);
    var eating: usize = 0;
    var ticks: usize = 0;
    while (b.burst == null and ticks < ticksOf(firebomb.Bait.lasts)) : (ticks += 1) {
        firebomb.advance(&g, area, true);
        eating += @intFromBool(f.eating(b.bait));
        g.advanceFoe(f, area);
    }
    try testing.expectApproxEqAbs(@as(f32, firebomb.Bait.meal), @as(f32, @floatFromInt(eating)) * @import("sim_time.zig").tick, 0.1);
    try testing.expect(f.lead == null and f.state == .returning);
    for (0..ticksOf(1)) |_| firebomb.advance(&g, area, true);
    try testing.expectEqual(0, g.firebombs.len);
}

test "a beast at the meat ignores the hero beside it until he strikes, and that plate never draws it again" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    var g = fixture.loneFoe(.larva, 2, area);
    defer g.deinit();
    const f = &g.foes[0];
    g.pos = v(0, 0, 1.6);
    _ = servePlate(&g, zero);
    for (0..ticksOf(3)) |_| {
        firebomb.advance(&g, area, true);
        g.advanceFoe(f, area);
        try testing.expect(f.lead != null and f.state == .returning);
    }
    _ = game_foes.hurtFoe(&g, 0, 1, null, g.pos, .{ .direct = true, .from_hero = true }, area);
    try testing.expect(f.lead == null);
    for (0..ticksOf(1)) |_| {
        firebomb.advance(&g, area, true);
        g.advanceFoe(f, area);
        try testing.expect(f.lead == null);
    }
}

test "overlapping plates feed a beast once per tick and cannot reclaim it after a hit" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    var g = fixture.loneFoe(.larva, 2, area);
    defer g.deinit();
    const f = &g.foes[0];
    const a = servePlate(&g, f.pos);
    const b = servePlate(&g, f.pos);
    try testing.expect(a.bait != b.bait);
    firebomb.advance(&g, area, true);
    try testing.expectEqual(@import("sim_time.zig").tick, a.eaten + b.eaten);
    _ = game_foes.hurtFoe(&g, 0, 1, null, g.pos, .{ .direct = true, .from_hero = true }, area);
    firebomb.advance(&g, area, true);
    try testing.expect(f.lead == null);
    a.settled = firebomb.Bait.lasts;
    for (0..ticksOf(1)) |_| firebomb.advance(&g, area, true);
    try testing.expectEqual(1, g.firebombs.len);
    const fresh = servePlate(&g, f.pos);
    firebomb.advance(&g, area, true);
    try testing.expect(f.eating(fresh.bait));
}

test "spoiled meat releases a distant resting foe's scent slot" {
    var map = world_file.World{ .floor_w = 96, .floor_d = 96 };
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = fixture.loneFoe(.pib, 2, area);
    defer g.deinit();
    const f = &g.foes[0];
    f.ai = .idle_neutral;
    g.pos = v(-40, 0, 0);
    const plate = servePlate(&g, f.pos);
    firebomb.advance(&g, area, true);
    const slot = plate.bait;
    try testing.expect(f.smelled.isSet(slot));
    f.headHome();
    advance(&g, ticksOf(2), .{}, area);
    try testing.expect(g.foe_watch.resting(f, g.pos));
    plate.settled = firebomb.Bait.lasts;
    firebomb.advance(&g, area, true);
    try testing.expect(!f.smelled.isSet(slot) and !g.foe_watch.resting(f, g.pos));
}

test "a beast jolted off the meat goes back to it and a lost chaser still searches" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    for ([_]foe_ai.Lead{ .{ .at = v(0, 0, -6), .bait = 1 }, .{ .at = v(0, 0, -6) } }) |lead| {
        var g = fixture.loneFoe(.larva, 2, area);
        defer g.deinit();
        const f = &g.foes[0];
        g.pos = v(0, 0, 14);
        f.follow(lead);
        for ([_]bool{ false, true }) |hidden| {
            if (hidden) smokeAt(&g, g.pos);
            f.state = .stagger;
            f.timer = 0;
            g.advanceFoe(f, area);
            try testing.expectEqual(.chase, f.state);
            g.advanceFoe(f, area);
            try testing.expectEqual(.returning, f.state);
            try testing.expectEqual(lead.at, f.lead.?.at);
            try testing.expectEqual(lead.bait, f.lead.?.bait);
        }
    }
}

test "spoiled meat releases a staggered beast without shortening its stagger" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    var g = fixture.loneFoe(.quayside_scavenger, 2, area);
    defer g.deinit();
    const f = &g.foes[0];
    const plate = servePlate(&g, f.pos);
    firebomb.advance(&g, area, true);
    _ = game_foes.hurtFoeFrom(&g, 0, f.max_hp / 2, null, g.pos, true, area);
    try testing.expect(f.state == .stagger and f.lead.?.bait == plate.bait);
    const remaining = f.timer;
    plate.settled = firebomb.Bait.lasts;
    firebomb.advance(&g, area, true);
    try testing.expect(f.lead == null and !f.smelled.isSet(plate.bait));
    try testing.expectEqual(.stagger, f.state);
    try testing.expectEqual(remaining, f.timer);
}

test "untouched meat spoils after thirty seconds" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    var g = Game.with(.{ .pos = zero }, area);
    defer g.deinit();
    g.clearFoes();
    const b = servePlate(&g, v(2, 0, 0));
    for (0..ticksOf(firebomb.Bait.lasts) - 2) |_| firebomb.advance(&g, area, true);
    try testing.expect(b.burst == null);
    for (0..4) |_| firebomb.advance(&g, area, true);
    try testing.expect(b.burst != null);
}

fn swingDamage(g: *Game, area: *arena.Arena) u16 {
    const f = &g.foes[0];
    f.* = .spawn(.golem, v(0, 0, -1.3));
    f.ai = .idle_neutral;
    const before = f.hp;
    g.current = .{};
    g.traveler.stamina = g.traveler.stats.maxStamina();
    g.face = v(0, 0, -1);
    g.update(.{ .attack = true }, area);
    advance(g, ticksOf(1), .{}, area);
    return before - f.hp;
}

test "Firefly Wax needs a melee weapon, adds its lightning to each hit and washes off in a roll through water" {
    const dry = try fixture.arenaWith(&.{});
    defer dry.destroy();
    var g = stocked(dry, .firefly_wax);
    defer g.deinit();
    const armed = g.traveler.loadout;
    g.traveler.loadout = .{};
    try testing.expectEqual(@as(u16, if (g.traveler.holdsMelee()) 1 else 0), g.traveler.usableItems(.firefly_wax));
    g.traveler.loadout = armed;
    try testing.expect(g.traveler.holdsMelee());
    g.foes[0].hp = 0;
    const plain = swingDamage(&g, dry);
    try testing.expect(plain > 0);
    try testing.expect(g.traveler.useItems(.firefly_wax, 1));
    const waxed = swingDamage(&g, dry);
    try testing.expect(waxed > plain and waxed <= plain + consumables.wax_damage);

    var map = world_file.World{};
    defer map.deinit();
    map.fill(.water, terrain.WaterKind.clear.storeShallow());
    const wet = try fixture.loadedArena(&map);
    defer wet.destroy();
    g.clearFoes();
    g.standAt(zero, v(0, 0, -1), false);
    g.traveler.buffs.start(.wax);
    advance(&g, ticksOf(0.5), .{ .move = v(1, 0, 0) }, wet);
    try testing.expect(g.traveler.buffs.wax > 0);
    g.current = .{};
    g.update(.{ .roll = true, .move = v(1, 0, 0) }, wet);
    advance(&g, 2, .{}, wet);
    try testing.expectEqual(0, g.traveler.buffs.wax);
}

test "the belt consumes a fragment only when its full value fits and clears the last one" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    for ([_]Consumable{ .cracked_fragment, .chipped_fragment, .balanced_fragment, .prismatic_fragment }, [_]u16{ 20, 50, 100, 250 }) |item, worth| {
        var g = stocked(area, item);
        defer g.deinit();
        g.traveler.fragments = std.math.maxInt(u16) - worth + 1;
        g.update(.{ .use_item = true }, area);
        try testing.expect(g.drinking == null);
        try testing.expectEqual(1, g.traveler.pouch.count(item));
        g.traveler.fragments -= 1;
        g.update(.{ .use_item = true }, area);
        try testing.expectEqual(consumables.BeltItem.of(item), g.drinking.?);
        advance(&g, ticksOf(2), .{}, area);
        try testing.expectEqual(std.math.maxInt(u16), g.traveler.fragments);
        try testing.expectEqual(0, g.traveler.pouch.count(item));
        try testing.expect(g.traveler.belt.slotOf(.of(item)) == null);
    }
}

test "each buff runs its stated length from the belt and cannot be renewed early" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    for ([_]Consumable{ .glowcap_morsel, .firefly_wax, .duskroot }) |item| {
        var g = stocked(area, item);
        defer g.deinit();
        const buff = consumables.Buff.of(item).?;
        g.update(.{ .use_item = true }, area);
        for (0..ticksOf(2)) |_| {
            if (g.traveler.buffs.left(buff) > 0) break;
            g.update(.{}, area);
        }
        errdefer std.debug.print("{s}\n", .{@tagName(item)});
        try testing.expectEqual(0, g.traveler.beltCount(.of(item)));
        _ = g.traveler.pouch.add(item, 1);
        try testing.expectEqual(0, g.traveler.usableItems(item));
        var ticks: usize = 0;
        while (g.traveler.buffs.left(buff) > 0) : (ticks += 1) game_harm.advanceAilments(&g);
        try testing.expectApproxEqAbs(@as(f32, @floatFromInt(consumables.Buffs.full(buff))), @as(f32, @floatFromInt(ticks)), 1);
        try testing.expectEqual(1, g.traveler.usableItems(item));
    }
}

const EchoEnd = enum { finish, hit, cancel };

test "Crystal Echo takes three seconds, a hit breaks and spends it, and a roll cancels it unspent" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    for (std.enums.values(EchoEnd)) |end| {
        var g = stocked(area, .crystal_echo);
        defer g.deinit();
        g.update(.{ .use_item = true }, area);
        try testing.expect(g.drinking == null);
        g.traveler.rested = true;
        g.update(.{ .use_item = true }, area);
        try testing.expectEqual(consumables.BeltItem.crystal_echo, g.drinking.?);
        advance(&g, ticksOf(2.9), .{}, area);
        try testing.expect(!g.echoing and g.traveler.beltCount(.crystal_echo) == 1);
        switch (end) {
            .finish => advance(&g, ticksOf(0.2), .{}, area),
            .hit => game_harm.hurt(&g, 5, .{ .breath = .physical }, area),
            .cancel => g.update(.{ .roll = true, .move = v(1, 0, 0) }, area),
        }
        errdefer std.debug.print("{s}\n", .{@tagName(end)});
        try testing.expectEqual(end == .finish, g.echoing);
        try testing.expectEqual(@as(u16, if (end == .hit) 0 else 1), g.traveler.beltCount(.crystal_echo));
        if (end == .finish) game_harm.hurt(&g, 5, .{ .breath = .physical }, area);
        advance(&g, ticksOf(1), .{}, area);
        try testing.expectEqual(end == .finish, g.echoing);
        try testing.expectEqual(@as(u16, if (end == .hit) 0 else 1), g.traveler.beltCount(.crystal_echo));
    }
}

test "a lethal hit on Crystal Echo release leaves a bud and waits for death recovery" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    var g = stocked(area, .crystal_echo);
    defer g.deinit();
    g.traveler.rested = true;
    g.traveler.fragments = 17;
    g.update(.{ .use_item = true }, area);
    for (0..ticksOf(4)) |_| {
        if (g.echoing) break;
        g.update(.{}, area);
    }
    try testing.expect(g.echoing);
    game_harm.hurt(&g, g.traveler.hp, .{ .breath = .physical }, area);
    var travel = cave_travel.Travel{};
    defer travel.deinit();
    travel.begin(&g);
    try testing.expect(g.state == .dead and !g.echoing and !travel.busy());
    try testing.expectEqual(17, g.traveler.bud.?.fragments);
}

test "Crystal Echo off a minecart returns the hero's gear and the ride starts over on the next visit" {
    var root = try map_bundle.loadBundled(map_bundle.cave_fixture);
    defer root.deinit();
    const area = try arena.Arena.playable(&root, null);
    defer area.destroy();
    var g = driver.freshGame(0, area);
    defer g.deinit();
    g.respawn = .{ .pos = g.pos, .face = g.face };
    var travel = cave_travel.Travel{};
    defer travel.deinit();
    travel.rememberCrystal();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world_store.Store{ .root = tmp.dir };
    _ = g.traveler.pouch.add(.crystal_echo, 2);
    const own = g.configuredLoadout();
    var line = try map_bundle.loadBundled(map_bundle.minecart_fixture);
    defer line.deinit();
    const start = v(line.start.x, 0, line.start.z);
    for (0..2) |_| {
        try travel.warp(&g, map_bundle.minecart_fixture, start, 0, &root, map_bundle.cave_fixture, store, null, area);
        advance(&g, ticksOf(4), .{}, area);
        const session = &g.ride.?;
        try testing.expect(session.riding() and session.ride.cart.x > 0 and session.ride.cart.x < 30);
        try testing.expect(!std.meta.eql(own, g.traveler.loadout));
        g.echoing = true;
        travel.begin(&g);
        while (travel.busy()) _ = travel.step(&g, 1, 0, &root, map_bundle.cave_fixture, store, null, area);
        try testing.expect(travel.current == null and g.ride == null);
        try testing.expectEqual(own, g.traveler.loadout);
        try testing.expect(travel.visits.items[0].parked.?.game.ride == null);
    }
}

test "Crystal Echo returns across maps with Fragments and wounds kept and leaves a spent echo behind" {
    var root = try map_bundle.loadBundled(map_bundle.cave_fixture);
    defer root.deinit();
    const area = try arena.Arena.playable(&root, null);
    defer area.destroy();
    var g = driver.freshGame(0, area);
    defer g.deinit();
    const seat = g.pos;
    g.respawn = .{ .pos = seat, .face = g.face };
    var travel = cave_travel.Travel{};
    defer travel.deinit();
    travel.rememberCrystal();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = world_store.Store{ .root = tmp.dir };
    const door = try fixture.caveIndex(&g, try fixture.doorOf(&root, .cave));
    fixture.crossCave(&travel, &g, door, 0, &root, map_bundle.cave_fixture, store, area);
    try testing.expect(travel.current != null);
    g.traveler.fragments = 321;
    g.traveler.hp = 77;
    _ = g.traveler.pouch.add(.crystal_echo, 2);
    g.echoing = true;
    travel.begin(&g);
    try testing.expect(travel.busy());
    while (travel.busy()) _ = travel.step(&g, 1, 0, &root, map_bundle.cave_fixture, store, null, area);
    try testing.expect(travel.current == null and !g.echoing);
    try testing.expectEqual(1, g.traveler.beltCount(.crystal_echo));
    try testing.expect(calc.distXZ(seat, g.pos) < 0.1);
    try testing.expectEqual(321, g.traveler.fragments);
    try testing.expectEqual(77, g.traveler.hp);
    try testing.expect(g.traveler.bud == null and g.state == .playing);

    g.pos = area.nearestGround(seat.add(v(4, 0, 0))).?;
    g.echoing = true;
    travel.begin(&g);
    while (travel.busy()) _ = travel.step(&g, 1, 0, &root, map_bundle.cave_fixture, store, null, area);
    try testing.expect(travel.current == null and calc.distXZ(seat, g.pos) < 0.1);
}
