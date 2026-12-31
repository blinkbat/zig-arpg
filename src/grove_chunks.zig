const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const chunk_stream = @import("chunk_stream.zig");
const frame_watch = @import("frame_watch.zig");
const gen = @import("generation.zig");
const grove = @import("grove.zig");
const paper = @import("paper.zig");
const placement = @import("placement.zig");
const render_target = @import("render_target.zig");
const terrain = @import("terrain.zig");
const terrain_grid = @import("terrain_grid.zig");
const wardrobe = @import("wardrobe.zig");
const workers = @import("workers.zig");
const World = @import("world.zig").World;
const View = @import("scene_view.zig").View;
const At = chunk_stream.At;
const Area = chunk_stream.Area;
const Budget = chunk_stream.Budget;
const Ring = chunk_stream.Ring;
const Batch = grove.Batch;
const BatchKind = grove.BatchKind;
const BatchSet = grove.BatchSet;
const Item = grove.Item;
const Mesh = grove.Mesh;
const V = rl.Vector3;

const gpa = if (@import("builtin").is_test) std.testing.allocator else std.heap.smp_allocator;

const Reach = struct {
    low: [2]f32 = @splat(std.math.inf(f32)),
    high: [2]f32 = @splat(-std.math.inf(f32)),

    fn include(r: *Reach, at: [2]f32, spread: f32) void {
        for (&r.low, &r.high, at) |*low, *high, x| {
            low.* = @min(low.*, x - spread);
            high.* = @max(high.*, x + spread);
        }
    }

    fn distance(r: *const Reach, pos: V) f32 {
        return std.math.hypot(@max(0, r.low[0] - pos.x, pos.x - r.high[0]), @max(0, r.low[1] - pos.z, pos.z - r.high[1]));
    }
};

// The baked objects of one chunk, in map order. Sources share it until one of its objects changes.
const Plot = struct {
    owners: usize = 1,
    placements: []placement.Placement,
    reach: Reach = .{},

    fn drop(plot: *Plot) void {
        plot.owners -= 1;
        if (plot.owners != 0) return;
        gpa.free(plot.placements);
        gpa.destroy(plot);
    }
};

pub const Edits = struct {
    tiles: terrain.Ground.TileSet,
    placements: placement.Some,
    clock: u64,
};

pub const Source = struct {
    // Numbered as the tiles of `terrain.tileAt`.
    const area = Area{ .x0 = -columns / 2, .z0 = -columns / 2, .columns = columns, .rows = columns };
    const columns = terrain_grid.side / terrain_grid.chunk_cells;

    plots: [area.count()]?*Plot = @splat(null),
    occupied: terrain.Ground.TileSet = .initEmpty(),
    floor: terrain_grid.Floor,
    recipes: gen.Recipes,
    cuts: wardrobe.Cuts,
    streamed: bool,
    clock: u64 = 0,
    copied: usize = 0,

    fn create(placements: []const placement.Placement, floor: terrain_grid.Floor, recipes: gen.Recipes, cuts: *const wardrobe.Cuts) !*Source {
        const s = try alloc(floor, recipes, cuts);
        errdefer s.destroy();
        try s.fill(.all(placements));
        return s;
    }

    fn alloc(floor: terrain_grid.Floor, recipes: gen.Recipes, cuts: *const wardrobe.Cuts) !*Source {
        const s = try gpa.create(Source);
        s.* = .{ .floor = floor, .recipes = recipes, .cuts = cuts.*, .streamed = !Area.ofFloor(floor.hx, floor.hz).whole() };
        return s;
    }

    fn follow(last: *const Source, edits: ?Edits, floor: terrain_grid.Floor, recipes: gen.Recipes, cuts: *const wardrobe.Cuts) !*Source {
        const s = try alloc(floor, recipes, cuts);
        errdefer s.destroy();
        s.clock = if (edits) |e| e.clock else last.clock;
        s.occupied = if (edits) |e| last.occupied.differenceWith(e.tiles) else last.occupied;
        var retained = s.occupied.iterator(.{});
        while (retained.next()) |i| {
            const plot = last.plots[i].?;
            plot.owners += 1;
            s.plots[i] = plot;
        }
        if (edits) |e| try s.fill(e.placements);
        return s;
    }

    fn fill(s: *Source, placements: placement.Some) !void {
        var counts: [area.count()]u32 = @splat(0);
        for (0..placements.count()) |n| if (plotOf(placements.get(n))) |i| {
            counts[i] += 1;
        };
        for (&counts, &s.plots, 0..) |*n, *slot, i| {
            if (n.* == 0) continue;
            std.debug.assert(slot.* == null);
            const room = try gpa.alloc(placement.Placement, n.*);
            errdefer gpa.free(room);
            const plot = try gpa.create(Plot);
            plot.* = .{ .placements = room };
            slot.* = plot;
            s.occupied.set(i);
            s.copied += std.mem.sliceAsBytes(room).len;
            n.* = 0;
        }
        for (0..placements.count()) |n| {
            const p = placements.get(n);
            const i = plotOf(p) orelse continue;
            const plot = s.plots[i].?;
            plot.placements[counts[i]] = p.*;
            counts[i] += 1;
            const spread = grove.drawnReach(p);
            plot.reach.include(.{ p.x, p.z }, spread);
            if (arena.DropBoulder.rollTarget(p, s.floor)) |to| plot.reach.include(to, spread);
        }
    }

    fn plotOf(p: *const placement.Placement) ?usize {
        return if (grove.batchOfPlacement(p) == null) null else terrain.tileAt(p.x, p.z);
    }

    fn destroy(s: *Source) void {
        for (s.plots) |slot| if (slot) |plot| plot.drop();
        gpa.destroy(s);
    }

    fn chunkCount(s: *const Source) usize {
        return s.occupied.count();
    }

    pub fn count(s: *const Source) usize {
        var n: usize = 0;
        for (s.plots) |slot| if (slot) |plot| {
            n += plot.placements.len;
        };
        return n;
    }

    pub fn picks(s: *const Source, at: At) []const placement.Placement {
        const plot = s.plots[area.index(at) orelse return &.{}] orelse return &.{};
        return plot.placements;
    }

    fn distance(s: *const Source, at: At, pos: V) f32 {
        const plot = s.plots[area.index(at) orelse return std.math.inf(f32)] orelse return std.math.inf(f32);
        return plot.reach.distance(pos);
    }

    const Picked = struct {
        picks: []const placement.Placement,
        kind: BatchKind,

        fn next(p: *Picked) ?*const placement.Placement {
            while (p.picks.len != 0) {
                const found = &p.picks[0];
                p.picks = p.picks[1..];
                if (grove.batchOfPlacement(found) == p.kind) return found;
            }
            return null;
        }
    };

    fn picked(s: *const Source, at: At, kind: BatchKind) Picked {
        return .{ .picks = s.picks(at), .kind = kind };
    }

    fn samePlacements(s: *const Source, next: *const Source, at: At, kind: BatchKind) bool {
        var before = s.picked(at, kind);
        var after = next.picked(at, kind);
        while (before.next()) |old| {
            const new = after.next() orelse return false;
            if (!std.meta.eql(old.*, new.*) or !std.meta.eql(s.cuts.fitting(old.*), next.cuts.fitting(new.*))) return false;
            const old_coords: [2]f32 = .{ old.x, old.z };
            const new_coords: [2]f32 = .{ new.x, new.z };
            if (@as(u64, @bitCast(old_coords)) != @as(u64, @bitCast(new_coords))) return false;
        }
        return after.next() == null;
    }

    fn seats(s: *const Source, ground: *const terrain.Ground, at: At, kind: BatchKind) u64 {
        var h = std.hash.Wyhash.init(0);
        var objects = s.picked(at, kind);
        while (objects.next()) |p| h.update(std.mem.asBytes(&[2]f32{ ground.seatRise(p), ground.rise(p.x, p.z) }));
        return h.final();
    }

    // The ground a build of these kinds reads, which the main thread may change or free while the build runs.
    fn excerpt(s: *const Source, ground: *const terrain.Ground, at: At, kinds: BatchSet) !*terrain.Ground {
        var reads = terrain.Window.empty;
        for (s.picks(at)) |*p| {
            const reach = grove.groundReach(p);
            if (kinds.contains(grove.batchOfPlacement(p).?)) reads.merge(.around(p.x, p.z, reach, reach));
        }
        return ground.excerpt(if (reads.isEmpty()) at.window() else reads);
    }

    fn bytes(s: *const Source) usize {
        return @sizeOf(Source) + s.chunkCount() * @sizeOf(Plot) + s.count() * @sizeOf(placement.Placement);
    }
};

