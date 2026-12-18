const std = @import("std");
const stone_art = @import("stone_art.zig");
const gpa = std.heap.page_allocator;
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const art = @import("art.zig");
const scenery = @import("scenery.zig");
const foliage_motion = @import("foliage.zig");
const Flex = foliage_motion.Flex;
const LampFace = stone_art.LampFace;
const V = rl.Vector3;
const v = V.init;
const Color = rl.Color;
const Random = std.Random;
const tau: f32 = std.math.tau;
const golden_angle = calc.golden_angle;
const vec = rl.math;

const gen = @import("generation.zig");
const world_file = @import("world.zig");
const terrain = @import("terrain.zig");

pub fn groundOf(w: *const World) !*terrain.Ground {
    const ground = try gpa.create(terrain.Ground);
    ground.buildSurface(w);
    return ground;
}
const World = world_file.World;
const wardrobe = @import("wardrobe.zig");
const Part = wardrobe.Part;
const gl = rl.gl;
const paper = @import("paper.zig");
pub const Vertex = paper.Vertex;
pub const Item = struct { center: V, radius: f32, sway: f32 = 0, first: u32, count: u32, id: u32 = world_file.unplaced_id, hidden: bool = false, footing: ?Footing = null, joint: Joint = .whole, animated: bool = false, cracks: u8 = 0 };
pub const debris_pitch: f32 = 0.033;
pub const debris_bob: f32 = 0.045;
const debris_clearance: f32 = 0.12;
const Joint = union(enum) { whole, segment: u8, crown: u8 };
const max_tree_parts = 2 * trunk_mesh.max_nodes;
const TreeParts = std.BoundedArray(Item, max_tree_parts);
pub const Footing = struct { window: terrain.Window, level: f32, sig: u64 };

const Ortho = @import("render_target.zig").OrthoProjection;

const Perspective = struct {
    planes: [4]rl.Vector4,

    pub fn init(m: rl.Matrix) Perspective {
        const row = rl.Vector4.init;
        const x = row(m.m0, m.m4, m.m8, m.m12);
        const y = row(m.m1, m.m5, m.m9, m.m13);
        const w = row(m.m3, m.m7, m.m11, m.m15);
        var result = Perspective{ .planes = .{ w.add(x), w.subtract(x), w.add(y), w.subtract(y) } };
        for (&result.planes) |*plane| {
            const length = vec.vector3Length(v(plane.x, plane.y, plane.z));
            plane.* = plane.scale(1 / length);
        }
        return result;
    }

    fn seesSphere(projection: *const Perspective, center: V, radius: f32) bool {
        for (projection.planes) |plane| {
            if (vec.vector3DotProduct(v(plane.x, plane.y, plane.z), center) + plane.w < -radius) return false;
        }
        return true;
    }
};

pub const View = union(enum) {
    all,
    ortho: Ortho,
    perspective: Perspective,
    lamp: LampFace,

    pub fn sees(view: View, item: Item) bool {
        const radius = if (view == .ortho or view == .perspective) item.radius + item.sway else item.radius;
        return view.seesSphere(item.center, radius);
    }

    pub fn seesSphere(view: *const View, center: V, radius: f32) bool {
        return switch (view.*) {
            .all => true,
            .ortho => |*projection| Ortho.seesSphere(projection, center, radius),
            .perspective => |*projection| projection.seesSphere(center, radius),
            .lamp => |face| face.sees(center, radius),
        };
    }
};

test "portrait and reflected views keep swaying edges and reject scenery behind the eye" {
    const projection = vec.matrixPerspective(std.math.pi / 2.0, 2, 0.1, 100);
    const view = View{ .perspective = .init(projection) };
    const reflection = vec.matrixMultiply(vec.matrixScale(1, -1, 1), vec.matrixTranslate(0, 4, 0));
    const mirror = View{ .perspective = .init(vec.matrixMultiply(reflection, projection)) };
    try std.testing.expect(view.seesSphere(v(8, 0, -4), 0.1));
    try std.testing.expect(!view.seesSphere(v(9, 0, -4), 0.1));
    try std.testing.expect(!view.seesSphere(v(0, 0, 2), 0.1));
    const item = Item{ .center = v(0, 5, -4), .radius = 0.2, .sway = 0.6, .first = 0, .count = 1 };
    try std.testing.expect(!view.seesSphere(item.center, item.radius));
    try std.testing.expect(view.sees(item));
    try std.testing.expect(mirror.seesSphere(item.center, item.radius));
}

test "orthographic culling keeps distant and edge-straddling items inside a wide view" {
    const projection = rl.math.matrixOrtho(-40, 40, -8, 8, 0.1, 100);
    const view = View{ .ortho = .init(projection) };
    var item = Item{ .center = v(35, 0, -1), .radius = 1, .first = 0, .count = 1 };
    try std.testing.expect(view.sees(item));
    item.center.x = 40.5;
    try std.testing.expect(view.sees(item));
    item.center.x = 41.5;
    try std.testing.expect(!view.sees(item));
    item.center = v(0, 9.5, -1);
    try std.testing.expect(!view.sees(item));
    item.sway = 1;
    try std.testing.expect(view.sees(item));
    try std.testing.expect(!view.seesSphere(item.center, item.radius));
}

pub const Batch = struct {
    vertices: []Vertex = &.{},
    items: []Item = &.{},
    array: ?paper.VertexArray = null,

    pub fn take(vertices: *std.ArrayListUnmanaged(Vertex), items: *std.ArrayListUnmanaged(Item)) !Batch {
        const owned = try vertices.toOwnedSlice(gpa);
        errdefer gpa.free(owned);
        return .{ .vertices = owned, .items = try items.toOwnedSlice(gpa) };
    }

    // Items are built back to back from the start of the buffer.
    pub fn upload(batch: *Batch) !void {
        if (batch.vertices.len == 0) return;
        var array = try uploadOwned(&batch.vertices);
        array.count = if (batch.items.len == 0) 0 else batch.items[batch.items.len - 1].first + batch.items[batch.items.len - 1].count;
        batch.array = array;
    }

    pub fn deinit(batch: Batch) void {
        if (batch.array) |array| array.deinit();
        gpa.free(batch.vertices);
        gpa.free(batch.items);
    }

    // Draws the whole batch once; the caller has bound the shader and its matrices.
    pub fn drawAll(batch: Batch) void {
        const array = batch.array orelse return;
        if (batch.items.len == 0) return;
        const first = batch.items[0].first;
        var whole = paper.Run.Once{ .run = .{ .first = first, .count = array.count - first } };
        array.drawRuns(&whole);
    }

    fn draw(batch: Batch, view: View, selection: anytype) void {
        const array = batch.array orelse return;
        var runs = SeenRuns(@TypeOf(selection)){ .items = batch.items, .view = view, .selection = selection };
        array.drawRuns(&runs);
    }
};

pub fn SeenRuns(comptime Selection: type) type {
    return struct {
        items: []const Item,
        view: View,
        selection: Selection,
        next_item: usize = 0,

        pub fn next(r: *@This()) ?paper.Run {
            var run: ?paper.Run = null;
            while (r.next_item < r.items.len) {
                const index = r.next_item;
                const item = &r.items[index];
                r.next_item += 1;
                if (!item.hidden and (Selection == void or r.selection.includes(index)) and r.view.sees(item.*)) {
                    if (run) |*open| open.count += item.count else run = .{ .first = item.first, .count = item.count };
                } else if (run != null) return run;
            }
            return run;
        }
    };
}

fn uploadOwned(vertices: *[]Vertex) !paper.VertexArray {
    const array = try paper.loadVertexArray(vertices.ptr, vertices.len, false);
    gpa.free(vertices.*);
    vertices.* = &.{};
    return array;
}

