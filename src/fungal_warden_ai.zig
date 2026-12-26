const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const foes = @import("foe.zig");
const foe_kind = @import("foe_kind.zig");
const ai = @import("foe_ai.zig");
const fx = @import("fx.zig");
const fungal = @import("fungal_warden.zig");
const tick = @import("sim_time.zig").tick;

const Foe = foes.Foe;
const Move = fungal.Move;
const Step = fungal.Step;
const V = @import("raylib").Vector3;
const v = V.init;

const turn_rate: f32 = 2.1;
const stomp_track: f32 = 6.4;
const astray: f32 = 0.42;
const shuffle_time: f32 = 0.42;
const shuffle_height: f32 = 0.45;
const farthest_foot: f32 = 2.7;
const foot_fall: f32 = 5.5;
const near: f32 = 1.15;
const trample: f32 = 0.95;
const squared: f32 = 0.88;
const slap_turn: f32 = 2.6;
const slap_creep: f32 = 1.5;
const slap_gap: f32 = 1.5;
pub const patience: f32 = 11;
const most_backed = 2;
const longest_hunt: f32 = 5;
// Longer and quicker strides while he hunts: faster than a walking hero, slower than a sprint.
const haste: f32 = 1.4;
// Lands each foot as far ahead of its place as it will trail behind before it lifts again.
const lead_share: f32 = 0.5 * (fungal.leg_count - 1);
const elbow_room: f32 = 0.6;
const foot_radius: f32 = 0.38;
// While his brawlers stand he keeps this far from the hero, and leaves this long between shrooms.
pub const standoff: f32 = 6.5;
pub const seldom: f32 = 18;
pub const footfall = struct {
    pub const reach: f32 = 1.12;
    pub const damage: u16 = 130;
};

pub const Outcome = struct {
    strike: ai.Strike = .{},
    spit: ?struct { from: V, aim: V } = null,
    sprouts: usize = 0,
    summons: u8 = 0,
};

fn size(f: *const Foe) f32 {
    return f.fungal_build.size;
}

pub fn sproutReach(f: *const Foe) f32 {
    return blow(.sprout).reach * size(f);
}

pub fn blow(move: Move) foes.Blow {
    return foes.fungal_blows.get(move);
}

pub fn follow(f: *Foe, area: *arena.Arena) void {
    const m = if (f.fungal_motion) |*moving| moving else return;
    const stepping = f.hp > 0 and (f.state == .chase or f.state == .returning or (f.state == .windup and (f.using(Move, .stomp) or f.using(Move, .rile))));
    if (!stepping) m.step = null;
    if (m.step != null or f.hp == 0 or f.state == .stunned) m.shuffle = null else shuffle(f, area);
    for (&m.feet, 0..) |*foot, i| {
        if (m.step) |step| if (step.leg == i) continue;
        if (m.shuffle) |step| if (step.leg == i) continue;
        foot.y = @max(area.walkingHeight(foot.*), foot.y - foot_fall * tick);
    }
    if (f.hp > 0 and f.state != .idle) for (std.enums.values(Move)) |move| {
        if (unlocked(f, move)) m.idle.getPtr(move).* += tick;
    };
    if (f.hp > 0 and f.state == .chase) m.chased += tick;
    tire(f);
    m.follow(f);
}

fn tire(f: *Foe) void {
    const m = &f.fungal_motion.?;
    switch (f.state) {
        .chase, .windup => if (m.chain.blows > 0) {
            m.chain.seconds += tick;
        },
        .recover => if (m.strain == 1) {
            m.chain = .{};
        },
        .idle, .returning, .stunned => m.chain = .{},
        .stagger, .crouch, .dash, .fallen => {},
    }
}

// Gathers a foot left behind by a stride or a turn back under him.
fn shuffle(f: *Foe, area: *arena.Arena) void {
    const m = &f.fungal_motion.?;
    if (m.shuffle) |*step| {
        step.age += tick;
        m.feet[step.leg] = step.foot();
        if (step.progress() < 1) return;
        m.feet[step.leg] = step.to;
        m.last = step.leg;
        m.shuffle = null;
        return;
    }
    const home = fungal.planted(f.pos, f.face, size(f));
    const leg = straggler(m.feet, home, null);
    const stray = astray * size(f);
    if (calc.distXZ(m.feet[leg], home[leg]) < stray) return;
    const outward = fungal.outward(f.face, leg);
    const to = foothold(f, leg, f.pos, home[leg], outward, area);
    if (calc.distXZ(m.feet[leg], to) < stray) return;
    m.shuffle = lifting(f, leg, to, f.pos, shuffle_time, shuffle_height);
}

