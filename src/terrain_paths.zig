const std = @import("std");
const terrain = @import("terrain.zig");
const terrain_grid = @import("terrain_grid.zig");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const arena = @import("arena.zig");
const foe_ai = @import("foe_ai.zig");

const coords = lattice.coords;
const cellAt = lattice.cellAt;
const turnOf = terrain.turnOf;
const stride_reach = terrain.stride_reach;
const onFloor = terrain.onFloor;
const neighbor = terrain.neighbor;
const max_ladders = terrain.max_ladders;
const lattice = terrain.lattice;
const climb_speed = terrain.climb_speed;
const center = terrain.center;
const LadderId = terrain.LadderId;
const Ladder = terrain.Ladder;
const Ground = terrain.Ground;
const Extent = terrain.Extent;
const CellId = terrain.CellId;
const Window = terrain.Window;
const gpa = std.heap.page_allocator;

pub fn gridDistance(a: usize, b: usize) f32 {
    const p = coords(a);
    const q = coords(b);
    const di: f32 = @floatFromInt(@max(p[0], q[0]) - @min(p[0], q[0]));
    const dj: f32 = @floatFromInt(@max(p[1], q[1]) - @min(p[1], q[1]));
    return @max(di, dj) + (std.math.sqrt2 - 1) * @min(di, dj);
}

// How far from its goal a foe's shortest route goes on the shipped maps, at worst: under the start map's northern cliffs.
pub const longest_detour: f32 = 200;
const detour_cells: usize = @intFromFloat(longest_detour / terrain_grid.cell);
const chunk_cells = terrain_grid.chunk_cells;
pub const search_side = std.mem.alignForward(usize, 2 * (detour_cells + chunk_cells), chunk_cells);

pub fn searchArea(g: *const Ground, goal: usize) Extent {
    return areaOver(searchedFloor(g), goal);
}

fn areaOver(over: Window, goal: usize) Extent {
    const at = coords(goal);
    const across = searchSpan(over.i0, over.i1, at[0]);
    const down = searchSpan(over.j0, over.j1, at[1]);
    return .{ .i0 = across[0], .columns = across[1], .j0 = down[0], .rows = down[1] };
}

pub fn searchHolds(g: *const Ground, area: Extent, goal: usize) bool {
    if (area.isEmpty()) return false;
    const at = coords(goal);
    const wanted = (Window{ .i0 = at[0], .i1 = at[0], .j0 = at[1], .j1 = at[1] }).grow(detour_cells).clip(searchedFloor(g));
    return std.meta.eql(wanted, wanted.clip(area.window()));
}

fn searchedFloor(g: *const Ground) Window {
    return g.floorWindow().grow(1);
}

fn searchSpan(first: usize, last: usize, at: usize) [2]usize {
    if (last + 1 - first > search_side) return .{ terrain_grid.windowStart(first, last + 1, at, search_side, chunk_cells), search_side };
    const start = first / chunk_cells * chunk_cells;
    return .{ start, std.mem.alignForward(usize, last + 1, chunk_cells) - start };
}

fn hold(held: anytype, count: usize) error{OutOfMemory}!void {
    const T = std.meta.Elem(@TypeOf(held.*));
    if (held.len >= count) return;
    gpa.free(held.*);
    held.* = &.{};
    held.* = try gpa.alloc(T, count);
}

