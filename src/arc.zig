const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const foe_model = @import("foe.zig");
const foe_slots = @import("foe_kind.zig").slots;
const projectiles = @import("projectile.zig");
const targeting = @import("targeting.zig");
const tick = @import("sim_time.zig").tick;

const terrain = arena.terrain;
const V = rl.Vector3;
const v = V.init;
const distance3 = rl.math.vector3Distance;

pub const reach: f32 = 6;
pub const jump_reach: f32 = 3.5;
pub const pool_reach: f32 = 9;
pub const self_damage: u8 = 60;
const aim_cosine: f32 = 0.86;
const pool_speed: f32 = 45;
const crackle_slots = 24;
const cells_per_crackle = 5;
const surface_lift: f32 = 0.03;

pub const Bolt = struct {
    from: V,
    to: V,
    seed: u32,
    delay: f32 = 0,
    age: f32 = 0,
    skims: bool = false,

    pub const life: f32 = 0.30;
    pub const joints = 8;
    pub const sway: f32 = 0.11;
    const flicker_time: f32 = 0.05;

    pub fn opacity(b: Bolt) f32 {
        return calc.window(b.age - b.delay, 0, 0.03, 0.12, life);
    }

    pub fn path(b: Bolt) [joints]V {
        const flicker: u64 = @intFromFloat(b.age / flicker_time);
        var prng = std.Random.DefaultPrng.init(@as(u64, b.seed) << 32 | flicker);
        const random = prng.random();
        const span = b.to.subtract(b.from);
        const width = sway * rl.math.vector3Length(span);
        const level = rl.math.vector3CrossProduct(span, v(0, 1, 0));
        const side = if (rl.math.vector3LengthSqr(level) < 0.0001) v(1, 0, 0) else rl.math.vector3Normalize(level);
        const rise = if (b.skims) v(0, 0, 0) else rl.math.vector3Normalize(rl.math.vector3CrossProduct(side, span));
        var points: [joints]V = undefined;
        for (&points, 0..) |*point, i| {
            const t = @as(f32, @floatFromInt(i)) / (joints - 1);
            const bow = width * calc.arch(t);
            point.* = b.from.add(span.scale(t))
                .add(side.scale(bow * calc.between(random, -1, 1)))
                .add(rise.scale(bow * calc.between(random, -1, 1)));
        }
        points[joints - 1] = b.to;
        return points;
    }
};

pub const capacity = @import("hero_action.zig").castOverlap(Bolt.life + pool_reach / pool_speed) * discharge_bolts;
const chain_bolts = 2;
const hero_bolts = 1;
const discharge_bolts = chain_bolts + foe_slots + hero_bolts + crackle_slots;

pub fn advance(bolts: *std.BoundedArray(Bolt, capacity)) void {
    var i = bolts.len;
    while (i > 0) {
        i -= 1;
        const bolt = &bolts.slice()[i];
        bolt.age += tick;
        if (bolt.age >= bolt.delay + Bolt.life) _ = bolts.swapRemove(i);
    }
}

pub const Caster = struct {
    pos: V,
    face: V,
    foes: *const [foe_slots]foe_model.Foe,
    target: ?usize = null,
    target_tail: bool = false,
};

pub const Strike = struct { index: usize, contact: foe_model.Contact, mark: V, direction: V };

