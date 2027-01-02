const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const placement = @import("placement.zig");
const sim_time = @import("sim_time.zig");
const terrain_grid = @import("terrain_grid.zig");
const arena = @import("arena.zig");
const arena_bits = @import("arena_bits.zig");
const calc = @import("calc.zig");
const foe_ai = @import("foe_ai.zig");
const masonry = @import("masonry.zig");
const paper = @import("paper.zig");
const terrain = @import("terrain.zig");
const world = @import("world.zig");
const wood = @import("trunks.zig");
const workers = @import("workers.zig");
const terrain_paths = @import("terrain_paths.zig");
const V = @import("raylib").Vector3;
const v = V.init;
const gpa = std.heap.page_allocator;
const pool = std.heap.smp_allocator;
const Layout = arena.Layout;
const Interval = arena.Interval;
const Span = arena.bridge.Span;
const Tree = wood.Tree;
const distXZ = calc.distXZ;
const distSquaredXZ = calc.distSquaredXZ;
const actor_radius = arena.actor_radius;
const touch_eps = arena.touch_eps;
const segmentNear = arena.segmentNear;
const segmentNearBox = arena.segmentNearBox;
const ladder_approach: f32 = 0.6;
const corner_margin = 0.04;
const trunk_margin = 0.05;
const trunk_overshoot = 0.1;
const trunk_sidestep = 0.5;
const trunk_graze = 0.001;
const trunk_centered = 1e-6;

pub const Pursuit = struct {
    points: std.BoundedArray([2]f32, plan_points) = .{},
    more: bool = false,
    next: usize = 0,
    goal: usize = 0,
    slack: f32 = 0,
    // A pair of cells a search found no route between, out of reach of the classified area.
    lost: ?Lost = null,
    way: enum { unknown, open, shut } = .unknown,

    const Lost = struct { start: usize, goal: usize, ground: u64 };
    const Use = enum { fresh, current, stale };

    fn follow(p: *Pursuit, ground: *const terrain.Ground, here: [3]f32, use: Use) ?[2]f32 {
        const points = p.points.constSlice();
        if (p.next >= points.len) return null;
        if (use != .fresh and !ground.direct(here, points[p.next])) return null;
        while (p.next + 1 < points.len and ground.direct(here, points[p.next + 1])) p.next += 1;
        const last = points[p.next];
        const arrived = @abs(last[0] - here[0]) < terrain.cell / 2 and @abs(last[1] - here[2]) < terrain.cell / 2;
        if (use == .current and p.next + 1 == points.len and (p.more or arrived)) return null;
        return last;
    }

    fn chart(p: *Pursuit, ground: *const terrain.Ground, route: *const terrain_paths.Paths, start: usize, goal: usize) void {
        p.* = .{ .goal = goal, .slack = route.distance(start) * replan_share, .way = .open };
        var c = start;
        for (0..plan_points) |_| {
            if (c == goal) return;
            if (route.ladderFrom(c)) |taken| {
                const l = ground.ladders.constSlice()[taken];
                if (p.points.len == 0) p.points.appendAssumeCapacity(if (c == l.foot) l.back(-ladder_approach) else l.back(ladder_approach)) else p.more = true;
                return;
            }
            c = route.after(c);
            p.points.appendAssumeCapacity(ground.routePoint(c));
        }
        p.more = c != goal;
    }
};
const plan_points = 32;
const replan_share: f32 = 1.0 / 8.0;
// Shared cell budget per refill. Suspended searches resume on refill.
pub const search_budget = 4096;

const TerrainSearch = struct {
    paths: terrain_paths.Paths = .{},
    goal: ?usize = null,
    // Classify after the first failure to skip later unreachable searches.
    regions: terrain_paths.Regions = .{},
    classify: enum { unneeded, pending, ready } = .unneeded,

    // Goals keep sharing an area while it holds their detours, so pacing across a chunk's edge never searches again.
    fn areaFor(search: *const TerrainSearch, ground: *const terrain.Ground, goal: usize) terrain.Extent {
        if (search.classify != .unneeded and terrain_paths.searchHolds(ground, search.regions.area, goal)) return search.regions.area;
        if (terrain_paths.searchHolds(ground, search.paths.area, goal)) return search.paths.area;
        return terrain_paths.searchArea(ground, goal);
    }

    fn begin(search: *TerrainSearch, ladders: bool) void {
        search.classify = .unneeded;
        search.regions.begin(search.paths.area, ladders) catch return;
        search.classify = .pending;
    }

    fn classified(search: *TerrainSearch, ground: *const terrain.Ground, spare: ?*usize) bool {
        if (search.classify == .pending) {
            const done = search.regions.advance(ground, spare) catch {
                search.classify = .unneeded;
                return false;
            };
            if (done) search.classify = .ready;
        }
        return search.classify == .ready;
    }
};

pub const Navigation = struct {
    searches: [2]TerrainSearch = .{ .{}, .{} },
    routes: Routes = .{},
    routes_dirty: bool = false,
    ground_version: u64 = 0,
    spare: usize = 0,

    pub fn refill(self: *Navigation) void {
        self.spare = search_budget;
    }

    pub fn deinit(self: *Navigation) void {
        self.routes.deinit();
        for (&self.searches) |*search| {
            search.paths.deinit();
            search.regions.deinit();
        }
    }

    pub fn replaceRoutes(self: *Navigation, routes: Routes) void {
        self.routes.deinit();
        self.routes = routes;
        self.routes_dirty = false;
        self.invalidateTerrain();
    }

    pub fn invalidateRoutes(self: *Navigation) void {
        self.routes_dirty = true;
    }

    pub fn invalidateTerrain(self: *Navigation) void {
        self.ground_version += 1;
        for (&self.searches) |*search| {
            search.goal = null;
            search.classify = .unneeded;
        }
    }

    pub fn skirtTrunks(layout: *const Layout, from: V, target: V) V {
        var nearest: ?Tree = null;
        var best = std.math.inf(f32);
        var candidates = layout.treesNear(from, target, actor_radius);
        while (candidates.next()) |i| {
            if (arena_bits.isSet(&layout.buried_trunks, i)) continue;
            const t = layout.trees.constSlice()[i];
            if (!crossesTrunk(from, target, t)) continue;
            const d = distSquaredXZ(from, v(t.x, 0, t.z));
            if (d < best) {
                best = d;
                nearest = t;
            }
        }
        const t = nearest orelse return target;
        const cx = t.x - from.x;
        const cz = t.z - from.z;
        const d = distXZ(from, v(t.x, 0, t.z));
        const r = t.footRadius() / wood.apothem_ratio + actor_radius + trunk_margin;
        if (d < trunk_centered) return v(from.x + r, 0, from.z);
        const side: f32 = if (cx * (target.z - from.z) - cz * (target.x - from.x) >= 0) 1 else -1;
        const left = calc.leftXZ(v(cx, 0, cz));
        if (d <= r + trunk_graze) return v(from.x + side * left.x / d * trunk_sidestep, 0, from.z + side * left.z / d * trunk_sidestep);
        const angle = side * std.math.asin(r / d);
        const reach = @sqrt(d * d - r * r) + trunk_overshoot;
        const tangent = masonry.Turn.undo(.{ .c = @cos(angle), .s = @sin(angle) }, cx, cz);
        return v(from.x + tangent.x / d * reach, 0, from.z + tangent.y / d * reach);
    }

    pub fn pursuitTarget(self: *Navigation, layout: *const Layout, ground: *const terrain.Ground, from: V, to: V, ladders: bool, pursuit: ?*Pursuit) V {
        if (pursuit) |plan| plan.way = .open;
        const deck = directAcrossPlanks(layout, ground, from, to);
        const target = if (deck != null) to else self.terrainWaypoint(ground, from, to, ladders, pursuit) orelse return from;
        const obstruction = raisedObstruction(layout, ground, from, target, deck);
        if (obstruction) |box| {
            if (raisedDetour(layout, ground, from, target, box)) |next| return skirtTrunks(layout, from, next);
        }
        const next = self.routeAroundBlocks(layout, ground, from, target, obstruction == null, deck) orelse blocked: {
            if (pursuit) |plan| plan.way = .shut;
            break :blocked if (obstruction == null) target else from;
        };
        return skirtTrunks(layout, from, next);
    }

    fn terrainWaypoint(self: *Navigation, ground: *const terrain.Ground, from: V, to: V, ladders: bool, pursuit: ?*Pursuit) ?V {
        const here = [3]f32{ from.x, from.y, from.z };
        if (ground.direct(here, .{ to.x, to.z })) return to;
        const goal = terrain_paths.Paths.cellOf(ground, .{ to.x, to.y, to.z }) orelse return to;
        const start = terrain_paths.Paths.cellOf(ground, here) orelse return to;
        const search = &self.searches[@intFromBool(ladders)];
        const spare: ?*usize = if (pursuit != null) &self.spare else null;
        var scratch = Pursuit{};
        const plan = pursuit orelse &scratch;
        const lost = Pursuit.Lost{ .start = start, .goal = goal, .ground = self.ground_version };
        if (std.meta.eql(plan.lost, lost)) {
            plan.way = .shut;
            return null;
        }
        const area = search.areaFor(ground, goal);
        const shares_regions = search.classify == .unneeded or std.meta.eql(search.regions.area, area);
        if (shares_regions and search.classified(ground, spare) and !search.regions.reaches(ground, start, goal)) {
            plan.way = .shut;
            return null;
        }
        if (area.slot(start) == null) {
            plan.points.len = 0;
            plan.way = .shut;
            return null;
        }
        const at = struct {
            fn point(p: [2]f32, y: f32) V {
                return v(p[0], y, p[1]);
            }
        }.point;
        if (plan.points.len > 0 and terrain_paths.gridDistance(goal, plan.goal) <= plan.slack) {
            if (plan.follow(ground, here, .current)) |w| return at(w, from.y);
        }
        plan.way = .unknown;
        const slack = if (plan.points.len > 0) plan.slack else terrain_paths.gridDistance(start, goal) * replan_share;
        const aim = sharedGoal(ground, search.goal, goal, to, slack);
        const route = &search.paths;
        const can_retarget = spare == null or spare.?.* > 0;
        if (search.goal != aim and can_retarget) {
            search.goal = null;
            route.startIn(area, ground, aim, ladders) catch return null;
            search.goal = aim;
        }
        const done = search.goal == aim and (route.reach(start, spare) catch {
            search.goal = null;
            return null;
        });
        if (!done) return at(plan.follow(ground, here, .stale) orelse return null, from.y);
        if (std.math.isInf(route.distance(start))) {
            plan.points.len = 0;
            plan.way = .shut;
            const stays = plan.lost == null or plan.lost.?.goal == goal;
            if (!shares_regions) plan.lost = lost;
            if (search.classify == .unneeded or !(shares_regions or stays)) {
                search.begin(ladders);
                _ = search.classified(ground, spare);
            }
            return null;
        }
        plan.chart(ground, route, start, aim);
        return at(plan.follow(ground, here, .fresh) orelse return to, from.y);
    }

    fn sharedGoal(ground: *const terrain.Ground, held: ?usize, goal: usize, to: V, slack: f32) usize {
        const aim = held orelse return goal;
        if (aim == goal or terrain_paths.gridDistance(aim, goal) > slack) return goal;
        const m = ground.routePoint(aim);
        if (!ground.direct(.{ to.x, to.y, to.z }, m) or !ground.direct(.{ m[0], ground.rise(m[0], m[1]), m[1] }, .{ to.x, to.z })) return goal;
        return aim;
    }

    fn routeAroundBlocks(self: *Navigation, layout: *const Layout, ground: *const terrain.Ground, from: V, to: V, clear_height: bool, deck: ?*const Span) ?V {
        if (clear_height and clearWalkAlong(layout, from, to, deck)) return to;
        if (self.routes_dirty) {
            const fresh = Routes.rebuild(layout, &self.routes) catch null;
            self.routes.deinit();
            self.routes = fresh orelse .{};
            self.routes_dirty = fresh == null;
        }
        const graph = &self.routes;
        const to_goal = graph.toGoal(layout, to);
        var count: usize = 0;
        for (to_goal) |rest| {
            const approach = distXZ(from, graph.points[rest.point]);
            if (approach < touch_eps) continue;
            graph.candidates[count] = .{ .length = approach + rest.length, .point = rest.point };
            count += 1;
        }
        var no_growth = std.heap.FixedBufferAllocator.init(&.{});
        var nearest = std.PriorityQueue(Routes.Candidate, void, Routes.Candidate.order).fromOwnedSlice(no_growth.allocator(), graph.candidates[0..count], {});
        while (nearest.removeOrNull()) |c| {
            var p = graph.points[c.point];
            if (deck) |span| p.y = span.support(p.x, p.z, std.math.inf(f32)) orelse p.y;
            if (clearRaisedLeg(layout, ground, from, p)) return p;
        }
        return null;
    }
};