const Piece = struct {
    batch: Batch = .{},
    bounds: ?paper.Bounds = null,
    seats: u64 = 0,

    fn build(from: Mesh.From, source: *const Source, at: At, kind: BatchKind) !Piece {
        const batch = switch (kind) {
            inline else => |k| try Mesh.buildBatch(from, k),
        };
        return .{ .batch = batch, .bounds = boundsOf(batch.items), .seats = source.seats(from.ground, at, kind) };
    }

    fn boundsOf(items: []const Item) ?paper.Bounds {
        if (items.len == 0) return null;
        var low = items[0].center;
        var high = low;
        for (items) |*item| {
            const around: V = .init(item.radius + item.sway, item.radius + item.sway, item.radius + item.sway);
            low = rl.math.vector3Min(low, item.center.subtract(around));
            high = rl.math.vector3Max(high, item.center.add(around));
        }
        return .ofBox(low, high);
    }

    fn unseated(piece: *const Piece, source: *const Source, ground: *const terrain.Ground, at: At, kind: BatchKind) bool {
        return piece.seats != source.seats(ground, at, kind) or piece.footingMoved(ground, null);
    }

    fn footingMoved(piece: *const Piece, ground: *const terrain.Ground, changed: ?terrain.Window) bool {
        for (piece.batch.items) |*item| {
            const f = item.footing orelse continue;
            if (changed) |window| if (f.window.clip(window).isEmpty()) continue;
            if (grove.footingSig(ground, f.window, f.level) != f.sig) return true;
        }
        return false;
    }
};

pub const Chunk = struct {
    pieces: std.EnumArray(BatchKind, Piece) = .initFill(.{}),

    fn create() !*Chunk {
        const chunk = try gpa.create(Chunk);
        chunk.* = .{};
        return chunk;
    }

    fn build(source: *const Source, ground: *const terrain.Ground, at: At, kinds: BatchSet) !*Chunk {
        const chunk = try create();
        errdefer chunk.destroy();
        const from = Mesh.From{ .placements = source.picks(at), .ground = ground, .recipes = source.recipes, .cuts = &source.cuts };
        var wanted = kinds.iterator();
        while (wanted.next()) |kind| chunk.pieces.set(kind, try .build(from, source, at, kind));
        return chunk;
    }

    fn stream(job: Job, at: At) anyerror!*Chunk {
        defer job.ground.destroy();
        return build(job.source, job.ground, at, .initFull());
    }

    fn outdated(chunk: *const Chunk, source: *const Source, ground: *const terrain.Ground, at: At) bool {
        for (grove.batch_kinds) |kind| if (chunk.pieces.getPtrConst(kind).unseated(source, ground, at, kind)) return true;
        return false;
    }

    fn destroy(chunk: *Chunk) void {
        for (&chunk.pieces.values) |*piece| piece.batch.deinit();
        gpa.destroy(chunk);
    }

    fn release(chunk: **Chunk) void {
        chunk.*.destroy();
    }

    fn send(chunk: *Chunk, budget: *Budget) !bool {
        for (&chunk.pieces.values) |*piece| if (!try piece.batch.uploadSome(budget)) return false;
        return true;
    }

    fn sendAll(chunk: *Chunk) !void {
        var unlimited = Budget.unlimited;
        std.debug.assert(try chunk.send(&unlimited));
    }

    fn bytes(chunk: *const Chunk) usize {
        var total: usize = 0;
        for (&chunk.pieces.values) |*piece| total += piece.batch.bytes();
        return total;
    }

    fn empty(chunk: *const Chunk) bool {
        for (&chunk.pieces.values) |*piece| if (piece.batch.items.len != 0) return false;
        return true;
    }

    fn casters(chunk: *const Chunk) ?paper.Bounds {
        var all: ?paper.Bounds = null;
        for (grove.batch_kinds) |kind| {
            const bounds = chunk.pieces.getPtrConst(kind).bounds orelse continue;
            // A falling boulder starts above its bake and shades the ground as it lands.
            if (kind.shadowPass() == null and kind != .falling) continue;
            all = if (all) |held| held.enclosing(bounds) else bounds;
        }
        return all;
    }
};

// A background build. It frees its ground when it is done.
const Job = struct { source: *const Source, ground: *terrain.Ground };

const Loader = chunk_stream.Loader(Job, *Chunk, Chunk.stream, Chunk.release);

const Stream = struct {
    const Sending = struct { at: At, chunk: *Chunk };

    loader: Loader = .{},
    sending: std.ArrayListUnmanaged(Sending) = .{},
    wanted: std.ArrayListUnmanaged(At) = .{},
    fresh: bool = true,
    ground_serial: u64 = 0,

    fn create() !*Stream {
        const s = try gpa.create(Stream);
        s.* = .{};
        return s;
    }

    fn cancel(s: *Stream) void {
        s.loader.cancel();
        for (s.sending.items) |sending| sending.chunk.destroy();
        s.sending.clearRetainingCapacity();
    }

    fn destroy(s: *Stream) void {
        s.cancel();
        s.sending.deinit(gpa);
        s.wanted.deinit(gpa);
        gpa.destroy(s);
    }

    fn sendingAt(s: *const Stream, at: At) ?usize {
        for (s.sending.items, 0..) |sending, i| if (std.meta.eql(sending.at, at)) return i;
        return null;
    }
};

pub const Rebuild = struct {
    pub const Change = struct { at: At, kinds: BatchSet, ground: ?*terrain.Ground = null, chunk: anyerror!*Chunk = error.ChunkPending };

    source: *Source,
    changes: []Change = &.{},

    pub fn deinit(r: *Rebuild) void {
        for (r.changes) |change| {
            if (change.ground) |ground| ground.destroy();
            if (change.chunk) |chunk| chunk.destroy() else |_| {}
        }
        gpa.free(r.changes);
        r.source.destroy();
    }

    pub fn idle(r: *const Rebuild) bool {
        return r.changes.len == 0;
    }

    pub fn takeGround(r: *Rebuild, ground: *const terrain.Ground) !void {
        for (r.changes) |*change| change.ground = try r.source.excerpt(ground, change.at, change.kinds);
    }

    // Runs on any thread after `takeGround`.
    pub fn run(r: *Rebuild) !void {
        for (r.changes) |*change| {
            change.chunk = try Chunk.build(r.source, change.ground.?, change.at, change.kinds);
            change.ground.?.destroy();
            change.ground = null;
        }
    }

    const Group = struct {
        source: *const Source,
        ground: *const terrain.Ground,
        changes: []Change,

        fn run(job: Group, i: usize) void {
            const change = &job.changes[i];
            change.chunk = Chunk.build(job.source, job.ground, change.at, change.kinds);
        }
    };

    // Uploads between groups so that a whole map never waits in memory twice.
    fn runNow(r: *Rebuild, ground: *const terrain.Ground) !void {
        const group = 16;
        var first: usize = 0;
        while (first < r.changes.len) : (first += group) {
            const changes = r.changes[first..@min(first + group, r.changes.len)];
            workers.each(changes.len, Group{ .source = r.source, .ground = ground, .changes = changes }, Group.run);
            for (changes) |change| try (try change.chunk).sendAll();
        }
    }

    pub fn upload(r: *Rebuild) !void {
        for (r.changes) |change| try (try change.chunk).sendAll();
    }
};