pub const Paths = struct {
    area: Extent = .{},
    dist: []f32 = &.{},
    next: []CellId = &.{},
    via: []LadderId = &.{},
    frontier: std.PriorityQueue(Item, void, Item.order) = .init(gpa, {}),
    touched: std.ArrayListUnmanaged(CellId) = .{},
    ground: *const Ground = undefined,
    ladders: bool = false,
    toward: ?usize = null,
    // Cells whose `dist` no later expansion can lower.
    final: std.DynamicBitSetUnmanaged = .{},

    pub fn distance(paths: *const Paths, c: usize) f32 {
        const n = paths.area.slot(c) orelse return std.math.inf(f32);
        return paths.dist[n];
    }

    pub fn after(paths: *const Paths, c: usize) usize {
        const n = paths.area.slot(c).?;
        return paths.next[n];
    }

    pub fn ladderFrom(paths: *const Paths, c: usize) ?usize {
        const n = paths.area.slot(c) orelse return null;
        const taken = paths.via[n];
        return if (taken < 0) null else @intCast(taken);
    }

    pub fn settled(paths: *const Paths, c: usize) bool {
        return paths.final.isSet(paths.area.slot(c) orelse return true);
    }

    fn cellBuffers(paths: *Paths) struct { *[]f32, *[]CellId, *[]LadderId } {
        return .{ &paths.dist, &paths.next, &paths.via };
    }

    pub fn deinit(paths: *Paths) void {
        paths.frontier.deinit();
        paths.touched.deinit(gpa);
        paths.final.deinit(gpa);
        inline for (paths.cellBuffers()) |buffer| gpa.free(buffer.*);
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
            if (item.d > paths.distance(item.c)) continue;
            paths.frontier.items[kept] = .{ .c = item.c, .d = item.d, .f = item.d + paths.estimate(item.c) };
            kept += 1;
        }
        paths.frontier.items.len = kept;
        Item.heapify(paths.frontier.items);
    }

    pub fn open(g: *const Ground, c: usize) bool {
        return onFloor(c, g.hx, g.hz) and !g.cells.at(c).flooded() and !g.route_blocked.isSet(c);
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
            if (!open(g, b) or @abs(g.cells.at(b).at(b, p[0], p[2]) - p[1]) > stride_reach) continue;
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
        return g.cells.at(b).at(b, x, z) <= g.cells.at(a).at(a, x, z) + stride_reach;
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
        if ((g.corners.at(a) != 0 and g.bend(a, turnOf(di, dj)) != null) or
            (g.corners.at(b) != 0 and g.bend(b, turnOf(-di, -dj)) != null))
        {
            const from = g.routePoint(a);
            return g.direct(.{ from[0], g.rise(from[0], from[1]), from[1] }, g.routePoint(b));
        }
        return true;
    }

    pub fn start(paths: *Paths, g: *const Ground, goal: usize, ladders: bool) error{OutOfMemory}!void {
        try paths.startIn(searchArea(g, goal), g, goal, ladders);
    }

    pub fn startIn(paths: *Paths, area: Extent, g: *const Ground, goal: usize, ladders: bool) error{OutOfMemory}!void {
        try paths.clearFor(area);
        paths.ground = g;
        paths.ladders = ladders;
        paths.frontier.clearRetainingCapacity();
        paths.toward = null;
        paths.final.unsetAll();
        const root = area.slot(goal) orelse return;
        try paths.touched.append(gpa, @intCast(goal));
        paths.dist[root] = 0;
        paths.next[root] = @intCast(goal);
        try paths.frontier.add(.{ .c = @intCast(goal), .d = 0, .f = 0 });
    }

    fn clearFor(paths: *Paths, area: Extent) error{OutOfMemory}!void {
        for (paths.touched.items) |c| {
            const n = paths.area.slot(c).?;
            paths.dist[n] = std.math.inf(f32);
            paths.via[n] = -1;
        }
        paths.touched.clearRetainingCapacity();
        paths.area = .{};
        const count = area.len();
        if (paths.final.bit_length < count) {
            try paths.final.resize(gpa, 0, false);
            inline for (paths.cellBuffers()) |buffer| try hold(buffer, count);
            @memset(paths.dist, std.math.inf(f32));
            @memset(paths.via, -1);
            try paths.final.resize(gpa, count, false);
        }
        paths.area = area;
    }

    pub fn build(paths: *Paths, g: *const Ground, goal: usize, ladders: bool) error{OutOfMemory}!void {
        try paths.start(g, goal, ladders);
        _ = try paths.settle(null, null);
    }

    // False on budget exhaustion. The next call resumes here.
    pub fn reach(paths: *Paths, c: usize, spare: ?*usize) error{OutOfMemory}!bool {
        if (paths.settled(c)) return true;
        const top = paths.frontier.peek() orelse return true;
        if (spare) |budget| {
            if (budget.* == 0 and std.math.isInf(paths.distance(c)) and top.d <= paths.distance(top.c)) return false;
        }
        paths.aim(c);
        if (!try paths.settle(c, spare)) return false;
        paths.final.set(paths.area.slot(c).?);
        return true;
    }

    fn settle(paths: *Paths, until: ?usize, spare: ?*usize) error{OutOfMemory}!bool {
        const g = paths.ground;
        while (paths.frontier.peek()) |top| {
            if (until) |c| if (top.f >= paths.distance(c)) break;
            if (spare) |s| if (s.* == 0) return false;
            const item = paths.frontier.remove();
            const b: usize = item.c;
            if (item.d > paths.distance(b)) continue;
            if (spare) |s| s.* -= 1;
            paths.final.set(paths.area.slot(b).?);
            if (open(g, b)) {
                for (0..grid_moves) |k| {
                    const di, const dj = gridMove(k) orelse continue;
                    const a = neighbor(b, di, dj) orelse continue;
                    if (paths.settled(a) or !open(g, a)) continue;
                    const d = item.d + stepCost(di, dj);
                    if (d >= paths.distance(a) or !canMoveBetween(g, a, b, -di, -dj)) continue;
                    try paths.relax(a, b, d, -1);
                }
            }
            if (!paths.ladders or !g.ladder_cells.isSet(b)) continue;
            for (g.ladders.constSlice(), 0..) |l, n| {
                const a = rung(g, l, b) orelse continue;
                if (paths.settled(a)) continue;
                try paths.relax(a, b, item.d + 2 + (l.high - l.low) / climb_speed, @intCast(n));
            }
        }
        return true;
    }

    fn relax(paths: *Paths, a: usize, b: usize, d: f32, via: LadderId) error{OutOfMemory}!void {
        const n = paths.area.slot(a).?;
        if (d >= paths.dist[n]) return;
        if (std.math.isInf(paths.dist[n])) try paths.touched.append(gpa, @intCast(a));
        paths.dist[n] = d;
        paths.next[n] = @intCast(b);
        paths.via[n] = via;
        try paths.frontier.add(.{ .c = @intCast(a), .d = d, .f = d + paths.estimate(a) });
    }
};

