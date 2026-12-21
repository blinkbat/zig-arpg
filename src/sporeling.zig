const std = @import("std");
const V = @import("raylib").Vector3;
const v = V.init;
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const model = @import("creature_figure.zig");
const wardrobe = @import("wardrobe.zig");
const Foe = @import("foe.zig").Foe;
const lerp = std.math.lerp;
const Frame = paper.Frame;
const Part = wardrobe.Part;

pub const hop_reach = 1.05;
pub const coil: f32 = 0.16;
pub const hop_flight: f32 = 0.34;
const hop_land: f32 = 0.14;
const hop_settle = hop_land + 0.10;
pub const hop_time = coil + hop_flight + hop_settle;
pub const cooldown_scale = [2]f32{ 0.85, 1.4 };
pub const gather: f32 = 0.62;
pub const flight: f32 = 0.55;
pub const apex: f32 = 1.7;
pub const hop_apex: f32 = 0.42;
pub const land: f32 = 0.16;
pub const recovery = land + 0.95;
pub const trip_fall: f32 = 0.24;
const stand: f32 = 0.5;
pub const trip_time = trip_fall + 1.15 + stand;
const scale: f32 = 1.29;
const settle_time: f32 = 0.56;
pub const corpse_hold: f32 = 0.9;
pub const aggro: f32 = 9;
pub const marks = paper.Marks{ .bar = 1.28, .lock = 0.67 };
pub const Move = enum(u8) { leap, bonk };

pub fn leaping(f: *const Foe) bool {
    return f.using(Move, .leap);
}

pub fn leapHeight(remaining: f32) f32 {
    if (remaining <= 0 or remaining >= flight) return 0;
    return apex * calc.arch(remaining / flight);
}

