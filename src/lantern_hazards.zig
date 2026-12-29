const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const foe_model = @import("foe.zig");
const fx = @import("fx.zig");
const projectiles = @import("projectile.zig");
const Fitting = @import("wardrobe.zig").Fitting;
const time = @import("sim_time.zig");

const Foe = foe_model.Foe;
const V = @import("raylib").Vector3;
const v = V.init;
const tick = time.tick;
const countDown = time.countDown;
const distXZ = calc.distXZ;
const zero = calc.zero;

pub const Source = struct {
    slot: usize = 0,
    fitting: Fitting = .{},
};

pub const Splash = struct { foot: V, source: Source, direct: ?usize, reach: f32 = Gob.splash };

pub const Gob = struct {
    pub const radius: f32 = 0.27;
    pub const splash: f32 = 0.75;
    const speed: f32 = 11;
    const flight = [2]f32{ 0.55, 1 };
    const cool_time: f32 = 0.25;

    from: V,
    to: V,
    seed: f32,
    source: Source = .{},
    age: f32 = 0,
    doused: ?f32 = null,

    pub fn hanging(over: V) Gob {
        var g = Gob{ .from = over, .to = over, .seed = 0 };
        g.age = 0.5 * g.span();
        return g;
    }

    pub fn span(g: Gob) f32 {
        return std.math.clamp(distXZ(g.from, g.to) / speed, flight[0], flight[1]);
    }

    pub fn progress(g: Gob) f32 {
        return calc.ramp(g.age, 0, g.span());
    }

    fn at(g: Gob, t: f32) V {
        const apex = 0.5 + 0.05 * distXZ(g.from, g.to);
        return g.from.lerp(g.to, t).add(v(0, apex * calc.parabola(t), 0));
    }

    pub fn pos(g: Gob) V {
        return g.at(g.progress());
    }

    pub fn velocity(g: Gob) V {
        const step = 0.02;
        const t = g.progress();
        return g.at(t + step).subtract(g.at(t)).scale(1 / (step * g.span()));
    }

    pub fn douse(g: *Gob) void {
        if (g.doused == null) g.doused = 0;
    }

    const Landing = struct { gob: Gob, foot: V, struck: ?V, splash: ?Splash };
    const Flight = union(enum) { flying, gone, landed: Landing };

    pub fn nextLanding(list: anytype, index: *usize, hero: ?Target, foes: []const Foe, area: *arena.Arena) ?Landing {
        while (index.* > 0) {
            index.* -= 1;
            const result = list.slice()[index.*].advance(hero, foes, area);
            if (result == .flying) continue;
            _ = list.orderedRemove(index.*);
            if (result == .landed) return result.landed;
        }
        return null;
    }

    fn advance(g: *Gob, hero: ?Target, foes: []const Foe, area: *arena.Arena) Flight {
        if (g.doused) |*age| {
            age.* += tick;
            return if (g.shown() == 0) .gone else .flying;
        }
        const before = g.pos();
        g.age += tick;
        const next = g.pos();
        const blocked = !area.clearStrike(before, next);
        const caught = if (blocked) null else (projectiles.Targets{ .foes = foes, .radius = radius, .spare = g.source.slot }).nearest(before, next, area);
        const now = if (caught) |hit| before.lerp(next, hit.contact.fraction) else next;
        const struck = if (hero) |target| !blocked and target.vulnerable and now.y <= target.pos.y + combat.hero_height and now.y >= target.pos.y - combat.level_reach and
            calc.segmentReachesXZ(before, now, target.pos, radius + target.radius) else false;
        if (!blocked and !struck and caught == null and g.progress() < 1) return .flying;
        const foot = area.walkingPoint(if (blocked) before else now);
        const splashed = if (hero) |target| target.vulnerable and !blocked and combat.sameLevel(foot, target.pos) and distXZ(foot, target.pos) <= splash else false;
        const clear = (struck or splashed) and area.clearStrike(now, combat.torso(hero.?.pos));
        return .{ .landed = .{
            .gob = g.*,
            .foot = foot,
            .struck = if (clear) calc.dirXZ(g.from, hero.?.pos) else null,
            .splash = if (blocked) null else .{ .foot = foot, .source = g.source, .direct = if (caught) |hit| hit.index else null },
        } };
    }

    pub fn shown(g: Gob) f32 {
        return calc.ease(g.age, 0, 0.07) * (1 - calc.ramp(g.doused orelse 0, 0, cool_time));
    }
};

