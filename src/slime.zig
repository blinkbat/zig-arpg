const std = @import("std");
const rl = @import("raylib");
const wardrobe = @import("wardrobe.zig");
const paper = @import("paper.zig");
const melee = @import("melee.zig");
const calc = @import("calc.zig");
const Foe = foes.Foe;
const ai = @import("foe_ai.zig");
const arena = @import("arena.zig");
const combat = @import("combat.zig");
const fx = @import("fx.zig");
const foes = @import("foe.zig");
const sim_time = @import("sim_time.zig");
const tick = sim_time.tick;
const V = rl.Vector3;
const v = V.init;
const vm = rl.math;
const along = paper.along;
const tau: f32 = std.math.tau;

const gel = wardrobe.Part.gel.pigment();
const gel_shade = 0x5d8c7a;
const gel_glow = 0xb3e6d4;
const vein = wardrobe.Part.veins.pigment();
const vein_deep = 0xa86e95;
const sclera = 0xd9dcae;
const iris = 0x17352a;
const iris_tell = 0xc8562f;
const membrane_alpha: u8 = 100;
const rows = 7;
const segments = 14;
pub const shudder_time: f32 = 1.25;
pub const sink_time: f32 = 0.75;
const sunk_height: f32 = 0.15;
const shudder_rate: f32 = 38;
const shudder_squash: f32 = 0.12;
const death_settle_time: f32 = 0.12;
pub const spit_interval: f32 = 0.15;
pub const spit_count = 4;
pub const spit_power: f32 = 0.7;
pub const spit_chunk: f32 = 1.5;
pub const heal_mote_time: f32 = 0.94;
pub const rest_stretch: f32 = 0.75;
pub const heal_mote_count = 12;
const crystal_glow_center = v(0.14, 0.30, 0.14);
const crown_roll = calc.Rotation.of(-0.19);
const crown_seat: f32 = 1.06;

pub fn spitsBetween(before: f32, now: f32) bool {
    if (before >= shudder_time) return false;
    return @floor(@min(now, shudder_time) / spit_interval) > @floor(before / spit_interval);
}

pub const Warp = struct {
    pub const windup: f32 = 1.7;
    pub const under: f32 = 0.45;
    pub const rise: f32 = 0.75;
    pub const cooldown: f32 = 14;
    const coil_share: f32 = 0.62;
    const unwind: f32 = 5;
    const berth = [_]f32{ Regal.spacing + 1.3, Regal.spacing + 0.4 };
    const fan = [_]f32{ 0, 0.55, -0.55, 1.1, -1.1, 1.65, -1.65 };
    const mote_rate: f32 = 34;

    stage: enum { still, draining, under, rising } = .still,
    left: f32 = 0,
    wait: f32 = 0,
    coil: f32 = 0,
    depth: f32 = 0,

    pub fn active(w: *const Warp) bool {
        return w.stage != .still;
    }

    fn enter(w: *Warp, stage: @FieldType(Warp, "stage"), duration: f32) void {
        w.stage = stage;
        w.left = duration;
    }

    fn landing(f: *Foe, hero: V, hero_face: V, mirrored: bool, peers: *ai.Peers, area: *arena.Arena) ?V {
        const behind = hero_face.negate();
        for (fan) |angle| {
            const dir = calc.Rotation.of(if (mirrored) -angle else angle).yaw(behind);
            for (berth) |distance| {
                const target = calc.offsetXZ(hero, dir, distance);
                const reached = area.move(hero, target);
                if (calc.distXZ(reached, target) > arena.touch_eps) continue;
                const at = area.walkingPoint(reached);
                if (calc.distXZ(at, f.home) > ai.leash_radius or !combat.clearLevelTorso(hero, at, area)) continue;
                if (combat.acrossMist(hero, at, area) or !peers.clearAt(f, at)) continue;
                return at;
            }
        }
        return null;
    }

    fn begin(f: *Foe, hero: V, hero_face: V, peers: *ai.Peers, area: *arena.Arena) bool {
        if (f.warp.wait > 0 or f.fall > 0 or landing(f, hero, hero_face, false, peers, area) == null) return false;
        f.heal_charge = 0;
        f.warp.enter(.draining, windup);
        return true;
    }

    fn advance(f: *Foe, hero: V, hero_face: V, peers: *ai.Peers, area: *arena.Arena, random: std.Random, effects: *fx.Effects) void {
        const w = &f.warp;
        sim_time.countDown(&w.left);
        switch (w.stage) {
            .still => unreachable,
            .draining => {
                const t = 1 - w.left / windup;
                w.coil = calc.ease(t, 0, coil_share);
                w.depth = calc.ease(t, coil_share, 1);
                if (w.depth > 0) shimmer(f, area, effects);
                if (w.left > 0) return;
                f.pos = landing(f, hero, hero_face, random.boolean(), peers, area) orelse f.pos;
                f.pursuit = .{};
                w.enter(.under, under);
            },
            .under => {
                _ = f.steerToward(hero);
                shimmer(f, area, effects);
                if (w.left == 0) w.enter(.rising, rise);
            },
            .rising => {
                _ = f.steerToward(hero);
                const t = 1 - w.left / rise;
                const before = w.depth;
                w.depth = 1 - calc.ease(t, 0, 0.8);
                w.coil = 1 - calc.ease(t, 0.3, 1);
                if (before > 0.5 and w.depth <= 0.5) _ = fx.splashAt(effects, f.pos, area, 9, 1);
                if (w.left == 0) {
                    w.stage = .still;
                    w.wait = cooldown;
                }
            },
        }
    }

    fn shimmer(f: *const Foe, area: *arena.Arena, effects: *fx.Effects) void {
        const random = effects.random();
        if (random.float(f32) >= mote_rate * tick) return;
        const out = calc.randomHeading(random);
        const rim = calc.offsetXZ(f.pos, out, 0.4 * f.tune().size);
        if (!fx.splashAt(effects, rim, area, 2, 0.6)) effects.burstScaled(.crystal_mote, rim, calc.leftXZ(out), 1, 0.5, 1.3);
    }

    pub fn settle(f: *Foe) void {
        const w = &f.warp;
        if (w.active() and (f.hp == 0 or f.state != .chase)) {
            w.wait = cooldown * if (w.stage == .draining) foes.interrupted_wait else 1;
            w.stage = .still;
        }
        if (w.active()) return;
        w.coil = calc.approach(w.coil, 0, unwind * tick, 0);
        w.depth = calc.approach(w.depth, 0, unwind * tick, 0);
    }
};

