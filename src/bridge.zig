const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_placement = @import("placement.zig");
const rl = @import("raylib");
const calc = @import("calc.zig");
const masonry = @import("masonry.zig");
const paper = @import("paper.zig");
const terrain = @import("terrain.zig");
const wardrobe = @import("wardrobe.zig");
const V = rl.Vector3;
const v = V.init;

pub const fall_time: f32 = 0.85;
pub const rebound_time: f32 = 0.24;
const bank_lip: f32 = 0.045;
pub const max_grade: f32 = 0.35;
const deck_taper: f32 = 0.84;
pub const sections = 8;
pub const plank_depth: f32 = 0.105;
pub const max_flex: f32 = 0.1;
const plank_grade: f32 = 0.8;

pub const Planks = struct {
    rope: bool,
    wear: f32,
    start: f32 = 0,
    end: f32 = 1,
    sag: f32 = 0,
    flex: f32 = 0,
    velocity: f32 = 0,

    pub fn bow(p: Planks, t: f32) f32 {
        const x = calc.ramp(t, p.start, p.end) * sections;
        const lo = @floor(x);
        const a = lo / sections;
        const b = (lo + 1) / sections;
        return 4 * std.math.lerp(a * (1 - a), b * (1 - b), x - lo);
    }

    fn advance(p: *Planks, dt: f32) void {
        if (p.velocity == 0 and p.flex == 0) return;
        const rate: f32 = if (p.rope) 11 else 17;
        const damping: f32 = 0.28;
        const speed = p.velocity + rate * p.flex * damping;
        const phase = rate * dt;
        const decay = @exp(-damping * phase);
        const next = (p.flex * @cos(phase) + speed / rate * @sin(phase)) * decay;
        p.velocity = (speed * @cos(phase) - rate * p.flex * @sin(phase)) * decay - damping * rate * next;
        const travel = if (p.start == 0 and p.end == 1) bank_lip * 0.75 else max_flex;
        p.flex = std.math.clamp(next, -travel, travel);
        if (@abs(p.flex) + @abs(p.velocity) < 0.0001) {
            p.flex = 0;
            p.velocity = 0;
        }
    }
};

pub const Hoist = struct {
    broken: [sides.len]?f32 = @splat(null),

    pub const sides = [_]f32{ -1, 1 };
    pub const max_blocks = sides.len + 1;
    pub const post_half: f32 = 0.12;
    pub const post_height: f32 = 1.66;
    pub const ring_height: f32 = 1.06;
    const post_out: f32 = 0.42;
    const post_back: f32 = 0.9;
    const catch_half: f32 = 0.3;
    const catch_low: f32 = 0.42;
    const catch_high: f32 = 0.3;
    const hold_reach: f32 = 2.5;
    const settle_time: f32 = 0.7;
    const give: f32 = 0.05;
    const wobble: f32 = 19;

    pub fn holds(h: Hoist) bool {
        for (h.broken) |age| if (age == null) return true;
        return false;
    }

    fn advance(h: *Hoist, dt: f32) void {
        for (&h.broken) |*age| {
            if (age.*) |*since| since.* = @min(since.* + dt, settle_time);
        }
    }

    fn lean(h: Hoist) f32 {
        var since: f32 = 0;
        for (h.broken) |age| since = @max(since, age orelse 0);
        return give * (1 - @cos(wobble * since) * (1 - calc.ramp(since, 0, settle_time)));
    }
};

pub const Form = union(enum) { trunk, snag, planks: Planks, draw: Hoist };

pub const Progress = struct {
    fall: ?f32 = null,
    broken: [Hoist.sides.len]bool = @splat(false),

    pub fn touched(p: Progress) bool {
        return p.fall != null or std.mem.indexOfScalar(bool, &p.broken, true) != null;
    }
};

pub const profile = [_]rl.Vector2{
    .init(0.63, -1.27), .init(-0.63, -1.27), .init(-1.13, -0.50),
    .init(-1, 0),       .init(1, 0),         .init(1.13, -0.50),
};
const deck_face = 3;
const profile_reach = reach: {
    var far: f32 = 0;
    for (profile) |p| far = @max(far, @sqrt(p.x * p.x + p.y * p.y));
    break :reach far;
};
const perimeter = perimeter: {
    var offsets: [profile.len + 1]f32 = undefined;
    offsets[0] = 0;
    for (0..profile.len) |i| {
        const from = profile[i];
        const to = profile[(i + 1) % profile.len];
        const dx = to.x - from.x;
        const dy = to.y - from.y;
        offsets[i + 1] = offsets[i] + @sqrt(dx * dx + dy * dy);
    }
    break :perimeter offsets;
};

