const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const combat = @import("combat.zig");
const foes = @import("foe.zig");
const fx = @import("fx.zig");
const model = @import("creature_figure.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");
const tick = @import("sim_time.zig").tick;
const V = rl.Vector3;
const v = V.init;
const tau = std.math.tau;
const up = v(0, 1, 0);
const tone = paper.tintHex;
const skin = wardrobe.Part.corruptor_skin.pigment();

pub const marks = paper.Marks{ .bar = 3.95, .lock = 2.18 };
pub const girth = 1.21;
pub const poison_dose = 0.42;
pub const pulse = foes.Blow{ .trigger = 4.6, .reach = 4.6, .tell = 1.22, .recover = 2.38, .damage = 60, .lunge = 0, .swipe = false };
const flight: f32 = 0.92;
const tail: f32 = 0.32;
const deflation = 0.88;
const breath_rate = 2.45;
const pressure_release = 0.52;
const root_count = 6;

fn number(i: usize) f32 {
    return @floatFromInt(i);
}

fn outward(i: usize) V {
    const a = (number(i) + 0.5) * tau / root_count + 0.13 * (calc.scatter(i + 42) - 0.5);
    return v(@sin(a), 0, @cos(a));
}

fn foot(i: usize) V {
    return outward(i).scale(1.38 + 0.27 * calc.scatter(i + 24));
}

pub const Ring = struct {
    age: f32,

    pub fn radius(r: Ring) f32 {
        return std.math.lerp(girth, pulse.reach, calc.ramp(r.age, 0, flight));
    }

    pub fn opacity(r: Ring) f32 {
        return calc.ease(r.age, 0, 0.09) * (1 - calc.ease(r.age, flight - 0.04, flight + tail));
    }

    pub const count = 76;
    pub const Puff = struct { at: V, width: f32, mote: V, size: f32 };

    pub fn puff(r: Ring, origin: V, i: usize) Puff {
        const t = r.age / (flight + tail);
        const seed = calc.scatter(17 * i + 37);
        const drift = calc.scatter(i + 193);
        const angle = tau * (number(i) + 0.52 * drift) / count + t * 0.08;
        const dir = v(@sin(angle), 0, @cos(angle));
        const high = 0.32 + 0.45 * seed + 0.66 * t * t * drift;
        const at = origin.add(dir.scale(r.radius() + 0.42 * (drift - 0.5))).add(up.scale(high));
        const loft = @sin(t * 4.4 + 8 * seed);
        return .{
            .at = at,
            .width = (0.31 + 0.33 * calc.scatter(i + 731)) * (0.72 + 0.72 * t),
            .mote = at.add(dir.scale(0.35 * loft)).add(up.scale(0.19 + 0.34 * loft)),
            .size = 0.024 + 0.039 * seed,
        };
    }
};

pub fn advance(f: *foes.Foe, prey: @import("foe_ai.zig").Prey, area: *arena.Arena, effects: *fx.Effects) bool {
    if (f.hp == 0 or f.state == .stunned) return false;
    if (f.state == .idle or f.state == .chase or f.state == .returning) f.windUp(0);
    f.timer -= tick;
    if (f.state == .windup) {
        if (f.timer > 0) return false;
        f.finishWindup();
        const frame = model.frameOf(f.pos, f.face);
        for (0..root_count) |i| {
            const at = frame.point(foot(i));
            if (area.groundMap().waterKindAt(at.x, at.z) == .murkwater) _ = fx.splashAt(effects, at, area, 4, 0.88);
        }
    }
    if (f.timer <= 0) {
        f.windUp(0);
        return false;
    }
    if (f.state != .recover or f.landed or !prey.vulnerable) return false;
    const ring = Ring{ .age = pulse.recover - f.timer };
    if (ring.age > flight or ring.age < 0.04) return false;
    const reach = prey.radius + 0.20;
    if (@abs(calc.distXZ(f.pos, prey.pos) - ring.radius()) > reach or !combat.radialReach(f.pos, prey.pos, pulse.reach + reach, area)) return false;
    f.landed = true;
    return true;
}

