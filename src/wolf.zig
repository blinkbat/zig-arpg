const std = @import("std");
const rl = @import("raylib");
const V = rl.Vector3;
const v = V.init;
const paper = @import("paper.zig");
const model = @import("creature_figure.zig");
const calc = @import("calc.zig");
const camp = @import("camp.zig");
const wardrobe = @import("wardrobe.zig");
const Recipe = @import("generation.zig").Wolf;
const Figure = model.Figure;
const Frame = paper.Frame;
const ease = calc.ease;
const lerp = std.math.lerp;
const tau = std.math.tau;

const saddle: f32 = 0.86;

const up = v(0, 1, 0);
const sides = [_]f32{ -1, 1 };
const front = v(0, 0, 1);

// Shafts hang level at this height and half gap. The cart builds to the same pair.
pub const shaft_y: f32 = 0.9;
pub const shaft_x: f32 = 0.37;
pub const shaft_tip_z: f32 = 0.52;

// Walking canids keep each paw down for about two thirds of a stride, and each forepaw follows its hind paw by a quarter cycle.
const duty: f32 = 0.65;
const fore_lag: f32 = 0.25;
const fore_mid: f32 = 0.56;
const hind_mid: f32 = -0.56;
// This length puts each hind paw into the print its forepaw just left.
pub const cycle: f32 = (fore_mid - hind_mid) / (1 - fore_lag);

pub const Posture = enum { standing, sitting, lying };

// Resting dogs take about 19 breaths a minute, and sleeping ones about 13.
const waking_breaths: f32 = 19.0 / 60.0;
const sleeping_breaths: f32 = 13.0 / 60.0;

pub const Life = struct {
    luck: std.Random.DefaultPrng,
    from: Posture = .standing,
    to: Posture = .standing,
    next: ?Posture = null,
    since: f32 = 0,
    hold: f32 = 0,
    side: f32 = 1,
    asleep: bool = false,
    nap: f32 = 0,
    doze: f32 = 0,
    breath: f32 = 0,
    settled: bool = false,

    const nod_off_time: f32 = 3.5;
    const wake_time: f32 = 1.2;

    pub fn init(luck: std.Random.DefaultPrng) Life {
        var life = Life{ .luck = luck };
        life.breath = calc.between(life.luck.random(), 0, 1);
        return life;
    }

    // Greyhounds take 1.14 seconds to rise. Lying down passes through a sit.
    fn moveTime(from: Posture, to: Posture) f32 {
        if (from == to) return 0;
        return switch (to) {
            .standing => if (from == .lying) 1.6 else 1.14,
            .sitting => 1.5,
            .lying => if (from == .sitting) 1.5 else 2.8,
        };
    }

    fn stay(posture: Posture) [2]f32 {
        return switch (posture) {
            .standing => .{ 14, 32 },
            .sitting => .{ 14, 30 },
            .lying => .{ 70, 160 },
        };
    }

    fn spell(random: std.Random, asleep: bool) f32 {
        return if (asleep) calc.between(random, 25, 60) else calc.between(random, 5, 11);
    }

    fn choose(random: std.Random, now: Posture, night: bool) Posture {
        const roll = random.float(f32);
        return switch (now) {
            .standing => if (night) (if (roll < 0.8) .lying else if (roll < 0.9) .sitting else .standing) else if (roll < 0.35) .sitting else .standing,
            .sitting => if (night and roll < 0.7) .lying else .standing,
            .lying => if (night and roll < 0.6) .lying else .standing,
        };
    }

    pub fn progress(l: Life) f32 {
        const time = moveTime(l.from, l.to);
        return if (time == 0) 1 else calc.ramp(l.since, 0, time);
    }

    pub fn update(l: *Life, night: bool, dt: f32) void {
        const random = l.luck.random();
        if (!l.settled) {
            l.settled = true;
            l.to = choose(random, .standing, night);
            l.from = l.to;
            l.hold = calc.pick(random, stay(l.to)) * random.float(f32);
            l.asleep = l.to == .lying;
            l.doze = if (l.asleep) 1 else 0;
            l.nap = spell(random, l.asleep);
        }
        l.since += dt;
        l.hold -= dt;
        l.nap -= dt;
        if (l.hold <= 0 and l.progress() == 1 and l.next == null) {
            l.next = choose(random, l.to, night);
            l.hold = calc.pick(random, stay(l.next.?));
            if (l.next == l.to) l.next = null;
        }
        if (l.next) |next| if (l.doze == 0) {
            if (l.to == .standing) l.side = if (random.boolean()) 1 else -1;
            l.since = 0;
            l.from = l.to;
            l.to = next;
            l.next = null;
            l.nap = calc.between(random, 4, 10);
        };
        if (l.to != .lying or l.next != null) {
            l.asleep = false;
        } else if (l.nap <= 0 and l.progress() == 1) {
            l.asleep = !l.asleep;
            l.nap = spell(random, l.asleep);
        }
        l.doze = calc.fadeToward(l.doze, l.asleep, dt / (if (l.asleep) nod_off_time else wake_time));
        l.breath = @mod(l.breath + dt * lerp(waking_breaths, sleeping_breaths, l.doze), 1);
    }
};

const Print = struct { at: V, angle: f32 };
const Stance = struct { hips: V, chest_y: f32, roll: f32 = 0, splay: f32 = 0, fore: V, hind: V, fore_angle: f32, hind_angle: f32 };
const flat = -tau / 4.0;

fn stanceOf(posture: Posture) Stance {
    return switch (posture) {
        .standing => .{ .hips = girdleRest(false), .chest_y = girdleRest(true).y, .fore = fore.stand, .hind = hind.stand, .fore_angle = -0.14, .hind_angle = -0.19 },
        .sitting => .{ .hips = v(0, 0.33, -0.4), .chest_y = 0.93, .splay = 0.5, .fore = v(0.16, 0, 0.35), .hind = v(0.25, 0, 0.1), .fore_angle = -0.1, .hind_angle = flat },
        .lying => .{ .hips = v(0, 0.27, -0.6), .chest_y = 0.4, .roll = 0.34, .splay = 0.6, .fore = v(0.19, 0, 0.93), .hind = v(0.27, 0, -0.14), .fore_angle = flat, .hind_angle = flat },
    };
}

fn girdleRest(is_fore: bool) V {
    return if (is_fore) v(0, 1.02, 0.46) else v(0, 1.06, -0.5);
}