pub const Chunks = struct {
    source: *Source,
    held: std.AutoArrayHashMapUnmanaged(At, *Chunk) = .{},
    stream: ?*Stream = null,
    hidden: std.AutoHashMapUnmanaged(u32, void) = .{},
    heads: []Head = &.{},
    late: usize = 0,
    moved: std.ArrayListUnmanaged(paper.Bounds) = .{},

    pub fn snapshot(w: *const World, recipes: gen.Recipes, cuts: *const wardrobe.Cuts) !Chunks {
        const source = try Source.create(w.placements.items, w.floor(), recipes, cuts);
        errdefer source.destroy();
        return .{ .source = source, .stream = if (source.streamed) try Stream.create() else null };
    }

    pub fn empty(recipes: gen.Recipes) !Chunks {
        return snapshot(&.{}, recipes, &.{});
    }

    pub fn init(w: *const World, recipes: gen.Recipes, cuts: *const wardrobe.Cuts, ground: *const terrain.Ground) !Chunks {
        var c = try snapshot(w, recipes, cuts);
        errdefer c.deinit();
        try c.rebuildWithRecipes(w, recipes, cuts, ground);
        return c;
    }

    pub fn generate(w: *const World, recipes: gen.Recipes, cuts: *const wardrobe.Cuts) !Chunks {
        const ground = try grove.groundOf(w);
        defer ground.destroy();
        return init(w, recipes, cuts, ground);
    }

    pub fn deinit(c: *Chunks) void {
        if (c.stream) |s| s.destroy();
        for (c.held.values()) |chunk| chunk.destroy();
        c.held.deinit(gpa);
        c.hidden.deinit(gpa);
        c.moved.deinit(gpa);
        gpa.free(c.heads);
        c.source.destroy();
    }

    pub fn plan(c: *const Chunks, w: *const World, recipes: gen.Recipes, cuts: *const wardrobe.Cuts, ground: *const terrain.Ground) !Rebuild {
        return c.planFrom(try .create(w.placements.items, w.floor(), recipes, cuts), ground);
    }

    pub fn planEdits(c: *const Chunks, edits: Edits, floor: terrain_grid.Floor, recipes: gen.Recipes, cuts: *const wardrobe.Cuts, ground: *const terrain.Ground) !Rebuild {
        return c.planFrom(try c.source.follow(edits, floor, recipes, cuts), ground);
    }

    fn planFrom(c: *const Chunks, source: *Source, ground: *const terrain.Ground) !Rebuild {
        var next = Rebuild{ .source = source };
        errdefer next.deinit();
        next.changes = try c.differences(next.source, ground);
        return next;
    }

    fn differences(c: *const Chunks, next: *const Source, ground: ?*const terrain.Ground) ![]Rebuild.Change {
        var list = std.ArrayListUnmanaged(Rebuild.Change){};
        defer list.deinit(gpa);
        const reuse = c.stream == null or next.streamed;
        if (reuse) for (c.held.keys()) |at| try list.append(gpa, .{ .at = at, .kinds = .initEmpty() });
        const compare_count = list.items.len;
        if (!next.streamed) for (next.plots, 0..) |plot, i| {
            const at = Source.area.chunk(i);
            if (plot != null and (!reuse or !c.held.contains(at))) try list.append(gpa, .{ .at = at, .kinds = .initFull() });
        };
        const Compare = struct {
            chunks: *const Chunks,
            next: *const Source,
            ground: ?*const terrain.Ground,
            changes: []Rebuild.Change,

            fn run(job: @This(), i: usize) void {
                const change = &job.changes[i];
                const chunk = job.chunks.held.get(change.at) orelse return;
                for (grove.batch_kinds) |kind| {
                    if (job.chunks.differs(chunk.pieces.getPtrConst(kind), job.next, job.ground, change.at, kind)) change.kinds.insert(kind);
                }
            }
        };
        workers.each(compare_count, Compare{ .chunks = c, .next = next, .ground = ground, .changes = list.items }, Compare.run);
        var kept: usize = 0;
        for (list.items) |change| {
            if (change.kinds.count() == 0) continue;
            list.items[kept] = change;
            kept += 1;
        }
        list.shrinkRetainingCapacity(kept);
        return list.toOwnedSlice(gpa);
    }

    fn differs(c: *const Chunks, piece: *const Piece, next: *const Source, ground: ?*const terrain.Ground, at: At, kind: BatchKind) bool {
        if (!c.source.samePlacements(next, at, kind)) return true;
        var objects = next.picked(at, kind);
        if (objects.next() == null) return false;
        if (!kind.sameRecipes(c.source.recipes, next.recipes)) return true;
        return if (ground) |g| piece.unseated(next, g, at, kind) else false;
    }

    pub fn install(c: *Chunks, ready: *Rebuild) !void {
        const next = ready.source;
        if (next.streamed and c.stream == null) c.stream = try .create();
        if (c.stream) |s| s.cancel();
        // Chunks that streamed in after the plan may still show the old source.
        const later: []Rebuild.Change = if (next.streamed) try c.differences(next, null) else &.{};
        defer gpa.free(later);
        try c.held.ensureUnusedCapacity(gpa, ready.changes.len);
        try c.makeRoom(c.held.count() + ready.changes.len);
        if (c.stream != null and !next.streamed) while (c.held.count() > 0) c.drop(c.held.count() - 1);

        for (ready.changes) |*change| {
            const built = try change.chunk;
            change.chunk = error.ChunkPending;
            const slot = c.held.getOrPutAssumeCapacity(change.at);
            if (!slot.found_existing) {
                if (next.streamed) {
                    c.held.swapRemoveAt(slot.index);
                    built.destroy();
                } else slot.value_ptr.* = built;
                continue;
            }
            var kinds = change.kinds.iterator();
            while (kinds.next()) |kind| std.mem.swap(Piece, slot.value_ptr.*.pieces.getPtr(kind), built.pieces.getPtr(kind));
            built.destroy();
        }
        for (later) |change| {
            const covered = for (ready.changes) |built| {
                if (std.meta.eql(built.at, change.at)) break built.kinds.supersetOf(change.kinds);
            } else false;
            if (!covered) c.drop(c.held.getIndex(change.at).?);
        }
        var i = c.held.count();
        while (i > 0) {
            i -= 1;
            if (c.held.values()[i].empty()) c.drop(i);
        }
        if (!next.streamed) if (c.stream) |s| {
            s.destroy();
            c.stream = null;
        };
        std.mem.swap(*Source, &c.source, &ready.source);
    }

    fn drop(c: *Chunks, i: usize) void {
        c.held.values()[i].destroy();
        c.held.swapRemoveAt(i);
    }

    fn makeRoom(c: *Chunks, chunks: usize) !void {
        const needed = grove.batch_kinds.len * chunks;
        if (needed <= c.heads.len) return;
        c.heads = try gpa.realloc(c.heads, needed + needed / 2);
    }

    pub fn rebuildWithRecipes(c: *Chunks, w: *const World, recipes: gen.Recipes, cuts: *const wardrobe.Cuts, ground: *const terrain.Ground) !void {
        try c.replace(try .create(w.placements.items, w.floor(), recipes, cuts), ground);
        c.late = 0;
        try c.hide(&.{});
    }

    fn replace(c: *Chunks, source: *Source, ground: *const terrain.Ground) !void {
        var next = try c.planFrom(source, ground);
        defer next.deinit();
        if (next.source.streamed) {
            for (next.changes) |change| c.drop(c.held.getIndex(change.at).?);
            gpa.free(next.changes);
            next.changes = &.{};
        } else try next.runNow(ground);
        try c.install(&next);
        if (c.stream) |s| s.fresh = true;
    }

    pub fn rebuild(c: *Chunks, w: *const World, cuts: *const wardrobe.Cuts, ground: *const terrain.Ground) !void {
        try c.rebuildWithRecipes(w, c.source.recipes, cuts, ground);
    }

    pub fn apply(c: *Chunks, recipes: gen.Recipes, ground: *const terrain.Ground) !bool {
        if (std.meta.eql(c.source.recipes, recipes)) return false;
        try c.replace(try c.source.follow(null, c.source.floor, recipes, &c.source.cuts), ground);
        for (c.held.values()) |chunk| c.cover(chunk);
        return true;
    }

    pub fn footingMoved(c: *const Chunks, ground: *const terrain.Ground, previous: ?*const terrain.Ground) bool {
        const changes = if (previous) |old| window: {
            var cells: usize = 0;
            for (c.held.values()) |chunk| for (&chunk.pieces.values) |*piece| for (piece.batch.items) |*item| {
                const f = item.footing orelse continue;
                if (!grove.uniformFooting(ground, f.level)) cells += f.window.cellCount();
            };
            break :window ground.footingChanges(old, cells / 2);
        } else null;
        if (changes) |window| if (window.isEmpty()) return false;
        for (c.held.values()) |chunk| for (&chunk.pieces.values) |*piece| if (piece.footingMoved(ground, changes)) return true;
        return false;
    }

    pub fn hide(c: *Chunks, ids: []const u32) !void {
        c.hidden.clearRetainingCapacity();
        for (ids) |id| try c.hidden.put(gpa, id, {});
        for (c.held.values()) |chunk| c.cover(chunk);
    }

    fn cover(c: *const Chunks, chunk: *Chunk) void {
        for (&chunk.pieces.values) |*piece| for (piece.batch.items) |*item| {
            item.hidden = c.hidden.contains(item.id);
        };
    }

    pub fn update(c: *Chunks, ring: Ring, ground: *const terrain.Ground, budget: *Budget) !void {
        c.moved.clearRetainingCapacity();
        const s = c.stream orelse return;
        const source: *const Source = c.source;
        const arriving = s.fresh or ring.arrived;
        var i = c.held.count();
        while (i > 0) {
            i -= 1;
            if (source.distance(c.held.keys()[i], ring.pos) <= ring.release) continue;
            try c.noteCasters(c.held.values()[i]);
            c.drop(i);
        }
        while (s.loader.take()) |built| {
            const chunk = try built.result;
            if (chunk.outdated(source, ground, built.at)) {
                chunk.destroy();
                continue;
            }
            s.sending.append(gpa, .{ .at = built.at, .chunk = chunk }) catch |err| {
                chunk.destroy();
                return err;
            };
        }
        const reground = s.ground_serial != ground.serial;
        s.ground_serial = ground.serial;
        i = s.sending.items.len;
        while (i > 0) {
            i -= 1;
            const sending = s.sending.items[i];
            if (source.distance(sending.at, ring.pos) <= ring.release and !(reground and sending.chunk.outdated(source, ground, sending.at))) continue;
            s.sending.orderedRemove(i).chunk.destroy();
        }
        try c.want(s, ring);
        if (arriving) {
            for (s.sending.items) |*sending| try sending.chunk.sendAll();
            for (0..s.sending.items.len) |_| try c.arrive(s, 0);
            try c.finish(s, ground);
            s.fresh = false;
            return;
        }
        i = 0;
        while (i < s.sending.items.len) {
            const sending = s.sending.items[i];
            const needed = source.distance(sending.at, ring.pos) <= ring.sight;
            if (needed) {
                try sending.chunk.sendAll();
                c.countLate();
            }
            if (needed or try sending.chunk.send(budget)) try c.arrive(s, i) else i += 1;
        }
        var waiting: usize = 0;
        for (s.wanted.items) |at| {
            if (source.distance(at, ring.pos) > ring.sight) {
                s.wanted.items[waiting] = at;
                waiting += 1;
                continue;
            }
            // A build under way may have started on ground that changed since.
            try s.sending.ensureUnusedCapacity(gpa, 1);
            const started = s.loader.building(at);
            var chunk = if (started) try s.loader.now(undefined, at) else try Chunk.build(source, ground, at, .initFull());
            if (started and chunk.outdated(source, ground, at)) {
                chunk.destroy();
                chunk = try .build(source, ground, at, .initFull());
            }
            s.sending.appendAssumeCapacity(.{ .at = at, .chunk = chunk });
            try chunk.sendAll();
            try c.arrive(s, s.sending.items.len - 1);
            c.countLate();
        }
        s.wanted.shrinkRetainingCapacity(waiting);
        // Finished chunks queue for the budget, so more of them would only wait in memory.
        if (s.sending.items.len != 0) return;
        for (s.wanted.items) |at| {
            if (s.loader.building(at)) continue;
            if (!s.loader.idle()) break;
            s.loader.request(.{ .source = source, .ground = try source.excerpt(ground, at, .initFull()) }, &.{at});
        }
    }

    fn countLate(c: *Chunks) void {
        c.late += 1;
        frame_watch.count(.late_chunks, 1);
    }

    fn want(c: *Chunks, s: *Stream, ring: Ring) !void {
        const source = c.source;
        s.wanted.clearRetainingCapacity();
        var occupied = source.occupied.iterator(.{});
        while (occupied.next()) |i| {
            const plot = source.plots[i].?;
            if (plot.reach.distance(ring.pos) > ring.load) continue;
            const at = Source.area.chunk(i);
            if (!c.held.contains(at) and s.sendingAt(at) == null) try s.wanted.append(gpa, at);
        }
        std.mem.sort(At, s.wanted.items, ring, struct {
            fn before(r: Ring, a: At, b: At) bool {
                return r.rank(a) < r.rank(b);
            }
        }.before);
    }

    // Builds every wanted chunk before returning. The travel curtain hides the wait.
    fn finish(c: *Chunks, s: *Stream, ground: *const terrain.Ground) !void {
        s.loader.cancel();
        const changes = try gpa.alloc(Rebuild.Change, s.wanted.items.len);
        for (changes, s.wanted.items) |*change, at| change.* = .{ .at = at, .kinds = .initFull() };
        defer gpa.free(changes);
        defer for (changes) |change| if (change.chunk) |chunk| chunk.destroy() else |_| {};
        var all = Rebuild{ .source = c.source, .changes = changes };
        try all.runNow(ground);
        s.wanted.clearRetainingCapacity();
        for (changes) |*change| {
            try s.sending.append(gpa, .{ .at = change.at, .chunk = try change.chunk });
            change.chunk = error.ChunkPending;
            try c.arrive(s, s.sending.items.len - 1);
        }
    }

    fn arrive(c: *Chunks, s: *Stream, i: usize) !void {
        const chunk = s.sending.items[i].chunk;
        try c.makeRoom(c.held.count() + 1);
        try c.noteCasters(chunk);
        c.cover(chunk);
        try c.held.putNoClobber(gpa, s.sending.items[i].at, chunk);
        _ = s.sending.orderedRemove(i);
    }

    fn noteCasters(c: *Chunks, chunk: *const Chunk) !void {
        if (chunk.casters()) |bounds| try c.moved.append(gpa, bounds);
    }

    pub fn draws(c: *const Chunks, at: At, ring: ?Ring) bool {
        if (c.stream == null or c.held.contains(at)) return true;
        return c.source.picks(at).len == 0 and (ring orelse return false).keeps(at);
    }

    pub fn residentBytes(c: *const Chunks) usize {
        var total = c.source.bytes();
        for (c.held.values()) |chunk| total += chunk.bytes();
        return total;
    }

    pub fn count(c: *const Chunks, kind: BatchKind) usize {
        var total: usize = 0;
        for (c.held.values()) |chunk| total += chunk.pieces.getPtrConst(kind).batch.items.len;
        return total;
    }

    pub fn sway(c: *const Chunks) f32 {
        var most: f32 = 0;
        for (c.held.values()) |chunk| for (&chunk.pieces.values) |*piece| {
            most = @max(most, piece.batch.max_sway);
        };
        return most;
    }

    pub const Items = struct {
        chunks: []const *Chunk,
        kind: BatchKind,
        items: []const Item = &.{},

        pub fn next(it: *Items) ?*const Item {
            while (it.items.len == 0) {
                if (it.chunks.len == 0) return null;
                it.items = it.chunks[0].pieces.getPtrConst(it.kind).batch.items;
                it.chunks = it.chunks[1..];
            }
            defer it.items = it.items[1..];
            return &it.items[0];
        }
    };

    pub fn items(c: *const Chunks, kind: BatchKind) Items {
        return .{ .chunks = c.held.values(), .kind = kind };
    }

    const Head = struct { batch: *const Batch, items: []const Item };

    const Spans = struct {
        heads: []Head,

        fn next(s: *Spans) ?Head {
            var first: usize = 0;
            var limit: u32 = std.math.maxInt(u32);
            var i: usize = 0;
            while (i < s.heads.len) {
                if (s.heads[i].items.len == 0) {
                    s.heads[i] = s.heads[s.heads.len - 1];
                    s.heads.len -= 1;
                    continue;
                }
                const id = s.heads[i].items[0].id;
                const lowest = s.heads[first].items[0].id;
                if (id < lowest) {
                    limit = lowest;
                    first = i;
                } else if (i != first) limit = @min(limit, id);
                i += 1;
            }
            if (s.heads.len == 0) return null;
            const head = &s.heads[first];
            const end = std.sort.partitionPoint(Item, head.items, limit, struct {
                fn before(other: u32, item: Item) bool {
                    return item.id < other;
                }
            }.before);
            defer head.items = head.items[end..];
            return .{ .batch = head.batch, .items = head.items[0..end] };
        }
    };

    fn spans(c: *const Chunks, kind: BatchKind, view: View, room: []Head) Spans {
        var len: usize = 0;
        for (c.held.values()) |chunk| {
            const piece = chunk.pieces.getPtrConst(kind);
            const bounds = piece.bounds orelse continue;
            // Loose pieces roll out of the bounds they were baked in.
            if (!kind.loose() and !view.seesRaised(bounds.center, bounds.radius)) continue;
            room[len] = .{ .batch = &piece.batch, .items = piece.batch.items };
            len += 1;
        }
        return .{ .heads = room[0..len] };
    }

    pub fn draw(c: *const Chunks, shader: rl.Shader, view: View, pass: Mesh.Pass) void {
        var shown: [grove.batch_kinds.len]Spans = undefined;
        var room = c.heads;
        var any = false;
        for (grove.batch_kinds, &shown) |kind, *slot| {
            const wanted = !kind.loose() and (pass == .scene or kind.shadowPass() == pass);
            slot.* = if (wanted) c.spans(kind, view, room) else .{ .heads = &.{} };
            room = room[slot.heads.len..];
            any = any or slot.heads.len != 0;
        }
        if (!any) return;
        _ = paper.beginVertexArrays(shader, rl.gl.rlGetTextureIdDefault());
        defer paper.endVertexArrays();
        for (&shown) |*order| while (order.next()) |span| {
            const array = span.batch.array orelse continue;
            var runs = grove.SeenRuns(void){ .items = span.items, .view = view, .selection = {} };
            array.drawRuns(&runs);
        };
    }

    pub fn drawMovingShadows(c: *const Chunks, shader: rl.Shader, view: View, poses: Mesh.LoosePoses, uniforms: render_target.ShadowUniforms) void {
        c.draw(shader, view, .moving_shadows);
        c.drawLoose(shader, view, poses, .{ .shadow = uniforms });
    }

    pub fn drawLoose(c: *const Chunks, shader: rl.Shader, view: View, poses: Mesh.LoosePoses, pass: Mesh.LoosePass) void {
        c.drawPosed(.falling, shader, view, poses.boulders, rl.math.matrixTranslate(0, arena.DropBoulder.height, 0), pass);
        c.drawPosed(.kegs, shader, view, poses.kegs, rl.math.matrixIdentity(), pass);
        c.drawPosed(.fragile, shader, view, poses.fragile, rl.math.matrixIdentity(), pass);
    }

    fn drawPosed(c: *const Chunks, kind: BatchKind, shader: rl.Shader, view: View, poses: []const Mesh.LoosePose, unposed: rl.Matrix, pass: Mesh.LoosePass) void {
        var order = c.spans(kind, view, c.heads);
        while (order.next()) |span| Mesh.drawPosed(span.batch, span.items, shader, view, poses, unposed, pass);
    }
};

