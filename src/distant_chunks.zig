const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const canvas = @import("canvas.zig");
const chunk_stream = @import("chunk_stream.zig");
const editor = @import("editor.zig");
const editor_roster = @import("editor_roster.zig");
const gen = @import("generation.zig");
const ground_art = @import("ground_art.zig");
const grove = @import("grove.zig");
const jitter = @import("jitter.zig");
const liquids = @import("liquids.zig");
const paper = @import("paper.zig");
const placement = @import("placement.zig");
const terrain_grid = @import("terrain_grid.zig");
const wardrobe = @import("wardrobe.zig");
const Placing = @import("placing.zig").Placing;
const Tag = @import("surface_tags.zig").Tag;
const World = @import("world.zig").World;

const terrain = arena.terrain;
const At = chunk_stream.At;
const Area = chunk_stream.Area;
const Ring = chunk_stream.Ring;
const Kind = placement.Kind;
const Part = wardrobe.Part;
const Point = terrain.Point;
const V = rl.Vector3;
const v = V.init;
const gpa = std.heap.page_allocator;

const patch_cells = 4;
const patches = terrain_grid.chunk_cells / patch_cells;
const patch_side = patch_cells * terrain_grid.cell;
const lip_drop = terrain.relief.highest / 2;
const least_height: f32 = 1;
const refreshed_per_frame = 8;

// Chunks the camera sees beyond the reach of the streamed ones. Null while those cover the whole view.
pub fn ringFor(camera: rl.Camera3D, aspect: f32, far: f32, ground: *const terrain.Ground) ?Ring {
    if (Area.ofFloor(ground.hx, ground.hz).whole()) return null;
    const reach = chunk_stream.viewReach(camera, aspect, far, arena.floor_y + ground.lowest, camera.target);
    if (Ring.follow(null, camera.target, reach).sight >= reach) return null;
    return .{ .pos = camera.target, .sight = reach, .load = reach, .release = reach + chunk_stream.chunk_size };
}

// Each is drawn in full or by the stand-in on its own, since they stream apart.
pub const Layer = enum { ground, water, scenery };

const Sheet = struct { level: f32, kind: terrain.WaterKind };

const Patch = struct {
    y: f32,
    cover: terrain.Cover,
    sheet: ?Sheet,

    // What most of a patch looks like. Null when all of it lies outside the floor.
    fn of(g: *const terrain.Ground, i: usize, j: usize) ?Patch {
        const square = (terrain.Window{ .i0 = i, .i1 = i + patch_cells - 1, .j0 = j, .j1 = j + patch_cells - 1 }).clip(g.floorWindow());
        if (square.isEmpty()) return null;
        var seen: std.BoundedArray(struct { patch: Patch, count: usize }, patch_cells * patch_cells) = .{};
        var cells = square.cells();
        while (cells.next()) |c| {
            const k = g.cells.ref(c);
            const patch = Patch{ .y = k.y, .cover = k.cover, .sheet = if (k.wet) .{ .level = k.water, .kind = k.water_kind } else null };
            for (seen.slice()) |*s| {
                if (!std.meta.eql(s.patch, patch)) continue;
                s.count += 1;
                break;
            } else seen.appendAssumeCapacity(.{ .patch = patch, .count = 1 });
        }
        var most = seen.get(0);
        for (seen.constSlice()[1..]) |s| if (s.count > most.count) {
            most = s;
        };
        return most.patch;
    }
};

fn tagged(tag: Tag) rl.Vector2 {
    return .init(0, tag.value());
}

const Painter = struct {
    list: *std.ArrayListUnmanaged(paper.Vertex),

    fn tri(p: Painter, points: [3]V, color: rl.Color, uv: rl.Vector2) !void {
        try paper.appendTri(p.list, points[0], points[1], points[2], color, uv);
    }

    fn quad(p: Painter, corners: [4]V, toward: V, color: rl.Color, uv: rl.Vector2) !void {
        const face = canvas.faced(corners[0], corners[1], corners[2], corners[3], toward);
        try p.tri(.{ face[0], face[1], face[2] }, color, uv);
        try p.tri(.{ face[0], face[2], face[3] }, color, uv);
    }

    // The shader raises every vertex by the relief. Coarse quads that followed it would part where their corners differ.
    fn flat(p: Painter, g: *const terrain.Ground, corners: [4]V, toward: V, color: rl.Color, uv: rl.Vector2) !void {
        var sunk = corners;
        for (&sunk) |*at| at.y -= g.reliefAt(at.x, at.z);
        try p.quad(sunk, toward, color, uv);
    }
};

const margin = 1;
const Patches = [patches + 2 * margin][patches + 2 * margin]?Patch;

fn patchesOf(g: *const terrain.Ground, at: At) Patches {
    const window = at.window();
    var map: Patches = undefined;
    for (&map, 0..) |*row, j| for (row, 0..) |*patch, i| {
        const near_i = window.i0 + i * patch_cells;
        const near_j = window.j0 + j * patch_cells;
        const inside = near_i >= margin * patch_cells and near_j >= margin * patch_cells and near_i < terrain.side and near_j < terrain.side;
        patch.* = if (inside) .of(g, near_i - margin * patch_cells, near_j - margin * patch_cells) else null;
    };
    return map;
}