const Settling = struct {
    p: Pose,

    const Blend = struct {
        a: Posture,
        b: Posture,
        k: f32,

        fn upright(blend: Blend) f32 {
            const was: f32 = if (blend.a == .standing) 1 else 0;
            const now: f32 = if (blend.b == .standing) 1 else 0;
            return lerp(was, now, blend.k);
        }
    };

    fn end(s: Settling, is_fore: bool) Blend {
        const t = s.p.moved;
        const from = s.p.from;
        const to = s.p.to;
        if (from == .standing and to == .lying) {
            if (t < 0.5) return .{ .a = .standing, .b = .sitting, .k = if (is_fore) ease(t, 0.06, 0.48) else ease(t, 0, 0.42) };
            return .{ .a = .sitting, .b = .lying, .k = if (is_fore) ease(t, 0.52, 1) else ease(t, 0.62, 0.95) };
        }
        if (from == .lying) return .{ .a = from, .b = to, .k = if (is_fore) ease(t, 0.34, 1) else ease(t, 0, 0.72) };
        return .{ .a = from, .b = to, .k = if (is_fore) ease(t, 0.1, 1) else ease(t, 0, 0.86) };
    }

    fn print(s: Settling, blend: Blend, is_fore: bool, side: f32) Print {
        const a = stanceOf(blend.a);
        const b = stanceOf(blend.b);
        const from = s.spot(a, is_fore, side);
        const to = s.spot(b, is_fore, side);
        const slides = is_fore and blend.b == .lying;
        const first: f32 = if (side == s.p.side) 0.05 else 0.5;
        const k = if (slides) blend.k else ease(blend.k, first, first + 0.45);
        const far = calc.ramp(from.distance(to), 0.02, 0.4);
        var at = from.lerp(to, k);
        at.y += if (slides) 0 else 0.11 * far * calc.arch(k);
        const angles = if (is_fore) [_]f32{ a.fore_angle, b.fore_angle } else [_]f32{ a.hind_angle, b.hind_angle };
        return .{ .at = at, .angle = lerp(angles[0], angles[1], ease(blend.k, 0.1, 0.95)) };
    }

    fn spot(s: Settling, stance: Stance, is_fore: bool, side: f32) V {
        const at = if (is_fore) stance.fore else stance.hind;
        const stagger: f32 = if (is_fore) 0.095 else 0.16;
        const lean = stance.roll * s.p.side;
        const x = side * at.x + if (is_fore) 0 else 0.3 * lean;
        const standing = std.meta.eql(at, if (is_fore) fore.stand else hind.stand);
        return v(x, 0, at.z + if (standing and side < 0) stagger else 0);
    }
};

const Shift = struct {
    lean: f32,
    steps: [4]V,

    const period: f32 = 6.5;
    const order = [_]usize{ 0, 3, 1, 2 };
    const turns: i32 = order.len;

    fn away(slot: i32) f32 {
        const limb = order[@intCast(@mod(slot, turns))];
        return -sides[limb % 2] * (0.6 + 0.4 * calc.scatter(@intCast(@mod(slot, 4096))));
    }

    fn placed(limb: usize, slot: i32) V {
        const n: usize = @intCast(@mod(slot, 4096));
        return v(0.022 * (calc.scatter(n * 4 + limb) - 0.5), 0, 0.09 * (calc.scatter(n * 4 + limb + 977) - 0.5));
    }

    fn at(clock: f32) Shift {
        const beat = clock / period;
        const slot: i32 = @intFromFloat(@floor(beat));
        const t = (beat - @floor(beat)) * period;
        var shift = Shift{ .lean = lerp(away(slot - 1), away(slot), ease(t, 0, 1.3)), .steps = undefined };
        for (order, 0..) |limb, turn| {
            const since: i32 = @mod(slot - @as(i32, @intCast(turn)), turns);
            const now = placed(limb, slot - since);
            if (since != 0) {
                shift.steps[limb] = now;
                continue;
            }
            const k = ease(t, 1.1, 1.55);
            shift.steps[limb] = placed(limb, slot - turns).lerp(now, k).add(v(0, 0.045 * calc.arch(k), 0));
        }
        return shift;
    }
};

pub const Pose = struct {
    pos: V,
    face: V,
    travel: f32 = 0,
    pace: f32 = 0,
    clock: f32 = 0,
    from: Posture = .standing,
    to: Posture = .standing,
    moved: f32 = 1,
    side: f32 = 1,
    doze: f32 = 0,
    breath: f32 = 0,
    recipe: Recipe = .{},
    seed: usize = 3,

    pub fn of(recipe: Recipe, seed: usize) Pose {
        const walking = recipe.stance == .walking;
        return .{ .pos = calc.zero, .face = front, .recipe = recipe, .seed = seed, .pace = if (walking) 1 else 0, .travel = 0.18 * cycle };
    }

    pub fn bounds(p: Pose) paper.Bounds {
        return .{ .center = p.pos.add(v(0, 0.95, 0)), .radius = 2.1 };
    }

    pub fn dress(p: Pose, mesh: *paper.Mesh) void {
        p.dressIn(mesh, .{});
    }

    pub fn dressIn(p: Pose, mesh: *paper.Mesh, fitting: wardrobe.Fitting) void {
        const figure = Figure{ .map = .{ .frame = model.frameOf(p.pos, p.face), .seed = p.seed }, .mesh = mesh.start(), .shadow_opacity = 1, .fitting = fitting };
        emit(figure, Rig.of(p));
        if (p.resting()) for (mesh.vertices.items) |*vertex| {
            vertex.p.y = @max(vertex.p.y, p.pos.y);
        };
    }

    pub fn live(p: Pose, l: Life, clock: f32) Pose {
        var q = p;
        q.clock = clock;
        q.side = l.side;
        q.breath = l.breath;
        if (p.pace > 0) return q;
        q.from = l.from;
        q.to = l.to;
        q.moved = l.progress();
        q.doze = l.doze;
        return q;
    }

    fn resting(p: Pose) bool {
        return p.from != .standing or p.to != .standing;
    }
};

const Limb = struct { root: V, joint: V, hock: V, paw: Frame };

const Build = struct { root: V, mid: f32, stand: V, upper: f32, lower: f32, foot: f32, pole: V, landing: f32, leaving: f32, fold: f32, glide: f32 };

const fore = Build{
    .root = v(0.16, 1.02, 0.61),
    .mid = fore_mid,
    .stand = v(0.17, 0, 0.52),
    .upper = 0.33,
    .lower = 0.49,
    .foot = 0.23,
    .pole = v(0, 0.1, -1),
    .landing = -0.3,
    .leaving = 0.45,
    .fold = 1.18,
    .glide = 0.15,
};
const hind = Build{
    .root = v(0.135, 1.1, -0.5),
    .mid = hind_mid,
    .stand = v(0.175, 0, -0.74),
    .upper = 0.42,
    .lower = 0.45,
    .foot = 0.335,
    .pole = v(0, 0.1, 1),
    .landing = -0.62,
    .leaving = 0.12,
    .fold = 0.69,
    .glide = 0,
};
const paw_height: f32 = 0.07;
const track: f32 = 0.105;

fn toe(is_fore: bool) V {
    return v(0, -paw_height, if (is_fore) 0.17 else 0.15);
}

const Step = struct { z: f32, lift: f32, angle: f32, pitch: f32 };

fn stepAt(phase: f32, b: Build) Step {
    const p = @mod(phase, 1);
    const swing = calc.ramp(p, duty, 1);
    const stance = calc.ramp(p, 0, duty);
    const z = b.mid + cycle * (0.5 * duty - p + ease(swing, 0, 1));
    const planted = lerp(b.landing, b.leaving, stance);
    const flown = lerp(b.leaving, b.landing, ease(swing, 0.25, 1));
    const angle = if (swing > 0) lerp(flown, b.fold, calc.window(swing, 0, 0.35, 0.4, 0.92)) else planted;
    const heel_off = ease(stance, 0.82, 1) * (1 - ease(swing, 0.35, 0.8));
    const lift = calc.arch(swing);
    return .{ .z = z, .lift = 0.135 * lift * lift, .angle = angle, .pitch = -0.6 * heel_off + 0.13 * calc.window(swing, 0.65, 0.82, 0.85, 1) };
}