pub const Discharge = struct {
    bolts: std.BoundedArray(Bolt, discharge_bolts) = .{},
    strikes: std.BoundedArray(Strike, foe_slots) = .{},
    shocks_hero: bool = false,

    fn hit(d: *Discharge, i: usize, contact: Contact, from: V) void {
        d.strikes.appendAssumeCapacity(.{ .index = i, .contact = contact.body, .mark = contact.mark, .direction = calc.dirXZ(from, contact.body.pos) });
    }

    fn struck(d: *const Discharge, i: usize) bool {
        for (d.strikes.constSlice()) |*strike| if (strike.index == i) return true;
        return false;
    }

    fn electrify(d: *Discharge, g: Caster, source: V, random: std.Random, area: *const arena.Arena) void {
        const pool = Pool.around(area, source) orelse return;
        const direct = d.strikes.constSlice();
        wet: for (g.foes, 0..) |*foe, i| {
            if (!targeting.eligible(foe)) continue;
            for (direct) |*strike| if (strike.index == i) continue :wet;
            var bodies = foe.contacts();
            while (bodies.next()) |body| {
                const pos = contactBase(body);
                const foot = pool.footing(pos) orelse continue;
                const beside = calc.offsetXZ(foot, calc.dirXZ(pos, source), body.radius + 0.3);
                const contact = Contact.of(foe, body);
                d.hit(i, contact, source);
                d.bolts.appendAssumeCapacity(.{ .from = if (pool.cellAt(beside) != null) beside else foot, .to = contact.mark, .seed = random.int(u32), .delay = pool.delay(pos) });
                break;
            }
        }
        if (pool.footing(g.pos)) |foot| {
            d.shocks_hero = true;
            d.bolts.appendAssumeCapacity(.{ .from = foot, .to = combat.torso(g.pos), .seed = random.int(u32), .delay = pool.delay(g.pos) });
        }
        for (0..@min(crackle_slots, pool.cells.len / cells_per_crackle + 1)) |_| {
            const c = pool.cells.constSlice()[random.uintLessThan(usize, pool.cells.len)];
            const x, const z = terrain.center(c);
            const y = pool.surface(c);
            const from = v(x, y, z);
            if (!pool.inRange(from)) continue;
            const angle = random.float(f32) * std.math.tau;
            const to = calc.offsetXZ(from, v(@cos(angle), 0, @sin(angle)), calc.between(random, 0.5, 1.2));
            const end = pool.cellAt(to) orelse continue;
            if (pool.surface(end) != y) continue;
            d.bolts.appendAssumeCapacity(.{ .from = from, .to = to, .seed = random.int(u32), .delay = pool.delay(from), .skims = true });
        }
    }
};

const Pool = struct {
    area: *const arena.Arena,
    source: V,
    middle: [2]usize,
    cells: std.BoundedArray(usize, span * span) = .{},
    reached: std.StaticBitSet(span * span) = .initEmpty(),

    const radius: usize = @intFromFloat(@ceil(pool_reach / terrain.cell) + 1);
    const span = 2 * radius + 1;
    // Shallows meet a pond within a terrace; a fall to the next terrace breaks the circuit.
    const max_step = terrain.step / 2;

    fn around(area: *const arena.Arena, source: V) ?Pool {
        const ground = area.groundMap();
        const first = ground.surfaceCell(source.x, source.z) orelse return null;
        if (!ground.swimmable(source.x, source.z)) return null;
        const floor = terrain.Window.floor(ground.hx, ground.hz);
        var pool = Pool{ .area = area, .source = source, .middle = terrain.coords(first) };
        pool.add(first);
        var head: usize = 0;
        while (head < pool.cells.len) : (head += 1) {
            const c = pool.cells.constSlice()[head];
            const from = pool.origin(c);
            for (terrain.grid_steps) |d| {
                const next = terrain.neighbor(c, d[0], d[1]) orelse continue;
                if (!floor.containsCell(next)) continue;
                const slot_index = pool.slot(next) orelse continue;
                if (pool.reached.isSet(slot_index)) continue;
                const cell = &ground.cells[next];
                if (cell.water_kind == .lava or !ground.cells[c].waterTouches(cell.*, d) or @abs(cell.water - ground.cells[c].water) >= max_step) continue;
                const x, const z = terrain.center(next);
                const half = terrain.cell / 2;
                const dx = @max(0, @abs(source.x - x) - half);
                const dz = @max(0, @abs(source.z - z) - half);
                if (dx * dx + dz * dz > pool_reach * pool_reach) continue;
                if (!area.crossesMist(from, v(x, pool.surface(next), z))) pool.add(next);
            }
        }
        return pool;
    }

    fn add(p: *Pool, c: usize) void {
        p.reached.set(p.slot(c).?);
        p.cells.appendAssumeCapacity(c);
    }

    fn slot(p: *const Pool, c: usize) ?usize {
        const i, const j = terrain.coords(c);
        const x = i + radius -% p.middle[0];
        const z = j + radius -% p.middle[1];
        return if (x < span and z < span) z * span + x else null;
    }

    fn inRange(p: *const Pool, at: V) bool {
        return calc.distSquaredXZ(p.source, at) <= pool_reach * pool_reach;
    }

    fn cellAt(p: *const Pool, at: V) ?usize {
        if (!p.inRange(at)) return null;
        const c = p.area.groundMap().surfaceCell(at.x, at.z) orelse return null;
        if (!p.reached.isSet(p.slot(c) orelse return null)) return null;
        return if (p.area.crossesMist(p.origin(c), v(at.x, p.surface(c), at.z))) null else c;
    }

    fn origin(p: *const Pool, c: usize) V {
        const x, const z = terrain.center(c);
        const y = p.surface(c);
        return if (c == p.cells.constSlice()[0]) v(p.source.x, y, p.source.z) else v(x, y, z);
    }

    fn surface(p: *const Pool, c: usize) f32 {
        return arena.floor_y + p.area.groundMap().cells[c].water + surface_lift;
    }

    fn footing(p: *const Pool, pos: V) ?V {
        if (p.area.wadingAt(pos) == null) return null;
        return v(pos.x, p.surface(p.cellAt(pos) orelse return null), pos.z);
    }

    fn delay(p: *const Pool, at: V) f32 {
        return calc.distXZ(p.source, at) / pool_speed;
    }
};

