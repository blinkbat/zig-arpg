const std = @import("std");
const rl = @import("raylib");
const arena_layout = @import("arena_layout.zig");
const masonry = @import("masonry.zig");
const arena_props = @import("arena_props.zig");
const wood = @import("trunks.zig");
const terrain = @import("terrain.zig");
const arena_bits = @import("arena_bits.zig");
const bridge = @import("bridge.zig");
const calc = @import("calc.zig");
const nav = @import("arena_navigation.zig");

const Block = masonry.Block;
const Gate = arena_props.Gate;
const Layout = arena_layout.Layout;
const Stance = arena_props.Stance;
const Tree = wood.Tree;
const V = rl.Vector3;
const actor_radius = terrain.actor_radius;
const distSquaredXZ = calc.distSquaredXZ;
const distXZ = calc.distXZ;
const lengthXZ = calc.lengthXZ;
const touch_eps = terrain.touch_eps;
const v = V.init;

pub fn treeContact(p: V, tree: Tree, radius: f32) V {
    const r = tree.footRadius();
    if (@abs(p.x - tree.x) >= r + radius or @abs(p.z - tree.z) >= r + radius) return p;
    var foot: [wood.rim.len]terrain.Point = undefined;
    // Reverse the rim for polygonContact's clockwise winding, preserving its first edge.
    for (&foot, 0..) |*q, i| {
        const corner = tree.rimPoint(wood.rim.len - i);
        q.* = .{ corner.x, corner.z };
    }
    var out = p;
    _ = terrain.polygonContact(&out.x, &out.z, radius, &foot);
    return out;
}

pub fn pushFromBox(p: *V, box: Block, radius: f32) bool {
    if (!box.near(p.x, p.z, radius)) return false;
    const local = box.local(p.x, p.z);
    var x = local.x;
    var z = local.y;
    if (!terrain.pushOut(&x, &z, radius, .{ .x0 = -box.w, .x1 = box.w, .z0 = -box.d, .z1 = box.d })) return false;
    const back = box.world(x, z);
    p.x = back.x;
    p.z = back.y;
    return true;
}

pub fn pushFromOverhead(c: *const Layout, p: *V, feet: f32, radius: f32, passage: ?usize) bool {
    var pushed = false;
    // Requery after each push because the body's neighbors can change.
    var gates = c.gatesNear(p.*, p.*, radius);
    while (gates.next()) |i| {
        const gate = &c.gates.constSlice()[i];
        const box = (if (passage == i) gate.lintel() else gate.overhead()) orelse continue;
        if (!Gate.spansBody(box, feet) or !pushFromBox(p, box, radius)) continue;
        pushed = true;
        gates = c.gatesNear(p.*, p.*, radius);
        gates.skipBelow(i + 1);
    }
    if (c.uneven_ruins.masks.items.len == 0) return pushed;
    var ruins = c.ruinsNear(p.*, p.*, radius);
    while (ruins.next()) |i| {
        if (!c.uneven_ruins.isSet(i)) continue;
        const ruin = &c.ruins.constSlice()[i];
        if (!ruin.bounds.near(p.x, p.z, radius)) continue;
        var moved = false;
        for (0..ruin.fabric.count) |index| {
            const box = ruin.bodyBox(index, feet) orelse continue;
            if (pushFromBox(p, box, radius)) moved = true;
        }
        if (!moved) continue;
        pushed = true;
        ruins = c.ruinsNear(p.*, p.*, radius);
        ruins.skipBelow(i + 1);
    }
    return pushed;
}

pub const Supported = struct { pos: V, deck: ?f32 };