const Rig = struct {
    hips: Frame,
    chest: Frame,
    head: Frame,
    neck: [3]V,
    legs: [4]Limb,
    tail: [6]V,
    breath: f32,
    shut: f32,
    doze: f32,
    ears: [2]f32,
    recipe: Recipe,

    fn phaseOf(p: Pose, side: f32, is_fore: bool) f32 {
        return p.travel / cycle + (if (side > 0) @as(f32, 0) else 0.5) - (if (is_fore) fore_lag else 0);
    }

    fn of(p: Pose) Rig {
        const t = p.clock;
        const pace = p.pace;
        const still = 1 - pace;
        const breath = @sin(tau * p.breath);
        const settling = Settling{ .p = p };
        const hind_end = settling.end(false);
        const fore_end = settling.end(true);
        const rear_from = stanceOf(hind_end.a);
        const rear_to = stanceOf(hind_end.b);
        const front_from = stanceOf(fore_end.a);
        const front_to = stanceOf(fore_end.b);
        const up_rear = still * hind_end.upright();
        const up_front = still * fore_end.upright();
        const down = 1 - @min(up_rear, up_front) - pace;
        const shift = Shift.at(t);
        // Each girdle vaults highest over its own supporting leg, twice a stride.
        const fore_vault = @cos(2 * tau * (phaseOf(p, 1, true) - duty / 2));
        const hind_vault = @cos(2 * tau * (phaseOf(p, 1, false) - duty / 2));
        const fore_side = @sin(tau * phaseOf(p, 1, true));
        const hind_side = @sin(tau * phaseOf(p, 1, false));
        const hips_at = rear_from.hips.lerp(rear_to.hips, hind_end.k);
        const chest_y = lerp(front_from.chest_y, front_to.chest_y, fore_end.k);
        // The spine keeps its length, so the chest follows from the hips and its own height.
        const spine = girdleRest(true).subtract(girdleRest(false));
        const rise = chest_y - hips_at.y;
        const chest_at = v(0, chest_y, hips_at.z + @sqrt(@max(0, spine.y * spine.y + spine.z * spine.z - rise * rise)));
        const slope = std.math.asin(rise / rl.math.vector3Length(spine)) - std.math.atan2(spine.y, spine.z);
        const roll = p.side * lerp(rear_from.roll, rear_to.roll, hind_end.k);
        const chest = Frame.turned(chest_at.add(v(0.03 * up_front * shift.lean - 0.014 * pace * fore_side, pace * (0.016 * fore_vault - 0.02) + 0.004 * breath, 0)), 0.045 * pace * hind_side, 0.9 * slope, 0.035 * pace * fore_side - 0.02 * up_front * shift.lean + 0.2 * roll);
        const hips = Frame.turned(hips_at.add(v(0.038 * up_rear * shift.lean - 0.012 * pace * hind_side, pace * (0.014 * hind_vault - 0.015) - 0.008 * up_rear * @abs(shift.lean), 0)), -0.05 * pace * hind_side, 1.1 * slope, 0.05 * pace * hind_side - 0.055 * up_rear * shift.lean + roll);
        const awake = still * (1 - p.doze);
        const glance = awake * (0.34 * calc.window(@mod(t, 9), 1, 1.8, 3.4, 4.2) - 0.28 * calc.window(@mod(t, 9), 4.6, 5.3, 6.6, 7.5));
        const nod = pace * 0.026 * fore_vault;
        const carry = (1 - p.doze) * @as(f32, switch (p.recipe.head) {
            .low => -0.3,
            .level => 0,
            .high => 0.14,
        });
        const base = chest.point(v(0, 0.06, 0.12));
        const bearing = Frame.turned(chest.origin, 0, 0.55 * slope, 0.02 * up_front * shift.lean);
        var crest = bearing.point(v(0.03 * glance, 0.23 - 0.05 * pace + 0.5 * carry, 0.34 + 0.02 * pace));
        var nape = bearing.point(v(0.08 * glance, 0.35 - 0.09 * pace - nod + 0.006 * breath + carry, 0.5 + 0.05 * pace - 0.15 * @max(0, carry)));
        crest = crest.lerp(chest.origin.add(v(0.03 * p.side, 0.02, 0.36)), p.doze);
        nape = nape.lerp(v(0.05 * p.side, 0.15 + 0.004 * breath, chest.origin.z + 0.52), p.doze);
        const tip_head = lerp(-0.1 - 0.06 * pace + 0.03 * @sin(t * 0.7) * still + 0.5 * @min(0, carry), 0.02, p.doze);
        const head = Frame.turned(nape.add(v(0, 0.03, 0.12)), glance + 0.12 * p.doze * p.side, tip_head, 0.05 * p.doze * p.side);
        var limbs: [4]Limb = undefined;
        for (&limbs, 0..) |*leg, i| {
            const side = sides[i % 2];
            const is_fore = i < 2;
            const b = if (is_fore) fore else hind;
            const girdle = if (is_fore) chest else hips;
            const step = stepAt(phaseOf(p, side, is_fore), b);
            const reach = pace * (step.z - b.mid) / (cycle * duty / 2);
            const socket = v(side * b.root.x, b.root.y - girdleRest(is_fore).y, b.root.z - girdleRest(is_fore).z + b.glide * reach);
            const root = girdle.point(socket.add(v(0, 0.02 * pace * (1 - @abs(reach)) * b.glide / 0.15, 0)));
            const blend = if (is_fore) fore_end else hind_end;
            const planted = settling.print(blend, is_fore, side);
            const fidget = shift.steps[i].scale(if (is_fore) up_front else up_rear);
            const print = planted.at.add(fidget).lerp(v(side * track, step.lift, step.z), pace);
            const angle = lerp(planted.angle, step.angle, pace);
            const pitch = pace * step.pitch;
            const pivot = if (pitch <= 0) toe(is_fore) else v(0, -paw_height, -0.07);
            const sole = Frame.turned(print.add(v(0, 0, pivot.z)), 0, pitch, 0);
            const foot = sole.at(sole.point(pivot.negate()));
            const hock = foot.origin.add(v(0, b.foot * @cos(angle), b.foot * @sin(angle)));
            const splay = lerp(stanceOf(blend.a).splay, stanceOf(blend.b).splay, blend.k);
            const chain = paper.twoBone(root, hock, b.upper, b.lower, b.pole.add(v(side * splay, 0, 0)));
            leg.* = .{ .root = root, .joint = chain.middle, .hock = chain.end, .paw = foot };
        }
        const raise: f32 = switch (p.recipe.tail) {
            .tucked => -0.55,
            .hanging => 0,
            .raised => 1,
        };
        var tail: [6]V = undefined;
        for (&tail, 0..) |*at, i| {
            const k = @as(f32, @floatFromInt(i)) / (tail.len - 1);
            const sway = (0.05 * still * @sin(t * 1.4 - 1.6 * k) + 0.06 * pace * @sin(tau * phaseOf(p, 1, false) - 1.5 * k)) * k;
            const lift = 0.62 * @max(0, raise) * k;
            const back = 0.26 * ease(k, -0.3, 0.75) + 0.05 * k * k + 0.42 * raise * k * (if (raise < 0) k else 1);
            at.* = hips.point(v(sway * 2, 0.2 - 0.82 * k + 0.08 * calc.arch(k) + lift, -0.26 - back));
        }
        const laid = 1 - pace - up_rear;
        if (laid > 0) {
            const length: f32 = 0.95 / @as(f32, tail.len - 1);
            var on_ground = hips.point(v(0, 0.1, -0.27));
            for (&tail, 0..) |*at, i| {
                const k = @as(f32, @floatFromInt(i)) / (tail.len - 1);
                if (i > 0) {
                    const turn = p.side * (0.15 + 1.5 * k) + 0.06 * (1 - p.doze) * k * @sin(t * 0.8);
                    on_ground = on_ground.add(v(@sin(turn), 0, -@cos(turn)).scale(length));
                    on_ground.y = @max(0.09, on_ground.y - 0.11);
                }
                at.* = at.lerp(on_ground, laid);
                at.y = @max(0.09, at.y);
            }
        }
        var ears: [2]f32 = undefined;
        for (&ears, [_]f32{ 0, 2.7 }) |*ear, offset| ear.* = 0.5 * still * calc.window(@mod(t + offset, 5.3), 0.2, 0.28, 0.36, 0.55) + 0.16 * pace + 0.25 * p.doze;
        return .{
            .hips = hips,
            .chest = chest,
            .head = head,
            .neck = .{ base, crest, nape },
            .legs = limbs,
            .tail = tail,
            .breath = breath * (1 + 1.6 * down),
            .shut = @max(p.doze, calc.window(@mod(t, 4.7), 0.1, 0.18, 0.22, 0.34)),
            .doze = p.doze,
            .ears = ears,
            .recipe = p.recipe,
        };
    }

    fn trunk(r: *const Rig, at: V) V {
        const k = ease(at.z, girdleRest(false).z, girdleRest(true).z);
        return r.hips.point(at.subtract(girdleRest(false))).lerp(r.chest.point(at.subtract(girdleRest(true))), k);
    }

    fn hanging(r: *const Rig, at: V, clearance: f32) V {
        const loose = r.trunk(at);
        return v(loose.x, @max(clearance, loose.y), loose.z);
    }
};

