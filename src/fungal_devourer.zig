const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const arena = @import("arena.zig");
const foes = @import("foe.zig");
const grab = @import("grab.zig");
const model = @import("creature_figure.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");
const sim_time = @import("sim_time.zig");

const Foe = foes.Foe;
const Figure = model.Figure;
const V = rl.Vector3;
const v = V.init;
const up = v(0, 1, 0);
const number = calc.number;
const tau = std.math.tau;
const tick = sim_time.tick;
const ease = calc.ease;
const lerp = std.math.lerp;
const tone = paper.tintHex;
const Part = wardrobe.Part;

pub const marks = paper.Marks{ .bar = 3.68, .lock = 1.80 };
pub const corpse_hold: f32 = 1.65;
pub const Move = enum { inhale, swallow };
pub const speed: f32 = 2.35;
const step_length = 0.414;
pub const cadence = tau * speed / (4 * step_length);
const commit = 0.65;
const bite_at = 0.84;
const aim_until = 0.38;
const aim_rate = 4.1;
const pull_from = 0.18;
const pull_full = 0.43;
const pull_speed = 3.85;
const crush = 0.45;
const release = 0.84;

pub const hold = grab.Hold{
    .blow = foes.blowIndex(Move, .swallow),
    .crushes = &.{crush},
    .let_go = release,
    .missed = 0.86,
    .clearance = 2.6,
    .at = swallowed,
};

fn swallowed(t: f32) grab.Grip {
    const caught = calc.window(t, 0, 0.21, 0.58, 0.72);
    const squeeze = calc.window(t, 0.33, crush, crush, 0.58);
    const spit = ease(t, 0.58, release);
    return .{
        .hold = caught,
        .distance = lerp(1.04, 0.18, caught) + 1.65 * spit,
        .lift = 1.26 * calc.window(t, 0, 0.25, 0.66, release) - 0.14 * squeeze,
        .pressure = squeeze,
        .struggle = caught * @sin(59 * t),
        .size = 1 - 0.78 * caught,
        .pitch = -0.87 * caught + 0.68 * calc.window(t, 0.57, 0.71, 0.72, release),
        .tuck = caught,
    };
}

pub fn advance(f: *Foe, target: V, can_pull: bool, area: *arena.Arena) V {
    const before = f.attackProgress();
    if (before < aim_until) f.turnTo(target, aim_rate);
    f.timer -= tick;
    const t = f.attackProgress();
    const blow = f.attack();
    switch (f.currentMove(Move)) {
        .swallow => {
            const drive = ease(t, commit, 1) - ease(before, commit, 1);
            const room = @max(0, calc.distXZ(f.pos, target) - f.girth() - arena.actor_radius);
            if (drive > 0 and room > 0) f.pos = area.moveAlong(f.pos, f.face, @min(room, drive * blow.lunge));
        },
        .inhale => {
            if (!can_pull or t < pull_from or t >= bite_at or !combat.torsoStrike(f.pos, f.face, target, blow.trigger, blow.zone.arc, area)) return target;
            const room = calc.distXZ(f.pos, target) - f.girth() - arena.actor_radius;
            if (room > 0) return area.moveAlong(target, calc.dirXZ(target, f.pos), @min(room, pull_speed * tick * ease(t, pull_from, pull_full)));
        },
    }
    return target;
}

