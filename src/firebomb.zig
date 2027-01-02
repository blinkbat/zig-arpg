const std = @import("std");
const V = @import("raylib").Vector3;
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const sim_time = @import("sim_time.zig");
const tick = sim_time.tick;
const v = V.init;
const Flight = @import("projectile.zig").Flight;
const Blast = @import("keg.zig").Blast;
const combat = @import("combat.zig");
const Game = @import("game.zig").Game;
const Foe = @import("foe.zig").Foe;
const Bomb = @This();
const Consumable = @import("consumables.zig").Consumable;
const Targets = @import("projectile.zig").Targets;
const surroundings = @import("game_surroundings.zig");

pub const radius: f32 = 0.145;
pub const duration: f32 = 0.82;
pub const release: f32 = 0.58;
pub const range: f32 = 8;
const blast_radius: f32 = 2.6;
pub const yield = Blast.Yield{
    .thrown_by_hero = true,
    .reach = blast_radius,
    .chain_reach = blast_radius,
    .foe_damage = 55,
    .foe_element = .fire,
    .hero_damage = 80,
    .shove = 5,
    .burning = true,
};
const fuse: f32 = 0.3;
const gravity: f32 = 18;
const rebound: f32 = 0.36;
const speed_retained: f32 = 0.32;
const flare_time = arena.Keg.flare_time;
const max_flight: f32 = 4;
pub const capacity = sim_time.overlap(max_flight + @max(fuse, Bait.lasts) + flare_time, duration);
pub const List = std.BoundedArray(Bomb, capacity);

pub const Bait = struct {
    pub const Slots = std.StaticBitSet(capacity);

    pub fn available(bombs: []const Bomb) u32 {
        var free = Slots.initFull();
        for (bombs) |*b| if (b.kind == .rancid_meat) free.unset(b.bait);
        return @intCast(free.findFirstSet().?);
    }

    pub const call = 12;
    pub const lasts = 30;
    pub const meal = 8;
    const bite: f32 = 0.7;
};
const drop_reach: f32 = 0.55;

kind: Consumable,
center: V,
heading: V,
speed: f32,
lift: f32,
remaining: f32,
age: f32 = 0,
spin: f32 = 0,
settled: ?f32 = null,
burst: ?f32 = null,
bait: u32 = 0,
eaten: f32 = 0,

fn breaks(kind: Consumable) bool {
    return kind == .pitch_jar or kind == .poison_vial or kind == .smokebomb;
}

pub fn launch(g: *Game, kind: Consumable, area: *arena.Arena) void {
    const rig = @import("figure_pose.zig").heroRig(g, area);
    const chest = combat.torso(g.pos);
    const hand = rig.bombCenter();
    const blocked = Flight.blockedTip(chest, hand, area);
    const start = blocked orelse hand;
    if (breaks(kind) and blocked != null) return shatter(g, kind, start, area);
    const aim = g.aimFacing();
    const dropped = kind == .smokebomb;
    const mark = if (dropped) calc.offsetXZ(g.pos, aim, drop_reach) else g.projectileTarget() orelse
        (if (kind == .firebomb) @import("projectile.zig").Firebolt.ignitable(chest, aim, range, g.foes, area) else null) orelse
        calc.offsetXZ(g.pos, aim, range);
    const goal = calc.offsetXZ(g.pos, calc.faceToward(g.pos, mark, aim), @min(range, calc.distXZ(g.pos, mark)));
    const distance = calc.distXZ(start, goal);
    const lift = if (dropped) 0 else 3.1 + 0.22 * distance;
    const drop = start.y - (area.floorBelow(start) + radius);
    const impact = @sqrt(lift * lift + 2 * gravity * @max(0, drop));
    const flight = (lift + impact) / gravity;
    const skip = rebound * speed_retained;
    const skips = if (!breaks(kind)) 2 * impact / gravity * (skip + skip * skip) else 0;
    g.firebombs.appendAssumeCapacity(.{
        .kind = kind,
        .bait = if (kind == .rancid_meat) Bait.available(g.firebombs.constSlice()) else 0,
        .center = start,
        .heading = calc.faceToward(start, goal, aim),
        .speed = distance / (flight + skips),
        .lift = lift,
        .remaining = distance,
    });
}

