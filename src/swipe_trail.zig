const std = @import("std");
const rl = @import("raylib");
const game = @import("game.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const golem = @import("golem.zig");
const centipede = @import("twinned_centipede.zig");
const larva = @import("larva.zig");
const mother_lantern = @import("mother_lantern.zig");
const melee = @import("melee.zig");
const figure_pose = @import("figure_pose.zig");
const canvas = @import("canvas.zig");
const imp = @import("fire_imp.zig");
const mimic = @import("mimic.zig");
const scavenger = @import("quayside_scavenger.zig");
const warrior = @import("skeleton_warrior.zig");
const foe_kind = @import("foe_kind.zig");
const foe_model = @import("foe.zig");
const V = rl.Vector3;
const v = V.init;
const toad = @import("great_twinned_toad.zig");
const fungal = @import("fungal_warden.zig");
const brawler = @import("fungal_brawler.zig");
const devourer = @import("fungal_devourer.zig");
const shambler = @import("fungal_shambler.zig");
const bandit = @import("bandit.zig");
const rgb = canvas.rgb;
const f = calc.number;

const Layer = @import("effect_layer.zig").Layer;

pub const trail_segments = 8;
const trail_inner: f32 = 0.82;
const trail_fractions = [2]f32{ trail_inner, 1 };
const trail_narrow: f32 = 0.98;
const trail_glint = 0xf5e9ca;
const trail_alpha: f32 = 145;

// Newest first, inner then outer world point.
const TrailEdges = [trail_segments + 1][2]V;
pub const max_foe_trails: usize = @max(toad.head_order.len, @typeInfo(centipede.Pincers).array.len, fungal.sides.len, brawler.Pose.edge_capacity, bandit.Pose.edge_capacity);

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
        .fire_imp => return cutSwing(foe, .fire_imp, &imp.cuts, imp.slash_half),
        .fungal_devourer => return cutSwing(foe, family, devourer.cuts(foe.currentMove(devourer.Move)), devourer.swipe_trail),
        .fungal_shambler => return cutSwing(foe, .fungal_shambler, &shambler.Flail.cuts, shambler.Flail.half),
        .great_twinned_toad => fast: {
            if (foe.long_lash) return lashSwing(foe, swipe.phase);
            if (foe.toadMove() == .slaps) return slapSwing(foe, swipe.phase, trail);
            break :fast toad.snap;
        },
        .pib => figure_pose.pib_slam_start,
        .mimic => mimic.commit,
        .quayside_scavenger => foe.currentMove(scavenger.Move).commit(),
        .fungal_warden => fast: {
            if (foe.currentMove(fungal.Move) == .slaps) return flurrySwing(foe, swipe.phase);
            break :fast fungal.Whip.lash;
        },
        .fungal_oaf, .fungal_ravager => foe.currentMove(brawler.Move).commit(),
        .bandit_lord, .bandit_cutthroat => bandit.commitOf(foe),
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

fn cutSwing(foe: *const foe_model.Foe, family: foe_kind.SwipeFamily, cuts: anytype, trail: f32) ?FoeSwing {
    const elapsed = foe.attackElapsed();
    for (cuts) |cut| {
        const into = elapsed - cut.open;
        const after = @max(0, elapsed - cut.close);
        if (into > 0 and after < trail) return .{ .family = family, .into = into, .after = after, .trail = trail };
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
        .fungal_devourer => edges.appendAssumeCapacity(devourer.Pose.of(past, time).edge(devourer.swingSide(past))),
        .fungal_shambler => edges.appendAssumeCapacity(shambler.Pose.of(past, time).edge(shambler.Flail.swinging(past.attackElapsed()))),
        .mimic => {
            const pose = mimic.Pose.of(past, time);
            switch (past.currentMove(mimic.Move)) {
                .reveal, .grab => {},
                .bite => edges.appendAssumeCapacity(pose.jaw()),
                .lash, .backhand => edges.appendAssumeCapacity(pose.edge(pose.side)),
            }
        },
        .quayside_scavenger => edges.appendAssumeCapacity(scavenger.Pose.of(past, time).edge()),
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
        .fungal_oaf, .fungal_ravager => for (brawler.Pose.of(past, time).edges(past.currentMove(brawler.Move)).constSlice()) |edge| edges.appendAssumeCapacity(edge),
        .bandit_lord, .bandit_cutthroat => for (bandit.Pose.of(past, time).swinging(past).constSlice()) |edge| edges.appendAssumeCapacity(edge),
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

pub fn appendFoeSwooshes(g: *const game.Game, visible: []const usize, visibility: []const f32, forward: V, layers: *std.ArrayListUnmanaged(Layer), area: *arena.Arena) void {
    for (visible) |slot| {
        const foe = &g.foes[slot];
        const shown = visibility[slot];
        const motion = &g.foe_trails[slot];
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
            .fungal_devourer => devourer.swipe_tint,
            .fungal_shambler => shambler.swipe_tint,
            .mimic => mimic.swipe_tint,
            .quayside_scavenger => scavenger.swipe_tint,
            .fungal_warden => fungal.swipe_tint,
            .fungal_oaf, .fungal_ravager => brawler.swipe_tint,
            .skeleton_warrior, .pib, .golem, .twinned_centipede, .larva, .bandit_lord, .bandit_cutthroat => trail_glint,
        };
        for (edges[0..count]) |*edge| appendTrail(edge, color, shown * opacity, forward, layers);
    }
}
