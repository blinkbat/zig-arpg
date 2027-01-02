const std = @import("std");
const builtin = @import("builtin");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const foes = @import("foe.zig");
const foe_ai = @import("foe_ai.zig");
const tick = @import("sim_time.zig").tick;
const Foe = foes.Foe;
const V = @import("raylib").Vector3;

// Off only where a test compares both ways of ticking.
pub var enabled = true;

pub const Rest = struct {
    epoch: u32 = 0,
    settled: bool = false,
    waits: bool = false,
    hp: u16 = 0,
    pos: V = calc.zero,
    range: f32 = 0,
    digest: if (builtin.is_test) u64 else void = if (builtin.is_test) 0 else {},

    fn undisturbed(r: *const Rest, f: *const Foe) bool {
        return f.state == .idle and f.hp == r.hp and
            f.pos.x == r.pos.x and f.pos.y == r.pos.y and f.pos.z == r.pos.z and
            f.velocity.x == 0 and f.velocity.y == 0 and f.velocity.z == 0 and
            f.flash == 0 and f.pressure == 0;
    }
};

pub const Watch = struct {
    epoch: u32 = 1,
    ground: u64 = 0,
    layout: u64 = 0,
    night: bool = false,

    pub fn note(w: *Watch, area: *const arena.Arena, night: bool) void {
        const ground = area.groundMap().serial;
        const layout = area.layout_serial;
        if (w.ground == ground and w.layout == layout and w.night == night) return;
        w.* = .{ .epoch = w.epoch +% 1, .ground = ground, .layout = layout, .night = night };
        if (w.epoch == 0) w.epoch = 1;
    }

    pub fn settled(w: *const Watch, f: *const Foe) bool {
        if (!enabled or f.rest.epoch != w.epoch or !f.rest.undisturbed(f)) return false;
        if (builtin.is_test and !f.rest.settled and f.rest.digest != digest(f)) @panic("a resting foe changed without waking");
        return true;
    }

    pub fn resting(w: *const Watch, f: *const Foe, hero: V) bool {
        if (!w.settled(f) or f.rest.settled) return false;
        if (calc.distSquaredXZ(f.pos, hero) <= f.rest.range * f.rest.range) return false;
        if (f.rest.waits and f.wander.wait <= tick) return false;
        return true;
    }
};

// Kinds whose idle tick draws random numbers, follows the clock or watches its company.
fn restless(f: *const Foe) bool {
    return switch (f.behavior()) {
        .regal_slime, .mother_lantern, .split_morel, .corruptor, .fungal_warden, .fungal_shambler, .bandit_lord, .bandit_cutthroat, .bandit_crossbowman => true,
        .pib, .slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .larva, .great_twinned_toad, .sporeling, .skeleton_warrior, .fire_imp, .mimic, .fungal_devourer, .quayside_scavenger, .fungal_oaf, .fungal_ravager => false,
    };
}

fn rangeOf(f: *const Foe) f32 {
    return foe_ai.leash_radius + calc.distXZ(f.pos, f.home) + arena.touch_eps;
}

fn mayRest(f: *const Foe, hero: V, area: *const arena.Arena) bool {
    if (!enabled or f.state != .idle or f.hp == 0 or f.wander.active() or f.hatch > 0 or restless(f)) return false;
    const range = rangeOf(f);
    return calc.distSquaredXZ(f.pos, hero) > range * range and !area.bridgeNear(f.pos, f.contactReach());
}

pub const Trial = struct {
    before: ?*Foe = null,

    fn of(f: *const Foe, copy: *Foe) Trial {
        copy.* = f.*;
        return .{ .before = copy };
    }

    pub fn settling(f: *Foe, copy: *Foe, hero: V, area: *const arena.Arena) Trial {
        f.rest = .{};
        return if (mayRest(f, hero, area)) .of(f, copy) else .{};
    }

    pub fn settledBy(t: *const Trial, f: *Foe, watch: *const Watch) void {
        const before = t.before orelse return;
        if (!same(before, f)) return;
        f.rest = .{ .epoch = watch.epoch, .settled = true, .hp = f.hp, .pos = f.pos, .range = rangeOf(f) };
    }

    pub fn turning(f: *Foe, copy: *Foe, hero: V, watch: *const Watch) Trial {
        const ready = watch.settled(f) and f.rest.settled and calc.distSquaredXZ(f.pos, hero) > f.rest.range * f.rest.range;
        if (!ready) f.rest = .{};
        return if (ready) .of(f, copy) else .{};
    }

    pub fn restedBy(t: *const Trial, f: *Foe, alone: bool) void {
        const before = t.before orelse return;
        const waits = before.wander.wait != f.wander.wait;
        before.wander.wait = f.wander.wait;
        if (!alone or !same(before, f)) {
            f.rest = .{};
            return;
        }
        f.rest.settled = false;
        f.rest.waits = waits;
        if (builtin.is_test) f.rest.digest = digest(f);
    }
};

fn same(before: *const Foe, after: *const Foe) bool {
    return std.mem.eql(u8, std.mem.asBytes(before), std.mem.asBytes(after));
}

