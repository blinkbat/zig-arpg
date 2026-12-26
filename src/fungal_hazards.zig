const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const foe_ai = @import("foe_ai.zig");
const fx = @import("fx.zig");
const hazards = @import("lantern_hazards.zig");
const fungal = @import("fungal_warden.zig");
const time = @import("sim_time.zig");

const V = @import("raylib").Vector3;
const v = V.init;
const tick = time.tick;
const Move = fungal.Move;
const Source = hazards.Source;
pub const Target = hazards.Target;
pub const Ball = hazards.Gob;

pub const Shroom = struct {
    pub const reach: f32 = 1.55;
    pub const girth: f32 = 0.58;
    pub const gap: f32 = 1.9;
    pub const sizes = [2]f32{ 0.4, 1.2 };
    pub const pop: f32 = 0.5;
    pub const flash: f32 = 0.28;
    pub const wither: f32 = 0.6;
    const fuses = [2]f32{ 4.2, 6 };
    const startle: f32 = 0.16;

    pos: V,
    seed: f32,
    fuse: f32,
    size: f32 = 1,
    source: Source = .{},
    age: f32 = 0,
    ends: enum { burst, wilt } = .burst,
    ended: ?f32 = null,

    pub fn grown(s: Shroom) f32 {
        const t = calc.ramp(s.age, 0, pop);
        return s.size * calc.ease(t, 0, 0.7) * (1 + 0.22 * calc.arch(calc.ramp(t, 0.35, 1)));
    }

    // How close it is to bursting, 0 to 1.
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

// The light and ring left where a shroom goes off.
pub const Flare = struct {
    pos: V,
    floor: f32,
    size: f32,
    source: Source = .{},
    age: f32 = 0,

    pub const life: f32 = 0.9;

    pub fn spent(f: Flare) f32 {
        return calc.ramp(f.age, 0, life);
    }
};

pub const Outcome = struct {
    struck: ?struct { move: Move, away: V } = null,
    tremor: ?foe_ai.Tremor = null,
    gas: std.BoundedArray(V, Fungi.ball_capacity) = .{},

    fn shake(out: *Outcome, tremor: foe_ai.Tremor) void {
        if (out.tremor == null or out.tremor.?.strength < tremor.strength) out.tremor = tremor;
    }

    fn strike(out: *Outcome, move: Move, away: V) void {
        if (out.struck == null) out.struck = .{ .move = move, .away = away };
    }
};

pub const Fungi = struct {
    pub const shroom_capacity = 32;
    pub const ball_capacity = 8;
    pub const flare_capacity = shroom_capacity;
    pub const field: f32 = 10;

    comptime {
        std.debug.assert(fungal.Sprout.fury <= shroom_capacity and fungal.Spores.releases.len <= ball_capacity);
    }

    shrooms: std.BoundedArray(Shroom, shroom_capacity) = .{},
    balls: std.BoundedArray(Ball, ball_capacity) = .{},
    flares: std.BoundedArray(Flare, flare_capacity) = .{},

    fn flare(h: *Fungi, shroom: *const Shroom, area: *const arena.Arena) void {
        const at = shroom.pos.add(v(0, 0.7 * shroom.size, 0));
        hazards.pushEvicting(&h.flares, .{ .pos = at, .floor = area.floorBelow(at), .size = shroom.size, .source = shroom.source });
    }

    fn stepFlares(h: *Fungi) void {
        var i = h.flares.len;
        while (i > 0) {
            i -= 1;
            const f = &h.flares.slice()[i];
            f.age += tick;
            if (f.age >= Flare.life) _ = h.flares.orderedRemove(i);
        }
    }

    pub fn spit(h: *Fungi, from: V, to: V, seed: f32, source: Source) void {
        hazards.pushEvicting(&h.balls, .{ .from = from, .to = to, .seed = seed, .source = source });
    }

    pub fn sprout(h: *Fungi, origin: V, reach: f32, hero: V, count: usize, source: Source, area: *arena.Arena, random: std.Random) void {
        for (0..count) |_| {
            const chance = random.float(f32);
            const size = std.math.lerp(Shroom.sizes[0], Shroom.sizes[1], chance * @sqrt(chance));
            var tries: usize = 24;
            while (tries > 0) : (tries -= 1) {
                const out = reach * @sqrt(calc.between(random, 0.03, 1));
                const at = area.walkingPoint(calc.offsetXZ(origin, calc.randomHeading(random), out));
                if (!h.open(at, size, origin, hero, area)) continue;
                hazards.pushEvicting(&h.shrooms, .{ .pos = at, .seed = calc.between(random, 0, std.math.tau), .fuse = calc.pick(random, Shroom.fuses), .size = size, .source = source });
                break;
            }
        }
    }

    fn open(h: *const Fungi, at: V, size: f32, origin: V, hero: V, area: *arena.Arena) bool {
        if (!combat.sameLevel(origin, at) or !area.fitsAt(at, size * Shroom.girth) or calc.distXZ(at, hero) < size * Shroom.gap) return false;
        if (combat.acrossMist(origin, at, area)) return false;
        return for (h.shrooms.constSlice()) |other| {
            if (other.ended == null and calc.distXZ(other.pos, at) < 0.5 * (size + other.size) * Shroom.gap) break false;
        } else true;
    }

    pub fn quench(h: *Fungi, slot: usize) void {
        for (h.shrooms.slice()) |*shroom| if (shroom.source.slot == slot) shroom.end(.wilt);
        for (h.balls.slice()) |*ball| if (ball.source.slot == slot) ball.douse();
    }

    pub fn step(h: *Fungi, hero: ?Target, area: *arena.Arena, effects: *fx.Effects) Outcome {
        var out = Outcome{};
        h.stepFlares();
        h.stepShrooms(hero, area, effects, &out);
        h.stepBalls(hero, area, effects, &out);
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
            effects.burstScaled(.crystal_smoke, at, calc.zero, 18, 2.9 * size, 1.7 * size);
            effects.burstScaled(.crystal_chip, at, calc.zero, 12, 2.1 * size, size);
            effects.burstScaled(.crystal_mote, at, calc.zero, 12, 2.2 * size, 1.5 * size);
            h.flare(shroom, area);
            effects.burstScaled(.landing_dust, at, calc.zero, 8, 1.9 * size, 1.3 * size);
            out.shake(.{ .at = at, .strength = 0.55 * size });
            const target = hero orelse continue;
            if (target.vulnerable and combat.radialReach(at, target.pos, size * Shroom.reach + target.radius, area)) out.strike(.sprout, calc.faceToward(at, target.pos, v(0, 0, 1)));
        }
    }

    fn stepBalls(h: *Fungi, hero: ?Target, area: *arena.Arena, effects: *fx.Effects, out: *Outcome) void {
        var i = h.balls.len;
        while (i > 0) {
            i -= 1;
            switch (h.balls.slice()[i].advance(hero, area)) {
                .flying => continue,
                .gone => {},
                .landed => |landing| {
                    if (landing.struck) |away| out.strike(.spores, away);
                    effects.burstScaled(.spore, landing.foot, calc.zero, 18, 1.3, 1.6);
                    if (area.floorClearance(landing.foot) > 0) out.gas.appendAssumeCapacity(landing.foot);
                },
            }
            _ = h.balls.orderedRemove(i);
        }
    }
};
