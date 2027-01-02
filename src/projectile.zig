const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const bow = @import("bow.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const foe_model = @import("foe.zig");
const slime_model = @import("slime.zig");

const tick = @import("sim_time.zig").tick;
const V = rl.Vector3;
const Foe = foe_model.Foe;
const foe_kind = @import("foe_kind.zig");

pub const BowShot = struct { weight: combat.Weight, pull: f32, speed: f32, reach: f32, feedback: combat.Feedback };

pub const Flight = struct {
    pub const tip_radius: f32 = 0.04;

    tip: V,
    dir: V,
    distance: f32 = 0,
    stopped: ?f32 = null,

    const Step = struct { to: V, distance: f32, reach: f32 };

    pub fn headingXZ(f: Flight) V {
        return calc.dirXZ(calc.zero, f.dir);
    }

    pub fn reflect(f: *Flight) void {
        f.* = .{ .tip = f.tip, .dir = f.dir.negate() };
    }

    pub fn step(f: Flight, stride: f32, reach: f32) Step {
        const distance = @min(stride, reach - f.distance);
        return .{ .to = f.tip.add(f.dir.scale(distance)), .distance = distance, .reach = reach };
    }

    fn age(f: *Flight, fade_time: f32) enum { flying, fading, faded } {
        const elapsed = (f.stopped orelse return .flying) + tick;
        if (elapsed >= fade_time) return .faded;
        f.stopped = elapsed;
        return .fading;
    }

    pub fn opacity(f: Flight, near: f32, far: f32, fade_time: f32) f32 {
        return calc.ramp(f.distance, near, far) * (1 - calc.ramp(f.stopped orelse 0, 0, fade_time));
    }

    pub fn advance(f: *Flight, next: Step, contact: ?f32, area: *arena.Arena) bool {
        const fraction = contact orelse 1;
        const end = rl.math.vector3Lerp(f.tip, next.to, fraction);
        if (blockedTip(f.tip, end, area)) |stopped_at| {
            f.distance += rl.math.vector3Distance(f.tip, stopped_at);
            f.tip = stopped_at;
            f.stopped = 0;
            return false;
        }
        f.tip = end;
        f.distance += fraction * next.distance;
        if (contact != null or f.distance >= next.reach) f.stopped = 0;
        return true;
    }

    pub fn blockedTip(from: V, to: V, area: *arena.Arena) ?V {
        if (area.clearStrike(from, to)) return null;
        var low: f32 = 0;
        var high: f32 = 1;
        var span = rl.math.vector3Distance(from, to);
        while (high - low > 1.0 / 16.0 or span > tip_radius) : (span *= 0.5) {
            const middle = (low + high) * 0.5;
            if (area.clearStrike(from, rl.math.vector3Lerp(from, to, middle))) low = middle else high = middle;
        }
        return rl.math.vector3Lerp(from, to, low);
    }
};

pub const HeroTarget = struct { before: V, now: V };

pub const Spine = Dart(.{ .speed = 17, .length = 0.85, .owner = .spine_spitter, .blow = foe_model.spine_blow });
pub const Quarrel = Dart(.{ .speed = 19, .length = 0.56, .owner = .bandit_crossbowman, .blow = foe_model.bow_blows.get(.shoot) });

const DartRule = struct { speed: f32, length: f32, owner: foe_model.FoeKind, blow: foe_model.Blow };

fn Dart(comptime rule: DartRule) type {
    return struct {
        pub const speed = rule.speed;
        pub const length = rule.length;
        pub const owner = rule.owner;
        pub const blow = rule.blow;
        pub const reach = blow.reach;
        const contact_radius: f32 = 0.068;
        pub const vanish: f32 = 0.10;

        pub const slots_per_shooter = count: {
            const lifetime = 2 * reach / speed + vanish;
            const spacing = @max(blow.tell, tick);
            break :count @import("sim_time.zig").overlap(lifetime, spacing);
        };

        const Self = @This();

        flight: Flight,
        reflected: bool = false,

        pub fn opacity(s: Self) f32 {
            return s.flight.opacity(0, length, vanish);
        }

        pub fn span(s: Self) f32 {
            return @min(s.flight.distance, length);
        }

        pub fn next(s: *const Self) Flight.Step {
            return s.flight.step(speed * tick, reach);
        }

        pub fn advance(s: *Self, target: ?HeroTarget, area: *arena.Arena) enum { clear, cover, hero } {
            const ahead = s.next();
            const at = if (target) |hero| heroContact(s.flight.tip, ahead.to, hero, contact_radius, area) else null;
            if (!s.flight.advance(ahead, at, area)) return .cover;
            return if (at == null) .clear else .hero;
        }
    };
}

fn heroContact(from: V, to: V, hero: HeroTarget, radius: f32, area: *arena.Arena) ?f32 {
    const span = [2]f32{ combat.hero_torso_span[0] - radius, combat.hero_torso_span[1] + radius };
    const fraction = bodyContact(from.subtract(hero.before), to.subtract(hero.now), span, arena.actor_radius + radius) orelse return null;
    const hit = from.lerp(to, fraction);
    const pos = hero.before.lerp(hero.now, fraction);
    const height = std.math.clamp(hit.y - pos.y, combat.hero_torso_span[0], combat.hero_torso_span[1]);
    return if (area.clearStrike(hit, rl.Vector3.init(pos.x, pos.y + height, pos.z))) fraction else null;
}

fn bodyContact(from: V, to: V, span: [2]f32, girth: f32) ?f32 {
    var interval = arena.Interval{};
    if (!interval.slab(from.y, to.y, span[0], span[1]) or
        !interval.octagon(from.x, from.z, to.x, to.z, girth, girth)) return null;
    return interval.low;
}

pub const Fireball = struct {
    const imp = @import("fire_imp.zig");
    pub const speed: f32 = 4.1;
    pub const radius: f32 = 0.32;
    pub const vanish: f32 = 0.43;
    flight: Flight,
    lift: f32 = 1.4,
    thrower: usize = foe_kind.nobody,
    reflected: bool = false,

    pub fn opacity(b: Fireball) f32 {
        return b.flight.opacity(0, 0.31, vanish);
    }

    pub fn sputter(b: Fireball) f32 {
        const age = b.flight.stopped orelse return 0;
        return calc.ramp(age, 0, vanish);
    }

    pub fn flare(b: Fireball) f32 {
        const t = b.sputter();
        return 1 + 0.57 * calc.arch(calc.ramp(t, 0, 0.31)) + 0.24 * @sin(t * 29) * calc.arch(t);
    }

    pub const Event = union(enum) { clear, bounce, cover, hero, expired, foe: ProjectileHit };

    pub fn advance(b: *Fireball, target: ?HeroTarget, foes: []const Foe, area: *arena.Arena) Event {
        var next = b.flight.step(speed * tick, imp.ball_range);
        b.lift -= 13.5 * tick;
        next.to.y += b.lift * tick;
        const floor = area.floorBelow(next.to) + radius;
        const bounce = next.to.y <= floor and floor <= b.flight.tip.y + 0.08 and b.lift < 0;
        if (bounce) {
            next.to.y = floor;
            b.lift = std.math.clamp(-b.lift * 0.92, 3.4, 4.65);
        }
        const hero_at = if (target) |hero| heroContact(b.flight.tip, next.to, hero, radius, area) else null;
        const foe_hit = (Targets{ .foes = foes, .radius = radius, .spare = b.thrower }).nearest(b.flight.tip, next.to, area);
        const foe_first = if (foe_hit) |hit| hero_at == null or hit.contact.fraction < hero_at.? else false;
        if (!b.flight.advance(next, if (foe_first) foe_hit.?.contact.fraction else hero_at, area)) return .cover;
        if (foe_first) return .{ .foe = foe_hit.? };
        if (hero_at != null) return .hero;
        if (b.flight.stopped != null) return .expired;
        return if (bounce) .bounce else .clear;
    }
};

pub const Firebolt = struct {
    lightning: u8 = 0,
    flight: Flight,
    damage: f64,
    aimed: bool = false,
    emergence: f32 = 0,
    muzzle: ?V = null,
    staff: bool = false,
    struck: bool = false,

    pub fn visiblePoint(b: *const Firebolt, behind: f32) V {
        const distance = @max(0, b.flight.distance - behind);
        const at = b.flight.tip.subtract(b.flight.dir.scale(b.flight.distance - distance));
        const start = b.muzzle orelse return at;
        const travel = @max(0, distance - b.emergence);
        const from_tip = start.add(b.flight.dir.scale(travel));
        const blend = calc.ease(travel, 0, if (b.staff) 3.25 else 1.32);
        return from_tip.lerp(at, blend);
    }

    pub const trail_length = 1.47;

    pub fn trailPoint(b: *const Firebolt, u: f32) V {
        const spent = calc.ramp(b.flight.stopped orelse 0, 0, fade_time);
        const length = @min(trail_length, @max(0, b.flight.distance - b.emergence)) * (1 - spent);
        const rise = length * u * u * 0.102;
        const lag = b.center().subtract(b.visiblePoint(0));
        return b.visiblePoint(length * u).add(lag.scale(1 - u)).add(V.init(0, rise, 0));
    }

    pub fn center(b: *const Firebolt) V {
        return b.visiblePoint(0).subtract(b.flight.dir.scale(0.19 * b.burst()));
    }

    pub fn burst(b: *const Firebolt) f32 {
        if (!b.struck) return 0;
        const age = b.flight.stopped orelse return 0;
        return calc.window(age, 0, 0.026, 0.037, fade_time);
    }

    pub const pitch: f32 = -0.055;
    pub const speed: f32 = 17;
    const launch_speed: f32 = 10.75;
    const rise_distance: f32 = 1.98;
    pub const reach: f32 = 13;
    pub const fade_time: f32 = 0.225;
    pub const capacity = @import("hero_action.zig").castOverlap(rise_distance / launch_speed + (reach - rise_distance) / speed + fade_time) + 1;

    pub fn opacity(b: Firebolt) f32 {
        const clear = std.math.clamp(0.70 * b.emergence, 0.17, 0.42);
        return @max(b.burst(), b.flight.opacity(launch_speed * tick, clear, fade_time));
    }

    pub fn steer(b: *Firebolt, foes: []const Foe, area: *arena.Arena) void {
        if (b.aimed) return;
        const heading = b.flight.headingXZ();
        const from = b.flight.tip;
        b.flight.dir = if (ignitable(from, heading, reach - b.flight.distance, foes, area)) |mark| mark.subtract(from).normalize() else tilted(heading, pitch);
    }

    pub fn ignitable(from: V, heading: V, range: f32, foes: []const Foe, area: *arena.Arena) ?V {
        return openMark(from, heading, range, .firebolt, pitch, foes, area);
    }

    pub fn advance(b: *Firebolt, foes: []const Foe, area: *arena.Arena) Impact {
        const velocity = std.math.lerp(launch_speed, speed, calc.ease(b.flight.distance, 0, rise_distance));
        const result = advanceHero(&b.flight, b.flight.step(velocity * tick, reach), foes, area);
        if (result != .clear) {
            b.struck = true;
            b.muzzle = null;
        }
        return result;
    }
};

test "Firebolt trail follows the staff crown through the bend and retracts at impact" {
    const crown = V.init(0.08, 2.45, 0.52);
    var bolt = Firebolt{ .flight = .{ .tip = V.init(0, 1, 0.55), .dir = V.init(0, 0, 1) }, .damage = 1, .staff = true, .muzzle = crown, .emergence = 0.20 };
    for (0..41) |i| {
        bolt.flight.distance = calc.number(i) * 0.1;
        bolt.flight.tip.z = 0.55 + bolt.flight.distance;
        try std.testing.expect(bolt.center().distance(bolt.trailPoint(0)) < 0.0001);
        var last = bolt.center();
        for (1..6) |j| {
            const point = bolt.trailPoint(calc.number(j) / 5);
            try std.testing.expect(point.z <= last.z + 0.0001 and point.z >= crown.z - 0.0001);
            try std.testing.expect(point.y >= last.y - 0.0001);
            last = point;
        }
    }
    bolt.struck = true;
    bolt.flight.stopped = Firebolt.fade_time * 0.5;
    try std.testing.expect(bolt.center().distance(bolt.trailPoint(1)) < Firebolt.trail_length * 0.55);
    bolt.flight.stopped = Firebolt.fade_time;
    try std.testing.expect(bolt.center().distance(bolt.trailPoint(1)) < 0.0001);
}

test "Firebolt accelerates away from the posed tip and fades without a burst at full reach" {
    var world = @import("world.zig").World{};
    defer world.deinit();
    const area = try arena.Arena.loaded(&world);
    defer area.destroy();
    const origin = V.init(0.08, 1.2, 0.63);
    var bolt = Firebolt{ .flight = .{ .tip = V.init(0, 1, 0), .dir = V.init(0, 0, 1) }, .muzzle = origin, .emergence = origin.z, .damage = 1 };
    const start = bolt.center();
    try std.testing.expectEqual(origin, start);
    try std.testing.expectEqual(0, bolt.opacity());
    var previous: f32 = 0;
    var peak: f32 = 0;
    for (0..@import("sim_time.zig").ticksOf(1.2)) |_| {
        if (bolt.flight.stopped != null) break;
        const before = bolt.flight.distance;
        _ = bolt.advance(&.{}, area);
        const stride = bolt.flight.distance - before;
        if (bolt.flight.stopped == null) try std.testing.expect(stride >= previous - 0.00001);
        if (bolt.flight.distance <= bolt.emergence) try std.testing.expectEqual(start, bolt.center());
        if (bolt.flight.distance >= bolt.emergence and bolt.flight.stopped == null) try std.testing.expectEqual(1, bolt.opacity());
        previous = stride;
        peak = @max(peak, stride);
    }
    try std.testing.expect(peak > 1.3 * Firebolt.launch_speed * tick);
    try std.testing.expectApproxEqAbs(Firebolt.reach, bolt.flight.distance, 0.001);
    try std.testing.expect(!bolt.struck and bolt.burst() == 0);
    bolt.flight.stopped = Firebolt.fade_time / 2;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), bolt.opacity(), 0.001);
}