pub const Mesh = struct {
    ruins: Batch = .{},
    trees: Batch = .{},
    grass: Batch = .{},
    floating: Batch = .{},
    falling: Batch = .{},
    recipes: gen.Recipes = .{},
    cuts: wardrobe.Cuts,
    world: World,
    ground_serial: u64 = 0,
    ground_matches_world: bool = false,

    pub fn adoptTerrain(m: *Mesh, map: *const World) void {
        m.world.terrain = map.terrain;
        m.ground_matches_world = false;
    }

    const Emit = fn (*Builder, world_file.Placement, *const terrain.Ground, usize) anyerror!?Item;

    fn buildBatch(w: *const World, ground: *const terrain.Ground, recipes: gen.Recipes, cuts: *const wardrobe.Cuts, comptime kind: BatchKind, comptime emit: Emit) !Batch {
        var b = Builder{ .recipes = recipes };
        defer b.list.deinit(gpa);
        defer b.anchor_rim.deinit(gpa);
        var items = std.ArrayListUnmanaged(Item){};
        defer items.deinit(gpa);
        for (w.placements.items) |raw| {
            if (batchOfPlacement(&raw) != kind) continue;
            const first = b.list.items.len;
            b.fitting = cuts.fitting(raw);
            try items.append(gpa, try emit(&b, raw, ground, first) orelse continue);
            if (comptime kind == .falling) for (scenery.fissuresShown(raw.brittle, 0)..scenery.fissuresShown(raw.brittle, raw.brittle -| 1)) |line| {
                const opened = b.list.items.len;
                placeFissure(&b, ground.seat(raw), line, .world);
                var item = b.item(opened, raw.id);
                item.cracks = @intCast(line + 1 - scenery.fissuresShown(raw.brittle, 0));
                try items.append(gpa, item);
            };
        }
        if (b.failed) return error.OutOfMemory;
        return Batch.take(&b.list, &items);
    }

    fn anchored(b: *Builder, p: world_file.Placement, ground: *const terrain.Ground, first: usize) !Item {
        var item = b.item(first, p.id);
        item.footing = try anchor(b.list.items[first..], ground, p.x, p.z, &b.anchor_rim);
        return item;
    }

    fn ruinItem(b: *Builder, raw: world_file.Placement, ground: *const terrain.Ground, first: usize) !?Item {
        const p = ground.seat(raw);
        if (p.kind.scenery()) {
            placeScenery(b, p, .world);
            return b.item(first, p.id);
        }
        try b.ruin(p);
        if (p.lean != 0 or p.lift != 0) {
            const site = arena.siteOf(p);
            for (b.list.items[first..]) |*vertex| vertex.p = site.pose(vertex.p);
        }
        return b.item(first, p.id);
    }

    fn treeItem(b: *Builder, raw: world_file.Placement, ground: *const terrain.Ground, first: usize) !?Item {
        b.tree(arena.seatedTree(raw, ground));
        return try anchored(b, raw, ground, first);
    }

    fn tuftItem(b: *Builder, raw: world_file.Placement, ground: *const terrain.Ground, first: usize) !?Item {
        if (raw.kind.tuft()) placeTuft(b, ground.seat(raw)) else placeScenery(b, ground.seat(raw), .world);
        if (b.list.items.len == first) return null;
        return try anchored(b, raw, ground, first);
    }

    fn floatingItem(b: *Builder, raw: world_file.Placement, ground: *const terrain.Ground, first: usize) !?Item {
        const p = ground.seat(raw);
        placeScenery(b, p, .world);
        var item = b.item(first, p.id);
        const floating = floatingAnchor(raw, p, ground);
        if (floating.z < 0) {
            var arm: f32 = 0;
            for (b.list.items[first..]) |*vertex| {
                vertex.anchor = .{ floating.x, floating.y, floating.z };
                arm = @max(arm, @abs(vertex.p.x - floating.x) + @abs(vertex.p.z - floating.y));
            }
            const motion = -floating.z;
            item.animated = true;
            item.radius += @max(debris_clearance * p.scale, debris_bob * motion + debris_pitch * @min(motion, 1) * arm);
        }
        return item;
    }

    fn generateBatch(mesh: *const Mesh, ground: *const terrain.Ground, recipes: gen.Recipes, comptime kind: BatchKind) !Batch {
        const emit = comptime switch (kind) {
            .ruins, .falling => ruinItem,
            .trees => treeItem,
            .grass => tuftItem,
            .floating => floatingItem,
        };
        return buildBatch(&mesh.world, ground, recipes, &mesh.cuts, kind, emit);
    }

    pub fn snapshot(w: *const World, recipes: gen.Recipes, cuts: *const wardrobe.Cuts) !Mesh {
        return .{ .world = try w.cloneGeometry(), .recipes = recipes, .cuts = cuts.* };
    }

    pub fn generateBatches(mesh: *Mesh) !void {
        const ground = try groundOf(&mesh.world);
        defer gpa.destroy(ground);
        try mesh.generateOn(ground);
    }

    pub fn generateOn(mesh: *Mesh, ground: *const terrain.Ground) !void {
        try mesh.generateSelectedOn(ground, .initFull());
    }

    pub fn generateSelectedOn(mesh: *Mesh, ground: *const terrain.Ground, selection: BatchSet) !void {
        try mesh.replaceSelected(ground, mesh.recipes, selection, false);
        mesh.ground_serial = ground.serial;
        mesh.ground_matches_world = false;
    }

    fn replaceSelected(mesh: *Mesh, ground: *const terrain.Ground, recipes: gen.Recipes, selection: BatchSet, comptime upload_now: bool) !void {
        var generated: [batch_kinds.len]?Batch = @splat(null);
        errdefer for (generated) |maybe| if (maybe) |batch| batch.deinit();
        inline for (batch_kinds, 0..) |kind, i| {
            if (selection.contains(kind)) {
                generated[i] = try mesh.generateBatch(ground, recipes, kind);
                if (upload_now) try generated[i].?.upload();
            }
        }
        for (mesh.batches(), generated) |slot, maybe| if (maybe) |batch| {
            slot.deinit();
            slot.* = batch;
        };
    }

    pub fn changedBatches(m: *const Mesh, next: *const Mesh) BatchSet {
        const before = &m.world;
        const after = &next.world;
        if (before.floor_w != after.floor_w or before.floor_d != after.floor_d or
            !std.mem.eql(i8, &before.terrain.levels, &after.terrain.levels) or
            !std.mem.eql(i8, &before.terrain.water, &after.terrain.water) or
            !m.samePlacements(next, null)) return .initFull();

        var selection = BatchSet.initEmpty();
        inline for (batch_kinds) |kind| {
            if (!kind.sameRecipes(m.recipes, next.recipes) or !m.samePlacements(next, kind)) selection.insert(kind);
        }
        return selection;
    }

    fn nextPlacement(items: *[]const world_file.Placement, comptime kind: ?BatchKind) ?*const world_file.Placement {
        for (items.*, 0..) |*p, i| {
            if (if (kind) |k| batchOfPlacement(p) != k else !p.kind.affectsTerrain()) continue;
            items.* = items.*[i + 1 ..];
            return p;
        }
        return null;
    }

    fn samePlacements(m: *const Mesh, next: *const Mesh, comptime kind: ?BatchKind) bool {
        var before: []const world_file.Placement = m.world.placements.items;
        var after: []const world_file.Placement = next.world.placements.items;
        while (nextPlacement(&before, kind)) |old| {
            const new = nextPlacement(&after, kind) orelse return false;
            if (kind == null and old.kind.cliff() and new.kind.cliff()) {
                if (old.x != new.x or old.z != new.z) return false;
                continue;
            }
            if (!std.meta.eql(old.*, new.*)) return false;
            if (kind != null) {
                const old_coords: [2]f32 = .{ old.x, old.z };
                const new_coords: [2]f32 = .{ new.x, new.z };
                if (@as(u64, @bitCast(old_coords)) != @as(u64, @bitCast(new_coords))) return false;
                if (!std.meta.eql(m.cuts.fitting(old.*), next.cuts.fitting(new.*))) return false;
            }
        }
        return nextPlacement(&after, kind) == null;
    }

    pub fn retainBatches(next: *Mesh, previous: *Mesh, replacements: BatchSet) void {
        for (next.batches(), previous.batches(), batch_kinds) |slot, old, kind| {
            if (!replacements.contains(kind)) std.mem.swap(Batch, slot, old);
        }
    }

    pub fn generate(w: *const World, recipes: gen.Recipes, cuts: *const wardrobe.Cuts) !Mesh {
        var mesh = try snapshot(w, recipes, cuts);
        errdefer mesh.deinit();
        try mesh.generateBatches();
        return mesh;
    }

    pub fn upload(mesh: *Mesh) !void {
        for (mesh.batches()) |batch| try batch.upload();
    }

    pub fn init(w: *const World, recipes: gen.Recipes, cuts: *const wardrobe.Cuts, ground: *const terrain.Ground) !Mesh {
        var mesh = try snapshot(w, recipes, cuts);
        errdefer mesh.deinit();
        try mesh.buildUploaded(ground);
        mesh.ground_matches_world = true;
        return mesh;
    }

    fn buildUploaded(mesh: *Mesh, ground: *const terrain.Ground) !void {
        try mesh.generateOn(ground);
        try mesh.upload();
    }

    pub fn batches(m: *Mesh) [batch_kinds.len]*Batch {
        var list: [batch_kinds.len]*Batch = undefined;
        inline for (batch_kinds, 0..) |kind, i| list[i] = &@field(m, @tagName(kind));
        return list;
    }

    pub fn footingMoved(m: *const Mesh, ground: *const terrain.Ground, previous: ?*const terrain.Ground) bool {
        const plant_batches = [_]*const Batch{ &m.trees, &m.grass };
        const changes = if (previous) |old| window: {
            var cells: usize = 0;
            for (plant_batches) |batch| for (batch.items) |*item| {
                const f = item.footing orelse continue;
                if (!uniformFooting(ground, f.level)) cells += f.window.cellCount();
            };
            break :window ground.footingChanges(old, cells / 2);
        } else null;
        if (changes) |window| if (window.isEmpty()) return false;
        for (plant_batches) |batch| for (batch.items) |*item| {
            const f = item.footing orelse continue;
            if (changes) |window| if (f.window.clip(window).isEmpty()) continue;
            if (footingSig(ground, f.window, f.level) != f.sig) return true;
        };
        return false;
    }

    // `ids` is any set with `contains(u32)`; one sweep hides every item it holds.
    pub fn hide(m: *Mesh, ids: anytype) void {
        for (m.batches()) |batch| for (batch.items) |*item| {
            item.hidden = ids.contains(item.id);
        };
    }

    pub fn rebuild(m: *Mesh, w: *const World, cuts: *const wardrobe.Cuts, ground: *const terrain.Ground) !void {
        const next = try init(w, m.recipes, cuts, ground);
        m.deinit();
        m.* = next;
        m.ground_matches_world = false;
    }

    pub fn rebuildWithRecipes(m: *Mesh, w: *const World, recipes: gen.Recipes, cuts: *const wardrobe.Cuts, ground: *const terrain.Ground) !void {
        var next = try snapshot(w, recipes, cuts);
        errdefer next.deinit();
        if (m.canReuseWorldBake(&next)) {
            next.retainBatches(m, .initEmpty());
            next.ground_serial = ground.serial;
        } else try next.buildUploaded(ground);
        next.ground_matches_world = true;
        m.deinit();
        m.* = next;
    }

    fn canReuseWorldBake(m: *Mesh, next: *const Mesh) bool {
        if (!m.ground_matches_world or !std.meta.eql(m.recipes, next.recipes) or
            !std.meta.eql(m.cuts, next.cuts) or m.changedBatches(next).count() != 0) return false;
        for (m.batches()) |batch| for (batch.items) |*item| {
            if (item.hidden) return false;
        };
        return true;
    }

    pub fn apply(m: *Mesh, recipes: gen.Recipes, active_ground: *const terrain.Ground) !bool {
        if (std.meta.eql(m.recipes, recipes)) return false;
        const owned = if (m.ground_serial == active_ground.serial) null else try groundOf(&m.world);
        defer if (owned) |ground| gpa.destroy(ground);
        var selection = BatchSet.initEmpty();
        inline for (batch_kinds) |kind| {
            if (!kind.sameRecipes(m.recipes, recipes)) selection.insert(kind);
        }
        try m.replaceSelected(owned orelse active_ground, recipes, selection, true);
        m.recipes = recipes;
        return true;
    }

    pub fn deinit(m: *Mesh) void {
        for (m.batches()) |batch| batch.deinit();
        m.world.deinit();
    }

    pub const Pass = enum { scene, static_shadows, moving_shadows };

    pub fn draw(m: *const Mesh, shader: rl.Shader, view: View, pass: Pass) void {
        var list: std.BoundedArray(*const Batch, batch_kinds.len) = .{};
        inline for (batch_kinds) |kind| {
            if (comptime kind == .falling) continue;
            const batch = &@field(m, @tagName(kind));
            if (pass == .scene or (kind.shadowPass() == pass and (pass != .moving_shadows or batch.array != null))) {
                list.appendAssumeCapacity(batch);
            }
        }
        if (list.len != 0) drawBatches(shader, view, list.constSlice(), {});
    }

    pub const BoulderPose = struct {
        id: u32 = 0,
        transform: ?rl.Matrix = null,
        radius_scale: f32 = 1,
        opacity: f32 = 1,
        rolling: bool = false,
        cracks: u8 = 0,

        fn bounds(pose: BoulderPose, item: Item, model: rl.Matrix) Item {
            var moved = item;
            moved.center = vec.vector3Transform(item.center, model);
            moved.radius *= pose.radius_scale;
            return moved;
        }
    };
    pub const BoulderPass = union(enum) { surface: struct { model: i32, opacity: i32 }, shadow: art.ShadowUniforms };

    pub fn drawMovingShadows(m: *const Mesh, shader: rl.Shader, view: View, poses: []const BoulderPose, uniforms: art.ShadowUniforms) void {
        m.draw(shader, view, .moving_shadows);
        m.drawBoulders(shader, view, poses, .{ .shadow = uniforms });
    }

    pub fn drawBoulders(m: *const Mesh, shader: rl.Shader, view: View, poses: []const BoulderPose, pass: BoulderPass) void {
        const batch = &m.falling;
        const array = batch.array orelse return;
        const projection = paper.beginVertexArrays(shader, gl.rlGetTextureIdDefault());
        defer paper.endVertexArrays();
        const transform = paper.ModelUniform.init(shader, projection, if (pass == .surface) pass.surface.model else null);
        defer transform.reset();
        defer switch (pass) {
            .surface => |uniforms| rl.setShaderValue(shader, uniforms.opacity, &@as(f32, 0), .float),
            .shadow => |uniforms| uniforms.put(shader, .opacity, @as(f32, 1)),
        };
        var next: usize = 0;
        for (batch.items) |*item| {
            while (next < poses.len and poses[next].id < item.id) next += 1;
            const pose = if (next < poses.len and poses[next].id == item.id) poses[next] else BoulderPose{};
            if (item.hidden or item.cracks > pose.cracks or ((pass == .shadow or pose.rolling) and pose.opacity == 0)) continue;
            const model = pose.transform orelse rl.math.matrixTranslate(0, arena.DropBoulder.height, 0);
            if (!view.sees(pose.bounds(item.*, model))) continue;
            switch (pass) {
                .surface => |uniforms| {
                    const opacity: f32 = if (pose.rolling) pose.opacity else 0;
                    rl.setShaderValue(shader, uniforms.opacity, &opacity, .float);
                },
                .shadow => |uniforms| uniforms.put(shader, .opacity, pose.opacity),
            }
            transform.put(model);
            var once = paper.Run.Once{ .run = .{ .first = item.first, .count = item.count } };
            array.drawRuns(&once);
        }
    }
};

const BatchKind = enum {
    ruins, trees, grass, floating, falling,

    fn sameRecipes(kind: BatchKind, a: gen.Recipes, b: gen.Recipes) bool {
        var recipes = batch_recipes.get(kind).iterator();
        while (recipes.next()) |recipe| if (!a.matches(b, recipe)) return false;
        return true;
    }

    fn shadowPass(kind: BatchKind) ?Mesh.Pass {
        return switch (kind) {
            .ruins, .trees => .static_shadows,
            .floating => .moving_shadows,
            .grass, .falling => null,
        };
    }
};
const batch_kinds = std.enums.values(BatchKind);
const batch_recipes = blk: {
    var batches = std.EnumArray(BatchKind, std.EnumSet(gen.Kind)).initFill(.initEmpty());
    for (std.enums.values(world_file.Kind)) |kind| {
        const batch = batchOf(kind) orelse continue;
        const recipe = wardrobe.Model.of(kind).generator() orelse continue;
        batches.getPtr(batch).insert(recipe);
    }
    break :blk batches;
};
pub const BatchSet = std.EnumSet(BatchKind);

test "a fixture-only bake keeps all geometry and a tree edit replaces only the tree batch" {
    var w = World{};
    defer w.deinit();
    const tree = try w.add(.{ .kind = .tree, .x = -3, .z = 0 });
    const chest = try w.add(.{ .kind = .chest, .x = 3, .z = 0 });
    var before = try Mesh.generate(&w, .{}, &.{});
    defer before.deinit();
    var after = try Mesh.snapshot(&w, .{}, &.{});
    defer after.deinit();
    after.world.get(chest).?.x += 1;
    const replacements = before.changedBatches(&after);
    try std.testing.expectEqual(BatchSet.initEmpty(), replacements);

    var live = std.AutoHashMap(u32, void).init(std.testing.allocator);
    defer live.deinit();
    try live.put(tree, {});
    before.hide(&live);
    const items = before.trees.items.ptr;
    after.retainBatches(&before, replacements);
    try std.testing.expectEqual(items, after.trees.items.ptr);
    try std.testing.expect(after.trees.items[0].hidden);
    live.clearRetainingCapacity();
    after.hide(&live);
    try std.testing.expect(!after.trees.items[0].hidden);

    after.world.get(tree).?.seed += 1;
    try std.testing.expectEqual(BatchSet.initOne(.trees), before.changedBatches(&after));
    after.world.terrain.levels[0] = 1;
    try std.testing.expectEqual(BatchSet.initFull(), before.changedBatches(&after));
}

test "a playable map rebuild keeps the equivalent world bake" {
    var w = World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .grass, .x = 1, .z = 0 });
    var mesh = try Mesh.generate(&w, .{}, &.{});
    defer mesh.deinit();
    mesh.ground_matches_world = true;
    const items = mesh.grass.items.ptr;
    try std.testing.expect(mesh.grass.items.len != 0);
    const ground = try groundOf(&w);
    defer gpa.destroy(ground);
    try mesh.rebuildWithRecipes(&w, .{}, &.{}, ground);
    try std.testing.expectEqual(items, mesh.grass.items.ptr);
    try std.testing.expectEqual(ground.serial, mesh.ground_serial);

    var next = try Mesh.snapshot(&w, .{}, &.{});
    defer next.deinit();
    next.world.terrain.levels[0] = 1;
    try std.testing.expect(!mesh.canReuseWorldBake(&next));
    next.world.terrain.levels[0] = 0;
    mesh.grass.items[0].hidden = true;
    try std.testing.expect(!mesh.canReuseWorldBake(&next));
    mesh.grass.items[0].hidden = false;
    try std.testing.expect(mesh.canReuseWorldBake(&next));
    mesh.adoptTerrain(&w);
    try std.testing.expect(!mesh.canReuseWorldBake(&next));
}