pub fn clearWalkIn(c: *const Layout, a: V, b: V) bool {
    return clearWalk(c, a, b, .{}, actor_radius, .all);
}

pub fn clearWalkAbove(c: *const Layout, a: V, b: V, stance: arena.Stance, radius: f32) bool {
    return clearWalk(c, a, b, stance, radius, .level_only);
}

fn clearWalkAlong(c: *const Layout, a: V, b: V, deck: ?*const Span) bool {
    if (clearWalkAbove(c, a, b, .{}, actor_radius)) return true;
    const span = deck orelse return false;
    var line = terrain.March.init(.{ a.x, a.z }, .{ b.x, b.z });
    var from = a;
    while (line.next()) |point| {
        const to = v(point[0], 0, point[1]);
        const height = span.support(to.x, to.z, std.math.inf(f32));
        if (!clearWalkAbove(c, from, to, .{ .deck = height }, actor_radius)) return false;
        from = to;
    }
    return true;
}

fn clearWalk(c: *const Layout, a: V, b: V, stance: arena.Stance, radius: f32, ruins: enum { all, level_only }) bool {
    if (@min(a.z, b.z) > c.solids_front + radius) return true;
    // Allow an actor touching a prop to walk away along its tangent.
    const r = radius - touch_eps;
    const BlockCheck = struct {
        layout: *const Layout,
        from: V,
        to: V,
        stance: arena.Stance,
        radius: f32,
        level_only: bool,

        fn brazier(check: @This(), i: usize) bool {
            const bowl = &check.layout.braziers.constSlice()[i];
            return crossesCircle(check.from, check.to, bowl.contact, bowl.radius + check.radius) and bowl.blocksWalk(check.stance);
        }

        fn hit(check: @This(), i: usize) bool {
            if (check.level_only and arena_bits.isSet(&check.layout.uneven_ruin_blocks, i)) return false;
            const box = check.layout.blocks.constSlice()[i];
            return crossesBox(check.from, check.to, box, check.radius) and check.stance.meets(box.top, box.x, box.z);
        }
    };
    const check = BlockCheck{ .layout = c, .from = a, .to = b, .stance = stance, .radius = r, .level_only = ruins == .level_only };
    if (c.brazier_cells.anyNear(.spanning(a, b), r, c.braziers.len, check, BlockCheck.brazier)) return false;
    return !c.anyBlockNear(a, b, r, check, BlockCheck.hit);
}

fn crossesCircle(a: V, b: V, center: V, reach: f32) bool {
    return segmentNear(a, b, center.x, center.z, reach, reach) and calc.segmentCrossesXZ(a, b, center, reach);
}

fn crossesBox(a: V, b: V, box: arena.Block, radius: f32) bool {
    if (!segmentNearBox(a, b, box, radius)) return false;
    var wide = Interval{};
    var deep = Interval{};
    if (wide.footprint(a, b, box, radius, 0) or deep.footprint(a, b, box, 0, radius)) return true;
    for (box.corners()) |corner| if (calc.segmentCrossesXZ(a, b, v(corner.x, 0, corner.y), radius)) return true;
    return false;
}

const ObstacleSamples = struct {
    line: terrain.March,
    first: bool = true,

    fn init(a: V, b: V, box: arena.Block, radius: f32) ?ObstacleSamples {
        if (!segmentNearBox(a, b, box, radius)) return null;
        var range = Interval{};
        if (!range.footprint(a, b, box, radius, radius)) return null;
        const start = @import("raylib").math.vector3Lerp(a, b, range.low);
        const end = @import("raylib").math.vector3Lerp(a, b, range.high);
        return .{ .line = terrain.March.init(.{ start.x, start.z }, .{ end.x, end.z }) };
    }

    fn next(s: *ObstacleSamples, ground: *const terrain.Ground, deck: ?*const Span) ?V {
        const at = if (s.first) s.line.from else s.line.next() orelse return null;
        s.first = false;
        if (deck) |span| if (span.support(at[0], at[1], std.math.inf(f32))) |y| return v(at[0], y, at[1]);
        return v(at[0], ground.rise(at[0], at[1]), at[1]);
    }
};

fn directAcrossPlanks(c: *const Layout, ground: *const terrain.Ground, a: V, b: V) ?*const Span {
    if (ground.flat) return null;
    var bridges = c.bridgesNear(a, b, 0);
    while (bridges.next()) |i| {
        const span = &c.bridges.constSlice()[i];
        if (!span.hasPlankDeck()) continue;
        const from = span.local(a.x, a.z);
        const to = span.local(b.x, b.z);
        const leg = span.plankLeg(from, to) orelse continue;
        if (@max(@abs(leg.entry), @abs(leg.exit)) > span.half_width - arena.body_clearance) continue;
        if (leg.range.low == 0) {
            if (!span.onPlanks(a)) continue;
        } else {
            const bank = span.deck(leg.entry, if (from.y < 0) 0 else 1);
            if (!ground.supportsLanding(bank, terrain.stride_reach) or !ground.direct(.{ a.x, a.y, a.z }, .{ bank.x, bank.z })) continue;
        }
        if (leg.range.high == 1) {
            if (!span.onPlanks(b)) continue;
        } else {
            const bank = span.deck(leg.exit, if (to.y < 0) 0 else 1);
            if (!ground.supportsLanding(bank, terrain.stride_reach) or !ground.direct(.{ bank.x, bank.y, bank.z }, .{ b.x, b.z })) continue;
        }
        return span;
    }
    return null;
}

