const std = @import("std");
const rl = @import("raylib");
const game = @import("game.zig");
const play_camera = @import("play_camera.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const bow = @import("bow.zig");
const paper = @import("paper.zig");
const render_target = @import("render_target.zig");
const slime = @import("slime.zig");
const bloat_model = @import("bloat.zig");
const golem = @import("golem.zig");
const centipede = @import("twinned_centipede.zig");
const larva = @import("larva.zig");
const mother_lantern = @import("mother_lantern.zig");
const hazard_art = @import("lantern_hazard_art.zig");
const melee = @import("melee.zig");
const stone_art = @import("stone_art.zig");
const figure_pose = @import("figure_pose.zig");
const wardrobe = @import("wardrobe.zig");
const canvas = @import("canvas.zig");
const crystal_model = @import("crystal.zig");
const art = @import("art.zig");
const ailment_model = @import("ailments.zig");
const imp = @import("fire_imp.zig");
const mimic = @import("mimic.zig");
const warrior = @import("skeleton_warrior.zig");
const arc = @import("arc.zig");

const V = game.V;
const v = game.v;
const Color = rl.Color;
const fx = @import("fx.zig");
const vision = @import("vision.zig");
const TerrainFade = vision.TerrainFade;
const toad = @import("great_twinned_toad.zig");
const particleColor = fx.particleColor;
const rgb = canvas.rgb;
const height = canvas.height;
const tri = canvas.tri;
const texCoord = canvas.texCoord;
const quad = canvas.quad;
const tint = paper.tint;
const f = @import("masonry.zig").number;

const tau: f32 = std.math.tau;
const Actors = art.Actors;

fn fireClock(time: f32, bowl: arena.Brazier) f32 {
    return time + f(bowl.seed % 8191) * 0.007 + @mod(bowl.foot.x * 0.73 + bowl.foot.z * 0.47, tau);
}

const coal_count = 10;
const coal_bed_drop: f32 = 0.09;
const coal_spread: f32 = 0.09;
const coal_reach: f32 = coal_spread * @sqrt(@as(f32, coal_count - 1)) + 0.1;

fn coalBounds(bowl: arena.Brazier) paper.Bounds {
    return .{ .center = bowl.world(v(0, arena.brazier_lip_y - coal_bed_drop, 0)), .radius = coal_reach * bowl.scale };
}

pub fn drawCoals(time: f32, braziers: []const arena.Brazier, region: ?*const Region) void {
    for (braziers) |bowl| {
        if (bowl.kind != .brazier or !reachesRegion(region, coalBounds(bowl))) continue;
        const clock = fireClock(time, bowl);
        for (0..coal_count) |i| {
            const angle = f(i) * calc.golden_angle;
            const center = paper.circlePoint(v(0, arena.brazier_lip_y - coal_bed_drop, 0), coal_spread * @sqrt(f(i)), angle);
            const radius = 0.078 + 0.018 * @sin(angle);
            const coal = stone_art.posedRing(5, bowl, center, radius);
            const peak = bowl.world(v(center.x + 0.024 * @cos(angle), center.y + 0.037, center.z));
            for (coal, 0..) |p, j| {
                const ember = 0.5 + 0.5 * @sin(clock * 2.3 + angle + f(j) * 0.7);
                tri(p, peak, coal[(j + 1) % coal.len], if (j == i % coal.len) tint(rgb(0xef6324), 0.7 + 0.3 * ember) else tint(rgb(0x573328), 0.65 + 0.45 * ember));
            }
        }
    }
}

fn solid(comptime rings: usize, comptime sides: usize, points: *const [rings][sides]V, colors: [rings]Color, forward: V) void {
    var inside = v(0, 0, 0);
    for (points) |row| for (row) |p| {
        inside = rl.math.vector3Add(inside, p);
    };
    inside = rl.math.vector3Scale(inside, 1 / f(rings * sides));
    for (0..rings - 1) |i| for (0..sides) |j| {
        const k = (j + 1) % sides;
        facet(.{ points[i][j], points[i][k], points[i + 1][k] }, .{ colors[i], colors[i], colors[i + 1] }, inside, forward);
        facet(.{ points[i][j], points[i + 1][k], points[i + 1][j] }, .{ colors[i], colors[i + 1], colors[i + 1] }, inside, forward);
    };
}

fn facesEye(corners: [3]V, inside: V, forward: V) bool {
    const a, const b, const c = corners;
    const n = paper.triNormal(a, b, c);
    const outward = rl.math.vector3DotProduct(n, rl.math.vector3Subtract(paper.triCenter(a, b, c), inside));
    return outward * rl.math.vector3DotProduct(n, forward) < 0;
}

fn facet(corners: [3]V, colors: [3]Color, inside: V, forward: V) void {
    if (!facesEye(corners, inside, forward)) return;
    for (corners, colors) |p, color| paper.colorVertex(p, color);
}

test "a puff shows only the facets that face the eye, whatever their winding" {
    const points = blob(3, 7, v(1, 2, 3), v(0.3, 0.2, 0.25), 0.4);
    const forward = rl.math.vector3Normalize(v(0.2, -0.8, -0.6));
    const center = v(1, 2, 3);
    var shown: usize = 0;
    for (0..3) |i| for (0..7) |j| {
        const k = (j + 1) % 7;
        const corners = [3]V{ points[i][j], points[i][k], points[i + 1][k] };
        const reversed = [3]V{ corners[0], corners[2], corners[1] };
        try std.testing.expectEqual(facesEye(corners, center, forward), facesEye(reversed, center, forward));
        if (!facesEye(corners, center, forward)) continue;
        shown += 1;
        const centroid = paper.triCenter(corners[0], corners[1], corners[2]);
        try std.testing.expect(rl.math.vector3DotProduct(rl.math.vector3Subtract(centroid, center), forward) < 0.05);
    };
    try std.testing.expect(shown > 0 and shown < 21);
}

pub fn blob(comptime bands: usize, comptime sides: usize, center: V, radii: V, turn: f32) [bands + 1][sides]V {
    var points: [bands + 1][sides]V = undefined;
    for (&points, 0..) |*row, i| {
        const theta = std.math.pi * f(i) / bands;
        const stagger: f32 = if (i % 2 == 1) 0.5 else 0;
        for (row, 0..) |*p, j| {
            const a = turn + tau * (f(j) + stagger) / sides;
            p.* = v(center.x + @sin(theta) * @cos(a) * radii.x, center.y + @cos(theta) * radii.y, center.z + @sin(theta) * @sin(a) * radii.z);
        }
    }
    return points;
}

const FireMote = struct {
    const count = 5;
    const curl_width: f32 = 0.08;
    const drift_x: f32 = 0.25;
    const drift_z: f32 = 0.13;
    const base_height: f32 = 0.13;
    const rise: f32 = 0.58;
    const rise_variation: f32 = 0.18;
    const width: f32 = 0.009;
    const tall_base: f32 = 1.35;
    const tall_gain: f32 = 1.1;
    const highest = rise + rise_variation;
    const half_x = drift_x / 2 + curl_width;
    const half_z = drift_z / 2 + curl_width;
    const radius = @sqrt(half_x * half_x + highest * highest / 4 + half_z * half_z) + width * @sqrt(2 + (tall_base + tall_gain) * (tall_base + tall_gain));
    const midpoint = v(drift_x / 2, base_height + highest / 2, -drift_z / 2);

    point: V,
    size: V,
    progress: f32,

    fn at(bowl: arena.Brazier, clock: f32, j: usize) FireMote {
        const a = f(j) * calc.golden_angle;
        const t = @mod(clock * (0.53 + 0.12 * @cos(a)) + f(j) / count, 1);
        const curl = a + t * 5;
        const offset = v(drift_x * t * t + curl_width * @sin(curl), base_height + (rise + rise_variation * @cos(a)) * t, -drift_z * t + curl_width * @cos(curl));
        const size = bowl.scale * (width + width * (1 - t));
        return .{ .point = paper.along(bowl.pos, offset, bowl.scale), .size = v(size, size * (tall_base + tall_gain * t), size), .progress = t };
    }

    fn bounds(bowl: arena.Brazier) paper.Bounds {
        return .{ .center = paper.along(bowl.pos, midpoint, bowl.scale), .radius = radius * bowl.scale };
    }
};

const FireMotes = struct {
    bounds: paper.Bounds,
    cubes: [FireMote.count]struct { bounds: paper.Bounds, size: V, color: Color },

    fn prepare(bowl: arena.Brazier, time: f32, sight: f32, region: ?*const Region) ?FireMotes {
        const bounds = FireMote.bounds(bowl);
        if (!reachesRegion(region, bounds)) return null;
        var motes = FireMotes{ .bounds = bounds, .cubes = undefined };
        const clock = fireClock(time, bowl);
        for (&motes.cubes, 0..) |*cube, j| {
            const mote = FireMote.at(bowl, clock, j);
            var color = particleColor(rgb(if (j % 3 == 0) 0xffce62 else 0xff8939), calc.arch(mote.progress));
            color.a = calc.fadeByte(color.a, sight);
            cube.* = .{
                .bounds = cubeBounds(mote.point, mote.size),
                .size = mote.size,
                .color = color,
            };
        }
        return motes;
    }

    fn draw(motes: *const FireMotes, region: ?*const Region) void {
        if (!reachesRegion(region, motes.bounds)) return;
        for (&motes.cubes) |*cube| {
            if (reachesRegion(region, cube.bounds)) rl.drawCubeV(cube.bounds.center, cube.size, cube.color);
        }
    }
};

test "the fire emitter bound contains each moving mote and its cube" {
    const bowl = arena.brazierOf(.{ .kind = .brazier, .x = 2, .z = -3, .scale = 2 });
    const bounds = FireMote.bounds(bowl);
    for (0..100) |i| for (0..FireMote.count) |j| {
        const mote = FireMote.at(bowl, f(i) / 10, j);
        const box = cubeBounds(mote.point, mote.size);
        try std.testing.expect(rl.math.vector3Distance(bounds.center, box.center) + box.radius <= bounds.radius);
    };
}

fn cubeBounds(center: V, size: V) paper.Bounds {
    return .{ .center = center, .radius = 0.5 * rl.math.vector3Length(size) };
}

pub const Region = @import("grove.zig").View;

pub fn reachesRegion(region: ?*const Region, b: paper.Bounds) bool {
    const view = region orelse return true;
    return view.seesSphere(b.center, b.radius);
}

const Puff = struct { center: V, radii: V, turn: f32 };

pub const Layer = struct {
    shape: Shape,
    color: Color,
    depth: f32,

    const Shape = union(enum) { quad: [4]V, vapor: [4]V, puff: Puff, bubble: Puff };

    fn init(shape: Shape, color: Color, forward: V) Layer {
        const depth = switch (shape) {
            .quad, .vapor => |points| sum: {
                var depth: f32 = 0;
                for (points) |p| depth += rl.math.vector3DotProduct(p, forward);
                break :sum depth * 0.25;
            },
            .puff, .bubble => |puff| rl.math.vector3DotProduct(puff.center, forward),
        };
        return .{ .shape = shape, .color = color, .depth = depth };
    }

    pub fn vapor(center: V, right: V, up: V, color: Color, forward: V) Layer {
        return init(.{ .vapor = .{ center.add(up), center.add(right), center.subtract(up), center.subtract(right) } }, color, forward);
    }

    pub fn bounds(layer: Layer) paper.Bounds {
        return switch (layer.shape) {
            .quad, .vapor => |points| cornerBounds(&points),
            .puff, .bubble => |puff| .{ .center = puff.center, .radius = @max(puff.radii.x, puff.radii.y, puff.radii.z) },
        };
    }
};

pub fn deeperFirst(comptime T: type) fn (void, T, T) bool {
    return struct {
        fn order(_: void, a: T, b: T) bool {
            return a.depth > b.depth;
        }
    }.order;
}

pub const trail_segments = 8;
const trail_inner: f32 = 0.82;
const trail_fractions = [2]f32{ trail_inner, 1 };
const trail_narrow: f32 = 0.98;
const trail_glint = 0xf5e9ca;
const trail_alpha: f32 = 145;

// Newest first, inner then outer world point.
const TrailEdges = [trail_segments + 1][2]V;
const max_foe_trails: usize = @max(toad.head_order.len, @typeInfo(centipede.Pincers).array.len);

fn appendTrail(edges: *const TrailEdges, color: u24, opacity: f32, forward: V, layers: *std.ArrayListUnmanaged(Layer)) void {
    if (opacity <= 0) return;
    const taper = (trail_narrow - trail_inner) / (1 - trail_inner);
    for (0..trail_segments) |i| {
        const tail = f(i) / trail_segments;
        const age = f(i + 1) / trail_segments;
        var glint = rgb(color);
        glint.a = @intFromFloat(trail_alpha * (1 - tail) * opacity);
        layers.appendAssumeCapacity(Layer.init(.{ .quad = .{
            rl.math.vector3Lerp(edges[i][0], edges[i][1], taper * tail), edges[i][1],
            edges[i + 1][1],                                             rl.math.vector3Lerp(edges[i + 1][0], edges[i + 1][1], taper * age),
        } }, glint, forward));
    }
}

pub fn appendSwoosh(g: *const game.Game, forward: V, layers: *std.ArrayListUnmanaged(Layer), space: enum { world, preview }) void {
    if (g.current.action.strike() == null) return;
    const t = g.actionProgress();
    const swing = melee.swing(g.current.action == .heavy);
    const start = swing.start;
    const end = swing.end;
    if (t <= start or t >= end) return;
    const breath = g.motion.breathLift();
    var edges: TrailEdges = undefined;
    for (&edges, 0..) |*edge, i| {
        const earlier = @max(start, t - f(i) / trail_segments * game.trail_fraction);
        var stroke = figure_pose.heroStroke(g, earlier);
        stroke.reach = melee.swipeReach(g.current.weapon, stroke.reach);
        var body = figure_pose.heroBody(g, earlier, stroke);
        if (space == .world and i > 0) body.pos = g.attackRootAt(earlier);
        const blade = stroke.fittedBlade(g.current.left, breath);
        for (edge, trail_fractions) |*out, fraction| {
            out.* = body.pt(blade.point(fraction));
        }
        if (earlier == start) {
            @memset(edges[i + 1 ..], edge.*);
            break;
        }
    }
    appendTrail(&edges, trail_glint, calc.window(t, start, start + 0.025, end - 0.038, end), forward, layers);
}

// Seconds into the fast swing and since impact.
const FoeSwing = struct { family: game.SwipeFamily, into: f32, after: f32, trail: f32 };

fn foeSwing(foe: *const game.Foe) ?FoeSwing {
    const swipe = foe.swipe() orelse return null;
    const family = swipe.family;
    const blow = foe.attack();
    const trail = game.trail_fraction * blow.tell;
    if (foe.long_lash) {
        if (swipe.phase == .recover) return null;
        const elapsed = foe.attackProgress() * blow.tell;
        const into = elapsed - toad.snap * toad.lash_time;
        const after = @max(0, elapsed - toad.lash_time);
        const snap_trail = game.trail_fraction * toad.lash_time;
        if (into <= 0 or after >= snap_trail) return null;
        return .{ .family = family, .into = into, .after = after, .trail = snap_trail };
    }
    if (family == .great_twinned_toad and foe.toadMove() == .slaps) {
        const t = foe.attackProgress();
        const beat = toad.Slap.at(t);
        const elapsed = blow.tell * (t - beat.end) + if (swipe.phase == .recover) blow.recover * foe.recoverProgress() else 0;
        const into = elapsed + blow.tell * toad.Slap.duration;
        if (into <= 0 or elapsed >= trail) return null;
        return .{ .family = family, .into = into, .after = @max(0, elapsed), .trail = trail };
    }
    if (family == .fire_imp) {
        const elapsed = foe.attackElapsed();
        for (imp.cuts) |cut| {
            const into = elapsed - cut.open;
            const after = @max(0, elapsed - cut.close);
            if (into > 0 and after < imp.slash_half) return .{ .family = family, .into = into, .after = after, .trail = imp.slash_half };
        }
        return null;
    }
    const fast_from: f32 = switch (family) {
        .fire_imp => unreachable,
        .pib => figure_pose.pib_slam_start,
        .mimic => mimic.commit,
        .skeleton_warrior => warrior.Move.of(foe).commit(),
        .golem => game.golemCommit(foe.golemBlow().?),
        .twinned_centipede => centipede.snapStart(blow.lunge > 0),
        .larva => larva.snap_start,
        .great_twinned_toad => toad.snap,
        .mother_lantern => mother_lantern.fastFrom(foe.lanternMove()),
    };
    const swing = blow.tell * (1 - fast_from);
    return switch (swipe.phase) {
        .windup => if (foe.attackProgress() <= fast_from) null else .{ .family = family, .into = blow.tell * (foe.attackProgress() - fast_from), .after = 0, .trail = trail },
        .recover => recovering: {
            const after = blow.recover * foe.recoverProgress();
            break :recovering if (after >= trail) null else .{ .family = family, .into = swing + after, .after = after, .trail = trail };
        },
    };
}

fn rewind(past: *game.Foe, foe: *const game.Foe, seconds: f32, anchor: ?centipede.Head) void {
    past.state = foe.state;
    past.timer = foe.timer;
    past.pos = if (anchor) |at| at.pos else foe.pos;
    past.face = if (anchor) |at| at.face else foe.face;
    if (foe.state == .recover) {
        const blow = foe.attack();
        const after = blow.recover * foe.recoverProgress();
        if (seconds > after) {
            past.state = .windup;
            past.setWindupProgress(1 - (seconds - after) / blow.tell);
            return;
        }
    }
    past.timer += seconds;
}

pub fn foeEdges(family: game.SwipeFamily, past: *const game.Foe, anchor: ?centipede.Head, time: f32, area: *arena.Arena) std.BoundedArray([2]V, max_foe_trails) {
    var edges = std.BoundedArray([2]V, max_foe_trails){};
    switch (family) {
        .fire_imp => edges.appendAssumeCapacity(imp.Pose.of(past, time, area).edge()),
        .mimic => {
            const pose = mimic.Pose.of(past, time);
            switch (past.currentMove(mimic.Move)) {
                .reveal, .grab => {},
                .bite => edges.appendAssumeCapacity(pose.jaw()),
                .lash, .backhand => edges.appendAssumeCapacity(pose.edge(pose.side)),
            }
        },
        .pib => edges.appendAssumeCapacity(figure_pose.pibPose(past.*, time, area).bladePoints(trail_fractions)),
        .skeleton_warrior => edges.appendAssumeCapacity(warrior.Pose.of(past, time, area).blade()),
        .golem => edges.appendAssumeCapacity(golem.swingPoints(golem.of(past.*, time), past.golemBlow().?, trail_fractions)),
        .great_twinned_toad => {
            const pose = past.toadPose(false).onGround(area.groundMap());
            if (past.toadMove() == .slaps) {
                const edge = pose.slapEdge(toad.Slap.at(past.attackProgress()).side);
                edges.appendAssumeCapacity(.{ pose.fitPoint(edge[0], 0), pose.fitPoint(edge[1], 0) });
                return edges;
            }
            for (toad.head_order) |paired| {
                const tongue = pose.tongue(paired);
                const offset = v(0, tongue.tip_radius * 0.83, 0);
                edges.appendAssumeCapacity(.{ pose.fitPoint(tongue.tip().subtract(offset), 0), pose.fitPoint(tongue.tip().add(offset), 0) });
            }
        },
        .larva => edges.appendAssumeCapacity(past.larvaPose(time).jaws()),
        .mother_lantern => {
            const pose = past.lanternPose();
            const stabbing = past.lanternMove() == .stab;
            edges.appendAssumeCapacity(if (stabbing) pose.spike() else pose.clawEdge(if (past.lantern_motion) |m| m.claw else 1, trail_fractions));
        },
        .twinned_centipede => {
            const pose = past.centipedePose();
            for (pose.pincers(anchor orelse past.centipedeHead(), pose.lead)) |jaw| {
                edges.appendAssumeCapacity(.{ rl.math.vector3Lerp(jaw[1], jaw[2], 0.52), jaw[2] });
            }
        },
    }
    return edges;
}

pub fn appendFoeSwooshes(g: *const game.Game, visibility: *const [game.foe_slots]f32, forward: V, layers: *std.ArrayListUnmanaged(Layer), area: *arena.Arena) void {
    for (&g.foes, visibility, &g.foe_trails) |*foe, shown, *motion| {
        if (shown == 0) continue;
        const swing = foeSwing(foe) orelse continue;
        var edges: [max_foe_trails]TrailEdges = undefined;
        var count: usize = max_foe_trails;
        var past = foe.*;
        for (0..trail_segments + 1) |i| {
            const back = @min(swing.into, f(i) / trail_segments * swing.trail);
            const anchor = motion.previous(foe, back);
            rewind(&past, foe, back, anchor);
            const at = foeEdges(swing.family, &past, anchor, g.time - back, area);
            count = @min(count, at.len);
            for (at.constSlice(), 0..) |edge, j| edges[j][i] = edge;
            if (back == swing.into) {
                for (edges[0..count]) |*trail| @memset(trail[i + 1 ..], trail[i]);
                break;
            }
        }
        const opacity = calc.ramp(swing.into, 0, swing.trail) * (1 - calc.ramp(swing.after, 0, swing.trail));
        const color: u24 = switch (swing.family) {
            .mother_lantern => mother_lantern.flash_tint,
            .great_twinned_toad => toad.swipe_tint,
            .fire_imp => imp.swipe_tint,
            .mimic => mimic.swipe_tint,
            .skeleton_warrior, .pib, .golem, .twinned_centipede, .larva => trail_glint,
        };
        for (edges[0..count]) |*edge| appendTrail(edge, color, shown * opacity, forward, layers);
    }
}

pub fn previewSwoosh(g: *const game.Game, camera: rl.Camera3D) void {
    var buffer: [trail_segments]Layer = undefined;
    var layers = std.ArrayListUnmanaged(Layer).initBuffer(&buffer);
    const forward = render_target.cameraForward(camera);
    appendSwoosh(g, forward, &layers, .preview);
    std.sort.block(Layer, layers.items, {}, deeperFirst(Layer));
    paintLayers(layers.items, forward, null);
}

pub fn facing(forward: V) paper.Basis {
    return paper.basis(forward, v(0, 1, 0), 0.95);
}

pub fn paintHalo(center: V, right: V, up: V, color: rl.Color, forward: V, region: ?*const Region) void {
    paintLayers(&.{Layer.vapor(center, right, up, color, forward)}, forward, region);
}

pub fn paintLayers(layers: []const Layer, forward: V, region: ?*const Region) void {
    const vapor_rim = comptime rim: {
        var directions: [9]rl.Vector2 = undefined;
        for (&directions, 0..) |*d, k| {
            const a = tau * f(k) / (directions.len - 1);
            d.* = .{ .x = @cos(a), .y = @sin(a) };
        }
        break :rim directions;
    };
    for (layers) |layer| if (region == null or reachesRegion(region, layer.bounds())) switch (layer.shape) {
        .quad => |p| quad(p[0], p[1], p[2], p[3], layer.color),
        .puff => |puff| {
            const points = blob(2, 5, puff.center, puff.radii, puff.turn);
            rl.gl.rlBegin(rl.gl.rl_triangles);
            solid(points.len, points[0].len, &points, @splat(layer.color), forward);
            rl.gl.rlEnd();
        },
        .bubble => |bubble| @call(.never_inline, paintWaterBubble, .{ bubble, calc.fromByte(layer.color.a), forward }),
        .vapor => |p| {
            const gl = rl.gl;
            const center = rl.math.vector3Scale(rl.math.vector3Add(p[0], p[2]), 0.5);
            const up = rl.math.vector3Subtract(p[0], center);
            const right = rl.math.vector3Subtract(p[1], center);
            const c = layer.color;
            const center_color = tint(c, 0.82);
            var rim: [vapor_rim.len]paper.FeatherEdge = undefined;
            for (&rim, vapor_rim) |*vertex, d| {
                const edge = rl.math.vector3Add(rl.math.vector3Scale(right, d.x), rl.math.vector3Scale(up, d.y));
                const sun = 0.55 * d.y - 0.35 * d.x;
                vertex.* = .{
                    .inner = paper.along(center, edge, 0.57 + 0.11 * d.x * d.y),
                    .outer = rl.math.vector3Add(center, edge),
                    .color = tint(c, 1.0 + 0.38 * sun),
                };
                vertex.color.a = @intFromFloat(f(c.a) * (0.76 + 0.21 * sun));
            }
            gl.rlBegin(gl.rl_triangles);
            for (rim[0 .. rim.len - 1], rim[1..]) |a, b| {
                paper.featheredSector(center, center_color, c, a, b);
            }
            gl.rlEnd();
        },
    };
}

fn paintWaterBubble(bubble: Puff, opacity: f32, forward: V) void {
    const sides = 12;
    const rows = 4;
    const points = blob(2 * (rows - 1), sides, bubble.center, bubble.radii, bubble.turn);
    const toward_eye = forward.scale(-1);
    const shine = rl.math.vector3Normalize(toward_eye.add(v(-0.56, 0.92, 0.25)));
    var shades: [rows][sides]Color = undefined;
    for (&shades, points[0..rows]) |*strip, positions| for (strip, positions) |*color, point| {
        const d = point.subtract(bubble.center);
        const r = bubble.radii;
        const normal = rl.math.vector3Normalize(v(d.x / (r.x * r.x), d.y / (r.y * r.y), d.z / (r.z * r.z)));
        const rim = calc.ease(1 - rl.math.vector3DotProduct(normal, toward_eye), 0.30, 1);
        const highlight = calc.ease(rl.math.vector3DotProduct(normal, shine), 0.80, 1);
        const light = @max(0.55 * rim, highlight);
        color.* = Color.init(
            calc.toByte(std.math.lerp(0.30, 0.92, light)),
            calc.toByte(std.math.lerp(0.44, 0.94, light)),
            calc.toByte(std.math.lerp(0.27, 0.74, light)),
            calc.toByte(opacity * (0.16 + 0.33 * rim + 0.52 * highlight)),
        );
    };
    rl.gl.rlBegin(rl.gl.rl_triangles);
    defer rl.gl.rlEnd();
    for (0..rows - 1) |i| {
        const top = &points[i];
        const bottom = &points[i + 1];
        const upper = &shades[i];
        const lower = &shades[i + 1];
        for (0..sides) |j| {
            const k = (j + 1) % sides;
            facet(.{ top[j], top[k], bottom[k] }, .{ upper[j], upper[k], lower[k] }, bubble.center, forward);
            facet(.{ top[j], bottom[k], bottom[j] }, .{ upper[j], lower[k], lower[j] }, bubble.center, forward);
        }
    }
}

const VisibleProjectile = struct {
    index: usize,
    bounds: paper.Bounds,
    opacity: f32,

    fn List(comptime field: []const u8) type {
        const empty: @FieldType(game.Game, field) = .{};
        return std.BoundedArray(VisibleProjectile, empty.capacity());
    }

    fn prepare(out: anytype, shots: anytype, comptime shape: enum { spine, arrow, firebolt }, g: *const game.Game, area: *arena.Arena, region: ?*const Region, fade: ?*const TerrainFade) void {
        out.len = 0;
        for (shots, 0..) |*shot, i| {
            const tip = shot.flight.tip;
            const bounds = switch (shape) {
                .spine => paper.Bounds{ .center = tip, .radius = spine_streak_length },
                .arrow => paper.Bounds{ .center = tip, .radius = bow.arrow_length },
                .firebolt => cylinderBounds(tip, fireboltTail(shot), 0.105),
            };
            if (!reachesRegion(region, bounds)) continue;
            const opacity = visibleOpacity(g, tip, shot.opacity(), fade, area);
            if (opacity > 0) out.appendAssumeCapacity(.{ .index = i, .bounds = bounds, .opacity = opacity });
        }
    }
};

const Vapor = struct {
    peak: f32,
    rise: f32,
    fade_fraction: f32 = 0.78,
    shades: [3]u24,
};

const DropStyle = struct {
    pigment: u24,
    radius: f32 = 0.55,
    streak: f32 = 0,
    fade: enum { immediate, splash, brief } = .immediate,

    fn color(style: DropStyle, p: *const fx.Particle) Color {
        return rgb(switch (p.kind) {
            .spore => if (@mod(p.life * 9 + p.pos.x * 3, 2) < 1) style.pigment else wardrobe.Part.veins.pigment(),
            .violet_spore => if (p.seed < 3) style.pigment else 0xdec1ff,
            else => style.pigment,
        });
    }
};

const ParticleArt = union(enum) { vapor: Vapor, drop: DropStyle, cinder };
const particle_art = std.EnumArray(fx.Kind, ParticleArt).init(.{
    .cave_smoke = .{ .vapor = .{ .peak = 0.42, .rise = 0.14, .shades = .{ 0xa89a89, 0x786f65, 0x978271 } } },
    .murk_gas = .{ .vapor = .{ .peak = 0.34, .rise = 0.09, .fade_fraction = 0.37, .shades = .{ 0xc6cc87, 0x9da765, 0xb1bd73 } } },
    .blood = .{ .drop = .{ .pigment = blood_color, .radius = 0.42 } },
    .bleed = .{ .drop = .{ .pigment = 0xc41e2c, .radius = 0.6, .streak = 0.03 } },
    .toad_blood = .{ .drop = .{ .pigment = 0x11564c, .radius = 0.42 } },
    .toad_bleed = .{ .drop = .{ .pigment = 0x146255, .radius = 0.6, .streak = 0.03 } },
    .spark = .{ .drop = .{ .pigment = 0xffc563, .streak = 0.025 } },
    .shock = .{ .drop = .{ .pigment = 0xa9d4ff, .streak = 0.025 } },
    .dust = .{ .drop = .{ .pigment = dust_pigment } },
    .landing_dust = .{ .drop = .{ .pigment = dust_pigment, .fade = .brief } },
    .ember = .{ .drop = .{ .pigment = 0xff8f3b } },
    .cinder = .cinder,
    .heal = .{ .drop = .{ .pigment = 0xb7e2a8 } },
    .goo = .{ .drop = .{ .pigment = 0x7fcdb1, .radius = 0.6 } },
    .ichor = .{ .drop = .{ .pigment = 0xd397c4, .radius = 1, .streak = 0.035 } },
    .hemolymph = .{ .drop = .{ .pigment = 0xc4e6a6, .radius = 0.6 } },
    .luminous = .{ .drop = .{ .pigment = 0xe4f58c, .radius = 0.6, .streak = 0.03 } },
    .membrane = .{ .drop = .{ .pigment = 0xb87da2, .radius = 1 } },
    .mud = .{ .drop = .{ .pigment = 0x6b5641, .radius = 0.6 } },
    .spore = .{ .drop = .{ .pigment = 0xd6a4c6 } },
    .violet_spore = .{ .drop = .{ .pigment = 0x968cff, .fade = .brief } },
    .splash = .{ .drop = .{ .pigment = 0xc8e8eb, .radius = 0.6, .fade = .splash } },
    .lava_splash = .{ .drop = .{ .pigment = 0xd8733f, .radius = 0.51, .fade = .splash } },
    .murk_splash = .{ .drop = .{ .pigment = 0xa3b972, .radius = 0.6, .fade = .splash } },
    .stone_chip = .{ .drop = .{ .pigment = 0x776958, .radius = 1, .fade = .brief } },
    .splinter = .{ .drop = .{ .pigment = 0xbc7f49, .radius = 0.67, .streak = 0.041, .fade = .brief } },
});

pub const ShownFire = struct { index: usize, shown: f32 };

pub const EffectLayers = struct {
    const Effects = fx.Effects;
    const puffs_per_fire = 6;
    const wisps = 45;
    const wisp_inner: f32 = 0.10;
    const wisp_outer: f32 = 0.74;
    const wisp_reach_pulse: f32 = 0.06;
    const wisp_size: f32 = 0.19;
    const wisp_size_range: f32 = 0.14;
    const wisp_size_pulse: f32 = 0.045;
    const wisp_height: f32 = 0.20;
    const wisp_height_range: f32 = 0.48;
    const wisp_height_pulse: f32 = 0.17;
    const wisp_width: f32 = 1.18;
    const wisp_width_pulse: f32 = 0.12;
    const trail_capacity = (1 + game.foe_slots * max_foe_trails) * trail_segments;
    buffer: [arena.max_drawn_braziers * puffs_per_fire + trail_capacity + game.gas_slots * wisps + Effects.particle_capacity + Effects.belch_capacity]Layer = undefined,
    fire_motes: std.BoundedArray(FireMotes, arena.max_drawn_braziers),
    visible_foes: std.BoundedArray(usize, game.foe_slots),
    particles: std.BoundedArray(VisibleParticle, Effects.particle_capacity),
    stains: std.BoundedArray(usize, Effects.stain_capacity),
    spines: VisibleProjectile.List("spines"),
    arrows: VisibleProjectile.List("shots"),
    firebolts: VisibleProjectile.List("firebolts"),
    hazard_visibility: hazard_art.Visibility,
    count: usize = 0,
    forward: V = v(0, 0, 1),
    camera: rl.Camera3D = undefined,
    cinders: std.BoundedArray(ShownFire, Effects.particle_capacity) = .{},
    swarms: std.BoundedArray(Swarm, cached_swarms) = .{},

    const cached_swarms = 2;

    pub fn prepareSwarms(effects: *EffectLayers, g: *const game.Game, actors: *const Actors, area: *arena.Arena, region: ?*const Region) void {
        for (effects.visible_foes.constSlice()) |slot| {
            if (effects.swarms.len == cached_swarms) return;
            if (!swarming(g, actors, slot)) continue;
            const swarm = effects.swarms.addOneAssumeCapacity();
            swarm.* = .{ .slot = slot };
            buildSwarm(g, actors, slot, area, effects.forward, region, swarm);
        }
    }

    fn swarmOf(effects: *const EffectLayers, slot: usize) ?*const Swarm {
        for (effects.swarms.constSlice()) |*swarm| if (swarm.slot == slot) return swarm;
        return null;
    }

    fn gasHeight(kind: ailment_model.GasCloud.Kind) f32 {
        return switch (kind) {
            .poison => bloat_model.burst_height,
            .spores => 0.34,
        };
    }

    fn gasBounds(pos: V, spread: f32, release: f32) paper.Bounds {
        const low = @min(wisp_height, release);
        const high = @max(wisp_height + wisp_height_range + 2 * wisp_height_pulse, release);
        const half = (high - low) * 0.5;
        const reach = (wisp_inner + wisp_outer + wisp_reach_pulse) * spread;
        const width = (wisp_size + wisp_size_range + wisp_size_pulse) * (wisp_width + wisp_width_pulse) * spread;
        return .{ .center = pos.add(v(0, low + half, 0)), .radius = @sqrt(reach * reach + half * half) + width };
    }

    pub fn prepare(effects: *EffectLayers, g: *const game.Game, camera: rl.Camera3D, braziers: []const arena.Brazier, foe_visibility: *const [game.foe_slots]f32, area: *arena.Arena, region: ?*const Region, fade: ?*const TerrainFade, hazard_visibility: hazard_art.Visibility) void {
        effects.hazard_visibility = hazard_visibility;
        effects.camera = camera;
        effects.cinders.len = 0;
        effects.swarms.len = 0;
        var layers = std.ArrayListUnmanaged(Layer).initBuffer(&effects.buffer);
        effects.fire_motes.len = 0;
        effects.visible_foes.len = 0;
        for (foe_visibility, 0..) |opacity, i| {
            if (opacity > 0) effects.visible_foes.appendAssumeCapacity(i);
        }
        effects.particles.len = 0;
        effects.stains.len = 0;
        VisibleProjectile.prepare(&effects.spines, g.spines.constSlice(), .spine, g, area, region, fade);
        VisibleProjectile.prepare(&effects.arrows, g.shots.constSlice(), .arrow, g, area, region, fade);
        VisibleProjectile.prepare(&effects.firebolts, g.firebolts.constSlice(), .firebolt, g, area, region, fade);
        for (&g.fx.stains, 0..) |*stain, i| {
            if (stain.life <= 0) continue;
            effects.stains.appendAssumeCapacity(i);
        }
        const view = render_target.cameraBasis(camera);
        const forward = view.forward;
        const right = view.right;
        const up = view.up;
        for (&g.fx.belches) |*b| {
            if (b.life <= 0) continue;
            const progress = b.progress();
            const size = b.size * std.math.lerp(0.18, 1, calc.ease(progress, 0, 1));
            if (!reachesRegion(region, .{ .center = b.pos, .radius = size })) continue;
            const visible = visibleOpacity(g, b.pos, calc.ease(progress, 0, 0.22), fade, area);
            const color = Color.init(255, 255, 255, calc.toByte(visible));
            if (color.a != 0) layers.appendAssumeCapacity(Layer.init(.{ .bubble = .{ .center = b.pos, .radii = v(size, size * 0.73, size * 0.92), .turn = b.pos.x + b.pos.z } }, color, forward));
        }
        for (&g.gas) |*cloud| {
            if (cloud.remaining == 0) continue;
            const age = cloud.age();
            const spread = cloud.radius();
            const release = gasHeight(cloud.kind);
            if (region != null and !reachesRegion(region, gasBounds(cloud.pos, spread, release))) continue;
            const settle = 1 / (1 + age * age * 3);
            const remaining = cloud.timeLeft();
            const spores = cloud.kind == .spores;
            const shades = if (spores) [3]u24{ 0x4556ad, 0x758be9, 0xbfd4f8 } else [3]u24{ 0x75465f, 0xb77caa, 0xcfa7ba };
            const bloom = if (spores) calc.ease(age, 0, 0.16) else 1;
            var prng = std.Random.DefaultPrng.init(cloud.seed);
            const rng = prng.random();
            var density_prng = std.Random.DefaultPrng.init(~cloud.seed);
            const densities = density_prng.random();
            for (0..wisps) |i| {
                const axis = tau * rng.float(f32);
                const roll = tau * rng.float(f32) + age * (0.35 + 0.65 * rng.float(f32));
                const bearing = axis + 0.35 * @sin(roll);
                const reach = wisp_inner + wisp_outer * @sqrt((f(i) + rng.float(f32)) / wisps) + wisp_reach_pulse * @sin(roll);
                const r = spread * reach;
                const size = spread * (wisp_size + wisp_size_range * rng.float(f32) + wisp_size_pulse * @cos(roll));
                const base = wisp_height + wisp_height_range * rng.float(f32) + wisp_height_pulse * (1 + @sin(roll));
                const fade_time = if (spores) remaining * 5 else remaining;
                const dissipate = bloom * std.math.clamp((fade_time - 1.2 * rng.float(f32)) / (1.6 + 2.4 * rng.float(f32)), 0, 1);
                const density = calc.between(densities, 0.16, 0.90);
                if (dissipate == 0) continue;
                const p = v(cloud.pos.x + r * @cos(bearing), cloud.pos.y + std.math.lerp(base, release, settle), cloud.pos.z + r * @sin(bearing));
                const shade = i % 5;
                var color = rgb(shades[if (shade == 4) 2 else shade % 2]);
                const opacity = density * (0.84 + 0.16 * @cos(roll)) * (1 - 0.23 * reach);
                const sight = g.vision.renderOpacity(g.pos, p, fade, area);
                color.a = calc.toByte(opacity * dissipate * sight);
                if (color.a == 0) continue;
                const dx = rl.math.vector3Scale(right, size * (wisp_width + wisp_width_pulse * @sin(roll)));
                const dy = rl.math.vector3Scale(up, size * (0.62 + 0.27 * settle + 0.10 * @cos(roll)));
                layers.appendAssumeCapacity(Layer.vapor(p, dx, dy, color, forward));
            }
        }
        for (&g.fx.particles, 0..) |*p, i| {
            if (p.life <= 0) continue;
            const vapor = switch (particle_art.getPtrConst(p.kind).*) {
                .cinder => {
                    const shown = visibleOpacity(g, p.pos, cinderOpacity(p), fade, area);
                    if (shown > 0) effects.cinders.appendAssumeCapacity(.{ .index = i, .shown = shown });
                    continue;
                },
                .vapor => |vapor| vapor,
                .drop => |style| {
                    const opacity = g.vision.renderOpacity(g.pos, p.pos, fade, area);
                    if (opacity > 0) {
                        if (VisibleParticle.prepare(i, p, style, opacity, area, region)) |visible| effects.particles.appendAssumeCapacity(visible);
                    }
                    continue;
                },
            };
            const age = p.max_life - p.life;
            const progress = age / p.max_life;
            const size = p.size * (0.52 + 1.26 * progress);
            const bounds = paper.Bounds{ .center = p.pos, .radius = size };
            if (!reachesRegion(region, bounds)) continue;
            const sight = g.vision.renderOpacity(g.pos, p.pos, fade, area);
            const opacity = vapor.peak * calc.ease(age, 0, vapor.rise) * calc.ease(1 - progress, 0, vapor.fade_fraction) * sight;
            var color = rgb(vapor.shades[if (p.seed < 2.2) 0 else if (p.seed < 4.4) 1 else 2]);
            color.a = calc.toByte(opacity);
            if (color.a == 0) continue;
            const dx = right.scale(size);
            const dy = up.scale(size * (0.66 + 0.12 * @sin(p.seed)));
            layers.appendAssumeCapacity(Layer.vapor(p.pos, dx, dy, color, forward));
        }
        for (braziers) |bowl| {
            const sight = g.vision.renderOpacity(g.pos, bowl.pos, fade, area);
            if (sight == 0) continue;
            if (region == null or reachesRegion(region, smokeBounds(bowl))) appendSmoke(bowl, g.time, sight, forward, &layers);
            if (FireMotes.prepare(bowl, g.time, sight, region)) |motes| effects.fire_motes.appendAssumeCapacity(motes);
        }
        appendSwoosh(g, forward, &layers, .world);
        appendFoeSwooshes(g, foe_visibility, forward, &layers, area);
        std.sort.block(Layer, layers.items, {}, deeperFirst(Layer));
        effects.count = layers.items.len;
        effects.forward = forward;
    }

    pub fn draw(effects: *const EffectLayers, g: *const game.Game, area: *arena.Arena, region: ?*const Region, actors: *const Actors) void {
        const fade = actors.fade;
        drawStains(g, effects.stains.constSlice(), region, fade);
        hazard_art.draw(g, actors, &effects.hazard_visibility, area, effects.forward, region);
        drawSpines(g, effects.spines.constSlice(), region, effects.forward);
        drawArrows(g, effects.arrows.constSlice(), region);
        drawFirebolts(g, effects.firebolts.constSlice(), region);
        drawArcs(g, area, effects.forward, region, fade);
        const glint = g.bowGlint();
        if (glint > 0) drawBowGlint(glint, actors.rig.bowGlintPoint(), effects.forward, region);
        drawParticles(g, effects.particles.constSlice(), effects.forward, region);
        const visible = effects.visible_foes.constSlice();
        drawCorruptors(g, actors, visible, area, effects.forward, region);
        drawRegalHealing(g, actors, visible, area, effects.forward, region);
        drawFlies(effects, g, actors, visible, area, effects.forward, region);
        drawCentipedeEyes(actors, visible, effects.forward, region);
        drawLanternGlows(g, actors, visible, area, effects.forward, region);
        for (effects.fire_motes.constSlice()) |*motes| motes.draw(region);
        paintLayers(effects.buffer[0..effects.count], effects.forward, region);
    }

    const smoke_source: f32 = 0.24;
    const smoke_scale: f32 = 1.5;
    const smoke_rate: f32 = 0.2;
    const smoke_source_extent = v(0.1, 0.06, 0.1);
    const smoke_drift = v(1.45, 2.4, 0.55);
    const smoke_sway: f32 = 0.34;
    const smoke_sway_depth: f32 = 0.4;
    const smoke_billow: f32 = 0.4;
    const smoke_expansion: f32 = 1.4;
    const max_puff_radius: f32 = 0.235;
    const puff_stretch: f32 = 1.2;
    const smoke_opacity: f32 = 0.095;
    const smoke_hot = rgb(0x6b5d50);
    const smoke_warm = rgb(0x625f5c);
    const smoke_cold = rgb(0x5a5b61);

    fn smokePoint(bowl: arena.Brazier, local: V) V {
        return paper.along(height(bowl.pos, bowl.pos.y - 0.05 * bowl.scale), local, smoke_scale * bowl.scale);
    }

    fn smokeBounds(bowl: arena.Brazier) paper.Bounds {
        const max_billow = smoke_billow + smoke_expansion;
        const half_drift = smoke_drift.scale(0.5);
        const extent = half_drift.add(smoke_source_extent.scale(max_billow)).add(v(smoke_sway, 0, smoke_sway * smoke_sway_depth));
        const puff = max_puff_radius * puff_stretch * max_billow * bowl.fire().smoke;
        return .{
            .center = smokePoint(bowl, half_drift.add(v(0, smoke_source, 0))),
            .radius = (rl.math.vector3Length(extent) + puff) * smoke_scale * bowl.scale,
        };
    }

    fn appendSmoke(bowl: arena.Brazier, time: f32, sight: f32, forward: V, layers: *std.ArrayListUnmanaged(Layer)) void {
        var prng = std.Random.DefaultPrng.init(bowl.seed +% 1);
        const rng = prng.random();
        const clock = fireClock(time, bowl);
        for (0..puffs_per_fire) |j| {
            const seed = (f(j) + 0.55 * rng.float(f32)) / puffs_per_fire;
            const r = calc.between(rng, 0.135, max_puff_radius);
            const shape = v(r, r * calc.between(rng, 0.72, 0.98), r * calc.between(rng, 0.85, puff_stretch));
            const source = v(smoke_source_extent.x * (rng.float(f32) * 2 - 1), smoke_source_extent.y * (rng.float(f32) * 2 - 1), smoke_source_extent.z * (rng.float(f32) * 2 - 1));
            const turn = rng.float(f32) * tau;
            const life = @mod(clock * smoke_rate + seed, 1);
            const billow = smoke_billow + smoke_expansion * life;
            const sway = @sin(clock * 0.63 + seed * 23) * smoke_sway * life;
            const local = v(
                source.x * billow + life * life * smoke_drift.x + sway,
                smoke_source + source.y * billow + life * smoke_drift.y,
                source.z * billow + life * life * smoke_drift.z - sway * smoke_sway_depth,
            );
            var color = if (seed < 0.3) smoke_hot else if (seed < 0.65) smoke_warm else smoke_cold;
            color.a = calc.toByte(sight * smoke_opacity * calc.ease(life, 0, 0.1) * (1 - calc.ease(life, 0.22, 0.9)));
            if (color.a == 0) continue;
            const radii = rl.math.vector3Scale(shape, billow * smoke_scale * bowl.scale * bowl.fire().smoke);
            layers.appendAssumeCapacity(Layer.init(.{ .puff = .{ .center = smokePoint(bowl, local), .radii = radii, .turn = turn } }, color, forward));
        }
    }
};

test "a fire's smoke bounds enclose every puff throughout its cycle" {
    for ([_]@import("world.zig").Kind{ .brazier, .standing_torch, .wall_torch }) |kind| {
        var buffer: [EffectLayers.puffs_per_fire]Layer = undefined;
        var layers = std.ArrayListUnmanaged(Layer).initBuffer(&buffer);
        var puff_count: usize = 0;
        for (0..12) |seed| {
            const bowl = arena.brazierOf(.{ .kind = kind, .x = 1, .z = 2, .scale = 1.8, .lean = 15, .seed = seed });
            const bounds = EffectLayers.smokeBounds(bowl);
            for (0..60) |sample| {
                layers.clearRetainingCapacity();
                EffectLayers.appendSmoke(bowl, f(sample) / 12, 1, v(0, 0, 1), &layers);
                for (layers.items) |layer| {
                    const puff = layer.bounds();
                    try std.testing.expect(rl.math.vector3Distance(puff.center, bounds.center) + puff.radius <= bounds.radius);
                    puff_count += 1;
                }
            }
        }
        try std.testing.expect(puff_count > 0);
    }
}

test "a foe's fast blow leaves the hero's swipe trail behind its striking edge, fading in and out" {
    const area = try arena.testArena();
    defer area.destroy();
    const pos = v(2, 0, 3);
    var pib = game.Foe.spawn(.pib, pos);
    pib.windUp(0);
    try expectSwipeTrail(area, pib, figure_pose.pib_slam_start);
    var hatchling = game.Foe.spawn(.larva, pos);
    hatchling.windUp(0);
    try expectSwipeTrail(area, hatchling, larva.snap_start);
    var frog = game.Foe.spawn(.great_twinned_toad, pos);
    frog.windUp(@import("foe.zig").toadIndex(.slaps));
    try expectSwipeTrail(area, frog, toad.Slap.beats[2].start());
    for (std.enums.values(game.GolemBlow)) |blow| {
        var foe = game.Foe.spawn(.golem, pos);
        foe.windUp(blow.index());
        try expectSwipeTrail(area, foe, game.golemCommit(blow));
    }
    for (std.enums.values(mother_lantern.Move)) |move| {
        if (!move.armed()) continue;
        var foe = game.Foe.spawn(.mother_lantern, pos);
        foe.initMotion(area);
        foe.windUpMove(mother_lantern.Move, move);
        try expectSwipeTrail(area, foe, mother_lantern.fastFrom(move));
    }
}

fn expectSwipeTrail(area: *arena.Arena, attacker: game.Foe, fast_from: f32) !void {
    var foe = attacker;
    var g = game.Game{};
    const camera = play_camera.at(g.pos, 10);
    var effects: EffectLayers = undefined;
    const trail = game.trail_fraction * foe.attack().tell;
    var alphas: [5]u8 = undefined;
    for ([_]f32{ fast_from - 0.01, fast_from + 0.25 * trail / foe.attack().tell, 1, 0.5 * trail, 1.01 * trail }, &alphas, 0..) |at, *alpha, i| {
        if (i < 3) foe.setWindupProgress(at) else {
            foe.state = .recover;
            foe.setRecoverProgress(at / foe.attack().recover);
        }
        g.foes[0] = foe;
        effects.prepare(&g, camera, &.{}, &@splat(1), area, null, null, .{});
        alpha.* = 0;
        for (effects.buffer[0..effects.count]) |layer| alpha.* = @max(alpha.*, layer.color.a);
        if (i == 2) {
            const edges = foeEdges(foe.swipe().?.family, &foe, null, g.time, area);
            const outer = edges.constSlice()[0][1];
            var touches = false;
            for (effects.buffer[0..effects.count]) |layer| touches = touches or rl.math.vector3Distance(layer.shape.quad[1], outer) < 1e-4;
            try std.testing.expect(touches);
        }
        effects.prepare(&g, camera, &.{}, &@splat(0), area, null, null, .{});
        try std.testing.expectEqual(@as(usize, 0), effects.count);
    }
    try std.testing.expect(alphas[0] == 0 and alphas[4] == 0);
    try std.testing.expect(alphas[1] > 0 and alphas[1] < alphas[2] and alphas[3] > 0 and alphas[3] < alphas[2]);
}

test "mimic trails its bite and both lashing arms but leaves the reveal clear" {
    const area = try arena.testArena();
    defer area.destroy();
    var foe = game.Foe.spawn(.mimic, v(2, 0, 3));
    foe.windUpMove(mimic.Move, .reveal);
    try std.testing.expect(foe.swipe() == null);
    foe.windUpMove(mimic.Move, .grab);
    try std.testing.expect(foe.swipe() == null);
    for ([_]mimic.Move{ .bite, .lash, .backhand }) |move| {
        foe.windUpMove(mimic.Move, move);
        try expectSwipeTrail(area, foe, mimic.commit);
        const edges = foeEdges(.mimic, &foe, null, 0, area);
        try std.testing.expectEqual(1, edges.len);
    }
}

test "skeleton warrior trails the blade on all three axe swings and keeps the shield push clear" {
    const area = try arena.testArena();
    defer area.destroy();
    for (std.enums.values(warrior.Move)) |move| {
        var foe = game.Foe.spawn(.skeleton_warrior, v(2, 0, 3));
        if (move == .smash) foe.shield_hp = 0;
        foe.windUpMove(warrior.Move, move);
        if (move == .push) {
            try std.testing.expect(foe.swipe() == null);
        } else try expectSwipeTrail(area, foe, move.commit());
    }
}

test "fire imp has a separate trail along the free claw for each cut" {
    const area = try arena.testArena();
    defer area.destroy();
    var foe = game.Foe.spawn(.fire_imp, v(2, 0, 3));
    foe.windUpMove(imp.Move, .claw);
    for (imp.strikes) |beat| {
        foe.timer = imp.combo - beat + 0.09;
        try std.testing.expect(foeSwing(&foe) == null);
        foe.timer = imp.combo - beat;
        const swing = foeSwing(&foe).?;
        try std.testing.expectApproxEqAbs(imp.slash_half, swing.into, 0.0001);
        const edges = foeEdges(swing.family, &foe, null, 0, area);
        try std.testing.expectEqual(1, edges.len);
        for (edges.constSlice()[0]) |at| try std.testing.expect(at.z > foe.pos.z + 1.3);
        foe.timer -= 0.115;
        const fading = foeSwing(&foe).?;
        try std.testing.expect(fading.after > 0 and fading.after < fading.trail);
    }
    foe.windUpMove(imp.Move, .breath);
    try std.testing.expect(foeSwing(&foe) == null);
}

test "a recovering pib charge does not leave a chop trail" {
    var foe = game.Foe.spawn(.pib, v(2, 0, 3));
    foe.state = .recover;
    foe.timer = foe.attack().recover;
    try std.testing.expect(foeSwing(&foe) != null);
    foe.dash_recovery = true;
    try std.testing.expect(foeSwing(&foe) == null);
}

test "foe effects retain partially visible slots in draw order and clear them next frame" {
    var g = game.Game{};
    defer g.deinit();
    const area = try arena.testArena();
    defer area.destroy();
    const camera = play_camera.at(g.pos, 10);
    var effects: EffectLayers = undefined;
    var visibility: [game.foe_slots]f32 = @splat(0);
    visibility[game.foe_slots - 1] = 0.3;
    visibility[2] = 1;
    effects.prepare(&g, camera, &.{}, &visibility, area, null, null, .{});
    try std.testing.expectEqualSlices(usize, &.{ 2, game.foe_slots - 1 }, effects.visible_foes.constSlice());
    effects.prepare(&g, camera, &.{}, &@splat(0), area, null, null, .{});
    try std.testing.expectEqual(0, effects.visible_foes.len);
}

test "fading gas submits only wisps with visible opacity" {
    var g = game.Game{};
    defer g.deinit();
    g.vision.revealAll();
    g.gas[0] = .{ .remaining = ailment_model.GasCloud.lifetime };
    const camera = play_camera.at(g.pos, 10);
    const area = try arena.testArena();
    defer area.destroy();
    var effects: EffectLayers = undefined;
    effects.prepare(&g, camera, &.{}, &@splat(1), area, null, null, .{});
    try std.testing.expectEqual(EffectLayers.wisps, effects.count);
    g.gas[0].remaining = 1;
    effects.prepare(&g, camera, &.{}, &@splat(1), area, null, null, .{});
    try std.testing.expect(effects.count < EffectLayers.wisps);
    for (effects.buffer[0..effects.count]) |layer| try std.testing.expect(layer.color.a > 0);
}

test "offscreen gas skips preparation and the cull bounds contain every wisp" {
    const area = try arena.testArena();
    defer area.destroy();
    const camera = play_camera.at(v(0, 0, 0), 10);
    const region = Region{ .ortho = .init(rl.math.matrixIdentity()) };
    var g = game.Game{};
    defer g.deinit();
    g.vision.revealAll();
    var effects: EffectLayers = undefined;
    for (std.enums.values(ailment_model.GasCloud.Kind)) |kind| {
        const ticks = kind.duration();
        for ([_]u16{ ticks, ticks * 7 / 8, ticks / 2, ticks / 4 }, 0..) |remaining, seed| {
            g.gas[0] = .{ .kind = kind, .remaining = remaining, .seed = @intCast(seed), .pos = v(20, 0, 0) };
            const bounds = EffectLayers.gasBounds(g.gas[0].pos, g.gas[0].radius(), EffectLayers.gasHeight(kind));
            if (kind == .spores and remaining == ticks) {
                effects.prepare(&g, camera, &.{}, &@splat(1), area, null, null, .{});
                try std.testing.expectEqual(@as(usize, 0), effects.count);
                continue;
            }
            effects.prepare(&g, camera, &.{}, &@splat(1), area, null, null, .{});
            try std.testing.expect(effects.count > 0);
            for (effects.buffer[0..effects.count]) |layer| {
                const wisp = layer.bounds();
                try std.testing.expect(rl.math.vector3Distance(wisp.center, bounds.center) + wisp.radius <= bounds.radius);
            }
            effects.prepare(&g, camera, &.{}, &@splat(1), area, &region, null, .{});
            try std.testing.expectEqual(@as(usize, 0), effects.count);
        }
    }
}

test "gas wisps track intermediate sight opacity in both directions" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game{};
    g.gas[0] = .{ .remaining = ailment_model.GasCloud.lifetime };
    const camera = play_camera.at(g.pos, 10);
    var effects: EffectLayers = undefined;
    var mask: TerrainFade = .{};
    defer mask.deinit();
    _ = mask.update(&g.vision, 0, 0);
    var full: [EffectLayers.wisps]u8 = undefined;
    for ([_]u8{ 255, 128, 0, 128, 255 }) |sight| {
        @memset(mask.pixels, .{ .r = 0, .g = 0, .b = 0, .a = sight });
        effects.prepare(&g, camera, &.{}, &@splat(1), area, null, &mask, .{});
        if (sight == 0) {
            try std.testing.expectEqual(@as(usize, 0), effects.count);
            continue;
        }
        try std.testing.expectEqual(full.len, effects.count);
        for (effects.buffer[0..effects.count], &full) |layer, *a| {
            if (sight == 255) a.* = layer.color.a else {
                try std.testing.expect(layer.color.a > 0 and layer.color.a < a.*);
            }
        }
    }
}

