const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const List = @import("list.zig").List;
const camp = @import("camp.zig");
const gen = @import("generation.zig");
const luido = @import("luido.zig");
const paper = @import("paper.zig");
const placement = @import("placement.zig");
const scenery = @import("scenery.zig");
const wardrobe = @import("wardrobe.zig");
const wolf = @import("wolf.zig");
const wunda = @import("wunda.zig");
const Placing = @import("placing.zig").Placing;
const V = rl.Vector3;

pub const Kind = enum { luido, wunda, wolf };

pub fn kindOf(kind: placement.Kind) ?Kind {
    return placement.sameTag(Kind, kind);
}

const Life = union(Kind) { luido: luido.Life, wunda, wolf: wolf.Life };
const Body = union(Kind) { luido: luido.Pose, wunda: wunda.Pose, wolf: wolf.Pose };

pub const Camper = struct {
    placing: Placing,
    style: ?gen.Style,
    seed: u64,
    fitting: wardrobe.Fitting,
    phase: f32,
    life: Life,

    pub fn spawn(p: placement.Placement, fitting: wardrobe.Fitting) Camper {
        var luck = p.prng();
        const phase = calc.between(luck.random(), 0, 60);
        return .{
            .placing = .of(p),
            .style = p.style,
            .seed = p.seed,
            .fitting = fitting,
            .phase = phase,
            .life = switch (kindOf(p.kind).?) {
                .luido => .{ .luido = .init(luck) },
                .wunda => .wunda,
                .wolf => .{ .wolf = .init(luck) },
            },
        };
    }

    pub fn update(c: *Camper, night: bool, dt: f32) void {
        switch (c.life) {
            .wunda => {},
            inline else => |*life| life.update(night, dt),
        }
    }

    pub fn pose(c: *const Camper, time: f32) Pose {
        var p = Pose{
            .pos = c.placing.apply(calc.zero),
            .scale = c.placing.scale,
            .placing = c.placing,
            .style = c.style,
            .seed = c.seed,
            .fitting = c.fitting,
            .life = c.life,
            .clock = time + c.phase,
            .body = undefined,
        };
        p.wear(.{});
        return p;
    }
};

pub const Pose = struct {
    pos: V,
    scale: f32,
    placing: Placing,
    style: ?gen.Style,
    seed: u64,
    fitting: wardrobe.Fitting = .{},
    life: Life,
    clock: f32,
    body: Body,
    shadow_opacity: f32 = 1,

    pub fn wear(p: *Pose, recipes: gen.Recipes) void {
        p.body = p.dressed(recipes);
    }

    fn dressed(p: *const Pose, recipes: gen.Recipes) Body {
        const worn = recipes.with(p.style);
        return switch (p.life) {
            .luido => |life| .{ .luido = luido.Pose.of(worn.luido, camp.saltOf(p.seed, worn.luido)).live(life, p.clock) },
            .wunda => .{ .wunda = blk: {
                var stand = wunda.Pose.of(worn.wunda, camp.saltOf(p.seed, worn.wunda));
                stand.clock = p.clock;
                break :blk stand;
            } },
            .wolf => |life| .{ .wolf = wolf.Pose.of(worn.wolf, camp.saltOf(p.seed, worn.wolf)).live(life, p.clock) },
        };
    }

    fn append(p: *const Pose, mesh: *paper.Mesh, still: bool) void {
        const Scratch = struct {
            threadlocal var body: paper.Mesh = .{};
        };
        const own = &Scratch.body;
        switch (p.body) {
            inline else => |body| (if (still) @TypeOf(body).of(body.recipe, body.seed) else body).dressIn(own, p.fitting),
        }
        mesh.appendVertices(own.vertices.items);
        mesh.out_of_memory = mesh.out_of_memory or own.out_of_memory;
    }

    fn sameLayout(a: *const Pose, b: *const Pose) bool {
        if (std.meta.activeTag(a.body) != b.body or !std.meta.eql(a.fitting, b.fitting)) return false;
        return switch (a.body) {
            inline else => |body, tag| std.meta.eql(body.recipe, @field(b.body, @tagName(tag)).recipe) and body.seed == @field(b.body, @tagName(tag)).seed,
        };
    }
};

fn sameLayouts(a: []const ?Pose, b: []const ?Pose) bool {
    for (a, b) |*left, *right| {
        if ((left.* == null) != (right.* == null)) return false;
        if (left.*) |*pose| if (!pose.sameLayout(&right.*.?)) return false;
    }
    return true;
}

