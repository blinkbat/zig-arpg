const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const driver = @import("driver.zig");
const fx = @import("fx.zig");
const hero_action = @import("hero_action.zig");
const sim = @import("game.zig");
const sim_time = @import("sim_time.zig");
const vision = @import("vision.zig");
const Flags = @import("list.zig").Flags;
const world = @import("world.zig");
const progression = @import("progression.zig");
const foe_model = @import("foe.zig");
const foe_kind = @import("foe_kind.zig");
const foe_rest = @import("foe_rest.zig");

const V = @import("raylib").Vector3;
const v = V.init;

const Input = hero_action.Input;
const Item = progression.Item;
const visit_ticks = sim_time.ticksOf(4);
const intent_ticks = sim_time.ticksOf(0.3);

fn leaves(value: anytype) u64 {
    if (@TypeOf(value.*) == sim.FoeTrail and value.len == 0) return comptime hashLeaves(&sim.FoeTrail{});
    return hashLeaves(value);
}

fn matchesEmpty(value: anytype, comptime empty: @TypeOf(value.*)) bool {
    const T = @TypeOf(value.*);
    if (T == foe_rest.Rest) return true;
    switch (@typeInfo(T)) {
        .float => {
            const Bits = std.meta.Int(.unsigned, @bitSizeOf(T));
            return @as(Bits, @bitCast(value.*)) == @as(Bits, @bitCast(empty));
        },
        .optional => return if (empty) |payload| value.* != null and matchesEmpty(&value.*.?, payload) else value.* == null,
        .array => |a| {
            if (comptime std.meta.hasUniqueRepresentation(T)) return std.mem.eql(a.child, value, &empty);
            inline for (0..a.len) |i| if (!matchesEmpty(&value[i], empty[i])) return false;
        },
        .@"struct" => |s| {
            if (@hasDecl(T, "constSlice")) {
                comptime std.debug.assert(empty.len == 0);
                return value.len == 0;
            }
            inline for (s.fields) |field| if (!field.is_comptime and !matchesEmpty(&@field(value, field.name), @field(empty, field.name))) return false;
        },
        .int, .bool, .@"enum" => return value.* == empty,
        else => @compileError("Unhandled empty replay field " ++ @typeName(T)),
    }
    return true;
}

test "empty foe replay digest retains signed zero, stale state and pending pursuit" {
    var foe = foe_model.empty_slot;
    const empty = hashLeaves(&foe_model.empty_slot);
    try std.testing.expect(matchesEmpty(&foe, foe_model.empty_slot));
    try std.testing.expectEqual(hashLeaves(&foe), empty);
    for (0..4) |i| {
        foe = foe_model.empty_slot;
        switch (i) {
            0 => foe.timer = -0.0,
            1 => foe.slain = 0,
            2 => foe.fitting.cuts[0] = 0,
            3 => foe.pursuit.points.appendAssumeCapacity(.{ 0, 0 }),
            else => unreachable,
        }
        try std.testing.expect(!matchesEmpty(&foe, foe_model.empty_slot));
        try std.testing.expect(leaves(&foe) != empty);
        const pair = [_]foe_model.Foe{ foe_model.empty_slot, foe };
        var full = std.hash.Wyhash.init(pair.len);
        for (&pair) |*item| full.update(std.mem.asBytes(&hashLeaves(item)));
        try std.testing.expectEqual(full.final(), elements(&pair));
    }
}

fn hashLeaves(value: anytype) u64 {
    var hash = std.hash.Wyhash.init(0);
    appendLeaves(&hash, value);
    return hash.final();
}