fn plankObstruction(span: Span, ground: *const terrain.Ground, a: V, b: V, radius: f32) ?arena.Block {
    const mid = span.deck(0, 0.5);
    const box = arena.Block{ .x = mid.x, .z = mid.z, .w = span.half_width, .d = span.run / 2, .top = mid.y, .turn = span.turn };
    var samples = ObstacleSamples.init(a, b, box, radius) orelse return null;
    if (span.leavingDrawbridge(a, b, radius)) return null;
    const start = span.onPlanks(a);
    const end = span.onPlanks(b);
    if (start and end) return null;
    const from = span.local(a.x, a.z);
    const to = span.local(b.x, b.z);
    const leg = span.plankLeg(from, to) orelse return null;
    if (start or end) {
        if (span.form == .draw) {
            if (start or @abs(leg.entry) <= span.half_width) return null;
            var entry = ObstacleSamples.init(a, b, box, 0) orelse return null;
            for ([_]V{ samples.next(ground, null).?, entry.next(ground, null).? }) |at| {
                if (span.heightAlong(span.local(at.x, at.z).y) > at.y + terrain.climb) break;
            } else return null;
        }
        const across = if (start) leg.exit else leg.entry;
        if (@abs(across) <= span.railLimit(if (start) from.x else to.x, radius)) return null;
        const rail = span.deck(std.math.sign(across) * span.half_width, 0.5);
        return .{ .x = rail.x, .z = rail.z, .w = 0, .d = box.d, .top = rail.y, .turn = span.turn };
    }
    const crosses_side = @max(@abs(leg.entry), @abs(leg.exit)) > span.half_width;
    if (!crosses_side and leg.range.low > 0 and leg.range.high < 1) return null;
    while (samples.next(ground, null)) |at| {
        if (span.blocksHead(at, radius) or (span.form == .planks and crosses_side and span.onPlanks(at))) return box;
    }
    return null;
}

fn raisedObstruction(c: *const Layout, ground: *const terrain.Ground, a: V, b: V, deck: ?*const Span) ?arena.Block {
    const radius = actor_radius - touch_eps;
    var bridges = c.bridgesNear(a, b, actor_radius);
    while (bridges.next()) |i| {
        const span = &c.bridges.constSlice()[i];
        if (span.hasPlankDeck()) {
            if (plankObstruction(span.*, ground, a, b, radius)) |box| return box;
            continue;
        }
        if (!span.rooted()) continue;
        const center = span.trunkCenter();
        const reach = span.half_width + radius;
        if (crossesCircle(a, b, center, reach))
            return .{ .x = center.x, .z = center.z, .w = reach, .d = span.half_width, .top = center.y + span.run, .turn = span.turn };
    }
    var gates = c.gatesNear(a, b, actor_radius);
    while (gates.next()) |i| {
        const gate = &c.gates.constSlice()[i];
        const box = gate.overhead() orelse continue;
        var samples = ObstacleSamples.init(a, b, box, radius) orelse continue;
        while (samples.next(ground, deck)) |point| {
            if (!arena.Gate.spansBody(box, point.y) or !crossesBox(point, point, box, radius)) continue;
            if (!gate.iron) return box;
            var frame = box;
            frame.w = arena.Gate.iron_half_span;
            frame.d = @max(box.d, arena.Gate.iron_post_half);
            return frame;
        }
    }
    if (c.uneven_ruins.count() == 0) return null;
    var nearby_ruins = c.ruinsNear(a, b, radius);
    while (nearby_ruins.next()) |i| {
        if (!arena_bits.isSet(&c.uneven_ruins, i)) continue;
        const ruin = &c.ruins.constSlice()[i];
        const box = ruin.bounds;
        var samples = ObstacleSamples.init(a, b, box, radius) orelse continue;
        while (samples.next(ground, deck)) |point| {
            for (0..ruin.fabric.count) |index| {
                if (ruin.bodyBox(index, point.y)) |piece| {
                    if (crossesBox(point, point, piece, radius)) return box;
                }
            }
        }
    }
    return null;
}

fn clearRaisedLeg(c: *const Layout, ground: *const terrain.Ground, a: V, b: V) bool {
    const deck = directAcrossPlanks(c, ground, a, b);
    return clearWalkAlong(c, a, b, deck) and
        (deck != null or ground.direct(.{ a.x, a.y, a.z }, .{ b.x, b.z })) and
        raisedObstruction(c, ground, a, b, deck) == null;
}

fn raisedDetour(c: *const Layout, ground: *const terrain.Ground, from: V, to: V, box: arena.Block) ?V {
    var corners: [4]V = undefined;
    var approach: [4]f32 = @splat(std.math.inf(f32));
    var tail: [4]f32 = @splat(std.math.inf(f32));
    const limits = c.walkable().inset(touch_eps);
    for (boxCorners(box), 0..) |at, i| {
        const corner = v(at.x, ground.rise(at.x, at.y), at.y);
        corners[i] = corner;
        if (!limits.contains(at.x, at.y)) continue;
        if (distXZ(from, corner) > touch_eps and clearRaisedLeg(c, ground, from, corner))
            approach[i] = distXZ(from, corner);
        if (clearRaisedLeg(c, ground, corner, to))
            tail[i] = distXZ(corner, to);
    }
    var shortest = std.math.inf(f32);
    var best: ?V = null;
    for (corners, 0..) |corner, i| {
        for (corners, 0..) |exit, j| {
            const length = approach[i] + distXZ(corner, exit) + tail[j];
            if (length >= shortest) continue;
            if (i != j and !clearRaisedLeg(c, ground, corner, exit)) continue;
            shortest = length;
            best = corner;
        }
    }
    return best;
}

fn buildWaypoints(c: *const Layout) ![]V {
    const ring_count = 8;
    const limits = c.walkable().inset(touch_eps);
    var points = std.ArrayList(V).init(gpa);
    errdefer points.deinit();
    for (c.blocks.constSlice()) |box| for (boxCorners(box)) |corner| {
        if (limits.contains(corner.x, corner.y)) try points.append(v(corner.x, 0, corner.y));
    };
    for (c.braziers.constSlice()) |brazier| {
        if (!brazier.grounded()) continue;
        const bowl = brazier.contact;
        const radius = (brazier.radius + actor_radius + corner_margin) / calc.apothem(ring_count);
        const ring = paper.ringFrom(ring_count, v(bowl.x, 0, bowl.z), radius, radius, 0);
        // Retain clipped ends so a body touching bowl and rim can follow the rim out.
        for (ring, 0..) |a, i| {
            const b = ring[(i + 1) % ring.len];
            var edge = Interval{};
            if (edge.rectangle(a, b, 0, 0, limits.hx, limits.hz)) {
                try points.append(v(a.x + (b.x - a.x) * edge.low, 0, a.z + (b.z - a.z) * edge.low));
                if (edge.high < 1) try points.append(v(a.x + (b.x - a.x) * edge.high, 0, a.z + (b.z - a.z) * edge.high));
            }
        }
    }
    var reachable: usize = 0;
    for (points.items) |p| if (clearWalkIn(c, p, p)) {
        points.items[reachable] = p;
        reachable += 1;
    };
    points.shrinkRetainingCapacity(reachable);
    return points.toOwnedSlice();
}

fn boxCorners(box: arena.Block) [4]@import("raylib").Vector2 {
    const x = box.w + actor_radius + corner_margin;
    const z = box.d + actor_radius + corner_margin;
    return .{
        box.world(-x, -z),
        box.world(-x, z),
        box.world(x, -z),
        box.world(x, z),
    };
}

const hop_reach = foe_ai.leash_radius;
const path_reach = 4 * foe_ai.leash_radius;
const HopTiles = terrain_grid.TileRuns(hop_reach);