pub const Regions = struct {
    area: Extent = .{},
    of: []CellId = &.{},
    rank: []CellId = &.{},
    low: []CellId = &.{},
    held: []CellId = &.{},
    calls: []Call = &.{},
    ladders: bool = false,
    // Grouped into << 32 | from pairs. into_first[r] starts incoming edges for r.
    links: std.ArrayListUnmanaged(u64) = .{},
    into_first: std.ArrayListUnmanaged(u32) = .{},
    reaching: std.DynamicBitSetUnmanaged = .{},
    target: ?Target = null,
    walk: ?Walk = null,

    const Walk = struct {
        roots: ?terrain.Window.Each = null,
        top: usize = 0,
        held: usize = 0,
        next_rank: u32 = 1,
        regions: u32 = 0,
        paid: usize = 0,
    };
    const Target = union(enum) { region: CellId, closed: usize };
    const Call = struct { c: CellId, edge: u16, exits: Exits = undefined };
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
        std.debug.assert(Paths.grid_moves + max_ladders <= std.math.maxInt(u16));
    }
    pub const none = std.math.maxInt(CellId);
    const grid_moves = Paths.grid_moves;

    fn cellBuffers(r: *Regions) struct { *[]CellId, *[]CellId, *[]CellId, *[]CellId, *[]Call } {
        return .{ &r.of, &r.rank, &r.low, &r.held, &r.calls };
    }

    pub fn deinit(r: *Regions) void {
        r.links.deinit(gpa);
        r.into_first.deinit(gpa);
        r.reaching.deinit(gpa);
        inline for (r.cellBuffers()) |buffer| gpa.free(buffer.*);
    }

    pub fn regionOf(r: *const Regions, c: usize) CellId {
        const n = r.area.slot(c) orelse return none;
        return r.of[n];
    }

    pub fn reaches(r: *Regions, g: *const Ground, start: usize, goal: usize) bool {
        if (start == goal) return true;
        const from = r.regionOf(start);
        if (from == none) return false;
        const into = r.regionOf(goal);
        const target: Target = if (into != none) .{ .region = into } else .{ .closed = goal };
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
                if (r.regionOf(a) != none) r.mark(r.regionOf(a), &stack);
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

    pub fn build(r: *Regions, g: *const Ground, goal: usize, ladders: bool) error{OutOfMemory}!void {
        try r.begin(searchArea(g, goal), ladders);
        _ = try r.advance(g, null);
    }

    pub fn begin(r: *Regions, area: Extent, ladders: bool) error{OutOfMemory}!void {
        r.area = .{};
        inline for (r.cellBuffers()) |buffer| try hold(buffer, area.len());
        r.area = area;
        @memset(r.rank[0..area.len()], 0);
        @memset(r.of[0..area.len()], none);
        r.ladders = ladders;
        r.target = null;
        r.links.clearRetainingCapacity();
        r.walk = .{};
    }

    // Iterative Tarjan SCC. Each spare unit funds one cell's moves.
    pub fn advance(r: *Regions, g: *const Ground, spare: ?*usize) error{OutOfMemory}!bool {
        const w = if (r.walk) |*w| w else return true;
        if (w.roots == null) w.roots = g.floorWindow().clip(r.area.window()).cells();
        const roots = &w.roots.?;
        const span = grid_moves + if (r.ladders) g.ladders.len else 0;
        while (true) {
            if (w.top == 0) {
                const root = roots.next() orelse break;
                const n = r.area.slot(root).?;
                if (r.rank[n] != 0 or !Paths.open(g, root)) continue;
                r.enter(root, w);
            }
            while (w.top > 0) {
                const call = &r.calls[w.top - 1];
                const a: usize = call.c;
                if (call.edge < span) {
                    if (call.edge >= grid_moves and !g.ladder_cells.isSet(a)) {
                        call.edge = @intCast(span);
                        continue;
                    }
                    if (w.paid == 0) {
                        if (!spend(spare)) return false;
                        w.paid = grid_moves;
                    }
                    w.paid -= 1;
                    const k = call.edge;
                    call.edge += 1;
                    const b = edge(g, call, k) orelse continue;
                    const into = r.area.slot(b) orelse continue;
                    if (r.rank[into] == 0) {
                        r.enter(b, w);
                    } else if (r.of[into] == none) {
                        const own = r.area.slot(a).?;
                        r.low[own] = @min(r.low[own], r.rank[into]);
                    } else try r.links.append(gpa, link(r.of[into], a));
                    continue;
                }
                w.top -= 1;
                const own = r.area.slot(a).?;
                if (r.low[own] == r.rank[own]) {
                    while (true) {
                        w.held -= 1;
                        const m = r.held[w.held];
                        const n = r.area.slot(m).?;
                        r.of[n] = w.regions;
                        if (m == a) break;
                    }
                    w.regions += 1;
                }
                if (w.top > 0) {
                    const parent = r.calls[w.top - 1].c;
                    if (r.of[own] != none) {
                        try r.links.append(gpa, link(r.of[own], parent));
                    } else {
                        const caller = r.area.slot(parent).?;
                        r.low[caller] = @min(r.low[caller], r.low[own]);
                    }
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
                const from = r.regionOf(@as(CellId, @truncate(l)));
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
        const n = r.area.slot(c).?;
        r.rank[n] = w.next_rank;
        r.low[n] = w.next_rank;
        w.next_rank += 1;
        r.held[w.held] = @intCast(c);
        w.held += 1;
        r.calls[w.top] = .{ .c = @intCast(c), .edge = 0 };
        w.top += 1;
    }
};

test "on every bundled map, the area a wider floor gives a goal holds the same shortest routes as the whole map" {
    const wider = Window.floor(terrain_grid.max_floor / 2, terrain_grid.max_floor / 2).grow(1);
    var whole = Paths{};
    defer whole.deinit();
    var part = Paths{};
    defer part.deinit();
    var compared: usize = 0;
    var tried = std.ArrayListUnmanaged(usize){};
    defer tried.deinit(gpa);
    const reach: usize = @intFromFloat(2 * foe_ai.leash_radius / terrain_grid.cell);
    inline for (.{ map_bundle.shipping, map_bundle.fixtures }) |maps| for (maps) |bundled| {
        var map = try map_format.parse(bundled.text);
        defer map.deinit();
        const scene = try arena.Arena.loaded(&map);
        defer scene.destroy();
        const ground = scene.groundMap();
        tried.clearRetainingCapacity();
        for (scene.spawns()) |spawn| {
            const goal = Paths.cellOf(ground, .{ spawn.pos.x, spawn.pos.y, spawn.pos.z }) orelse continue;
            const area = areaOver(wider, goal);
            const over = searchedFloor(ground);
            if (std.meta.eql(over, over.clip(area.window()))) continue;
            for (tried.items) |other| {
                if (gridDistance(goal, other) < @as(f32, @floatFromInt(reach))) break;
            } else try tried.append(gpa, goal);
            if (tried.items.len == 0 or tried.getLast() != goal) continue;
            const at = coords(goal);
            const near = (Window{ .i0 = at[0], .i1 = at[0], .j0 = at[1], .j1 = at[1] }).grow(reach).clip(ground.floorWindow());
            for ([_]bool{ false, true }) |ladders| {
                try whole.start(ground, goal, ladders);
                try part.startIn(area, ground, goal, ladders);
                var starts = near.cells();
                while (starts.next()) |c| {
                    if ((c % terrain_grid.side + c / terrain_grid.side) % 16 != 0) continue;
                    _ = try whole.reach(c, null);
                    _ = try part.reach(c, null);
                    try std.testing.expectEqual(whole.distance(c), part.distance(c));
                    compared += @intFromBool(!std.math.isInf(whole.distance(c)));
                }
            }
        }
    };
    try std.testing.expect(compared > 0);
}
