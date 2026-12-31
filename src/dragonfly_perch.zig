const std = @import("std");
const rl = @import("raylib");
const arena_props = @import("arena_props.zig");
const calc = @import("calc.zig");
const foliage = @import("foliage.zig");
const placement = @import("placement.zig");
const Placing = @import("placing.zig").Placing;
const scenery = @import("scenery.zig");
const terrain = @import("terrain.zig");
const wardrobe = @import("wardrobe.zig");
const V = rl.Vector3;
const v = V.init;

pub const wing_length: f32 = 0.31;

pub const Perch = struct {
    ground: V,
    pos: V,
    lift: f32 = 0,
    yaw: f32 = 0,
    scale: f32 = 1,
    seed: u64 = 0,
    time: placement.SpawnTime = .day,
    fitting: wardrobe.Fitting = .{},
    reed_gap: f32 = std.math.inf(f32),
    // How far the reed below carries it in the wind.
    sway: f32 = 0,

    pub fn of(p: placement.Placement, ground: *const terrain.Ground, fitting: wardrobe.Fitting) Perch {
        var prng = p.prng();
        const at = arena_props.footOf(ground.seat(p));
        return .{ .ground = at, .pos = at, .lift = p.lift, .yaw = p.yawRadians(), .scale = p.scale, .seed = prng.random().int(u64), .time = p.spawnTime(), .fitting = fitting };
    }

    pub fn release(perch: *Perch) void {
        perch.pos = perch.ground;
        perch.reed_gap = std.math.inf(f32);
        perch.sway = 0;
    }

    pub fn offer(perch: *Perch, reed: *const placement.Placement, ground: *const terrain.Ground) void {
        const gap = calc.distXZ(perch.ground, v(reed.x, 0, reed.z));
        if (gap >= perch.reed_gap or gap > scenery.extents(reed.kind).reach * reed.scale + wing_length * perch.scale) return;
        const pose = Placing.of(ground.seat(reed.*));
        const top = reedTop(reed);
        perch.reed_gap = gap;
        perch.pos = pose.apply(top).add(v(0, perch.lift, 0));
        perch.sway = foliage.standingArm(top, pose.scale);
    }
};

pub fn isReed(kind: placement.Kind) bool {
    return kind == .cattails;
}

// Rests each perch on the nearest cattail its wings reach.
pub fn settle(perches: []Perch, placements: []const placement.Placement, ground: *const terrain.Ground) void {
    settleOn(perches, .all(placements), ground);
}

// `reeds` must include every cattail.
pub fn settleOn(perches: []Perch, reeds: placement.Some, ground: *const terrain.Ground) void {
    if (perches.len == 0) return;
    for (perches) |*perch| perch.release();
    for (0..reeds.count()) |n| {
        const p = reeds.get(n);
        if (isReed(p.kind)) for (perches) |*perch| perch.offer(p, ground);
    }
}

const Heads = struct {
    top: V = calc.zero,

    pub fn face(s: *Heads, part: wardrobe.Part, a: V, b: V, c: V, _: rl.Color) void {
        if (part != .cattail_heads) return;
        for ([_]V{ a, b, c }) |p| if (p.y > s.top.y) {
            s.top = p;
        };
    }
};

fn reedTop(p: *const placement.Placement) V {
    var heads = Heads{};
    scenery.build(p.kind, p.seed, false, .{}, &heads);
    return heads.top;
}

test "a dragonfly placed on cattails rests on the seed head and one placed clear of them stays put" {
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    var map = @import("world.zig").World{};
    defer map.deinit();
    ground.build(&map);
    for (0..16) |seed| {
        const plain = placement.Placement{ .kind = .cattails, .x = 0, .z = 0, .seed = seed };
        const top = reedTop(&plain);
        try std.testing.expect(top.y > 0.9 and top.y < scenery.extents(.cattails).height);
        var reed = plain;
        reed.x = 4;
        reed.z = -3;
        reed.yaw = 130;
        reed.scale = 1.2;
        reed.lift = 1;
        var perches = [_]Perch{
            .of(.{ .kind = .dragonfly, .x = 4.2, .z = -3 }, ground, .{}),
            .of(.{ .kind = .dragonfly, .x = 4.2, .z = -3, .lift = -0.3 }, ground, .{}),
            .of(.{ .kind = .dragonfly, .x = 8, .z = -3, .lift = 0.5 }, ground, .{}),
        };
        const far = perches[2];
        settle(&perches, &.{ reed, .{ .kind = .cattails, .x = 3.8, .z = -3, .seed = seed } }, ground);
        try std.testing.expectApproxEqAbs(arena_props.floor_y + 1 + 1.2 * top.y, perches[0].pos.y, 1e-4);
        try std.testing.expectApproxEqAbs(1.2 * @sqrt(top.x * top.x + top.z * top.z), calc.distXZ(perches[0].pos, v(4, 0, -3)), 1e-4);
        try std.testing.expectApproxEqAbs(1.2 * top.y, perches[0].sway, 1e-4);
        try std.testing.expectApproxEqAbs(perches[0].pos.y - 0.3, perches[1].pos.y, 1e-4);
        try std.testing.expectEqualDeep(far, perches[2]);
        try std.testing.expectApproxEqAbs(arena_props.floor_y + 0.5, far.pos.y, 1e-4);
        reed.lean = placement.max_lean;
        settle(&perches, &.{reed}, ground);
        const arm = foliage.standingArm(top, reed.scale);
        try std.testing.expectEqual(arm, perches[0].sway);
        try std.testing.expectEqual(arm, perches[1].sway);
        settle(&perches, &.{}, ground);
        try std.testing.expectEqual(perches[0].ground, perches[0].pos);
        try std.testing.expectEqual(0, perches[0].sway);
    }
}