fn paintLevel(out: Painter, g: *const terrain.Ground, map: *const Patches, at: At, dyes: ?*const liquids.Liquids) !void {
    const window = at.window();
    for (0..patches) |j| {
        const z0, const z1 = terrain.cellSpan(window.j0 + j * patch_cells, window.j0 + (j + 1) * patch_cells, g.hz);
        var i: usize = 0;
        while (i < patches) {
            const patch = map[j + margin][i + margin];
            const first = i;
            i += 1;
            while (i < patches and std.meta.eql(map[j + margin][i + margin], patch)) i += 1;
            const own = patch orelse continue;
            const x0, const x1 = terrain.cellSpan(window.i0 + first * patch_cells, window.i0 + i * patch_cells, g.hx);
            const level, const color, const tag: Tag = if (dyes) |held| sheet: {
                const sheet = own.sheet orelse continue;
                break :sheet .{ sheet.level, (liquids.Place{ .kind = sheet.kind, .depth = .deep }).chip(held), .plain };
            } else .{ own.y, Part.ofCover(own.cover).color(), .ground };
            const y = arena.floor_y + level;
            try out.flat(g, .{ v(x0, y, z0), v(x0, y, z1), v(x1, y, z1), v(x1, y, z0) }, v(0, 1, 0), color, tagged(tag));
        }
    }
}

const Side = struct {
    neighbor: ?Patch,
    border: bool,
    ends: [2]Point,
    out: Point,

    fn all(g: *const terrain.Ground, map: *const Patches, at: At, n: usize, j: usize) [4]Side {
        const window = at.window();
        const x0, const x1 = terrain.cellSpan(window.i0 + n * patch_cells, window.i0 + (n + 1) * patch_cells, g.hx);
        const z0, const z1 = terrain.cellSpan(window.j0 + j * patch_cells, window.j0 + (j + 1) * patch_cells, g.hz);
        return .{
            .{ .neighbor = map[j + margin][n], .border = n == 0, .ends = .{ .{ x0, z0 }, .{ x0, z1 } }, .out = .{ -1, 0 } },
            .{ .neighbor = map[j + margin][n + 2 * margin], .border = n == patches - 1, .ends = .{ .{ x1, z0 }, .{ x1, z1 } }, .out = .{ 1, 0 } },
            .{ .neighbor = map[j][n + margin], .border = j == 0, .ends = .{ .{ x0, z0 }, .{ x1, z0 } }, .out = .{ 0, -1 } },
            .{ .neighbor = map[j + 2 * margin][n + margin], .border = j == patches - 1, .ends = .{ .{ x0, z1 }, .{ x1, z1 } }, .out = .{ 0, 1 } },
        };
    }
};

fn paintGround(out: Painter, g: *const terrain.Ground, map: *const Patches, at: At) !void {
    try paintLevel(out, g, map, at, null);
    const bottom = ground_art.bottomOf(g);
    for (0..patches) |j| for (0..patches) |n| {
        const own = map[j + margin][n + margin] orelse continue;
        for (Side.all(g, map, at, n, j)) |side| {
            const top = arena.floor_y + own.y;
            const foot = if (side.neighbor) |next| arena.floor_y + next.y else bottom;
            if (foot >= top) continue;
            const low = if (side.neighbor == null) foot else foot - terrain.relief.highest;
            const a, const b = side.ends;
            try out.flat(g, .{ v(a[0], top, a[1]), v(b[0], top, b[1]), v(b[0], low, b[1]), v(a[0], low, a[1]) }, v(side.out[0], 0, side.out[1]), Part.cliff.color(), tagged(.cliff));
        }
    };
}

// Tucked under the neighbors, since detailed ground rises and sinks with the relief and would part from a flat edge.
fn paintLips(out: Painter, g: *const terrain.Ground, map: *const Patches, at: At) !void {
    const floor = Point{ g.hx, g.hz };
    for (0..patches) |j| for (0..patches) |n| {
        const own = map[j + margin][n + margin] orelse continue;
        for (Side.all(g, map, at, n, j)) |side| {
            const next = side.neighbor orelse continue;
            if (!side.border or next.y < own.y) continue;
            const y = arena.floor_y + own.y;
            const a, const b = side.ends;
            const reach = side.out * @as(Point, @splat(patch_side));
            const c = @min(floor, @max(-floor, b + reach));
            const d = @min(floor, @max(-floor, a + reach));
            try out.flat(g, .{ v(a[0], y, a[1]), v(b[0], y, b[1]), v(c[0], y - lip_drop, c[1]), v(d[0], y - lip_drop, d[1]) }, v(0, 1, 0), Part.ofCover(own.cover).color(), tagged(.ground));
        }
    };
}

// Seen through the seams the lips leave open.
fn paintBed(out: Painter, g: *const terrain.Ground) !void {
    const x = g.hx - ground_art.plinth_inset;
    const z = g.hz - ground_art.plinth_inset;
    const y = (ground_art.bottomOf(g) + arena.floor_y + g.lowest) / 2;
    try out.flat(g, .{ v(-x, y, -z), v(-x, y, z), v(x, y, z), v(x, y, -z) }, v(0, 1, 0), .white, tagged(.ground));
}