const large_worlds = @import("large_worlds.zig");
const driver = @import("driver.zig");
const lighting_model = @import("lighting_model.zig");
const sprint_speed = @import("hero_motion.zig").sprint_speed;

pub const Cost = struct { arrival_ms: f64, chunks: usize, held: usize, megabytes: f64, median_ms: f64, worst_ms: f64, copy_ms: f64, snapshot_kb: usize, late: usize };

pub fn measure(map: *const World, start: V, ground: *const terrain.Ground) !Cost {
    const sprint_seconds = 8;
    var timer = try std.time.Timer.start();
    var c = try Chunks.init(map, .{}, &.{}, ground);
    defer c.deinit();
    var ring = Ring.follow(null, start, lighting_model.sun_reach);
    var budget = Budget.frame();
    try c.update(ring, ground, &budget);
    const arrival = timer.lap();
    const held = c.held.count();
    const bytes = c.residentBytes();

    var builds = std.ArrayListUnmanaged(u64){};
    defer builds.deinit(gpa);
    var copy: u64 = 0;
    for (c.held.keys()) |at| {
        timer.reset();
        const part = try c.source.excerpt(ground, at, .initFull());
        defer part.destroy();
        copy = @max(copy, timer.lap());
        const chunk = try Chunk.build(c.source, part, at, .initFull());
        try builds.append(gpa, timer.read());
        chunk.destroy();
    }
    std.mem.sort(u64, builds.items, {}, std.sort.asc(u64));

    if (c.stream != null) {
        const step = sprint_speed * driver.frame_dt;
        const frame_ns: u64 = @intFromFloat(driver.frame_dt * std.time.ns_per_s);
        for (0..sprint_seconds * driver.frames_per_second) |_| {
            timer.reset();
            ring = .follow(ring, ring.pos.add(.init(step, 0, 0)), ring.sight);
            budget = .frame();
            try c.update(ring, ground, &budget);
            std.time.sleep(frame_ns -| timer.read());
        }
    }
    return .{
        .arrival_ms = frame_watch.nanosToMs(arrival),
        .chunks = c.source.chunkCount(),
        .held = held,
        .megabytes = @as(f64, @floatFromInt(bytes)) / (1024 * 1024),
        .median_ms = if (builds.items.len == 0) 0 else frame_watch.nanosToMs(builds.items[builds.items.len / 2]),
        .worst_ms = if (builds.items.len == 0) 0 else frame_watch.nanosToMs(builds.items[builds.items.len - 1]),
        .copy_ms = frame_watch.nanosToMs(copy),
        .snapshot_kb = c.source.bytes() / 1024,
        .late = c.late,
    };
}