const stain_rim = rim: {
    var points: [6]V = undefined;
    for (&points, 0..) |*point, i| {
        const angle = tau * f(i) / points.len;
        point.* = v(@cos(angle), 0, @sin(angle));
    }
    break :rim points;
};

const slam_rim = rim: {
    const along_edge = [_]f32{ 0.28, 0.69, 0.42, 0.73, 0.35, 0.55 };
    const radial = [_]f32{ 1.10, 0.88, 1.04, 0.87, 1.13, 0.98 };
    var points: [2 * stain_rim.len]V = undefined;
    for (stain_rim, along_edge, radial, 0..) |a, along, radius, i| {
        const b = stain_rim[(i + 1) % stain_rim.len];
        points[2 * i] = a;
        points[2 * i + 1] = v(std.math.lerp(a.x, b.x, along) * radius, 0, std.math.lerp(a.z, b.z, along) * radius);
    }
    break :rim points;
};

const splash_rims = rims: {
    const radii = [_][12]f32{
        .{ 1.00, 0.98, 0.83, 0.75, 0.94, 1.00, 0.90, 0.78, 0.83, 0.98, 0.94, 0.83 },
        .{ 0.95, 0.82, 0.87, 0.99, 1.00, 0.89, 0.73, 0.85, 0.98, 0.96, 0.80, 0.86 },
        .{ 0.83, 0.98, 0.97, 0.86, 0.72, 0.84, 0.96, 1.00, 0.88, 0.78, 0.91, 1.00 },
        .{ 0.99, 0.94, 0.77, 0.83, 0.97, 0.91, 0.80, 0.95, 1.00, 0.89, 0.75, 0.88 },
    };
    var out: [radii.len][radii[0].len]V = undefined;
    for (&out, radii) |*rim, profile| {
        for (rim, profile, 0..) |*point, radius, i| point.* = paper.circlePoint(v(0, 0, 0), radius, tau * f(i) / f(rim.len));
    }
    break :rims out;
};