fn contactBase(body: foe_model.Contact) V {
    var base = body.pos;
    if (body.span) |span| base.y += span[0];
    return base;
}

const Contact = struct {
    body: foe_model.Contact,
    mark: V,
    distance: f32 = 0,

    fn of(foe: *const foe_model.Foe, body: foe_model.Contact) Contact {
        return .{ .body = body, .mark = body.mark orelse foe.marks().lockPoint(body.pos) };
    }
};

const Aim = union(enum) { locked: bool, ahead: Caster, jump };

fn contactWithin(foe: *const foe_model.Foe, from: V, range: f32, aim: Aim, area: *arena.Arena) ?Contact {
    if (!targeting.eligible(foe)) return null;
    var nearest: ?Contact = null;
    var bodies = foe.contacts();
    while (bodies.next()) |body| {
        if (aim == .locked and foe.lantern_motion != null and body.part != (if (aim.locked) foe_model.Contact.Part.weak else .body)) continue;
        if (aim == .ahead and calc.dotXZ(aim.ahead.face, calc.dirXZ(aim.ahead.pos, body.pos)) < aim_cosine) continue;
        var contact = Contact.of(foe, body);
        contact.distance = distance3(from, contact.mark) - body.radius;
        if (contact.distance > if (nearest) |best| best.distance else range) continue;
        if (area.clearStrike(from, contact.mark)) nearest = contact;
    }
    return nearest;
}

const Found = struct { index: usize, contact: Contact };

fn nearestFoe(g: Caster, from: V, range: f32, filter: union(enum) { ahead, except: usize }, area: *arena.Arena) ?Found {
    var found: ?Found = null;
    for (g.foes, 0..) |*foe, i| {
        if (filter == .except and filter.except == i) continue;
        const aim: Aim = if (filter == .ahead) .{ .ahead = g } else .jump;
        const contact = contactWithin(foe, from, if (found) |best| best.contact.distance else range, aim, area) orelse continue;
        found = .{ .index = i, .contact = contact };
    }
    return found;
}

fn firstFoe(g: Caster, tip: V, area: *arena.Arena) ?Found {
    if (g.target) |i| {
        const foe = &g.foes[i];
        if (contactWithin(foe, tip, reach, .{ .locked = g.target_tail }, area)) |contact| return .{ .index = i, .contact = contact };
        if (foe.lantern_motion != null) return null;
    }
    return nearestFoe(g, tip, reach, .ahead, area);
}

fn waterAhead(g: Caster, tip: V, area: *arena.Arena) ?V {
    const ground = area.groundMap();
    var along: f32 = 0;
    while (along <= reach) : (along += terrain.cell / 2) {
        const at = calc.offsetXZ(tip, g.face, along);
        if (!ground.swimmable(at.x, at.z)) continue;
        const surface = v(at.x, ground.surfaceY(at.x, at.z) + surface_lift, at.z);
        if (@abs(surface.y - g.pos.y) > combat.level_reach or area.floorBelow(v(at.x, g.pos.y, at.z)) > surface.y) continue;
        if (area.clearStrike(tip, surface)) return surface;
    }
    return null;
}

