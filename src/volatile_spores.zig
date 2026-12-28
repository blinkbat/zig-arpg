const std = @import("std");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const Foe = @import("foe.zig").Foe;
const foe_ai = @import("foe_ai.zig");
const fungal = @import("fungal_hazards.zig");
const fx = @import("fx.zig");
const hazards = @import("lantern_hazards.zig");

const V = @import("raylib").Vector3;
const v = V.init;

pub const Pod = hazards.Gob;
pub const Flare = fungal.Flare;

pub const Pods = struct {
    pub const pod_capacity = 24;
    pub const flare_capacity = 24;
    pub const reach: f32 = 1.15;
    pub const flash_size: f32 = 0.62;

    pods: std.BoundedArray(Pod, pod_capacity) = .{},
    flares: std.BoundedArray(Flare, flare_capacity) = .{},

    pub const Outcome = struct {
        struck: ?V = null,
        tremor: ?foe_ai.Tremor = null,
        splashes: std.BoundedArray(hazards.Splash, pod_capacity) = .{},
    };

    pub fn lob(h: *Pods, from: V, to: V, seed: f32, source: hazards.Source) void {
        hazards.pushEvicting(&h.pods, .{ .from = from, .to = to, .seed = seed, .source = source });
    }

    pub fn flash(h: *Pods, at: V, size: f32, source: hazards.Source, area: *const arena.Arena) void {
        hazards.pushEvicting(&h.flares, .{ .pos = at, .floor = area.floorBelow(at), .size = size, .source = source });
    }

    pub fn step(h: *Pods, hero: ?hazards.Target, foes: []const Foe, area: *arena.Arena, effects: *fx.Effects) Outcome {
        var out = Outcome{};
        fungal.ageFlares(&h.flares);
        var i = h.pods.len;
        while (i > 0) {
            i -= 1;
            const pod = &h.pods.slice()[i];
            const landing = switch (pod.advance(hero, foes, area)) {
                .flying => continue,
                .gone => {
                    _ = h.pods.orderedRemove(i);
                    continue;
                },
                .landed => |landing| landing,
            };
            const spent = h.pods.orderedRemove(i);
            h.flash(landing.foot.add(v(0, 0.3, 0)), flash_size, spent.source, area);
            effects.burstScaled(.volatile_smoke, landing.foot, calc.zero, 6, 1.5, 0.8);
            effects.burstScaled(.volatile_spore, landing.foot, calc.zero, 12, 2, 1.1);
            effects.burstScaled(.landing_dust, landing.foot, calc.zero, 5, 1.1, 0.9);
            out.splashes.appendAssumeCapacity(.{ .foot = landing.foot, .source = spent.source, .direct = if (landing.splash) |splash| splash.direct else null, .reach = reach });
            out.tremor = .{ .at = landing.foot, .strength = 0.35 };
            const target = hero orelse continue;
            if (out.struck != null or !target.vulnerable) continue;
            if (landing.struck == null and !combat.radialReach(landing.foot, target.pos, reach + target.radius, area)) continue;
            out.struck = calc.faceToward(landing.foot, target.pos, calc.dirXZ(spent.from, target.pos));
        }
        return out;
    }
};
