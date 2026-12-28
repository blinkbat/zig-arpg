const calc = @import("calc.zig");
const rl = @import("raylib");
const game = @import("game.zig");
const arena = @import("arena.zig");
const V = rl.Vector3;
const vision = @import("vision.zig");
const TerrainFade = vision.TerrainFade;

pub fn selfLitOpacity(g: *const game.Game, at: V, opacity: f32, fade: ?*const TerrainFade, area: *arena.Arena) f32 {
    if (opacity == 0) return 0;
    const seen = visibleOpacity(g, at, opacity, fade, area);
    if (seen == opacity) return opacity;
    return @max(seen, opacity * g.glowSeen(at, area));
}

pub fn visibleOpacity(g: *const game.Game, at: V, opacity: f32, fade: ?*const TerrainFade, area: *arena.Arena) f32 {
    return if (opacity == 0) 0 else opacity * g.vision.renderOpacity(g.pos, at, fade, area);
}

pub const ShownFire = struct { index: usize, shown: f32 };

pub const ShownBlast = struct {
    at: V,
    ground: f32,
    spent: f32,
    seed: u64,
    shown: f32,

    pub const capacity = arena.max_props;

    pub fn power(b: ShownBlast) f32 {
        return calc.ease(b.spent, 0, 0.09) * (1 - calc.ease(b.spent, 0.25, 1));
    }
};