pub const Puddle = struct {
    pub const radius: f32 = 1.15;
    pub const life: f32 = 8;
    pub const fade: f32 = 1.5;
    const grow: f32 = 0.25;

    pos: V,
    seed: f32,
    source: Source = .{},
    age: f32 = 0,
    quenched_at: ?f32 = null,

    fn expires(p: Puddle) f32 {
        return @min(life, (p.quenched_at orelse life) + fade);
    }

    pub fn size(p: Puddle) f32 {
        return radius * (0.35 + 0.65 * calc.ease(p.quenched_at orelse p.age, 0, grow));
    }

    pub fn shown(p: Puddle) f32 {
        const end = p.expires();
        return calc.ease(p.quenched_at orelse p.age, 0, 0.08) * (1 - calc.ease(p.age, end - fade, end));
    }

    pub fn burns(p: Puddle) bool {
        return p.quenched_at == null and p.age < life - 0.5 * fade;
    }

    pub fn covers(p: Puddle, at: V, area: *arena.Arena) bool {
        return p.burns() and combat.radialReach(p.pos, at, p.size(), area);
    }
};

pub const Thread = struct {
    pub const glint: f32 = 1.1;
    pub const fall: f32 = 0.35;
    pub const landed: f32 = glint + fall;
    pub const hang: f32 = 14;
    pub const wither: f32 = 0.7;
    pub const thickness: f32 = 0.14;
    pub const gap: f32 = 1;
    const spread = [2]f32{ 1.2, 3.2 };
    const lag: f32 = 0.3;

    pos: V,
    seed: f32,
    source: Source = .{},
    // Below zero until its turn to glint.
    age: f32,
    gone: ?f32 = null,

    pub fn glinting(t: Thread) f32 {
        return calc.window(t.age, 0, 0.3, glint, landed);
    }

    pub fn dropped(t: Thread) f32 {
        const u = calc.ramp(t.age, glint, landed);
        return u * u;
    }

    pub fn shown(t: Thread) f32 {
        return calc.ease(t.age, 0, 0.3) * (1 - calc.ease(t.gone orelse 0, 0, wither));
    }

    pub fn sticky(t: Thread) bool {
        return t.gone == null and t.age >= landed;
    }
};

pub const root_time: f32 = 2.6;
pub const struggle_step: f32 = 0.45;
pub const root_grace: f32 = 1;
const tug_fade: f32 = 0.22;
pub const burn_interval: f32 = 0.4;
pub const burn_damage: u8 = 30;
pub const foe_burn_damage: u8 = 10;
const flash_wait: f32 = 2;

pub const Target = struct { pos: V, radius: f32, vulnerable: bool, dodging: bool };
pub const Outcome = struct {
    struck: ?V = null,
    burn: u8 = 0,
    snared: bool = false,
    sears: bool = false,
    splashes: std.BoundedArray(Splash, Hazards.gob_capacity) = .{},
    landings: std.BoundedArray(V, Hazards.gob_capacity) = .{},
};
pub const Pit = struct { pos: V, radius: f32, source: Source = .{} };

pub fn pushEvicting(list: anytype, item: @TypeOf(list.buffer[0])) void {
    if (list.len == list.capacity()) _ = list.orderedRemove(0);
    list.appendAssumeCapacity(item);
}

