const std = @import("std");
const rl = @import("raylib");
const world = @import("world.zig");
const arena = @import("arena.zig");
const art = @import("art.zig");
const grove = @import("grove.zig");
const paper = @import("paper.zig");
const sim = @import("game.zig");
const lighting = @import("lighting.zig");
const retro = @import("retro.zig");
const gen = @import("generation.zig");
const wardrobe = @import("wardrobe.zig");
const editor = @import("editor.zig");
const editor_tool = @import("editor_tool.zig");
const ui = @import("editor_ui.zig");
const jitter = @import("jitter.zig");
const vision = @import("vision.zig");
const Placement = world.Placement;
const V = rl.Vector3;
const v = V.init;
const gl = rl.gl;
const gpa = std.heap.page_allocator;

pub const bake_delay: f32 = 0.25;
pub const day_phase = vision.early_afternoon;
// Draws the floor's outline a hair inside its edge, where the ground still has a height.
const rim_inset: f32 = 0.9999;

const Key = struct {
    kind: world.Kind,
    seed: u64,
    shape: world.Shape = .{},
    recipe: u64 = 0,
    style: ?gen.Style = null,
    fitting: wardrobe.Fitting = .{},

    fn of(p: Placement, batch: *Collection, area: *arena.Arena) Key {
        var k = Key{ .kind = p.kind, .seed = p.seed, .style = p.style, .fitting = area.cuts().fitting(p) };
        if (p.kind.ruin()) {
            k.shape = p.shape;
        } else if (wardrobe.Model.of(p.kind).generator()) |generator| k.recipe = batch.recipeHash(generator);
        return k;
    }
};

const Collection = struct {
    recipes: gen.Recipes,
    hashes: std.EnumArray(gen.Kind, ?u64) = .initFill(null),
    specimens_used: usize = 0,

    fn recipeHash(c: *Collection, generator: gen.Kind) u64 {
        const cached = c.hashes.getPtr(generator);
        if (cached.*) |hash| return hash;
        var h = std.hash.Wyhash.init(@intFromEnum(generator));
        switch (generator) {
            inline else => |tag| std.hash.autoHash(&h, @field(c.recipes, @tagName(tag))),
        }
        cached.* = h.final();
        return cached.*.?;
    }
};

const KeyContext = struct {
    pub fn hash(_: KeyContext, k: Key) u64 {
        var h = std.hash.Wyhash.init(0);
        inline for (std.meta.fields(Key)) |key| {
            if (key.type != world.Shape) {
                std.hash.autoHash(&h, @field(k, key.name));
            } else inline for (std.meta.fields(world.Shape)) |f| {
                const value = @field(k.shape, f.name);
                // `autoHash` refuses floats; adding zero folds -0 into 0 so equal shapes hash alike.
                if (@typeInfo(f.type) == .float) std.hash.autoHash(&h, @as(std.meta.Int(.unsigned, @bitSizeOf(f.type)), @bitCast(value + 0))) else std.hash.autoHash(&h, value);
            }
        }
        return h.final();
    }
    pub fn eql(_: KeyContext, a: Key, b: Key) bool {
        return std.meta.eql(a, b);
    }
};

// A change in ground height moves both baked meshes and the fixtures used for lighting.
fn seatHash(e: *const editor.Editor) u64 {
    var h = std.hash.Wyhash.init(1);
    const ground = e.builtGround();
    for (e.map.placements.items) |p| {
        if (!grove.baked(p.kind) and !p.kind.fixture()) continue;
        std.hash.autoHash(&h, p.id);
        std.hash.autoHash(&h, @as(u32, @bitCast(ground.rise(p.x, p.z))));
        if (p.kind.floating()) std.hash.autoHash(&h, @as(u32, @bitCast(ground.top(p.x, p.z))));
    }
    return h.final();
}

const Draw = struct { array: ?paper.VertexArray, run: paper.Run, matrix: rl.Matrix, casts_shadow: bool, debris_anchor: V = v(0, 0, 0) };
const Caster = struct { vao: u32, run: paper.Run, matrix: rl.Matrix };
const Specimen = struct { batch: grove.Batch, used: u64 };
const LayoutRevision = struct {
    map: u32,
    scene: editor.SceneRevision,
    placements: usize,
    arena_sight: arena.Arena.SightRevision,
    boulder_script_revision: u64,

    fn of(e: *const editor.Editor, area: *const arena.Arena) LayoutRevision {
        return .{
            .map = e.map_serial,
            .scene = e.sceneRevision(),
            .placements = e.map.placements.items.len,
            .arena_sight = area.sightRevision(),
            .boulder_script_revision = if (area.dropBoulders().len != 0) e.history.map_revision else 0,
        };
    }

    fn matches(revision: LayoutRevision, current: LayoutRevision) bool {
        return revision.map == current.map and revision.placements == current.placements and
            revision.boulder_script_revision == current.boulder_script_revision and
            std.meta.eql(revision.scene, current.scene) and revision.arena_sight.eql(current.arena_sight);
    }
};
const CollectionInputs = struct {
    revision: editor.SceneRevision,
    cuts_serial: u64,
    arena_serial: u64,
    ghost: ?Placement,
    recipes: gen.Recipes,

    fn sameCuts(a: CollectionInputs, b: CollectionInputs) bool {
        return a.cuts_serial == b.cuts_serial and a.arena_serial == b.arena_serial;
    }

    fn sameBesidesStartAndGhost(a: CollectionInputs, b: CollectionInputs) bool {
        var same = a;
        same.revision.start = b.revision.start;
        same.ghost = b.ghost;
        return std.meta.eql(same, b);
    }
};

const CutsRevision = struct {
    edits: u64,
    layout: u64,
    ground: u64,

    fn of(e: *const editor.Editor, area: *const arena.Arena) CutsRevision {
        return .{ .edits = e.cuts_serial, .layout = area.version(), .ground = area.groundMap().serial };
    }
};

// How long each collected list was before the ghost joined it, so a moving ghost re-collects alone.
const Base = struct {
    draws: usize,
    actors: std.EnumArray(arena.PlacementCap, usize),
};

const actorOwner = editor.actorOwner;

const actor_caps = caps: {
    const caps = std.enums.values(arena.PlacementCap);
    var actors: [caps.len]arena.PlacementCap = undefined;
    var count: usize = 0;
    for (caps) |cap| {
        if (actorOwner(cap) == null) continue;
        actors[count] = cap;
        count += 1;
    }
    break :caps actors[0..count].*;
};

fn ActorList(comptime cap: arena.PlacementCap) type {
    const Owner = switch (actorOwner(cap).?) {
        .view => View,
        .game => sim.Game,
    };
    return @FieldType(Owner, @tagName(cap));
}

fn actorList(view: *View, comptime cap: arena.PlacementCap) *ActorList(cap) {
    return switch (comptime actorOwner(cap).?) {
        .view => &@field(view, @tagName(cap)),
        .game => &@field(view.game, @tagName(cap)),
    };
}
const max_specimens = 512;

const Bake = struct {
    mesh: grove.Mesh,
    replacements: grove.BatchSet = .initFull(),
    stamp: u64,
    ground_serial: u64,
    result: anyerror!void = error.BakePending,
    done: std.atomic.Value(bool) = .init(false),
    thread: ?std.Thread = null,

    fn run(b: *Bake) void {
        b.result = b.generate();
        b.done.store(true, .release);
    }

    fn generate(b: *Bake) !void {
        const ground = try gpa.create(arena.terrain.Ground);
        defer gpa.destroy(ground);
        ground.buildEditorSurface(&b.mesh.world);
        try b.mesh.generateSelectedOn(ground, b.replacements);
    }

    fn destroy(b: *Bake) void {
        b.mesh.deinit();
        gpa.destroy(b);
    }

    fn wait(b: *Bake) void {
        if (b.thread) |t| t.join();
        b.thread = null;
    }
};