fn appendLeaves(hash: *std.hash.Wyhash, value: anytype) void {
    const T = @TypeOf(value.*);
    if (T == vision.Vision) {
        inline for (vision.Vision.sight_fields) |name| appendLeaves(hash, &@field(value, name));
        return;
    }
    if (T == Flags) return appendLeaves(hash, &value.words());
    if (T == foe_rest.Rest or T == foe_rest.Watch or T == @import("game_surroundings.zig").Spray) return;
    if (T == sim.FoeTrail) {
        hash.update(std.mem.asBytes(&@as(u64, value.len)));
        for (1..value.len + 1) |ticks_back| appendLeaves(hash, &value.sample(ticks_back));
        return;
    }
    switch (@typeInfo(T)) {
        .void => {},
        .bool, .float, .@"enum" => hash.update(std.mem.asBytes(value)),
        .int => |i| {
            const Storage = std.meta.Int(i.signedness, @sizeOf(T) * 8);
            hash.update(std.mem.asBytes(&@as(Storage, value.*)));
        },
        .optional => {
            hash.update(&.{@intFromBool(value.* != null)});
            if (value.*) |*payload| appendLeaves(hash, payload);
        },
        .array => hash.update(std.mem.asBytes(&elements(value))),
        .pointer => |p| if (p.size == .slice)
            hash.update(std.mem.asBytes(&elements(value.*)))
        else if (T == *const @import("projectile.zig").BowShot or T == *const @import("map_script.zig").Line or T == *const @import("notes.zig").Text)
            appendLeaves(hash, value.*)
        else if (T != *const world.World)
            @compileError("No fingerprint for " ++ @typeName(T)),
        .@"union" => switch (value.*) {
            inline else => |*payload, tag| {
                hash.update(std.mem.asBytes(&@as(u64, @intFromEnum(tag))));
                appendLeaves(hash, payload);
            },
        },
        .@"struct" => |s| {
            if (@hasDecl(T, "constSlice")) return hash.update(std.mem.asBytes(&elements(value.constSlice())));
            if (s.layout == .@"packed") return appendLeaves(hash, &@as(s.backing_integer.?, @bitCast(value.*)));
            inline for (s.fields) |field| if (!field.is_comptime) {
                appendLeaves(hash, &@field(value, field.name));
            };
        },
        else => @compileError("No fingerprint for " ++ @typeName(T)),
    }
}

fn elements(items: anytype) u64 {
    if (@typeInfo(@TypeOf(items)).pointer.size == .slice and std.meta.hasUniqueRepresentation(std.meta.Elem(@TypeOf(items)))) {
        return std.hash.Wyhash.hash(items.len, std.mem.sliceAsBytes(items));
    }
    if (@typeInfo(@TypeOf(items)).pointer.size == .one) {
        const T = @TypeOf(items.*);
        if (T == @FieldType(foe_model.Foe, "recharge") or
            T == @FieldType(@FieldType(sim.Traveler, "evergreen"), "ends") or
            T == @FieldType(@FieldType(foe_model.Foe, "poise"), "ends"))
        {
            if (std.mem.allEqual(u8, std.mem.asBytes(items), 0)) return comptime blk: {
                @setEvalBranchQuota(100000);
                break :blk digestItems(&@as(T, @splat(0)));
            };
        } else if (T == @FieldType(@FieldType(foe_model.Foe, "fitting"), "cuts")) {
            if (std.mem.allEqual(?u8, items, null)) return comptime digestItems(&@as(T, @splat(null)));
        }
    }
    return digestItems(items);
}

const cached_effects = .{ @import("ailments.zig").GasCloud, fx.Stain, fx.Particle, fx.Ripple, fx.Belch };

fn digestItems(items: anytype) u64 {
    var hash = std.hash.Wyhash.init(items.len);
    const T = std.meta.Elem(@TypeOf(items));
    const effects = comptime for (cached_effects) |Effect| {
        if (T == Effect) break true;
    } else false;
    const empty = if (T == foe_model.Foe) hashLeaves(&foe_model.empty_slot) else if (effects) hashLeaves(&T{}) else 0;
    for (items) |*item| {
        const unused = if (T == foe_model.Foe) item.hp == 0 and matchesEmpty(item, foe_model.empty_slot) else effects and matchesEmpty(item, T{});
        const digest = if (unused) empty else leaves(item);
        hash.update(std.mem.asBytes(&digest));
    }
    return hash.final();
}

pub fn fingerprint(g: *const sim.Game, area: *arena.Arena) u64 {
    const gates: []const arena.Gate = area.gates();
    const bridges = area.bridges();
    const boulders = area.dropBoulders();
    const kegs = area.kegs();
    const ladders = area.groundMap().ladders.constSlice();
    const plants = area.loaded_layout.plants.items;
    const plant_state = if (plants.len == 0) elements(plants) else leaves(&.{ plants, area.loaded_layout.plant_time });
    return std.hash.Wyhash.hash(0, std.mem.asBytes(&[_]u64{ leaves(g), elements(gates), elements(bridges), elements(boulders), elements(kegs), elements(area.fragile()), plant_state, elements(ladders), elements(area.braziers()) }));
}

