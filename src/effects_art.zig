const std = @import("std");
const rl = @import("raylib");
const game = @import("game.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const bow = @import("bow.zig");
const hookshot = @import("hookshot.zig");
const paper = @import("paper.zig");
const render_target = @import("render_target.zig");
const slime = @import("slime.zig");
const bloat_model = @import("bloat.zig");
const golem = @import("golem.zig");
const centipede = @import("twinned_centipede.zig");
const larva = @import("larva.zig");
const mother_lantern = @import("mother_lantern.zig");
const hazard_art = @import("lantern_hazard_art.zig");
const fungal_art = @import("fungal_hazard_art.zig");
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
const foe_kind = @import("foe_kind.zig");
const foe_model = @import("foe.zig");
const projectiles = @import("projectile.zig");

const V = rl.Vector3;
const v = V.init;
const Color = rl.Color;
const fx = @import("fx.zig");
const vision = @import("vision.zig");
const TerrainFade = vision.TerrainFade;
const toad = @import("great_twinned_toad.zig");
const fungal = @import("fungal_warden.zig");
const brawler = @import("fungal_brawler.zig");
const camp = @import("camp.zig");
const particleColor = fx.particleColor;
const rgb = canvas.rgb;
pub const height = canvas.height;
const tri = canvas.tri;
const texCoord = canvas.texCoord;
const quad = canvas.quad;
const tint = paper.tint;
const f = calc.number;

const tau: f32 = std.math.tau;
const Actors = art.Actors;

fn fireClock(time: f32, bowl: arena.Brazier) f32 {
    return time + f(bowl.seed % 8191) * 0.007 + @mod(bowl.foot.x * 0.73 + bowl.foot.z * 0.47, tau);
}

const coal_bed_drop: f32 = 0.09;
const ash = rgb(0x35343a);

const CoalBed = struct {
    center: V,
    count: usize = 10,
    spread: f32 = 0.09,

    fn of(kind: arena.FireKind) ?CoalBed {
        return switch (kind) {
            .brazier => .{ .center = v(0, arena.brazier_lip_y - coal_bed_drop, 0) },
            .campfire => .{ .center = v(0, camp.hearth_y - 0.045, 0), .count = 14, .spread = 0.07 },
            .standing_torch, .wall_torch, .lantern_post, .wagon, .wunda, .frost_bowl => null,
        };
    }

    fn reach(bed: CoalBed) f32 {
        return bed.spread * @sqrt(f(bed.count - 1)) + 0.1;
    }
};

pub fn coalBounds(bowl: arena.Brazier) paper.Bounds {
    const bed = CoalBed.of(bowl.kind).?;
    return .{ .center = bowl.world(bed.center), .radius = bed.reach() * bowl.scale };
}

pub fn drawCoals(time: f32, braziers: []const arena.Brazier, region: ?*const Region) void {
    for (braziers) |bowl| {
        const bed = CoalBed.of(bowl.kind) orelse continue;
        if (!reachesRegion(region, coalBounds(bowl))) continue;
        const clock = fireClock(time, bowl);
        for (0..bed.count) |i| {
            const angle = f(i) * calc.golden_angle;
            const center = paper.circlePoint(bed.center, bed.spread * @sqrt(f(i)), angle);
            const coal = stone_art.posedRing(5, bowl, center, 0.078 + 0.018 * @sin(angle));
            const peak = bowl.world(v(center.x + 0.024 * @cos(angle), center.y + 0.037, center.z));
            for (coal, 0..) |p, j| {
                const ember = 0.5 + 0.5 * @sin(clock * 2.3 + angle + f(j) * 0.7);
                const hot = if (j == i % coal.len) tint(rgb(0xef6324), 0.7 + 0.3 * ember) else tint(rgb(0x573328), 0.65 + 0.45 * ember);
                tri(p, peak, coal[(j + 1) % coal.len], rl.colorLerp(tint(ash, 0.8 + 0.09 * f(j)), hot, bowl.heat));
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

pub fn facesEye(corners: [3]V, inside: V, forward: V) bool {
    const a, const b, const c = corners;
    const n = paper.triNormal(a, b, c);
    const outward = rl.math.vector3DotProduct(n, rl.math.vector3Subtract(paper.triCenter(a, b, c), inside));
    return outward * rl.math.vector3DotProduct(n, forward) < 0;
}

fn facet(corners: [3]V, colors: [3]Color, inside: V, forward: V) void {
    if (!facesEye(corners, inside, forward)) return;
    for (corners, colors) |p, color| paper.colorVertex(p, color);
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

pub const FireMote = struct {
    pub const count = 5;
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

    pub fn at(bowl: arena.Brazier, clock: f32, j: usize) FireMote {
        const a = f(j) * calc.golden_angle;
        const t = @mod(clock * (0.53 + 0.12 * @cos(a)) + f(j) / count, 1);
        const curl = a + t * 5;
        const offset = v(drift_x * t * t + curl_width * @sin(curl), base_height + (rise + rise_variation * @cos(a)) * t, -drift_z * t + curl_width * @cos(curl));
        const size = bowl.scale * (width + width * (1 - t));
        return .{ .point = paper.along(bowl.pos, offset, bowl.scale), .size = v(size, size * (tall_base + tall_gain * t), size), .progress = t };
    }

    pub fn bounds(bowl: arena.Brazier) paper.Bounds {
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
        const tones: [2]u24 = if (bowl.flames()) .{ 0xff8939, 0xffce62 } else .{ 0x9fd0ec, 0xe2f5ff };
        for (&motes.cubes, 0..) |*cube, j| {
            const mote = FireMote.at(bowl, clock, j);
            var color = particleColor(rgb(tones[@intFromBool(j % 3 == 0)]), calc.arch(mote.progress));
            color.a = calc.fadeByte(color.a, sight * bowl.heat);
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

pub fn cubeBounds(center: V, size: V) paper.Bounds {
    return .{ .center = center, .radius = 0.5 * rl.math.vector3Length(size) };
}

pub const Region = @import("grove.zig").View;

pub fn reachesRegion(region: ?*const Region, b: paper.Bounds) bool {
    const view = region orelse return true;
    return view.seesSphere(b.center, b.radius);
}

const Puff = struct {
    center: V,
    radii: V,
    turn: f32,

    fn bounds(puff: Puff) paper.Bounds {
        return .{ .center = puff.center, .radius = @max(puff.radii.x, puff.radii.y, puff.radii.z) };
    }
};

pub const Layer = struct {
    shape: Shape,
    color: Color,
    depth: f32,

    const Shape = union(enum) { quad: [4]V, vapor: [4]V, puff: Puff, bubble: Bubble };

    fn init(shape: Shape, color: Color, forward: V) Layer {
        const depth = switch (shape) {
            .quad, .vapor => |points| sum: {
                var depth: f32 = 0;
                for (points) |p| depth += rl.math.vector3DotProduct(p, forward);
                break :sum depth * 0.25;
            },
            .puff => |puff| rl.math.vector3DotProduct(puff.center, forward),
            .bubble => |bubble| rl.math.vector3DotProduct(bubble.dome.center, forward),
        };
        return .{ .shape = shape, .color = color, .depth = depth };
    }

    pub fn vapor(center: V, right: V, up: V, color: Color, forward: V) Layer {
        return init(.{ .vapor = .{ center.add(up), center.add(right), center.subtract(up), center.subtract(right) } }, color, forward);
    }

    pub fn bounds(layer: Layer) paper.Bounds {
        return switch (layer.shape) {
            .quad, .vapor => |points| cornerBounds(&points),
            .puff => |puff| puff.bounds(),
            .bubble => |bubble| bubble.dome.bounds(),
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

const SwipePhase = @FieldType(@import("foe.zig").FoeSwipe, "phase");

// Seconds into the fast swing and since impact.
const FoeSwing = struct { family: foe_kind.SwipeFamily, into: f32, after: f32, trail: f32 };

pub fn foeSwing(foe: *const foe_model.Foe) ?FoeSwing {
    const swipe = foe.swipe() orelse return null;
    const family = swipe.family;
    const blow = foe.attack();
    const trail = game.trail_fraction * blow.tell;
    const fast_from: f32 = switch (family) {
        .fire_imp => return cutSwing(foe),
        .great_twinned_toad => fast: {
            if (foe.long_lash) return lashSwing(foe, swipe.phase);
            if (foe.toadMove() == .slaps) return slapSwing(foe, swipe.phase, trail);
            break :fast toad.snap;
        },
        .pib => figure_pose.pib_slam_start,
        .mimic => mimic.commit,
        .fungal_warden => fast: {
            if (foe.currentMove(fungal.Move) == .slaps) return flurrySwing(foe, swipe.phase);
            break :fast fungal.Whip.lash;
        },
        .fungal_brawler => foe.currentMove(brawler.Move).commit(),
        .skeleton_warrior => warrior.Move.of(foe).commit(),
        .golem => foe_model.golemCommit(foe.golemBlow().?),
        .twinned_centipede => centipede.snapStart(blow.lunge > 0),
        .larva => larva.snap_start,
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

fn cutSwing(foe: *const foe_model.Foe) ?FoeSwing {
    const elapsed = foe.attackElapsed();
    for (imp.cuts) |cut| {
        const into = elapsed - cut.open;
        const after = @max(0, elapsed - cut.close);
        if (into > 0 and after < imp.slash_half) return .{ .family = .fire_imp, .into = into, .after = after, .trail = imp.slash_half };
    }
    return null;
}

fn lashSwing(foe: *const foe_model.Foe, phase: SwipePhase) ?FoeSwing {
    if (phase == .recover) return null;
    const elapsed = foe.attackProgress() * foe.attack().tell;
    const into = elapsed - toad.snap * toad.lash_time;
    const after = @max(0, elapsed - toad.lash_time);
    const trail = game.trail_fraction * toad.lash_time;
    if (into <= 0 or after >= trail) return null;
    return .{ .family = .great_twinned_toad, .into = into, .after = after, .trail = trail };
}

fn flurrySwing(foe: *const foe_model.Foe, phase: SwipePhase) ?FoeSwing {
    const t = foe.attackProgress();
    const beat = fungal.Slaps.at(t) orelse return null;
    const into = t * fungal.Slaps.tell - beat.start + if (phase == .recover) foe.attack().recover * foe.recoverProgress() else 0;
    const after = @max(0, into - beat.time);
    const trail = 0.6 * beat.time;
    if (into <= 0 or after >= trail) return null;
    return .{ .family = .fungal_warden, .into = into, .after = after, .trail = trail };
}

fn slapSwing(foe: *const foe_model.Foe, phase: SwipePhase, trail: f32) ?FoeSwing {
    const blow = foe.attack();
    const t = foe.attackProgress();
    const beat = toad.Slap.at(t);
    const elapsed = blow.tell * (t - beat.end) + if (phase == .recover) blow.recover * foe.recoverProgress() else 0;
    const into = elapsed + blow.tell * toad.Slap.duration;
    if (into <= 0 or elapsed >= trail) return null;
    return .{ .family = .great_twinned_toad, .into = into, .after = @max(0, elapsed), .trail = trail };
}

fn rewind(past: *foe_model.Foe, foe: *const foe_model.Foe, seconds: f32, anchor: ?centipede.Head) void {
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

pub fn foeEdges(family: foe_kind.SwipeFamily, past: *const foe_model.Foe, anchor: ?centipede.Head, time: f32, area: *arena.Arena) std.BoundedArray([2]V, max_foe_trails) {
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
        .fungal_warden => {
            const pose = fungal.Pose.swinging(past);
            const beat = if (past.currentMove(fungal.Move) == .slaps) fungal.Slaps.at(past.attackProgress()) else null;
            const swung = if (beat) |b| b.side else fungal.whip_side;
            for (0..fungal.sides.len) |side| if (swung == null or swung.? == side) edges.appendAssumeCapacity(pose.lashEdge(side));
        },
        .fungal_brawler => for (brawler.Pose.of(past, time).edges(past.currentMove(brawler.Move)).constSlice()) |edge| edges.appendAssumeCapacity(edge),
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

pub fn appendFoeSwooshes(g: *const game.Game, visibility: *const [foe_kind.slots]f32, forward: V, layers: *std.ArrayListUnmanaged(Layer), area: *arena.Arena) void {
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
            .fungal_warden => fungal.swipe_tint,
            .fungal_brawler => brawler.swipe_tint,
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

const Bubble = struct { dome: Puff, liquid: fx.Belch.Liquid };
const Film = struct { body: V, rim: V };
const bubble_films = std.EnumArray(fx.Belch.Liquid, Film).init(.{
    .murkwater = .{ .body = v(0.30, 0.44, 0.27), .rim = v(0.92, 0.94, 0.74) },
    .fungal_soup = .{ .body = v(0.64, 0.40, 0.22), .rim = v(1.00, 0.93, 0.76) },
});

fn paintWaterBubble(shown: Bubble, opacity: f32, forward: V) void {
    const bubble = shown.dome;
    const film = bubble_films.get(shown.liquid);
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
            calc.toByte(std.math.lerp(film.body.x, film.rim.x, light)),
            calc.toByte(std.math.lerp(film.body.y, film.rim.y, light)),
            calc.toByte(std.math.lerp(film.body.z, film.rim.z, light)),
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

const crystal_tone = wardrobe.Part.neruj_crystal.pigment();

const ParticleArt = union(enum) { vapor: Vapor, drop: DropStyle, cinder };
const particle_art = std.EnumArray(fx.Kind, ParticleArt).init(.{
    .cave_smoke = .{ .vapor = .{ .peak = 0.42, .rise = 0.14, .shades = .{ 0xa89a89, 0x786f65, 0x978271 } } },
    .murk_gas = .{ .vapor = .{ .peak = 0.34, .rise = 0.09, .fade_fraction = 0.37, .shades = .{ 0xc6cc87, 0x9da765, 0xb1bd73 } } },
    .soup_gas = .{ .vapor = .{ .peak = 0.52, .rise = 0.09, .fade_fraction = 0.37, .shades = .{ 0xcab089, 0xa98a63, 0xbb9e76 } } },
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
    .soup_splash = .{ .drop = .{ .pigment = 0xb8925f, .radius = 0.6, .fade = .splash } },
    .scorch = .{ .vapor = .{ .peak = 0.62, .rise = 0.22, .shades = .{ 0xb9ac97, 0x8d8680, 0xa59a8e } } },
    .crystal_smoke = .{ .vapor = .{ .peak = 0.86, .rise = 0.04, .shades = .{ 0x8ba3c6, 0x566b91, 0x7088ad } } },
    .frost_mist = .{ .vapor = .{ .peak = 0.5, .rise = 0.08, .shades = .{ 0xd3e9f6, 0xa6c6df, 0xbddaec } } },
    .fall_mist = .{ .vapor = .{ .peak = 0.3, .rise = 0.1, .fade_fraction = 0.37, .shades = .{ 0xc3d6d2, 0x9db8b8, 0xb1c8c5 } } },
    .rime = .{ .drop = .{ .pigment = 0xd9f1ff, .radius = 0.8, .fade = .brief } },
    .crystal_mote = .{ .drop = .{ .pigment = crystal_tone, .fade = .brief } },
    .crystal_chip = .{ .drop = .{ .pigment = crystal_tone, .radius = 1, .fade = .brief } },
    .stone_chip = .{ .drop = .{ .pigment = 0x776958, .radius = 1, .fade = .brief } },
    .splinter = .{ .drop = .{ .pigment = 0xbc7f49, .radius = 0.67, .streak = 0.041, .fade = .brief } },
});

pub const ShownFire = struct { index: usize, shown: f32 };

pub const ShownBlast = struct {
    at: V,
    ground: f32,
    spent: f32,
    seed: u64,
    shown: f32,

    pub const capacity = 8;
    const span: f32 = 2.4;
    const tongues = 7;

    pub fn power(b: ShownBlast) f32 {
        return calc.ease(b.spent, 0, 0.09) * (1 - calc.ease(b.spent, 0.25, 1));
    }

    // Slides a puff toward the eye until its lower edge clears the ground, so the ground never slices it.
    fn clear(b: ShownBlast, at: V, radius: f32, view: anytype) V {
        const low = at.y - fire_corona * radius * view.up.y;
        return if (low >= b.ground or view.forward.y >= 0) at else at.add(view.forward.scale((b.ground - low) / view.forward.y));
    }

    fn puff(b: ShownBlast, offset: V, radius: f32, spent: f32, opacity: f32, view: anytype) void {
        fireSprite(b.clear(b.at.add(offset), radius, view), view.right.scale(radius), view.up.scale(radius), spent, opacity);
    }
};

pub fn drawBlasts(camera: rl.Camera3D, blasts: []const ShownBlast, region: ?*const Region) void {
    if (blasts.len == 0) return;
    const view = render_target.cameraBasis(camera);
    rl.gl.rlBegin(rl.gl.rl_quads);
    for (blasts) |blast| {
        if (!reachesRegion(region, .{ .center = blast.at, .radius = ShownBlast.span })) continue;
        const opacity = blast.shown * calc.ramp(blast.spent, 0, 0.09);
        const grown = calc.ease(blast.spent, 0, 0.4);
        const phase = f(blast.seed % 97);
        for (0..ShownBlast.tongues) |i| {
            const turn = calc.goldenTurn(phase, i);
            const lift = f(i) / ShownBlast.tongues;
            const out = v(@cos(turn), 0.25 + 0.85 * lift, @sin(turn)).scale(0.95 * grown);
            const radius = (0.3 + 0.42 * grown) * (1.12 - 0.42 * lift);
            const spent = calc.ramp(blast.spent, 0.06 * f(i % 3), 1);
            blast.puff(out, radius, spent, opacity, view);
        }
        const core = 0.45 + 0.75 * grown;
        blast.puff(v(0, 0.3 * grown, 0), core, blast.spent, opacity, view);
    }
    rl.gl.rlEnd();
    texCoord(0, 0);
}

pub const EffectLayers = struct {
    const Effects = fx.Effects;
    pub const puffs_per_fire = 6;
    pub const wisps = 45;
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
    const trail_capacity = (1 + foe_kind.slots * max_foe_trails) * trail_segments;
    buffer: [arena.max_drawn_braziers * puffs_per_fire + trail_capacity + game.gas_slots * wisps + Effects.particle_capacity + Effects.belch_capacity]Layer = undefined,
    fire_motes: std.BoundedArray(FireMotes, arena.max_drawn_braziers),
    visible_foes: std.BoundedArray(usize, foe_kind.slots),
    particles: std.BoundedArray(VisibleParticle, Effects.particle_capacity),
    stains: std.BoundedArray(usize, Effects.stain_capacity),
    spines: VisibleProjectile.List("spines"),
    arrows: VisibleProjectile.List("shots"),
    firebolts: VisibleProjectile.List("firebolts"),
    course: std.BoundedArray(CourseMote, course_capacity) = .{},
    hook: ?VisibleHook = null,
    hazard_visibility: hazard_art.Visibility,
    count: usize = 0,
    forward: V = v(0, 0, 1),
    camera: rl.Camera3D = undefined,
    cinders: std.BoundedArray(ShownFire, Effects.particle_capacity) = .{},
    swarms: std.BoundedArray(Swarm, cached_swarms) = .{},

    const cached_swarms = 2;
    const course_capacity = (projectiles.Arrow.Course{}).motes.capacity();
    const CourseMote = struct { at: V, opacity: f32 };

    fn prepareCourse(effects: *EffectLayers, g: *const game.Game, area: *arena.Arena, region: ?*const Region, fade: ?*const TerrainFade) void {
        effects.course.len = 0;
        if (g.course_shown == 0) return;
        const course = @import("game_projectiles.zig").chargedCourse(g, area);
        for (course.motes.constSlice()) |mote| {
            if (!reachesRegion(region, .{ .center = mote.at, .radius = course_mote })) continue;
            const opacity = visibleOpacity(g, mote.at, course_opacity * g.course_shown * (1 - 0.6 * mote.along), fade, area);
            if (opacity > 0) effects.course.appendAssumeCapacity(.{ .at = mote.at, .opacity = opacity });
        }
    }

    pub fn prepareSwarms(effects: *EffectLayers, g: *const game.Game, actors: *const Actors, area: *arena.Arena, region: ?*const Region) void {
        for (effects.visible_foes.constSlice()) |slot| {
            if (effects.swarms.len == cached_swarms) return;
            if (!swarming(g, actors, slot)) continue;
            const swarm = effects.swarms.addOneAssumeCapacity();
            swarm.* = .{ .slot = slot };
            buildSwarm(g, actors, slot, area, effects.forward, region, swarm);
        }
    }

    pub fn burningArrows(effects: *const EffectLayers, g: *const game.Game) bool {
        for (effects.arrows.constSlice()) |shot| if (g.shots.constSlice()[shot.index].burning()) return true;
        return false;
    }

    pub fn swarmOf(effects: *const EffectLayers, slot: usize) ?*const Swarm {
        for (effects.swarms.constSlice()) |*swarm| if (swarm.slot == slot) return swarm;
        return null;
    }

    pub fn gasHeight(kind: ailment_model.GasCloud.Kind) f32 {
        return switch (kind) {
            .poison => bloat_model.burst_height,
            .spores => 0.34,
        };
    }

    pub fn gasBounds(pos: V, spread: f32, release: f32) paper.Bounds {
        const low = @min(wisp_height, release);
        const high = @max(wisp_height + wisp_height_range + 2 * wisp_height_pulse, release);
        const half = (high - low) * 0.5;
        const reach = (wisp_inner + wisp_outer + wisp_reach_pulse) * spread;
        const width = (wisp_size + wisp_size_range + wisp_size_pulse) * (wisp_width + wisp_width_pulse) * spread;
        return .{ .center = pos.add(v(0, low + half, 0)), .radius = @sqrt(reach * reach + half * half) + width };
    }

    pub fn prepare(effects: *EffectLayers, g: *const game.Game, camera: rl.Camera3D, braziers: []const arena.Brazier, foe_visibility: *const [foe_kind.slots]f32, area: *arena.Arena, region: ?*const Region, fade: ?*const TerrainFade, hazard_visibility: hazard_art.Visibility) void {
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
        effects.prepareCourse(g, area, region, fade);
        VisibleProjectile.prepare(&effects.arrows, g.shots.constSlice(), .arrow, g, area, region, fade);
        VisibleProjectile.prepare(&effects.firebolts, g.firebolts.constSlice(), .firebolt, g, area, region, fade);
        effects.hook = VisibleHook.init(g, area, fade);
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
            if (color.a != 0) layers.appendAssumeCapacity(Layer.init(.{ .bubble = .{ .dome = .{ .center = b.pos, .radii = v(size, size * 0.73, size * 0.92), .turn = b.pos.x + b.pos.z }, .liquid = b.liquid } }, color, forward));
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
            if (bowl.heat == 0 or (bowl.flames() and bowl.fire().smoke == 0)) continue;
            if (bowl.flames()) if (region == null or reachesRegion(region, smokeBounds(bowl))) appendSmoke(bowl, g.time, sight, forward, &layers);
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
        fungal_art.draw(g, &effects.hazard_visibility.fungi, effects.forward, region);
        drawSpines(g, effects.spines.constSlice(), region, effects.forward);
        drawArrows(g, effects.arrows.constSlice(), region);
        drawCourse(effects, region);
        drawFirebolts(g, effects.firebolts.constSlice(), region);
        if (effects.hook) |*hook| hook.draw(region);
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

    pub fn smokeBounds(bowl: arena.Brazier) paper.Bounds {
        const max_billow = smoke_billow + smoke_expansion;
        const half_drift = smoke_drift.scale(0.5);
        const extent = half_drift.add(smoke_source_extent.scale(max_billow)).add(v(smoke_sway, 0, smoke_sway * smoke_sway_depth));
        const puff = max_puff_radius * puff_stretch * max_billow * bowl.fire().smoke;
        return .{
            .center = smokePoint(bowl, half_drift.add(v(0, smoke_source, 0))),
            .radius = (rl.math.vector3Length(extent) + puff) * smoke_scale * bowl.scale,
        };
    }

    pub fn appendSmoke(bowl: arena.Brazier, time: f32, sight: f32, forward: V, layers: *std.ArrayListUnmanaged(Layer)) void {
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

pub const stain_rim = rim: {
    var points: [6]V = undefined;
    for (&points, 0..) |*point, i| {
        const angle = tau * f(i) / points.len;
        point.* = v(@cos(angle), 0, @sin(angle));
    }
    break :rim points;
};

pub const slam_rim = rim: {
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

pub const splash_rims = rims: {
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

pub const Dent = struct {
    pub const sides = 13;
    const Ring = struct { out: f32, rise: f32, uneven: f32 };
    // From the open ground in over the raised lip and down to the pressed floor.
    pub const rings = [_]Ring{
        .{ .out = 1.0, .rise = 0, .uneven = 0.34 },
        .{ .out = 0.72, .rise = 0.24, .uneven = 0.20 },
        .{ .out = 0.50, .rise = 0, .uneven = 0.16 },
    };

    pub fn rim(s: *const fx.Stain, ring: Ring) [sides]V {
        const c = @cos(s.angle);
        const k = @sin(s.angle);
        const seed: usize = @intFromFloat(s.shade * 4096);
        var out: [sides]V = undefined;
        for (&out, 0..) |*at, i| {
            const turn = tau * (f(i) + 0.5 * (calc.scatter(seed + i) - 0.5)) / sides;
            const reach = s.size * ring.out * (1 - ring.uneven * calc.scatter(seed + 53 * i + 7));
            const x = s.stretch * reach * @cos(turn);
            const z = reach * @sin(turn);
            const rise = s.size * ring.rise * std.math.lerp(0.2, 1, calc.scatter(seed + 29 * i + 3));
            at.* = s.pos.add(v(k * x - c * z, rise, c * x + k * z));
        }
        return out;
    }
};

fn drawDent(s: *const fx.Stain, opacity: f32) void {
    if (calc.toByte(opacity) == 0) return;
    const soil = rgb(stainPigment(s.fluid));
    const crumbs = tint(soil, 1.25).fade(opacity);
    const wall = tint(soil, 0.95).fade(opacity);
    const bed = tint(soil, 0.62).fade(opacity);
    var edges: [Dent.rings.len][Dent.sides]V = undefined;
    for (&edges, Dent.rings) |*edge, ring| edge.* = Dent.rim(s, ring);
    var last: usize = Dent.sides - 1;
    rl.gl.rlBegin(rl.gl.rl_triangles);
    defer rl.gl.rlEnd();
    for (0..Dent.sides) |i| {
        defer last = i;
        const grain = std.math.lerp(0.86, 1.12, calc.scatter(i + 61));
        band(edges[0][last], edges[0][i], edges[1][last], edges[1][i], tint(crumbs, grain).fade(0.35 * opacity), tint(crumbs, grain));
        band(edges[1][last], edges[1][i], edges[2][last], edges[2][i], tint(wall, grain), tint(wall, grain));
        for ([_]V{ s.pos, edges[2][i], edges[2][last] }) |at| paper.colorVertex(at, bed);
    }
}

fn band(outer_a: V, outer_b: V, inner_a: V, inner_b: V, outer: Color, inner: Color) void {
    for ([_]V{ outer_a, inner_a, inner_b, outer_a, inner_b, outer_b }, [_]Color{ outer, inner, inner, outer, inner, outer }) |at, color| paper.colorVertex(at, color);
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
        if (s.mark == .dent) {
            drawDent(s, s.opacity() * g.vision.groundRenderOpacity(p, fade));
            continue;
        }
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
        const arrow = &g.shots.constSlice()[shot.index];
        const flight = arrow.flight;
        bow.arrow(TranslucentInk{ .alpha = calc.toByte(shot.opacity) }, flight.tip, flight.dir, @min(bow.arrow_length, flight.distance));
        if (arrow.carries() == .frost) drawRime(flight, shot.opacity * arrow.charge.?.strength());
    }
}

const course_mote: f32 = 0.036;
const course_opacity: f32 = 0.5;

fn drawCourse(effects: *const EffectLayers, region: ?*const Region) void {
    if (effects.course.len == 0) return;
    const plane = facing(effects.forward);
    const wide = plane.x.scale(course_mote);
    const tall = plane.y.scale(course_mote);
    texCoord(wardrobe.bandOffset(wardrobe.eye_glow_band), wardrobe.own_glow);
    defer texCoord(0, 0);
    for (effects.course.constSlice()) |mote| {
        if (!reachesRegion(region, .{ .center = mote.at, .radius = course_mote })) continue;
        quad(mote.at.subtract(tall), mote.at.add(wide), mote.at.add(tall), mote.at.subtract(wide), rgb(0xf6ecd2).fade(mote.opacity));
    }
}

const rime_tones = [_]u24{ 0xe4f6ff, 0xa9d5ee, 0xc7e8f8, 0x8fc0de, 0xd3eefb };

// Ice grown over the arrowhead, longer behind the point than ahead of it.
fn drawRime(flight: projectiles.Flight, opacity: f32) void {
    const frame = paper.basis(flight.dir, v(0, 1, 0), 0.9);
    const point = flight.tip.add(flight.dir.scale(0.07));
    const waist = flight.tip.subtract(flight.dir.scale(0.1));
    const tail = flight.tip.subtract(flight.dir.scale(@min(0.4, flight.distance)));
    const rim = paper.section(rime_tones.len, waist, frame.x, frame.y, 0.075, 0.062);
    for (rim, rime_tones, 0..) |a, tone, i| {
        const b = rim[(i + 1) % rim.len];
        const ice = wardrobe.hexColor(tone, calc.toByte(0.86 * opacity));
        tri(a, b, point, ice);
        tri(b, a, tail, ice);
    }
}

const VisibleHook = struct {
    const stations = 8;

    chain: hookshot.Chain,
    tip: V,
    dir: V,
    opacity: [stations + 1]f32,

    fn init(g: *const game.Game, area: *arena.Arena, fade: ?*const TerrainFade) ?VisibleHook {
        const hook = if (g.hook) |*thrown| thrown else return null;
        const hold = figure_pose.heroRig(g, area).hookHold(hook.left);
        var shown = VisibleHook{ .chain = .between(hold.grip, hold.axis, hook), .tip = hook.flight.tip, .dir = hook.flight.dir, .opacity = undefined };
        for (&shown.opacity, 0..) |*opacity, i| opacity.* = visibleOpacity(g, shown.chain.point(f(i) / stations), 1, fade, area);
        return shown;
    }

    fn draw(shown: *const VisibleHook, region: ?*const Region) void {
        const count = shown.chain.links();
        if (!reachesRegion(region, cylinderBounds(shown.chain.from, shown.tip, 0.2 + shown.chain.slack))) return;
        for (0..count) |i| {
            const at = (f(i) + 0.5) / f(count) * stations;
            const station: usize = @intFromFloat(at);
            const opacity = std.math.lerp(shown.opacity[station], shown.opacity[station + 1], at - f(station));
            if (opacity > 0) shown.chain.link(TranslucentInk{ .alpha = calc.toByte(opacity) }, i);
        }
        const seen = shown.opacity[stations];
        if (seen > 0) hookshot.head(TranslucentInk{ .alpha = calc.toByte(seen) }, shown.tip, shown.dir);
    }
};

fn fireboltTail(bolt: *const projectiles.Firebolt) V {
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
        const width = radius * calc.ramp(spine.span(), 0, projectiles.Spine.length * 0.60);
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

// Self-lit shapes remain visible beyond night sight.
pub fn selfLitOpacity(g: *const game.Game, at: V, opacity: f32, fade: ?*const TerrainFade, area: *arena.Arena) f32 {
    if (opacity == 0) return 0;
    const seen = visibleOpacity(g, at, opacity, fade, area);
    if (seen == opacity) return opacity;
    return @max(seen, opacity * g.glowSeen(at, area));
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

pub fn flameCorners(right: V, up: V, bowl: arena.Brazier) [flame_uvs.len]V {
    return flameQuad(right, up, bowl.flameBase(), bowl.fire().flame_width * bowl.scale, bowl.fire().flame_rise * bowl.scale);
}

fn flameQuad(right: V, up: V, origin: V, width: f32, rise: f32) [flame_uvs.len]V {
    var corners: [flame_uvs.len]V = undefined;
    for (flame_uvs, &corners) |uv, *at| {
        const side = paper.along(origin, right, (uv[0] - 0.5) * width);
        at.* = paper.along(side, up, (uv[1] - 0.13) * rise);
    }
    return corners;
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

const fire_corona: f32 = 2;

fn fireSprite(at: V, right: V, up: V, spent: ?f32, opacity: f32) void {
    flameVertexColor(if (spent != null) .orb else .coal, calc.toByte(spent orelse 0), 0, opacity);
    for ([_][2]f32{ .{ -1, -1 }, .{ 1, -1 }, .{ 1, 1 }, .{ -1, 1 } }) |corner| {
        const uv = [2]f32{ fire_corona * corner[0], fire_corona * corner[1] };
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

const arrow_flames = [_]struct { back: f32, size: f32 }{ .{ .back = 0.62, .size = 0.2 }, .{ .back = 0.36, .size = 0.3 }, .{ .back = 0.08, .size = 0.44 } };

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
    for (effects.arrows.constSlice()) |shot| {
        const arrow = &g.shots.constSlice()[shot.index];
        if (!arrow.burning() or !reachesRegion(region, shot.bounds)) continue;
        const lit = shot.opacity * arrow.charge.?.strength();
        for (arrow_flames, 0..) |flame, i| {
            const at = arrow.flight.tip.subtract(arrow.flight.dir.scale(@min(flame.back, arrow.flight.distance)));
            emitFlame(flameQuad(view.right, view.up, at, flame.size, 1.25 * flame.size), @intCast(83 * i), lit, .brazier);
        }
    }
    rl.gl.rlEnd();
    texCoord(0, 0);
}

pub fn drawFlames(camera: rl.Camera3D, braziers: []const arena.Brazier, region: ?*const Region) void {
    const view = render_target.cameraBasis(camera);
    rl.gl.rlBegin(rl.gl.rl_quads);
    for (braziers) |bowl| {
        if (!bowl.flames() or bowl.heat == 0) continue;
        const corners = flameCorners(view.right, view.up, bowl);
        if (region != null and !reachesRegion(region, cornerBounds(&corners))) continue;
        emitFlame(corners, @truncate(bowl.seed), 1, .brazier);
    }
    rl.gl.rlEnd();
    texCoord(0, 0);
}

const droplet_bands = 4;
const droplet_sides = 7;
const droplet_lump: f32 = 0.12;
const droplet_skew: f32 = 0.18;
const droplet_stretch: f32 = 0.12;
const droplet_max_stretch: f32 = 1.7;
const droplet_crown: f32 = 1.15;
const droplet_underside: f32 = 0.7;

pub fn droplet(center: V, radius: f32, velocity: V, seed: f32) [droplet_bands + 1][droplet_sides]V {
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

pub fn dropletReach(radius: f32, velocity: V) f32 {
    const stretch = @min(droplet_max_stretch, 1 + droplet_stretch * rl.math.vector3Length(velocity));
    return radius * (1 + droplet_skew) * (1 + droplet_lump) * stretch;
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

pub const LastSpit = struct {
    pub const duration = 0.7;
    pub const count = 7;
    at: V,
    velocity: V,
    radius: f32,
    opacity: f32,

    pub fn drop(origin: V, face: V, floor: f32, t: f32, i: usize) LastSpit {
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

pub const Fly = struct {
    at: V,
    phase: f32,
    size: f32,
    opacity: f32,
    tail: V,
    light: f32,
    depth: f32,

    pub const waiting = 10;
    pub const flying = 90;
    pub const hovering = 3;

    pub fn hover(pose: *const toad.Pose, index: usize, time: f32) V {
        const t = time + 4.3 * f(index) + calc.scatter(pose.build.seed % 97) * tau;
        const angle = tau * f(index) / hovering + 0.58 * time + 0.18 * @sin(t * 1.7);
        const radius = 1.69 + 0.25 * @sin(t * 1.34);
        const bounce = if (pose.action) |a| a.bounce else 0;
        const y = 2.32 + bounce + 0.28 * @sin(1.81 * t) + 0.07 * @sin(4.2 * t);
        return pose.pos.add(v(radius * @cos(angle), y, radius * @sin(angle)).scale(pose.build.size));
    }

    pub fn wingColor(light: f32, opacity: f32) Color {
        return rgb(wardrobe.blendHex(0x555674, 0xd5f7e2, light)).fade(0.78 * opacity);
    }

    pub fn spread(index: usize, time: f32) f32 {
        const side: f32 = if (index % 2 == 0) -1 else 1;
        const phase = tau * calc.scatter(index + 222);
        return side * (0.49 + 0.46 * @cos(phase + 7.35 * time));
    }

    pub fn bodySize(index: usize) f32 {
        const base: f32 = switch (index % 5) {
            0, 3 => 0.075,
            1, 4 => 0.13,
            else => 0.205,
        };
        return base * (0.9 + 0.2 * calc.scatter(index + 613));
    }

    pub fn height(index: usize, time: f32, u: f32, lateral: f32) f32 {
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

fn toadPose(actors: *const Actors, slot: usize) ?*const toad.Pose {
    const actor = if (actors.foes[slot]) |*shown| shown else return null;
    return switch (actor.pose) {
        .great_twinned_toad => |*pose| pose,
        .pib, .slime, .bloat, .golem, .spine_spitter, .twinned_centipede, .mother_lantern, .larva, .sporeling, .skeleton_warrior, .fire_imp, .mimic, .corruptor, .fungal_warden, .fungal_brawler => null,
    };
}

fn drawFlies(effects: *const EffectLayers, g: *const game.Game, actors: *const Actors, slots: []const usize, area: *arena.Arena, forward: V, region: ?*const Region) void {
    for (slots) |slot| {
        const foe = &g.foes[slot];
        const shown = actors.visibility[slot];
        const pose = toadPose(actors, slot) orelse continue;
        for (0..Fly.hovering) |i| {
            const at = Fly.hover(pose, i, g.time);
            if (!reachesRegion(region, .{ .center = at, .radius = 0.25 })) continue;
            const opacity = 0.66 * actors.shownAt(shown, g, at, area);
            if (opacity <= 0) continue;
            const fly = Fly{ .at = at, .phase = 11 * g.time + 2.3 * f(i), .size = 0.064 + 0.009 * f(i), .opacity = opacity, .tail = calc.zero, .light = 0.46, .depth = 0 };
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
pub const swarm_death_fade: f32 = toad.Swarm.vanish;
const SwarmFly = struct { fly: Fly, halo: ?f32 };
const Swarm = struct { slot: usize, flies: std.BoundedArray(SwarmFly, Fly.waiting + Fly.flying) = .{} };

fn swarming(g: *const game.Game, actors: *const Actors, slot: usize) bool {
    const foe = &g.foes[slot];
    if (toadPose(actors, slot) == null) return false;
    if (foe.state == .windup and foe.toadMove() == .flies) return (foe.slain orelse 0) < swarm_death_fade;
    return foe.swarm_cut != null;
}

fn swarmCut(foe: *const foe_model.Foe) ?toad.Swarm.Cut {
    return if (foe.state == .windup) null else foe.swarm_cut;
}

fn buildSwarm(g: *const game.Game, actors: *const Actors, slot: usize, area: *arena.Arena, forward: V, region: ?*const Region, out: *Swarm) void {
    const foe = &g.foes[slot];
    const shown = actors.visibility[slot];
    const pose = toadPose(actors, slot).?;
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