test "moving a cliff attachment can invalidate every scenery footing" {
    var w = world_file.World{};
    defer w.deinit();
    const door = try w.add(.{ .kind = .cave, .x = 0.125, .z = -0.25 });
    var before = try Mesh.snapshot(&w, .{}, &.{});
    defer before.deinit();
    var after = try Mesh.snapshot(&w, .{}, &.{});
    defer after.deinit();
    const p = after.world.get(door).?;
    p.seed += 1;
    try std.testing.expectEqual(BatchSet.initEmpty(), before.changedBatches(&after));
    p.x += 0.5;
    try std.testing.expectEqual(BatchSet.initFull(), before.changedBatches(&after));
}

fn batchOf(kind: world_file.Kind) ?BatchKind {
    if (kind.floating()) return .floating;
    if (kind.debris()) return .ruins;
    return switch (kind.group()) {
        .ruin, .prop => .ruins,
        .trunk => .trees,
        .tuft, .decor => .grass,
        .fixture, .foe, .landform, .cliff, .bridge, .wildlife, .item, .container, .shrine, .location => null,
    };
}

fn batchOfPlacement(p: *const world_file.Placement) ?BatchKind {
    return if (p.isLooseBoulder()) .falling else batchOf(p.kind);
}

pub fn castsShadow(kind: world_file.Kind) bool {
    return (batchOf(kind) orelse return false).shadowPass() != null;
}

pub fn drawBatches(shader: rl.Shader, view: ?View, list: []const *const Batch, selection: anytype) void {
    _ = paper.beginVertexArrays(shader, gl.rlGetTextureIdDefault());
    defer paper.endVertexArrays();
    for (list) |batch| {
        if (@TypeOf(selection) == void and view == null) batch.drawAll() else batch.draw(view orelse .all, selection);
    }
}

pub fn specimenTree(dead: bool) arena.Tree {
    return arena.treeOf(if (dead)
        .{ .kind = .snag, .x = 0, .z = 0, .seed = 8785674172304009172 }
    else
        .{ .kind = .tree, .x = 0, .z = 0, .scale = 0.7952426, .seed = 13881388324489138260 });
}

const preview_seed = 42;

pub const Specimen = struct {
    kind: gen.Kind,
    vertices: []Vertex,
    array: ?paper.VertexArray = null,

    recipes: gen.Recipes,
    shoot: ?Item,
    bounds: Item,

    pub fn init(kind: gen.Kind, recipes: gen.Recipes) !Specimen {
        var b = Builder{ .recipes = recipes };
        errdefer b.list.deinit(gpa);
        switch (kind) {
            .tree, .snag => b.tree(specimenTree(kind == .snag)),
            .mother_lantern => unreachable,
            inline .flowers, .great_twinned_toad => |k| placeScenery(&b, .{ .kind = @field(world_file.Kind, @tagName(k)), .x = 0, .z = 0, .seed = preview_seed }, .local),
            .grass => {
                var prng = Random.DefaultPrng.init(preview_seed);
                const spots = [_]V{ v(-0.32, 0, 0.08), v(0.12, 0, -0.19), v(0.31, 0, 0.12), v(-0.02, 0, 0.23) };
                for (spots, 0..) |p, i| {
                    const t = @as(f32, @floatFromInt(i)) / (spots.len - 1);
                    b.sample = .{ calc.toByte(t), calc.toByte(1 - t) };
                    tuft(true, &b, &prng, p, Part.blades.color());
                }
            },
        }
        if (b.failed) return error.OutOfMemory;
        const bounds = b.close(0);
        return .{ .kind = kind, .recipes = recipes, .bounds = bounds, .shoot = b.detail, .vertices = try b.toOwned() };
    }

    pub fn deinit(s: Specimen) void {
        if (s.array) |array| array.deinit();
        gpa.free(s.vertices);
    }

    pub fn upload(s: *Specimen) !void {
        if (s.array != null) return;
        s.array = try uploadOwned(&s.vertices);
    }

    pub fn draw(s: Specimen, shader: rl.Shader, detail: bool) void {
        const item = if (detail) s.shoot.? else s.bounds;
        s.array.?.drawRange(shader, gl.rlGetTextureIdDefault(), item.first, item.count);
    }
};

const Builder = struct {
    part: Part = .bark,
    recipes: gen.Recipes = .{},
    fitting: wardrobe.Fitting = .{},
    shoot_seed: u64 = 0,
    sample: [2]u8 = wardrobe.neutral_sample,
    leaf_sample: [2]u8 = wardrobe.neutral_sample,
    detail: ?Item = null,
    // Where the stem being built is held.
    root: V = v(0, 0, 0),
    list: std.ArrayListUnmanaged(Vertex) = .{},
    anchor_rim: std.ArrayListUnmanaged([2]f32) = .{},
    failed: bool = false,

    fn nextShoot(b: *Builder) Random.DefaultPrng {
        b.shoot_seed +%= calc.seed_mix;
        return Random.DefaultPrng.init(b.shoot_seed);
    }

    fn tree(b: *Builder, t: arena.Tree) void {
        const parts = b.treeParts(t);
        const transforms = treeMatrices(t, b.recipes, parts.constSlice());
        for (parts.constSlice(), transforms.constSlice()) |part, matrix| {
            for (b.list.items[part.first..][0..part.count]) |*vertex| {
                vertex.p = vec.vector3Transform(vertex.p, matrix);
            }
        }
        if (b.detail) |d| b.detail = b.span(d.first, d.count);
    }

    fn treeParts(b: *Builder, t: arena.Tree) TreeParts {
        const shared = b.recipes;
        b.recipes = shared.with(t.style);
        defer b.recipes = shared;
        const local = arena.Tree{ .x = 0, .z = 0, .scale = 1, .seed = t.seed, .snag = t.snag, .bush = t.bush, .style = t.style };
        var growth = trunk_mesh.grow(local, shared);
        b.shoot_seed = growth.seed;
        b.sample = growth.sample;
        b.leaf_sample = growth.leaf_sample;
        b.detail = null;
        b.part = if (t.snag) .wood else .bark;
        var parts = TreeParts{};
        drawTrunk(b, &growth.trunk, b.part.color(), &parts);
        if (t.snag) snag(b, growth.trunk, local.radius(), growth.prng.random(), &parts) else leafy(b, growth.trunk, growth.bearing, growth.prng.random(), &parts);
        return parts;
    }

    fn finishPart(b: *const Builder, parts: *TreeParts, first: usize, joint: Joint) void {
        parts.appendAssumeCapacity(.{ .first = @intCast(first), .count = @intCast(b.list.items.len - first), .center = v(0, 0, 0), .radius = 0, .joint = joint });
    }

    fn ruin(b: *Builder, p: world_file.Placement) !void {
        const fabric = arena.masonry.Fabric.build(arena.siteOf(p));
        try stone_art.ruin(&fabric, &b.list, stone_art.variationSample(p.seed), b.fitting, .world);
    }

    pub fn tri(b: *Builder, p: V, q: V, r: V, c: Color) void {
        const uv = b.fitting.sampledUV(b.part, if (b.part == .leaves) b.leaf_sample else b.sample);
        paper.appendTri(&b.list, p, q, r, c, uv) catch {
            b.failed = true;
        };
    }

    fn bendFrom(b: *Builder, first: usize, flex: Flex) void {
        flex.apply(b.list.items[first..]);
    }

    fn limbTri(b: *Builder, a: V, p: V, q: V, color: Color, arms: [3]f32) void {
        const first = b.list.items.len;
        b.tri(a, p, q, color);
        if (b.failed) return;
        for (b.list.items[first..], arms) |*vertex, arm| vertex.arm = arm;
    }

    const quad = paper.quad;
    const join = paper.join;
    const strip = paper.strip;
    const fan = paper.fan;
    const fanReversed = paper.fanReversed;

    fn toOwned(b: *Builder) ![]Vertex {
        if (b.failed) return error.OutOfMemory;
        return b.list.toOwnedSlice(gpa);
    }

    fn close(b: *const Builder, first: usize) Item {
        return b.span(first, b.list.items.len - first);
    }

    fn item(b: *const Builder, first: usize, id: u32) Item {
        var result = b.close(first);
        result.id = id;
        return result;
    }

    fn span(b: *const Builder, first: usize, count: usize) Item {
        if (b.failed) return .{ .center = v(0, 0, 0), .radius = 0, .first = @intCast(first), .count = @intCast(count) };
        return itemOver(b.list.items, first, count);
    }
};

const vision = @import("vision.zig");
// Cliff shadows soften over a ground cell and the fog texture blends neighbouring cells.
const anchor_margin = terrain.cell + vision.cell_size;
// No steeper than the sight circle's own falloff.
const anchor_blend = vision.day_radius * vision.falloff_fraction;

fn fogSamples(p: V, base: f32) [2][2]f32 {
    const eye = @import("play_camera.zig").offset;
    const drop = p.y - base;
    return .{ .{ p.x, p.z }, .{ p.x - eye.x / eye.y * drop, p.z - eye.z / eye.y * drop } };
}

