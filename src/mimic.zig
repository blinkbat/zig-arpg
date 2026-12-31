const std = @import("std");
const V = @import("raylib").Vector3;
const v = V.init;
const calc = @import("calc.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");
const chest = @import("chest.zig");
const arena = @import("arena.zig");
const ai = @import("foe_ai.zig");
const fx = @import("fx.zig");
const grab = @import("grab.zig");
const Foe = @import("foe.zig").Foe;
const combat = @import("combat.zig");
const sim_time = @import("sim_time.zig");
const tick = sim_time.tick;
const ease = calc.ease;
const lerp = std.math.lerp;
const model = @import("creature_figure.zig");
const Pen = model.Figure;
const h = chest.body_height;
const d = chest.half_depth;
const w = chest.half_width;

pub const sides = [_]f32{ -1, 1 };
pub const Move = enum {
    reveal,
    bite,
    lash,
    backhand,
    grab,

    pub fn strikingSide(move: Move) f32 {
        return switch (move) {
            .lash => -1,
            .backhand => 1,
            .reveal, .bite, .grab => 0,
        };
    }
};
pub const hop = ai.Hop{ .reach = 1.65, .coil = 0.125, .flight = 0.215, .apex = 0.24, .duration = 0.41 };
pub const commit = 0.68;
pub const corpse_hold = 0.95;
pub const swipe_tint: u24 = 0xe96daf;
pub const lash_length = 3.25;
pub const lash_trigger = lash_length + 0.20;
pub const grab_length = 1.52;
pub const bite_length = 0.91;
pub const bite_radius = 0.08;
pub const lash_radius = 0.12;
const grown = 1.4;
const burst_start = 0.67;
pub const burst_at = 0.72;
const burst_peak = 0.84;
const shut_at = 0.65;
const triangle_budget = 900;
const close_time = 0.64;
pub const crush_at = 0.55;
const let_go = 0.84;

pub const hold = grab.Hold{
    .blow = @import("foe.zig").blowIndex(Move, .grab),
    .crushes = &.{crush_at},
    .let_go = let_go,
    .missed = 1.04,
    .clearance = 2.45,
    .at = squeezed,
};

fn squeezed(t: f32) grab.Grip {
    const held = calc.window(t, 0, 0.17, 0.68, let_go);
    const pressure = 0.45 * calc.window(t, 0.14, 0.26, 0.26, 0.38) + calc.window(t, 0.38, crush_at, 0.61, 0.75);
    return .{
        .hold = held,
        .lift = 0.42 * calc.window(t, 0.07, 0.33, 0.63, let_go) - 0.084 * pressure,
        .pressure = pressure,
        .struggle = held * @sin(48 * t) * (1 - 0.7 * pressure),
    };
}

pub fn revealing(f: *const Foe) bool {
    return f.state == .windup and f.using(Move, .reveal);
}

pub fn followUp(f: *Foe) bool {
    if (f.timer > 0 or !f.using(Move, .lash)) return false;
    f.windUpMove(Move, .backhand);
    return true;
}

pub fn close(f: *Foe) void {
    f.stride = 0;
    sim_time.countDownBy(&f.hop_height, 4);
    f.velocity = v(0, 0, 0);
    const left = @min(close_time, f.return_left);
    const closed = arena.facingOf(f.latch_yaw);
    f.face = calc.turnShare(f.face, closed, @min(1, tick / @max(tick, left)));
    f.return_left = left - tick;
    if (f.return_left > 0) return;
    f.home = f.pos;
    f.restartPursuit(.idle);
}

const Shape = struct {
    size: f32 = grown,
    reveal: f32 = 1,
    unfurl: f32 = 1,

    fn of(f: *const Foe) Shape {
        if (f.state == .idle) return .{ .size = 1, .reveal = 0, .unfurl = 0 };
        if (f.state == .returning) {
            const t = ease(f.return_left, 0, close_time);
            return .{ .size = std.math.lerp(1, grown, t), .reveal = t, .unfurl = t };
        }
        if (revealing(f)) {
            const t = f.attackProgress();
            const pulse = 0.074 * calc.window(t, 0, 0.16, 0.16, 0.32) + 0.085 * calc.window(t, 0.32, 0.5, 0.5, burst_start);
            const burst = 0.1 * calc.window(t, burst_start, burst_peak, burst_peak, 1);
            return .{
                .size = 1 + pulse + burst + (grown - 1) * ease(t, 0.23, burst_peak),
                .reveal = lidLift(t),
                .unfurl = ease(t, 0.14, 0.86),
            };
        }
        const from = f.reopening orelse return .{};
        const t = ease(from.age, 0, Reopening.time);
        return .{
            .size = std.math.lerp(from.shape.size, grown, t),
            .reveal = std.math.lerp(from.shape.reveal, 1, t),
            .unfurl = std.math.lerp(from.shape.unfurl, 1, t),
        };
    }
};

pub const Reopening = struct {
    shape: Shape,
    age: f32 = 0,

    pub const time = 0.5 * close_time;
};

pub fn reopen(f: *Foe) void {
    if (f.state == .returning or revealing(f)) f.reopening = .{ .shape = .of(f) };
}

fn lidLift(t: f32) f32 {
    const crack = 0.083;
    return crack * ease(t, 0.17, 0.57) + (1 - crack) * ease(t, burst_start, burst_peak);
}

fn life(age: f32) f32 {
    return 1 - ease(age, 0.05, shut_at);
}

pub fn size(f: *const Foe) f32 {
    return std.math.lerp(1, Shape.of(f).size, life(f.slain orelse 0));
}

pub fn marks(f: *const Foe) paper.Marks {
    const scale = size(f);
    const lift = Shape.of(f).reveal * life(f.slain orelse 0);
    return .{ .bar = f.hop_height + scale * (0.83 + 0.64 * lift), .lock = f.hop_height + scale * (0.36 + 0.38 * lift) };
}

pub fn pursue(f: *Foe, goal: V, area: *arena.Arena, effects: *fx.Effects) void {
    if (f.stride == 0 and f.state == .chase and combat.clearLevelTorso(f.pos, goal, area)) {
        const distance = calc.distXZ(f.pos, goal);
        const close_enough = distance <= f.blowFor(Move, .bite).trigger;
        const grab_ready = distance <= f.blowFor(Move, .grab).trigger and f.ready(Move, .grab);
        const lash_ready = distance <= f.blowFor(Move, .lash).trigger and f.ready(Move, .lash);
        if ((close_enough or grab_ready or lash_ready) and !f.alignTo(goal)) return;
        if (grab_ready and (!close_enough or f.using(Move, .bite) or !f.ready(Move, .bite))) return f.windUpMove(Move, .grab);
        if (close_enough) {
            if (f.ready(Move, .bite)) f.windUpMove(Move, .bite);
            return;
        }
        if (lash_ready) return f.windUpMove(Move, .lash);
    }
    if (!hop.advance(f, goal, area) or fx.splashAt(effects, f.pos, area, 10, 0.85)) return;
    for (sides) |side| {
        const out = calc.rightXZ(f.face).scale(side);
        effects.burst(.landing_dust, f.pos.add(out.scale(w * grown)), out, 5, 0.68);
    }
}