pub fn avoidProps(c: *const Layout, ground: *const terrain.Ground, point: V, from: V, radius: f32) ?Supported {
    var p = point;
    var corrected = false;
    var bridges = c.bridgesNear(from, p, radius);
    while (bridges.next()) |i| {
        const span = &c.bridges.constSlice()[i];
        const before = p;
        if (span.blocksHead(v(p.x, from.y, p.z), radius) and !span.leavingDrawbridge(from, p, radius)) return null;
        span.slideAlongRail(from, &p, radius);
        if (span.rooted()) {
            const center = span.trunkCenter();
            if (terrain.pushFrom(&p.x, &p.z, center.x, center.z, radius + span.half_width)) corrected = true;
        }
        if (p.x == before.x and p.z == before.z) continue;
        bridges = c.bridgesNear(from, p, radius);
        bridges.skipBelow(i + 1);
    }
    var deck = bridgeSupport(c, p, from.y);
    var braziers = c.braziersNear(p, radius);
    while (braziers.next()) |i| {
        const b = &c.braziers.constSlice()[i];
        var clear = p;
        if (!terrain.pushFrom(&clear.x, &clear.z, b.contact.x, b.contact.z, radius + b.radius)) continue;
        if (!b.blocksWalk(.{ .deck = deck, .on = .{ .ground = ground, .at = from } })) continue;
        p = clear;
        corrected = true;
        deck = bridgeSupport(c, p, from.y);
        if (braziers.all == null) {
            braziers = c.braziersNear(p, radius);
            braziers.skipBelow(i + 1);
        }
    }
    // Requery after each push because the body's neighbors can change.
    var trees = c.treesNear(p, p, radius);
    while (trees.next()) |i| {
        if (arena_bits.isSet(&c.buried_trunks, i)) continue;
        const contact = treeContact(p, c.trees.constSlice()[i], radius);
        if (p.x == contact.x and p.z == contact.z) continue;
        corrected = true;
        p = contact;
        deck = bridgeSupport(c, p, from.y);
        trees = c.treesNear(p, p, radius);
        trees.skipBelow(i + 1);
    }
    if (pushFromOverhead(c, &p, deck orelse from.y, radius, null)) {
        corrected = true;
        deck = bridgeSupport(c, p, from.y);
    }
    var blocks = c.blocksNear(p, p, radius);
    while (blocks.next()) |i| {
        if (arena_bits.isSet(&c.uneven_ruin_blocks, i)) continue;
        const box = c.blocks.constSlice()[i];
        var clear = p;
        if (!pushFromBox(&clear, box, radius)) continue;
        if (!(Stance{ .deck = deck, .on = .{ .ground = ground, .at = from } }).meets(box.top, box.x, box.z)) continue;
        p = clear;
        deck = bridgeSupport(c, p, from.y);
        corrected = true;
        blocks = c.blocksNear(p, p, radius);
        blocks.skipBelow(i + 1);
    }
    if (corrected and !clearOfPropsAbove(c, ground, v(p.x, from.y, p.z), deck, radius)) return null;
    return .{ .pos = p, .deck = deck };
}

pub fn clearOfProps(c: *const Layout, ground: *const terrain.Ground, p: V) bool {
    return clearOfPropsAbove(c, ground, p, null, actor_radius);
}

pub fn closeLadders(ground: *terrain.Ground, layout: *const Layout) bool {
    return ground.closeLadders(layout, clearOfProps);
}

pub fn fitsIn(c: *const Layout, ground: *const terrain.Ground, p: V, radius: f32, passage: ?usize) bool {
    if (!c.floor.inset(radius).contains(p.x, p.z)) return false;
    return fitsWithDeck(c, ground, p, bridgeSupport(c, p, p.y), radius, passage);
}

fn fitsWithDeck(c: *const Layout, ground: *const terrain.Ground, p: V, deck: ?f32, radius: f32, passage: ?usize) bool {
    if (deck) |y| {
        if (!ground.clearsAboveWithRadius(p.x, p.z, y, radius)) return false;
    } else if (!ground.fitsBodyWithRadius(p.x, p.z, p.y, radius)) return false;
    return clearForBody(c, ground, p, deck, radius, .{ .passage = passage });
}

pub fn startNear(c: *const Layout, ground: *const terrain.Ground, target: V) ?V {
    return startIn(c, ground, target) orelse nearestGroundIn(c, ground, target);
}

pub fn nearestGroundIn(c: *const Layout, ground: *const terrain.Ground, target: V) ?V {
    return nearestWhere(c, ground, target, {}, null);
}