test "splash blobs are concave within the supported stain footprint" {
    for (splash_rims) |rim| {
        var area: f32 = 0;
        var concave = false;
        for (rim, 0..) |a, i| {
            const b = rim[(i + 1) % rim.len];
            const c = rim[(i + 2) % rim.len];
            const wedge = calc.crossXZ(a, b);
            try std.testing.expect(wedge > 0 and calc.lengthXZ(a) <= 1.000001);
            area += wedge * 0.5;
            concave = concave or calc.crossXZ(b.subtract(a), c.subtract(b)) < 0;
        }
        try std.testing.expect(concave and area > 2.3);
    }
}

test "the slam's mud imprint has an irregular rim inside the original support with the same area" {
    var original_area: f32 = 0;
    for (stain_rim, 0..) |a, i| original_area += calc.crossXZ(a, stain_rim[(i + 1) % stain_rim.len]);
    var area: f32 = 0;
    var concave: usize = 0;
    for (slam_rim, 0..) |a, i| {
        const b = slam_rim[(i + 1) % slam_rim.len];
        const c = slam_rim[(i + 2) % slam_rim.len];
        const wedge = calc.crossXZ(a, b);
        try std.testing.expect(wedge > 0 and calc.lengthXZ(a) <= 1.000001);
        area += wedge;
        concave += @intFromBool(calc.crossXZ(b.subtract(a), c.subtract(b)) < 0);
    }
    try std.testing.expect(concave > 1);
    try std.testing.expectApproxEqAbs(original_area, area, 0.00001);
}