pub const View = struct {
    // Ids edited since the last bake, with the edit stamp that made them live.
    live: std.AutoArrayHashMapUnmanaged(u32, u64) = .{},
    stamp: u64 = 0,
    specimens: std.HashMapUnmanaged(Key, Specimen, KeyContext, 80) = .{},
    ghost_specimen: ?struct { key: Key, batch: grove.Batch } = null,
    collected: u64 = 0,
    last_collection: ?CollectionInputs = null,
    draws: std.ArrayListUnmanaged(Draw) = .{},
    casters: std.ArrayListUnmanaged(Caster) = .{},
    sweep_at: usize = max_specimens,
    live_moved: bool = false,
    gates: std.BoundedArray(arena.Gate, arena.max_drawn_gates) = .{},
    braziers: std.BoundedArray(arena.Brazier, arena.max_drawn_braziers) = .{},
    spawns: std.BoundedArray(arena.Spawn, arena.PlacementCap.spawns.drawn()) = .{},
    bridges: std.BoundedArray(arena.bridge.Span, arena.PlacementCap.bridges.drawn()) = .{},
    fireflies: std.BoundedArray(arena.FireflyGroup, arena.PlacementCap.fireflies.drawn()) = .{},
    base: ?Base = null,
    outlines: Outlines = .{},
    fixture_ghost: ?Placement = null,
    bake: ?*Bake = null,
    since_edit: f32 = 0,
    stale: bool = false,
    bake_failure: ?anyerror = null,
    preview: bool = false,
    game: sim.Game = .{},
    bakes: usize = 0,
    recipes: gen.Recipes = .{},
    ground_serial: u64 = 0,
    layout_ground_serial: u64 = 0,
    layout_area_serial: u64 = 0,
    layout_revision: ?LayoutRevision = null,
    synced_cuts: ?CutsRevision = null,
    map_serial: u32 = 0,
    seats: u64 = 0,
    rim: Rim = .{},

    fn markStale(view: *View) void {
        view.stale = true;
        view.bake_failure = null;
        view.since_edit = 0;
    }

    pub fn dropBake(view: *View) void {
        const b = view.bake orelse return;
        b.wait();
        b.destroy();
        view.bake = null;
    }

    pub fn deinit(view: *View) void {
        view.dropBake();
        view.dropSpecimens();
        if (view.ghost_specimen) |*ghost| ghost.batch.deinit();
        view.specimens.deinit(gpa);
        view.live.deinit(gpa);
        view.draws.deinit(gpa);
        view.casters.deinit(gpa);
        view.outlines.segments.deinit(gpa);
        view.outlines.draft.segments.deinit(gpa);
    }

    fn dropSpecimens(view: *View) void {
        var it = view.specimens.valueIterator();
        while (it.next()) |s| s.batch.deinit();
        view.specimens.clearRetainingCapacity();
    }

    fn dropStaleSpecimens(view: *View) void {
        var stale = std.ArrayListUnmanaged(Key){};
        defer stale.deinit(gpa);
        var it = view.specimens.iterator();
        while (it.next()) |entry| if (entry.value_ptr.used + 1 < view.collected) stale.append(gpa, entry.key_ptr.*) catch return;
        for (stale.items) |key| if (view.specimens.fetchRemove(key)) |gone| gone.value.batch.deinit();
    }

    fn specimen(view: *View, p: Placement, c: *Collection, area: *arena.Arena) !grove.Batch {
        const key = Key.of(p, c, area);
        if (p.id == world.unplaced_id) {
            if (view.ghost_specimen) |ghost| if (KeyContext.eql(.{}, key, ghost.key)) return ghost.batch;
            const batch = try buildSpecimen(p, c.recipes, key.fitting);
            if (view.ghost_specimen) |*ghost| ghost.batch.deinit();
            view.ghost_specimen = .{ .key = key, .batch = batch };
            return batch;
        }
        if (view.specimens.getPtr(key)) |s| {
            if (s.used != view.collected) c.specimens_used += 1;
            s.used = view.collected;
            return s.batch;
        }
        var batch = try buildSpecimen(p, c.recipes, key.fitting);
        errdefer batch.deinit();
        try view.specimens.put(gpa, key, .{ .batch = batch, .used = view.collected });
        c.specimens_used += 1;
        return batch;
    }

    fn buildSpecimen(p: Placement, recipes: gen.Recipes, fitting: wardrobe.Fitting) !grove.Batch {
        var batch = try grove.localBatch(p, recipes, fitting);
        errdefer batch.deinit();
        try batch.upload();
        return batch;
    }

    // The renderer already holds the baked grove for this map.
    pub fn adopt(view: *View, e: *editor.Editor, renderer: *lighting.Renderer, area: *arena.Arena) !void {
        const ground = e.groundNow();
        _ = try view.stageLayout(e, ground, area, true);
        renderer.dropCachedShadows();
        view.last_collection = null;
        view.map_serial = e.map_serial;
        view.recipes = renderer.grove.recipes;
        view.live.clearRetainingCapacity();
        view.stale = false;
        view.bake_failure = null;
        e.changes.clearRetainingCapacity();
        e.floor_changed = false;
        view.ground_serial = ground.serial;
        buildRim(&view.rim, e);
        view.seats = seatHash(e);
    }

    pub fn loadLayout(view: *View, map: *const world.World, ground: *const arena.terrain.Ground, area: *arena.Arena, cuts_state: arena.CutState) !bool {
        const same_geometry = try area.loadEditorOn(map, ground, cuts_state);
        view.layout_ground_serial = ground.serial;
        view.layout_area_serial = area.groundMap().serial;
        view.layout_revision = null;
        return same_geometry;
    }

    fn stageLayout(view: *View, e: *const editor.Editor, ground: *const arena.terrain.Ground, area: *arena.Arena, copy_surface: bool) !bool {
        const cuts_state: arena.CutState = if (view.cutsCurrent(CutsRevision.of(e, area))) .current else .sync;
        const same_geometry = if (copy_surface)
            try view.loadLayout(&e.map, ground, area, cuts_state)
        else
            try area.refreshEditorLayout(&e.map, cuts_state);
        view.layout_revision = LayoutRevision.of(e, area);
        view.synced_cuts = CutsRevision.of(e, area);
        return same_geometry;
    }

    fn syncCuts(view: *View, e: *const editor.Editor, area: *arena.Arena) !void {
        const revision = CutsRevision.of(e, area);
        if (view.cutsCurrent(revision)) return;
        try area.syncCuts(e.map.placements.items);
        view.synced_cuts = revision;
    }

    fn cutsCurrent(view: *const View, revision: CutsRevision) bool {
        return if (view.synced_cuts) |synced| std.meta.eql(synced, revision) else false;
    }

    fn matchesLayoutGround(view: *const View, ground: *const arena.terrain.Ground, area: *const arena.Arena) bool {
        return view.layout_ground_serial == ground.serial and view.layout_area_serial == area.groundMap().serial;
    }

    pub fn rebuildMap(view: *View, e: *editor.Editor, renderer: *lighting.Renderer, area: *arena.Arena) !void {
        view.dropBake();
        try view.syncCuts(e, area);
        try renderer.grove.rebuild(&e.map, area.cuts(), e.groundNow());
        try view.adopt(e, renderer, area);
    }

    fn sync(view: *View, e: *editor.Editor, renderer: *lighting.Renderer, area: *arena.Arena) !void {
        if (e.map_serial != view.map_serial) try view.rebuildMap(e, renderer, area);
        var it = e.changes.iterator();
        var shadows_moved = e.floor_changed;
        var went_live = false;
        var layout_changed = false;
        while (it.next()) |entry| {
            const id = entry.key_ptr.*;
            const kind = entry.value_ptr.*;
            switch (kind.group()) {
                .trunk, .ruin, .fixture, .landform, .cliff, .container, .shrine, .prop, .bridge => layout_changed = true,
                .tuft, .foe, .wildlife, .item, .decor, .location => {},
            }
            if (!grove.baked(kind)) switch (kind.group()) {
                .fixture, .landform, .container, .shrine => {},
                .trunk, .tuft, .ruin, .foe, .cliff, .wildlife, .item, .prop, .decor, .bridge, .location => continue,
            };
            view.stamp += 1;
            const slot = try view.live.getOrPut(gpa, id);
            slot.value_ptr.* = view.stamp;
            if (!slot.found_existing) {
                went_live = true;
                if (grove.castsShadow(kind)) shadows_moved = true;
            }
            if (staticFixture(kind)) shadows_moved = true;
            view.markStale();
        }
        if (went_live) renderer.grove.hide(&view.live);
        // New ground under baked objects re-seats them on the next bake; a stroke that moves none of them needs none.
        if (view.groundChanged(e, &renderer.grove, area)) shadows_moved = true;
        if (view.fixtureGhostMoved(e.ghost)) shadows_moved = true;
        if (shadows_moved) renderer.dropCachedShadows();
        const ground = e.builtGround();
        const copy_surface = !view.matchesLayoutGround(ground, area);
        if (copy_surface or layout_changed) {
            const before = area.sightRevision();
            if (try view.stageLayout(e, ground, area, copy_surface)) renderer.keepMapUpload(before, area.sightRevision());
        }
        e.changes.clearRetainingCapacity();
        if (e.floor_changed) {
            e.floor_changed = false;
            view.markStale();
        }
    }

    fn groundChanged(view: *View, e: *editor.Editor, baked: *const grove.Mesh, area: *const arena.Arena) bool {
        const ground = e.groundNow();
        if (ground.serial == view.ground_serial) return false;
        const previous = area.groundMap();
        const have_previous = view.bake_failure == null and view.layout_ground_serial == view.ground_serial and view.layout_area_serial == previous.serial;
        view.ground_serial = ground.serial;
        buildRim(&view.rim, e);
        const seats = seatHash(e);
        // While a bake runs, the drawn grove predates it; its swap checks the footings against the ground then.
        const needs_bake = seats != view.seats or footing: {
            if (view.stale or view.bake != null) break :footing false;
            break :footing baked.footingMoved(ground, if (have_previous) previous else null);
        };
        if (needs_bake) {
            view.seats = seats;
            view.markStale();
        }
        return true;
    }

    fn fixtureGhostMoved(view: *View, ghost: ?Placement) bool {
        const fixture = if (ghost != null and staticFixture(ghost.?.kind)) ghost else null;
        const moved = !std.meta.eql(view.fixture_ghost, fixture);
        view.fixture_ghost = fixture;
        return moved;
    }

    fn staticFixture(kind: world.Kind) bool {
        return kind.fixture() and kind != .iron_gate;
    }

    fn startBake(view: *View, e: *const editor.Editor, previous: *const grove.Mesh, recipes: gen.Recipes, area: *arena.Arena) !void {
        try view.syncCuts(e, area);
        const b = try gpa.create(Bake);
        errdefer gpa.destroy(b);
        b.* = .{ .mesh = try grove.Mesh.snapshot(&e.map, recipes, area.cuts()), .stamp = view.stamp, .ground_serial = e.builtGround().serial };
        errdefer b.mesh.deinit();
        b.replacements = previous.changedBatches(&b.mesh);
        if (b.replacements.count() == 0) {
            b.result = {};
            b.done.store(true, .release);
        } else b.thread = try std.Thread.spawn(.{}, Bake.run, .{b});
        view.bake = b;
        view.seats = seatHash(e);
        view.stale = false;
        view.bake_failure = null;
    }

    // Swaps a finished bake in; anything edited after the bake started stays live.
    fn finishBake(view: *View, e: *editor.Editor, renderer: *lighting.Renderer, area: *arena.Arena) void {
        const b = view.bake orelse return;
        if (!b.done.load(.acquire)) return;
        b.wait();
        view.bake = null;
        defer b.destroy();
        view.installBake(b, e, renderer, area) catch |err| {
            if (view.stale) return;
            if (b.ground_serial != e.groundNow().serial) view.markStale() else view.bakeFailed(e, err);
        };
    }

    fn bakeFailed(view: *View, e: *editor.Editor, err: anyerror) void {
        view.bake_failure = err;
        e.say("Baking map failed: {s}", .{@errorName(err)});
    }

    fn installBake(view: *View, b: *Bake, e: *editor.Editor, renderer: *lighting.Renderer, area: *arena.Arena) !void {
        try b.result;
        try b.mesh.upload();
        const ground = e.groundNow();
        const copy_surface = !view.matchesLayoutGround(ground, area) or ground.cover_version != area.groundMap().cover_version;
        const same_layout = if (view.layout_revision) |revision| revision.matches(LayoutRevision.of(e, area)) else false;
        if (copy_surface or !same_layout) {
            _ = try view.stageLayout(e, ground, area, copy_surface);
        }
        area.applyTrunks(b.mesh.recipes);
        if (ground.serial == b.ground_serial) b.mesh.ground_serial = area.groundMap().serial;
        renderer.dropCachedShadows();
        b.mesh.retainBatches(&renderer.grove, b.replacements);
        std.mem.swap(grove.Mesh, &renderer.grove, &b.mesh);
        var i: usize = 0;
        while (i < view.live.count()) {
            if (view.live.values()[i] <= b.stamp) {
                view.live.swapRemoveAt(i);
            } else i += 1;
        }
        renderer.grove.hide(&view.live);
        view.bakes += 1;
        view.last_collection = null;
        if (ground.serial != b.ground_serial and !view.stale and renderer.grove.footingMoved(ground, null)) view.markStale();
    }

    pub fn flush(view: *View, e: *editor.Editor, renderer: *lighting.Renderer, recipes: gen.Recipes, area: *arena.Arena) !void {
        try view.sync(e, renderer, area);
        if (view.bake) |b| {
            b.wait();
            view.finishBake(e, renderer, area);
        }
        if (view.bake_failure != null or view.stale or view.live.count() > 0 or !std.meta.eql(renderer.grove.recipes, recipes)) {
            try view.startBake(e, &renderer.grove, recipes, area);
            view.bake.?.wait();
            view.finishBake(e, renderer, area);
            if (view.bake_failure) |err| return err;
        }
    }

    pub fn frame(view: *View, e: *editor.Editor, renderer: *lighting.Renderer, looks: wardrobe.Looks, dt: f32, area: *arena.Arena) !void {
        try view.sync(e, renderer, area);
        if (!std.meta.eql(view.recipes, looks.generators)) {
            view.recipes = looks.generators;
            view.markStale();
        }
        view.since_edit += dt;
        view.finishBake(e, renderer, area);
        const behind = !std.meta.eql(renderer.grove.recipes, looks.generators);
        if (view.bake_failure == null and (view.stale or behind) and view.bake == null and view.since_edit >= bake_delay and e.gesture == null and e.stroke == null) {
            view.startBake(e, &renderer.grove, looks.generators, area) catch |err| view.bakeFailed(e, err);
        }
        try view.collect(e, looks.generators, area);
        renderer.scene = .{
            .props = .{ .gates = view.gates.constSlice(), .braziers = view.braziers.constSlice(), .ground = e.builtGround() },
            .bridges = view.bridges.constSlice(),
            .fireflies = view.fireflies.constSlice(),
            .live = .{ .ctx = view, .draw = drawLive },
            .moved = view.live_moved,
        };
    }

    // Live casters are added after copying the cached static sun map.
    fn trackCasters(view: *View) !void {
        var n: usize = 0;
        for (view.draws.items) |d| {
            if (!d.casts_shadow) continue;
            const caster = Caster{ .vao = if (d.array) |array| array.vao else 0, .run = d.run, .matrix = d.matrix };
            if (n == view.casters.items.len) {
                try view.casters.append(gpa, caster);
                view.live_moved = true;
            } else if (!std.meta.eql(caster, view.casters.items[n])) {
                view.casters.items[n] = caster;
                view.live_moved = true;
            }
            n += 1;
        }
        if (view.casters.items.len > n) {
            view.casters.shrinkRetainingCapacity(n);
            view.live_moved = true;
        }
    }

    fn collect(view: *View, e: *editor.Editor, recipes: gen.Recipes, area: *arena.Arena) !void {
        const inputs = CollectionInputs{ .revision = e.sceneRevision(), .cuts_serial = e.cuts_serial, .arena_serial = area.groundMap().serial, .ghost = e.ghost, .recipes = recipes };
        var sync_cuts = true;
        var kept_actors: ?Base = null;
        var previous_ghost: ?Placement = null;
        if (view.last_collection) |previous| {
            if (std.meta.eql(inputs, previous)) return;
            if (view.base) |base| if (inputs.sameBesidesStartAndGhost(previous)) {
                if (!std.meta.eql(inputs.revision.start, previous.revision.start)) view.poseHero(e);
                if (!std.meta.eql(inputs.ghost, previous.ghost)) return view.collectGhost(e, base, inputs, previous.ghost, area);
                view.last_collection = inputs;
                return;
            };
            sync_cuts = !inputs.sameCuts(previous);
            if (!sync_cuts and inputs.revision.actors == previous.revision.actors and
                inputs.revision.geometry.ground == previous.revision.geometry.ground) kept_actors = view.base;
            previous_ghost = previous.ghost;
        }
        view.last_collection = null;
        view.base = null;
        if (sync_cuts) try view.syncCuts(e, area);
        view.draws.clearRetainingCapacity();
        view.collected += 1;
        inline for (actor_caps) |cap| {
            const list = actorList(view, cap);
            if (kept_actors) |base| list.len = base.actors.get(cap) else list.* = .{};
        }
        var c = Collection{ .recipes = recipes };
        const ground = e.builtGround();
        const live = view.live.keys();
        var sorted_ids: [32]u32 = undefined;
        if (kept_actors != null and live.len <= @min(sorted_ids.len, e.map.placements.items.len / 16)) {
            const ids = sorted_ids[0..live.len];
            @memcpy(ids, live);
            std.mem.sort(u32, ids, {}, std.sort.asc(u32));
            for (ids) |id| {
                if (e.map.at(id)) |p| try view.collectOne(p, ground, &c, area, false);
            }
        } else {
            for (e.map.placements.items) |p| try view.collectOne(p, ground, &c, area, kept_actors == null);
        }
        const base = view.measure();
        try view.collectPreview(e, &c, area);
        view.trimSpecimens(c.specimens_used);
        view.poseHero(e);
        if (kept_actors == null) view.game.placeFoes(view.spawns.constSlice()) else view.updatePreviewFoe(base, previous_ghost, e.ghost);
        try view.trackCasters();
        view.base = base;
        view.last_collection = inputs;
    }

    fn measure(view: *View) Base {
        var actors = std.EnumArray(arena.PlacementCap, usize).initFill(0);
        inline for (actor_caps) |cap| actors.set(cap, actorList(view, cap).len);
        return .{ .draws = view.draws.items.len, .actors = actors };
    }

    fn collectGhost(view: *View, e: *editor.Editor, base: Base, inputs: CollectionInputs, previous: ?Placement, area: *arena.Arena) !void {
        view.last_collection = null;
        view.base = null;
        view.draws.shrinkRetainingCapacity(base.draws);
        inline for (actor_caps) |cap| actorList(view, cap).len = base.actors.get(cap);
        var c = Collection{ .recipes = inputs.recipes };
        try view.collectPreview(e, &c, area);
        view.updatePreviewFoe(base, previous, e.ghost);
        try view.trackCasters();
        view.base = base;
        view.last_collection = inputs;
    }

    fn updatePreviewFoe(view: *View, base: Base, previous: ?Placement, next: ?Placement) void {
        if ((previous == null or !previous.?.kind.foe()) and (next == null or !next.?.kind.foe())) return;
        const i = base.actors.get(.spawns);
        const spawns = view.spawns.constSlice();
        view.game.placePreviewFoe(i, if (i < spawns.len) spawns[i] else null);
    }

    fn collectPreview(view: *View, e: *editor.Editor, c: *Collection, area: *arena.Arena) !void {
        const p = e.ghost orelse return;
        if (p.kind.cliff()) {
            if (e.prospectiveCliff(p)) |at| actorList(view, .caves).append(.init(at)) catch {};
            return;
        }
        try view.collectOne(p, e.builtGround(), c, area, true);
    }

    fn trimSpecimens(view: *View, active: usize) void {
        const count = view.specimens.count();
        if (count < max_specimens or count == active) return;
        if (count < view.sweep_at and view.collected % 60 != 0) return;
        view.dropStaleSpecimens();
        view.sweep_at = @max(max_specimens, view.specimens.count() + max_specimens / 4);
    }

    fn collectOne(view: *View, p: Placement, ground: *const arena.terrain.Ground, c: *Collection, area: *arena.Arena, collect_actors: bool) !void {
        if (!grove.baked(p.kind)) {
            if (!collect_actors) return;
            const cap = arena.PlacementCap.of(p.kind) orelse return;
            if (actorOwner(cap) == null) return;
            switch (cap) {
                .bridges => actorList(view, .bridges).append(arena.bridge.Span.of(p, ground, area.cuts().fitting(p))) catch {},
                .caves => if (@import("cave.zig").site(p, ground)) |at| actorList(view, .caves).append(.init(at)) catch {},
                else => view.collectActor(cap, ground.seat(p), area.cuts().fitting(p), ground),
            }
            return;
        }
        if (p.id != world.unplaced_id and !view.live.contains(p.id)) return;
        const batch = try view.specimen(p, c, area);
        var posed = p;
        posed.lift += arena.DropBoulder.editorLift(&p);
        const matrices = grove.liveMatrices(posed, ground, c.recipes, batch.items);
        const debris_anchor = if (p.kind.floating()) grove.floatingAnchor(p, ground.seat(p), ground) else v(0, 0, 0);
        for (batch.items, matrices.constSlice()) |item, matrix| {
            if (item.count == 0) continue;
            try view.draws.append(gpa, .{
                .array = batch.array,
                .run = .{ .first = item.first, .count = item.count },
                .matrix = matrix,
                .casts_shadow = grove.castsShadow(p.kind),
                .debris_anchor = debris_anchor,
            });
        }
    }

    fn collectActor(view: *View, cap: arena.PlacementCap, seated: Placement, fitting: wardrobe.Fitting, ground: *const arena.terrain.Ground) void {
        switch (cap) {
            .items => actorList(view, .items).append(.fromPlacement(.of(seated), null)) catch {},
            .chests => actorList(view, .chests).append(.{ .at = arena.chestOf(seated) }) catch {},
            .crystals => actorList(view, .crystals).append(.{ .at = arena.crystalOf(seated) }) catch {},
            .birds => actorList(view, .birds).append(sim.Bird.spawn(seated, fitting)) catch {},
            .rats => actorList(view, .rats).append(sim.Rat.spawn(seated, fitting)) catch {},
            .schools => if (sim.School.spawn(seated, ground)) |s| actorList(view, .schools).append(s) catch {},
            .fireflies => actorList(view, .fireflies).append(.of(seated)) catch {},
            .gates => actorList(view, .gates).append(arena.fitted(arena.gateOf(seated), fitting)) catch {},
            .braziers => actorList(view, .braziers).append(arena.fitted(arena.brazierOf(seated), fitting)) catch {},
            .spawns => actorList(view, .spawns).append(arena.fitted(arena.spawnOf(seated), fitting)) catch {},
            .ramps, .ladders, .trees, .ruins, .props, .caves, .bridges, .locations => unreachable,
        }
    }

    fn poseHero(view: *View, e: *const editor.Editor) void {
        const g = &view.game;
        g.vision.everything = true;
        g.pos = e.startPosition();
        g.face = sim.facingOf(e.map.start.yaw);
    }

    const unfiltered = retro.Settings{};

    pub fn filter(view: *const View, settings: *const retro.Settings) *const retro.Settings {
        return if (view.preview) settings else &unfiltered;
    }

    pub fn draw(view: *View, renderer: *lighting.Renderer, camera: rl.Camera3D, looks: wardrobe.Looks, settings: *const retro.Settings, time: f32, area: *arena.Arena) !void {
        view.game.time = time;
        try renderer.draw(&view.game, camera, day_phase, view.filter(settings), time, looks, area);
        view.live_moved = false;
    }
};