const Station = struct { z: f32, top: f32, bottom: f32, w: f32 };
const barrel = [_]Station{
    .{ .z = -0.82, .top = 1.29, .bottom = 0.98, .w = 0.1 },
    .{ .z = -0.66, .top = 1.42, .bottom = 0.88, .w = 0.195 },
    .{ .z = -0.34, .top = 1.42, .bottom = 0.84, .w = 0.217 },
    .{ .z = 0.08, .top = 1.415, .bottom = 0.74, .w = 0.24 },
    .{ .z = 0.44, .top = 1.485, .bottom = 0.66, .w = 0.267 },
    .{ .z = 0.72, .top = 1.37, .bottom = 0.78, .w = 0.21 },
};
const breast = v(0, 1.07, 0.86);
const around = 8;

fn barrelAt(z: f32) Station {
    for (barrel[0 .. barrel.len - 1], barrel[1..]) |a, b| if (z <= b.z) {
        const k = calc.ramp(z, a.z, b.z);
        return .{ .z = z, .top = lerp(a.top, b.top, k), .bottom = lerp(a.bottom, b.bottom, k), .w = lerp(a.w, b.w, k) };
    };
    return barrel[barrel.len - 1];
}

fn girth(r: *const Rig) f32 {
    return switch (r.recipe.build) {
        .lean => 0.86,
        .strong => 1,
        .heavy => 1.14,
    };
}

fn shag(r: *const Rig) f32 {
    return switch (r.recipe.coat) {
        .short => 0.45,
        .thick => 1,
        .shaggy => 1.55,
    };
}

fn hoop(r: *const Rig, s: Station, grow: f32, rough: f32, p: Figure, salt: usize) [around]V {
    const center = v(0, (s.top + s.bottom) / 2, s.z);
    var ring = paper.section(around, center, v(1, 0, 0), up, s.w * girth(r) * 1.06 + grow, (s.top - s.bottom) / 2 * 1.06 + grow);
    for (&ring, 0..) |*at, i| {
        const keel = calc.ramp(center.y - at.y, 0, (s.top - s.bottom) / 2);
        at.x *= 1 - 0.24 * keel;
        at.* = r.trunk(center.lerp(at.*, p.map.worn(salt + i, rough)));
    }
    return ring;
}

const Hide = struct { part: enum { fur, mantle, underfur }, shade: f32 = 1 };

fn fur(p: Figure, hide: Hide) camp.Ink(Figure) {
    return camp.ink(p, switch (hide.part) {
        .fur => .wolf_fur,
        .mantle => .wolf_mantle,
        .underfur => .wolf_underfur,
    });
}

// Face 1 of a section lies along the spine and face 5 lies under the belly.
const pelt = [around]Hide{
    .{ .part = .mantle },
    .{ .part = .mantle, .shade = saddle },
    .{ .part = .mantle },
    .{ .part = .fur },
    .{ .part = .underfur, .shade = 0.92 },
    .{ .part = .underfur },
    .{ .part = .underfur, .shade = 0.92 },
    .{ .part = .fur },
};

fn wrap(p: Figure, low: *const [around]V, high: *const [around]V, salt: usize) void {
    for (0..around) |i| {
        const j = (i + 1) % around;
        fur(p, pelt[i]).quad(low[i], low[j], high[j], high[i], pelt[i].shade * p.map.worn(salt + i, 0.12));
    }
}

fn tier(p: Figure, root: *const [around]V, hem: *const [around]V, first: usize, count: usize, salt: usize) void {
    for (first..first + count) |n| {
        const i = n % around;
        const j = (i + 1) % around;
        const shade = pelt[i].shade * p.map.worn(salt + i, 0.2);
        const coat = fur(p, pelt[i]);
        const split = 0.35 + 0.3 * p.map.noise(salt + 20 + i);
        const tip = 0.95 + 0.35 * p.map.noise(salt + 40 + i);
        coat.tri(root[i], root[j], root[i].lerp(root[j], split).lerp(hem[i].lerp(hem[j], split), tip), shade);
    }
}

fn torso(p: Figure, r: *const Rig) void {
    var last = hoop(r, barrel[0], 0, 0, p, 0);
    camp.ink(p, .wolf_fur).cap(&last, 1);
    for (barrel[1..], 1..) |station, j| {
        const next = hoop(r, station, 0.004 * r.breath * @as(f32, if (j == 3 or j == 4) 1 else 0), 0.05, p, 11 * j);
        wrap(p, &last, &next, 17 * j);
        last = next;
    }
    for (0..around) |i| fur(p, pelt[i]).tri(r.trunk(breast), last[i], last[(i + 1) % around], pelt[i].shade);
    const loose = shag(r);
    for ([_][2]f32{ .{ 0.62, 0.22 }, .{ -0.4, -0.78 } }, [_]usize{ 4, 3 }, [_]usize{ 3, 5 }, 0..) |span, first, count, k| {
        const root = hoop(r, barrelAt(span[0]), 0.002, 0, p, 0);
        const hem = hoop(r, barrelAt(span[1]), (if (k == 0) @as(f32, 0.085) else 0.05) * loose, 0.06, p, 60 + 11 * k);
        tier(p, &root, &hem, first, count, 640 + 60 * k);
    }
}

