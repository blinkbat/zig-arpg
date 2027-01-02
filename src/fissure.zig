const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const foes = @import("foe.zig");
const foe_ai = @import("foe_ai.zig");
const fx = @import("fx.zig");
const Target = @import("lantern_hazards.zig").Target;
const sim = @import("sim_time.zig");
const tick = sim.tick;

const V = @import("raylib").Vector3;

pub const speed: f32 = 16;
pub const length: f32 = 6.6;
pub const half_width: f32 = 0.45;
pub const capacity = 16;
const spacing: f32 = 0.33;
const hold: f32 = 1.3;
const sink: f32 = 0.8;
const rise: f32 = 0.11;
const step_height: f32 = 0.45;

pub const blow = foes.Blow{ .trigger = 0, .reach = length, .tell = 0, .recover = 0, .lunge = 0, .damage = 120, .crushing = true, .swipe = false, .shove = .{ .force = 4.2 } };
const embers_per_meter: f32 = 12;
// Keeps the widest ring from crowding other effects out of the particle pool.
const most_embers: f32 = 170;
const dust = foe_ai.Dust{ .count = 3, .splash = 0.6, .speed = 0.9, .size = 1.25, .haze = 3 };

fn embersDue(effects: *fx.Effects, meters: f32, heat: f32) usize {
    return @intFromFloat(@min(embers_per_meter * meters, most_embers) * heat * tick + effects.random().float(f32));
}

fn erupt(effects: *fx.Effects, at: V, out: V) void {
    effects.burst(.clod, at, out.scale(0.35), 2, 1.25);
    effects.burst(.ember, at, out.scale(0.25), 1, 1.1);
    effects.cinders(at, out.scale(0.4), 1, 0.7);
}

pub const Ring = struct {
    pub const radii = [_]f32{ 2, 4, 6 };
    pub const delay = 0.34;
    pub const interval = 0.56;
    pub const duration = 1.10;
    pub const segments = 20;
    pub const max_segments = segments * radii.len;
    pub const Pool = std.BoundedArray(Ring, capacity * radii.len);

    center: V,
    index: usize,
    ticks: usize = 0,
    impact: usize,
    seed: u32,
    clear: std.StaticBitSet(max_segments) = .initEmpty(),

    pub fn launch(pool: *Pool, center: V, random: std.Random, area: *arena.Arena) void {
        if (pool.len + radii.len > pool.capacity() or area.wadingAt(center) != null or !area.fitsAt(center, 0.5 * half_width)) return;
        for (0..radii.len) |i| pool.appendAssumeCapacity(.{
            .center = center,
            .index = i,
            .impact = sim.ticksOf(delay + interval * calc.number(i)),
            .seed = random.int(u16),
        });
    }

    pub fn count(r: Ring) usize {
        return segments * (r.index + 1);
    }

    pub fn direction(r: Ring, i: usize) V {
        return calc.heading(std.math.tau * calc.number(i) / calc.number(r.count()), 0);
    }

    pub fn radius(r: Ring, i: usize) f32 {
        return radii[r.index] + 0.22 * (calc.scatter(r.seed + i) - 0.5);
    }

    pub fn point(r: Ring, i: usize, area: *const arena.Arena) V {
        return area.walkingPoint(calc.offsetXZ(r.center, r.direction(i), r.radius(i)));
    }

    pub fn gone(r: Ring) bool {
        return r.ticks >= r.impact + sim.ticksOf(duration);
    }

    pub fn opening(r: Ring) f32 {
        const age = (calc.number(r.ticks) - calc.number(r.impact)) * tick;
        const split = 0.30 * calc.ease(age, -delay, -0.08);
        return (split + 0.70 * calc.ease(age, -0.04, 0.07)) * (1 - calc.ease(age, 0.38, duration));
    }

    fn reaches(r: Ring, at: V, area: *arena.Arena) bool {
        if (!area.clearWalk(r.center, at) or !combat.clearLevelTorso(r.center, at, area)) return false;
        var line = arena.terrain.March.init(.{ r.center.x, r.center.z }, .{ at.x, at.z });
        var last = r.center;
        while (line.next()) |p| {
            const next = area.walkingPoint(.init(p[0], last.y, p[1]));
            if (area.wadingAt(next) != null or @abs(next.y - last.y) > step_height) return false;
            last = next;
        }
        return true;
    }

    pub fn advance(r: *Ring, listener: V, target: ?Target, area: *arena.Arena, effects: *fx.Effects) ?Event {
        r.ticks += 1;
        if (r.ticks == r.impact - sim.ticksOf(delay) + 1) {
            for (0..r.count()) |i| if (r.reaches(r.point(i, area), area)) {
                r.clear.set(i);
            };
        }
        for (0..embersDue(effects, std.math.tau * radii[r.index], r.opening())) |_| {
            const i = effects.random().uintLessThan(usize, r.count());
            if (r.clear.isSet(i)) effects.cinders(r.point(i, area), calc.zero, 1, 0.4);
        }
        if (r.ticks != r.impact) return null;

        var event = Event{};
        var nearest_sq = std.math.inf(f32);
        for (0..r.count()) |i| {
            if (!r.clear.isSet(i)) continue;
            const at = r.point(i, area);
            if (!r.reaches(at, area)) {
                r.clear.unset(i);
                continue;
            }
            if (i % 2 == 0) {
                dust.kick(at, r.direction(i), 1.15, effects, area);
            }
            erupt(effects, at, r.direction(i));
            const distance_sq = calc.distSquaredXZ(at, listener);
            if (distance_sq < nearest_sq) {
                nearest_sq = distance_sq;
                event.tremor = .{ .at = at, .strength = 1.05, .duration = 0.26 };
            }
        }
        for (0..r.count()) |i| {
            const j = (i + 1) % r.count();
            if (!r.clear.isSet(i) or !r.clear.isSet(j)) continue;
            const a = r.point(i, area);
            const b = r.point(j, area);
            @import("game_props.zig").charge(effects, area, a, b, half_width);
            const hero = target orelse continue;
            if (event.hit != null or !hero.vulnerable) continue;
            const nearest = calc.closestPointXZ(a, b, hero.pos, 0, 1);
            if (calc.distXZ(nearest, hero.pos) > half_width + hero.radius or !combat.clearLevelTorso(nearest, hero.pos, area) or !combat.clearTorso(r.center, hero.pos, area)) continue;
            var hit = blow.hit(calc.dirXZ(r.center, hero.pos));
            hit.dealt_by = .bandit_lord;
            event.hit = hit;
        }
        return event;
    }

    pub const Event = struct { hit: ?foe_ai.Hit = null, tremor: ?foe_ai.Tremor = null };
};

