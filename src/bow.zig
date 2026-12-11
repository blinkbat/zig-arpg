const rl = @import("raylib");
const paper = @import("paper.zig");
const V = rl.Vector3;
const v = V.init;

pub const hand = v(-0.26, 1.12, 0.50);
pub const shelf: f32 = 0.068;
pub const arrow_length: f32 = 0.73;
pub const rest_pull: f32 = 0.14;

pub fn shelfAt(grip: V) V {
    return grip.add(v(0, shelf, 0));
}

pub fn nockAt(shelf_pos: V, direction: V, pull: f32) V {
    return shelf_pos.subtract(direction.scale(pull));
}

pub fn arrow(p: anytype, tip: V, dir: V, length: f32) void {
    const tail = tip.subtract(dir.scale(length));
    const neck = tip.subtract(dir.scale(length * 0.19));
    const frame = paper.basis(dir, v(0, 1, 0), 0.9);
    paper.rod(p, 4, tail, neck, 0.013, 0.013, 0xa27649);
    const head = paper.section(4, neck, frame.x, frame.y, 0.034, 0.034);
    paper.fan(p, tip, &head, 0xdce5db);
    for ([_]V{ frame.x, frame.y }) |axis| {
        const front = tail.add(dir.scale(length * 0.26));
        const plume = tail.add(dir.scale(length * 0.06));
        for ([_]f32{ -1, 1 }) |side| {
            const edge = plume.add(axis.scale(side * 0.043));
            p.tri(tail, edge, front, 0xd1a975);
            p.tri(tail, front, edge, 0xd1a975);
        }
    }
}