pub fn discharge(g: Caster, tip: V, charged: bool, random: std.Random, area: *arena.Arena) Discharge {
    var d = Discharge{};
    if (firstFoe(g, tip, area)) |first| {
        d.hit(first.index, first.contact, g.pos);
        d.bolts.appendAssumeCapacity(.{ .from = tip, .to = first.contact.mark, .seed = random.int(u32) });
        if (nearestFoe(g, first.contact.mark, jump_reach, .{ .except = first.index }, area)) |second| {
            d.hit(second.index, second.contact, first.contact.body.pos);
            d.bolts.appendAssumeCapacity(.{ .from = first.contact.mark, .to = second.contact.mark, .seed = random.int(u32) });
        }
        if (charged) {
            const base = contactBase(first.contact.body);
            if (area.wadingAt(base) != null) d.electrify(g, base, random, area);
        }
        return d;
    }
    const water = if (charged) waterAhead(g, tip, area) else null;
    const end = water orelse miss: {
        const far = calc.offsetXZ(tip, g.face, reach);
        break :miss if (area.clearStrike(tip, far)) far else projectiles.Flight.coveredTip(tip, far, area);
    };
    d.bolts.appendAssumeCapacity(.{ .from = tip, .to = end, .seed = random.int(u32) });
    if (water) |source| d.electrify(g, source, random, area);
    return d;
}

const Basin = struct {
    map: @import("world.zig").World = .{},
    area: *arena.Arena = undefined,
    foes: [foe_slots]foe_model.Foe = @splat(foe_model.empty_slot),

    fn build(b: *Basin, comptime wet: fn (x: f32, z: f32) bool) !void {
        errdefer b.map.deinit();
        for (&b.map.terrain.water, 0..) |*water, c| {
            const x, const z = terrain.center(c);
            if (wet(x, z)) water.* = terrain.WaterKind.clear.storeShallow();
        }
        b.area = try arena.Arena.create();
        errdefer b.area.destroy();
        try b.area.load(&b.map);
    }

    fn deinit(b: *Basin) void {
        b.area.destroy();
        b.map.deinit();
    }

    fn caster(b: *Basin, pos: V) Caster {
        return .{ .pos = b.area.grounded(pos), .face = v(0, 0, 1), .foes = &b.foes };
    }

    fn cast(b: *Basin, g: Caster, charged: bool) Discharge {
        var prng = std.Random.DefaultPrng.init(7);
        return discharge(g, combat.castPoint(g.pos, g.face), charged, prng.random(), b.area);
    }

    fn put(b: *Basin, i: usize, kind: arena.FoeKind, x: f32, z: f32) void {
        b.foes[i] = .spawn(kind, b.area.grounded(v(x, 0, z)));
    }
};

fn nowhere(_: f32, _: f32) bool {
    return false;
}

fn twoPools(x: f32, z: f32) bool {
    return z > 2 and z < 6 and @abs(x) < 5 and @abs(x - 2.5) > 0.6;
}

test "Arc strikes the nearest foe ahead and jumps once" {
    var basin = Basin{};
    try basin.build(nowhere);
    defer basin.deinit();
    const g = basin.caster(v(0, 0, 0));
    basin.put(0, .golem, 0, 4);
    basin.put(1, .pib, 1.5, 5.5);
    basin.put(2, .pib, 3, 7);
    basin.put(3, .pib, 0, -2);
    for ([_]bool{ false, true }) |charged| {
        const d = basin.cast(g, charged);
        try std.testing.expectEqual(@as(usize, 2), d.strikes.len);
        try std.testing.expectEqual(@as(usize, 0), d.strikes.constSlice()[0].index);
        try std.testing.expectEqual(@as(usize, 1), d.strikes.constSlice()[1].index);
        try std.testing.expect(!d.shocks_hero);
    }
    basin.foes[0].hp = 0;
    basin.foes[1].hp = 0;
    basin.foes[2].hp = 0;
    const missed = basin.cast(g, false);
    try std.testing.expect(missed.strikes.len == 0 and missed.bolts.len == 1);
}

test "Arc can strike a joint ahead when the closest joint is off to the side" {
    var basin = Basin{};
    try basin.build(nowhere);
    defer basin.deinit();
    const g = basin.caster(v(0, 0, 0));
    basin.put(0, .twinned_centipede, 1, 2);
    const f = &basin.foes[0];
    const centipede = @import("twinned_centipede.zig");
    f.centipede_motion = .{ .body = undefined, .burrow = .surface };
    for (&f.centipede_motion.?.body, 0..) |*point, i| {
        const offset = @as(f32, @floatFromInt(i)) - centipede.middle;
        point.* = f.pos.add(g.face.scale(offset * centipede.spacing));
    }
    const cast = basin.cast(g, false);
    try std.testing.expectEqual(@as(usize, 1), cast.strikes.len);
    const hit = cast.strikes.constSlice()[0].contact;
    try std.testing.expect(calc.dotXZ(g.face, calc.dirXZ(g.pos, hit.pos)) >= aim_cosine);
}