fn drawLive(ctx: *const anyopaque, shader: rl.Shader, pass: lighting.Renderer.Live.Pass) void {
    const view: *const View = @ptrCast(@alignCast(ctx));
    if (view.draws.items.len == 0) return;
    const view_projection = paper.beginVertexArrays(shader, gl.rlGetTextureIdDefault());
    defer paper.endVertexArrays();
    const transform = paper.ModelUniform.init(shader, view_projection, if (pass == .surface) pass.surface.model else null);
    defer transform.reset();
    var debris_anchor = v(0, 0, 0);
    for (view.draws.items) |d| {
        if (pass == .shadow and !d.casts_shadow) continue;
        const array = d.array orelse continue;
        transform.put(d.matrix);
        if (pass == .surface and !std.meta.eql(debris_anchor, d.debris_anchor)) {
            debris_anchor = d.debris_anchor;
            gl.rlSetUniform(pass.surface.debris_anchor, &debris_anchor, @intFromEnum(rl.ShaderUniformDataType.vec3), 1);
        }
        var once = paper.Run.Once{ .run = d.run };
        array.drawRuns(&once);
    }
    if (pass == .surface and debris_anchor.z < 0) {
        const clear = v(0, 0, 0);
        gl.rlSetUniform(pass.surface.debris_anchor, &clear, @intFromEnum(rl.ShaderUniformDataType.vec3), 1);
    }
}

