const std = @import("std");
const rl = @import("raylib");
const game = @import("game.zig");
const game_foes = @import("game_foes.zig");
const game_harm = @import("game_harm.zig");
const game_rest = @import("game_rest.zig");
const foe_model = @import("foe.zig");
const ailment_model = @import("ailments.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const crystalline_bud = @import("crystalline_bud.zig");
const foe_kind = @import("foe_kind.zig");
const fx = @import("fx.zig");
const golem_model = @import("golem.zig");
const shambler = @import("fungal_shambler.zig");
const hazard_model = @import("lantern_hazards.zig");
const imp = @import("fire_imp.zig");
const Blast = @import("keg.zig").Blast;
const sim_time = @import("sim_time.zig");

const Game = game.Game;
const Foe = foe_model.Foe;
const GasCloud = ailment_model.GasCloud;
const V = rl.Vector3;
// Large bubbles per square metre of bubbling liquid per second.
const belch_rate: f32 = 1.0 / 400.0;
const belch_reach: f32 = 9;
// Splashes per second along each cell of a fall's foot.
const plunge_rate: f32 = 9;
const plunge_reach: f32 = 11;
const distXZ = calc.distXZ;
const waterfall = @import("waterfall.zig");
const environmental_poison = ailment_model.environmental_poison;
const foe_slots = foe_kind.slots;
const splash_spacing: f32 = 0.4;
const terrain = arena.terrain;
const tick = sim_time.tick;
const v = V.init;
const zero = calc.zero;

pub const Landings = struct {
    bridges: std.StaticBitSet(arena.max_bridges),
    boulders: std.StaticBitSet(arena.max_props),
    kegs: std.StaticBitSet(arena.max_props),
};

pub fn boulderOccupants(g: *const Game, area: *const arena.Arena, mending: bool) arena.Arena.Occupants {
    var occupied_ladders = arena.OccupiedLadders.initEmpty();
    if (area.groundMap().ladders.len != 0 and (mending or area.hasPendingBoulders())) {
        if (g.climb) |climb| occupied_ladders.set(climb.ladder);
        for (&g.foes) |*foe| if (foe.climb) |climb| {
            occupied_ladders.set(climb.ladder);
        };
    }
    const leaving_ledge = mending and g.pos.y - area.walkingHeight(g.pos) > terrain.stride_reach;
    return .{
        .hero = if (g.state == .playing) g.pos else null,
        .ladders = occupied_ladders,
        .defer_mending = g.carried() or g.fall != 0 or leaving_ledge,
    };
}

pub fn advanceSurroundings(g: *Game, area: *arena.Arena) Landings {
    area.advanceGates(tick);
    area.advanceFires(tick);
    _ = area.advanceLadders(tick);
    const bridge_landings = area.advanceBridges(tick);
    const before_boulders = area.version();
    const boulder_landings = area.advanceBouldersWithClimbers(boulderOccupants(g, area, false), tick);
    const kegs_blown = area.advanceKegs(tick);
    area.advanceProps(tick);
    if (g.traveler.bud) |*bud| {
        const retry = bud.waiting and g.time - bud.born >= crystalline_bud.grow_time;
        if (retry or area.version() != before_boulders or bridge_landings.count() != 0) game_rest.seatBud(g, area);
    }
    var remaining = g.items.len;
    while (remaining > 0) {
        remaining -= 1;
        const pickup = g.items.constSlice()[remaining];
        if (pickup.dropped and pickup.collected != null and pickup.opacity(g.time) == 0) _ = g.items.swapRemove(remaining);
    }
    g.weather.advance(tick, g.pos);
    g.local_weather.advance(tick, g.pos, g.weather, area.weatherAt(g.pos, g.local_weather.night));
    for (g.birds.slice()) |*bird| bird.update(g.pos, tick, area);
    for (g.rats.slice()) |*rat| rat.update(g.pos, tick, area);
    for (g.campers.slice()) |*camper| camper.update(g.vision.night_weight > 0, tick);
    for (g.schools.slice()) |*school| school.update(area.groundMap());
    stirBubbles(&g.fx, g.bubble_stir.random(), g.pos, area);
    stirFalls(&g.fx, g.bubble_stir.random(), g.pos, area.groundMap());
    g.fx.update(tick, area);
    return .{ .bridges = bridge_landings, .boulders = boulder_landings, .kegs = kegs_blown };
}

pub fn landImpacts(g: *Game, landings: Landings, area: *arena.Arena) void {
    var landed = landings.bridges.iterator(.{});
    while (landed.next()) |i| game_harm.bridgeImpact(g, area.bridges()[i], area);
    for (area.dropBoulders()) |*boulder| {
        if (!boulder.shedsDust(tick)) continue;
        const foot = boulder.pose(area.groundMap()).foot;
        const ground_y = area.floorAt(foot.x, foot.z);
        if (foot.y <= ground_y + 0.50) {
            const ground = v(foot.x, ground_y, foot.z);
            g.fx.burst(.landing_dust, ground, zero, 7, 0.67);
            g.fx.burst(.cave_smoke, ground, zero, 3, 0.43);
        } else {
            g.fx.burstAt(.stone_chip, foot, zero, 4, 0.75);
        }
    }
    var boulders_landed = landings.boulders.iterator(.{});
    while (boulders_landed.next()) |i| {
        const boulder = &area.dropBoulders()[i];
        @import("sound_bank.zig").emit(.boulder_impact);
        const at = boulder.impactPoint();
        if (boulder.roll != null) {
            g.fx.burstScaled(.landing_dust, at, zero, 19, 1.4, 1.4);
            g.fx.burst(.stone_chip, at, zero, 12, 1.55);
            g.fx.burst(.cave_smoke, at, zero, 12, 0.95);
            game_harm.groundImpact(g, .{ .at = at, .strength = 2.7, .duration = 0.48 });
        } else {
            g.fx.burst(.landing_dust, at, zero, 14, 0.7);
            game_harm.groundImpact(g, .{ .at = at, .strength = 0.82 });
        }
    }
    var kegs_blown = landings.kegs.iterator(.{});
    while (kegs_blown.next()) |i| blowKeg(g, i, area);
}

fn blowKeg(g: *Game, i: usize, area: *arena.Arena) void {
    const keg = &area.kegs()[i];
    const blast = Blast{ .at = keg.foot() };
    const heart = keg.heart();
    g.fx.cinders(heart, zero, 30, 2.7);
    @import("sound_bank.zig").emit(.keg_explosion);
    g.fx.burstAt(.spark, heart, zero, 24, 1.9);
    g.fx.burstAt(.splinter, heart, zero, 22, 1.7);
    g.fx.burstScaled(.landing_dust, blast.at, zero, 14, 1.5, 1.4);
    g.fx.burstScaled(.cave_smoke, heart, zero, 9, 1.2, 1.3);
    game_harm.groundImpact(g, .{ .at = blast.at, .strength = 2.1, .duration = 0.42 });
    detonate(g, blast, .physical, area);
}

pub fn blowShambler(g: *Game, f: *const Foe, area: *arena.Arena) void {
    const heart = shambler.Pose.of(f, g.time).heart();
    g.pods.flash(heart, 1.7, game_foes.hazardSource(&g.foes, f), area);
    @import("sound_bank.zig").emit(.spore_explosion);
    g.fx.burstScaled(.volatile_smoke, f.pos, zero, 20, 3.4, 1.7);
    g.fx.burstScaled(.volatile_spore, f.pos, zero, 40, 3.8, 1.4);
    g.fx.burstScaled(.ichor, f.pos, zero, 20, 2, 1.3);
    g.fx.burstScaled(.landing_dust, f.pos, zero, 14, 1.8, 1.4);
    game_harm.groundImpact(g, .{ .at = f.pos, .strength = 1.9, .duration = 0.4 });
    detonate(g, .{ .at = f.pos, .yield = Blast.spores }, .fire, area);
}

pub fn catchKegs(at: V, reach: f32, area: *arena.Arena) void {
    for (area.kegs(), 0..) |*keg, i| {
        if (!keg.stands() or !combat.sameLevel(at, keg.foot())) continue;
        const distance = distXZ(at, keg.foot());
        if (distance > reach or !area.clearToBox(combat.torso(at), combat.torso(keg.foot()), keg.box)) continue;
        area.lightKeg(i, Blast.chainDelay(distance));
    }
}

fn detonate(g: *Game, blast: Blast, damage_type: foe_model.DamageType, area: *arena.Arena) void {
    const yield = blast.yield;
    catchKegs(blast.at, Blast.chain_reach, area);
    hurtFoesIn(g, .{ .blast = blast }, yield.foe_damage, area);
    const radius = g.bodyRadius();
    const hits_hero = g.state == .playing and g.resting == null and game_harm.vulnerable(g) and
        combat.radialReach(blast.at, g.pos, yield.reach + radius, area);
    @import("game_props.zig").blast(&g.fx, area, blast.at, yield.reach);
    if (!hits_hero) return;
    game_harm.receiveHit(g, null, .{
        .damage_type = damage_type,
        .damage = yield.dealt(yield.hero_damage, distXZ(blast.at, g.pos) - radius),
        .chaos_percent = yield.chaos_percent,
        .away = calc.faceToward(blast.at, g.pos, g.face.negate()),
        .crushing = true,
        .afflictions = .{ .burning = yield.burning },
        .shove = .{ .force = yield.shove, .through_guard = true },
    }, area);
}

pub fn heroWade(g: *Game, before: V, gait_before: f32, area: *const arena.Arena) void {
    const water = area.wadingAt(g.pos) orelse {
        if (g.motion.footfall(gait_before) != null) @import("sound_bank.zig").emit(.footstep);
        return;
    };
    const direction = calc.dirXZ(before, g.pos);
    if (direction.x == 0 and direction.z == 0 and before.y - g.pos.y <= arena.touch_eps) return;
    const entered = area.wadingAt(before) == null;
    const planted = g.motion.footfall(gait_before);
    if (!entered and planted == null) return;
    @import("sound_bank.zig").emit(.splash);
    const side: f32 = planted orelse if (g.motion.gait < 0.5) 1 else -1;
    const foot = g.pos.add(calc.leftXZ(g.face).scale(side * 0.17)).add(direction.scale(0.18));
    if (area.wadingAt(foot)) |underfoot| {
        wadeAt(&g.fx, foot, underfoot);
    } else if (entered) {
        wadeAt(&g.fx, g.pos, water);
    }
}

pub fn wadeAt(effects: *fx.Effects, at: V, water: arena.terrain.Ground.Shallows) void {
    effects.wade(v(at.x, arena.floor_y + water.surface, at.z), water.kind);
}

pub fn wadeSplash(effects: *fx.Effects, next_step: *f32, before: V, pos: V, area: *const arena.Arena) void {
    if (before.x == pos.x and before.y == pos.y and before.z == pos.z) return;
    const water = area.wadingAt(pos) orelse {
        next_step.* = 0;
        return;
    };
    const distance = distXZ(before, pos);
    if (distance <= arena.touch_eps and before.y - pos.y <= arena.touch_eps) return;
    if (area.wadingAt(before) == null) next_step.* = 0;
    next_step.* -= distance;
    if (next_step.* > 0) return;
    next_step.* = splash_spacing;
    wadeAt(effects, pos, water);
}

pub const Bubbling = struct {
    liquid: fx.Belch.Liquid,
    height: f32,

    pub fn at(ground: *const arena.terrain.Ground, x: f32, z: f32) ?Bubbling {
        const liquid = fx.Belch.Liquid.of(ground.waterKindAt(x, z) orelse return null) orelse return null;
        return .{ .liquid = liquid, .height = ground.top(x, z) };
    }
};

fn stirBubbles(effects: *fx.Effects, rng: std.Random, hero: V, area: *const arena.Arena) void {
    if (rng.float(f32) >= belch_rate * std.math.pi * belch_reach * belch_reach * tick) return;
    const dir = calc.randomHeading(rng);
    const r = belch_reach * @sqrt(rng.float(f32));
    const x = hero.x + r * dir.x;
    const z = hero.z + r * dir.z;
    const ground = area.groundMap();
    const surface = Bubbling.at(ground, x, z) orelse return;
    const clear = fx.Belch.sizes[1] * 1.3;
    for ([_][2]f32{ .{ clear, 0 }, .{ -clear, 0 }, .{ 0, clear }, .{ 0, -clear } }) |o| {
        const edge = Bubbling.at(ground, x + o[0], z + o[1]) orelse return;
        if (!std.meta.eql(edge, surface)) return;
    }
    effects.belch(v(x, arena.floor_y + surface.height, z), surface.liquid);
}

fn stirFalls(effects: *fx.Effects, rng: std.Random, hero: V, ground: *const terrain.Ground) void {
    if (!ground.pouring()) return;
    var cells = terrain.Window.around(hero.x, hero.z, plunge_reach, plunge_reach).clip(ground.falls).cells();
    while (cells.next()) |c| {
        const lower = &ground.cells[c];
        if (!lower.wet) continue;
        for (terrain.grid_steps) |d| {
            const above = terrain.neighbor(c, d[0], d[1]) orelse continue;
            const upper = &ground.cells[above];
            if (!upper.pours(lower.*) or rng.float(f32) >= plunge_rate * tick) continue;
            const out = v(@floatFromInt(-d[0]), 0, @floatFromInt(-d[1]));
            const x, const z = terrain.center(c);
            const along = calc.leftXZ(out).scale(terrain.cell * (rng.float(f32) - 0.5));
            const foot = v(x, arena.floor_y + lower.water, z).add(out.scale(waterfall.reach - terrain.cell / 2)).add(along);
            const sx, const sz = terrain.center(above);
            effects.plunge(foot, out, upper.water_kind, v(sx, arena.floor_y + upper.water, sz));
        }
    }
}

test "waterfall bounds preserve spray and random order as separate ponds drain" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    terrain.paint(&map, -6, 6, -3, 3, 2);
    const lows = [_]usize{ terrain.cellAt(-3.25, -1.25).?, terrain.cellAt(3.25, 1.25).? };
    for (lows) |low| {
        map.terrain.levels[low] = -1;
        map.terrain.water[low] = if (low == lows[0]) 0 else terrain.WaterKind.clear.storeShallow();
        map.terrain.levels[low + 1] = 0;
        map.terrain.water[low + 1] = terrain.WaterKind.murkwater.store(1);
    }
    const ground = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(ground);
    for (lows, 0..) |low, drained| {
        ground.build(&map);
        for (lows, 0..) |c, i| try std.testing.expectEqual(i >= drained, ground.falls.containsCell(c));
        var clipped = fx.Effects{};
        var reference = fx.Effects{};
        var a = std.Random.DefaultPrng.init(42);
        var b = a;
        for (0..120) |_| stirFalls(&clipped, a.random(), calc.zero, ground);
        ground.falls = ground.floorWindow();
        for (0..120) |_| stirFalls(&reference, b.random(), calc.zero, ground);
        try std.testing.expect(reference.next_particle > 0);
        for (clipped.particles[0..clipped.next_particle]) |p| {
            const source = ground.cells[terrain.cellAt(p.source.x, p.source.z).?];
            try std.testing.expect(source.flooded() and source.water_kind == .murkwater);
        }
        try std.testing.expectEqualDeep(a, b);
        try std.testing.expectEqualDeep(reference.particles[0..reference.next_particle], clipped.particles[0..clipped.next_particle]);
        map.terrain.water[low] = terrain.dry;
    }
    ground.build(&map);
    try std.testing.expect(!ground.pouring());
}