test "a wall stops Arc" {
    var basin = Basin{};
    _ = try basin.map.add(.{ .kind = .wall, .x = 0, .z = 2, .shape = .{ .w = 2, .d = 0.45, .top = 2 } });
    try basin.build(nowhere);
    defer basin.deinit();
    const g = basin.caster(v(0, 0, 0));
    basin.put(0, .golem, 0, 4);
    const d = basin.cast(g, false);
    try std.testing.expectEqual(@as(usize, 0), d.strikes.len);
    try std.testing.expect(d.bolts.constSlice()[0].to.z < 2);
}

test "charged Arc shocks everyone wading in one pool and no one beyond it" {
    var basin = Basin{};
    try basin.build(twoPools);
    defer basin.deinit();
    var g = basin.caster(v(0, 0, 0));
    basin.put(0, .golem, 0, 3);
    basin.put(1, .golem, -4.2, 5.2);
    basin.put(2, .golem, 4.5, 5.5);
    basin.put(3, .golem, -3, 8);
    try std.testing.expectEqual(@as(usize, 1), basin.cast(g, false).strikes.len);
    var d = basin.cast(g, true);
    try std.testing.expectEqual(@as(usize, 2), d.strikes.len);
    try std.testing.expect(d.struck(0) and d.struck(1) and !d.shocks_hero);

    basin.foes[0].hp = 0;
    d = basin.cast(g, true);
    try std.testing.expect(d.strikes.len == 1 and d.struck(1));

    g.pos = basin.area.grounded(v(-1, 0, 3.5));
    d = basin.cast(g, true);
    try std.testing.expect(d.strikes.constSlice()[0].index == 3 and !d.shocks_hero);
    basin.foes[3].hp = 0;
    try std.testing.expect(basin.cast(g, true).shocks_hero);
    try std.testing.expect(!basin.cast(g, false).shocks_hero);
}

test "charged Arc keeps both direct hits ahead of pool hits in slot order" {
    var basin = Basin{};
    try basin.build(twoPools);
    defer basin.deinit();
    basin.put(7, .golem, 0, 3);
    basin.put(9, .golem, 0, 4.5);
    basin.put(1, .golem, -4.2, 5.2);
    basin.put(8, .golem, -4, 3);
    const d = basin.cast(basin.caster(v(0, 0, 0)), true);
    const expected = [_]usize{ 7, 9, 1, 8 };
    try std.testing.expectEqual(expected.len, d.strikes.len);
    for (expected, d.strikes.constSlice()) |index, *strike| try std.testing.expectEqual(index, strike.index);
}

test "charged Arc cannot conduct either way between a raised bulb and the pool below" {
    var basin = Basin{};
    try basin.build(struct {
        fn wet(x: f32, z: f32) bool {
            return z > 1 and z < 9 and (@abs(x) < 1 or @abs(x) > 2);
        }
    }.wet);
    defer basin.deinit();
    var g = basin.caster(v(0, 0, 0));
    basin.put(0, .mother_lantern, 0, 4);
    const mother = &basin.foes[0];
    mother.initMotion(basin.area);
    g.pos = basin.area.grounded(mother.aimPoint(true));
    g.target = 0;
    g.target_tail = true;
    const direct = basin.cast(g, true);
    try std.testing.expect(direct.struck(0));
    const bulb = direct.strikes.constSlice()[0].contact;
    try std.testing.expect(bulb.part == .weak and basin.area.wadingAt(bulb.pos) != null);
    try std.testing.expect(!direct.shocks_hero);
    var random = std.Random.DefaultPrng.init(7);
    var pool = Discharge{};
    pool.electrify(g, g.pos, random.random(), basin.area);
    try std.testing.expect(pool.shocks_hero and !pool.struck(0));
}

test "charged Arc cannot pass through mist along a strip of shallows" {
    var basin = Basin{};
    _ = try basin.map.add(.{ .kind = .mother_lantern, .x = 9, .z = 9, .boss = 1 });
    _ = try basin.map.add(.{ .kind = .fog_door, .x = 0, .z = 4, .shape = .{ .w = 2, .top = 2.4 }, .boss = 1 });
    try basin.build(struct {
        fn wet(x: f32, z: f32) bool {
            return @abs(x) < 1 and z > 2 and z < 9;
        }
    }.wet);
    defer basin.deinit();
    const g = basin.caster(v(0, 0, 0));
    basin.put(0, .golem, 0, 7.5);
    try std.testing.expect(!basin.cast(g, true).struck(0));
    basin.area.clearDoors(0);
    try std.testing.expect(basin.cast(g, true).struck(0));
}

