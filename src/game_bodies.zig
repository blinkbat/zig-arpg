const rl = @import("raylib");
const game = @import("game.zig");
const foe_model = @import("foe.zig");
const arena = @import("arena.zig");
const foe_ai = @import("foe_ai.zig");
const calc = @import("calc.zig");
const fungal_ai = @import("fungal_warden_ai.zig");
const sim_time = @import("sim_time.zig");

const Game = game.Game;
const Foe = foe_model.Foe;
const V = rl.Vector3;
const bodiesOverlap = foe_ai.bodiesOverlap;
const distXZ = calc.distXZ;
const dot = calc.dotXZ;
const faceToward = calc.faceToward;
const offset = calc.offsetXZ;
const tick = sim_time.tick;
const v = V.init;
const zero = calc.zero;

pub fn drift(pos: *V, velocity: *V, drag: f32, area: *arena.Arena, hero: ?*const Game) void {
    if (velocity.x == 0 and velocity.z == 0) return;
    const next = offset(pos.*, velocity.*, tick);
    if (next.x == pos.x and next.z == pos.z) {
        velocity.* = zero;
        return;
    }
    pos.* = if (hero) |g| moveHero(g, pos.*, next, area) else area.move(pos.*, next);
    if (distXZ(next, pos.*) > arena.touch_eps) {
        const normal = calc.dirXZ(pos.*, next);
        velocity.* = offset(velocity.*, normal, -@max(0, dot(velocity.*, normal)));
    }
    velocity.* = offset(zero, velocity.*, 1 / (1 + drag * tick));
}

pub const displace = foe_ai.displace;

pub fn separate(a: *V, b: *V, spacing: f32, share: f32, a_gait: foe_model.Gait, b_gait: foe_model.Gait, area: *arena.Arena, hero: ?*const Game) void {
    if (!bodiesOverlap(a.*, b.*)) return;
    const squared = calc.distSquaredXZ(a.*, b.*);
    if (squared >= spacing * spacing or spacing <= 0) return;
    const distance = @sqrt(squared);
    const away = faceToward(b.*, a.*, v(1, 0, 0));
    const overlap = spacing - distance;
    if (share > 0) a.* = displace(a.*, away, overlap * share, a_gait, area);
    if (share < 1) {
        const push = -overlap * (1 - share);
        b.* = if (hero) |g| moveHero(g, b.*, offset(b.*, away, push), area) else displace(b.*, away, push, b_gait, area);
    }
}

pub fn canDisplace(f: *const Foe) bool {
    return f.climb == null and f.tune().knockback_scale != 0 and !f.disguised();
}

pub fn separationShare(moves: struct { a: bool, b: bool }, share: f32) ?f32 {
    if (moves.a) return if (moves.b) share else 1;
    return if (moves.b) 0 else null;
}

pub const limb_push: f32 = 4;

const Shove = struct { spacing: f32, fallback: V, gentle: bool, gait: foe_model.Gait, hero: ?*const Game };

fn shove(pos: *V, from: V, how: Shove, area: *arena.Arena) void {
    const distance_sq = calc.distSquaredXZ(pos.*, from);
    if (!bodiesOverlap(pos.*, from) or distance_sq >= how.spacing * how.spacing) return;
    const away = faceToward(from, pos.*, how.fallback);
    const overlap = how.spacing - @sqrt(distance_sq);
    const gap = if (how.gentle) @min(overlap, limb_push * tick) else overlap;
    pos.* = if (how.hero) |g| area.moveWithRadius(pos.*, offset(pos.*, away, gap), g.bodyRadius()) else displace(pos.*, away, gap, how.gait, area);
}