pub fn nearestWhere(c: *const Layout, ground: *const terrain.Ground, target: V, context: anytype, comptime allow: ?fn (@TypeOf(context), V) bool) ?V {
    const bounds = ground.floorWindow();
    var radius: f32 = 4 * terrain.cell;
    while (true) : (radius *= 2) {
        const nearby = if (std.math.isInf(radius)) bounds else terrain.Window.around(target.x, target.z, radius, radius).clip(bounds);
        const full = std.meta.eql(nearby, bounds);
        const limit = if (full) std.math.inf(f32) else radius * radius;
        if (nearestInWindow(c, ground, target, nearby, limit, context, allow)) |p| return p;
        if (full) return null;
    }
}

pub fn nearestInWindow(c: *const Layout, ground: *const terrain.Ground, target: V, window: terrain.Window, limit: f32, context: anytype, comptime allow: ?fn (@TypeOf(context), V) bool) ?V {
    var cells = window.cells();
    var best: ?V = null;
    var distance = limit;
    while (cells.next()) |index| {
        const x, const z = terrain.center(index);
        const d = distSquaredXZ(v(x, 0, z), target);
        if (d >= distance) continue;
        const pos = groundLanding(c, ground, x, z, if (allow != null) target.y else null) orelse continue;
        if (allow) |accept| if (!accept(context, pos)) continue;
        best = pos;
        distance = d;
    }
    return best;
}

pub fn clearOfPropsAbove(c: *const Layout, ground: *const terrain.Ground, p: V, deck: ?f32, radius: f32) bool {
    return clearForBody(c, ground, p, deck, radius, .{});
}

fn clearForBody(c: *const Layout, ground: *const terrain.Ground, p: V, deck: ?f32, radius: f32, options: struct { passage: ?usize = null, dropping: bool = false }) bool {
    if (!nav.clearWalkAbove(c, p, p, .{ .deck = deck, .on = .{ .ground = ground, .at = p } }, radius)) return false;
    var at = p;
    const feet = deck orelse p.y;
    if (pushFromOverhead(c, &at, feet, radius - touch_eps, options.passage)) return false;
    var bridges = c.bridgesNear(p, p, radius);
    while (bridges.next()) |i| {
        const span = &c.bridges.constSlice()[i];
        if (span.blocksHead(p, if (options.dropping and span.form == .draw) 0 else radius - touch_eps)) return false;
        if (!span.rooted()) continue;
        const limit = radius + span.half_width - touch_eps;
        if (distSquaredXZ(p, span.trunkCenter()) < limit * limit) return false;
    }
    var trees = c.treesNear(p, p, radius);
    while (trees.next()) |i| {
        if (!arena_bits.isSet(&c.buried_trunks, i) and distSquaredXZ(treeContact(p, c.trees.constSlice()[i], radius), p) > touch_eps * touch_eps) return false;
    }
    return true;
}

pub fn startIn(c: *const Layout, ground: *const terrain.Ground, target: V) ?V {
    if (c.walkable().contains(target.x, target.z)) {
        if (bridgeSupport(c, target, target.y)) |deck| {
            const p = v(target.x, deck, target.z);
            var bridges = c.bridgesNear(target, target, 0);
            const tolerance = while (bridges.next()) |i| {
                const span = &c.bridges.constSlice()[i];
                if (span.form == .planks and span.support(p.x, p.z, target.y) == deck) break bridge.max_flex + touch_eps;
            } else touch_eps;
            if (@abs(deck - target.y) <= tolerance and fitsWithDeck(c, ground, p, deck, actor_radius, null)) return p;
        }
    }
    var x = target.x;
    var z = target.z;
    c.walkable().clamp(&x, &z);
    const start = v(x, ground.rise(x, z), z);
    const p = moveStep(c, ground, start, start, actor_radius);
    return groundLanding(c, ground, p.x, p.z, null);
}