pub const Arrow = struct {
    weapon: @import("progression.zig").Item = .bow,
    reach_scale: f32 = 1,
    speed_scale: f32 = 1,
    flight: Flight,
    shot: *const BowShot,
    charge: ?Charge = null,
    aimed: bool = false,

    pub const Charge = struct {
        element: arena.Element,
        age: f32 = 0,

        pub fn strength(c: Charge) f32 {
            return calc.ramp(c.age, 0, 0.1);
        }
    };

    pub fn initialCharge(weapon: @import("progression.zig").Item, ammo: @import("progression.zig").Ammo) ?arena.Element {
        if (ammo == .ice) return .frost;
        return if (weapon == .flame_bow) .fire else null;
    }

    const Outcome = union(enum) { clear, cover, foe: ProjectileHit, ricochet: V };
    const bounce_gap: f32 = 0.02;

    pub const fade_time: f32 = 0.15;
    const limits = limits: {
        const actions = @import("hero_action.zig");
        const stats = actions.Stats{ .modifiers = @import("progression.zig").maximum_bonuses.modifiers };
        const scale = stats.factor(.bow_reach);
        var longest: f32 = 0;
        var flight: f32 = 0;
        var release = std.math.inf(f32);
        for (std.enums.values(actions.Action)) |action| {
            const shot = action.shot() orelse continue;
            longest = @max(longest, shot.reach * scale);
            flight = @max(flight, shot.reach / shot.speed * scale);
            release = @min(release, shot.weight.time * shot.weight.contact);
        }
        break :limits .{ .reach = longest, .flight = flight, .release = release };
    };
    pub const longest_reach = limits.reach;
    pub const capacity = @import("sim_time.zig").overlap(limits.flight + fade_time, limits.release) + 1;

    pub fn opacity(a: Arrow) f32 {
        return a.flight.opacity(bow.arrow_length * 0.4, bow.arrow_length * 1.75, fade_time);
    }

    pub fn speed(a: Arrow) f32 {
        return a.shot.speed * a.speed_scale;
    }

    fn reach(a: Arrow) f32 {
        return a.shot.reach * a.reach_scale;
    }

    pub fn carries(a: Arrow) ?arena.Element {
        return if (a.charge) |charge| charge.element else null;
    }

    pub fn seeker(a: Arrow) arena.Arena.Seeker {
        return .{ .arrow = a.carries() };
    }

    pub fn burning(a: Arrow) bool {
        return a.carries() == .fire;
    }

    pub fn take(a: *Arrow, element: ?arena.Element) void {
        if (a.carries() != element) a.charge = if (element) |taken| .{ .element = taken } else null;
    }

    pub fn crossed(a: *Arrow, passage: *const arena.Arena.Passage, foes: []const Foe, area: *arena.Arena) void {
        a.take(passage.carries());
        if (passage.changed and a.flight.stopped == null) a.steer(foes, area);
    }

    pub fn steer(a: *Arrow, foes: []const Foe, area: *arena.Arena) void {
        if (!a.aimed) a.flight.dir = loft(a.flight.tip, a.flight.headingXZ(), a.reach() - a.flight.distance, a.seeker(), foes, area);
    }

    pub fn advance(a: *Arrow, foes: []const Foe, area: *arena.Arena) Outcome {
        return a.advanceAgainst(.{ .foes = foes }, area);
    }

    fn advanceAgainst(a: *Arrow, targets: Targets, area: *arena.Arena) Outcome {
        if (a.charge) |*charge| charge.age += tick;
        const lead = if (a.flight.distance == 0) bow.arrow_length else 0;
        const next = a.flight.step(a.speed() * tick + lead, a.reach());
        if (a.ricochet(next, targets, area)) |at| return .{ .ricochet = at };
        return switch (targets.advance(&a.flight, next, area)) {
            inline else => |hit, tag| @unionInit(Outcome, @tagName(tag), hit),
        };
    }

    pub const Course = struct {
        const past_bounce: f32 = 2.6;
        pub const spacing: f32 = 0.55;
        pub const Mote = struct { at: V, along: f32 };
        motes: std.BoundedArray(Mote, @intFromFloat(@ceil(limits.reach / spacing))) = .{},
    };

    pub fn course(nocked: Arrow, slots: []const Foe, area: *arena.Arena) Course {
        const foes = slots[0..Foe.liveEnd(slots)];
        var nearby: std.BoundedArray(usize, foe_kind.slots) = .{};
        const steps = @ceil(nocked.reach() / (nocked.speed() * tick));
        const tip = nocked.flight.tip;
        const straight = area.ricochetStones().len == 0;
        const end = if (straight) tip.add(nocked.flight.headingXZ().scale(nocked.reach())) else tip;
        const padding = (steps + 1) * bounce_gap + if (straight) 0 else nocked.reach();
        var cache = foe_model.Contacts.Cache{};
        for (foes, 0..) |*foe, i| {
            if (foe.hp == 0 or !inBounds(foe, tip, end, shellRadius(foe), padding, &cache)) continue;
            nearby.append(i) catch return nocked.trace(.{ .foes = foes, .cache = &cache }, area);
        }
        return nocked.trace(.{ .foes = foes, .indices = nearby.constSlice(), .cache = &cache }, area);
    }

    fn trace(nocked: Arrow, targets: Targets, area: *arena.Arena) Course {
        var a = nocked;
        var out = Course{};
        var end = a.reach();
        var next = bow.arrow_length + Course.spacing;
        while (a.flight.stopped == null and a.flight.distance < end) {
            const from = a.flight.tip;
            const start = a.flight.distance;
            const outcome = a.advanceAgainst(targets, area);
            const passage = area.passage(from, a.flight.tip, a.seeker());
            const stride = a.flight.distance - start;
            while (next <= a.flight.distance and next <= end) : (next += Course.spacing) {
                out.motes.appendAssumeCapacity(.{ .at = from.lerp(a.flight.tip, if (stride == 0) 1 else (next - start) / stride), .along = next / a.reach() });
            }
            if (passage.switches) return out;
            switch (outcome) {
                .ricochet => {
                    if (end < a.reach()) return out;
                    end = @min(end, a.flight.distance + Course.past_bounce);
                },
                .cover, .foe => return out,
                .clear => {},
            }
            a.crossed(&passage, targets.foes, area);
        }
        return out;
    }

    // A bounce spends the whole step, so no path between stones outlasts a straight one.
    fn ricochet(a: *Arrow, next: Flight.Step, targets: Targets, area: *arena.Arena) ?V {
        const from = a.flight.tip;
        const bounce = area.bounceOff(from, next.to) orelse return null;
        const face = from.lerp(next.to, bounce.fraction);
        const at = face.add(bounce.normal.scale(bounce_gap));
        if (targets.nearest(from, at, area) != null or !area.clearStrike(from, at)) return null;
        a.flight.tip = at;
        a.flight.distance += next.distance;
        a.flight.dir = a.flight.dir.subtract(bounce.normal.scale(2 * a.flight.dir.dotProduct(bounce.normal)));
        a.aimed = false;
        a.steer(targets.foes, area);
        if (a.flight.distance >= next.reach) a.flight.stopped = 0;
        return face;
    }
};