pub fn dressMaterials(vertices: []paper.Vertex, seed: u64, shadow_opacity: f32) void {
    const sample = wardrobe.variationSample(seed);
    for (vertices) |*vertex| {
        const band: wardrobe.Band = @intCast(wardrobe.bandAt(vertex.uv.x));
        vertex.anchor = .{ vertex.uv.x - wardrobe.bandOffset(band), vertex.uv.y, paper.material_anchor_offset + shadow_opacity };
        vertex.uv = wardrobe.sampledBandUV(band, sample);
    }
}

pub fn appendAll(poses: []const ?Pose, prior: ?[]const ?Pose, mesh: *paper.Mesh) void {
    var ends = List(usize){};
    defer ends.deinit();
    for (poses) |*optional| if (optional.*) |*pose| {
        pose.append(mesh, false);
        ends.add(mesh.vertices.items.len);
    };
    const key = paper.Mesh.LayoutKey{ .shape = .campers };
    if (prior == null or !sameLayouts(prior.?, poses) or !mesh.drapeCached(key)) {
        const rest = paper.restLayout();
        for (poses) |*optional| if (optional.*) |*pose| pose.append(rest, true);
        mesh.cacheDrape(key);
    }
    if (mesh.out_of_memory) return;
    var start: usize = 0;
    var shown: usize = 0;
    for (poses) |*optional| if (optional.*) |*pose| {
        const vertices = mesh.vertices.items[start..ends.get(shown)];
        for (vertices) |*vertex| vertex.p = pose.placing.apply(vertex.p);
        dressMaterials(vertices, pose.seed, pose.shadow_opacity);
        start = ends.get(shown);
        shown += 1;
    };
}

test "a camper's materials stay put on its body through every posture" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var first: std.ArrayListUnmanaged(paper.Vertex) = .{};
    defer first.deinit(std.testing.allocator);
    var campers: [3]Camper = undefined;
    for (&campers, [_]placement.Kind{ .luido, .wunda, .wolf }, 0..) |*c, kind, i| {
        c.* = .spawn(.{ .kind = kind, .x = @floatFromInt(4 * i), .z = 1, .yaw = 50, .scale = 1.2, .seed = (i + 1) * 0x214300 }, .{});
    }
    var prior: ?[3]?Pose = null;
    for (0..160) |i| {
        var poses: [3]?Pose = undefined;
        for (&campers, &poses) |*c, *pose| {
            c.update(i >= 20 and i < 100, 0.5);
            pose.* = c.pose(@as(f32, @floatFromInt(i)) * 0.5);
            pose.*.?.shadow_opacity = 0.5;
        }
        appendAll(&poses, if (prior) |*last| last else null, mesh.start());
        prior = poses;
        try std.testing.expect(!mesh.out_of_memory);
        if (i == 0) {
            for (mesh.vertices.items, mesh.rest_uvs.items) |vertex, rest| {
                const part = wardrobe.partAt(rest.x).?;
                const kind = kindOf(wardrobe.part_models.get(part).sceneryKind().?).?;
                const sample = wardrobe.variationSample(campers[@intFromEnum(kind)].seed);
                try std.testing.expectEqual((wardrobe.Fitting{}).sampledUV(part, sample), vertex.uv);
                try std.testing.expectEqual([3]f32{ rest.x - part.texCoord(), rest.y, paper.material_anchor_offset + 0.5 }, vertex.anchor);
            }
            try first.appendSlice(std.testing.allocator, mesh.vertices.items);
        }
        try std.testing.expectEqual(first.items.len, mesh.vertices.items.len);
        for (first.items, mesh.vertices.items) |was, now| {
            try std.testing.expectEqual(was.anchor, now.anchor);
            try std.testing.expectEqual(was.uv, now.uv);
            try std.testing.expectEqual(was.c, now.c);
        }
    }
}

test "a camper stays within the space its placement claims while it sits or lies down" {
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    for ([_]placement.Kind{ .luido, .wunda, .wolf }) |kind| {
        const p = placement.Placement{ .kind = kind, .x = 0, .z = 0, .seed = 5 };
        const size = scenery.extents(kind);
        var c = Camper.spawn(p, .{});
        for (0..400) |i| {
            c.update(i > 60, 0.25);
            const poses = [_]?Pose{c.pose(@as(f32, @floatFromInt(i)) * 0.25)};
            appendAll(&poses, null, mesh.start());
            for (mesh.vertices.items) |vertex| {
                errdefer std.debug.print("{s} at {d}: {d:.2} {d:.2} {d:.2}\n", .{ @tagName(kind), i, vertex.p.x, vertex.p.y, vertex.p.z });
                try std.testing.expect(vertex.p.y < size.height + 0.05 and calc.lengthXZ(vertex.p) < 2 * size.reach);
            }
        }
    }
}
