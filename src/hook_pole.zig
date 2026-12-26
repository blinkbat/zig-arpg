const std = @import("std");
const V = @import("raylib").Vector3;
const v = V.init;
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const camp = @import("camp.zig");
const gen = @import("generation.zig");
const masonry = @import("masonry.zig");
const paper = @import("paper.zig");
const placement = @import("placement.zig");
const Figure = @import("creature_figure.zig").Figure;

pub const post_half: f32 = 0.14;
const ring_y: f32 = 1.5;
const ring_radius: f32 = 0.27;
const ring_catch: f32 = 0.36;
const landing_gap: f32 = 0.12;
const landing_turns = 12;

pub const Pole = struct {
    foot: V,
    ring: V,
    half: f32,
    catch_radius: f32,

    pub fn of(p: placement.Placement) Pole {
        const foot = v(p.x, masonry.floor_y + p.lift, p.z);
        const upright = v(foot.x, foot.y + ring_y * p.scale, foot.z);
        return .{
            .foot = foot,
            .ring = masonry.tiltPoint(.init(p.x, p.z), foot.y, .degrees(p.lean, p.lean_dir), upright),
            .half = post_half * p.scale,
            .catch_radius = ring_catch * p.scale,
        };
    }

    pub fn contact(pole: *const Pole, from: V, to: V) ?f32 {
        const along = to.subtract(from);
        const out = from.subtract(pole.ring);
        const length = along.dotProduct(along);
        const approach = out.dotProduct(along);
        const outside = out.dotProduct(out) - pole.catch_radius * pole.catch_radius;
        if (outside <= 0) return 0;
        const under_root = approach * approach - length * outside;
        if (approach >= 0 or under_root < 0) return null;
        const t = (-approach - @sqrt(under_root)) / length;
        return if (t <= 1) t else null;
    }

    // Where a caught hook's tip rests, just inside the ring.
    pub fn hold(pole: *const Pole, dir: V) V {
        return pole.ring.subtract(dir.scale(0.8 * pole.catch_radius * ring_radius / ring_catch));
    }

    pub fn landings(pole: *const Pole, from: V) Landings {
        return .{ .pole = pole, .toward = calc.directionOrFacing(from.subtract(pole.foot), v(0, 0, 1)) };
    }
};

// Standing spots around the foot, nearest side first.
pub const Landings = struct {
    pole: *const Pole,
    toward: V,
    turn: usize = 0,

    pub fn next(it: *Landings, area: *const arena.Arena) ?V {
        while (it.turn < landing_turns) {
            const step = calc.number((it.turn + 1) / 2) * std.math.tau / landing_turns;
            const angle = calc.Rotation.of(if (it.turn % 2 == 0) step else -step);
            it.turn += 1;
            const reach = it.pole.half + arena.actor_radius + landing_gap;
            const p = area.walkingPoint(calc.offsetXZ(it.pole.foot, angle.yaw(it.toward), reach));
            if (@abs(p.y - it.pole.foot.y) <= arena.terrain.stride_reach and area.fitsAt(p, arena.actor_radius)) return p;
        }
        return null;
    }
};