fn digest(f: *const Foe) u64 {
    var still = f.*;
    still.wander.wait = 0;
    still.pitch_ticks = 0;
    still.rest = undefined;
    @memset(std.mem.asBytes(&still.rest), 0);
    return std.hash.Wyhash.hash(0, std.mem.asBytes(&still));
}

test "foes at rest reach the same state on every tick as foes that take whole turns" {
    const map_bundle = @import("map_bundle.zig");
    const large_worlds = @import("large_worlds.zig");
    const replay = @import("replay.zig");
    inline for (.{ map_bundle.fixture_map, map_bundle.centipede_fixture }) |name| {
        var source = try map_bundle.loadBundled(name);
        defer source.deinit();
        var map = try large_worlds.surround(&source, 3 * source.floor_w, .filled);
        defer map.deinit();
        var traces: [2][720]u64 = undefined;
        defer enabled = true;
        for (&traces, [_]bool{ false, true }) |*trace, on| {
            enabled = on;
            try replay.record(&map, 1, trace);
        }
        for (traces[0], traces[1], 0..) |whole, rested, t| if (whole != rested) {
            std.debug.print("{s} diverged on tick {d}\n", .{ name, t });
            return error.RestChangedTheGame;
        };
    }
}

test "a distant foe comes to rest and wakes for damage, a neighbor and the hero" {
    const game = @import("game.zig");
    const game_foes = @import("game_foes.zig");
    const v = V.init;
    var map = @import("world.zig").World{ .floor_w = 96, .floor_d = 96 };
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.holdFoes(2);
    g.pos = v(-40, 0, 0);
    const f = &g.foes[1];
    const Case = enum { hurt, neighbor, hero };
    for (std.enums.values(Case)) |case| {
        f.* = .spawn(.golem, v(10, 0, 0));
        f.ai = .idle_neutral;
        g.foes[0].hp = 0;
        g.pos = v(-40, 0, 0);
        for (0..600) |_| g.update(.{}, area);
        try std.testing.expect(g.foe_watch.resting(f, g.pos));
        f.pitch_ticks = 2;
        for (0..2) |_| g.update(.{}, area);
        try std.testing.expectEqual(0, f.pitch_ticks);
        try std.testing.expect(g.foe_watch.resting(f, g.pos));
        const at = f.pos;
        switch (case) {
            .hurt => _ = game_foes.hurtFoeFrom(&g, 1, 5, null, v(9, 0, 0), true, area),
            .neighbor => g.foes[0] = .spawn(.golem, f.pos.add(v(0.3, 0, 0))),
            .hero => g.pos = f.pos.add(v(0.3, 0, 0)),
        }
        g.update(.{}, area);
        try std.testing.expect(!g.foe_watch.resting(f, g.pos));
        if (case != .hurt) try std.testing.expect(!std.meta.eql(at, f.pos));
    }
}

const Witness = struct {
    states: [watched]u64 = undefined,
    rested: usize = 0,
    woken: [stirs.len]usize = @splat(0),

    fn resting(g: *const @import("game.zig").Game) usize {
        var count: usize = 0;
        for (g.foes) |*f| count += @intFromBool(g.foe_watch.resting(f, g.pos));
        return count;
    }
};

const Stir = enum { graze, poison, bolt, blast, slay, summon, hero, props, boulders, gate, ground, night, copy };
const stirs = std.enums.values(Stir);
const watched = 2 * stirs.len * stir_ticks;
const stir_ticks = 72;
const spell = 5 * stir_ticks;

fn witness(source: *const @import("world.zig").World) !Witness {
    const driver = @import("driver.zig");
    const replay = @import("replay.zig");
    const vision = @import("vision.zig");
    var map = try source.clone();
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = driver.freshGame(vision.noon, area);
    defer g.deinit();
    replay.seedGame(&g, area, 5);
    var prng = std.Random.DefaultPrng.init(23);
    const random = prng.random();
    var spawns = std.ArrayList(arena.Spawn).init(std.testing.allocator);
    defer spawns.deinit();
    try spawns.appendSlice(area.spawns());
    for (std.enums.values(foes.FoeKind)) |kind| for (std.enums.values(@import("foe_kind.zig").AI)) |ai| {
        const side = random.float(f32) * std.math.tau;
        const away = 30 + random.float(f32) * 60;
        const at = area.nearestGround(calc.offsetXZ(g.pos, V.init(@cos(side), 0, @sin(side)), away)) orelse continue;
        try spawns.append(.{ .kind = kind, .pos = at, .ai = ai });
    };
    g.placeFoes(spawns.items, area);
    var seen = Witness{};
    const camp = g.pos;
    var stir: usize = 0;
    var night = false;
    for (0..watched) |t| {
        g.traveler.hp = std.math.maxInt(u16);
        if (t / spell % 2 == 1) {
            const heading = calc.heading(@floatFromInt(t / spell), 0);
            const walked = calc.offsetXZ(camp, heading, @as(f32, @floatFromInt(t % spell)) * 0.2);
            if (area.nearestGround(walked)) |at| g.pos = at;
        } else if (t % spell == 0) g.pos = camp;
        if (t % stir_ticks == stir_ticks - 1) {
            const cause = stirs[stir % stirs.len];
            stir += 1;
            const targets: usize = switch (cause) {
                .graze, .poison, .bolt, .blast, .slay, .summon => 4,
                .hero, .props, .boulders, .gate, .ground, .night, .copy => 1,
            };
            for (0..targets) |_| {
                const i = quietFoe(&g, random) orelse return error.EveryFoeIsBusy;
                seen.woken[@intFromEnum(cause)] += if (targets == 1) Witness.resting(&g) else @intFromBool(g.foe_watch.resting(&g.foes[i], g.pos));
                try disturb(cause, &g, i, random, &map, area, &night);
            }
        }
        g.vision.setPhase(if (night) vision.midnight else vision.noon, null);
        g.update(.{}, area);
        g.vision.reveal(g.pos, area);
        seen.rested += Witness.resting(&g);
        seen.states[t] = replay.fingerprint(&g, area);
    }
    return seen;
}