test "replay fingerprints preserve the 33rd loot bit and ignore integer padding" {
    const Mask = std.StaticBitSet(33);
    var seen = Mask.initEmpty();
    const empty = leaves(&seen);
    seen.set(32);
    const high = leaves(&seen);
    try std.testing.expect(empty != high);
    const bytes = std.mem.asBytes(&seen);
    const padding = if (@import("builtin").target.cpu.arch.endian() == .little) bytes.len - 1 else 0;
    bytes[padding] = 0xff;
    try std.testing.expectEqual(high, leaves(&seen));
}

test "replay fingerprints ignore cached waterfall geometry but track the spray random stream" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    const before = fingerprint(&g, area);
    g.spray.serial = 42;
    g.spray.edges.set(3);
    try std.testing.expectEqual(before, fingerprint(&g, area));
    _ = g.bubble_stir.random().float(f32);
    try std.testing.expect(before != fingerprint(&g, area));
}

test "replay fingerprints read which foes wait, not how their storage grew" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    const none = fingerprint(&g, area);
    g.pending_foes.set(300);
    const waiting = fingerprint(&g, area);
    try std.testing.expect(none != waiting);
    var copy = try g.clone();
    defer copy.deinit();
    try std.testing.expectEqual(waiting, fingerprint(&copy, area));
    g.pending_foes.unset(300);
    try std.testing.expectEqual(none, fingerprint(&g, area));
}

test "replay fingerprints track plant recovery without moving the player" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .bush, .x = 0, .z = 1.25 });
    const area = try @import("game_fixture.zig").loadedArena(&map);
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    @import("game_props.zig").blast(&g.fx, area, calc.zero, 2);
    const cooldown = area.loaded_layout.plants.items[0].ready_at;
    try std.testing.expect(cooldown > 0);
    const hit = fingerprint(&g, area);
    area.advanceProps(cooldown);
    try std.testing.expect(hit != fingerprint(&g, area));
}

test "cached empty trails, cooldowns and fittings retain the full replay digest" {
    var trail = sim.FoeTrail{ .next = 1 };
    try std.testing.expectEqual(hashLeaves(&trail), leaves(&trail));
    var foe = foe_model.Foe.spawn(.pib, v(0, 0, 0));
    const empty = elements(&foe.recharge);
    try std.testing.expectEqual(digestItems(&foe.recharge), empty);
    try std.testing.expectEqual(digestItems(&foe.fitting.cuts), elements(&foe.fitting.cuts));
    foe.recharge[0] = -0.0;
    foe.fitting.cuts[0] = 0;
    try std.testing.expect(empty != elements(&foe.recharge));
    try std.testing.expectEqual(digestItems(&foe.recharge), elements(&foe.recharge));
    try std.testing.expectEqual(digestItems(&foe.fitting.cuts), elements(&foe.fitting.cuts));
}

test "cached replay effects and recovery preserve stale fields and signed zero" {
    inline for (cached_effects) |T| {
        var effects = [_]T{ .{}, .{} };
        const empty = elements(&effects);
        for ([_]f32{ 0, -0.0, 2 }, 0..) |x, i| {
            effects[1].pos.x = x;
            var full = std.hash.Wyhash.init(effects.len);
            for (&effects) |*effect| full.update(std.mem.asBytes(&hashLeaves(effect)));
            try std.testing.expectEqual(full.final(), elements(&effects));
            if (i != 0) try std.testing.expect(elements(&effects) != empty);
        }
    }
    var traveler = sim.Traveler{};
    inline for (.{ &traveler.evergreen.ends, &traveler.poise.ends }) |ends| {
        try std.testing.expectEqual(digestItems(ends), elements(ends));
        ends[ends.len - 1] = 1;
        try std.testing.expectEqual(digestItems(ends), elements(ends));
    }
}

test "replay fingerprints track both extinguishing a fire and its fading heat" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .brazier, .x = 0, .z = -3 });
    const area = try @import("game_fixture.zig").loadedArena(&map);
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    const lit = fingerprint(&g, area);
    area.setBurning(0, false);
    const extinguished = fingerprint(&g, area);
    try std.testing.expect(lit != extinguished);
    area.advanceFires(sim_time.tick);
    try std.testing.expect(extinguished != fingerprint(&g, area));
}

test "replay fingerprints track a ladder dropping without moving the player" {
    var map = world.World{};
    defer map.deinit();
    const fixture = @import("game_fixture.zig");
    _ = try fixture.ladderCliff(&map, true);
    const area = try fixture.loadedArena(&map);
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    const raised = fingerprint(&g, area);
    area.dropLadder(0);
    const falling = fingerprint(&g, area);
    try std.testing.expect(raised != falling);
    _ = area.advanceLadders(area.groundMap().ladders.constSlice()[0].dropTime());
    try std.testing.expect(falling != fingerprint(&g, area));
}

