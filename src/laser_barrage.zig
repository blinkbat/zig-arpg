// Set aside for a future boss: a volley of beams that home, arc and bound. No foe fires it yet. docs/LASER_BARRAGE.md
const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const canvas = @import("canvas.zig");
const combat = @import("combat.zig");
const effects_art = @import("effects_art.zig");
const foe_ai = @import("foe_ai.zig");
const foes = @import("foe.zig");
const fungal_art = @import("fungal_hazard_art.zig");
const fx = @import("fx.zig");
const game = @import("game.zig");
const hazards = @import("lantern_hazards.zig");
const paper = @import("paper.zig");
const time = @import("sim_time.zig");
const vision = @import("vision.zig");
const wardrobe = @import("wardrobe.zig");
const Glow = @import("mother_lantern.zig").Glow;

const V = rl.Vector3;
const v = V.init;
const tick = time.tick;
const lerp = std.math.lerp;
const number = calc.number;
const cast = fungal_art.cast;
const ink = fungal_art.ink;
const softRibbon = fungal_art.softRibbon;
const Source = hazards.Source;
const Target = hazards.Target;

pub const Timing = struct {
    pub const charge: f32 = 1.2;
    pub const barrage: f32 = 5.2;
    pub const tell: f32 = charge + barrage;
    pub const interval: f32 = 0.26;

    // Shots fired by this point of the wind-up.
    pub fn volley(t: f32) usize {
        return @intFromFloat(@floor(@max(0, t * tell - charge) / interval));
    }
};

pub const blow = foes.Blow{ .trigger = foe_ai.leash_radius, .reach = foe_ai.leash_radius, .tell = Timing.tell, .recover = 2.4, .lunge = 0, .damage = 40, .cooldown = 13, .swipe = false };

// Alternate shots fan out to either side of the gaze and lob upward before they turn in.
pub fn launch(gaze: V, face: V, shot: usize) V {
    const fan = calc.rightXZ(face).scale(if (shot % 2 == 0) @as(f32, 0.95) else -0.95);
    return gaze.add(fan).add(v(0, 0.75, 0)).normalize();
}

pub const Laser = struct {
    pub const speed: f32 = 11;
    pub const width: f32 = 0.16;
    pub const life: f32 = 3.4;
    pub const fade: f32 = 0.3;
    pub const bounds_allowed = 4;
    pub const trail_len = 22;
    const trail_rate = 40;
    const steer: f32 = 4.6;
    const hardest_steer: f32 = 9;
    const launched: f32 = 0.16;
    const rebound: f32 = 0.13;
    const lob: f32 = 0.34;
    const shed: f32 = 0.14;
    const every = time.ticksOf(1.0 / @as(f32, trail_rate));

    pos: V,
    dir: V,
    source: Source = .{},
    age: f32 = 0,
    // Seconds before it homes again.
    loose: f32 = launched,
    bounds: u8 = 0,
    trail: std.BoundedArray(V, trail_len) = .{},
    lag: usize = 0,
    ended: ?f32 = null,

    pub fn shown(l: Laser) f32 {
        return calc.ease(l.age, 0, 0.05) * (1 - calc.ease(l.ended orelse 0, 0, fade));
    }

    fn record(l: *Laser) void {
        if (l.lag > 0) {
            l.lag -= 1;
            return;
        }
        l.lag = every - 1;
        l.mark();
    }

    fn mark(l: *Laser) void {
        if (l.trail.len == trail_len) _ = l.trail.orderedRemove(0);
        l.trail.appendAssumeCapacity(l.pos);
    }

    fn home(l: *Laser, hero: V) void {
        const gap = combat.torso(hero).subtract(l.pos);
        const far = calc.ramp(calc.lengthXZ(gap), 1.5, 6);
        const wanted = gap.normalize().add(v(0, lob * far, 0)).normalize();
        const angle = std.math.acos(std.math.clamp(l.dir.dotProduct(wanted), -1, 1));
        const closing = 2 * speed * @sin(angle) / @max(0.1, gap.length());
        const turn = @min(angle, std.math.clamp(closing, steer, hardest_steer) * tick);
        const axis = l.dir.crossProduct(wanted);
        l.dir = l.dir.rotateByAxisAngle(if (axis.length() > 0.0001) axis.normalize() else v(0, 1, 0), turn).normalize();
    }

    const Bound = enum { flew, bounded, spent };

    fn fly(l: *Laser, area: *arena.Arena) Bound {
        var next = l.pos.add(l.dir.scale(speed * tick));
        var bounded = false;
        const floor = area.floorBelow(next) + width;
        if (next.y < floor and l.dir.y < 0) {
            next.y = floor;
            l.dir.y = @max(0.5, -l.dir.y);
            bounded = true;
        }
        if (!area.clearStrike(l.pos, next)) {
            const flips = [_]V{ v(-1, 1, 1), v(1, 1, -1), v(-1, 1, -1) };
            l.dir = for (flips) |flip| {
                const away = l.dir.multiply(flip);
                if (area.clearStrike(l.pos, l.pos.add(away.scale(2 * speed * tick)))) break away;
            } else return .spent;
            next = l.pos;
            bounded = true;
        }
        l.dir = l.dir.normalize();
        l.pos = next;
        if (!bounded) return .flew;
        l.mark();
        l.bounds += 1;
        l.loose = rebound;
        return if (l.bounds > bounds_allowed) .spent else .bounded;
    }
};