pub const Pose = struct {
    pos: V,
    face: V,
    fitting: wardrobe.Fitting = .{},
    clock: f32 = 0,
    stride: f32 = 0,
    pace: f32 = 0,
    gape: f32 = 0,
    crouch: f32 = 0,
    lean: f32 = 0,
    gulp: f32 = 0,
    sway: f32 = 0,
    fall: f32 = 0,

    pub fn of(f: *const Foe, time: f32) Pose {
        var p = Pose{ .pos = f.pos, .face = f.face, .fitting = f.fitting, .clock = f.lifeClock(time), .stride = f.stride, .pace = f.pace };
        const t = f.attackProgress();
        const r = if (f.state == .recover) f.recoverProgress() else 0;
        if (f.state == .windup or f.state == .recover) switch (f.currentMove(Move)) {
            .inhale => {
                const snap = ease(t, bite_at, 1);
                p.gape = ease(t, 0, 0.27) - snap;
                p.crouch = (0.25 * ease(t, 0, 0.2) + 0.65 * snap) * (1 - ease(r, 0.12, 0.9));
                p.lean = -0.16 * p.gape + 0.66 * snap * (1 - ease(r, 0.1, 0.8));
                p.sway = 0.045 * p.gape * @sin(39 * p.clock);
            },
            .swallow => {
                const wind = ease(t, 0, commit);
                const drive = ease(t, commit, 1);
                const caught = f.grabLanded();
                const spit = if (caught) calc.window(r, 0.53, 0.66, 0.73, 0.95) else 0;
                const back = 1 - ease(r, 0, if (caught) 0.23 else 0.85);
                p.gulp = if (caught) swallowed(r).hold else 0;
                p.crouch = (0.65 * wind + 0.23 * drive) * back + 0.32 * spit;
                p.lean = (-0.29 * wind + 0.97 * drive) * back + 0.45 * spit;
                p.gape = ease(t, 0.5, 0.92) * (1 - ease(r, 0.03, if (caught) 0.19 else 0.62)) + spit;
                p.sway = 0.08 * p.gulp * @sin(25 * p.clock);
            },
        };
        if (f.state == .stunned) {
            p.crouch = 0.82;
            p.sway = 0.20 * f.stunSway();
        }
        p.lean -= 0.19 * f.flashLevel();
        if (f.slain) |age| {
            p.fall = ease(age, 0, 0.75);
            const side: f32 = if (f.fate & 1 == 0) 1 else -1;
            p.sway = lerp(p.sway, 0.44 * side, p.fall);
            inline for (.{ "pace", "gape", "gulp", "crouch", "lean" }) |field| @field(p, field) *= 1 - p.fall;
        }
        return p;
    }

    pub fn bounds(p: Pose) paper.Bounds {
        return .{ .center = p.pos.add(v(0, 1.59, 0)).add(p.face.scale(0.19)), .radius = 2.52 };
    }

    fn hood(p: Pose) paper.Frame {
        const breath = (1 - p.fall) * @sin(2.6 * p.clock);
        const sway = p.pace * @sin(p.stride);
        const weight = p.pace * @sin(p.stride - 0.34);
        const rise = p.pace * @abs(@sin(p.stride - 0.21));
        const seat = v(0.155 * sway - 0.048 * breath, 2.06 + 0.044 * breath + 0.135 * rise - 0.75 * p.crouch - 1.59 * p.fall, p.lean + 0.08 + 0.07 * weight);
        const nod = 0.245 + 0.23 * p.gape - 0.18 * p.crouch - 0.50 * p.fall + 0.065 * p.pace * @sin(2 * p.stride - 0.86);
        var frame = paper.Frame.turned(seat, 0.11 * weight, nod, p.sway - 0.105 * weight - 0.058 * (1 - p.fall));
        const flare = 0.95 + 0.14 * p.gape + 0.14 * p.gulp + 0.016 * breath;
        frame.x = frame.x.scale(flare);
        frame.z = frame.z.scale(flare * 0.93);
        frame.y = frame.y.scale(1 - 0.37 * p.fall + 0.14 * p.gulp);
        return frame;
    }
};
const ink: u24 = 0x382744;
const hood_sides = 32;
const Ring = [hood_sides]V;