fn stainPigment(fluid: fx.Stain.Fluid) u24 {
    return switch (fluid) {
        .goo => 0x4f8f7a,
        .ichor => 0x865784,
        .blood => 0x73332f,
        .toad_blood => 0x123e39,
        .mud => 0x4a3a2b,
        .hemolymph => 0x86a873,
        .luminous => 0x9cbc4e,
    };
}

fn drawMucus(g: *const game.Game, stain: *const fx.Stain, fade: ?*const TerrainFade) void {
    const streak = stain.streak orelse return;
    const from = streak.from;
    const to = streak.to;
    const pigment = rgb(if (stain.fluid == .goo) 0x9bd2b3 else stainPigment(stain.fluid));
    const start = pigment.fade(g.vision.groundRenderOpacity(from.pos, fade) * stain.opacityAt(stain.life - (to.time - from.time)));
    const end = pigment.fade(g.vision.groundRenderOpacity(to.pos, fade) * stain.opacity());
    if (start.a == 0 and end.a == 0) return;
    const clear = pigment.fade(0);
    rl.gl.rlBegin(rl.gl.rl_quads);
    paper.colorVertex(from.pos.add(from.side), clear);
    paper.colorVertex(to.pos.add(to.side), clear);
    paper.colorVertex(to.pos, end);
    paper.colorVertex(from.pos, start);
    paper.colorVertex(from.pos, start);
    paper.colorVertex(to.pos, end);
    paper.colorVertex(to.pos.subtract(to.side), clear);
    paper.colorVertex(from.pos.subtract(from.side), clear);
    rl.gl.rlEnd();
}