pub const Routes = struct {
    blocks: []arena.Block = &.{},
    points: []V = &.{},
    edge_starts: []u32 = &.{},
    edges: []Edge = &.{},
    cells: HopTiles = .{},
    cell_points: []u32 = &.{},
    distances: []f32 = &.{},
    reached: [goal_slots]std.ArrayListUnmanaged(Candidate) = @splat(.{}),
    frontier: []Candidate = &.{},
    candidates: []Candidate = &.{},
    goals: [goal_slots]?Goal = @splat(null),
    queries: u64 = 0,

    const goal_slots = 64;
    const Edge = struct { to: u32, length: f32 };
    const Pair = struct { a: u32, b: u32, length: f32 };

    const Goal = struct {
        x: f32,
        z: f32,
        used: u64,
    };

    const Candidate = struct {
        length: f32,
        point: u32,

        fn order(_: void, a: Candidate, b: Candidate) std.math.Order {
            const by_length = std.math.order(a.length, b.length);
            return if (by_length == .eq) std.math.order(a.point, b.point) else by_length;
        }
    };

    fn neighbors(graph: *const Routes, i: usize) []const Edge {
        return graph.edges[graph.edge_starts[i]..graph.edge_starts[i + 1]];
    }

    // Visits entire hop cells, including waypoints beyond reach.
    fn visitNear(graph: *const Routes, at: V, context: anytype, comptime visit: fn (@TypeOf(context), u32) void) void {
        if (graph.points.len == 0) return;
        const beside = graph.cells.area.clamp(HopTiles.tiles.clampedSpan(.around(at.x, at.z, hop_reach, hop_reach)));
        for (beside.z0..beside.z1 + 1) |z| for (beside.x0..beside.x1 + 1) |x| {
            const run = graph.cells.run(x, z);
            for (graph.cell_points[run[0]..run[1]]) |j| visit(context, j);
        };
    }

    const Known = struct {
        before: *const Routes,
        moved: []const arena.Block,
        twins: []const ?u32,

        fn near(known: *const Known, a: V, b: V, pad: f32) bool {
            for (known.moved) |box| if (segmentNearBox(a, b, box, pad)) return true;
            return false;
        }

        fn mark(known: *const Known, linked: *std.DynamicBitSetUnmanaged, i: usize, on: bool) void {
            const twin = known.twins[i] orelse return;
            linked.setValue(twin, on);
            for (known.before.neighbors(twin)) |edge| linked.setValue(edge.to, on);
        }
    };

    const Hops = struct {
        const band = 32;

        graph: *const Routes,
        layout: *const Layout,
        known: Known,
        found: []std.ArrayListUnmanaged(Pair),
        failed: *std.atomic.Value(bool),

        fn find(hops: *const Hops, first: usize, end: usize) void {
            const list = &hops.found[first / band];
            var linked = std.DynamicBitSetUnmanaged.initEmpty(pool, hops.known.before.points.len) catch return hops.failed.store(true, .monotonic);
            defer linked.deinit(pool);
            for (first..end) |i| {
                const Scan = struct {
                    hops: *const Hops,
                    list: *std.ArrayListUnmanaged(Pair),
                    linked: *const std.DynamicBitSetUnmanaged,
                    i: u32,
                    stirred: bool,

                    fn clear(scan: *const @This(), j: u32, a: V, b: V) bool {
                        const known = &scan.hops.known;
                        if (known.twins[scan.i] != null) if (known.twins[j]) |twin| {
                            if (!scan.stirred or !known.near(a, b, actor_radius)) return scan.linked.isSet(twin);
                        };
                        return clearWalkIn(scan.hops.layout, a, b);
                    }

                    fn visit(scan: *const @This(), j: u32) void {
                        if (j <= scan.i) return;
                        const points = scan.hops.graph.points;
                        const a = points[scan.i];
                        const b = points[j];
                        const length = distXZ(a, b);
                        if (length > hop_reach or !scan.clear(j, a, b)) return;
                        scan.list.append(pool, .{ .a = scan.i, .b = j, .length = length }) catch scan.hops.failed.store(true, .monotonic);
                    }
                };
                const at = hops.graph.points[i];
                hops.known.mark(&linked, i, true);
                defer hops.known.mark(&linked, i, false);
                const stirred = hops.known.twins[i] != null and hops.known.near(at, at, hop_reach + actor_radius);
                const scan = Scan{ .hops = hops, .list = list, .linked = &linked, .i = @intCast(i), .stirred = stirred };
                hops.graph.visitNear(at, &scan, Scan.visit);
            }
        }
    };

    pub fn build(c: *const Layout) !Routes {
        return rebuild(c, &.{});
    }

    fn rebuild(c: *const Layout, before: *const Routes) !Routes {
        var graph = Routes{};
        errdefer graph.deinit();
        graph.blocks = try gpa.dupe(arena.Block, c.blocks.constSlice());
        graph.points = try buildWaypoints(c);
        const n = graph.points.len;
        try graph.indexPoints();
        const moved: []const arena.Block = if (before.points.len == 0) &.{} else try movedBlocks(before.blocks, graph.blocks);
        defer gpa.free(moved);
        const twins = try graph.twinsIn(before);
        defer gpa.free(twins);
        try graph.buildEdges(c, .{ .before = before, .moved = moved, .twins = twins });
        graph.distances = try gpa.alloc(f32, n);
        @memset(graph.distances, std.math.inf(f32));
        // Each waypoint can seed once and an undirected edge can only improve its farther end.
        graph.frontier = try gpa.alloc(Candidate, n + graph.edges.len / 2);
        graph.candidates = try gpa.alloc(Candidate, n);
        return graph;
    }

    fn movedBlocks(before: []const arena.Block, after: []const arena.Block) ![]arena.Block {
        var moved = std.ArrayListUnmanaged(arena.Block){};
        errdefer moved.deinit(gpa);
        const same = for (0..@min(before.len, after.len)) |i| {
            if (!std.meta.eql(before[i], after[i])) break i;
        } else @min(before.len, after.len);
        var end_before = before.len;
        var end_after = after.len;
        while (end_before > same and end_after > same and std.meta.eql(before[end_before - 1], after[end_after - 1])) {
            end_before -= 1;
            end_after -= 1;
        }
        const old = before[same..end_before];
        const new = after[same..end_after];
        for ([_][2][]const arena.Block{ .{ old, new }, .{ new, old } }) |sides| {
            for (sides[0]) |box| {
                for (sides[1]) |other| {
                    if (std.meta.eql(box, other)) break;
                } else try moved.append(gpa, box);
            }
        }
        return moved.toOwnedSlice(gpa);
    }

    fn twinsIn(graph: *const Routes, before: *const Routes) ![]?u32 {
        if (before.points.len == 0) {
            const empty = try gpa.alloc(?u32, graph.points.len);
            @memset(empty, null);
            return empty;
        }
        var spots = std.AutoHashMapUnmanaged([2]u32, u32){};
        defer spots.deinit(gpa);
        try spots.ensureTotalCapacity(gpa, @intCast(before.points.len));
        for (before.points, 0..) |p, i| spots.putAssumeCapacity(.{ @bitCast(p.x), @bitCast(p.z) }, @intCast(i));
        const twins = try gpa.alloc(?u32, graph.points.len);
        for (graph.points, twins) |p, *twin| twin.* = spots.get(.{ @bitCast(p.x), @bitCast(p.z) });
        return twins;
    }

    fn buildEdges(graph: *Routes, c: *const Layout, known: Known) !void {
        const n = graph.points.len;
        const found = try gpa.alloc(std.ArrayListUnmanaged(Pair), (n + Hops.band - 1) / Hops.band);
        @memset(found, .{});
        defer {
            for (found) |*list| list.deinit(pool);
            gpa.free(found);
        }
        var failed = std.atomic.Value(bool).init(false);
        const hops = Hops{ .graph = graph, .layout = c, .known = known, .found = found, .failed = &failed };
        if (n != 0) workers.split(n, Hops.band, &hops, Hops.find);
        if (failed.load(.monotonic)) return error.OutOfMemory;
        graph.edge_starts = try gpa.alloc(u32, n + 1);
        @memset(graph.edge_starts, 0);
        var total: usize = 0;
        for (found) |list| for (list.items) |pair| {
            graph.edge_starts[pair.a + 1] += 1;
            graph.edge_starts[pair.b + 1] += 1;
            total += 2;
        };
        for (1..n + 1) |i| graph.edge_starts[i] += graph.edge_starts[i - 1];
        graph.edges = try gpa.alloc(Edge, total);
        const cursor = try gpa.dupe(u32, graph.edge_starts[0..n]);
        defer gpa.free(cursor);
        for (found) |list| for (list.items) |pair| {
            graph.edges[cursor[pair.a]] = .{ .to = pair.b, .length = pair.length };
            cursor[pair.a] += 1;
            graph.edges[cursor[pair.b]] = .{ .to = pair.a, .length = pair.length };
            cursor[pair.b] += 1;
        };
    }

    fn indexPoints(graph: *Routes) !void {
        if (graph.points.len == 0) return;
        const Tile = struct {
            fn of(p: V) HopTiles.Span {
                return HopTiles.tiles.clampedSpan(.around(p.x, p.z, 0, 0));
            }
        };
        var over = Tile.of(graph.points[0]);
        for (graph.points) |p| over = over.covering(Tile.of(p));
        try graph.cells.begin(gpa, over);
        for (graph.points) |p| graph.cells.count(Tile.of(p));
        graph.cells.close();
        graph.cell_points = try gpa.alloc(u32, graph.points.len);
        var i = graph.points.len;
        while (i > 0) {
            i -= 1;
            graph.cells.list(u32, graph.cell_points, Tile.of(graph.points[i]), @intCast(i));
        }
    }

    pub fn deinit(graph: *Routes) void {
        gpa.free(graph.blocks);
        gpa.free(graph.points);
        gpa.free(graph.edge_starts);
        gpa.free(graph.edges);
        graph.cells.deinit(gpa);
        gpa.free(graph.cell_points);
        gpa.free(graph.distances);
        for (&graph.reached) |*reached| reached.deinit(gpa);
        gpa.free(graph.frontier);
        gpa.free(graph.candidates);
    }

    // Keep exact hero and ladder endpoints when detours reuse cell centers.
    pub fn toGoal(graph: *Routes, c: *const Layout, to: V) []const Candidate {
        var slot: usize = 0;
        graph.queries += 1;
        for (&graph.goals, 0..) |*entry, i| {
            if (entry.*) |*goal| {
                if (goal.x == to.x and goal.z == to.z) {
                    goal.used = graph.queries;
                    return graph.reached[i].items;
                }
                if (goal.used < graph.goals[slot].?.used) slot = i;
            } else {
                slot = i;
                break;
            }
        }
        graph.goals[slot] = .{ .x = to.x, .z = to.z, .used = graph.queries };
        const reached = &graph.reached[slot];
        reached.clearRetainingCapacity();
        graph.search(c, to, reached);
        for (reached.items) |*r| {
            r.length = graph.distances[r.point];
            graph.distances[r.point] = std.math.inf(f32);
        }
        return reached.items;
    }

    fn search(graph: *Routes, c: *const Layout, to: V, reached: *std.ArrayListUnmanaged(Candidate)) void {
        const dist = graph.distances;
        var no_growth = std.heap.FixedBufferAllocator.init(&.{});
        var frontier = std.PriorityQueue(Candidate, void, Candidate.order).fromOwnedSlice(no_growth.allocator(), graph.frontier[0..0], {});
        frontier.cap = graph.frontier.len;
        const Seed = struct {
            graph: *const Routes,
            layout: *const Layout,
            to: V,
            dist: []f32,
            reached: *std.ArrayListUnmanaged(Candidate),
            frontier: *@TypeOf(frontier),

            fn visit(seed: *const @This(), j: u32) void {
                const p = seed.graph.points[j];
                const length = distXZ(p, seed.to);
                if (length > hop_reach or !clearWalkIn(seed.layout, p, seed.to)) return;
                if (std.math.isInf(seed.dist[j])) seed.reached.append(gpa, .{ .length = length, .point = j }) catch @panic("Out of memory for route distances");
                seed.dist[j] = length;
                seed.frontier.add(.{ .length = length, .point = j }) catch unreachable;
            }
        };
        const seed = Seed{ .graph = graph, .layout = c, .to = to, .dist = dist, .reached = reached, .frontier = &frontier };
        graph.visitNear(to, &seed, Seed.visit);
        while (frontier.removeOrNull()) |next| {
            if (next.length > dist[next.point]) continue;
            for (graph.neighbors(next.point)) |edge| {
                const length = next.length + edge.length;
                if (length >= dist[edge.to] or length > path_reach) continue;
                if (std.math.isInf(dist[edge.to])) reached.append(gpa, .{ .length = length, .point = edge.to }) catch @panic("Out of memory for route distances");
                dist[edge.to] = length;
                frontier.add(.{ .length = length, .point = edge.to }) catch unreachable;
            }
        }
    }
};