pub const Pose = struct {
    pos: V,
    face: V,
    fitting: wardrobe.Fitting = .{},
    bulbs: u24 = wardrobe.Part.corruptor_bulbs.pigment(),
    pressure: f32 = 0,
    life: f32 = 1,
    breath: f32 = 0,
    recoil: f32 = 0,
    ring: ?Ring = null,
    seats: [root_count]f32 = @splat(0),

    pub fn onGround(p: Pose, ground: *const arena.terrain.Ground) Pose {
        if (ground.flat) return p;
        var seated = p;
        const frame = model.frameOf(p.pos, p.face);
        for (&seated.seats, 0..) |*height, i| {
            const at = frame.point(foot(i));
            height.* = std.math.clamp(ground.top(at.x, at.z) - at.y, -0.55, 0.48);
        }
        return seated;
    }

    pub fn of(f: *const foes.Foe, clock: f32, editing: bool) Pose {
        var p = Pose{ .pos = f.pos, .face = f.face, .fitting = f.fitting };
        const age = f.slain orelse 0;
        p.life = 1 - calc.ease(age, 0, deflation);
        p.recoil = f.flashLevel();
        const time = f.lifeClock(clock);
        if (editing) {
            p.preview(time);
        } else {
            p.breath = p.life * @sin(breath_rate * time);
            if (f.state == .windup) p.pressure = p.life * calc.ease(f.attackProgress(), 0, 1);
            if (f.state == .recover) {
                const since = pulse.recover - f.timer;
                p.pressure = p.life * (1 - calc.ease(since, 0, pressure_release));
                if (since + age < flight + tail) p.ring = .{ .age = since + age };
            }
        }
        return p;
    }

    pub fn preview(p: *Pose, clock: f32) void {
        const t = @mod(clock, pulse.tell + pulse.recover);
        p.breath = @sin(breath_rate * clock);
        p.pressure = calc.ease(t, 0, pulse.tell) * (1 - calc.ease(t - pulse.tell, 0, pressure_release));
    }

    pub fn power(p: Pose) f32 {
        return 0.30 * p.life + 4.6 * p.pressure * p.pressure;
    }

    fn hub(p: Pose) V {
        return v(0.047 * p.breath, 1.86 + 0.33 * p.life + 0.12 * p.pressure + 0.028 * p.breath - 0.11 * p.recoil, -0.05);
    }

    pub fn center(p: Pose) V {
        return model.frameOf(p.pos, p.face).point(p.hub());
    }

    pub fn bounds(p: Pose) paper.Bounds {
        return .{ .center = p.pos.add(up.scale(1.64)), .radius = 2.76 };
    }

    fn bodyFrame(p: Pose) paper.Frame {
        const width = 0.93 + 0.07 * p.life + 0.054 * p.pressure;
        return .{ .origin = p.hub(), .x = v(width, 0, 0), .y = v(0, 0.84 + 0.16 * p.life + 0.035 * p.pressure, 0), .z = v(0, 0, width) };
    }
};

const Sac = struct { yaw: f32, lift: f32, width: f32, length: f32 };

const sacs = [_]Sac{
    .{ .yaw = -0.74, .lift = 0.69, .width = 0.63, .length = 0.64 },
    .{ .yaw = 0.85, .lift = 0.88, .width = 0.55, .length = 0.57 },
    .{ .yaw = 2.85, .lift = 0.95, .width = 0.58, .length = 0.51 },
    .{ .yaw = 0.13, .lift = -0.06, .width = 0.32, .length = 0.37 },
    .{ .yaw = -0.71, .lift = -0.26, .width = 0.22, .length = 0.24 },
    .{ .yaw = -1.54, .lift = 0.14, .width = 0.39, .length = 0.35 },
    .{ .yaw = -2.51, .lift = -0.12, .width = 0.31, .length = 0.38 },
    .{ .yaw = 2.88, .lift = -0.14, .width = 0.26, .length = 0.23 },
    .{ .yaw = 1.93, .lift = 0.16, .width = 0.40, .length = 0.48 },
    .{ .yaw = 1.04, .lift = -0.22, .width = 0.28, .length = 0.34 },
};