pub const Span = struct {
    id: u32 = map_placement.unplaced_id,
    root: V,
    tip: V,
    turn: masonry.Turn,
    run: f32,
    half_width: f32,
    form: Form,
    sample: [2]u8,
    fitting: wardrobe.Fitting,
    usable: bool = false,
    fall: ?f32 = null,
    rebound: f32 = 0,

    fn parts(span: *const Span) [2]wardrobe.Part {
        return wardrobe.Model.of(if (span.form == .snag) .snag_bridge else .trunk_bridge).parts()[0..2].*;
    }

    pub fn of(p: map_placement.Placement, ground: *const terrain.Ground, fitting: wardrobe.Fitting) Span {
        var span = layout(p, ground, fitting);
        span.usable = span.crosses(ground);
        return span;
    }

    pub fn layout(p: map_placement.Placement, ground: *const terrain.Ground, fitting: wardrobe.Fitting) Span {
        const yaw = masonry.Turn.of(p.yaw);
        const turn: masonry.Turn = if (p.fell_from_far) .{ .c = -yaw.c, .s = -yaw.s } else yaw;
        const half = turn.apply(0, p.shape.w / 2);
        const ax = p.x - half.x;
        const az = p.z - half.y;
        const bx = p.x + half.x;
        const bz = p.z + half.y;
        var prng = std.Random.DefaultPrng.init(p.seed);
        var span = Span{
            .id = p.id,
            .root = v(ax, ground.top(ax, az) + bank_lip, az),
            .tip = v(bx, ground.top(bx, bz) + bank_lip, bz),
            .turn = turn,
            .run = p.shape.w,
            .half_width = p.shape.d / 2,
            .form = switch (p.kind) {
                .trunk_bridge => .trunk,
                .snag_bridge => .snag,
                .rope_bridge, .wood_bridge => .{ .planks = .{ .rope = p.kind == .rope_bridge, .wear = map_placement.percent(p.ricketiness) } },
                .drawbridge => .{ .draw = .{} },
                else => unreachable,
            },
            .sample = .{ prng.random().int(u8), prng.random().int(u8) },
            .fitting = fitting,
        };
        if (span.form == .planks) span.fitBanks(ground);
        return span;
    }

    pub fn variation(s: *const Span) std.Random.DefaultPrng {
        return .init(@as(u64, s.sample[0]) << 8 | s.sample[1]);
    }

    fn bankLimit(s: Span, ground: *const terrain.Ground, steps: usize, far: bool) f32 {
        const bank = if (far) s.tip else s.root;
        for (1..steps) |i| {
            const t = @as(f32, @floatFromInt(if (far) steps - i else i)) / @as(f32, @floatFromInt(steps));
            for ([_]f32{ 0, -1, 1 }) |side| {
                const at = s.deck(s.half_width * side, t);
                if (ground.top(at.x, at.z) + bank_lip >= bank.y) break;
            } else return t;
        }
        return if (far) 1 else 0;
    }

    fn fitBanks(s: *Span, ground: *const terrain.Ground) void {
        if (ground.flat) return;
        const steps = s.sampleSteps();
        const start = s.bankLimit(ground, steps, false);
        const end = s.bankLimit(ground, steps, true);
        if (end <= start or (start == 0 and end == 1)) return;
        const p = &s.form.planks;
        p.start = start;
        p.end = end;
        const length = (end - start) * s.run;
        if (p.rope) p.sag = @min(0.32, length * (0.025 + 0.033 * p.wear), @max(0, (length * plank_grade - @abs(s.root.y - s.tip.y)) / 4));
    }

    fn sampleSteps(s: Span) usize {
        return @intFromFloat(@ceil(s.run / (terrain.cell / 4)));
    }

    pub fn height(s: Span, t: f32) f32 {
        if (s.form != .planks) return std.math.lerp(s.root.y, s.tip.y, t);
        const p = s.form.planks;
        if (t <= p.start) return s.root.y;
        if (t >= p.end) return s.tip.y;
        return std.math.lerp(s.root.y, s.tip.y, calc.ramp(t, p.start, p.end)) - (p.sag + p.flex) * p.bow(t);
    }

    pub fn heightAlong(s: Span, along: f32) f32 {
        return s.height(std.math.clamp(along / s.run, 0, 1));
    }

    fn joint(s: Span, i: usize) f32 {
        if (i == 0) return 0;
        if (i == s.pieces()) return 1;
        const p = s.form.planks;
        return std.math.lerp(p.start, p.end, @as(f32, @floatFromInt(i - 1)) / sections);
    }

    pub fn pieces(s: Span) usize {
        return if (s.form == .planks) sections + 2 else 1;
    }

    pub fn section(s: Span, i: usize) ?struct { f32, f32 } {
        const a = s.joint(i);
        const b = s.joint(i + 1);
        return if (a < b) .{ a, b } else null;
    }

    pub fn deckLine(s: Span, a: f32, b: f32) struct { grade: f32, intercept: f32 } {
        const y = s.height(a);
        const grade = (s.height(b) - y) / ((b - a) * s.run);
        return .{ .grade = grade, .intercept = masonry.floor_y + y - grade * a * s.run };
    }

    pub fn footfall(s: *Span, at: V) void {
        if (s.form != .planks) return;
        const p = s.form.planks;
        if (p.wear == 0 or !s.usable) return;
        const q = s.local(at.x, at.z);
        const t = s.fractionOnDeck(q.x, q.y) orelse return;
        if (@abs(at.y - s.height(t)) > terrain.touch_eps) return;
        const impulse: f32 = if (p.rope) 1.05 else 0.66;
        s.form.planks.velocity = @min(1.35, p.velocity + impulse * p.wear * p.bow(t));
    }

    pub fn local(s: Span, x: f32, z: f32) rl.Vector2 {
        return s.turn.undo(x - s.root.x, z - s.root.z);
    }

    pub fn widthAt(s: Span, t: f32) f32 {
        return switch (s.form) {
            .planks, .draw => s.half_width,
            .trunk, .snag => s.half_width * std.math.lerp(1, deck_taper, t),
        };
    }

    pub fn deck(s: Span, across: f32, t: f32) V {
        const p = s.turn.apply(across, 0);
        const mid = rl.math.vector3Lerp(s.root, s.tip, t);
        return v(mid.x + p.x, s.height(t), mid.z + p.y);
    }

    fn crosses(s: Span, ground: *const terrain.Ground) bool {
        if (s.form == .planks) {
            const p = s.form.planks;
            if (@abs(s.root.y - s.tip.y) > s.run * (p.end - p.start) * plank_grade) return false;
        } else if (ground.flat or @abs(s.root.y - s.tip.y) > s.run * max_grade) return false;
        const bounds = terrain.walkableOf(ground.floor());
        for ([_]V{ s.root, s.tip }) |end| {
            if (!bounds.contains(end.x, end.z) or ground.deepWaterAt(end.x, end.z) or
                !ground.fitsBody(end.x, end.z, end.y - bank_lip)) return false;
        }
        if (s.posts()) |pair| for (pair) |post| {
            if (!bounds.contains(post.x, post.z) or ground.deepWaterAt(post.x, post.z) or
                @abs(ground.top(post.x, post.z) + bank_lip - s.root.y) > terrain.climb) return false;
        };
        var gap = s.form == .planks;
        const steps = s.sampleSteps();
        for (0..steps + 1) |i| {
            const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(steps));
            for ([_]f32{ -1, 0, 1 }) |side| {
                const p = s.deck(side * s.widthAt(t), t);
                const bed = ground.top(p.x, p.z);
                if (bed > p.y + terrain.touch_eps) return false;
                if (side == 0 and (ground.deepWaterAt(p.x, p.z) or p.y - bed > terrain.stride_reach)) gap = true;
            }
        }
        return gap;
    }

    pub fn landed(s: Span) bool {
        return s.form == .planks or (s.fall orelse return false) >= 1;
    }

    pub fn rooted(s: Span) bool {
        return (s.form == .trunk or s.form == .snag) and !s.landed();
    }

    pub fn fell(s: *Span) void {
        if (!s.usable or s.landed() or s.fall != null) return;
        if (s.form == .draw and s.form.draw.holds()) return;
        s.fall = 0;
    }

    pub fn breakChain(s: *Span, side: usize) bool {
        if (!s.chained(side)) return false;
        s.form.draw.broken[side] = 0;
        s.fell();
        return true;
    }

    pub fn chained(s: Span, side: usize) bool {
        return s.form == .draw and s.usable and s.form.draw.broken[side] == null;
    }

    pub fn progress(s: Span) Progress {
        var held = Progress{ .fall = s.fall };
        if (s.form == .draw) for (&held.broken, s.form.draw.broken) |*broken, since| {
            broken.* = since != null;
        };
        return held;
    }

    pub fn restore(s: *Span, saved: Progress) void {
        s.rebound = 0;
        switch (s.form) {
            .planks => |*p| {
                p.flex = 0;
                p.velocity = 0;
                return;
            },
            .draw => |*h| for (&h.broken, saved.broken) |*since, broken| {
                since.* = if (s.usable and broken) Hoist.settle_time else null;
            },
            .trunk, .snag => {},
        }
        s.fall = if (s.usable) saved.fall else null;
    }

    fn postFoot(s: Span, side: usize) V {
        const at = s.turn.apply(Hoist.sides[side] * (s.half_width + Hoist.post_out), -Hoist.post_back);
        return v(s.root.x + at.x, masonry.floor_y + s.root.y - bank_lip, s.root.z + at.y);
    }

    pub fn ring(s: Span, side: usize) V {
        const ahead = s.turn.apply(0, Hoist.post_half + 0.06);
        return s.postFoot(side).add(v(ahead.x, Hoist.ring_height, ahead.y));
    }

    pub fn posts(s: Span) ?[Hoist.sides.len]masonry.Block {
        if (s.form != .draw) return null;
        var boxes: [Hoist.sides.len]masonry.Block = undefined;
        for (&boxes, 0..) |*box, side| {
            const foot = s.postFoot(side);
            box.* = .{ .x = foot.x, .z = foot.z, .w = Hoist.post_half, .d = Hoist.post_half, .bottom = foot.y, .top = foot.y + Hoist.post_height, .turn = s.turn };
        }
        return boxes;
    }

    pub fn ringBox(s: Span, side: usize) masonry.Block {
        const foot = s.postFoot(side);
        const y = foot.y + Hoist.ring_height;
        return .{ .x = foot.x, .z = foot.z, .w = Hoist.catch_half, .d = Hoist.catch_half, .bottom = y - Hoist.catch_low, .top = y + Hoist.catch_high, .turn = s.turn };
    }

    pub fn raisedBox(s: Span) ?masonry.Block {
        if (s.form != .draw) return null;
        const half = plank_depth;
        const middle = s.turn.apply(0, half);
        const bottom = masonry.floor_y + s.root.y - bank_lip;
        return .{ .x = s.root.x + middle.x, .z = s.root.z + middle.y, .w = s.half_width, .d = half, .bottom = bottom, .top = bottom + s.run, .turn = s.turn };
    }

    pub fn advance(s: *Span, dt: f32) bool {
        switch (s.form) {
            .planks => |*p| p.advance(dt),
            .draw => |*h| h.advance(dt),
            .trunk, .snag => {},
        }
        const fall = s.fall orelse return false;
        if (fall == 1) {
            s.rebound = @max(0, s.rebound - dt);
            return false;
        }
        if (terrain.advanceProgress(&s.fall, dt, fall_time) != .arrived) return false;
        s.rebound = @max(0, rebound_time - @max(0, dt - (1 - fall) * fall_time));
        return true;
    }

    pub fn support(s: Span, x: f32, z: f32, feet: f32) ?f32 {
        if (!s.landed() or (s.form == .planks and !s.usable)) return null;
        const p = s.local(x, z);
        const t = s.fractionOnDeck(p.x, p.y) orelse return null;
        const y = s.height(t);
        return if (feet + terrain.climb >= y) y else null;
    }

    pub fn hasPlankDeck(s: Span) bool {
        return s.usable and (s.form == .planks or (s.form == .draw and s.landed()));
    }

    pub fn blocksHead(s: Span, at: V, radius: f32) bool {
        if (!s.hasPlankDeck()) return false;
        const q = s.local(at.x, at.z);
        if (@abs(q.x) > s.half_width + radius or q.y < -radius or q.y > s.run + radius) return false;
        const gap = s.heightAlong(q.y) - at.y;
        return gap > terrain.climb and gap < masonry.body_height + plank_depth;
    }

    pub fn leavingDrawbridge(s: Span, from: V, to: V, radius: f32) bool {
        if (s.form != .draw or !s.blocksHead(from, radius)) return false;
        const a = s.local(from.x, from.z);
        if (s.fractionOnDeck(a.x, a.y) != null) return true;
        const b = s.local(to.x, to.z);
        return (@abs(a.x) > s.half_width and b.x * std.math.sign(a.x) >= @abs(a.x)) or
            (a.y < 0 and b.y <= a.y) or (a.y > s.run and b.y >= a.y);
    }

    pub fn onPlanks(s: Span, at: V) bool {
        if (!s.hasPlankDeck()) return false;
        const deck_y = s.support(at.x, at.z, at.y) orelse return false;
        return @abs(deck_y - at.y) <= terrain.stride_reach;
    }

    pub fn railLimit(s: Span, across: f32, radius: f32) f32 {
        return @max(s.half_width - radius, @abs(across));
    }

    const PlankLeg = struct { range: @import("arena.zig").Interval = .{}, entry: f32, exit: f32 };

    pub fn plankLeg(s: Span, from: rl.Vector2, to: rl.Vector2) ?PlankLeg {
        var leg = PlankLeg{ .entry = from.x, .exit = to.x };
        if (!leg.range.slab(from.y, to.y, 0, s.run) or leg.range.low == leg.range.high) return null;
        leg.entry = std.math.lerp(from.x, to.x, leg.range.low);
        leg.exit = std.math.lerp(from.x, to.x, leg.range.high);
        return leg;
    }

    pub fn slideAlongRail(s: Span, from: V, target: *V, radius: f32) void {
        if (s.form != .planks or !s.usable) return;
        const q = s.local(target.x, target.z);
        const start = s.local(from.x, from.z);
        if (@min(start.y, q.y) >= s.run or @max(start.y, q.y) <= 0) return;
        const leg = s.plankLeg(start, q) orelse return;
        const inside_rail = @abs(leg.entry) <= s.half_width;
        if ((leg.range.low > 0 or leg.range.high < 1) and inside_rail == (@abs(leg.exit) <= s.half_width)) return;
        const across = if (inside_rail) inside: {
            const limit = s.railLimit(leg.entry, radius);
            if (@abs(q.x) <= limit) return;
            break :inside std.math.sign(q.x) * limit;
        } else outside: {
            const limit = @min(s.half_width + radius, @abs(leg.entry));
            const side = std.math.sign(leg.entry);
            if (side * q.x >= limit) return;
            break :outside side * limit;
        };
        if (@abs(s.heightAlong(start.y) - from.y) > terrain.stride_reach) return;
        const at = s.deck(across, q.y / s.run);
        target.x = at.x;
        target.z = at.z;
    }

    pub fn slideAlongEdge(s: Span, target: V) V {
        const inset = 0.0001;
        const side = std.math.sign(s.local(target.x, target.z).x);
        const a = s.deck(side * (s.widthAt(0) - inset), 0);
        const b = s.deck(side * (s.widthAt(1) - inset), 1);
        const edge = calc.closestPointXZ(a, b, target, inset / s.run, 1 - inset / s.run);
        return v(edge.x, target.y, edge.z);
    }

    fn fractionOnDeck(s: Span, across: f32, along: f32) ?f32 {
        if (along < 0 or along > s.run) return null;
        const t = along / s.run;
        return if (@abs(across) > s.widthAt(t)) null else t;
    }

    pub fn trunkCenter(s: Span) V {
        const center = s.turn.apply(0, s.half_width * 0.66);
        return v(s.root.x + center.x, s.root.y - bank_lip, s.root.z + center.y);
    }

    pub fn collisionReach(s: Span) f32 {
        const swing = if (s.form == .planks or s.fall != null) s.run + @abs(s.tip.y - s.root.y) else 0;
        return swing + s.half_width * profile_reach;
    }

    pub fn sweep(s: Span) f32 {
        const pad = @abs(s.tip.y - s.root.y) + 2 * s.half_width;
        return if (s.form == .draw) pad + Hoist.post_back else pad;
    }

    pub fn collisionPose(s: Span) Pose {
        var physical = s;
        physical.rebound = 0;
        return Pose.of(physical, if (s.form == .planks) 1 else s.fall orelse 0);
    }

    pub fn deckHit(s: Span, ray: rl.Ray) ?V {
        const origin = s.local(ray.position.x, ray.position.z);
        const dir = s.turn.undo(ray.direction.x, ray.direction.z);
        var nearest = std.math.inf(f32);
        var hit: ?V = null;
        for (0..s.pieces()) |i| {
            const a, const b = s.section(i) orelse continue;
            const line = s.deckLine(a, b);
            const slope = ray.direction.y - line.grade * dir.y;
            if (@abs(slope) < terrain.touch_eps) continue;
            const distance = (line.intercept + line.grade * origin.y - ray.position.y) / slope;
            if (distance < 0 or distance >= nearest) continue;
            const along = origin.y + dir.y * distance;
            const across = origin.x + dir.x * distance;
            const t = s.fractionOnDeck(across, along) orelse continue;
            if (t < a - terrain.touch_eps or t > b + terrain.touch_eps) continue;
            nearest = distance;
            hit = s.deck(across, t);
        }
        return hit;
    }
};

