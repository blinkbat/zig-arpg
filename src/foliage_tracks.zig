const std = @import("std");
const list = @import("list.zig");
const rl = @import("raylib");
const art = @import("art.zig");
const calc = @import("calc.zig");
const arena = @import("arena.zig");
const game = @import("game.zig");
const foe_kind = @import("foe_kind.zig");
const V = rl.Vector3;
const v = V.init;

const max_treads = @import("foliage.zig").max_treads;
const max_marks = 12;
const tread_margin: f32 = 0.4;
const stride: f32 = 0.9;
const shortest: f32 = 0.05;
const stray: f32 = 2;
const lie_time: f32 = 0.12;
const rise_time: f32 = 1.1;

const Mark = struct { at: V, time: f32 };

const Track = struct {
    marks: std.BoundedArray(Mark, max_marks) = .{},
    at: V = v(0, 0, 0),
    heading: V = v(0, 0, 1),

    pub fn follow(t: *Track, at: V, facing: V, time: f32) void {
        const walked = t.marks.slice();
        if (walked.len == 0 or time < walked[walked.len - 1].time or calc.distXZ(at, t.at) > stray) {
            t.* = .{ .at = at, .heading = calc.directionOrFacing(facing, t.heading) };
            t.marks.appendAssumeCapacity(.{ .at = at, .time = time });
            return;
        }
        const last = walked[walked.len - 1];
        t.at = at;
        const gone = calc.distXZ(last.at, at);
        if (gone > shortest) t.heading = calc.directionOrFacing(at.subtract(last.at), t.heading);
        if (gone < stride) return;
        if (t.marks.len == max_marks) _ = t.marks.orderedRemove(0);
        t.marks.appendAssumeCapacity(.{ .at = at, .time = time });
    }

    fn lay(t: *const Track, steps: *Steps, center: V, girth: f32, weight: f32, time: f32) void {
        const walked = t.marks.constSlice();
        if (walked.len == 0) return;
        const last = walked[walked.len - 1];
        if (calc.distXZ(last.at, t.at) > shortest)
            steps.add(center, last.at, t.at, girth, weight * left(time - last.time), weight)
        else
            steps.add(center, t.at.subtract(t.heading.scale(shortest)), t.at, girth, weight, weight);
        for (walked[0 .. walked.len - 1], walked[1..]) |from, to| {
            steps.add(center, from.at, to.at, girth, weight * left(time - from.time), weight * left(time - to.time));
        }
    }
};

fn left(age: f32) f32 {
    return 1 - calc.ease(age, lie_time, lie_time + rise_time);
}

pub const Tracks = struct {
    hero: Track = .{},
    foes: []Track = &.{},
    active: std.StaticBitSet(foe_kind.max_slots) = .initEmpty(),

    pub fn deinit(t: *Tracks) void {
        list.allocator.free(t.foes);
    }

    pub fn reset(t: *Tracks) void {
        t.hero = .{};
        @memset(t.foes, .{});
        t.active = .initEmpty();
    }

    pub fn hold(t: *Tracks, count: usize) void {
        list.hold(Track, &t.foes, count, .{});
    }

    pub fn gather(t: *Tracks, g: *const game.Game, actors: *const art.Actors) Treads {
        var steps = Steps{};
        t.hero.follow(g.pos, g.face, g.time);
        t.hero.lay(&steps, g.pos, arena.actor_radius, 1, g.time);
        t.hold(g.foes.len);
        for (actors.visibility, 0..) |shown, i| {
            if (shown == 0 and !t.active.isSet(i)) continue;
            const track = &t.foes[i];
            const foe = &g.foes[i];
            const actor = &actors.foes[i];
            const weight = shown * (1 - foe.sink());
            if (actor.* == null or weight <= 0 or foe.tune().gait == .float) {
                track.marks.len = 0;
                t.active.unset(i);
                continue;
            }
            const girth = foe.tune().girth;
            if (foe.centipede_motion) |*c| {
                for (1..c.body.len) |segment| steps.add(g.pos, c.body[c.lead.index(segment)], c.body[c.lead.index(segment - 1)], girth, weight, weight);
                continue;
            }
            t.active.set(i);
            track.follow(foe.pos, foe.face, g.time);
            track.lay(&steps, g.pos, girth, weight, g.time);
        }
        return steps.nearest();
    }
};