const Form = struct {
    const storeys = 3;
    const Slab = struct { center: Point = .{ 0, 0 }, half: Point = .{ 0, 0 }, color: rl.Color = .white, band: wardrobe.Band = 0 };

    low: f32 = 0,
    high: f32 = 0,
    slabs: [storeys]Slab = @splat(.{}),

    fn of(kind: Kind, recipes: gen.Recipes) !Form {
        var map = World{ .floor_w = terrain_grid.min_floor, .floor_d = terrain_grid.min_floor };
        defer map.deinit();
        _ = try map.add(.{ .kind = kind, .x = 0, .z = 0, .shape = jitter.defaultShape(kind) });
        var mesh = try grove.Mesh.generate(&map, recipes, &.{});
        defer mesh.deinit();
        var vertices = std.ArrayListUnmanaged(paper.Vertex){};
        defer vertices.deinit(gpa);
        for (mesh.batches()) |batch| try vertices.appendSlice(gpa, batch.vertices);
        return ofVertices(vertices.items);
    }

    fn ofVertices(vertices: []const paper.Vertex) Form {
        if (vertices.len == 0) return .{};
        var form = Form{ .low = std.math.inf(f32), .high = -std.math.inf(f32) };
        for (vertices) |*vertex| {
            form.low = @min(form.low, vertex.p.y);
            form.high = @max(form.high, vertex.p.y);
        }
        var weights: [storeys]Weights = @splat(.{});
        var faces = std.mem.window(paper.Vertex, vertices, 3, 3);
        while (faces.next()) |face| {
            const area = face[1].p.subtract(face[0].p).crossProduct(face[2].p.subtract(face[0].p)).length() / 2;
            const y = (face[0].p.y + face[1].p.y + face[2].p.y) / 3;
            const share = (y - form.low) / @max(form.high - form.low, 0.001);
            weights[@min(storeys - 1, @as(usize, @intFromFloat(share * storeys)))].add(face, area);
        }
        for (&form.slabs, &weights, 0..) |*slab, *weight, n| slab.* = weight.slab() orelse if (n == 0) .{} else form.slabs[n - 1];
        if (weights[0].area == 0) form.slabs[0] = for (&form.slabs, &weights) |slab, *weight| {
            if (weight.area != 0) break slab;
        } else return .{};
        form.low -= arena.floor_y;
        form.high -= arena.floor_y;
        return form;
    }

    const Weights = struct {
        area: f32 = 0,
        sum: Point = .{ 0, 0 },
        squares: Point = .{ 0, 0 },
        color: @Vector(3, f32) = @splat(0),
        bands: std.BoundedArray(struct { band: wardrobe.Band, area: f32 }, 16) = .{},

        fn add(w: *Weights, face: []const paper.Vertex, area: f32) void {
            w.area += area;
            const third = area / 3;
            for (face) |*vertex| {
                const at = Point{ vertex.p.x, vertex.p.z };
                w.sum += at * @as(Point, @splat(third));
                w.squares += at * at * @as(Point, @splat(third));
                w.color += @Vector(3, f32){ @floatFromInt(vertex.c.r), @floatFromInt(vertex.c.g), @floatFromInt(vertex.c.b) } * @as(@Vector(3, f32), @splat(third));
            }
            const band: wardrobe.Band = @intCast(wardrobe.bandAt(face[0].uv.x));
            for (w.bands.slice()) |*known| if (known.band == band) {
                known.area += area;
                return;
            };
            w.bands.append(.{ .band = band, .area = area }) catch {};
        }

        fn slab(w: *const Weights) ?Slab {
            if (w.area == 0) return null;
            const whole: Point = @splat(w.area);
            const center = w.sum / whole;
            const half = @sqrt(@max(Point{ 0, 0 }, (w.squares / whole - center * center) * @as(Point, @splat(3))));
            const color = w.color / @as(@Vector(3, f32), @splat(w.area));
            var most = w.bands.get(0);
            for (w.bands.constSlice()[1..]) |known| if (known.area > most.area) {
                most = known;
            };
            return .{ .center = center, .half = half, .color = .init(@intFromFloat(color[0]), @intFromFloat(color[1]), @intFromFloat(color[2]), 255), .band = most.band };
        }
    };

    fn paint(form: *const Form, out: Painter, seated: placement.Placement) !void {
        const pose = Placing.of(seated);
        const stretch = stretchOf(&seated);
        const height = (form.high - form.low) * stretch.y * pose.scale;
        if (height < least_height) return;
        const crown = 0.5;
        const sample = wardrobe.variationSample(seated.seed);
        var rings: [storeys + 1][4]V = undefined;
        for (&rings, 0..) |*ring, n| {
            const under = form.slabs[n -| 1];
            const over = form.slabs[@min(n, storeys - 1)];
            const narrow: Point = @splat(if (n == storeys) crown else 1);
            const half = (under.half + over.half) * @as(Point, @splat(0.5)) * narrow;
            const center = (under.center + over.center) * @as(Point, @splat(0.5));
            const y = std.math.lerp(form.low, form.high, @as(f32, @floatFromInt(n)) / storeys);
            for (ring, [_]Point{ .{ -1, -1 }, .{ 1, -1 }, .{ 1, 1 }, .{ -1, 1 } }) |*at, corner| {
                const flat = center + half * corner;
                at.* = pose.apply(v(flat[0] * stretch.x, y * stretch.y, flat[1] * stretch.z));
            }
        }
        const axis = rings[storeys][0].add(rings[storeys][2]).scale(0.5);
        for (form.slabs, 0..) |slab, n| for (0..4) |i| {
            const k = (i + 1) % 4;
            const face = [4]V{ rings[n][i], rings[n][k], rings[n + 1][k], rings[n + 1][i] };
            const middle = face[0].add(face[1]).add(face[2]).add(face[3]).scale(0.25);
            try out.quad(face, v(middle.x - axis.x, 0, middle.z - axis.z), slab.color, wardrobe.sampledBandUV(slab.band, sample));
        };
        const top = form.slabs[storeys - 1];
        try out.quad(rings[storeys], v(0, 1, 0), top.color, wardrobe.sampledBandUV(top.band, sample));
    }

    fn stretchOf(p: *const placement.Placement) V {
        const usual = jitter.defaultShape(p.kind);
        return v(ratio(p.shape.w, usual.w), ratio(p.shape.top, usual.top), ratio(p.shape.d, usual.d));
    }

    fn ratio(size: f32, usual: f32) f32 {
        return if (usual > 0 and size > 0) size / usual else 1;
    }
};