pub fn erupt(f: *const Foe, effects: *fx.Effects) void {
    const at = f.pos.add(v(0, h * size(f), 0));
    for (sides) |side| {
        const out = calc.rightXZ(f.face).scale(side);
        const seam = at.add(out.scale(0.35));
        effects.burstAt(.splinter, seam, out, 7, 1.18);
        effects.burstAt(.violet_spore, seam, out, 6, 0.82);
    }
    effects.burstAt(.ichor, at.add(f.face.scale(d)), f.face, 6, 0.7);
}

pub fn strike(f: *Foe, prey: ai.Prey, time: f32, area: *arena.Arena) ?ai.Hit {
    const move = f.currentMove(Move);
    if (move == .grab and f.attackProgress() < commit) f.turnTo(prey.pos, 4.5);
    const before = if (move.strikingSide() != 0) Pose.of(f, time - tick) else null;
    f.timer -= tick;
    if (move == .reveal or move == .grab or f.landed or !prey.vulnerable or f.attackProgress() <= commit) return null;
    if (!combat.clearTorso(f.pos, prey.pos, area)) return null;
    const now = Pose.of(f, time);
    const hit = switch (move) {
        .reveal, .grab => unreachable,
        .bite => bite: {
            const jaw = now.biteContact() orelse return null;
            break :bite prey.touchedBy(jaw[0], jaw[1], bite_radius);
        },
        .lash, .backhand => now.lashTouches(before.?, prey),
    };
    if (!hit) return null;
    f.landed = true;
    return f.hitOf(f.attack(), calc.dirXZ(f.pos, prey.pos));
}

const nodes = 13;
const rear_nodes = 12;
const Arm = [nodes]V;

fn fraction(i: usize) f32 {
    return @as(f32, @floatFromInt(i)) / (nodes - 1);
}

const Flex = struct {
    shoot: f32 = 0,
    reel: f32 = 0,
    hold: f32 = 0,

    fn extension(m: Flex, u: f32) f32 {
        return ease(m.shoot, 0.16 * u, 0.77 + 0.23 * u) * (1 - ease(m.reel, 0.21 * u, 0.68 + 0.32 * u));
    }

    fn bunch(m: Flex, u: f32) f32 {
        const t = m.reel - 0.27 * u;
        return calc.window(t, 0, 0.23, 0.26, 0.70);
    }

    fn radius(m: Flex, u: f32) f32 {
        const rest = 0.009 + 0.112 * (1 - u) * (1 - 0.44 * u);
        const swell = 0.045 * m.hold + 0.019 * m.bunch(u) - 0.014 * m.extension(u);
        return rest + swell * calc.arch(u);
    }
};