fn lifting(f: *const Foe, leg: usize, to: V, body: V, time: f32, height: f32) Step {
    const feet = f.fungal_motion.?.feet;
    return .{ .leg = leg, .from = feet[leg], .to = to, .body = body, .time = time, .height = height * size(f), .clear = fungal.foot_gap * size(f), .planted = others(feet, leg), .outward = fungal.outward(f.face, leg) };
}

fn others(feet: [fungal.leg_count]V, leg: usize) [fungal.leg_count - 1]V {
    var out: [fungal.leg_count - 1]V = undefined;
    for (&out, 1..) |*foot, i| foot.* = feet[(leg + i) % fungal.leg_count];
    return out;
}

// The leg whose foot is farthest from where it is wanted.
fn straggler(feet: [fungal.leg_count]V, wanted: [fungal.leg_count]V, resting: ?usize) usize {
    var worst: usize = 0;
    var farthest: f32 = -1;
    for (feet, wanted, 0..) |foot, home, i| {
        const gap = calc.distXZ(foot, home);
        if (i == resting or gap <= farthest) continue;
        farthest = gap;
        worst = i;
    }
    return worst;
}

fn unlocked(f: *const Foe, move: Move) bool {
    return switch (move) {
        .stomp, .whip, .slaps, .spores, .sprout => true,
        .summon => f.atHalfHealth(),
        .rile => false,
    };
}

fn guarded(f: *const Foe) bool {
    return f.fungal_motion.?.company > 0;
}

pub fn muster(f: *Foe, standing: u8) void {
    const m = if (f.fungal_motion) |*moving| moving else return;
    const bereft = m.company > 0 and standing == 0;
    m.company = standing;
    if (bereft and f.state != .idle) {
        m.riled = true;
        f.wait(Move, .summon).* = blow(.summon).cooldown;
    }
    if (f.state == .idle or f.state == .returning) m.riled = false;
}

// Whether the fight calls for the move, cooldown aside.
pub fn offered(f: *const Foe, move: Move) bool {
    if (!unlocked(f, move)) return false;
    if (!guarded(f)) return true;
    return switch (move) {
        .spores => true,
        .sprout => f.fungal_motion.?.idle.get(.sprout) > seldom,
        .stomp, .whip, .slaps, .summon, .rile => false,
    };
}

fn waiting(f: *const Foe, move: Move) bool {
    return f.ready(Move, move) and offered(f, move) and f.fungal_motion.?.idle.get(move) > patience;
}

// Calls brawlers whenever he can. Otherwise favors whichever ready move he has neglected longest, and never leaves one past his patience.
pub fn choose(f: *const Foe, hero: V, distance: f32, area: *arena.Arena, random: std.Random) ?u8 {
    if (!combat.sameLevel(f.pos, hero) or calc.dotXZ(f.face, calc.dirXZ(f.pos, hero)) < 0.3) return null;
    const ready = ai.readyBlows(f, hero, distance / size(f), area);
    if (std.mem.indexOfScalar(u8, ready.constSlice(), @intFromEnum(Move.summon))) |at| return ready.get(at);
    if (ready.len == 0 or hunting(f, distance)) return null;
    const idle = &f.fungal_motion.?.idle.values;
    var weights: [foes.max_blows]f32 = undefined;
    // Optimized builds corrupt a blow index that this loop narrows to a Move, so it keeps the slot.
    var stalest: usize = 0;
    var longest: f32 = 0;
    for (ready.constSlice(), weights[0..ready.len], 0..) |index, *weight, slot| {
        const waited = idle[index];
        weight.* = (1 + waited) * (1 + waited);
        if (waited <= longest) continue;
        longest = waited;
        stalest = slot;
    }
    if (longest > patience) return ready.get(stalest);
    return ready.get(random.weightedIndex(f32, weights[0..ready.len]));
}

