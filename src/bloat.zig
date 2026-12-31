const std = @import("std");
const rl = @import("raylib");
const paper = @import("paper.zig");
const melee = @import("melee.zig");
const calc = @import("calc.zig");
const Foe = @import("foe.zig").Foe;
const ai = @import("foe_ai.zig");
const arena = @import("arena.zig");
const combat = @import("combat.zig");
const fx = @import("fx.zig");
const time = @import("sim_time.zig");
const tick = time.tick;
const wardrobe = @import("wardrobe.zig");
const Part = wardrobe.Part;
const V = rl.Vector3;
const v = V.init;
const vm = rl.math;
const tau = std.math.tau;

pub const scale: f32 = 0.78;
pub const lift: f32 = 0.45;
const sac_center_y: f32 = 1.33;
pub const burst_height = lift + sac_center_y * scale;
const sac_radii = v(0.63, 0.64, 0.58);
const burst_radius = (sac_radii.x + sac_radii.z) / 2 * scale;
const eye_y: f32 = 0.89;
pub const drip_height: f32 = lift + (sac_center_y - sac_radii.y) * scale;
const drip_back: f32 = 0.19 * scale;
const tendril_count = 5;
const tendril_sides = 5;
const tendril_rings = 7;

pub const cruise_height: f32 = 1.35;
pub const Outcome = enum { use_shared_ai, handled, burst };

pub fn advance(f: *Foe, hero: V, hero_face: V, area: *arena.Arena, random: std.Random, effects: *fx.Effects) Outcome {
    switch (f.state) {
        .chase, .fleeing, .returning => {
            if (ai.pursuitGoal(f, hero, area)) |goal| fly(f, goal, hero_face, area, random, effects);
        },
        .windup => {
            f.timer -= tick;
            if (f.timer <= 0) return .burst;
        },
        else => return .use_shared_ai,
    }
    return .handled;
}

pub const Flyover = struct {
    rear: V,
    descending: bool = false,

    const height = 2.4;
    const climb = 8 * tick;

    pub fn glideSpeed(f: *const Foe) f32 {
        return 2 * f.tune().speed;
    }

    fn plan(from: V, hero: V, face: V, area: *arena.Arena) ?Flyover {
        if (calc.dotXZ(from.subtract(hero), face) < 0 or @abs(from.y - hero.y) > cruise_height) return null;
        const rear = calc.offsetXZ(hero, face, -1);
        if (area.floorClearance(rear) < arena.actor_radius or area.flightFloor(rear) > rear.y) return null;
        if (!combat.clearTorso(hero, rear, area)) return null;
        const high = hero.y + height;
        if (!area.clearStrike(v(from.x, high, from.z), v(rear.x, high, rear.z))) return null;
        return .{ .rear = rear };
    }

    fn advance(pass: *Flyover, f: *Foe, area: *arena.Arena) bool {
        const glide = glideSpeed(f) * tick;
        if (pass.descending) {
            const floor = area.flightFloor(f.pos);
            if (floor > pass.rear.y + combat.level_reach) return true;
            f.pos.y = calc.approach(f.pos.y, @max(floor, pass.rear.y), climb, climb);
            return combat.sameLevel(f.pos, pass.rear);
        }
        f.pos.y = calc.approach(f.pos.y, pass.rear.y + height, climb, climb);
        if (ai.bodiesOverlap(f.pos, pass.rear)) return false;
        const distance = calc.distXZ(f.pos, pass.rear);
        const heading = f.steerToward(pass.rear);
        const next = ai.displace(f.pos, heading, @min(distance, glide), f.tune().gait, area);
        if (calc.distSquaredXZ(next, f.pos) == 0) return true;
        f.pos = next;
        pass.descending = distance <= glide;
        return false;
    }
};

fn fly(f: *Foe, goal: V, hero_face: V, area: *arena.Arena, random: std.Random, effects: *fx.Effects) void {
    const distance = calc.distXZ(f.pos, goal);
    const t = f.tune();
    time.countDown(&f.flight_choice);
    if (f.state == .chase and distance < 3 and f.flight_choice == 0) {
        if (random.float(f32) < 0.35) f.flyover = Flyover.plan(f.pos, goal, hero_face, area);
        f.flight_choice = 3;
    }
    const before = f.pos;
    if (f.flyover) |*pass| {
        if (pass.advance(f, area)) f.flyover = null;
    } else {
        const heading = f.steerToward(goal);
        const approach = calc.ease(distance, 1.5, 3.5);
        const cruise = @max(f.home.y, goal.y) + cruise_height;
        const desired = if (f.state == .returning) cruise else std.math.lerp(goal.y, cruise, approach);
        const stride = @min(distance, t.speed * tick);
        const ahead = area.flightFloor(calc.offsetXZ(f.pos, heading, stride));
        const nose = calc.offsetXZ(f.pos, heading, @min(distance, arena.actor_radius));
        const altitude = @max(desired, ahead, area.rise(nose.x, nose.z));
        f.pos.y = calc.approach(f.pos.y, altitude, 1.5 * tick, 2.4 * tick);
        f.pos = ai.displace(f.pos, heading, stride, f.tune().gait, area);
    }
    f.stride += tick * t.cadence;
    if (f.state == .chase and f.flyover == null and combat.sameLevel(f.pos, goal)) {
        if (ai.chooseBlow(f, goal, distance, area, random)) |i| f.windUp(i);
    }
    if (f.dripDue(calc.distXZ(before, f.pos))) {
        effects.drip(calc.offsetXZ(f.pos, f.face, -drip_back), drip_height, t.fluid);
        const gap = effects.random().float(f32);
        f.drip_distance = 0.25 + 1.5 * gap * gap;
    }
}