pub const Regal = struct {
    const spacing = 3.5;
    const heal_radius = 4.5;
    pub const heal_amount: u8 = 30;
    pub const windup: f32 = 0.85;
    const cooldown: f32 = 5;
    pub const afterglow: f32 = 0.66;

    pub fn settle(f: *Foe) void {
        updateHealingGlow(f);
        Warp.settle(f);
    }

    fn updateHealingGlow(f: *Foe) void {
        if (f.state != .idle and f.state != .chase) f.heal_charge = 0;
        const charge = calc.ramp(f.heal_charge, 0, windup);
        const pulse = calc.ramp(f.heal_wait, cooldown - afterglow, cooldown);
        f.heal_glow = calc.approach(f.heal_glow, @max(charge, pulse), 6 * tick, 5 * tick);
    }

    pub fn wounded(target: *const Foe) bool {
        return target.hp > 0 and target.hp < target.max_hp and target.family() == .slime;
    }

    fn inReach(source: *const Foe, target: *const Foe, area: *arena.Arena) bool {
        if (!wounded(target)) return false;
        return source == target or combat.radialReach(source.pos, target.pos, heal_radius, area);
    }

    fn heal(f: *Foe, peers: *ai.Peers, area: *arena.Arena) void {
        if (f.heal_wait > 0 or f.flash > 0 or f.fall > 0) {
            f.heal_charge = 0;
            return;
        }
        if (f.heal_charge == 0 and f.hp == f.max_hp) {
            var wounds = peers.healingCandidates() orelse return;
            while (wounds.next()) |i| {
                if (inReach(f, &peers.slots[i], area)) break;
            } else return;
        }
        f.heal_charge += tick;
        if (f.heal_charge < windup) return;
        f.heal_charge = 0;
        f.heal_wait = cooldown;
        var wounds = peers.healingCandidates() orelse return;
        while (wounds.next()) |i| {
            const target = &peers.slots[i];
            if (!inReach(f, target, area)) continue;
            target.heal(heal_amount);
            target.heal_motes = heal_mote_time;
        }
    }

    pub fn advance(f: *Foe, hero: V, hero_face: V, distance: f32, peers: *ai.Peers, area: *arena.Arena, random: std.Random, effects: *fx.Effects) bool {
        switch (f.state) {
            .idle => {
                heal(f, peers, area);
                if (f.heal_charge == 0) return false;
                f.wander.goal = null;
            },
            .chase => if (f.warp.active()) {
                Warp.advance(f, hero, hero_face, peers, area, random, effects);
            } else if (!evade(f, hero, hero_face, distance, peers, area, random)) heal(f, peers, area),
            else => return false,
        }
        return true;
    }

    fn evade(f: *Foe, hero: V, hero_face: V, distance: f32, peers: *ai.Peers, area: *arena.Arena, random: std.Random) bool {
        if (distance >= spacing or !combat.clearLevelTorso(f.pos, hero, area)) return false;
        const toward = f.steerToward(hero);
        if (Warp.begin(f, hero, hero_face, peers, area)) return true;
        const away = toward.negate();
        const t = f.tune();
        const step = t.speed * f.hopDrive() * tick;
        const exposure = ai.Exposure.of(f, hero, area);
        for ([_]f32{ 0, std.math.pi / 4.0, -std.math.pi / 4.0 }) |turn| {
            const dir = calc.Rotation.of(turn).yaw(away);
            const next = area.move(f.pos, calc.offsetXZ(f.pos, dir, step));
            if (calc.distXZ(next, hero) < distance + step * 0.25 or calc.distXZ(next, f.home) > ai.leash_radius or exposure.lostAt(next)) continue;
            f.heal_charge = 0;
            f.pos = next;
            f.stride += t.cadence * tick;
            return true;
        }
        if (distance > f.attack().trigger) return false;
        f.heal_charge = 0;
        if (!f.squaredUp(toward)) {
            f.hopInPlace();
            return true;
        }
        if (ai.chooseBlow(f, hero, distance, area, random)) |i| f.windUp(i);
        return true;
    }
};