const FoeContact = struct { fraction: f32, body: foe_model.Contact };

fn shellRadius(foe: *const Foe) ?f32 {
    return if (foe.family() == .slime) slime_model.shellRadius(foe.tune().size) / @sqrt(foe.slimeStretch()) else null;
}

fn inBounds(foe: *const Foe, from: V, to: V, shell: ?f32, padding: f32, cache: ?*foe_model.Contacts.Cache) bool {
    if (!foe.single()) return foe.contactsNearCached(from, to, padding, cache);
    const radius = (shell orelse foe.girth()) + padding;
    return arena.segmentNear(from, to, foe.pos.x, foe.pos.z, radius, radius);
}

pub fn foeContact(tip: V, next: V, foe: *const Foe, area: *arena.Arena) ?FoeContact {
    return segmentContact(tip, next, 0, foe, area, null);
}

fn segmentContact(tip: V, next: V, radius: f32, foe: *const Foe, area: *arena.Arena, cache: ?*foe_model.Contacts.Cache) ?FoeContact {
    const shell = shellRadius(foe);
    if (!inBounds(foe, tip, next, shell, radius, cache)) return null;
    const single = foe.single();
    var first: ?FoeContact = null;
    var ordinary: foe_model.Contacts = undefined;
    const bodies = if (cache != null and foe.towering()) cache.?.forFoe(foe, .all) else blk: {
        ordinary = foe.contacts();
        break :blk &ordinary;
    };
    while (bodies.next()) |body| {
        const pos = body.pos;
        const girth = (shell orelse body.radius) + radius;
        if (!single and !arena.segmentNear(tip, next, pos.x, pos.z, girth, girth)) continue;
        const span = foe.bodySpan(body);
        const fraction = bodyContact(tip.subtract(pos), next.subtract(pos), .{ span[0] - radius, span[1] + radius }, girth) orelse continue;
        if (first != null and fraction >= first.?.fraction) continue;
        const hit = tip.lerp(next, fraction);
        const height = if (radius == 0) hit.y else std.math.clamp(hit.y, pos.y + span[0], pos.y + span[1]);
        if (!area.clearStrike(hit, .init(pos.x, height, pos.z))) continue;
        first = .{ .fraction = fraction, .body = body };
    }
    return first;
}

