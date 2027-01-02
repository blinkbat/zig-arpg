const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");
const Foe = @import("foe.zig").Foe;
const arena = @import("arena.zig");
const combat = @import("combat.zig");
const fx = @import("fx.zig");
const Part = wardrobe.Part;
const Fitting = wardrobe.Fitting;

const V = rl.Vector3;
const v = V.init;
const up = v(0, 1, 0);
const side = v(1, 0, 0);
const shell_center = v(0, 0.96, -0.34);
const shell_sectors = 10;
const shell_rings = [_]f32{ 0, 0.44, 0.78, 1 };
const shell_depths = [_]f32{ 0.625, 0.595, 0.445, 0 };
const skin_floor: f32 = 0.014;
const shell_floor: f32 = 0.018;
const flesh = Part.snail_flesh.pigment();
const shell = Part.snail_shell.pigment();
const ivory = Part.snail_spines.pigment();
const throat = 0x181914;
const lip = 0x51443a;
const eye = 0x25251a;
pub const scale: f32 = 0.54;
pub const trail_spacing: f32 = 0.24 * scale;
pub const trail_offset: f32 = 0.70 * scale;

pub fn leaveTrail(f: *Foe, moved: ?f32, time: f32, area: *arena.Arena, effects: *fx.Effects) void {
    if (f.fall != 0) {
        f.mucus_tail = null;
    } else if (moved) |distance| if (f.dripDue(distance)) {
        const trail = calc.offsetXZ(f.pos, f.face, -trail_offset);
        f.mucus_tail = if (combat.sameLevel(f.pos, area.grounded(trail))) effects.mucus(f.mucus_tail, trail, f.face, scale, f.tune().fluid, time, area) else null;
        f.drip_distance = trail_spacing;
    };
}

pub const marks = paper.Marks{ .bar = 2.48 * scale, .lock = 1.03 * scale };
pub const crumble_hold: f32 = 1.48;
pub const settle_time: f32 = crumble_hold - 0.12;
pub const breath_rate = 2.5;

pub const Pose = struct {
    pos: V,
    face: V,
    fitting: Fitting = .{},
    stride: f32 = 0,
    pace: f32 = 0,
    retract: f32 = 0,
    fidget: f32 = 0,
    flinch: @import("foe.zig").Recoil = .{},
    sleep: f32 = 0,
    shot: paper.Strike = .idle,
    pitch: f32 = 0,
    clock: f32 = 0,
    slain: ?f32 = null,
    fate: u32 = 0,

    pub fn bounds(p: Pose) paper.Bounds {
        return .{ .center = p.pos.add(v(0, 0.95 * scale, 0)), .radius = 2.65 * scale };
    }

    pub fn muzzle(p: Pose) V {
        return p.map().point(p.motion().mouth());
    }

    pub fn releaseMuzzle(p: Pose) V {
        var release = p;
        release.shot = .{ .recover = 0 };
        release.retract = 0;
        return release.muzzle();
    }

    fn motion(p: Pose) Motion {
        var m = p.liveMotion();
        if (p.slain) |age| {
            const slump = calc.ease(age, 0, 0.32);
            inline for (std.meta.fields(Motion)) |field| @field(m, field.name) *= 1 - slump;
            m.slump = slump;
        }
        return m;
    }

    fn liveMotion(p: Pose) Motion {
        var m = Motion{ .rock = p.fidget, .retract = @max(p.retract, 0.42 * p.flinch.follow), .kick = 0.92 * p.flinch.kick - 0.21 * p.flinch.rebound };
        switch (p.shot) {
            .idle => {},
            .windup => |t| {
                m.brace = calc.ease(t, 0, 0.26);
                m.thrust = calc.ease(t, 0.84, 1);
                m.charge = calc.ease(t, 0.13, 0.63) * (1 - m.thrust);
            },
            .recover => |t| {
                m.brace = 1 - calc.ease(t, 0.35, 0.84);
                m.thrust = 1 - calc.ease(t, 0, 0.13);
                m.kick += calc.window(t, 0, 0.12, 0.12, 0.41) - 0.32 * calc.window(t, 0.32, 0.49, 0.49, 0.74);
                m.rock += calc.window(t, 0.06, 0.26, 0.27, 0.51) - 0.48 * calc.window(t, 0.41, 0.58, 0.61, 0.86);
                m.flick = calc.window(t, 0.12, 0.33, 0.35, 0.62) - 0.55 * calc.window(t, 0.49, 0.69, 0.71, 1);
            },
        }
        m.rock += 0.36 * p.flinch.follow - 0.16 * p.flinch.rebound;
        m.flick += 0.49 * p.flinch.side;
        if (m.brace == 1) return m;
        const gait = p.pace * (1 - m.brace);
        m.neck = gait * @sin(p.stride);
        m.belly = gait * @sin(p.stride - 1.55);
        m.heel = gait * @sin(p.stride - 3.10);
        m.tail = gait * @sin(p.stride - 4.35);
        m.breath = (1 - m.brace) * (1 - p.pace) * (1 - p.sleep) * @sin(breath_rate * p.clock);
        return m;
    }

    fn map(p: Pose) Map {
        return .{
            .pos = p.pos,
            .turn = calc.Rotation.of(calc.yawOf(p.face)),
            .sink = std.math.lerp(1, 0.045, calc.ease(p.slain orelse 0, 0.18, settle_time)),
            .retract = p.retract,
            .sleep = p.sleep,
        };
    }
};

