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

// Sums the leaves of a value, so moving a field into a nested struct keeps the fingerprint.
fn leaves(value: anytype) u64 {
    const T = @TypeOf(value.*);
    if (T == vision.Vision) return leaves(&value.pixels);
    if (T == sim.FoeTrail) {
        var sum: u64 = value.len;
        for (1..value.len + 1) |ticks_back| {
            sum +%= std.hash.Wyhash.hash(ticks_back, std.mem.asBytes(&leaves(&value.sample(ticks_back))));
        }
        return sum;
    }
    switch (@typeInfo(T)) {
        .void => return 0,
        .bool, .int, .float, .@"enum" => return std.hash.Wyhash.hash(@sizeOf(T), std.mem.asBytes(value)),
        .optional => return if (value.*) |*payload| leaves(payload) +% 1 else 2,
        .array => return elements(value),
        .pointer => |p| return if (p.size == .slice) elements(value.*) else 0,
        .@"union" => switch (value.*) {
            inline else => |*payload, tag| return leaves(payload) +% std.hash.Wyhash.hash(3, @tagName(tag)),
        },
        .@"struct" => |s| {
            if (@hasDecl(T, "constSlice")) return elements(value.constSlice());
            if (s.layout == .@"packed") return leaves(&@as(s.backing_integer.?, @bitCast(value.*)));
            var sum: u64 = 0;
            inline for (s.fields) |field| if (!field.is_comptime) {
                sum +%= leaves(&@field(value, field.name));
            };
            return sum;
        },
        else => @compileError("No fingerprint for " ++ @typeName(T)),
    }
}

fn elements(items: anytype) u64 {
    if (@typeInfo(@TypeOf(items)).pointer.size == .slice and std.meta.hasUniqueRepresentation(std.meta.Elem(@TypeOf(items)))) {
        return std.hash.Wyhash.hash(items.len, std.mem.sliceAsBytes(items));
    }
    var sum: u64 = items.len;
    for (items, 0..) |*item, i| sum +%= std.hash.Wyhash.hash(i, std.mem.asBytes(&leaves(item)));
    return sum;
}

pub fn fingerprint(g: *const sim.Game, area: *arena.Arena) u64 {
    const gates: []const arena.Gate = area.gates();
    const bridges = area.bridges();
    const boulders = area.dropBoulders();
    return leaves(g) +% elements(gates) +% elements(bridges) +% elements(boulders);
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
    if (!area.underground()) {
        const weather_seed: u32 = @truncate(seed);
        g.weather = if (area.hasShowers()) .showers(weather_seed) else .clearSkies(weather_seed);
    }
    g.drop_luck = std.Random.DefaultPrng.init(seed);
    g.memorized = .firebolt;
    var prng = std.Random.DefaultPrng.init(seed);
    var player = Player{ .random = prng.random() };
    var d = driver.Driver{};
    var visited: usize = 0;
    for (trace, 0..) |*mark, tick| {
        if (tick % visit_ticks == 0) {
            g.leaveCrystal();
            if (g.readyToRise()) driver.rise(&g, phase, area);
            visited = visitFoe(&g, visited, area);
            var loadout = g.loadout;
            for ([_]*[2]Item{ &loadout.right, &loadout.left }) |hand| for (hand) |*item| {
                item.* = player.random.enumValue(Item);
            };
            g.editLoadout(loadout);
            g.arrows = hero_action.starting_arrows;
        }
        g.cave_request = null;
        g.tips.dodge.active = false;
        g.tips.damage.active = false;
        g.tips.sword.active = false;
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
    inline for (.{ world.fixture_map, "test_twinned_centipede" }) |name| {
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
