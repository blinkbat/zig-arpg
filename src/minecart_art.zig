const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const camp = @import("camp.zig");
const minecart = @import("minecart.zig");
const model = @import("creature_figure.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");

const LampFace = @import("scene_view.zig").LampFace;
const Course = minecart.Course;
const Figure = model.Figure;
const Frame = paper.Frame;
const Hazard = minecart.Hazard;
const Part = wardrobe.Part;
const Ride = minecart.Ride;
const Session = @import("game_minecart.zig").Session;
const Switch = minecart.Switch;
const V = rl.Vector3;
const v = V.init;
const lerp = std.math.lerp;
const number = calc.number;
const tau = std.math.tau;
const sides = [_]f32{ -1, 1 };
const forward_yaw: f32 = tau / 4.0;

const gauge: f32 = 0.5;
const rail_top: f32 = 0.19;
const rail_bottom: f32 = 0.09;
const tie_gap: f32 = 0.72;
const wheel_radius: f32 = 0.19;
const depth: f32 = -10;
const station_wall = struct {
    const east: f32 = 9.2;
    const west: f32 = -11.5;
};

fn figure(mesh: *paper.Mesh, origin: V, yaw: f32, pitch: f32, roll: f32, seed: usize) Figure {
    return .{ .map = .{ .frame = Frame.turned(origin, yaw, pitch, roll), .seed = seed }, .mesh = mesh, .shadow_opacity = 1 };
}

const CartLook = struct { bandit: bool, travel: f32 = 0, seed: usize = 3 };

// The model rolls along its own z axis.
fn cart(p: Figure, look: CartLook) void {
    const wood = camp.ink(p, .minecart_wood);
    const iron = camp.ink(p, .minecart_iron);
    const long = minecart.cart_half_length;
    const wide = minecart.cart_half_width;
    const floor = minecart.bed_height;
    const lip = cart_lip;
    const rows = 3;
    const tub = struct {
        fn x(y: f32) f32 {
            return lerp(0.7 * minecart.cart_half_width, minecart.cart_half_width, calc.ramp(y, minecart.bed_height, cart_lip));
        }
        fn z(y: f32) f32 {
            return lerp(0.78 * minecart.cart_half_length, minecart.cart_half_length, calc.ramp(y, minecart.bed_height, cart_lip));
        }
    };
    camp.box(wood, v(0, floor - 0.03, 0), v(tub.x(floor), 0.03, tub.z(floor)), 0.7, 10);
    for (0..rows) |i| {
        const low = lerp(floor - 0.05, lip, number(i) / rows);
        const high = lerp(floor - 0.05, lip, number(i + 1) / rows) - 0.016;
        for (sides, 0..) |s, side| {
            const salt = 20 + 8 * i + side;
            const shade = p.map.worn(salt, 0.3);
            const broad = [_]V{ v(s * tub.x(low), low, -tub.z(low)), v(s * tub.x(low), low, tub.z(low)), v(s * tub.x(high), high, tub.z(high)), v(s * tub.x(high), high, -tub.z(high)) };
            const end = [_]V{ v(-tub.x(low), low, s * tub.z(low)), v(tub.x(low), low, s * tub.z(low)), v(tub.x(high), high, s * tub.z(high)), v(-tub.x(high), high, s * tub.z(high)) };
            wood.quad(broad[0], broad[1], broad[2], broad[3], shade);
            wood.quad(end[0], end[1], end[2], end[3], p.map.worn(salt + 4, 0.3));
            const thick = 0.05;
            const in = [_]V{ v(-s * thick, 0, 0), v(0, 0, -s * thick) };
            wood.quad(broad[0].add(in[0]), broad[1].add(in[0]), broad[2].add(in[0]), broad[3].add(in[0]), 0.66 * shade);
            wood.quad(end[0].add(in[1]), end[1].add(in[1]), end[2].add(in[1]), end[3].add(in[1]), 0.62 * shade);
        }
    }
    const rim = Rim.turned(look.travel);
    for (sides, 0..) |s, side| {
        camp.box(iron, v(s * (wide - 0.01), lip, 0), v(0.045, 0.035, long + 0.03), 1.1, 50 + 6 * side);
        camp.box(iron, v(0, lip, s * (long - 0.01)), v(wide, 0.035, 0.045), 1.04, 62 + 6 * side);
        for ([_]f32{ -0.42, 0.42 }) |z| iron.tube(4, v(s * (tub.x(floor) + 0.02), floor - 0.04, z), v(s * (wide + 0.02), lip, z), 0.035, 0.035, 0.94);
        for (sides) |e| iron.tube(4, v(s * tub.x(floor), floor - 0.05, e * tub.z(floor)), v(s * wide, lip, e * long), 0.04, 0.04, 0.88);
        camp.box(iron, v(0, 0.25, s * (long + 0.05)), v(0.11, 0.06, 0.12), 0.8, 74 + 6 * side);
        camp.box(iron, v(s * 0.36, 0.25, 0), v(0.05, 0.055, long), 0.78, 90 + 6 * side);
        for (sides) |e| wheel(p, v(s * gauge, rail_top + wheel_radius, e * 0.52), s, &rim);
    }
    lanternArm(p, cart_lantern);
    if (look.bandit) cloth(p, lip);
}

const arm_rise: f32 = 0.62;
const cart_lip: f32 = 0.94;
const cart_lantern = v(0.34, cart_lip, minecart.cart_half_length - 0.02);
const cart_lamp: f32 = 1.35;
const post_lamp: f32 = 1.7;

fn lampHook(lip_at: V) V {
    return lip_at.add(v(0, arm_rise, 0.26));
}

// Lanterns hang larger than camp ones to read from the wider riding view.
fn hang(p: Figure, hook: V, iron: Part, size: f32) void {
    const q = model.framed(p, Frame.level.at(hook).scaled(size));
    camp.lantern(q, calc.zero, iron, .{ .radius = 0.075, .bars = 4 });
}

// The roof hides most of a flame from above, so these burn a little taller.
pub const flame_rise: f32 = 1.5;

fn flameIn(hook: V, size: f32) V {
    return hook.add(camp.flameIn(calc.zero).scale(size));
}

fn lanternArm(p: Figure, root: V) void {
    const iron = camp.ink(p, .minecart_iron);
    const knee = root.add(v(0, arm_rise, 0.02));
    iron.tube(4, root, knee, 0.024, 0.02, 1);
    iron.tube(4, knee, lampHook(root), 0.02, 0.016, 1);
    hang(p, lampHook(root), .minecart_iron, cart_lamp);
}

fn cartFlame(frame: Frame) V {
    return frame.point(flameIn(lampHook(cart_lantern), cart_lamp));
}

const Rim = struct {
    const count = 9;
    points: [count]rl.Vector2,

    fn turned(travel: f32) Rim {
        var rim: Rim = undefined;
        for (&rim.points, 0..) |*point, i| {
            const a = travel / wheel_radius + tau * number(i) / count;
            point.* = .init(@cos(a), @sin(a));
        }
        return rim;
    }

    fn at(rim: *const Rim, x: f32, radius: f32) [count]V {
        var ring: [count]V = undefined;
        for (&ring, rim.points) |*point, d| point.* = v(x, radius * d.x, radius * d.y);
        return ring;
    }
};