const map_bundle = @import("map_bundle.zig");
const play_camera = @import("play_camera.zig");
const jitter = @import("jitter.zig");
const testing = std.testing;
const v = V.init;

fn heldInMemory(w: *const World) !Chunks {
    var c = try Chunks.snapshot(w, .{}, &.{});
    errdefer c.deinit();
    var all = plan: {
        const ground = try grove.groundOf(w);
        defer ground.destroy();
        var all = try c.plan(w, .{}, &.{}, ground);
        errdefer all.deinit();
        try all.takeGround(ground);
        break :plan all;
    };
    defer all.deinit();
    const Build = struct {
        fn run(rebuild: *Rebuild, result: *anyerror!void) void {
            result.* = rebuild.run();
        }
    };
    var result: anyerror!void = {};
    (try std.Thread.spawn(.{}, Build.run, .{ &all, &result })).join();
    try result;
    try c.install(&all);
    return c;
}

fn expectSameDraws(whole: *const Batch, order: *Chunks.Spans, view: View) !void {
    var expected = grove.SeenRuns(void){ .items = whole.items, .view = view, .selection = {} };
    var left: []const grove.Vertex = &.{};
    while (order.next()) |span| {
        var runs = grove.SeenRuns(void){ .items = span.items, .view = view, .selection = {} };
        while (runs.next()) |run| {
            var drawn = span.batch.vertices[run.first..][0..run.count];
            while (drawn.len != 0) {
                if (left.len == 0) {
                    const next = expected.next() orelse return error.DrewTooMuch;
                    left = whole.vertices[next.first..][0..next.count];
                }
                const n = @min(left.len, drawn.len);
                try testing.expect(std.mem.eql(u8, std.mem.sliceAsBytes(left[0..n]), std.mem.sliceAsBytes(drawn[0..n])));
                left = left[n..];
                drawn = drawn[n..];
            }
        }
    }
    try testing.expect(left.len == 0 and expected.next() == null);
}