pub const Pose = struct {
    pos: V,
    face: V,
    fitting: wardrobe.Fitting = .{},
    clock: f32 = 0,
    seed: u64 = 0,
    scale: f32 = grown,
    unfurl: f32 = 1,
    reveal: f32 = 1,
    gape: f32 = 1,
    snap: f32 = 0,
    coil: f32 = 0,
    flick: f32 = 0,
    lid_shift: f32 = 0,
    lash: Flex = .{},
    pitch: f32 = 0,
    air: f32 = 0,
    peek: f32 = 0,
    side: f32 = 0,
    grab: f32 = 0,
    victim: V = v(0, 0, 1),
    squeeze: grab.Grip = .{},
    warp: f32 = 1,

    pub fn of(f: *const Foe, time: f32) Pose {
        const age = f.slain orelse 0;
        var p = Pose{
            .pos = f.pos.add(v(0, arena.floor_y + f.hop_height, 0)),
            .face = f.face,
            .fitting = f.fitting,
            .seed = f.mimic_seed,
            .scale = size(f),
            .clock = f.lifeClock(time),
            .air = f.hop_height / hop.apex,
        };
        if (f.state == .idle) {
            const cycle = @mod(p.clock + @as(f32, @floatFromInt(p.seed % 137)) * 0.1, 5);
            p.peek = calc.window(cycle, 2.9, 3.18, 3.79, 3.91) * life(age);
            p.clock = 0;
            p.unfurl = 0;
            p.reveal = 0;
            p.warp = 0;
            return p;
        }
        const shape = Shape.of(f);
        p.reveal = shape.reveal;
        p.unfurl = shape.unfurl;
        if (f.state == .windup or f.state == .recover) {
            const t = f.attackProgress();
            const back = if (f.state == .recover) f.recoverProgress() else 0;
            const load = calc.window(t, 0, commit, commit, 1);
            const drive = ease(t, commit, 1) * (1 - ease(back, 0.10, 0.82));
            switch (f.currentMove(Move)) {
                .reveal => p.gape += 0.23 * calc.window(t, burst_start, burst_peak, burst_peak, 1),
                .bite => {
                    p.gape += 0.32 * load + 0.17 * calc.window(back, 0.28, 0.62, 0.64, 0.95);
                    p.snap = drive;
                    p.pitch = 0.10 * calc.window(back, 0, 0.16, 0.20, 0.47);
                    p.coil = 0.54 * calc.window(back, 0.04, 0.29, 0.32, 0.68);
                    p.flick = calc.window(back, 0.09, 0.35, 0.38, 0.72) - 0.38 * calc.window(back, 0.58, 0.76, 0.78, 1);
                    p.pitch -= 0.12 * calc.window(back, 0.32, 0.56, 0.58, 0.91);
                },
                .lash, .backhand => |move| {
                    p.side = move.strikingSide();
                    p.coil = ease(t, 0, commit) * (1 - ease(back, 0, 0.35));
                    p.lash = .{ .shoot = calc.ramp(t, commit, 1), .reel = back };
                    p.gape += 0.20 * load - 0.23 * drive;
                },
                .grab => {
                    const caught = f.grabLanded();
                    if (caught and !f.gripping()) p = p.around(f.grab_anchor.?);
                    p.squeeze = if (caught) squeezed(back) else .{};
                    const release = if (caught) ease(back, 0.71, let_go) else ease(back, 0, 0.32);
                    p.grab = ease(t, commit, 1) * (1 - release);
                    p.coil = load;
                    p.gape += 0.23 * p.coil - 0.32 * p.squeeze.pressure;
                },
            }
        } else if (f.state.disrupted()) {
            if (f.state != .stagger) {
                const sag = if (f.state == .fallen) 1 else f.stunDrag();
                p.gape -= (0.48 - 0.08 * @sin(6 * p.clock)) * sag;
                p.coil = 0.34 * f.stunWeight();
            }
        } else if (f.stride > 0) {
            const land = hop.coil + hop.flight;
            const rock = calc.window(f.stride, 0, hop.coil * 0.64, hop.coil * 0.64, hop.coil);
            const thrust = calc.window(f.stride, hop.coil * 0.72, hop.coil + 0.04, hop.coil + 0.08, land);
            const impact = calc.window(f.stride, land - 0.055, land, land, hop.duration);
            p.pitch = -0.20 * rock + 0.24 * thrust + 0.075 * impact;
            p.gape += 0.21 * thrust - 0.34 * rock - 0.37 * impact;
        }
        const hit = f.recoil();
        p.pitch -= 0.15 * hit.kick;
        p.gape += 0.15 * hit.kick - 0.36 * hit.follow + 0.14 * hit.rebound;
        p.flick += 0.6 * hit.follow - 0.33 * hit.rebound;
        p.lid_shift = 0.12 * hit.side * life(age);
        p.pitch *= life(age);
        p.reveal *= life(age);
        p.unfurl *= 1 - ease(age, 0.14, shut_at);
        p.warp = p.reveal * (1.52 + 2.5 * @max(0, p.gape - 1));
        if (p.reveal == 0 and p.unfurl == 0) p.clock = 0;
        return p;
    }

    fn biteOffset(p: Pose) f32 {
        return (bite_length / p.scale - d) * p.snap * p.reveal;
    }

    fn shell(p: Pose) chest.Pose {
        const lift = p.reveal * p.gape * (1 + 0.042 * @sin(p.clock * 4));
        const bite = p.reveal * p.snap;
        return .{
            .pos = p.pos,
            .turn = .{ .c = p.face.z, .s = p.face.x },
            .open = 0.31 * lift * (1 - p.snap) + 0.108 * p.peek,
            .warp = p.warp,
            .lid_offset = v(p.lid_shift, 0.47 * lift - 0.33 * bite, -0.13 * lift * (1 - p.snap) + p.biteOffset()),
            .fitting = p.fitting,
        };
    }

    fn frame(p: Pose) paper.Frame {
        var f = model.frameOf(p.pos, p.face).scaled(p.scale);
        if (p.pitch != 0) {
            const pivot = v(0, 0, std.math.sign(p.pitch) * d);
            var tilt = paper.Frame.turned(v(0, 0, 0), 0, -p.pitch, 0);
            tilt.origin = pivot.subtract(tilt.vector(pivot));
            return f.nested(tilt);
        }
        return f;
    }

    pub fn biteContact(p: Pose) ?[2]V {
        return if (p.snap >= 0.68) p.jaw() else null;
    }

    pub fn jaw(p: Pose) [2]V {
        const lid = p.shell();
        const rig = p.frame();
        return .{ rig.point(lid.hinged(v(-0.34, h, d))), rig.point(lid.hinged(v(0.34, h, d))) };
    }

    pub fn around(p: Pose, victim: V) Pose {
        var pose = p;
        pose.victim = @import("melee.zig").localPoint(p.pos, p.face, victim).scale(1 / p.scale);
        return pose;
    }

    fn wrap(p: Pose, start: V, side: f32, u: f32) V {
        const q = p.squeeze;
        const t = calc.ramp(u, 0.27, 1);
        const radius = (0.48 - 0.048 * q.hold - 0.055 * q.pressure) / p.scale;
        const depth = radius - (if (side > 0) @as(f32, 0.055) else 0) * q.hold / p.scale;
        const angle = lerp(-0.86, 1.28 + 2.63 * q.hold, t);
        const center = v(0, 0, grab_length / p.scale).lerp(p.victim, ease(q.hold, 0, 0.66));
        const ring = center.add(v(
            side * radius * @cos(angle),
            (0.84 + q.lift + side * 0.117 + 0.15 * (t - 0.5)) / p.scale,
            depth * @sin(angle),
        ));
        if (u >= 0.27) return ring;
        const lead = ring.subtract(v(side * 0.14, 0, 0.12));
        const s = u / 0.27;
        return start.lerp(lead, s).lerp(lead.lerp(ring, s), s);
    }

    fn flex(p: Pose, side: f32) Flex {
        return if (p.side == side) p.lash else .{ .hold = p.squeeze.hold };
    }

    fn arm(p: Pose, side: f32) Arm {
        var path: Arm = undefined;
        const phase = p.clock * (6.1 + 0.55 * side) + 1.7 * side;
        const root = v(side * 0.37, h, 0.04);
        const start = root.add(v(0, 0.19 * p.reveal * (1 - p.snap), 0.05));
        const out = ease(p.unfurl, 0.06 + 0.05 * side, 0.94 + 0.05 * side);
        const motion = p.flex(side);
        const coil = if (p.side == 0 or p.side == side) p.coil else 0;
        const step = out * (1.52 - 0.07 * side) / (nodes - 1);
        var free = start;
        for (&path, 0..) |*point, i| {
            const u = fraction(i) * out;
            const angle = phase - 6.4 * u;
            const wave = @sin(angle);
            const curl = @cos(angle);
            const arch = calc.arch(u);
            if (i != 0) {
                const swing = 0.08 + 2.41 * ease(u, 0, 0.67) - 1.65 * ease(u, 0.69, 1) + (0.34 + 0.55 * u) * wave;
                free.x += side * step * @cos(swing);
                free.z += step * @sin(swing);
            }
            free.y = start.y - (0.24 - 0.07 * side) * arch + 0.12 * @sin(5.55 * u) - 0.08 * u + (0.24 * u + 0.07 * arch) * curl;
            const drawn = start.add(v(side * (0.79 * @sin(3.7 * u) + (0.62 + 0.16 * wave) * u), (0.72 + 0.18 * curl) * u, (-0.73 + 0.15 * wave) * u));
            var a = free.lerp(drawn, coil);
            if (motion.shoot > 0) {
                const stretch = motion.extension(u);
                const bend = arch * (0.23 * calc.arch(stretch) + 0.31 * motion.bunch(u));
                const ripple = 8.7 * u - 4.2 * motion.shoot - 8.3 * motion.reel + 0.54 * side;
                const stretched = v(
                    lerp(start.x, -side * 0.11 / p.scale, u) + side * 0.14 * arch,
                    start.y + 0.16 * arch + (0.12 * side - 0.08) * u,
                    lerp(start.z, lash_length / p.scale, u),
                );
                const sweep_out = calc.arch(stretch) * (1 - ease(motion.reel, 0, 0.21));
                const follow = calc.window(motion.reel, 0, 0.28, 0.28, 0.94);
                a = a.lerp(stretched, stretch);
                a.x += side * (u * (1.12 * sweep_out - 0.47 * follow) + bend * @sin(ripple));
                a.y += 0.64 * bend * @cos(ripple);
            }
            if (p.grab > 0) {
                const wrap_at = ease(p.grab, 0.13 * u, 0.86 + 0.14 * u);
                a = a.lerp(p.wrap(start, side, u), wrap_at);
                a.y += 0.036 * wrap_at * u * curl;
            }
            a.z += p.biteOffset() * (1 - 0.69 * u) - 0.42 * u * p.air;
            a.y = @max(0.075 + p.pitch * a.z, a.y + u * p.air * 0.19);
            point.* = root.lerp(a, ease(out, 0, 0.18));
        }
        return path;
    }

    fn rearCount(p: Pose) usize {
        return 2 + (p.seed +% 1) % 3;
    }

    fn tendril(p: Pose, index: usize) [rear_nodes]V {
        var path: [rear_nodes]V = undefined;
        const side: f32 = if (index % 2 == 0) -1 else 1;
        const outer = index < 2;
        const seed = calc.scatter((p.seed % 4096) * 4 + index);
        const phase = p.clock * (4.6 + 1.9 * seed) + seed * std.math.tau + 1.3 * side;
        const out = ease(p.unfurl, 0.03 + 0.3 * seed, 0.9 + 0.1 * seed);
        const root = v(side * (if (outer) @as(f32, 0.30) else 0.092), h, -0.19);
        const length: f32 = if (outer) 1.52 else 1.38;
        const step = out * (length + 0.13 * seed) / (rear_nodes - 1);
        const fan: f32 = if (outer) 1.22 else 0.33;
        const lift = p.reveal * (1 - 0.58 * p.snap) * (0.86 + 0.19 * seed);
        path[0] = root;
        for (1..rear_nodes) |i| {
            const u = out * (@as(f32, @floatFromInt(i)) - 0.5) / (rear_nodes - 1);
            const wave = phase - 5.6 * u + p.flick * (0.7 + 0.86 * u);
            const free = ease(u, 0, 0.46);
            const yaw = fan * (0.61 + 0.39 * free) + free * (0.69 * @sin(wave) - 0.48 * p.air) - 1.08 * ease(u, 0.37, 1);
            const pitch = lift * (0.31 + 0.69 * free) * (1 - ease(u, 0.31, 0.94)) + free * (0.60 * @cos(wave) - 0.61 * ease(u, 0.38, 1));
            const direction = calc.heading(yaw, pitch);
            const at = path[i - 1].add(v(side * direction.x, direction.y, -direction.z).scale(step));
            path[i] = v(at.x, @max(0.06 + p.pitch * at.z, at.y), at.z);
        }
        return path;
    }

    pub fn edge(p: Pose, side: f32) [2]V {
        const path = p.arm(side);
        const rig = p.frame();
        return .{ rig.point(path[nodes - 3]), rig.point(path[nodes - 1]) };
    }

    fn lashTouches(now: Pose, before: Pose, prey: ai.Prey) bool {
        const past = before.frame();
        const rig = now.frame();
        const a = before.arm(now.side);
        const b = now.arm(now.side);
        for (1..nodes) |i| {
            const at = rig.point(b[i]);
            const radius = now.lash.radius(fraction(i)) * now.scale;
            if (prey.touchedBy(past.point(a[i]), at, radius) or prey.touchedBy(rig.point(b[i - 1]), at, radius)) return true;
        }
        return false;
    }

    pub fn bounds(p: Pose) paper.Bounds {
        return .{ .center = p.pos.add(v(0, 0.63 * p.scale, 0)), .radius = if (p.lash.shoot > 0) lash_length + 0.2 else if (p.unfurl == 0) 1 else 2.0 * p.scale };
    }
};

