const std = @import("std");
const map_names = @import("map_names.zig");
const rl = @import("raylib");
const world = @import("world.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const hero_action = @import("hero_action.zig");
const play_camera = @import("play_camera.zig");

const V = rl.Vector3;
const facingOf = arena.facingOf;

pub const sit_time: f32 = 0.9;
pub const rise_time: f32 = 0.7;
pub const curtain_down: f32 = 1.3;
pub const curtain_up: f32 = 1.4;
pub const renew_time = sit_time + curtain_down;
pub const rise_delay: f32 = 0.45;
pub const leave_time = curtain_down + @max(curtain_up, rise_delay + rise_time);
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
    portrait: ?play_camera.Portrait = null,

    pub fn seated(r: Rest) f32 {
        if (r.rising) |began| return 1 - calc.ease(r.age - began, curtain_down + rise_delay, curtain_down + rise_delay + rise_time);
        return calc.ease(r.age, 0, sit_time);
    }

    pub fn curtain(r: Rest) f32 {
        const arriving = drape(r.age - sit_time);
        return if (r.rising) |began| @max(arriving, drape(r.age - began)) else arriving;
    }

    fn drape(t: f32) f32 {
        return calc.window(t, 0, curtain_down, curtain_down, curtain_down + curtain_up);
    }

    pub fn listening(r: Rest) bool {
        return r.rising == null and r.age >= renew_time;
    }

    pub fn closeUp(r: Rest) bool {
        return if (r.rising) |began| r.age - began < curtain_down else r.listening();
    }

    pub fn view(r: Rest) ?play_camera.Portrait {
        const portrait = r.portrait orelse return null;
        const elapsed = @max(0, r.age - renew_time);
        return portrait.orbit(elapsed);
    }
};

pub fn portraitOf(seat: V, foot: V, area: *arena.Arena) play_camera.Portrait {
    const distance = 11;
    const nearest = 2.6;
    const stride = 0.2;
    const target_height = 1.45;
    const eye_height = target_height + 0.08 * distance;
    const ground_clearance = 0.3;
    const center = rl.math.vector3Lerp(seat, foot, 0.5);
    const ahead = calc.dirXZ(seat, foot);
    const side = calc.leftXZ(ahead);
    const leans = [_]f32{ 0.24, 0, -0.24, 0.44, -0.44, 0.7, -0.7, 1, -1 };
    const ceiling = center.y + eye_height - ground_clearance;
    var best: f32 = 0;
    var eye = calc.offsetXZ(center, side, nearest);
    const check_ground = area.bridges().len != 0 or area.groundMap().occludableEye(ceiling) != null;
    const sight = area.sight();
    directions: for (leans) |lean| for ([_]f32{ -1, 1 }) |flip| {
        const dir = side.scale(flip * @cos(lean)).add(ahead.scale(@sin(lean)));
        // Hills limit camera distance because only scenery fades.
        var room: f32 = distance;
        if (check_ground) {
            if (!groundBelow(center, dir, nearest, eye_height - target_height, ceiling, area)) continue;
            room = nearest;
            while (room < distance and groundBelow(center, dir, @min(distance, room + stride), eye_height - target_height, ceiling, area)) room = @min(distance, room + stride);
        }
        var clear: f32 = nearest;
        while (clear < room and sight.sightCoverage(center, calc.offsetXZ(center, dir, clear + stride)) == 1) clear += stride;
        if (room + clear <= best) continue;
        best = room + clear;
        eye = calc.offsetXZ(center, dir, room);
        if (room == distance and clear >= distance) break :directions;
    };
    eye.y += eye_height;
    if (best == 0) eye.y = @max(eye.y, area.groundMap().highest + ground_clearance);
    return .{ .eye = eye, .target = center.add(V.init(0, target_height, 0)) };
}

fn groundBelow(center: V, dir: V, distance: f32, rise: f32, ceiling: f32, area: *arena.Arena) bool {
    const samples = 36;
    const portrait = play_camera.Portrait{ .eye = V.init(dir.x * distance, rise, dir.z * distance), .target = .zero() };
    const shift = portrait.camera(1).position.subtract(portrait.eye);
    for (0..samples + 1) |i| {
        const angle = play_camera.Portrait.swing * (2 * @as(f32, @floatFromInt(i)) / samples - 1);
        const eye = center.add(play_camera.Portrait.swung(portrait.eye, angle));
        const lateral = play_camera.Portrait.swung(shift, angle);
        for ([_]f32{0} ++ play_camera.screen_aspects) |aspect| {
            if (area.walkingHeight(calc.offsetXZ(eye, lateral, aspect)) > ceiling) return false;
        }
    }
    return true;
}