fn bell(fig: Figure, p: Pose) void {
    const shell = fig.painted(.devourer_hood);
    const gills = fig.painted(.devourer_gills);
    const ivory = Part.devourer_hood.pigment();
    const teal = Part.devourer_gills.pigment();
    const jaw = paper.Frame.turned(v(0, -0.135 * p.gape, 0.13 + 0.35 * p.gape), 0, 0.17 + 0.74 * p.gape, 0);
    var rim: Ring = undefined;
    var ridge: Ring = undefined;
    var crown: Ring = undefined;
    var shell_edge: Ring = undefined;
    var roots: Ring = undefined;
    var neck: Ring = undefined;
    var pleats: Ring = undefined;
    var lining: Ring = undefined;
    var throat: Ring = undefined;
    for (0..hood_sides) |i| {
        const a = tau * number(i) / hood_sides;
        const ray = v(@sin(a), 0, @cos(a));
        const point: f32 = if (i % 2 == 0) 1 else 0;
        const flare = 0.09 * @sin(5 * a) + 0.045 * @cos(9 * a);
        const width = 1.04 + 0.068 * point + flare + 0.10 * ray.x * ray.x;
        const lift = (0.18 - 0.17 * p.gape) * ray.z + 0.11 * @sin(3 * a + 1.3) - point * (0.108 + 0.09 * @sin(7 * a));
        rim[i] = jaw.point(ray.scale(width).add(v(0, -0.33 + lift, 0)));
        ridge[i] = jaw.point(ray.scale(width - 0.075).add(v(0, -0.21 + 0.46 * lift, 0)));
        const front = @max(0, ray.z);
        roots[i] = ray.scale(0.70 + 0.56 * flare + 0.064 * point).add(v(0, 0.04 + 0.18 * front + 0.095 * lift + 0.55 * p.gape * front, 0.10 * front));
        neck[i] = ray.scale(0.557 + 0.053 * point + 0.15 * flare).add(v(0, 0.465 + 0.29 * p.gape * front, -0.10));
        const shard = 0.125 * @cos(5 * a) + 0.061 * @sin(7 * a);
        crown[i] = ray.scale(0.673 + 0.023 * point + 0.23 * flare).add(v(0, 0.815 + shard - 0.10 * ray.z + 0.23 * p.gape, -0.095));
        shell_edge[i] = crown[i].subtract(ray.scale(0.089)).add(v(0, -0.015, 0));
        lining[i] = jaw.point(ray.scale(width - 0.16).add(v(0, -0.31 + 0.77 * lift, 0)));
        pleats[i] = jaw.point(ray.scale(0.63).add(v(0, 0.055 - point * 0.115, 0)));
        throat[i] = jaw.point(ray.scale(0.16 + 0.20 * p.gape + 0.023 * point).add(v(0, 0.19 - 0.19 * p.gape - 0.04 * point, 0)));
    }
    shell.join(&rim, &ridge, ink);
    shell.join(&ridge, &roots, tone(ivory, 0.94));
    shell.join(&roots, &neck, ivory);
    shell.join(&neck, &crown, tone(ivory, 1.02));
    shell.join(&crown, &shell_edge, tone(ivory, 0.88));
    shell.fan(v(0, 0.49, -0.09), &shell_edge, 0x644156);
    shell.join(&lining, &rim, tone(ink, 0.85));
    for (0..hood_sides) |i| {
        const j = (i + 1) % hood_sides;
        const shade: f32 = if (i % 2 == 0) 1 else 0.65;
        gills.quad(lining[j], lining[i], pleats[i], pleats[j], tone(teal, shade));
        gills.quad(pleats[j], pleats[i], throat[i], throat[j], tone(teal, 0.73 * shade));
    }
    fig.plain().fanReversed(jaw.point(v(0, 0.34, 0)), &throat, 0x211832);
    for ([_]usize{ 6, 9, 23, 26 }, 0..) |i, n| {
        const top = rim[i];
        const end = top.add(v(0, -0.31 - 0.16 * @sin(4.6 * number(n)), 0.04 * @sin(3 * p.clock + number(n))));
        model.loft(shell, &.{
            .{ .at = top.add(v(0, 0.055, 0)), .w = 0.032, .h = 0.032 },
            .{ .at = top.lerp(end, 0.48), .w = 0.014, .h = 0.014 },
            .{ .at = end, .w = 0.05, .h = 0.05 },
            .{ .at = end.subtract(v(0, 0.058, 0)), .w = 0.015, .h = 0.015 },
        }, v(1, 0, 0), 4, ink, 21 + n, 0);
    }
    for ([_]usize{ 3, hood_sides - 3 }) |i| {
        const at = roots[i].lerp(neck[i], 0.44 - 0.08 * p.gape).add(v(0, 0.009 + 0.064 * p.gape, 0.041 + 0.029 * p.gape));
        const out = v(at.x * 0.75, 0.55 - 0.29 * p.gape, at.z).normalize();
        const axes = paper.basis(out, up, null);
        const socket = paper.section(8, at.subtract(out.scale(0.04)), axes.x, axes.y, 0.133, 0.109);
        const iris = paper.section(8, at.add(out.scale(0.018)), axes.x, axes.y, 0.086, 0.077);
        const pupil = paper.section(8, at.add(out.scale(0.039)), axes.x, axes.y, 0.018, 0.042);
        fig.plain().join(&socket, &iris, 0x673b27);
        fig.painted(.devourer_eyes).join(&iris, &pupil, Part.devourer_eyes.pigment());
        fig.plain().fan(at.add(out.scale(0.042)), &pupil, ink);
    }
}