pub const Hazards = struct {
    pub const gob_capacity = 4;
    pub const puddle_capacity = 8;
    pub const thread_capacity = 16;

    gobs: std.BoundedArray(Gob, gob_capacity) = .{},
    puddles: std.BoundedArray(Puddle, puddle_capacity) = .{},
    threads: std.BoundedArray(Thread, thread_capacity) = .{},
    burn: f32 = 0,
    sear: f32 = 0,
    root: f32 = 0,
    grace: f32 = 0,
    held: f32 = 0,
    held_source: Source = .{},
    tug: f32 = 0,

    pub fn rooted(h: *const Hazards) bool {
        return h.root > 0;
    }

    pub fn holdsFlash(h: *const Hazards) bool {
        if (h.rooted()) return true;
        for (h.threads.constSlice()) |thread| {
            if (thread.gone == null and thread.age < Thread.landed + flash_wait) return true;
        }
        return false;
    }

    pub fn spit(h: *Hazards, from: V, to: V, seed: f32, source: Source) void {
        pushEvicting(&h.gobs, .{ .from = from, .to = to, .seed = seed, .source = source });
    }

    pub fn pool(h: *Hazards, at: V, seed: f32, source: Source) void {
        pushEvicting(&h.puddles, .{ .pos = at, .seed = seed, .source = source });
    }

    pub fn poolUnder(h: *const Hazards, foe: *const Foe, slot: usize, area: *arena.Arena) ?*const Puddle {
        for (h.puddles.constSlice()) |*puddle| {
            if (!puddle.burns() or puddle.source.slot == slot or !foe.contactsNear(puddle.pos, puddle.pos, puddle.size())) continue;
            var bodies = foe.contacts();
            while (bodies.next()) |body| if (body.withinBodyAt(puddle.pos.y) and puddle.covers(body.pos, area)) return puddle;
        }
        return null;
    }

    pub fn hang(h: *Hazards, hero: V, count: usize, pit: Pit, area: *arena.Arena, random: std.Random) void {
        var left = count;
        var tries: usize = 40;
        while (left > 0 and tries > 0 and h.threads.len < h.threads.capacity()) : (tries -= 1) {
            const bearing = calc.randomHeading(random);
            const reach: f32 = if (left == count) 0 else calc.between(random, Thread.spread[0], Thread.spread[1]);
            const seed = calc.between(random, 0, std.math.tau);
            const lag = if (left == count) 0 else calc.between(random, 0, Thread.lag);
            const aimed = calc.offsetXZ(hero, bearing, reach);
            const at = area.walkingPoint(aimed);
            if (left == count) {
                left -= 1;
                if (h.clearOfThreads(at, 0.5 * Thread.gap)) h.threads.appendAssumeCapacity(.{ .pos = at, .seed = seed, .age = 0, .source = pit.source });
                continue;
            }
            if (distXZ(at, pit.pos) < pit.radius or !combat.sameLevel(at, hero) or !area.fitsAt(at, arena.actor_radius) or !h.clearOfThreads(at, Thread.gap)) continue;
            if (combat.acrossMist(pit.pos, at, area)) continue;
            h.threads.appendAssumeCapacity(.{ .pos = at, .seed = seed, .age = -lag, .source = pit.source });
            left -= 1;
        }
    }

    fn clearOfThreads(h: *const Hazards, at: V, gap: f32) bool {
        return for (h.threads.constSlice()) |thread| {
            if (thread.gone == null and distXZ(thread.pos, at) < gap) break false;
        } else true;
    }

    pub fn struggle(h: *Hazards) void {
        h.tug = 1;
        h.slacken(struggle_step);
    }

    pub fn tear(h: *Hazards) void {
        if (h.rooted()) h.slacken(h.root);
    }

    fn slacken(h: *Hazards, amount: f32) void {
        h.root = @max(0, h.root - amount);
        if (h.root == 0) h.grace = root_grace;
    }

    pub fn quench(h: *Hazards, slot: usize) void {
        for (h.gobs.slice()) |*gob| if (gob.source.slot == slot) gob.douse();
        var burning = false;
        for (h.puddles.slice()) |*puddle| {
            if (puddle.source.slot != slot) {
                burning = burning or puddle.burns();
                continue;
            }
            if (puddle.quenched_at == null) puddle.quenched_at = puddle.age;
        }
        if (!burning) h.burn = 0;
        if (h.held_source.slot == slot) h.tear();
        for (h.threads.slice()) |*thread| if (thread.source.slot == slot and thread.gone == null) {
            thread.gone = 0;
        };
    }

    pub fn step(h: *Hazards, hero: ?Target, foes: []const Foe, area: *arena.Arena, effects: *fx.Effects) Outcome {
        var out = Outcome{};
        h.stepGobs(hero, foes, area, effects, &out);
        h.stepPuddles(hero, area, &out);
        h.stepThreads(hero, area, effects, &out);
        if (h.rooted()) h.slacken(tick) else countDown(&h.grace);
        h.held = calc.approach(h.held, if (h.rooted()) 1 else 0, tick / 0.28, tick / 0.12);
        time.countDownBy(&h.tug, 1 / tug_fade);
        return out;
    }

    fn stepGobs(h: *Hazards, hero: ?Target, foes: []const Foe, area: *arena.Arena, effects: *fx.Effects, out: *Outcome) void {
        var i = h.gobs.len;
        while (Gob.nextLanding(&h.gobs, &i, hero, foes, area)) |landing| {
            out.struck = landing.struck orelse out.struck;
            out.landings.appendAssumeCapacity(landing.foot);
            if (landing.splash) |splash| out.splashes.appendAssumeCapacity(splash);
            if (area.floorClearance(landing.foot) > 0 and !fx.splashAt(effects, landing.foot, area, 16, 0.9))
                h.pool(landing.foot, landing.gob.seed, landing.gob.source);
        }
    }

    fn stepPuddles(h: *Hazards, hero: ?Target, area: *arena.Arena, out: *Outcome) void {
        var standing = false;
        var burning = false;
        var i = h.puddles.len;
        while (i > 0) {
            i -= 1;
            const puddle = &h.puddles.slice()[i];
            puddle.age += tick;
            if (puddle.age >= puddle.expires()) {
                _ = h.puddles.orderedRemove(i);
                continue;
            }
            burning = burning or puddle.burns();
            if (hero) |target| if (puddle.covers(target.pos, area)) {
                standing = standing or !target.dodging;
                h.tear();
            };
        }
        h.sear = if (burning) h.sear + tick else 0;
        if (h.sear >= burn_interval) {
            h.sear -= burn_interval;
            out.sears = true;
        }
        h.burn = if (standing) h.burn + tick else 0;
        if (h.burn < burn_interval) return;
        h.burn -= burn_interval;
        out.burn = burn_damage;
    }

    fn stepThreads(h: *Hazards, hero: ?Target, area: *arena.Arena, effects: *fx.Effects, out: *Outcome) void {
        var i = h.threads.len;
        while (i > 0) {
            i -= 1;
            const thread = &h.threads.slice()[i];
            if (thread.gone) |*age| {
                age.* += tick;
                if (age.* >= Thread.wither) _ = h.threads.orderedRemove(i);
                continue;
            }
            thread.age += tick;
            if (thread.age >= Thread.landed + Thread.hang) thread.gone = 0;
            if (!thread.sticky()) continue;
            for (h.puddles.constSlice()) |puddle| {
                if (puddle.covers(thread.pos, area)) {
                    thread.gone = 0;
                    break;
                }
            }
            const target = hero orelse continue;
            if (thread.gone != null or h.rooted() or h.grace > 0 or !target.vulnerable or target.dodging) continue;
            if (!combat.sameLevel(thread.pos, target.pos) or distXZ(thread.pos, target.pos) > Thread.thickness + target.radius) continue;
            thread.gone = 0;
            h.root = root_time;
            h.held_source = thread.source;
            h.tug = 1;
            out.snared = true;
            effects.burst(.goo, target.pos, zero, 8, 0.35);
        }
    }
};