test "replay fingerprints distinguish swapped fields and preserve grouping in traversal order" {
    const flat = v(1, 2, 3);
    const grouped: struct { x: f32, rest: struct { y: f32, z: f32 } } = .{ .x = flat.x, .rest = .{ .y = flat.y, .z = flat.z } };
    const swapped = v(flat.z, flat.y, flat.x);
    try std.testing.expectEqual(leaves(&flat), leaves(&grouped));
    try std.testing.expect(leaves(&flat) != leaves(&swapped));
}

test "replay fingerprints include bow settings and sight independently of fog pixels" {
    var arrow = @import("projectile.zig").Arrow{ .shot = &hero_action.quick_shot, .flight = .{ .tip = calc.zero, .dir = arena.facingOf(0) } };
    const quick = leaves(&arrow);
    var copy = hero_action.quick_shot;
    arrow.shot = &copy;
    try std.testing.expectEqual(quick, leaves(&arrow));
    copy.speed += 1;
    try std.testing.expect(quick != leaves(&arrow));

    var sight = vision.Vision{};
    const normal = leaves(&sight);
    sight.reach = vision.blind_radius;
    try std.testing.expect(normal != leaves(&sight));
    const limited = leaves(&sight);
    sight.everything = true;
    try std.testing.expect(limited != leaves(&sight));
}

const Player = struct {
    random: std.Random,
    held: Input = .{},

    const presses = [_]Input.Field{.attack} ** 8 ++ [_]Input.Field{.heavy} ** 4 ++ [_]Input.Field{.roll} ** 3 ++
        [_]Input.Field{ .parry, .cycle_target, .flick_target, .use_item, .interact, .cycle_item, .first_item } ++ Input.toggled_presses;

    comptime {
        var covered = std.EnumSet(Input.Field).initMany(&presses);
        covered.insert(.guard_pressed);
        for (Input.latched_presses) |field| std.debug.assert(covered.contains(field));
        for (Input.combat_presses) |press| std.debug.assert(covered.contains(press.field));
    }

    fn input(p: *Player, tick: usize) Input {
        const r = p.random;
        const was_guarding = p.held.guard;
        if (tick % intent_ticks == 0) {
            p.held = .{
                .move = p.direction(0.3),
                .aim = p.direction(0.5),
                .run = r.boolean(),
                .guard = r.uintLessThan(u8, 4) == 0,
                .heavy_held = r.boolean(),
            };
        }
        var in = p.held;
        in.guard_pressed = in.guard and !was_guarding;
        if (tick % (intent_ticks / 2) != 0) return in;
        switch (presses[r.uintLessThan(u8, presses.len)]) {
            .cycle_target => in.cycle_target = if (r.boolean()) 1 else -1,
            .flick_target => in.flick_target = p.direction(0),
            inline else => |field| {
                if (comptime @FieldType(Input, @tagName(field)) != bool) unreachable;
                @field(in, @tagName(field)) = true;
            },
        }
        return in;
    }

    fn direction(p: *Player, idle: f32) V {
        if (p.random.float(f32) < idle) return calc.zero;
        return calc.randomHeading(p.random);
    }
};

test "replay exercises part switching, belt controls and the rising edge of guard" {
    var prng = std.Random.DefaultPrng.init(1);
    var player = Player{ .random = prng.random() };
    var latched = std.EnumSet(Input.Field).initEmpty();
    var switched = false;
    var previous = false;
    for (0..visit_ticks * 6) |tick| {
        const in = player.input(tick);
        try std.testing.expectEqual(in.guard and !previous, in.guard_pressed);
        inline for (Input.latched_presses) |field| {
            if (@field(in, @tagName(field))) latched.insert(field);
        }
        switched = switched or in.switch_part;
        previous = in.guard;
    }
    for (Input.latched_presses) |field| try std.testing.expect(latched.contains(field));
    try std.testing.expect(switched);
}

pub fn seedGame(g: *sim.Game, area: *const arena.Arena, seed: u64) void {
    if (!area.underground()) g.weather = .forArea(area, @truncate(seed));
    g.drop_luck = std.Random.DefaultPrng.init(seed);
}