pub const Pose = struct {
    pos: V,
    face: V,
    fitting: wardrobe.Fitting = .{},
    clock: f32 = 0,
    squash: f32 = 1,
    pitch: f32 = 0,
    lag: f32 = 0,
    arms: f32 = 0,
    kick: f32 = 0,
    lift: f32 = 0,
    calm: f32 = 1,
    thrust: f32 = 0,

    pub fn of(f: *const Foe, time: f32) Pose {
        const age = f.slain orelse 0;
        const clock = f.idleClock(time - age);
        var p = Pose{ .pos = f.pos, .face = f.face, .clock = clock, .fitting = f.fitting, .lift = f.hop_height, .calm = 0 };
        switch (f.state) {
            .windup => if (!leaping(f)) {
                p.bonk(f.attackElapsed() - f.attack().tell);
            } else if (f.timer >= flight) {
                const k = calc.ease(f.attackElapsed(), 0, gather * 0.65);
                p.squash = 1 - 0.38 * k;
                p.pitch = -0.245 * k;
                p.arms = 0.25 * k;
                p.lag = 0.04 * k * @sin(clock * 44);
            } else p.air(1 - f.timer / flight, true),
            .recover => if (!leaping(f)) {
                p.bonk(f.attackElapsed() - f.attack().tell);
            } else {
                const t = recovery - f.timer;
                const bounce = calc.ease(t, land, 0.76);
                const settle = calc.ease(t, 0.76, recovery);
                p.squash = 0.55 + 0.19 * calc.ease(t, 0, land) + 0.33 * bounce - 0.07 * settle;
                p.pitch = 0.59 - 0.69 * bounce + 0.1 * settle;
                p.arms = 1 - calc.ease(t, 0, 0.42);
                p.lag = -0.18 * @sin(t * 15) * (1 - bounce);
            },
            .fallen => {
                const t = trip_time - f.timer;
                const down = calc.ease(t, 0, trip_fall);
                const up = calc.ease(f.timer, 0, stand);
                p.pitch = (-0.245 + 1.61 * down + 0.25 * calc.window(t, 0, 0.17, 0.18, trip_fall)) * up;
                p.squash = 1 - (0.38 - 0.24 * down) * up;
                p.arms = down * up;
                p.kick = @sin(clock * 16) * p.arms;
                p.lag = -0.36 * calc.arch(down);
            },
            .stunned, .stagger => {
                const recoil = f.flashLevel();
                p.pitch = -0.65 * recoil + 0.13 * @sin(clock * 5);
                p.squash = 0.91 - 0.12 * recoil;
                p.arms = recoil;
            },
            else => if (f.stride == 0) {
                p.calm = 1;
            } else if (f.stride < coil) {
                p.squash = 1 - 0.22 * calc.ease(f.stride, 0, coil);
            } else if (f.stride < coil + hop_flight) {
                p.air((f.stride - coil) / hop_flight, false);
            } else {
                const t = f.stride - coil - hop_flight;
                p.squash = 0.60 + 0.4 * calc.ease(t, 0, hop_settle);
                p.pitch = 0.31 * (1 - calc.ease(t, 0, hop_land));
            },
        }
        if (f.slain != null) {
            const t = calc.ease(age, 0, settle_time);
            p.pitch = lerp(p.pitch, 1.47, t);
            p.squash = lerp(p.squash, 0.70, t);
            p.arms *= 1 - t;
            p.kick *= 1 - t;
            p.lag *= 1 - t;
            p.calm *= 1 - t;
            p.thrust *= 1 - t;
        }
        return p;
    }

    fn bonk(p: *Pose, t: f32) void {
        const pull = calc.window(t, -0.42, -0.19, -0.14, -0.04);
        const drive = calc.window(t, -0.14, 0, 0.035, 0.32);
        const recoil = calc.window(t, 0.17, 0.34, 0.35, 0.55);
        p.squash = 1 - 0.28 * pull + 0.12 * drive - 0.12 * recoil;
        p.pitch = -0.44 * pull + 0.53 * drive - 0.17 * recoil;
        p.thrust = 0.26 * drive;
        p.lag = -0.17 * pull + 0.38 * calc.window(t, -0.09, 0.025, 0.07, 0.3) - 0.23 * recoil;
        p.arms = 0.47 * pull + 0.91 * drive + 0.16 * recoil;
        p.calm = 1 - calc.window(t, -0.42, -0.23, 0.32, 0.55);
    }

    fn air(p: *Pose, t: f32, big: bool) void {
        const arc = calc.arch(t);
        const push = calc.ease(t, 0, 0.14);
        p.squash = lerp(if (big) @as(f32, 0.62) else 0.78, 1 + (if (big) @as(f32, 0.18) else 0.1) * arc, push);
        p.pitch = if (big) lerp(-0.245, 0.73, t) else lerp(-0.1, 0.31, t);
        p.arms = if (big) 0.25 + 0.75 * push else 0.4 * push;
        p.kick = @sin(p.clock * 22) * 0.7 * arc;
        p.lag = -0.17 * arc;
    }

    pub fn bounds(p: Pose) paper.Bounds {
        return .{ .center = p.pos.add(v(0, p.lift + 0.53, 0)), .radius = 1.43 };
    }
};

fn pitchFrame(origin: V, angle: f32) Frame {
    return .turned(origin, 0, -angle, 0);
}

fn rollFrame(origin: V, angle: f32) Frame {
    return .turned(origin, 0, 0, angle);
}