fn bulb(body: model.Figure, p: Pose, s: Sac, index: usize) void {
    const axis = v(@sin(s.yaw) * @cos(s.lift), @sin(s.lift), @cos(s.yaw) * @cos(s.lift));
    const axes = paper.basis(axis, up, null);
    const origin = axis.scale(1.01);
    const size = 0.87 + 0.13 * p.life + 0.084 * p.pressure;
    const depth = s.length * (0.33 + 0.47 * p.life + 0.34 * p.pressure + 0.03 * p.breath);
    const sides = 9;
    const layers = [_]struct { z: f32, radius: f32, shade: f32 }{
        .{ .z = -0.68, .radius = 1.22, .shade = 0 },
        .{ .z = 0.02, .radius = 1.13, .shade = 1.18 },
        .{ .z = 0.12, .radius = 0.94, .shade = 0.56 },
        .{ .z = 0.56, .radius = 0.86, .shade = 0.76 },
        .{ .z = 0.89, .radius = 0.49, .shade = 0.93 },
    };
    const luminous = if (p.life > 0) body.banded(wardrobe.eye_glow_band) else body.plain();
    const pigment = tone(p.bulbs, 0.31 + 0.39 * p.life + 0.43 * p.pressure);
    var prev: [sides]V = undefined;
    for (layers, 0..) |layer, j| {
        const z = layer.z * (if (j < 3) s.length else depth);
        const r = layer.radius * size;
        var ring = paper.section(sides, origin.add(axis.scale(z)), axes.x, axes.y, r * s.width, r * s.length);
        for (&ring, 0..) |*point, i| {
            const wobble = calc.scatter(index * 127 + i) - 0.5;
            point.* = point.add(axis.scale(wobble * s.length * (if (j == 1) @as(f32, 0.31) else 0.105)));
        }
        if (j != 0) {
            const surface = if (j < 3) body else luminous;
            surface.join(&prev, &ring, tone(if (j < 3) skin else pigment, layer.shade));
        }
        if (j + 1 == layers.len) luminous.fan(origin.add(axis.scale(depth)), &ring, pigment);
        prev = ring;
    }
}

fn root(base: model.Figure, p: Pose, index: usize) void {
    const dir = outward(index);
    const side = calc.rightXZ(dir);
    const end = foot(index);
    const seat = end.add(up.scale(p.seats[index]));
    const bend = side.scale(0.26 + 0.13 * calc.scatter(index + 3));
    const joint = p.hub().subtract(up.scale(0.74));
    const lift = joint.y;
    const path = [_]V{
        joint.add(dir.scale(0.32)),
        dir.scale(0.76).add(up.scale(0.91 * lift)),
        dir.scale(1.20).add(bend.scale(0.44)).add(up.scale(0.88 * lift)),
        end.add(bend).add(up.scale(0.77 * lift)),
        end.add(bend.scale(1.16)).add(dir.scale(0.12)).add(up.scale(0.56 * lift)),
        end.add(bend.scale(0.58)).add(dir.scale(0.09)).add(up.scale(0.51 + 0.53 * p.seats[index])),
        seat.add(up.scale(0.24)),
        seat,
    };
    const radii = [_]f32{ 0.36, 0.33, 0.28, 0.25, 0.226, 0.20, 0.166, 0.19 };
    const sides = 7;
    var prev: [sides]V = undefined;
    for (path, radii, 0..) |at, width, j| {
        const axis = if (j >= 6) up.scale(-1) else path[j + 1].subtract(path[j -| 1]).normalize();
        const axes = paper.basis(axis, side, null);
        const thickness = width * (1 + (0.09 * p.pressure - 0.11 * (1 - p.life)) * (1 - number(j) / 7));
        const ring = paper.section(sides, at, axes.x, axes.y, thickness, thickness * 1.06);
        if (j > 0) for (0..sides) |i| {
            const k = (i + 1) % sides;
            const color = tone(skin, 0.76 + 0.33 * calc.scatter(index * 71 + j * sides + i));
            if (j > 1 and j < 6 and (i + j) % 2 == 0) {
                const tip = prev[i].lerp(prev[k], 0.5).lerp(ring[i].lerp(ring[k], 0.5), 0.74);
                const ridge = tip.add(tip.subtract(path[j - 1].lerp(at, 0.74)).scale(0.36));
                base.tri(prev[i], prev[k], ridge, tone(color, 1.27));
                base.tri(prev[k], ring[k], ridge, color);
                base.tri(prev[i], ridge, ring[i], color);
                base.tri(ring[i], ridge, ring[k], tone(color, 0.6));
            } else base.quad(prev[i], prev[k], ring[k], ring[i], color);
        };
        if (j > 0 and j < 6) {
            const axis_out = axes.x.scale(-1);
            const along = axis.scale(width * 0.48);
            const across = axes.y.scale(width * 0.57);
            const middle = at.add(axis_out.scale(thickness));
            const back = middle.subtract(along).subtract(axis_out.scale(0.058));
            const peak = middle.add(axis_out.scale(0.046));
            const lip = middle.add(along).add(axis_out.scale(0.012));
            const left = middle.subtract(across).subtract(axis_out.scale(0.063));
            const right = middle.add(across).subtract(axis_out.scale(0.063));
            base.tri(back, left, peak, tone(skin, 0.88));
            base.tri(back, peak, right, tone(skin, 0.98));
            base.tri(left, lip, peak, tone(skin, 0.54));
            base.tri(peak, lip, right, tone(skin, 0.64));
        }
        prev = ring;
    }
    const socket = seat.add(up.scale(0.018));
    const outer = paper.section(9, socket, side, dir, 0.34, 0.395);
    const rim = paper.section(9, seat.add(up.scale(0.09)), side, dir, 0.286, 0.322);
    base.join(&outer, &rim, tone(skin, 0.82));
    base.fan(socket, &rim, tone(skin, 0.29));
}