pub fn foot(b: Bomb) V {
    return b.center.subtract(v(0, radius + arena.floor_y, 0));
}

pub fn pose(b: Bomb, seen: f32) ?Pose {
    const opacity = seen * (1 - calc.ease(b.burst orelse 0, 0, 0.09));
    if (opacity <= 0) return null;
    const rest: f32 = if (b.kind == .rancid_meat) std.math.pi / 2.0 else 0;
    const angle = std.math.lerp(b.spin, rest, calc.ease(b.settled orelse 0, 0, 0.13));
    return .{ .kind = b.kind, .center = b.center, .axis = b.heading.scale(@sin(angle)).add(v(0, @cos(angle), 0)), .opacity = opacity, .scale = 1 - 0.55 * b.eaten / Bait.meal };
}

pub fn flare(b: Bomb) ?f32 {
    if (b.kind != .firebomb) return null;
    return (b.burst orelse return null) / flare_time;
}

fn shatter(g: *Game, kind: Consumable, at: V, area: *arena.Arena) void {
    if (kind == .pitch_jar) return @import("pitch.zig").spill(g, at, area);
    const smoke = kind == .smokebomb;
    surroundings.releaseGas(g, if (smoke) .smoke else .vial, at, area);
    g.fx.burstAt(if (smoke) .stone_chip else .crystal_chip, at, calc.zero, 8, 0.8);
}

fn feed(g: *Game, b: *Bomb, foes: []Foe) void {
    const at = b.foot();
    var eating = false;
    for (foes) |*f| {
        if (f.hp == 0) continue;
        f.smell(at, b.bait);
        eating = eating or f.eating(b.bait);
    }
    if (!eating) return;
    const bites = @floor(b.eaten / Bait.bite);
    b.eaten += tick;
    if (@floor(b.eaten / Bait.bite) != bites) g.fx.burstAt(.blood, b.center, calc.zero, 3, 0.5);
}

fn clearPlate(g: *Game, b: *const Bomb) void {
    for (g.foes) |*f| {
        if (f.smelled.isSet(b.bait)) {
            f.smelled.unset(b.bait);
            f.rest = .{};
        }
        const lead = f.lead orelse continue;
        if (f.hp == 0 or lead.bait != b.bait) continue;
        if (f.state.disrupted()) {
            f.lead = null;
            f.pursuit = .{};
        } else f.headHome();
    }
}

fn step(b: *Bomb, targets: Targets, area: *arena.Arena) enum { flying, bounce, explode, shatter, lying, finished, spent } {
    if (b.burst) |*age| {
        age.* += tick;
        return if (age.* >= flare_time) .spent else .flying;
    }
    if (b.settled) |*age| {
        age.* += tick;
        if (b.kind == .rancid_meat) {
            if (age.* < Bait.lasts and b.eaten < Bait.meal) return .lying;
            b.burst = 0;
            return .finished;
        }
        if (age.* < fuse) return .flying;
        b.burst = 0;
        return .explode;
    }
    b.age += tick;
    b.spin = @mod(b.spin + (5 + b.speed) * tick + std.math.pi, std.math.tau) - std.math.pi;
    const from = b.center;
    const stride = @min(b.remaining, b.speed * tick);
    const next = calc.offsetXZ(b.center, b.heading, stride);
    const edge = calc.offsetXZ(next, b.heading, radius);
    if (stride > 0 and (area.floorClearance(next) < radius or !area.clearStrike(b.center, edge))) {
        if (breaks(b.kind)) return .shatter;
        const x = v(edge.x, b.center.y, b.center.z);
        const z = v(b.center.x, b.center.y, edge.z);
        const hit_x = area.floorClearance(x) < 0 or !area.clearStrike(b.center, x);
        const hit_z = area.floorClearance(z) < 0 or !area.clearStrike(b.center, z);
        if (hit_x or !hit_z) b.heading.x = -b.heading.x;
        if (hit_z or !hit_x) b.heading.z = -b.heading.z;
        b.speed *= speed_retained;
        b.spin = -b.spin;
    } else {
        b.center = next;
        b.remaining -= stride;
    }
    b.lift -= gravity * tick;
    const rising = b.lift > 0;
    const offset = v(0, if (rising) radius else -radius, 0);
    const end = b.center.add(v(0, b.lift * tick, 0));
    if (breaks(b.kind)) {
        if (targets.nearest(from, end, area)) |hit| {
            b.center = from.lerp(end, hit.contact.fraction);
            return .shatter;
        }
    }
    const floor = area.floorBelow(b.center) + radius;
    if (!rising and end.y <= floor) {
        b.center.y = floor;
    } else if (Flight.blockedTip(b.center, end.add(offset), area)) |at| {
        b.center.y = at.y - offset.y;
        if (rising and !breaks(b.kind)) {
            b.lift = -b.lift * rebound;
            return .bounce;
        }
    } else {
        b.center = end;
        return .flying;
    }
    if (breaks(b.kind)) return .shatter;
    b.lift *= -rebound;
    b.speed *= speed_retained;
    if (b.lift < 0.8 or b.age >= max_flight) {
        b.settled = 0;
        b.lift = 0;
        b.speed = 0;
    }
    return .bounce;
}