test "an idle regal slime stops wandering and checks reach again when the pulse lands" {
    const area = try arena.testArena();
    defer area.destroy();
    var slots = [_]Foe{
        .spawn(.regal_slime, v(0, 0, 0)),
        .spawn(.slime, v(1.6, 0, 0)),
        .spawn(.slime, v(6, 0, 0)),
    };
    var peers = ai.Peers{ .slots = &slots };
    var prng = std.Random.DefaultPrng.init(1);
    const hero = v(0, 0, 8);
    const face = v(0, 0, -1);
    var effects = fx.Effects{};
    const caster = &slots[0];
    caster.ai = .idle_junkyard_dog;
    caster.wander.goal = v(0, 0, 1);
    for (slots[1..]) |*ally| ally.hp -= 1;
    try std.testing.expect(Regal.advance(caster, hero, face, 8, &peers, area, prng.random(), &effects));
    try std.testing.expect(caster.wander.goal == null);
    try std.testing.expectEqual(tick, caster.heal_charge);

    std.mem.swap(V, &slots[1].pos, &slots[2].pos);
    caster.heal_charge = Regal.windup - tick / 2;
    try std.testing.expect(!Regal.advance(caster, hero, face, 8, &peers, area, prng.random(), &effects));
    try std.testing.expectEqual(slots[1].max_hp - 1, slots[1].hp);
    try std.testing.expectEqual(slots[2].max_hp, slots[2].hp);
    try std.testing.expectEqual(heal_mote_time, slots[2].heal_motes);
}

