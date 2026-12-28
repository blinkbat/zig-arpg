const rl = @import("raylib");
const placement = @import("placement.zig");
const masonry = @import("masonry.zig");
const trunks = @import("trunks.zig");
const V = rl.Vector3;
const v = V.init;
const vec = rl.math;

pub const Placing = struct {
    x: f32,
    z: f32,
    scale: f32,
    turn: masonry.Turn,
    lean: trunks.Lean,
    lift: f32,

    pub fn of(p: placement.Placement) Placing {
        return .{
            .x = p.x,
            .z = p.z,
            .scale = if (p.kind.resizable()) p.scale else 1,
            .turn = .of(p.yaw),
            .lean = .degrees(p.lean, p.lean_dir),
            .lift = p.lift,
        };
    }

    // `local` is relative to the foot, with y measured from the floor.
    pub fn apply(pl: Placing, local: V) V {
        const offset = pl.lean.afterTurn(pl.turn, vec.vector3Scale(local, pl.scale));
        return vec.vector3Add(v(pl.x, masonry.floor_y + pl.lift, pl.z), offset);
    }
};