pub fn releaseGas(gas: *[game.gas_slots]GasCloud, random: std.Random, kind: GasCloud.Kind, at: V, area: *arena.Arena) void {
    var spent = &gas[0];
    for (gas) |*cloud| {
        if (cloud.remaining < spent.remaining) spent = cloud;
        if (spent.remaining == 0) break;
    }
    spent.* = .{
        .kind = kind,
        .pos = v(at.x, @max(area.walkingHeight(at), area.groundMap().top(at.x, at.z)), at.z),
        .remaining = kind.duration(),
        .seed = random.int(u32),
    };
}

pub fn advanceGas(g: *Game, area: *arena.Arena, can_hit: bool) void {
    const can_confuse = can_hit and !g.traveler.ailments.confused.active() and !game_harm.protected(g);
    var in_spores = false;
    for (&g.gas) |*cloud| {
        if (cloud.remaining == 0) continue;
        cloud.remaining -= 1;
        if (cloud.kind == .spores) {
            if (can_confuse and !in_spores) in_spores = cloud.covers(g.pos, area);
            continue;
        }
        if (!can_hit or cloud.remaining == 0 or cloud.remaining % GasCloud.interval != 0) continue;
        if (g.traveler.hp != 0 and !game_harm.protected(g) and cloud.covers(g.pos, area)) {
            game_harm.hurt(g, GasCloud.damage, .{ .exposure = .chaos }, area);
            game_harm.addPoison(&g.traveler, environmental_poison, GasCloud.poison_dose);
        }
        hurtFoesIn(g, .{ .gas = cloud }, GasCloud.foe_damage, area);
    }
    if (in_spores and g.traveler.hp > 0) {
        const dose = g.traveler.stats.ailmentBuildup(.confusion_resist, ailment_model.spore_buildup_per_second * tick);
        g.traveler.ailments.confused.add(ailment_model.confusion, dose);
    }
}

