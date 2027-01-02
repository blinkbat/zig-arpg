const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const placement = @import("placement.zig");
const scamper = @import("scamper.zig");
const wardrobe = @import("wardrobe.zig");
const tick = @import("sim_time.zig").tick;
const V = rl.Vector3;
const v = V.init;
const lerp = std.math.lerp;
const fur = wardrobe.Part.squirrel_fur.pigment();
const cream = wardrobe.Part.squirrel_belly.pigment();
const eye = 0x2a1a20;

pub const habits = scamper.Habits{
    .notice_range = 3.6,
    .calm_range = 8.5,
    .flee_speed = 5.3,
    .dart_speed = 1.9,
    .leash = 2.4,
    .turn_rate = 13,
    .stride_length = 0.62,
    .pause_time = .{ 1.1, 3.6 },
    .dart_time = .{ 0.2, 0.6 },
    .zig_time = .{ 0.18, 0.4 },
    .zig_swerve = 0.65,
};
const sit_rate: f32 = 2.8;
const drop_rate: f32 = 8;

pub const Squirrel = struct {
    run: scamper.Scamper(habits),
    sit: f32 = 0,

    pub fn spawn(p: placement.Placement, fitting: wardrobe.Fitting) Squirrel {
        return .{ .run = .spawn(p, fitting), .sit = 1 };
    }

    pub fn update(s: *Squirrel, player: V, dt: f32, area: *arena.Arena) void {
        s.run.update(player, dt, area);
        s.sit = calc.approach(s.sit, if (s.run.state == .pause) 1 else 0, drop_rate * dt, sit_rate * dt);
    }

    pub fn pose(s: *const Squirrel, time: f32) Pose {
        const r = &s.run;
        const t = time + r.phase;
        return .{
            .pos = r.pos,
            .yaw = r.yaw,
            .scale = r.scale,
            .shade = r.shade,
            .warmth = r.warmth,
            .stride = r.stride,
            .gait = r.gait(),
            .stretch = r.stretch(),
            .sit = calc.ease(s.sit, 0, 1),
            .nibble = @max(0, @sin(t * 1.1)) * @sin(t * 21),
            .flick = @max(0, @sin(t * 0.9 + 2)) * @sin(t * 9),
            .glance = 0.5 * @sin(t * 0.7) * @abs(@sin(t * 0.7)),
            .fitting = r.fitting,
        };
    }
};