test "chunks draw the triangles of a whole-map build in the same order from every view" {
    var source = try map_bundle.loadBundled(map_bundle.fixture_map);
    defer source.deinit();
    var map = try large_worlds.surround(&source, chunk_stream.whole_floor, .filled);
    defer map.deinit();
    for ([_]f32{ -32, 0, 64 }) |edge| {
        _ = try map.add(.{ .kind = .wall, .x = edge, .z = 5, .shape = .{ .w = 6, .d = 0.4, .top = 2 }, .yaw = 20 });
        _ = try map.add(.{ .kind = .tree, .x = edge - 0.1, .z = edge, .scale = 3, .lean = 20, .seed = 4 });
        _ = try map.add(.{ .kind = .shipwreck, .x = edge + 0.1, .z = -9, .seed = 2 });
        _ = try map.add(.{ .kind = .floating_plank, .x = edge, .z = 0.1 });
        _ = try map.add(.{ .kind = .boulder, .x = edge, .z = 9, .brittle = 2 });
        _ = try map.add(.{ .kind = .explosive_barrel, .x = edge, .z = 12 });
        for ([_]f32{ 3, 10, 17, 24, 38 }, 1..) |away, level| terrain.paint(&map, edge - 40, edge + 2, edge - away - 2, edge - away, @intCast(level % 3 + 1));
        for (0..8) |n| _ = try map.add(.{ .kind = .grass, .x = edge - 0.1, .z = edge - 40 + @as(f32, @floatFromInt(n)) * 5.3, .seed = n });
    }
    const ground = try grove.groundOf(&map);
    defer ground.destroy();
    var whole = try Mesh.snapshot(&map, .{}, &.{});
    defer whole.deinit();
    try whole.generateOn(ground);
    var chunks = try heldInMemory(&map);
    defer chunks.deinit();
    try testing.expect(!chunks.source.streamed and chunks.held.count() > 32);

    const views = [_]View{
        .all,
        .of(true, cameraMatrix(play_camera.at(v(30, 0, 2), play_camera.height), 16.0 / 9.0)),
        .of(true, cameraMatrix(play_camera.at(v(-33, 0, -31), 46), 1)),
        .{ .lamp = .{ .origin = v(0.5, 1, 1), .direction = v(1, 0, 0), .near = 0.2, .far = 8 } },
    };
    var uneven: usize = 0;
    for (whole.batches(), grove.batch_kinds) |batch, kind| {
        var order = chunks.spans(kind, .all, chunks.heads);
        var expected: []const Item = batch.items;
        while (order.next()) |span| {
            for (expected[0..span.items.len], span.items) |*a, *b| {
                inline for (.{ "id", "center", "radius", "sway", "footing" }) |name| try testing.expectEqual(@field(a, name), @field(b, name));
                if (a.footing) |footing| uneven += @intFromBool(footing.sig != 0);
            }
            expected = expected[span.items.len..];
        }
        try testing.expectEqual(0, expected.len);
    }
    try testing.expect(uneven > 24);
    for (views) |view| for (whole.batches(), grove.batch_kinds) |batch, kind| {
        var order = chunks.spans(kind, view, chunks.heads);
        try expectSameDraws(batch, &order, view);
    };
}

fn cameraMatrix(camera: rl.Camera3D, aspect: f32) rl.Matrix {
    const tall = camera.fovy / 2;
    return rl.math.matrixMultiply(rl.getCameraMatrix(camera), rl.math.matrixOrtho(-tall * aspect, tall * aspect, -tall, tall, 0.1, 200));
}

test "an edit rebuilds only the kinds and chunks it touches and the rest keep their batches" {
    var w = World{ .floor_w = 160, .floor_d = 160 };
    defer w.deinit();
    const tree = try w.add(.{ .kind = .tree, .x = -40, .z = 0.5 });
    const chest = try w.add(.{ .kind = .chest, .x = 3, .z = 0 });
    const ladder = try w.add(.{ .kind = .ladder, .x = 6, .z = 0 });
    const grass = try w.add(.{ .kind = .grass, .x = 40, .z = 0.5 });
    const rock = try w.add(.{ .kind = .rock, .x = 41, .z = 0.5 });
    const ground = try grove.groundOf(&w);
    defer ground.destroy();
    var chunks = try Chunks.init(&w, .{}, &.{}, ground);
    defer chunks.deinit();
    try testing.expectEqual(2, chunks.held.count());

    var next = try w.clone();
    defer next.deinit();
    const Expect = struct {
        fn changes(c: *const Chunks, map: *const World, recipes: gen.Recipes, expected: []const struct { f32, BatchKind }) !void {
            const now = try grove.groundOf(map);
            defer now.destroy();
            var plan = try c.plan(map, recipes, &.{}, now);
            defer plan.deinit();
            try testing.expectEqual(expected.len, plan.changes.len);
            for (plan.changes, expected) |change, want| {
                try testing.expectEqual(At.of(want[0], 0.5), change.at);
                try testing.expectEqual(BatchSet.initOne(want[1]), change.kinds);
            }
        }
    };
    next.get(chest).?.x += 1;
    next.get(ladder).?.tailoring.at(.ladder_wood).set.insert(.red);
    try Expect.changes(&chunks, &next, .{}, &.{});
    next.get(tree).?.seed += 1;
    try Expect.changes(&chunks, &next, .{}, &.{.{ -40, .trees }});
    next.get(tree).?.seed -= 1;
    try Expect.changes(&chunks, &next, .{ .grass = .{ .seed_variation = 1 } }, &.{.{ 40, .grass }});
    terrain.paint(&next, 10, 12, 10, 12, 1);
    try Expect.changes(&chunks, &next, .{}, &.{});
    terrain.paint(&next, -39, -37, 0, 2, 1);
    try Expect.changes(&chunks, &next, .{}, &.{.{ -40, .trees }});

    const kept = chunks.held.get(.of(40, 0)).?.pieces.get(.grass).batch.items.ptr;
    try chunks.hide(&.{ tree, grass });
    const reshaped = try grove.groundOf(&next);
    defer reshaped.destroy();
    try chunks.rebuildWithRecipes(&next, .{}, &.{}, reshaped);
    try testing.expectEqual(kept, chunks.held.get(.of(40, 0)).?.pieces.get(.grass).batch.items.ptr);
    var tufts = chunks.items(.grass);
    try testing.expect(!tufts.next().?.hidden);
    try testing.expect(chunks.held.get(.of(-40, 0)).?.pieces.get(.trees).batch.items[0].footing.?.sig != 0);

    _ = next.placements.orderedRemove(next.indexOf(tree).?);
    next.get(rock).?.x = 0.5;
    try chunks.rebuildWithRecipes(&next, .{}, &.{}, reshaped);
    try testing.expect(chunks.held.get(.of(-40, 0)) == null);
    try testing.expectEqual(1, chunks.held.get(.of(0.5, 0)).?.pieces.get(.ruins).batch.items.len);
    try testing.expectEqual(1, chunks.count(.ruins));
}