pub const Pose = struct {
    span: Span,
    axis: V,
    up: V,
    length: f32,
    opacity: [sections + 1]u8 = @splat(255),

    pub fn of(s: Span, progress: f32) Pose {
        const dy = s.tip.y - s.root.y;
        const angle = std.math.atan2(dy, s.run);
        const hop = if (progress >= 1 and s.rebound > 0)
            @min(0.16, s.half_width * 0.26) * calc.arch(1 - s.rebound / rebound_time)
        else
            0;
        const lean = if (s.form == .draw) s.form.draw.lean() else 0;
        const upright = progress == 0 and lean == 0;
        const turn = std.math.lerp(@as(f32, std.math.pi) / 2 - lean, angle, progress * progress) + std.math.atan2(hop, s.run);
        const c: f32 = if (upright) 0 else @cos(turn);
        const h: f32 = if (upright) 1 else @sin(turn);
        const forward = s.turn.forward();
        return .{
            .span = s,
            .axis = v(forward.x * c, h, forward.y * c),
            .up = v(-forward.x * h, c, -forward.y * h),
            .length = @sqrt(s.run * s.run + dy * dy),
        };
    }

    pub fn hold(p: Pose, side: usize) V {
        const along = @min(p.length * 0.8, Hoist.hold_reach);
        return p.point(Hoist.sides[side] * (p.span.half_width + 0.07), -plank_depth / 2, along / p.length);
    }

    pub fn point(p: Pose, x: f32, y: f32, t: f32) V {
        const root = p.span.root;
        const across = p.span.turn.apply(x, 0);
        return v(
            root.x + across.x + p.up.x * y + p.axis.x * p.length * t,
            masonry.floor_y + root.y + p.up.y * y + p.axis.y * p.length * t,
            root.z + across.y + p.up.z * y + p.axis.z * p.length * t,
        );
    }

    pub fn local(p: Pose, at: V) V {
        const delta = at.subtract(p.point(0, 0, 0));
        return v(
            p.span.turn.undo(delta.x, delta.z).x,
            rl.math.vector3DotProduct(delta, p.up),
            rl.math.vector3DotProduct(delta, p.axis),
        );
    }

    pub fn sightPoint(p: Pose, i: usize) V {
        const t = fraction(i);
        if (p.span.form == .planks) return p.span.deck(0, t);
        const at = p.point(0, 0, t);
        return v(at.x, at.y - masonry.floor_y, at.z);
    }

    fn fraction(i: usize) f32 {
        return @as(f32, @floatFromInt(i)) / sections;
    }

    const SurfacePoint = struct { pos: V, pattern: rl.Vector2, alpha: u8 };

    const Ring = struct {
        points: [profile.len]V,
        width: f32,
        along: f32,
        alpha: u8,

        fn side(r: Ring, i: usize, split: bool) SurfacePoint {
            const corner = i % profile.len;
            const across = if (split) profile[corner].x else perimeter[i];
            return .{ .pos = r.points[corner], .pattern = .init(across * r.width, r.along), .alpha = r.alpha };
        }

        fn cap(r: Ring, i: usize) SurfacePoint {
            const rest = profile[i];
            return .{ .pos = r.points[i], .pattern = .init(rest.x * r.width, rest.y * r.width), .alpha = r.alpha };
        }
    };

    fn ring(p: Pose, i: usize) Ring {
        const t = fraction(i);
        const width = p.span.widthAt(t);
        var points: [profile.len]V = undefined;
        for (&points, profile) |*at, rest| at.* = p.point(rest.x * width, rest.y * width, t);
        return .{ .points = points, .width = width, .along = p.length * t, .alpha = p.opacity[i] };
    }

    fn tri(p: *const Pose, mesh: *paper.Mesh, uv: rl.Vector2, color: rl.Color, a: SurfacePoint, b: SurfacePoint, c: SurfacePoint) void {
        mesh.pen = color;
        for ([_]SurfacePoint{ a, b, c }) |point_at| {
            mesh.pen.a = if (p.span.landed()) 255 else point_at.alpha;
            mesh.patternedVertex(uv, point_at.pos, point_at.pattern, point_at.alpha);
        }
    }

    pub fn append(p: Pose, mesh: *paper.Mesh) void {
        switch (p.span.form) {
            .planks => return @import("bridge_art.zig").append(p, mesh),
            .draw => return @import("drawbridge_art.zig").append(p, mesh),
            .trunk, .snag => {},
        }
        const part, const rings = p.span.parts();
        const bark = p.span.fitting.sampledUV(part, p.span.sample);
        const endwood = p.span.fitting.sampledUV(rings, p.span.sample);
        const bark_color = part.color();
        const heartwood = rings.color();
        var a = p.ring(0);
        for (0..sections) |i| {
            const b = p.ring(i + 1);
            if (p.span.landed() or a.alpha != 0 or b.alpha != 0) for (0..profile.len) |j| {
                const k = j + 1;
                const split = j == deck_face and p.span.form == .snag;
                const uv = if (split) endwood else bark;
                const color = if (split) heartwood else bark_color;
                p.tri(mesh, uv, color, a.side(j, split), b.side(j, split), a.side(k, split));
                p.tri(mesh, uv, color, a.side(k, split), b.side(j, split), b.side(k, split));
            };
            a = b;
        }
        for ([_]usize{ 0, sections }) |end| {
            const r = p.ring(end);
            if (r.alpha == 0 and !p.span.landed()) continue;
            for (1..profile.len - 1) |i| {
                if (end == 0) {
                    p.tri(mesh, endwood, heartwood, r.cap(0), r.cap(i), r.cap(i + 1));
                } else p.tri(mesh, endwood, heartwood, r.cap(0), r.cap(i + 1), r.cap(i));
            }
        }
        if (p.span.form == .snag and (p.span.landed() or p.opacity[sections / 2] != 0)) {
            const alpha = p.opacity[sections / 2];
            const w = p.span.half_width;
            const side: f32 = if (p.span.sample[0] % 2 == 0) -1 else 1;
            const base = p.knot(side * w * 0.8, -w * 0.35, 0.46, alpha);
            const low = p.knot(side * w * 0.8, -w * 0.85, 0.5, alpha);
            const back = p.knot(side * w * 0.55, -w * 0.62, 0.58, alpha);
            const stub = p.knot(side * w * 1.75, -w * 0.24, 0.62, alpha);
            p.tri(mesh, bark, bark_color, base, low, stub);
            p.tri(mesh, bark, bark_color, low, back, stub);
            p.tri(mesh, bark, bark_color, back, base, stub);
        }
    }

    fn knot(p: Pose, x: f32, y: f32, t: f32, alpha: u8) SurfacePoint {
        return .{ .pos = p.point(x, y, t), .pattern = .init(x + y, p.length * t), .alpha = alpha };
    }
};

