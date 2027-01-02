const std = @import("std");
const V = @import("raylib").Vector3;
const v = V.init;
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const melee = @import("melee.zig");
const paper = @import("paper.zig");
const tick = @import("sim_time.zig").tick;
const Flight = @import("projectile.zig").Flight;
const Pole = @import("hook_pole.zig").Pole;

pub const hand = v(0.27, 1.1, 0.43);
const barrel_end: f32 = 0.37;
pub const head_length: f32 = 0.27;
pub const loaded_length = barrel_end + head_length;
pub const reach: f32 = 12;
pub const speed: f32 = 27;
const recall_speed: f32 = 38;

pub fn grip(pos: V, face: V, left: bool) V {
    return melee.bodyFrame(pos, face, 0, 0).point(melee.inHand(hand, left));
}

pub fn muzzle(held: V, dir: V) V {
    return held.add(dir.scale(barrel_end));
}

pub fn loadedTip(held: V, dir: V) V {
    return held.add(dir.scale(loaded_length));
}

pub fn directionTo(held: V, at: V) V {
    return at.subtract(held).normalize();
}

pub const Reel = struct {
    index: usize,
    kind: @import("foe_kind.zig").Kind,
    tip: V,
    center: V,
    radius: f32,
    remaining: f32 = reach,
};

pub const Hook = struct {
    flight: Flight,
    left: bool,
    phase: union(enum) { out, snagged: usize, reeling: Reel, back, pulling: Pull } = .out,

    pub fn recall(hook: *Hook, held: V) bool {
        const away = hook.flight.tip.subtract(held);
        const distance = away.length() - loaded_length;
        const stride = recall_speed * tick;
        if (distance <= stride) return false;
        hook.flight.dir = away.normalize();
        hook.flight.tip = hook.flight.tip.subtract(hook.flight.dir.scale(stride));
        return true;
    }
};

pub const Pull = struct {
    from: V,
    to: V,
    rise: f32,
    age: f32 = 0,

    const pull_speed: f32 = 13;
    const least_rise: f32 = 0.3;
    const most_rise: f32 = 2.6;
    const clearance: f32 = 0.18;
    const least_distance: f32 = 1.2;
    const samples = 24;

    pub fn plan(from: V, to: V, area: *arena.Arena) ?Pull {
        if (calc.distXZ(from, to) < least_distance) return null;
        var pull = Pull{ .from = from, .to = to, .rise = least_rise };
        const ground = area.groundMap();
        const lead = calc.dirXZ(from, to).scale(arena.actor_radius);
        for (1..samples) |i| {
            const t = calc.number(i) / samples;
            const p = from.lerp(to, t);
            for ([_]V{ p.subtract(lead), p.add(lead) }) |edge| {
                pull.rise = @max(pull.rise, (ground.rise(edge.x, edge.z) + clearance - p.y) / lift(t));
            }
        }
        if (pull.rise > most_rise) return null;
        var last = combat.torso(from);
        for (1..samples + 1) |i| {
            const next = combat.torso(pull.at(calc.number(i) / samples));
            if (!area.clearStrike(last, next)) return null;
            last = next;
        }
        return pull;
    }

    fn lift(t: f32) f32 {
        const from_middle = 2 * t - 1;
        return 1 - from_middle * from_middle * from_middle * from_middle;
    }

    pub fn at(pull: *const Pull, t: f32) V {
        return pull.from.lerp(pull.to, t).add(v(0, pull.rise * lift(t), 0));
    }

    pub fn duration(pull: *const Pull) f32 {
        return pull.from.distance(pull.to) / pull_speed;
    }

    pub fn progress(pull: *const Pull) f32 {
        return calc.ramp(pull.age, 0, pull.duration());
    }

    pub fn pos(pull: *const Pull) V {
        const t = pull.progress();
        return pull.at(std.math.lerp(t * t, calc.ease(t, 0, 1), 0.5));
    }

    pub fn weight(pull: *const Pull) f32 {
        return calc.window(pull.progress(), 0, 0.18, 0.84, 1);
    }
};

pub fn landing(pole: *const Pole, from: V, area: *arena.Arena, context: anytype, comptime open: fn (@TypeOf(context), V) bool) ?Pull {
    var spots = pole.landings(from);
    while (spots.next(area)) |to| {
        if (!open(context, to)) continue;
        if (Pull.plan(from, to, area)) |pull| return pull;
    }
    return null;
}

