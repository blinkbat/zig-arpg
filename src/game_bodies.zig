const rl = @import("raylib");
const game = @import("game.zig");
const foe_model = @import("foe.zig");
const arena = @import("arena.zig");
const foe_ai = @import("foe_ai.zig");
const calc = @import("calc.zig");
const mother_lantern = @import("mother_lantern.zig");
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
const zero = game.zero;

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

pub fn separate(a: *V, b: *V, spacing: f32, share: f32, a_flies: bool, b_flies: bool, area: *arena.Arena, hero: ?*const Game) void {
    if (!bodiesOverlap(a.*, b.*)) return;
    const squared = calc.distSquaredXZ(a.*, b.*);
    if (squared >= spacing * spacing or spacing <= 0) return;
    const distance = @sqrt(squared);
    const away = faceToward(b.*, a.*, v(1, 0, 0));
    const overlap = spacing - distance;
    if (share > 0) a.* = displace(a.*, away, overlap * share, a_flies, area);
    if (share < 1) {
        const push = -overlap * (1 - share);
        b.* = if (hero) |g| moveHero(g, b.*, offset(b.*, away, push), area) else displace(b.*, away, push, b_flies, area);
    }
}

pub fn canDisplace(f: *const Foe) bool {
    return f.climb == null and f.tune().knockback_scale != 0 and !f.disguised();
}

pub fn separationShare(move_a: bool, move_b: bool, share: f32) ?f32 {
    if (move_a) return if (move_b) share else 1;
    return if (move_b) 0 else null;
}

pub const limb_push: f32 = 4;

pub const Blockers = struct {
    mode: foe_model.Contacts.Mode,
    last: ?*const Foe = null,
    bodies: foe_model.Contacts = undefined,

    pub fn keepClear(b: *Blockers, foe: *const Foe, pos: *V, margin: f32, flies: bool, area: *arena.Arena, hero: ?*const Game) void {
        if (foe.lantern_motion != null and distXZ(foe.pos, pos.*) > foe_model.Lantern.span) return;
        if (!foe.contactsNear(pos.*, pos.*, margin)) return;
        if (b.last != foe) {
            b.bodies = foe.contactsFor(b.mode);
            b.last = foe;
        }
        b.bodies.at = 0;
        while (b.bodies.next()) |body| {
            const joint = body.pos;
            const spacing = body.radius + margin;
            const distance_sq = calc.distSquaredXZ(pos.*, joint);
            if (!bodiesOverlap(pos.*, joint) or distance_sq >= spacing * spacing) continue;
            const away = faceToward(joint, pos.*, calc.leftXZ(foe.face));
            const overlap = spacing - @sqrt(distance_sq);
            const gap = if (body.loose()) @min(overlap, limb_push * tick) else overlap;
            pos.* = if (hero) |g| area.moveWithRadius(pos.*, offset(pos.*, away, gap), g.bodyRadius()) else displace(pos.*, away, gap, flies, area);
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

pub fn bodiesBeside(g: *const Game, at: V, to: V, radius: f32) BodyContacts {
    return .{ .foes = &g.foes, .at = at, .to = to, .radius = radius };
}

pub fn slipsThroughFoes(g: *const Game) bool {
    return g.current.action == .roll and g.traveler.passives.hasCapstone(.slipstream);
}

pub fn moveHero(g: *const Game, from: V, target: V, area: *arena.Arena) V {
    var next = moveAmongFoes(g, from, target, area);
    var blockers = Blockers{ .mode = .hard };
    for (&g.foes) |*f| {
        if (f.tune().gait != .anchored) continue;
        if (f.hp == 0) {
            const age = f.slain orelse continue;
            if (f.kind == .mother_lantern and age >= mother_lantern.settle_time) continue;
        }
        blockers.keepClear(f, &next, g.bodyRadius(), false, area, g);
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
    var bodies = bodiesBeside(g, from, next, radius);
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
    var bodies = bodiesBeside(g, candidate, candidate, arena.actor_radius);
    while (bodies.next()) |body| {
        if (calc.distSquaredXZ(candidate, body.pos) < body.reach * body.reach) return;
    }
    g.pos = candidate;
    g.compact_body = false;
}