test "plank bridge picking, sway and headroom follow the deck across both pitches" {
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    var map = try map_bundle.loadBundled(map_bundle.plank_bridges_fixture);
    defer map.deinit();
    ground.buildSurface(&map);
    for ([_]f32{ 90, 270, 96 }) |yaw| for ([_]map_placement.Kind{ .rope_bridge, .wood_bridge }) |kind| {
        var placement = map.placements.items[1];
        placement.kind = kind;
        placement.yaw = yaw;
        placement.ricketiness = 100;
        var s = Span.of(placement, ground, .{});
        try std.testing.expect(s.usable);
        try std.testing.expectEqual(s.widthAt(0), s.widthAt(1));
        const center = s.deck(0, 0.5);
        const below = center.subtract(v(0, 2.4, 0));
        try std.testing.expect(!s.blocksHead(below, terrain.actor_radius));
        try std.testing.expect(s.blocksHead(center.subtract(v(0, 1.5, 0)), terrain.actor_radius));
        s.footfall(below);
        try std.testing.expect(!s.advance(0.1));
        try std.testing.expectEqual(center, s.deck(0, 0.5));
        s.footfall(center);
        try std.testing.expect(!s.advance(0.1));
        try std.testing.expect(s.height(0.5) < center.y - 0.02);
        try std.testing.expectEqual(s.root.y, s.height(0));
        try std.testing.expectEqual(s.tip.y, s.height(1));
        for ([_]f32{ 0.04, 0.3, 0.5, 0.77, 0.98 }) |t| {
            const at = s.deck(0.18, t);
            const hit = s.deckHit(.{ .position = at.add(v(0, 12, 0)), .direction = v(0, -1, 0) }) orelse return error.MissedPlanks;
            try std.testing.expect(hit.subtract(at).length() < 0.0001);
            try std.testing.expectApproxEqAbs(at.y, s.support(at.x, at.z, at.y).?, 0.0001);
        }
        try std.testing.expect(!s.advance(5));
        try std.testing.expectEqual(center, s.deck(0, 0.5));
    };
}

