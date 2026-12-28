const std = @import("std");
const rl = @import("raylib");
const relief = @import("relief.zig");
const render_target = @import("render_target.zig");
const V = rl.Vector3;
const v = V.init;
const vec = rl.math;

pub const LampFace = struct {
    origin: V,
    direction: V,
    near: f32,
    far: f32,

    pub fn sees(face: LampFace, center: V, radius: f32) bool {
        const delta = rl.math.vector3Subtract(center, face.origin);
        const depth = rl.math.vector3DotProduct(delta, face.direction);
        if (depth + radius < face.near or depth - radius > face.far) return false;
        const side = rl.math.vector3Subtract(delta, rl.math.vector3Scale(face.direction, depth));
        return @max(@abs(side.x), @abs(side.y), @abs(side.z)) <= depth + std.math.sqrt2 * radius;
    }
};

const Ortho = render_target.OrthoProjection;

const Perspective = struct {
    planes: [4]rl.Vector4,

    pub fn init(m: rl.Matrix) Perspective {
        const row = rl.Vector4.init;
        const x = row(m.m0, m.m4, m.m8, m.m12);
        const y = row(m.m1, m.m5, m.m9, m.m13);
        const w = row(m.m3, m.m7, m.m11, m.m15);
        var result = Perspective{ .planes = .{ w.add(x), w.subtract(x), w.add(y), w.subtract(y) } };
        for (&result.planes) |*plane| {
            const length = vec.vector3Length(v(plane.x, plane.y, plane.z));
            plane.* = plane.scale(1 / length);
        }
        return result;
    }

    fn seesSphere(projection: *const Perspective, center: V, radius: f32) bool {
        for (projection.planes) |plane| {
            if (vec.vector3DotProduct(v(plane.x, plane.y, plane.z), center) + plane.w < -radius) return false;
        }
        return true;
    }
};

pub const View = union(enum) {
    all,
    ortho: Ortho,
    perspective: Perspective,
    lamp: LampFace,

    pub fn of(orthographic: bool, view_projection: rl.Matrix) View {
        return if (orthographic) .{ .ortho = .init(view_projection) } else .{ .perspective = .init(view_projection) };
    }

    pub fn seesSphere(view: *const View, center: V, radius: f32) bool {
        return switch (view.*) {
            .all => true,
            .ortho => |*projection| Ortho.seesSphere(projection, center, radius),
            .perspective => |*projection| projection.seesSphere(center, radius),
            .lamp => |face| face.sees(center, radius),
        };
    }

    pub fn seesRaised(view: *const View, center: V, radius: f32) bool {
        return switch (view.*) {
            .ortho => |*projection| projection.raised(projection.sphere(center, radius)).reaches(projection.low, projection.high),
            .perspective => view.seesSphere(center, radius + relief.highest),
            .all, .lamp => view.seesSphere(center, radius),
        };
    }
};