const Segment = struct { a: V, b: V, color: rl.Color };

fn directionArrow(from: V, to: V, color: rl.Color) [3]Segment {
    const dx = to.x - from.x;
    const dz = to.z - from.z;
    const length = @sqrt(dx * dx + dz * dz);
    const size = @min(0.38, length * 0.42);
    const back = rl.math.vector3Lerp(to, from, size / length);
    const wing = v(dz, 0, -dx).scale(0.64 * size / length);
    return .{
        .{ .a = from, .b = to, .color = color },
        .{ .a = back.add(wing), .b = to, .color = color },
        .{ .a = back.subtract(wing), .b = to, .color = color },
    };
}

// Outline geometry samples the ground per corner, so it is rebuilt only when what it outlines changes.
pub const Outlines = struct {
    const Span = arena.bridge.Span;

    segments: std.ArrayListUnmanaged(Segment) = .{},
    area_from: usize = 0,
    selection_end: usize = 0,
    ghost_from: usize = 0,
    of: ?Of = null,
    builds: usize = 0,
    selection_builds: usize = 0,
    draft: DraftOutline = .{},

    const Selection = struct { revision: editor.SceneRevision, ids: u64, areas_revision: ?u64 };
    const Of = struct { selection: Selection, hover: ?u32, ghost: ?Placement, ghost_ok: bool };

    pub fn track(o: *Outlines, e: *const editor.Editor, hover: ?u32, bridges: []const Span) !void {
        const of = Of{
            .selection = .{
                .revision = e.sceneRevision(),
                .ids = std.hash.Wyhash.hash(0, std.mem.sliceAsBytes(e.selection.items)),
                .areas_revision = if (e.armed == .area_border) e.history.map_revision else null,
            },
            .hover = hover,
            .ghost = e.ghost,
            .ghost_ok = e.ghost_state == .ok,
        };
        const previous = o.of;
        if (previous) |cached| if (std.meta.eql(cached, of)) return;
        o.of = null;
        o.builds += 1;
        const selection_changed = previous == null or !std.meta.eql(previous.?.selection, of.selection);
        if (selection_changed) {
            o.segments.clearRetainingCapacity();
            o.selection_builds += 1;
            for (e.map.placements.items) |*p| {
                if (p.kind == .location and !e.selected(p.id)) try o.outline(e, p.*, null, ui.water_blue);
                if (p.kind.bridge() or p.kind == .iron_gate or p.roll_to != null) {
                    try o.direction(e, p.*, bridgeSpan(e, p.*, bridges), if (e.selected(p.id)) ui.chosen else ui.water_blue);
                }
            }
            for (e.selection.items) |id| {
                const p = e.map.at(id) orelse continue;
                try o.outline(e, p, bridgeSpan(e, p, bridges), ui.chosen);
            }
            o.area_from = o.segments.items.len;
            if (of.selection.areas_revision != null) {
                const line = GroundLine(Listed){ .e = e, .out = .{ .segments = &o.segments, .color = ui.water_blue } };
                for (0..e.map.areas.cuts.items.len) |i| {
                    const path = e.map.areas.borderPath(i, e.map.floor());
                    try line.path(path.constSlice());
                }
            }
            o.selection_end = o.segments.items.len;
        }
        if (selection_changed or previous.?.hover != hover) {
            o.segments.shrinkRetainingCapacity(o.selection_end);
            if (hover) |id| if (!e.selected(id)) if (e.map.at(id)) |p| try o.outline(e, p, bridgeSpan(e, p, bridges), ui.hover_ring);
            o.ghost_from = o.segments.items.len;
        }
        o.segments.shrinkRetainingCapacity(o.ghost_from);
        if (e.ghost) |g| {
            const color = if (e.ghost_state == .ok) ui.ghost_white else ui.refused;
            const span = bridgeSpan(e, g, &.{});
            try o.outline(e, g, span, color);
            try o.direction(e, g, span, color);
        }
        o.of = of;
    }

    fn bridgeSpan(e: *const editor.Editor, p: Placement, bridges: []const Span) ?Span {
        if (!p.kind.bridge()) return null;
        for (bridges) |*span| if (span.id == p.id) return span.*;
        return Span.of(p, e.builtGround(), .{});
    }

    fn direction(o: *Outlines, e: *const editor.Editor, p: Placement, bridge: ?Span, color: rl.Color) !void {
        if (bridge) |span| {
            const lift = v(0, arena.floor_y + 0.065, 0);
            const from = span.deck(0, 0.08).add(lift);
            const to = span.deck(0, @min(0.46, 0.08 + 1.6 / span.run)).add(lift);
            try o.segments.appendSlice(gpa, &directionArrow(from, to, if (span.usable) color else ui.refused));
        } else if (p.kind == .iron_gate) {
            const facing = arena.masonry.Turn.of(p.yaw).forward();
            const approach = facing.scale(arena.Gate.opening_side);
            const near: f32 = 0.475;
            const far = near + 1.2;
            const from = e.overlayPoint(p.x + approach.x * far, p.z + approach.y * far).add(v(0, 0.06, 0));
            const to = e.overlayPoint(p.x + approach.x * near, p.z + approach.y * near).add(v(0, 0.06, 0));
            try o.segments.appendSlice(gpa, &directionArrow(from, to, color));
        } else if (p.isDropBoulder()) {
            const target = arena.DropBoulder.rollTarget(&p, e.builtGround().floor()) orelse return;
            if (@abs(target[0] - p.x) + @abs(target[1] - p.z) <= arena.touch_eps) return;
            const lift = v(0, 0.08, 0);
            const from = e.overlayPoint(p.x, p.z).add(lift);
            const to = e.overlayPoint(target[0], target[1]).add(lift);
            try o.segments.appendSlice(gpa, &directionArrow(from, to, color));
        }
    }

    fn outline(o: *Outlines, e: *const editor.Editor, p: Placement, bridge: ?Span, color: rl.Color) !void {
        if (p.kind == .location) {
            const r = p.region();
            return eachSide(&[_][2]f32{ .{ r.x0, r.z0 }, .{ r.x1, r.z0 }, .{ r.x1, r.z1 }, .{ r.x0, r.z1 } }, Unplaced{}, GroundLine(Listed){ .e = e, .out = .{ .segments = &o.segments, .color = color } });
        }
        if (bridge) |span| {
            const shade = if (span.usable) color else ui.refused;
            const lift = v(0, arena.floor_y + 0.035, 0);
            const a = span.deck(-span.widthAt(0), 0).add(lift);
            const b = span.deck(span.widthAt(0), 0).add(lift);
            const c = span.deck(span.widthAt(1), 1).add(lift);
            const d = span.deck(-span.widthAt(1), 1).add(lift);
            try o.segments.appendSlice(gpa, &.{
                .{ .a = a, .b = b, .color = shade },
                .{ .a = b, .b = c, .color = shade },
                .{ .a = c, .b = d, .color = shade },
                .{ .a = d, .b = a, .color = shade },
            });
            return;
        }
        const out = Listed{ .segments = &o.segments, .color = color };
        const footprint = jitter.footprint(p, e.map.floor());
        if (footprint.len == 0) return eachSide(&unit_circle, Flat{ .center = e.overlayPoint(p.x, p.z), .radius = @max(0.35, e.bound(p).radius * 0.45) }, out);
        for (footprint.shapes[0..footprint.len]) |shape| switch (shape) {
            .circle => |c| try eachSide(&unit_circle, Flat{ .center = e.overlayPoint(c.x, c.z), .radius = c.r }, out),
            .box => |b| try eachSide(&[_]rl.Vector2{ b.world(-b.w, -b.d), b.world(b.w, -b.d), b.world(b.w, b.d), b.world(-b.w, b.d) }, Overlay{ .e = e }, out),
        };
    }

    fn draw(segments: []const Segment) void {
        for (segments) |s| rl.drawLine3D(s.a, s.b, s.color);
    }
};

// Segments for an edge that follows the ground between two floor points.
fn edgeSteps(e: *const editor.Editor, a: [2]f32, b: [2]f32) usize {
    return if (e.ground_stale or e.builtGround().flat) 1 else @max(1, arena.terrain.halfCellSteps(b[0] - a[0], b[1] - a[1]));
}

fn GroundLine(comptime Output: type) type {
    return struct {
        e: *const editor.Editor,
        out: Output,
        const Line = @This();

        fn side(o: Line, a: [2]f32, b: [2]f32) @typeInfo(@TypeOf(Output.side)).@"fn".return_type.? {
            const steps = edgeSteps(o.e, a, b);
            var from = o.e.overlayPoint(a[0], a[1]);
            var last = from;
            for (1..steps + 1) |i| {
                const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(steps));
                const next = o.e.overlayPoint(std.math.lerp(a[0], b[0], t), std.math.lerp(a[1], b[1], t));
                if (from.y != last.y or last.y != next.y) {
                    if (i > 1) try o.out.side(from, last);
                    from = last;
                }
                last = next;
            }
            try o.out.side(from, last);
        }

        fn path(o: Line, points: []const [2]f32) @typeInfo(@TypeOf(Output.side)).@"fn".return_type.? {
            if (points.len < 2) return;
            for (points[0 .. points.len - 1], points[1..]) |a, b| try o.side(a, b);
        }
    };
}