test "an arrow preview reuses boss contacts without changing hits or near misses" {
    const area = try arena.Arena.loaded(&.{});
    defer area.destroy();
    var foes = [_]Foe{.spawn(.mother_lantern, V.init(0, 0, 3))};
    foes[0].initMotion(area);
    const Shot = struct { x: f32, dx: f32 = 0 };
    for ([_]Shot{ .{ .x = 0 }, .{ .x = 5 }, .{ .x = 5, .dx = 1 } }) |shot| {
        const arrow = Arrow{
            .flight = .{ .tip = V.init(shot.x, 0.6, -5), .dir = V.init(shot.dx, 0, 1).normalize() },
            .shot = &@import("hero_action.zig").charged_shot,
        };
        const full = arrow.trace(.{ .foes = &foes }, area);
        const preview = arrow.course(&foes, area);
        try std.testing.expectEqualSlices(Arrow.Course.Mote, full.motes.constSlice(), preview.motes.constSlice());
        try std.testing.expectEqual(shot.x == 0, preview.motes.len < arrow.course(&.{}, area).motes.len);
    }
}

test "arrow preview skips empty tails and still hits a foe beyond vacant slots" {
    const area = try arena.Arena.loaded(&.{});
    defer area.destroy();
    const arrow = Arrow{
        .flight = .{ .tip = V.init(0, 0.6, 0), .dir = V.init(0, 0, 1) },
        .shot = &@import("hero_action.zig").charged_shot,
    };
    var slots = [_]Foe{foe_model.empty_slot} ** 5;
    try std.testing.expectEqual(0, Foe.liveEnd(&slots));
    const empty = arrow.course(&slots, area);
    slots[3] = .spawn(.slime, V.init(0, 0, 5));
    try std.testing.expectEqual(4, Foe.liveEnd(&slots));
    slots[1] = .spawn(.slime, V.init(-100, 0, 3));
    const sparse = arrow.course(&slots, area);
    const full = arrow.trace(.{ .foes = &slots }, area);
    try std.testing.expectEqualSlices(Arrow.Course.Mote, full.motes.constSlice(), sparse.motes.constSlice());
    const single = arrow.course(slots[3..4], area);
    try std.testing.expect(sparse.motes.len > 0 and sparse.motes.len < empty.motes.len);
    try std.testing.expectEqualSlices(Arrow.Course.Mote, single.motes.constSlice(), sparse.motes.constSlice());

    const crowd = try std.testing.allocator.alloc(Foe, foe_kind.slots + 1);
    defer std.testing.allocator.free(crowd);
    crowd[foe_kind.slots] = slots[3];
    for ([_]Foe{ slots[1], .spawn(.slime, V.init(0, 10, 5)) }) |other| {
        @memset(crowd[0..foe_kind.slots], other);
        const preview = arrow.course(crowd, area);
        const reference = arrow.trace(.{ .foes = crowd }, area);
        try std.testing.expectEqualSlices(Arrow.Course.Mote, reference.motes.constSlice(), preview.motes.constSlice());
        try std.testing.expectEqualSlices(Arrow.Course.Mote, single.motes.constSlice(), preview.motes.constSlice());
    }
}