const Motion = struct {
    brace: f32 = 0,
    charge: f32 = 0,
    thrust: f32 = 0,
    kick: f32 = 0,
    rock: f32 = 0,
    flick: f32 = 0,
    neck: f32 = 0,
    belly: f32 = 0,
    heel: f32 = 0,
    tail: f32 = 0,
    breath: f32 = 0,
    slump: f32 = 0,
    retract: f32 = 0,

    fn mouth(m: Motion) V {
        const height = 0.49 + 0.40 * m.charge - 0.035 * m.thrust - 0.085 * m.kick + 0.10 * m.neck + 0.025 * m.breath - 0.18 * m.slump;
        const reach = 1.27 - 0.42 * m.charge + 0.34 * m.thrust - 0.26 * m.kick + 0.18 * m.neck - 0.16 * m.slump;
        return v(0, height, reach);
    }

    fn shell(m: Motion) ShellMotion {
        return .{
            .roll = .of(0.085 * m.belly + 0.11 * m.slump + 0.16 * m.rock - 0.34 * m.flick),
            .pitch = .of(-0.12 * m.belly - 0.22 * m.charge + 0.13 * m.thrust - 0.12 * m.kick + 0.20 * m.slump - 0.32 * m.rock),
            .shift = v(0.035 * m.belly, 0.085 * m.belly + 0.064 * m.charge - 0.09 * m.kick - 0.17 * m.slump - 0.21 * m.retract, 0.09 * m.belly - 0.19 * m.charge + 0.15 * m.thrust - 0.14 * m.kick),
        };
    }
};

const ShellMotion = struct {
    roll: calc.Rotation,
    pitch: calc.Rotation,
    shift: V,

    fn point(m: ShellMotion, a: V) V {
        const local = a.subtract(shell_center);
        return shell_center.add(m.shift).add(m.pitch.pitchAbout(m.roll.rollAbout(local, 0), 0));
    }
};

const Map = struct {
    pos: V,
    turn: calc.Rotation,
    sink: f32,
    retract: f32 = 0,
    sleep: f32 = 0,
    shell: ?ShellMotion = null,
    shard: ?Shard = null,
    pub const rod_sides = 5;

    pub fn point(m: Map, a: V) V {
        const local = if (m.shell) |shell_motion| blk: {
            const posed = shell_motion.point(a);
            break :blk if (m.shard) |shard| shard.point(posed) else v(posed.x, @max(shell_floor, posed.y), posed.z);
        } else blk: {
            const tuck = v(0, 0.26 + 0.32 * m.sleep, -0.34).add(a.subtract(v(0, 0.2, -0.34)).scale(0.33 - 0.16 * m.sleep));
            const body = a.lerp(tuck, m.retract);
            break :blk v(body.x, body.y * m.sink, body.z);
        };
        return m.pos.add(m.turn.yaw(local.scale(scale)));
    }
};