test "plank bridges stay above a full pond and refuse submerged or steep landings" {
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    ground.buildSurface(&map);
    for ([_]map_placement.Kind{ .rope_bridge, .wood_bridge }) |kind| {
        var placement = map.placements.items[0];
        placement.kind = kind;
        placement.ricketiness = 100;
        var s = Span.of(placement, ground, .{});
        try std.testing.expect(s.usable);
        s.footfall(s.deck(0, 0.5));
        _ = s.advance(0.1);
        try std.testing.expect(s.height(0.5) > ground.top(placement.x, placement.z));
        placement.shape.w = 3;
        try std.testing.expect(!Span.of(placement, ground, .{}).usable);
    }
    terrain.paint(&map, 3, 6, -4, -1, 3);
    ground.buildSurface(&map);
    var placement = map.placements.items[0];
    placement.kind = .wood_bridge;
    try std.testing.expect(!Span.of(placement, ground, .{}).usable);
}

test "plank bridge meshes scale by adding boards and carry shadow fades at either size limit" {
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    ground.buildSurface(&.{});
    for ([_]map_placement.Kind{ .wood_bridge, .rope_bridge }) |kind| {
        var count: usize = 0;
        for (map_placement.limits(kind, .w).?, map_placement.limits(kind, .d).?) |length, width| {
            const placement = map_placement.Placement{ .kind = kind, .x = 0, .z = 0, .shape = .{ .w = length, .d = width } };
            var s = Span.of(placement, ground, .{});
            const at = s.deck(0, 0.5);
            s.footfall(at);
            _ = s.advance(0.1);
            try std.testing.expectEqual(at, s.deck(0, 0.5));
            var pose = Pose.of(s, 1);
            pose.opacity = @splat(127);
            var mesh = paper.Mesh{};
            defer mesh.deinit();
            pose.append(&mesh);
            try std.testing.expect(mesh.vertices.items.len > count * 5);
            const caps = mesh.vertices.items[24..36];
            for (caps, 0..) |a, i| {
                for (caps[i + 1 ..]) |b| {
                    if (std.meta.eql(a.p, b.p)) try std.testing.expectEqual(a.anchor, b.anchor);
                }
            }
            count = mesh.vertices.items.len;
            var seen = std.EnumSet(wardrobe.Part).initEmpty();
            for (mesh.vertices.items) |vertex| {
                try std.testing.expect(std.math.isFinite(vertex.p.length()));
                try std.testing.expectEqual(paper.material_anchor_offset + calc.fromByte(127), vertex.anchor[2]);
                for (wardrobe.Model.of(kind).parts()) |part| {
                    if (wardrobe.bandAt(vertex.uv.x) == part.band()) seen.insert(part);
                }
            }
            try std.testing.expectEqual(@as(usize, 2), seen.count());
        }
    }
}