const Chunk = struct {
    vertices: std.ArrayListUnmanaged(paper.Vertex) = .{},
    ends: std.EnumArray(Layer, usize) = .initFill(0),
    array: ?paper.VertexArray = null,
    stale: bool = false,

    fn deinit(c: *Chunk) void {
        c.vertices.deinit(gpa);
        if (c.array) |array| array.deinit();
        c.* = .{};
    }

    fn run(c: *const Chunk, layer: Layer) paper.Run {
        const first = if (layer == .ground) 0 else c.ends.get(@enumFromInt(@intFromEnum(layer) - 1));
        return .{ .first = @intCast(first), .count = @intCast(c.ends.get(layer) - first) };
    }

    fn upload(c: *Chunk) !void {
        if (!rl.isWindowReady() or c.vertices.items.len == 0) return;
        c.array = try paper.loadVertexArray(c.vertices.items.ptr, c.vertices.items.len, false);
        c.vertices.clearAndFree(gpa);
    }
};

pub const Distant = struct {
    held: std.AutoArrayHashMapUnmanaged(At, Chunk) = .{},
    shown: std.ArrayListUnmanaged(At) = .{},
    wanted: std.ArrayListUnmanaged(At) = .{},
    forms: std.EnumArray(Kind, ?Form) = .initFill(null),
    look: ?struct { recipes: gen.Recipes, dyes: liquids.Liquids } = null,
    crowd: Crowd = .{},
    bed: Chunk = .{},
    bed_under: ?struct { floor: terrain_grid.Floor, lowest: f32 } = null,
    ground: terrain.Ground.Moment = .{},
    stirred: u64 = 0,
    map: u32 = 0,

    pub fn deinit(d: *Distant) void {
        d.clear();
        d.held.deinit(gpa);
        d.shown.deinit(gpa);
        d.wanted.deinit(gpa);
        d.crowd.deinit();
        d.* = .{};
    }

    fn clear(d: *Distant) void {
        for (d.held.values()) |*chunk| chunk.deinit();
        d.held.clearRetainingCapacity();
        d.shown.clearRetainingCapacity();
        d.bed.deinit();
        d.bed_under = null;
    }

    fn layBed(d: *Distant, g: *const terrain.Ground) !void {
        const under = .{ .floor = g.floor(), .lowest = g.lowest };
        if (d.bed_under) |last| if (std.meta.eql(last.floor, under.floor) and last.lowest == under.lowest) return;
        d.bed.deinit();
        d.bed_under = null;
        try paintBed(.{ .list = &d.bed.vertices }, g);
        d.bed.ends = .initFill(d.bed.vertices.items.len);
        try d.bed.upload();
        d.bed_under = .{ .floor = under.floor, .lowest = under.lowest };
    }

    pub fn update(d: *Distant, e: *editor.Editor, looks: *const wardrobe.Looks, ring: ?Ring, full: anytype) !void {
        d.shown.clearRetainingCapacity();
        const reach = ring orelse return d.clear();
        const g = e.groundNow();
        try e.roster.sync(e);
        d.followLook(looks);
        d.followEdits(e, g);
        try d.layBed(g);
        const area = Area.ofFloor(g.hx, g.hz);
        const spare = Spare(@TypeOf(full)){ .pos = reach.pos, .kept = Ring.follow(null, reach.pos, reach.sight).sight, .full = full };
        var i = d.held.count();
        while (i > 0) {
            i -= 1;
            const at = d.held.keys()[i];
            if (area.index(at) != null and reach.keeps(at) and !spare.has(at)) continue;
            d.held.values()[i].deinit();
            d.held.swapRemoveAt(i);
        }
        try reach.missing(area, Fresh(@TypeOf(spare)){ .held = &d.held, .spare = spare }, &d.wanted, gpa);
        var refreshed: usize = 0;
        var kept: usize = 0;
        for (d.wanted.items) |at| {
            if (d.held.contains(at)) {
                if (refreshed == refreshed_per_frame) continue;
                refreshed += 1;
            }
            d.wanted.items[kept] = at;
            kept += 1;
        }
        d.wanted.shrinkRetainingCapacity(kept);
        if (d.wanted.items.len != 0) try d.crowd.gather(&e.roster);
        for (d.wanted.items) |at| {
            var chunk = try d.build(e, g, at, d.crowd.of(at));
            errdefer chunk.deinit();
            try chunk.upload();
            const slot = try d.held.getOrPut(gpa, at);
            if (slot.found_existing) slot.value_ptr.deinit();
            slot.value_ptr.* = chunk;
        }
        for (d.held.keys()) |at| if (at.distance(reach.pos) <= reach.sight) try d.shown.append(gpa, at);
    }

    fn Spare(comptime Full: type) type {
        return struct {
            pos: V,
            kept: f32,
            full: Full,

            fn has(s: @This(), at: At) bool {
                if (at.distance(s.pos) > s.kept) return false;
                for (std.enums.values(Layer)) |layer| if (!s.full.holds(layer, at)) return false;
                return true;
            }
        };
    }

    fn Fresh(comptime Unneeded: type) type {
        return struct {
            held: *const std.AutoArrayHashMapUnmanaged(At, Chunk),
            spare: Unneeded,

            pub fn has(f: @This(), at: At) bool {
                if (f.spare.has(at)) return true;
                return !(f.held.get(at) orelse return false).stale;
            }
        };
    }

    fn followLook(d: *Distant, looks: *const wardrobe.Looks) void {
        const last = if (d.look) |*held| held else {
            d.look = .{ .recipes = looks.generators, .dyes = looks.liquids };
            return;
        };
        if (!std.meta.eql(last.recipes, looks.generators)) {
            var reshaped = false;
            for (std.enums.values(Kind)) |kind| {
                const form = d.forms.getPtr(kind);
                if (form.* == null) continue;
                const recipe = wardrobe.Model.of(kind).generator() orelse continue;
                if (last.recipes.matches(looks.generators, recipe)) continue;
                form.* = null;
                reshaped = true;
            }
            last.recipes = looks.generators;
            if (reshaped) for (d.held.values()) |*chunk| {
                chunk.stale = true;
            };
        }
        if (!std.meta.eql(last.dyes, looks.liquids)) {
            last.dyes = looks.liquids;
            for (d.held.values()) |*chunk| {
                if (chunk.run(.water).count != 0) chunk.stale = true;
            }
        }
    }

    fn followEdits(d: *Distant, e: *editor.Editor, g: *const terrain.Ground) void {
        defer {
            d.ground = g.tiles.moment();
            d.stirred = e.roster.clock;
        }
        if (d.map != e.map_serial) {
            d.map = e.map_serial;
            d.crowd.clock = null;
            return d.clear();
        }
        if (!g.tiles.continues(d.ground) or (d.bed_under != null and d.bed_under.?.lowest != g.lowest)) {
            d.crowd.clock = null;
            for (d.held.values()) |*chunk| chunk.stale = true;
            return;
        }
        if (g.tiles.clock == d.ground.clock and e.roster.clock == d.stirred) return;
        var changed = g.tiles.changedAround(d.ground.clock);
        changed.setUnion(e.roster.stirredSince(d.stirred));
        for (d.held.keys(), d.held.values()) |at, *chunk| {
            const x, const z = middleOf(at);
            if (changed.isSet(terrain.tileAt(x, z))) chunk.stale = true;
        }
    }

    fn middleOf(at: At) [2]f32 {
        return .{ (@as(f32, @floatFromInt(at.x)) + 0.5) * chunk_stream.chunk_size, (@as(f32, @floatFromInt(at.z)) + 0.5) * chunk_stream.chunk_size };
    }

    const Crowd = struct {
        ends: std.ArrayListUnmanaged(u32) = .{},
        rows: std.ArrayListUnmanaged(u32) = .{},
        clock: ?u64 = null,

        fn deinit(c: *Crowd) void {
            c.ends.deinit(gpa);
            c.rows.deinit(gpa);
        }

        fn gather(c: *Crowd, roster: *const editor_roster.Roster) !void {
            if (c.clock == roster.clock) return;
            c.clock = null;
            try c.ends.resize(gpa, terrain.Ground.TileSet.bit_length + 1);
            @memset(c.ends.items, 0);
            const xs = roster.rows.items(.x);
            const zs = roster.rows.items(.z);
            const kinds = roster.rows.items(.kind);
            for (xs, zs, kinds) |x, z, kind| {
                if (grove.baked(kind)) c.ends.items[terrain.tileAt(x, z) + 1] += 1;
            }
            for (1..c.ends.items.len) |n| c.ends.items[n] += c.ends.items[n - 1];
            try c.rows.resize(gpa, c.ends.items[c.ends.items.len - 1]);
            for (xs, zs, kinds, 0..) |x, z, kind, i| {
                if (!grove.baked(kind)) continue;
                const n = terrain.tileAt(x, z);
                c.rows.items[c.ends.items[n]] = @intCast(i);
                c.ends.items[n] += 1;
            }
            c.clock = roster.clock;
        }

        fn of(c: *const Crowd, at: At) []const u32 {
            const x, const z = middleOf(at);
            const n = terrain.tileAt(x, z);
            return c.rows.items[if (n == 0) 0 else c.ends.items[n - 1]..c.ends.items[n]];
        }
    };

    fn build(d: *Distant, e: *const editor.Editor, g: *const terrain.Ground, at: At, rows: []const u32) !Chunk {
        var chunk = Chunk{};
        errdefer chunk.deinit();
        const out = Painter{ .list = &chunk.vertices };
        const map = patchesOf(g, at);
        try paintGround(out, g, &map, at);
        try paintLips(out, g, &map, at);
        chunk.ends.set(.ground, chunk.vertices.items.len);
        try paintLevel(out, g, &map, at, &d.look.?.dyes);
        chunk.ends.set(.water, chunk.vertices.items.len);
        for (rows) |i| {
            const p = &e.map.placements.items[i];
            const form = try d.formOf(p.kind);
            try form.paint(out, g.seat(p.*));
        }
        chunk.ends.set(.scenery, chunk.vertices.items.len);
        return chunk;
    }

    fn formOf(d: *Distant, kind: Kind) !*const Form {
        const slot = d.forms.getPtr(kind);
        if (slot.* == null) slot.* = try .of(kind, d.look.?.recipes);
        return &slot.*.?;
    }

    // Caller binds the shader and an identity model matrix.
    pub fn draw(d: *const Distant, full: anytype) void {
        for (d.shown.items) |at| {
            const chunk = d.held.getPtr(at).?;
            const array = chunk.array orelse continue;
            for (std.enums.values(Layer)) |layer| {
                if (full.holds(layer, at)) continue;
                const run = chunk.run(layer);
                if (run.count == 0) continue;
                var once = paper.Run.Once{ .run = run };
                array.drawRuns(&once);
            }
        }
        if (d.shown.items.len == 0) return;
        var once = paper.Run.Once{ .run = d.bed.run(.ground) };
        if (d.bed.array) |array| array.drawRuns(&once);
    }
};

