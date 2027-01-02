const std = @import("std");
const rl = @import("raylib");
const arena_motion = @import("arena_motion.zig");
const arena_props = @import("arena_props.zig");
const calc = @import("calc.zig");
const masonry = @import("masonry.zig");
const placement = @import("placement.zig");
const scenery = @import("scenery.zig");
const terrain = @import("terrain.zig");

const V = rl.Vector3;
const v = V.init;
const Block = masonry.Block;

pub const Keg = struct {
    id: u32,
    box: Block,
    solid: bool,
    seed: u64,
    state: State = .standing,

    pub const State = union(enum) { standing, lit: f32, blown: f32 };

    pub const brush: f32 = 0.15;
    pub const flare_time: f32 = 0.55;
    const burst_time: f32 = 0.10;
    const swell: f32 = 0.3;

    pub fn of(seated: placement.Placement, ground: *const terrain.Ground) Keg {
        const box = scenery.block(seated).?;
        return .{ .id = seated.id, .box = box, .solid = !arena_props.belowGround(box, ground), .seed = seated.seed };
    }

    pub fn stands(k: *const Keg) bool {
        return k.state != .blown;
    }

    pub fn foot(k: *const Keg) V {
        return v(k.box.x, k.box.bottom - masonry.floor_y, k.box.z);
    }

    pub fn heart(k: *const Keg) V {
        return v(k.box.x, (k.box.bottom + k.box.top) / 2, k.box.z);
    }

    pub fn mark(k: *const Keg) f32 {
        return std.math.lerp(k.box.bottom, k.box.top, 0.75);
    }

    pub fn contact(k: *const Keg, from: V, to: V, reach: f32) ?arena_motion.Interval {
        return arena_motion.boxContact(from, to, k.box, reach, k.box.bottom - reach, k.box.top + reach);
    }

    pub fn light(k: *Keg, delay: f32) void {
        switch (k.state) {
            .standing => k.state = .{ .lit = delay },
            .lit => |left| k.state = .{ .lit = @min(left, delay) },
            .blown => {},
        }
    }

    pub fn advance(k: *Keg, dt: f32) bool {
        switch (k.state) {
            .standing => return false,
            .lit => |left| {
                k.state = if (left > dt) .{ .lit = left - dt } else .{ .blown = 0 };
                return k.state == .blown;
            },
            .blown => |age| {
                k.state = .{ .blown = @min(age + dt, flare_time) };
                return false;
            },
        }
    }

    pub fn blow(k: *Keg) void {
        k.state = .{ .blown = flare_time };
    }

    pub fn presence(k: *const Keg) f32 {
        return switch (k.state) {
            .standing, .lit => 1,
            .blown => |age| 1 - calc.ramp(age, 0, burst_time),
        };
    }

    pub fn flare(k: *const Keg) ?f32 {
        return switch (k.state) {
            .standing, .lit => null,
            .blown => |age| if (age < flare_time) age / flare_time else null,
        };
    }

    pub fn stretch(k: *const Keg) f32 {
        return 1 + swell * (1 - k.presence());
    }

    pub fn transform(k: *const Keg) rl.Matrix {
        const at = k.foot();
        const size = k.stretch();
        const about = rl.math.matrixTranslate(-at.x, -at.y, -at.z);
        const back = rl.math.matrixTranslate(at.x, at.y, at.z);
        return rl.math.matrixMultiply(rl.math.matrixMultiply(about, rl.math.matrixScale(size, size, size)), back);
    }
};

pub const Blast = struct {
    at: V,
    yield: Yield = powder,

    pub const Yield = struct {
        thrown_by_hero: bool = false,
        reach: f32,
        hero_damage: u16,
        chaos_percent: u8 = 0,
        foe_damage: u16,
        foe_element: ?arena_props.Element = null,
        chain_reach: f32 = Blast.chain_reach,
        shove: f32,
        burning: bool,

        pub fn share(y: Yield, distance: f32) f32 {
            return std.math.lerp(1, edge_share, calc.ramp(distance, core, y.reach));
        }

        pub fn dealt(y: Yield, damage: u16, distance: f32) u16 {
            return @intFromFloat(@round(@as(f32, @floatFromInt(damage)) * y.share(distance)));
        }
    };

    pub const powder = Yield{ .reach = 2.8, .hero_damage = 240, .foe_damage = 120, .shove = 9.5, .burning = true };
    pub const spores = Yield{ .reach = 3.1, .hero_damage = 220, .chaos_percent = 60, .foe_damage = 110, .shove = 9, .burning = false };
    pub const chain_reach: f32 = 2.2;
    const core: f32 = 1.0;
    const edge_share: f32 = 0.25;
    const fuse: f32 = 0.07;
    const wave_speed: f32 = 20;

    pub fn chainDelay(distance: f32) f32 {
        return fuse + distance / wave_speed;
    }
};
