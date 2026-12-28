const std = @import("std");
const placement = @import("placement.zig");
const stone_art = @import("stone_art.zig");
const gpa = std.heap.page_allocator;
const rl = @import("raylib");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const Placing = @import("placing.zig").Placing;
const render_target = @import("render_target.zig");
const scenery = @import("scenery.zig");
const foliage_motion = @import("foliage.zig");
const Flex = foliage_motion.Flex;
const View = @import("scene_view.zig").View;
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
pub const Item = struct {
    center: V,
    radius: f32,
    sway: f32 = 0,
    first: u32,
    count: u32,
    id: u32 = placement.unplaced_id,
    hidden: bool = false,
    footing: ?Footing = null,
    joint: Joint = .whole,
    animated: bool = false,
    cracks: u8 = 0,

    pub fn inView(item: Item, view: View) bool {
        const sway = if (view == .ortho or view == .perspective) item.sway else 0;
        return view.seesRaised(item.center, item.radius + sway);
    }
};
pub const debris_pitch: f32 = 0.033;
pub const debris_bob: f32 = 0.045;
const debris_clearance: f32 = 0.12;
const Joint = union(enum) { whole, segment: u8, graft: u8, crown: u8 };
const max_tree_parts = 3 * trunk_mesh.max_nodes;
const TreeParts = std.BoundedArray(Item, max_tree_parts);
pub const Footing = struct { window: terrain.Window, level: f32, sig: u64 };