// Follows the floor under and behind the part, easing to the foot's fog near other levels so no cliff line crosses the plant.
fn anchor(run: []Vertex, ground: *const terrain.Ground, x: f32, z: f32, rim: *std.ArrayListUnmanaged([2]f32)) !Footing {
    rim.clearRetainingCapacity();
    const level = ground.rise(x, z);
    const base = arena.floor_y + level;
    const reach = anchor_margin + anchor_blend;
    var lo = [2]f32{ x, z };
    var hi = lo;
    for (run) |vertex| for (fogSamples(vertex.p, base)) |q| {
        lo = .{ @min(lo[0], q[0]), @min(lo[1], q[1]) };
        hi = .{ @max(hi[0], q[0]), @max(hi[1], q[1]) };
    };
    const mid = [2]f32{ (lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2 };
    const half = [2]f32{ (hi[0] - lo[0]) / 2 + reach, (hi[1] - lo[1]) / 2 + reach };
    const win = terrain.Window.around(mid[0], mid[1], half[0], half[1]);
    // The rim test also reads each window cell's neighbours.
    const read = terrain.Window.around(mid[0], mid[1], half[0] + terrain.cell, half[1] + terrain.cell);
    const footing = Footing{ .window = read, .level = level, .sig = footingSig(ground, read, level) };
    if (footing.sig == 0) return footing;
    var row_starts = std.BoundedArray(usize, terrain.side + 1){};
    var cells = win.cells();
    while (cells.next()) |c| {
        if (!ground.departs(c, level)) continue;
        const edge = for (terrain.grid_steps) |d| {
            const n = terrain.neighbor(c, d[0], d[1]) orelse continue;
            if (!ground.departs(n, level)) break true;
        } else false;
        if (!edge) continue;
        const at = terrain.center(c);
        if (rim.items.len == 0 or rim.items[rim.items.len - 1][1] != at[1]) row_starts.appendAssumeCapacity(rim.items.len);
        try rim.append(gpa, at);
    }
    if (rim.items.len == 0) return footing;
    row_starts.appendAssumeCapacity(rim.items.len);
    const rows = row_starts.constSlice();
    // Unindexed triangles repeat each corner, so recently anchored points are reused.
    var known: [anchor_memo]struct { p: [3]u32, hold: f32 } = undefined;
    var filled = std.StaticBitSet(anchor_memo).initEmpty();
    for (run) |*vertex| {
        const key: [3]u32 = @bitCast([3]f32{ vertex.p.x, vertex.p.y, vertex.p.z });
        const slot = std.hash.Wyhash.hash(0, std.mem.asBytes(&key)) % anchor_memo;
        if (!filled.isSet(slot) or !std.mem.eql(u32, &known[slot].p, &key)) {
            const nearest = distance: {
                var squared: f32 = reach * reach;
                for (fogSamples(vertex.p, base)) |q| {
                    if (terrain.cellAt(q[0], q[1])) |c| if (ground.departs(c, level)) break :distance 0;
                    if (touchesRim(rim.items, rows, q, &squared)) break :distance 0;
                }
                break :distance @sqrt(squared);
            };
            known[slot] = .{ .p = key, .hold = 1 - calc.ease(nearest, anchor_margin, reach) };
            filled.set(slot);
        }
        vertex.anchor = .{ x, z, known[slot].hold };
    }
    return footing;
}

const anchor_memo = 512;

// Rim rows run in increasing z and each row in increasing x, so only the points beside `q` in each row can be nearest.
fn touchesRim(rim: []const [2]f32, rows: []const usize, q: [2]f32, squared: *f32) bool {
    const starts = rows[0 .. rows.len - 1];
    const Below = struct {
        rim: []const [2]f32,
        z: f32,
        fn before(s: @This(), start: usize) bool {
            return s.rim[start][1] < s.z;
        }
    };
    const above = std.sort.partitionPoint(usize, starts, Below{ .rim = rim, .z = q[1] }, Below.before);
    for (above..starts.len) |r| switch (rimRow(rim[rows[r]..rows[r + 1]], q, squared)) {
        .beyond => break,
        .clear => {},
        .touching => return true,
    };
    var r = above;
    while (r > 0) {
        r -= 1;
        switch (rimRow(rim[rows[r]..rows[r + 1]], q, squared)) {
            .beyond => break,
            .clear => {},
            .touching => return true,
        }
    }
    return false;
}

fn rimRow(row: []const [2]f32, q: [2]f32, squared: *f32) enum { beyond, clear, touching } {
    const dz = @max(0, @abs(q[1] - row[0][1]) - terrain.cell / 2);
    const zz = dz * dz;
    if (zz >= squared.*) return .beyond;
    const Left = struct {
        fn of(x: f32, point: [2]f32) bool {
            return point[0] < x;
        }
    };
    const after = std.sort.partitionPoint([2]f32, row, q[0], Left.of);
    for (row[after -| 1..@min(after + 1, row.len)]) |point| {
        const dx = @max(0, @abs(q[0] - point[0]) - terrain.cell / 2);
        squared.* = @min(squared.*, dx * dx + zz);
        if (squared.* <= anchor_margin * anchor_margin) return .touching;
    }
    return .clear;
}

test "the rim search finds the same nearest edge as reading every rim point" {
    var prng = Random.DefaultPrng.init(7);
    const r = prng.random();
    var rim = std.ArrayListUnmanaged([2]f32){};
    defer rim.deinit(std.testing.allocator);
    var rows = std.BoundedArray(usize, terrain.side + 1){};
    for (0..400) |_| {
        rim.clearRetainingCapacity();
        rows.len = 0;
        const win = terrain.Window.around(r.float(f32) * 20 - 10, r.float(f32) * 20 - 10, 8, 8);
        var cells = win.cells();
        while (cells.next()) |c| {
            if (r.float(f32) > 0.08) continue;
            const at = terrain.center(c);
            if (rim.items.len == 0 or rim.items[rim.items.len - 1][1] != at[1]) rows.appendAssumeCapacity(rim.items.len);
            try rim.append(std.testing.allocator, at);
        }
        if (rim.items.len == 0) continue;
        rows.appendAssumeCapacity(rim.items.len);
        const q = [2]f32{ r.float(f32) * 30 - 15, r.float(f32) * 30 - 15 };
        const reach = anchor_margin + anchor_blend;
        var expected: f32 = reach * reach;
        for (rim.items) |point| {
            const dx = @max(0, @abs(q[0] - point[0]) - terrain.cell / 2);
            const dz = @max(0, @abs(q[1] - point[1]) - terrain.cell / 2);
            expected = @min(expected, dx * dx + dz * dz);
        }
        var squared: f32 = reach * reach;
        const touching = touchesRim(rim.items, rows.constSlice(), q, &squared);
        try std.testing.expectEqual(expected <= anchor_margin * anchor_margin, touching);
        if (!touching) try std.testing.expectEqual(expected, squared);
    }
}

fn uniformFooting(ground: *const terrain.Ground, level: f32) bool {
    return ground.lowest >= level - terrain.stride_reach and ground.highest <= level + terrain.stride_reach;
}

fn footingSig(ground: *const terrain.Ground, win: terrain.Window, level: f32) u64 {
    if (uniformFooting(ground, level)) return 0;
    var h = std.hash.Wyhash.init(0);
    var bits: u64 = 0;
    var occupied: u64 = 0;
    var count: usize = 0;
    var cells = win.cells();
    while (cells.next()) |c| {
        bits = bits << 1 | @intFromBool(ground.departs(c, level));
        count += 1;
        if (count % @bitSizeOf(@TypeOf(bits)) == 0) {
            occupied |= bits;
            h.update(std.mem.asBytes(&bits));
        }
    }
    if (occupied | bits == 0) return 0;
    h.update(std.mem.asBytes(&bits));
    return @max(1, h.final());
}

pub fn itemFrom(list: []const Vertex, first: usize) ?Item {
    if (list.len == first) return null;
    return itemOver(list, first, list.len - first);
}

pub fn itemOver(list: []const Vertex, first: usize, count: usize) Item {
    const run = list[first..][0..count];
    var lo = run[0].p;
    var hi = run[0].p;
    var sway: f32 = 0;
    for (run) |*vertex| {
        const travel = if (vertex.arm < 0) @import("great_twinned_toad.zig").travel(vertex) else foliage_motion.travel(vertex);
        sway = @max(sway, travel);
        lo = vec.vector3Min(lo, vertex.p);
        hi = vec.vector3Max(hi, vertex.p);
    }
    return .{ .center = vec.vector3Lerp(lo, hi, 0.5), .radius = 0.5 * vec.vector3Distance(lo, hi), .sway = sway, .first = @intCast(first), .count = @intCast(count) };
}

const shade = paper.tint;

fn toward(color: Color, target: Color, t: f32) Color {
    var c = rl.colorLerp(color, target, t);
    c.a = color.a;
    return c;
}

const between = calc.between;
const headingFromX = trunk_mesh.headingFromX;
const elevationOf = trunk_mesh.elevationOf;
const azimuthFromX = trunk_mesh.azimuthFromX;

const trunk_mesh = @import("trunks.zig");
const Limb = trunk_mesh.Limb;

fn drawTrunk(b: *Builder, limb: *const Limb, color: Color, parts: *TreeParts) void {
    for (1..limb.len) |i| {
        const first = b.list.items.len;
        var low: [trunk_mesh.rim.len]V = undefined;
        var high: [trunk_mesh.rim.len]V = undefined;
        for (trunk_mesh.rim, &low, &high) |unit, *a, *z| {
            a.* = vec.vector3Scale(unit, limb.nodes[i - 1].r);
            z.* = vec.vector3Scale(unit, limb.nodes[i].r);
            z.y = 1;
        }
        b.strip(&low, &high, if (i + 1 == limb.len) v(0, 1, 0) else null, color);
        b.finishPart(parts, first, .{ .segment = @intCast(i - 1) });
    }
}

// Rings are carried along the limb so consecutive bands never twist.
fn tube(b: *Builder, limb: *const Limb, comptime sides: usize, color: Color, pointed: bool, flex: ?Flex) void {
    var previous: [sides]V = undefined;
    var prior_arm: f32 = 0;
    var axis = limb.direction(0);
    var u = vec.vector3Negate(paper.basis(axis, v(0, 1, 0), 0.9).x);
    const last = if (pointed) limb.len - 1 else limb.len;
    for (0..last) |i| {
        axis = limb.direction(i);
        u = vec.vector3Subtract(u, vec.vector3Scale(axis, vec.vector3DotProduct(u, axis)));
        if (vec.vector3Length(u) < 1e-4) u = vec.vector3CrossProduct(axis, v(1, 0, 0));
        u = vec.vector3Normalize(u);
        const w = vec.vector3CrossProduct(axis, u);
        var ring: [sides]V = undefined;
        const node = limb.nodes[i];
        for (&ring, 0..) |*p, k| {
            const a = tau * @as(f32, @floatFromInt(k)) / @as(f32, @floatFromInt(sides));
            p.* = vec.vector3Add(node.p, vec.vector3Add(vec.vector3Scale(u, @cos(a) * node.r), vec.vector3Scale(w, @sin(a) * node.r)));
        }
        const arm = if (flex) |f| f.arm(node.p) else 0;
        const tint = shade(color, 0.92 + 0.08 * @as(f32, @floatFromInt(i % 2)));
        for (0..sides) |k| {
            const j = (k + 1) % sides;
            if (i == 0) {
                b.limbTri(node.p, ring[j], ring[k], color, @splat(arm));
            } else {
                b.limbTri(previous[k], previous[j], ring[j], tint, .{ prior_arm, prior_arm, arm });
                b.limbTri(previous[k], ring[j], ring[k], tint, .{ prior_arm, arm, arm });
            }
        }
        previous = ring;
        prior_arm = arm;
    }
    const tip_arm = if (flex) |f| f.arm(limb.tip()) else 0;
    for (previous, 0..) |p, k| b.limbTri(limb.tip(), p, previous[(k + 1) % sides], color, .{ tip_arm, prior_arm, prior_arm });
}

// A tube that bends toward its tip, for whatever hangs from it.
fn drawLimb(b: *Builder, l: *const Limb, comptime sides: usize, color: Color, pointed: bool, hold: f32) Flex {
    const flex = Flex.limb(l, hold);
    tube(b, l, sides, color, pointed, flex);
    return flex;
}

fn grow(r: Random, from: V, start: V, length: f32, segments: usize, r0: f32, r1: f32, bend: f32, kink: f32, rise: f32) Limb {
    var limb = Limb{};
    limb.add(from, r0);
    var azimuth = azimuthFromX(start);
    var elevation = elevationOf(start);
    var p = from;
    const step = length / @as(f32, @floatFromInt(segments));
    for (1..segments + 1) |i| {
        const zig = if (i % 2 == 0) @as(f32, 1) else -1;
        azimuth += between(r, -bend, bend) + zig * kink;
        elevation = std.math.clamp(elevation + rise + between(r, -bend, bend) * 0.6, -0.6, 1.45);
        p = paper.along(p, headingFromX(azimuth, elevation), step * between(r, 0.8, 1.2));
        const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(segments));
        limb.add(p, std.math.lerp(r0, r1, t));
    }
    return limb;
}

// `r` is the stream later limbs follow, so its draws stay fixed; `look` varies only this lump's shape.
fn lump(comptime build_mesh: bool, b: *Builder, r: Random, look: Random, at: V, center: V, radius: f32, base_height: f32, color: Color, flex: Flex) void {
    const corners = 6;
    const sides = 2 * corners;
    const corner_cut = 0.10;
    const phase = r.float(f32) * tau;
    const puff: f32 = if (build_mesh) between(look, 0.88, 1.18) else 1;
    const taper: f32 = if (build_mesh) between(look, 0.45, 0.8) else 0.62;
    const height = base_height * (if (build_mesh) between(look, 0.75, 1.35) else 1);
    const levels = [_][2]f32{ .{ 0.82, 0 }, .{ puff, 0.32 }, .{ taper, 0.74 } };
    var rings: [levels.len][sides]V = undefined;
    for (&rings, levels) |*ring, level| {
        var rim: [corners]V = undefined;
        for (&rim, 0..) |*p, k| {
            const wobble = radius * level[0] * between(r, 0.84, 1.14);
            const jitter = between(r, -0.04, 0.04);
            if (build_mesh) {
                const a = phase + tau * @as(f32, @floatFromInt(k)) / corners;
                const stretch = 0.18 * @cos(a - phase) * wobble;
                p.* = v(center.x + @cos(a) * wobble + @cos(phase) * stretch, center.y + height * level[1] + jitter * height, center.z + @sin(a) * wobble + @sin(phase) * stretch);
            }
        }
        if (build_mesh) {
            for (rim, 0..) |p, k| {
                ring[2 * k] = vec.vector3Lerp(p, rim[(k + corners - 1) % corners], corner_cut);
                ring[2 * k + 1] = vec.vector3Lerp(p, rim[(k + 1) % corners], corner_cut);
            }
        }
    }
    const top = v(center.x + between(r, -0.15, 0.15) * radius, center.y + height, center.z + between(r, -0.15, 0.15) * radius);
    if (!build_mesh) return;
    if (at.x != center.x or at.z != center.z) {
        var stalk = Limb{};
        stalk.add(at, radius * 0.05);
        stalk.add(v(center.x, center.y + 0.32 * height, center.z), 0);
        b.part = .bark;
        tube(b, &stalk, 3, Part.bark.color(), true, flex);
        b.part = .leaves;
    }
    const first = b.list.items.len;
    defer b.bendFrom(first, flex);
    const bottom = v(center.x, center.y - 0.02, center.z);
    b.fanReversed(bottom, &rings[0], shade(color, 0.8));
    b.join(&rings[0], &rings[1], shade(color, 0.94));
    b.join(&rings[1], &rings[2], color);
    b.fan(top, &rings[2], toward(color, Color.white, 0.06));
}

fn leafTone(color: Color, warmth: f32) Color {
    return toward(color, if (warmth < 0.5) Color.init(76, 112, 108, 255) else Color.init(185, 159, 78, 255), 0.23 * @abs(2 * warmth - 1));
}

fn pad(comptime build_mesh: bool, b: *Builder, r: Random, flex: Flex, size: f32, leaves: Color) void {
    const at = flex.root;
    const previous = b.part;
    b.part = .leaves;
    defer b.part = previous;
    var prng = if (build_mesh) b.nextShoot() else Random.DefaultPrng.init(0);
    const look = prng.random();
    const count = 2 + r.uintLessThan(u32, 2);
    for (0..count) |i| {
        const angle = r.float(f32) * tau;
        const offset = if (i == 0) 0 else size * between(r, 0.3, 0.55);
        const radius = size * between(r, 0.55, 0.82);
        const height = radius * between(r, 0.38, 0.52);
        const jitter = between(r, -0.08, 0.1);
        const tint = between(r, 0.9, 1.07);
        if (!build_mesh) {
            lump(false, b, r, look, at, at, radius, height, leaves, flex);
            continue;
        }
        const grown = radius * between(look, 0.8, 1.25);
        const center = v(at.x + @cos(angle) * offset, at.y - 0.18 * height + (if (i == 0) 0 else jitter), at.z + @sin(angle) * offset);
        lump(true, b, r, look, at, center, grown, height * grown / radius, leafTone(shade(leaves, tint * between(look, 0.92, 1.08)), look.float(f32)), flex);
    }
    if (!build_mesh) return;
    for (0..look.uintLessThan(usize, 3)) |_| {
        const angle = look.float(f32) * tau;
        const offset = size * between(look, 0.35, 0.7);
        const radius = size * between(look, 0.3, 0.55);
        const center = v(at.x + @cos(angle) * offset, at.y + size * between(look, -0.25, 0.12), at.z + @sin(angle) * offset);
        lump(true, b, look, look, at, center, radius, radius * between(look, 0.36, 0.56), leafTone(shade(leaves, between(look, 0.84, 1.1)), look.float(f32)), flex);
    }
}