const DraftOutline = struct {
    segments: std.ArrayListUnmanaged(Segment) = .{},
    fixed_end: usize = 0,
    key: ?DraftKey = null,
    cursor: ?Cursor = null,
    snap: ?[2]f32 = null,

    const DraftKey = struct { ground: u64, stale: bool, areas_revision: u64, draft: u64, side: ?world.area_map.Side };
    const Cursor = struct { point: [2]f32, distance: f32 };

    pub fn track(draft: *DraftOutline, e: *const editor.Editor, tool: *const editor_tool.Tool) !void {
        if (e.armed != .area_border) return;
        const point: ?[2]f32 = if (tool.cursor) |cursor| .{ cursor.x, cursor.z } else null;
        const side = if (tool.border == .choose and point != null) tool.border.choose.split.side(point.?) else null;
        const next = DraftKey{
            .ground = e.sceneRevision().geometry.ground,
            .stale = e.ground_stale,
            .areas_revision = e.history.map_revision,
            .draft = tool.border_revision,
            .side = side,
        };
        const line = GroundLine(Listed){ .e = e, .out = .{ .segments = &draft.segments, .color = ui.chosen } };
        const points = tool.border.points();
        if (!std.meta.eql(draft.key, @as(?DraftKey, next))) {
            draft.key = null;
            draft.cursor = null;
            draft.snap = null;
            draft.segments.clearRetainingCapacity();
            if (side) |active| {
                const split = &tool.border.choose.split;
                const face = if (active == .first) &split.first else &split.second;
                try eachSide(face.points(), Unplaced{}, line);
            } else try line.path(points);
            draft.fixed_end = draft.segments.items.len;
            draft.key = next;
        }

        const cursor: ?Cursor = if (tool.border != .choose and point != null) .{ .point = point.?, .distance = e.orbit.dist } else null;
        if (std.meta.eql(cursor, draft.cursor)) return;
        draft.cursor = null;
        draft.snap = null;
        draft.segments.shrinkRetainingCapacity(draft.fixed_end);
        errdefer {
            draft.segments.shrinkRetainingCapacity(draft.fixed_end);
            draft.snap = null;
        }
        if (cursor) |active| {
            draft.snap = editor_tool.Tool.borderSnap(e, active.point);
            if (points.len != 0) try line.side(points[points.len - 1], draft.snap orelse active.point);
        }
        draft.cursor = cursor;
    }

    fn draw(draft: *const DraftOutline, e: *const editor.Editor) void {
        Outlines.draw(draft.segments.items);
        if (draft.snap) |at| {
            const marker = Flat{ .center = e.overlayPoint(at[0], at[1]), .radius = @max(0.2, e.orbit.dist * 0.008) };
            try eachSide(&unit_circle, marker, Drawn{ .color = ui.chosen });
        }
    }
};

test "a stationary area snap follows a border through undo and redo" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    e.arm(.area_border);
    var tool = editor_tool.Tool{ .cursor = v(0, 0, 0) };
    defer tool.deinit();
    var draft = DraftOutline{};
    defer draft.segments.deinit(gpa);
    try draft.track(&e, &tool);
    try std.testing.expect(draft.snap == null);

    const wall = e.map.halfX();
    const path = try world.area_map.Path.fromSlice(&.{ .{ -wall, 0 }, .{ wall, 0 } });
    try e.editArea(.{ .add = .{ .path = path, .side = .second } }, world.boundedName("Quarry"));
    try draft.track(&e, &tool);
    try std.testing.expectEqual([2]f32{ 0, 0 }, draft.snap.?);

    _ = try e.undo();
    try draft.track(&e, &tool);
    try std.testing.expect(draft.snap == null);
    _ = try e.redo();
    try draft.track(&e, &tool);
    try std.testing.expectEqual([2]f32{ 0, 0 }, draft.snap.?);
}

pub fn drawOverlays(view: *const View, e: *const editor.Editor, tool: *const editor_tool.Tool) void {
    const outlines = &view.outlines;
    const segments = outlines.segments.items;
    Outlines.draw(segments[0..outlines.area_from]);
    Outlines.draw(segments[outlines.selection_end..outlines.ghost_from]);
    if (e.armed.paints()) if (tool.cursor) |c| {
        if (e.armed.waterKind() != null) {
            try eachSide(&unit_circle, Flat{ .center = e.overlayPoint(c.x, c.z), .radius = arena.terrain.cell / 2 }, Drawn{ .color = ui.water_blue });
        } else try eachSide(&unit_circle, BrushEdge{ .e = e, .center = c, .camera = e.orbit.camera() }, Drawn{ .color = if (e.armed.shallowKind() != null) ui.water_blue else ui.ghost_white });
    };
    const marker = e.startMarker();
    const marker_color = if (e.selected(editor.start_id)) ui.chosen else ui.water_blue;
    try eachSide(&unit_circle, Flat{ .center = marker, .radius = editor.start_marker.ring_radius }, Drawn{ .color = marker_color });
    const facing = sim.facingOf(e.map.start.yaw);
    const reach = editor.start_marker.facing_length;
    Outlines.draw(&directionArrow(marker, v(marker.x + facing.x * reach, marker.y, marker.z + facing.z * reach), marker_color));
    Outlines.draw(segments[outlines.ghost_from..]);
    const rim = view.rim.constSlice();
    if (rim.len > 1) for (rim[0 .. rim.len - 1], rim[1..]) |a, b| rl.drawLine3D(a, b, ui.floor_edge);
    if (e.armed == .area_border) {
        rl.gl.rlDrawRenderBatchActive();
        rl.gl.rlDisableDepthTest();
        Outlines.draw(segments[outlines.area_from..outlines.selection_end]);
        outlines.draft.draw(e);
        rl.gl.rlDrawRenderBatchActive();
        rl.gl.rlEnableDepthTest();
    }
}

const Rim = std.BoundedArray(V, 1 + 4 * arena.terrain.halfCellSteps(world.max_floor, 0));

fn buildRim(points: *Rim, e: *const editor.Editor) void {
    points.len = 0;
    const hx = e.map.halfX();
    const hz = e.map.halfZ();
    try eachSide(&[_][2]f32{ .{ -hx, -hz }, .{ hx, -hz }, .{ hx, hz }, .{ -hx, hz } }, Unplaced{}, RimPoints{ .points = points, .e = e });
}

const RimPoints = struct {
    points: *Rim,
    e: *const editor.Editor,

    fn side(r: RimPoints, a: [2]f32, b: [2]f32) error{}!void {
        const steps = edgeSteps(r.e, a, b);
        if (r.points.len == 0) r.points.appendAssumeCapacity(r.e.overlayPoint(a[0] * rim_inset, a[1] * rim_inset));
        for (1..steps + 1) |k| {
            const t = @as(f32, @floatFromInt(k)) / @as(f32, @floatFromInt(steps));
            const next = r.e.overlayPoint(std.math.lerp(a[0], b[0], t) * rim_inset, std.math.lerp(a[1], b[1], t) * rim_inset);
            const drawn = r.points.constSlice();
            if (k > 1 and drawn[drawn.len - 1].y == next.y and drawn[drawn.len - 2].y == next.y) {
                r.points.buffer[r.points.len - 1] = next;
            } else r.points.appendAssumeCapacity(next);
        }
    }
};

test "a large sculpted floor draws four rim segments until an edge changes height" {
    var e = editor.Editor{};
    defer e.deinit();
    e.map.floor_w = world.max_floor;
    e.map.floor_d = world.max_floor;
    arena.terrain.paint(&e.map, -1, 1, -1, 1, 1);
    var rim = Rim{};
    _ = e.groundNow();
    try std.testing.expect(!e.ground.flat);
    buildRim(&rim, &e);
    try std.testing.expectEqual(@as(usize, 5), rim.len);
    try std.testing.expectEqual(rim.get(0), rim.get(4));
    arena.terrain.paint(&e.map, -2, 2, -e.map.halfZ() - 1, -e.map.halfZ() + 1, 1);
    e.ground_stale = true;
    _ = e.groundNow();
    buildRim(&rim, &e);
    try std.testing.expect(rim.len > 5);
    for (rim.constSlice()) |at| if (at.y >= arena.terrain.step) return;
    return error.MissingRaisedEdge;
}

test "a generator rule change marks only that model's specimens dirty" {
    const area = try arena.testArena();
    defer area.destroy();
    const kinds = [_]world.Kind{ .tree, .snag, .grass, .flowers, .arch, .brazier };
    for (std.enums.values(gen.Kind)) |changed| {
        var recipes = gen.Recipes{};
        recipes.step(changed, 0, true);
        var original = Collection{ .recipes = .{} };
        var edited = Collection{ .recipes = recipes };
        for (kinds) |kind| {
            const p = Placement{ .kind = kind, .x = 0, .z = 0, .seed = 7, .shape = jitter.defaultShape(.arch) };
            const same = std.meta.eql(Key.of(p, &original, area), Key.of(p, &edited, area));
            try std.testing.expectEqual(wardrobe.Model.of(kind).generator() != changed, same);
        }
    }
}

test "a tree's own style gives it its own specimen" {
    const area = try arena.testArena();
    defer area.destroy();
    var c = Collection{ .recipes = .{} };
    const plain = Placement{ .kind = .tree, .x = 0, .z = 0, .seed = 7 };
    var styled = plain;
    styled.style = .{ .tree = .{ .crown = .weeping } };
    try std.testing.expect(!KeyContext.eql(.{}, Key.of(plain, &c, area), Key.of(styled, &c, area)));
    try std.testing.expect(KeyContext.hash(.{}, Key.of(plain, &c, area)) != KeyContext.hash(.{}, Key.of(styled, &c, area)));
}

test "moving and posing a live tree reuses its specimen for every surface and shadow range" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]world.Kind{ .tree, .snag }) |kind| {
        var view = View{ .collected = 1 };
        defer view.deinit();
        var c = Collection{ .recipes = .{} };
        var p = Placement{ .kind = kind, .id = 1, .x = 1, .z = 2, .seed = 29 };
        try view.live.put(gpa, p.id, 1);
        const key = Key.of(p, &c, area);
        const batch = try grove.localBatch(p, c.recipes, area.cuts().fitting(p));
        try view.specimens.put(gpa, key, .{ .batch = batch, .used = 0 });
        const ground = area.groundMap();
        try view.collectOne(p, ground, &c, area, true);
        try view.trackCasters();
        try std.testing.expect(view.draws.items.len > 1);
        view.live_moved = false;
        view.draws.clearRetainingCapacity();
        view.collected += 1;
        p.x += 2;
        p.yaw = 37;
        p.lean = 13;
        p.lean_dir = 94;
        p.scale = 0.8;
        p.lift = 0.5;
        try std.testing.expect(KeyContext.eql(.{}, key, Key.of(p, &c, area)));
        try view.collectOne(p, ground, &c, area, true);
        try view.trackCasters();
        try std.testing.expect(view.live_moved);
        try std.testing.expectEqual(@as(usize, 1), view.specimens.count());
        const matrices = grove.liveMatrices(p, ground, c.recipes, batch.items);
        var i: usize = 0;
        var count: usize = 0;
        for (batch.items, matrices.constSlice()) |item, matrix| {
            if (item.count == 0) continue;
            const draw = view.draws.items[i];
            const caster = view.casters.items[i];
            try std.testing.expectEqual(count, draw.run.first);
            try std.testing.expectEqual(item.count, draw.run.count);
            try std.testing.expectEqual(draw.run, caster.run);
            try std.testing.expectEqual(matrix, draw.matrix);
            try std.testing.expectEqual(draw.matrix, caster.matrix);
            count += draw.run.count;
            i += 1;
        }
        try std.testing.expectEqual(batch.vertices.len, count);
        try std.testing.expectEqual(i, view.casters.items.len);
        try std.testing.expectEqual(i, view.draws.items.len);
    }
}