pub const Fissure = struct {
    pub const max_points = @as(usize, @intFromFloat(@ceil(length / spacing))) + 2;
    pub const Points = std.BoundedArray(V, max_points);
    pub const Event = struct { from: V, to: V, hit: ?foe_ai.Hit = null, tremor: ?foe_ai.Tremor = null };

    dir: V,
    points: Points = .{},
    front: V,
    reached: f32 = 0,
    halted: ?f32 = null,
    struck: bool = false,
    seed: u32,

    pub fn start(tip: V, dir: V, random: std.Random, area: *const arena.Arena) Fissure {
        const at = area.walkingPoint(tip);
        var crack = Fissure{ .dir = dir, .front = at, .seed = random.int(u16) };
        crack.points.appendAssumeCapacity(at);
        if (@abs(at.y - tip.y) > 2 * step_height or area.wadingAt(at) != null or !area.fitsAt(at, 0.5 * half_width)) crack.halted = hold + sink;
        return crack;
    }

    pub fn gone(c: *const Fissure) bool {
        return (c.halted orelse return false) >= hold + sink;
    }

    pub fn advance(c: *Fissure, target: ?Target, area: *arena.Arena, effects: *fx.Effects) ?Event {
        for (0..embersDue(effects, c.reached, c.open(0))) |_| {
            const i = effects.random().uintLessThan(usize, c.points.len);
            effects.cinders(c.points.constSlice()[i], calc.zero, 1, 0.4);
        }
        if (c.halted) |*age| {
            age.* += tick;
            return null;
        }
        const from = c.front;
        const stride = @min(speed * tick, length - c.reached);
        const ahead = calc.offsetXZ(from, c.dir, stride);
        const to = area.walkingPoint(area.moveWithRadius(from, ahead, 0.5 * half_width));
        const wet = area.wadingAt(to) != null;
        if (wet or calc.distXZ(ahead, to) > 0.1 * stride or @abs(to.y - from.y) > step_height or !combat.clearLevelTorso(from, to, area)) {
            if (wet) dust.kick(to, c.dir.negate(), 1.4, effects, area) else effects.burst(.stone_chip, from, c.dir.negate(), 8, 0.8);
            c.halt();
            return .{ .from = from, .to = from };
        }
        c.front = to;
        const before = c.reached;
        c.reached += stride;
        if (c.reached >= spacing * calc.number(c.points.len)) {
            c.points.append(to) catch {};
            const side = if (c.points.len % 2 == 0) calc.rightXZ(c.dir) else calc.leftXZ(c.dir);
            dust.kick(to, side, 1, effects, area);
            erupt(effects, to, side);
        }
        if (c.reached >= length) c.halt();
        return .{
            .from = from,
            .to = to,
            .hit = c.strike(target, from, to, area),
            .tremor = if (sim.beats(before, c.reached, 2)) .{ .at = to, .strength = 0.85 } else null,
        };
    }

    fn halt(c: *Fissure) void {
        c.halted = 0;
    }

    fn strike(c: *Fissure, target: ?Target, from: V, to: V, area: *arena.Arena) ?foe_ai.Hit {
        const hero = target orelse return null;
        if (c.struck or !hero.vulnerable or !combat.sameLevel(to, hero.pos)) return null;
        const nearest = calc.closestPointXZ(from, to, hero.pos, 0, 1);
        if (calc.distXZ(nearest, hero.pos) > half_width + hero.radius) return null;
        if (!combat.clearTorso(nearest, hero.pos, area)) return null;
        c.struck = true;
        var hit = blow.hit(c.dir);
        hit.dealt_by = .bandit_lord;
        return hit;
    }

    pub fn open(c: *const Fissure, along: f32) f32 {
        const since = (c.reached - along) / speed + (c.halted orelse 0);
        const closing = calc.ease(c.halted orelse 0, hold, hold + sink);
        return calc.ease(since, 0, rise) * (1 - closing);
    }

    pub fn alongAt(i: usize) f32 {
        return spacing * calc.number(i);
    }
};