// 0 is the root of the neck between the shoulders and 1 is the nape.
fn neckRing(p: Figure, r: *const Rig, t: f32, grow: f32) [around]V {
    const at = r.neck[0].lerp(r.neck[1], t).lerp(r.neck[1].lerp(r.neck[2], t), t);
    const axis = r.neck[1].subtract(r.neck[0]).lerp(r.neck[2].subtract(r.neck[1]), t).normalize();
    const y = paper.orthogonal(up, axis);
    var ring = paper.section(around, at, y.crossProduct(axis), y, lerp(0.235, 0.165, t) * girth(r) + grow, lerp(0.36 * (1 - 0.3 * r.doze), 0.19, @sqrt(@max(0, t))) + grow * (1 - 0.5 * r.doze));
    for (&ring, 0..) |*pt, i| pt.* = at.lerp(pt.*, p.map.worn(90 + i, 0.06));
    return ring;
}

fn neck(p: Figure, r: *const Rig) void {
    var last = neckRing(p, r, 0, 0);
    for ([_]f32{ 0.5, 1 }, 0..) |t, j| {
        const next = neckRing(p, r, t, 0);
        wrap(p, &last, &next, 100 + 10 * j);
        last = next;
    }
    const loose = shag(r);
    for ([_][2]f32{ .{ 0.5, 0.06 }, .{ 0.9, 0.34 } }, 0..) |span, j| {
        const root = neckRing(p, r, span[0], 0.004);
        const hem = neckRing(p, r, span[1], (0.1 - 0.03 * @as(f32, @floatFromInt(j))) * loose);
        tier(p, &root, &hem, 0, around, 140 + 60 * j);
    }
}

fn skull(p: Figure, r: *const Rig) void {
    const h = model.framed(p, r.head);
    const snout: f32 = switch (r.recipe.muzzle) {
        .short => 0.82,
        .natural => 1,
        .long => 1.16,
    };
    const ahead = struct {
        fn of(z: f32, s: f32) f32 {
            return if (z > 0.15) 0.15 + (z - 0.15) * s else z;
        }
    }.of;
    const Row = struct { z: f32, y: f32, w: f32, h: f32 };
    const rows = [_]Row{
        .{ .z = -0.15, .y = 0.02, .w = 0.14, .h = 0.14 },
        .{ .z = 0.0, .y = 0.034, .w = 0.184, .h = 0.16 },
        .{ .z = 0.14, .y = 0.01, .w = 0.142, .h = 0.124 },
        .{ .z = 0.225, .y = -0.022, .w = 0.092, .h = 0.088 },
        .{ .z = 0.405, .y = -0.038, .w = 0.062, .h = 0.06 },
    };
    const mask = [around]Hide{
        .{ .part = .fur },
        .{ .part = .mantle, .shade = 1.08 },
        .{ .part = .fur },
        .{ .part = .underfur, .shade = 0.92 },
        .{ .part = .underfur },
        .{ .part = .underfur },
        .{ .part = .underfur },
        .{ .part = .underfur, .shade = 0.92 },
    };
    var rings: [rows.len][around]V = undefined;
    for (rows, &rings) |row, *ring| ring.* = paper.section(around, v(0, row.y, ahead(row.z, snout)), v(1, 0, 0), up, row.w, row.h);
    camp.ink(h, .wolf_mantle).cap(&rings[0], 1);
    for (rings[0 .. rows.len - 1], rings[1..], 0..) |*low, *high, j| for (0..around) |i| {
        const k = (i + 1) % around;
        const hide = if (j < 1) pelt[i] else mask[i];
        fur(h, hide).quad(low[i], low[k], high[k], high[i], hide.shade * p.map.worn(230 + 11 * j + i, 0.1));
    };
    const claw = camp.ink(h, .wolf_claws);
    const tip = ahead(0.405, snout);
    camp.ink(h, .wolf_underfur).cap(&rings[rows.len - 1], 0.94);
    claw.rod(5, v(0, -0.004, tip - 0.018), v(0, -0.014, tip + 0.032), 0.042, 0.032, 1);

    const loose = shag(r);
    const root = paper.section(around, v(0, 0.012, 0.08), v(1, 0, 0), up, 0.158, 0.138);
    const hem = paper.section(around, v(0, -0.015, -0.2), v(1, 0, 0), up, 0.2 + 0.07 * loose, 0.17 + 0.05 * loose);
    tier(h, &root, &hem, 3, 5, 260);

    const jaw = model.framed(h, Frame.turned(v(0, -0.075, 0.06), 0, -0.02 - 0.012 * (1 + r.breath), 0));
    const hinge = paper.section(4, v(0, -0.035, 0), v(1, 0, 0), up, 0.115, 0.054);
    const chin = paper.section(4, v(0, -0.032, ahead(0.36, snout) - 0.06), v(1, 0, 0), up, 0.046, 0.028);
    const under = camp.ink(jaw, .wolf_underfur);
    under.join(&hinge, &chin, 0.9);
    under.cap(&chin, 0.94);
    const pricked: f32 = switch (r.recipe.ears) {
        .flat => 1.05,
        .turned => 0.5,
        .pricked => 0,
    };
    for (sides, r.ears) |s, flick| {
        const lips = [_]V{ v(0.118 * s, -0.056, 0.14), v(0.084 * s, -0.068, ahead(0.24, snout)), v(0.05 * s, -0.078, ahead(0.4, snout)) };
        for (lips[0 .. lips.len - 1], lips[1..]) |a, b| claw.quad(a, b, b.add(v(0, -0.02, 0)), a.add(v(0, -0.02, 0)), 1);

        const inner = v(0.077 * s, 0.045, 0.196);
        const outer = v(0.117 * s, 0.06, 0.142);
        const open = 1 - 0.94 * r.shut;
        const eye = inner.lerp(outer, 0.5).add(v(0.006 * s, 0, 0.008));
        claw.quad(inner, eye.add(v(0, 0.021 * open, 0.002)), outer, eye.add(v(0.002 * s, -0.021 * open, 0.003)), 0.95);
        const out = v(0.004 * s, 0.001, 0.005);
        camp.ink(h, .wolf_eyes).quad(inner.lerp(outer, 0.28).add(out), eye.add(v(0, 0.01 * open, 0.002)).add(out), inner.lerp(outer, 0.74).add(out), eye.add(v(0.001 * s, -0.012 * open, 0.004)).add(out.scale(open)), 1);
        const brow = camp.ink(h, .wolf_mantle);
        const ridge = [_]V{ inner.add(v(-0.012 * s, 0.012, 0.014)), inner.add(v(-0.004 * s, 0.028, 0.002)), outer.add(v(-0.024 * s, 0.03, -0.004)), outer.add(v(-0.002 * s, 0.018, 0.004)) };
        brow.quad(ridge[0], ridge[1], ridge[2], ridge[3], saddle);
        brow.quad(ridge[0], ridge[3], outer, inner, 0.7);

        const fold = pricked + flick;
        const ear = model.framed(h, Frame.turned(v(0.1 * s, 0.135, -0.045), s * (0.35 + 0.5 * fold), -0.12 - 0.85 * fold, -0.26 * s));
        const a = v(-0.068, 0, 0.032);
        const b = v(0.068, 0, 0.032);
        const back = v(0, 0, -0.056);
        const point = v(0.004 * s, 0.175, -0.014);
        const outside = camp.ink(ear, .wolf_mantle);
        outside.tri(a, back, point, saddle);
        outside.tri(back, b, point, 1);
        outside.tri(a, b, point, 1);
        const lift = v(0, 0.01, 0.01);
        camp.ink(ear, .wolf_underfur).tri(a.scale(0.6).add(lift), b.scale(0.6).add(lift), point.scale(0.76).add(lift), 0.72);
    }
}