pub const Blockers = struct {
    mode: foe_model.Contacts.Mode,
    last: ?*const Foe = null,
    bodies: foe_model.Contacts = undefined,

    pub fn keepClear(b: *Blockers, foe: *const Foe, pos: *V, margin: f32, gait: foe_model.Gait, area: *arena.Arena, hero: ?*const Game) void {
        if (foe.lantern_motion != null and distXZ(foe.pos, pos.*) > foe_model.Lantern.span) return;
        if (!foe.contactsNear(pos.*, pos.*, margin)) return;
        const shouldered = hero == null and foe.fungal_motion != null;
        var how = Shove{ .spacing = fungal_ai.skirt(foe) + margin, .fallback = calc.leftXZ(foe.face), .gentle = true, .gait = gait, .hero = hero };
        if (shouldered) shove(pos, foe.pos, how, area);
        if (b.last != foe) {
            b.bodies = foe.contactsFor(b.mode);
            b.last = foe;
        }
        b.bodies.rewind();
        while (b.bodies.next()) |body| {
            how.spacing = body.radius + margin;
            how.gentle = body.loose() or shouldered;
            shove(pos, body.pos, how, area);
        }
    }
};

pub const BodyContact = struct { pos: V, reach: f32 };

pub const BodyContacts = struct {
    foes: []const Foe,
    at: V,
    to: V,
    radius: f32,
    foe: usize = 0,
    bodies: ?foe_model.Contacts = null,

    pub fn next(it: *BodyContacts) ?BodyContact {
        while (true) {
            if (it.bodies) |*contacts| while (contacts.next()) |body| {
                if (bodiesOverlap(it.at, body.pos)) return .{ .pos = body.pos, .reach = it.radius + body.radius - arena.touch_eps };
            };
            while (it.foe < it.foes.len) {
                const foe = &it.foes[it.foe];
                it.foe += 1;
                if (foe.hp == 0 or foe.tune().gait == .anchored or foe.diving()) continue;
                if (!foe.contactsNear(it.at, it.to, it.radius)) continue;
                it.bodies = foe.contactsFor(.solid);
                break;
            } else return null;
        }
    }
};

pub fn bodiesBeside(foes: []const Foe, at: V, to: V, radius: f32) BodyContacts {
    return .{ .foes = foes, .at = at, .to = to, .radius = radius };
}

pub fn slipsThroughFoes(g: *const Game) bool {
    return g.current.action == .roll and g.traveler.passives.hasCapstone(.slipstream);
}

pub fn moveHero(g: *const Game, from: V, target: V, area: *arena.Arena) V {
    var next = moveAmongFoes(g, from, target, area);
    var blockers = Blockers{ .mode = .hard };
    for (&g.foes) |*f| {
        if (!f.blocksHero()) continue;
        blockers.keepClear(f, &next, g.bodyRadius(), .walk, area, g);
    }
    return next;
}

pub fn moveAmongFoes(g: *const Game, from: V, target: V, area: *arena.Arena) V {
    const radius = g.bodyRadius();
    if (radius == arena.actor_radius) return area.move(from, target);
    const next = area.moveWithRadius(from, target, radius);
    if (slipsThroughFoes(g)) return next;
    const delta = next.subtract(from);
    const step_sq = calc.dotXZ(delta, delta);
    if (step_sq == 0) return next;
    var stop: f32 = 1;
    var bodies = bodiesBeside(&g.foes, from, next, radius);
    while (bodies.next()) |body| {
        const gap = from.subtract(body.pos);
        const approach = calc.dotXZ(gap, delta);
        if (approach >= 0) continue;
        const clearance = calc.dotXZ(gap, gap) - body.reach * body.reach;
        if (clearance <= 0) return from;
        const discriminant = approach * approach - step_sq * clearance;
        if (discriminant > 0) stop = @min(stop, (-approach - @sqrt(discriminant)) / step_sq);
    }
    if (stop >= 1) return next;
    const clipped = offset(from, delta, stop);
    return if (area.fitsAt(clipped, radius)) clipped else from;
}

pub fn restoreBody(g: *Game, area: *arena.Arena) void {
    if (!g.compact_body or g.current.action == .roll or g.state == .dead or g.resting != null) return;
    const candidate = area.move(g.pos, g.pos);
    if (!area.fitsAt(candidate, arena.actor_radius)) return;
    var bodies = bodiesBeside(&g.foes, candidate, candidate, arena.actor_radius);
    while (bodies.next()) |body| {
        if (calc.distSquaredXZ(candidate, body.pos) < body.reach * body.reach) return;
    }
    g.pos = candidate;
    g.compact_body = false;
}