const Profile = struct { along: f32, width: f32 };
fn leaf(b: *Builder, at: V, angle: f32, length: f32, lift: f32, color: Color, r: Random, flex: Flex) void {
    const shape = b.recipes.tree.leaf_shape;
    if (shape == .pads) {
        const center = paper.along(at, headingFromX(angle, lift), length * 0.43);
        return lump(true, b, r, r, at, center, length * 0.47, length * 0.20, color, flex);
    }
    const first = b.list.items.len;
    defer b.bendFrom(first, flex);
    const outline: []const Profile = switch (shape) {
        .oval => &.{ .{ .along = 0.18, .width = 0.21 }, .{ .along = 0.47, .width = 0.33 }, .{ .along = 0.77, .width = 0.23 } },
        .lance => &.{ .{ .along = 0.22, .width = 0.13 }, .{ .along = 0.55, .width = 0.11 }, .{ .along = 0.82, .width = 0.05 } },
        .lobed => &.{ .{ .along = 0.17, .width = 0.23 }, .{ .along = 0.28, .width = 0.10 }, .{ .along = 0.39, .width = 0.34 }, .{ .along = 0.49, .width = 0.15 }, .{ .along = 0.61, .width = 0.30 }, .{ .along = 0.71, .width = 0.12 }, .{ .along = 0.81, .width = 0.19 } },
        .fan => &.{ .{ .along = 0.23, .width = 0.055 }, .{ .along = 0.60, .width = 0.34 }, .{ .along = 0.86, .width = 0.48 }, .{ .along = 0.97, .width = 0.31 } },
        .pads => unreachable,
    };
    const axis = vec.vector3Scale(headingFromX(angle, lift), length);
    const side = vec.vector3Scale(calc.leftXZ(headingFromX(angle, 0)), length * between(r, 0.83, 1.17));
    const curl = between(r, 0.06, 0.20);
    const sweep = between(r, -0.15, 0.15);
    var left = at;
    var right = at;
    var ridge = at;
    const light = toward(color, Color.white, 0.08);
    for (outline, 0..) |point, i| {
        var mid = paper.along(paper.along(at, axis, point.along), side, sweep * point.along * point.along);
        mid.y += length * curl * calc.arch(point.along);
        const wing = vec.vector3Scale(side, point.width);
        const l = vec.vector3Subtract(mid, wing);
        const h = vec.vector3Add(mid, wing);
        mid.y += 0.19 * point.width * length;
        if (i == 0) {
            b.tri(at, l, mid, color);
            b.tri(at, mid, h, light);
        } else {
            b.quad(left, l, mid, ridge, color);
            b.quad(ridge, mid, h, right, light);
        }
        left = l;
        right = h;
        ridge = mid;
    }
    const tip = paper.along(vec.vector3Add(at, axis), side, sweep);
    b.tri(left, tip, ridge, color);
    b.tri(ridge, tip, right, light);
}

fn foliage(b: *Builder, r: Random, at: V, direction: V, base_size: f32, leaves: Color, hold: f32) void {
    const flex = Flex.leaves(at, hold, base_size);
    const style = b.recipes.tree;
    const size = base_size * switch (style.leaf_size) {
        .small => @as(f32, 0.65),
        .medium => 1,
        .large => 1.45,
    };
    if (style.leaf_shape == .pads and style.arrangement == .tip_cluster and style.fullness == .natural)
        return pad(true, b, r, flex, size, leaves);
    // Advance the original pad's random stream so leaf edits cannot move later limbs.
    pad(false, b, r, flex, size, leaves);
    var prng = b.nextShoot();
    const rng = prng.random();
    const angle = if (@abs(direction.y) > 0.9) rng.float(f32) * tau else azimuthFromX(direction);
    const axis = vec.vector3Scale(headingFromX(angle, 0.24), base_size * 1.2);
    const clustered = style.arrangement == .tip_cluster;
    const nodes: usize = switch (style.fullness) {
        .sparse => 2,
        .natural => 4,
        .dense => 6,
    };
    const per_node: usize = switch (style.arrangement) {
        .opposite => 2,
        .whorled => 3,
        else => 1,
    };
    var stem = Limb{};
    if (!clustered) {
        stem.add(at, base_size * 0.04);
        for (1..nodes + 1) |i| {
            const u = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(nodes));
            stem.add(paper.along(at, axis, u), base_size * std.math.lerp(@as(f32, 0.04), 0.012, u));
        }
        tube(b, &stem, 3, Part.bark.color(), false, flex);
    }
    const previous = b.part;
    b.part = .leaves;
    defer b.part = previous;
    for (0..nodes) |i| {
        const u = @as(f32, @floatFromInt(i + 1)) / @as(f32, @floatFromInt(nodes));
        const base = if (clustered) at else stem.nodes[i + 1].p;
        for (0..per_node) |j| {
            const yaw = angle + switch (style.arrangement) {
                .tip_cluster => tau * u,
                .alternate => if (i % 2 == 0) @as(f32, 1) else -1,
                .opposite => if (j == 0) @as(f32, 1.15) else -1.15,
                .whorled => tau * @as(f32, @floatFromInt(j)) / @as(f32, @floatFromInt(per_node)) + @as(f32, @floatFromInt(i)) * 0.57,
            } + between(rng, -0.12, 0.12);
            const lift = between(rng, 0.02, 0.44) - (if (style.crown == .weeping) @as(f32, 0.65) else 0);
            const length = size * between(rng, 0.9, 1.25) * (if (clustered) @as(f32, 1.45) else 1.05 - 0.32 * u);
            leaf(b, base, yaw, length, lift, leafTone(shade(leaves, between(rng, 0.86, 1.08)), rng.float(f32)), rng, flex);
        }
    }
}

fn shapeLimb(limb: *Limb, spread: f32, rise: f32) void {
    const root = limb.nodes[0].p;
    for (limb.nodes[1..limb.len], 1..) |*node, i| {
        const dx = node.p.x - root.x;
        const dz = node.p.z - root.z;
        const reach = calc.distXZ(node.p, root);
        node.p.x = root.x + dx * spread;
        node.p.z = root.z + dz * spread;
        const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(limb.len - 1));
        node.p.y += rise * t * reach;
    }
}

fn crownLimb(limb: *Limb, style: gen.Tree) void {
    switch (style.crown) {
        .natural => {},
        .spreading => shapeLimb(limb, 1.42, -0.23),
        .upright => shapeLimb(limb, 0.56, 0.92),
        .weeping => shapeLimb(limb, 1.08, -1.12),
    }
}

fn leafy(b: *Builder, trunk: Limb, lean: f32, r: Random, parts: *TreeParts) void {
    const segments = trunk.len - 1;
    const style = b.recipes.tree;
    const bark = Part.bark.color();
    const leaves = Part.leaves.color();
    const tip_first = b.list.items.len;
    foliage(b, r, v(0, 0, 0), trunk.direction(trunk.len - 1), between(r, 0.72, 0.88), leaves, 0);
    b.finishPart(parts, tip_first, .{ .crown = @intCast(segments) });
    var spin = r.float(f32) * tau;
    for (2..segments) |i| {
        const branch_first = b.list.items.len;
        const forks: usize = switch (style.branching) {
            .spiral => if (i == segments - 1) 1 else 1 + r.uintLessThan(usize, 2),
            .opposite_pairs => 2,
            .whorled => 3,
        };
        for (0..forks) |j| {
            if (style.branching == .spiral) spin += golden_angle + between(r, -0.3, 0.3) else spin = lean + @as(f32, @floatFromInt(i)) * 1.45 + tau * @as(f32, @floatFromInt(j)) / @as(f32, @floatFromInt(forks));
            const node = trunk.nodes[i];
            const reach = between(r, 1.3, 2.0) * (1.25 - 0.1 * @as(f32, @floatFromInt(i)));
            var branch = grow(r, v(0, 0, 0), headingFromX(spin, between(r, 0.15, 0.45)), reach, 3, node.r * 0.55, 0.035, 0.25, 0, 0.16);
            crownLimb(&branch, style);
            const flex = drawLimb(b, &branch, 4, bark, false, 0);
            const first = b.list.items.len;
            foliage(b, r, branch.tip(), branch.direction(branch.len - 1), between(r, 0.55, 0.75), leaves, flex.arm(branch.tip()));
            if (b.detail == null) b.detail = b.close(first);
            if (r.float(f32) < 0.45) {
                const mid = branch.nodes[1];
                var twig = grow(r, mid.p, headingFromX(spin + between(r, 0.6, 1.1) * (if (r.boolean()) @as(f32, 1) else -1), 0.45), reach * 0.55, 2, mid.r * 0.6, 0.025, 0.25, 0, 0.2);
                crownLimb(&twig, style);
                const twig_flex = drawLimb(b, &twig, 3, bark, false, flex.arm(mid.p));
                foliage(b, r, twig.tip(), twig.direction(twig.len - 1), between(r, 0.4, 0.55), leaves, twig_flex.arm(twig.tip()));
            }
        }
        b.finishPart(parts, branch_first, .{ .crown = @intCast(i) });
    }
}

fn snag(b: *Builder, trunk: Limb, radius: f32, r: Random, parts: *TreeParts) void {
    const segments = trunk.len - 1;
    const style = b.recipes.snag;
    const wood = Part.wood.color();
    const roots = 3 + r.uintLessThan(usize, 3);
    var spin = r.float(f32) * tau;
    const root_first = b.list.items.len;
    for (0..roots) |_| {
        spin += tau / @as(f32, @floatFromInt(roots)) + between(r, -0.4, 0.4);
        const from = v(@cos(spin) * radius * 0.6, 0.3, @sin(spin) * radius * 0.6);
        var root = Limb{};
        root.add(v(0, 0.15, 0), radius * 0.35);
        root.add(from, radius * 0.45);
        const reach = between(r, 0.5, 0.95);
        var bend = spin;
        for (1..4) |k| {
            bend += between(r, -0.6, 0.6);
            const along = reach * @as(f32, @floatFromInt(k)) / 3;
            const lift = if (k == 3) 0.015 else between(r, 0.03, 0.12) * @as(f32, @floatFromInt(3 - k));
            root.add(v(from.x + @cos(bend) * along, lift, from.z + @sin(bend) * along), radius * std.math.lerp(0.45, 0.04, @as(f32, @floatFromInt(k)) / 3));
        }
        for (root.nodes[1..root.len]) |*node| switch (style.roots) {
            .natural => {},
            .buttressed => {
                node.r *= 1.8;
                node.p.y += node.r * 1.3;
            },
            .shallow => {
                node.r *= 0.72;
                node.p.y *= 0.55;
            },
        };
        tube(b, &root, 4, shade(wood, 0.9), true, null);
    }
    b.finishPart(parts, root_first, .{ .crown = 0 });
    const tip_first = b.list.items.len;
    const tip = v(0, 0, 0);
    const tip_radius = trunk.nodes[segments].r;
    // The bundled split crown's draws always run, so another crown cannot move the limbs below it.
    if (style.crown == .split) prongs(true, b, r, .split, tip, tip_radius, &spin) else {
        const crown_spin = spin;
        prongs(false, b, r, .split, tip, tip_radius, &spin);
        var prng = Random.DefaultPrng.init(b.shoot_seed +% calc.seed_mix);
        var own_spin = crown_spin;
        prongs(true, b, prng.random(), style.crown, tip, tip_radius, &own_spin);
    }
    b.finishPart(parts, tip_first, .{ .crown = @intCast(segments) });
    for (1..segments) |i| {
        const branch_first = b.list.items.len;
        const forks = 1 + r.uintLessThan(usize, 2);
        for (0..forks) |_| {
            spin += golden_angle + between(r, -0.4, 0.4);
            const node = trunk.nodes[i];
            const reach = between(r, 0.9, 1.6) * (1.2 - 0.1 * @as(f32, @floatFromInt(i)));
            var branch = grow(r, v(0, 0, 0), headingFromX(spin, between(r, 0.05, 0.45)), reach, 5, node.r * 0.5, 0.012, 0.25, 0.45, 0.17);
            switch (style.limbs) {
                .jagged => {},
                .reaching => shapeLimb(&branch, 1.15, 0.85),
                .drooping => shapeLimb(&branch, 1.15, -0.9),
            }
            const flex = drawLimb(b, &branch, 4, wood, true, 0);
            if (r.float(f32) < 0.6) {
                const mid = branch.nodes[2];
                const twig = grow(r, mid.p, headingFromX(spin + between(r, 0.5, 1.0) * (if (r.boolean()) @as(f32, 1) else -1), 0.7), reach * 0.45, 3, mid.r * 0.7, 0.01, 0.3, 0.4, 0.15);
                _ = drawLimb(b, &twig, 3, wood, true, flex.arm(mid.p));
            }
        }
        b.finishPart(parts, branch_first, .{ .crown = @intCast(i) });
    }
}

fn prongs(comptime build_mesh: bool, b: *Builder, r: Random, crown: @FieldType(gen.Snag, "crown"), at: V, radius: f32, spin: *f32) void {
    const count: usize = switch (crown) {
        .split => 2 + r.uintLessThan(usize, 2),
        .splintered => 6,
        .single_spike => 1,
    };
    for (0..count) |_| {
        spin.* += tau / @as(f32, @floatFromInt(count)) + between(r, -0.5, 0.5);
        const prong = grow(r, at, headingFromX(spin.*, between(r, 0.95, 1.3)), between(r, 0.6, 1.1), 4, radius * 0.8, 0.012, 0.3, 0.35, 0.02);
        if (build_mesh) _ = drawLimb(b, &prong, 4, Part.wood.color(), true, 0);
    }
}

// A placement's transform about its foot on the floor: scale, yaw, then lean, then lift.
pub const Placing = struct {
    x: f32,
    z: f32,
    scale: f32,
    turn: arena.masonry.Turn,
    lean: trunk_mesh.Lean,
    lift: f32,

    pub fn of(p: world_file.Placement) Placing {
        return .{
            .x = p.x,
            .z = p.z,
            .scale = if (p.kind.resizable()) p.scale else 1,
            .turn = .of(p.yaw),
            .lean = .degrees(p.lean, p.lean_dir),
            .lift = p.lift,
        };
    }

    // `local` is relative to the foot, with y measured from the floor.
    pub fn apply(pl: Placing, local: V) V {
        const offset = pl.lean.afterTurn(pl.turn, vec.vector3Scale(local, pl.scale));
        return vec.vector3Add(v(pl.x, arena.floor_y + pl.lift, pl.z), offset);
    }
};