fn drawStains(g: *const game.Game, active: []const usize, region: ?*const Region, fade: ?*const TerrainFade) void {
    for (active) |i| {
        const s = &g.fx.stains[i];
        if (!reachesRegion(region, .{ .center = s.pos, .radius = s.size * @max(1, s.stretch) })) continue;
        if (s.mark == .mucus) {
            drawMucus(g, s, fade);
            continue;
        }
        const p = s.pos;
        var color = tint(rgb(stainPigment(s.fluid)), 0.77 + 0.23 * s.shade);
        color.a = calc.toByte(s.opacity() * g.vision.groundRenderOpacity(p, fade));
        if (color.a == 0) continue;
        const variant = @min(splash_rims.len - 1, @as(usize, @intFromFloat(s.shade * splash_rims.len)));
        const rim: []const V = if (s.mark == .slam) &slam_rim else &splash_rims[variant];
        const c = @cos(s.angle);
        const k = @sin(s.angle);
        const x = v(k, 0, c).scale(s.size * s.stretch);
        const z = v(-c, 0, k).scale(s.size);
        const last = rim[rim.len - 1];
        var previous = p.add(x.scale(last.x)).add(z.scale(last.z));
        for (rim) |point| {
            const at = p.add(x.scale(point.x)).add(z.scale(point.z));
            tri(p, at, previous, color);
            previous = at;
        }
    }
}

const TranslucentInk = struct {
    alpha: u8,

    pub fn tri(ink: TranslucentInk, a: V, b: V, c: V, pigment: u24) void {
        canvas.tri(a, b, c, wardrobe.hexColor(pigment, ink.alpha));
    }
};

fn drawArrows(g: *const game.Game, visible: []const VisibleProjectile, region: ?*const Region) void {
    for (visible) |shot| {
        if (!reachesRegion(region, shot.bounds)) continue;
        const flight = g.shots.constSlice()[shot.index].flight;
        bow.arrow(TranslucentInk{ .alpha = calc.toByte(shot.opacity) }, flight.tip, flight.dir, @min(bow.arrow_length, flight.distance));
    }
}

fn fireboltTail(bolt: *const game.Firebolt) V {
    const flight = bolt.flight;
    return flight.tip.subtract(flight.dir.scale(@min(0.48, flight.distance)));
}

fn drawFirebolts(g: *const game.Game, visible: []const VisibleProjectile, region: ?*const Region) void {
    for (visible) |shot| {
        if (!reachesRegion(region, shot.bounds)) continue;
        const bolt = &g.firebolts.constSlice()[shot.index];
        rl.drawCylinderEx(bolt.flight.tip, fireboltTail(bolt), 0.094, 0, 5, rgb(0xef7b35).fade(0.72 * shot.opacity));
        rl.drawSphereEx(bolt.flight.tip, 0.075, 3, 5, rgb(0xffd99a).fade(shot.opacity));
    }
}

const ArcInk = struct { half_width: f32, color: u24, alpha: f32 };
const arc_inks = [_]ArcInk{
    .{ .half_width = 0.115, .color = 0x4d86ff, .alpha = 0.26 },
    .{ .half_width = 0.052, .color = 0x86bcff, .alpha = 0.62 },
    .{ .half_width = 0.021, .color = 0xf2f9ff, .alpha = 1 },
};

fn drawArcs(g: *const game.Game, area: *arena.Arena, forward: V, region: ?*const Region, fade: ?*const TerrainFade) void {
    texCoord(wardrobe.bandOffset(wardrobe.eye_glow_band), wardrobe.own_glow);
    defer texCoord(0, 0);
    for (g.arcs.constSlice()) |*bolt| {
        const length = rl.math.vector3Distance(bolt.from, bolt.to);
        if (!reachesRegion(region, cylinderBounds(bolt.from, bolt.to, arc_inks[0].half_width + 2 * arc.Bolt.sway * length))) continue;
        const opacity = visibleOpacity(g, rl.math.vector3Lerp(bolt.from, bolt.to, 0.5), bolt.opacity(), fade, area);
        if (opacity == 0) continue;
        const path = bolt.path();
        const thin: f32 = if (bolt.skims) 0.75 else 1;
        for (arc_inks) |ink| {
            const color = wardrobe.hexColor(ink.color, calc.toByte(ink.alpha * opacity));
            var sides: [arc.Bolt.joints]V = undefined;
            for (&sides, 0..) |*side, i| {
                const along = path[@min(i + 1, path.len - 1)].subtract(path[i -| 1]);
                const taper = 0.35 + 0.65 * calc.arch(f(i) / f(path.len - 1));
                side.* = rl.math.vector3Normalize(rl.math.vector3CrossProduct(along, forward)).scale(ink.half_width * thin * taper);
            }
            for (path[0 .. path.len - 1], path[1..], sides[0 .. sides.len - 1], sides[1..]) |a, b, from, to| {
                quad(a.subtract(from), b.subtract(to), b.add(to), a.add(from), color);
            }
        }
    }
}

fn drawBowGlint(alpha: f32, at: V, forward: V, region: ?*const Region) void {
    const radius: f32 = 0.27;
    if (!reachesRegion(region, .{ .center = at, .radius = radius })) return;
    const plane = facing(forward);
    const spin = 0.18 + 0.45 * alpha;
    const wide = plane.x.scale(@cos(spin)).add(plane.y.scale(@sin(spin)));
    const tall = plane.y.scale(@cos(spin)).subtract(plane.x.scale(@sin(spin)));
    const gold = wardrobe.hexColor(0xffe09a, calc.toByte(alpha * 0.90));
    const pale = wardrobe.hexColor(0xfff9d2, calc.toByte(alpha));
    const size = radius * (0.4 + 0.6 * alpha);
    canvas.quad(at.subtract(tall.scale(size)), at.add(wide.scale(size * 0.13)), at.add(tall.scale(size)), at.subtract(wide.scale(size * 0.13)), gold);
    canvas.quad(at.subtract(wide.scale(size * 0.75)), at.add(tall.scale(size * 0.095)), at.add(wide.scale(size * 0.75)), at.subtract(tall.scale(size * 0.095)), pale);
}

const spine_streak_length: f32 = 1.55;
const spine_streak_tone: u24 = 0xffcd6b;

fn drawSpines(g: *const game.Game, visible: []const VisibleProjectile, region: ?*const Region, forward: V) void {
    const radius: f32 = 0.13;
    for (visible) |shot| {
        if (!reachesRegion(region, shot.bounds)) continue;
        const spine = g.spines.constSlice()[shot.index];
        const flight = spine.flight;
        const alpha = shot.opacity;
        const a8 = calc.toByte(alpha);
        if (a8 == 0) continue;
        const tail = flight.tip.subtract(flight.dir.scale(spine.span()));
        const base = rl.math.vector3Lerp(tail, flight.tip, 0.19);
        const frame = paper.basis(flight.dir, v(0, 1, 0), 0.9);
        const width = radius * calc.ramp(spine.span(), 0, game.Spine.length * 0.60);
        const rim = paper.section(5, base, frame.x, frame.y, width, width);
        for (rim, 0..) |a, i| {
            const b = rim[(i + 1) % rim.len];
            const pigment: u24 = if (a.y + b.y > base.y * 2) 0xffe494 else 0xffca66;
            tri(a, b, flight.tip, wardrobe.hexColor(pigment, a8));
            tri(b, a, tail, wardrobe.hexColor(0xe9a950, a8));
        }
        const streak = flight.tip.subtract(flight.dir.scale(@min(spine_streak_length, flight.distance)));
        const wing = rl.math.vector3Normalize(rl.math.vector3CrossProduct(flight.dir, forward)).scale(0.085 * alpha);
        const faint = wardrobe.hexColor(spine_streak_tone, calc.toByte(0.62 * alpha));
        const gl = rl.gl;
        gl.rlBegin(gl.rl_triangles);
        paper.colorVertex(base.subtract(wing), faint);
        paper.colorVertex(base.add(wing), faint);
        paper.colorVertex(streak, wardrobe.hexColor(spine_streak_tone, 0));
        gl.rlEnd();
    }
}

pub const ShownCrystal = struct { pose: crystal_model.Pose, glow: f32, opacity: f32, body: wardrobe.ColorLook, light: wardrobe.ColorLook };
pub const ShownCrystals = std.BoundedArray(ShownCrystal, game.crystal_capacity);

pub fn shownCrystals(g: *const game.Game, fade: ?*const TerrainFade, area: *arena.Arena, looks: *const wardrobe.Looks) ShownCrystals {
    var shown = ShownCrystals{};
    for (g.crystals.constSlice()) |c| {
        const site = c.at.site();
        const opacity = g.vision.renderOpacity(g.pos, site.foot, fade, area);
        if (opacity > 0) shown.appendAssumeCapacity(.{
            .pose = site.pose(g.time),
            .glow = c.glow,
            .opacity = opacity,
            .body = area.cuts().colorLook(c.at.fitting, .rest_crystal, looks),
            .light = area.cuts().colorLook(c.at.fitting, .rest_glow, looks),
        });
    }
    return shown;
}

pub fn drawCrystalGems(shown: []ShownCrystal, camera: rl.Camera3D) void {
    const Depth = struct {
        fn farther(forward: V, a: ShownCrystal, b: ShownCrystal) bool {
            return a.pose.center.dotProduct(forward) > b.pose.center.dotProduct(forward);
        }
    };
    std.mem.sort(ShownCrystal, shown, render_target.cameraForward(camera), Depth.farther);
    for (shown) |*c| crystal_model.drawGem(&c.pose, c.glow, c.opacity, camera.position, c.body, c.light);
}

pub fn drawCrystalMotes(shown: []const ShownCrystal, time: f32) void {
    for (shown) |*c| crystal_model.drawMotes(&c.pose, time, c.glow, c.opacity, c.light);
}

pub fn crackedFragmentCenter(foot: V) V {
    return v(foot.x, foot.y + 0.32, foot.z);
}

pub fn drawPickupGlows(lights: []const rl.Vector4, colors: []const wardrobe.ColorLook, time: f32) void {
    for (lights, colors) |light, look| drawCrackedFragment(v(light.x, light.y, light.z), time, light.w, look);
}

pub fn visibleOpacity(g: *const game.Game, at: V, opacity: f32, fade: ?*const TerrainFade, area: *arena.Arena) f32 {
    return if (opacity == 0) 0 else opacity * g.vision.renderOpacity(g.pos, at, fade, area);
}

pub fn drawCrackedFragment(center: V, time: f32, opacity: f32, look: wardrobe.ColorLook) void {
    const phase = time + center.x * 0.37 + center.z * 0.61;
    const core = v(center.x, center.y + 0.035 * @sin(phase * 3), center.z);
    paper.glowShells(core, &.{ 0.105, 0.16, 0.22 }, &.{ 1, 0.20, 0.07 }, 1, look.apply(.white), opacity);
    var motes = fragment_motes;
    motes.color = look.apply(motes.color);
    motes.draw(core, core.y, phase * 0.62, phase * 1.2, opacity);
}