fn brain(fig: Figure, p: Pose) void {
    const color = Part.devourer_brain.pigment();
    for ([_]f32{ -1, 1 }) |side| {
        var previous: [8]V = undefined;
        for (0..11) |j| {
            const t = number(j) / 10;
            const fold = @sqrt(@max(0, calc.arch(t)));
            var row: [previous.len]V = undefined;
            for (&row, 0..) |*at, i| {
                const x = number(i) / (row.len - 1);
                const h = @sqrt(@max(0, calc.arch(x)));
                const crease: f32 = if ((j + @as(usize, if (side > 0) 0 else 1)) % 4 == 2) 0.094 else 0;
                const rise = 0.36 + 0.035 * side * @sin(8 * x + 7 * t) + 0.028 * @sin(p.clock * 4 + 6 * t) - crease;
                const split = 0.072 * @sin(8 * t - 0.6) * (1 - x) * fold;
                const crest = 0.30 - 0.12 * x + h * (rise - 0.043);
                at.* = v(split + side * x * (0.11 + 0.437 * fold), 0.57 + 0.19 * p.gape + fold * crest - 0.054 * @cos(t * std.math.pi), 0.455 - 1.08 * t + 0.11 * fold * @sin(8 * x + side + 9 * t) * h);
            }
            if (j > 0) for (0..row.len - 1) |i| {
                const k = i + 1;
                const shade = tone(color, if (i == 0 or j % 4 == @as(usize, if (side > 0) 3 else 2)) 0.69 else 1);
                if (side > 0) fig.quad(previous[i], previous[k], row[k], row[i], shade) else fig.quad(previous[k], previous[i], row[i], row[k], shade);
            };
            previous = row;
        }
    }
}

fn footing(p: Pose, side: f32) V {
    const t = @mod(p.stride / tau + @as(f32, if (side > 0) 0 else 0.5), 1);
    const swing = calc.ramp(t, 0.5, 1);
    const travel = if (t < 0.5) 1 - 4 * t else 2 * calc.ease(swing, 0.11, 0.96) - 1;
    const lift = calc.arch(swing) * p.pace;
    const stance = 0.625 + 0.44 * p.fall + 0.10 * p.crouch;
    return v(side * (stance - 0.17 * p.pace + 0.145 * lift), 0.083 + 0.31 * lift, side * 0.13 + step_length * travel * p.pace);
}