pub fn baked(kind: world_file.Kind) bool {
    return batchOf(kind) != null;
}

pub fn floatingAnchor(raw: world_file.Placement, seated: world_file.Placement, ground: *const terrain.Ground) V {
    const clearance = seated.lift - (raw.lift + ground.rise(raw.x, raw.z));
    const motion = @min(seated.scale, clearance / debris_clearance);
    return if (motion > 0) v(raw.x, raw.z, -motion) else v(0, 0, 0);
}

pub fn localBatch(p: world_file.Placement, recipes: gen.Recipes, fitting: wardrobe.Fitting) !Batch {
    var b = Builder{ .recipes = recipes, .fitting = fitting };
    errdefer b.list.deinit(gpa);
    var local = p;
    local.x = 0;
    local.z = 0;
    local.yaw = 0;
    local.lean = 0;
    local.lean_dir = 0;
    local.scale = 1;
    local.lift = 0;
    var parts = TreeParts{};
    switch (batchOf(p.kind) orelse unreachable) {
        .trees => parts = b.treeParts(arena.treeOf(local)),
        .ruins, .grass, .floating, .falling => {
            if (p.kind.ruin()) try b.ruin(local) else if (p.kind.tuft()) placeTuft(&b, local) else placeScenery(&b, local, .local);
            b.finishPart(&parts, 0, .whole);
        },
    }
    const vertices = try b.toOwned();
    errdefer gpa.free(vertices);
    return .{ .vertices = vertices, .items = try gpa.dupe(Item, parts.constSlice()) };
}

const Matrices = std.BoundedArray(rl.Matrix, max_tree_parts);

pub fn liveMatrices(raw: world_file.Placement, ground: *const terrain.Ground, recipes: gen.Recipes, parts: []const Item) Matrices {
    if (raw.kind.trunked()) return treeMatrices(arena.seatedTree(raw, ground), recipes, parts);
    var matrices = Matrices{};
    std.debug.assert(parts.len == 1);
    matrices.appendAssumeCapacity(matrixOf(ground.seat(raw)));
    return matrices;
}

fn treeMatrices(t: arena.Tree, recipes: gen.Recipes, parts: []const Item) Matrices {
    const limb = trunk_mesh.grow(t, recipes).trunk;
    const right, const up, const forward = t.lean.axes(t.turn, t.scale);
    var matrices = Matrices{};
    for (parts) |part| {
        const matrix = switch (part.joint) {
            .segment => |i| segment: {
                const from = limb.nodes[i].p;
                const to = limb.nodes[i + 1].p;
                break :segment affine(v(from.x, from.y + t.lift, from.z), v(t.scale, 0, 0), vec.vector3Subtract(to, from), v(0, 0, t.scale));
            },
            .crown => |i| crown: {
                const node = limb.nodes[i].p;
                break :crown affine(v(node.x, node.y + t.lift, node.z), right, up, forward);
            },
            .whole => unreachable,
        };
        matrices.appendAssumeCapacity(matrix);
    }
    return matrices;
}

pub fn matrixOf(p: world_file.Placement) rl.Matrix {
    const placing = Placing.of(p);
    const o = placing.apply(v(0, 0, 0));
    const ex, const ey, const ez = placing.lean.axes(placing.turn, placing.scale);
    const t = vec.vector3Subtract(o, vec.vector3Scale(ey, arena.floor_y));
    return affine(t, ex, ey, ez);
}

test "floating debris seats at its draft and shares its baked and live transform and anchor" {
    var map = try world_file.loadBundled(world_file.wreck_fixture);
    defer map.deinit();
    const ground = try groundOf(&map);
    defer gpa.destroy(ground);
    var mesh = try Mesh.snapshot(&map, .{}, &.{});
    defer mesh.deinit();
    try mesh.generateOn(ground);
    const testing = std.testing;
    for (map.placements.items) |p| {
        if (p.kind.debris()) try testing.expect(castsShadow(p.kind));
    }
    for (mesh.floating.items) |item| {
        try testing.expect(item.animated);
        const p = map.at(item.id).?;
        const bed = ground.rise(p.x, p.z);
        const water = ground.top(p.x, p.z);
        const draft = @import("wreck.zig").draft(p.kind) * p.scale;
        try testing.expect(bed < water - draft);
        try testing.expectApproxEqAbs(water - draft, ground.seat(p).lift, 0.00001);
        const specimen = try localBatch(p, .{}, .{});
        defer specimen.deinit();
        const matrices = liveMatrices(p, ground, .{}, specimen.items);
        const floating = floatingAnchor(p, ground.seat(p), ground);
        const vertices = mesh.floating.vertices[item.first..][0..item.count];
        var lows: f32 = std.math.inf(f32);
        var highs: f32 = -lows;
        for (specimen.vertices, vertices) |local, vertex| {
            const posed = vec.vector3Transform(local.p, matrices.constSlice()[0]);
            try testing.expect(vec.vector3Distance(posed, vertex.p) < 0.00001);
            try testing.expect(vertex.anchor[2] < 0);
            try testing.expectEqual([3]f32{ floating.x, floating.y, floating.z }, vertex.anchor);
            lows = @min(lows, posed.y);
            highs = @max(highs, posed.y);
        }
        try testing.expect(lows < arena.floor_y + water and highs > arena.floor_y + water);
    }
    try testing.expect(mesh.floating.items.len >= 3);

    var drained = try map.clone();
    defer drained.deinit();
    @memset(&drained.terrain.water, terrain.dry);
    ground.buildSurface(&drained);
    try mesh.generateOn(ground);
    for (mesh.floating.vertices) |vertex| try testing.expectEqual(@as(f32, 0), vertex.anchor[2]);
    for (mesh.floating.items) |item| {
        try testing.expect(!item.animated);
        const p = map.at(item.id).?;
        try testing.expectApproxEqAbs(ground.rise(p.x, p.z), ground.seat(p).lift, 0.00001);
        try testing.expectEqual(v(0, 0, 0), floatingAnchor(p, ground.seat(p), ground));
    }

    @memset(&drained.terrain.levels, 3);
    ground.buildSurface(&drained);
    var raised = map.at(mesh.floating.items[0].id).?;
    raised.lift = 1;
    try testing.expectEqual(v(0, 0, 0), floatingAnchor(raised, ground.seat(raised), ground));
}

fn affine(t: V, ex: V, ey: V, ez: V) rl.Matrix {
    return .{
        .m0 = ex.x,
        .m4 = ey.x,
        .m8 = ez.x,
        .m12 = t.x,
        .m1 = ex.y,
        .m5 = ey.y,
        .m9 = ez.y,
        .m13 = t.y,
        .m2 = ex.z,
        .m6 = ey.z,
        .m10 = ez.z,
        .m14 = t.z,
        .m3 = 0,
        .m7 = 0,
        .m11 = 0,
        .m15 = 1,
    };
}

const ScenerySink = struct {
    b: *Builder,
    placing: Placing,
    // A sight-blocking prop shades like masonry: its UVs carry the fog point inside its box.
    fog: ?arena.Block,
    supple: bool,

    pub fn outOfMemory(s: ScenerySink) void {
        s.b.failed = true;
    }

    pub fn inheritMotion(s: ScenerySink, tri: []const Vertex) void {
        if (s.b.failed or tri[0].arm >= 0) return;
        const items = s.b.list.items;
        const pl = s.placing;
        for (items[items.len - 3 ..], tri) |*vertex, source| {
            vertex.arm = @import("great_twinned_toad.zig").scaledArm(source.arm, pl.scale);
            const axis = v(source.stem[0], source.stem[1], source.stem[2]);
            const d = pl.lean.afterTurn(pl.turn, axis.scale(pl.scale));
            vertex.stem = .{ @floatCast(d.x), @floatCast(d.y), @floatCast(d.z) };
        }
    }

    pub fn stand(s: ScenerySink, root: V) void {
        s.b.root = root;
    }

    pub fn face(s: ScenerySink, part: Part, a: V, b: V, c: V, color: Color) void {
        const corners = [3]V{ s.placing.apply(a), s.placing.apply(b), s.placing.apply(c) };
        const box = s.fog orelse {
            const first = s.b.list.items.len;
            s.b.part = part;
            s.b.tri(corners[0], corners[1], corners[2], color);
            if (s.supple) {
                const root = s.placing.apply(s.b.root);
                for (s.b.list.items[first..], [_]V{ a, b, c }) |*vertex, local| {
                    vertex.arm = foliage_motion.standingArm(local, s.placing.scale);
                    vertex.stem = foliage_motion.stemFrom(root, vertex.p);
                }
            }
            return;
        };
        for (corners) |q| s.b.list.append(gpa, stone_art.solidVertex(q, color, box, s.b.sample, s.b.fitting, part)) catch {
            s.b.failed = true;
        };
    }
};

const FissureSink = struct {
    rock: ScenerySink,

    pub fn seam(s: FissureSink, piece: scenery.Seam) void {
        const groove = piece.groove();
        for (groove[0 .. groove.len - 1], groove[1..], scenery.fissure_profile[0 .. groove.len - 1]) |near, far, step| {
            const ink = paper.tint(Part.rock.color(), step.shade);
            s.rock.face(.rock, near[0], near[1], far[1], ink);
            s.rock.face(.rock, near[0], far[1], far[0], ink);
        }
    }
};

const Space = enum { world, local };

fn fogOf(p: world_file.Placement, space: Space) @FieldType(ScenerySink, "fog") {
    return if (space == .world and scenery.hidesSight(p.kind)) scenery.block(p) else null;
}

fn placeFissure(b: *Builder, p: world_file.Placement, line: usize, space: Space) void {
    scenery.fissure(p.seed, p.isRound(), line, FissureSink{ .rock = .{ .b = b, .placing = .of(p), .fog = fogOf(p, space), .supple = false } });
}

// With the cracks a brittle rock starts with.
fn placeScenery(b: *Builder, p: world_file.Placement, space: Space) void {
    b.sample = stone_art.variationSample(p.seed);
    const fog = fogOf(p, space);
    scenery.build(p.kind, p.seed, p.isRound(), b.recipes.with(p.style), ScenerySink{ .b = b, .placing = .of(p), .fog = fog, .supple = foliage_motion.supple(p.kind) });
    for (0..scenery.fissuresShown(p.brittle, 0)) |line| placeFissure(b, p, line, space);
}

pub fn treeArm(p: world_file.Placement) !f32 {
    var b = Builder{};
    defer b.list.deinit(gpa);
    b.tree(arena.treeOf(p));
    if (b.failed) return error.OutOfMemory;
    var most: f32 = 0;
    for (b.list.items) |vertex| most = @max(most, vertex.arm);
    return most;
}

pub fn sceneryPreview(model: wardrobe.Model) !paper.VertexArray {
    var b = Builder{};
    defer b.list.deinit(gpa);
    if (model == .mushrooms) {
        for ([_]world_file.Placement{
            .{ .kind = .tablecap, .x = -2.1, .z = -0.6, .yaw = 120, .seed = preview_seed },
            .{ .kind = .bellcap, .x = 0.1, .z = -1.0, .yaw = 80, .seed = preview_seed },
            .{ .kind = .broadcap, .x = 2.15, .z = -0.55, .yaw = 240, .seed = preview_seed },
            .{ .kind = .shelf_fungus, .x = -1.45, .z = 1.0, .scale = 1.2, .seed = preview_seed },
            .{ .kind = .puffballs, .x = -0.1, .z = 1.4, .scale = 1.4, .seed = preview_seed },
            .{ .kind = .mushroom_cluster, .x = 1.02, .z = 0.95, .seed = preview_seed },
        }) |p| placeScenery(&b, p, .local);
    } else placeSceneryPreview(&b, model);
    const vertices = try b.toOwned();
    defer gpa.free(vertices);
    return paper.loadVertexArray(vertices.ptr, vertices.len, false);
}

fn placeSceneryPreview(b: *Builder, model: wardrobe.Model) void {
    const kinds = model.sceneryKinds();
    var width: f32 = 0;
    for (kinds) |kind| width += 3 * scenery.extents(kind).reach;
    var x = -width / 2;
    for (kinds) |kind| {
        const reach = 1.5 * scenery.extents(kind).reach;
        const yaw: f32 = if (kind == .shipwreck) -59 else 0;
        placeScenery(b, .{ .kind = kind, .x = x + reach, .z = 0, .yaw = yaw, .seed = preview_seed }, .local);
        x += 2 * reach;
    }
}

fn placeTuft(b: *Builder, p: world_file.Placement) void {
    var prng = Random.DefaultPrng.init(p.seed);
    b.sample = stone_art.variationSample(p.seed);
    const first = b.list.items.len;
    tuft(false, b, &prng, v(0, arena.floor_y, 0), Part.blades.color());
    const placing = Placing.of(p);
    for (b.list.items[first..]) |*vertex| {
        const local = v(vertex.p.x, vertex.p.y - arena.floor_y, vertex.p.z);
        const root = placing.apply(v(local.x - vertex.stem[0], 0, local.z - vertex.stem[2]));
        vertex.arm = foliage_motion.standingArm(local, placing.scale);
        vertex.p = placing.apply(local);
        vertex.stem = foliage_motion.stemFrom(root, vertex.p);
    }
}

fn tuft(comptime shared_stream: bool, b: *Builder, layout_rng: *Random.DefaultPrng, at: V, color: Color) void {
    const style = b.recipes.grass;
    if (std.meta.eql(style, gen.Grass{})) return grassBlades(true, b, layout_rng.random(), at, color, style);
    var variant = layout_rng.*;
    // The next preview tuft starts where the default recipe left its shared stream.
    if (shared_stream) grassBlades(false, b, layout_rng.random(), at, color, .{});
    if (style.seed_variation != 0) variant = Random.DefaultPrng.init(variant.random().int(u64) ^ style.seed_variation);
    grassBlades(true, b, variant.random(), at, color, style);
}