fn wheel(p: Figure, hub: V, s: f32, rim: *const Rim) void {
    const count = Rim.count;
    const q = camp.turned(p, hub, 0, 0, 0);
    const iron = camp.ink(q, .minecart_iron);
    const tread = [2][count]V{ rim.at(-0.045, wheel_radius), rim.at(0.045, wheel_radius) };
    const flange = [2][count]V{ rim.at(-s * 0.045, 1.25 * wheel_radius), rim.at(-s * 0.075, 1.25 * wheel_radius) };
    iron.join(&tread[0], &tread[1], 1.15);
    iron.join(&flange[0], &flange[1], 0.9);
    for (&tread, sides) |*face, e| {
        const center = v(0.06 * e, 0, 0);
        for (0..count) |i| iron.tri(center, face[i], face[(i + 1) % count], if (i % 3 == 0) 0.55 else 0.95);
    }
}

fn cloth(p: Figure, lip: f32) void {
    const red = camp.ink(p, .minecart_cloth);
    const folds = 6;
    for (sides, 0..) |s, side| for (0..folds) |i| {
        const from = lerp(-0.62, 0.62, number(i) / folds);
        const to = lerp(-0.62, 0.62, number(i + 1) / folds);
        const out = struct {
            fn at(index: usize) f32 {
                return minecart.cart_half_width + 0.055 + @as(f32, if (index % 2 == 0) 0.03 else 0);
            }
        }.at;
        const drop = 0.34 + 0.12 * p.map.noise(200 + 10 * side + i);
        const next = 0.34 + 0.12 * p.map.noise(201 + 10 * side + i);
        const shade = p.map.worn(220 + 10 * side + i, 0.24);
        red.quad(v(s * (minecart.cart_half_width - 0.09), lip + 0.045, from), v(s * (minecart.cart_half_width - 0.09), lip + 0.045, to), v(s * out(i + 1), lip + 0.02, to), v(s * out(i), lip + 0.02, from), 1.12 * shade);
        red.quad(v(s * out(i), lip + 0.02, from), v(s * out(i + 1), lip + 0.02, to), v(s * out(i + 1), lip - next, to), v(s * out(i), lip - drop, from), shade);
    };
}

fn plank(i: camp.Ink(Figure), from: V, to: V, half_width: f32, half_height: f32, shade: f32, salt: usize) void {
    const along = to.subtract(from);
    const flat = @sqrt(along.x * along.x + along.z * along.z);
    const yaw = std.math.atan2(along.x, along.z);
    const q = camp.turned(i.p, from.lerp(to, 0.5), yaw, std.math.atan2(along.y, flat), 0);
    camp.box(.{ .p = q, .color = i.color }, v(0, 0, 0), v(half_width, half_height, 0.5 * along.length()), shade, salt);
}

fn rails(p: Figure, course: ?*const Course, origin: f32, route: Course.Route, from: f32, to: f32) void {
    const iron = camp.ink(p, .track_rails);
    const step = 0.55;
    const pieces: usize = @intFromFloat(@max(1, @ceil((to - from) / step)));
    const count = if (route.crossing == null) 1 else pieces;
    for (0..count) |k| {
        const a = lerp(from, to, number(k) / number(count));
        const b = lerp(from, to, number(k + 1) / number(count));
        for (sides) |s| {
            const za = if (course) |c| c.zAt(route, a) else 0;
            const zb = if (course) |c| c.zAt(route, b) else 0;
            const mid = 0.5 * (rail_top + rail_bottom);
            plank(iron, v(a - origin, mid, za + s * gauge), v(b - origin, mid, zb + s * gauge), 0.042, 0.5 * (rail_top - rail_bottom), 1, 7);
        }
    }
}

fn tie(p: Figure, at: V, yaw: f32, salt: usize) void {
    const q = camp.turned(p, at, yaw + 0.07 * (p.map.noise(salt) - 0.5), 0, 0);
    const reach = 0.78 + 0.07 * p.map.noise(salt + 1);
    camp.box(camp.ink(q, .track_ties), v(0, 0.045, 0.06 * (p.map.noise(salt + 2) - 0.5)), v(0.115, 0.05, reach), p.map.worn(salt + 3, 0.34), salt);
}

const Ground = struct {
    course: *const Course,
    seed: usize,

    const cell: f32 = 1.25;
    const north = 12;
    const south = 11;
    const face: f32 = 6.3;

    fn scatter(g: Ground, ix: i32, iz: i32, salt: usize) f32 {
        return calc.scatter(@as(usize, @intCast(ix + 4096)) * 131 + @as(usize, @intCast(iz + 64)) * 7919 + salt + g.seed);
    }

    fn chasm(g: Ground, x: f32) f32 {
        var sunk: f32 = 0;
        for (g.course.chasms.constSlice()) |c| sunk = @max(sunk, calc.ease(x, c.from - 0.5, c.from + 0.5) * calc.ease(-x, -c.to - 0.5, -c.to + 0.5));
        return sunk;
    }

    fn height(g: Ground, x: f32, z: f32, rough: f32) f32 {
        const inside = @max(-z - face, @max(x - g.course.length - station_wall.east, station_wall.west - x));
        const wall = calc.ease(inside, 0, 1.6);
        const terrace = calc.ease(inside, 2.4, 4.6) + calc.ease(inside, 6, 8);
        const hole = @max(calc.ease(z, 6.6, 8.1), g.chasm(x) * (1 - calc.ease(-z, 7.2, 8.4)));
        const walkable = 1 - calc.ease(@abs(z), 5, 6.2);
        const bumps = lerp(0.26, 0.05, walkable) * (rough - 0.5);
        const spire = calc.ramp(rough, 0.9, 1) * calc.ease(z, 8.4, 9.2);
        const raised = wall * (3.1 + 2.1 * rough) + terrace * (1.2 + 2.2 * rough);
        return lerp(raised + bumps, depth + 2.4 * rough + 5.5 * spire, hole);
    }

    fn corner(g: Ground, ix: i32, iz: i32) V {
        const x = cell * @as(f32, @floatFromInt(ix));
        const z = cell * @as(f32, @floatFromInt(iz));
        const shift = 0.5 * cell;
        const at = v(x + shift * (g.scatter(ix, iz, 1) - 0.5), 0, z + shift * (g.scatter(ix, iz, 2) - 0.5));
        return v(at.x, g.height(at.x, at.z, g.scatter(ix, iz, 3)), at.z);
    }

    const depths = [2]i32{ -north, south };

    fn emit(g: Ground, p: Figure, origin: f32, along: [2]i32, across: [2]i32) void {
        const rock = camp.ink(p, .mine_wall);
        const floor = camp.ink(p, .mine_floor);
        var ix = along[0];
        while (ix < along[1]) : (ix += 1) {
            var iz = across[0];
            while (iz < across[1]) : (iz += 1) {
                const corners = [_]V{ g.corner(ix, iz), g.corner(ix + 1, iz), g.corner(ix + 1, iz + 1), g.corner(ix, iz + 1) };
                const back = v(-origin, 0, 0);
                const tris = if (@mod(ix + iz, 2) == 0) [2][3]usize{ .{ 0, 1, 2 }, .{ 0, 2, 3 } } else [2][3]usize{ .{ 0, 1, 3 }, .{ 1, 2, 3 } };
                for (tris, 0..) |t, k| {
                    const a, const b, const c = .{ corners[t[0]], corners[t[1]], corners[t[2]] };
                    const normal = b.subtract(a).crossProduct(c.subtract(a)).normalize();
                    const flat = @abs(normal.y) > 0.82 and a.y < 1.5 and a.y > -1;
                    const shade = 1 + 0.3 * (g.scatter(ix, iz, 5 + k) - 0.5);
                    (if (flat) floor else rock).tri(a.add(back), b.add(back), c.add(back), shade);
                }
            }
        }
    }
};