fn crossesTrunk(a: V, b: V, t: Tree) bool {
    const r = t.footRadius();
    const reach = r + actor_radius;
    if (!segmentNear(a, b, t.x, t.z, reach, reach)) return false;
    const pad = arena.body_clearance;
    var interior = Interval{};
    if (interior.octagon(a.x - t.x, a.z - t.z, b.x - t.x, b.z - t.z, r, r)) return true;
    for (0..wood.rim.len) |i| {
        const p = t.rimPoint(i);
        const q = t.rimPoint(i + 1);
        if (calc.segmentCrossesXZ(a, b, p, pad) or calc.segmentCrossesXZ(p, q, a, pad) or calc.segmentCrossesXZ(p, q, b, pad)) return true;
    }
    return false;
}

test "breaking and restoring scenery updates waypoints to match a fresh build" {
    var map = try map_format.parse(
        \\version: 9
        \\at: brazier 3 3
    );
    defer map.deinit();
    for (0..12) |i| {
        const x: f32 = @floatFromInt(i % 4);
        const z: f32 = @floatFromInt(i / 4);
        _ = try map.add(.{ .kind = if (i % 3 == 0) .boulder else .crate, .x = x * 2.5 - 5, .z = z * 2.5 - 5 });
    }
    const scene = try arena.Arena.create();
    defer scene.destroy();
    try scene.load(&map);
    const layout = scene.loaded_layout;
    var routes = try Routes.build(layout);
    defer routes.deinit();
    const crates = layout.fragile.len;
    try std.testing.expect(crates > 4);
    for (0..2 * crates) |i| {
        const crate = &layout.fragile.slice()[(i * 3 + i / crates) % crates];
        crate.broken = !crate.broken;
        scene.updateBreakableCollision();
        const next = try Routes.rebuild(layout, &routes);
        routes.deinit();
        routes = next;
        var fresh = try Routes.build(layout);
        defer fresh.deinit();
        try std.testing.expectEqualSlices(V, fresh.points, routes.points);
        try std.testing.expectEqualSlices(u32, fresh.edge_starts, routes.edge_starts);
        try std.testing.expectEqualSlices(Routes.Edge, fresh.edges, routes.edges);
    }
}

test "pursuit across a plank bridge ignores a chest below but routes around one on the deck" {
    var map = try map_format.parse(
        \\version: 9
        \\at: wood_bridge 0 0 0 w=10 d=3
        \\at: pier 0 -1.25 0 w=0.35 d=0.25 top=1
        \\at: brazier 0 1.25 0
    );
    defer map.deinit();
    terrain.paint(&map, -4, 4, -3, 3, -1);
    const chest = try map.add(.{ .kind = .chest, .x = 0, .z = 0 });
    const scene = try arena.Arena.create();
    defer scene.destroy();
    for ([_]bool{ false, true }) |raised| {
        map.get(chest).?.lift = if (raised) terrain.step else 0;
        try scene.load(&map);
        const span = scene.bridges()[0];
        try std.testing.expect(span.usable);
        const goal = span.deck(0, 0.75);
        const next = scene.pursuitTarget(span.deck(0, 0.25), goal, false, null);
        try std.testing.expectEqual(raised, !std.meta.eql(next, goal));
    }
    _ = try map.add(.{ .kind = .gate, .x = 0, .z = 0 });
    try scene.load(&map);
    const span = &scene.bridges()[0];
    const from = span.deck(0, 0.4);
    const to = span.deck(0, 0.6);
    try std.testing.expect(raisedObstruction(scene.loaded_layout, scene.groundMap(), from, to, span) != null);
}

test "pursuit stays on a raised deck to pass a chest over deep water" {
    var map = try map_format.parse(
        \\version: 9
        \\at: wood_bridge 0 0 0 w=10 d=4
    );
    defer map.deinit();
    terrain.paint(&map, -6, 6, -7, 7, 1);
    terrain.paint(&map, -4, 4, -3, 3, 0);
    _ = try map.add(.{ .kind = .chest, .x = 0, .z = 0, .lift = terrain.step });
    const scene = try arena.Arena.loaded(&map);
    defer scene.destroy();
    try std.testing.expect(scene.groundMap().fillAt(&map.terrain, 0, 0, .clear));
    try scene.load(&map);
    const span = scene.bridges()[0];
    try std.testing.expect(span.usable and scene.groundMap().deepWaterAt(0, 0));
    const goal = span.deck(0, 0.75);
    const next = scene.pursuitTarget(span.deck(0, 0.25), goal, false, null);
    try std.testing.expect(@abs(next.x) > actor_radius and span.onPlanks(next));
}

test "a lowered drawbridge blocks low headroom while the deck stays open" {
    var map = try map_format.parse(
        \\version: 10
        \\at: drawbridge 0 0.05 0 w=10 d=2
    );
    defer map.deinit();
    terrain.paint(&map, -6, 6, 5, 8, 1);
    const scene = try arena.Arena.loaded(&map);
    defer scene.destroy();
    const span = &scene.bridges()[0];
    const from = v(-3, 0, 0);
    const to = v(3, 0, 0);
    try std.testing.expect(scene.fitsAt(v(0, 0, 0), actor_radius));
    try std.testing.expect(scene.breakChain(0, 0) and scene.breakChain(0, 1));
    _ = scene.advanceBridges(arena.bridge.fall_time + 0.1);
    try std.testing.expect(span.landed());
    try std.testing.expect(!scene.fitsAt(v(0, 0, 0), actor_radius));
    try std.testing.expectEqual(to, scene.pursuitTarget(v(0, 0, 0), to, false, null));
    try std.testing.expectApproxEqAbs(to.x, scene.move(v(0, 0, 0), to).x, touch_eps);
    try std.testing.expect(scene.move(from, to).x < -span.half_width);
    try std.testing.expect(!std.meta.eql(to, scene.pursuitTarget(from, to, false, null)));
    const middle = span.deck(0, 0.5);
    const rim = span.deck(span.half_width - 0.01, 0.5);
    const drop = scene.move(rim, rim.add(v(0.03, 0, 0)));
    try std.testing.expect(scene.walkingHeight(drop) < rim.y - terrain.climb);
    const landed = scene.walkingPoint(drop);
    try std.testing.expect(scene.move(landed, from).x > span.half_width);
    try std.testing.expectApproxEqAbs(to.x, scene.move(landed, to).x, touch_eps);
    const downhill = v(-3, 0, -2);
    try std.testing.expect(!std.meta.eql(span.root, scene.pursuitTarget(downhill, span.root, false, null)));
    for ([_]V{ from, downhill }, [_]V{ middle, span.root }) |origin, goal| {
        var at = origin;
        var fall: f32 = 0;
        for (0..360) |_| {
            if (distXZ(at, goal) < 0.1) break;
            const waypoint = scene.pursuitTarget(at, goal, false, null);
            at = scene.moveAlong(at, calc.dirXZ(at, waypoint), 0.05);
            scene.settle(&at, &fall, sim_time.tick);
        }
        try std.testing.expect(distXZ(at, goal) < 0.1);
        if (goal.z == middle.z) try std.testing.expect(span.onPlanks(at));
    }
    try std.testing.expectEqual(span.tip, scene.pursuitTarget(span.root, span.tip, false, null));
}