pub const AreaHit = union(enum) {
    gas: *const GasCloud,
    slam: struct { source: *const Foe, impact: *const golem_model.SlamImpact },
    blast: Blast,
    eruption: struct { source: *const Foe, at: V },
    splash: hazard_model.Splash,
    breath: struct { source: *const Foe, jet: *const imp.Jet },

    fn spares(hit: AreaHit, foe: *const Foe, slot: usize) bool {
        return switch (hit) {
            .gas, .blast => false,
            .splash => |splash| splash.source.slot == slot,
            inline .slam, .eruption, .breath => |own| own.source == foe,
        };
    }

    fn origin(hit: AreaHit) V {
        return switch (hit) {
            .gas => |cloud| cloud.pos,
            .splash => |splash| splash.foot,
            inline .blast, .eruption => |burst| burst.at,
            inline .slam, .breath => |own| own.source.pos,
        };
    }

    fn reach(hit: AreaHit) f32 {
        return switch (hit) {
            .gas => |cloud| cloud.radius(),
            .slam => |slam| slam.impact.reachFrom(slam.source.pos),
            .blast => |blast| blast.yield.reach,
            .eruption => foe_model.Centipede.eruption.radius,
            .splash => |splash| splash.reach,
            .breath => |breath| distXZ(breath.source.pos, breath.jet.at(breath.jet.length)) + imp.Jet.radius(breath.jet.length),
        };
    }

    fn element(hit: AreaHit) ?arena.Element {
        return switch (hit) {
            .breath => .fire,
            .gas, .slam, .blast, .eruption, .splash => null,
        };
    }

    fn cue(hit: AreaHit) ?struct { kind: ailment_model.Indicators.Kind, every: f32 } {
        return switch (hit) {
            .gas => .{ .kind = .poison, .every = GasCloud.pulse_time },
            .breath => .{ .kind = .burning, .every = imp.scorch_interval },
            .slam, .blast, .eruption, .splash => null,
        };
    }
};