fn trestle(p: Figure, course: *const Course, origin: f32, from: f32, to: f32) void {
    for (0..minecart.lanes) |lane| span(p, course, origin, from, to, lane);
}

fn span(p: Figure, course: *const Course, origin: f32, from: f32, to: f32, lane: usize) void {
    const wood = camp.ink(p, .track_trestle);
    const spacing = 2.6;
    const z = minecart.laneZ(@intCast(lane));
    for (sides, 0..) |s, side| {
        const half = Hazard.half_length.get(.gap);
        var a = from;
        for (course.hazards.constSlice()) |h| {
            const ends = [_]f32{ h.at - half - 0.3 * p.map.noise(side), h.at + half + 0.4 * p.map.noise(side + 2) };
            if (h.kind != .gap or h.lane != lane or ends[1] < from or ends[0] > to) continue;
            if (ends[0] > a) plank(wood, v(a - origin, -0.06, z + s * gauge), v(ends[0] - origin, -0.06, z + s * gauge), 0.08, 0.11, 0.9, 300 + side);
            a = @max(a, ends[1]);
        }
        if (a < to) plank(wood, v(a - origin, -0.06, z + s * gauge), v(to - origin, -0.06, z + s * gauge), 0.08, 0.11, 0.9, 310 + side);
    }
    var x = from + 0.5;
    var k: usize = 0;
    while (x < to) : (x += spacing) {
        k += 1;
        const at = x - origin;
        const salt = 330 + 17 * k + 5 * lane;
        const shade = p.map.worn(salt, 0.26);
        plank(wood, v(at, -0.2, z - 0.85), v(at, -0.2, z + 0.85), 0.1, 0.09, shade, salt);
        for (sides) |s| wood.tube(4, v(at, -0.2, z + 0.6 * s), v(at, depth, z + 1.35 * s), 0.1, 0.12, 0.84 * shade);
        for ([_]f32{ -2, -4.6 }) |y| wood.tube(4, v(at, y, z - 0.95), v(at, y - 0.1, z + 0.95), 0.07, 0.07, 0.8 * shade);
        const lean: f32 = if (k % 2 == 0) 1 else -1;
        wood.tube(4, v(at, -0.35, z + 0.62 * lean), v(at, -2, z - 0.8 * lean), 0.05, 0.05, 0.74 * shade);
        if (x + spacing < to) wood.tube(4, v(at, -0.4, z + 0.7), v(at + spacing, -2, z + 0.8), 0.05, 0.05, 0.7 * shade);
    }
}

const post_gap: f32 = 9;
const post_out: f32 = 5.55;
const post_hook = v(0, 2.02, 0.5);

fn lanternPost(p: Figure, at: V, yaw: f32) void {
    const q = camp.turned(p, at, yaw, 0, 0);
    const wood = camp.ink(q, .mine_timber);
    wood.tube(5, v(0, -0.1, 0), v(0.02, 2.24, 0), 0.085, 0.066, 1);
    wood.spike(5, v(0.02, 2.24, 0), v(0.02, 2.3, 0), 0.066, 1.2);
    wood.tube(4, v(0, 2.06, -0.08), v(0, 2.1, post_hook.z + 0.1), 0.045, 0.036, 0.94);
    wood.tube(4, v(0, 1.66, 0), v(0, 2.06, 0.32), 0.032, 0.03, 0.86);
    hang(q, post_hook, .mine_iron, post_lamp);
}

fn boulders(p: Figure, course: *const Course, origin: f32, end: f32) void {
    const count = 14;
    const rubble = p.painted(.mine_wall);
    for (0..count) |i| {
        const x = lerp(origin, end, (number(i) + p.map.noise(500 + i)) / count);
        if (course.chasmAt(x - 0.6) or course.chasmAt(x + 0.6)) continue;
        const size = 0.12 + 0.26 * p.map.noise(520 + i) * p.map.noise(540 + i);
        const out = lerp(5.1, 6, p.map.noise(560 + i));
        const z = if (i % 3 == 0) out - 0.3 else -out;
        model.blob(rubble, .{ .center = v(x - origin, 0.35 * size, z), .radii = v(size, 0.75 * size, 0.9 * size), .salt = 600 + 40 * i, .rough = 0.4, .contrast = 0.3 }, paper.tintHex(Part.mine_wall.pigment(), p.map.worn(580 + i, 0.3)));
    }
}

fn platform(p: Figure, from: f32, to: f32) void {
    const wood = camp.ink(p, .mine_timber);
    const wide = 0.42;
    const count: usize = @intFromFloat(@floor((to - from) / wide));
    for (0..count) |i| {
        const x = from + wide * (number(i) + 0.5);
        const ragged = 0.3 * p.map.noise(700 + i);
        plank(wood, v(x, 0, -4.9 + ragged), v(x, 0, 4.7 - 0.3 * p.map.noise(730 + i)), 0.47 * wide, 0.05, p.map.worn(760 + i, 0.3), 790 + i);
    }
}

const portal_half: f32 = 1.5;

fn portalHook(x: f32, s: f32, side: f32) V {
    return v(x - 0.42 * s, 2.5, 1.02 * portal_half * side);
}

fn portal(p: Figure, x: f32, s: f32) void {
    const wood = camp.ink(p, .mine_timber);
    const half = portal_half;
    for (sides) |side| {
        wood.tube(5, v(x, -0.1, half * side), v(x, 3, 0.92 * half * side), 0.17, 0.15, 1);
        wood.tube(4, v(x, 2, 0.94 * half * side), v(x, 2.95, 0.4 * half * side), 0.08, 0.08, 0.84);
        hang(p, portalHook(x, s, side), .mine_iron, post_lamp);
        wood.tube(4, v(x, 2.56, 1.02 * half * side), v(x - 0.5 * s, 2.56, 1.02 * half * side), 0.05, 0.04, 0.9);
    }
    plank(wood, v(x, 3.12, -1.3 * half), v(x, 3.12, 1.3 * half), 0.16, 0.14, 1.05, 820);
    for (0..7) |i| {
        const z = lerp(-0.85, 0.85, number(i) / 6) * half;
        plank(wood, v(x + 0.25 * s, 0, z), v(x + 0.25 * s, 3, z), 0.03, 0.19, 0.5 * p.map.worn(840 + i, 0.3), 850 + i);
    }
}