const testing = std.testing;

const Nearby = struct {
    reach: f32 = -1,

    pub fn holds(n: Nearby, _: Layer, at: At) bool {
        return at.distance(v(0, 0, 0)) <= n.reach;
    }
};

fn wideEditor(side: f32) !editor.Editor {
    var e = editor.Editor.init(null);
    e.reset(.{ .floor_w = side, .floor_d = side }, "");
    return e;
}

fn settle(d: *Distant, e: *editor.Editor, ring: Ring, full: anytype) !void {
    try settleIn(d, e, &.{}, ring, full);
}

fn settleIn(d: *Distant, e: *editor.Editor, looks: *const wardrobe.Looks, ring: Ring, full: anytype) !void {
    while (true) {
        try d.update(e, looks, ring, full);
        if (d.wanted.items.len == 0) return;
    }
}

fn around(pos: V, reach: f32) Ring {
    return .{ .pos = pos, .sight = reach, .load = reach, .release = reach };
}

test "only a view wider than the streamed scenery asks for stand-ins" {
    const aspect = 16.0 / 9.0;
    for ([_]f32{ 32, 256, 512, 1024 }) |side| {
        var e = try wideEditor(side);
        defer e.deinit();
        try testing.expect(ringFor(e.orbit.camera(), aspect, 1000, e.groundNow()) == null);
        while (e.orbit.dist < editor.Orbit.farthest(e.map.floor())) e.orbit.zoom(-1, e.map.floor());
        const ring = ringFor(e.orbit.camera(), aspect, 1000, e.groundNow());
        try testing.expectEqual(side > chunk_stream.whole_floor, ring != null);
        if (ring) |wide| try testing.expect(wide.sight > Ring.follow(null, wide.pos, wide.sight).sight);
    }
}