const LegRing = [6]V;

fn paw(p: Figure, ankle: LegRing, foot: Frame, is_fore: bool) void {
    const w: f32 = if (is_fore) 0.098 else 0.088;
    const z = toe(is_fore).z;
    const outline = [_][2]f32{ .{ w, 0.065 }, .{ w * 0.52, z }, .{ -w * 0.52, z }, .{ -w, 0.065 }, .{ -w * 0.72, -0.066 }, .{ w * 0.72, -0.066 } };
    var sole: [outline.len]V = undefined;
    var pads: [outline.len]V = undefined;
    for (outline, &sole, &pads) |xz, *low, *high| {
        low.* = foot.point(v(xz[0], -paw_height, xz[1]));
        high.* = foot.point(v(xz[0] * 0.92, if (xz[1] > 0.1) -0.012 else 0.004, xz[1] * 0.86));
    }
    const sock = camp.ink(p, .wolf_underfur);
    sock.join(&sole, &pads, 0.86);
    // The ankle ring has one point in front and one behind, and each serves two corners of the paw.
    for ([_][2]usize{ .{ 0, 0 }, .{ 2, 1 }, .{ 3, 2 }, .{ 5, 5 } }) |side| {
        const k = (side[0] + 1) % outline.len;
        sock.quad(pads[side[0]], pads[k], ankle[(side[1] + 1) % ankle.len], ankle[side[1]], if (side[0] < 3) 1 else 0.9);
    }
    sock.tri(pads[1], pads[2], ankle[1], 1);
    sock.tri(pads[4], pads[5], ankle[4], 0.9);
    sock.tri(pads[4], ankle[4], ankle[3], 0.9);
    sock.tri(pads[5], ankle[5], ankle[4], 0.9);
    const claw = camp.ink(p, .wolf_claws);
    for ([_]f32{ -0.5, 0, 0.5 }) |x| {
        const at = foot.point(v(x * w, -0.022, z * 0.985));
        claw.tri(at, foot.point(v(x * w - 0.009, -paw_height, z + 0.002)), foot.point(v(x * w + 0.009, -paw_height, z + 0.002)), 1);
    }
}

const LegSlice = struct { at: V, w: f32, d: f32 };

fn legs(p: Figure, r: *const Rig) void {
    const stout = girth(r);
    const loose = shag(r);
    for (r.legs, 0..) |leg, n| {
        const is_fore = n < 2;
        const s = sides[n % 2];
        const top = if (is_fore) r.chest.point(v(s * 0.13, 0.24, -0.03)) else r.hips.point(v(s * 0.11, 0.2, -0.03));
        const path = if (is_fore) [_]LegSlice{
            .{ .at = top, .w = 0.09, .d = 0.13 },
            .{ .at = leg.root.lerp(leg.joint, 0.2).add(v(0.02 * s, 0, -0.03)), .w = 0.135, .d = 0.19 },
            .{ .at = leg.joint, .w = 0.115, .d = 0.145 },
            .{ .at = leg.joint.lerp(leg.hock, 0.5), .w = 0.085, .d = 0.1 },
            .{ .at = leg.hock, .w = 0.074, .d = 0.08 },
        } else [_]LegSlice{
            .{ .at = top, .w = 0.1, .d = 0.15 },
            .{ .at = leg.root.lerp(leg.joint, 0.3).add(v(0.018 * s, 0, -0.045)), .w = 0.155, .d = 0.25 },
            .{ .at = leg.joint.add(v(0, 0, -0.015)), .w = 0.122, .d = 0.165 },
            .{ .at = leg.joint.lerp(leg.hock, 0.55), .w = 0.08, .d = 0.095 },
            .{ .at = leg.hock, .w = 0.072, .d = 0.085 },
        };
        const coat = camp.ink(p, .wolf_fur);
        const sock = camp.ink(p, .wolf_underfur);
        var last: LegRing = undefined;
        for (path, 0..) |part, j| {
            const next = if (j + 1 < path.len) path[j + 1].at else leg.paw.origin;
            const axis = next.subtract(path[j -| 1].at).normalize();
            const x = paper.orthogonal(v(1, 0, 0), axis);
            const ring = paper.section(6, part.at, x, axis.crossProduct(x), part.w * stout, part.d);
            if (j > 0) for (0..ring.len) |i| {
                const k = (i + 1) % ring.len;
                const inside = if (s > 0) i >= 1 and i <= 3 else i == 0 or i >= 4;
                (if (j == 4 or (inside and j > 1)) sock else coat).quad(last[i], last[k], ring[k], ring[i], (if (j == 4) @as(f32, 0.9) else 1) * p.map.worn(300 + 40 * n + 6 * j + i, 0.14));
            };
            if (j == 1 or j == 2) {
                const outer: usize = if (s > 0) 5 else 3;
                const tip = ring[4].lerp(next, 0.6).add(v(0.03 * s, -0.01, -0.08 * loose - if (is_fore) @as(f32, 0) else 0.04));
                (if (is_fore) sock else coat).tri(ring[outer], ring[4], tip, 0.9);
            }
            last = ring;
        }
        const ankle = paper.section(6, leg.paw.point(v(0, 0.045, 0.004)), leg.paw.x, leg.paw.z, 0.068, 0.072);
        sock.join(&last, &ankle, 0.94);
        paw(p, ankle, leg.paw, is_fore);
    }
}

fn brush(p: Figure, r: *const Rig) void {
    const radii = [_]f32{ 0.085, 0.115, 0.148, 0.156, 0.112, 0.012 };
    const loose = 0.7 + 0.3 * shag(r);
    var last: [6]V = undefined;
    for (r.tail, radii, 0..) |at, size, j| {
        const radius = size * loose;
        const axis = r.tail[@min(j + 1, 5)].subtract(r.tail[j -| 1]).normalize();
        const top = paper.orthogonal(v(0, 1, -1), axis);
        var ring = paper.section(6, at, top, axis.crossProduct(top), radius * 0.92, radius);
        for (&ring, 0..) |*pt, i| pt.* = at.lerp(pt.*, p.map.worn(500 + 7 * j + i, 0.18));
        if (j > 0) for (0..6) |i| {
            const k = (i + 1) % 6;
            const under = i >= 1 and i <= 3;
            const coat = camp.ink(p, if (under and j < 4) .wolf_fur else .wolf_mantle);
            const shade: f32 = if (j >= 4) saddle else 1;
            coat.quad(last[i], last[k], ring[k], ring[i], shade * p.map.worn(540 + 7 * j + i, 0.14));
            if ((j == 2 or j == 4) and !under) {
                const mid = ring[i].lerp(ring[k], 0.5);
                const tuft = mid.add(axis.scale(0.12 * loose)).add(mid.subtract(at).scale(0.24));
                coat.tri(ring[i], ring[k], tuft, 0.92 * shade * p.map.worn(580 + 7 * j + i, 0.14));
            }
        };
        last = ring;
    }
}