test "a grazing projectile reaches the wider resting slime shell" {
    const area = try arena.Arena.loaded(&.{});
    defer area.destroy();
    var foe = Foe.spawn(.slime, V.init(0, 0, 0));
    const radius = slime_model.shellRadius(foe.tune().size);
    const x = (radius + radius / @sqrt(slime_model.rest_stretch)) / 2;
    try std.testing.expect(x > foe.girth());
    const from = V.init(x, 0.4, -1);
    const to = V.init(x, 0.4, 1);
    try std.testing.expect(foeContact(from, to, &foe, area) != null);
    foe.idle_weight = 0;
    try std.testing.expect(foeContact(from, to, &foe, area) == null);
}

pub const ProjectileHit = struct { index: usize, contact: FoeContact };

pub const Targets = struct {
    foes: []const Foe,
    radius: f32 = 0,
    spare: ?usize = null,
    indices: ?[]const usize = null,
    cache: ?*foe_model.Contacts.Cache = null,

    pub fn nearest(targets: Targets, from: V, to: V, area: *arena.Arena) ?ProjectileHit {
        var hit: ?ProjectileHit = null;
        const count = if (targets.indices) |indices| indices.len else targets.foes.len;
        for (0..count) |slot| {
            const i = if (targets.indices) |indices| indices[slot] else slot;
            const foe = &targets.foes[i];
            if (foe.hp == 0 or targets.spare == i) continue;
            const contact = segmentContact(from, to, targets.radius, foe, area, targets.cache) orelse continue;
            if (hit == null or contact.fraction < hit.?.contact.fraction) hit = .{ .index = i, .contact = contact };
        }
        return hit;
    }

    fn advance(targets: Targets, flight: *Flight, step: Flight.Step, area: *arena.Arena) Impact {
        const hit = targets.nearest(flight.tip, step.to, area);
        if (!flight.advance(step, if (hit) |landed| landed.contact.fraction else null, area)) return .cover;
        const landed = hit orelse return .clear;
        return .{ .foe = landed };
    }
};