// He holds his other moves for a while to close in for a neglected one.
fn hunting(f: *const Foe, distance: f32) bool {
    if (f.fungal_motion.?.chased > longest_hunt) return false;
    return for (std.enums.values(Move)) |move| {
        if (distance > blow(move).trigger * size(f) and waiting(f, move)) break true;
    } else false;
}

// How far he must back off for a neglected move that needs more room, if any.
fn cramped(f: *const Foe, distance: f32) ?f32 {
    const m = &f.fungal_motion.?;
    if (f.state != .chase or m.backed >= most_backed) return null;
    return for (std.enums.values(Move)) |move| {
        const room = (blow(move).near + elbow_room) * size(f) - distance;
        if (distance < blow(move).near * size(f) and waiting(f, move)) break room;
    } else null;
}

pub fn pursue(f: *Foe, goal: V, area: *arena.Arena, random: std.Random, effects: *fx.Effects, prey: ai.Prey) ai.Strike {
    f.ensureMotion(area);
    const m = &f.fungal_motion.?;
    if (m.step != null) {
        f.turnTo(goal, turn_rate);
        return tread(f, prey, area, effects);
    }
    const distance = calc.distXZ(f.pos, goal);
    if (f.state == .chase and m.riled) {
        f.windUpMove(Move, .rile);
        return .{};
    }
    if (cramped(f, distance)) |room| {
        m.backed += 1;
        m.step = retreat(f, calc.dirXZ(goal, f.pos), @min(room, longestStride(f)), area);
        return .{};
    }
    if (f.state == .chase) if (choose(f, goal, distance, area, random)) |index| {
        f.windUp(index);
        return .{};
    };
    if (f.state == .chase and guarded(f)) {
        keepAway(f, goal, distance, area);
        return .{};
    }
    const target = area.pursuitTarget(f.pos, goal, false, &f.pursuit);
    const heading = calc.faceToward(f.pos, target, f.face);
    const gap: f32 = if (f.state == .returning) 0 else near * size(f);
    const facing = calc.dotXZ(f.face, heading);
    if (distance <= gap and facing > squared) return .{};
    f.turnTo(target, turn_rate);
    const t = f.tune();
    const hurry: f32 = if (f.state == .chase and hunting(f, distance)) haste else 1;
    const length = @max(0, facing) * @min(hurry * longestStride(f), @min(calc.distXZ(f.pos, target), @max(0, distance - gap)));
    m.step = plan(f, calc.offsetXZ(f.pos, heading, length), calc.offsetXZ(calc.zero, heading, lead_share * length), 1 / (hurry * t.cadence), if (f.state == .chase) goal else null, area);
    return .{};
}

fn longestStride(f: *const Foe) f32 {
    return size(f) * f.tune().speed / f.tune().cadence;
}

fn retreat(f: *const Foe, way: V, length: f32, area: *const arena.Arena) Step {
    return plan(f, calc.offsetXZ(f.pos, way, length), calc.offsetXZ(calc.zero, way, lead_share * length), 1 / f.tune().cadence, null, area);
}

fn keepAway(f: *Foe, hero: V, distance: f32, area: *arena.Arena) void {
    f.turnTo(hero, turn_rate);
    const room = standoff * size(f) - distance;
    if (room < elbow_room * size(f)) return;
    const length = @min(room, longestStride(f));
    const away = calc.yawOf(calc.dirXZ(hero, f.pos));
    const homeward = std.math.copysign(@as(f32, 1), calc.wrapAngle(calc.yawOf(f.home.subtract(f.pos)) - away));
    const farthest = @max(ai.leash_radius - standoff * size(f), calc.distXZ(f.pos, f.home));
    for ([_]f32{ 0, 0.6, -0.6, 1.2, -1.2 }) |turn| {
        const step = retreat(f, calc.heading(away + homeward * turn, 0), length, area);
        if (calc.distXZ(step.body, hero) < distance + 0.2 * length or calc.distXZ(step.body, f.home) > farthest) continue;
        if (calc.distXZ(area.moveWithRadius(f.pos, step.body, f.girth()), step.body) > 0.1 * length) continue;
        f.fungal_motion.?.step = step;
        return;
    }
}

const shin_radius: f32 = 0.36;
const shin_height: f32 = 1.9;
// Sword and arrow contacts are wider than the shins that stop feet.
const shin_target: f32 = 0.47;