pub const Pose = struct {
    pos: V,
    face: V,
    size: f32 = 1,
    hop: f32 = 0,
    stretch: f32 = 1,
    height_scale: f32 = 1,
    lean: f32 = 0,
    reach: f32 = 1,
    jiggle: f32 = 0,
    shut: f32 = 0,
    clock: f32 = 0,
    fitting: wardrobe.Fitting = .{},
    regal: bool = false,
    crown_pitch: f32 = 0,
    slosh: f32 = 0,
    crown_glow: f32 = 0,
    heal_motes: f32 = 0,
    heal_phase: f32 = 0,
    coil: f32 = 0,
    drain: f32 = 0,

    fn whirl(p: Pose, up: f32) calc.Rotation {
        if (p.coil == 0 and p.drain == 0) return .{};
        return .of(1.7 * p.coil * up + p.drain * (1.25 * tau + 1.9 * up));
    }

    fn drainWidth(p: Pose) f32 {
        return 1 + 0.4 * calc.ease(p.drain, 0, 0.5) - 1.1 * calc.ease(p.drain, 0.45, 1);
    }

    fn drainHeight(p: Pose) f32 {
        return 1 - 0.95 * calc.ease(p.drain, 0, 0.85);
    }

    fn bodyRadius(p: Pose) f32 {
        return body_share * p.size;
    }
    fn height(p: Pose) f32 {
        return height_share * p.size;
    }

    fn lift(p: Pose) f32 {
        return p.hop * 0.22 * p.size;
    }

    fn crownSeat(p: Pose) V {
        const seat = p.point(v(0, p.height() * crown_seat, 0));
        return v(seat.x, seat.y - 0.95 * p.size * calc.ease(p.drain, 0.45, 1), seat.z);
    }

    fn crownPoint(p: Pose, seat: V, a: V) V {
        const leaned = calc.Rotation.of(p.crown_pitch).pitchAbout(crown_roll.rollAbout(a, 0), 0);
        return melee.bodyPoint(seat, p.face, 0, 0, p.whirl(crown_seat).yaw(v(leaned.x, leaned.y * p.height_scale, leaned.z)).scale(p.size));
    }

    pub fn crownGlowCenter(p: Pose) V {
        return p.crownPoint(p.crownSeat(), crystal_glow_center);
    }

    pub fn crownHalo(p: Pose) ?struct { center: V, width: f32, height: f32 } {
        if (!p.regal or p.crown_glow <= 0) return null;
        const spread = (0.33 + 0.16 * p.crown_glow) * p.size;
        return .{ .center = p.crownGlowCenter(), .width = spread, .height = spread * 1.12 };
    }

    pub const HealMote = struct { pos: V, span: f32, opacity: f32 };

    fn shellSpan(p: Pose) f32 {
        const across = (1 + 0.09 * p.jiggle) / @sqrt(@max(0.3, p.stretch));
        return shellRadius(p.size) * across * p.drainWidth();
    }

    pub fn healMoteFringe(p: Pose, mote: HealMote, right: V) f32 {
        const shell = p.shellSpan();
        const across = shell * calc.dotXZ(right, calc.leftXZ(p.face));
        const ahead = calc.dotXZ(right, p.face);
        const reach = shell * p.reach * ahead;
        const shear = 1.44 * p.lean * p.height() * ahead;
        const side = calc.dotXZ(right, mote.pos.subtract(p.pos)) - shear * 0.5;
        const outside = @abs(side) - @sqrt(across * across + reach * reach) - @abs(shear) * 0.5 - 1.5 * mote.span;
        return calc.ease(outside, 0, 0.10 * p.size);
    }

    pub fn healMote(p: Pose, index: usize) HealMote {
        const slot: f32 = @floatFromInt(index);
        const stagger: f32 = @floatFromInt(index % 5);
        const age = std.math.clamp((1 - p.heal_motes) * 1.24 - stagger * 0.054, 0, 1);
        const angle = p.heal_phase + slot * calc.golden_angle + 0.62 * age;
        const shell = p.shellSpan();
        const forward = shell * p.reach;
        const shear = 1 + @abs(p.lean) * p.height() * 1.44 / forward;
        const gap = (0.11 + 0.34 * age + 0.014 * stagger) * p.size;
        const y = p.size * (0.20 + 0.054 * stagger + 0.62 * age) + p.lift();
        const local = v((shell * shear + gap) * @cos(angle), y, (forward * shear + gap) * @sin(angle));
        return .{
            .pos = melee.bodyPoint(p.pos, p.face, 0, 0, local),
            .span = (0.025 + 0.006 * stagger) * p.size * (1 - 0.42 * age),
            .opacity = calc.ease(age, 0, 0.14) * (1 - calc.ease(age, 0.44, 1)),
        };
    }

    pub fn slay(p: *Pose, seconds: f32, fate: u32) void {
        var prng = std.Random.DefaultPrng.init(fate);
        const r = prng.random();
        const phase = r.float(f32) * tau;
        const pace = 0.8 + 0.4 * r.float(f32);
        const quiver = 1 - calc.ease(seconds, 0, shudder_time);
        const settled = calc.ease(seconds, 0, death_settle_time);
        p.jiggle = quiver;
        p.shut = 1;
        p.hop *= 1 - settled;
        p.clock = seconds * pace + phase;
        const shudder = 1 - shudder_squash * (1 + quiver * @sin(seconds * shudder_rate * pace + phase));
        p.stretch = std.math.lerp(p.stretch, shudder, settled);
        p.height_scale = std.math.lerp(1, sunk_height, calc.ease(seconds, shudder_time, shudder_time + sink_time));
    }

    pub fn bounds(p: Pose) paper.Bounds {
        return .{
            .center = v(p.pos.x, p.pos.y + p.height() * 0.5 + p.lift(), p.pos.z),
            .radius = (if (p.regal) @as(f32, 1.48) else 1.15) * p.size + 0.3,
        };
    }

    fn point(p: Pose, a: V) V {
        const h = p.height();
        const up = std.math.clamp(a.y / h, 0, 1.2);
        const wobble = if (p.jiggle == 0) 0 else p.jiggle * 0.09 * @sin(p.clock * 31 + up * 4.5 + a.x * 6);
        const across = (1 + wobble) / @sqrt(@max(0.3, p.stretch)) * p.drainWidth();
        const turned = p.whirl(up).yaw(a);
        const x = turned.x * across + p.slosh * h * up * up;
        const z = turned.z * across * p.reach + p.lean * h * up * up;
        const y = a.y * p.stretch * (1 - wobble) * p.height_scale * p.drainHeight() + p.lift();
        return melee.bodyPoint(p.pos, p.face, 0, 0, v(x, y, z));
    }
};

fn hash(i: i32, j: i32) f32 {
    var h: u32 = @bitCast(i *% 374761393 +% j *% 668265263);
    h = (h ^ (h >> 13)) *% 1274126177;
    h ^= h >> 16;
    return @as(f32, @floatFromInt(h & 0xffff)) / 0xffff * 2 - 1;
}

const gel_spread: f32 = 1.25;
const body_share: f32 = 0.46;
const height_share: f32 = 0.7;

pub fn shellRadius(size: f32) f32 {
    return body_share * size * gel_spread * (1 + lump_depth + flank_bulge);
}