test "collision reach encloses the trunk through a fall in either direction" {
    for ([_]f32{ -33, 67, 90 }) |yaw| {
        const turn = masonry.Turn.of(yaw);
        const root = v(5, 0, 7);
        const run = 4;
        const end = turn.apply(0, run);
        for ([_]f32{ -1, 0, 1 }) |rise| {
            var span = Span{ .root = root, .tip = v(root.x + end.x, rise, root.z + end.y), .turn = turn, .run = run, .half_width = 0.5, .form = .trunk, .sample = .{ 0, 0 }, .fitting = .{} };
            for (0..11) |i| {
                const progress = @as(f32, @floatFromInt(i)) / 10;
                span.fall = if (i == 0) null else progress;
                const pose = Pose.of(span, progress);
                for ([_]f32{ 0, 1 }) |t| for (profile) |corner| {
                    const width = span.widthAt(t);
                    const p = pose.point(corner.x * width, corner.y * width, t);
                    try std.testing.expect(calc.distXZ(root, p) <= span.collisionReach() + 0.000001);
                };
            }
        }
    }
}

test "bridge shadow coverage follows each visible span section" {
    const span = Span{
        .root = v(0, 0, 0),
        .tip = v(0, 0, 4),
        .turn = .of(0),
        .run = 4,
        .half_width = 0.5,
        .form = .snag,
        .sample = wardrobe.neutral_sample,
        .fitting = .{},
    };
    var pose = Pose.of(span, 1);
    pose.opacity[0] = 0;
    pose.opacity[1] = 127;
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    pose.append(&mesh);

    try std.testing.expectEqual(@as(u8, 0), mesh.vertices.items[0].c.a);
    try std.testing.expectEqual(@as(u8, 127), mesh.vertices.items[1].c.a);
    for (mesh.vertices.items) |vertex| try std.testing.expectEqual(paper.material_anchor_offset + calc.fromByte(vertex.c.a), vertex.anchor[2]);
}