fn band(p: Figure, r: *const Rig, from: f32, to: f32, grow: f32, first: usize, count: usize, part: wardrobe.Part, shade: f32) void {
    const a = hoop(r, barrelAt(from), grow, 0, p, 0);
    const b = hoop(r, barrelAt(to), grow, 0, p, 0);
    const cloth = camp.ink(p, part);
    for (first..first + count) |k| {
        const i = k % around;
        const j = (i + 1) % around;
        cloth.quad(a[i], a[j], b[j], b[i], shade * p.map.worn(600 + k, 0.08));
    }
}

const collar_slack = 0.07;

const Skin = struct {
    bands: [5][2][around]V,

    fn of(p: Figure, r: *const Rig) Skin {
        const shoulders = [_][around]V{ hoop(r, barrel[3], 0, 0, p, 0), hoop(r, barrel[4], 0, 0, p, 0), hoop(r, barrel[5], 0, 0, p, 0), @splat(r.trunk(breast)) };
        const throat = [_][around]V{ neckRing(p, r, 0, 0), neckRing(p, r, 0.5, 0), neckRing(p, r, 1, 0) };
        return .{ .bands = .{ .{ shoulders[0], shoulders[1] }, .{ shoulders[1], shoulders[2] }, .{ shoulders[2], shoulders[3] }, .{ throat[0], throat[1] }, .{ throat[1], throat[2] } } };
    }

    fn depth(skin: *const Skin, from: V, toward: V) f32 {
        const ray = rl.Ray{ .position = from, .direction = toward };
        var far: f32 = 0;
        for (&skin.bands) |*b| for (0..around) |i| {
            const j = (i + 1) % around;
            for ([_][3]V{ .{ b[0][i], b[0][j], b[1][j] }, .{ b[0][i], b[1][j], b[1][i] } }) |face| {
                const hit = rl.getRayCollisionTriangle(ray, face[0], face[1], face[2]);
                if (hit.hit) far = @max(far, hit.distance);
            }
        };
        return far;
    }
};

fn harness(p: Figure, r: *const Rig) void {
    if (r.recipe.gear == .bare) return;
    if (r.recipe.gear == .blanket) {
        // The blanket covers face 7 on one flank, over the back to face 3 on the other.
        const weave = [_][2]f32{ .{ -0.36, 1.1 }, .{ -0.21, 0.74 }, .{ -0.12, 1.1 }, .{ 0.02, 0.74 }, .{ 0.1, 1 } };
        for (weave[0 .. weave.len - 1], weave[1..]) |a, b| band(p, r, a[0], b[0], 0.04, around - 1, 5, .wolf_blanket, a[1]);
    }
    band(p, r, 0.08, 0.17, 0.058, 0, around, .wolf_harness, 1);
    band(p, r, 0.06, 0.19, 0.068, 0, 3, .wolf_harness, 0.76);

    const tilt = r.chest.at(r.trunk(v(0, 1.1, 0.62))).nested(Frame.turned(calc.zero, 0, 0.5, 0));
    const wide = girth(r);
    const c = model.framed(p, tilt);
    const skin = Skin.of(p, r);
    const strapping = camp.ink(p, .wolf_harness);
    var rings: [2][around]V = undefined;
    for ([_]f32{ -0.05, 0.05 }, &rings) |z, *ring| {
        const middle = v(0, 0, z);
        ring.* = paper.section(around, middle, v(1, 0, 0), up, 0.59, 0.81);
        for (ring) |*at| {
            const toward = at.subtract(middle).normalize();
            const from = tilt.point(middle);
            at.* = middle.add(toward.scale(collar_slack + skin.depth(from, tilt.point(middle.add(toward)).subtract(from))));
        }
    }
    camp.ink(c, .wolf_harness).join(&rings[0], &rings[1], 1);
    for ([_]usize{ 0, 3, 4, 7 }) |i| {
        const at = rings[0][i].lerp(rings[1][i], 0.5);
        camp.ink(c, .wolf_brass).spike(4, at.scale(0.99), at.scale(1.06), 0.026, 1);
    }
    for (sides) |s| {
        const pad = r.trunk(v(s * 0.29 * wide, 1.12, 0.125));
        const loop = r.hanging(v(s * shaft_x, shaft_y, 0.125), 0.07);
        strap(strapping, pad, loop.add(v(0, 0.05, 0)), 0.045);
        strapping.rod(5, loop.add(v(0, 0, -0.04)), loop.add(v(0, 0, 0.04)), 0.062, 0.062, 0.76);
        const trace = tilt.point(rings[1][if (s > 0) 7 else 4]);
        strap(strapping, trace, r.hanging(v(s * (shaft_x + 0.01), shaft_y - 0.03, -1.0), 0.03), 0.03);
    }
}

fn strap(p: camp.Ink(Figure), a: V, b: V, width: f32) void {
    const across = b.subtract(a).normalize().crossProduct(v(1, 0, 0)).normalize().scale(width / 2);
    p.quad(a.add(across), a.subtract(across), b.subtract(across), b.add(across), 1);
}

fn emit(p: Figure, rig: Rig) void {
    torso(p, &rig);
    neck(p, &rig);
    skull(p, &rig);
    legs(p, &rig);
    brush(p, &rig);
    harness(p, &rig);
}

test "the wolf's planted paws hold still while the body walks over them" {
    const step = cycle / 240;
    var planted: [4]?f32 = @splat(null);
    var drift: f32 = 0;
    for (0..480) |i| {
        const travel = @as(f32, @floatFromInt(i)) * step;
        const pose = Pose{ .pos = v(0, 0, travel), .face = front, .travel = travel, .pace = 1 };
        const rig = Rig.of(pose);
        for (rig.legs, 0..) |leg, k| {
            const phase = @mod(Rig.phaseOf(pose, sides[k % 2], k < 2), 1);
            const down = phase < duty;
            if (!down) {
                planted[k] = null;
                continue;
            }
            const tip = leg.paw.point(toe(k < 2));
            try std.testing.expectApproxEqAbs(@as(f32, 0), tip.y, 0.0001);
            const at = travel + tip.z;
            if (planted[k]) |anchor| drift = @max(drift, @abs(anchor - at)) else planted[k] = at;
        }
    }
    try std.testing.expect(drift < 0.001);
}

test "the wolf sets paws down hind first on each side and always keeps two on the ground" {
    var order: [4]usize = undefined;
    var landed: usize = 0;
    var last: [4]f32 = undefined;
    for (0..401) |i| {
        const pose = Pose{ .pos = calc.zero, .face = front, .travel = cycle * (@as(f32, @floatFromInt(i)) - 0.5) / 400, .pace = 1 };
        var down: usize = 0;
        for (0..4) |k| {
            const phase = @mod(Rig.phaseOf(pose, sides[k % 2], k < 2), 1);
            down += @intFromBool(phase < duty);
            if (i > 0 and phase < last[k]) {
                order[landed] = k;
                landed += 1;
            }
            last[k] = phase;
        }
        try std.testing.expect(down >= 2 and down <= 3);
    }
    try std.testing.expectEqual(@as(usize, 4), landed);
    try std.testing.expectEqualSlices(usize, &.{ 3, 1, 2, 0 }, &order);
}