test "every chunk in reach is drawn once, in full or as a stand-in, up to the corners of the largest floor" {
    var e = try wideEditor(terrain_grid.max_floor);
    defer e.deinit();
    var d = Distant{};
    defer d.deinit();
    const area = Area.ofFloor(e.map.halfX(), e.map.halfZ());
    const full = Nearby{ .reach = 100 };
    for ([_]V{ v(0, 0, 0), v(-e.map.halfX(), 0, -e.map.halfZ()), v(e.map.halfX(), 0, e.map.halfZ()) }) |pos| {
        const ring = around(pos, 200);
        try settle(&d, &e, ring, full);
        for (0..area.count()) |i| {
            const at = area.chunk(i);
            const shown = for (d.shown.items) |other| {
                if (std.meta.eql(at, other)) break true;
            } else false;
            const near = at.distance(pos) <= ring.sight;
            try testing.expect(if (shown) near else !near or full.holds(.ground, at));
        }
    }
    try d.update(&e, &.{}, null, full);
    try testing.expectEqual(0, d.held.count());
}

test "a stand-in covers its chunk at the ground's heights and never paints black" {
    var e = try wideEditor(512);
    defer e.deinit();
    e.arm(.ground);
    e.brush.level = 2;
    e.brush.radius = 6;
    e.paint(-200, 200, false);
    e.arm(.{ .cover = .sand });
    e.paint(-180, 180, false);
    for (std.enums.values(Kind), 0..) |kind, i| if (grove.baked(kind)) {
        const n: f32 = @floatFromInt(i);
        _ = try e.map.add(.{ .kind = kind, .x = -250 + 7 * @mod(n, 8), .z = 130 + 4 * @floor(n / 8), .shape = jitter.defaultShape(kind) });
    };
    var d = Distant{};
    defer d.deinit();
    try settle(&d, &e, around(v(-200, 0, 200), 20), Nearby{});
    var flat: f32 = 0;
    var highest: f32 = 0;
    for (d.shown.items) |at| {
        const g = e.groundNow();
        var bare = Chunk{};
        defer bare.deinit();
        const map = patchesOf(g, at);
        try paintGround(.{ .list = &bare.vertices }, g, &map, at);
        for (bare.vertices.items) |*vertex| {
            try testing.expect(at.distance(vertex.p) < 0.001);
            highest = @max(highest, vertex.p.y + g.reliefAt(vertex.p.x, vertex.p.z) - arena.floor_y);
        }
        var faces = std.mem.window(paper.Vertex, bare.vertices.items, 3, 3);
        while (faces.next()) |face| {
            flat += face[1].p.subtract(face[0].p).crossProduct(face[2].p.subtract(face[0].p)).y / 2;
            if (face[0].uv.y != Tag.ground.value()) continue;
            const raised = face[0].p.y + g.reliefAt(face[0].p.x, face[0].p.z);
            for (face[1..]) |*vertex| try testing.expectApproxEqAbs(raised, vertex.p.y + g.reliefAt(vertex.p.x, vertex.p.z), 0.001);
        }
        const drawn = d.held.get(at).?.vertices.items;
        try testing.expectEqualSlices(paper.Vertex, bare.vertices.items, drawn[0..bare.vertices.items.len]);
        for (drawn) |*vertex| try testing.expect(@max(vertex.c.r, vertex.c.g, vertex.c.b) > 24);
    }
    try testing.expectApproxEqRel(@as(f32, @floatFromInt(d.shown.items.len)) * chunk_stream.chunk_size * chunk_stream.chunk_size, flat, 0.001);
    try testing.expectApproxEqAbs(2 * terrain.step, highest, 0.001);
}