test "a landed trunk rebounds from its pivot and settles on its original deck" {
    var span = Span{
        .root = v(0, 0, 0),
        .tip = v(0, 0.3, 4),
        .turn = .of(0),
        .run = 4,
        .half_width = 0.5,
        .form = .trunk,
        .sample = .{ 0, 0 },
        .fitting = .{},
        .fall = 0,
    };
    const settled = Pose.of(span, 1);
    try std.testing.expect(!span.advance(fall_time * 0.5));
    try std.testing.expect(!span.landed());
    try std.testing.expect(span.advance(fall_time * 0.5));
    try std.testing.expectEqual(settled.point(0, 0, 1), Pose.of(span, 1).point(0, 0, 1));
    try std.testing.expect(!span.advance(rebound_time * 0.5));
    const hop = Pose.of(span, 1);
    try std.testing.expectEqual(settled.point(0, 0, 0), hop.point(0, 0, 0));
    const rise = hop.point(0, 0, 1).y - settled.point(0, 0, 1).y;
    try std.testing.expect(rise > 0.06 and rise < 0.17);
    try std.testing.expectEqual(span.tip.y, span.support(span.tip.x, span.tip.z, span.tip.y).?);
    try std.testing.expect(!span.advance(rebound_time * 0.5));
    try std.testing.expectEqual(settled.point(0, 0, 1), Pose.of(span, 1).point(0, 0, 1));
}