test "new recipes rebuild the kinds that use them and an equal set rebuilds nothing" {
    var w = World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .grass, .x = 1, .z = 0 });
    _ = try w.add(.{ .kind = .tree, .x = 5, .z = 0 });
    const ground = try grove.groundOf(&w);
    defer ground.destroy();
    var chunks = try Chunks.init(&w, .{}, &.{}, ground);
    defer chunks.deinit();
    const chunk = chunks.held.values()[0];
    const trees = chunk.pieces.get(.trees).batch.items.ptr;
    const tufts = chunk.pieces.get(.grass).batch.items.ptr;
    try testing.expect(!try chunks.apply(.{}, ground));
    const recipes = gen.Recipes{ .grass = .{ .tuft = .clumps } };
    try testing.expect(try chunks.apply(recipes, ground));
    try testing.expect(chunks.held.values()[0].pieces.get(.grass).batch.items.ptr != tufts);
    try testing.expectEqual(trees, chunks.held.values()[0].pieces.get(.trees).batch.items.ptr);
    try testing.expectEqual(recipes, chunks.source.recipes);
}

test "everything a placement draws stays within its reach for every recipe choice" {
    const Check = struct {
        fn all(kind: placement.Kind, recipes: gen.Recipes) !void {
            for (0..3) |seed| for ([_]f32{ 0.5, 2 }) |scale| {
                var p = placement.Placement{ .kind = kind, .x = 0, .z = 0, .seed = seed, .scale = if (kind.ruin()) 1 else scale, .shape = jitter.defaultShape(kind) };
                p.lean = if (seed == 2) placement.max_lean else 0;
                const batch = try grove.localBatch(p, recipes, .{});
                defer batch.deinit();
                const matrices = grove.liveMatrices(p, flat, recipes, batch.items);
                const foot = v(0, arena.floor_y, 0);
                for (batch.items, matrices.constSlice()) |part, matrix| for (batch.vertices[part.first..][0..part.count]) |vertex| {
                    const at = rl.math.vector3Transform(vertex.p, matrix).distance(foot);
                    if (at <= grove.drawnReach(&p)) continue;
                    std.debug.print("{s} draws {d} m from its foot\n", .{ @tagName(kind), at });
                    return error.ReachTooSmall;
                };
            };
        }

        var flat: *const terrain.Ground = undefined;
    };
    const ground = try grove.groundOf(&.{});
    defer ground.destroy();
    Check.flat = ground;
    for (std.enums.values(placement.Kind)) |kind| if (grove.baked(kind)) try Check.all(kind, .{});
    @setEvalBranchQuota(20_000);
    inline for (std.meta.fields(gen.Recipes)) |model| {
        const kind = comptime placement.sameTag(placement.Kind, @field(gen.Kind, model.name)) orelse continue;
        if (!comptime grove.baked(kind)) continue;
        inline for (std.meta.fields(model.type)) |field| {
            if (@typeInfo(field.type) != .@"enum") continue;
            inline for (comptime std.enums.values(field.type)) |choice| {
                var recipes = gen.Recipes{};
                @field(@field(recipes, model.name), field.name) = choice;
                try Check.all(kind, recipes);
            }
        }
    }
}

fn wideFixture(side: f32) !World {
    var plot = World{ .floor_w = 32, .floor_d = 32 };
    defer plot.deinit();
    terrain.paint(&plot, 4, 7, 4, 7, 1);
    _ = try plot.add(.{ .kind = .tree, .x = -15.8, .z = 3, .seed = 5 });
    _ = try plot.add(.{ .kind = .wall, .x = 8, .z = -15.5, .shape = jitter.defaultShape(.wall) });
    _ = try plot.add(.{ .kind = .grass, .x = 2, .z = 5, .seed = 8 });
    _ = try plot.add(.{ .kind = .explosive_barrel, .x = -4, .z = -4 });
    _ = try plot.add(.{ .kind = .lying_skeleton, .x = 9, .z = 9 });
    return large_worlds.surround(&plot, side, .filled);
}

const Walk = struct {
    chunks: Chunks,
    ground: *terrain.Ground,
    ring: ?Ring = null,

    fn start(side: f32) !Walk {
        var map = try wideFixture(side);
        defer map.deinit();
        return over(&map);
    }

    fn over(map: *const World) !Walk {
        const ground = try grove.groundOf(map);
        errdefer ground.destroy();
        return .{ .chunks = try .init(map, .{}, &.{}, ground), .ground = ground };
    }

    fn deinit(w: *Walk) void {
        w.chunks.deinit();
        w.ground.destroy();
    }

    fn settle(w: *Walk, pos: V) !void {
        const stream = w.chunks.stream.?;
        for (0..1000) |_| {
            if (stream.wanted.items.len == 0 and stream.sending.items.len == 0) return;
            w.waitForBuilds();
            try w.step(pos);
        }
        return error.NeverSettled;
    }

    fn step(w: *Walk, pos: V) !void {
        w.ring = .follow(w.ring, pos, 50);
        var budget = Budget.frame();
        try w.chunks.update(w.ring.?, w.ground, &budget);
    }

    fn expectWhole(w: *const Walk) !void {
        const source = w.chunks.source;
        for (source.plots, 0..) |plot, i| {
            if (plot == null) continue;
            const at = Source.area.chunk(i);
            const distance = source.distance(at, w.ring.?.pos);
            if (distance <= w.ring.?.sight) try testing.expect(w.chunks.held.contains(at));
            if (distance > w.ring.?.release) try testing.expect(!w.chunks.held.contains(at));
        }
    }

    fn waitForBuilds(w: *const Walk) void {
        for (&w.chunks.stream.?.loader.slots) |*slot| if (slot.state == .busy) slot.done.wait();
    }
};

const sprint_step = sprint_speed * @import("sim_time.zig").tick;

test "a sprint across a wide map sees every chunk and none is late when a build takes up to a second" {
    var walk = try Walk.start(512);
    defer walk.deinit();
    var x: f32 = -240;
    var frame: usize = 0;
    while (x < 240) : (x += sprint_step) {
        try walk.step(v(x, 0, 3));
        try walk.expectWhole();
        frame += 1;
        if (frame % 60 == 0) walk.waitForBuilds();
    }
    try testing.expectEqual(0, walk.chunks.late);
}