// One pressed stretch in shader order.
pub const Tread = extern struct {
    from: [2]f32,
    to: [2]f32,
    height: f32,
    reach: f32,
    from_press: f32,
    to_press: f32,
};

pub const Treads = struct {
    list: std.BoundedArray(Tread, max_treads) = .{},

    pub fn area(t: *const Treads) rl.Vector4 {
        var lo: [2]f32 = @splat(std.math.inf(f32));
        var hi: [2]f32 = @splat(-std.math.inf(f32));
        for (t.list.constSlice()) |tread| for (0..2) |i| {
            lo[i] = @min(lo[i], @min(tread.from[i], tread.to[i]) - tread.reach);
            hi[i] = @max(hi[i], @max(tread.from[i], tread.to[i]) + tread.reach);
        };
        return if (t.list.len == 0) .init(0, 0, 0, 0) else .init(lo[0], lo[1], hi[0], hi[1]);
    }
};

const Step = struct {
    tread: Tread,
    rank: f32,

    fn before(_: void, a: Step, b: Step) bool {
        return a.rank < b.rank;
    }
};

const Steps = struct {
    list: std.BoundedArray(Step, max_treads + 1) = .{},

    fn keep(steps: *Steps, step: Step) void {
        const ranked = steps.list.constSlice();
        var i = ranked.len;
        while (i > 0 and Step.before({}, step, ranked[i - 1])) i -= 1;
        if (i == max_treads + 1) return;
        if (ranked.len == max_treads + 1) steps.list.len -= 1;
        steps.list.insert(i, step) catch unreachable;
    }

    fn add(steps: *Steps, center: V, from: V, to: V, girth: f32, from_press: f32, to_press: f32) void {
        const press = @max(from_press, to_press);
        if (press <= 0 or calc.distXZ(from, to) == 0) return;
        steps.keep(.{
            .tread = .{ .from = .{ from.x, from.z }, .to = .{ to.x, to.z }, .height = arena.floor_y + to.y, .reach = girth + tread_margin, .from_press = from_press, .to_press = to_press },
            .rank = (1 + calc.distXZ(center, to)) / press,
        });
    }

    // Rank fading bodies from infinity and taper pressure toward the first omitted rank to avoid popping.
    fn nearest(steps: *const Steps) Treads {
        const ranked = steps.list.constSlice();
        const edge = if (ranked.len > max_treads) ranked[max_treads].rank else std.math.inf(f32);
        var treads = Treads{};
        for (ranked[0..@min(ranked.len, max_treads)]) |step| {
            const kept = if (std.math.isInf(edge)) @as(f32, 1) else 1 - calc.ease(step.rank, 0.8 * edge, edge);
            if (kept <= 0) continue;
            var tread = step.tread;
            tread.from_press *= kept;
            tread.to_press *= kept;
            treads.list.appendAssumeCapacity(tread);
        }
        return treads;
    }
};

test "hidden foes leave no footprints when their slots return" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game.with(.{}, area);
    defer g.deinit();
    g.clearFoes();
    g.vision.revealAll();
    const i = g.foes.len - 1;
    g.foes[i] = .spawn(.skeleton_warrior, g.pos);
    var actors = art.Actors.init(&g, area);
    defer actors.deinit();
    var tracks = Tracks{};
    defer tracks.deinit();
    actors.visibility[i] = 0.5;
    _ = tracks.gather(&g, &actors);
    try std.testing.expect(tracks.active.isSet(i));
    actors.visibility[i] = 0;
    _ = tracks.gather(&g, &actors);
    try std.testing.expect(!tracks.active.isSet(i));
    try std.testing.expectEqual(0, tracks.foes[i].marks.len);
    actors.visibility[i] = 1;
    _ = tracks.gather(&g, &actors);
    try std.testing.expectEqual(1, tracks.foes[i].marks.len);
    tracks.reset();
    try std.testing.expectEqual(0, tracks.active.count());
}