pub fn rupture(f: *Foe, effects: *fx.Effects) void {
    f.velocity = v(0, 0, 0);
    effects.rupture(f.pos, burst_height, burst_radius, f.tune().fluid);
}

test "a bloat skips the flyover when already behind or when a gate blocks the landing" {
    const area = try arena.testArena();
    defer area.destroy();
    const face = v(0, 0, -1);
    const gate = area.gates()[0];
    for ([_]V{ v(0, 0, 0), v(gate.x + arena.pillar_x, 0, gate.z - 1) }, [_]f32{ -1, 1 }) |hero, side| {
        var f = Foe.spawn(.bloat, calc.offsetXZ(hero, face, side));
        f.state = .chase;
        var effects = fx.Effects{};
        var prng = std.Random.DefaultPrng.init(0);
        for (0..time.ticksOf(1)) |_| {
            _ = advance(&f, hero, face, area, prng.random(), &effects);
            try std.testing.expect(f.flyover == null and f.pos.y <= cruise_height);
            if (f.state == .windup) break;
        } else return error.MissingWindup;
    }
}

test "a bloat glides over the hero at its glide speed and settles behind" {
    const area = try arena.testArena();
    defer area.destroy();
    const hero = v(0, 0, 0);
    const face = v(0, 0, 1);
    var f = Foe.spawn(.bloat, v(0, 0, 2.5));
    f.state = .chase;
    var pass = Flyover.plan(f.pos, hero, face, area) orelse return error.FlyoverRefused;
    const rear = pass.rear;
    const limit = Flyover.glideSpeed(&f) * tick + 0.0001;
    var overhead = false;
    for (0..time.ticksOf(6)) |_| {
        const before = f.pos;
        const done = pass.advance(&f, area);
        try std.testing.expect(calc.distXZ(before, f.pos) <= limit);
        overhead = overhead or (calc.distXZ(f.pos, hero) < arena.actor_radius and f.pos.y > cruise_height);
        if (done) break;
    } else return error.FlyoverUnfinished;
    try std.testing.expect(overhead);
    try std.testing.expect(ai.bodiesOverlap(f.pos, rear) or calc.distXZ(f.pos, rear) < 0.1);
}

test "a bloat finishes its windup in place even after the hero escapes" {
    const area = try arena.testArena();
    defer area.destroy();
    var effects = fx.Effects{};
    var prng = std.Random.DefaultPrng.init(1);
    var f = Foe.spawn(.bloat, v(0, 0, -1));
    f.pos.y = 0;
    f.state = .chase;
    const face = v(0, 0, -1);
    try std.testing.expectEqual(Outcome.handled, advance(&f, v(0, 0, 0), face, area, prng.random(), &effects));
    try std.testing.expectEqual(.windup, f.state);
    const at = f.pos;
    const away = v(0, 0, 8);
    f.timer = 2 * tick;
    try std.testing.expectEqual(Outcome.handled, advance(&f, away, face, area, prng.random(), &effects));
    try std.testing.expectEqual(Outcome.burst, advance(&f, away, face, area, prng.random(), &effects));
    try std.testing.expectEqual(at, f.pos);
    try std.testing.expect(f.hp > 0);
}

pub const Pose = struct {
    pos: V,
    face: V = v(0, 0, 1),
    phase: f32 = 0,
    swell: f32 = 0,
    shut: f32 = 0,
    whip: f32 = 0,
    bank: f32 = 0,
    fitting: wardrobe.Fitting = .{},

    fn bob(p: Pose) f32 {
        const dip = calc.window(p.swell, 0, 0.26, 0.29, 0.52);
        const surge = calc.window(p.swell, 0.34, 0.62, 0.69, 0.96);
        return lift + scale * (0.07 * @sin(p.phase) - 0.21 * dip + 0.19 * surge);
    }

    pub fn bounds(p: Pose) paper.Bounds {
        return .{ .center = v(p.pos.x, p.pos.y + p.bob() + 1.06 * scale, p.pos.z), .radius = (1.28 + 0.32 * p.swell) * scale };
    }
};