fn sucker(p: Pen, center: V, axis: V, normal: V, radius: f32) void {
    const across = normal.crossProduct(axis);
    const base = center.add(normal.scale(0.68 * radius));
    const top = center.add(normal.scale(1.16 * radius));
    const rim = paper.section(4, top, axis, across, radius * 0.61, radius * 0.57);
    p.join(&paper.section(4, base, axis, across, radius * 0.68, radius * 0.64), &rim, 0xb45b82);
    p.fan(center.add(normal.scale(0.87 * radius)), &rim, 0x581c4b);
}

fn tentacle(p: Pen, comptime front: bool, path: *const [if (front) nodes else rear_nodes]V, width: f32, motion: Flex) void {
    const colors = if (front) [_]u24{ 0x582473, 0x431658, 0x32113f, 0x882d61 } else [_]u24{ 0x582473, 0x32113f, 0x882d61 };
    var previous: [colors.len]V = undefined;
    var up = v(0, 1, 0);
    for (path, 0..) |center, i| {
        if (i == path.len - 1) return p.fan(center, &previous, colors[0]);
        const delta = path[i + 1].subtract(path[i -| 1]);
        if (delta.length() < 0.00001) break;
        const axis = delta.normalize();
        const basis = paper.basis(axis, up, 0.98);
        up = basis.y;
        const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(path.len - 1));
        const radius = motion.radius(t) * width;
        const ring = paper.section(colors.len, center, basis.x, basis.y, radius, radius);
        if (front and i >= 2 and i <= 5) {
            sucker(p, center, axis, up, radius);
        }
        if (i != 0) {
            for (colors, 0..) |color, j| {
                const k = (j + 1) % ring.len;
                p.quad(previous[j], previous[k], ring[k], ring[j], color);
            }
        }
        previous = ring;
    }
}

fn wart(p: Pen, at: V, b: V, c: V, radius: f32) void {
    const x = b.subtract(at).normalize();
    var out = x.crossProduct(c.subtract(at)).normalize();
    if (out.z < 0) out = out.negate();
    const edge = paper.section(4, at, x, out.crossProduct(x), radius, radius * 0.85);
    p.fan(at.add(out.scale(radius * 0.64)), &edge, 0x612457);
}