// Smaller foes are kept out from under him. The hero may run through.
pub fn skirt(f: *const Foe) f32 {
    return (fungal.stance + shin_radius) * size(f);
}

pub fn bodies(f: *const Foe, out: *foes.Contacts, mode: foes.Contacts.Mode) void {
    const m = &f.fungal_motion.?;
    for (m.feet) |foot| {
        const lift = foot.y - f.pos.y;
        const solid = f.hp > 0 and lift < foot_radius * size(f);
        if (mode != .all and !solid) continue;
        const tall = shin_height * size(f);
        const height = lift + 0.5 * tall;
        out.put(.{
            .pos = v(foot.x, f.pos.y, foot.z),
            .radius = size(f) * if (mode == .all) shin_target else shin_radius,
            .span = .{ @max(0, lift), lift + tall },
            .mark = v(foot.x, f.pos.y + height, foot.z),
            .solid = solid,
        });
    }
    if (mode != .all) return;
    const pose = fungal.Pose.of(f, false, 0);
    const trunk = pose.trunkParts();
    // Everything between his feet and his hips counts as leg, gaps included.
    out.put(.{
        .pos = f.pos,
        .radius = (fungal.stance + shin_target) * size(f),
        .span = .{ 0, trunk[0].at.y - f.pos.y },
        .mark = trunk[0].at,
        .solid = false,
    });
    for (trunk) |part| {
        const height = part.at.y - f.pos.y;
        out.put(.{
            .pos = v(part.at.x, f.pos.y, part.at.z),
            .radius = part.radius,
            .span = .{ @max(0, height - part.half), height + part.half },
            .mark = part.at,
            .solid = false,
        });
    }
}

fn plan(f: *const Foe, body: V, lead: V, time: f32, victim: ?V, area: *const arena.Arena) Step {
    const m = &f.fungal_motion.?;
    var homes = fungal.planted(body, f.face, size(f));
    for (&homes) |*home| home.* = home.add(lead);
    const leg = if (m.shuffle) |lifted| lifted.leg else straggler(m.feet, homes, m.last);
    const outward = fungal.outward(f.face, leg);
    const planted = others(m.feet, leg);
    var wanted = homes[leg];
    if (victim) |at| if (calc.distXZ(at, wanted) < trample * size(f)) {
        wanted = v(at.x, wanted.y, at.z);
    };
    const to = foothold(f, leg, body, wanted, outward, area);
    var within = body;
    for (planted) |foot| within = tethered(within, foot, size(f));
    within = tethered(within, to, size(f));
    return lifting(f, leg, to, within, time, fungal.stride_height);
}

// A body no farther from a foot than his leg can span.
fn tethered(body: V, foot: V, scale: f32) V {
    const reach = farthest_foot * scale;
    if (calc.distXZ(body, foot) <= reach) return body;
    return calc.offsetXZ(v(foot.x, body.y, foot.z), calc.dirXZ(foot, body), reach);
}

fn apart(at: V, planted: [fungal.leg_count - 1]V, outward: V, scale: f32) V {
    return fungal.spaced(at, planted, @splat(fungal.foot_gap * scale), outward);
}

fn crowded(at: V, planted: [fungal.leg_count - 1]V, scale: f32) bool {
    for (planted) |foot| if (calc.distXZ(at, foot) < 0.9 * fungal.foot_gap * scale) return true;
    return false;
}

// The nearest clear ground to the wanted spot that keeps his feet apart, or where the foot already is.
fn foothold(f: *const Foe, leg: usize, near_body: V, wanted: V, outward: V, area: *const arena.Arena) V {
    const feet = f.fungal_motion.?.feet;
    const planted = others(feet, leg);
    for ([_]f32{ 1, 0.7, 0.4 }) |share| {
        const spot = near_body.lerp(wanted, share);
        for ([_]f32{ 0, 0.5, -0.5, 1, -1 }) |turn| {
            const at = area.walkingPoint(apart(near_body.add(spot.subtract(near_body).rotateByAxisAngle(v(0, 1, 0), turn)), planted, outward, size(f)));
            if (crowded(at, planted, size(f))) continue;
            if (combat.sameLevel(f.pos, at) and area.fitsAt(at, foot_radius * size(f))) return at;
        }
    }
    return area.walkingPoint(feet[leg]);
}