const Shard = struct {
    pivot: V,
    center: V,
    tilt: calc.Rotation,
    scale: f32,

    fn point(s: Shard, a: V) V {
        const p = s.center.add(s.tilt.rollAbout(a.subtract(s.pivot), 0).scale(s.scale));
        return v(p.x, @max(shell_floor, p.y), p.z);
    }

    fn fall(age: f32, random: std.Random, spoke: V, sign: f32, shell_motion: ShellMotion) Shard {
        const wait = calc.between(random, 0.14, 0.35) + 0.10 * calc.ramp(spoke.y, -0.84, 0.84);
        const land = wait + calc.between(random, 0.32, 0.56);
        const spread = calc.ease(age, wait, land);
        const fall_progress = calc.ramp(age, wait + 0.08, land);
        const rock = calc.arch(calc.ramp(age, land, land + 0.16));
        const pivot = shell_motion.point(shell_center.add(spoke.scale(0.62)).add(v(0.43 * sign, 0, 0)));
        const x = pivot.x + sign * spread * calc.between(random, 0.27, 0.71);
        const y = std.math.lerp(pivot.y, calc.between(random, 0.05, 0.18), fall_progress * fall_progress) + 0.045 * rock;
        const z = pivot.z + spread * (0.39 * spoke.z + calc.between(random, -0.22, 0.22));
        return .{
            .pivot = pivot,
            .center = v(x, y, z),
            .tilt = .of(spread * calc.between(random, -1.5, 1.5) + rock * 0.16 * sign),
            .scale = std.math.lerp(1, calc.between(random, 0.53, 0.73), spread),
        };
    }
};

const Figure = paper.Figure(Map);

fn dressBody(pose: Pose, m: Motion, p: Figure) void {
    const skin = p.painted(.snail_flesh);
    const mouth = m.mouth();
    const gape = 0.16 + 0.20 * m.charge + 0.19 * m.thrust - 0.105 * m.kick - 0.065 * m.slump;
    const tilt = calc.Rotation.of(-pose.pitch * m.brace - 0.28 * m.charge + 0.20 * m.kick + 0.24 * m.slump);
    const tail = v(0.065 * m.tail + 0.49 * m.flick, 0.095 + 0.045 * m.tail + 0.22 * @abs(m.flick), -1.62 + 0.12 * m.tail + 0.22 * m.slump);
    const heel_y = 0.145 + 0.045 * m.heel;
    const heel = footRing(v(0.16 * m.flick, heel_y, -1.08 + 0.11 * m.heel + 0.09 * m.slump), 0.38 + 0.045 * m.heel, heel_y - 0.015);
    const belly_y = 0.23 + 0.07 * m.belly + 0.04 * m.charge;
    const belly = footRing(v(0, belly_y, -0.30 + 0.10 * m.belly - 0.12 * m.charge + 0.08 * m.thrust), 0.64 + 0.065 * m.belly + 0.05 * m.brace, belly_y - 0.01);
    const shoulder_y = 0.30 + 0.13 * m.charge + 0.045 * m.neck - 0.055 * m.kick;
    const shoulder = footRing(v(0, shoulder_y, 0.40 - 0.12 * m.charge + 0.11 * m.thrust), 0.56 + 0.06 * m.brace, shoulder_y - 0.01);
    const brow_y = mouth.y + 0.025 + 0.055 * m.charge;
    const brow = footRing(v(-0.05, brow_y, mouth.z - 0.30), 0.46 - 0.07 * m.thrust + 0.035 * m.kick, @min(0.37 + 0.04 * m.charge, brow_y));
    const outer = mouthRing(mouth, tilt, -0.075, 0.385, gape + 0.095);
    const rim = mouthRing(mouth, tilt, 0, 0.287, gape);
    const inner = mouthRing(mouth, tilt, -0.17, 0.225, gape * 0.77);
    skin.fanReversed(tail, &heel, flesh);
    skin.join(&heel, &belly, flesh);
    skin.join(&belly, &shoulder, flesh);
    skin.join(&shoulder, &brow, flesh);
    skin.join(&brow, &outer, flesh);
    const lip_shades = [_]f32{ 0.85, 1.08, 1.22, 0.94, 0.72, 0.78, 1.03, 0.91 };
    for (lip_shades, 0..) |shade, i| {
        const j = (i + 1) % lip_shades.len;
        p.plain().quad(outer[i], outer[j], rim[j], rim[i], paper.tintHex(lip, shade));
    }
    p.plain().join(&rim, &inner, 0x322923);
    p.plain().fan(mouth.add(tilt.pitchAbout(v(0, 0, -0.18), 0)), &inner, throat);
    for ([_]usize{ 0, 2 }) |i| {
        const a = brow[i];
        const b = brow[i + 1];
        const c = outer[i + 1];
        const n = paper.triNormal(a, b, c).scale(0.005);
        const u = b.subtract(a);
        const w = c.subtract(a);
        const root = a.add(n);
        const front = root.add(u.scale(0.14)).add(w.scale(if (i == 0) 0.67 else 0.51));
        const top = root.add(u.scale(if (i == 0) 0.42 else 0.37)).add(w.scale(0.20));
        const back = root.add(u.scale(0.28)).add(w.scale(0.04));
        const low = root.add(u.scale(0.12)).add(w.scale(0.20));
        p.plain().quad(low, back, top, front, eye);
    }
}