pub fn advance(g: *Game, area: *arena.Arena, can_hit: bool) void {
    var i = g.firebombs.len;
    var diners: ?[]Foe = null;
    while (i > 0) {
        i -= 1;
        const b = &g.firebombs.slice()[i];
        switch (b.step(.{ .foes = g.foes, .radius = radius }, area)) {
            .spent => _ = g.firebombs.swapRemove(i),
            .explode => {
                surroundings.blowFirebomb(g, b.foot(), can_hit, area);
                diners = null;
            },
            .shatter => {
                b.burst = 0;
                shatter(g, b.kind, b.center, area);
            },
            .bounce => if (b.kind == .firebomb) g.fx.cinders(b.center, calc.zero, 4, 0.47) else g.fx.burst(.dust, b.foot(), calc.zero, 3, 0.35),
            .lying => if (can_hit) {
                if (diners == null) diners = @import("game_projectiles.zig").hazardFoes(g, can_hit, i + 1);
                feed(g, b, diners.?);
            },
            .finished => clearPlate(g, b),
            .flying => {},
        }
    }
}

pub fn model(p: anytype, kind: Consumable, center: V, axis: V) void {
    if (kind == .rancid_meat) {
        const knuckle = paper.along(center, axis, -0.27);
        const shin = paper.along(center, axis, -0.09);
        const calf = paper.along(center, axis, 0);
        const thigh = paper.along(center, axis, 0.1);
        const rump = paper.along(center, axis, 0.19);
        const side = paper.basis(axis, v(0, 1, 0), 0.95).x;
        for ([_]f32{ -0.036, 0.036 }) |apart| {
            const knob = paper.along(knuckle, side, apart);
            p.rod(paper.along(knob, axis, -0.028), paper.along(knob, axis, 0.03), 0.034, 0.042, 0xe2d3ab);
        }
        p.rod(paper.along(knuckle, axis, 0.02), shin, 0.027, 0.031, 0xcdb98c);
        paper.rod(p, 7, shin, calf, 0.046, 0.104, 0x8f4450);
        paper.rod(p, 7, calf, thigh, 0.104, 0.142, 0xa9534f);
        paper.rod(p, 7, thigh, rump, 0.142, 0.1, 0x964a4b);
        paper.rod(p, 7, rump, paper.along(center, axis, 0.225), 0.1, 0.034, 0x77733f);
        return;
    }
    if (kind == .smokebomb) {
        const throat = paper.along(center, axis, 0.1);
        paper.rod(p, 8, paper.along(center, axis, -0.12), paper.along(center, axis, -0.03), 0.07, 0.128, 0x4f4a5c);
        paper.rod(p, 8, paper.along(center, axis, -0.03), paper.along(center, axis, 0.03), 0.128, 0.128, 0xa9a3a8);
        paper.rod(p, 8, paper.along(center, axis, 0.03), throat, 0.128, 0.05, 0x625c70);
        p.rod(throat, paper.along(center, axis, 0.15), 0.062, 0.07, 0xb08d5c);
        return;
    }
    if (kind == .pitch_jar) {
        const base = paper.along(center, axis, -radius);
        const shoulder = paper.along(center, axis, 0.08);
        const lip = paper.along(center, axis, 0.14);
        paper.rod(p, 8, base, center, 0.092, radius, 0x914934);
        paper.rod(p, 8, center, shoulder, radius, 0.12, 0x472e40);
        paper.rod(p, 8, shoulder, lip, 0.12, 0.075, 0xad5831);
        paper.rod(p, 8, lip, paper.along(lip, axis, 0.04), 0.092, 0.092, 0xd29a59);
        return;
    }
    if (kind == .poison_vial) {
        const base = paper.along(center, axis, -radius);
        const body = paper.along(center, axis, -0.092);
        const shoulder = paper.along(center, axis, 0.042);
        const throat = paper.along(center, axis, 0.105);
        const rim = paper.along(center, axis, 0.164);
        const cork = paper.along(center, axis, 0.198);
        paper.rod(p, 8, base, body, 0.081, 0.125, 0x346951);
        paper.rod(p, 8, body, shoulder, 0.125, 0.125, 0x8cc443);
        paper.rod(p, 8, shoulder, throat, 0.125, 0.052, 0x6caa8b);
        p.rod(throat, rim, 0.052, 0.052, 0x477c73);
        p.rod(rim, cork, 0.074, 0.074, 0x6caa8b);
        p.rod(cork, paper.along(cork, axis, 0.042), 0.045, 0.055, 0xc38648);
        return;
    }
    const bottom = paper.along(center, axis, -0.13);
    const waist = paper.along(center, axis, -0.022);
    const band = paper.along(center, axis, 0.017);
    const neck = paper.along(center, axis, 0.117);
    const lip = paper.along(center, axis, 0.15);
    const wick = paper.along(center, axis, 0.216);
    paper.rod(p, 8, bottom, waist, 0.075, radius, 0x803432);
    paper.rod(p, 8, waist, band, radius, radius, 0xe0a455);
    paper.rod(p, 8, band, neck, radius, 0.066, 0xb44832);
    paper.rod(p, 8, neck, lip, 0.079, 0.079, 0xd48f47);
    p.rod(lip, wick, 0.021, 0.018, 0x64383a);
    p.rod(wick, paper.along(wick, axis, 0.033), 0.032, 0.013, 0xff711f);
}