// Returns true when the foot lands.
fn advance(f: *Foe, step: *Step, area: *arena.Arena) bool {
    const m = &f.fungal_motion.?;
    const before = step.progress();
    step.age += tick;
    const now = step.progress();
    const left = 1 - before;
    if (left > 0) {
        const share = @min(1, (now - before) / left);
        const next = f.pos.lerp(step.body, share);
        f.pos = area.moveWithRadius(f.pos, v(next.x, f.pos.y, next.z), f.girth());
    }
    m.feet[step.leg] = step.foot();
    if (now < 1) return false;
    m.feet[step.leg] = step.to;
    m.last = step.leg;
    return true;
}

fn tread(f: *Foe, prey: ai.Prey, area: *arena.Arena, effects: *fx.Effects) ai.Strike {
    const m = &f.fungal_motion.?;
    const step = if (m.step) |*lifted| lifted else return .{};
    if (!advance(f, step, area)) return .{};
    const at = step.to;
    m.step = null;
    return land(f, at, footfall.reach * size(f), footfall.damage, 0.62, prey, area, effects);
}

const scuff = ai.Dust{ .count = 3, .splash = 1.2, .speed = 1.4, .size = 1.3 };

pub fn kickDust(at: V, reach: f32, strength: f32, effects: *fx.Effects, area: *arena.Arena) void {
    scuff.ring(at, 0.72 * reach, 12, strength, effects, area);
}

// Stone and dirt thrown up under a landing blow, with spores shaken off him.
fn heaveGround(at: V, face: V, reach: f32, strength: f32, effects: *fx.Effects, area: *arena.Arena) void {
    if (!fx.splashAt(effects, at, area, scaled(18, strength), 1.7 * strength)) {
        effects.burstScaled(.stone_chip, at, calc.zero, scaled(20, strength), 1.9 * strength, 1.5);
        effects.burstScaled(.landing_dust, at, calc.zero, scaled(16, strength), 2.2 * strength, 1.9);
        effects.burstScaled(.cave_smoke, at, calc.zero, scaled(5, strength), 1.2 * strength, 0.9);
        effects.dent(at, face, 1.1 * reach, area);
    }
    effects.burstScaled(.spore, at, calc.zero, scaled(14, strength), 1.6 * strength, 1.7);
}

fn scaled(count: f32, strength: f32) usize {
    return @intFromFloat(@round(count * strength));
}

const cracks = [_]f32{ 0.7, 1.1, 1.6, 1.9, 2.4 };

// Bark flakes off as he dries, then his cap comes down.
pub fn decay(f: *const Foe, before: f32, age: f32, effects: *fx.Effects, area: *arena.Arena) ?ai.Tremor {
    for (cracks, 0..) |at, i| {
        if (before >= at or age < at) continue;
        const pose = fungal.Pose.of(f, false, 0);
        const limb = pose.limbs()[i % 2];
        for ([_]usize{ 3, 7 }) |j| {
            effects.burstAt(.splinter, limb[j], calc.zero, 5, 0.5);
            effects.burstAt(.landing_dust, limb[j], calc.zero, 3, 0.4);
        }
    }
    if (before >= fungal.cap_lands or age < fungal.cap_lands) return null;
    const at = area.walkingPoint(fungal.Pose.of(f, false, 0).trunkParts()[1].at);
    kickDust(at, 1.3 * size(f), 1.2, effects, area);
    effects.burstScaled(.spore, at, calc.zero, 20, 1.3, 1.7);
    effects.burstScaled(.crystal_chip, at.add(v(0, 0.6, 0)), calc.zero, 9, 0.9, 0.8);
    return .{ .at = at, .strength = 0.7 };
}

fn land(f: *Foe, at: V, reach: f32, damage: u16, strength: f32, prey: ai.Prey, area: *arena.Arena, effects: *fx.Effects) ai.Strike {
    kickDust(at, reach, 0.6 + 0.5 * strength, effects, area);
    heaveGround(at, f.face, reach, strength, effects, area);
    const side = calc.dotXZ(calc.rightXZ(f.face), at.subtract(f.pos));
    f.fungal_motion.?.jolt(-3 * strength * std.math.sign(side), 2.4 * strength);
    const caught = f.state != .returning and prey.vulnerable and combat.radialReach(at, prey.pos, reach + prey.radius, area);
    return .{
        .tremor = .{ .at = at, .strength = strength },
        .hit = if (caught) .{ .damage = damage, .crushing = true, .away = calc.faceToward(at, prey.pos, f.face) } else null,
    };
}