const Maw = struct {
    rise: f32,
    jaw: f32,
    top: V,
    flare: f32,

    fn at(m: Maw, x: f32, height: f32, bulge: f32) V {
        return v(x, h + height * m.rise, lerp(m.jaw, m.top.z, height) + bulge * m.flare);
    }

    fn eye(m: Maw, p: Pen, s: f32, panel: [5]V) void {
        const tilt = 0.014 * s;
        const socket = [_]V{
            m.at(s * 0.053, 0.766, 0.156),
            m.at(s * 0.184, 0.692 + tilt, 0.156),
            m.at(s * 0.315, 0.724, 0.09),
            m.at(s * 0.365, 0.893 + tilt, 0.057),
            m.at(s * 0.268, 0.867 + tilt, 0.142),
        };
        const slit = [_]V{
            m.at(s * 0.124, 0.771, 0.094),
            m.at(s * 0.187, 0.74 + tilt, 0.086),
            m.at(s * 0.244, 0.759, 0.076),
            m.at(s * 0.284, 0.824 + tilt, 0.061),
            m.at(s * 0.226, 0.813 + tilt, 0.091),
        };
        p.join(&panel, &socket, 0x371447);
        if (m.flare > 0.18) {
            const cheek = panel[1].lerp(panel[2], if (s > 0) 0.32 else 0.59);
            wart(p, cheek.lerp(socket[2], 0.3), panel[1], panel[2], 0.032 * m.flare);
        }
        p.join(&socket, &slit, 0x1c0929);
        const center = m.at(s * 0.206, 0.781 + tilt, 0.097);
        if (m.flare < 0.42) return p.fan(center, &slit, 0x250d28);
        const iris = p.banded(wardrobe.eye_glow_band);
        for (slit, 0..) |a, i| iris.tri(center, a, slit[(i + 1) % slit.len], if (i == 1 or i == 4) 0xff7ab2 else 0xff1456);
    }

    fn fang(m: Maw, p: Pen, gum: V, radius: f32, length: f32, hook: f32) void {
        const root = gum.add(v(0, -0.015 * m.rise, -0.039 * m.flare));
        const bend = gum.add(v(-hook * 0.23, m.rise * length * 0.37, 0.016 * m.flare));
        const tip = gum.add(v(hook, m.rise * length, -0.049 * m.flare));
        const x = v(0.82, 0, 0.57 * m.flare);
        const z = v(-0.57, 0, 0.82 * m.flare);
        const base = paper.section(4, root, x, z, radius, radius);
        const mid = paper.section(4, bend, x, z, radius * 0.59, radius * 0.53);
        p.join(&base, &mid, 0xc5ab7d);
        p.fan(tip, &mid, 0xf3dfa8);
    }
};

fn face(p: Pen, pose: Pose, lid: chest.Pose) void {
    const top = lid.hinged(v(0, h, d));
    const back = lid.hinged(v(0, h, -d));
    const m = Maw{
        .rise = top.y - h,
        .top = top,
        .jaw = d + pose.biteOffset(),
        .flare = pose.reveal,
    };
    const floor = m.at(-0.019, -0.028, 0.117);
    const crown = m.at(0.009, 0.656, 0.191);
    const throat = v(-0.026, h + 0.28 * m.rise, lerp(m.jaw, back.z, 0.74));
    for (sides) |s| {
        const lip = [_]V{
            floor,
            m.at(0.292 * s, 0.041 + s * 0.028, 0.109),
            m.at(0.414 * s, 0.284 - s * 0.051, 0.06),
            m.at(0.331 * s, 0.546 + s * 0.024, 0.118),
            crown,
        };
        var gum: [lip.len]V = undefined;
        var gullet: [lip.len]V = undefined;
        for (lip, 0..) |point, i| {
            gum[i] = point.lerp(m.at(0, 0.29, 0.14), 0.136).add(v(0, 0, 0.033 * m.flare));
            gullet[i] = gum[i].lerp(throat, 0.61).add(v(0, 0.083 * m.rise, -0.054));
            if (i == 0) continue;
            const a = gum[i - 1].lerp(gullet[i - 1], 0.32);
            const b = gum[i].lerp(gullet[i], 0.32);
            p.quad(lip[i - 1], point, gum[i], gum[i - 1], 0x692047);
            p.quad(gum[i - 1], gum[i], b, a, if (i == 1) 0x631c3c else 0x410d34);
            p.quad(a, b, gullet[i], gullet[i - 1], 0x270923);
            p.tri(gullet[i - 1], gullet[i], throat, 0x14071e);
        }
        const temple = m.at(s * 0.441, 0.773, 0.037);
        const corner = lid.hinged(v(s * 0.39, h, d));
        m.eye(p, s, .{ crown, lip[3], temple, corner, top });
        const ridge = [_]V{ lip[1], lip[2], lip[3], temple, corner };
        const width = [_]f32{ 0.386, 0.52, 0.424, 0.493, 0.375 };
        var last: [5]V = undefined;
        for (ridge, width, 0..) |a, r, i| {
            const u = @as(f32, @floatFromInt(i)) / 4;
            const spine = v(0, lerp(h, back.y, u), lerp(-0.23, back.z, u) - 0.112 * calc.arch(u) * m.flare);
            const b = spine.lerp(a, 0.73);
            const c = spine.lerp(a, 0.41);
            const fold = [_]V{
                a,
                v(s * r, b.y, b.z),
                v(s * r * 1.03, c.y, c.z),
                spine.add(v(s * r * 0.71, 0, 0.048)),
                spine,
            };
            if (i != 0) {
                for (1..fold.len) |j| p.quad(last[j - 1], last[j], fold[j], fold[j - 1], ([_]u24{ 0x4e185a, 0x331141, 0x55165c, 0x321247 })[i - 1]);
                if (i == 2 and m.flare > 0.18) {
                    const flank = last[0].lerp(last[1], 0.55);
                    wart(p, flank.lerp(fold[1], 0.51), last[0], last[1], 0.041 * m.flare);
                }
            }
            last = fold;
        }
        p.quad(v(0, h, d), v(s * 0.36, h, d), lip[1], floor, 0x54165e);
        const lower = gum[0];
        m.fang(p, lower.lerp(gum[1], 0.19), 0.049, if (s < 0) 0.141 else 0.218, s * 0.026);
        m.fang(p, lower.lerp(gum[1], 0.59), 0.057, if (s < 0) 0.298 else 0.164, -s * 0.036);
        m.fang(p, gum[1].lerp(gum[2], 0.13), 0.077, if (s < 0) 0.302 else 0.375, -s * 0.055);
    }
}