fn cap(p: model.Figure) void {
    const sides = 14;
    const rows = [_][2]f32{ .{ -0.094, 0.36 }, .{ -0.034, 0.438 }, .{ 0.055, 0.46 }, .{ 0.176, 0.385 }, .{ 0.25, 0.23 } };
    const skin = p.painted(.sporeling_cap);
    const blue = Part.sporeling_cap.pigment();
    const gills = p.painted(.sporeling_gills);
    const lilac = Part.sporeling_gills.pigment();
    var rings: [rows.len][sides]V = undefined;
    for (rows, &rings, 0..) |row, *ring, j| {
        ring.* = paper.ring(sides, v(0.02, row[0], 0), row[1], row[1] * 0.935);
        for (ring, 0..) |*at, i| at.y += 0.018 * (p.map.noise(i) - 0.5);
        if (j > 0) paper.strip(skin, &rings[j - 1], ring, null, paper.tintHex(blue, 0.65 + 0.1 * @as(f32, @floatFromInt(j))));
    }
    skin.fanReversed(v(0.01, 0.285, -0.015), &rings[rows.len - 1], blue);
    const hub = v(0, -0.14, 0);
    for (rings[0], 0..) |a, i| {
        const b = rings[0][(i + 1) % sides];
        const fold = a.lerp(b, 0.5).subtract(v(0, 0.026, 0));
        gills.tri(hub, a, fold, lilac);
        gills.tri(hub, fold, b, paper.tintHex(lilac, 0.63));
    }
    const spots = p.painted(.sporeling_spots);
    for ([_][2]usize{ .{ 4, 0 }, .{ 4, 5 }, .{ 4, 10 }, .{ 3, 2 }, .{ 3, 4 }, .{ 3, 7 }, .{ 3, 9 }, .{ 3, 12 }, .{ 3, 13 } }, 0..) |pair, i| {
        const at = rings[pair[0]][pair[1]];
        const axis = v(at.x - 0.02, (at.y - 0.055) * 4, at.z).normalize();
        const basis = paper.basis(axis, v(0, 1, 0), 0.98);
        const size = (if (pair[0] == 4) @as(f32, 0.061) else 0.036) + 0.027 * p.map.noise(34 + i);
        const rim = paper.section(7, at.add(axis.scale(0.004)), basis.x, basis.y, size, 0.83 * size);
        const color = Part.sporeling_spots.pigment();
        spots.fanReversed(at.subtract(axis.scale(0.042)), &rim, paper.tintHex(color, 0.75));
        spots.fan(at.add(axis.scale(0.025)), &rim, color);
    }
}

pub fn dress(p: Pose, flash: bool, mesh: *paper.Mesh) void {
    const breath = @sin(p.clock * 1.9);
    const sy = p.squash + p.calm * 0.03 * breath;
    const angle = p.pitch + p.calm * 0.035 * @sin(p.clock * 0.7);
    const root = model.frameOf(p.pos, p.face);
    const base = model.Figure{ .map = .{ .frame = .{ .origin = root.origin, .x = root.x.scale(scale), .y = root.y.scale(scale), .z = root.z.scale(scale) }, .facet_contrast = 0.42 }, .mesh = mesh.start(), .flash = flash, .fitting = p.fitting };
    var spine = pitchFrame(v(0, 0, 0), angle);
    const width = 0.94 / @sqrt(sy);
    spine.x = spine.x.scale(width);
    spine.z = spine.z.scale(width);
    spine.y = spine.y.scale(sy);
    const stem = model.framed(base.painted(.sporeling_stem), spine);
    const flesh = Part.sporeling_stem.pigment();
    const toes = paper.tintHex(flesh, 0.69);
    model.loft(stem, &.{
        .{ .at = v(0, 0.03, 0.015), .w = 0.13, .h = 0.12 },
        .{ .at = v(0, 0.12, 0.015), .w = 0.25, .h = 0.23 },
        .{ .at = v(0, 0.239, 0), .w = 0.272, .h = 0.252 },
        .{ .at = v(0, 0.36, p.thrust * 0.42), .w = 0.222, .h = 0.20 },
        .{ .at = v(0, 0.52, p.thrust), .w = 0.168, .h = 0.15 },
    }, v(0, 0, 1), 10, flesh, 21, 0.045);
    model.blob(stem.plain(), .{ .center = v(0.01, 0.237, 0.238), .radii = v(0.105, 0.066, 0.033), .salt = 16 }, 0x332050);
    const crown = model.framed(stem, pitchFrame(v(0, 0.515, 0.02 + p.thrust), p.lag - 0.14 * p.calm));
    cap(model.framed(crown, rollFrame(v(0, 0, 0), 0.042 * @sin(2.35 * p.clock))));
    for ([_]f32{ -1, 1 }) |side| {
        const spread = 0.21 + 1.26 * (p.arms + p.calm * (0.06 + 0.05 * breath));
        const arm = model.framed(stem, rollFrame(v(0.207 * side, 0.315, 0.03), spread * side));
        const hand = v(0.16 * side, -0.06, 0.04);
        arm.rod(v(0, 0, 0), hand, 0.058, 0.044, flesh);
        model.blob(arm, .{ .center = hand, .radii = v(0.052, 0.049, 0.052), .salt = 4 }, toes);
        const feet = model.framed(base.painted(.sporeling_stem), pitchFrame(v(0, 0, 0), if (p.lift > 0 or @abs(angle) > 0.7) angle else 0));
        const foot = model.framed(feet, pitchFrame(v(0.135 * side, 0.063, 0.04), side * p.kick * 0.59));
        model.blob(foot, .{ .center = v(0.01 * side, 0, 0.048), .radii = v(0.075, 0.063, 0.117), .salt = 8 }, toes);
    }
    var low: f32 = std.math.inf(f32);
    for (mesh.vertices.items) |vertex| low = @min(low, vertex.p.y);
    for (mesh.vertices.items) |*vertex| vertex.p.y += p.pos.y + p.lift - low;
}