test "bridge textures keep their material and surface coordinates through felling" {
    for ([_]map_placement.Kind{ .trunk_bridge, .snag_bridge }) |kind| {
        const snag = kind == .snag_bridge;
        const outer, const rings = wardrobe.Model.of(kind).parts()[0..2].*;
        var placement = map_placement.Placement{ .kind = kind, .x = 0, .z = 0 };
        placement.tailoring.at(outer).set.insert(.red);
        placement.tailoring.at(rings).set.insert(.pattern);
        var cuts = wardrobe.Cuts{};
        try cuts.sync(&.{placement});
        const fit = cuts.fitting(placement);
        const span = Span{
            .root = v(-7, 0.5, 4),
            .tip = v(-7, 1.5, 52),
            .turn = .of(0),
            .run = 48,
            .half_width = 3,
            .form = if (snag) .snag else .trunk,
            .sample = .{ 18, 207 },
            .fitting = fit,
        };
        var standing = paper.Mesh{};
        defer standing.deinit();
        Pose.of(span, 0).append(&standing);
        var moving = paper.Mesh{};
        defer moving.deinit();
        const wood_band = fit.band(outer);
        const ring_band = fit.band(rings);
        try std.testing.expect(wood_band != outer.band() and ring_band != rings.band());
        for ([_]f32{ 0.23, 0.6, 1 }) |progress| {
            Pose.of(span, progress).append(moving.start());
            const a = standing.vertices.items;
            const b = moving.vertices.items;
            try std.testing.expect(a.len > 0 and a.len == b.len);
            var cut_faces: usize = 0;
            var changed = false;
            for (a, b) |rest, posed| {
                try std.testing.expectEqual(rest.anchor, posed.anchor);
                try std.testing.expectEqual(rest.uv, posed.uv);
                changed = changed or !std.meta.eql(rest.p, posed.p);
                const band = wardrobe.bandAt(rest.uv.x);
                try std.testing.expect(band == wood_band or band == ring_band);
                if (band == ring_band) cut_faces += 1;
            }
            try std.testing.expect(changed);
            try std.testing.expectEqual(@as(usize, 2 * (profile.len - 2) * 3) + if (snag) @as(usize, 6 * sections) else 0, cut_faces);
            try std.testing.expect(standing.vertices.items[0].anchor[0] != standing.vertices.items[2].anchor[0]);
            try std.testing.expect(standing.vertices.items[0].anchor[1] != standing.vertices.items[1].anchor[1]);
        }
    }
}

test "the felling flag reverses both banks even for a large finite yaw" {
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    ground.buildSurface(&.{});
    var p = map_placement.Placement{ .kind = .trunk_bridge, .x = 1, .z = 2, .yaw = 1e20, .shape = .{ .w = 3, .d = 1 } };
    try std.testing.expect(map_placement.accepted(p));
    const first = Span.layout(p, ground, .{});
    p.fell_from_far = true;
    const reversed = Span.layout(p, ground, .{});
    try std.testing.expectEqual(first.root, reversed.tip);
    try std.testing.expectEqual(first.tip, reversed.root);
}