pub fn gather(f: *Foe, index: u8) void {
    if (f.fungal_motion) |*m| {
        m.step = null;
        m.backed = 0;
        m.chased = 0;
        m.idle.set(foes.blowOf(Move, index), 0);
        m.riled = false;
        if (index == foes.blowIndex(Move, .rile)) m.chain = .{} else m.chain.blows += 1;
        m.strain = m.chain.strain();
    }
}

fn liftFoot(f: *Foe, hero: V) void {
    const m = &f.fungal_motion.?;
    const leg = if (m.shuffle) |step| step.leg else nearestLeg(f, hero);
    m.step = lifting(f, leg, m.feet[leg], f.pos, blow(.stomp).tell, fungal.Stomp.height);
    m.step.?.stomp = true;
}

fn nearestLeg(f: *const Foe, hero: V) usize {
    var best: usize = 0;
    for (1..fungal.leg_count) |i| {
        const toward = hero.subtract(f.pos);
        if (calc.dotXZ(fungal.outward(f.face, i), toward) > calc.dotXZ(fungal.outward(f.face, best), toward)) best = i;
    }
    return best;
}

fn trackFoot(f: *Foe, step: *Step, hero: V, area: *arena.Arena) void {
    const out = @min(farthest_foot * size(f), calc.distXZ(f.pos, hero));
    const wanted = foothold(f, step.leg, f.pos, calc.offsetXZ(f.pos, calc.dirXZ(f.pos, hero), out), step.outward, area);
    const gap = calc.distXZ(step.to, wanted);
    if (gap > 0) step.to = area.walkingPoint(apart(step.to.lerp(wanted, @min(1, stomp_track * tick / gap)), step.planted, step.outward, size(f)));
    var middle = step.to;
    for (step.planted) |foot| middle = middle.add(foot);
    step.body = area.walkingPoint(middle.scale(1.0 / @as(f32, fungal.leg_count)));
}