fn groundLanding(c: *const Layout, ground: *const terrain.Ground, x: f32, z: f32, height: ?f32) ?V {
    if (!c.walkable().contains(x, z)) return null;
    var p = v(x, ground.rise(x, z), z);
    const deck = bridgeSupport(c, p, @max(p.y, height orelse p.y));
    if (deck) |y| p.y = @max(p.y, y);
    return if (fitsWithDeck(c, ground, p, deck, actor_radius, null)) p else null;
}

pub fn displaced(a: V, b: V) bool {
    return @abs(a.x - b.x) + @abs(a.z - b.z) > touch_eps;
}

pub fn moveStep(c: *const Layout, ground: *const terrain.Ground, from: V, next: V, radius: f32) V {
    if (settledStep(c, ground, from, next, radius)) |settled| return settled;
    const reach = distXZ(from, next) + touch_eps;
    for ([_]V{ v(next.x, next.y, from.z), v(from.x, next.y, next.z) }) |along| {
        const settled = settledStep(c, ground, from, along, radius) orelse continue;
        if (distXZ(from, settled) <= reach) return settled;
    }
    return from;
}

pub fn settledStep(c: *const Layout, ground: *const terrain.Ground, from: V, next: V, radius: f32) ?V {
    const step = slide(c, ground, from, next, radius) orelse Supported{ .pos = from, .deck = bridgeSupport(c, from, from.y) };
    if (step.deck != null) return step.pos;
    return landing(c, ground, from, step.pos, radius);
}

pub fn bridgeSupport(c: *const Layout, p: V, height: f32) ?f32 {
    if (c.bridges.len == 0) return null;
    const Highest = struct {
        layout: *const Layout,
        at: V,
        height: f32,
        support: ?f32 = null,

        fn meet(highest: *@This(), i: usize) bool {
            const y = highest.layout.bridges.constSlice()[i].support(highest.at.x, highest.at.z, highest.height) orelse return false;
            highest.support = if (highest.support) |other| @max(other, y) else y;
            return false;
        }
    };
    var highest = Highest{ .layout = c, .at = p, .height = height };
    _ = c.bridge_cells.anyNear(.spanning(p, p), 0, c.bridges.len, &highest, Highest.meet);
    return highest.support;
}

pub fn landing(c: *const Layout, ground: *const terrain.Ground, from: V, p: V, radius: f32) ?V {
    const land = ground.rise(p.x, p.z);
    if (land >= from.y or ground.fitsBodyWithRadius(p.x, p.z, land, radius)) {
        if (land != from.y and !clearForBody(c, ground, v(p.x, land, p.z), null, radius, .{ .dropping = land < from.y })) return null;
        return p;
    }
    var q = p;
    if (!ground.push(&q.x, &q.z, radius, land + terrain.climb)) return null;
    c.floor.inset(radius).clamp(&q.x, &q.z);
    const settled = ground.rise(q.x, q.z);
    if (@abs(settled - land) > terrain.stride_reach) return null;
    if (!ground.fitsBodyWithRadius(q.x, q.z, settled, radius)) return null;
    if (!clearOfPropsAbove(c, ground, v(q.x, settled, q.z), null, radius)) return null;
    return q;
}