test "the nearest treads and first omitted rank match a stable sort including ties" {
    var steps = Steps{};
    var all: [max_marks * 100]Step = undefined;
    for (&all, 0..) |*step, i| {
        const x: f32 = @floatFromInt(i);
        const rank: f32 = @floatFromInt((i * 47) % 113);
        step.* = .{ .rank = rank, .tread = .{ .from = .{ x, 0 }, .to = .{ x, 1 }, .height = 0, .reach = 1, .from_press = 1, .to_press = 1 } };
        steps.keep(step.*);
    }
    std.mem.sort(Step, &all, {}, Step.before);
    try std.testing.expectEqualDeep(@as([]const Step, all[0 .. max_treads + 1]), steps.list.constSlice());
}

test "a tread fades to nothing before a nearer one takes its place" {
    var steps = Steps{};
    for (0..max_treads + 1) |i| {
        const x: f32 = @floatFromInt(i);
        steps.add(v(0, 0, 0), v(x, 0, 1), v(x, 0, 0), 0.3, 1, 1);
        steps.list.slice()[i].rank = x;
    }
    const last = max_treads - 1;
    var previous: ?f32 = null;
    for (0..101) |i| {
        var copy = steps;
        copy.list.slice()[last].rank = last + @as(f32, @floatFromInt(i)) / 100;
        const treads = copy.nearest();
        const kept = for (treads.list.constSlice()) |t| {
            if (t.to[0] == last) break t.to_press;
        } else 0;
        if (previous) |before| try std.testing.expect(kept <= before and before - kept < 0.03);
        previous = kept;
    }
    try std.testing.expectEqual(0, previous.?);
}

test "a body fading in never jolts the treads around it" {
    const frames = 20000;
    for ([_]f32{ 0.5, 60 }) |distance| {
        var previous: [max_treads]f32 = @splat(1);
        for (1..frames + 1) |i| {
            var steps = Steps{};
            for (0..max_treads) |k| {
                const at: f32 = @floatFromInt(k);
                steps.add(v(0, 0, 0), v(at, 0, 1), v(at, 0, 0), 0.3, 1, 1);
            }
            const weight = @as(f32, @floatFromInt(i)) / frames;
            steps.add(v(0, 0, 0), v(distance, 0, 1), v(distance, 0, 0), 0.3, weight, weight);
            var press: [max_treads]f32 = @splat(0);
            for (steps.nearest().list.constSlice()) |t| {
                const x = t.to[0];
                if (x == @floor(x) and x < max_treads) press[@intFromFloat(x)] = t.to_press;
            }
            for (previous, press) |a, b| try std.testing.expect(@abs(a - b) < 0.02);
            previous = press;
        }
    }
}

test "ground behind a runner stays pressed, then rises smoothly, and a warp leaves no trail" {
    const dt = @import("driver.zig").frame_dt;
    const speed = @import("hero_motion.zig").sprint_speed;
    var track = Track{};
    var time: f32 = 0;
    var x: f32 = 0;
    for (0..240) |_| {
        track.follow(v(x, 0, 0), v(1, 0, 0), time);
        time += dt;
        x += speed * dt;
    }
    const pressAt = struct {
        fn at(t: *const Track, where: f32, now: f32) f32 {
            var steps = Steps{};
            t.lay(&steps, t.at, 0.3, 1, now);
            var press: f32 = 0;
            for (steps.list.constSlice()) |step| {
                const a = step.tread.from[0];
                const b = step.tread.to[0];
                if (where >= a and where <= b) press = @max(press, std.math.lerp(step.tread.from_press, step.tread.to_press, (where - a) / (b - a)));
            }
            return press;
        }
    }.at;
    const now = time - dt;
    try std.testing.expectApproxEqAbs(@as(f32, 1), pressAt(&track, track.at.x, now), 0.0001);
    try std.testing.expect(pressAt(&track, track.at.x - 0.5 * lie_time * speed, now) > 0.95);
    try std.testing.expect(pressAt(&track, track.at.x - (lie_time + rise_time) * speed, now) < 0.02);
    const fixed = track.at.x - 1;
    var previous = pressAt(&track, fixed, now);
    for (1..90) |i| {
        const press = pressAt(&track, fixed, now + dt * @as(f32, @floatFromInt(i)));
        try std.testing.expect(press <= previous and previous - press < 0.05);
        previous = press;
    }
    try std.testing.expectEqual(@as(f32, 0), previous);
    track.follow(v(x + 2 * stray, 0, 0), v(1, 0, 0), time);
    try std.testing.expectEqual(@as(usize, 1), track.marks.len);
}