const drop: f32 = 0.11;
const skimming_height: f32 = 0.8;
const steepest_tilt: f32 = 0.6;

fn tilted(heading: V, rise: f32) V {
    return V.init(heading.x, rise, heading.z).normalize();
}

pub fn loft(from: V, heading: V, reach: f32, seeker: arena.Arena.Seeker, foes: []const Foe, area: *arena.Arena) V {
    const fall: f32 = if (from.y - area.floorBelow(from) < skimming_height) 0 else -drop;
    const fallen = tilted(heading, fall);
    const mark = openMark(from, heading, reach, seeker, fall, foes, area) orelse return fallen;
    const rise = (mark.y - from.y) / calc.distXZ(from, mark);
    return if (@abs(rise) > steepest_tilt) fallen else tilted(heading, rise);
}

fn openMark(from: V, heading: V, reach: f32, seeker: arena.Arena.Seeker, fall: f32, foes: []const Foe, area: *arena.Arena) ?V {
    const mark = area.markAhead(from, heading, reach, seeker) orelse return null;
    if (Flight.blockedTip(from, mark, area)) |end| {
        if (!area.passage(from, end, seeker).switches) return null;
    }
    const out = calc.distXZ(from, mark);
    if ((Targets{ .foes = foes }).nearest(from, calc.offsetXZ(from, heading, out).add(.init(0, fall * out, 0)), area) != null) return null;
    return mark;
}