const fragment_motes = paper.Motes{ .count = 7, .base_radius = 0.05, .spread = 0.14, .rise = 1.1, .drop = 0.3, .curl = 3.2, .floored = true, .width = 0.026, .shrink = 0.5, .tip = 0.004, .fade_in = 0.15, .color = rl.Color.init(0xe8, 0xf1, 0xff, 0xff) };

const flame_uvs = [_][2]f32{ .{ -0.12, -0.18 }, .{ 1.12, -0.18 }, .{ 1.12, 1.18 }, .{ -0.12, 1.18 } };

fn flameCorners(right: V, up: V, bowl: arena.Brazier) [flame_uvs.len]V {
    const origin = if (bowl.kind == .brazier) bowl.world(v(0, arena.brazier_lip_y - 0.048, 0)) else bowl.pos;
    return flameQuad(right, up, origin, bowl.fire().flame_width * bowl.scale, bowl.fire().flame_rise * bowl.scale);
}

fn flameQuad(right: V, up: V, origin: V, width: f32, rise: f32) [flame_uvs.len]V {
    var corners: [flame_uvs.len]V = undefined;
    for (flame_uvs, &corners) |uv, *at| {
        const side = paper.along(origin, right, (uv[0] - 0.5) * width);
        at.* = paper.along(side, up, (uv[1] - 0.13) * rise);
    }
    return corners;
}

test "doubling a leaning brazier scales its upright flame about the foot" {
    const small = arena.brazierOf(.{ .kind = .brazier, .x = 2, .z = -3, .lean = 20, .lean_dir = 60, .seed = 87 });
    const large = arena.brazierOf(.{ .kind = .brazier, .x = 2, .z = -3, .lean = 20, .lean_dir = 60, .seed = 87, .scale = 2 });
    const right = v(1, 0, 0);
    const up = v(0, 1, 0);
    for (flameCorners(right, up, small), flameCorners(right, up, large)) |a, b| {
        const expected = paper.along(small.foot, a.subtract(small.foot), 2);
        try std.testing.expect(rl.math.vector3Distance(expected, b) < 0.00001);
    }
}

fn cornerBounds(corners: []const V) paper.Bounds {
    var center = v(0, 0, 0);
    for (corners) |p| center = rl.math.vector3Add(center, p);
    center = rl.math.vector3Scale(center, 1 / f(corners.len));
    var radius_sq: f32 = 0;
    for (corners) |p| radius_sq = @max(radius_sq, rl.math.vector3DistanceSqr(p, center));
    return .{ .center = center, .radius = @sqrt(radius_sq) };
}

fn flameVertexColor(mode: wardrobe.FlameMode, red: u8, blue: u8, opacity: f32) void {
    rl.gl.rlColor4ub(red, @intFromEnum(mode), blue, calc.toByte(opacity));
}

fn emitFlame(corners: [flame_uvs.len]V, seed: u8, opacity: f32, mode: wardrobe.FlameMode) void {
    flameVertexColor(mode, seed, 0, opacity);
    for (flame_uvs, corners) |uv, at| {
        rl.gl.rlTexCoord2f(uv[0], uv[1]);
        rl.gl.rlVertex3f(at.x, at.y, at.z);
    }
}

const Fireball = @import("projectile.zig").Fireball;

fn fireSprite(at: V, right: V, up: V, spent: ?f32, opacity: f32) void {
    flameVertexColor(if (spent != null) .orb else .coal, calc.toByte(spent orelse 0), 0, opacity);
    for ([_][2]f32{ .{ -2, -2 }, .{ 2, -2 }, .{ 2, 2 }, .{ -2, 2 } }) |uv| {
        const point = at.add(right.scale(uv[0])).add(up.scale(uv[1]));
        rl.gl.rlTexCoord2f(uv[0], uv[1]);
        rl.gl.rlVertex3f(point.x, point.y, point.z);
    }
}

pub fn drawImpFire(camera: rl.Camera3D, pose: imp.Pose, opacity: f32) void {
    const view = render_target.cameraBasis(camera);
    const size = pose.fireScale();
    rl.gl.rlBegin(rl.gl.rl_quads);
    defer {
        rl.gl.rlEnd();
        texCoord(0, 0);
    }
    if (size > 0) {
        const center = pose.flameCenter();
        const charge = pose.charge();
        emitFlame(flameQuad(view.right, view.up, center.subtract(v(0, 0.105 * size, 0)), 0.89 * size, 0.81 * size), 0, opacity * (1 - 0.69 * charge), .tongue);
        if (charge > 0) {
            const radius = Fireball.radius * (0.48 + 0.52 * charge);
            fireSprite(center, view.right.scale(radius), view.up.scale(radius), 0, opacity * charge);
        }
    }
    const jet = pose.jet orelse return;
    const side = view.forward.crossProduct(jet.dir);
    const right = if (side.length() < 0.1) view.right else side.normalize();
    const strength = opacity * calc.ramp(jet.length, 0, 0.65) * (1 - jet.spent);
    flameVertexColor(.stream, calc.toByte(imp.Jet.radius(jet.length)), calc.toByte(1 - jet.spent), strength);
    for ([_][2]f32{ .{ -1, 0 }, .{ 1, 0 }, .{ 1, 1 }, .{ -1, 1 } }) |uv| {
        const d = uv[1] * jet.length;
        const across = imp.Jet.radius(d) * imp.Jet.spread * uv[0];
        const point = jet.at(d).add(right.scale(across));
        rl.gl.rlTexCoord2f(across, uv[1]);
        rl.gl.rlVertex3f(point.x, point.y, point.z);
    }
}

fn cinderOpacity(p: *const fx.Particle) f32 {
    return calc.ease(p.max_life - p.life, 0, 0.048) * cinderFadeOut(p);
}

fn cinderFadeOut(p: *const fx.Particle) f32 {
    return calc.ease(p.life / p.max_life, 0, 0.53);
}

const cinder_sway = 0.048;
const cinder_height = 1.62;
const ember_count = 3;
const ember_gap = 0.14;
const ember_width = 0.74;
const ember_drop = 0.093;

fn emberSize(i: usize) f32 {
    return 0.25 + 0.18 * f(i);
}

fn cinderBounds(p: *const fx.Particle) paper.Bounds {
    return .{ .center = p.pos, .radius = cinder_sway + 1.29 * cinder_height * p.size };
}

fn fireballBounds(ball: Fireball) paper.Bounds {
    return .{ .center = ball.flight.tip, .radius = @max(Fireball.radius * ball.flare(), ember_gap * ember_count + (ember_width + ember_drop) * emberSize(ember_count - 1)) };
}

pub fn drawFlyingFire(effects: *const EffectLayers, fireballs: []const ShownFire, g: *const game.Game, region: ?*const Region) void {
    const view = render_target.cameraBasis(effects.camera);
    rl.gl.rlBegin(rl.gl.rl_quads);
    for (effects.cinders.constSlice()) |cinder| {
        const p = &g.fx.particles[cinder.index];
        if (!reachesRegion(region, cinderBounds(p))) continue;
        const age = p.max_life - p.life;
        const size = p.size * (1.08 + 0.21 * @sin(age * 19 + p.seed)) * (0.57 + 0.43 * cinderFadeOut(p));
        const center = p.pos.add(view.right.scale(cinder_sway * @sin(age * 9 + p.seed)));
        fireSprite(center, view.right.scale(size), view.up.scale(cinder_height * size), null, cinder.shown);
    }
    for (fireballs) |fire| {
        const ball = g.fireballs.constSlice()[fire.index];
        if (!reachesRegion(region, fireballBounds(ball))) continue;
        const at = ball.flight.tip;
        const dir = ball.flight.dir.add(v(0, ball.lift / Fireball.speed, 0)).normalize();
        for (0..ember_count) |i| {
            const size = emberSize(i);
            const ember = at.subtract(dir.scale(ember_gap * f(ember_count - i))).subtract(view.up.scale(ember_drop * size));
            emitFlame(flameQuad(view.right, view.up, ember, ember_width * size, 0.59 * size), @intCast(57 * i), fire.shown * size, .tongue);
        }
        const radius = Fireball.radius * ball.flare() * (1 - 0.44 * ball.sputter());
        fireSprite(at, view.right.scale(radius), view.up.scale(radius), ball.sputter(), fire.shown);
    }
    rl.gl.rlEnd();
    texCoord(0, 0);
}

pub fn drawFlames(camera: rl.Camera3D, braziers: []const arena.Brazier, region: ?*const Region) void {
    const view = render_target.cameraBasis(camera);
    rl.gl.rlBegin(rl.gl.rl_quads);
    for (braziers) |bowl| {
        const corners = flameCorners(view.right, view.up, bowl);
        if (region != null and !reachesRegion(region, cornerBounds(&corners))) continue;
        emitFlame(corners, @truncate(bowl.seed), 1, .brazier);
    }
    rl.gl.rlEnd();
    texCoord(0, 0);
}

test "a brazier's coal bounds hold every coal it paints" {
    const bowl = arena.brazierOf(.{ .kind = .brazier, .x = 3, .z = -1, .scale = 1.7, .yaw = 40, .lean = 15, .lean_dir = 45, .lift = 0.5 });
    var list = std.ArrayListUnmanaged(stone_art.StoneVertex){};
    defer list.deinit(std.heap.page_allocator);
    try canvas.record(&list, drawCoals, .{ 2.5, &.{bowl}, null });
    try std.testing.expect(list.items.len > 0);
    const b = coalBounds(bowl);
    for (list.items) |vertex| try std.testing.expect(rl.math.vector3Distance(vertex.p, b.center) <= b.radius);
}

const droplet_bands = 4;
const droplet_sides = 7;
const droplet_lump: f32 = 0.12;
const droplet_skew: f32 = 0.18;
const droplet_stretch: f32 = 0.12;
const droplet_max_stretch: f32 = 1.7;
const droplet_crown: f32 = 1.15;
const droplet_underside: f32 = 0.7;

fn droplet(center: V, radius: f32, velocity: V, seed: f32) [droplet_bands + 1][droplet_sides]V {
    const radii = v(
        radius * (1 + droplet_skew * @sin(seed * 3.1)),
        radius * (1 + droplet_skew * @sin(seed * 5.3 + 1.2)),
        radius * (1 + droplet_skew * @sin(seed * 7.7 + 2.4)),
    );
    var points = blob(droplet_bands, droplet_sides, v(0, 0, 0), radii, seed);
    const speed = rl.math.vector3Length(velocity);
    const along_flight = if (speed > 0) rl.math.vector3Scale(velocity, 1 / speed) else v(0, 1, 0);
    const stretch = @min(droplet_max_stretch, 1 + droplet_stretch * speed) - 1;
    for (&points, 0..) |*row, i| for (row, 0..) |*q, j| {
        const pole = i == 0 or i == droplet_bands;
        const bump = 1 + droplet_lump * @sin(seed * 11.0 + f(i) * 2.3 + (if (pole) 0 else f(j) * 1.9));
        const lumped = rl.math.vector3Scale(q.*, bump);
        const reach = rl.math.vector3DotProduct(lumped, along_flight) * stretch;
        q.* = rl.math.vector3Add(center, paper.along(lumped, along_flight, reach));
    };
    return points;
}

fn dropletReach(radius: f32, velocity: V) f32 {
    const stretch = @min(droplet_max_stretch, 1 + droplet_stretch * rl.math.vector3Length(velocity));
    return radius * (1 + droplet_skew) * (1 + droplet_lump) * stretch;
}

test "a droplet is a round, lumpy bead inside its reach, unlike its neighbors and stretched by flight" {
    const center = v(1, 2, 3);
    var spans: [2]f32 = undefined;
    for ([_]V{ v(0, 0, 0), v(0, -6, 0) }, &spans) |velocity, *span| {
        const a = droplet(center, 0.1, velocity, 0.7);
        const b = droplet(center, 0.1, velocity, 2.9);
        var low: f32 = 10;
        var high: f32 = -10;
        var differ = false;
        var wide: f32 = 0;
        for (a, b) |row_a, row_b| for (row_a, row_b) |p, q| {
            try std.testing.expect(rl.math.vector3Distance(p, center) <= dropletReach(0.1, velocity));
            differ = differ or rl.math.vector3Distance(p, q) > 0.005;
            low = @min(low, p.y);
            high = @max(high, p.y);
            wide = @max(wide, calc.distXZ(p, center));
        };
        try std.testing.expect(differ and wide > 0.05);
        span.* = high - low;
    }
    try std.testing.expect(spans[1] > 1.3 * spans[0]);
}

fn drawCentipedeEyes(actors: *const Actors, visible: []const usize, forward: V, region: ?*const Region) void {
    const frame = facing(forward);
    const spread = 0.15;
    for (visible) |slot| {
        const shown = actors.visibility[slot];
        const foe = (actors.foes[slot] orelse continue).pose;
        if (foe != .twinned_centipede) continue;
        const glow = shown * foe.twinned_centipede.eyeGlow();
        if (glow == 0) continue;
        for (centipede.eyes(foe.twinned_centipede)) |eye| {
            if (!reachesRegion(region, .{ .center = eye, .radius = spread })) continue;
            paintHalo(eye, frame.x.scale(spread), frame.y.scale(spread), rgb(0xffb84a).fade(0.45 * glow), forward, region);
        }
    }
}

const LastSpit = struct {
    const duration = 0.7;
    const count = 7;
    at: V,
    velocity: V,
    radius: f32,
    opacity: f32,

    fn drop(origin: V, face: V, floor: f32, t: f32, i: usize) LastSpit {
        const sideways = calc.rightXZ(face).scale((f(i) - 3) * 0.64);
        const launch = face.scale(1.7 + 1.8 * calc.scatter(i + 19)).add(sideways).add(v(0, 1.7 + 2.5 * calc.scatter(i + 8), 0));
        const gravity = v(0, -15, 0);
        const at = origin.add(launch.scale(t)).add(gravity.scale(0.5 * t * t));
        return .{
            .at = at,
            .velocity = launch.add(gravity.scale(t)),
            .radius = 0.062 + 0.068 * calc.scatter(i + 31),
            .opacity = calc.window(t, 0, 0.05, 0.45, duration) * calc.ease(at.y - floor, 0.15, 0.48),
        };
    }

    fn draw(pose: mother_lantern.Pose, g: *const game.Game, actors: *const Actors, slot: usize, area: *arena.Arena, forward: V, region: ?*const Region) void {
        const shown = actors.visibility[slot];
        const t = (pose.slain orelse return) - mother_lantern.last_spit_time;
        if (t <= 0 or t >= duration or shown <= 0) return;
        const motion = if (g.foes[slot].lantern_motion) |*m| m else return;
        const origin = pose.lastSpitOrigin(motion.from, motion.tail);
        const acid = wardrobe.blendHex(pose.look.glow, mother_lantern.acid_tone, 0.5);
        const color = rgb(mother_lantern.glowColor(acid, 0.54));
        texCoord(wardrobe.bandOffset(wardrobe.eye_glow_band), wardrobe.own_glow);
        defer texCoord(0, 0);
        for (0..count) |i| {
            const d = drop(origin, pose.face, pose.pos.y, t, i);
            if (d.opacity <= 0 or !reachesRegion(region, .{ .center = d.at, .radius = dropletReach(d.radius, d.velocity) })) continue;
            const opacity = actors.shownAt(shown, g, d.at, area) * d.opacity;
            if (opacity > 0) paintDroplet(d.at, d.radius, d.velocity, f(i), color.fade(opacity), forward);
        }
    }
};