// Generated input checks repeatability, never balance.
pub fn record(map: *const world.World, seed: u64, trace: []u64) !void {
    const area = try arena.Arena.playable(map, null);
    defer area.destroy();
    var phase = driver.startPhase(driver.new_game_phase, area);
    var g = driver.freshGame(phase, area);
    defer g.deinit();
    seedGame(&g, area, seed);
    var prng = std.Random.DefaultPrng.init(seed);
    var player = Player{ .random = prng.random() };
    var d = driver.Driver{};
    var visited: usize = 0;
    for (trace, 0..) |*mark, tick| {
        if (tick % visit_ticks == 0) {
            g.leaveCrystal();
            if (g.readyToRise()) driver.rise(&g, phase, area);
            visited = visitFoe(&g, visited, area);
            var loadout = g.traveler.loadout;
            for ([_]@TypeOf(&loadout.right){ &loadout.right, &loadout.left }) |hand| for (hand) |*item| {
                item.* = player.random.enumValue(Item);
            };
            g.editLoadout(loadout);
            g.traveler.memorized = player.random.enumValue(progression.Spell);
            g.traveler.arrows = hero_action.starting_arrows;
        }
        g.cave_request = null;
        inline for (std.meta.fields(@TypeOf(g.traveler.tips))) |tip| @field(g.traveler.tips, tip.name).active = false;
        d.run(&g, &phase, sim_time.tick, player.input(tick), false, null, area);
        mark.* = fingerprint(&g, area);
    }
}

fn visitFoe(g: *sim.Game, after: usize, area: *arena.Arena) usize {
    if (g.state != .playing) return after;
    for (1..g.foes.len + 1) |step| {
        const i = (after + step) % g.foes.len;
        const foe = &g.foes[i];
        if (foe.hp == 0) continue;
        if (area.nearestGround(calc.offsetXZ(foe.pos, foe.face, 1.6))) |ground| {
            g.pos = ground;
            g.climb = null;
            g.hook = null;
            return i;
        }
    }
    return after;
}

fn expectSameReplay(name: []const u8, first: []const u64, second: []const u64) !void {
    for (first, second, 0..) |a, b, tick| if (a != b) {
        std.debug.print("{s} diverged on tick {d}\n", .{ name, tick });
        return error.ReplayDiverged;
    };
    try std.testing.expect(first[0] != first[first.len - 1]);
}

test "the same inputs replay to the same state on every tick" {
    inline for (.{ map_bundle.fixture_map, map_bundle.centipede_fixture, map_bundle.lantern_fixture }) |name| {
        var map = try map_bundle.loadBundled(name);
        defer map.deinit();
        var traces: [2][6 * visit_ticks]u64 = undefined;
        for (&traces) |*trace| try record(&map, 1, trace);
        try expectSameReplay(name, &traces[0], &traces[1]);
    }
}

fn foeEncounter(kind: foe_kind.Kind, distance: f32, combat_seed: ?u64, area: *arena.Arena) sim.Game {
    var g = @import("game_fixture.zig").loneFoe(kind, distance, area);
    seedGame(&g, area, 1);
    if (combat_seed) |seed| g.luck = std.Random.DefaultPrng.init(seed);
    g.traveler.tips.skipPausing();
    return g;
}

test "foe attacks replay to the same state on every tick" {
    const imp = @import("fire_imp.zig");
    const SporelingResult = enum { bonk, trip, landing };
    const Duel = struct {
        name: []const u8,
        kind: foe_kind.Kind,
        distance: f32,
        seed: ?u64 = null,
        expected: ?SporelingResult = null,
    };
    var moves = std.EnumSet(imp.Move){};
    for ([_]Duel{
        .{ .name = "imp_claw", .kind = .fire_imp, .distance = 1.25 },
        .{ .name = "imp_breath", .kind = .fire_imp, .distance = 3.4 },
        .{ .name = "imp_throw", .kind = .fire_imp, .distance = 7.1 },
        .{ .name = "sporeling_bonk", .kind = .sporeling, .distance = 1.1, .expected = .bonk },
        .{ .name = "sporeling_trip", .kind = .sporeling, .distance = 3, .expected = .trip },
        .{ .name = "sporeling_leap", .kind = .sporeling, .distance = 3, .seed = 1, .expected = .landing },
        .{ .name = "skeleton_warrior", .kind = .skeleton_warrior, .distance = 1.25 },
    }) |duel| {
        var traces: [2][visit_ticks]u64 = undefined;
        for (&traces) |*trace| {
            const area = try arena.testArena();
            defer area.destroy();
            var g = foeEncounter(duel.kind, duel.distance, duel.seed, area);
            defer g.deinit();
            var attacked = false;
            var first: ?SporelingResult = null;
            for (trace) |*mark| {
                g.update(.{}, area);
                const foe = &g.foes[0];
                if (foe.state == .windup) {
                    attacked = true;
                    if (foe.kind == .fire_imp) moves.insert(foe.currentMove(imp.Move));
                }
                if (foe.kind == .sporeling and first == null) first = switch (foe.state) {
                    .fallen => .trip,
                    .recover => if (@import("sporeling.zig").leaping(foe)) .landing else .bonk,
                    else => null,
                };
                mark.* = fingerprint(&g, area);
            }
            try std.testing.expect(attacked);
            try std.testing.expectEqual(duel.expected, first);
        }
        try expectSameReplay(duel.name, &traces[0], &traces[1]);
    }
    try std.testing.expectEqual(std.enums.values(imp.Move).len, moves.count());
}