const Impact = union(enum) { clear, cover, foe: ProjectileHit };

pub fn advanceHero(flight: *Flight, step: Flight.Step, foes: []const Foe, area: *arena.Arena) Impact {
    return (Targets{ .foes = foes }).advance(flight, step, area);
}

pub fn nextFlying(list: anytype, index: *usize, fade_time: f32) ?*std.meta.Elem(@TypeOf(list.slice())) {
    while (index.* > 0) {
        index.* -= 1;
        const projectile = &list.slice()[index.*];
        switch (projectile.flight.age(fade_time)) {
            .flying => return projectile,
            .fading => {},
            .faded => _ = list.swapRemove(index.*),
        }
    }
    return null;
}

test "Firebolt emerges at the crown, moves forward and sheds the offset before impact" {
    const start = V.init(0.13, 1.01, 1.6);
    var bolt = Firebolt{ .flight = .{ .tip = V.init(0, 0.94, 0.55), .dir = V.init(0, 0, 1) }, .damage = 19, .emergence = 1.05, .muzzle = start };
    var previous = bolt.center();
    try std.testing.expect(previous.distance(start) < 0.001);
    for (1..25) |i| {
        bolt.flight.distance = calc.number(i) * 0.125;
        bolt.flight.tip.z = 0.55 + bolt.flight.distance;
        const center = bolt.center();
        try std.testing.expect(center.z >= previous.z and center.distance(previous) < 0.13);
        try std.testing.expect(bolt.visiblePoint(1.12).z >= start.z - 0.001);
        previous = center;
    }
    try std.testing.expect(bolt.center().distance(bolt.flight.tip) < 0.001);
    bolt.flight.stopped = 0.03;
    try std.testing.expectEqual(0, bolt.burst());
    bolt.struck = true;
    try std.testing.expect(bolt.burst() > 0.99);
    bolt.flight.distance = 0.17;
    bolt.muzzle = null;
    try std.testing.expect(bolt.opacity() > 0.99);
    bolt.flight.stopped = 0.095;
    try std.testing.expect(bolt.opacity() > 0 and bolt.opacity() < 1);
    bolt.flight.stopped = Firebolt.fade_time;
    try std.testing.expect(bolt.opacity() == 0 and bolt.burst() == 0);
}

