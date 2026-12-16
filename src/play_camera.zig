const rl = @import("raylib");

const V = rl.Vector3;

pub const offset = V.init(0, 17.05, 15.35);
pub const height: f32 = 12.32;
const width: f32 = 14.036;
pub const focus_y: f32 = 0.9;

pub fn at(target: V, fovy: f32) rl.Camera3D {
    return .{ .position = rl.math.vector3Add(target, offset), .target = target, .up = V.init(0, 1, 0), .projection = .orthographic, .fovy = fovy };
}

pub fn viewHeight(aspect: f32) f32 {
    return @max(height, width / aspect);
}