fn footRing(center: V, width: f32, height: f32) [8]V {
    var ring = paper.section(8, center, side, up, width, height);
    for (&ring) |*p| {
        p.y = @max(p.y + p.x * 0.12, skin_floor);
        p.z += 0.06 * p.x;
    }
    return ring;
}

fn mouthRing(center: V, tilt: calc.Rotation, depth: f32, width: f32, height: f32) [8]V {
    const shape = [8]V{
        v(1.01, 0.83, -0.01),  v(0.83, 1.21, 0.026),  v(1.08, 0.76, -0.049), v(1.15, 1.13, 0.043),
        v(0.94, 0.81, -0.051), v(1.17, 1.06, -0.019), v(0.77, 1.31, 0.041),  v(0.90, 0.84, 0.06),
    };
    var ring = paper.section(8, v(0, 0, 0), side, up, width, height);
    for (&ring, shape) |*point, a| {
        const local = v(point.x * a.x - 0.10 * point.y, point.y * a.y + 0.20 * point.x, a.z + depth);
        point.* = center.add(tilt.pitchAbout(local, 0));
        point.y = @max(skin_floor, point.y);
    }
    return ring;
}

fn shellPoint(spoke: V, radial: f32, depth: f32) V {
    return v(
        (shell_center.x + spoke.x * radial) + depth,
        (shell_center.y + spoke.y * radial) - 0.19 * depth,
        (shell_center.z + spoke.z * radial) + 0.16 * depth,
    );
}

fn groovePoint(spoke: V, radius: f32, sign: f32) V {
    for (1..shell_rings.len) |i| {
        if (radius > shell_rings[i]) continue;
        const blend = calc.ramp(radius, shell_rings[i - 1], shell_rings[i]);
        const depth = std.math.lerp(shell_depths[i - 1], shell_depths[i], blend);
        return shellPoint(spoke, radius, sign * (depth + 0.009));
    }
    unreachable;
}

fn shellQuad(p: Figure, sign: f32, a: V, b: V, c: V, d: V, color: u24) void {
    if (sign < 0) p.quad(a, b, c, d, color) else p.quad(d, c, b, a, color);
}

const shell_rim = rim: {
    @setEvalBranchQuota(5000);
    const angles = [shell_sectors]f32{ 0.04, 0.86, 1.93, 3.05, 3.76, 5.02, 5.83, 7.10, 8.18, 8.91 };
    const radii = [shell_sectors]f32{ 1.07, 0.92, 1.02, 0.94, 1.03, 0.88, 0.95, 1.13, 0.94, 0.98 };
    var points: [shell_sectors + 1]V = undefined;
    for (points[0..shell_sectors], angles, radii) |*point, step, radius| {
        const a = step * std.math.tau / shell_sectors;
        point.* = v(0, 0.84 * @cos(a) * radius, 0.88 * @sin(a) * radius);
    }
    points[shell_sectors] = points[0];
    break :rim points;
};

const shell_sides = [_]f32{ -1, 1 };
const spiral_steps = 4;
const spiral_turns = 15;
const shell_ink = ink: {
    @setEvalBranchQuota(50_000);
    const Turn = struct { strips: [spiral_steps][4]V, color: u24 };
    var grooves: [shell_sides.len][spiral_turns]Turn = undefined;
    for (shell_sides, &grooves) |sign, *face| for (face, 0..) |*turn, i| {
        const t: f32 = @floatFromInt(i);
        const a = shell_rim[i % shell_sectors];
        const b = shell_rim[i % shell_sectors + 1];
        const width = 0.019 + 0.016 * @sin(t * 3.1 + sign * 2.0);
        turn.color = paper.tintHex(shell, 0.60 + 0.19 * @sin(t * 1.9 + sign));
        for (&turn.strips, 0..) |*strip, j| {
            const u = @as(f32, @floatFromInt(j)) / spiral_steps;
            const w = @as(f32, @floatFromInt(j + 1)) / spiral_steps;
            const r = 0.92 - 0.76 * (t + u) / spiral_turns + 0.024 * @sin((t + u) * 1.7);
            const s = 0.92 - 0.76 * (t + w) / spiral_turns + 0.024 * @sin((t + w) * 1.7);
            const start = v(0, a.y + u * (b.y - a.y), a.z + u * (b.z - a.z));
            const end = v(0, a.y + w * (b.y - a.y), a.z + w * (b.z - a.z));
            strip.* = .{ groovePoint(start, r - width, sign), groovePoint(end, s - width, sign), groovePoint(end, s + width, sign), groovePoint(start, r + width, sign) };
        }
    };
    break :ink grooves;
};