test "Arc cannot cross a dry ramp crest between a pond and shallows" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    terrain.paint(&map, -4, 4, -4, 4, 2);
    terrain.paint(&map, -2, 0.5, -1.5, 1.5, -1);
    _ = try map.add(.{ .kind = .ramp, .x = 1.5, .z = 0, .shape = .{ .w = 1.5, .d = 0.5 } });
    map.terrain.water[terrain.cellAt(3.25, -0.25).?] = terrain.WaterKind.clear.storeShallow();
    const ground = try std.testing.allocator.create(terrain.Ground);
    defer std.testing.allocator.destroy(ground);
    ground.build(&map);
    try std.testing.expect(ground.fill(&map.terrain, terrain.cellAt(-0.75, -0.25).?));
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadEditor(&map);
    const pond = v(-0.75, 0, -0.25);
    const shallows = v(3.25, 0, -0.25);
    const charged = Pool.around(area, pond).?;
    try std.testing.expect(charged.cellAt(v(2.75, 0, -0.25)) != null);
    try std.testing.expect(charged.cellAt(shallows) == null);
    try std.testing.expect(Pool.around(area, shallows).?.cellAt(pond) == null);
}

test "Arc cannot travel through painted shallows outside a resized floor" {
    const Bend = struct {
        fn wet(x: f32, z: f32) bool {
            return x >= 2.75 and x <= 4.25 and (@abs(z) == 1.25 or (x == 4.25 and @abs(z) <= 1.25));
        }
    };
    var basin = Basin{ .map = .{ .floor_w = 8, .floor_d = 8 } };
    try basin.build(Bend.wet);
    defer basin.deinit();
    const pool = Pool.around(basin.area, v(2.75, 0, -1.25)).?;
    try std.testing.expect(pool.cellAt(v(3.75, 0, -1.25)) != null);
    try std.testing.expect(pool.cellAt(v(2.75, 0, 1.25)) == null);
}

test "a pool carries the charge only within its reach" {
    const Channel = struct {
        fn wet(x: f32, z: f32) bool {
            return @abs(x) < 1 and z > 1;
        }
    };
    var basin = Basin{};
    try basin.build(Channel.wet);
    defer basin.deinit();
    const pool = Pool.around(basin.area, v(0.25, 0, 2.25)).?;
    const edge = basin.area.grounded(v(0.25, 0, 2.25 + pool_reach));
    const beyond = edge.add(v(0, 0, 0.2));
    try std.testing.expect(basin.area.wadingAt(beyond) != null);
    try std.testing.expect(pool.footing(edge) != null);
    try std.testing.expect(pool.footing(beyond) == null);
    const shifted = Pool.around(basin.area, v(0.25, 0, 2.125)).?;
    try std.testing.expect(shifted.footing(edge.subtract(v(0, 0, 0.125))) != null);
    try std.testing.expect(shifted.footing(edge) == null);
    try std.testing.expect(pool.cellAt(v(0.25, 0, 2.25 + pool_reach - 1)) != null);
    try std.testing.expect(pool.cellAt(v(0.25, 0, 2.25 + pool_reach + 1)) == null);
    try std.testing.expect(pool.cellAt(v(0.25, 0, 0.25)) == null);
    try std.testing.expect(Pool.around(basin.area, v(3, 0, 3)) == null);
}

test "bolts fade in and out between fixed ends, and water keeps them flat" {
    var bolts = std.BoundedArray(Bolt, capacity){};
    bolts.appendAssumeCapacity(.{ .from = v(0, 1, 0), .to = v(3, 1, 2), .seed = 9, .delay = 0.1, .skims = true });
    var peak: f32 = 0;
    var last: f32 = 0;
    while (bolts.len != 0) : (advance(&bolts)) {
        const bolt = bolts.constSlice()[0];
        last = bolt.opacity();
        peak = @max(peak, last);
        if (bolt.age < bolt.delay) try std.testing.expectEqual(@as(f32, 0), last);
        const path = bolt.path();
        try std.testing.expectEqual(bolt.from, path[0]);
        try std.testing.expectEqual(bolt.to, path[path.len - 1]);
        for (path) |point| try std.testing.expectApproxEqAbs(@as(f32, 1), point.y, 0.0001);
    }
    try std.testing.expect(peak > 0.95 and last < 0.1);
}