pub const marks = paper.Marks{ .bar = lift + 2.0 * scale, .lock = lift + 1.18 * scale };

const Map = struct {
    pose: Pose,
    bob: f32,
    roll: calc.Rotation,

    pub fn point(m: Map, a: V) V {
        const tilted = m.roll.rollAbout(a, 1.06);
        return melee.worldPoint(m.pose.pos, m.pose.face, m.bob, vm.vector3Scale(tilted, scale));
    }
};

const Paper = paper.Figure(Map);

fn start(pose: Pose, mesh: *paper.Mesh) Paper {
    const list = calc.window(pose.swell, 0, 0.28, 0.32, 0.58) - 0.76 * calc.window(pose.swell, 0.45, 0.67, 0.70, 0.94);
    return .{ .map = .{ .pose = pose, .bob = pose.bob(), .roll = .of(0.39 * list + pose.bank) }, .mesh = mesh.start(), .fitting = pose.fitting };
}

fn lobe(p: Paper, center: V, size: V, color: u24) void {
    const sides = 9;
    const bands = 5;
    var previous: [sides]V = undefined;
    for (1..bands) |row| {
        const phi = @as(f32, @floatFromInt(row)) * std.math.pi / bands;
        const ring = paper.ringFrom(sides, v(center.x, center.y - size.y * @cos(phi), center.z), size.x * @sin(phi), size.z * @sin(phi), 0.22);
        if (row == 1) p.fan(v(center.x, center.y - size.y, center.z), &ring, color) else p.join(&ring, &previous, color);
        previous = ring;
    }
    std.mem.reverse(V, &previous);
    p.fan(v(center.x, center.y + size.y, center.z), &previous, color);
}

fn tendril(p: Paper, angle: f32, index: usize) void {
    var last: [tendril_sides]V = undefined;
    for (0..tendril_rings) |j| {
        const t = @as(f32, @floatFromInt(j)) / (tendril_rings - 1);
        const bend = angle + 1.55 * t + 0.48 * @sin(p.map.pose.phase + angle + 6 * t);
        const flare = calc.window(p.map.pose.swell - 0.12 * t, 0.38, 0.64, 0.69, 0.88);
        const drift = 0.15 + 0.19 * @sin(t * 4.5) + t * (0.24 * p.map.pose.swell + 0.49 * flare);
        const drag = t * t * (0.22 * p.map.pose.whip - 0.18 * calc.window(p.map.pose.swell, 0.08, 0.34, 0.44, 0.77));
        const center = v(0.16 * @cos(angle) + drift * @cos(bend), 0.91 - (0.77 + 0.08 * @sin(angle) - 0.28 * flare) * t, 0.16 * @sin(angle) + drift * @sin(bend) + drag);
        const width = 0.069 * (1 - t) + 0.005;
        const ring = paper.ringFrom(tendril_sides, center, width, width, 0);
        if (j > 0) {
            const ink: u24 = if (index % 2 == 0) Part.tendrils.pigment() else 0x45283e;
            p.join(&last, &ring, ink);
        }
        last = ring;
    }
}

fn core(p: Paper) void {
    const tendrils = p.painted(.tendrils);
    for (0..tendril_count) |i| tendril(tendrils, tau * @as(f32, @floatFromInt(i)) / tendril_count, i);
    lobe(tendrils, v(-0.11, 1.14, 0.02), v(0.22, 0.29, 0.19), 0x6b385f);
    lobe(tendrils, v(0.16, 1.34, -0.08), v(0.16, 0.20, 0.15), 0x915674);
    lobe(tendrils, v(0, 0.88, 0.34), v(0.19, 0.17, 0.13), 0x352039);
    const closed = p.map.pose.shut;
    const open = 1 - closed;
    const eye = p.painted(.bloat_eye);
    lobe(eye, v(0, eye_y, 0.43 - 0.035 * closed), v(0.13, 0.12 * open + 0.005, 0.095 * open), Part.bloat_eye.pigment());
    const lid = paper.lid(10, v(0, eye_y, 0.52), v(1, 0, 0), v(0, 1, 0), 0.14, 0.124, closed);
    tendrils.fan(lid.center, &lid.edge, 0x673653);
}

const glow_segments = 16;