fn dressShell(pose: Pose, m: Motion, p: Figure) void {
    var luck = std.Random.DefaultPrng.init(pose.fate);
    const shell_motion = m.shell();
    const spike_lengths = [shell_sectors]f32{ 0.68, 0.56, 0.37, 0, 0, 0, 0, 0.39, 0.55, 0.66 };
    for (shell_sides, &shell_ink) |sign, *grooves| for (0..shell_sectors) |i| {
        const a = shell_rim[i];
        const b = shell_rim[i + 1];
        const middle = rl.math.vector3Lerp(a, b, 0.5);
        var piece = p.painted(.snail_shell);
        piece.map.shell = shell_motion;
        if (pose.slain) |age| piece.map.shard = Shard.fall(age, luck.random(), middle, sign, shell_motion);
        for (1..shell_rings.len) |j| {
            const low = shell_rings[j - 1];
            const high = shell_rings[j];
            const inner = sign * shell_depths[j - 1];
            const outer = sign * shell_depths[j];
            const shade = 1.05 - 0.06 * @as(f32, @floatFromInt(j)) + 0.12 * @cos(@as(f32, @floatFromInt(i)) * 2.4 + sign * 0.9);
            shellQuad(piece, sign, shellPoint(a, low, inner), shellPoint(b, low, inner), shellPoint(b, high, outer), shellPoint(a, high, outer), paper.tintHex(shell, shade));
        }
        var turn = i;
        while (turn < spiral_turns) : (turn += shell_sectors) {
            const groove = &grooves[turn];
            for (&groove.strips) |strip| shellQuad(piece, sign, strip[0], strip[1], strip[2], strip[3], groove.color);
        }
        if ((sign > 0 and (i == 1 or i == 7)) or (sign < 0 and i == 8)) {
            const bend = rl.math.vector3Lerp(a, b, 0.62);
            const fork = rl.math.vector3Lerp(a, b, 0.35);
            const nick = paper.tintHex(shell, 0.53);
            shellQuad(piece, sign, groovePoint(middle, 0.52, sign), groovePoint(bend, 0.72, sign), groovePoint(bend, 0.77, sign), groovePoint(middle, 0.55, sign), nick);
            shellQuad(piece, sign, groovePoint(fork, 0.91, sign), groovePoint(bend, 0.72, sign), groovePoint(bend, 0.77, sign), groovePoint(fork, 0.93, sign), nick);
        }
        const length = spike_lengths[i];
        const spike_side: f32 = if (i % 2 == 0) 1 else -1;
        if (length > 0 and sign == spike_side) {
            const base = shellPoint(middle, 0.90, sign * 0.085);
            const aim = rl.math.vector3Normalize(middle.add(v(0.11 * sign, 0.09, 0)));
            const end = base.add(aim.scale(length)).add(v(-0.085 * sign, 0.035, -0.04));
            const tint = paper.tintHex(ivory, 0.86 + 0.13 * middle.y);
            piece.painted(.snail_spines).rod(base, end, 0.092 + 0.085 * length, if (i == 8) 0.024 else 0.004, tint);
        }
    };
}

pub fn dress(pose: Pose, flash: bool, mesh: *paper.Mesh) void {
    const p = Figure{ .map = pose.map(), .mesh = mesh.start(), .fitting = pose.fitting, .flash = flash };
    const m = pose.motion();
    dressBody(pose, m, p);
    dressShell(pose, m, p);
}

test "a stagger pulls the spitter's mouth back and settles its shell over a planted foot" {
    var foe = Foe.spawn(.spine_spitter, calc.zero);
    foe.state = .chase;
    const mouth = foe.spitterPose(0).muzzle();
    foe.staggerFromHit(foe.max_hp);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var back: f32 = 0;
    while (foe.timer > 0) : (foe.timer -= @import("sim_time.zig").tick) {
        const pose = foe.spitterPose(0);
        back = @max(back, mouth.z - pose.muzzle().z);
        dress(pose, false, &mesh);
        var bottom = std.math.inf(f32);
        for (mesh.vertices.items) |vertex| bottom = @min(bottom, vertex.p.y);
        try std.testing.expect(bottom >= 0 and bottom < 0.02 * scale);
    }
    try std.testing.expect(back > 0.2 * scale);
}