const wood = 0x8f603b;
const brass = 0xcd9254;
const iron = 0x7b8c90;
const bright = 0xb1beb6;

pub fn launcher(stock: anytype, steel: anytype, held: V, axis: V) void {
    const side = paper.basis(axis, v(0, 1, 0), 0.95);
    const at = paper.along;
    stock.rod(at(held, axis, -0.15), at(held, axis, -0.06), 0.062, 0.043, wood);
    stock.rod(at(held, axis, -0.06), at(held, axis, 0.13), 0.043, 0.056, wood);
    steel.rod(at(held, axis, 0.11), at(held, axis, 0.33), 0.062, 0.05, iron);
    stock.rod(at(held, axis, 0.31), at(held, axis, barrel_end), 0.066, 0.072, brass);
    const reel = at(held, axis, 0.15).add(side.y.scale(0.085));
    steel.rod(at(reel, side.x, -0.052), at(reel, side.x, 0.052), 0.074, 0.074, iron);
    stock.rod(at(reel, side.x, 0.052), at(reel, side.x, 0.07), 0.05, 0.036, brass);
    stock.rod(at(reel, side.x, -0.07), at(reel, side.x, -0.052), 0.036, 0.05, brass);
}

pub fn head(p: anytype, tip: V, dir: V) void {
    const frame = paper.basis(dir, v(0, 1, 0), 0.9);
    const tail = tip.subtract(dir.scale(head_length));
    const neck = tip.subtract(dir.scale(0.13));
    paper.rod(p, 5, tail, neck, 0.03, 0.036, iron);
    const collar = paper.section(5, neck, frame.x, frame.y, 0.052, 0.052);
    paper.fan(p, tip, &collar, bright);
    paper.fan(p, neck.subtract(dir.scale(0.02)), &collar, iron);
    for (0..3) |i| {
        const angle = std.math.tau * calc.number(i) / 3 + 0.5;
        const out = frame.x.scale(@cos(angle)).add(frame.y.scale(@sin(angle)));
        const across = dir.crossProduct(out).scale(0.019);
        const root = neck.add(dir.scale(0.035)).add(out.scale(0.03));
        const barb = neck.subtract(dir.scale(0.1)).add(out.scale(0.135));
        const inner = neck.subtract(dir.scale(0.035)).add(out.scale(0.035));
        p.tri(root.subtract(across), root.add(across), barb, bright);
        p.tri(root.add(across), inner, barb, iron);
        p.tri(inner, root.subtract(across), barb, iron);
    }
}

pub const Chain = struct {
    from: V,
    to: V,
    slack: f32,
    gauge: f32 = 1,

    const pitch: f32 = 0.155;
    const sag: f32 = 0.022;

    pub fn between(held: V, axis: V, hook: *const Hook) Chain {
        const from = muzzle(held, axis);
        const to = hook.flight.tip.subtract(hook.flight.dir.scale(head_length));
        const distance = from.distance(to);
        return .{ .from = from, .to = to, .slack = switch (hook.phase) {
            .out => sag * distance,
            .snagged, .reeling => 0,
            .back => sag * hook.flight.distance,
            .pulling => |*pull| sag * distance * (1 - pull.weight()),
        } };
    }

    pub fn links(chain: Chain) usize {
        return @intFromFloat(@ceil(chain.from.distance(chain.to) / (pitch * chain.gauge)));
    }

    pub fn point(chain: Chain, t: f32) V {
        return chain.from.lerp(chain.to, t).subtract(v(0, chain.slack * calc.parabola(t), 0));
    }

    pub fn link(chain: Chain, p: anytype, i: usize) void {
        const count = calc.number(chain.links());
        const a = chain.point(calc.number(i) / count);
        const b = chain.point(calc.number(i + 1) / count);
        const along = b.subtract(a);
        const frame = paper.basis(along.normalize(), v(0, 1, 0), 0.9);
        const flat = i % 2 == 0;
        const wide = chain.gauge * @as(f32, if (flat) 0.042 else 0.018);
        const tall = chain.gauge * @as(f32, if (flat) 0.018 else 0.042);
        const middle = paper.section(4, a.add(along.scale(0.5)), frame.x, frame.y, wide, tall);
        const color: u24 = if (flat) bright else iron;
        paper.fanReversed(p, a.subtract(along.scale(0.12)), &middle, color);
        paper.fan(p, b.add(along.scale(0.12)), &middle, color);
    }
};
