const std = @import("std");
const rl = @import("raylib");
const lighting_map = @import("lighting_map.zig");
const paper = @import("paper.zig");
const vision = @import("vision.zig");
const lighting_shaders = @import("lighting_shaders.zig");
const v = V.init;
const V = rl.Vector3;
const fire_range = lighting_map.fire_range;

pub const sun_size = 2048;
pub const sun_near = 0.1;
pub const sun_distance = 40.0;
pub const sun_far = 2 * sun_distance;
pub const sun_extent = 46.0;
pub const sun_reach = @sqrt(sun_distance * sun_distance + 0.5 * sun_extent * sun_extent) + sun_snap;
pub const lamp_near = 0.24;
const lamp_margin = 0.5;
pub const lamp_far = lampReach(vision.brightest_scale);

pub fn lampReach(scale: f32) f32 {
    return fire_range * scale + lamp_margin;
}

pub const Air = struct {
    direction: V,
    direct: V,
    ambient: V,
    mist: V,
    day: f32,

    pub fn underClouds(air: Air, cover: f32) Air {
        if (cover == 0) return air;
        const weight = cover * std.math.lerp(0.48, 1, air.day);
        const white = v(1, 1, 1);
        const lerp = rl.math.vector3Lerp;
        const multiply = rl.math.vector3Multiply;
        var shaded = air;
        shaded.direct = multiply(air.direct, lerp(white, v(0.25, 0.30, 0.40), weight));
        shaded.ambient = multiply(air.ambient, lerp(white, v(0.46, 0.56, 0.67), weight));
        shaded.mist = multiply(air.mist, lerp(white, v(0.54, 0.66, 0.79), weight));
        return shaded;
    }
};

pub fn environment(phase: f32) Air {
    const orbit = phase * std.math.tau;
    const elevation = vision.sunElevation(phase);
    const day = vision.daylight(elevation);
    const twilight = (1.0 - @abs(elevation)) * (1.0 - @abs(elevation));
    const evening = 0.5 - 0.5 * @cos(orbit);
    const above = if (elevation >= 0) @as(f32, 1) else -1;
    const horizon = std.math.clamp(@abs(elevation) * 5, 0, 1);
    const direction = rl.math.vector3Normalize(v(-0.86 * @cos(orbit - 0.74) * above, 0.18 + 0.60 * @abs(elevation), 0.46 * above));
    const low_sun = rl.math.vector3Lerp(v(1.28, 0.78, 0.36), v(1.04, 0.74, 1.12), evening);
    const key = rl.math.vector3Lerp(v(0.32, 0.42, 0.68), rl.math.vector3Lerp(v(1.28, 1.12, 0.90), low_sun, twilight), day);
    const air = rl.math.vector3Lerp(v(0.088, 0.129, 0.199), v(0.32, 0.39, 0.40), day);
    const haze = rl.math.vector3Lerp(v(0.46, 0.35, 0.26), v(0.39, 0.31, 0.46), evening);
    const ambient = rl.math.vector3Lerp(v(0.075, 0.115, 0.186), v(0.35, 0.42, 0.50), day);
    return .{
        .direction = direction,
        .direct = rl.math.vector3Scale(key, horizon * 1.24),
        .ambient = rl.math.vector3Lerp(ambient, haze, 0.14 * twilight),
        .mist = rl.math.vector3Lerp(air, haze, 0.62 * twilight),
        .day = day,
    };
}

// Snap to whole shadow texels to stabilize edges and reuse casters across short pans.
const sun_snap_texels = 89;
const sun_snap: f32 = sun_snap_texels * sun_extent / @as(f32, sun_size);
pub const sun_steps = 8192;
pub fn sunBasis(direction: V) paper.Basis {
    return paper.basis(direction, v(0, 1, 0), null);
}

pub fn sunTarget(direction: V, focus: V) V {
    const frame = sunBasis(direction);
    const right = frame.x;
    const up = frame.y;
    const step = sun_snap;
    const x = @round(rl.math.vector3DotProduct(focus, right) / step) * step;
    const y = @round(rl.math.vector3DotProduct(focus, up) / step) * step;
    const depth = @round(rl.math.vector3DotProduct(focus, direction) / step) * step;
    return rl.math.vector3Add(rl.math.vector3Add(rl.math.vector3Scale(right, x), rl.math.vector3Scale(up, y)), rl.math.vector3Scale(direction, depth));
}

// Largest-axis cube selection requires 90° faces.
pub const lamp_fov = std.math.pi / 2.0;

pub fn lampProjection() rl.Matrix {
    return rl.math.matrixPerspective(lamp_fov, 1, lamp_near, lamp_far);
}

pub fn lampReaches(lamp: V, reach: f32, pos: V, radius: f32) bool {
    const delta = pos.subtract(lamp);
    return @max(@abs(delta.x), @abs(delta.y), @abs(delta.z)) <= reach + radius;
}

test "every point inside the sun's shadow box lies within its reach of the focus" {
    const focus = v(37.3, 1.2, -58.9);
    for (0..24) |hour| {
        const direction = environment(@as(f32, @floatFromInt(hour)) / 24).direction;
        const target = sunTarget(direction, focus);
        const frame = sunBasis(direction);
        for ([_]f32{ -1, 1 }) |x| for ([_]f32{ -1, 1 }) |y| for ([_]f32{ -1, 1 }) |z| {
            const corner = target.add(frame.x.scale(x * sun_extent / 2)).add(frame.y.scale(y * sun_extent / 2)).add(direction.scale(z * sun_distance));
            try std.testing.expect(corner.distance(focus) <= sun_reach);
        };
    }
}

test "day and night wrap at dawn and the horizon handoff fades the directional source" {
    const day = environment(vision.noon);
    const night = environment(vision.midnight);
    try std.testing.expect(day.direct.x > night.direct.x and day.ambient.x > night.ambient.x);
    try std.testing.expect(day.direction.y > 0 and night.direction.y > 0);
    try std.testing.expect(environment(0).direct.x == 0);
    try std.testing.expectApproxEqAbs(environment(0).mist.y, environment(1).mist.y, 0.0001);
}

test "horizon mist shifts from amber at sunrise to violet at sunset" {
    const sunrise = environment(0).mist;
    const sunset = environment(0.5).mist;
    try std.testing.expect(sunrise.x > sunrise.y and sunrise.y > sunrise.z);
    try std.testing.expect(sunset.z > sunset.x and sunset.x > sunset.y);
}

test "each lantern atlas view maps receiver distance to the depth used for comparison" {
    const projection = lampProjection();
    const center = v(3.1, 1.26, -2.7);
    for (lighting_shaders.cube_faces) |face| {
        const view = rl.math.matrixLookAt(center, rl.math.vector3Add(center, face.direction), face.up);
        const vp = rl.math.matrixMultiply(view, projection);
        for ([_]f32{ 0.26, 1.0, fire_range, fire_range * vision.brightest_scale }) |distance| {
            const p = paper.along(center, face.direction, distance);
            const clip = rl.math.quaternionTransform(.{ .x = p.x, .y = p.y, .z = p.z, .w = 1.0 }, vp);
            try std.testing.expectApproxEqAbs(@as(f32, 0), clip.x / clip.w, 0.00001);
            try std.testing.expectApproxEqAbs(@as(f32, 0), clip.y / clip.w, 0.00001);
            const depth = lamp_far / (lamp_far - lamp_near) * (1.0 - lamp_near / distance);
            try std.testing.expectApproxEqAbs(depth, 0.5 * (clip.z / clip.w + 1), 0.00001);
        }
    }
}