fn membrane(p: Paper) void {
    const skin = p.painted(.sac);
    const swell = p.map.pose.swell;
    const pressure = swell * swell;
    const breath = 1 + 0.027 * @sin(p.map.pose.phase) - 0.10 * @sin(tau * swell) +
        0.38 * pressure + 0.025 * pressure * @sin(38 * swell);
    for (0..rows) |j| for (0..columns) |k| {
        const n = (k + 1) % columns;
        const a = surface[j][k];
        const b = surface[j + 1][k];
        const c = surface[j][n];
        const d = surface[j + 1][n];
        if (j != 0) for ([_]SkinPoint{ a, b, c }) |point| skinVertex(skin, point, breath);
        if (j + 1 != rows) for ([_]SkinPoint{ c, b, d }) |point| skinVertex(skin, point, breath);
    };
    const glow = p.painted(.bloat_eye);
    const eye = v(0, eye_y, 0.525);
    for (0..glow_segments) |k| {
        glow.mesh.tint(Part.bloat_eye.pigment(), calc.toByte((1 - p.map.pose.shut) * (94.0 / 255.0)));
        glow.vertex(eye);
        glow.mesh.tint(Part.bloat_eye.pigment(), 0);
        for (k..k + 2) |i| {
            const a = tau * @as(f32, @floatFromInt(i)) / glow_segments;
            glow.vertex(v(eye.x + 0.23 * @cos(a), eye.y + 0.20 * @sin(a), eye.z - 0.06));
        }
    }
}

fn skinVertex(p: Paper, point: SkinPoint, breath: f32) void {
    p.mesh.tint(point.color, 180);
    p.vertex(vm.vector3Add(v(0, sac_center_y, 0), vm.vector3Scale(point.offset, breath)));
}

const rows = 17;
const columns = 32;
const SkinPoint = struct { offset: V, color: u24 };

// Trace the blisters' outer surface once so each view ray blends a single skin.
const surface = blk: {
    @setEvalBranchQuota(900_000);
    var grid: [rows + 1][columns]SkinPoint = undefined;
    for (0..rows + 1) |j| for (0..columns) |k| {
        const phi = std.math.pi * @as(f32, @floatFromInt(j)) / rows;
        const a = tau * @as(f32, @floatFromInt(k)) / columns;
        const ray = v(@sin(phi) * @cos(a), -@cos(phi), @sin(phi) * @sin(a));
        var extent = 1 / @sqrt(ray.x * ray.x / (sac_radii.x * sac_radii.x) + ray.y * ray.y / (sac_radii.y * sac_radii.y) + ray.z * ray.z / (sac_radii.z * sac_radii.z));
        var color = Part.sac.pigment();
        for (0..9) |i| {
            const angle = @as(f32, @floatFromInt(i)) * calc.golden_angle;
            const y = -0.58 + @as(f32, @floatFromInt(i)) * 0.17;
            const r = @sqrt(1 - y * y);
            const center = v(0.48 * r * @cos(angle), 0.53 * y, 0.45 * r * @sin(angle));
            const radius: f32 = if (i % 3 == 0) 0.31 else 0.24;
            const along = ray.x * center.x + ray.y * center.y + ray.z * center.z;
            const disc = along * along + radius * radius - (center.x * center.x + center.y * center.y + center.z * center.z);
            if (disc <= 0 or along + @sqrt(disc) <= extent) continue;
            extent = along + @sqrt(disc);
            color = switch (i % 3) {
                0 => 0xb17da1,
                1 => 0x985f89,
                else => 0xbf91b2,
            };
        }
        grid[j][k] = .{ .offset = v(ray.x * extent, ray.y * extent, ray.z * extent), .color = color };
    };
    break :blk grid;
};

fn dressPart(pose: Pose, comptime part: fn (Paper) void, mesh: *paper.Mesh) void {
    const Dress = struct {
        fn on(p: Pose, out: *paper.Mesh, rest: bool) void {
            part(start(if (rest) .{ .pos = p.pos, .face = p.face, .fitting = p.fitting } else p, out));
        }
    };
    mesh.dress(.{ .shape = if (part == core) .bloat_core else .bloat_membrane, .fitting = pose.fitting }, pose, Dress.on);
}

pub fn dress(pose: Pose, body: *paper.Mesh, shell: *paper.Mesh) void {
    dressPart(pose, core, body);
    dressPart(pose, membrane, shell);
}

test "texture rides with the bloat's swaying tendrils and breathing sac" {
    inline for (.{ core, membrane }) |part| {
        var still = paper.Mesh{};
        defer still.deinit();
        var moving = paper.Mesh{};
        defer moving.deinit();
        dressPart(.{ .pos = v(0, 0, 0) }, part, &still);
        const pose = Pose{ .pos = v(0, 0, 0), .phase = 2.2, .swell = 0.6 };
        dressPart(pose, part, &moving);
        try paper.expectPaintedOn(still.vertices.items, moving.vertices.items);
        dressPart(pose, part, &still);
        try std.testing.expectEqualSlices(paper.Vertex, moving.vertices.items, still.vertices.items);
    }
}
