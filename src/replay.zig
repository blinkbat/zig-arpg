const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const driver = @import("driver.zig");
const hero_action = @import("hero_action.zig");
const sim = @import("game.zig");
const sim_time = @import("sim_time.zig");
const vision = @import("vision.zig");
const world = @import("world.zig");

const Input = hero_action.Input;
const Item = sim.progression.Item;
const visit_ticks = sim_time.ticksOf(4);
const intent_ticks = sim_time.ticksOf(0.3);

fn leaves(value: anytype) u64 {
    if (@TypeOf(value.*) == sim.FoeTrail and value.len == 0) return comptime hashLeaves(&sim.FoeTrail{});
    return hashLeaves(value);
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
    if (T == sim.FoeTrail) {
        hash.update(std.mem.asBytes(&@as(u64, value.len)));
        for (1..value.len + 1) |ticks_back| appendLeaves(hash, &value.sample(ticks_back));
        return;
    }
    switch (@typeInfo(T)) {
        .void => {},
        .bool, .int, .float, .@"enum" => hash.update(std.mem.asBytes(value)),
        .optional => {
            hash.update(&.{@intFromBool(value.* != null)});
            if (value.*) |*payload| appendLeaves(hash, payload);
        },
        .array => hash.update(std.mem.asBytes(&elements(value))),
        .pointer => |p| if (p.size == .slice)
            hash.update(std.mem.asBytes(&elements(value.*)))
        else if (T == *const @import("projectile.zig").BowShot or T == *const @import("script.zig").Line)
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
        if (T == @FieldType(sim.Foe, "recharge")) {
            if (std.mem.allEqual(u8, std.mem.asBytes(items), 0)) return comptime digestItems(&@as(T, @splat(0)));
        } else if (T == @FieldType(@FieldType(sim.Foe, "fitting"), "cuts")) {
            if (std.mem.allEqual(?u8, items, null)) return comptime digestItems(&@as(T, @splat(null)));
        }
    }
    return digestItems(items);
}

fn digestItems(items: anytype) u64 {
    var hash = std.hash.Wyhash.init(items.len);
    for (items) |*item| hash.update(std.mem.asBytes(&leaves(item)));
    return hash.final();
}

pub fn fingerprint(g: *const sim.Game, area: *arena.Arena) u64 {
    const gates: []const arena.Gate = area.gates();
    const bridges = area.bridges();
    const boulders = area.dropBoulders();
    const ladders = area.groundMap().ladders.constSlice();
    return std.hash.Wyhash.hash(0, std.mem.asBytes(&[_]u64{ leaves(g), elements(gates), elements(bridges), elements(boulders), elements(ladders) }));
}

test "cached empty trails, cooldowns and fittings retain the full replay digest" {
    var trail = sim.FoeTrail{ .next = 1 };
    try std.testing.expectEqual(hashLeaves(&trail), leaves(&trail));
    var foe = sim.Foe.spawn(.pib, sim.v(0, 0, 0));
    const empty = elements(&foe.recharge);
    try std.testing.expectEqual(digestItems(&foe.recharge), empty);
    try std.testing.expectEqual(digestItems(&foe.fitting.cuts), elements(&foe.fitting.cuts));
    foe.recharge[0] = -0.0;
    foe.fitting.cuts[0] = 0;
    try std.testing.expect(empty != elements(&foe.recharge));
    try std.testing.expectEqual(digestItems(&foe.recharge), elements(&foe.recharge));
    try std.testing.expectEqual(digestItems(&foe.fitting.cuts), elements(&foe.fitting.cuts));
}

test "replay fingerprints track a ladder dropping without moving the player" {
    var map = world.World{};
    defer map.deinit();
    arena.terrain.paint(&map, 0, 6, -4, 4, 1);
    _ = try map.add(.{ .kind = .ladder, .x = -0.25, .z = 0.25, .yaw = 90, .raised = true });
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.load(&map);
    var g = sim.Game.fresh(area);
    defer g.deinit();
    const raised = fingerprint(&g, area);
    area.dropLadder(0);
    const falling = fingerprint(&g, area);
    try std.testing.expect(raised != falling);
    _ = area.advanceLadders(arena.terrain.Ladder.drop_time);
    try std.testing.expect(falling != fingerprint(&g, area));
}

test "replay fingerprints distinguish swapped fields and preserve grouping in traversal order" {
    const flat = sim.v(1, 2, 3);
    const grouped: struct { x: f32, rest: struct { y: f32, z: f32 } } = .{ .x = flat.x, .rest = .{ .y = flat.y, .z = flat.z } };
    const swapped = sim.v(flat.z, flat.y, flat.x);
    try std.testing.expectEqual(leaves(&flat), leaves(&grouped));
    try std.testing.expect(leaves(&flat) != leaves(&swapped));
}

test "replay fingerprints include bow settings and sight independently of fog pixels" {
    var arrow = @import("projectile.zig").Arrow{ .shot = &hero_action.quick_shot, .flight = .{ .tip = sim.zero, .dir = sim.facingOf(0) } };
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

    fn input(p: *Player, tick: usize) Input {
        const r = p.random;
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
        if (tick % (intent_ticks / 2) != 0) return in;
        switch (r.uintLessThan(u8, 24)) {
            0...7 => in.attack = true,
            8...11 => in.heavy = true,
            12...14 => in.roll = true,
            15 => in.parry = true,
            16 => in.toggle_lock = true,
            17 => in.cycle_target = if (r.boolean()) 1 else -1,
            18 => in.flick_target = p.direction(0),
            19 => in.swap_weapon = true,
            20 => in.swap_left = true,
            21 => in.drink_flask = true,
            22 => in.cycle_flask = true,
            else => in.interact = true,
        }
        return in;
    }

    fn direction(p: *Player, idle: f32) sim.V {
        if (p.random.float(f32) < idle) return sim.zero;
        const angle = p.random.float(f32) * std.math.tau;
        return sim.v(@cos(angle), 0, @sin(angle));
    }
};

// Generated input reaches states no scripted test sets up. It checks repeatability, never balance.
pub fn record(map: *const world.World, seed: u64, trace: []u64) !void {
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadPlayable(map, null);
    var phase = driver.new_game_phase;
    var g = driver.freshGame(phase, area);
    defer g.deinit();
    if (!area.underground()) g.weather = .forArea(area, @truncate(seed));
    g.drop_luck = std.Random.DefaultPrng.init(seed);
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
            g.traveler.memorized = player.random.enumValue(sim.progression.Spell);
            g.traveler.arrows = hero_action.starting_arrows;
        }
        g.cave_request = null;
        inline for (std.meta.fields(@TypeOf(g.traveler.tips))) |tip| @field(g.traveler.tips, tip.name).active = false;
        d.run(&g, &phase, sim.tick, player.input(tick), false, null, area);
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
            return i;
        }
    }
    return after;
}

test "the same inputs replay to the same state on every tick" {
    inline for (.{ world.fixture_map, world.centipede_fixture, world.lantern_fixture }) |name| {
        var map = try world.loadBundled(name);
        defer map.deinit();
        var traces: [2][6 * visit_ticks]u64 = undefined;
        for (&traces) |*trace| try record(&map, 1, trace);
        for (traces[0], traces[1], 0..) |first, second, tick| if (first != second) {
            std.debug.print("{s} diverged on tick {d}\n", .{ name, tick });
            return error.ReplayDiverged;
        };
        try std.testing.expect(traces[0][0] != traces[0][traces[0].len - 1]);
    }
}