test "a lip closes the seam to neighbors at the same height for every relief and view" {
    const drop_per_length = @tan(-editor.Orbit.max_pitch);
    try testing.expect(patch_side * drop_per_length >= terrain.relief.highest + lip_drop);
    try testing.expect(lip_drop > 0 and lip_drop / patch_side < drop_per_length);
    var e = try wideEditor(512);
    defer e.deinit();
    const g = e.groundNow();
    const at = At.of(100, 100);
    const map = patchesOf(g, at);
    var list = std.ArrayListUnmanaged(paper.Vertex){};
    defer list.deinit(gpa);
    try paintLips(.{ .list = &list }, g, &map, at);
    var area: f32 = 0;
    var faces = std.mem.window(paper.Vertex, list.items, 3, 3);
    while (faces.next()) |face| {
        area += face[1].p.subtract(face[0].p).crossProduct(face[2].p.subtract(face[0].p)).y / 2;
        for (face) |*vertex| {
            const outside = at.distance(vertex.p);
            const y = vertex.p.y + g.reliefAt(vertex.p.x, vertex.p.z) - arena.floor_y;
            try testing.expectApproxEqAbs(-lip_drop * outside / patch_side, y, 0.001);
        }
    }
    try testing.expectApproxEqRel(4 * chunk_stream.chunk_size * patch_side, area, 0.001);
}

test "a stand-in keeps the widths of its model and leaves out what is too small to see" {
    const tree = try Form.of(.tree, .{});
    try testing.expect(tree.slabs[0].half[0] < tree.slabs[1].half[0] and tree.high > 2 * least_height);
    const wall = try Form.of(.wall, .{});
    const shape = jitter.defaultShape(.wall);
    try testing.expectApproxEqAbs(shape.top, wall.high, 0.4);
    try testing.expectApproxEqAbs(shape.w, wall.slabs[1].half[0], 0.4);
    var list = std.ArrayListUnmanaged(paper.Vertex){};
    defer list.deinit(gpa);
    const grass = try Form.of(.grass, .{});
    try grass.paint(.{ .list = &list }, .{ .kind = .grass, .x = 0, .z = 0 });
    try testing.expectEqual(0, list.items.len);
    try tree.paint(.{ .list = &list }, .{ .kind = .tree, .x = -400, .z = 470, .seed = 29 });
    try testing.expect(list.items.len > 0);
    for (list.items) |*vertex| {
        const band: wardrobe.Band = @intCast(wardrobe.bandAt(vertex.uv.x));
        try testing.expectEqual(wardrobe.sampledBandUV(band, wardrobe.variationSample(29)), vertex.uv);
    }
    list.clearRetainingCapacity();
    try wall.paint(.{ .list = &list }, .{ .kind = .wall, .x = 40, .z = 0, .shape = .{ .w = 2 * shape.w, .d = shape.d, .top = shape.top } });
    var reach: f32 = 0;
    for (list.items) |*vertex| reach = @max(reach, @abs(vertex.p.x - 40));
    try testing.expectApproxEqAbs(2 * shape.w, reach, 0.8);
}

test "the skirt at the floor's edge follows the lowest ground of the map" {
    var e = try wideEditor(512);
    defer e.deinit();
    var d = Distant{};
    defer d.deinit();
    const ring = around(v(-250, 0, 0), 20);
    for ([_]i8{ 0, -2, 0 }) |level| {
        e.arm(.ground);
        e.brush.level = level;
        try e.beginStroke();
        e.paint(100, 100, false);
        try e.endStroke();
        try settle(&d, &e, ring, Nearby{});
        var fresh = Distant{};
        defer fresh.deinit();
        try settle(&fresh, &e, ring, Nearby{});
        try testing.expectEqual(level < 0, e.builtGround().lowest < 0);
        for (fresh.held.keys(), fresh.held.values()) |at, *chunk| try testing.expectEqualSlices(paper.Vertex, chunk.vertices.items, d.held.get(at).?.vertices.items);
    }
}

test "edits redraw the stand-ins they touch and match ones built afresh" {
    var e = try wideEditor(512);
    defer e.deinit();
    var d = Distant{};
    defer d.deinit();
    const edge = -5 * chunk_stream.chunk_size;
    const ring = around(v(edge, 0, edge), 40);
    try settle(&d, &e, ring, Nearby{});
    const Step = enum { raise, lower, smooth, place, move, delete, undo, redo };
    for (std.enums.values(Step)) |step| {
        switch (step) {
            .raise, .lower => {
                e.arm(.ground);
                e.brush.level = if (step == .raise) 3 else -2;
                try e.beginStroke();
                e.paint(edge, edge + if (step == .raise) @as(f32, 0) else 9, false);
                try e.endStroke();
            },
            .smooth => {
                e.arm(.{ .relief = .smooth });
                try e.beginStroke();
                e.paint(edge, edge + 14, false);
                try e.endStroke();
            },
            .place => e.select(try e.place(.{ .kind = .tree, .x = edge + 6, .z = edge - 3 }), false),
            .move => {
                try e.beginGesture();
                e.dragSelection(-12, 0);
                try e.endGesture();
            },
            .delete => try e.deleteSelection(),
            .undo => for (0..4) |_| {
                _ = try e.undo();
            },
            .redo => _ = try e.redo(),
        }
        try settle(&d, &e, ring, Nearby{});
        var stale = false;
        for (d.held.values()) |*chunk| stale = stale or chunk.stale;
        try testing.expect(!stale);
        var fresh = Distant{};
        defer fresh.deinit();
        try settle(&fresh, &e, ring, Nearby{});
        try testing.expectEqual(fresh.held.count(), d.held.count());
        for (fresh.held.keys(), fresh.held.values()) |at, *chunk| try testing.expectEqualSlices(paper.Vertex, chunk.vertices.items, d.held.get(at).?.vertices.items);
    }
}