pub fn slide(c: *const Layout, ground: *const terrain.Ground, from: V, next: V, radius: f32) ?Supported {
    var support = avoidProps(c, ground, next, from, radius) orelse return null;
    var p = support.pos;
    const walkable = c.floor.inset(radius);
    if (support.deck) |deck| {
        if (!walkable.contains(p.x, p.z) or !ground.clearsAboveWithRadius(p.x, p.z, deck, radius)) return null;
        return support;
    }
    if (!ground.flat) {
        const props = p;
        const clear = ground.push(&p.x, &p.z, radius, from.y + terrain.climb);
        var bridges = c.bridgesNear(from, from, 0);
        while (bridges.next()) |i| {
            const span = &c.bridges.constSlice()[i];
            if (span.support(from.x, from.z, from.y) == null) continue;
            const local = span.local(p.x, p.z);
            const past_end = local.y < 0 or local.y > span.run;
            if (clear and !displaced(props, p)) {
                const delta = local.subtract(span.local(from.x, from.z));
                if (past_end or @abs(delta.x) >= @abs(delta.y)) break;
                const ahead = calc.offsetXZ(p, calc.dirXZ(from, p), radius);
                if (!ground.touchesDeepWater(from, radius) and !ground.touchesDeepWater(ahead, radius)) break;
            }
            const reach = distXZ(from, next) + touch_eps;
            const edge = span.slideAlongEdge(props);
            const edge_in_reach = distXZ(from, edge) <= reach;
            if (clear and (!edge_in_reach or past_end) and distXZ(from, p) <= reach) break;
            if (!edge_in_reach) return null;
            const deck = span.support(edge.x, edge.z, from.y) orelse return null;
            if (!fitsIn(c, ground, edge, radius, null)) return null;
            return .{ .pos = edge, .deck = deck };
        }
        if (!clear and !ground.fitsBodyWithRadius(p.x, p.z, from.y, radius)) return null;
        if (props.x != next.x or props.z != next.z or props.x != p.x or props.z != p.z) {
            const again = avoidProps(c, ground, p, from, radius) orelse return null;
            if (displaced(again.pos, p)) {
                if (!ground.fitsBodyWithRadius(again.pos.x, again.pos.z, from.y, radius)) return null;
                p = again.pos;
            }
            support = again;
        }
    }
    if (!walkable.contains(p.x, p.z)) {
        walkable.clamp(&p.x, &p.z);
        if (!ground.fitsBodyWithRadius(p.x, p.z, from.y, radius)) return null;
        if (!clearOfPropsAbove(c, ground, v(p.x, from.y, p.z), null, radius)) return null;
    }
    if (support.pos.x == p.x and support.pos.z == p.z) return support;
    return .{ .pos = p, .deck = bridgeSupport(c, p, from.y) };
}

// A negative signed distance lies inside a convex solid's face.
pub const Interval = struct {
    low: f32 = 0,
    high: f32 = 1,

    pub fn clip(interval: *Interval, a: f32, b: f32) bool {
        if (a > 0 and b > 0) return false;
        if ((a > 0) != (b > 0)) {
            const t = a / (a - b);
            if (a > 0) interval.low = @max(interval.low, t) else interval.high = @min(interval.high, t);
        }
        return interval.low <= interval.high;
    }

    pub fn slab(t: *Interval, a: f32, b: f32, lo: f32, hi: f32) bool {
        return t.clip(lo - a, lo - b) and t.clip(a - hi, b - hi);
    }

    const ProfilePadding = struct { x_axis: V, y_axis: V, scale_gradient: V, radius: f32 };

    fn clipProfile(t: *Interval, profile: []const rl.Vector2, a: rl.Vector2, b: rl.Vector2, scale_a: f32, scale_b: f32, comptime winding: enum { cw, ccw }, padding: ?ProfilePadding) bool {
        const sign: f32 = if (winding == .cw) -1 else 1;
        for (profile, 0..) |u, i| {
            const edge = profile[(i + 1) % profile.len].subtract(u);
            const da = edge.y * (a.x - u.x * scale_a) - edge.x * (a.y - u.y * scale_a);
            const db = edge.y * (b.x - u.x * scale_b) - edge.x * (b.y - u.y * scale_b);
            const margin = if (padding) |pad| horizontal: {
                const scale = edge.y * u.x - edge.x * u.y;
                const normal = pad.x_axis.scale(edge.y).subtract(pad.y_axis.scale(edge.x)).subtract(pad.scale_gradient.scale(scale));
                break :horizontal pad.radius * lengthXZ(normal);
            } else 0;
            if (!t.clip(sign * da - margin, sign * db - margin)) return false;
        }
        return true;
    }

    fn band(t: *Interval, pa: f32, pb: f32, ra: f32, rb: f32) bool {
        return t.clip(pa - ra, pb - rb) and t.clip(-pa - ra, -pb - rb);
    }

    pub fn rectangle(t: *Interval, a: V, b: V, x: f32, z: f32, w: f32, d: f32) bool {
        return t.slab(a.x, b.x, x - w, x + w) and t.slab(a.z, b.z, z - d, z + d);
    }

    pub fn footprint(t: *Interval, a: V, b: V, box: Block, pad_w: f32, pad_d: f32) bool {
        const la = box.local(a.x, a.z);
        const lb = box.local(b.x, b.z);
        return t.slab(la.x, lb.x, -box.w - pad_w, box.w + pad_w) and t.slab(la.y, lb.y, -box.d - pad_d, box.d + pad_d);
    }

    pub fn solid(t: *Interval, a: V, b: V, box: Block) bool {
        return t.footprint(a, b, box, 0, 0) and t.slab(a.y, b.y, box.bottom, box.top);
    }

    pub fn octagon(t: *Interval, ax: f32, az: f32, bx: f32, bz: f32, ra: f32, rb: f32) bool {
        for (wood.normals) |n| if (!t.band(ax * n.x + az * n.z, bx * n.x + bz * n.z, ra, rb)) return false;
        return true;
    }
};