const directions = 8;

fn bare(at: V) Target {
    return .{ .pos = at, .radius = arena.actor_radius, .vulnerable = true, .dodging = false };
}

const Yard = struct {
    area: *arena.Arena,
    h: Hazards = .{},
    effects: fx.Effects = .{},

    fn open() !Yard {
        return .{ .area = try arena.testArena() };
    }

    fn close(y: *Yard) void {
        y.area.destroy();
    }

    fn run(y: *Yard, hero: ?Target, seconds: f32) Outcome {
        var total = Outcome{};
        for (0..time.ticksOf(seconds)) |_| {
            const out = y.h.step(hero, &.{}, y.area, &y.effects);
            total.burn += out.burn;
            total.struck = total.struck orelse out.struck;
            total.snared = total.snared or out.snared;
        }
        return total;
    }
};

const mouth = v(0, 3, 0);

test "gobs evict the oldest survivor after a landing or quench" {
    var y = try Yard.open();
    defer y.close();
    for ([_]bool{ false, true }) |quench| {
        y.h = .{};
        for (0..Hazards.gob_capacity) |i| y.h.spit(mouth, zero, 0, .{ .slot = i });
        const first = &y.h.gobs.slice()[0];
        if (quench) {
            first.age = 0.1;
            y.h.quench(first.source.slot);
            first.doused = Gob.cool_time - tick;
        } else first.age = first.span() - tick;
        _ = y.h.step(null, &.{}, y.area, &y.effects);
        try std.testing.expectEqual(Hazards.gob_capacity - 1, y.h.gobs.len);
        for (Hazards.gob_capacity..Hazards.gob_capacity + 2) |i| y.h.spit(mouth, zero, 0, .{ .slot = i });
        for (y.h.gobs.constSlice(), 2..) |gob, i| try std.testing.expectEqual(i, gob.source.slot);
    }
}

