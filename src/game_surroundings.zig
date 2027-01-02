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
    if (area.groundMap().ladders.len != 0 and (mending or area.bouldersNeedRoom(tick))) {
        if (g.climb) |climb| occupied_ladders.set(climb.ladder);
        for (g.foes) |*foe| if (foe.climb) |climb| {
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
    inline for (@import("scamper.zig").packs) |name| for (@field(g, name).slice()) |*animal| animal.update(g.pos, tick, area);
    for (g.jellyfish.slice()) |*jelly| jelly.update(area.groundMap());
    for (g.campers.slice()) |*camper| camper.update(g.vision.night_weight > 0, tick);
    stirBubbles(&g.fx, g.bubble_stir.random(), g.pos, area);
    g.spray.stir(&g.fx, g.bubble_stir.random(), g.pos, area.groundMap());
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
        const at = boulder.impactPoint();
        @import("sound_bank.zig").emitAt(.boulder_impact, at);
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
    @import("sound_bank.zig").emitAt(.keg_explosion, heart);
    g.fx.burstAt(.spark, heart, zero, 24, 1.9);
    g.fx.burstAt(.splinter, heart, zero, 22, 1.7);
    g.fx.burstScaled(.landing_dust, blast.at, zero, 14, 1.5, 1.4);
    g.fx.burstScaled(.cave_smoke, heart, zero, 9, 1.2, 1.3);
    game_harm.groundImpact(g, .{ .at = blast.at, .strength = 2.1, .duration = 0.42 });
    fellTrunks(blast, area);
    detonate(g, blast, .physical, true, area);
}

fn fellTrunks(blast: Blast, area: *arena.Arena) void {
    const reach = blast.yield.reach;
    var near = area.loaded_layout.bridgesNear(blast.at, blast.at, reach);
    while (near.next()) |i| {
        const span = &area.bridges()[i];
        if (!span.rooted()) continue;
        const foot = span.trunkCenter();
        if (!combat.sameLevel(blast.at, foot) or distXZ(blast.at, foot) - span.half_width > reach) continue;
        if (!area.clearStrikeExceptBridge(combat.torso(blast.at), combat.torso(foot), i)) continue;
        area.fellBridge(i);
    }
}

pub fn blowShambler(g: *Game, f: *const Foe, area: *arena.Arena) void {
    const heart = shambler.Pose.of(f, g.time).heart();
    g.pods.flash(heart, 1.7, game_foes.hazardSource(g.foes, f), area);
    @import("sound_bank.zig").emitAt(.spore_explosion, f.pos);
    g.fx.burstScaled(.volatile_smoke, f.pos, zero, 20, 3.4, 1.7);
    g.fx.burstScaled(.volatile_spore, f.pos, zero, 40, 3.8, 1.4);
    g.fx.burstScaled(.ichor, f.pos, zero, 20, 2, 1.3);
    g.fx.burstScaled(.landing_dust, f.pos, zero, 14, 1.8, 1.4);
    game_harm.groundImpact(g, .{ .at = f.pos, .strength = 1.9, .duration = 0.4 });
    detonate(g, .{ .at = f.pos, .yield = Blast.spores }, .fire, true, area);
}

pub fn blowFirebomb(g: *Game, at: V, can_hit: bool, area: *arena.Arena) void {
    const yield = @import("firebomb.zig").yield;
    const heart = at.add(v(0, 0.32, 0));
    @import("sound_bank.zig").emitAt(.keg_explosion, at);
    g.fx.cinders(heart, zero, 28, 2.3);
    g.fx.burstAt(.spark, heart, zero, 16, 1.6);
    g.fx.burstScaled(.cave_smoke, heart, zero, 7, 1, 1.2);
    game_harm.groundImpact(g, .{ .at = at, .strength = 1.3, .duration = 0.32 });
    const span = v(yield.reach, 0, yield.reach);
    const from = combat.torso(at);
    var near = area.firesNear(at.subtract(span), at.add(span));
    while (near.next()) |i| {
        const fire = &area.braziers()[i];
        if (!fire.unlit()) continue;
        const wick = fire.catches().?.heart();
        if (from.distance(wick) > yield.reach or !area.clearStrike(from, wick)) continue;
        area.setBurning(i, true);
        g.fx.cinders(wick, zero, 14, 0.9);
    }
    detonate(g, .{ .at = at, .yield = yield }, .fire, can_hit, area);
}

pub fn catchKegs(at: V, reach: f32, area: *arena.Arena) void {
    for (area.kegs(), 0..) |*keg, i| {
        if (!keg.stands() or !combat.sameLevel(at, keg.foot())) continue;
        const distance = distXZ(at, keg.foot());
        if (distance > reach or !area.clearToBox(combat.torso(at), combat.torso(keg.foot()), keg.box)) continue;
        area.lightKeg(i, Blast.chainDelay(distance));
    }
}

fn detonate(g: *Game, blast: Blast, damage_type: foe_model.DamageType, can_hit: bool, area: *arena.Arena) void {
    const yield = blast.yield;
    catchKegs(blast.at, yield.chain_reach, area);
    if (yield.burning) for (g.pitch.slice()) |*patch| {
        if (combat.radialReach(blast.at, patch.pos, yield.reach + @import("pitch.zig").radius, area)) patch.light(g, area);
    };
    if (can_hit) hurtFoesIn(g, .{ .blast = blast }, yield.foe_damage, area);
    const radius = g.bodyRadius();
    const hits_hero = can_hit and g.state == .playing and g.resting == null and game_harm.vulnerable(g) and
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
    const water = (if (area.openHeight(pos) == null) area.wadingAt(pos) else null) orelse {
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

pub const Spray = struct {
    const span = @as(usize, @intFromFloat(@ceil(2 * plunge_reach / terrain.cell))) + 2;
    const steps = terrain.grid_steps;
    const Edges = std.StaticBitSet(span * span * steps.len);

    serial: u64 = 0,
    window: terrain.Window = .empty,
    edges: Edges = .initEmpty(),

    fn collect(s: *Spray, ground: *const terrain.Ground, window: terrain.Window) void {
        s.* = .{ .serial = ground.serial, .window = window };
        var cells = window.cells();
        var offset: usize = 0;
        while (cells.next()) |c| : (offset += steps.len) {
            const lower = ground.cells.ref(c);
            if (!lower.wet) continue;
            for (steps, 0..) |d, i| {
                const above = terrain.neighbor(c, d[0], d[1]) orelse continue;
                if (ground.cells.ref(above).pours(lower.*)) s.edges.set(offset + i);
            }
        }
    }

    fn stir(s: *Spray, effects: *fx.Effects, rng: std.Random, hero: V, ground: *const terrain.Ground) void {
        if (!ground.pouring()) return;
        const window = terrain.Window.around(hero.x, hero.z, plunge_reach, plunge_reach).clip(ground.falls);
        if (window.isEmpty()) return;
        if (s.serial != ground.serial or !std.meta.eql(s.window, window)) s.collect(ground, window);
        var edges = s.edges.iterator(.{});
        while (edges.next()) |edge| {
            if (rng.float(f32) >= plunge_rate * tick) continue;
            const cell = edge / steps.len;
            const c = terrain.index(window.i0 + cell % window.columns(), window.j0 + cell / window.columns());
            plunge(effects, rng, ground, c, steps[edge % steps.len]);
        }
    }
};

fn plunge(effects: *fx.Effects, rng: std.Random, ground: *const terrain.Ground, c: usize, d: [2]isize) void {
    const above = terrain.neighbor(c, d[0], d[1]).?;
    const lower = ground.cells.ref(c);
    const upper = ground.cells.ref(above);
    const out = v(@floatFromInt(-d[0]), 0, @floatFromInt(-d[1]));
    const x, const z = terrain.center(c);
    const along = calc.leftXZ(out).scale(terrain.cell * (rng.float(f32) - 0.5));
    const foot = v(x, arena.floor_y + lower.water, z).add(out.scale(waterfall.reach - terrain.cell / 2)).add(along);
    const sx, const sz = terrain.center(above);
    effects.plunge(foot, out, upper.water_kind, v(sx, arena.floor_y + upper.water, sz));
}

test "waterfall bounds preserve spray and random order as separate ponds drain" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    terrain.paint(&map, -6, 6, -3, 3, 2);
    const lows = [_]usize{ terrain.cellAt(-3.25, -1.25).?, terrain.cellAt(3.25, 1.25).? };
    for (lows) |low| {
        map.terrain.levels.put(low, -1);
        map.terrain.water.put(low, if (low == lows[0]) 0 else terrain.WaterKind.clear.storeShallow());
        map.terrain.levels.put(low + 1, 0);
        map.terrain.water.put(low + 1, terrain.WaterKind.murkwater.store(1));
    }
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    var spray = Spray{};
    const x, const z = terrain.center(lows[1]);
    const edge = v(x + plunge_reach, 0, z + plunge_reach);
    for (lows, 0..) |low, drained| {
        if (drained == 1) {
            map.terrain.water.put(low + 1, terrain.dry);
            map.terrain.levels.put(low - 1, 0);
            map.terrain.water.put(low - 1, terrain.WaterKind.murkwater.store(1));
        }
        ground.build(&map);
        if (drained == 1) try std.testing.expectEqual(spray.window, ground.falls);
        for (lows, 0..) |c, i| try std.testing.expectEqual(i >= drained, ground.falls.containsCell(c));
        var clipped = fx.Effects{};
        var reference = fx.Effects{};
        var a = std.Random.DefaultPrng.init(42);
        var b = a;
        for (0..120) |frame| {
            const hero = if (frame < 60) calc.zero else edge;
            spray.stir(&clipped, a.random(), hero, ground);
            var cells = terrain.Window.around(hero.x, hero.z, plunge_reach, plunge_reach).clip(ground.floorWindow()).cells();
            while (cells.next()) |c| {
                const lower = ground.cells.ref(c);
                if (!lower.wet) continue;
                for (terrain.grid_steps) |d| {
                    const above = terrain.neighbor(c, d[0], d[1]) orelse continue;
                    if (ground.cells.ref(above).pours(lower.*) and b.random().float(f32) < plunge_rate * tick) plunge(&reference, b.random(), ground, c, d);
                }
            }
        }
        try std.testing.expect(reference.next_particle > 0);
        for (clipped.particles[0..clipped.next_particle]) |p| {
            const source = ground.cells.at(terrain.cellAt(p.source.x, p.source.z).?);
            try std.testing.expect(source.flooded() and source.water_kind == .murkwater);
        }
        try std.testing.expectEqualDeep(a, b);
        try std.testing.expectEqualDeep(reference.particles[0..reference.next_particle], clipped.particles[0..clipped.next_particle]);
        map.terrain.water.put(low, terrain.dry);
    }
    ground.build(&map);
    try std.testing.expect(!ground.pouring());
}

pub fn releaseGas(g: *Game, kind: GasCloud.Kind, at: V, area: *arena.Arena) void {
    var spent: usize = 0;
    for (&g.gas, 0..) |*cloud, i| {
        if (cloud.remaining < g.gas[spent].remaining) spent = i;
        if (g.gas[spent].remaining == 0) break;
    }
    g.putGas(spent, .{
        .kind = kind,
        .pos = v(at.x, @max(area.walkingHeight(at), area.groundMap().top(at.x, at.z)), at.z),
        .remaining = kind.duration(),
        .seed = g.fx.random().int(u32),
    });
}

pub fn advanceGas(g: *Game, area: *arena.Arena, can_hit: bool) void {
    const can_confuse = can_hit and !g.traveler.ailments.confused.active() and !game_harm.protected(g);
    var in_spores = false;
    g.smoke_end = 0;
    for (&g.gas, 0..) |*cloud, i| {
        if (cloud.remaining == 0) continue;
        cloud.remaining -= 1;
        if (cloud.kind == .smoke) {
            if (cloud.remaining != 0) g.smoke_end = i + 1;
            continue;
        }
        if (cloud.kind == .spores) {
            if (can_confuse and !in_spores) in_spores = cloud.covers(g.pos, area);
            continue;
        }
        if (!can_hit or cloud.remaining == 0 or cloud.remaining % GasCloud.interval != 0) continue;
        if (g.traveler.hp != 0 and !game_harm.protected(g) and cloud.covers(g.pos, area)) {
            game_harm.hurtByCloud(g, GasCloud.damage, area);
            game_harm.addPoison(&g.traveler, environmental_poison, GasCloud.poison_dose);
        }
        hurtFoesIn(g, .{ .gas = cloud }, GasCloud.foe_damage, area);
    }
    if (in_spores and g.traveler.hp > 0) {
        const dose = g.traveler.stats.ailmentBuildup(.confusion_resist, ailment_model.spore_buildup_per_second * tick);
        g.traveler.ailments.confused.add(ailment_model.confusion, dose);
    }
}

pub const Smoke = struct {
    slots: std.BoundedArray(u16, game.gas_slots) = .{},
    gathered: bool = false,

    pub fn hides(s: *Smoke, g: *const Game, from: V, to: V) bool {
        if (!s.gathered) {
            for (g.gas[0..g.smoke_end], 0..) |*cloud, i| {
                if (cloud.remaining > 0 and cloud.kind == .smoke) s.slots.appendAssumeCapacity(@intCast(i));
            }
            s.gathered = true;
        }
        for (s.slots.constSlice()) |i| if (g.gas[i].hides(from, to)) return true;
        return false;
    }
};

test "smoke sight follows releases after aging and drops expired slots" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = Game{};
    defer g.deinit();
    advanceGas(&g, area, false);
    try std.testing.expectEqual(0, g.smoke_end);
    releaseGas(&g, .poison, v(0, 0, 0), area);
    releaseGas(&g, .smoke, v(0, 0, 0), area);
    try std.testing.expectEqual(2, g.smoke_end);
    g.gas[1].remaining = GasCloud.Kind.smoke.duration() / 2;
    var smoke = Smoke{};
    try std.testing.expect(smoke.hides(&g, v(0, 0, -5), v(0, 0, 5)));
    g.gas[1].remaining = 1;
    advanceGas(&g, area, false);
    try std.testing.expectEqual(0, g.smoke_end);
}

test "foes share a tick's smoke sightings and ignore replaced clouds" {
    var g = Game{};
    defer g.deinit();
    const from = v(0, 0, -5);
    const to = v(0, 0, 5);
    var smoke = Smoke{};
    try std.testing.expect(!smoke.hides(&g, from, to));
    const last = g.gas.len - 1;
    g.putGas(last, .{ .kind = .smoke, .remaining = GasCloud.Kind.smoke.duration() / 2 });
    smoke = .{};
    try std.testing.expect(smoke.hides(&g, from, to));
    try std.testing.expect(!smoke.hides(&g, from, v(0, 0, -4)));
    g.gas[last].kind = .poison;
    try std.testing.expect(!smoke.hides(&g, from, to));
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
            .blast => |blast| blast.yield.foe_element,
            .gas, .slam, .eruption, .splash => null,
        };
    }
};

pub fn hurtFoesIn(g: *Game, hit: AreaHit, damage: u16, area: *arena.Arena) void {
    var newborn = std.StaticBitSet(foe_kind.max_slots).initEmpty();
    if (hit == .gas and hit.gas.remaining == 0) return;
    const origin = hit.origin();
    const reach = hit.reach();
    const direct = hit != .gas and hit != .breath;
    const vial = hit == .gas and hit.gas.kind == .vial;
    const thrown = vial or (hit == .blast and hit.blast.yield.thrown_by_hero);
    for (g.foes, 0..) |*foe, i| {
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
        if (hit == .blast and hit.blast.yield.burning) @import("pitch.zig").burnCoat(foe);
        if (vial) foe.weapon_ailments.applyDose(.poison, GasCloud.poison_dose, &foe.indicators);
        const dealt = if (hit == .blast) hit.blast.yield.dealt(damage, out) else damage;
        if (game_foes.hurtFoe(g, i, dealt, hit.element(), origin, .{ .direct = direct, .from_hero = thrown }, area)) |child| newborn.set(child);
        if (hit == .gas) foe.flash_motion = .none;
    }
}
