const area_map = @import("areas.zig");
const rl = @import("raylib");
const editor = @import("editor.zig");
const Editor = editor.Editor;
const controls = @import("controls.zig");
const V = rl.Vector3;
const draggedFrom = controls.draggedFrom;

const grip_reach = 0.015;

pub const GripDrag = struct {
    from: area_map.Point,
    grab: area_map.Point,
    press: rl.Vector2,
    moving: bool = false,

    pub fn target(d: *GripDrag, mouse: rl.Vector2, cursor: ?V) ?area_map.Point {
        if (draggedFrom(d.press, mouse)) d.moving = true;
        if (!d.moving) return null;
        const c = cursor orelse return null;
        return .{ d.from[0] + (c.x - d.grab[0]), d.from[1] + (c.z - d.grab[1]) };
    }
};

pub fn borderReach(e: *const Editor) f32 {
    return zoomedReach(e, grip_reach);
}

pub fn zoomedReach(e: *const Editor, per_distance: f32) f32 {
    return @max(0.2, e.orbit.dist * per_distance);
}