test "a gob splashes in a pond but burns on the bridge above it" {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    var y = try Yard.open();
    defer y.close();
    try y.area.loadPlayable(&map, null);
    const deck = y.area.bridges()[0].deck(0, 0.5);
    const from = deck.add(mouth);
    try std.testing.expect(y.area.groundMap().wet(deck.x, deck.z));
    y.h.spit(from, deck, 1, .{});
    _ = y.run(null, 1);
    try std.testing.expectEqual(0, y.h.puddles.len);
    y.area.fellBridge(0);
    _ = y.area.advanceBridges(arena.bridge.fall_time);
    y.h.spit(from, deck, 1, .{});
    _ = y.run(null, 1);
    try std.testing.expectEqual(1, y.h.puddles.len);
    const pool = y.h.puddles.constSlice()[0];
    try std.testing.expectEqual(deck, pool.pos);
    try std.testing.expect(pool.covers(deck, y.area));
}

test "a gob lands where it was aimed, hits a hero who stays and misses one who walks" {
    var y = try Yard.open();
    defer y.close();
    for ([_]bool{ false, true }) |walks| {
        y.h = .{};
        var hero = bare(v(4, 0, 0));
        y.h.spit(mouth, hero.pos, 1, .{});
        try std.testing.expect(y.h.gobs.get(0).span() >= 0.5);
        var struck = false;
        while (y.h.gobs.len != 0) {
            if (walks) hero.pos.z += @import("hero_motion.zig").walk_speed * tick;
            struck = struck or y.h.step(hero, &.{}, y.area, &y.effects).struck != null;
        }
        try std.testing.expectEqual(!walks, struck);
        try std.testing.expectEqual(@as(usize, 1), y.h.puddles.len);
        if (walks) try std.testing.expect(distXZ(y.h.puddles.get(0).pos, v(4, 0, 0)) < 0.05);
    }
}

test "a gate blocks a gob even when its radius reaches through the bars" {
    var y = try Yard.open();
    defer y.close();
    var map = @import("world.zig").World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .iron_gate, .x = 0, .z = 5.88 });
    try y.area.loadPlayable(&map, null);
    for ([_]bool{ false, true }) |open| {
        if (open) {
            y.area.openGate(0);
            y.area.advanceGates(arena.Gate.lift_time);
        }
        for ([_]f32{ 6.34, 6.48 }) |z| {
            y.h = .{};
            const hero = bare(v(0, 0, z));
            y.h.spit(mouth, hero.pos, 1, .{});
            try std.testing.expectEqual(open, y.run(hero, 1).struck != null);
            if (!open) try std.testing.expect(y.h.puddles.constSlice()[0].pos.z < 5.88);
        }
    }
}

test "acid cannot burn across a fog door until the mist clears" {
    var y = try Yard.open();
    defer y.close();
    var map = try map_format.parse(
        \\version: 8
        \\start: 0 -3 0
        \\at: fog_door 0 0 w=1.7 top=2.4 boss=1
        \\at: mother_lantern 8 0 boss=1
    );
    defer map.deinit();
    try y.area.loadPlayable(&map, null);
    y.h.pool(v(0, 0, -0.395), 1, .{});
    const hero = bare(v(0, 0, 0.751));
    try std.testing.expectEqual(@as(u8, 0), y.run(hero, 1).burn);
    y.h.threads.appendAssumeCapacity(.{ .pos = hero.pos, .seed = 0, .age = Thread.landed });
    _ = y.run(null, tick);
    try std.testing.expect(y.h.threads.constSlice()[0].sticky());
    y.area.clearDoors(0);
    _ = y.run(null, tick);
    try std.testing.expect(!y.h.threads.constSlice()[0].sticky());
    try std.testing.expect(y.run(hero, 1).burn > 0);
}