test "pursuit avoids a low plank deck but passes under its high section" {
    var map = try map_format.parse(
        \\version: 9
        \\at: wood_bridge 0 0 0 w=10 d=2
    );
    defer map.deinit();
    terrain.paint(&map, -6, 6, 2, 6, 1);
    terrain.paint(&map, -6, 6, -8, -7, 1);
    terrain.paint(&map, -6, 6, 7, 8, 2);
    const scene = try arena.Arena.loaded(&map);
    defer scene.destroy();
    const span = scene.bridges()[0];
    try std.testing.expect(span.usable);
    const low = v(0, 0, -5.5);
    const high = v(0, terrain.step, 5.5);
    try std.testing.expect(!scene.groundMap().direct(.{ low.x, low.y, low.z }, .{ high.x, high.z }));
    try std.testing.expect(directAcrossPlanks(scene.loaded_layout, scene.groundMap(), v(0, 0, -9), high) == null);
    try std.testing.expect(directAcrossPlanks(scene.loaded_layout, scene.groundMap(), low, v(0, 0, 9)) == null);
    const side = v(0.9, 0, 0);
    try std.testing.expect(directAcrossPlanks(scene.loaded_layout, scene.groundMap(), low.add(side), high.add(side)) == null);
    for ([_]V{ low, high }, [_]V{ high, low }) |from, goal| {
        var at = from;
        var fall: f32 = 0;
        for (0..240) |_| {
            if (distXZ(at, goal) < 0.1) break;
            const waypoint = scene.pursuitTarget(at, goal, false, null);
            try std.testing.expectEqual(goal, waypoint);
            at = scene.moveAlong(at, calc.dirXZ(at, waypoint), 0.05);
            scene.settle(&at, &fall, sim_time.tick);
        }
        try std.testing.expect(distXZ(at, goal) < 0.1);
        try std.testing.expectApproxEqAbs(goal.y, at.y, touch_eps);
    }
    for ([_]f32{ -2, 1 }) |z| {
        const from = v(-3, 0, z);
        const goal = v(3, 0, z);
        const blocked = span.blocksHead(v(0, 0, z), actor_radius);
        try std.testing.expectEqual(z < 0, blocked);
        const next = scene.pursuitTarget(from, goal, false, null);
        if (blocked) {
            try std.testing.expect(next.z < -span.run / 2);
        } else try std.testing.expectEqual(goal, next);
    }
}

test "pursuit leaves a plank bridge through an open end to reach a goal across the rail" {
    var map = try map_format.parse(
        \\version: 9
        \\at: wood_bridge 0 0 0 w=8 d=2
    );
    defer map.deinit();
    const scene = try arena.Arena.loaded(&map);
    defer scene.destroy();
    const span = scene.bridges()[0];
    const goal = v(4, 0, 0);
    var at = span.deck(0, 0.5);
    var fall: f32 = 0;
    var left_at_end = false;
    for (0..300) |_| {
        if (distXZ(at, goal) < 0.1) break;
        const waypoint = scene.pursuitTarget(at, goal, false, null);
        at = scene.moveAlong(at, calc.dirXZ(at, waypoint), @min(0.05, distXZ(at, waypoint)));
        scene.settle(&at, &fall, sim_time.tick);
        if (@abs(at.z) >= span.run / 2) left_at_end = true;
    }
    try std.testing.expect(left_at_end);
    try std.testing.expect(distXZ(at, goal) < 0.1);
}

test "pursuit rounds a standing bridge trunk until it lands" {
    var map = try map_bundle.loadBundled(map_bundle.bridge_fixture);
    defer map.deinit();
    const scene = try arena.Arena.loaded(&map);
    defer scene.destroy();
    const center = scene.bridges()[0].trunkCenter();
    const from = center.add(v(0, 0, -2));
    const to = center.add(v(0, 0, 2));
    const near_water = center.add(v(0.217, 0, -0.963));
    for ([_]V{ from, to, near_water }) |start| {
        try std.testing.expect(scene.fitsAt(start, actor_radius));
        var at = start;
        const goal = if (start.z > center.z) from else to;
        for (0..160) |_| {
            if (distXZ(at, goal) < 0.1) break;
            const waypoint = scene.pursuitTarget(at, goal, false, null);
            at = scene.moveAlong(at, calc.dirXZ(at, waypoint), 0.05);
        }
        try std.testing.expect(distXZ(at, goal) < 0.1);
    }
    scene.fellBridge(0);
    _ = scene.advanceBridges(arena.bridge.fall_time);
    try std.testing.expectEqual(to, scene.pursuitTarget(from, to, false, null));
}

fn distanceTo(reached: []const Routes.Candidate, point: usize) f32 {
    for (reached) |r| if (r.point == point) return r.length;
    return std.math.inf(f32);
}

test "a detour around blocks takes the shortest clear approach, the lowest waypoint on a tie" {
    const scene = try arena.testArena();
    defer scene.destroy();
    var w = try map_bundle.loadBundled(map_bundle.fixture_map);
    defer w.deinit();
    try scene.load(&w);
    const layout = scene.loaded_layout;
    const nav = &scene.navigation;
    const pillar = scene.gates()[0].pillars().get(0);
    var detours: usize = 0;
    for (0..9) |a| for (0..9) |b| {
        const from = v(pillar.x - 4 + @as(f32, @floatFromInt(a)), 0, pillar.z - 3);
        const to = v(pillar.x - 4 + @as(f32, @floatFromInt(b)), 0, pillar.z + 3);
        if (clearWalkIn(layout, from, to) or !clearWalkIn(layout, from, from)) continue;
        var best = std.math.inf(f32);
        var expected = to;
        for (nav.routes.points, 0..) |p, i| {
            const rest = distanceTo(nav.routes.toGoal(layout, to), i);
            const approach = distXZ(from, p);
            if (approach < touch_eps or approach + rest >= best or !clearWalkIn(layout, from, p)) continue;
            best = approach + rest;
            expected = p;
        }
        try std.testing.expectEqual(expected, nav.routeAroundBlocks(layout, scene.groundMap(), from, to, true, null));
        detours += @intFromBool(!std.meta.eql(expected, to));
    };
    try std.testing.expect(detours > 0);
}

test "pursuit sees the uphill edge of an arch before its center" {
    var map = world.World{};
    defer map.deinit();
    terrain.paint(&map, -0.5, 0.5, 0, 5, 1);
    _ = try map.add(.{ .kind = .ramp, .x = 0, .z = 0, .yaw = 90, .shape = .{ .w = 2, .d = 0.5 } });
    _ = try map.add(.{ .kind = .arch, .x = -0.55, .z = 0, .shape = .{ .w = 3, .d = 0.44, .top = 4.2 } });
    const scene = try arena.Arena.loaded(&map);
    defer scene.destroy();

    const from = v(0, scene.rise(0, 1.5), 1.5);
    const to = v(0, scene.rise(0, -1.5), -1.5);
    try std.testing.expect(scene.groundMap().direct(.{ from.x, from.y, from.z }, .{ to.x, to.z }));
    try std.testing.expect(raisedObstruction(scene.loaded_layout, scene.groundMap(), from, to, null) != null);
    try std.testing.expect(!std.meta.eql(to, scene.pursuitTarget(from, to, false, null)));
}

test "pursuit rejects a shorter waypoint behind a cliff" {
    var map = world.World{ .floor_w = 12, .floor_d = 12 };
    defer map.deinit();
    terrain.paint(&map, 1, 2.5, -1.5, 1.5, 1);
    _ = try map.add(.{ .kind = .boulder, .x = 0, .z = 0 });
    const scene = try arena.Arena.loaded(&map);
    defer scene.destroy();

    const from = v(0.49, 0, -3);
    const goal = v(0.49, 0, 3);
    const ground = scene.groundMap();
    try std.testing.expect(ground.direct(.{ from.x, from.y, from.z }, .{ goal.x, goal.z }));
    const first = scene.pursuitTarget(from, goal, false, null);
    try std.testing.expect(first.x < 0);
    try std.testing.expect(ground.direct(.{ from.x, from.y, from.z }, .{ first.x, first.z }));
}

test "pursuit walks around a closed iron gate and through an open one" {
    var map = world.World{ .floor_w = 12, .floor_d = 12 };
    defer map.deinit();
    _ = try map.add(.{ .kind = .iron_gate, .x = 0, .z = 0 });
    const scene = try arena.Arena.loaded(&map);
    defer scene.destroy();

    const from = v(0, 0, -2);
    const goal = v(0, 0, 2);
    const stride: f32 = 0.05;
    var pos = from;
    for (0..800) |_| {
        const next = scene.pursuitTarget(pos, goal, false, null);
        const step = calc.dirXZ(pos, next).scale(@min(stride, distXZ(pos, next)));
        pos = scene.move(pos, pos.add(step));
        if (distXZ(pos, goal) <= stride) break;
    }
    try std.testing.expect(distXZ(pos, goal) <= stride);

    scene.openGate(0);
    scene.advanceGates(arena.Gate.lift_time);
    try std.testing.expectEqual(goal, scene.pursuitTarget(from, goal, false, null));
}

test "pursuit routes around successive walls on uneven terrain" {
    var map = world.World{ .floor_w = 12, .floor_d = 12 };
    defer map.deinit();
    terrain.paint(&map, 4, 5, -2.5, -1.5, 1);
    terrain.paint(&map, -5, -4, 1.5, 2.5, 1);
    const shape = placement.Shape{ .w = 5, .d = 0.45, .top = 2 };
    _ = try map.add(.{ .kind = .wall, .x = 1, .z = -2, .shape = shape });
    _ = try map.add(.{ .kind = .wall, .x = -1, .z = 2, .shape = shape });
    const scene = try arena.Arena.loaded(&map);
    defer scene.destroy();
    try std.testing.expectEqual(@as(usize, 2), scene.loaded_layout.uneven_ruins.count());

    var pos = v(0, 0, -4);
    const goal = v(0, 0, 4);
    const stride: f32 = 0.05;
    for (0..800) |_| {
        const next = scene.pursuitTarget(pos, goal, false, null);
        const step = calc.dirXZ(pos, next).scale(@min(stride, distXZ(pos, next)));
        pos = scene.grounded(scene.move(pos, pos.add(step)));
        if (distXZ(pos, goal) <= stride) break;
    }
    try std.testing.expect(distXZ(pos, goal) <= stride);
}