pub const Pose = struct {
    kind: Consumable,
    center: V,
    axis: V,
    opacity: f32,
    scale: f32 = 1,

    pub fn append(shown: Pose, mesh: *paper.Mesh) void {
        const p = paper.Figure(paper.Fixture){
            .map = .{ .foot = shown.center.subtract(v(0, radius * (1 - shown.scale), 0)), .turn = .{}, .scale = shown.scale },
            .mesh = mesh,
            .alpha = calc.toByte(shown.opacity),
            .shadow_opacity = shown.opacity,
        };
        model(p, shown.kind, calc.zero, shown.axis);
    }
};

const testing = std.testing;
const fixture = @import("game_fixture.zig");
const north = v(0, 0, -1);

fn equipped(area: *arena.Arena) Game {
    return carrying(area, .firebomb);
}

fn carrying(area: *arena.Arena, kind: Consumable) Game {
    var g = fixture.archer(area, calc.zero, north);
    g.traveler.tips.skipPausing();
    _ = g.traveler.pouch.add(kind, 1);
    g.traveler.belt.put(0, .of(kind));
    return g;
}

fn thrown(g: *Game, area: *arena.Arena) !*Bomb {
    g.update(.{ .use_item = true }, area);
    for (0..sim_time.ticksOf(duration)) |_| {
        if (g.firebombs.len != 0) return &g.firebombs.slice()[0];
        g.update(.{}, area);
    }
    return error.MissingThrow;
}

const GasCloud = @import("ailments.zig").GasCloud;