test "puddle damage starts late, repeats while standing and stops on leaving" {
    var y = try Yard.open();
    defer y.close();
    y.h.pool(zero, 1, .{});
    for (0..directions) |i| {
        const angle = std.math.tau * @as(f32, @floatFromInt(i)) / directions;
        const out = calc.heading(angle, 0);
        y.h.puddles.slice()[0].age = 1;
        try std.testing.expectEqual(@as(u8, 0), y.run(bare(out.scale(0.5)), burn_interval - 0.05).burn);
        try std.testing.expectEqual(@as(u8, 0), y.run(bare(out.scale(Puddle.radius + 0.02)), 1).burn);
        try std.testing.expectEqual(2 * burn_damage, y.run(bare(out.scale(Puddle.radius - 0.02)), 2 * burn_interval + 0.05).burn);
        _ = y.run(null, tick);
    }
    var rolling = bare(zero);
    rolling.dodging = true;
    y.h.puddles.slice()[0].age = 1;
    try std.testing.expectEqual(@as(u8, 0), y.run(rolling, 1).burn);
    _ = y.run(null, Puddle.life);
    try std.testing.expectEqual(@as(usize, 0), y.h.puddles.len);
}

test "puddles overlap without stacking damage and the oldest gives way past the cap" {
    var y = try Yard.open();
    defer y.close();
    for (0..Hazards.puddle_capacity + 3) |_| y.h.pool(zero, 1, .{});
    try std.testing.expectEqual(@as(usize, Hazards.puddle_capacity), y.h.puddles.len);
    try std.testing.expectEqual(burn_damage, y.run(bare(zero), burn_interval + 0.05).burn);
}

test "threads glint before they fall, catch only a hero who touches them and always let go" {
    var y = try Yard.open();
    defer y.close();
    y.h.threads.appendAssumeCapacity(.{ .pos = zero, .seed = 0, .age = 0 });
    try std.testing.expect(!y.run(bare(zero), Thread.landed - 0.05).snared);
    try std.testing.expect(!y.run(bare(v(0.8, 0, 0)), 0.5).snared);
    var rolling = bare(zero);
    rolling.dodging = true;
    try std.testing.expect(!y.run(rolling, 0.5).snared);
    try std.testing.expect(y.run(bare(zero), 0.05).snared);
    try std.testing.expect(y.h.rooted() and y.h.holdsFlash());
    _ = y.run(bare(zero), root_time);
    try std.testing.expect(!y.h.rooted());
    try std.testing.expectEqual(@as(usize, 0), y.h.threads.len);
}

test "struggling shortens a root, and a freed hero cannot be caught again at once" {
    var y = try Yard.open();
    defer y.close();
    y.h.root = root_time;
    var presses: usize = 0;
    while (y.h.rooted()) : (presses += 1) y.h.struggle();
    try std.testing.expectEqual(@as(usize, @intFromFloat(@ceil(root_time / struggle_step))), presses);
    y.h.threads.appendAssumeCapacity(.{ .pos = zero, .seed = 0, .age = Thread.landed });
    try std.testing.expect(!y.run(bare(zero), root_grace - 0.1).snared);
    try std.testing.expect(y.run(bare(zero), 0.2).snared);
}

test "a thread landing in goo dissolves before catching the hero" {
    var y = try Yard.open();
    defer y.close();
    y.h.pool(zero, 1, .{});
    y.h.threads.appendAssumeCapacity(.{ .pos = zero, .seed = 0, .age = Thread.landed - tick / 2 });
    const out = y.h.step(bare(zero), &.{}, y.area, &y.effects);
    try std.testing.expect(!out.snared and !y.h.rooted() and y.h.threads.constSlice()[0].gone != null);
}

test "goo dissolves threads and frees a hero they hold" {
    var y = try Yard.open();
    defer y.close();
    y.h.threads.appendAssumeCapacity(.{ .pos = v(0.5, 0, 0), .seed = 0, .age = 3 });
    y.h.threads.appendAssumeCapacity(.{ .pos = v(3, 0, 0), .seed = 0, .age = 3 });
    y.h.root = root_time;
    y.h.pool(zero, 1, .{});
    _ = y.run(bare(zero), Thread.wither + 2 * Puddle.grow);
    try std.testing.expect(!y.h.rooted());
    try std.testing.expectEqual(@as(usize, 1), y.h.threads.len);
    try std.testing.expectEqual(@as(f32, 3), y.h.threads.get(0).pos.x);
}

