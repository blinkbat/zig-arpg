const rl = @import("raylib");
const editor = @import("editor.zig");
const Orbit = editor.Orbit;
const editor_input = @import("editor_input.zig");
const V = rl.Vector3;
const v = V.init;
const Input = editor_input.Input;

pub fn frameAt(x: f32, z: f32, mouse: rl.Vector2) Input {
    return .{ .camera = (Orbit{}).camera(), .ray = downAt(x, z), .mouse = mouse, .dt = @import("driver.zig").frame_dt };
}

pub fn downAt(x: f32, z: f32) rl.Ray {
    return .{ .position = v(x, 10, z), .direction = v(0, -1, 0) };
}
