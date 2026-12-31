const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const foes = @import("foe.zig");
const foe_ai = @import("foe_ai.zig");
const fx = @import("fx.zig");
const hazards = @import("lantern_hazards.zig");
const fungal = @import("fungal_warden.zig");
const time = @import("sim_time.zig");

const V = @import("raylib").Vector3;
const v = V.init;
const tick = time.tick;
const Blow = foes.Blow;
const Part = @import("wardrobe.zig").Part;
const Source = hazards.Source;
pub const Target = hazards.Target;
pub const Ball = hazards.Gob;

pub const Strain = enum {
    neruj,
    split_morel,

    pub fn sizes(s: Strain) [2]f32 {
        return switch (s) {
            .neruj => .{ 0.4, 1.2 },
            .split_morel => .{ 0.4, 0.62 },
        };
    }

    pub fn crystal(s: Strain) Part {
        return switch (s) {
            .neruj => .neruj_crystal,
            .split_morel => .morel_shrooms,
        };
    }

    pub fn flesh(s: Strain) Part {
        return switch (s) {
            .neruj => .neruj_flesh,
            .split_morel => .morel_flesh,
        };
    }

    pub fn blow(s: Strain) Blow {
        return switch (s) {
            .neruj => foes.fungal_blows.get(.sprout),
            .split_morel => foes.morel_blows.get(.sprout),
        };
    }
};

pub const Bed = struct {
    middle: V,
    reach: f32,
    strain: Strain = .neruj,
    spared: ?struct { at: V, radius: f32 } = null,
};

pub const Puff = struct {
    pub const count = 16;
    pub const rise: f32 = 0.44;
    pub const linger: f32 = 2.8;
    const fade: f32 = 0.48;
    const interval: f32 = 0.65;

    from: V,
    to: V,
    peak: f32,
    flight: f32,
    phase: f32,
    source: Source,
    age: f32 = 0,

    pub fn pos(p: Puff) V {
        const launch = calc.ramp(p.age, 0, rise);
        const fall = calc.ramp(p.age, rise, p.flight);
        const spread = 0.43 * launch * (1.81 - 0.81 * launch) + 0.57 * (1 - (1 - fall) * (1 - fall));
        const wave = p.phase + 3.1 * p.age;
        const drift = (0.41 + 0.18 * @sin(wave)) * calc.parabola(spread);
        var at = calc.offsetXZ(p.from.lerp(p.to, spread), calc.heading(wave, 0), drift);
        const top = p.from.y + p.peak;
        const descent = fall * fall * (2 - fall);
        at.y = std.math.lerp(p.from.y, top, launch * (2 - launch)) - (top - p.to.y - 0.17) * descent;
        return at;
    }

    pub fn shown(p: Puff) f32 {
        return calc.ease(p.age, 0, 0.085) * (1 - calc.ease(p.age - p.flight, linger, linger + fade));
    }

    pub fn bloom(p: Puff) f32 {
        return calc.ease(p.age - p.flight, 0, 0.26);
    }

    pub fn reach() f32 {
        return foes.morel_blows.get(.puffs).reach;
    }
};

pub const Shroom = struct {
    pub const reach: f32 = 1.55;
    pub const girth: f32 = 0.58;
    pub const gap: f32 = 1.9;
    pub const pop: f32 = 0.5;
    pub const flash: f32 = 0.28;
    pub const wither: f32 = 0.6;
    pub const fuses = [2]f32{ 4.2, 6 };
    const startle: f32 = 0.16;

    pos: V,
    seed: f32,
    fuse: f32,
    size: f32 = 1,
    strain: Strain = .neruj,
    source: Source = .{},
    age: f32 = 0,
    ends: enum { burst, wilt } = .burst,
    ended: ?f32 = null,

    pub fn grown(s: Shroom) f32 {
        const t = calc.ramp(s.age, 0, pop);
        return s.size * calc.ease(t, 0, 0.7) * (1 + 0.22 * calc.arch(calc.ramp(t, 0.35, 1)));
    }

    pub fn heat(s: Shroom) f32 {
        const t = calc.ramp(s.age, pop, s.fuse);
        return t * t;
    }

    pub fn shown(s: Shroom) f32 {
        const age = s.ended orelse return 1;
        return 1 - calc.ease(age, 0, if (s.ends == .burst) flash else wither);
    }

    fn touchedBy(s: Shroom, hero: Target) bool {
        return s.age > pop and combat.sameLevel(s.pos, hero.pos) and calc.distXZ(s.pos, hero.pos) <= s.size * girth * (1 + 0.3 * s.heat()) + hero.radius;
    }

    fn end(s: *Shroom, how: @FieldType(Shroom, "ends")) void {
        if (s.ended != null) return;
        s.ends = how;
        s.ended = 0;
    }
};

pub const Flare = struct {
    pos: V,
    floor: f32,
    size: f32,
    strain: Strain = .neruj,
    source: Source = .{},
    age: f32 = 0,

    pub const life: f32 = 0.9;

    pub fn spent(f: Flare) f32 {
        return calc.ramp(f.age, 0, life);
    }
};