test "chasers on a small shared budget finish a long search and classify a stranded start over many ticks" {
    var w = world.World{ .floor_w = terrain_grid.max_floor, .floor_d = terrain_grid.max_floor };
    defer w.deinit();
    terrain.paint(&w, -2, 2, -40, 40, 1);
    terrain.paint(&w, 20, 22, 20, 22, -1);
    const scene = try arena.Arena.loaded(&w);
    defer scene.destroy();
    const nav = &scene.navigation;
    const ground = scene.groundMap();
    const from = v(-60, 0, 0.25);
    const to = v(60, 0, 0.25);
    const whole = nav.terrainWaypoint(ground, from, to, false, null).?;
    nav.searches[0].goal = null;
    var plan = Pursuit{};
    var returning = Pursuit{};
    var ticks: usize = 0;
    const found = while (ticks < 10_000) : (ticks += 1) {
        nav.spare = 512;
        if (nav.terrainWaypoint(ground, from, to, false, &plan)) |p| break p;
        const held = nav.searches[0].goal;
        try std.testing.expectEqual(@as(usize, 0), nav.spare);
        const home = v(40, 0, 25);
        try std.testing.expect(nav.terrainWaypoint(ground, from, home, false, &returning) == null);
        try std.testing.expectEqual(held, nav.searches[0].goal);
    } else return error.SearchNeverFinished;
    try std.testing.expect(ticks > 0);
    try std.testing.expectEqual(whole, found);
    const trapped = v(21, -terrain.step, 21);
    var stuck = Pursuit{};
    ticks = 0;
    while (nav.searches[0].classify != .ready) : (ticks += 1) {
        if (ticks == 10_000) return error.ClassifyNeverFinished;
        nav.spare = 512;
        try std.testing.expect(nav.terrainWaypoint(ground, trapped, to, false, &stuck) == null);
    }
    try std.testing.expect(ticks > 1);
    nav.spare = 0;
    try std.testing.expect(nav.terrainWaypoint(ground, trapped, from, false, &stuck) == null);
}
fn walledFloor(side: f32, gap: f32) world.World {
    var w = world.World{ .floor_w = side, .floor_d = side };
    terrain.paint(&w, -2, 2, -side / 2, gap - 4, 3);
    terrain.paint(&w, -2, 2, gap, side / 2, 3);
    return w;
}

fn ticksUntilIdle(nav: *Navigation, ground: *const terrain.Ground, chasers: []Pursuit, from: []const V, to: []const V) !usize {
    for (0..10_000) |tick| {
        nav.refill();
        for (chasers, from, to) |*chaser, here, there| try std.testing.expect(nav.terrainWaypoint(ground, here, there, false, chaser) == null);
        if (nav.spare == search_budget) return tick;
    }
    return error.SearchNeverFinished;
}

test "a foe whose only route leaves the searched area stands still and stops searching, however the hero paces" {
    var near = walledFloor(terrain_grid.max_floor, 100);
    defer near.deinit();
    const reachable = try arena.Arena.loaded(&near);
    defer reachable.destroy();
    const from = v(-6, 0, 0.25);
    const to = v(6, 0, 0.25);
    try std.testing.expect(reachable.navigation.terrainWaypoint(reachable.groundMap(), from, to, false, null) != null);
    var far = walledFloor(terrain_grid.max_floor, terrain_paths.search_side * terrain_grid.cell);
    defer far.deinit();
    const scene = try arena.Arena.loaded(&far);
    defer scene.destroy();
    const nav = &scene.navigation;
    const ground = scene.groundMap();
    var plan = Pursuit{};
    _ = try ticksUntilIdle(nav, ground, (&plan)[0..1], &.{from}, &.{to});
    try std.testing.expectEqual(from, scene.pursuitTarget(from, to, false, &plan));
    for (0..200) |k| {
        const angle = @as(f32, @floatFromInt(k)) * 0.3;
        nav.refill();
        try std.testing.expect(nav.terrainWaypoint(ground, from, v(12 + 8 * @cos(angle), 0, 8 * @sin(angle)), false, &plan) == null);
        try std.testing.expectEqual(search_budget, nav.spare);
    }
}

test "foes stranded from goals too far apart to share an area all stop searching" {
    var map = walledFloor(terrain_grid.max_floor, terrain_grid.max_floor);
    defer map.deinit();
    const scene = try arena.Arena.loaded(&map);
    defer scene.destroy();
    const spread = terrain_grid.max_floor / 2 - 20;
    var chasers: [2]Pursuit = @splat(.{});
    const from = [_]V{ v(-6, 0, -spread), v(-6, 0, spread) };
    const to = [_]V{ v(6, 0, -spread), v(6, 0, spread) };
    _ = try ticksUntilIdle(&scene.navigation, scene.groundMap(), &chasers, &from, &to);
    scene.navigation.invalidateTerrain();
    try std.testing.expect(try ticksUntilIdle(&scene.navigation, scene.groundMap(), &chasers, &from, &to) > 0);
}

fn heldBytes(value: anytype) usize {
    const T = @TypeOf(value);
    return switch (@typeInfo(T)) {
        .pointer => |p| if (p.size == .slice) value.len * @sizeOf(p.child) else 0,
        .@"struct" => |s| blk: {
            if (@hasField(T, "items") and @hasField(T, "capacity")) break :blk 0;
            if (T == std.DynamicBitSetUnmanaged) break :blk value.bit_length / 8;
            var bytes: usize = 0;
            inline for (s.fields) |f| if (!f.is_comptime) {
                bytes += heldBytes(@field(value, f.name));
            };
            break :blk bytes;
        },
        .array => blk: {
            var bytes: usize = 0;
            for (value) |item| bytes += heldBytes(item);
            break :blk bytes;
        },
        else => 0,
    };
}

test "route searches hold the same memory on every floor wider than their area" {
    var held: ?usize = null;
    for ([_]f32{ terrain_grid.max_floor / 2, terrain_grid.max_floor }) |side| {
        var map = walledFloor(side, side / 2);
        defer map.deinit();
        const scene = try arena.Arena.loaded(&map);
        defer scene.destroy();
        var plan = Pursuit{};
        _ = try ticksUntilIdle(&scene.navigation, scene.groundMap(), (&plan)[0..1], &.{v(-6, 0, 0.25)}, &.{v(6, 0, 0.25)});
        const bytes = heldBytes(scene.navigation.searches[0].paths) + heldBytes(scene.navigation.searches[0].regions);
        try std.testing.expect(bytes > 0);
        if (held) |h| try std.testing.expectEqual(h, bytes);
        held = bytes;
    }
}

test "reachable detours skip region classification and a stranded start needs one failed search" {
    var w = world.World{ .floor_w = 8, .floor_d = 8 };
    const pit = terrain.cellAt(0.25, 0.25).?;
    w.terrain.levels.put(pit, -1);
    const scene = try arena.Arena.loaded(&w);
    defer scene.destroy();
    const nav = &scene.navigation;
    const ground = scene.groundMap();
    const from = v(-1.25, 0, 0.25);
    const to = v(1.75, 0, 0.25);
    try std.testing.expect(!ground.direct(.{ from.x, from.y, from.z }, .{ to.x, to.z }));
    try std.testing.expect(nav.terrainWaypoint(ground, from, to, false, null) != null);
    try std.testing.expectEqual(.unneeded, nav.searches[0].classify);
    const trapped = v(0.25, -terrain.step, 0.25);
    try std.testing.expect(nav.terrainWaypoint(ground, trapped, to, false, null) == null);
    try std.testing.expectEqual(.ready, nav.searches[0].classify);
    try std.testing.expect(nav.terrainWaypoint(ground, trapped, from, false, null) == null);
    try std.testing.expectEqual(terrain.cellAt(to.x, to.z), nav.searches[0].goal);
    try std.testing.expect(nav.terrainWaypoint(ground, from, to, false, null) != null);
}

test "a pursuit across the open floor expands a corridor, not the floor around its goal" {
    var w = world.World{ .floor_w = terrain_grid.max_floor, .floor_d = terrain_grid.max_floor };
    defer w.deinit();
    terrain.paint(&w, -2, 2, -40, 40, 1);
    const scene = try arena.Arena.loaded(&w);
    defer scene.destroy();
    const ground = scene.groundMap();
    const from = v(-60, 0, 0.25);
    const to = v(60, 0, 0.25);
    const detour = scene.navigation.terrainWaypoint(ground, from, to, false, null).?;
    try std.testing.expect(detour.x != to.x);
    const route = &scene.navigation.searches[0].paths;
    const touched = route.touched.items.len;
    const span = (to.x - from.x) / terrain.cell;
    try std.testing.expect(@as(f32, @floatFromInt(touched)) < span * span);
}