pub const Batch = struct {
    vertices: []Vertex = &.{},
    items: []Item = &.{},
    array: ?paper.VertexArray = null,
    max_sway: f32 = 0,

    pub fn take(vertices: *std.ArrayListUnmanaged(Vertex), items: *std.ArrayListUnmanaged(Item)) !Batch {
        const owned = try vertices.toOwnedSlice(gpa);
        errdefer gpa.free(owned);
        var max_sway: f32 = 0;
        for (items.items) |*item| max_sway = @max(max_sway, item.sway);
        return .{ .vertices = owned, .items = try items.toOwnedSlice(gpa), .max_sway = max_sway };
    }

    // Uploads from a buffer that its caller fills again.
    pub fn load(vertices: []const Vertex, items: *std.ArrayListUnmanaged(Item)) !Batch {
        if (vertices.len == 0) return .{};
        const array = try paper.loadVertexArray(vertices.ptr, vertices.len, false);
        errdefer array.deinit();
        var uploaded = std.ArrayListUnmanaged(Vertex){};
        var batch = try take(&uploaded, items);
        batch.array = array;
        return batch;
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

    // Caller binds the shader and matrices.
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
                if (!item.hidden and (Selection == void or r.selection.includes(index)) and item.inView(r.view)) {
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
    kegs: Batch = .{},
    fragile: Batch = .{},
    recipes: gen.Recipes = .{},
    cuts: wardrobe.Cuts,
    world: World,
    ground_serial: u64 = 0,
    ground_matches_world: bool = false,

    pub fn adoptTerrain(m: *Mesh, map: *const World) void {
        m.world.terrain = map.terrain;
        m.ground_matches_world = false;
    }

    const Emit = fn (*Builder, placement.Placement, *const terrain.Ground, usize) anyerror!?Item;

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
            if (comptime kind == .falling) for (1..@max(1, raw.brittle)) |hit| {
                var cracked = raw;
                cracked.brittle -= @intCast(hit);
                var item = (try emit(&b, cracked, ground, b.list.items.len)).?;
                item.cracks = @intCast(hit);
                try items.append(gpa, item);
            };
        }
        if (b.failed) return error.OutOfMemory;
        return Batch.take(&b.list, &items);
    }

    fn anchored(b: *Builder, p: placement.Placement, ground: *const terrain.Ground, first: usize) !Item {
        var item = b.item(first, p.id);
        item.footing = try anchor(b.list.items[first..], ground, p.x, p.z, &b.anchor_rim);
        showWhole(b.list.items[first..], .{ p.x, p.z }, arena.floor_y + ground.rise(p.x, p.z), .foot);
        return item;
    }

    fn ruinItem(b: *Builder, raw: placement.Placement, ground: *const terrain.Ground, first: usize) !?Item {
        const p = ground.seat(raw);
        if (p.kind.scenery()) {
            placeScenery(b, p, .world);
        } else {
            try b.ruin(p);
            if (p.lean != 0 or p.lift != 0) {
                const site = arena.siteOf(p);
                for (b.list.items[first..]) |*vertex| vertex.p = site.pose(vertex.p);
            }
        }
        if (batchOfPlacement(&raw) == .ruins or @import("breakables.zig").fragile(p.kind)) showWhole(b.list.items[first..], .{ p.x, p.z }, arena.floor_y + ground.rise(p.x, p.z), .by_shape);
        return b.item(first, p.id);
    }

    fn treeItem(b: *Builder, raw: placement.Placement, ground: *const terrain.Ground, first: usize) !?Item {
        b.tree(arena.seatedTree(raw, ground));
        return try anchored(b, raw, ground, first);
    }

    fn tuftItem(b: *Builder, raw: placement.Placement, ground: *const terrain.Ground, first: usize) !?Item {
        if (raw.kind.tuft()) placeTuft(b, ground.seat(raw)) else placeScenery(b, ground.seat(raw), .world);
        if (b.list.items.len == first) return null;
        return try anchored(b, raw, ground, first);
    }

    fn floatingItem(b: *Builder, raw: placement.Placement, ground: *const terrain.Ground, first: usize) !?Item {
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
            .ruins, .falling, .kegs, .fragile => ruinItem,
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
        try mesh.generateSelected(ground, selection, false);
    }

    fn generateSelected(mesh: *Mesh, ground: *const terrain.Ground, selection: BatchSet, comptime upload_now: bool) !void {
        try mesh.replaceSelected(ground, mesh.recipes, selection, upload_now);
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

    fn nextPlacement(items: *[]const placement.Placement, comptime kind: ?BatchKind) ?*const placement.Placement {
        for (items.*, 0..) |*p, i| {
            if (if (kind) |k| batchOfPlacement(p) != k else !p.kind.affectsTerrain()) continue;
            items.* = items.*[i + 1 ..];
            return p;
        }
        return null;
    }

    fn samePlacements(m: *const Mesh, next: *const Mesh, comptime kind: ?BatchKind) bool {
        var before: []const placement.Placement = m.world.placements.items;
        var after: []const placement.Placement = next.world.placements.items;
        while (nextPlacement(&before, kind)) |old| {
            const new = nextPlacement(&after, kind) orelse return false;
            if (kind == null and old.kind.cliff() and new.kind.cliff()) {
                if (old.x != new.x or old.z != new.z) return false;
                continue;
            }
            if (kind == null and old.kind == .ladder) {
                if (!old.sameExceptTailoring(new)) return false;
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
        try mesh.generateSelected(ground, .initFull(), true);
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

    // ids must implement contains(u32).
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

    pub fn canReuseWorldBake(m: *Mesh, next: *const Mesh) bool {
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
            if (comptime kind == .falling or kind == .kegs or kind == .fragile) continue;
            const batch = &@field(m, @tagName(kind));
            if (pass == .scene or (kind.shadowPass() == pass and (pass != .moving_shadows or batch.array != null))) {
                list.appendAssumeCapacity(batch);
            }
        }
        if (list.len != 0) drawBatches(shader, view, list.constSlice(), {});
    }

    pub const LoosePose = struct {
        id: u32 = 0,
        transform: ?rl.Matrix = null,
        radius_scale: f32 = 1,
        opacity: f32 = 1,
        rolling: bool = false,
        cracks: u8 = 0,

        pub fn bounds(pose: LoosePose, item: Item, model: rl.Matrix) Item {
            var moved = item;
            moved.center = vec.vector3Transform(item.center, model);
            moved.radius *= pose.radius_scale;
            return moved;
        }
    };
    pub const LoosePass = union(enum) { surface: struct { model: i32, opacity: i32 }, shadow: render_target.ShadowUniforms };

    pub fn drawMovingShadows(m: *const Mesh, shader: rl.Shader, view: View, poses: LoosePoses, uniforms: render_target.ShadowUniforms) void {
        m.draw(shader, view, .moving_shadows);
        m.drawLoose(shader, view, poses, .{ .shadow = uniforms });
    }

    pub const LoosePoses = struct { boulders: []const LoosePose, kegs: []const LoosePose, fragile: []const LoosePose = &.{} };

    pub fn drawLoose(m: *const Mesh, shader: rl.Shader, view: View, poses: LoosePoses, pass: LoosePass) void {
        drawPosed(&m.falling, shader, view, poses.boulders, rl.math.matrixTranslate(0, arena.DropBoulder.height, 0), pass);
        drawPosed(&m.kegs, shader, view, poses.kegs, rl.math.matrixIdentity(), pass);
        drawPosed(&m.fragile, shader, view, poses.fragile, rl.math.matrixIdentity(), pass);
    }

    fn drawPosed(batch: *const Batch, shader: rl.Shader, view: View, poses: []const LoosePose, unposed: rl.Matrix, pass: LoosePass) void {
        const array = batch.array orelse return;
        var runs = LooseRuns{ .items = batch.items, .poses = poses, .view = view, .unposed = unposed, .shadow = pass == .shadow };
        var group = runs.next() orelse return;
        const projection = paper.beginVertexArrays(shader, gl.rlGetTextureIdDefault());
        defer paper.endVertexArrays();
        const transform = paper.ModelUniform.init(shader, projection, if (pass == .surface) pass.surface.model else null);
        defer transform.reset();
        defer switch (pass) {
            .surface => |uniforms| rl.setShaderValue(shader, uniforms.opacity, &@as(f32, 0), .float),
            .shadow => |uniforms| uniforms.put(shader, .opacity, @as(f32, 1)),
        };
        while (true) {
            switch (pass) {
                .surface => |uniforms| rl.setShaderValue(shader, uniforms.opacity, &group.opacity, .float),
                .shadow => |uniforms| uniforms.put(shader, .opacity, group.opacity),
            }
            transform.put(group.model orelse unposed);
            var once = paper.Run.Once{ .run = group.run };
            array.drawRuns(&once);
            group = runs.next() orelse break;
        }
    }

    const LooseRuns = struct {
        const Draw = struct { run: paper.Run, model: ?rl.Matrix, opacity: f32 };

        items: []const Item,
        poses: []const LoosePose,
        view: View,
        unposed: rl.Matrix,
        shadow: bool,
        pending: ?Draw = null,

        fn next(r: *LooseRuns) ?Draw {
            while (r.items.len != 0) {
                const item = &r.items[0];
                r.items = r.items[1..];
                while (r.poses.len != 0 and r.poses[0].id < item.id) r.poses = r.poses[1..];
                const pose = if (r.poses.len != 0 and r.poses[0].id == item.id) r.poses[0] else LoosePose{};
                const faded = r.shadow or pose.rolling;
                if (item.hidden or item.cracks != pose.cracks or (faded and pose.opacity == 0)) continue;
                if (!pose.bounds(item.*, pose.transform orelse r.unposed).inView(r.view)) continue;
                const opacity = if (faded) pose.opacity else 0;
                if (r.pending) |*open| {
                    if (pose.transform == null and open.model == null and open.opacity == opacity and open.run.first + open.run.count == item.first) {
                        open.run.count += item.count;
                        continue;
                    }
                }
                const previous = r.pending;
                r.pending = .{ .run = .{ .first = item.first, .count = item.count }, .opacity = opacity, .model = pose.transform };
                if (previous != null) return previous;
            }
            defer r.pending = null;
            return r.pending;
        }
    };
};

test "loose draws combine adjacent pieces without bridging gaps, transforms or different fades" {
    var items: [9]Item = undefined;
    var poses: [9]Mesh.LoosePose = undefined;
    for (&items, &poses, 0..) |*item, *pose, i| {
        item.* = .{ .center = calc.zero, .radius = 1, .first = @intCast(i * 3), .count = 3, .id = @intCast(i + 1) };
        pose.* = .{ .id = item.id };
    }
    poses[1].opacity = 0.5;
    items[2].hidden = true;
    poses[4].cracks = 1;
    poses[5].transform = rl.math.matrixTranslate(1, 0, 0);
    poses[7].rolling = true;
    poses[7].opacity = 0.25;
    var scene = Mesh.LooseRuns{ .items = &items, .poses = &poses, .view = .all, .unposed = rl.math.matrixIdentity(), .shadow = false };
    var shadow = scene;
    shadow.shadow = true;
    try std.testing.expectEqual(paper.Run{ .first = 0, .count = 6 }, scene.next().?.run);
    try std.testing.expectEqual(paper.Run{ .first = 9, .count = 3 }, scene.next().?.run);
    try std.testing.expect(scene.next().?.model != null);
    try std.testing.expectEqual(paper.Run{ .first = 18, .count = 3 }, scene.next().?.run);
    try std.testing.expectEqual(0.25, scene.next().?.opacity);
    try std.testing.expectEqual(paper.Run{ .first = 24, .count = 3 }, scene.next().?.run);
    try std.testing.expect(scene.next() == null);
    try std.testing.expectEqual(paper.Run{ .first = 0, .count = 3 }, shadow.next().?.run);
    try std.testing.expectEqual(0.5, shadow.next().?.opacity);
}

const BatchKind = enum {
    ruins,
    trees,
    grass,
    floating,
    falling,
    kegs,
    fragile,

    fn sameRecipes(kind: BatchKind, a: gen.Recipes, b: gen.Recipes) bool {
        var recipes = batch_recipes.get(kind).iterator();
        while (recipes.next()) |recipe| if (!a.matches(b, recipe)) return false;
        return true;
    }

    fn shadowPass(kind: BatchKind) ?Mesh.Pass {
        return switch (kind) {
            .ruins, .trees => .static_shadows,
            .floating, .kegs, .fragile => .moving_shadows,
            .grass, .falling => null,
        };
    }
};
const batch_kinds = std.enums.values(BatchKind);
const batch_recipes = blk: {
    @setEvalBranchQuota(2_000);
    var batches = std.EnumArray(BatchKind, std.EnumSet(gen.Kind)).initFill(.initEmpty());
    for (std.enums.values(placement.Kind)) |kind| {
        const batch = batchOf(kind) orelse continue;
        const recipe = wardrobe.Model.of(kind).generator() orelse continue;
        batches.getPtr(batch).insert(recipe);
    }
    break :blk batches;
};
pub const BatchSet = std.EnumSet(BatchKind);

fn batchOf(kind: placement.Kind) ?BatchKind {
    if (kind.floating()) return .floating;
    if (kind == .explosive_barrel) return .kegs;
    if (@import("breakables.zig").fragile(kind)) return .fragile;
    if (kind.debris()) return .ruins;
    return switch (kind.group()) {
        .ruin => .ruins,
        .prop => if (@import("camper.zig").kindOf(kind) == null) .ruins else null,
        .trunk => .trees,
        .tuft, .decor => .grass,
        .fixture, .foe, .landform, .cliff, .bridge, .wildlife, .item, .container, .shrine, .location => null,
    };
}

fn batchOfPlacement(p: *const placement.Placement) ?BatchKind {
    return if (p.isLooseBoulder()) .falling else batchOf(p.kind);
}

pub fn castsShadow(kind: placement.Kind) bool {
    return (batchOf(kind) orelse return false).shadowPass() != null;
}

pub fn drawBatches(shader: rl.Shader, view: ?View, list: []const *const Batch, selection: anytype) void {
    for (list) |batch| {
        if (batch.array != null) break;
    } else return;
    _ = paper.beginVertexArrays(shader, gl.rlGetTextureIdDefault());
    defer paper.endVertexArrays();
    for (list) |batch| {
        if (@TypeOf(selection) == void and view == null) batch.drawAll() else batch.draw(view orelse .all, selection);
    }
}

pub const TreeKind = enum { tree, bush, snag, fungal_snag };

pub fn specimenTree(kind: TreeKind) arena.Tree {
    return arena.treeOf(switch (kind) {
        .tree => .{ .kind = .tree, .x = 0, .z = 0, .scale = 0.7952426, .seed = 13881388324489138260 },
        .bush => .{ .kind = .bush, .x = 0, .z = 0, .seed = 13881388324489138260 },
        .snag => .{ .kind = .snag, .x = 0, .z = 0, .seed = 8785674172304009172 },
        .fungal_snag => .{ .kind = .fungal_snag, .x = 0, .z = 0, .seed = 8785674172304009172 },
    });
}

pub const preview_seed = 42;

pub const Specimen = struct {
    kind: gen.Kind,
    vertices: []Vertex,
    array: ?paper.VertexArray = null,

    recipes: gen.Recipes,
    stool_out: bool,
    shoot: ?Item,
    bounds: Item,

    pub fn init(kind: gen.Kind, recipes: gen.Recipes) !Specimen {
        return initShowing(kind, recipes, false);
    }

    pub fn initShowing(kind: gen.Kind, recipes: gen.Recipes, stool_out: bool) !Specimen {
        var b = Builder{ .recipes = recipes, .stool_out = stool_out };
        errdefer b.list.deinit(gpa);
        switch (kind) {
            inline .tree, .bush, .snag, .fungal_snag => |k| b.tree(specimenTree(@field(TreeKind, @tagName(k)))),
            .grass => {
                var prng = Random.DefaultPrng.init(preview_seed);
                const spots = [_]V{ v(-0.32, 0, 0.08), v(0.12, 0, -0.19), v(0.31, 0, 0.12), v(-0.02, 0, 0.23) };
                for (spots, 0..) |p, i| {
                    const t = @as(f32, @floatFromInt(i)) / (spots.len - 1);
                    b.sample = .{ calc.toByte(t), calc.toByte(1 - t) };
                    tuft(true, &b, &prng, p, Part.blades.color());
                }
            },
            inline else => |k| if (comptime gen.specimen(k))
                placeScenery(&b, .{ .kind = @field(placement.Kind, @tagName(k)), .x = 0, .z = 0, .seed = preview_seed }, .local)
            else
                unreachable,
        }
        if (b.failed) return error.OutOfMemory;
        const bounds = b.close(0);
        return .{ .kind = kind, .recipes = recipes, .stool_out = stool_out, .bounds = bounds, .shoot = b.detail, .vertices = try b.toOwned() };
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

pub const Builder = struct {
    part: Part = .bark,
    bark: Part = .bark,
    leaves: Part = .leaves,
    canopy: gen.Tree = .{},
    recipes: gen.Recipes = .{},
    stool_out: bool = false,
    fitting: wardrobe.Fitting = .{},
    shoot_seed: u64 = 0,
    sample: [2]u8 = wardrobe.neutral_sample,
    leaf_sample: [2]u8 = wardrobe.neutral_sample,
    detail: ?Item = null,
    root: V = v(0, 0, 0),
    list: std.ArrayListUnmanaged(Vertex) = .{},
    anchor_rim: std.ArrayListUnmanaged([2]f32) = .{},
    failed: bool = false,

    fn nextShoot(b: *Builder) Random.DefaultPrng {
        b.shoot_seed +%= calc.seed_mix;
        return Random.DefaultPrng.init(b.shoot_seed);
    }

    pub fn tree(b: *Builder, t: arena.Tree) void {
        const parts = b.treeParts(t);
        const transforms = treeMatrices(t, b.recipes, parts.constSlice());
        for (parts.constSlice(), transforms.constSlice()) |part, matrix| {
            for (b.list.items[part.first..][0..part.count]) |*vertex| {
                vertex.p = vec.vector3Transform(vertex.p, matrix);
            }
        }
        if (b.detail) |d| b.detail = b.span(d.first, d.count);
    }

    pub fn treeParts(b: *Builder, t: arena.Tree) TreeParts {
        const shared = b.recipes;
        b.recipes = shared.with(t.style);
        defer b.recipes = shared;
        const local = arena.Tree{ .x = 0, .z = 0, .scale = 1, .seed = t.seed, .snag = t.snag, .bush = t.bush, .fungal = t.fungal, .style = t.style };
        var growth = trunk_mesh.grow(local, shared);
        b.shoot_seed = growth.seed;
        b.sample = growth.sample;
        b.leaf_sample = growth.leaf_sample;
        b.detail = null;
        b.canopy = b.recipes.canopyOf(t.bush);
        b.bark = if (t.bush) .bush_bark else .bark;
        b.leaves = if (t.bush) .bush_leaves else .leaves;
        const wood: Part = if (t.fungal) .fungal_snag_wood else if (t.snag) .wood else b.bark;
        b.part = wood;
        var parts = TreeParts{};
        drawTrunk(b, &growth.trunk, wood.color(), &parts);
        if (t.snag) snag(b, b.recipes.snagOf(t.fungal), growth.trunk, local.radius(), growth.prng.random(), &parts) else leafy(b, growth.trunk, growth.bearing, growth.prng.random(), &parts);
        if (t.fungal) overgrow(b, .init(growth.trunk, growth.seed, b.recipes.fungal_snag), &parts);
        return parts;
    }

    fn finishPart(b: *const Builder, parts: *TreeParts, first: usize, joint: Joint) void {
        parts.appendAssumeCapacity(.{ .first = @intCast(first), .count = @intCast(b.list.items.len - first), .center = v(0, 0, 0), .radius = 0, .joint = joint });
    }

    fn ruin(b: *Builder, p: placement.Placement) !void {
        const fabric = arena.masonry.Fabric.build(arena.siteOf(p));
        try stone_art.ruin(&fabric, wardrobe.Model.mainPart(p.kind), &b.list, wardrobe.variationSample(p.seed), b.fitting, .world);
    }

    pub fn tri(b: *Builder, p: V, q: V, r: V, c: Color) void {
        const uv = b.fitting.sampledUV(b.part, if (b.part == b.leaves) b.leaf_sample else b.sample);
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
pub const anchor_margin = terrain.cell + vision.cell_size;
// No steeper than the sight circle's own falloff.
pub const anchor_blend = vision.day_radius * vision.falloff_fraction;

pub fn fogSamples(p: V, base: f32) [2][2]f32 {
    const eye = @import("play_camera.zig").offset;
    const drop = p.y - base;
    return .{ .{ p.x, p.z }, .{ p.x - eye.x / eye.y * drop, p.z - eye.z / eye.y * drop } };
}

// Long walls share sight by column. Anything taller than it is wide shares it from its foot.
pub fn showWhole(run: []Vertex, root: [2]f32, base: f32, origin: enum { foot, by_shape }) void {
    const eye = @import("play_camera.zig").offset;
    const slope = std.math.hypot(eye.x, eye.z) / eye.y;
    var height: f32 = 0;
    var spread: f32 = 0;
    var covered: f32 = 0;
    for (run) |vertex| {
        const dx = vertex.p.x - root[0];
        const dz = vertex.p.z - root[1];
        height = @max(height, vertex.p.y - base);
        spread = @max(spread, std.math.hypot(dx, dz));
        covered = @max(covered, slope * (vertex.p.y - base) - (dx * eye.x + dz * eye.z) / (slope * eye.y));
    }
    if (slope * height <= anchor_margin) return;
    const columns = origin == .by_shape and spread > height;
    const reach: f16 = @floatCast(if (columns) slope * height else covered);
    for (run) |*vertex| {
        const at = if (columns) .{ vertex.p.x, vertex.p.z } else root;
        vertex.anchor[0] = at[0];
        vertex.anchor[1] = at[1];
        vertex.negative_reach = -reach;
    }
}

// Blend toward foot fog near level changes to keep cliff lines off plants.
pub fn anchor(run: []Vertex, ground: *const terrain.Ground, x: f32, z: f32, rim: *std.ArrayListUnmanaged([2]f32)) !Footing {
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
    // Cache repeated corners of unindexed triangles.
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

// Sorted Z rows and increasing X limit nearest candidates to q's neighbors per row.
pub fn touchesRim(rim: []const [2]f32, rows: []const usize, q: [2]f32, squared: *f32) bool {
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

fn uniformFooting(ground: *const terrain.Ground, level: f32) bool {
    return ground.lowest >= level - terrain.stride_reach and ground.highest <= level + terrain.stride_reach;
}

pub fn footingSig(ground: *const terrain.Ground, win: terrain.Window, level: f32) u64 {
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

pub fn appendItem(items: *std.ArrayListUnmanaged(Item), list: []const Vertex, first: usize) !void {
    if (itemFrom(list, first)) |item| try items.append(gpa, item);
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
    const bounds = paper.Bounds.ofBox(lo, hi);
    return .{ .center = bounds.center, .radius = bounds.radius, .sway = sway, .first = @intCast(first), .count = @intCast(count) };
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
const fungal_snag = @import("fungal_snag.zig");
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

// Propagate rings to prevent twist between bands.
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

pub fn drawLimb(b: *Builder, l: *const Limb, comptime sides: usize, color: Color, pointed: bool, hold: f32) Flex {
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

// Keep r's draw count fixed for later limbs. Only look varies the lump.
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
        b.part = b.bark;
        tube(b, &stalk, 3, b.bark.color(), true, flex);
        b.part = b.leaves;
    }
    const first = b.list.items.len;
    defer b.bendFrom(first, flex);
    const bottom = v(center.x, center.y - 0.02, center.z);
    b.fanReversed(bottom, &rings[0], shade(color, 0.8));
    b.join(&rings[0], &rings[1], shade(color, 0.94));
    b.join(&rings[1], &rings[2], color);
    b.fan(top, &rings[2], toward(color, Color.white, 0.06));
}

pub fn leafTone(color: Color, warmth: f32) Color {
    return toward(color, if (warmth < 0.5) Color.init(76, 112, 108, 255) else Color.init(185, 159, 78, 255), 0.23 * @abs(2 * warmth - 1));
}

fn pad(comptime build_mesh: bool, b: *Builder, r: Random, flex: Flex, size: f32, leaves: Color) void {
    const at = flex.root;
    const previous = b.part;
    b.part = b.leaves;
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
    const shape = b.canopy.leaf_shape;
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
    const style = b.canopy;
    const size = base_size * switch (style.leaf_size) {
        .small => @as(f32, 0.65),
        .medium => 1,
        .large => 1.45,
    };
    if (style.leaf_shape == .pads and style.arrangement == .tip_cluster and style.fullness == .natural)
        return pad(true, b, r, flex, size, leaves);
    // Preserve later limb seeds across leaf edits.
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
        .tip_cluster, .alternate => 1,
    };
    var stem = Limb{};
    if (!clustered) {
        stem.add(at, base_size * 0.04);
        for (1..nodes + 1) |i| {
            const u = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(nodes));
            stem.add(paper.along(at, axis, u), base_size * std.math.lerp(@as(f32, 0.04), 0.012, u));
        }
        tube(b, &stem, 3, b.bark.color(), false, flex);
    }
    const previous = b.part;
    b.part = b.leaves;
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
    const style = b.canopy;
    const bark = b.bark.color();
    const leaves = b.leaves.color();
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

fn overgrow(b: *Builder, growth: fungal_snag.Growth, parts: *TreeParts) void {
    const segments = growth.trunk.len - 1;
    for (0..segments) |i| {
        const first = b.list.items.len;
        growth.onSegment(b, i);
        if (b.list.items.len != first) b.finishPart(parts, first, .{ .graft = @intCast(i) });
    }
    const first = b.list.items.len;
    growth.onBreak(b);
    if (b.list.items.len != first) b.finishPart(parts, first, .{ .crown = @intCast(segments) });
}

fn snag(b: *Builder, style: gen.Snag, trunk: Limb, radius: f32, r: Random, parts: *TreeParts) void {
    const segments = trunk.len - 1;
    const wood = b.part.color();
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
    // Consume split-crown draws for every style to preserve lower limbs.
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
        if (build_mesh) _ = drawLimb(b, &prong, 4, b.part.color(), true, 0);
    }
}

// About the foot, apply scale, yaw, lean, then lift.
pub fn baked(kind: placement.Kind) bool {
    return batchOf(kind) != null;
}

pub fn floatingAnchor(raw: placement.Placement, seated: placement.Placement, ground: *const terrain.Ground) V {
    const clearance = seated.lift - (raw.lift + ground.rise(raw.x, raw.z));
    const motion = @min(seated.scale, clearance / debris_clearance);
    return if (motion > 0) v(raw.x, raw.z, -motion) else v(0, 0, 0);
}

pub fn localBatch(p: placement.Placement, recipes: gen.Recipes, fitting: wardrobe.Fitting) !Batch {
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
        .ruins, .grass, .floating, .falling, .kegs, .fragile => {
            if (p.kind.ruin()) try b.ruin(local) else if (p.kind.tuft()) placeTuft(&b, local) else placeScenery(&b, local, .local);
            b.finishPart(&parts, 0, .whole);
        },
    }
    const vertices = try b.toOwned();
    errdefer gpa.free(vertices);
    return .{ .vertices = vertices, .items = try gpa.dupe(Item, parts.constSlice()) };
}

const Matrices = std.BoundedArray(rl.Matrix, max_tree_parts);

pub fn liveMatrices(raw: placement.Placement, ground: *const terrain.Ground, recipes: gen.Recipes, parts: []const Item) Matrices {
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
            .graft => |i| graft: {
                const from = limb.nodes[i].p;
                const level = trunk_mesh.Lean{};
                const x, _, const z = level.axes(t.turn, t.scale);
                break :graft affine(v(from.x, from.y + t.lift, from.z), x, vec.vector3Subtract(limb.nodes[i + 1].p, from), z);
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

pub fn matrixOf(p: placement.Placement) rl.Matrix {
    const placing = Placing.of(p);
    const o = placing.apply(v(0, 0, 0));
    const ex, const ey, const ez = placing.lean.axes(placing.turn, placing.scale);
    const t = vec.vector3Subtract(o, vec.vector3Scale(ey, arena.floor_y));
    return affine(t, ex, ey, ez);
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
    // Like masonry, blocking props encode an interior fog point in UVs.
    fog: ?arena.Block,
    supple: bool,

    pub fn outOfMemory(s: ScenerySink) void {
        s.b.failed = true;
    }

    pub fn showsStool(s: ScenerySink) bool {
        return s.b.stool_out;
    }

    pub fn inheritMotion(s: ScenerySink, tri: []const Vertex) void {
        if (s.b.failed or tri[0].arm >= 0) return;
        const items = s.b.list.items;
        const pl = s.placing;
        for (items[items.len - 3 ..], tri) |*vertex, source| {
            vertex.arm = @import("great_twinned_toad.zig").scaledArm(source.arm, pl.scale);
            const axis = foliage_motion.unpackStem(source.stem);
            vertex.stem = foliage_motion.packStem(pl.lean.afterTurn(pl.turn, axis.scale(pl.scale)));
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
            if (s.supple and !s.b.failed) {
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

const Space = enum { world, local };

fn fogOf(p: placement.Placement, space: Space) @FieldType(ScenerySink, "fog") {
    return if (space == .world and scenery.hidesSight(p.kind)) scenery.block(p) else null;
}

fn placeScenery(b: *Builder, p: placement.Placement, space: Space) void {
    b.sample = wardrobe.variationSample(p.seed);
    const sink = ScenerySink{ .b = b, .placing = .of(p), .fog = fogOf(p, space), .supple = foliage_motion.supple(p.kind) };
    if (p.brittle != 0) return scenery.crackedBoulder(p.seed, p.isRound(), scenery.fissuresShown(p.brittle, 0), sink);
    scenery.build(p.kind, p.seed, p.isRound(), b.recipes.with(p.style), sink);
}

pub fn treeArm(p: placement.Placement) !f32 {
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
    placeSceneryPreview(&b, model);
    const vertices = try b.toOwned();
    defer gpa.free(vertices);
    return paper.loadVertexArray(vertices.ptr, vertices.len, false);
}

fn placeSceneryPreview(b: *Builder, model: wardrobe.Model) void {
    const kind = model.sceneryKind() orelse return;
    placeScenery(b, .{ .kind = kind, .x = 0, .z = 0, .yaw = switch (kind) {
        .shipwreck, .plank, .floating_plank, .lying_corpse, .lying_skeleton, .pointing_corpse, .pointing_skeleton => -59,
        else => 0,
    }, .seed = preview_seed }, .local);
}

fn placeTuft(b: *Builder, p: placement.Placement) void {
    var prng = Random.DefaultPrng.init(p.seed);
    b.sample = wardrobe.variationSample(p.seed);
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

pub fn tuft(comptime shared_stream: bool, b: *Builder, layout_rng: *Random.DefaultPrng, at: V, color: Color) void {
    const style = b.recipes.grass;
    if (std.meta.eql(style, gen.Grass{})) return grassBlades(true, b, layout_rng.random(), at, color, style);
    var variant = layout_rng.*;
    // Keep later preview tufts on the default random stream.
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