fn expectShatter(g: *Game, b: *Bomb, area: *arena.Arena) !void {
    for (0..sim_time.ticksOf(2)) |_| {
        if (b.burst != null) break;
        try testing.expectEqual(0, g.gas[0].remaining);
        const before = b.lift;
        advance(g, area, true);
        try testing.expect(b.lift <= before and b.settled == null);
    }
    try testing.expectEqual(0, b.burst.?);
    try testing.expect(b.flare() == null);
    try testing.expectEqual(GasCloud.Kind.vial, g.gas[0].kind);
    try testing.expectEqual(GasCloud.lifetime, g.gas[0].remaining);
    try testing.expectEqual(area.walkingPoint(b.center), g.gas[0].pos);
}

test "poison vial leaves the belt on release and breaks on the ground without a fire blast" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    var g = carrying(area, .poison_vial);
    defer g.deinit();
    g.vision.revealAll();
    try testing.expect(!g.traveler.useItems(.poison_vial, 1));
    const b = try thrown(&g, area);
    try testing.expectEqual(0, g.traveler.beltCount(.poison_vial));
    try testing.expect(g.traveler.belt.slotOf(.poison_vial) == null);
    var actors = @import("art.zig").Actors.init(&g, area);
    defer actors.deinit();
    var lights = @import("lighting_lights.zig").PlacedLights{};
    defer lights.deinit();
    lights.gather(&g, &actors, null, &.{}, area, false);
    try testing.expectEqual(0, lights.glows.len);
    const shown = actors.firebombs[0].?;
    try testing.expectEqual(Consumable.poison_vial, shown.kind);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    shown.append(mesh.start());
    try testing.expect(mesh.vertices.items.len > 0);
    _ = try fixture.expectMeshFits(&mesh, .{ .center = b.center, .radius = 0.26 }, 200);
    try expectShatter(&g, b, area);
    try testing.expect(b.foot().distance(north.scale(range)) < 0.15);
    for (0..sim_time.ticksOf(0.045)) |_| advance(&g, area, true);
    const fading = b.pose(1).?;
    try testing.expect(fading.opacity > 0 and fading.opacity < 1);
    actors.prepare(&g, .{}, area);
    try testing.expectEqual(0, actors.blasts.items.len);
    for (0..sim_time.ticksOf(1)) |_| advance(&g, area, true);
    try testing.expectEqual(0, g.firebombs.len);
    try testing.expectEqual(0, g.gas[1].remaining);
}

test "poison vial shatters against a locked foe and poisons everyone in the smaller cloud" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    var g = carrying(area, .poison_vial);
    defer g.deinit();
    const target = v(3, 0, -4);
    g.foes[0] = .spawn(.pib, target);
    g.foes[0].ai = .idle_neutral;
    g.setTarget(.{ .foe = 0 });
    const b = try thrown(&g, area);
    try expectShatter(&g, b, area);
    try testing.expectEqual(0, g.lockedFoe().?);
    try testing.expect(b.foot().y > 0.1 and calc.distXZ(b.center, target) < 1);
    const cloud = &g.gas[0];
    g.pos = cloud.pos;
    const health = g.traveler.hp;
    g.foes[1] = .spawn(.pib, cloud.pos.add(v(0, 0, 0.5)));
    g.foes[2] = .spawn(.pib, cloud.pos.add(v(2.5, 0, 0)));
    for (g.foes[0..3]) |*foe| {
        foe.hp = 100;
        foe.max_hp = 100;
    }
    for (0..4 * GasCloud.interval) |_| surroundings.advanceGas(&g, area, true);
    for (g.foes[0..2]) |*foe| {
        try testing.expect(foe.flashing() and foe.hitFlinch() == 0);
        try testing.expectEqual(4 * GasCloud.poison_dose, foe.weapon_ailments.poison.buildup.fraction);
        try testing.expect(!foe.indicators.active());
    }
    for (0..GasCloud.interval) |_| surroundings.advanceGas(&g, area, true);
    try testing.expectEqual(health - 5 * GasCloud.damage, g.traveler.hp);
    try testing.expect(g.flashing() and g.poisoned());
    for (g.foes[0..2]) |*foe| {
        try testing.expect(foe.hp < 100);
        try testing.expect(foe.weapon_ailments.poison.active());
        try testing.expectEqual(foe.weapon_ailments.poison.remaining, foe.indicators.timers.get(.poison).left);
    }
    try testing.expectEqual(100, g.foes[2].hp);
    try testing.expect(!g.foes[2].flashing() and !g.foes[2].indicators.active());
    try testing.expectEqual(0, g.foes[2].weapon_ailments.poison.fraction());
    var bloat = cloud.*;
    bloat.kind = .poison;
    try testing.expect(bloat.covers(g.foes[2].pos, area));
}