pub fn build(p: Figure, r: gen.HookPole) void {
    const wood = camp.ink(p, .hook_pole_wood);
    const iron = camp.ink(p, .hook_pole_iron);
    const wrap = camp.ink(p, .hook_pole_wrap);
    const girth: f32 = switch (r.post) {
        .slim => 0.082,
        .stout => 0.108,
        .tapered => 0.13,
    };
    const crown: f32 = if (r.post == .tapered) 0.62 else 0.86;
    const sway = 0.02 * (p.map.noise(3) - 0.5);
    const post = [_]V{ v(0, -0.03, 0), v(sway, 0.55, -sway), v(-sway, 1.08, sway), v(0, 1.62, 0) };
    for (0..post.len - 1) |i| {
        const low = girth * std.math.lerp(1, crown, calc.number(i) / (post.len - 1));
        const high = girth * std.math.lerp(1, crown, calc.number(i + 1) / (post.len - 1));
        wood.tube(7, post[i], post[i + 1], low, high, p.map.worn(10 + i, 0.24));
    }
    iron.tube(7, v(0, -0.02, 0), v(0, 0.13, 0), girth * 1.28, girth * 1.16, 0.88);
    const cap = post[3];
    iron.rod(7, cap.add(v(0, -0.05, 0)), cap.add(v(0, 0.035, 0)), girth * 1.14, girth * 1.08, 0.96);
    iron.spike(7, cap.add(v(0, 0.035, 0)), cap.add(v(0, 0.17, 0)), girth * 1.02, 1.1);
    switch (r.ring) {
        .hoop => hoop(iron, ring_y, ring_radius, 0.04, 1.12),
        .double => {
            hoop(iron, ring_y + 0.045, ring_radius, 0.03, 1.14);
            hoop(iron, ring_y - 0.085, ring_radius * 0.86, 0.03, 0.96);
        },
        .toothed => {
            hoop(iron, ring_y, ring_radius * 0.9, 0.036, 1.08);
            for (0..8) |i| {
                const angle = std.math.tau * (calc.number(i) + 0.5) / 8;
                const out = v(@cos(angle), 0, @sin(angle));
                const root = v(0, ring_y, 0).add(out.scale(ring_radius));
                iron.spike(4, root, root.add(out.scale(0.1)).add(v(0, 0.045, 0)), 0.02, 1.02);
            }
        },
    }
    for (0..3) |i| {
        const angle = std.math.tau * calc.number(i) / 3 + 0.4;
        const out = v(@cos(angle), 0, @sin(angle));
        iron.tube(4, v(0, ring_y - 0.05, 0).add(out.scale(girth * 0.6)), v(0, ring_y, 0).add(out.scale(ring_radius)), 0.024, 0.02, 0.9);
    }
    switch (r.wrap) {
        .bare => {},
        .cord => for (0..3) |i| {
            const y = 0.95 + 0.062 * calc.number(i);
            wrap.tube(7, v(0, y, 0), v(0, y + 0.05, 0), girth * 1.17, girth * 1.14, p.map.worn(30 + i, 0.2));
        },
        .cloth => {
            wrap.tube(7, v(0, 1.0, 0), v(0, 1.22, 0), girth * 1.2, girth * 1.13, 1);
            const knot = v(0, 1.12, girth * 1.12);
            for ([_]f32{ -1, 1 }, 0..) |side, i| {
                const tail = knot.add(v(0.075 * side, -0.27 - 0.05 * p.map.noise(35 + i), 0.05));
                const edge = v(0.03, 0.008, 0);
                wrap.quad(knot.subtract(edge), knot.add(edge), tail.add(edge), tail.subtract(edge), 0.92);
                wrap.quad(knot.add(edge), knot.subtract(edge), tail.subtract(edge), tail.add(edge), 0.8);
            }
        },
    }
    if (r.footing == .stones) camp.footingStones(p, .hook_pole_stone, .{ .count = 5, .out = 0.2, .size = 0.085, .vary = 0.035, .rise = 0.85, .crown = 0.62, .seed = 40 });
}

fn hoop(iron: camp.Ink(Figure), y: f32, radius: f32, thick: f32, shade: f32) void {
    const count = 8;
    const outer = paper.ring(count, v(0, y - 0.6 * thick, 0), radius + thick, radius + thick);
    const inner = paper.ring(count, v(0, y - 0.6 * thick, 0), radius - thick, radius - thick);
    const top = paper.ring(count, v(0, y + thick, 0), radius, radius);
    iron.join(&outer, &top, shade);
    iron.join(&top, &inner, shade * 0.92);
    iron.join(&inner, &outer, shade * 0.76);
}

test "a leaning pole carries its ring and catches a hook only at the ring" {
    const upright = Pole.of(.{ .kind = .hook_pole, .x = 2, .z = -3, .scale = 1.2, .lift = 1.5 });
    try std.testing.expectApproxEqAbs(1.5 + masonry.floor_y + ring_y * 1.2, upright.ring.y, 0.001);
    const from = upright.ring.add(v(0, 0, 5));
    const at = upright.contact(from, upright.ring.subtract(v(0, 0, 5))).?;
    try std.testing.expectApproxEqAbs(upright.catch_radius, from.lerp(upright.ring.subtract(v(0, 0, 5)), at).distance(upright.ring), 0.001);
    try std.testing.expect(upright.contact(from, from.add(v(0, 0, 1))) == null);
    const low = v(0, -1, 0);
    try std.testing.expect(upright.contact(from.add(low), upright.ring.add(low)) == null);
    const leaning = Pole.of(.{ .kind = .hook_pole, .x = 2, .z = -3, .scale = 1.2, .lift = 1.5, .lean = 20 });
    try std.testing.expect(calc.distXZ(leaning.ring, leaning.foot) > 0.3);
    try std.testing.expectApproxEqAbs(ring_y * 1.2, leaning.ring.distance(leaning.foot), 0.001);
}