test "the last drops rise from the dying Lantern's mouth and fade on the way down" {
    const face = v(0, 0, 1);
    var pose = mother_lantern.Pose{ .pos = game.zero, .face = face };
    const held = pose.rigged();
    pose.rig = mother_lantern.posed(.{ .beat = .{ .slain = mother_lantern.last_spit_time } }, held);
    const origin = pose.lastSpitOrigin(held, 1);
    try std.testing.expectEqual(pose.mouth(), origin);
    for (0..LastSpit.count) |i| {
        const start = LastSpit.drop(origin, face, 0, 0, i);
        try std.testing.expectEqual(origin, start.at);
        try std.testing.expect(start.opacity == 0 and start.velocity.y > 0);
        for ([_]f32{ 0.025, 0.52 }) |t| {
            const d = LastSpit.drop(origin, face, 0, t, i);
            try std.testing.expect(d.opacity > 0 and d.opacity < 1 and d.at.z > origin.z);
        }
        const end = LastSpit.drop(origin, face, 0, LastSpit.duration, i);
        try std.testing.expect(end.opacity == 0 and end.velocity.y < 0);
    }
}

fn drawLanternGlows(g: *const game.Game, actors: *const Actors, visible: []const usize, area: *arena.Arena, forward: V, region: ?*const Region) void {
    const frame = facing(forward);
    for (visible) |slot| {
        const shown = actors.visibility[slot];
        const foe = (actors.foes[slot] orelse continue).pose;
        if (foe == .mother_lantern) LastSpit.draw(foe.mother_lantern, g, actors, slot, area, forward, region);
        switch (foe) {
            inline else => |pose| if (@hasDecl(@TypeOf(pose), "glows")) for (pose.glows()) |glow| {
                const strength = shown * std.math.clamp(glow.power / mother_lantern.resting_bulb_power, 0, 1);
                if (strength == 0 or !reachesRegion(region, .{ .center = glow.at, .radius = glow.halo })) continue;
                paintHalo(glow.at, frame.x.scale(glow.halo), frame.y.scale(glow.halo), rgb(glow.color).fade(0.5 * strength), forward, region);
            },
        }
    }
}

const Fly = struct {
    at: V,
    phase: f32,
    size: f32,
    opacity: f32,
    tail: V,
    light: f32,
    depth: f32,

    const waiting = 10;
    const flying = 90;
    const hovering = 3;

    fn hover(pose: *const toad.Pose, index: usize, time: f32) V {
        const t = time + 4.3 * f(index) + calc.scatter(pose.build.seed % 97) * tau;
        const angle = tau * f(index) / hovering + 0.58 * time + 0.18 * @sin(t * 1.7);
        const radius = 1.69 + 0.25 * @sin(t * 1.34);
        const bounce = if (pose.action) |a| a.bounce else 0;
        const y = 2.32 + bounce + 0.28 * @sin(1.81 * t) + 0.07 * @sin(4.2 * t);
        return pose.pos.add(v(radius * @cos(angle), y, radius * @sin(angle)).scale(pose.build.size));
    }

    fn wingColor(light: f32, opacity: f32) Color {
        return rgb(wardrobe.blendHex(0x555674, 0xd5f7e2, light)).fade(0.78 * opacity);
    }

    fn spread(index: usize, time: f32) f32 {
        const side: f32 = if (index % 2 == 0) -1 else 1;
        const phase = tau * calc.scatter(index + 222);
        return side * (0.49 + 0.46 * @cos(phase + 7.35 * time));
    }

    fn bodySize(index: usize) f32 {
        const base: f32 = switch (index % 5) {
            0, 3 => 0.075,
            1, 4 => 0.13,
            else => 0.205,
        };
        return base * (0.9 + 0.2 * calc.scatter(index + 613));
    }

    fn height(index: usize, time: f32, u: f32, lateral: f32) f32 {
        const open = calc.ease(u, 0, 0.7);
        const radius = 0.4 + 0.95 * open;
        const wave = @sin(tau * calc.scatter(index + 411) + 5.5 * time);
        return 0.87 + 0.71 * open + radius * wave * @sqrt(1 - lateral * lateral);
    }

    fn draw(fly: Fly, frame: paper.Basis) void {
        const at = fly.at;
        const size = fly.size;
        const opacity = fly.opacity;
        const phase = fly.phase;
        const roll = 0.31 * @sin(phase);
        const up = frame.y.add(frame.x.scale(roll)).scale(size);
        const across = frame.x.subtract(frame.y.scale(roll)).scale(size);
        const flap = @sin(phase * 3);
        const body = rgb(wardrobe.blendHex(0x1c142b, 0x39253c, fly.light)).fade(opacity);
        const wing = wingColor(fly.light, opacity);
        const eyes = rgb(wardrobe.blendHex(0x812939, 0xee603d, fly.light)).fade(opacity);
        const flank = across.scale(0.54);
        const neck = at.subtract(up.scale(0.43));
        const rear = at.add(up.scale(0.68));
        if (fly.tail.lengthSqr() > 0) tri(at.add(flank), at.subtract(flank), at.add(fly.tail), rgb(0x46213f).fade(0.35 * opacity));
        quad(rear.subtract(across.scale(0.31)), rear.add(across.scale(0.31)), neck.add(flank), neck.subtract(flank), body);
        quad(rear.add(flank), rear.add(up.scale(0.46)).add(across.scale(0.26)), rear.add(up.scale(0.46)).subtract(across.scale(0.26)), rear.subtract(flank), rgb(0x443141).fade(opacity));
        for ([_]f32{ -1, 1 }) |s| {
            const out = across.scale(s);
            const hinge = at.add(out.scale(0.26));
            const tip = hinge.add(out.scale(1.27 + 0.24 * flap)).add(up.scale(0.61 - 0.48 * flap));
            const edge = tip.subtract(out.scale(0.5)).add(up.scale(0.44));
            const vein = tip.subtract(up.scale(0.28));
            if (s > 0) quad(hinge, edge, tip, vein, wing) else quad(hinge, vein, tip, edge, wing);
            const eye = neck.add(out.scale(0.29));
            quad(eye.add(up.scale(0.22)), eye.add(across.scale(0.28)), eye.subtract(up.scale(0.3)), eye.subtract(across.scale(0.28)), eyes);
        }
    }
};

test "Toad flies fade on death during both the inhale and the stream while the body stays visible" {
    const world = @import("world.zig");
    var map = try world.loadBundled(world.toad_fixture);
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.vision.revealAll();
    const foe = &g.foes[0];
    for ([_]f32{ 0.15, 0.5 }) |progress| {
        foe.* = .fromSpawn(area.spawns()[0]);
        foe.windUpMove(toad.Move, .flies);
        foe.setWindupProgress(progress);
        for ([_]?f32{ null, 0, 0.5 * swarm_death_fade, swarm_death_fade }) |age| {
            if (age != null) foe.hp = 0;
            foe.slain = age;
            const actors = Actors.init(&g, area);
            try std.testing.expectEqual(@as(f32, 1), actors.visibility[0]);
            var effects: EffectLayers = undefined;
            effects.prepare(&g, play_camera.at(g.pos, 13), &.{}, &actors.visibility, area, null, null, .{});
            effects.prepareSwarms(&g, &actors, area, null);
            if (age == swarm_death_fade) {
                try std.testing.expect(effects.swarmOf(0) == null);
                continue;
            }
            const swarm = effects.swarmOf(0).?;
            var strongest: f32 = 0;
            for (swarm.flies.constSlice()) |member| strongest = @max(strongest, member.fly.opacity);
            try std.testing.expectApproxEqAbs(@as(f32, if ((age orelse 0) == 0) 1 else 0.5), strongest, 0.001);
        }
    }
}

test "Toad flies fade out when a stun cuts the stream" {
    const world = @import("world.zig");
    var map = try world.loadBundled(world.toad_fixture);
    defer map.deinit();
    const area = try arena.Arena.loaded(&map);
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.vision.revealAll();
    const foe = &g.foes[0];
    foe.* = .fromSpawn(area.spawns()[0]);
    foe.windUpMove(toad.Move, .flies);
    foe.setWindupProgress(0.5);
    foe.daze(std.math.inf(f32));
    try std.testing.expect(foe.state == .stunned);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), foe.swarm_cut.?.t, 0.001);
    for ([_]f32{ 0, 0.5 * swarm_death_fade, swarm_death_fade }) |age| {
        foe.swarm_cut = .{ .t = 0.5 };
        foe.ageSwarmCut(age);
        const actors = Actors.init(&g, area);
        var effects: EffectLayers = undefined;
        effects.prepare(&g, play_camera.at(g.pos, 13), &.{}, &actors.visibility, area, null, null, .{});
        effects.prepareSwarms(&g, &actors, area, null);
        if (age == swarm_death_fade) {
            try std.testing.expect(foe.swarm_cut == null and effects.swarmOf(0) == null);
            continue;
        }
        const swarm = effects.swarmOf(0).?;
        var strongest: f32 = 0;
        for (swarm.flies.constSlice()) |member| strongest = @max(strongest, member.fly.opacity);
        try std.testing.expectApproxEqAbs(@as(f32, if (age == 0) 1 else 0.5), strongest, 0.001);
    }
}

test "Toad idle flies drift slowly relative to the body and follow its movement" {
    const pose = toad.Pose{ .pos = game.zero, .face = v(0, 0, 1), .action = .{} };
    var moved = pose;
    moved.pos = v(5, 1, -2);
    for (0..Fly.hovering) |i| {
        for (0..120) |step| {
            const t = f(step) * 0.1;
            const at = Fly.hover(&pose, i, t);
            try std.testing.expect(at.distance(Fly.hover(&pose, i, t + 0.1)) < 0.24);
            try std.testing.expect(at.add(moved.pos).distance(Fly.hover(&moved, i, t)) < 0.001);
        }
    }
}

test "Toad flies darken near the ground without changing the damage fade" {
    const low = Fly.wingColor(0, 0.7);
    const high = Fly.wingColor(1, 0.7);
    try std.testing.expect(low.r < high.r and low.g < high.g and low.b < high.b);
    try std.testing.expect(low.a == high.a and Fly.wingColor(1, 0).a == 0);
}

test "Toad mixes small, medium and large flies from both mouths along the stream" {
    for (0..Fly.flying / 10) |group| {
        for (0..2) |mouth| {
            var sizes = [_]usize{ 0, 0, 0 };
            for (0..5) |j| {
                const size = Fly.bodySize(Fly.waiting + group * 10 + 2 * j + mouth);
                const band: usize = if (size < 0.1) 0 else if (size < 0.17) 1 else 2;
                sizes[band] += 1;
            }
            try std.testing.expectEqual([_]usize{ 2, 2, 1 }, sizes);
        }
    }
}

test "Toad flies fill the height, both edges and the middle of the stream" {
    for (0..120) |step| {
        var left: f32 = 0;
        var right: f32 = 0;
        var middle: usize = 0;
        var low: f32 = 3;
        var high: f32 = 0;
        const time = f(step) * 0.02;
        for (Fly.waiting..Fly.waiting + Fly.flying) |i| {
            const x = Fly.spread(i, time);
            const y = Fly.height(i, time, 0.7, x);
            try std.testing.expect(y > 0.2 and y < 3);
            low = @min(low, y);
            high = @max(high, y);
            try std.testing.expect(@abs(x) < 1);
            if (@abs(x) < 0.25) middle += 1;
            left = @min(left, x);
            right = @max(right, x);
        }
        try std.testing.expect(left < -0.84 and right > 0.84 and middle > 3);
        try std.testing.expect(low < 0.48 and high > 2.65);
    }
}

fn drawFlies(effects: *const EffectLayers, g: *const game.Game, actors: *const Actors, slots: []const usize, area: *arena.Arena, forward: V, region: ?*const Region) void {
    for (slots) |slot| {
        const foe = &g.foes[slot];
        if (foe.kind != .great_twinned_toad) continue;
        const shown = actors.visibility[slot];
        const pose = (actors.foes[slot] orelse continue).pose.great_twinned_toad;
        for (0..Fly.hovering) |i| {
            const at = Fly.hover(&pose, i, g.time);
            if (!reachesRegion(region, .{ .center = at, .radius = 0.25 })) continue;
            const opacity = 0.66 * actors.shownAt(shown, g, at, area);
            if (opacity <= 0) continue;
            const fly = Fly{ .at = at, .phase = 11 * g.time + 2.3 * f(i), .size = 0.064 + 0.009 * f(i), .opacity = opacity, .tail = game.zero, .light = 0.46, .depth = 0 };
            fly.draw(facing(forward));
        }
        if (!swarming(g, actors, slot)) continue;
        var built: Swarm = .{ .slot = slot };
        const swarm = effects.swarmOf(slot) orelse built: {
            buildSwarm(g, actors, slot, area, forward, region, &built);
            break :built &built;
        };
        const side = calc.rightXZ(foe.face);
        for (swarm.flies.constSlice()) |member| {
            const w = member.halo orelse continue;
            if (reachesRegion(region, .{ .center = member.fly.at, .radius = swarm_reach })) paintHalo(member.fly.at, side.scale(-w), foe.face.scale(0.62), rgb(0x62264a).fade(0.27 * member.fly.opacity), forward, region);
        }
        const frame = paper.basis(forward, foe.face.negate(), 0.99);
        for (swarm.flies.constSlice()) |member| {
            if (reachesRegion(region, .{ .center = member.fly.at, .radius = swarm_reach })) member.fly.draw(frame);
        }
    }
}

const swarm_reach = 0.62;
const swarm_death_fade: f32 = toad.Swarm.vanish;
const SwarmFly = struct { fly: Fly, halo: ?f32 };
const Swarm = struct { slot: usize, flies: std.BoundedArray(SwarmFly, Fly.waiting + Fly.flying) = .{} };

fn swarming(g: *const game.Game, actors: *const Actors, slot: usize) bool {
    const foe = &g.foes[slot];
    if (foe.kind != .great_twinned_toad or actors.foes[slot] == null) return false;
    if (foe.state == .windup and foe.toadMove() == .flies) return (foe.slain orelse 0) < swarm_death_fade;
    return foe.swarm_cut != null;
}

fn swarmCut(foe: *const game.Foe) ?toad.Swarm.Cut {
    return if (foe.state == .windup) null else foe.swarm_cut;
}