test "a fixture-only bake reuses the current surface and refreshes arena cache identity" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    const gate = try e.place(.{ .kind = .gate, .x = 1, .z = 2 });
    const editor_serial = e.groundNow().serial;
    var renderer: lighting.Renderer = undefined;
    renderer.map_data = null;
    renderer.grove = try grove.Mesh.snapshot(&e.map, .{}, area.cuts());
    defer renderer.grove.deinit();
    e.map.get(gate).?.x += 1;
    e.touchGeometry(gate, .gate);

    var view = View{};
    defer view.deinit();
    const previous_serial = area.groundMap().serial;
    try view.startBake(&e, &renderer.grove, .{}, area);
    try std.testing.expect(view.bake.?.thread == null);
    try std.testing.expectEqual(@as(usize, 0), view.bake.?.replacements.count());
    view.finishBake(&e, &renderer, area);
    try std.testing.expectEqual(@as(usize, 1), view.bakes);
    try std.testing.expectEqual(@as(f32, 2), area.gates()[0].x);
    try std.testing.expectEqual(editor_serial, e.builtGround().serial);
    const arena_serial = area.groundMap().serial;
    try std.testing.expect(arena_serial != editor_serial and arena_serial != previous_serial);
    try std.testing.expectEqual(arena_serial, renderer.grove.ground_serial);

    e.map.get(gate).?.x += 1;
    e.touchGeometry(gate, .gate);
    try view.sync(&e, &renderer, area);
    const staged_version = area.version();
    try view.startBake(&e, &renderer.grove, .{}, area);
    view.finishBake(&e, &renderer, area);
    try std.testing.expectEqual(@as(usize, 2), view.bakes);
    try std.testing.expectEqual(staged_version, area.version());
    try std.testing.expectEqual(@as(f32, 3), area.gates()[0].x);

    e.arm(.{ .cover = .dirt });
    e.paint(0.25, 0.25, false);
    try std.testing.expect(e.builtGround().cover_version != area.groundMap().cover_version);
    try view.startBake(&e, &renderer.grove, .{}, area);
    view.finishBake(&e, &renderer, area);
    try std.testing.expectEqual(@as(usize, 3), view.bakes);
    try std.testing.expectEqual(staged_version + 1, area.version());
    try std.testing.expectEqual(e.builtGround().cover_version, area.groundMap().cover_version);
}

test "live yaw and lean refresh sight and shadows while an older bake finishes" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    const id = try e.place(.{ .kind = .wall, .x = 0, .z = 0, .shape = .{ .w = 2, .d = 0.25, .top = 3 } });
    var renderer: lighting.Renderer = undefined;
    renderer.map_data = null;
    renderer.grove = try grove.Mesh.generate(&e.map, .{}, area.cuts());
    defer renderer.grove.deinit();
    var view = View{};
    defer view.deinit();
    try view.adopt(&e, &renderer, area);

    const wall = e.map.at(id).?;
    var collection = Collection{ .recipes = .{} };
    try view.specimens.put(gpa, Key.of(wall, &collection, area), .{
        .batch = try grove.localBatch(wall, .{}, area.cuts().fitting(wall)),
        .used = 0,
    });

    const Probe = struct {
        fn blocks(area_: *arena.Arena, x: f32, z: f32) bool {
            for (area_.sightBlocksAt(1.6, .observer)) |box| if (box.contains(x, z)) return true;
            return false;
        }

        fn turn(_: void, p: *Placement) void {
            p.yaw = 90;
        }

        fn tilt(_: void, p: *Placement) void {
            p.lean = 30;
            p.lean_dir = 90;
        }
    };
    const ground = area.groundMap().serial;
    const first = area.sightRevision();
    const across: f32 = 0.7;
    try std.testing.expect(!Probe.blocks(area, 0, across) and Probe.blocks(area, across, 0));

    e.select(id, false);
    try e.beginGesture();
    e.editSelection({}, Probe.turn);
    try view.frame(&e, &renderer, .{}, 0, area);
    try std.testing.expect(!area.sightRevision().eql(first));
    try std.testing.expectEqual(ground, area.groundMap().serial);
    try std.testing.expect(Probe.blocks(area, 0, across) and !Probe.blocks(area, across, 0));
    const stand = v(0.93, 0, across);
    try std.testing.expectEqual(@as(?V, stand), area.playtestStart(stand));
    try std.testing.expect(renderer.scene.?.moved);
    const turned = view.casters.items[0].matrix;
    try e.endGesture();
    const snapshot = try grove.Mesh.snapshot(&e.map, .{}, area.cuts());
    const bake = try gpa.create(Bake);
    bake.* = .{
        .mesh = snapshot,
        .replacements = .initEmpty(),
        .stamp = view.stamp,
        .ground_serial = e.builtGround().serial,
        .result = {},
        .done = .init(true),
    };
    view.bake = bake;

    try e.beginGesture();
    e.editSelection({}, Probe.tilt);
    try view.frame(&e, &renderer, .{}, 0, area);
    try std.testing.expectEqual(@as(usize, 1), view.bakes);
    try std.testing.expectEqual(ground, area.groundMap().serial);
    try std.testing.expect(view.live.contains(id));
    try std.testing.expect(!Probe.blocks(area, 0, across) and Probe.blocks(area, stand.x, across));
    try std.testing.expect(renderer.scene.?.moved);
    try std.testing.expect(!std.meta.eql(turned, view.casters.items[0].matrix));
    const x = stand.x;
    try std.testing.expect(!area.clearStrike(v(x, 1.6, -3), v(x, 1.6, 3)));
    try std.testing.expect(area.clearStrike(v(0, 1.6, -3), v(0, 1.6, 3)));
    const adjusted = area.playtestStart(stand);
    try std.testing.expect(adjusted == null or !std.meta.eql(adjusted.?, stand));
    try e.endGesture();
    _ = try e.undo();
    try view.frame(&e, &renderer, .{}, 0, area);
    try std.testing.expect(Probe.blocks(area, 0, across) and !Probe.blocks(area, stand.x, across));
}

test "moving the hero start and placing a foe updates the posed actors without a grove bake" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    var view = View{};
    defer view.deinit();
    view.ground_serial = e.groundNow().serial;
    try e.placeStart(3, 4);
    var pib = Placement{ .kind = .pib, .x = 1, .z = 2 };
    pib.tailoring.at(.hide).set.insert(.red);
    pib.tailoring.at(.hide).values.red = 120;
    const id = try e.place(pib);
    var renderer: lighting.Renderer = undefined;
    renderer.map_data = null;
    try view.sync(&e, &renderer, area);
    try view.collect(&e, .{}, area);
    try std.testing.expect(!view.stale and view.live.count() == 0);
    try std.testing.expectEqual(v(3, 0, 4), view.game.pos);
    try std.testing.expectEqual(v(1, 0, 2), view.game.foes[0].pos);
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(@as(u64, 1), view.collected);
    const before_ghost = view.last_collection.?;
    e.select(id, false);
    e.editSelection(@as(f32, 4), struct {
        fn move(x: f32, p: *Placement) void {
            p.x = x;
        }
    }.move);
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(v(4, 0, 2), view.game.foes[0].pos);
    try std.testing.expect(view.last_collection.?.sameCuts(before_ghost));
    e.ghost = .{ .kind = .pib, .x = 2, .z = 3 };
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(v(2, 0, 3), view.game.foes[1].pos);
    try std.testing.expect(view.last_collection.?.sameCuts(before_ghost));
    try area.loadEditor(&.{});
    try std.testing.expectEqual(wardrobe.Part.hide.band(), area.cuts().fitting(pib).band(.hide));
    try view.collect(&e, .{}, area);
    try std.testing.expect(!view.last_collection.?.sameCuts(before_ghost));
    try std.testing.expect(area.cuts().fitting(pib).band(.hide) != wardrobe.Part.hide.band());
    e.moveStart(-2, 1);
    const collected = view.collected;
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(collected, view.collected);
    try std.testing.expectEqual(v(-2, 0, 1), view.game.pos);
    try std.testing.expectEqual(v(2, 0, 3), view.game.foes[1].pos);
    e.ghost = null;
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(@as(u8, 0), view.game.foes[1].hp);
    e.paint(-2, 1, false);
    _ = e.groundNow();
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(arena.terrain.step, view.game.pos.y);
    try e.untailor(.hide);
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(wardrobe.Part.hide.band(), area.cuts().fitting(pib).band(.hide));
    _ = try e.undo();
    try view.collect(&e, .{}, area);
    try std.testing.expect(area.cuts().fitting(pib).band(.hide) != wardrobe.Part.hide.band());
    _ = try e.redo();
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(wardrobe.Part.hide.band(), area.cuts().fitting(pib).band(.hide));
}

test "bird and pickup edits reach the editor and playtest without rebaking the grove" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    var view = View{};
    defer view.deinit();
    var renderer: lighting.Renderer = undefined;
    renderer.map_data = null;
    renderer.grove = try grove.Mesh.snapshot(&e.map, .{}, area.cuts());
    defer renderer.grove.deinit();
    try view.adopt(&e, &renderer, area);
    const bird = try e.place(.{ .kind = .bird, .x = 1, .z = 2, .lift = 0.5 });
    _ = try e.place(.{ .kind = .cracked_soul, .x = 3, .z = 4 });
    e.select(bird, false);
    try e.beginGesture();
    e.editSelection(@as(f32, 5), struct {
        fn move(x: f32, p: *Placement) void {
            p.x = x;
        }
    }.move);
    try e.endGesture();
    try view.frame(&e, &renderer, .{}, bake_delay, area);
    try std.testing.expect(view.bake == null and !view.stale and view.live.count() == 0);
    try view.flush(&e, &renderer, .{}, area);
    try std.testing.expectEqual(@as(usize, 0), view.bakes);
    try std.testing.expectEqual(v(5, arena.floor_y + 0.5, 2), view.game.birds.get(0).pos);
    try std.testing.expectEqual(v(3, 0, 4), view.game.items.get(0).pos);
    try area.loadPlayable(&e.map, v(0, 0, 0));
    const play = sim.Game.fresh(area);
    try std.testing.expectEqual(view.game.birds.get(0).pos, play.birds.get(0).pos);
    try std.testing.expectEqual(view.game.items.get(0).pos, play.items.get(0).pos);
}