pub fn segmentNear(a: V, b: V, x: f32, z: f32, rx: f32, rz: f32) bool {
    return terrain.Rect.spanning(a, b).overlaps(.around(x, z, rx, rz));
}

pub fn boxContact(from: V, to: V, box: Block, radius: f32, low: f32, high: f32) ?Interval {
    if (!segmentNearBox(from, to, box, radius * std.math.sqrt2)) return null;
    var t = Interval{};
    if (!t.footprint(from, to, box, radius, radius) or !t.slab(from.y, to.y, low, high)) return null;
    return t;
}

pub fn segmentNearBox(a: V, b: V, box: Block, pad: f32) bool {
    return segmentNear(a, b, box.x, box.z, box.extentX() + pad, box.extentZ() + pad);
}

pub fn bridgeContact(a: V, b: V, pose: bridge.Pose, radius: f32) ?Interval {
    var t = Interval{};
    if (pose.span.form == .planks or pose.span.form == .draw) {
        const s = pose.span;
        if (!s.usable or !s.landed()) return null;
        const from = s.local(a.x, a.z);
        const to = s.local(b.x, b.z);
        if (!t.slab(from.x, to.x, -s.half_width - radius, s.half_width + radius)) return null;
        var hit: ?Interval = null;
        for (0..s.pieces()) |i| {
            const lo, const hi = s.section(i) orelse continue;
            var piece = t;
            if (!piece.slab(from.y, to.y, lo * s.run - radius, hi * s.run + radius)) continue;
            const line = s.deckLine(lo, hi);
            const grade = line.grade;
            const y = line.intercept;
            const pad = @abs(grade) * radius;
            if (!piece.slab(a.y - y - grade * from.y, b.y - y - grade * to.y, -bridge.plank_depth - pad, pad)) continue;
            if (hit == null or piece.high > hit.?.high) hit = piece;
        }
        return hit;
    }
    const la = pose.local(a);
    const lb = pose.local(b);
    const axial_pad = radius * lengthXZ(pose.axis);
    if (!t.slab(la.z, lb.z, -axial_pad, pose.length + axial_pad)) return null;
    const wa = pose.span.widthAt(la.z / pose.length);
    const wb = pose.span.widthAt(lb.z / pose.length);
    const padding: ?Interval.ProfilePadding = if (radius == 0) null else .{
        .x_axis = x_axis: {
            const across = pose.span.turn.apply(1, 0);
            break :x_axis v(across.x, 0, across.y);
        },
        .y_axis = pose.up,
        .scale_gradient = pose.axis.scale((pose.span.widthAt(1) - pose.span.widthAt(0)) / pose.length),
        .radius = radius,
    };
    return if (t.clipProfile(&bridge.profile, .init(la.x, la.y), .init(lb.x, lb.y), wa, wb, .cw, padding)) t else null;
}

pub fn hitsStone(a: V, b: V, s: masonry.Stone) bool {
    var t = Interval{};
    const la = s.local(a.x, a.z);
    const lb = s.local(b.x, b.z);
    if (!t.slab(la.across, lb.across, -s.depth, s.depth)) return false;
    return t.clipProfile(&s.profile, .init(la.along, a.y), .init(lb.along, b.y), 1, 1, .ccw, null);
}