test "sporeling plants its feet and drives the cap forward through the bonk" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var f = Foe.spawn(.sporeling, v(0, 0, 0));
    f.windUpMove(Move, .bonk);
    var reach: f32 = 0;
    for ([_]f32{ 0.16, 0 }) |remaining| {
        f.timer = remaining;
        const p = Pose.of(&f, 0);
        dress(p, false, &mesh);
        var tip: f32 = 0;
        for (mesh.vertices.items) |vertex| {
            try std.testing.expect(p.bounds().contains(vertex.p));
            tip = @max(tip, vertex.p.dotProduct(f.face));
        }
        if (remaining == 0) try std.testing.expect(tip - reach > 0.65);
        reach = tip;
    }
    f.finishWindup();
    try std.testing.expectEqual(@as(f32, 0.26), Pose.of(&f, 0).thrust);
}

test "sporeling mesh sits on its feet below a Pib and stays inside its bounds through flight, trip and death" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var f = Foe.spawn(.sporeling, v(0, 0, 0));
    const pib = @import("pib.zig");
    pib.dress(.{ .pos = f.pos, .face = f.face, .pace = 0 }, false, false, &mesh);
    var top: f32 = 0;
    for (mesh.vertices.items) |vertex| top = @max(top, vertex.p.y);
    for ([_]@import("foe.zig").FoeState{ .idle, .windup, .recover, .fallen, .stunned }) |state| {
        f.state = state;
        for (0..21) |i| {
            const t = @as(f32, @floatFromInt(i)) / 20;
            f.timer = (1 - t) * switch (state) {
                .windup => f.attack().tell,
                .recover => recovery,
                else => trip_time,
            };
            f.hop_height = if (state == .windup) leapHeight(f.timer) else 0;
            f.slain = if (state == .stunned) t else null;
            const pose = Pose.of(&f, t);
            dress(pose, false, &mesh);
            var low: f32 = 99;
            var high: f32 = 0;
            for (mesh.vertices.items) |vertex| {
                try std.testing.expect(pose.bounds().contains(vertex.p));
                low = @min(low, vertex.p.y);
                high = @max(high, vertex.p.y);
            }
            try std.testing.expectApproxEqAbs(f.hop_height, low, 0.0001);
            if (state == .idle) try std.testing.expect(high > top * 0.7 and high < top);
        }
    }
}
