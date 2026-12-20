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

    pub const Target = struct { before: V, now: V };

    pub fn advance(s: *Spine, target: ?Target, area: *arena.Arena) enum { clear, cover, hero } {
        const next = s.flight.step(speed * tick, spine_blow.reach);
        const at = if (target) |hero| s.contact(next.to, hero.before, hero.now) else null;
        if (!s.flight.advance(next, at, area)) return .cover;
        return if (at == null) .clear else .hero;
    }

    fn contact(s: Spine, next: V, before: V, hero: V) ?f32 {
        const torso = [2]f32{ combat.hero_torso_span[0] - contact_radius, combat.hero_torso_span[1] + contact_radius };
        return bodyContact(s.flight.tip.subtract(before), next.subtract(hero), torso, arena.actor_radius + contact_radius);
    }
};

fn bodyContact(from: V, to: V, span: [2]f32, girth: f32) ?f32 {
    var interval = arena.Interval{};
    if (!interval.slab(from.y, to.y, span[0], span[1]) or
        !interval.octagon(from.x, from.z, to.x, to.z, girth, girth)) return null;
    return interval.low;
}

pub const Firebolt = struct {
    flight: Flight,
    damage: u8,

    const speed: f32 = 15;
    const reach: f32 = 13;
    pub const fade_time: f32 = 0.18;
    pub const capacity = @import("hero_action.zig").castOverlap(reach / speed + fade_time) + 1;

    pub fn opacity(b: Firebolt) f32 {
        return b.flight.opacity(0, 0.35, fade_time);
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

    pub const fade_time: f32 = 0.15;

    pub fn opacity(a: Arrow) f32 {
        return a.flight.opacity(bow.arrow_length * 0.4, bow.arrow_length * 1.75, fade_time);
    }

    pub fn advance(a: *Arrow, foes: []const Foe, area: *arena.Arena) Impact {
        const lead = if (a.flight.distance == 0) bow.arrow_length else 0;
        const next = a.flight.step(a.shot.speed * a.speed_scale * tick + lead, a.shot.reach * a.reach_scale);
        return advanceHero(&a.flight, next, foes, area);
    }
};

const FoeContact = struct { fraction: f32, body: foe_model.Contact };

pub fn foeContact(tip: V, next: V, foe: *const Foe) ?FoeContact {
    if (foe.lantern_motion) |*m| if (!arena.segmentNear(tip, next, foe.pos.x, foe.pos.z, foe_model.Lantern.span, foe_model.Lantern.span)) {
        const reach = m.rig.contactReach();
        if (!arena.segmentNear(tip, next, foe.pos.x, foe.pos.z, reach, reach)) return null;
    };
    const shell: ?f32 = if (foe.family() == .slime)
        slime_model.shellRadius(foe.tune().size) / @sqrt(foe.slimeStretch())
    else
        null;
    var first: ?FoeContact = null;
    var bodies = foe.contacts();
    while (bodies.next()) |body| {
        const pos = body.pos;
        const girth = shell orelse body.radius;
        if (!arena.segmentNear(tip, next, pos.x, pos.z, girth, girth)) continue;
        const span = body.span orelse height: {
            const marks = foe.marks();
            break :height .{ @max(0, marks.bottom()), marks.bar };
        };
        const fraction = bodyContact(tip.subtract(pos), next.subtract(pos), span, girth) orelse continue;
        if (first == null or fraction < first.?.fraction) first = .{ .fraction = fraction, .body = body };
    }
    return first;
}

const ProjectileHit = struct { index: usize, contact: FoeContact };

fn nearestProjectileHit(foes: []const Foe, from: V, to: V) ?ProjectileHit {
    var hit: ?ProjectileHit = null;
    for (foes, 0..) |*foe, i| {
        if (foe.hp == 0) continue;
        const contact = foeContact(from, to, foe) orelse continue;
        if (hit == null or contact.fraction < hit.?.contact.fraction) hit = .{ .index = i, .contact = contact };
    }
    return hit;
}

const Impact = union(enum) { clear, cover, foe: ProjectileHit };

fn advanceHero(flight: *Flight, step: Flight.Step, foes: []const Foe, area: *arena.Arena) Impact {
    const hit = nearestProjectileHit(foes, flight.tip, step.to);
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

test "cover on the first step leaves a visible length of projectile flight" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .wall, .x = 0, .z = 1, .shape = .{ .w = 2, .d = 0.2, .top = 2 } });
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.load(&map);
    const start_at = V.init(0, combat.torso_y, 0);
    var flight = Flight{ .tip = start_at, .dir = .init(0, 0, 1) };
    const step = flight.step(2, 3);
    try std.testing.expect(!flight.advance(step, null, area));
    try std.testing.expect(flight.distance > 0 and flight.distance < step.distance);
    try std.testing.expectEqual(rl.math.vector3Distance(start_at, flight.tip), flight.distance);
    try std.testing.expect(flight.opacity(0, 1, Spine.vanish) > 0);
}