fn prop(p: Figure, x: f32, seed: usize) void {
    const wood = camp.ink(p, .mine_timber);
    const z = -6.15;
    const wide = 1.7;
    for (sides) |s| {
        wood.tube(5, v(x + s * wide, -0.1, z), v(x + 0.93 * s * wide, 3.35, z - 0.35), 0.15, 0.13, model.seededNoise(seed, 3) * 0.2 + 0.86);
        wood.tube(4, v(x + 0.95 * s * wide, 2.3, z - 0.2), v(x + 0.45 * s * wide, 3.3, z - 0.35), 0.075, 0.07, 0.82);
    }
    plank(wood, v(x - 1.2 * wide, 3.46, z - 0.36), v(x + 1.2 * wide, 3.46, z - 0.36), 0.15, 0.13, 1.05, 400);
}

fn buffer(p: Figure, lane: minecart.Lane, x: f32, s: f32) void {
    const wood = camp.ink(p, .track_trestle);
    const iron = camp.ink(p, .track_rails);
    const z = minecart.laneZ(lane);
    for (sides) |side| {
        wood.tube(4, v(x, -0.1, z + side * gauge), v(x, 0.95, z + side * gauge), 0.11, 0.1, 0.95);
        wood.tube(4, v(x + s * 0.95, 0, z + side * gauge), v(x, 0.78, z + side * gauge), 0.08, 0.08, 0.82);
        iron.rod(6, v(x - s * 0.1, 0.62, z + side * 0.34), v(x - s * 0.3, 0.62, z + side * 0.34), 0.11, 0.13, 1);
    }
    plank(wood, v(x - s * 0.02, 0.66, z - 0.86), v(x - s * 0.02, 0.66, z + 0.86), 0.1, 0.16, 1.1, 420);
}

pub const Lamp = struct {
    at: V,
    size: f32,
    seed: u8,
    opacity: f32 = 1,

    const fire: u24 = 0xff6b1d;
    const power: f32 = 5;
    const reach: f32 = 8;

    pub fn glow(lamp: Lamp, clock: f32) paper.Glow {
        const phase = number(lamp.seed);
        const flicker = 1 + 0.07 * @sin(9.1 * clock + phase) * @sin(5.7 * clock + 2 * phase);
        return .{ .at = lamp.at.add(v(0, 0.05, 0)), .color = fire, .power = power * flicker, .reach = reach, .halo = 0 };
    }
};

const chunk_lamps = 6;

const chunk_cells = 16;
const chunk_length = Ground.cell * chunk_cells;
// Beams, portals and jittered ground reach past a chunk's own ends.
const chunk_slack: f32 = 4;

const Chunk = struct {
    index: ?i32 = null,
    mesh: paper.Mesh = .{},
    lamps: std.BoundedArray(Lamp, chunk_lamps) = .{},

    fn from(index: i32) f32 {
        return chunk_length * @as(f32, @floatFromInt(index));
    }

    fn build(c: *Chunk, index: i32, course: *const Course, seed: usize) !void {
        c.index = null;
        c.fill(index, course, seed);
        try c.mesh.upload();
        c.index = index;
    }

    fn fill(c: *Chunk, index: i32, course: *const Course, seed: usize) void {
        const origin = from(index);
        const end = origin + chunk_length;
        const mesh = c.mesh.start();
        c.lamps.clear();
        const p = figure(mesh, calc.zero, 0, 0, 0, seed +% @as(usize, @intCast(index + 4096)));
        const ground = Ground{ .course = course, .seed = seed };
        ground.emit(p, origin, .{ index * chunk_cells, (index + 1) * chunk_cells }, Ground.depths);
        track(p, course, origin, end);
        for (course.chasms.constSlice()) |chasm| {
            const a = @max(origin, chasm.from - 0.6);
            const b = @min(end, chasm.to + 0.6);
            if (a < b) trestle(p, course, origin, a, b);
        }
        var i: i32 = @intFromFloat(@ceil(origin / post_gap));
        while (post_gap * @as(f32, @floatFromInt(i)) < end) : (i += 1) {
            const x = post_gap * @as(f32, @floatFromInt(i));
            if (x < station_wall.west or x > course.length + station_wall.east - 1) continue;
            const near: f32 = if (@mod(i, 2) == 0) 1 else -1;
            if (near < 0 and !course.chasmAt(x)) prop(p, x - origin, @intCast(i + 4096));
            if (course.chasmAt(x - 0.5) or course.chasmAt(x + 0.5)) continue;
            const at = v(x - origin, 0, near * post_out);
            lanternPost(p, at, forward_yaw);
            c.addLamp(flameIn(at.add(v(post_hook.z, post_hook.y, 0)), post_lamp), i);
        }
        for (0..minecart.lanes) |lane| {
            const last = course.length + minecart.cart_half_length + 0.35;
            if (last >= origin and last < end) buffer(p, @intCast(lane), last - origin, 1);
            const first = track_start;
            if (first >= origin and first < end) buffer(p, @intCast(lane), first - origin, -1);
        }
        boulders(p, course, origin, end);
        const ends = [_]struct { s: f32, wall: f32, deck: [2]f32 }{
            .{ .s = 1, .wall = course.length + station_wall.east, .deck = .{ course.length + 2.3, course.length + station_wall.east - 0.5 } },
            .{ .s = -1, .wall = station_wall.west, .deck = .{ station_wall.west + 0.5, track_start - 1 } },
        };
        for (ends, 0..) |side, k| {
            const x = side.wall - 0.1 * side.s;
            if (x < origin or x >= end) continue;
            platform(p, side.deck[0] - origin, side.deck[1] - origin);
            portal(p, x - origin, side.s);
            for (sides, 0..) |z, j| c.addLamp(flameIn(portalHook(x - origin, side.s, z), post_lamp), @intCast(2 * k + j + 3));
        }
    }

    fn addLamp(c: *Chunk, at: V, i: i32) void {
        c.lamps.appendAssumeCapacity(.{ .at = at, .size = post_lamp, .seed = @truncate(@as(u32, @bitCast(37 * i))) });
    }
};

const track_start: f32 = -7.5;

