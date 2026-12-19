const std = @import("std");
const rl = @import("raylib");
const art = @import("art.zig");
const calc = @import("calc.zig");
const arena = @import("arena.zig");
const game = @import("game.zig");
const grove = @import("grove.zig");
const render_target = @import("render_target.zig");
const trunks = @import("trunks.zig");
const world = @import("world.zig");
const V = rl.Vector3;
const v = V.init;
const vec = rl.math;

pub const max_treads = 24;
const max_marks = 12;
const wind_lean: f32 = 0.16;
const wind_heading: f32 = 0.6;
const wind_gust: f32 = 0.35;
const wind_rock: f32 = 0.6;
const wind_flutter: f32 = 0.3;
const calm_breeze: f32 = 1;
const storm_breeze: f32 = 2;
const tread_bend: f32 = 1.2;
const tread_travel: f32 = 0.65;
const tread_root: f32 = 0.12;
const tread_floor: f32 = 0.1;
const tread_core: f32 = 0.35;
const tread_height: f32 = 0.9;
const tread_margin: f32 = 0.4;
const tread_part: f32 = 1.6;
const tread_drag: f32 = 0.6;
const stride: f32 = 0.9;
const shortest: f32 = 0.05;
const stray: f32 = 2;
const lie_time: f32 = 0.12;
const rise_time: f32 = 1.1;

pub const glsl = std.fmt.comptimePrint("const int maxTreads = {d};\n", .{max_treads}) ++
    "const float windLean = " ++ render_target.glslFloat(wind_lean) ++
    ", windGust = " ++ render_target.glslFloat(wind_gust) ++
    ", windRock = " ++ render_target.glslFloat(wind_rock) ++
    ", windFlutter = " ++ render_target.glslFloat(wind_flutter) ++
    ", treadBend = " ++ render_target.glslFloat(tread_bend) ++
    ", treadTravel = " ++ render_target.glslFloat(tread_travel) ++
    ", treadRoot = " ++ render_target.glslFloat(tread_root) ++
    ", treadFloor = " ++ render_target.glslFloat(tread_floor) ++
    ", treadCore = " ++ render_target.glslFloat(tread_core) ++
    ", treadPart = " ++ render_target.glslFloat(tread_part) ++
    ", treadDrag = " ++ render_target.glslFloat(tread_drag) ++
    ", treadHeight = " ++ render_target.glslFloat(tread_height) ++ ";\n" ++
    "const vec2 windHeading = vec2(" ++ render_target.glslFloat(@cos(wind_heading)) ++ ", " ++ render_target.glslFloat(@sin(wind_heading)) ++ ");\n" ++
    @embedFile("foliage_motion.glsl");

const wind_travel: f32 = storm_breeze * wind_lean * @sqrt(1 + wind_flutter * wind_flutter);
const bend_travel: f32 = 2 * @sin(tread_bend / 2);

// The farthest a point can move, for culling.
pub fn travel(vertex: *const grove.Vertex) f32 {
    const radius = vec.vector3Length(v(vertex.stem[0], vertex.stem[1], vertex.stem[2]));
    return wind_travel * vertex.arm + @min(tread_travel, bend_travel * radius);
}

// Where `p` stands from the root it lies down around. Leaves on a tree have none, so only the wind moves them.
pub fn stemFrom(root: V, p: V) [3]f16 {
    return .{ @floatCast(p.x - root.x), @floatCast(p.y - root.y), @floatCast(p.z - root.z) };
}

pub fn breeze(outdoors: bool, overcast: f32) f32 {
    return if (outdoors) std.math.lerp(calm_breeze, storm_breeze, overcast) else 0;
}

const limb_give: f32 = 0.3;
const leaf_give: f32 = 0.35;

// A part held at `root` whose arm grows from `hold` there.
pub const Flex = struct {
    root: V,
    hold: f32 = 0,
    span: f32,
    give: f32,

    pub fn limb(l: *const trunks.Limb, hold: f32) Flex {
        const root = l.nodes[0].p;
        return .{ .root = root, .hold = hold, .span = vec.vector3Distance(root, l.tip()), .give = limb_give };
    }

    pub fn leaves(at: V, hold: f32, size: f32) Flex {
        return .{ .root = at, .hold = hold, .span = size, .give = leaf_give };
    }

    pub fn arm(f: Flex, p: V) f32 {
        const distance = vec.vector3Distance(f.root, p);
        return f.hold + f.give * distance * @min(1, distance / f.span);
    }

    pub fn apply(f: Flex, vertices: []grove.Vertex) void {
        for (vertices) |*vertex| vertex.arm = f.arm(vertex.p);
    }
};

// Grass, reeds and flowers are held at the ground, so a point is as free as it is high.
pub fn standingArm(local: V, scale: f32) f32 {
    return scale * @max(0, local.y);
}

const Mark = struct { at: V, time: f32 };

