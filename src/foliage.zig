const std = @import("std");
const placement = @import("placement.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const Vertex = @import("paper.zig").Vertex;
const grove = @import("grove.zig");
const render_target = @import("render_target.zig");
const trunks = @import("trunks.zig");
const V = rl.Vector3;
const v = V.init;
const vec = rl.math;

pub const max_treads = 24;
const wind_lean: f32 = 0.16;
const wind_heading: f32 = 0.6;
const wind_gust: f32 = 0.35;
const wind_rock: f32 = 0.6;
const wind_flutter: f32 = 0.3;
const calm_breeze: f32 = 1;
const storm_breeze: f32 = 2;
const tread_bend: f32 = 1.2;
const tread_travel: f32 = 0.65;
const tread_root: f32 = 0.12;
const tread_floor: f32 = 0.1;
const tread_core: f32 = 0.35;
const tread_height: f32 = 0.9;
const tread_part: f32 = 1.6;
const tread_drag: f32 = 0.6;

pub const glsl = std.fmt.comptimePrint("const int maxTreads = {d};\n", .{max_treads}) ++
    "const float windLean = " ++ render_target.glslFloat(wind_lean) ++
    ", windGust = " ++ render_target.glslFloat(wind_gust) ++
    ", windRock = " ++ render_target.glslFloat(wind_rock) ++
    ", windFlutter = " ++ render_target.glslFloat(wind_flutter) ++
    ", treadBend = " ++ render_target.glslFloat(tread_bend) ++
    ", treadTravel = " ++ render_target.glslFloat(tread_travel) ++
    ", treadRoot = " ++ render_target.glslFloat(tread_root) ++
    ", treadFloor = " ++ render_target.glslFloat(tread_floor) ++
    ", treadCore = " ++ render_target.glslFloat(tread_core) ++
    ", treadPart = " ++ render_target.glslFloat(tread_part) ++
    ", treadDrag = " ++ render_target.glslFloat(tread_drag) ++
    ", treadHeight = " ++ render_target.glslFloat(tread_height) ++ ";\n" ++
    "const vec2 windHeading = vec2(" ++ render_target.glslFloat(@cos(wind_heading)) ++ ", " ++ render_target.glslFloat(@sin(wind_heading)) ++ ");\n" ++
    @embedFile("foliage_motion.glsl");

const wind_travel: f32 = storm_breeze * wind_lean * @sqrt(1 + wind_flutter * wind_flutter);
const bend_travel: f32 = 2 * @sin(tread_bend / 2);

// The farthest a point can move, for culling.
pub fn travel(vertex: *const Vertex) f32 {
    const radius = vec.vector3Length(unpackStem(vertex.stem));
    return wind_travel * vertex.arm + @min(tread_travel, bend_travel * radius);
}

// Root-relative offset. Tree leaves omit it and respond only to wind.
pub fn stemFrom(root: V, p: V) [3]f16 {
    return packStem(v(p.x - root.x, p.y - root.y, p.z - root.z));
}

pub fn packStem(d: V) [3]f16 {
    return .{ @floatCast(d.x), @floatCast(d.y), @floatCast(d.z) };
}

pub fn unpackStem(stem: [3]f16) V {
    return v(stem[0], stem[1], stem[2]);
}

pub fn breeze(outdoors: bool, overcast: f32) f32 {
    return if (outdoors) std.math.lerp(calm_breeze, storm_breeze, overcast) else 0;
}

const limb_give: f32 = 0.3;
const leaf_give: f32 = 0.35;

pub const Flex = struct {
    root: V,
    hold: f32 = 0,
    span: f32,
    give: f32,

    pub fn limb(l: *const trunks.Limb, hold: f32) Flex {
        const root = l.nodes[0].p;
        return .{ .root = root, .hold = hold, .span = vec.vector3Distance(root, l.tip()), .give = limb_give };
    }

    pub fn leaves(at: V, hold: f32, size: f32) Flex {
        return .{ .root = at, .hold = hold, .span = size, .give = leaf_give };
    }

    pub fn arm(f: Flex, p: V) f32 {
        const distance = vec.vector3Distance(f.root, p);
        return f.hold + f.give * distance * @min(1, distance / f.span);
    }

    pub fn apply(f: Flex, vertices: []Vertex) void {
        for (vertices) |*vertex| vertex.arm = f.arm(vertex.p);
    }
};

pub fn standingArm(local: V, scale: f32) f32 {
    return scale * @max(0, local.y);
}

test "footstep travel is capped independently of wind in the culling bounds" {
    for ([_]f32{ 0, 0.25, 1.5, 6 }) |height| {
        const tip = Vertex{ .p = v(0, height, 0), .c = .white, .uv = .{ .x = 0, .y = 0 }, .arm = height, .stem = .{ 0, @floatCast(height), 0 } };
        const fold = travel(&tip) - wind_travel * height;
        const expected = if (height < 1) bend_travel * height else tread_travel;
        try std.testing.expectApproxEqAbs(expected, fold, 0.000001);
    }
}

test "trees sway as far at every scale" {
    var reach: [3]f32 = undefined;
    for (&reach, [_]f32{ 0.6, 1, 2.2 }) |*most, scale| {
        most.* = try grove.treeArm(.{ .kind = .tree, .x = 0, .z = 0, .seed = 9, .scale = scale });
        try std.testing.expect(most.* > 0);
    }
    try std.testing.expectEqual(reach[0], reach[1]);
    try std.testing.expectEqual(reach[1], reach[2]);
}

test "plants flex from a still base, hard scenery stays rigid and nothing bends through its floor" {
    for (std.enums.values(placement.Kind)) |kind| {
        if (!grove.baked(kind) or kind.ruin()) continue;
        for (0..12) |seed| {
            const batch = try grove.localBatch(.{ .kind = kind, .x = 0, .z = 0, .seed = seed }, .{}, .{});
            defer batch.deinit();
            var most: f32 = 0;
            for (batch.items) |part| {
                for (batch.vertices[part.first..][0..part.count]) |vertex| {
                    if (kind == .great_twinned_toad) {
                        try std.testing.expect(vertex.arm <= 0);
                        if (vertex.p.y <= arena.floor_y + 0.001) try std.testing.expectEqual(@as(f32, 0), vertex.arm);
                    } else try std.testing.expect(vertex.arm >= 0);
                    if (part.joint == .segment) try std.testing.expectEqual(@as(f32, 0), vertex.arm);
                    most = @max(most, vertex.arm);
                }
            }
            try std.testing.expectEqual(supple(kind), most > 0);
            if (!supple(kind) or kind.trunked()) {
                for (batch.vertices) |vertex| {
                    if (vertex.arm >= 0) try std.testing.expectEqual([3]f16{ 0, 0, 0 }, vertex.stem);
                }
                continue;
            }
            const root_limit: f32 = switch (kind) {
                .mushroom_cluster => @import("mushroom.zig").cluster_spread + 0.001,
                .puffballs => @import("mushroom.zig").puffball_spread + 0.001,
                else => 0.15,
            };
            for (batch.vertices) |vertex| {
                try std.testing.expectApproxEqAbs(vertex.arm, @max(0, vertex.stem[1]), 0.001);
                try std.testing.expectApproxEqAbs(@max(0, vertex.p.y - arena.floor_y), vertex.arm, 0.0001);
                const root = [2]f32{ vertex.p.x - vertex.stem[0], vertex.p.z - vertex.stem[2] };
                try std.testing.expect(@sqrt(root[0] * root[0] + root[1] * root[1]) < root_limit);
            }
        }
    }
}

pub fn supple(kind: placement.Kind) bool {
    return kind.trunked() or kind.tuft() or switch (kind) {
        .tall_grass, .cattails, .flowers, .mushroom_cluster, .puffballs => true,
        else => false,
    };
}