fn track(p: Figure, course: *const Course, origin: f32, end: f32) void {
    const first = @max(origin, track_start);
    const last = @min(end, course.length + minecart.cart_half_length + 0.5);
    if (first >= last) return;
    const gap_half = Hazard.half_length.get(.gap);
    for (0..minecart.lanes) |lane| {
        const route = Course.Route{ .lane = @intCast(lane) };
        const z = minecart.laneZ(route.lane);
        var from = first;
        for (course.hazards.constSlice()) |h| {
            if (h.kind != .gap or h.lane != lane or h.at + gap_half < first or h.at - gap_half > last) continue;
            if (h.at - gap_half > from) rails(p, course, origin, route, from, h.at - gap_half);
            from = h.at + gap_half;
        }
        if (from < last) rails(p, course, origin, route, from, last);
        ballast(p, course, origin, z, first, last);
        var i: usize = @intFromFloat(@ceil((first - track_start) / tie_gap));
        while (track_start + tie_gap * number(i) < last) : (i += 1) {
            const x = track_start + tie_gap * number(i);
            const missing = for (course.hazards.constSlice()) |h| {
                if (h.kind == .gap and h.lane == lane and @abs(h.at - x) < gap_half) break true;
            } else false;
            if (!missing) tie(p, v(x - origin, 0, z), 0, 11 * i + 1000 * lane);
        }
    }
    for (course.switches.constSlice(), 0..) |s, i| {
        const from = @max(first, s.at + blade_length);
        const to = @min(last, s.at + Switch.run - 0.3);
        if (from >= to) continue;
        const route = Course.Route{ .lane = s.from, .crossing = @intCast(i) };
        rails(p, course, origin, route, from, to);
        var x = from;
        while (x < to) : (x += tie_gap) {
            const probe = minecart.Cart{ .x = x, .route = route };
            const z = s.zAt(x);
            if (@min(@abs(z - minecart.laneZ(s.from)), @abs(z - minecart.laneZ(s.to))) < 0.75) continue;
            tie(p, v(x - origin, 0, z), probe.yaw(course), 3000 + i);
        }
    }
}

fn ballast(p: Figure, course: *const Course, origin: f32, z: f32, first: f32, last: f32) void {
    const gravel = camp.ink(p, .track_ballast);
    const step = 0.9;
    const top = 0.05;
    var i: i32 = @intFromFloat(@floor(first / step));
    while (step * @as(f32, @floatFromInt(i)) < last) : (i += 1) {
        const from = @max(first, step * @as(f32, @floatFromInt(i)));
        const to = @min(last, step * @as(f32, @floatFromInt(i + 1)));
        if (course.chasmAt(from - 0.5) or course.chasmAt(to + 0.5)) continue;
        const edge = struct {
            fn at(index: i32, side: usize) f32 {
                return 0.84 + 0.22 * calc.scatter(@as(usize, @intCast(index + 4096)) * 2 + side);
            }
        }.at;
        const a, const b = .{ from - origin, to - origin };
        gravel.quad(v(a, top, z - 0.72), v(b, top, z - 0.72), v(b, top, z + 0.72), v(a, top, z + 0.72), p.map.worn(@as(usize, @intCast(i + 4096)), 0.16));
        for (sides, 0..) |s, side| gravel.quad(v(a, top, z + 0.72 * s), v(b, top, z + 0.72 * s), v(b, -0.03, z + edge(i + 1, side) * s), v(a, -0.03, z + edge(i, side) * s), p.map.worn(@as(usize, @intCast(i + 8192)) + side, 0.3));
    }
}

const blade_length: f32 = 1.5;

fn switchStand(p: Figure, s: Switch) void {
    const foot = s.stand();
    const q = camp.turned(p, foot, forward_yaw, 0, 0);
    const iron = camp.ink(q, .switch_iron);
    const side = s.side();
    const swing = calc.ease(s.swing, 0, 1);
    camp.box(iron, v(0, 0.09, 0), v(0.2, 0.09, 0.24), 0.82, 1);
    iron.tube(6, v(0, 0.16, 0), v(0, Switch.plate_height - 0.1, 0), 0.05, 0.042, 1);
    const weight = v(0, 0.5, 0).add(v(-side * lerp(-0.34, 0.34, swing), 0.16, 0));
    iron.tube(4, v(0, 0.34, 0), weight, 0.032, 0.032, 1.1);
    iron.rod(6, weight.add(v(0, -0.07, 0)), weight.add(v(0, 0.07, 0)), 0.085, 0.085, 0.9);
    plate(q, side, swing);
    blades(p, s, swing);
}

const plate_size = 0.92 * Switch.plate_radius;

fn plate(q: Figure, side: f32, swing: f32) void {
    const r = camp.turned(q, v(0, Switch.plate_height, 0), -forward_yaw, 0.72, 0);
    const base = camp.ink(r, .switch_plate);
    const mark = camp.ink(r, .switch_mark);
    const count = 12;
    const disc = struct {
        fn at(radius: f32, z: f32) [count]V {
            return paper.section(count, v(0, 0, z), v(1, 0, 0), v(0, 1, 0), radius, radius);
        }
    }.at;
    const size = plate_size;
    const rim = [2][count]V{ disc(size, -0.03), disc(size, 0.03) };
    mark.join(&rim[0], &rim[1], 0.8);
    mark.fan(v(0, 0, -0.03), &rim[0], 0.6);
    const ring = disc(0.8 * size, 0.032);
    mark.join(&rim[1], &ring, 1);
    base.fan(v(0, 0, 0.032), &ring, 1);
    const angle = -side * 0.62 * swing;
    const along = v(@cos(angle), @sin(angle), 0);
    const across = v(-@sin(angle), @cos(angle), 0);
    const spot = struct {
        fn at(a: V, b: V, x: f32, y: f32) V {
            return a.scale(x * plate_size).add(b.scale(y * plate_size)).add(v(0, 0, 0.045));
        }
    }.at;
    mark.quad(spot(along, across, -0.58, -0.12), spot(along, across, 0.1, -0.12), spot(along, across, 0.1, 0.12), spot(along, across, -0.58, 0.12), 1);
    mark.tri(spot(along, across, 0.06, -0.38), spot(along, across, 0.66, 0), spot(along, across, 0.06, 0.38), 1);
}

fn blades(p: Figure, s: Switch, swing: f32) void {
    const iron = camp.ink(p, .switch_iron);
    const z = minecart.laneZ(s.from);
    const mid = 0.5 * (rail_top + rail_bottom) + 0.015;
    const open = s.zAt(s.at + blade_length) - z;
    for (sides) |side| {
        const tip = v(s.at, mid, z + side * (gauge - 0.07));
        const heel = v(s.at + blade_length, mid, z + side * (gauge - 0.07) + open);
        const closed = tip.add(v(0, 0, s.side() * lerp(-0.16, 0, swing)));
        plank(iron, closed, heel, 0.036, 0.5 * (rail_top - rail_bottom), 1.3, 9);
    }
    const reach = s.stand().z - z;
    iron.tube(4, v(s.at - Switch.stand_lead, 0.07, z + 0.92 * reach), v(s.at + 0.1, 0.07, z - 0.4 * s.side()), 0.03, 0.03, 0.9);
}

fn hazardHook(kind: Hazard.Kind) V {
    return switch (kind) {
        .barricade => v(-0.02, 1.52, 0.92),
        .rockfall => v(0.34, 1.9, -0.3),
        .gap => v(-Hazard.half_length.get(.gap) - 0.15, 1.35, 0.95),
    };
}