// Where one body has lately walked, so what it trod on stays down a moment and eases back up.
pub const Track = struct {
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

// How flat a plant still lies once the body has been gone this long.
fn left(age: f32) f32 {
    return 1 - calc.ease(age, lie_time, lie_time + rise_time);
}

pub const Tracks = struct {
    hero: Track = .{},
    foes: [game.foe_slots]Track = @splat(.{}),

    pub fn gather(t: *Tracks, g: *const game.Game, actors: *const art.Actors) Treads {
        var steps = Steps{};
        t.hero.follow(g.pos, g.face, g.time);
        t.hero.lay(&steps, g.pos, arena.actor_radius, 1, g.time);
        for (&g.foes, &actors.foes, actors.visibility, &t.foes) |*foe, *actor, shown, *track| {
            const weight = shown * (1 - foe.sink());
            if (actor.* == null or weight <= 0 or foe.tune().sac) {
                track.marks.len = 0;
                continue;
            }
            const girth = foe.tune().girth;
            if (foe.centipede_motion) |*c| {
                for (1..c.body.len) |i| steps.add(g.pos, c.body[c.lead.index(i)], c.body[c.lead.index(i - 1)], girth, weight, weight);
                continue;
            }
            track.follow(foe.pos, foe.face, g.time);
            track.lay(&steps, g.pos, girth, weight, g.time);
        }
        return steps.nearest();
    }
};

// One stretch of ground a body has pressed, laid out as the shader reads it.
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

    // The ground all of them cover, so plants elsewhere skip the search.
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
    const body_steps = @max(max_marks, @typeInfo(@import("twinned_centipede.zig").Body).array.len);
    list: std.BoundedArray(Step, (1 + game.foe_slots) * body_steps) = .{},

    fn add(steps: *Steps, center: V, from: V, to: V, girth: f32, from_press: f32, to_press: f32) void {
        const press = @max(from_press, to_press);
        if (press <= 0 or calc.distXZ(from, to) == 0) return;
        steps.list.appendAssumeCapacity(.{
            .tread = .{ .from = .{ from.x, from.z }, .to = .{ to.x, to.z }, .height = arena.floor_y + to.y, .reach = girth + tread_margin, .from_press = from_press, .to_press = to_press },
            .rank = (1 + calc.distXZ(center, to)) / press,
        });
    }

    // A body fading in starts at an endless rank, and press fades toward the first rank left out, so no tread pops as the order changes.
    fn nearest(steps: *Steps) Treads {
        const ranked = steps.list.slice();
        std.mem.sort(Step, ranked, {}, Step.before);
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

test "a tread fades to nothing before a nearer one takes its place" {
    var steps = Steps{};
    for (0..max_treads + 2) |i| {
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

test "footstep travel is capped independently of wind in the culling bounds" {
    for ([_]f32{ 0, 0.25, 1.5, 6 }) |height| {
        const tip = grove.Vertex{ .p = v(0, height, 0), .c = .white, .uv = .{ .x = 0, .y = 0 }, .arm = height, .stem = .{ 0, @floatCast(height), 0 } };
        const fold = travel(&tip) - wind_travel * height;
        const expected = if (height < 1) bend_travel * height else tread_travel;
        try std.testing.expectApproxEqAbs(expected, fold, 0.000001);
    }
}

test "trees sway as far at every scale" {
    var reach: [3]f32 = undefined;
    for (&reach, [_]f32{ 0.6, 1, 2.2 }) |*most, scale| {
        most.* = try grove.treeArm(.{ .kind = .tree, .x = 0, .z = 0, .seed = 9, .scale = scale });
        try std.testing.expect(most.* > 0);
    }
    try std.testing.expectEqual(reach[0], reach[1]);
    try std.testing.expectEqual(reach[1], reach[2]);
}

test "plants flex from a still base, hard scenery stays rigid and nothing bends through its floor" {
    for (std.enums.values(world.Kind)) |kind| {
        if (!grove.baked(kind) or kind.ruin()) continue;
        for (0..12) |seed| {
            const batch = try grove.localBatch(.{ .kind = kind, .x = 0, .z = 0, .seed = seed }, .{}, .{});
            defer batch.deinit();
            var most: f32 = 0;
            for (batch.items) |part| {
                for (batch.vertices[part.first..][0..part.count]) |vertex| {
                    if (kind == .great_twinned_toad) {
                        try std.testing.expect(vertex.arm <= 0);
                        if (vertex.p.y <= arena.floor_y + 0.001) try std.testing.expectEqual(@as(f32, 0), vertex.arm);
                    } else try std.testing.expect(vertex.arm >= 0);
                    if (part.joint == .segment) try std.testing.expectEqual(@as(f32, 0), vertex.arm);
                    most = @max(most, vertex.arm);
                }
            }
            try std.testing.expectEqual(supple(kind), most > 0);
            if (!supple(kind) or kind.trunked()) {
                for (batch.vertices) |vertex| {
                    if (vertex.arm >= 0) try std.testing.expectEqual([3]f16{ 0, 0, 0 }, vertex.stem);
                }
                continue;
            }
            const root_limit: f32 = switch (kind) {
                .mushroom_cluster => @import("mushroom.zig").cluster_spread + 0.001,
                .puffballs => @import("mushroom.zig").puffball_spread + 0.001,
                else => 0.15,
            };
            for (batch.vertices) |vertex| {
                try std.testing.expectApproxEqAbs(vertex.arm, @max(0, vertex.stem[1]), 0.001);
                try std.testing.expectApproxEqAbs(@max(0, vertex.p.y - arena.floor_y), vertex.arm, 0.0001);
                const root = [2]f32{ vertex.p.x - vertex.stem[0], vertex.p.z - vertex.stem[2] };
                try std.testing.expect(@sqrt(root[0] * root[0] + root[1] * root[1]) < root_limit);
            }
        }
    }
}

pub fn supple(kind: world.Kind) bool {
    return kind.trunked() or kind.tuft() or switch (kind) {
        .tall_grass, .cattails, .flowers, .mushroom_cluster, .puffballs => true,
        else => false,
    };
}