test "a closed gate shields a golem even when its hitbox extends through the panel" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .iron_gate, .x = 0, .z = 5 });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    const foe = Foe.spawn(.golem, V.init(0, 0, 5.6));
    try std.testing.expect(area.fitsAt(foe.pos, arena.actor_radius));
    for ([_]bool{ false, true }) |open| {
        if (open) {
            area.openGate(0);
            area.advanceGates(arena.Gate.lift_time);
        }
        var flight = Flight{ .tip = .init(0, 1, 4.64), .dir = .init(0, 0, 1) };
        const result = advanceHero(&flight, flight.step(1, 3), &.{foe}, area);
        try std.testing.expect(if (open) result == .foe else result == .cover);
    }
}

test "cover on the first step leaves a visible length of projectile flight" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .wall, .x = 0, .z = 1, .shape = .{ .w = 2, .d = 0.2, .top = 2 } });
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    const start_at = V.init(0, combat.torso_y, 0);
    var flight = Flight{ .tip = start_at, .dir = .init(0, 0, 1) };
    const step = flight.step(2, 3);
    try std.testing.expect(!flight.advance(step, null, area));
    try std.testing.expect(flight.distance > 0 and flight.distance < step.distance);
    try std.testing.expectEqual(rl.math.vector3Distance(start_at, flight.tip), flight.distance);
    try std.testing.expect(flight.opacity(0, 1, Spine.vanish) > 0);
}
