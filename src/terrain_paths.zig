const std = @import("std");
const terrain = @import("terrain.zig");

const coords = lattice.coords;
const cellAt = lattice.cellAt;
const turnOf = terrain.turnOf;
const stride_reach = terrain.stride_reach;
const onFloor = terrain.onFloor;
const neighbor = terrain.neighbor;
const max_ladders = terrain.max_ladders;
const count = terrain.count;
const lattice = terrain.lattice;
const climb_speed = terrain.climb_speed;
const center = terrain.center;
const LadderId = terrain.LadderId;
const Ladder = terrain.Ladder;
const Ground = terrain.Ground;
const CellSet = terrain.CellSet;
const CellId = terrain.CellId;

pub fn gridDistance(a: usize, b: usize) f32 {
    const p = coords(a);
    const q = coords(b);
    const di: f32 = @floatFromInt(@max(p[0], q[0]) - @min(p[0], q[0]));
    const dj: f32 = @floatFromInt(@max(p[1], q[1]) - @min(p[1], q[1]));
    return @max(di, dj) + (std.math.sqrt2 - 1) * @min(di, dj);
}

pub const Paths = struct {
    dist: [count]f32 = undefined,
    next: [count]CellId = undefined,
    via: [count]LadderId = undefined,
    frontier: std.PriorityQueue(Item, void, Item.order) = .init(std.heap.page_allocator, {}),
    touched: ?std.ArrayList(CellId) = null,
    ground: *const Ground = undefined,
    ladders: bool = false,
    toward: ?usize = null,
    // Cells whose `dist` no later expansion can lower.
    final: CellSet = .empty,

    pub fn deinit(paths: *Paths) void {
        paths.frontier.deinit();
        if (paths.touched) |*t| t.deinit();
    }

    const Item = struct {
        c: CellId,
        d: f32,
        f: f32,

        // Break ties toward deeper cells to favor straight routes.
        fn order(_: void, a: Item, b: Item) std.math.Order {
            return switch (std.math.order(a.f, b.f)) {
                .eq => std.math.order(b.d, a.d),
                else => |o| o,
            };
        }

        fn before(a: Item, b: Item) bool {
            return order({}, a, b) == .lt;
        }

        fn heapify(items: []Item) void {
            var i = items.len / 2;
            while (i > 0) {
                i -= 1;
                var at = i;
                while (true) {
                    var least = at;
                    for ([_]usize{ 2 * at + 1, 2 * at + 2 }) |child| {
                        if (child < items.len and before(items[child], items[least])) least = child;
                    }
                    if (least == at) break;
                    std.mem.swap(Item, &items[at], &items[least]);
                    at = least;
                }
            }
        }
    };

    // Octile distance stays admissible because a rung costs more than a step.
    fn estimate(paths: *const Paths, c: usize) f32 {
        return gridDistance(c, paths.toward orelse return 0);
    }

    fn aim(paths: *Paths, target: ?usize) void {
        if (paths.toward == target) return;
        paths.toward = target;
        var kept: usize = 0;
        for (paths.frontier.items) |item| {
            if (item.d > paths.dist[item.c]) continue;
            paths.frontier.items[kept] = .{ .c = item.c, .d = item.d, .f = item.d + paths.estimate(item.c) };
            kept += 1;
        }
        paths.frontier.items.len = kept;
        Item.heapify(paths.frontier.items);
    }

    pub fn open(g: *const Ground, c: usize) bool {
        return onFloor(c, g.hx, g.hz) and !g.cells[c].flooded() and !g.route_blocked.isSet(c);
    }

    // Route a closed ramp's dry strip via its level open neighbor.
    pub fn cellOf(g: *const Ground, p: [3]f32) ?usize {
        const c = cellAt(p[0], p[2]) orelse return null;
        if (open(g, c)) return c;
        var best = c;
        var nearest = std.math.inf(f32);
        for (0..grid_moves) |k| {
            const di, const dj = gridMove(k) orelse continue;
            const b = neighbor(c, di, dj) orelse continue;
            if (!open(g, b) or @abs(g.cells[b].at(b, p[0], p[2]) - p[1]) > stride_reach) continue;
            const m = center(b);
            const d = (m[0] - p[0]) * (m[0] - p[0]) + (m[1] - p[2]) * (m[1] - p[2]);
            if (d < nearest) {
                nearest = d;
                best = b;
            }
        }
        return best;
    }

    fn stride(g: *const Ground, a: usize, b: usize) bool {
        const ma = center(a);
        const mb = center(b);
        const x = (ma[0] + mb[0]) / 2;
        const z = (ma[1] + mb[1]) / 2;
        return g.cells[b].at(b, x, z) <= g.cells[a].at(a, x, z) + stride_reach;
    }

    const grid_moves = 9;

    fn gridMove(k: usize) ?[2]isize {
        const di = @as(isize, @intCast(k % 3)) - 1;
        const dj = @as(isize, @intCast(k / 3)) - 1;
        return if (di == 0 and dj == 0) null else .{ di, dj };
    }

    pub fn stepCost(di: isize, dj: isize) f32 {
        return if (di != 0 and dj != 0) std.math.sqrt2 else 1;
    }

    fn rung(g: *const Ground, l: Ladder, c: usize) ?usize {
        if (!l.usable) return null;
        const other = if (c == l.top) l.foot else if (c == l.foot) l.top else return null;
        return if (open(g, other)) other else null;
    }

    pub fn move(g: *const Ground, a: usize, di: isize, dj: isize) ?usize {
        const b = neighbor(a, di, dj) orelse return null;
        return if (open(g, b) and canMoveBetween(g, a, b, di, dj)) b else null;
    }

    fn canMoveBetween(g: *const Ground, a: usize, b: usize, di: isize, dj: isize) bool {
        if (!stride(g, a, b)) return false;
        if (di == 0 or dj == 0) return true;
        return move(g, a, di, 0) != null and move(g, a, 0, dj) != null and clearCorner(g, a, b, di, dj);
    }

    fn clearCorner(g: *const Ground, a: usize, b: usize, di: isize, dj: isize) bool {
        if ((g.corners[a] != 0 and g.bend(a, turnOf(di, dj)) != null) or
            (g.corners[b] != 0 and g.bend(b, turnOf(-di, -dj)) != null))
        {
            const from = g.routePoint(a);
            return g.direct(.{ from[0], g.rise(from[0], from[1]), from[1] }, g.routePoint(b));
        }
        return true;
    }

    pub fn start(paths: *Paths, g: *const Ground, goal: usize, ladders: bool) error{OutOfMemory}!void {
        paths.ground = g;
        paths.ladders = ladders;
        if (paths.touched) |*t| {
            for (t.items) |c| {
                paths.dist[c] = std.math.inf(f32);
                paths.via[c] = -1;
            }
            t.clearRetainingCapacity();
        } else {
            @memset(&paths.dist, std.math.inf(f32));
            @memset(&paths.via, -1);
            paths.touched = .init(std.heap.page_allocator);
        }
        try paths.touched.?.append(@intCast(goal));
        paths.dist[goal] = 0;
        paths.next[goal] = @intCast(goal);
        paths.frontier.clearRetainingCapacity();
        paths.toward = null;
        paths.final = .empty;
        try paths.frontier.add(.{ .c = @intCast(goal), .d = 0, .f = 0 });
    }

    pub fn build(paths: *Paths, g: *const Ground, goal: usize, ladders: bool) error{OutOfMemory}!void {
        try paths.start(g, goal, ladders);
        _ = try paths.settle(null, null);
    }

    // False on budget exhaustion. The next call resumes here.
    pub fn reach(paths: *Paths, c: usize, spare: ?*usize) error{OutOfMemory}!bool {
        if (paths.final.isSet(c)) return true;
        const top = paths.frontier.peek() orelse return true;
        if (spare) |budget| {
            if (budget.* == 0 and std.math.isInf(paths.dist[c]) and top.d <= paths.dist[top.c]) return false;
        }
        paths.aim(c);
        if (!try paths.settle(c, spare)) return false;
        paths.final.set(c);
        return true;
    }

    fn settle(paths: *Paths, until: ?usize, spare: ?*usize) error{OutOfMemory}!bool {
        const g = paths.ground;
        while (paths.frontier.peek()) |top| {
            if (until) |c| if (top.f >= paths.dist[c]) break;
            if (spare) |s| if (s.* == 0) return false;
            const item = paths.frontier.remove();
            const b: usize = item.c;
            if (item.d > paths.dist[b]) continue;
            if (spare) |s| s.* -= 1;
            paths.final.set(b);
            if (open(g, b)) {
                for (0..grid_moves) |k| {
                    const di, const dj = gridMove(k) orelse continue;
                    const a = neighbor(b, di, dj) orelse continue;
                    if (paths.final.isSet(a) or !open(g, a)) continue;
                    const d = item.d + stepCost(di, dj);
                    if (d >= paths.dist[a] or !canMoveBetween(g, a, b, -di, -dj)) continue;
                    try paths.relax(a, b, d, -1);
                }
            }
            if (!paths.ladders or !g.ladder_cells.isSet(b)) continue;
            for (g.ladders.constSlice(), 0..) |l, n| {
                const a = rung(g, l, b) orelse continue;
                if (paths.final.isSet(a)) continue;
                try paths.relax(a, b, item.d + 2 + (l.high - l.low) / climb_speed, @intCast(n));
            }
        }
        return true;
    }

    fn relax(paths: *Paths, a: usize, b: usize, d: f32, via: LadderId) error{OutOfMemory}!void {
        if (d >= paths.dist[a]) return;
        if (std.math.isInf(paths.dist[a])) try paths.touched.?.append(@intCast(a));
        paths.dist[a] = d;
        paths.next[a] = @intCast(b);
        paths.via[a] = via;
        try paths.frontier.add(.{ .c = @intCast(a), .d = d, .f = d + paths.estimate(a) });
    }
};