// The light, ring and heat left where a beam lands.
pub const Scorch = struct {
    pub const life: f32 = 0.55;

    pos: V,
    floor: f32,
    age: f32 = 0,

    pub fn spent(s: Scorch) f32 {
        return calc.ramp(s.age, 0, life);
    }
};

pub const Lasers = struct {
    pub const capacity = 24;

    shots: std.BoundedArray(Laser, capacity) = .{},
    scorches: std.BoundedArray(Scorch, capacity) = .{},

    pub fn fire(h: *Lasers, from: V, dir: V, source: Source) void {
        hazards.pushEvicting(&h.shots, .{ .pos = from, .dir = dir, .source = source });
    }

    pub fn quench(h: *Lasers, slot: usize) void {
        for (h.shots.slice()) |*laser| if (laser.source.slot == slot and laser.ended == null) {
            laser.ended = 0;
        };
    }

    fn scorch(h: *Lasers, laser: *const Laser, area: *const arena.Arena, effects: *fx.Effects) void {
        effects.burstAt(.spark, laser.pos, laser.dir, 7, 0.7);
        effects.burstScaled(.scorch, laser.pos.subtract(v(0, 0.08, 0)), calc.zero, 5, 0.35, 1);
        hazards.pushEvicting(&h.scorches, .{ .pos = laser.pos, .floor = area.floorBelow(laser.pos) });
    }

    // Returns which way the hero is knocked when a beam lands.
    pub fn step(h: *Lasers, hero: ?Target, area: *arena.Arena, effects: *fx.Effects) ?V {
        var struck: ?V = null;
        var i = h.scorches.len;
        while (i > 0) {
            i -= 1;
            const s = &h.scorches.slice()[i];
            s.age += tick;
            if (s.age >= Scorch.life) _ = h.scorches.orderedRemove(i);
        }
        i = h.shots.len;
        while (i > 0) {
            i -= 1;
            const laser = &h.shots.slice()[i];
            if (laser.ended) |*age| {
                age.* += tick;
                if (laser.trail.len > 1) _ = laser.trail.orderedRemove(0);
                if (age.* >= Laser.fade) _ = h.shots.orderedRemove(i);
                continue;
            }
            laser.age += tick;
            laser.record();
            if (laser.loose > 0) time.countDown(&laser.loose) else if (hero) |target| laser.home(target.pos);
            const from = laser.pos;
            const flight = laser.fly(area);
            if (flight != .flew) h.scorch(laser, area, effects);
            if (@mod(laser.age, Laser.shed) < tick) effects.burstAt(.ember, laser.pos, laser.dir.negate(), 1, 0.2);
            if (flight == .spent or laser.age >= Laser.life) laser.ended = 0;
            const target = hero orelse continue;
            if (!target.vulnerable or !(foe_ai.Prey{ .pos = target.pos, .radius = target.radius, .vulnerable = true }).touchedBy(from, laser.pos, Laser.width)) continue;
            if (struck == null) struck = calc.directionOrFacing(laser.dir, calc.faceToward(from, target.pos, v(0, 0, 1)));
            if (flight == .flew) h.scorch(laser, area, effects);
            laser.ended = 0;
        }
        return struck;
    }
};