fn grassBlades(comptime build_mesh: bool, b: *Builder, r: Random, at: V, color: Color, style: gen.Grass) void {
    b.part = .blades;
    const big = switch (style.tuft) {
        .mixed => r.float(f32) < 0.32,
        .sprigs => false,
        .clumps => true,
    };
    const blades: usize = if (big) 5 + r.uintLessThan(usize, 4) else 2 + r.uintLessThan(usize, 3);
    const tall = if (big) between(r, 0.4, 0.72) else between(r, 0.16, 0.34);
    const fan = r.float(f32) * tau;
    const spread: f32 = switch (style.arrangement) {
        .fan => if (big) tau * 0.9 else between(r, 1.2, 1.9),
        .radial => tau * 0.9,
        .swept => 0.6,
    };
    const width = tall * between(r, 0.1, 0.14) * switch (style.blade) {
        .tapered => @as(f32, 1),
        .broad => 1.8,
        .needle => 0.38,
    };
    for (0..blades) |k| {
        const u = if (blades == 1) 0.5 else @as(f32, @floatFromInt(k)) / @as(f32, @floatFromInt(blades - 1));
        const offcenter = @abs(u - 0.5) * 2;
        const azimuth = fan + spread * (u - 0.5) + between(r, -0.2, 0.2);
        var lean = (if (big) std.math.lerp(0.12, 0.85, offcenter) else std.math.lerp(0.2, 0.75, offcenter)) + between(r, -0.08, 0.08);
        switch (style.bend) {
            .natural => {},
            .upright => lean *= 0.32,
            .arching => lean += 0.55,
        }
        const length = tall * std.math.lerp(1.0, 0.6, offcenter) * between(r, 0.85, 1.1);
        const root_offset = between(r, 0.01, 0.05);
        const tint = between(r, 0.92, 1.05);
        if (!build_mesh) continue;
        const out = v(@cos(azimuth), 0, @sin(azimuth));
        const side = calc.leftXZ(out).scale(width);
        const dir = v(out.x * @sin(lean), @cos(lean), out.z * @sin(lean));
        const root = paper.along(at, out, root_offset);
        const mid = paper.along(paper.along(root, dir, length * 0.5), out, 0.06 * length);
        const tip = vec.vector3Add(paper.along(root, dir, length), v(out.x * 0.22 * length, -0.06 * length, out.z * 0.22 * length));
        const narrow = vec.vector3Scale(side, 0.6);
        const blade = shade(color, tint);
        const first = b.list.items.len;
        b.quad(vec.vector3Subtract(root, side), vec.vector3Add(root, side), vec.vector3Add(mid, narrow), vec.vector3Subtract(mid, narrow), shade(blade, 0.86));
        b.tri(vec.vector3Subtract(mid, narrow), vec.vector3Add(mid, narrow), tip, blade);
        for (b.list.items[first..]) |*vertex| vertex.stem = foliage_motion.stemFrom(root, vertex.p);
    }
}

test "leaf tones keep their base opacity at every warmth" {
    for (0..1001) |i| {
        const warmth = @as(f32, @floatFromInt(i)) / 1000;
        try std.testing.expectEqual(@as(u8, 255), leafTone(Color.init(61, 97, 43, 255), warmth).a);
    }
}

test "limbs close every edge and share the wind motion of their attachment" {
    var b = Builder{};
    defer b.list.deinit(gpa);
    var limb = Limb{};
    limb.add(v(0.3, 0.1, 0.2), 0.08);
    limb.add(v(0.7, 0.3, 0.5), 0.05);
    limb.add(v(0.9, 0.8, 0.6), 0.02);
    inline for (.{ 3, 4 }) |sides| for ([_]bool{ true, false }) |pointed| {
        b.list.clearRetainingCapacity();
        const flex = drawLimb(&b, &limb, sides, Part.bark.color(), pointed, 0.15);
        const vertices = b.list.items;
        var pinned: usize = 0;
        for (vertices, 0..) |a, i| {
            if (vec.vector3Distance(a.p, flex.root) < 0.1) {
                try std.testing.expectEqual(flex.hold, a.arm);
                pinned += 1;
            }
            const next = vertices[i - i % 3 + (i + 1) % 3];
            var reverse: usize = 0;
            for (vertices, 0..) |c, j| {
                const d = vertices[j - j % 3 + (j + 1) % 3];
                if (std.meta.eql(a.p, d.p) and a.arm == d.arm and std.meta.eql(next.p, c.p) and next.arm == c.arm) reverse += 1;
            }
            try std.testing.expectEqual(1, reverse);
        }
        try std.testing.expect(pinned > 0);
    };
}

test "boughs and snag prongs meet the posed trunk even at maximum lean" {
    const recipes = gen.Recipes{
        .tree = .{ .branching = .whorled, .trunk = .windswept, .leaf_shape = .oval, .bough_height = .high },
        .snag = .{ .trunk = .leaning, .crown = .splintered },
    };
    var b = Builder{ .recipes = recipes };
    defer b.list.deinit(gpa);
    for ([_]world_file.Kind{ .tree, .bush, .snag }) |kind| for ([_]f32{ world_file.min_scale, 1, world_file.max_scale }) |scale| {
        const t = arena.treeOf(.{ .kind = kind, .x = 7, .z = -4, .seed = 51, .scale = scale, .yaw = 35, .lean = world_file.max_lean, .lean_dir = 135, .lift = -0.3 });
        const trunk = trunk_mesh.grow(t, recipes).trunk;
        b.list.clearRetainingCapacity();
        b.tree(t);
        const start: usize = if (t.snag) 1 else 2;
        const end = if (t.snag) trunk.len else trunk.len - 1;
        for (trunk.nodes[start..end], start..) |node, i| {
            const joint = v(node.p.x, node.p.y + t.lift, node.p.z);
            var joins: usize = 0;
            for (b.list.items) |vertex| {
                if (vec.vector3Distance(vertex.p, joint) > 0.0001) continue;
                try std.testing.expectEqual(0, vertex.arm);
                joins += 1;
            }
            if (!t.snag) {
                try std.testing.expectEqual(3 * 4, joins);
            } else if (i + 1 == trunk.len) {
                try std.testing.expectEqual(6 * 4 + trunk_mesh.rim.len, joins);
            } else {
                try std.testing.expect(joins == 4 or joins == 8);
            }
        }
    };
}

test "every tree and snag has geometry around its trunk and every tuft stands where it was placed" {
    const recipes = gen.Recipes{ .tree = .{ .leaf_shape = .oval } };
    var w = try world_file.loadBundled(world_file.fixture_map);
    defer w.deinit();
    const tufts = [_]world_file.Placement{
        .{ .kind = .grass, .x = 3.1, .z = -2.2, .yaw = 75, .scale = 0.92, .seed = 120 },
        .{ .kind = .grass, .x = -4, .z = 6, .yaw = 200, .scale = 1.2, .seed = 99 },
    };
    for (tufts) |p| _ = try w.add(p);
    var specimen = specimenTree(false);
    specimen.x = 7;
    specimen.z = -3;
    _ = try w.add(.{ .kind = .tree, .x = 7, .z = -3, .scale = specimen.scale, .seed = specimen.seed });
    const ground = try groundOf(&w);
    defer gpa.destroy(ground);
    var mesh = try Mesh.snapshot(&w, recipes, &.{});
    defer mesh.deinit();
    try mesh.generateOn(ground);
    try std.testing.expect(!try mesh.apply(recipes, ground));
    const preview = try Specimen.init(.tree, recipes);
    defer preview.deinit();
    try std.testing.expectEqual(preview.vertices.len, mesh.trees.items[mesh.trees.items.len - 1].count);
    var index: usize = 0;
    for (w.placements.items) |p| {
        if (!p.kind.trunked()) continue;
        const t = arena.treeOf(p);
        const item = mesh.trees.items[index];
        index += 1;
        try std.testing.expect(item.count > 0 and item.count % 3 == 0);
        try std.testing.expect(calc.distXZ(item.center, v(t.x, 0, t.z)) < item.radius);
        var top: f32 = 0;
        for (mesh.trees.vertices[item.first..][0..item.count]) |vertex| top = @max(top, vertex.p.y);
        try std.testing.expect(top > (if (t.snag) @as(f32, 2.6) else 2.5) * t.scale);
    }
    var grass_count: usize = 0;
    for (w.placements.items) |p| grass_count += @intFromBool(p.kind.tuft() or p.kind.decor());
    try std.testing.expectEqual(grass_count, mesh.grass.items.len);
    for (mesh.grass.items[mesh.grass.items.len - tufts.len ..], tufts) |item, p| {
        try std.testing.expect(item.count % 3 == 0);
        for (mesh.grass.vertices[item.first..][0..item.count]) |vertex| {
            try std.testing.expect(vertex.p.y < 0.7 * p.scale + arena.floor_y + 0.01);
            try std.testing.expect(calc.distXZ(vertex.p, v(p.x, 0, p.z)) < 0.6 * p.scale);
        }
    }
}

test "a styled tree grows, bakes and stands exactly as the shared recipe with its rows would grow it" {
    const shared = gen.Recipes{ .tree = .{ .leaf_shape = .oval, .seed_variation = 3 }, .snag = .{ .roots = .shallow } };
    inline for (.{ world_file.Kind.tree, world_file.Kind.snag }) |kind| {
        var own: @FieldType(gen.Style, @tagName(kind)) = .{};
        inline for (std.meta.fields(@TypeOf(own))) |f| {
            const options = std.enums.values(@typeInfo(f.type).optional.child);
            @field(own, f.name) = options[options.len - 1];
        }
        const style = @unionInit(gen.Style, @tagName(kind), own);
        const plain = world_file.Placement{ .kind = kind, .x = 2, .z = -1, .yaw = 40, .lean = 6, .lean_dir = 70, .scale = 1.1, .seed = 515 };
        var styled = plain;
        styled.style = style;
        const resolved = shared.with(style);
        try std.testing.expect(!std.meta.eql(resolved, shared));

        const expected = try localBatch(plain, resolved, .{});
        defer expected.deinit();
        const got = try localBatch(styled, shared, .{});
        defer got.deinit();
        try std.testing.expect(calc.sameItems(Vertex, expected.vertices, got.vertices));
        const unstyled = try localBatch(plain, shared, .{});
        defer unstyled.deinit();
        try std.testing.expect(!calc.sameItems(Vertex, expected.vertices, unstyled.vertices));

        const profile = trunk_mesh.grow(arena.treeOf(styled), shared).trunk;
        const want = trunk_mesh.grow(arena.treeOf(plain), resolved).trunk;
        try std.testing.expectEqual(want.len, profile.len);
        for (want.nodes[0..want.len], profile.nodes[0..profile.len]) |a, b| try std.testing.expect(std.meta.eql(a, b));

        var w = World{};
        defer w.deinit();
        _ = try w.add(styled);
        _ = try w.add(plain);
        var mesh = try Mesh.generate(&w, shared, &.{});
        defer mesh.deinit();
        const first = mesh.trees.items[0];
        var reference = World{};
        defer reference.deinit();
        _ = try reference.add(plain);
        var alone = try Mesh.generate(&reference, resolved, &.{});
        defer alone.deinit();
        try std.testing.expect(calc.sameItems(Vertex, alone.trees.vertices, mesh.trees.vertices[first.first..][0..first.count]));
    }
}

test "a footing changes only when the departure mask in its window changes" {
    var w = World{};
    const ground = try groundOf(&w);
    defer gpa.destroy(ground);
    const win = terrain.Window.around(0, 0, 4, 4);
    const flat = footingSig(ground, win, 0);
    w.terrain.levels[terrain.cellAt(8, 0).?] = 1;
    ground.build(&w);
    try std.testing.expectEqual(flat, footingSig(ground, win, 0));

    const first = terrain.index(win.i0, win.j0);
    w.terrain.levels[first] = -1;
    ground.build(&w);
    const low = footingSig(ground, win, 0);
    try std.testing.expect(low != flat);
    w.terrain.levels[first] = 0;
    w.terrain.levels[terrain.index(win.i1, win.j1)] = 1;
    ground.build(&w);
    const high = footingSig(ground, win, 0);
    try std.testing.expect(high != flat and high != low);
}

test "footing change bounds include old off-floor terrain and fall back when the global rise changes" {
    var w = World{ .floor_w = 12, .floor_d = 12 };
    const hill = terrain.cellAt(1.25, 0.25).?;
    const outside = terrain.cellAt(8.25, 0.25).?;
    w.terrain.levels[hill] = 2;
    w.terrain.levels[outside] = 1;
    const previous = try groundOf(&w);
    defer gpa.destroy(previous);
    const current = try groundOf(&w);
    defer gpa.destroy(current);
    const budget = terrain.side * terrain.side;
    try std.testing.expect(current.footingChanges(previous, budget).?.isEmpty());

    w.terrain.levels[outside] = 0;
    current.build(&w);
    const at = terrain.Window.around(8.25, 0.25, 0, 0);
    try std.testing.expectEqual(at, current.footingChanges(previous, budget).?);
    try std.testing.expect(current.footingChanges(previous, 0) == null);

    w.terrain.levels[hill] = 0;
    current.build(&w);
    try std.testing.expect(current.footingChanges(previous, budget) == null);
}