pub const Pose = struct {
    pos: V,
    yaw: f32,
    scale: f32 = 1,
    shade: f32 = 1,
    warmth: f32 = 0,
    stride: f32 = 0,
    gait: f32 = 0,
    stretch: f32 = 0,
    sit: f32 = 0,
    nibble: f32 = 0,
    flick: f32 = 0,
    glance: f32 = 0,
    shadow_opacity: f32 = 1,
    fitting: wardrobe.Fitting = .{},

    pub const layout = .squirrels;

    const Pen = paper.Figure(paper.Critter);
    const oval = paper.oval;

    const TailJoint = struct { run: [2]f32, sit: [2]f32, radius: f32 };
    const tail = [_]TailJoint{
        .{ .run = .{ 0, 0 }, .sit = .{ 0, 0 }, .radius = 0.028 },
        .{ .run = .{ 0.03, -0.075 }, .sit = .{ 0.035, -0.07 }, .radius = 0.056 },
        .{ .run = .{ 0.055, -0.16 }, .sit = .{ 0.13, -0.105 }, .radius = 0.074 },
        .{ .run = .{ 0.06, -0.25 }, .sit = .{ 0.235, -0.085 }, .radius = 0.078 },
        .{ .run = .{ 0.045, -0.33 }, .sit = .{ 0.325, -0.105 }, .radius = 0.06 },
        .{ .run = .{ 0.02, -0.4 }, .sit = .{ 0.345, -0.18 }, .radius = 0.012 },
    };

    pub fn append(s: Pose, mesh: *paper.Mesh) void {
        const p = Pen{ .mesh = mesh, .map = .{ .pos = s.pos, .scale = s.scale, .turn = .of(s.yaw) }, .fitting = s.fitting, .shadow_opacity = s.shadow_opacity };
        const coat = p.painted(.squirrel_fur);
        const bib = p.painted(.squirrel_belly);
        const hair = paper.tempered(fur, s.shade, s.warmth);
        const pale = paper.tempered(cream, s.shade, s.warmth);
        const cycle = s.stride * std.math.tau;
        const leap = (0.03 + 0.035 * s.stretch) * s.gait * @max(0, @sin(cycle));
        const gather = s.gait * @cos(cycle);
        const rock = 0.026 * s.gait * @cos(cycle);
        const hip = v(0, lerp(0.108 + leap - rock, 0.088, s.sit), lerp(-0.07 + 0.016 * gather, -0.045, s.sit));
        const chest = v(0, lerp(0.1 + leap + rock, 0.205, s.sit), lerp(0.072 - 0.016 * gather + 0.02 * s.stretch, 0.004, s.sit));
        const spine = chest.subtract(hip).normalize();
        const belly = v(0, -spine.z, spine.y);

        oval(coat, hip, v(0.074, 0.076, 0.082), hair);
        coat.rod(hip, chest, 0.07, 0.054, hair);
        oval(coat, chest, v(0.056, 0.056, 0.062), hair);
        bib.rod(hip.add(belly.scale(0.026)), chest.add(belly.scale(0.022)), 0.056, 0.044, pale);

        const skull = chest.add(v(0, lerp(0.05, 0.082, s.sit), lerp(0.07, 0.03, s.sit)));
        const face = calc.frame(s.sit * s.glance, 0);
        const head = paper.Frame{ .origin = skull, .x = face.right, .y = face.up, .z = face.forward };
        oval(coat, skull, v(0.052, 0.05, 0.053), hair);
        const nose = head.point(v(0, -0.018 + 0.003 * s.nibble, 0.06));
        bib.rod(head.point(v(0, -0.016, 0.02)), nose, 0.034, 0.016, pale);
        p.rod(nose, head.point(v(0, -0.015, 0.068)), 0.01, 0.005, eye);
        for ([_]f32{ -1, 1 }) |side| {
            oval(p, head.point(v(side * 0.042, 0.01, 0.026)), v(0.012, 0.014, 0.014), eye);
            coat.rod(head.point(v(side * 0.026, 0.03, -0.01)), head.point(v(side * 0.036, 0.082, -0.02)), 0.018, 0.003, paper.tintHex(hair, 0.82));

            const lead = cycle + 0.35 * side;
            const shoulder = chest.add(v(side * 0.04, -0.02, 0.012));
            const reach = v(side * 0.034, 0.01 + leap + 0.03 * s.gait * @max(0, @sin(lead)), 0.084 + 0.085 * s.gait * @cos(lead));
            const held = head.point(v(side * 0.014, -0.054 + 0.006 * s.nibble, 0.058));
            const paw = reach.lerp(held, s.sit);
            const elbow = shoulder.lerp(paw, 0.5).add(v(side * 0.012, -0.012, -0.014));
            coat.rod(shoulder, elbow, 0.021, 0.015, hair);
            coat.rod(elbow, paw, 0.014, 0.01, paper.tintHex(hair, 0.86));

            const kick = lead + 0.8 * std.math.pi;
            const haunch = hip.add(v(side * 0.05, -0.018, 0.014));
            const stance = v(side * 0.056, 0.01 + leap + 0.03 * s.gait * @max(0, @sin(kick)), -0.05 + 0.09 * s.gait * @cos(kick));
            const foot = stance.lerp(v(side * 0.06, 0.01, -0.012), s.sit);
            oval(coat, haunch, v(0.032, 0.054, 0.058), hair);
            coat.rod(haunch, foot, 0.026, 0.012, hair);
            coat.rod(foot, foot.add(v(side * 0.006, 0, 0.058)), 0.012, 0.008, paper.tintHex(hair, 0.86));
        }

        const root = hip.add(v(0, 0.012, -0.066));
        var from = root;
        for (tail[1..], 1..) |joint, i| {
            const k = calc.number(i) / (tail.len - 1);
            const ripple = 0.045 * s.gait * k * @sin(cycle - 2.6 * k);
            const up = lerp(joint.run[0] + ripple, joint.sit[0], s.sit);
            const back = lerp(joint.run[1], joint.sit[1], s.sit);
            const to = root.add(v(0.05 * s.flick * k * k, up, back));
            coat.rod(from, to, tail[i - 1].radius, joint.radius, paper.tintHex(hair, 1 + 0.16 * k));
            from = to;
        }
    }
};

test "a squirrel forages around its spot until the hero comes near, then bolts and settles further off" {
    try scamper.expectBoltsAndSettles(Squirrel, .squirrel, habits);
}

test "a squirrel sits up when it stops and drops to all fours to run, without a jump" {
    const area = try arena.testArena();
    defer area.destroy();
    var s = Squirrel.spawn(.{ .kind = .squirrel, .x = 1, .z = 1, .seed = 3 }, .{});
    var sat = false;
    var ran = false;
    var last = s.sit;
    for (0..1500) |_| {
        s.update(v(-20, 0, 20), tick, area);
        try std.testing.expect(@abs(s.sit - last) <= drop_rate * tick + 1e-5);
        last = s.sit;
        sat = sat or (s.sit == 1 and s.run.speed == 0);
        ran = ran or (s.sit == 0 and s.run.speed > 0);
    }
    try std.testing.expect(sat and ran);
}

test "a squirrel keeps its feet on the ground and its tail over its back when it sits" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]f32{ 0, 1 }) |sit| {
        const pose = Pose{ .pos = v(0, 0, 0), .yaw = 0, .sit = sit };
        pose.append(mesh.start());
        var low: f32 = 1;
        var high: f32 = 0;
        for (mesh.vertices.items) |vertex| {
            low = @min(low, vertex.p.y);
            high = @max(high, vertex.p.y);
        }
        try std.testing.expect(low > -0.012 and low < 0.01);
        try std.testing.expect(if (sit == 1) high > 0.36 else high < 0.27);
    }
}

test "texture rides with a squirrel as it runs and sits" {
    var still = paper.Mesh{};
    defer still.deinit();
    var moving = paper.Mesh{};
    defer moving.deinit();
    const standing = Pose{ .pos = v(0, 0, 0), .yaw = 0.4 };
    paper.appendCrowd(Pose, &.{standing}, null, still.start());
    for ([_]Pose{
        .{ .pos = standing.pos, .yaw = standing.yaw, .stride = 0.1, .gait = 1, .stretch = 1 },
        .{ .pos = standing.pos, .yaw = standing.yaw, .sit = 1, .nibble = 1, .flick = 1, .glance = 0.5 },
    }) |pose| {
        paper.appendCrowd(Pose, &.{pose}, null, moving.start());
        try paper.expectPaintedOn(still.vertices.items, moving.vertices.items);
    }
}