test "each hind paw lands in the print its forepaw left" {
    const fore_print = cycle * fore_lag + stepAt(0, fore).z;
    const hind_print = cycle + stepAt(0, hind).z;
    try std.testing.expectApproxEqAbs(fore_print, hind_print, 0.0001);
}

test "the wolf's legs keep their bone lengths and clear the ground through a stride" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for (0..64) |i| for ([_]f32{ 0, 0.5, 1 }) |pace| {
        const pose = Pose{ .pos = calc.zero, .face = front, .travel = cycle * @as(f32, @floatFromInt(i)) / 64, .pace = pace, .clock = @as(f32, @floatFromInt(i)) * 0.17 };
        const rig = Rig.of(pose);
        for (rig.legs, 0..) |leg, k| {
            const b = if (k < 2) fore else hind;
            try std.testing.expectApproxEqAbs(b.upper, leg.root.distance(leg.joint), 0.001);
            try std.testing.expectApproxEqAbs(b.lower, leg.joint.distance(leg.hock), 0.001);
            const bend = (leg.joint.z - leg.root.lerp(leg.hock, 0.5).z) * b.pole.z;
            try std.testing.expect(bend > 0);
            try std.testing.expectApproxEqAbs(b.foot, leg.hock.distance(leg.paw.origin), 0.001);
        }
        pose.dress(&mesh);
        for (mesh.vertices.items) |vertex| {
            try std.testing.expect(vertex.p.y > -0.02);
            try std.testing.expect(pose.bounds().contains(vertex.p));
        }
    };
}

test "the wolf keeps its bone lengths and its paws on the ground while it sits, lies down and gets up" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_][2]Posture{ .{ .standing, .sitting }, .{ .sitting, .lying }, .{ .standing, .lying }, .{ .lying, .standing }, .{ .sitting, .standing } }) |move| {
        for ([_]f32{ -1, 1 }) |side| for (0..41) |i| {
            const pose = Pose{ .pos = calc.zero, .face = front, .from = move[0], .to = move[1], .moved = @as(f32, @floatFromInt(i)) / 40, .side = side };
            const rig = Rig.of(pose);
            var down: usize = 0;
            for (rig.legs, 0..) |leg, k| {
                const b = if (k < 2) fore else hind;
                errdefer std.debug.print("{s} to {s} at {d:.3}, leg {d}: hock {d:.3} short, foot {d:.3}\n", .{ @tagName(move[0]), @tagName(move[1]), pose.moved, k, leg.root.distance(leg.hock), leg.hock.distance(leg.paw.origin) });
                try std.testing.expectApproxEqAbs(b.upper, leg.root.distance(leg.joint), 0.001);
                try std.testing.expectApproxEqAbs(b.lower, leg.joint.distance(leg.hock), 0.001);
                try std.testing.expectApproxEqAbs(b.foot, leg.hock.distance(leg.paw.origin), 0.004);
                down += @intFromBool(leg.paw.point(toe(k < 2)).y < 0.004);
            }
            errdefer std.debug.print("{d} down at {d:.3} {s} {s}\n", .{ down, pose.moved, @tagName(move[0]), @tagName(move[1]) });
            try std.testing.expect(down >= 2);
            try std.testing.expectApproxEqAbs(girdleRest(true).distance(girdleRest(false)), rig.chest.origin.distance(rig.hips.origin), 0.05);
            emit(.{ .map = .{ .frame = model.frameOf(pose.pos, pose.face), .seed = pose.seed }, .mesh = mesh.start(), .shadow_opacity = 1 }, rig);
            var lowest: f32 = 1;
            for (mesh.vertices.items) |vertex| {
                lowest = @min(lowest, vertex.p.y);
                try std.testing.expect(pose.bounds().contains(vertex.p));
            }
            errdefer std.debug.print("{s} to {s} at {d:.3}: lowest point {d:.3}\n", .{ @tagName(move[0]), @tagName(move[1]), pose.moved, lowest });
            try std.testing.expect(lowest > -0.09 and lowest < 0.01);
        };
    }
}

test "the wolf's standing weight goes off a paw before that paw lifts" {
    var lifted = [_]bool{false} ** 4;
    for (0..2600) |i| {
        const shift = Shift.at(@as(f32, @floatFromInt(i)) * 0.01);
        for (shift.steps, 0..) |step, k| {
            if (step.y < 0.01) continue;
            lifted[k] = true;
            try std.testing.expect(shift.lean * sides[k % 2] < -0.4);
        }
    }
    try std.testing.expectEqual([_]bool{true} ** 4, lifted);
}

test "the wolf sits now and then by day and mostly lies down at night" {
    var spent = std.EnumArray(enum { day, night }, std.EnumArray(Posture, f32)).initFill(.initFill(0));
    const dt = 0.25;
    for (0..12) |seed| for ([_]bool{ false, true }) |night| {
        var life = Life.init(std.Random.DefaultPrng.init(seed));
        for (0..8000) |_| {
            const before = life.to;
            life.update(night, dt);
            if (life.to != before and life.from == before and life.doze > 0) return error.WolfRoseAsleep;
            spent.getPtr(if (night) .night else .day).getPtr(life.to).* += dt / (12 * 8000 * 0.25);
        }
    };
    const day = spent.get(.day);
    const night = spent.get(.night);
    try std.testing.expect(day.get(.lying) == 0 and day.get(.sitting) > 0.05 and day.get(.sitting) < 0.4);
    try std.testing.expect(night.get(.lying) > 0.6 and night.get(.standing) > 0.02);
}

test "a wolf first met lying down stays asleep" {
    var met: usize = 0;
    for (0..12) |seed| {
        var life = Life.init(std.Random.DefaultPrng.init(seed));
        life.update(true, 0.1);
        if (life.to != .lying) continue;
        met += 1;
        try std.testing.expect(life.asleep and life.doze == 1);
    }
    try std.testing.expect(met > 0);
}

test "a standing wolf shifts its hips and steps its paws while a resting one keeps them still" {
    for (std.enums.values(Posture)) |posture| {
        var hips = [2]f32{ std.math.inf(f32), -std.math.inf(f32) };
        var lifted: f32 = 0;
        const settled = Rig.of(.{ .pos = calc.zero, .face = front, .from = posture, .to = posture });
        for (0..400) |i| {
            const rig = Rig.of(.{ .pos = calc.zero, .face = front, .from = posture, .to = posture, .clock = @as(f32, @floatFromInt(i)) * 0.1 });
            hips = .{ @min(hips[0], rig.hips.origin.x), @max(hips[1], rig.hips.origin.x) };
            for (rig.legs, settled.legs) |leg, was| lifted = @max(lifted, leg.paw.origin.y - was.paw.origin.y);
        }
        try std.testing.expectEqual(posture == .standing, hips[1] - hips[0] > 0.05);
        try std.testing.expectEqual(posture == .standing, lifted > 0.02);
    }
}