pub fn spitPoint(f: *const Foe) V {
    return f.pos.add(v(0, 0.5 * height_share * f.tune().size, 0));
}
const gel_rise: f32 = 1.15;
const lump_depth: f32 = 0.11;
const flank_bulge: f32 = 0.06;
const flank_phase: f32 = 2.2;
const eye_theta: f32 = 1.1;
const eye_phi: f32 = 1.5;
const eye_inset: f32 = 0.88;
const iris_lift: f32 = 0.055;
const rim_sides = 12;
const nerve_root = v(0, 0.11, 0);
const curls = [_][6]V{
    .{ nerve_root, v(-0.10, 0.17, 0.04), v(-0.21, 0.20, 0.10), v(-0.29, 0.16, 0.06), v(-0.30, 0.11, -0.05), v(-0.22, 0.08, -0.12) },
    .{ nerve_root, v(-0.07, 0.08, -0.08), v(-0.15, 0.10, -0.16), v(-0.14, 0.17, -0.25), v(-0.04, 0.22, -0.28), v(0.04, 0.20, -0.20) },
    .{ nerve_root, v(0.09, 0.16, -0.05), v(0.18, 0.19, -0.07), v(0.21, 0.16, -0.15), v(0.16, 0.11, -0.23), v(0.06, 0.09, -0.26) },
    .{ nerve_root, v(0.10, 0.10, 0.04), v(0.21, 0.15, 0.02), v(0.28, 0.19, 0.10), v(0.24, 0.16, 0.20), v(0.16, 0.10, 0.22) },
    .{ nerve_root, v(0.01, 0.07, 0.09), v(-0.03, 0.10, 0.19), v(-0.13, 0.16, 0.24), v(-0.22, 0.17, 0.20), v(-0.24, 0.11, 0.11) },
};

const Dome = struct {
    radial: f32,
    flank: f32,
    x: f32,
    z: f32,
    height: f32,

    fn init(phi: f32, theta: f32, lump: f32) Dome {
        return .{
            .radial = std.math.pow(f32, @max(0, @sin(phi)), 0.55),
            .flank = 1 + lump + flank_bulge * @cos(theta + flank_phase),
            .x = @cos(theta),
            .z = @sin(theta),
            .height = 1 - @cos(phi),
        };
    }

    fn point(d: Dome, p: Pose, inset: f32) V {
        const r = p.bodyRadius() * d.radial * d.flank * inset;
        return v(r * d.x, p.height() * d.height * 0.5, r * d.z);
    }
};

const shell_lattice = grid: {
    @setEvalBranchQuota(50_000);
    var grid: [rows + 1][segments]Dome = undefined;
    for (&grid, 0..) |*row, ring| {
        const phi = std.math.pi * @as(f32, @floatFromInt(ring)) / rows;
        for (row, 0..) |*sample, k| {
            const theta = tau * @as(f32, @floatFromInt(k)) / segments;
            const lump = if (ring == 0 or ring == rows) 0 else lump_depth * hash(@intCast(ring), @intCast(k));
            sample.* = .init(phi, theta, lump);
        }
    }
    break :grid grid;
};

fn surface(p: Pose, ring: usize, segment: usize) V {
    var point = shell_lattice[ring][segment % segments].point(p, gel_spread);
    point.y *= gel_rise;
    return point;
}

fn surfaceAt(p: Pose, phi: f32, theta: f32, inset: f32) V {
    return domePoint(p, phi, theta, 0, inset);
}

fn domePoint(p: Pose, phi: f32, theta: f32, lump: f32, inset: f32) V {
    return Dome.init(phi, theta, lump).point(p, inset);
}

const Map = struct {
    pose: *const Pose,
    crown_seat: ?V = null,

    pub fn point(m: Map, a: V) V {
        if (m.crown_seat) |seat| return m.pose.crownPoint(seat, a);
        return m.pose.point(a);
    }
};

const Paper = paper.Figure(Map);

fn membrane(p: Paper) void {
    const skin = p.painted(if (p.map.pose.regal) .regal_gel else .gel);
    var below: [segments]V = undefined;
    for (&below, 0..) |*point, k| point.* = surface(p.map.pose.*, 0, k);
    for (1..rows + 1) |ring| {
        var above: [segments]V = undefined;
        for (&above, 0..) |*point, k| point.* = surface(p.map.pose.*, ring, k);
        for (0..segments) |k| {
            const n = (k + 1) % segments;
            const side = @cos(tau * @as(f32, @floatFromInt(k)) / segments + 2.6);
            const color: u24 = if (ring >= rows - 1 and side < 0.2) gel_glow else if (ring == 1) gel_shade else gel;
            skin.quad(below[k], below[n], above[n], above[k], color);
        }
        below = above;
    }
}

fn nerve(ink: Paper, comptime sides: usize, path: *const [6]V, widths: [6]f32) [sides]V {
    var previous: [sides]V = undefined;
    for (path, widths, 0..) |at, width, i| {
        const axis = path[@min(i + 1, path.len - 1)].subtract(path[i -| 1]).normalize();
        const frame = paper.basis(axis, v(0, 1, 0), null);
        const r = width * ink.map.pose.size;
        const ring = paper.section(sides, at, frame.x, frame.y, r, r);
        if (i == 0) ink.fanReversed(at, &ring, vein_deep) else ink.join(&previous, &ring, if (i <= 2) vein_deep else vein);
        previous = ring;
    }
    return previous;
}

