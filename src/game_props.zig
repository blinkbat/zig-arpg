const std = @import("std");
const arena = @import("arena.zig");
const motion = @import("arena_motion.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const fx = @import("fx.zig");
const breakables = @import("breakables.zig");
const Target = breakables.Target;
const V = @import("raylib").Vector3;

const Impact = union(enum) {
    arc: struct { origin: V, face: V, reach: f32, cosine: f32 },
    path: struct { from: V, to: V, radius: f32, body: bool = false, source: ?V = null },

    fn candidates(hit: Impact, cells: anytype, count: usize) @import("arena_buckets.zig").Near {
        const Layout = @import("arena_layout.zig").Layout;
        return switch (hit) {
            .arc => |a| Layout.nearIn(cells, count, a.origin, a.origin, a.reach),
            .path => |s| Layout.nearIn(cells, count, s.from, s.to, s.radius * std.math.sqrt2),
        };
    }

    fn open(origin: V, edge: V, area: *arena.Arena) bool {
        if (calc.distXZ(origin, edge) <= 0.01) return true;
        return combat.clearTorso(origin, edge.add(calc.dirXZ(edge, origin).scale(0.01)), area);
    }

    fn contact(hit: Impact, prop: *const Target, area: *arena.Arena) ?V {
        const box = prop.box;
        switch (hit) {
            .arc => |a| {
                if (!box.near(a.origin.x, a.origin.z, a.reach)) return null;
                const near = prop.closestFoot(a.origin);
                if (!combat.sameLevel(a.origin, near) or calc.distXZ(a.origin, near) > a.reach) return null;
                const out = calc.faceToward(a.origin, near, calc.faceToward(a.origin, prop.center(), a.face));
                if (calc.dotXZ(a.face, out) < a.cosine or !open(a.origin, near, area)) return null;
                return out;
            },
            .path => |s| {
                const low = if (s.body) box.bottom - combat.level_reach else box.bottom - s.radius;
                const high = if (s.body) box.top - arena.floor_y else box.top + s.radius;
                const t = motion.boxContact(s.from, s.to, box, s.radius, low, high) orelse return null;
                if (s.source) |source| {
                    if (!open(source, prop.closestFoot(source), area)) return null;
                } else {
                    const near = calc.closestPointXZ(s.from, s.to, prop.center(), t.low, t.high);
                    if (!area.clearToBox(near, prop.center(), box)) return null;
                }
                return calc.dirXZ(s.from, s.to);
            },
        }
    }

    fn breakChains(hit: Impact, effects: *fx.Effects, area: *arena.Arena) void {
        var spans = hit.candidates(&area.loaded_layout.bridge_cells, area.bridges().len);
        while (spans.next()) |i| for (0..arena.bridge.Hoist.sides.len) |side| {
            const span = area.bridges()[i];
            if (!span.chained(side)) continue;
            const caught = Target{ .id = span.id, .kind = .drawbridge, .box = span.ringBox(side), .solid = false };
            const direction = hit.contact(&caught, area) orelse continue;
            if (!area.breakChain(i, side)) continue;
            @import("sound_bank.zig").emitAt(.break_chain, span.ring(side));
            effects.burstAt(.spark, span.ring(side), direction.scale(0.4), 16, 1.4);
            effects.burstAt(.hoop, span.ring(side), direction.scale(0.5), 2, 0.8);
        };
    }

    fn apply(hit: Impact, effects: *fx.Effects, area: *arena.Arena) void {
        var changed = false;
        const layout = area.loaded_layout;
        var solids = hit.candidates(&layout.fragile_cells, layout.fragile.len);
        while (solids.next()) |i| {
            const prop = &layout.fragile.slice()[i];
            if (prop.broken) continue;
            const direction = hit.contact(prop, area) orelse continue;
            prop.broken = true;
            changed = changed or prop.solid;
            scatter(effects, prop, direction);
        }
        var plants = hit.candidates(&layout.plant_cells, layout.plants.items.len);
        while (plants.next()) |i| {
            const plant = &layout.plants.items[i];
            if (plant.ready_at > layout.plant_time) continue;
            const direction = hit.contact(plant, area) orelse continue;
            plant.ready_at = layout.plant_time + 0.45;
            if (plant.kind == .bush) {
                effects.burstAt(.leaf, plant.center(), direction, 7, 0.7);
            } else {
                effects.burstAt(.spore, plant.center(), direction, 5, 0.38);
            }
        }
        if (hit != .path or !hit.path.body) hit.breakChains(effects, area);
        if (changed) area.updateBreakableCollision();
    }
};

pub fn swing(effects: *fx.Effects, area: *arena.Arena, origin: V, face: V, reach: f32, cosine: f32) void {
    const hit = Impact{ .arc = .{ .origin = origin, .face = face, .reach = reach, .cosine = cosine } };
    hit.apply(effects, area);
}

pub fn blast(effects: *fx.Effects, area: *arena.Arena, origin: V, reach: f32) void {
    swing(effects, area, origin, calc.zero, reach, -1);
}

pub fn blockedSlam(effects: *fx.Effects, area: *arena.Arena, origin: V, at: V) bool {
    if (combat.clearTorso(origin, at, area)) return false;
    charge(effects, area, origin, at, 0);
    return true;
}

pub fn charge(effects: *fx.Effects, area: *arena.Arena, from: V, to: V, radius: f32) void {
    const hit = Impact{ .path = .{ .from = from, .to = to, .radius = radius, .body = true, .source = from } };
    hit.apply(effects, area);
}

pub fn shot(effects: *fx.Effects, area: *arena.Arena, from: V, to: V, radius: f32) void {
    const hit = Impact{ .path = .{ .from = from, .to = to, .radius = radius } };
    hit.apply(effects, area);
}

pub fn sweep(effects: *fx.Effects, area: *arena.Arena, source: V, from: V, to: V, radius: f32) void {
    const hit = Impact{ .path = .{ .from = from, .to = to, .radius = radius, .source = source } };
    hit.apply(effects, area);
}

fn scatter(effects: *fx.Effects, prop: *const Target, direction: V) void {
    const at = prop.center();
    const out = direction.scale(0.6);
    const debris = breakables.Breakage.of(prop.kind).?;
    @import("sound_bank.zig").emitAt(switch (debris) {
        .bones => .break_bones,
        .goods_table, .sack => .break_goods,
        .crate, .plank, .barrel, .weapon_rack => .break_wood,
    }, at);
    switch (debris) {
        .bones => {
            effects.burstAt(.bone, at, out, 10, 0.94);
            effects.burstAt(.skull, at, out, 1, 1.12);
            return;
        },
        .sack => {
            effects.burstAt(.cloth, at, out, 5, 0.85);
            effects.burstAt(.ware, at, out, 9, 0.6);
            return;
        },
        .barrel => effects.burstAt(.hoop, at, out, 2, 0.72),
        .weapon_rack => effects.burstAt(.blade, at, out, 3, 0.84),
        .goods_table => {
            effects.burstAt(.ware, at, out, 6, 0.85);
            effects.burstAt(.cloth, at, out, 2, 0.9);
        },
        .crate, .plank => {},
    }
    effects.burstAt(.board, at, out, if (debris == .plank) 2 else 6, 0.86);
    effects.burstAt(.splinter, at, out, 8, 1.12);
}