fn limbs(fig: Figure, p: Pose, frame: paper.Frame, side: f32) void {
    const root = Part.devourer_roots.pigment();
    const foot = footing(p, side);
    const hip = frame.point(v(0.29 * side, 0.015, -0.46));
    const ankle = foot.add(v(-0.074 * side, 0.24, -0.12));
    const hock = ankle.add(v(side * 0.17, 0.34 - 0.13 * p.crouch, -0.32 - 0.13 * p.pace));
    const knee = paper.twoBone(hip, hock, 0.84, 0.79, v(0.90 * side, 0, 0.59 - 0.99 * p.gape)).middle;
    model.limb(fig, &.{
        .{ .at = hip, .w = 0.13, .h = 0.14, .shade = 0.62 },
        .{ .at = knee, .w = 0.115, .h = 0.12 },
        .{ .at = knee.lerp(hock, 0.52), .w = 0.064, .h = 0.073 },
        .{ .at = hock, .w = 0.081, .h = 0.088 },
        .{ .at = ankle, .w = 0.068, .h = 0.07 },
        .{ .at = foot, .w = 0.11, .h = 0.09 },
    }, v(1, 0, 0), 6, root, 133, 0.1);
    for ([_]f32{ -1, 0, 1, 2 }) |i| {
        const claw = if (i == 2) v(-0.05 * side, 0, -0.24) else v(0.27 * i, 0, 0.40 - 0.14 * @abs(i));
        const joint = foot.add(claw.scale(0.59)).add(v(0.04 * side, 0.006, 0));
        model.limb(fig, &.{
            .{ .at = foot, .w = 0.087, .h = 0.078 },
            .{ .at = joint, .w = 0.061, .h = 0.065 },
            .{ .at = foot.add(claw).subtract(v(0, 0.083, 0)), .w = 0.015, .h = 0.012 },
        }, up, 3, root, 390, 0.04);
    }
    const shoulder = frame.point(v(side * 0.395, 0.055, -0.29));
    const reach = p.gape + 0.15 * @sin(2.5 * p.clock + side);
    const swing = side * p.pace * @cos(p.stride - 0.21);
    const elbow = shoulder.add(v(side * 0.105, -0.54, 0.07 - 0.23 * reach - 0.18 * swing));
    const hand = elbow.add(v(-side * 0.162, -0.36 - 0.17 * reach + 0.07 * @abs(swing), 0.47 - 0.47 * reach - 0.16 * swing));
    model.limb(fig, &.{
        .{ .at = shoulder, .w = 0.075, .h = 0.07 },
        .{ .at = elbow, .w = 0.063, .h = 0.065 },
        .{ .at = hand, .w = 0.048, .h = 0.05 },
    }, v(1, 0, 0), 5, root, 227, 0.1);
    for ([_]f32{ -1, 1 }) |i| {
        const knuckle = hand.add(v(i * 0.11, -0.12, 0.06));
        model.limb(fig, &.{
            .{ .at = hand, .w = 0.051, .h = 0.052 },
            .{ .at = knuckle, .w = 0.041, .h = 0.038 },
            .{ .at = knuckle.add(v(-i * 0.057, -0.105, 0.052)), .w = 0.012, .h = 0.01 },
        }, v(0, 0, 1), 3, root, 441, 0.04);
    }
}

pub fn dress(p: Pose, flash: bool, mesh: *paper.Mesh) void {
    const fig = Figure{ .mesh = mesh.start(), .map = .{ .frame = model.frameOf(p.pos, p.face), .seed = 17, .facet_contrast = 0.52 }, .flash = flash, .fitting = p.fitting };
    const frame = p.hood();
    const cap = model.framed(fig, frame);
    bell(cap, p);
    brain(cap.painted(.devourer_brain), p);
    for ([_]f32{ -1, 1 }) |side| limbs(fig.painted(.devourer_roots), p, frame, side);
    for (mesh.vertices.items) |*vertex| vertex.p.y = @max(vertex.p.y, p.pos.y);
}

const fixture = @import("game_fixture.zig");
const expect = std.testing.expect;