pub fn strike(f: *Foe, prey: ai.Prey, area: *arena.Arena, effects: *fx.Effects) Outcome {
    f.ensureMotion(area);
    const before = f.attackProgress();
    const move = f.currentMove(Move);
    const attack = blow(move);
    const m = &f.fungal_motion.?;
    if (move == .stomp and m.step == null and !f.landed) liftFoot(f, prey.pos);
    const past = if (move == .whip or move == .slaps) fungal.Pose.of(f, false, 0).limbs() else undefined;
    f.timer -= tick;
    const t = f.attackProgress();
    switch (move) {
        .stomp => {
            const step = if (m.step) |*lifted| lifted else return .{};
            if (t < fungal.Stomp.commit) {
                f.turnTo(prey.pos, turn_rate);
                trackFoot(f, step, prey.pos, area);
            }
            if (!advance(f, step, area) and f.timer > 0) return .{};
            const at = step.to;
            m.step = null;
            f.landed = true;
            return .{ .strike = land(f, at, attack.reach * size(f), attack.damage, 1.15, prey, area, effects) };
        },
        .whip => {
            if (t < fungal.Whip.lash) {
                f.turnTo(prey.pos, 1.4 * turn_rate);
                return .{};
            }
            return .{ .strike = .{ .hit = lashed(f, past[fungal.whip_side], fungal.whip_side, attack, prey, area) orelse return .{} } };
        },
        .spores => {
            f.turnTo(prey.pos, turn_rate);
            for (fungal.Spores.releases, 0..) |at, i| {
                if (before >= at or t < at) continue;
                m.jolt(0.8 * (@as(f32, @floatFromInt(i)) - 1), 2.4);
                return .{ .spit = .{ .from = fungal.Pose.of(f, false, 0).muzzle(), .aim = spread(f, prey.pos, i) } };
            }
        },
        .summon => {
            const Summon = fungal.Summon;
            if (t < Summon.dig) f.turnTo(prey.pos, turn_rate);
            if (before >= Summon.dig or t < Summon.dig) return .{};
            for (fungal.Pose.of(f, false, 0).limbs()) |limb| kickDust(area.walkingPoint(limb[fungal.Pose.joints - 1]), 0.8 * size(f), 0.8, effects, area);
            return .{ .summons = foe_kind.max_brawlers, .strike = .{ .tremor = .{ .at = f.pos, .strength = 0.6 } } };
        },
        .rile => {
            f.turnTo(prey.pos, turn_rate);
            for (fungal.Rile.stamps, 0..) |at, leg| {
                if (before >= at or t < at) continue;
                m.step = lifting(f, leg, m.feet[leg], f.pos, fungal.Rile.stamp_time, fungal.stride_height);
                effects.burstScaled(.spore, fungal.Pose.of(f, false, 0).muzzle(), calc.zero, 12, 1.5, 1.6);
            }
            return .{ .strike = tread(f, prey, area, effects) };
        },
        .sprout => {
            const Sprout = fungal.Sprout;
            return .{ .sprouts = Sprout.due(before, t, if (f.atHalfHealth()) Sprout.fury else Sprout.calm) };
        },
        .slaps => {
            const beat = fungal.Slaps.at(t);
            if (t * attack.tell < fungal.Slaps.slam) {
                f.turnTo(prey.pos, slap_turn);
                creep(f, prey.pos, area);
            }
            const swing = beat orelse return .{};
            const last = fungal.Slaps.at(before);
            if (last == null or last.?.index != swing.index) {
                f.landed = false;
                if (swing.side) |side| m.jolt(2.2 * fungal.sides[side], 0.7);
            }
            const side = swing.side orelse {
                if (f.timer > 0) return .{};
                const at = area.walkingPoint(f.pos.add(f.face.scale(fungal.Slaps.slam_out * size(f))));
                var slam = land(f, at, fungal.Slaps.slam_reach * size(f), fungal.Slaps.slam_damage, 1.15, prey, area, effects);
                if (slam.hit) |*hit| {
                    hit.shove = attack.shove;
                    hit.hurt_flash = attack.hurt_flash;
                }
                return .{ .strike = slam };
            };
            if (f.landed or t * attack.tell > swing.start + swing.time) return .{};
            return .{ .strike = .{ .hit = lashed(f, past[side], side, attack, prey, area) orelse return .{} } };
        },
    }
    return .{};
}

// One blow for each swing of an arm, knocking the hero the way it travels.
fn lashed(f: *Foe, past: [fungal.Pose.joints]V, side: usize, attack: foes.Blow, prey: ai.Prey, area: *arena.Arena) ?ai.Hit {
    if (f.landed or !prey.vulnerable or !lashes(past, fungal.Pose.of(f, false, 0).limbs()[side], fungal.Whip.width * size(f), prey)) return null;
    if (!combat.sameLevel(f.pos, prey.pos) or !combat.clearTorso(f.pos, prey.pos, area)) return null;
    f.landed = true;
    const sweep = calc.leftXZ(calc.dirXZ(f.pos, prey.pos)).scale(fungal.sides[side]);
    return f.hitOf(attack, calc.dirXZ(calc.zero, calc.dirXZ(f.pos, prey.pos).add(sweep.scale(0.6))));
}

// Edges after the hero while his arms are busy. His feet gather under him as he goes.
fn creep(f: *Foe, hero: V, area: *arena.Arena) void {
    const room = calc.distXZ(f.pos, hero) - slap_gap * size(f);
    if (room <= 0) return;
    const next = calc.offsetXZ(f.pos, calc.dirXZ(f.pos, hero), @min(room, slap_creep * size(f) * tick));
    f.pos = area.moveWithRadius(f.pos, next, f.girth());
}

fn spread(f: *const Foe, hero: V, i: usize) V {
    const side = calc.rightXZ(calc.faceToward(f.pos, hero, f.face));
    return hero.add(side.scale(fungal.Spores.asides[i]));
}

fn lashes(before: [fungal.Pose.joints]V, now: [fungal.Pose.joints]V, width: f32, prey: ai.Prey) bool {
    const from = 2;
    for (from..fungal.Pose.joints) |i| {
        if (prey.touchedBy(before[i], now[i], width)) return true;
        if (prey.touchedBy(now[i - 1], now[i], width)) return true;
        if (prey.touchedBy(before[i], now[i].lerp(now[i - 1], 0.5), width)) return true;
    }
    return false;
}