fn warning(p: Figure, kind: Hazard.Kind) void {
    const hook = hazardHook(kind);
    const foot = switch (kind) {
        .barricade => v(hook.x + 0.3, 0.9, hook.z),
        .rockfall => v(0.1, 0.6, -0.1),
        .gap => v(hook.x - 0.3, -0.1, hook.z),
    };
    const knee = v(foot.x, hook.y + 0.04, foot.z);
    const wood = camp.ink(p, .mine_timber);
    wood.tube(4, foot, knee, 0.04, 0.034, 1);
    wood.tube(4, knee, hook.add(v(0, 0.04, 0)), 0.034, 0.028, 1);
    hang(p, hook, .mine_iron, cart_lamp);
}

fn hazard(p: Figure, h: Hazard, seed: usize) void {
    const q = camp.turned(p, v(h.at, 0, minecart.laneZ(h.lane)), 0, 0, 0);
    if (h.broken == null) warning(q, h.kind);
    switch (h.kind) {
        .rockfall => fallenRocks(q, h.broken, seed),
        .barricade => barricade(q, h.broken),
        .gap => splinters(q),
    }
}

fn flung(age: ?f32, from: V, out: V, floor: f32) V {
    const t = age orelse return from;
    const gravity = 12;
    const fallen = from.y + out.y * t - 0.5 * gravity * t * t;
    const landing = (out.y + @sqrt(out.y * out.y + 2 * gravity * @max(0, from.y - floor))) / gravity;
    const slid = @min(t, landing);
    return v(from.x + out.x * slid, if (t < landing) fallen else floor, from.z + out.z * slid);
}

fn fallenRocks(p: Figure, broken: ?f32, seed: usize) void {
    const stones = 13;
    const r = Figure{ .map = .{ .frame = p.map.frame, .seed = seed }, .mesh = p.mesh, .shadow_opacity = 1 };
    const color = Part.rockfall_rock.pigment();
    for (0..stones) |i| {
        const angle = calc.goldenTurn(0.4, i);
        const inner = i < 4;
        const out: f32 = if (inner) 0.36 else 0.72 + 0.26 * r.map.noise(i);
        const size: f32 = if (i == 0) 0.72 else if (inner) 0.54 else 0.22 + 0.2 * r.map.noise(20 + i);
        const rest = v(out * @cos(angle), if (i == 0) 0.52 else if (inner) 0.34 else 0.6 * size, out * 1.2 * @sin(angle));
        const fling = v(2.2 + 2.4 * r.map.noise(40 + i), 2.2 + 1.8 * r.map.noise(50 + i), std.math.copysign(1.5 + 1.1 * r.map.noise(60 + i), rest.z));
        const at = flung(broken, rest, fling, 0.55 * size);
        model.blob(r.painted(.rockfall_rock), .{ .center = at, .radii = v(size, 0.82 * size, 0.92 * size), .salt = 100 * i, .rough = 0.42, .contrast = 0.34 }, paper.tintHex(color, r.map.worn(70 + i, 0.26)));
    }
}

// Boards lean toward the oncoming cart, so their stripes face the camera too.
const barrier = struct {
    const spread: f32 = 0.42;
    const top: f32 = 1.05;
    const lean = -std.math.atan2(2 * spread, top);

    fn slope(share: f32) V {
        return v(lerp(-spread, spread, share), top * share, 0);
    }
};

fn barricade(p: Figure, broken: ?f32) void {
    const wood = camp.ink(p, .barrier_wood);
    const fallen = if (broken) |age| calc.ease(age, 0, 0.3) else 0;
    for (sides, 0..) |s, side| {
        const foot = barrier.slope(-0.06).add(v(0, 0, 0.92 * s));
        const head = barrier.slope(lerp(1.08, 0.35, fallen)).add(v(0.3 * fallen, 0, 0.92 * s));
        wood.tube(4, foot, head, 0.075, 0.07, p.map.worn(side, 0.2));
        wood.tube(4, v(barrier.spread + 0.45, -0.05, 0.92 * s), barrier.slope(lerp(0.96, 0.2, fallen)).add(v(0, 0, 0.92 * s)), 0.065, 0.06, 0.8);
    }
    const boards = 3;
    const broad = 0.15;
    for (0..boards) |i| {
        const at = barrier.slope((number(i) + 0.62) / boards);
        const tilt = 0.1 * (p.map.noise(10 + i) - 0.5);
        for (sides, 0..) |s, half| {
            const fling = v(3.4 + 1.6 * p.map.noise(20 + 2 * i + half), 2 + number(i), 1.9 * s);
            const spin = if (broken) |age| @min(age, 0.6) * (4 + 3 * p.map.noise(30 + i)) * s else 0;
            const q = camp.turned(p, flung(broken, at.add(v(-0.1, 0.05, 0.56 * s)), fling, 0.06), spin, 0, barrier.lean);
            plank(camp.ink(q, .barrier_wood), v(0, tilt * s, -0.56), v(0, -tilt * s, 0.56), 0.035, broad, p.map.worn(40 + i, 0.2), 50 + i);
            const stripe = camp.ink(q, .barrier_paint);
            for ([_]f32{ -0.5, -0.12, 0.26 }) |z| {
                const low, const high = .{ -broad - 2 * tilt * s * z, broad - 2 * tilt * s * z };
                stripe.quad(v(-0.042, low, z), v(-0.042, low, z + 0.19), v(-0.042, high, z + 0.29), v(-0.042, high, z + 0.1), 1);
                stripe.quad(v(-0.042, high + 0.004, z + 0.1), v(-0.042, high + 0.004, z + 0.29), v(0.036, high + 0.004, z + 0.29), v(0.036, high + 0.004, z + 0.1), 1.1);
            }
        }
    }
}

fn splinters(p: Figure) void {
    const wood = camp.ink(p, .track_trestle);
    const iron = camp.ink(p, .track_rails);
    const half = Hazard.half_length.get(.gap);
    for (sides, 0..) |s, end| for (sides, 0..) |side, k| {
        const salt = 4 * end + k;
        const root = v(s * half, -0.05, side * gauge);
        const reach = 0.35 + 0.3 * p.map.noise(salt);
        for (0..3) |i| wood.spike(3, root.add(v(0, 0.05 * (number(i) - 1), 0.06 * (number(i) - 1))), root.add(v(-s * reach * (0.6 + 0.4 * p.map.noise(salt + i)), 0.1 * (number(i) - 1), 0.1 * (number(i) - 1))), 0.06, 1.25);
        iron.tube(4, v(s * half, 0.14, side * gauge), v(s * (half - 0.55), 0.14 + 0.3 * p.map.noise(salt + 9), side * (gauge + 0.14)), 0.05, 0.04, 1.1);
    };
}