fn cracks(p: Pen, lid: chest.Pose) void {
    for (sides) |s| {
        const x = (if (s > 0) @as(f32, 0.315) else 0.244) * s;
        const end = if (s > 0) @as(f32, 0.031) else 0.104;
        const path = [_]V{ v(x, h, d), v(x - s * 0.064, 0.29, d), v(x - s * 0.013, 0.26, d), v(x - s * 0.115, end, d) };
        var a: V = undefined;
        var b: V = undefined;
        for (path, 0..) |at, i| {
            const cut = (3 - @as(f32, @floatFromInt(i))) * 0.006 * lid.warp;
            const left = lid.board(at.add(v(-cut, 0, 0.009)));
            const right = lid.board(at.add(v(cut, 0, 0.009)));
            if (i > 0) p.quad(a, b, right, left, 0x34142f);
            a = left;
            b = right;
        }
        const split = path[1].add(v(0, 0, 0.009));
        p.tri(lid.board(split), lid.board(split.add(v(s * 0.02 * lid.warp, 0.028 * lid.warp, 0))), lid.board(v(x + s * 0.092, 0.357, d + 0.009)), 0x34142f);
        const edge = s * (w + 0.009);
        const width = 0.017 * lid.warp;
        const z = -0.055 * s;
        const elbow = lid.board(v(edge, 0.269, z));
        const fork = lid.board(v(edge, 0.269 + width, z + width));
        const tip = lid.board(v(edge, 0.241, z + 0.059));
        const notch = lid.board(v(edge, 0.241, z + 0.059 - 0.67 * width));
        p.quad(lid.board(v(edge, h, z + 0.087)), lid.board(v(edge, h, z + 0.087 + 2 * width)), fork, elbow, 0x34142f);
        p.quad(elbow, fork, tip, notch, 0x34142f);
        p.tri(notch, tip, lid.board(v(edge, 0.094, z - 0.096)), 0x34142f);
    }
}

fn peeking(p: Pen, lid: chest.Pose, amount: f32) void {
    const lip = lid.hinged(v(0, h, d));
    const inset = d - 0.022;
    p.quad(v(-w, h, inset), v(w, h, inset), v(w, lip.y, inset), v(-w, lip.y, inset), 0x210b29);
    for (sides) |s| {
        p.tri(v(s * w, h, -d), v(s * w, h, d), v(s * w, lip.y, lip.z), 0x31133c);
        const eye = v(s * 0.158, h + 0.057 * amount, inset + 0.004);
        const slit = [_]V{
            eye.add(v(-s * 0.079, -0.014 * amount, 0)),
            eye.add(v(s * 0.017, -0.021 * amount, 0)),
            eye.add(v(s * 0.085, 0.029 * amount, 0)),
            eye.add(v(s * 0.013, 0.018 * amount, 0)),
        };
        p.banded(wardrobe.eye_glow_band).fan(eye, &slit, 0xff2777);
    }
}

pub fn dress(pose: Pose, flash: bool, mesh: *paper.Mesh) void {
    var lid = pose.shell();
    const rig = pose.frame();
    const awake = pose.scale != 1 or pose.reveal > 0;
    if (awake) {
        lid.pos = v(0, 0, 0);
        lid.turn = .{};
    }
    lid.draw(mesh.start(), flash);
    if (awake) {
        const stain = @import("canvas.zig").rgb(0x56205f);
        for (mesh.vertices.items) |*vertex| {
            vertex.p = rig.point(vertex.p);
            if (!flash) vertex.c = @import("raylib").colorLerp(vertex.c, stain, 0.43 * pose.reveal);
        }
    }
    const p = Pen{ .mesh = mesh, .map = .{ .frame = rig }, .flash = flash };
    if (pose.peek > 0) return peeking(p, lid, pose.peek);
    if (pose.unfurl == 0 and pose.reveal == 0) return;
    if (pose.warp > 0) cracks(p, lid);
    if (pose.reveal > 0) face(p, pose, lid);
    const width = ease(pose.unfurl, 0, 0.35);
    for (sides) |side| tentacle(p, true, &pose.arm(side), width, pose.flex(side));
    for (0..pose.rearCount()) |index| tentacle(p, false, &pose.tendril(index), 0.95 * width, .{});
}

test "mimic uses the shut chest mesh and keeps its feet, eyes and strike edges on the rig" {
    var body = paper.Mesh{};
    defer body.deinit();
    var plain = paper.Mesh{};
    defer plain.deinit();
    var f = Foe.spawn(.mimic, v(2, 1, -3));
    f.face = arena.facingOf(90);
    const closed = Pose.of(&f, 7);
    dress(closed, false, &body);
    const expected = chest.Pose{ .pos = v(2, 1 + arena.floor_y, -3), .turn = .of(90) };
    expected.append(plain.start());
    try std.testing.expectEqualDeep(plain.vertices.items, body.vertices.items);
    try std.testing.expectEqual(closed, Pose.of(&f, 13));
    f.mimic_seed = 1;
    try std.testing.expectEqual(4, Pose.of(&f, 0).rearCount());
    for (std.enums.values(Move)) |move| {
        f.windUpMove(Move, move);
        for (0..41) |i| {
            const t = @as(f32, @floatFromInt(i)) / 40;
            f.setWindupProgress(t);
            const pose = Pose.of(&f, t * 5);
            if (move == .lash) for (sides) |side| {
                const path = pose.arm(side);
                const rig = pose.frame();
                try std.testing.expectEqual([2]V{ rig.point(path[nodes - 3]), rig.point(path[nodes - 1]) }, pose.edge(side));
            };
            for (0..pose.rearCount()) |j| {
                const root = pose.tendril(j)[0];
                try std.testing.expect(@abs(root.x) < w and @abs(root.z) < d and root.y <= h);
            }
            dress(pose, false, &body);
            try std.testing.expect(body.vertices.items.len <= 3 * triangle_budget);
            var low: f32 = std.math.inf(f32);
            var eyes: usize = 0;
            for (body.vertices.items) |vertex| {
                try std.testing.expect(pose.bounds().contains(vertex.p));
                low = @min(low, vertex.p.y);
                if (wardrobe.bandAt(vertex.uv.x) == wardrobe.eye_glow_band) {
                    try std.testing.expectEqual(wardrobe.own_glow, vertex.uv.y);
                    eyes += 1;
                }
            }
            try std.testing.expectApproxEqAbs(expected.pos.y, low, 0.0001);
            if (i == 40) try std.testing.expect(eyes > 0);
        }
        const full = Pose.of(&f, 5);
        if (move == .bite) for (full.jaw()) |point| try std.testing.expectApproxEqAbs(f.pos.x + bite_length, point.x, 0.001);
        if (move.strikingSide() != 0) try std.testing.expectApproxEqAbs(f.pos.x + lash_length, full.edge(full.side)[1].x, 0.001);
    }
    f.hp = 0;
    f.slain = corpse_hold;
    dress(Pose.of(&f, 12), false, &body);
    try std.testing.expectEqualDeep(plain.vertices.items, body.vertices.items);
    f.state = .chase;
    f.stride = hop.coil + hop.flight / 2;
    dress(Pose.of(&f, 12), false, &body);
    try std.testing.expectEqualDeep(plain.vertices.items, body.vertices.items);
    f.stride = 0;
    f.state = .stagger;
    f.setDowntime(combat.stagger_time);
    f.timer /= 2;
    dress(Pose.of(&f, 12), false, &body);
    try std.testing.expectEqualDeep(plain.vertices.items, body.vertices.items);
}