fn nervesAndEye(p: Paper, tell: bool) void {
    const nerves = p.painted(if (p.map.pose.regal) .regal_veins else .veins);
    const ink = p.plain();
    const size = p.map.pose.size;
    for (&curls) |*curl| {
        var path: [curl.len]V = undefined;
        for (&path, curl) |*point, at| point.* = at.scale(size);
        const tip = nerve(nerves, 5, &path, .{ 0.032, 0.027, 0.023, 0.019, 0.014, 0.008 });
        nerves.fan(path[path.len - 1], &tip, vein);
    }

    const center = surfaceAt(p.map.pose.*, eye_phi, eye_theta, eye_inset);
    const out = vm.vector3Normalize(v(@cos(eye_theta), 0.12, @sin(eye_theta)));
    const frame = paper.basis(out, v(0, 1, 0), null);
    const across = frame.x;
    const up = frame.y;
    const big = 0.15 * size;
    const rim_depth = big * 0.95;
    const tipped = along(up, out, -0.2);
    const rim = paper.section(rim_sides, center, across, tipped, big, rim_depth);
    const optic = nerve(nerves, rim_sides, &.{
        nerve_root.scale(size),
        v(-0.04, 0.18, 0.06).scale(size),
        v(-0.03, 0.25, 0.12).scale(size),
        v(0.04, 0.29, 0.17).scale(size),
        along(center, out, -0.16 * size),
        along(center, out, -0.09 * size),
    }, .{ 0.034, 0.029, 0.024, 0.022, 0.026, 0.039 });
    const back = paper.section(rim_sides, along(center, out, -0.057 * size), across, up, 0.76 * big, 0.76 * rim_depth);
    ink.join(&optic, &back, sclera);
    ink.join(&back, &rim, sclera);
    const dome = along(center, out, 0.05 * size);
    ink.fan(dome, &rim, sclera);
    const iris_center = along(center, out, iris_lift * size);
    const pupil_rim = paper.section(10, iris_center, across, up, 0.55 * big, 0.6 * big);
    ink.fan(along(iris_center, out, 0.006), &pupil_rim, if (tell) iris_tell else iris);
    const lid = paper.lid(rim_sides, along(center, out, iris_lift * size + 0.018), across, tipped, big, rim_depth, p.map.pose.shut);
    ink.fan(lid.center, &lid.edge, gel_shade);
}

fn crown(p: Paper) void {
    const pose = p.map.pose;
    var seated = p;
    seated.map.crown_seat = pose.crownSeat();
    const gold = seated.painted(.crown_gold);
    const metal = wardrobe.Part.crown_gold.pigment();
    const rim = [_]V{
        v(-0.269, -0.018, -0.025), v(-0.201, -0.037, -0.140), v(-0.101, -0.006, -0.193),
        v(0.049, -0.022, -0.202),  v(0.194, -0.041, -0.163),  v(0.278, -0.019, -0.083),
        v(0.283, 0.019, 0.063),    v(0.304, 0.174, 0.180),    v(0.169, 0.058, 0.255),
        v(0.103, 0.128, 0.213),    v(0.046, 0.019, 0.237),    v(-0.024, -0.035, 0.224),
        v(-0.150, -0.014, 0.189),  v(-0.255, 0.007, 0.098),
    };
    var base: [rim.len]V = undefined;
    var bevel: [rim.len]V = undefined;
    var inset: [rim.len]V = undefined;
    for (rim, 0..) |edge, i| {
        const low = @min(edge.y - 0.056, -0.036) + 0.009 * hash(@intCast(i), 21);
        base[i] = v(edge.x * 0.99, low - 0.026, edge.z * 0.98);
        bevel[i] = v(edge.x * 1.05, low, edge.z * 1.04);
        inset[i] = v(edge.x * 0.84, edge.y - 0.016, edge.z * 0.83);
    }
    paper.strip(gold, &base, &bevel, null, paper.tintHex(metal, 0.65));
    for (rim, 0..) |edge, i| {
        const j = (i + 1) % rim.len;
        const grain = hash(@intCast(i), 19);
        gold.quad(bevel[i], edge, rim[j], bevel[j], paper.tintHex(metal, 0.94 + 0.17 * grain));
        gold.quad(edge, inset[i], inset[j], rim[j], paper.tintHex(metal, 1.14 + 0.14 * grain));
    }
    crownGem(seated.painted(.crown_crystal), pose.crown_glow);
}

fn crownGem(p: Paper, glow: f32) void {
    const color = wardrobe.Part.crown_crystal.pigment();
    const low = [_]V{
        v(0.054, -0.029, 0.095), v(0.126, -0.026, 0.037), v(0.212, -0.018, 0.064),
        v(0.213, -0.032, 0.156), v(0.146, -0.019, 0.201), v(0.081, -0.017, 0.171),
    };
    const shoulder = [_]V{
        v(-0.013, 0.363, 0.091), v(0.092, 0.334, -0.007), v(0.250, 0.355, 0.025),
        v(0.309, 0.397, 0.171),  v(0.165, 0.302, 0.261),  v(0.041, 0.369, 0.211),
    };
    const peak = v(0.195, 0.548, 0.126);
    for ([_]f32{ 0.72, 0.61, 0.57, 0.78, 1.03, 0.66 }, 0..) |shade, i| {
        const j = (i + 1) % low.len;
        const gleam = 0.78 * glow;
        const face = paper.tintHex(color, shade + gleam);
        const edge = paper.tintHex(color, shade + 0.22 + gleam);
        p.quad(low[i], shoulder[i], shoulder[j], low[j], face);
        p.tri(peak, shoulder[j], shoulder[i], edge);
    }
}