test "a volley puts one thread on the hero and keeps gaps wide enough to walk through" {
    var y = try Yard.open();
    defer y.close();
    var prng = std.Random.DefaultPrng.init(7);
    const pit = Pit{ .pos = v(2.5, 0, 0), .radius = 2 };
    for (0..20) |_| {
        y.h = .{};
        y.h.hang(zero, 7, pit, y.area, prng.random());
        const threads = y.h.threads.constSlice();
        try std.testing.expect(threads.len >= 4);
        try std.testing.expectEqual(zero.x, threads[0].pos.x);
        for (threads, 0..) |a, i| {
            if (i > 0) try std.testing.expect(distXZ(a.pos, pit.pos) >= pit.radius);
            for (threads[0..i]) |b| try std.testing.expect(distXZ(a.pos, b.pos) >= Thread.gap);
        }
        try std.testing.expect(y.h.holdsFlash());
    }
}

test "quenching a growing puddle stops its burn and fades from its current size and opacity" {
    var y = try Yard.open();
    defer y.close();
    y.h.pool(zero, 1, .{});
    const hero = bare(zero);
    _ = y.run(hero, 0.04);
    const pool = &y.h.puddles.constSlice()[0];
    const size = pool.size();
    const shown = pool.shown();
    try std.testing.expect(size < Puddle.radius and shown > 0 and shown < 1);
    try std.testing.expect(pool.covers(zero, y.area) and y.h.burn > 0);
    y.h.quench(0);
    try std.testing.expect(!pool.covers(zero, y.area) and y.h.burn == 0);
    try std.testing.expectEqual(size, pool.size());
    try std.testing.expectEqual(shown, pool.shown());
    try std.testing.expectEqual(@as(u8, 0), y.run(hero, Puddle.fade / 2).burn);
    try std.testing.expectEqual(@as(usize, 1), y.h.puddles.len);
    try std.testing.expectEqual(size, pool.size());
    try std.testing.expectApproxEqAbs(0.5 * shown, pool.shown(), 0.001);
    y.h.quench(0);
    try std.testing.expectEqual(@as(u8, 0), y.run(hero, Puddle.fade / 2 + tick).burn);
    try std.testing.expectEqual(@as(usize, 0), y.h.puddles.len);
}

test "quenching a fading puddle preserves its natural fade and expiry" {
    var y = try Yard.open();
    defer y.close();
    y.h.pool(zero, 1, .{});
    const pool = &y.h.puddles.slice()[0];
    pool.age = Puddle.life - 0.75 * Puddle.fade;
    const shown = pool.shown();
    try std.testing.expect(pool.burns() and shown < 1);
    y.h.quench(0);
    try std.testing.expect(!pool.burns());
    try std.testing.expectEqual(shown, pool.shown());
    _ = y.run(null, 0.25 * Puddle.fade);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), pool.shown(), 0.001);
    _ = y.run(null, 0.5 * Puddle.fade + tick);
    try std.testing.expectEqual(@as(usize, 0), y.h.puddles.len);
}

test "quenched hazards do no more harm and fade instead of vanishing" {
    var y = try Yard.open();
    defer y.close();
    y.h.spit(mouth, v(3, 0, 0), 1, .{});
    y.h.pool(zero, 1, .{});
    y.h.threads.appendAssumeCapacity(.{ .pos = v(1, 0, 0), .seed = 0, .age = 3 });
    _ = y.run(null, 0.2);
    y.h.quench(0);
    _ = y.run(null, 0.1);
    const fading = [_]f32{ y.h.gobs.get(0).shown(), y.h.puddles.get(0).shown(), y.h.threads.get(0).shown() };
    for (fading) |shown| try std.testing.expect(shown > 0 and shown < 1);
    const out = y.run(bare(v(1, 0, 0)), Puddle.fade);
    try std.testing.expect(!out.snared and out.burn == 0);
    try std.testing.expectEqual(@as(usize, 0), y.h.gobs.len + y.h.puddles.len + y.h.threads.len);
}