test "a peeking mimic keeps its disguise and only exposes the eyes" {
    var f = Foe.spawn(.mimic, v(0, 0, 0));
    var body = paper.Mesh{};
    defer body.deinit();
    const peek = Pose.of(&f, 8.4);
    try std.testing.expect(peek.peek == 1 and peek.reveal == 0 and peek.unfurl == 0);
    try std.testing.expect(peek.shell().open > 0 and peek.shell().open < 0.15);
    dress(peek, false, &body);
    var eyes: usize = 0;
    for (body.vertices.items) |vertex| {
        if (wardrobe.bandAt(vertex.uv.x) == wardrobe.eye_glow_band) eyes += 1;
        try std.testing.expect(peek.bounds().contains(vertex.p));
    }
    try std.testing.expect(eyes > 0 and f.disguised() and f.marksShown() == 0);
    try std.testing.expectEqual(Pose.of(&f, 0), Pose.of(&f, 9));
    try std.testing.expectEqual(Pose.of(&f, 3.4), Pose.of(&f, 8.4));
    f.mimic_seed = 20;
    try std.testing.expectEqual(0, Pose.of(&f, 8.4).peek);
}

test "mimic pulses, slips its seeded tentacles out first, then bursts open and settles" {
    var f = Foe.spawn(.mimic, v(0, 0, 0));
    const radius = f.girth();
    f.windUpMove(Move, .reveal);
    f.setWindupProgress(0.16);
    const pulse = Pose.of(&f, 0);
    f.setWindupProgress(0.32);
    try std.testing.expect(pulse.scale > size(&f) and pulse.reveal == 0);
    f.setWindupProgress(0.61);
    const sneak = Pose.of(&f, 0);
    try std.testing.expect(sneak.reveal < 0.1 and sneak.arm(1)[3].x > w and sneak.tendril(0)[3].z < -d);
    var body = paper.Mesh{};
    defer body.deinit();
    dress(sneak, false, &body);
    for (body.vertices.items) |vertex| try std.testing.expect(wardrobe.bandAt(vertex.uv.x) != wardrobe.eye_glow_band);
    f.setWindupProgress(0.84);
    const pop = Pose.of(&f, 0);
    try std.testing.expect(pop.reveal > 0.99 and pop.scale > grown and pop.gape > 1);
    f.finishWindup();
    const awake = Pose.of(&f, 0);
    try std.testing.expect(awake.scale > 1.3 and pop.warp > awake.warp);
    try std.testing.expect(awake.shell().board(v(w, h, d)).x > w * 1.1);
    try std.testing.expectApproxEqAbs(radius * grown, f.girth(), 0.0001);
    var counts = std.StaticBitSet(5).initEmpty();
    for (0..32) |seed| {
        f.mimic_seed = seed;
        const pose = Pose.of(&f, 0);
        counts.set(pose.rearCount());
        try std.testing.expectEqual(pose.tendril(0), Pose.of(&f, 0).tendril(0));
        for (0..10) |i| {
            const current = Pose.of(&f, @as(f32, @floatFromInt(i)) / 4);
            dress(current, false, &body);
            try std.testing.expect(body.vertices.items.len <= 3 * triangle_budget);
            for (body.vertices.items) |vertex| {
                try std.testing.expect(current.bounds().contains(vertex.p));
                try std.testing.expect(vertex.p.y >= current.pos.y - 0.0001);
            }
        }
    }
    try std.testing.expect(counts.isSet(2) and counts.isSet(3) and counts.isSet(4));
}

test "a mimic disturbed while opening or folding shut swells back open without a jump" {
    const area = try arena.testArena();
    defer area.destroy();
    const Break = enum { stagger, stun, provoke };
    for ([_]Break{ .stagger, .stun, .provoke, .stun }, [_]@import("foe.zig").FoeState{ .windup, .windup, .returning, .returning }) |by, from| {
        var g = @import("game_fixture.zig").loneFoe(.mimic, 6, area);
        defer g.deinit();
        const f = &g.foes[0];
        if (from == .windup) {
            f.windUpMove(Move, .reveal);
            f.setWindupProgress(0.4);
        } else {
            f.headHome();
            f.return_left = 0.4 * close_time;
        }
        var last = Pose.of(f, 0);
        try std.testing.expect(last.scale < grown and last.reveal < 0.5);
        switch (by) {
            .stagger => f.staggerFromHit(f.max_hp),
            .stun => f.daze(f.stunThreshold()),
            .provoke => f.provoke(),
        }
        try std.testing.expect(f.state != from);
        const start = Pose.of(f, 0);
        try std.testing.expectApproxEqAbs(last.scale, start.scale, 0.0001);
        try std.testing.expectApproxEqAbs(last.reveal, start.reveal, 0.0001);
        try std.testing.expectApproxEqAbs(last.unfurl, start.unfurl, 0.0001);
        for (0..sim_time.ticksOf(Reopening.time) + 1) |_| {
            g.update(.{}, area);
            const now = Pose.of(f, 0);
            try std.testing.expect(@abs(now.scale - last.scale) < 0.03);
            try std.testing.expect(@abs(now.reveal - last.reveal) < 0.05 and @abs(now.unfurl - last.unfurl) < 0.05);
            last = now;
        }
        try std.testing.expect(f.reopening == null and last.reveal == 1 and last.unfurl == 1);
        try std.testing.expectApproxEqAbs(grown, last.scale, 0.0001);
    }
}