fn cartFrame(c: minecart.Cart, course: *const Course, clock: f32, offset: f32) Frame {
    const rattle = 0.012;
    const at = c.at(course);
    const shake = rattle * @sin(7.3 * clock + offset) * @sin(11.9 * clock + 2 * offset);
    const turn = c.yaw(course);
    const derailed: f32 = if (c.derailed) |d| std.math.clamp(0.4 * d.aside, -0.5, 0.5) else 0;
    return .turned(at.add(v(0, shake, 0)), forward_yaw + turn, 0.055 * c.hop.rise, 1.4 * shake + 0.16 * turn + derailed);
}

pub const Stage = struct {
    const held_chunks = 6;
    const hazards_near = 16;
    const reach_back: f32 = 30;
    const reach_ahead: f32 = 48;

    chunks: [held_chunks]Chunk = @splat(.{}),
    live: paper.Mesh = .{},
    layout: ?u64 = null,
    at: V = calc.zero,
    travel: f32 = 0,
    shown: bool = false,
    lamps: std.BoundedArray(Lamp, 1 + Ride.max_riders + held_chunks * chunk_lamps + hazards_near) = .{},

    pub fn deinit(s: *Stage) void {
        for (&s.chunks) |*chunk| chunk.mesh.deinit();
        s.live.deinit();
    }

    pub fn prepare(s: *Stage, session: ?*const Session) !void {
        s.lamps.clear();
        const r = if (session) |riding| &riding.ride else {
            s.shown = false;
            return;
        };
        s.at = r.at;
        s.travel = r.cart.x;
        const layout = r.course.layout();
        if (s.layout != layout) {
            s.layout = layout;
            for (&s.chunks) |*chunk| chunk.index = null;
        }
        const first: i32 = @intFromFloat(@floor((s.travel - reach_back) / chunk_length));
        const last: i32 = @intFromFloat(@floor((s.travel + reach_ahead) / chunk_length));
        comptime std.debug.assert(held_chunks >= @as(usize, @intFromFloat(@ceil((reach_back + reach_ahead) / chunk_length))) + 1);
        var index = first;
        while (index <= last) : (index += 1) {
            const chunk = &s.chunks[@intCast(@mod(index, held_chunks))];
            if (chunk.index != index) try chunk.build(index, &r.course, @truncate(r.course.seed % 65521));
            for (chunk.lamps.constSlice()) |lamp| {
                var hung = lamp;
                hung.at = r.world(lamp.at.add(v(Chunk.from(index), 0, 0)));
                s.lamps.appendAssumeCapacity(hung);
            }
        }
        const mesh = s.live.start();
        const p = figure(mesh, r.world(calc.zero), 0, 0, 0, 5);
        for (r.course.switches.constSlice()) |each| if (s.near(each.at)) switchStand(p, each);
        for (r.course.hazards.constSlice(), 0..) |h, i| if (s.near(h.at)) {
            hazard(p, h, i + 1);
            const dying = if (h.broken) |age| 1 - calc.ease(age, 0, 0.35) else 1;
            const hung = flameIn(hazardHook(h.kind), cart_lamp).add(v(h.at, 0, minecart.laneZ(h.lane)));
            if (dying > 0) s.lamps.append(.{ .at = r.world(hung), .size = cart_lamp, .seed = @truncate(71 * i), .opacity = dying }) catch {};
        };
        s.addCart(mesh, r, r.cart, .{ .bandit = false, .travel = r.cart.x }, 1);
        s.addRiders(mesh, session.?);
        try mesh.upload();
        s.shown = true;
    }

    fn addRiders(s: *Stage, mesh: *paper.Mesh, session: *const Session) void {
        for (session.ride.riders.constSlice()) |rider| {
            s.addCart(mesh, &session.ride, rider.cart, .{ .bandit = true, .travel = rider.cart.x, .seed = 7 + rider.cart_seed }, session.riderShown(rider));
        }
    }

    fn reachesChunk(face: LampFace, x: f32) bool {
        const behind = if (face.direction.x > 0) 0 else face.far;
        const ahead = if (face.direction.x < 0) 0 else face.far;
        return x < face.origin.x + ahead + chunk_slack and x + chunk_length > face.origin.x - behind - chunk_slack;
    }

    fn near(s: *const Stage, x: f32) bool {
        return x > s.travel - reach_back and x < s.travel + reach_ahead;
    }

    fn addCart(s: *Stage, mesh: *paper.Mesh, r: *const Ride, c: minecart.Cart, look: CartLook, opacity: f32) void {
        if (opacity == 0) return;
        var frame = cartFrame(c, &r.course, r.clock, number(look.seed));
        frame.origin = r.world(frame.origin);
        const p = Figure{ .map = .{ .frame = frame, .seed = look.seed }, .mesh = mesh, .alpha = calc.toByte(opacity), .shadow_opacity = opacity };
        cart(p, look);
        s.lamps.appendAssumeCapacity(.{ .at = cartFlame(frame), .size = cart_lamp, .seed = @truncate(59 * look.seed), .opacity = opacity });
    }

    // With `lit`, only the chunks that lamp face can reach.
    pub fn draw(s: *const Stage, shader: rl.Shader, texture: u32, model_location: ?i32, lit: ?LampFace) void {
        if (!s.shown) return;
        const projection = paper.beginVertexArrays(shader, texture);
        defer paper.endVertexArrays();
        const transform = paper.ModelUniform.init(shader, projection, model_location);
        defer transform.reset();
        for (&s.chunks) |*chunk| {
            const index = chunk.index orelse continue;
            const x = Chunk.from(index) - s.travel;
            if (x > reach_ahead or x + chunk_length < -reach_back) continue;
            if (lit) |face| if (!reachesChunk(face, s.at.x + x)) continue;
            transform.put(rl.math.matrixTranslate(s.at.x + x, s.at.y, s.at.z));
            chunk.mesh.drawBound();
        }
        transform.put(rl.math.matrixIdentity());
        s.live.drawBound();
    }
};

pub const preview = struct {
    pub fn minecart(at: V, mesh: *paper.Mesh) void {
        cart(figure(mesh, at, 0.7, 0, 0, 3), .{ .bandit = true });
    }

    pub fn mine_track(at: V, mesh: *paper.Mesh) void {
        const p = figure(mesh, at, 0.4, 0, 0, 3);
        var course = Course{ .length = 100 };
        course.chasms.appendAssumeCapacity(.{ .from = 0.3, .to = 2.4 });
        rails(p, null, 0, .{ .lane = 1 }, -1.8, 1.4);
        ballast(p, &course, 0, 0, -1.8, -0.3);
        span(p, &course, 0, -0.3, 1.5, 1);
        for (0..5) |i| tie(p, v(tie_gap * (number(i) - 2), 0, 0), 0, 11 * i);
        buffer(p, 1, 1.45, 1);
    }

    pub fn track_switch(at: V, mesh: *paper.Mesh) void {
        const s = Switch{ .at = Switch.stand_lead, .from = 1, .to = 2, .thrown = true, .swing = 1 };
        switchStand(figure(mesh, at.add(v(0, 0, -s.stand().z)), 0, 0, 0, 3), s);
    }

    pub fn track_barrier(at: V, mesh: *paper.Mesh) void {
        barricade(figure(mesh, at, forward_yaw, 0, 0, 3), null);
    }

    pub fn rockfall(at: V, mesh: *paper.Mesh) void {
        fallenRocks(figure(mesh, at, 0, 0, 0, 3), null, 3);
    }

    pub fn mine_cavern(at: V, mesh: *paper.Mesh) void {
        const course = Course{ .length = 100 };
        const back = 6.2;
        const p = figure(mesh, at.add(v(0, 0, back)), 0, 0, 0, 3);
        const ground = Ground{ .course = &course, .seed = 3 };
        ground.emit(p, 0, .{ -2, 2 }, .{ -8, -3 });
        prop(p, 0, 3);
        lanternPost(p, v(0, 0, -post_out), 0);
    }
};