test "poison vial breaks on the near side of a wall and cover stops the gas" {
    const area = try fixture.arenaWith(&.{
        .{ .kind = .wall, .x = 0, .z = -3.4, .shape = .{ .w = 3, .d = 0.15, .top = 4 } },
    });
    defer area.destroy();
    var g = carrying(area, .poison_vial);
    defer g.deinit();
    const b = try thrown(&g, area);
    try expectShatter(&g, b, area);
    try testing.expect(b.center.z > -3.4 and b.center.z < -2.9 and b.center.y > 1);
    g.foes[0] = .spawn(.pib, v(0, 0, -4));
    for (0..5 * GasCloud.interval) |_| surroundings.advanceGas(&g, area, true);
    try testing.expect(calc.distXZ(g.foes[0].pos, b.center) < g.gas[0].radius());
    try testing.expectEqual(g.foes[0].max_hp, g.foes[0].hp);
    try testing.expectEqual(0, g.foes[0].weapon_ailments.poison.fraction());
}

test "firebomb leaves the throwing hand once, skips twice and waits at rest before bursting" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    var g = equipped(area);
    defer g.deinit();
    try testing.expect(!g.traveler.useItems(.firebomb, 1));
    g.update(.{ .use_item = true }, area);
    g.update(.{ .roll = true }, area);
    try testing.expectEqual(1, g.traveler.beltCount(.firebomb));
    try testing.expectEqual(0, g.firebombs.len);
    try testing.expect(g.current.action == .roll);
    for (0..sim_time.ticksOf(@import("hero_action.zig").roll_time) + 1) |_| g.update(.{}, area);
    g.pos = calc.zero;
    g.face = north;
    g.update(.{ .use_item = true }, area);
    g.update(.{ .cycle_item = true }, area);
    var hand = calc.zero;
    for (0..sim_time.ticksOf(duration)) |_| {
        const rig = @import("figure_pose.zig").heroRig(&g, area);
        hand = rig.bombCenter();
        g.update(.{}, area);
        if (g.firebombs.len != 0) break;
    }
    try testing.expectEqual(1, g.firebombs.len);
    try testing.expectEqual(0, g.traveler.beltCount(.firebomb));
    try testing.expect(g.traveler.belt.slotOf(.firebomb) == null);
    const b = &g.firebombs.slice()[0];
    try testing.expect(b.center.distance(hand) < 0.2);
    var bounces: usize = 0;
    var last_lift = std.math.inf(f32);
    for (0..sim_time.ticksOf(2)) |_| {
        const before = b.lift;
        advance(&g, area, true);
        try testing.expect(b.burst == null);
        try testing.expect(b.foot().y >= -0.01);
        if (before < 0 and b.lift > 0) {
            try testing.expect(b.lift < last_lift);
            last_lift = b.lift;
            bounces += 1;
        }
        if (b.settled != null) break;
    }
    try testing.expectEqual(2, bounces);
    try testing.expect(b.settled != null);
    const final = b.foot();
    try testing.expect(final.distance(north.scale(range)) < 0.15);
    for (0..sim_time.ticksOf(fuse) - 1) |_| {
        advance(&g, area, true);
        try testing.expectEqual(final, b.foot());
        try testing.expect(b.burst == null);
    }
    for (0..2) |_| advance(&g, area, true);
    try testing.expect(b.burst != null);
    for (0..sim_time.ticksOf(flare_time) + 1) |_| advance(&g, area, true);
    try testing.expectEqual(0, g.firebombs.len);
}