test "pursuit rejects a ramp too steep for the body and keeps the downhill cliff detour" {
    var w = world.World{ .floor_w = 24, .floor_d = 8 };
    defer w.deinit();
    terrain.paint(&w, 2.5, 12, -4, 4, 2);
    _ = try w.add(.{ .kind = .ramp, .x = 0, .z = 0, .shape = .{ .w = 2.5, .d = 2 } });
    const scene = try arena.Arena.loaded(&w);
    defer scene.destroy();
    const ground = scene.groundMap();
    const low = v(-3.5, 0, 0.25);
    const high = v(3.5, 2 * terrain.step, 0.25);
    for ([_]V{ low, high }, [_]V{ high, low }) |from, to| {
        try std.testing.expect(!ground.direct(.{ from.x, from.y, from.z }, .{ to.x, to.z }));
        var pos = from;
        var fall: f32 = 0;
        const dx = 0.05 * std.math.sign(to.x - from.x);
        for (0..160) |_| {
            pos = scene.move(pos, v(pos.x + dx, pos.y, pos.z));
            scene.settle(&pos, &fall, @import("driver.zig").frame_dt);
        }
        try std.testing.expect(pos.x * from.x > 0);
    }
    try std.testing.expect(scene.navigation.terrainWaypoint(ground, low, high, false, null) == null);
    const detour = scene.navigation.terrainWaypoint(ground, high, low, false, null).?;
    try std.testing.expect(detour.z != high.z);
}

test "pursuit routes around a gap narrower than the walking body" {
    var w = world.World{ .floor_w = 16, .floor_d = 16 };
    var cells = terrain.Window.around(0, 0, 3, 2).cells();
    while (cells.next()) |c| {
        const m = terrain.center(c);
        if (@abs(m[1]) < 2 and (m[0] < 0 or m[0] > terrain.cell)) w.terrain.levels.put(c, 1);
    }
    const scene = try arena.Arena.loaded(&w);
    defer scene.destroy();
    const from = v(0.25, 0, -4);
    const to = v(0.25, 0, 4);
    const ground = scene.groundMap();
    try std.testing.expect(!ground.clear(0.25, 0, arena.body_clearance, terrain.climb));
    try std.testing.expect(!ground.direct(.{ from.x, from.y, from.z }, .{ to.x, to.z }));
    const next = scene.navigation.terrainWaypoint(ground, from, to, false, null).?;
    try std.testing.expect(next.x != from.x);
    const route = &scene.navigation.searches[0].paths;
    const goal = terrain.cellAt(to.x, to.z).?;
    const gap = terrain.cellAt(0.25, 0.25).?;
    try std.testing.expect(std.math.isInf(route.distance(gap)));
    var c = terrain.cellAt(from.x, from.z).?;
    while (c != goal) {
        const point = ground.routePoint(c);
        try std.testing.expect(ground.clear(point[0], point[1], arena.body_clearance, terrain.climb));
        try std.testing.expect(route.distance(route.after(c)) < route.distance(c));
        c = route.after(c);
    }
    var pos = from;
    for (0..600) |_| {
        if (distXZ(pos, to) < 0.1) break;
        const target = scene.pursuitTarget(pos, to, false, null);
        const length = distXZ(pos, target);
        if (length < 0.0001) break;
        const step = @min(1, 0.05 / length);
        pos = scene.move(pos, v(std.math.lerp(pos.x, target.x, step), pos.y, std.math.lerp(pos.z, target.z, step)));
    }
    try std.testing.expect(distXZ(pos, to) < 0.1);
    try scene.loadEditor(&w);
    try scene.loadEditor(&w);
    try std.testing.expect(!scene.groundMap().route_blocked.isSet(gap));
    try scene.loadPlayable(&w, from);
    try std.testing.expect(scene.groundMap().route_blocked.isSet(gap));
}

test "a detour on a layout whose waypoints were never built finds no route instead of indexing an empty graph" {
    var map = world.World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .wall, .x = 0, .z = 0, .shape = .{ .w = 2, .d = 0.45, .top = 2 } });
    const scene = try arena.Arena.create();
    defer scene.destroy();
    try scene.loadEditor(&map);
    const from = v(0, 0, -2);
    const to = v(0, 0, 2);
    try std.testing.expect(!clearWalkIn(scene.loaded_layout, from, to));
    try std.testing.expect(!scene.navigation.routes_dirty and scene.navigation.routes.points.len == 0);
    try std.testing.expectEqual(0, scene.navigation.routes.toGoal(scene.loaded_layout, to).len);
    try std.testing.expect(scene.navigation.routeAroundBlocks(scene.loaded_layout, scene.groundMap(), from, to, true, null) == null);
    var plan = Pursuit{};
    try std.testing.expectEqual(to, scene.pursuitTarget(from, to, false, &plan));
    try std.testing.expectEqual(.shut, plan.way);
}

test "waypoint routes match a full search over leash hops and reuse alternating exact goals" {
    const scene = try arena.testArena();
    defer scene.destroy();
    var w = try map_bundle.loadBundled(map_bundle.fixture_map);
    defer w.deinit();
    for (0..16) |i| {
        const x = @as(f32, @floatFromInt(i % 8)) * 6 - 21;
        const z = @as(f32, @floatFromInt(i / 8)) * 4 + 18;
        _ = try w.add(.{ .kind = .boulder, .x = x, .z = z });
    }
    try scene.loadEditor(&w);
    try std.testing.expectEqual(@as(usize, 0), scene.navigation.routes.points.len);
    try scene.load(&w);
    const n = scene.navigation.routes.points.len;
    try std.testing.expect(n > 2 * Routes.Hops.band);
    const pairs = try std.testing.allocator.alloc(f32, n * n);
    defer std.testing.allocator.free(pairs);
    for (scene.navigation.routes.points, 0..) |a, i| {
        for (scene.navigation.routes.points, pairs[i * n ..][0..n]) |b, *d| {
            d.* = if (distXZ(a, b) <= hop_reach and clearWalkIn(scene.loaded_layout, a, b)) distXZ(a, b) else std.math.inf(f32);
        }
    }
    for (0..n) |k| {
        const through = pairs[k * n ..][0..n];
        for (0..n) |i| {
            const row = pairs[i * n ..][0..n];
            const to_k = row[k];
            for (row, through) |*d, from_k| d.* = @min(d.*, to_k + from_k);
        }
    }

    const pillar = scene.gates()[0].pillars().get(0);
    const face = pillar.z + pillar.d + arena.body_clearance;
    const inside = v(pillar.x, 0, face - 0.001);
    const outside = v(pillar.x, 0, face + 0.001);
    try std.testing.expectEqual(terrain.cellAt(inside.x, inside.z), terrain.cellAt(outside.x, outside.z));
    const inner = scene.navigation.routes.toGoal(scene.loaded_layout, inside);
    try std.testing.expectEqual(0, inner.len);
    const outer = scene.navigation.routes.toGoal(scene.loaded_layout, outside);
    try std.testing.expect(outer.len != 0);
    for (0..n) |i| {
        const actual = distanceTo(outer, i);
        var expected = std.math.inf(f32);
        for (scene.navigation.routes.points, pairs[i * n ..][0..n]) |p, cost| {
            if (distXZ(p, outside) <= hop_reach and clearWalkIn(scene.loaded_layout, p, outside)) expected = @min(expected, cost + distXZ(p, outside));
        }
        if (expected > path_reach) {
            try std.testing.expect(std.math.isInf(actual));
        } else try std.testing.expectApproxEqAbs(expected, actual, 1e-3);
    }
    const searched = scene.navigation.routes.goals;
    try std.testing.expectEqual(0, scene.navigation.routes.toGoal(scene.loaded_layout, inside).len);
    try std.testing.expect(outer.ptr == scene.navigation.routes.toGoal(scene.loaded_layout, outside).ptr);
    for (searched[0..2], scene.navigation.routes.goals[0..2]) |a, b| try std.testing.expectEqual([2]f32{ a.?.x, a.?.z }, .{ b.?.x, b.?.z });
    try std.testing.expect(scene.navigation.routes.goals[2] == null);
}

test "a settled terrain route is no longer than any legal step to a settled neighbour" {
    var map = try map_bundle.loadBundled(map_bundle.terrain_fixture);
    defer map.deinit();
    const scene = try arena.Arena.loaded(&map);
    defer scene.destroy();
    const g = scene.groundMap();
    const paths = try std.testing.allocator.create(terrain_paths.Paths);
    defer std.testing.allocator.destroy(paths);
    paths.* = .{};
    defer paths.deinit();
    try paths.build(g, terrain_paths.Paths.cellOf(g, .{ 0, g.rise(0, 0), 0 }).?, true);
    var steps: usize = 0;
    var walkers: usize = 0;
    for (paths.touched.items) |cell| {
        const a: usize = cell;
        walkers += @intFromBool(paths.ladderFrom(a) == null and paths.distance(a) != 0);
        for ([_]isize{ -1, 0, 1 }) |di| for ([_]isize{ -1, 0, 1 }) |dj| {
            const b = terrain_paths.Paths.move(g, a, di, dj) orelse continue;
            if (b == a) continue;
            const cost = terrain_paths.Paths.stepCost(di, dj);
            try std.testing.expect(paths.distance(a) <= paths.distance(b) + cost);
            if (paths.ladderFrom(a) == null and paths.after(a) == b and paths.distance(a) != 0) {
                try std.testing.expectEqual(paths.distance(b) + cost, paths.distance(a));
                steps += 1;
            }
        };
    }
    try std.testing.expect(walkers > 0);
    try std.testing.expectEqual(walkers, steps);
}