pub const Regions = struct {
    of: [count]CellId = undefined,
    rank: [count]CellId = undefined,
    low: [count]CellId = undefined,
    held: [count]CellId = undefined,
    calls: [count]Call = undefined,
    ladders: bool = false,
    // Grouped into << 32 | from pairs. into_first[r] starts incoming edges for r.
    links: std.ArrayListUnmanaged(u64) = .{},
    into_first: std.ArrayListUnmanaged(u32) = .{},
    reaching: std.DynamicBitSetUnmanaged = .{},
    target: ?Target = null,
    walk: ?Walk = null,

    const Walk = struct {
        roots: ?terrain.Window.Cells = null,
        top: usize = 0,
        held: usize = 0,
        next_rank: u32 = 1,
        regions: u32 = 0,
        paid: usize = 0,
    };
    const Target = union(enum) { region: CellId, closed: usize };
    const Call = struct { c: CellId, edge: u8, exits: Exits = undefined };
    const Exits = packed struct {
        left: bool,
        right: bool,
        up: bool,
        down: bool,

        fn from(g: *const Ground, a: usize) Exits {
            return .{
                .left = Paths.move(g, a, -1, 0) != null,
                .right = Paths.move(g, a, 1, 0) != null,
                .up = Paths.move(g, a, 0, -1) != null,
                .down = Paths.move(g, a, 0, 1) != null,
            };
        }

        fn allows(e: Exits, di: isize, dj: isize) bool {
            return (di == 0 or (if (di < 0) e.left else e.right)) and
                (dj == 0 or (if (dj < 0) e.up else e.down));
        }
    };
    comptime {
        std.debug.assert(Paths.grid_moves + max_ladders <= std.math.maxInt(u8));
    }
    pub const none = std.math.maxInt(CellId);
    const grid_moves = Paths.grid_moves;
    const gpa = std.heap.page_allocator;

    pub fn deinit(r: *Regions) void {
        r.links.deinit(gpa);
        r.into_first.deinit(gpa);
        r.reaching.deinit(gpa);
    }

    pub fn reaches(r: *Regions, g: *const Ground, start: usize, goal: usize) bool {
        if (start == goal) return true;
        const from = r.of[start];
        if (from == none) return false;
        const target: Target = if (r.of[goal] != none) .{ .region = r.of[goal] } else .{ .closed = goal };
        if (r.target == null or !std.meta.eql(r.target.?, target)) r.gather(g, target);
        return r.reaching.isSet(from);
    }

    fn gather(r: *Regions, g: *const Ground, target: Target) void {
        r.target = target;
        r.reaching.unsetAll();
        var stack: usize = 0;
        switch (target) {
            .region => |region| r.mark(region, &stack),
            // Nothing steps onto a closed cell, but a ladder still lands on it.
            .closed => |goal| if (r.ladders) for (g.ladders.constSlice()) |l| {
                const a = Paths.rung(g, l, goal) orelse continue;
                if (r.of[a] != none) r.mark(r.of[a], &stack);
            },
        }
        const links = r.links.items;
        while (stack > 0) {
            stack -= 1;
            const into = r.held[stack];
            for (links[r.into_first.items[into]..r.into_first.items[into + 1]]) |l| r.mark(@truncate(l), &stack);
        }
    }

    fn link(into: CellId, from: usize) u64 {
        return @as(u64, into) << 32 | @as(u64, from);
    }

    fn mark(r: *Regions, region: CellId, stack: *usize) void {
        if (r.reaching.isSet(region)) return;
        r.reaching.set(region);
        r.held[stack.*] = region;
        stack.* += 1;
    }

    fn edge(g: *const Ground, call: *Call, k: usize) ?usize {
        const a: usize = call.c;
        if (k < grid_moves) {
            if (k == 0) call.exits = .from(g, a);
            const di, const dj = Paths.gridMove(k) orelse return null;
            if (!call.exits.allows(di, dj)) return null;
            const b = neighbor(a, di, dj).?;
            if (di == 0 or dj == 0) return b;
            return if (Paths.open(g, b) and Paths.stride(g, a, b) and Paths.clearCorner(g, a, b, di, dj)) b else null;
        }
        return Paths.rung(g, g.ladders.constSlice()[k - grid_moves], a);
    }

    pub fn build(r: *Regions, g: *const Ground, ladders: bool) error{OutOfMemory}!void {
        r.begin(ladders);
        _ = try r.advance(g, null);
    }

    pub fn begin(r: *Regions, ladders: bool) void {
        @memset(&r.rank, 0);
        @memset(&r.of, none);
        r.ladders = ladders;
        r.target = null;
        r.links.clearRetainingCapacity();
        r.walk = .{};
    }

    // Iterative Tarjan SCC. Each spare unit funds one cell's moves.
    pub fn advance(r: *Regions, g: *const Ground, spare: ?*usize) error{OutOfMemory}!bool {
        const w = if (r.walk) |*w| w else return true;
        if (w.roots == null) w.roots = g.floorWindow().cells();
        const roots = &w.roots.?;
        const span = grid_moves + if (r.ladders) g.ladders.len else 0;
        while (true) {
            if (w.top == 0) {
                const root = roots.next() orelse break;
                if (r.rank[root] != 0 or !Paths.open(g, root)) continue;
                r.enter(root, w);
            }
            while (w.top > 0) {
                const call = &r.calls[w.top - 1];
                const a: usize = call.c;
                if (call.edge < span) {
                    if (w.paid == 0) {
                        if (!spend(spare)) return false;
                        w.paid = span;
                    }
                    if (call.edge >= grid_moves and !g.ladder_cells.isSet(a)) {
                        const skipped = @min(w.paid, span - call.edge);
                        w.paid -= skipped;
                        call.edge += @intCast(skipped);
                        continue;
                    }
                    w.paid -= 1;
                    const k = call.edge;
                    call.edge += 1;
                    const b = edge(g, call, k) orelse continue;
                    if (r.rank[b] == 0) {
                        r.enter(b, w);
                    } else if (r.of[b] == none) {
                        r.low[a] = @min(r.low[a], r.rank[b]);
                    } else try r.links.append(gpa, link(r.of[b], a));
                    continue;
                }
                w.top -= 1;
                if (r.low[a] == r.rank[a]) {
                    while (true) {
                        w.held -= 1;
                        const m = r.held[w.held];
                        r.of[m] = w.regions;
                        if (m == a) break;
                    }
                    w.regions += 1;
                }
                if (w.top > 0) {
                    const parent = r.calls[w.top - 1].c;
                    if (r.of[a] != none) {
                        try r.links.append(gpa, link(r.of[a], parent));
                    } else r.low[parent] = @min(r.low[parent], r.low[a]);
                }
            }
        }
        const regions = w.regions;
        r.walk = null;
        try r.into_first.resize(gpa, regions + 1);
        r.groupLinks(regions);
        try r.reaching.resize(gpa, regions, false);
        return true;
    }

    fn groupLinks(r: *Regions, regions: usize) void {
        const first = r.into_first.items;
        const links = r.links.items;
        const next = r.rank[0..regions];
        const seen = r.low[0..regions];
        @memset(first, 0);
        for (links) |l| first[(l >> 32) + 1] += 1;
        for (0..regions) |i| first[i + 1] += first[i];
        @memcpy(next, first[0..regions]);
        @memset(seen, none);
        var kept: u32 = 0;
        for (0..regions) |i| {
            const end = first[i + 1];
            while (next[i] < end) {
                const into = links[next[i]] >> 32;
                if (into != i) std.mem.swap(u64, &links[next[i]], &links[next[into]]);
                next[into] += 1;
            }
            const start = first[i];
            first[i] = kept;
            for (links[start..end]) |l| {
                const from = r.of[@as(CellId, @truncate(l))];
                if (seen[from] == i) continue;
                seen[from] = @intCast(i);
                links[kept] = link(@intCast(i), from);
                kept += 1;
            }
        }
        first[regions] = kept;
        r.links.shrinkRetainingCapacity(kept);
    }

    fn spend(spare: ?*usize) bool {
        const s = spare orelse return true;
        if (s.* == 0) return false;
        s.* -= 1;
        return true;
    }

    fn enter(r: *Regions, c: usize, w: *Walk) void {
        r.rank[c] = w.next_rank;
        r.low[c] = w.next_rank;
        w.next_rank += 1;
        r.held[w.held] = @intCast(c);
        w.held += 1;
        r.calls[w.top] = .{ .c = @intCast(c), .edge = 0 };
        w.top += 1;
    }
};