pub fn dress(p: Pose, flash: bool, mesh: *paper.Mesh) void {
    const frame = model.frameOf(p.pos, p.face);
    const base = (model.Figure{ .mesh = mesh.start(), .map = .{ .frame = frame, .facet_contrast = 0.68 }, .flash = flash, .fitting = p.fitting }).painted(.corruptor_skin);
    for (0..root_count) |i| root(base, p, i);
    const body = model.framed(base, p.bodyFrame());
    model.loft(body, &.{
        .{ .at = v(0, -1.13, 0), .w = 0.48, .h = 0.46, .shade = 0.52 },
        .{ .at = v(0, -0.82, 0), .w = 0.74, .h = 0.75, .shade = 0.68 },
        .{ .at = v(0, -0.41, 0), .w = 1.01, .h = 0.99, .shade = 0.88 },
        .{ .at = v(0, 0.08, 0), .w = 1.09, .h = 1.06 },
        .{ .at = v(0, 0.52, 0), .w = 1.04, .h = 0.99 },
        .{ .at = v(0, 0.90, 0), .w = 0.72, .h = 0.71 },
        .{ .at = v(0, 1.12, 0), .w = 0.27, .h = 0.29 },
    }, v(0, 0, 1), 13, skin, 53, 0.09);
    for (sacs, 0..) |s, i| bulb(body, p, s, i);
    for (0..2) |row| for (0..14) |i| {
        const a = (number(i) + 0.5 * number(row)) * tau / 14;
        const dir = v(@sin(a), 0, @cos(a));
        const side = calc.rightXZ(dir).scale(0.23);
        const at = dir.scale(1.04 - 0.11 * number(row)).add(up.scale(-0.40 - 0.22 * number(row)));
        const ridge = at.add(dir.scale(0.10)).subtract(up.scale(0.095));
        const tip = at.subtract(up.scale(0.30 + 0.09 * calc.scatter(i + 31 * row))).subtract(dir.scale(0.13));
        const top = at.add(up.scale(0.16)).subtract(dir.scale(0.06));
        const left = at.subtract(side);
        const right = at.add(side);
        body.tri(left, top, ridge, tone(skin, 1.07));
        body.tri(top, right, ridge, tone(skin, 1.19));
        body.tri(left, ridge, tip, tone(skin, 0.84));
        body.tri(tip, ridge, right, tone(skin, 0.66));
    };
}

test "corruptor pulses expand through the roots and dissipate beyond sword reach" {
    const expect = std.testing.expect;
    const origin = v(0, 0, 0);
    const first = Ring{ .age = 0 };
    const mid = Ring{ .age = flight * 0.5 };
    const last = Ring{ .age = flight + tail };
    try expect(first.opacity() == 0 and mid.opacity() == 1 and last.opacity() == 0);
    try expect(first.radius() == girth and mid.radius() > girth and last.radius() > mid.radius());
    for (0..Ring.count) |i| {
        const puff = mid.puff(origin, i);
        try expect(@abs(calc.distXZ(puff.at, origin) - mid.radius()) < 0.22);
        try expect(puff.at.y > 0 and puff.mote.y > 0);
        const next = mid.puff(origin, (i + 1) % Ring.count);
        try expect(calc.distXZ(next.at, puff.at) < puff.width + next.width);
    }
}