test "the crystal close-up comes in closer rather than drift into the hills around it" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = world.World{};
    defer map.deinit();
    const rim = 8;
    arena.terrain.paint(&map, -20, 20, -20, 20, 3);
    arena.terrain.paint(&map, -rim, rim, -rim, rim, 0);
    try area.load(&map);
    const view = portraitOf(V.init(1.75, 0, 0), .zero(), area);
    try std.testing.expect(calc.distXZ(view.eye, view.target) > rim / 2);
    var seconds: f32 = 0;
    while (seconds < play_camera.Portrait.orbit_period) : (seconds += 1) {
        const eye = view.orbit(seconds).eye;
        try std.testing.expect(eye.y > area.walkingHeight(eye));
    }
}

test "the crystal close-up checks the shifted camera through the whole orbit" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var map = world.World{};
    defer map.deinit();
    arena.terrain.paint(&map, -15, -5.5, 5, 15, 3);
    try area.load(&map);
    try checkOrbit(portraitOf(V.init(1.75, 0, 0), .zero(), area), area);
    arena.terrain.paint(&map, -15, -5.5, 5, 15, 0);
    arena.terrain.paint(&map, -11, -10.5, 3.5, 4, 3);
    try area.load(&map);
    try checkOrbit(portraitOf(V.init(0.3725, 0, 0.674), V.init(-0.5025, 0, -0.842), area), area);
    arena.terrain.paint(&map, -12, 12, -12, 12, 3);
    arena.terrain.paint(&map, -1, 3, -1.5, 1.5, 0);
    try area.load(&map);
    try checkOrbit(portraitOf(V.init(1.75, 0, 0), .zero(), area), area);
}

fn checkOrbit(view: play_camera.Portrait, area: *arena.Arena) !void {
    for (0..@as(usize, @intFromFloat(play_camera.Portrait.orbit_period))) |second| {
        const portrait = view.orbit(@floatFromInt(second));
        for (play_camera.screen_aspects) |aspect| {
            const eye = portrait.camera(aspect).position;
            try std.testing.expect(eye.y > area.walkingHeight(eye));
        }
    }
}

test "the crystal close-up stays above the ground and clear of a cliff beside the seat" {
    const area = try arena.Arena.create();
    defer area.destroy();
    const seat = V.init(1.75, 0, 0);
    const foot = V.init(0, 0, 0);
    for ([_]f32{ 0, -1, 1 }) |wall| {
        var map = world.World{};
        defer map.deinit();
        if (wall != 0) arena.terrain.paint(&map, -6, 8, @min(3 * wall, 12 * wall), @max(3 * wall, 12 * wall), 3);
        try area.load(&map);
        const view = portraitOf(seat, foot, area);
        const reach = calc.distXZ(view.eye, view.target);
        try std.testing.expect(view.eye.y > area.walkingHeight(view.eye) + 0.5 and view.eye.y > view.target.y);
        try std.testing.expect(view.eye.x < view.target.x);
        try std.testing.expect(reach > 7 and view.eye.z * wall <= 0);
    }
}

test "leaving while the arrival curtain still lifts never jumps the curtain" {
    const step = @import("driver.zig").frame_dt;
    for ([_]f32{ 0.1, 0.5, 0.9 }) |share| {
        const lifted = renew_time + share * curtain_up;
        var rest = Rest{ .crystal = 0, .age = lifted, .from = .zero(), .seat = .zero(), .face_from = .zero(), .face_to = .zero() };
        var last = rest.curtain();
        try std.testing.expect(last > 0 and last < 1);
        rest.rising = rest.age;
        while (rest.age < lifted + leave_time) : (rest.age += step) {
            const now = rest.curtain();
            try std.testing.expect(@abs(now - last) < 0.05);
            last = now;
        }
        try std.testing.expectEqual(@as(f32, 0), rest.curtain());
    }
}

pub const Respawn = struct {
    crystal_name: map_names.Name = map_names.no_name,
    pos: V,
    face: V,

    pub fn start(area: *arena.Arena) Respawn {
        return .{ .pos = area.heroStart(), .face = facingOf(area.heroStartYaw()) };
    }

    pub fn clear(spot: Respawn, area: *const arena.Arena) ?Respawn {
        if (area.fitsAt(spot.pos, arena.actor_radius) or area.fitsAt(spot.pos, hero_action.roll_radius)) return spot;
        var pos = area.move(spot.pos, spot.pos);
        pos.y = area.walkingHeight(pos);
        return if (area.fitsAt(pos, arena.actor_radius)) .{ .pos = pos, .face = spot.face, .crystal_name = spot.crystal_name } else null;
    }
};