test "placing a location updates outlines without reloading the arena or baking" {
    const area = try arena.Arena.create();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var view = View{};
    defer view.deinit();
    var renderer: lighting.Renderer = undefined;
    renderer.map_data = null;
    renderer.grove = try grove.Mesh.snapshot(&e.map, .{}, area.cuts());
    defer renderer.grove.deinit();
    try view.adopt(&e, &renderer, area);
    const arena_serial = area.groundMap().serial;

    _ = try e.place(.{ .kind = .location, .x = 3, .z = 4, .shape = .{ .w = 4, .d = 2 } });
    try view.frame(&e, &renderer, .{}, bake_delay, area);
    try view.outlines.track(&e, null, &.{});
    try std.testing.expectEqual(@as(usize, 4), view.outlines.segments.items.len);
    try std.testing.expect(view.bake == null and !view.stale and view.live.count() == 0);
    try view.flush(&e, &renderer, .{}, area);
    try std.testing.expectEqual(@as(usize, 0), view.bakes);
    try std.testing.expectEqual(arena_serial, area.groundMap().serial);
}

test "outlines rebuild only when the selection, hover, ghost or scene changes" {
    var e = editor.Editor{};
    defer e.deinit();
    const a = try e.place(.{ .kind = .arch, .x = 0, .z = 0, .shape = jitter.defaultShape(.arch) });
    const b = try e.place(.{ .kind = .tree, .x = 6, .z = 0 });
    _ = e.groundNow();
    var o = Outlines{};
    defer o.segments.deinit(gpa);
    e.select(a, false);
    try o.track(&e, null, &.{});
    const arch_only = o.segments.items.len;
    try std.testing.expect(arch_only > 0 and o.ghost_from == arch_only);
    try o.track(&e, null, &.{});
    try std.testing.expectEqual(@as(usize, 1), o.builds);
    try o.track(&e, a, &.{});
    try std.testing.expectEqual(arch_only, o.segments.items.len);
    try o.track(&e, b, &.{});
    try std.testing.expectEqual(arch_only + ring_segments, o.segments.items.len);
    e.ghost = .{ .kind = .tree, .x = -6, .z = 0 };
    try o.track(&e, b, &.{});
    try std.testing.expectEqual(arch_only + 2 * ring_segments, o.segments.items.len);
    try std.testing.expectEqual(arch_only + ring_segments, o.ghost_from);
    try o.track(&e, b, &.{});
    try std.testing.expectEqual(@as(usize, 4), o.builds);
    try std.testing.expectEqual(@as(usize, 1), o.selection_builds);
    e.editSelection(@as(f32, 2), struct {
        fn move(x: f32, p: *Placement) void {
            p.x = x;
        }
    }.move);
    try o.track(&e, b, &.{});
    try std.testing.expectEqual(@as(usize, 5), o.builds);
    try std.testing.expectEqual(@as(usize, 2), o.selection_builds);
}

test "a placed bridge keeps its valid outline when a bank is painted shallow" {
    var e = editor.Editor{};
    defer e.deinit();
    e.reset(try world.loadBundled(world.bridge_fixture), world.bridge_fixture);
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.loadEditor(&e.map);
    const bridge = area.bridges()[0];
    try std.testing.expect(bridge.usable);
    e.arm(.shallows);
    e.brush.radius = 0.5;
    try e.beginStroke();
    e.paint(bridge.root.x, bridge.root.z, false);
    try e.endStroke();
    try std.testing.expect(e.groundNow().shallowsAt(bridge.root.x, bridge.root.z) != null);
    try area.loadEditor(&e.map);

    var view = View{};
    defer view.deinit();
    try view.collect(&e, .{}, area);
    const spans = view.bridges.constSlice();
    try std.testing.expect(area.bridges()[0].usable and spans[0].usable);
    try view.outlines.track(&e, null, spans);
    try std.testing.expectEqual(ui.water_blue, view.outlines.segments.items[0].color);
}

test "an unselected iron gate shows its approach arrow and reversing the opening side updates it" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    const id = try e.place(.{ .kind = .iron_gate, .x = 2, .z = 3, .yaw = 360 * (1 << 25) });
    _ = e.groundNow();
    var outlines = Outlines{};
    defer outlines.segments.deinit(gpa);
    try outlines.track(&e, null, &.{});
    try std.testing.expectEqual(@as(usize, 3), outlines.segments.items.len);
    const approach = outlines.segments.items[0];
    try std.testing.expect(approach.a.z < approach.b.z and approach.b.z < 3);

    const menu = e.menu(.{ .x = 0, .y = 0 }, id, null).?;
    try std.testing.expect(std.mem.indexOfScalar(editor.Action, menu.actions.constSlice(), .reverse_gate) != null);
    try menu.choose(&e, .reverse_gate);
    try outlines.track(&e, null, &.{});
    const reversed = outlines.segments.items[0];
    try std.testing.expect(reversed.a.z > reversed.b.z and reversed.b.z > 3);
    _ = try e.undo();
    try outlines.track(&e, null, &.{});
    try std.testing.expectEqual(approach.a, outlines.segments.items[0].a);
    try std.testing.expectEqual(approach.b, outlines.segments.items[0].b);
}

test "a rolling boulder arrow points to its impact inside the playable floor" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    const location = world.boundedName("fall");
    _ = try e.place(.{ .kind = .location, .x = 2, .z = 3, .location_name = location });
    const id = try e.place(.{ .kind = .boulder, .x = 2, .z = 3, .location_name = location, .roll_to = .{ 48, 3 } });
    _ = e.groundNow();
    var outlines = Outlines{};
    defer outlines.segments.deinit(gpa);
    try outlines.direction(&e, e.map.at(id).?, null, .white);
    const scene = try arena.Arena.create();
    defer scene.destroy();
    try scene.load(&e.map);
    const impact = scene.dropBoulders()[0].impactPoint();
    const arrow = outlines.segments.items[0];
    try std.testing.expect(impact.x < 48);
    try std.testing.expectEqual(impact.x, arrow.b.x);
    try std.testing.expectEqual(impact.z, arrow.b.z);
}

test "location outlines merge level spans and preserve height transitions" {
    var e = editor.Editor.init(null);
    defer e.deinit();
    _ = try e.place(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 20, .d = 20 } });
    var outlines = Outlines{};
    defer outlines.segments.deinit(gpa);
    try outlines.track(&e, null, &.{});
    try std.testing.expectEqual(@as(usize, 4), outlines.segments.items.len);
    const corners = [_]V{ e.overlayPoint(-10, -10), e.overlayPoint(10, -10), e.overlayPoint(10, 10), e.overlayPoint(-10, 10) };
    for (outlines.segments.items, 0..) |segment, i| {
        try std.testing.expectEqualDeep(Segment{ .a = corners[i], .b = corners[(i + 1) % corners.len], .color = ui.water_blue }, segment);
    }

    arena.terrain.paint(&e.map, -0.5, 0.5, -10.5, -9.5, 1);
    e.ground_stale = true;
    _ = e.groundNow();
    try outlines.track(&e, null, &.{});
    try std.testing.expect(outlines.segments.items.len <= 8);
    const raised = e.overlayPoint(0, -10).y;
    try std.testing.expect(raised > corners[0].y);
    var reached_raise = false;
    for (outlines.segments.items, 0..) |segment, i| {
        const next = outlines.segments.items[(i + 1) % outlines.segments.items.len];
        try std.testing.expectEqual(segment.b, next.a);
        reached_raise = reached_raise or segment.a.y == raised;
    }
    try std.testing.expect(reached_raise);
}

test "a moving ghost re-collected alone matches a full collection" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    for ([_]world.Kind{ .pib, .chest, .bird, .gate, .brazier, .crystal, .rat, .cracked_soul, .fireflies }, 0..) |kind, i| {
        _ = try e.place(.{ .kind = kind, .x = @as(f32, @floatFromInt(i)) * 3 - 9, .z = 5 });
    }
    _ = e.groundNow();
    var moving = View{};
    defer moving.deinit();
    try moving.collect(&e, .{}, area);
    const full_collects = moving.collected;
    for ([_]world.Kind{ .pib, .pib, .twinned_centipede, .chest, .gate, .brazier, .bird, .rat, .crystal, .cracked_soul, .fireflies }, 0..) |kind, i| {
        e.ghost = .{ .kind = kind, .x = @as(f32, @floatFromInt(i)) - 4, .z = -3 };
        try moving.collect(&e, .{}, area);
        var fresh = View{};
        defer fresh.deinit();
        try fresh.collect(&e, .{}, area);
        try std.testing.expectEqual(full_collects, moving.collected);
        try std.testing.expectEqual(fresh.draws.items.len, moving.draws.items.len);
        inline for (actor_caps) |cap| {
            const expected = actorList(&fresh, cap).constSlice();
            const actual = actorList(&moving, cap).constSlice();
            try std.testing.expectEqual(expected.len, actual.len);
            for (expected, actual) |a, b| try std.testing.expect(std.meta.eql(a, b));
        }
        for (fresh.game.foes, moving.game.foes) |a, b| {
            try std.testing.expectEqual(a.hp, b.hp);
            if (a.hp > 0) try std.testing.expect(std.meta.eql(a, b));
        }
    }
}

test "a baked placement move keeps unrelated actors until their inputs change" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    const tree = try e.place(.{ .kind = .tree, .x = -3, .z = 0 });
    const snag = try e.place(.{ .kind = .snag, .x = -6, .z = 0 });
    const bird = try e.place(.{ .kind = .bird, .x = 3, .z = 0 });
    for (0..29) |_| _ = try e.map.add(.{ .kind = .grass, .x = 2, .z = 3 });
    _ = e.groundNow();
    var view = View{};
    defer view.deinit();
    try view.collect(&e, .{}, area);
    view.game.birds.slice()[0].flight = 0.5;
    var collection = Collection{ .recipes = .{} };
    for ([_]u32{ snag, tree }) |id| {
        const p = e.map.get(id).?;
        p.x -= 1;
        e.touchGeometry(id, p.kind);
        try view.live.put(gpa, id, 1);
        const key = Key.of(p.*, &collection, area);
        const batch = try grove.localBatch(p.*, collection.recipes, area.cuts().fitting(p.*));
        try view.specimens.put(gpa, key, .{ .batch = batch, .used = 0 });
    }
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(@as(?f32, 0.5), view.game.birds.constSlice()[0].flight);
    const sparse = try std.testing.allocator.dupe(Draw, view.draws.items);
    defer std.testing.allocator.free(sparse);
    try std.testing.expect(sparse.len > 1);
    view.last_collection = null;
    try view.collect(&e, .{}, area);
    try std.testing.expectEqualDeep(sparse, view.draws.items);
    view.game.birds.slice()[0].flight = 0.5;
    e.map.get(bird).?.x += 1;
    e.touchGeometry(bird, .bird);
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(@as(?f32, null), view.game.birds.constSlice()[0].flight);
    try std.testing.expectEqual(@as(f32, 4), view.game.birds.constSlice()[0].pos.x);
}