fn quietFoe(g: *const @import("game.zig").Game, random: std.Random) ?usize {
    const first = random.uintLessThan(usize, g.foes.len);
    for (0..g.foes.len) |n| {
        const i = (first + n) % g.foes.len;
        const f = &g.foes[i];
        if (f.hp != 0 and f.state == .idle and !f.wander.active() and !restless(f) and calc.distXZ(f.pos, g.pos) > 1.5 * foe_ai.leash_radius) return i;
    }
    return null;
}

fn disturb(cause: Stir, g: *@import("game.zig").Game, i: usize, random: std.Random, map: *@import("world.zig").World, area: *arena.Arena, night: *bool) !void {
    const game_attack = @import("game_attack.zig");
    const game_foes = @import("game_foes.zig");
    const terrain = @import("terrain.zig");
    const f = &g.foes[i];
    const beside = f.pos.add(V.init(0.4, 0, 0.1));
    switch (cause) {
        .graze => _ = game_foes.hurtFoeFrom(g, i, 0, null, beside, false, area),
        .poison => game_attack.landWeaponHit(g, i, .{ .buildup = random.enumValue(@import("ailments.zig").WeaponAilments.Kind), .stun = 0.1, .knockback = 1, .spray = 0, .spray_power = 0, .stain = 0 }, 1, .{ .pos = f.pos, .radius = 0.3 }, V.init(1, 0, 0), .hit, area),
        .bolt => g.firebolts.append(.{ .flight = .{ .tip = @import("combat.zig").torso(f.pos).add(V.init(2, 0, 0)), .dir = V.init(-1, 0, 0) }, .damage = 2 }) catch {},
        .blast => @import("game_surroundings.zig").hurtFoesIn(g, .{ .blast = .{ .at = beside } }, 1, area),
        .slay => game_foes.defeat(g, f, area),
        .summon => if (game_foes.vacantSlot(g, f, area)) |slot| game_foes.fillSlot(g, slot, .spawn(.larva, beside)),
        .props => {
            for (area.loaded_layout.fragile.slice()) |*prop| {
                if (calc.distSquaredXZ(V.init(prop.box.x, 0, prop.box.z), f.pos) < 40 * 40) prop.broken = !prop.broken;
            }
            area.updateBreakableCollision();
        },
        .boulders => {
            for (area.loaded_layout.drop_boulders.slice()) |*boulder| {
                boulder.age = if (boulder.drops and boulder.age == null) 0 else null;
                boulder.drops = true;
            }
            area.updateBreakableCollision();
        },
        .gate => for (area.gates(), 0..) |*gate, n| {
            if (gate.iron and gate.lift == null) return area.openGate(n);
        },
        .ground => {
            terrain.paint(map, f.pos.x - 3, f.pos.x + 3, f.pos.z - 3, f.pos.z + 3, map.terrain.levels.at(terrain.cellAt(f.pos.x, f.pos.z).?) + 1);
            try area.load(map);
        },
        .night => night.* = !night.*,
        .copy => {
            const copied = try g.clone();
            g.deinit();
            g.* = copied;
        },
        .hero => g.pos = area.nearestGround(beside) orelse g.pos,
    }
}

test "the game and every foe hold the same state on every tick with and without rest, whatever disturbs them" {
    const map_bundle = @import("map_bundle.zig");
    var map = try map_bundle.loadBundled(map_bundle.startingName() orelse map_bundle.fixture_map);
    defer map.deinit();
    defer enabled = true;
    enabled = false;
    const whole = try witness(&map);
    enabled = true;
    const rested = try witness(&map);
    for (&whole.states, &rested.states, 0..) |a, b, t| if (a != b) {
        std.debug.print("diverged on tick {d}\n", .{t});
        return error.RestChangedTheGame;
    };
    try std.testing.expectEqual(0, whole.rested);
    try std.testing.expect(rested.rested > watched);
    for (rested.woken, stirs) |asleep, stir| if (asleep == 0) {
        std.debug.print("nothing rested before {s}\n", .{@tagName(stir)});
        return error.StirUntested;
    };
}