test "a fog anchor saturates at the near and far cliff margins" {
    var w = World{};
    w.terrain.levels[terrain.cellAt(0.25, 0.25).?] = 1;
    const ground = try groundOf(&w);
    defer gpa.destroy(ground);
    const reach = anchor_margin + anchor_blend;
    var rim = std.ArrayListUnmanaged([2]f32){};
    defer rim.deinit(gpa);
    for ([_]f32{ 0, anchor_margin, anchor_margin + anchor_blend * 0.5, reach, reach + 0.25 }) |distance| {
        var vertices = [_]Vertex{.{ .p = v(terrain.cell + distance, arena.floor_y, 0.25), .c = .white, .uv = .{ .x = 0, .y = 0 } }};
        _ = try anchor(&vertices, ground, 1, 0.25, &rim);
        try std.testing.expectEqual(1 - calc.ease(distance, anchor_margin, reach), vertices[0].anchor[2]);
    }
}

test "plants that reach other ground levels take their whole fog from their foot, and flat ground anchors none" {
    var cliffs = try world_file.loadBundled(world_file.cliffs_fixture);
    defer cliffs.deinit();
    var mesh = try Mesh.generate(&cliffs, .{}, &.{});
    defer mesh.deinit();
    const ground = try groundOf(&cliffs);
    defer gpa.destroy(ground);
    var index: usize = 0;
    for (cliffs.placements.items) |p| {
        if (!p.kind.trunked()) continue;
        const item = mesh.trees.items[index];
        index += 1;
        const level = ground.rise(p.x, p.z);
        var strongest: f32 = 0;
        for (mesh.trees.vertices[item.first..][0..item.count]) |vertex| {
            strongest = @max(strongest, vertex.anchor[2]);
            try std.testing.expect(vertex.anchor[2] >= 0 and vertex.anchor[2] <= 1);
            for (fogSamples(vertex.p, arena.floor_y + level)) |q| {
                if (ground.departs(terrain.cellAt(q[0], q[1]).?, level)) try std.testing.expectEqual([3]f32{ p.x, p.z, 1 }, vertex.anchor);
            }
        }
        if (p.x == 6 and p.z == 3) try std.testing.expect(strongest < 1) else try std.testing.expectEqual(@as(f32, 1), strongest);
    }
    var flat = try world_file.loadBundled(world_file.fixture_map);
    defer flat.deinit();
    var plain = try Mesh.generate(&flat, .{}, &.{});
    defer plain.deinit();
    for ([_][]const Vertex{ plain.trees.vertices, plain.grass.vertices }) |list| {
        for (list) |vertex| try std.testing.expectEqual(@as(f32, 0), vertex.anchor[2]);
    }
}

test "a collapsing boulder and its fissures stay inside their moving bounds" {
    var map = World{};
    defer map.deinit();
    _ = try map.add(.{ .kind = .boulder, .x = 0, .z = 0, .seed = 1185, .yaw = 210, .lean = 30, .lean_dir = 90, .brittle = 2 });
    var mesh = try Mesh.generate(&map, .{}, &.{});
    defer mesh.deinit();
    const ground = try groundOf(&map);
    defer gpa.destroy(ground);
    var rock = arena.DropBoulder.of(map.placements.items[0], ground, null);
    try std.testing.expectEqual(.cracked, rock.crack(.{}));
    try std.testing.expectEqual(.broke, rock.crack(.{}));
    try std.testing.expect(mesh.falling.items.len > 1);
    while (rock.presence > 0) : (rock.weather(@import("sim_time.zig").tick)) {
        const motion = rock.pose(ground);
        const pose = Mesh.BoulderPose{ .radius_scale = motion.radius_scale };
        for (mesh.falling.items) |item| {
            const bounds = pose.bounds(item, motion.transform);
            for (mesh.falling.vertices[item.first..][0..item.count]) |vertex| {
                try std.testing.expect(vec.vector3Distance(bounds.center, vec.vector3Transform(vertex.p, motion.transform)) <= bounds.radius + arena.touch_eps);
            }
        }
    }
}

test "live object matrices reproduce baked vertices and pin each tree ring to its collision profile" {
    const cases = [_]world_file.Placement{
        .{ .kind = .grass, .x = 3, .z = -2, .yaw = 75, .scale = 1.1, .lean = 9, .lean_dir = 40, .lift = 0.02, .seed = 120 },
        .{ .kind = .arch, .x = -4, .z = 5, .yaw = 37, .lean = 1.5, .lean_dir = 200, .seed = 4, .shape = .{ .w = 1.7, .d = 0.46, .top = 3.1, .missing = 3 } },
        .{ .kind = .wall, .x = 1, .z = 1, .yaw = 270, .shape = .{ .w = 1.6, .d = 0.44, .top = 2 } },
        .{ .kind = .tree, .x = 6, .z = 2, .seed = 99 },
        .{ .kind = .tree, .x = -6, .z = 2, .lift = -0.3, .seed = 98 },
        .{ .kind = .tree, .x = 32, .z = -12, .yaw = 22.5, .lean = 21, .lean_dir = 127, .scale = 0.43, .lift = 0.4, .seed = 51, .style = .{ .tree = .{ .trunk = .windswept } } },
        .{ .kind = .snag, .x = -9, .z = -7, .yaw = 63, .lean = -13, .lean_dir = 49, .scale = 1.8, .lift = -0.7, .seed = 75 },
        .{ .kind = .pier, .x = 2, .z = -6, .scale = 2, .shape = .{ .w = 0.5, .d = 0.5, .top = 2.4 } },
        .{ .kind = .rock, .x = 3, .z = 2, .yaw = 40, .scale = 1.3, .seed = 4, .round = true },
        .{ .kind = .boulder, .x = -3, .z = 2, .yaw = 70, .scale = 1.2, .seed = 9, .brittle = 1 },
        .{ .kind = .boulder, .x = -3, .z = 5, .seed = 9, .location_name = world_file.boundedName("collapse"), .roll_to = .{ 3, 5 } },
    };
    const recipes = gen.Recipes{ .tree = .{ .leaf_shape = .oval }, .snag = .{ .roots = .shallow } };
    for (cases) |p| {
        var w = World{};
        defer w.deinit();
        _ = try w.add(p);
        var mesh = try Mesh.generate(&w, recipes, &.{});
        defer mesh.deinit();
        const batch = switch (p.kind) {
            .grass => &mesh.grass,
            .tree, .snag => &mesh.trees,
            else => if (p.isLooseBoulder()) &mesh.falling else &mesh.ruins,
        };
        const local = try localBatch(p, recipes, .{});
        defer local.deinit();
        try std.testing.expectEqual(local.vertices.len, batch.vertices.len);
        const ground = try groundOf(&w);
        defer gpa.destroy(ground);
        const matrices = liveMatrices(p, ground, recipes, local.items);
        var worst: f32 = 0;
        var end: usize = 0;
        for (local.items, matrices.constSlice()) |part, m| {
            try std.testing.expectEqual(end, part.first);
            end += part.count;
            for (local.vertices[part.first..end], batch.vertices[part.first..end]) |a, b| {
                worst = @max(worst, vec.vector3Distance(vec.vector3Transform(a.p, m), b.p));
            }
            if (part.joint == .segment) {
                const limb = trunk_mesh.grow(arena.treeOf(p), recipes).trunk;
                const node = limb.nodes[part.joint.segment];
                const point = vec.vector3Transform(local.vertices[part.first].p, m);
                const expected = vec.vector3Add(v(node.p.x, node.p.y + p.lift, node.p.z), vec.vector3Scale(trunk_mesh.rim[0], node.r));
                try std.testing.expect(vec.vector3Distance(point, expected) < 0.0001);
            } else if (part.joint == .crown) {
                const limb = trunk_mesh.grow(arena.treeOf(p), recipes).trunk;
                const node = limb.nodes[part.joint.crown].p;
                try std.testing.expectEqual(v(node.x, node.y + p.lift, node.z), vec.vector3Transform(v(0, 0, 0), m));
            }
        }
        try std.testing.expectEqual(local.vertices.len, end);
        try std.testing.expect(worst < 0.0005);
    }
}

test "an object's own look bakes into its cut's band, and a ruin's into its stone alpha" {
    var w = World{};
    defer w.deinit();
    var tree = world_file.Placement{ .kind = .tree, .x = 6, .z = 2, .seed = 99 };
    tree.tailoring.at(.leaves).set.insert(.red);
    var wall = world_file.Placement{ .kind = .wall, .x = 1, .z = 1, .shape = .{ .w = 1.6, .d = 0.44, .top = 2 } };
    wall.tailoring.at(.stone).set.insert(.blue);
    _ = try w.add(tree);
    _ = try w.add(wall);
    var cuts = wardrobe.Cuts{};
    try cuts.sync(w.placements.items);
    var mesh = try Mesh.generate(&w, .{}, &cuts);
    defer mesh.deinit();
    const own_leaves = cuts.fitting(w.placements.items[0]).band(.leaves);
    try std.testing.expect(own_leaves != Part.leaves.band());
    var counts = [2]usize{ 0, 0 };
    for (mesh.trees.vertices) |vertex| {
        const band: wardrobe.Band = @intCast(wardrobe.bandAt(vertex.uv.x));
        try std.testing.expect(band != Part.leaves.band());
        if (band == own_leaves) counts[0] += 1;
        if (band == Part.bark.band()) counts[1] += 1;
    }
    try std.testing.expect(counts[0] > 0 and counts[1] > 0);
    const alpha = cuts.fitting(w.placements.items[1]).solidAlpha(.stone);
    try std.testing.expect(alpha != wardrobe.uncut_alpha);
    for (mesh.ruins.vertices) |vertex| try std.testing.expectEqual(alpha, vertex.c.a);
}

test "specimens tag whole triangles and include every editable part" {
    for (std.enums.values(wardrobe.Model)) |model| {
        const kind = model.generator() orelse continue;
        if (!gen.specimen(kind)) continue;
        const plant = try Specimen.init(kind, .{ .great_twinned_toad = .{ .pose = .lash } });
        defer plant.deinit();
        try std.testing.expectEqual(@as(usize, plant.bounds.count), plant.vertices.len);
        if (plant.shoot) |shoot| {
            try std.testing.expect(shoot.count > 0);
            try std.testing.expect(shoot.first + shoot.count <= plant.bounds.count);
        }
        var found = std.EnumSet(Part).initEmpty();
        var triangles = std.mem.window(Vertex, plant.vertices, 3, 3);
        while (triangles.next()) |tri| {
            try std.testing.expectEqual(@as(usize, 3), tri.len);
            try std.testing.expectEqual(tri[0].uv, tri[1].uv);
            try std.testing.expectEqual(tri[1].uv, tri[2].uv);
            for (model.parts()) |p| {
                if (tri[0].uv.x >= p.texCoord() and tri[0].uv.x <= p.texCoord() + 1) {
                    found.insert(p);
                    break;
                }
            } else return error.UnexpectedSpecimenMaterial;
        }
        try std.testing.expectEqual(model.parts().len, found.count());
    }
}

test "an independently seeded tuft matches the preview stream at the same state" {
    const origin = v(0, arena.floor_y, 0);
    const color = Part.blades.color();
    for ([_]u16{ 0, 59 }) |seed_variation| {
        var placed = Builder{ .recipes = .{ .grass = .{ .tuft = .clumps, .seed_variation = seed_variation } } };
        defer placed.list.deinit(gpa);
        var preview = Builder{ .recipes = placed.recipes };
        defer preview.list.deinit(gpa);
        var shared = Random.DefaultPrng.init(preview_seed);
        for (0..4) |_| {
            var independent = shared;
            tuft(false, &placed, &independent, origin, color);
            tuft(true, &preview, &shared, origin, color);
        }
        try std.testing.expectEqualSlices(Vertex, preview.list.items, placed.list.items);
    }
}

fn sideLimbVertices(recipes: gen.Recipes) usize {
    var b = Builder{ .recipes = recipes };
    defer b.list.deinit(gpa);
    const parts = b.treeParts(specimenTree(true));
    var tip: usize = 0;
    var top: u8 = 0;
    for (parts.constSlice(), 0..) |part, i| switch (part.joint) {
        .crown => |c| if (c > top) {
            top = c;
            tip = i;
        },
        else => {},
    };
    return b.list.items.len - parts.get(tip + 1).first;
}

test "a snag's crown choice leaves its side limbs where they were" {
    const base = try Specimen.init(.snag, .{});
    defer base.deinit();
    const limbs = sideLimbVertices(.{});
    try std.testing.expect(limbs > 0);
    for (std.enums.values(@FieldType(gen.Snag, "crown"))) |crown| {
        const recipes = gen.Recipes{ .snag = .{ .crown = crown } };
        const edited = try Specimen.init(.snag, recipes);
        defer edited.deinit();
        try std.testing.expectEqual(limbs, sideLimbVertices(recipes));
        try std.testing.expectEqualSlices(Vertex, base.vertices[base.vertices.len - limbs ..], edited.vertices[edited.vertices.len - limbs ..]);
    }
}

test "generator rules change model geometry reproducibly" {
    for (std.enums.values(gen.Kind)) |kind| {
        if (!gen.specimen(kind)) continue;
        const initial = gen.Recipes{ .great_twinned_toad = .{ .pose = .lash } };
        const base = try Specimen.init(kind, initial);
        defer base.deinit();
        for (gen.rows(kind), 0..) |_, i| {
            var recipes = initial;
            recipes.step(kind, i, true);
            const edited = try Specimen.init(kind, recipes);
            defer edited.deinit();
            const repeat = try Specimen.init(kind, recipes);
            defer repeat.deinit();
            const changed = base.vertices.len != edited.vertices.len or changed: {
                for (base.vertices, edited.vertices) |a, b| if (!std.meta.eql(a, b)) break :changed true;
                break :changed false;
            };
            try std.testing.expect(changed);
            try std.testing.expectEqualSlices(Vertex, edited.vertices, repeat.vertices);
        }
    }
}