test "a visible chunk that is not ready is built at once and counted" {
    var walk = try Walk.start(512);
    defer walk.deinit();
    try walk.step(v(-240, 0, 3));
    try testing.expect(walk.ring.?.arrived);
    try testing.expectEqual(0, walk.chunks.late);
    var late: usize = 0;
    var x: f32 = -240;
    while (x < 200) : (x += 40) {
        const before = try testing.allocator.dupe(At, walk.chunks.held.keys());
        defer testing.allocator.free(before);
        try walk.step(v(x, 0, 3));
        try walk.expectWhole();
        try testing.expect(!walk.ring.?.arrived);
        for (walk.chunks.held.keys()) |at| {
            for (before) |held| {
                if (std.meta.eql(held, at)) break;
            } else late += @intFromBool(walk.chunks.source.distance(at, walk.ring.?.pos) <= walk.ring.?.sight);
        }
    }
    try testing.expectEqual(late, walk.chunks.late);
    try testing.expect(late > 0);
    try walk.step(v(-240, 0, 3));
    try testing.expect(walk.ring.?.arrived);
    try walk.expectWhole();
    try testing.expectEqual(late, walk.chunks.late);
}

test "a wider map holds no more scenery around the same spot" {
    var held: [2]usize = undefined;
    var bytes: [2]usize = undefined;
    for ([_]f32{ 512, 1024 }, &held, &bytes) |side, *count, *size| {
        var walk = try Walk.start(side);
        defer walk.deinit();
        try testing.expectEqual(0, walk.chunks.held.count());
        for ([_]f32{ 0, 45, 90, 45, 0 }) |x| try walk.step(v(x, 0, 3));
        try walk.settle(v(0, 0, 3));
        count.* = walk.chunks.held.count();
        const source = walk.chunks.source;
        size.* = walk.chunks.residentBytes() - source.bytes();
        try testing.expect(count.* < source.chunkCount());
    }
    try testing.expectEqual(held[0], held[1]);
    try testing.expectEqual(bytes[0], bytes[1]);
}

test "a chunk stays loaded where its boulder rolls and arrives with hidden objects hidden" {
    var map = World{ .floor_w = 512, .floor_d = 512 };
    defer map.deinit();
    const group = @import("map_names.zig").boundedName("slide");
    const id = try map.add(.{ .kind = .boulder, .x = -200, .z = 0, .location_name = group, .roll_to = .{ 0, 0 } });
    const grass = try map.add(.{ .kind = .grass, .x = 60, .z = 0 });
    var walk = try Walk.over(&map);
    defer walk.deinit();
    try walk.chunks.hide(&.{grass});
    try walk.step(v(200, 0, 0));
    try testing.expect(walk.chunks.held.get(.of(-200, 0)) == null);
    try walk.step(v(0, 0, 0));
    try testing.expectEqual(id, walk.chunks.held.get(.of(-200, 0)).?.pieces.get(.falling).batch.items[0].id);
    var tufts = walk.chunks.items(.grass);
    try testing.expect(tufts.next().?.hidden);
}

test "chunks that were loading while the ground changed arrive on the new ground" {
    var map = World{ .floor_w = 512, .floor_d = 512 };
    defer map.deinit();
    for ([_]f32{ 130, 135, 140 }) |x| _ = try map.add(.{ .kind = .tree, .x = x, .z = 0 });
    var walk = try Walk.over(&map);
    defer walk.deinit();
    try walk.step(v(0, 0, 0));
    try walk.step(v(30, 0, 0));
    try testing.expect(walk.chunks.stream.?.loader.building(.of(130, 0)));
    terrain.paint(&map, 128, 142, -4, 4, 1);
    walk.ground.destroy();
    walk.ground = try grove.groundOf(&map);
    walk.waitForBuilds();
    try walk.step(v(30, 0, 0));
    try testing.expect(walk.chunks.held.get(.of(130, 0)) == null);
    try walk.settle(v(30, 0, 0));
    const chunk = walk.chunks.held.get(.of(130, 0)).?;
    try testing.expect(!chunk.outdated(walk.chunks.source, walk.ground, .of(130, 0)));
    try testing.expect(walk.ground.rise(130, 0) > 0);
}

test "an edit on a wide map swaps only its chunk and the rest of the stream follows the new map" {
    var map = try wideFixture(512);
    defer map.deinit();
    var walk = try Walk.over(&map);
    defer walk.deinit();
    try walk.step(v(0, 0, 0));
    const tree = for (map.placements.items) |*p| {
        if (p.kind == .tree and @abs(p.x) < 20 and @abs(p.z) < 20) break p.id;
    } else return error.MissingTree;
    const far = for (map.placements.items) |*p| {
        if (p.kind == .tree and p.x > 200 and @abs(p.z) < 20) break p.id;
    } else return error.MissingTree;
    map.get(tree).?.seed += 1;
    map.get(far).?.seed += 1;
    var plan = try walk.chunks.plan(&map, .{}, &.{}, walk.ground);
    defer plan.deinit();
    try testing.expectEqual(1, plan.changes.len);
    try plan.takeGround(walk.ground);
    try plan.run();
    try plan.upload();
    const before = walk.chunks.held.count();
    try walk.chunks.install(&plan);
    try testing.expectEqual(before, walk.chunks.held.count());
    try walk.step(v(0, 0, 0));
    try testing.expectEqual(0, walk.chunks.late);
    try walk.step(v(map.at(far).?.x, 0, 0));
    const moved = map.at(far).?;
    for (walk.chunks.source.picks(.of(moved.x, moved.z))) |*p| {
        if (p.id == far) break try testing.expectEqual(moved, p.*);
    } else return error.MissingTree;
    try walk.expectWhole();
}

test "a floor that stops streaming shows every chunk even when the view moved during the bake" {
    var map = World{ .floor_w = 512, .floor_d = 512 };
    defer map.deinit();
    const tree = try map.add(.{ .kind = .tree, .x = 90, .z = 4 });
    _ = try map.add(.{ .kind = .grass, .x = 90, .z = 6 });
    _ = try map.add(.{ .kind = .rock, .x = 90, .z = -6 });
    const gone = try map.add(.{ .kind = .rock, .x = -125, .z = 4 });
    var walk = try Walk.over(&map);
    defer walk.deinit();
    try walk.step(v(0, 0, 0));
    try testing.expect(walk.chunks.held.contains(.of(90, 4)) and walk.chunks.held.contains(.of(90, -6)));
    try testing.expect(!walk.chunks.held.contains(.of(-125, 4)));

    map.floor_w = chunk_stream.whole_floor;
    map.floor_d = chunk_stream.whole_floor;
    map.get(tree).?.seed += 1;
    _ = map.placements.orderedRemove(map.indexOf(gone).?);
    const ground = try grove.groundOf(&map);
    defer ground.destroy();
    var plan = try walk.chunks.plan(&map, .{}, &.{}, ground);
    defer plan.deinit();
    try plan.takeGround(ground);
    try plan.run();
    try plan.upload();
    try walk.step(v(-120, 0, 0));
    try testing.expect(!walk.chunks.held.contains(.of(90, 4)) and walk.chunks.held.contains(.of(-125, 4)));
    try walk.chunks.install(&plan);

    var fresh = try Chunks.init(&map, .{}, &.{}, ground);
    defer fresh.deinit();
    try testing.expectEqual(fresh.held.count(), walk.chunks.held.count());
    for (grove.batch_kinds) |kind| try testing.expectEqual(fresh.count(kind), walk.chunks.count(kind));
}
