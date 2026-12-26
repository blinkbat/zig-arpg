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
const spine_blow = foe_model.spine_blow;

pub const BowShot = struct { weight: combat.Weight, pull: f32, speed: f32, reach: f32, feedback: combat.Feedback };

pub const Flight = struct {
    tip: V,
    dir: V,
    distance: f32 = 0,
    stopped: ?f32 = null,

    const Step = struct { to: V, distance: f32, reach: f32 };

    pub fn headingXZ(f: Flight) V {
        return calc.dirXZ(calc.zero, f.dir);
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
        if (!area.clearStrike(f.tip, end)) {
            const stopped_at = coveredTip(f.tip, end, area);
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

    pub fn coveredTip(from: V, to: V, area: *arena.Arena) V {
        var low: f32 = 0;
        var high: f32 = 1;
        for (0..4) |_| {
            const middle = (low + high) * 0.5;
            if (area.clearStrike(from, rl.math.vector3Lerp(from, to, middle))) low = middle else high = middle;
        }
        return rl.math.vector3Lerp(from, to, low);
    }
};

pub const HeroTarget = struct { before: V, now: V };

pub const Spine = struct {
    pub const speed: f32 = 17;
    pub const length: f32 = 0.85;
    const contact_radius: f32 = 0.068;
    pub const vanish: f32 = 0.10;

    pub const slots_per_spitter = count: {
        const lifetime = spine_blow.reach / speed + vanish;
        const spacing = @max(spine_blow.tell, tick);
        break :count @import("sim_time.zig").overlap(lifetime, spacing);
    };

    flight: Flight,

    pub fn opacity(s: Spine) f32 {
        return s.flight.opacity(0, length, vanish);
    }

    pub fn span(s: Spine) f32 {
        return @min(s.flight.distance, length);
    }

    pub fn advance(s: *Spine, target: ?HeroTarget, area: *arena.Arena) enum { clear, cover, hero } {
        const next = s.flight.step(speed * tick, spine_blow.reach);
        const at = if (target) |hero| heroContact(s.flight.tip, next.to, hero, contact_radius, area) else null;
        if (!s.flight.advance(next, at, area)) return .cover;
        return if (at == null) .clear else .hero;
    }
};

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

    pub fn advance(b: *Fireball, target: ?HeroTarget, area: *arena.Arena) enum { clear, bounce, cover, hero, expired } {
        var next = b.flight.step(speed * tick, imp.ball_range);
        b.lift -= 13.5 * tick;
        next.to.y += b.lift * tick;
        const floor = area.floorBelow(next.to) + radius;
        const bounce = next.to.y <= floor and floor <= b.flight.tip.y + 0.08 and b.lift < 0;
        if (bounce) {
            next.to.y = floor;
            b.lift = std.math.clamp(-b.lift * 0.92, 3.4, 4.65);
        }
        const contact = if (target) |hero| heroContact(b.flight.tip, next.to, hero, radius, area) else null;
        if (!b.flight.advance(next, contact, area)) return .cover;
        if (contact != null) return .hero;
        if (b.flight.stopped != null) return .expired;
        return if (bounce) .bounce else .clear;
    }
};

pub const Firebolt = struct {
    flight: Flight,
    damage: f64,
    aimed: bool = false,

    pub const pitch: f32 = -0.055;
    const speed: f32 = 15;
    pub const reach: f32 = 13;
    pub const fade_time: f32 = 0.18;
    pub const capacity = @import("hero_action.zig").castOverlap(reach / speed + fade_time) + 1;

    pub fn opacity(b: Firebolt) f32 {
        return b.flight.opacity(0, 0.35, fade_time);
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
        return advanceHero(&b.flight, b.flight.step(speed * tick, reach), foes, area);
    }
};

pub const Arrow = struct {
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

    const Outcome = union(enum) { clear, cover, foe: ProjectileHit, ricochet: V };
    const bounce_gap: f32 = 0.02;

    pub const fade_time: f32 = 0.15;
    pub const capacity = capacity: {
        const hero_action = @import("hero_action.zig");
        const quick = hero_action.quick_shot;
        const charged = hero_action.charged_shot;
        const reach_scale = (hero_action.Stats{ .modifiers = @import("progression.zig").maximum_bonuses.modifiers }).factor(.bow_reach);
        const flight = @max(quick.reach / quick.speed, charged.reach / charged.speed) * reach_scale + fade_time;
        const release = @min(quick.weight.time * quick.weight.contact, charged.weight.time * charged.weight.contact);
        break :capacity @import("sim_time.zig").overlap(flight, release) + 1;
    };

    pub fn opacity(a: Arrow) f32 {
        return a.flight.opacity(bow.arrow_length * 0.4, bow.arrow_length * 1.75, fade_time);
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
        if (a.charge) |*charge| charge.age += tick;
        const lead = if (a.flight.distance == 0) bow.arrow_length else 0;
        const next = a.flight.step(a.shot.speed * a.speed_scale * tick + lead, a.reach());
        if (a.ricochet(next, foes, area)) |at| return .{ .ricochet = at };
        return switch (advanceHero(&a.flight, next, foes, area)) {
            inline else => |hit, tag| @unionInit(Outcome, @tagName(tag), hit),
        };
    }

    pub const Course = struct {
        const past_bounce: f32 = 2.6;
        const longest = longest: {
            const hero_action = @import("hero_action.zig");
            const stats = hero_action.Stats{ .modifiers = @import("progression.zig").maximum_bonuses.modifiers };
            break :longest @max(hero_action.quick_shot.reach, hero_action.charged_shot.reach) * stats.factor(.bow_reach);
        };
        pub const spacing: f32 = 0.55;
        pub const Mote = struct { at: V, along: f32 };
        motes: std.BoundedArray(Mote, @intFromFloat(@ceil(longest / spacing))) = .{},
    };

    // Where this arrow would fly, ending at the first thing it strikes or changes and shortly after its first bounce.
    pub fn course(nocked: Arrow, foes: []const Foe, area: *arena.Arena) Course {
        var a = nocked;
        var out = Course{};
        var end = a.reach();
        var next = bow.arrow_length + Course.spacing;
        while (a.flight.stopped == null and a.flight.distance < end) {
            const from = a.flight.tip;
            const start = a.flight.distance;
            const outcome = a.advance(foes, area);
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
            a.crossed(&passage, foes, area);
        }
        return out;
    }

    // A bounce spends the whole step, so no path between stones outlasts a straight one.
    fn ricochet(a: *Arrow, next: Flight.Step, foes: []const Foe, area: *arena.Arena) ?V {
        const from = a.flight.tip;
        const bounce = area.bounceOff(from, next.to) orelse return null;
        const face = from.lerp(next.to, bounce.fraction);
        const at = face.add(bounce.normal.scale(bounce_gap));
        if (nearestProjectileHit(foes, from, at, area) != null or !area.clearStrike(from, at)) return null;
        a.flight.tip = at;
        a.flight.distance += next.distance;
        a.flight.dir = a.flight.dir.subtract(bounce.normal.scale(2 * a.flight.dir.dotProduct(bounce.normal)));
        a.aimed = false;
        a.steer(foes, area);
        if (a.flight.distance >= next.reach) a.flight.stopped = 0;
        return face;
    }
};

const FoeContact = struct { fraction: f32, body: foe_model.Contact };

pub fn foeContact(tip: V, next: V, foe: *const Foe, area: *arena.Arena) ?FoeContact {
    const shell: ?f32 = if (foe.family() == .slime)
        slime_model.shellRadius(foe.tune().size) / @sqrt(foe.slimeStretch())
    else
        null;
    const single = foe.single();
    if (single) {
        const radius = shell orelse foe.girth();
        if (!arena.segmentNear(tip, next, foe.pos.x, foe.pos.z, radius, radius)) return null;
    } else if (!foe.contactsNear(tip, next, 0)) return null;
    var first: ?FoeContact = null;
    var bodies = foe.contacts();
    while (bodies.next()) |body| {
        const pos = body.pos;
        const girth = shell orelse body.radius;
        if (!single and !arena.segmentNear(tip, next, pos.x, pos.z, girth, girth)) continue;
        const span = body.span orelse height: {
            const marks = foe.marks();
            break :height .{ @max(0, marks.bottom()), marks.bar };
        };
        const fraction = bodyContact(tip.subtract(pos), next.subtract(pos), span, girth) orelse continue;
        if (first != null and fraction >= first.?.fraction) continue;
        const hit = tip.lerp(next, fraction);
        if (!area.clearStrike(hit, .init(pos.x, hit.y, pos.z))) continue;
        first = .{ .fraction = fraction, .body = body };
    }
    return first;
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

const ProjectileHit = struct { index: usize, contact: FoeContact };

fn nearestProjectileHit(foes: []const Foe, from: V, to: V, area: *arena.Arena) ?ProjectileHit {
    var hit: ?ProjectileHit = null;
    for (foes, 0..) |*foe, i| {
        if (foe.hp == 0) continue;
        const contact = foeContact(from, to, foe, area) orelse continue;
        if (hit == null or contact.fraction < hit.?.contact.fraction) hit = .{ .index = i, .contact = contact };
    }
    return hit;
}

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

// Facing alone aims a free shot, so its height settles on whatever it would set off, unless a foe stands nearer.
fn openMark(from: V, heading: V, reach: f32, seeker: arena.Arena.Seeker, fall: f32, foes: []const Foe, area: *arena.Arena) ?V {
    const mark = area.markAhead(from, heading, reach, seeker) orelse return null;
    if (!area.clearStrike(from, mark) and !area.passage(from, Flight.coveredTip(from, mark, area), seeker).switches) return null;
    const out = calc.distXZ(from, mark);
    if (nearestProjectileHit(foes, from, calc.offsetXZ(from, heading, out).add(.init(0, fall * out, 0)), area) != null) return null;
    return mark;
}

const Impact = union(enum) { clear, cover, foe: ProjectileHit };

pub fn advanceHero(flight: *Flight, step: Flight.Step, foes: []const Foe, area: *arena.Arena) Impact {
    const hit = nearestProjectileHit(foes, flight.tip, step.to, area);
    if (!flight.advance(step, if (hit) |landed| landed.contact.fraction else null, area)) return .cover;
    const landed = hit orelse return .clear;
    return .{ .foe = landed };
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