test "spitter poses stay grounded and in bounds and the crumble settles" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var pose = Pose{ .pos = v(2, 1, -1), .face = v(0.6, 0, 0.8), .pace = 1, .stride = 1.3 };
    dress(.{ .pos = pose.pos, .face = pose.face, .retract = 1 }, false, &mesh);
    var bottom = std.math.inf(f32);
    for (mesh.vertices.items) |vertex| {
        try std.testing.expect(pose.bounds().contains(vertex.p));
        bottom = @min(bottom, vertex.p.y);
    }
    try std.testing.expect(bottom >= pose.pos.y and bottom < pose.pos.y + 0.025);
    try std.testing.expectApproxEqAbs(scale * pose.motion().mouth().length(), pose.muzzle().subtract(pose.pos).length(), 1e-5);
    for (0..32) |seed| {
        pose.fate = @intCast(seed);
        for (0..17) |frame| {
            const t = @as(f32, @floatFromInt(frame)) / 16;
            pose.slain = if (seed == 0) null else t * settle_time;
            pose.shot = if (seed != 0) .idle else if (t < 0.5) .{ .windup = t * 2 } else .{ .recover = t * 2 - 1 };
            pose.pitch = std.math.lerp(-0.50, 0.50, t);
            dress(pose, false, &mesh);
            for (mesh.vertices.items) |vertex| {
                try std.testing.expect(vertex.p.y >= pose.pos.y);
                try std.testing.expect(pose.bounds().contains(vertex.p));
            }
        }
    }
    const end = try std.testing.allocator.dupe(paper.Vertex, mesh.vertices.items);
    defer std.testing.allocator.free(end);
    pose.slain = crumble_hold + 0.3;
    dress(pose, false, &mesh);
    for (end, mesh.vertices.items) |a, b| try std.testing.expectEqual(a.p, b.p);
    pose.fate += 1;
    dress(pose, false, &mesh);
    for (end, mesh.vertices.items) |a, b| {
        if (!std.meta.eql(a.p, b.p)) break;
    } else return error.IdenticalCrumble;
}

test "a spitter slain mid-windup slumps from its live pose" {
    var pose = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1), .pace = 1, .stride = 0.8, .clock = 2, .shot = .{ .windup = 0.6 } };
    const live = pose.muzzle();
    pose.slain = 0;
    try std.testing.expectEqual(live, pose.muzzle());
    pose.slain = 0.02;
    try std.testing.expect(pose.muzzle().distance(live) < 0.02);
    pose.slain = settle_time;
    const slumped = pose.muzzle();
    pose.shot = .idle;
    pose.pace = 0;
    try std.testing.expectEqual(slumped, pose.muzzle());
}

test "the whole spitter braces, thrusts into the shot and recoils without a pose jump" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var pose = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1), .pace = 1, .stride = 1.1, .pitch = 0.22 };
    pose.shot = .{ .windup = 0.73 };
    const loaded = pose.muzzle();
    const loaded_shell = pose.motion().shell().point(shell_center.add(up));
    const release = pose.releaseMuzzle();
    try std.testing.expect(release.z - loaded.z > 0.65 * scale and loaded.y > release.y);
    pose.shot = .{ .windup = 1 };
    dress(pose, false, &mesh);
    const at_release = try std.testing.allocator.dupe(paper.Vertex, mesh.vertices.items);
    defer std.testing.allocator.free(at_release);
    pose.shot = .{ .recover = 0 };
    dress(pose, false, &mesh);
    for (at_release, mesh.vertices.items) |a, b| try std.testing.expectEqual(a.p, b.p);
    try std.testing.expectEqual(release, pose.muzzle());
    try std.testing.expect(pose.motion().shell().point(shell_center.add(up)).z - loaded_shell.z > 0.55);
    pose.shot = .{ .recover = 0.14 };
    try std.testing.expect(release.z - pose.muzzle().z > 0.50 * scale);
    pose.shot = .{ .recover = 0.49 };
    const rebound = pose.muzzle();
    pose.shot = .{ .recover = 0.75 };
    pose.pace = 0;
    try std.testing.expect(rebound.z > pose.muzzle().z + 0.06 * scale);
}