test "devourer draws a target into a single bite but cannot pull through a wall or a dodge" {
    for ([_]bool{ false, true }) |blocked| {
        var map = @import("world.zig").World{};
        defer map.deinit();
        if (blocked) _ = try map.add(.{ .kind = .wall, .x = 0, .z = -1.5, .shape = .{ .w = 2, .d = 0.45, .top = 2 } });
        const area = try fixture.loadedArena(&map);
        defer area.destroy();
        var g = fixture.loneFoe(.fungal_devourer, 3.35, area);
        defer g.deinit();
        g.traveler.tips.skipPausing();
        const f = &g.foes[0];
        f.face = v(0, 0, 1);
        f.windUpMove(Move, .inhale);
        f.setWindupProgress(0.5);
        try std.testing.expectEqual(g.pos, advance(f, g.pos, false, area));
        try std.testing.expectEqual(v(2, 0, -3.35), advance(f, v(2, 0, -3.35), true, area));
        f.setWindupProgress(0);
        const hp = g.traveler.hp;
        const tell = f.attack().tell;
        for (0..sim_time.ticksOf(bite_at * tell)) |_| g.update(.{}, area);
        try expect((g.pos.z < -1.4) == !blocked and g.traveler.hp == hp);
        for (0..sim_time.ticksOf((1 - bite_at) * tell) + 2) |_| g.update(.{}, area);
        try expect(f.state == .recover and g.grabber() == null);
        try std.testing.expectEqual(if (blocked) hp else hp - f.attack().damage, g.traveler.hp);
    }
}

test "devourer lunges, swallows, bites once and spits the hero clear unless interrupted" {
    const seized = 0.6 * crush;
    const freed = (release + 1) / 2.0;
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }) |interrupt| {
        var g = fixture.loneFoe(.fungal_devourer, 2.55, area);
        defer g.deinit();
        g.traveler.tips.skipPausing();
        const f = &g.foes[0];
        f.face = v(0, 0, 1);
        f.windUpMove(Move, .swallow);
        const hp = g.traveler.hp;
        for (0..sim_time.ticksOf(f.attack().tell + seized * f.attack().recover)) |_| g.update(.{}, area);
        try expect(f.pos.z > -1.55 and g.grabber() == f);
        try expect(calc.distXZ(g.pos, f.pos) < 0.32 and g.squeezed().lift > 1 and g.traveler.hp == hp);
        if (interrupt) f.daze(f.stunThreshold());
        for (0..sim_time.ticksOf((freed - seized) * f.attack().recover)) |_| g.update(.{}, area);
        try expect(g.grabber() == null and g.current.grabbed_by == null);
        try std.testing.expectEqual(if (interrupt) hp else hp - f.attack().damage, g.traveler.hp);
        if (!interrupt) try expect(f.state == .recover and g.pos.z - f.pos.z > 2.2);
    }
}

