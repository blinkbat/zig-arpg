const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const foes = @import("foe.zig");
const foe_ai = @import("foe_ai.zig");
const fx = @import("fx.zig");
const Target = @import("lantern_hazards.zig").Target;
const tick = @import("sim_time.zig").tick;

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
const dust = foe_ai.Dust{ .count = 3, .splash = 0.6, .speed = 0.7, .size = 0.9, .haze = 1 };

pub const Fissure = struct {
    pub const Points = std.BoundedArray(V, @as(usize, @intFromFloat(@ceil(length / spacing))) + 2);
    pub const Event = struct { from: V, to: V, hit: ?foe_ai.Hit = null };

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
        c.reached += stride;
        if (c.reached >= spacing * calc.number(c.points.len)) {
            c.points.append(to) catch {};
            const side = if (c.points.len % 2 == 0) calc.rightXZ(c.dir) else calc.leftXZ(c.dir);
            dust.kick(to, side, 1, effects, area);
            if (c.points.len % 3 == 0) effects.burst(.stone_chip, to, side, 2, 0.6);
        }
        if (c.reached >= length) c.halt();
        return .{ .from = from, .to = to, .hit = c.strike(target, from, to, area) };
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

    // How far the ground stands open at a distance along the crack.
    pub fn open(c: *const Fissure, along: f32) f32 {
        const since = (c.reached - along) / speed + (c.halted orelse 0);
        const closing = calc.ease(c.halted orelse 0, hold, hold + sink);
        return calc.ease(since, 0, rise) * (1 - closing);
    }

    pub fn alongAt(i: usize) f32 {
        return spacing * calc.number(i);
    }
};