fn buildSwarm(g: *const game.Game, actors: *const Actors, slot: usize, area: *arena.Arena, forward: V, region: ?*const Region, out: *Swarm) void {
    const foe = &g.foes[slot];
    const shown = actors.visibility[slot];
    const pose = actors.foes[slot].?.pose.great_twinned_toad;
    const cut = swarmCut(foe);
    const t = if (cut) |c| c.t else foe.attackProgress();
    const mouths = [2]V{ pose.fitPoint(pose.mouthPoint(true), 0), pose.fitPoint(pose.mouthPoint(false), 0) };
    const side = calc.rightXZ(foe.face);
    const cloud = toad.Swarm;
    const age = if (cut) |c| c.age else foe.slain orelse 0;
    const fade = 1 - calc.ease(age, 0, swarm_death_fade);
    const drift = age / cloud.duration;
    const warning = calc.window(t, 0.05, 0.135, cloud.release, cloud.release + 0.03);
    const breath = foe.pos.add(v(0, 1, 0));
    for (0..Fly.waiting + Fly.flying) |i| {
        const gathering = i < Fly.waiting;
        if (gathering and warning == 0) continue;
        const seed = calc.scatter(i + 31);
        const u = @mod(t / cloud.flight_fraction + (f(i) + seed) / Fly.flying, 1) + drift / cloud.flight_fraction;
        if (!gathering and u >= 1) continue;
        const mouth = mouths[i % 2];
        const distance = std.math.lerp(calc.dotXZ(mouth.subtract(foe.pos), foe.face), cloud.range, u);
        const alpha = if (gathering) warning else cloud.density(t + drift, distance) * calc.ease(u, 0, 0.04);
        if (alpha == 0) continue;
        const phase = tau * calc.scatter(i + 716) + 19 * g.time;
        const lateral = Fly.spread(i, g.time);
        const x = lateral * cloud.width(distance);
        const y = Fly.height(i, g.time, u, lateral);
        const target = pose.pos.add(foe.face.scale(distance)).add(side.scale(x)).add(v(0, y, 0));
        const at = if (gathering)
            mouth.add(side.scale(0.42 * @cos(phase))).add(v(0, 0.31 * @sin(phase), 0))
        else
            mouth.lerp(target, calc.ease(u, 0, 0.13));
        if (!reachesRegion(region, .{ .center = at, .radius = swarm_reach }) or !area.clearStrike(breath, at)) continue;
        const opacity = alpha * fade * actors.shownAt(shown, g, at, area);
        if (opacity <= 0) continue;
        const light = calc.ease(at.y - pose.pos.y, 0.2, 2.1);
        const size = if (gathering) 0.095 + 0.04 * seed else Fly.bodySize(i);
        const tail = foe.face.scale(if (gathering) 0 else -(0.17 + 1.95 * size));
        const halo: ?f32 = if (!gathering and i % 4 < 2) 0.38 + 0.22 * seed else null;
        out.flies.appendAssumeCapacity(.{ .fly = .{ .at = at, .phase = phase, .size = size, .opacity = opacity, .tail = tail, .light = light, .depth = at.dotProduct(forward) }, .halo = halo });
    }
    std.sort.block(SwarmFly, out.flies.slice(), {}, struct {
        fn deeper(_: void, a: SwarmFly, b: SwarmFly) bool {
            return a.fly.depth > b.fly.depth;
        }
    }.deeper);
}

fn drawCorruptors(g: *const game.Game, actors: *const Actors, visible: []const usize, area: *arena.Arena, forward: V, region: ?*const Region) void {
    const frame = facing(forward);
    for (visible) |slot| {
        const actor = if (actors.foes[slot]) |*a| a else continue;
        if (actor.pose != .corruptor) continue;
        const pose = actor.pose.corruptor;
        const shown = actors.visibility[slot];
        const glow = 0.085 * shown * pose.power();
        if (glow > 0) {
            const radius = 1.72 + 0.51 * pose.pressure;
            paintHalo(pose.center(), frame.x.scale(radius), frame.y.scale(radius), rgb(pose.bulbs).fade(glow), forward, region);
        }
        const ring = pose.ring orelse continue;
        const opacity = ring.opacity() * pose.life;
        if (opacity == 0) continue;
        for (0..@import("corruptor.zig").Ring.count) |i| {
            const puff = ring.puff(pose.pos, i);
            if (!reachesRegion(region, .{ .center = puff.at, .radius = 1.1 })) continue;
            const alpha = opacity * actors.shownAt(shown, g, puff.at, area);
            if (alpha == 0) continue;
            const shades = [_]u24{ 0xaaba56, 0x8f9a49, 0xdce88a };
            const tint_gas = rgb(shades[i % shades.len]).fade(0.54 * alpha);
            paintHalo(puff.at, frame.x.scale(puff.width), frame.y.scale(puff.width * 0.76), tint_gas, forward, region);
            const side = frame.x.scale(puff.size);
            const rise = frame.y.scale(1.46 * puff.size);
            const mote = puff.mote;
            quad(mote.add(rise), mote.add(side), mote.subtract(rise), mote.subtract(side), rgb(pose.bulbs).fade(alpha));
        }
    }
}

fn drawRegalHealing(g: *const game.Game, actors: *const Actors, visible: []const usize, area: *arena.Arena, forward: V, region: ?*const Region) void {
    const frame = facing(forward);
    for (visible) |slot| {
        const shown = actors.visibility[slot];
        const foe = (actors.foes[slot] orelse continue).pose;
        if (foe != .slime) continue;
        const pose = foe.slime;
        if (pose.crownHalo()) |halo| {
            paintHalo(halo.center, frame.x.scale(halo.width), frame.y.scale(halo.height), rgb(0x61d2ff).fade(0.42 * pose.crown_glow * shown), forward, region);
        }
        if (pose.heal_motes == 0) continue;
        for (0..slime.heal_mote_count) |i| {
            const mote = pose.healMote(i);
            const fringe = mote.opacity * pose.healMoteFringe(mote, frame.x);
            if (fringe == 0 or !reachesRegion(region, .{ .center = mote.pos, .radius = 2.2 * mote.span })) continue;
            const sight = actors.shownAt(shown, g, mote.pos, area);
            const opacity = fringe * sight;
            if (opacity == 0) continue;
            const up = frame.y.scale(mote.span);
            const side = frame.x.scale(mote.span * 0.67);
            quad(mote.pos.add(up.scale(2.05)), mote.pos.add(side.scale(1.5)), mote.pos.subtract(up.scale(1.7)), mote.pos.subtract(side.scale(1.5)), rgb(0x48c2ff).fade(0.38 * opacity));
            quad(mote.pos.add(up.scale(1.28)), mote.pos.add(side), mote.pos.subtract(up), mote.pos.subtract(side), rgb(0xd1f6ff).fade(opacity));
        }
    }
}

pub const blood_color: u24 = 0xab3533;
const dust_pigment: u24 = 0xb3a18c;

const VisibleParticle = struct {
    index: usize,
    radius: f32,
    end: ?V,
    bounds: paper.Bounds,
    color: Color,

    fn prepare(index: usize, p: *const fx.Particle, style: DropStyle, opacity: f32, area: *arena.Arena, region: ?*const Region) ?VisibleParticle {
        const age = p.life / p.max_life;
        const size = p.size * (0.60 + 0.40 * age);
        const radius = size * style.radius;
        const end: ?V = if (style.streak > 0) p.pos.subtract(p.velocity.scale(style.streak)) else null;
        const bounds = if (end) |tail| cylinderBounds(p.pos, tail, radius) else paper.Bounds{
            .center = p.pos,
            .radius = if (p.kind == .membrane) radius else dropletReach(radius, p.velocity),
        };
        if (!reachesRegion(region, bounds)) return null;
        var color = particleColor(style.color(p), p.visualLife(area));
        const fade_in = switch (style.fade) {
            .splash => calc.ease(1 - age, 0, 0.16),
            .brief => calc.ease(p.max_life - p.life, 0, 0.045),
            .immediate => 1,
        };
        color.a = calc.fadeByte(color.a, opacity * fade_in);
        return if (color.a == 0) null else .{ .index = index, .radius = radius, .end = end, .bounds = bounds, .color = color };
    }
};

test "only visible swelling water bubbles submit a translucent dome" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.vision.setPhase(vision.midnight, null);
    g.vision.reveal(g.pos, area);
    const near = g.pos.add(v(g.vision.reach * 0.8, 0, 0));
    g.fx.belch(near);
    g.fx.belch(g.pos.add(v(g.vision.reach + 1, 0, 0)));
    const camera = play_camera.at(g.pos, play_camera.height);
    var effects: EffectLayers = undefined;
    effects.prepare(&g, camera, &.{}, &@splat(1), area, null, null, .{});
    try std.testing.expectEqual(@as(usize, 0), effects.count);

    g.fx.update(0.25, area);
    effects.prepare(&g, camera, &.{}, &@splat(1), area, null, null, .{});
    const layers = effects.buffer[0..effects.count];
    try std.testing.expectEqual(@as(usize, 1), layers.len);
    try std.testing.expectEqual(near, layers[0].shape.bubble.center);
    try std.testing.expect(layers[0].color.a > 0 and layers[0].color.a < 255);
}

test "combat particles fade at their own position and disappear beyond sight" {
    const area = try arena.Arena.create();
    defer area.destroy();
    const map = @import("world.zig").World{};
    try area.load(&map);
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.vision.setPhase(vision.midnight, null);
    const near = g.pos.add(v(0, 0.4, -0.8 * g.vision.reach));
    const far = g.pos.add(v(0, 0.4, -g.vision.reach - 1));
    g.vision.reveal(g.pos, area);
    g.fx.particles[0] = .{ .kind = .blood, .pos = near, .life = 0.5, .size = 0.1 };
    g.fx.particles[1] = .{ .kind = .spark, .pos = far, .life = 0.5 };
    var effects: EffectLayers = undefined;
    effects.prepare(&g, play_camera.at(g.pos, 13), &.{}, &@as([game.foe_slots]f32, @splat(0)), area, null, null, .{});
    const visible = effects.particles.constSlice();
    try std.testing.expectEqual(@as(usize, 1), visible.len);
    try std.testing.expectEqual(@as(usize, 0), visible[0].index);
    const full = particleColor(rgb(blood_color), g.fx.particles[0].visualLife(area)).a;
    try std.testing.expect(visible[0].color.a > 0 and visible[0].color.a < full);
    try std.testing.expectEqual(near, visible[0].bounds.center);
    try std.testing.expect(visible[0].bounds.radius >= visible[0].radius and visible[0].radius > 0);
}

fn drawParticles(g: *const game.Game, active: []const VisibleParticle, forward: V, region: ?*const Region) void {
    for (active) |*entry| {
        if (!reachesRegion(region, entry.bounds)) continue;
        const p = &g.fx.particles[entry.index];
        const radius = entry.radius;
        const color = entry.color;
        if (entry.end) |tail| {
            rl.drawCylinderEx(p.pos, tail, radius, 0, if (p.kind == .ichor) 6 else 3, color);
        } else if (p.kind == .membrane) {
            const spin = (p.max_life - p.life) * 12 + p.velocity.x;
            const radial = rl.math.vector3Normalize(v(p.velocity.x, 0, p.velocity.z));
            const wing = rl.math.vector3Scale(calc.leftXZ(radial), radius);
            const fold = paper.along(p.pos, radial, 0.46 * radius);
            const tip = v(radial.x * @cos(spin) * radius, @sin(spin) * radius, radial.z * @cos(spin) * radius);
            const top = rl.math.vector3Add(p.pos, tip);
            const bottom = rl.math.vector3Subtract(p.pos, tip);
            const left = rl.math.vector3Subtract(p.pos, wing);
            const right = rl.math.vector3Add(p.pos, wing);
            for ([_][3]V{ .{ left, top, fold }, .{ fold, top, right }, .{ left, fold, bottom } }, 0..) |face, j| {
                const ink = if (j == 1) tint(color, 0.74) else color;
                const normal = paper.triNormal(face[0], face[1], face[2]);
                if (rl.math.vector3DotProduct(normal, forward) > 0) {
                    tri(face[2], face[1], face[0], ink);
                } else tri(face[0], face[1], face[2], ink);
            }
        } else {
            paintDroplet(p.pos, radius, p.velocity, p.seed, color, forward);
        }
    }
}

pub fn paintDroplet(center: V, radius: f32, velocity: V, seed: f32, color: Color, forward: V) void {
    const points = droplet(center, radius, velocity, seed);
    var colors: [droplet_bands + 1]Color = undefined;
    for (&colors, 0..) |*c, i| c.* = tint(color, std.math.lerp(droplet_crown, droplet_underside, f(i) / droplet_bands));
    rl.gl.rlBegin(rl.gl.rl_triangles);
    solid(points.len, points[0].len, &points, colors, forward);
    rl.gl.rlEnd();
}

fn cylinderBounds(a: V, b: V, radius: f32) paper.Bounds {
    return .{ .center = rl.math.vector3Lerp(a, b, 0.5), .radius = 0.5 * rl.math.vector3Distance(a, b) + radius };
}

test "the swing trail follows actual travel including a lunge stopped by the rim" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }) |blocked| {
        const edge = area.halfX() - arena.actor_radius;
        var g = game.Game.with(.{ .pos = v(if (blocked) edge - 0.30 else 0, 0, 0), .face = v(1, 0, 0) }, area);
        g.clearFoes();
        var samples: [64]V = undefined;
        samples[0] = g.pos;
        var i: usize = 0;
        while (i == 0 or g.actionProgress() < 0.57) {
            g.update(.{ .heavy = i == 0, .aim = g.face }, area);
            i += 1;
            samples[i] = g.pos;
        }
        if (blocked) try std.testing.expectApproxEqAbs(edge, g.pos.x, 1e-4);
        const t = g.actionProgress() - game.trail_fraction;
        const tick_sample = @as(f32, @floatFromInt(i)) - game.trail_fraction * g.current.duration / game.tick;
        const index: usize = @intFromFloat(tick_sample);
        const expected = rl.math.vector3Lerp(samples[index], samples[index + 1], tick_sample - @floor(tick_sample));
        try std.testing.expect(calc.distXZ(g.pos, expected) > 0.10);
        const blade = figure_pose.heroStroke(&g, t);
        var body = figure_pose.heroBody(&g, t, blade);
        var buffer: [trail_segments]Layer = undefined;
        var layers = std.ArrayListUnmanaged(Layer).initBuffer(&buffer);
        appendSwoosh(&g, g.face, &layers, .preview);
        try std.testing.expect(rl.math.vector3Distance(body.pt(blade.localEdge(1)), layers.items[trail_segments - 1].shape.quad[2]) < 1e-4);
        layers.clearRetainingCapacity();
        appendSwoosh(&g, g.face, &layers, .world);
        body.pos = expected;
        try std.testing.expect(rl.math.vector3Distance(body.pt(blade.localEdge(1)), layers.items[trail_segments - 1].shape.quad[2]) < 1e-4);
    }
}