test "firebomb respects a nearer lock and damages a group once with falloff and fire resistance" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    var g = equipped(area);
    defer g.deinit();
    const target = v(3, 0, -3);
    g.foes[0] = .spawn(.pib, target);
    g.foes[0].ai = .idle_neutral;
    g.setTarget(.{ .foe = 0 });
    const b = try thrown(&g, area);
    try testing.expectEqual(0, g.lockedFoe().?);
    g.foes[1] = .spawn(.pib, target.add(v(2.4, 0, 0)));
    g.foes[2] = .spawn(.fire_imp, target.add(v(0.6, 0, 0)));
    g.foes[3] = .spawn(.pib, target.add(v(0, 0, -4)));
    for (g.foes[0..4]) |*foe| {
        foe.hp = 100;
        foe.max_hp = 100;
    }
    for (0..sim_time.ticksOf(2)) |_| {
        advance(&g, area, true);
        if (b.burst != null) break;
        try testing.expectEqual(100, g.foes[0].hp);
    }
    try testing.expect(b.foot().distance(target) < 0.2);
    try testing.expectEqual(100 - yield.foe_damage, g.foes[0].hp);
    try testing.expect(g.foes[1].hp > g.foes[0].hp and g.foes[1].hp < 100);
    try testing.expect(g.foes[2].hp > g.foes[1].hp);
    try testing.expectEqual(100, g.foes[3].hp);
    for (0..sim_time.ticksOf(1)) |_| advance(&g, area, true);
    try testing.expectEqual(100 - yield.foe_damage, g.foes[0].hp);
}

test "firebomb shortens a free throw toward an unlit fire and lights nearby puzzle fixtures on detonation" {
    const area = try fixture.arenaWith(&.{
        .{ .kind = .brazier, .x = 0, .z = -4, .unlit = true },
        .{ .kind = .standing_torch, .x = 1.2, .z = -3, .unlit = true },
        .{ .kind = .explosive_barrel, .x = -1.5, .z = -3 },
        .{ .kind = .wall_torch, .x = 0, .z = -8, .unlit = true },
    });
    defer area.destroy();
    var g = equipped(area);
    defer g.deinit();
    const b = try thrown(&g, area);
    for (0..sim_time.ticksOf(2)) |_| {
        advance(&g, area, true);
        if (b.burst != null) break;
        for (area.braziers()) |fire| try testing.expect(fire.unlit());
        try testing.expect(area.kegs()[0].state == .standing);
    }
    try testing.expect(b.burst != null);
    for (area.braziers()) |fire| try testing.expectEqual(fire.foot.z > -6, fire.burning);
    try testing.expect(area.kegs()[0].state == .lit);
}

test "firebomb rebounds from a wall and cover shields both foes and puzzle fires" {
    const area = try fixture.arenaWith(&.{
        .{ .kind = .wall, .x = 0, .z = -3.4, .shape = .{ .w = 3, .d = 0.15, .top = 4 } },
        .{ .kind = .standing_torch, .x = -0.55, .z = -3.75, .unlit = true },
        .{ .kind = .explosive_barrel, .x = 0.25, .z = -4 },
    });
    defer area.destroy();
    var g = equipped(area);
    defer g.deinit();
    const b = try thrown(&g, area);
    const full = g.traveler.hp;
    g.foes[0] = .spawn(.pib, v(1.1, 0, -3.75));
    const hp = g.foes[0].hp;
    for (0..sim_time.ticksOf(2)) |_| {
        advance(&g, area, true);
        try testing.expect(b.center.z > -3.4);
        if (b.burst != null) break;
    }
    try testing.expect(b.heading.z > 0 and b.burst != null);
    try testing.expect(combat.torso(b.foot()).distance(area.braziers()[0].catches().?.heart()) < blast_radius);
    try testing.expect(calc.distXZ(b.foot(), area.kegs()[0].foot()) < blast_radius);
    try testing.expect(calc.distXZ(b.foot(), g.foes[0].pos) < blast_radius);
    try testing.expect(g.traveler.hp < full);
    try testing.expectEqual(hp, g.foes[0].hp);
    try testing.expect(area.braziers()[0].unlit());
    try testing.expect(area.kegs()[0].state == .standing);
}