test "corruptor stays planted through the pulse and remains dim and smaller after death" {
    const expect = std.testing.expect;
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var f = foes.Foe.spawn(.corruptor, v(1, -0.15, 3));
    f.face = v(0.6, 0, 0.8);
    f.windUp(0);
    var heights: [3]f32 = @splat(0);
    var powers: [3]f32 = undefined;
    var soles: [3]usize = @splat(0);
    for (0..3) |i| {
        if (i == 1) f.setWindupProgress(1);
        if (i == 2) {
            f.hp = 0;
            f.slain = 120;
        }
        const p = Pose.of(&f, 0, false);
        powers[i] = p.power();
        dress(p, false, &mesh);
        try expect(!mesh.out_of_memory and mesh.vertices.items.len / 3 <= 2200);
        var lit: usize = 0;
        for (mesh.vertices.items) |vertex| {
            try expect(p.bounds().contains(vertex.p));
            const height = vertex.p.y - f.pos.y;
            try expect(height >= 0);
            if (height == 0) soles[i] += 1;
            heights[i] = @max(heights[i], height);
            if (wardrobe.bandAt(vertex.uv.x) == wardrobe.eye_glow_band) lit += 1;
        }
        try expect((lit > 0) == (i != 2));
    }
    try expect(heights[0] > 3.15 and heights[1] > heights[0] + 0.16 and heights[1] < marks.bar);
    try expect(heights[2] < heights[0] - 0.25 and heights[2] > 0.7 * heights[0]);
    try expect(powers[1] > powers[0] and powers[0] > 0 and powers[2] == 0);
    try expect(soles[0] > 0 and soles[0] == soles[1] and soles[0] == soles[2]);
    try expect(f.bodyShown() == 1 and f.marksShown() == 0);
}

test "corruptor ring hits once at its moving edge, respects cover and stops when slain" {
    const sim = @import("game.zig");
    const run = @import("game_fixture.zig").advance;
    const expect = std.testing.expect;
    var map = try map_bundle.loadBundled(map_bundle.corruptor_fixture);
    defer map.deinit();
    const area = try arena.Arena.playable(&map, null);
    defer area.destroy();
    var g = sim.Game.fresh(area);
    defer g.deinit();
    g.traveler.tips.dodge.seen = true;
    g.traveler.tips.damage.seen = true;
    g.pos = v(0, 0, 3.65);
    g.vision.revealAll();
    const f = &g.foes[0];
    const start = f.pos;
    const hp = g.traveler.hp;
    const seated = Pose.of(f, 0, false).onGround(area.groundMap());
    for (seated.seats) |height| try std.testing.expectApproxEqAbs(arena.terrain.shallow_depth, height, 0.001);
    try expect(f.kind == .corruptor and area.groundMap().waterKindAt(start.x, start.z) == .murkwater);
    g.update(.{ .toggle_lock = true }, area);
    try expect(g.target == 0);
    run(&g, sim.ticksOf(pulse.tell + 0.30), .{}, area);
    try expect(f.state == .recover and g.traveler.hp == hp);
    try expect(Pose.of(f, g.time, false).ring.?.opacity() > 0);
    run(&g, sim.ticksOf(0.65), .{}, area);
    try expect(g.traveler.hp == hp - pulse.damage and g.traveler.ailments.poison.buildup.fraction > 0);
    const hurt = g.traveler.hp;
    g.pos = v(-4.1, 0, 1.09);
    try expect(!combat.clearTorso(start, g.pos, area));
    run(&g, sim.ticksOf(pulse.tell + pulse.recover), .{}, area);
    try expect(g.traveler.hp == hurt and f.pos.distance(start) < 0.001);
    g.pos = v(0, 0, 3.65);
    g.landWeaponHit(0, @import("hero_action.zig").light_strike.hit, @floatFromInt(f.hp), f.ownBody(), g.face, .hit, area);
    run(&g, sim.ticksOf(5), .{}, area);
    try expect(f.hp == 0 and f.bodyShown() == 1 and g.target == null);
    try expect(g.traveler.hp == hurt and Pose.of(f, g.time, false).power() == 0);
    try expect(area.groundMap().waterKindAt(start.x, start.z) == .murkwater);
    g.placeFoes(area.spawns(), area);
    try expect(f.hp == f.max_hp and f.slain == null);
}