test "a full map still poses the next chest ghost" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    for (0..arena.PlacementCap.limit(.chests)) |i| {
        _ = try e.map.add(.{ .kind = .chest, .x = @as(f32, @floatFromInt(i % 8)) * 2, .z = @as(f32, @floatFromInt(i / 8)) * 2 });
    }
    _ = e.groundNow();
    e.ghost = .{ .kind = .chest, .x = -3, .z = -4 };
    var view = View{};
    defer view.deinit();
    try view.collect(&e, .{}, area);
    try std.testing.expectEqual(e.map.placements.items.len + 1, view.game.chests.len);
    const actors = art.Actors.init(&view.game, area);
    try std.testing.expectEqual(v(-3, arena.floor_y, -4), actors.chests[e.map.placements.items.len].?.pos);
}

test "fixture ghosts invalidate cached shadows when placed, moved or removed" {
    var view = View{};
    for ([_]world.Kind{ .gate, .brazier }) |kind| {
        var ghost = Placement{ .kind = kind, .x = 1, .z = 2 };
        try std.testing.expect(view.fixtureGhostMoved(ghost));
        try std.testing.expect(!view.fixtureGhostMoved(ghost));
        ghost.x += 1;
        try std.testing.expect(view.fixtureGhostMoved(ghost));
        try std.testing.expect(view.fixtureGhostMoved(null));
        try std.testing.expect(!view.fixtureGhostMoved(null));
    }
    try std.testing.expect(!view.fixtureGhostMoved(.{ .kind = .tree, .x = 1, .z = 2 }));
    try std.testing.expect(!view.fixtureGhostMoved(.{ .kind = .iron_gate, .x = 1, .z = 2 }));
    try std.testing.expect(!view.fixtureGhostMoved(.{ .kind = .iron_gate, .x = 2, .z = 2 }));
    try std.testing.expect(!view.fixtureGhostMoved(null));
}

test "terrain edits compare object heights and plant footings to the latest bake" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor{};
    defer e.deinit();
    var view = View{};
    defer view.deinit();
    e.brush.radius = 0.25;
    e.paint(2.25, 0.25, false);
    var bare = try grove.Mesh.generate(&e.map, .{}, &.{});
    defer bare.deinit();
    const id = try e.place(.{ .kind = .tree, .x = 0.25, .z = 0.25 });
    try std.testing.expect(view.groundChanged(&e, &bare, area));
    const flat = view.seats;
    e.map.get(id).?.x = 2.25;
    try view.startBake(&e, &bare, .{}, area);
    const worker = view.bake.?;
    worker.wait();
    try worker.result;
    try std.testing.expect(worker.mesh.world.placements.items.ptr != e.map.placements.items.ptr);
    try std.testing.expectEqual(e.map.at(id).?, worker.mesh.world.at(id).?);
    var baked = try grove.Mesh.generate(&e.map, .{}, &.{});
    defer baked.deinit();
    try std.testing.expectEqual(baked.trees.vertices.len, worker.mesh.trees.vertices.len);
    for (baked.trees.vertices, worker.mesh.trees.vertices) |expected, actual| try std.testing.expectEqual(expected, actual);
    try std.testing.expect(flat != view.seats and !view.stale);
    e.paint(-15.25, 0.25, false);
    try std.testing.expect(view.groundChanged(&e, &baked, area) and !view.stale);
    e.paint(4.25, 0.25, false);
    try std.testing.expect(view.groundChanged(&e, &baked, area) and !view.stale);
    view.dropBake();
    e.paint(4.25, 0.25, true);
    try std.testing.expect(view.groundChanged(&e, &baked, area) and !view.stale);
    _ = try view.stageLayout(&e, e.builtGround(), area, true);
    e.paint(4.25, 0.25, false);
    try std.testing.expect(view.groundChanged(&e, &baked, area) and view.stale);
    try std.testing.expectEqual(seatHash(&e), view.seats);
    view.stale = false;
    e.paint(2.25, 0.25, true);
    try std.testing.expect(view.groundChanged(&e, &baked, area) and view.stale);
    try std.testing.expectEqual(flat, view.seats);
}

test "moving grass leaves live shadow maps cached while caster additions and removals invalidate them" {
    var view = View{};
    defer view.deinit();
    const draw = Draw{ .array = null, .run = .{ .first = 0, .count = 3 }, .matrix = rl.math.matrixIdentity(), .casts_shadow = false };
    try view.draws.append(gpa, draw);
    try view.trackCasters();
    try std.testing.expect(!view.live_moved);
    view.draws.items[0].casts_shadow = true;
    try view.trackCasters();
    try std.testing.expect(view.live_moved);
    view.live_moved = false;
    try view.draws.append(gpa, draw);
    view.draws.items[1].matrix.m12 = 5;
    try view.trackCasters();
    try std.testing.expect(!view.live_moved);
    view.draws.items[0].casts_shadow = false;
    try view.trackCasters();
    try std.testing.expect(view.live_moved);
}

test "an idle specimen cache retains active entries and eventually frees entries from the previous frame" {
    const area = try arena.testArena();
    defer area.destroy();
    var view = View{ .collected = 2 };
    defer view.deinit();
    var c = Collection{ .recipes = .{} };
    for (0..max_specimens) |i| {
        const key = Key.of(.{ .kind = .grass, .seed = i, .x = 0, .z = 0 }, &c, area);
        try view.specimens.put(gpa, key, .{ .batch = .{ .items = &.{}, .vertices = &.{} }, .used = view.collected });
    }
    view.trimSpecimens(max_specimens);
    try std.testing.expectEqual(@as(usize, max_specimens), view.sweep_at);
    view.collected += 1;
    view.trimSpecimens(0);
    try std.testing.expectEqual(@as(usize, max_specimens), view.specimens.count());
    try std.testing.expect(view.sweep_at > max_specimens);
    view.collected = 60;
    view.trimSpecimens(0);
    try std.testing.expectEqual(@as(usize, 0), view.specimens.count());
}

const ring_segments = 40;
const unit_circle = blk: {
    var points: [ring_segments][2]f32 = undefined;
    for (&points, 0..) |*point, i| {
        const a = std.math.tau * @as(f32, @floatFromInt(i)) / ring_segments;
        point.* = .{ @cos(a), @sin(a) };
    }
    break :blk points;
};

fn eachSide(points: anytype, place: anytype, out: anytype) !void {
    for (points, 0..) |a, i| try out.side(place.at(a), place.at(points[(i + 1) % points.len]));
}

const Unplaced = struct {
    fn at(_: Unplaced, p: anytype) @TypeOf(p) {
        return p;
    }
};

const Flat = struct {
    center: V,
    radius: f32,

    fn at(f: Flat, p: [2]f32) V {
        return v(f.center.x + p[0] * f.radius, f.center.y, f.center.z + p[1] * f.radius);
    }
};

const Overlay = struct {
    e: *const editor.Editor,

    fn at(o: Overlay, p: rl.Vector2) V {
        return o.e.overlayPoint(p.x, p.y);
    }
};

const BrushEdge = struct {
    e: *const editor.Editor,
    center: V,
    camera: rl.Camera3D,

    fn at(b: BrushEdge, p: [2]f32) V {
        const r = b.e.brush.radius / (b.e.brush.shape.polygonDistance(p[0], p[1]) orelse 1);
        const x = b.center.x + p[0] * r;
        const z = b.center.z + p[1] * r;
        const top = b.e.overlayPoint(x, z);
        if (b.e.armed != .cover) return top;
        const rise = b.e.riseAt(x, z);
        if (b.e.topAt(x, z) - rise <= 0.001) return top;
        const bed = v(x, arena.floor_y + rise, z);
        const toward = if (b.camera.projection == .orthographic) b.camera.position.subtract(b.camera.target) else b.camera.position.subtract(bed);
        if (toward.y <= 0) return top;
        return bed.add(toward.scale((top.y - bed.y) / toward.y));
    }
};

const Drawn = struct {
    color: rl.Color,

    fn side(d: Drawn, a: V, b: V) error{}!void {
        rl.drawLine3D(a, b, d.color);
    }
};

const Listed = struct {
    segments: *std.ArrayListUnmanaged(Segment),
    color: rl.Color,

    fn side(l: Listed, a: V, b: V) !void {
        try l.segments.append(gpa, .{ .a = a, .b = b, .color = l.color });
    }
};

test "a failed bake keeps its cause until the input changes or a flush retries it" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = editor.Editor.init(null);
    defer e.deinit();
    var view = View{};
    defer view.deinit();
    var renderer: lighting.Renderer = undefined;
    renderer.map_data = null;
    renderer.grove = try grove.Mesh.generate(&e.map, .{}, &.{});
    defer renderer.grove.deinit();
    try view.adopt(&e, &renderer, area);
    var looks = wardrobe.Looks{};
    looks.generators.grass.seed_variation = 2;
    view.recipes = looks.generators;
    try view.live.put(gpa, 7, view.stamp);
    const revision = area.version();
    const b = try gpa.create(Bake);
    b.* = .{ .mesh = try grove.Mesh.snapshot(&e.map, looks.generators, area.cuts()), .stamp = view.stamp, .ground_serial = e.groundNow().serial, .result = error.OutOfMemory };
    b.done.store(true, .release);
    view.bake = b;
    for (0..3) |_| try view.frame(&e, &renderer, looks, bake_delay, area);
    try std.testing.expectEqual(error.OutOfMemory, view.bake_failure.?);
    try std.testing.expect(std.mem.indexOf(u8, e.message.constSlice(), "OutOfMemory") != null);
    try std.testing.expect(view.bake == null and view.live.contains(7));
    try std.testing.expectEqual(revision, area.version());

    try view.flush(&e, &renderer, looks.generators, area);
    try std.testing.expect(view.bake_failure == null and view.live.count() == 0);
    try std.testing.expectEqual(@as(usize, 1), view.bakes);
    try std.testing.expectEqual(looks.generators, renderer.grove.recipes);

    const old = try gpa.create(Bake);
    old.* = .{ .mesh = try grove.Mesh.snapshot(&e.map, looks.generators, area.cuts()), .stamp = view.stamp, .ground_serial = e.groundNow().serial, .result = error.OutOfMemory };
    old.done.store(true, .release);
    view.bake = old;
    looks.generators.grass.seed_variation += 1;
    try view.frame(&e, &renderer, looks, bake_delay, area);
    try std.testing.expect(view.bake_failure == null and view.bake != null);
    try view.flush(&e, &renderer, looks.generators, area);
    try std.testing.expectEqual(@as(usize, 2), view.bakes);

    const previous = area.version();
    for (0..arena.max_gates + 1) |_| _ = try e.map.add(.{ .kind = .gate, .x = 0, .z = 0 });
    view.markStale();
    try std.testing.expectError(error.TooManyGates, view.flush(&e, &renderer, looks.generators, area));
    try std.testing.expectEqual(previous, area.version());
    try std.testing.expectEqual(@as(usize, 2), view.bakes);
}