pub fn dress(pose: Pose, look: paper.FoeLook, body: *paper.Mesh, shell: *paper.Mesh) void {
    const p = Paper{ .map = .{ .pose = &pose }, .flash = look.flash, .mesh = body.start(), .fitting = pose.fitting };
    nervesAndEye(p, look.tell);
    if (pose.regal) crown(p);
    membrane(.{ .map = .{ .pose = &pose }, .flash = look.flash, .alpha = membrane_alpha, .mesh = shell.start(), .fitting = pose.fitting });
}

pub fn marks(size: f32, regal: bool) paper.Marks {
    return .{ .bar = (if (regal) @as(f32, 1.37) else 0.8) * size + 0.4, .lock = 0.4 * size };
}

test "healing motes fade on both ends and stay clear of a moving shell" {
    const rest = Pose{ .pos = v(1, 0, 2), .face = v(0, 0, 1), .heal_motes = 1 };
    try std.testing.expectEqual(@as(f32, 0), rest.healMote(0).opacity);
    var pose = rest;
    pose.heal_motes = 0.91;
    try std.testing.expect(pose.healMote(0).opacity > 0 and pose.healMote(0).opacity < 1);
    pose.heal_motes = 0.29;
    try std.testing.expect(pose.healMote(0).opacity > 0 and pose.healMote(0).opacity < 1);
    pose.heal_motes = 0;
    try std.testing.expectEqual(@as(f32, 0), pose.healMote(0).opacity);

    for ([_][3]f32{ .{ 1, 0, 1 }, .{ 1.3, -0.2, 0.9 }, .{ 0.68, 0.35, 1.65 }, .{ 0.8, -0.24, 1.2 } }) |shape| {
        pose.stretch = shape[0];
        pose.lean = shape[1];
        pose.reach = shape[2];
        pose.hop = 0.8;
        pose.jiggle = 0.35;
        pose.heal_motes = 0.69;
        for (0..heal_mote_count) |i| {
            const mote = pose.healMote(i);
            for (0..36) |heading| {
                const a = tau * @as(f32, @floatFromInt(heading)) / 36;
                const outward = v(@cos(a), 0, @sin(a));
                var closest: f32 = std.math.inf(f32);
                for (0..rows + 1) |ring| for (0..segments) |segment| {
                    const separation = calc.dotXZ(mote.pos.subtract(pose.point(surface(pose, ring, segment))), outward);
                    closest = @min(closest, separation);
                };
                if (closest >= 1.5 * mote.span) break;
            } else return error.HealingMoteEntersGel;
        }
    }
}

test "the gel shell stays in bounds and above its lift through squash, stretch and a hop" {
    var pose = Pose{ .pos = v(1, 0, 2), .face = v(0, 0, 1), .size = 0.72 };
    for ([_][3]f32{ .{ 1, 0, 1 }, .{ 1.3, 0, 0.9 }, .{ 0.68, 0.35, 1.65 }, .{ 1.15, 1, 1 } }) |shape| {
        pose.stretch = shape[0];
        pose.lean = shape[1];
        pose.reach = shape[2];
        pose.hop = @max(0, shape[0] - 1);
        for (0..rows + 1) |ring| for (0..segments) |k| {
            const point = pose.point(surface(pose, ring, k));
            try std.testing.expect(point.y >= pose.pos.y + pose.lift() - 0.002);
            try std.testing.expect(pose.bounds().contains(point));
        };
    }
    pose = .{ .pos = v(0, 0, 0), .face = v(1, 0, 0) };
    const eye_spot = pose.point(surfaceAt(pose, eye_phi, eye_theta, 1));
    try std.testing.expect(eye_spot.x > 0.1);
}