const white_heat: u24 = 0xfff0c4;
const purity: f32 = 4;
const flash = fungal_art.Flash{ .size = 0.5, .rays = 6, .pale = white_heat, .ring = 0.75, .ring_width = 0.14 };

pub const Visibility = struct {
    shots: [Lasers.capacity]f32 = undefined,
    scorches: [Lasers.capacity]f32 = undefined,

    pub fn prepare(h: *const Lasers, g: *const game.Game, fade: ?*const vision.TerrainFade, area: *arena.Arena) Visibility {
        var out = Visibility{};
        for (h.shots.constSlice(), 0..) |l, i| out.shots[i] = effects_art.selfLitOpacity(g, l.pos, l.shown(), fade, area);
        for (h.scorches.constSlice(), 0..) |s, i| out.scorches[i] = effects_art.selfLitOpacity(g, s.pos, 1, fade, area);
        return out;
    }
};

pub const Glows = std.BoundedArray(Glow, 2 * Lasers.capacity);

pub fn glows(h: *const Lasers, shown: *const Visibility, color: u24) Glows {
    var out = Glows{};
    const light = cast(color, purity);
    for (h.shots.constSlice(), 0..) |l, i| {
        if (shown.shots[i] > 0) out.appendAssumeCapacity(.{ .at = l.pos, .color = light, .power = 6.5 * shown.shots[i], .reach = 4.4, .halo = 0 });
    }
    for (h.scorches.constSlice(), 0..) |s, i| {
        const left = 1 - s.spent();
        const power = 13 * shown.scorches[i] * left * left;
        if (power > 0) out.appendAssumeCapacity(.{ .at = s.pos.add(v(0, 0.25, 0)), .color = light, .power = power, .reach = 4.2, .halo = 0 });
    }
    return out;
}

pub fn draw(h: *const Lasers, shown: *const Visibility, color: u24, forward: V, region: ?*const effects_art.Region) void {
    if (h.shots.len + h.scorches.len == 0) return;
    canvas.texCoord(wardrobe.bandOffset(wardrobe.eye_glow_band), wardrobe.own_glow);
    defer canvas.texCoord(0, 0);
    const plane = effects_art.facing(forward);
    for (h.shots.constSlice(), 0..) |*l, i| {
        if (shown.shots[i] == 0 or !effects_art.reachesRegion(region, .{ .center = l.pos, .radius = Laser.speed * @as(f32, Laser.trail_len) / Laser.trail_rate })) continue;
        drawLaser(l, shown.shots[i], color, plane, forward);
    }
    for (h.scorches.constSlice(), 0..) |s, i| {
        if (shown.scorches[i] == 0 or !effects_art.reachesRegion(region, .{ .center = s.pos, .radius = flash.span() })) continue;
        fungal_art.drawFlash(flash, s.pos, s.floor, s.spent(), shown.scorches[i], color, plane, forward);
    }
}

