const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const hero_action = @import("hero_action.zig");

const V = rl.Vector3;
const facingOf = arena.facingOf;

pub const sit_time: f32 = 0.9;
pub const rise_time: f32 = 0.7;
pub const curtain_down: f32 = 0.75;
const curtain_up: f32 = 1.1;
pub const kindle_time: f32 = 1.6;
pub const dim_time: f32 = 2.4;
pub const settle_share: f32 = 0.45;

pub const Crystal = struct {
    at: arena.Crystal,
    glow: f32 = 0,
};

pub const Rest = struct {
    crystal: usize,
    age: f32 = 0,
    from: V,
    seat: V,
    face_from: V,
    face_to: V,
    rising: ?f32 = null,
    renewed: bool = false,

    pub fn seated(r: Rest) f32 {
        if (r.rising) |began| return 1 - calc.ease(r.age - began, 0, rise_time);
        return calc.ease(r.age, 0, sit_time);
    }

    pub fn curtain(r: Rest) f32 {
        if (r.rising != null) return 0;
        const t = r.age - sit_time;
        if (t < curtain_down) return calc.ramp(t, 0, curtain_down);
        return 1 - calc.ease(t, curtain_down, curtain_down + curtain_up);
    }

    pub fn listening(r: Rest) bool {
        return r.rising == null and r.age >= sit_time + curtain_down + curtain_up;
    }
};

pub const Respawn = struct {
    pos: V,
    face: V,

    pub fn start(area: *arena.Arena) Respawn {
        return .{ .pos = area.heroStart(), .face = facingOf(area.heroStartYaw()) };
    }

    pub fn clear(spot: Respawn, area: *const arena.Arena) ?Respawn {
        if (area.fitsAt(spot.pos, arena.actor_radius) or area.fitsAt(spot.pos, hero_action.roll_radius)) return spot;
        var pos = area.move(spot.pos, spot.pos);
        pos.y = area.walkingHeight(pos);
        return if (area.fitsAt(pos, arena.actor_radius)) .{ .pos = pos, .face = spot.face } else null;
    }
};