test "slime nerves curl loosely around a shared root low inside the gel" {
    for (curls) |curl| {
        try std.testing.expectEqual(nerve_root, curl[0]);
        try std.testing.expect(calc.lengthXZ(curl[curl.len - 1]) > 0.18);
    }
    var body = paper.Mesh{};
    defer body.deinit();
    var membrane_mesh = paper.Mesh{};
    defer membrane_mesh.deinit();
    for ([_]foes.FoeKind{ .slime, .slime_half, .slime_quarter, .regal_slime }) |k| {
        const size = foes.tuning(k).size;
        const pose = Pose{ .pos = calc.zero, .face = v(0, 0, 1), .size = size, .regal = k == .regal_slime };
        const shell = struct {
            fn inner(p: Pose, phi: f32) f32 {
                return domePoint(p, phi, 0, -lump_depth, gel_spread).x / (1 + flank_bulge * @cos(flank_phase)) * (1 - flank_bulge);
            }
        }.inner;
        const eye_rim = surfaceAt(pose, eye_phi, eye_theta, eye_inset);
        const bulge = calc.lengthXZ(eye_rim) + iris_lift * size;
        try std.testing.expect(bulge < shell(pose, eye_phi));
        dress(pose, .{}, &body, &membrane_mesh);
        var low: usize = 0;
        var total: usize = 0;
        for (body.vertices.items) |vertex| {
            const color = wardrobe.hexOf(vertex.c);
            if (color != vein and color != vein_deep) continue;
            total += 1;
            const at = vertex.p;
            try std.testing.expect(at.y > 0.03 * size and at.y < pose.height() * 0.55);
            const phi = std.math.acos(1 - 2 * at.y / (pose.height() * gel_rise));
            try std.testing.expect(calc.lengthXZ(at) < shell(pose, phi));
            if (at.y < 0.25 * size and calc.lengthXZ(at) < 0.34 * size) low += 1;
        }
        try std.testing.expect(low * 3 > total * 2);
    }
}

test "the slime optic nerve shares a full rim with the eye as the gel moves" {
    const Study = @import("mesh_study.zig").SizedStudy("slime-nerves", 256, 264);
    var frames = try Study.open("REVERIE_SLIME_NERVES", v(0, 0.56, 0));
    defer if (frames) |*s| s.deinit();
    if (frames) |*s| s.side.view = s.side.view.scaled(2);
    var body = paper.Mesh{};
    defer body.deinit();
    var shell = paper.Mesh{};
    defer shell.deinit();
    var points = std.AutoHashMap([3]u32, void).init(std.testing.allocator);
    defer points.deinit();
    for ([_]foes.FoeKind{ .slime, .slime_half, .slime_quarter, .regal_slime }) |kind| {
        var foe = Foe.spawn(kind, calc.zero);
        for (0..6) |i| {
            foe.face = calc.Rotation.of(calc.number(i) * 1.2).yaw(v(-1, 0, 0));
            switch (i) {
                0 => {},
                1 => {
                    foe.state = .chase;
                    foe.pace = 1;
                    foe.stride = std.math.pi / 2.0;
                },
                2 => {
                    foe.windUp(0);
                    foe.setWindupProgress(0.8);
                },
                3 => foe.finishWindup(),
                4 => foe.setRecoverProgress(0.3),
                5 => {
                    foe.state = .idle;
                    if (kind == .regal_slime) foe.warp.depth = 0.4 else foe.slain = 0.25;
                },
                else => unreachable,
            }
            const pose = @import("figure_pose.zig").slimePose(foe, calc.number(i) * 0.3);
            dress(pose, .{}, &body, &shell);
            points.clearRetainingCapacity();
            for (body.vertices.items) |vertex| {
                if (wardrobe.hexOf(vertex.c) == vein) try points.put(@bitCast(vertex.p), {});
            }
            const before = points.count();
            for (body.vertices.items) |vertex| {
                if (wardrobe.hexOf(vertex.c) == sclera) _ = points.remove(@bitCast(vertex.p));
            }
            try std.testing.expectEqual(rim_sides, before - points.count());
            if (frames) |*s| try s.add(&.{&body}, kind == .regal_slime and i == 5);
        }
    }
}

test "a slain slime quivers differently by fate and sinks to the ground" {
    const sample = v(0.3, 0.4, 0.2);
    var first = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1), .clock = 12 };
    var second = first;
    second.clock = 47;
    first.slay(shudder_time, 3);
    const settled_height = first.point(sample).y;
    first.slay(shudder_time + sink_time, 3);
    second.slay(shudder_time + sink_time * 2, 3);
    try std.testing.expect(first.point(sample).y < settled_height * 0.25);
    try std.testing.expectEqual(first.pos.y, first.point(v(0, 0, 0)).y);
    try std.testing.expectEqual(first.point(sample), second.point(sample));
    var distinct: usize = 0;
    for (1..12) |fate| {
        var a = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1) };
        var b = a;
        a.slay(shudder_time / 4, 0);
        b.slay(shudder_time / 4, @intCast(fate));
        if (vm.vector3Distance(a.point(sample), b.point(sample)) > 1e-3) distinct += 1;
        try std.testing.expect(b.bounds().contains(b.point(sample)));
    }
    try std.testing.expect(distinct >= 9);
}

test "a slime slain mid-hop settles from its live height and stretch" {
    const airborne = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1), .hop = 1, .stretch = 1.2 };
    var slain = airborne;
    slain.slay(0, 5);
    try std.testing.expectEqual(airborne.hop, slain.hop);
    try std.testing.expectEqual(airborne.stretch, slain.stretch);
    slain = airborne;
    slain.slay(death_settle_time, 5);
    try std.testing.expectEqual(@as(f32, 0), slain.hop);
}