test "a stand-in's shape answers only to its own kind's recipe" {
    for (std.enums.values(Kind)) |kind| {
        if (!grove.baked(kind)) continue;
        var others = gen.Recipes{};
        for (std.enums.values(gen.Kind)) |recipe| {
            if (wardrobe.Model.of(kind).generator() != recipe) others.step(recipe, 0, true);
        }
        try testing.expectEqual(try Form.of(kind, .{}), try Form.of(kind, others));
    }
}

test "a look change redraws only the stand-ins that show it" {
    var e = try wideEditor(512);
    defer e.deinit();
    const edge = -5 * chunk_stream.chunk_size;
    _ = try e.map.add(.{ .kind = .tree, .x = edge, .z = edge, .shape = jitter.defaultShape(.tree) });
    e.arm(.{ .shallows = .murkwater });
    e.brush.radius = 6;
    e.paint(edge, edge + 9, false);
    var d = Distant{};
    defer d.deinit();
    const ring = around(v(edge, 0, edge), 40);
    var looks = wardrobe.Looks{};
    const Change = enum { none, unseen_recipe, dye, tree_recipe };
    for (std.enums.values(Change)) |change| {
        try settleIn(&d, &e, &looks, ring, Nearby{});
        switch (change) {
            .none => {},
            .unseen_recipe => looks.generators.step(.mother_lantern, 0, true),
            .dye => looks.liquids.murkwater.deep.brightness = 40,
            .tree_recipe => looks.generators.step(.tree, 0, true),
        }
        d.followLook(&looks);
        try testing.expectEqual(change == .tree_recipe, d.forms.get(.tree) == null);
        var wet: usize = 0;
        for (d.held.values()) |*chunk| {
            const watery = chunk.run(.water).count != 0;
            wet += @intFromBool(watery);
            try testing.expectEqual(change == .tree_recipe or (change == .dye and watery), chunk.stale);
        }
        try testing.expect(wet > 0 and wet < d.held.count());
        try settleIn(&d, &e, &looks, ring, Nearby{});
        var fresh = Distant{};
        defer fresh.deinit();
        try settleIn(&fresh, &e, &looks, ring, Nearby{});
        try testing.expectEqual(fresh.held.count(), d.held.count());
        for (fresh.held.keys(), fresh.held.values()) |at, *chunk| try testing.expectEqualSlices(paper.Vertex, chunk.vertices.items, d.held.get(at).?.vertices.items);
    }
}

test "loading another map while zoomed out shows none of the last one" {
    var e = try wideEditor(1024);
    defer e.deinit();
    e.arm(.ground);
    e.brush.level = 2;
    e.brush.radius = 6;
    e.paint(0, 0, false);
    var d = Distant{};
    defer d.deinit();
    const ring = around(v(0, 0, 0), 200);
    try settle(&d, &e, ring, Nearby{});
    try testing.expect(d.held.count() > refreshed_per_frame);
    e.reset(.{ .floor_w = 1024, .floor_d = 1024 }, "");
    try d.update(&e, &.{}, ring, Nearby{});
    var fresh = Distant{};
    defer fresh.deinit();
    try settle(&fresh, &e, ring, Nearby{});
    try testing.expectEqual(fresh.shown.items.len, d.shown.items.len);
    for (d.shown.items) |at| try testing.expectEqualSlices(paper.Vertex, fresh.held.get(at).?.vertices.items, d.held.get(at).?.vertices.items);
}

test "the bed lies under the whole floor and sinks with its lowest ground" {
    var e = try wideEditor(512);
    defer e.deinit();
    var d = Distant{};
    defer d.deinit();
    const ring = around(v(0, 0, 0), 40);
    try settle(&d, &e, ring, Nearby{});
    e.arm(.ground);
    e.brush.level = terrain.min_level;
    try e.beginStroke();
    e.paint(200, 200, false);
    try e.endStroke();
    try settle(&d, &e, ring, Nearby{});
    const g = e.groundNow();
    var area: f32 = 0;
    var faces = std.mem.window(paper.Vertex, d.bed.vertices.items, 3, 3);
    while (faces.next()) |face| {
        area += face[1].p.subtract(face[0].p).crossProduct(face[2].p.subtract(face[0].p)).y / 2;
        for (face) |*vertex| {
            const y = vertex.p.y + g.reliefAt(vertex.p.x, vertex.p.z);
            try testing.expect(y + terrain.relief.highest < arena.floor_y + g.lowest);
            try testing.expect(y - terrain.relief.highest > ground_art.bottomOf(g));
        }
    }
    try testing.expectApproxEqRel(4 * (g.hx - ground_art.plinth_inset) * (g.hz - ground_art.plinth_inset), area, 0.001);
}