test "devourer swallow frame by frame through release" {
    const Study = @import("mesh_study.zig").Study("devourer", 400);
    var frames = try Study.open("WANDERER_DEVOURER_FRAMES", v(0, 1.6, -1.1));
    defer if (frames) |*s| s.deinit();

    const area = try arena.testArena();
    defer area.destroy();
    var g = fixture.loneFoe(.fungal_devourer, 2.55, area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    const f = &g.foes[0];
    f.windUpMove(Move, .swallow);
    var devourer = paper.Mesh{};
    defer devourer.deinit();
    var person = paper.Mesh{};
    defer person.deinit();
    var previous = Pose.of(f, g.time);
    var held = false;
    var released = false;
    const end = sim_time.ticksOf(f.attack().tell + f.attack().recover);
    for (0..end + 1) |i| {
        errdefer std.debug.print("Devourer swallow failed at tick {d}\n", .{i});
        if (i > 0) g.update(.{}, area);
        const pose = Pose.of(f, g.time);
        if (frames) |*s| {
            dress(pose, false, &devourer);
            const rig = @import("figure_pose.zig").heroRig(&g, area);
            @import("hero.zig").dress(&rig, false, &person);
            try s.add(&.{ &devourer, &person }, i == end);
        }
        const caught = g.grabber() == f;
        const first_free = held and !caught;
        const limit: f32 = if (first_free) 0.03 else 0.06;
        try expect(pose.hood().origin.distance(previous.hood().origin) < limit);
        try expect(@abs(pose.gape - previous.gape) < limit);
        released = released or first_free;
        held = caught;
        previous = pose;
    }
    try expect(released);
}

test "a lethal crush releases the hero without switching to the missed swallow" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = fixture.loneFoe(.fungal_devourer, 1.4, area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    g.traveler.hp = 1;
    const f = &g.foes[0];
    f.windUpMove(Move, .swallow);
    f.timer = tick;
    for (0..sim_time.ticksOf(f.attack().recover * crush) + 3) |_| g.update(.{}, area);
    try expect(g.state == .dead and g.grabber() == null and !f.gripping());
    try expect(Pose.of(f, g.time).gulp == 1);
    f.windUpMove(Move, .swallow);
    f.finishWindup();
    f.setRecoverProgress(crush);
    try expect(Pose.of(f, g.time).gulp == 0);
}

test "devourer misses a rolling hero and recovers without a hold" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = fixture.loneFoe(.fungal_devourer, 1.4, area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    const f = &g.foes[0];
    f.face = v(0, 0, 1);
    f.windUpMove(Move, .swallow);
    f.timer = tick;
    g.update(.{ .roll = true, .move = v(1, 0, 0) }, area);
    try expect(f.state == .recover and !f.landed and f.timer <= hold.missed and g.grabber() == null);
}

test "devourer plants each root for half a stride and carries the bell over it" {
    const f = Foe.spawn(.fungal_devourer, calc.zero);
    var p = Pose.of(&f, 0);
    p.pace = 1;
    for ([_]f32{ 1, -1 }, 0..) |side, half| {
        var start: V = undefined;
        for (0..51) |i| {
            p.stride = tau * number(50 * half + i) / 100;
            const travel = speed * p.stride / cadence;
            const plant = footing(p, side).add(v(0, 0, travel));
            if (i == 0) start = plant;
            try expect(plant.distance(start) < 0.0001);
            if (i == 25) {
                try expect(footing(p, -side).y - plant.y > 0.30);
                try expect(p.hood().origin.x * side > 0.10);
            }
        }
    }
}

test "devourer keeps its toes down and its bell inside the bounds through each move" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var f = Foe.spawn(.fungal_devourer, v(2, 0.1, -4));
    f.face = v(0.6, 0, 0.8);
    var count: usize = 0;
    var last_tell: Pose = undefined;
    for (std.enums.values(Move)) |move| {
        f.windUpMove(Move, move);
        for (0..43) |i| {
            if (i <= 20) {
                f.setWindupProgress(number(i) / 20);
            } else if (i <= 41) {
                if (i == 21) f.finishWindup();
                f.setRecoverProgress(number(i - 21) / 20);
                if (move == .swallow and i == 21) f.gripAt(f.pos);
                if (f.recoverProgress() >= release) f.releaseGrip();
            } else f.slain = corpse_hold;
            const pose = Pose.of(&f, number(i) * 0.1);
            if (i == 20) {
                last_tell = pose;
                try expect(pose.lean > 0.6);
                try expect(if (move == .swallow) pose.gape == 1 else pose.gape == 0);
            }
            if (i == 21) {
                try std.testing.expectApproxEqAbs(last_tell.lean, pose.lean, 0.001);
                try std.testing.expectApproxEqAbs(last_tell.gape, pose.gape, 0.001);
            }
            dress(pose, false, &mesh);
            const size = mesh.vertices.items.len / 3;
            if (count == 0) count = size;
            try expect(!mesh.out_of_memory and size == count and size <= 1550);
            var low: f32 = 10;
            var high: f32 = 0;
            for (mesh.vertices.items) |vertex| {
                try expect(pose.bounds().contains(vertex.p));
                low = @min(low, vertex.p.y - f.pos.y);
                high = @max(high, vertex.p.y - f.pos.y);
            }
            try expect(low >= 0 and low < 0.001 and high < marks.bar);
        }
        f.slain = null;
    }
}