pub fn ageFlares(flares: anytype) void {
    var i = flares.len;
    while (i > 0) {
        i -= 1;
        const f = &flares.slice()[i];
        f.age += tick;
        if (f.age >= Flare.life) _ = flares.orderedRemove(i);
    }
}

pub const Outcome = struct {
    struck: ?struct { blow: Blow, away: V } = null,
    tremor: ?foe_ai.Tremor = null,
    puff_damage: u16 = 0,
    gas: std.BoundedArray(V, Fungi.ball_capacity) = .{},

    fn shake(out: *Outcome, tremor: foe_ai.Tremor) void {
        if (out.tremor == null or out.tremor.?.strength < tremor.strength) out.tremor = tremor;
    }

    fn strike(out: *Outcome, blow: Blow, away: V) void {
        if (out.struck == null) out.struck = .{ .blow = blow, .away = away };
    }
};

pub const Fungi = struct {
    pub const field: f32 = 10;
    const spread = foe_ai.leash_radius / field;
    pub const swarm: comptime_int = @intFromFloat(@round(fungal.Sprout.fury * spread * spread));
    pub const shroom_capacity = swarm;
    pub const ball_capacity = 8;
    pub const puff_capacity = 4 * Puff.count;
    pub const flare_capacity = shroom_capacity;

    comptime {
        std.debug.assert(fungal.Sprout.fury <= shroom_capacity and fungal.Spores.releases.len <= ball_capacity);
    }

    shrooms: std.BoundedArray(Shroom, shroom_capacity) = .{},
    balls: std.BoundedArray(Ball, ball_capacity) = .{},
    puffs: std.BoundedArray(Puff, puff_capacity) = .{},
    puff_wait: f32 = 0,
    flares: std.BoundedArray(Flare, flare_capacity) = .{},

    fn flare(h: *Fungi, shroom: *const Shroom, area: *const arena.Arena) void {
        const at = shroom.pos.add(v(0, 0.7 * shroom.size, 0));
        hazards.pushEvicting(&h.flares, .{ .pos = at, .floor = area.floorBelow(at), .size = shroom.size, .strain = shroom.strain, .source = shroom.source });
    }

    pub fn spit(h: *Fungi, from: V, to: V, seed: f32, source: Source) void {
        hazards.pushEvicting(&h.balls, .{ .from = from, .to = to, .seed = seed, .source = source });
    }

    pub fn sprout(h: *Fungi, bed: Bed, hero: V, count: usize, source: Source, area: *arena.Arena, random: std.Random) void {
        const sizes = bed.strain.sizes();
        for (0..count) |_| {
            const chance = random.float(f32);
            const size = std.math.lerp(sizes[0], sizes[1], chance * @sqrt(chance));
            var tries: usize = 24;
            while (tries > 0) : (tries -= 1) {
                const out = bed.reach * @sqrt(calc.between(random, 0.03, 1));
                const at = area.walkingPoint(calc.offsetXZ(bed.middle, calc.randomHeading(random), out));
                if (!h.open(at, size, bed, hero, area)) continue;
                hazards.pushEvicting(&h.shrooms, .{ .pos = at, .seed = calc.between(random, 0, std.math.tau), .fuse = calc.pick(random, Shroom.fuses), .size = size, .strain = bed.strain, .source = source });
                break;
            }
        }
    }

    pub fn plant(h: *Fungi, origin: V, point: V, hero: V, source: Source, area: *arena.Arena, random: std.Random) void {
        const bed = Bed{ .middle = origin, .reach = calc.distXZ(origin, point), .strain = .split_morel, .spared = .{ .at = origin, .radius = @import("split_morel.zig").girth } };
        const at = area.walkingPoint(point);
        const size = calc.between(random, 0.52, bed.strain.sizes()[1]);
        if (!h.open(at, size, bed, hero, area) or !combat.clearTorso(origin, at, area)) return;
        hazards.pushEvicting(&h.shrooms, .{ .pos = at, .seed = calc.between(random, 0, std.math.tau), .fuse = 1.45, .size = size, .strain = bed.strain, .source = source });
    }

    fn open(h: *const Fungi, at: V, size: f32, bed: Bed, hero: V, area: *arena.Arena) bool {
        if (bed.spared) |body| if (calc.distXZ(at, body.at) < body.radius + size * Shroom.girth) return false;
        if (!combat.sameLevel(bed.middle, at) or !area.fitsAt(at, size * Shroom.girth) or calc.distXZ(at, hero) < size * Shroom.gap) return false;
        if (combat.acrossMist(bed.middle, at, area)) return false;
        return for (h.shrooms.constSlice()) |other| {
            if (other.ended == null and calc.distXZ(other.pos, at) < 0.5 * (size + other.size) * Shroom.gap) break false;
        } else true;
    }

    pub fn scatterPuffs(h: *Fungi, origin: V, pore: V, face: V, source: Source, area: *arena.Arena, random: std.Random) void {
        const middle = calc.offsetXZ(origin, face, 3.3);
        for (0..Puff.count) |_| {
            if (h.puffs.len == h.puffs.capacity()) break;
            for (0..18) |_| {
                const spot = calc.offsetXZ(middle, calc.randomHeading(random), 5.9 * @sqrt(random.float(f32)));
                const at = area.walkingPoint(spot);
                if (calc.distXZ(at, origin) < 1.55 or !area.fitsAt(at, 0.42)) continue;
                if (combat.acrossMist(origin, at, area) or !combat.clearLevelTorso(origin, at, area)) continue;
                for (h.puffs.constSlice()) |other| {
                    if (calc.distXZ(other.to, at) < 2 * Puff.reach()) break;
                } else {
                    h.puffs.appendAssumeCapacity(.{
                        .from = pore,
                        .to = at,
                        .peak = calc.between(random, 1.42, 2.8),
                        .flight = calc.between(random, 2.85, 4.75),
                        .phase = calc.between(random, 0, std.math.tau),
                        .source = source,
                    });
                    break;
                }
            }
        }
    }

    fn stepPuffs(h: *Fungi, hero: ?Target, area: *arena.Arena, out: *Outcome) void {
        h.puff_wait = @max(0, h.puff_wait - tick);
        var i = h.puffs.len;
        while (i > 0) {
            i -= 1;
            const p = &h.puffs.slice()[i];
            p.age += tick;
            const landed = p.age - p.flight;
            if (landed >= Puff.linger + Puff.fade) {
                _ = h.puffs.orderedRemove(i);
                continue;
            }
            const target = hero orelse continue;
            if (landed <= 0 or landed >= Puff.linger or h.puff_wait > 0 or !target.vulnerable or target.dodging) continue;
            if (!combat.radialReach(p.to, target.pos, Puff.reach() * p.bloom() + target.radius, area)) continue;
            h.puff_wait = Puff.interval;
            out.puff_damage = foes.morel_blows.get(.puffs).damage;
        }
    }

    pub fn quench(h: *Fungi, slot: usize) void {
        for (h.shrooms.slice()) |*shroom| if (shroom.source.slot == slot) shroom.end(.wilt);
        for (h.balls.slice()) |*ball| if (ball.source.slot == slot) ball.douse();
    }

    pub fn step(h: *Fungi, hero: ?Target, area: *arena.Arena, effects: *fx.Effects) Outcome {
        var out = Outcome{};
        ageFlares(&h.flares);
        h.stepShrooms(hero, area, effects, &out);
        h.stepBalls(hero, area, effects, &out);
        if (h.puffs.len > 0 or h.puff_wait > 0) h.stepPuffs(hero, area, &out);
        return out;
    }

    fn stepShrooms(h: *Fungi, hero: ?Target, area: *arena.Arena, effects: *fx.Effects, out: *Outcome) void {
        var i = h.shrooms.len;
        while (i > 0) {
            i -= 1;
            const shroom = &h.shrooms.slice()[i];
            if (shroom.ended) |*age| {
                age.* += tick;
                if (shroom.shown() == 0) _ = h.shrooms.orderedRemove(i);
                continue;
            }
            shroom.age += tick;
            if (hero) |target| if (shroom.touchedBy(target)) {
                shroom.age = @max(shroom.age, shroom.fuse - Shroom.startle);
            };
            if (shroom.age < shroom.fuse) continue;
            shroom.end(.burst);
            const at = shroom.pos;
            const size = shroom.size;
            const strain = shroom.strain;
            effects.burstScaled(.crystal_smoke, at, calc.zero, 18, 2.9 * size, 1.7 * size);
            effects.burstScaled(.crystal_chip, at, calc.zero, 12, 2.1 * size, size);
            effects.burstScaled(.crystal_mote, at, calc.zero, 12, 2.2 * size, 1.5 * size);
            h.flare(shroom, area);
            effects.burstScaled(.landing_dust, at, calc.zero, 8, 1.9 * size, 1.3 * size);
            out.shake(.{ .at = at, .strength = 0.55 * size });
            if (hero) |target| if (target.vulnerable and combat.radialReach(at, target.pos, size * Shroom.reach + target.radius, area)) {
                out.strike(strain.blow(), calc.faceToward(at, target.pos, v(0, 0, 1)));
            };
            @import("game_props.zig").blast(effects, area, at, size * Shroom.reach);
        }
    }

    fn stepBalls(h: *Fungi, hero: ?Target, area: *arena.Arena, effects: *fx.Effects, out: *Outcome) void {
        var i = h.balls.len;
        while (Ball.nextLanding(&h.balls, &i, hero, &.{}, area)) |landing| {
            if (landing.struck) |away| out.strike(foes.fungal_blows.get(.spores), away);
            effects.burstScaled(.spore, landing.foot, calc.zero, 18, 1.3, 1.6);
            if (area.floorClearance(landing.foot) > 0) out.gas.appendAssumeCapacity(landing.foot);
        }
    }
};