test "mimic rocks on its back edge then drives forward and lands flat" {
    var f = Foe.spawn(.mimic, v(2, 0, -3));
    f.state = .chase;
    f.face = arena.facingOf(90);
    const rest = Pose.of(&f, 0).frame();
    const front = v(0, 0, d);
    const rear = v(0, 0, -d);
    f.stride = 0.08;
    const rock = Pose.of(&f, f.stride).frame();
    try std.testing.expect(rock.point(rear).distance(rest.point(rear)) < 0.001);
    try std.testing.expect(rock.point(front).y > rest.origin.y + 0.12);
    f.stride = hop.coil + 0.04;
    const thrust = Pose.of(&f, f.stride).frame();
    try std.testing.expect(thrust.point(v(0, 1, 0)).x > rest.origin.x + 0.25);
    try std.testing.expect(thrust.point(rear).y > thrust.point(front).y);
    var body = paper.Mesh{};
    defer body.deinit();
    for (0..sim_time.ticksOf(hop.duration) + 1) |i| {
        f.stride = @as(f32, @floatFromInt(i)) * tick;
        f.hop_height = hop.apex * calc.arch(calc.ramp(f.stride - hop.coil, 0, hop.flight));
        const pose = Pose.of(&f, f.stride);
        dress(pose, false, &body);
        var low: f32 = std.math.inf(f32);
        for (body.vertices.items) |vertex| {
            try std.testing.expect(pose.bounds().contains(vertex.p));
            low = @min(low, vertex.p.y);
        }
        try std.testing.expectApproxEqAbs(pose.pos.y, low, 0.0001);
    }
    try std.testing.expectEqual(@as(f32, 0), Pose.of(&f, f.stride).pitch);
}

test "mimic arms and rear tendrils keep moving even when drawn back to grab" {
    var f = Foe.spawn(.mimic, v(0, 0, 0));
    f.state = .chase;
    f.mimic_seed = 1;
    for ([_]bool{ false, true }) |grabbing| {
        if (grabbing) {
            f.windUpMove(Move, .grab);
            f.setWindupProgress(commit);
        }
        const a = Pose.of(&f, 0);
        const b = Pose.of(&f, 0.2);
        for (sides) |s| {
            try std.testing.expectEqual(a.arm(s)[0], b.arm(s)[0]);
            try std.testing.expect(a.arm(s)[nodes - 1].distance(b.arm(s)[nodes - 1]) > 0.10);
        }
        for (0..a.rearCount()) |i| {
            try std.testing.expectEqual(a.tendril(i)[0], b.tendril(i)[0]);
            try std.testing.expect(a.tendril(i)[rear_nodes - 1].distance(b.tendril(i)[rear_nodes - 1]) > 0.10);
        }
    }
}

test "mimic rear tentacles bend progressively without stretching or folding at a joint" {
    const rest = Pose{ .pos = v(0, 0, 0), .face = v(0, 0, 1), .seed = 1 };
    for (0..rest.rearCount()) |i| {
        const start = rest.tendril(i);
        const step = start[0].distance(start[1]);
        for (0..120) |frame_index| {
            var pose = rest;
            pose.clock = @as(f32, @floatFromInt(frame_index)) / 60;
            const path = pose.tendril(i);
            for (1..rear_nodes) |j| {
                const delta = path[j].subtract(path[j - 1]);
                try std.testing.expectApproxEqAbs(step, delta.length(), 0.0001);
                if (j > 1) try std.testing.expect(delta.dotProduct(path[j - 1].subtract(path[j - 2])) > 0.72 * step * step);
            }
        }
    }
}

test "mimic grabs outside bite range and catches the hero after bite knockback" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]f32{ 1.6, 1.0 }) |distance| {
        var g = @import("game_fixture.zig").loneFoe(.mimic, distance, area);
        defer g.deinit();
        g.traveler.tips.skipPausing();
        const f = &g.foes[0];
        f.state = .chase;
        g.update(.{}, area);
        const close_range = distance <= f.blowFor(Move, .bite).trigger;
        try std.testing.expect(f.using(Move, if (close_range) .bite else .grab));
        const hp = g.traveler.hp;
        for (0..sim_time.ticksOf(if (close_range) 1.5 else 0.75)) |_| {
            g.update(.{}, area);
            if (g.grabber() != null) break;
        }
        try std.testing.expect(g.grabber() == f);
        try std.testing.expectEqual(if (close_range) f.blowFor(Move, .bite).damage else 0, hp - g.traveler.hp);
        try std.testing.expect(!f.ready(Move, .grab));
    }
}

test "mimic hops into slap range and each committed swing hits at most once" {
    const area = try arena.Arena.loaded(&.{});
    defer area.destroy();
    var g = @import("game_fixture.zig").loneFoe(.mimic, 3.7, area);
    defer g.deinit();
    const f = &g.foes[0];
    f.state = .chase;
    var high: f32 = 0;
    var landed = false;
    for (0..sim_time.ticksOf(hop.duration) + 2) |_| {
        const air = f.hop_height > 0;
        const particles = g.fx.next_particle;
        g.advanceFoe(f, area);
        if (air and f.hop_height == 0) {
            try std.testing.expect(!landed);
            landed = true;
            var left = false;
            var right = false;
            for (g.fx.particles[particles..g.fx.next_particle]) |p| {
                try std.testing.expectEqual(.landing_dust, p.kind);
                if (p.pos.x < f.pos.x - 0.5) left = true;
                if (p.pos.x > f.pos.x + 0.5) right = true;
            }
            try std.testing.expect(left and right);
        } else try std.testing.expectEqual(particles, g.fx.next_particle);
        high = @max(high, f.hop_height);
    }
    try std.testing.expect(landed and high > hop.apex * 0.95 and f.hop_height == 0);
    try std.testing.expectApproxEqAbs(-3.7 + hop.reach, f.pos.z, 0.001);
    try std.testing.expect(f.state == .windup and f.using(Move, .lash));
    for ([_]Move{ .bite, .lash, .backhand }) |move| {
        const reach = f.blowFor(Move, move).trigger;
        for ([_]f32{ 0, 1.5 }) |x| {
            f.windUpMove(Move, move);
            const prey = ai.Prey{ .pos = f.pos.add(v(x, 0, reach)), .radius = arena.actor_radius, .vulnerable = true };
            var hits: usize = 0;
            while (f.timer > 0) {
                if (strike(f, prey, f.attackElapsed(), area)) |hit| {
                    try std.testing.expect(f.attackProgress() > commit);
                    try std.testing.expectEqual(f.attack().damage, hit.damage);
                    hits += 1;
                }
            }
            try std.testing.expectEqual(@as(usize, if (x == 0) 1 else 0), hits);
        }
    }
}