pub fn hurtFoesIn(g: *Game, hit: AreaHit, damage: u16, area: *arena.Arena) void {
    var newborn = std.StaticBitSet(foe_slots).initEmpty();
    if (hit == .gas and hit.gas.remaining == 0) return;
    const origin = hit.origin();
    const reach = hit.reach();
    const cue = hit.cue();
    for (&g.foes, 0..) |*foe, i| {
        if (foe.hp == 0 or newborn.isSet(i) or hit.spares(foe, i)) continue;
        if (!foe.contactsNear(origin, origin, reach)) continue;
        const hovers = foe.tune().gait == .float;
        var bodies = foe.contacts();
        var nearest: ?f32 = if (hit == .splash and hit.splash.direct == i) 0 else null;
        while (bodies.next()) |body| {
            if (!body.withinBodyAt(origin.y)) continue;
            const out = (if (hovers) origin.distance(body.pos) else distXZ(origin, body.pos)) - body.radius;
            const reaches = switch (hit) {
                .gas => combat.radialReach(origin, body.pos, reach, area),
                .slam => |slam| game_foes.slamReaches(slam.impact, origin, body.pos, body.radius, area),
                .blast => (hovers or combat.sameLevel(origin, body.pos)) and out <= reach and combat.clearTorso(origin, body.pos, area),
                .eruption, .splash => combat.radialReach(origin, body.pos, reach + body.radius, area),
                .breath => |breath| (hovers or combat.sameLevel(origin, body.pos)) and breath.jet.reaches(body.pos, foe.bodySpan(body), body.radius, area),
            };
            if (!reaches) continue;
            nearest = @min(nearest orelse out, out);
            if (hit != .blast) break;
        }
        const out = nearest orelse continue;
        if (cue) |shown| foe.indicators.show(shown.kind, shown.every + ailment_model.Indicators.fade_time);
        const dealt = if (hit == .blast) hit.blast.yield.dealt(damage, out) else damage;
        if (game_foes.hurtFoeFrom(g, i, dealt, hit.element(), origin, cue == null, area)) |child| newborn.set(child);
    }
}