const testing = std.testing;

test "the floor stays level under every track" {
    const course = Course.lay(.{ .seed = 3 });
    const ground = Ground{ .course = &course, .seed = 3 };
    var x: f32 = 0;
    while (x < course.length) : (x += 0.5) {
        if (ground.chasm(x) > 0) continue;
        for (0..minecart.lanes) |lane| for ([_]f32{ 0, 1 }) |rough| {
            try testing.expect(@abs(ground.height(x, minecart.laneZ(@intCast(lane)), rough)) < rail_bottom);
        };
    }
}

test "a cart keeps its lamp and rattle when an earlier rider leaves" {
    var stage = Stage{};
    defer stage.deinit();
    var session = Session{ .ride = .init(calc.zero, .{ .seed = 3 }), .own_loadout = null };
    const riders = &session.ride.riders;
    for ([_]f32{ 3, 6 }, 0..) |x, i| try riders.append(.{ .cart = .{ .x = x, .route = .{ .lane = 0 } }, .speed = 0, .post = x, .cart_seed = @intCast(i) });
    stage.addRiders(stage.live.start(), &session);
    const lamp = stage.lamps.constSlice()[1];
    _ = riders.orderedRemove(0);
    stage.lamps.clear();
    stage.addRiders(stage.live.start(), &session);
    try testing.expectEqual(lamp, stage.lamps.constSlice()[0]);
}

test "a bandit cart fades its body, shadow and lamp together" {
    var stage = Stage{};
    defer stage.deinit();
    const ride = Ride.init(calc.zero, .{ .seed = 3 });
    for ([_]f32{ 0, 0.25, 1, 0.5, 0 }) |opacity| {
        stage.lamps.clear();
        stage.addCart(stage.live.start(), &ride, ride.cart, .{ .bandit = true }, opacity);
        try testing.expectEqual(opacity > 0, stage.live.vertices.items.len > 0);
        try testing.expectEqual(@intFromBool(opacity > 0), stage.lamps.len);
        for (stage.lamps.constSlice()) |lamp| try testing.expectEqual(opacity, lamp.opacity);
        for (stage.live.vertices.items) |vertex| {
            try testing.expectEqual(calc.toByte(opacity), vertex.c.a);
            try testing.expectEqual(paper.shadowAnchor(opacity), vertex.anchor);
        }
    }
}

test "leaving a ride removes its lights from the next scene" {
    var stage = Stage{ .shown = true };
    defer stage.deinit();
    stage.lamps.appendAssumeCapacity(.{ .at = calc.zero, .size = cart_lamp, .seed = 1 });
    try stage.prepare(null);
    try std.testing.expect(!stage.shown);
    try std.testing.expectEqual(0, stage.lamps.len);
}

test "a gap stays open when a chunk edge falls inside it" {
    var course = Course{ .length = 100 };
    const at = 10;
    course.hazards.appendAssumeCapacity(.{ .at = at, .lane = 1, .kind = .gap });
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]f32{ -1.3, -0.4, 0.5, 1.3 }) |offset| {
        const p = figure(mesh.start(), calc.zero, 0, 0, 0, 4);
        span(p, &course, 0, 4, at + offset, 1);
        span(p, &course, 0, at + offset, 16, 1);
        const cross_beam_top = -0.1;
        for (mesh.vertices.items) |vertex| {
            if (vertex.p.y > cross_beam_top) try testing.expect(@abs(vertex.p.x - at) >= Hazard.half_length.get(.gap) - 0.01);
        }
    }
}

test "a lamp face skips only the chunks with nothing in its reach" {
    const course = Course.lay(.{ .seed = 9 });
    const origin = v(37, 1.4, 2);
    const far = 9;
    var skipped: usize = 0;
    for (0..5) |i| {
        var chunk = Chunk{};
        defer chunk.mesh.deinit();
        chunk.fill(@intCast(i), &course, 9);
        const x = Chunk.from(@intCast(i));
        for ([_]V{ v(1, 0, 0), v(-1, 0, 0), v(0, 1, 0), v(0, -1, 0), v(0, 0, 1), v(0, 0, -1) }) |direction| {
            const face = LampFace{ .origin = origin, .direction = direction, .near = 0.05, .far = far };
            if (Stage.reachesChunk(face, x)) continue;
            skipped += 1;
            for (chunk.mesh.vertices.items) |vertex| try testing.expect(!face.sees(vertex.p.add(v(x, 0, 0)), 0));
        }
    }
    try testing.expect(skipped > 12);
}

test "every chunk of a course builds with finite geometry and lanterns" {
    const course = Course.lay(.{ .seed = 9 });
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    const ground = Ground{ .course = &course, .seed = 9 };
    const p = figure(mesh.start(), calc.zero, 0, 0, 0, 9);
    const chunks: i32 = @intFromFloat(@ceil(course.length / chunk_length));
    ground.emit(p, 0, .{ -chunk_cells, chunks * chunk_cells }, Ground.depths);
    track(p, &course, 0, course.length + 5);
    for (course.chasms.constSlice()) |c| trestle(p, &course, 0, c.from, c.to);
    for (course.switches.constSlice()) |s| switchStand(p, s);
    for (course.hazards.constSlice(), 0..) |h, i| {
        hazard(p, h, i);
        var broken = h;
        broken.broken = 0.4;
        hazard(p, broken, i);
    }
    try testing.expect(!mesh.out_of_memory and mesh.vertices.items.len > 0);
    for (mesh.vertices.items) |vertex| {
        try testing.expect(std.math.isFinite(vertex.p.x) and std.math.isFinite(vertex.p.y) and std.math.isFinite(vertex.p.z));
        try testing.expect(wardrobe.partAt(vertex.uv.x) != null);
    }
}

test "flung wreckage starts where it stood and comes to rest on the floor" {
    const from = v(1, 0.8, 0.2);
    const out = v(3, 2, 1);
    try testing.expectEqual(from, flung(null, from, out, 0.1));
    try testing.expectEqual(from, flung(0, from, out, 0.1));
    const rest = flung(4, from, out, 0.1);
    try testing.expectEqual(@as(f32, 0.1), rest.y);
    try testing.expectEqual(rest, flung(9, from, out, 0.1));
}