fn drawLaser(l: *const Laser, shown: f32, color: u24, plane: paper.Basis, forward: V) void {
    var path: [Laser.trail_len + 1]V = undefined;
    const trail = l.trail.constSlice();
    @memcpy(path[0..trail.len], trail);
    path[trail.len] = l.pos;
    const points = path[0 .. trail.len + 1];
    const last = number(points.len - 1);
    if (points.len > 1) {
        var sides: [Laser.trail_len + 1]V = undefined;
        var heads: [Laser.trail_len + 1]f32 = undefined;
        var strands: [2][Laser.trail_len + 1]V = undefined;
        for (sides[0..points.len], heads[0..points.len], 0..) |*side, *head, i| {
            const t = number(i) / last;
            const along = points[@min(i + 1, points.len - 1)].subtract(points[i -| 1]);
            const flicker = 1 + 0.22 * @sin(46 * l.age - 2.1 * number(i));
            const across = along.crossProduct(forward).normalize();
            side.* = across.scale((0.12 + 0.88 * t) * flicker);
            head.* = calc.ease(t, 0, 0.75);
            for (&strands, 0..) |*strand, k| {
                const twist = 1.15 * number(i) - 30 * l.age + std.math.pi * number(k);
                strand[i] = points[i].add(across.scale(0.15 * @sin(twist) * (1.15 - t))).add(forward.scale(-0.05 * @cos(twist)));
            }
        }
        const s = sides[0..points.len];
        const fade = heads[0..points.len];
        softRibbon(points, s, 0.42, ink(cast(color, purity), 0.42 * shown), fade);
        softRibbon(points, s, 0.17, ink(color, 0.95 * shown), fade);
        for (&strands) |*strand| softRibbon(strand[0..points.len], s, 0.045, ink(wardrobe.blendHex(color, white_heat, 0.5), 0.8 * shown), fade);
        softRibbon(points, s, 0.075, ink(white_heat, shown), fade);
    }
    const head = shown * @as(f32, if (l.ended == null) 1 else 0.4);
    const pulse = 1 + 0.16 * @sin(38 * l.age);
    effects_art.paintHalo(l.pos, plane.x.scale(0.62 * pulse), plane.y.scale(0.62 * pulse), ink(cast(color, purity), 0.45 * head), forward, null);
    effects_art.paintHalo(l.pos, plane.x.scale(0.32), plane.y.scale(0.32), ink(color, 0.8 * head), forward, null);
    for (0..4) |i| {
        const a = 7 * l.age + 0.5 * std.math.pi * number(i);
        const out = plane.x.scale(@cos(a)).add(plane.y.scale(@sin(a)));
        const reach = lerp(0.34, 0.62, 0.5 + 0.5 * @sin(29 * l.age + 2.4 * number(i)));
        const spike = [_]V{ l.pos, l.pos.add(out.scale(reach)) };
        const side = out.crossProduct(forward).normalize();
        softRibbon(&spike, &.{ side, side.scale(0.1) }, 0.06, ink(white_heat, 0.85 * head), &.{ 1, 0 });
    }
    effects_art.paintDroplet(l.pos, 0.11, l.dir.scale(4), 1, ink(white_heat, head), forward);
}

const fixture = @import("game_fixture.zig");
const expect = std.testing.expect;

test "a laser turns back on a hero who sidesteps, from any launch" {
    const area = try arena.testArena();
    defer area.destroy();
    var effects = fx.Effects{};
    const hero = Target{ .pos = v(0, 0, 4), .radius = arena.actor_radius, .vulnerable = true, .dodging = false };
    for (0..fixture.compass_points) |i| {
        var h = Lasers{};
        h.fire(v(0, 5, 0), calc.heading(fixture.compassAngle(i), 0.4), .{});
        const struck = for (0..time.ticksOf(Laser.life)) |_| {
            if (h.step(hero, area, &effects)) |away| break away;
        } else null;
        try expect(struck != null and h.shots.constSlice()[0].ended != null);
    }
}

test "a laser bounds off the floor, leaves a scorch that dies away and ends with its caster" {
    const area = try arena.testArena();
    defer area.destroy();
    var effects = fx.Effects{};
    var h = Lasers{};
    h.fire(v(0, 1, -3), v(0, -0.8, 0.6), .{ .slot = 2 });
    const laser = &h.shots.slice()[0];
    laser.loose = 1;
    while (laser.bounds == 0) _ = h.step(null, area, &effects);
    try expect(laser.dir.y > 0 and laser.ended == null);
    try expect(laser.pos.y >= area.floorBelow(laser.pos) + Laser.width - 0.001);
    try std.testing.expectEqual(1, h.scorches.len);
    h.quench(1);
    try expect(laser.ended == null);
    h.quench(2);
    for (0..time.ticksOf(Scorch.life) + 1) |_| _ = h.step(null, area, &effects);
    try std.testing.expectEqual(0, h.shots.len + h.scorches.len);
}

test "a barrage holds its fire while it charges, then fires steadily to the end" {
    try std.testing.expectEqual(0, Timing.volley(Timing.charge / Timing.tell));
    try std.testing.expectEqual(@as(usize, @intFromFloat(Timing.barrage / Timing.interval)), Timing.volley(1));
    try expect(launch(v(0, 0, 1), v(0, 0, 1), 0).x * launch(v(0, 0, 1), v(0, 0, 1), 1).x < 0);
}

test "the parked drawing and lights still build" {
    _ = &draw;
    _ = &glows;
    _ = &Visibility.prepare;
}