test "a regal slime teleport replays to the same state on every tick" {
    const Warp = @import("slime.zig").Warp;
    var traces: [2][visit_ticks]u64 = undefined;
    for (&traces) |*trace| {
        const area = try arena.testArena();
        defer area.destroy();
        var g = foeEncounter(.regal_slime, 2.4, null, area);
        defer g.deinit();
        const from = g.foes[0].pos;
        for (trace) |*mark| {
            g.update(.{}, area);
            mark.* = fingerprint(&g, area);
        }
        try std.testing.expect(calc.distXZ(from, g.foes[0].pos) > 3.5 and g.foes[0].warp.wait > Warp.cooldown / 2);
    }
    try expectSameReplay("regal_teleport", &traces[0], &traces[1]);
}

test "regal slime retreat and healing replay to the same state on every tick" {
    var traces: [2][visit_ticks]u64 = undefined;
    for (&traces) |*trace| {
        const area = try arena.testArena();
        defer area.destroy();
        var g = foeEncounter(.regal_slime, 4.2, null, area);
        defer g.deinit();
        const caster = &g.foes[0];
        caster.warp.wait = @import("slime.zig").Warp.cooldown;
        const ally = &g.foes[1];
        ally.* = .spawn(.slime, caster.pos.add(v(1.6, 0, 0)));
        ally.ai = .idle_neutral;
        ally.hp -= 1;
        const approach = sim_time.ticksOf(0.4);
        for (trace, 0..) |*mark, i| {
            if (i == approach) {
                try std.testing.expect(caster.heal_charge > 0);
                g.pos.z = caster.pos.z + 1.45;
            }
            if (i == 2 * approach) {
                try std.testing.expect(caster.pos.z < caster.home.z);
                try std.testing.expectEqual(@as(f32, 0), caster.heal_charge);
                try std.testing.expect(ally.hp < ally.max_hp);
                g.pos.z = 0;
            }
            g.update(.{}, area);
            mark.* = fingerprint(&g, area);
        }
        try std.testing.expectEqual(ally.max_hp, ally.hp);
        try std.testing.expect(caster.heal_wait > 0);
    }
    try expectSameReplay("regal_slime", &traces[0], &traces[1]);
}

test "bloat flight and detonation replay to the same state on every tick" {
    const Route = struct { name: []const u8, seed: u64, climbs: bool };
    for ([_]Route{
        .{ .name = "bloat_climb", .seed = 0, .climbs = true },
        .{ .name = "bloat_direct", .seed = 1, .climbs = false },
    }) |route| {
        var traces: [2][visit_ticks]u64 = undefined;
        for (&traces) |*trace| {
            const area = try arena.testArena();
            defer area.destroy();
            var g = foeEncounter(.bloat, 2.3, route.seed, area);
            defer g.deinit();
            const foe = &g.foes[0];
            const start_height = foe.pos.y;
            const reward = foe.tune().fragments;
            var climbed = false;
            var armed = false;
            for (trace) |*mark| {
                g.update(.{}, area);
                if (foe.hp > 0) {
                    if (foe.pos.y > start_height) climbed = true;
                    if (foe.state == .windup) armed = true;
                }
                mark.* = fingerprint(&g, area);
            }
            try std.testing.expectEqual(route.climbs, climbed);
            try std.testing.expect(armed and foe.hp == 0);
            try std.testing.expectEqual(reward, g.traveler.fragments);
            try std.testing.expect(g.gas[0].kind == .poison and g.gas[0].remaining > 0);
        }
        try expectSameReplay(route.name, &traces[0], &traces[1]);
    }
}