test "firebomb keeps a distant barrel lock, caps the throw and clears pending blasts on reset" {
    const area = try fixture.arenaWith(&.{
        .{ .kind = .explosive_barrel, .x = 0, .z = -9.6 },
        .{ .kind = .brazier, .x = 0, .z = -3, .unlit = true },
    });
    defer area.destroy();
    var g = equipped(area);
    defer g.deinit();
    _ = g.traveler.pouch.add(.firebomb, 1);
    g.setTarget(.ofKeg(&area.kegs()[0]));
    const b = try thrown(&g, area);
    try testing.expect(g.lockedKeg() != null);
    try testing.expectEqual(1, g.traveler.beltCount(.firebomb));
    try testing.expect(g.traveler.belt.current() == .firebomb);
    for (0..sim_time.ticksOf(2)) |_| {
        advance(&g, area, true);
        if (b.settled != null) break;
    }
    try testing.expect(b.settled != null and b.foot().distance(north.scale(range)) < 0.15);
    g.resetEncounter();
    try testing.expectEqual(0, g.firebombs.len);
}

test "firebomb mesh passes from the hand to the world and fades with its shadow and light" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    var g = equipped(area);
    defer g.deinit();
    g.vision.revealAll();
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    g.update(.{ .use_item = true }, area);
    var faded_in = false;
    var held = false;
    for (0..sim_time.ticksOf(duration)) |_| {
        const rig = @import("figure_pose.zig").heroRig(&g, area);
        @import("hero.zig").dress(&rig, false, &mesh);
        try testing.expect(!mesh.out_of_memory);
        if (rig.flask) |item| {
            try testing.expect(g.firebombs.len == 0);
            if (item.opacity < 1) faded_in = true else held = true;
        }
        g.update(.{}, area);
    }
    try testing.expect(faded_in and held);
    const b = &g.firebombs.slice()[0];
    try testing.expect(b.pose(0) == null);
    var actors = @import("art.zig").Actors.init(&g, area);
    defer actors.deinit();
    var lights = @import("lighting_lights.zig").PlacedLights{};
    defer lights.deinit();
    lights.gather(&g, &actors, null, &.{}, area, false);
    try testing.expectEqual(1, lights.glows.len);
    const full = lights.glows.constSlice()[0].at.w;
    b.burst = 0.045;
    actors.prepare(&g, .{}, area);
    const shown = actors.firebombs[0].?;
    try testing.expect(shown.opacity > 0 and shown.opacity < 1);
    shown.append(mesh.start());
    _ = try fixture.expectMeshFits(&mesh, .{ .center = b.center, .radius = 0.26 }, 200);
    for (mesh.vertices.items) |vertex| {
        try testing.expectEqual(calc.toByte(shown.opacity), vertex.c.a);
        try testing.expectEqual(paper.shadowAnchor(shown.opacity), vertex.anchor);
    }
    lights.gather(&g, &actors, null, &.{}, area, false);
    try testing.expectEqual(2, lights.glows.len);
    try testing.expectApproxEqAbs(full * shown.opacity, lights.glows.constSlice()[0].at.w, 0.001);
    b.burst = 0.12;
    actors.prepare(&g, .{}, area);
    try testing.expect(actors.firebombs[0] == null and actors.blasts.items.len == 1);
}

test "a Pitch Jar spends one on release and breaks into flammable ground" {
    const area = try fixture.arenaWith(&.{});
    defer area.destroy();
    var g = carrying(area, .pitch_jar);
    defer g.deinit();
    const b = try thrown(&g, area);
    try testing.expectEqual(0, g.traveler.beltCount(.pitch_jar));
    for (0..sim_time.ticksOf(2)) |_| {
        if (b.burst != null) break;
        advance(&g, area, true);
    }
    try testing.expectEqual(1, g.pitch.len);
    try testing.expect(!g.pitch.constSlice()[0].lit);
    try testing.expectEqual(0, g.gas[0].remaining);
    try testing.expect(calc.distXZ(b.center, g.pitch.constSlice()[0].pos) < 0.01);
}
