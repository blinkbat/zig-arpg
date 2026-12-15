const std = @import("std");
const rl = @import("raylib");
const game = @import("game.zig");
const arena = @import("arena.zig");
const calc = @import("calc.zig");
const hero_model = @import("hero.zig");
const bow = @import("bow.zig");
const paper = @import("paper.zig");
const render_target = @import("render_target.zig");
const workers = @import("workers.zig");
const frame_watch = @import("frame_watch.zig");
const pib = @import("pib.zig");
const slime = @import("slime.zig");
const bloat_model = @import("bloat.zig");
const golem = @import("golem.zig");
const spitter = @import("spine_spitter.zig");
const centipede = @import("twinned_centipede.zig");
const melee = @import("melee.zig");
const Stroke = melee.Stroke;
const wardrobe = @import("wardrobe.zig");
const Part = wardrobe.Part;
const V = game.V;
const v = game.v;
const Color = rl.Color;
const particleColor = @import("fx.zig").particleColor;
const tau: f32 = std.math.tau;
const canvas = @import("canvas.zig");
const rgb = canvas.rgb;
const height = canvas.height;
const pen = canvas.pen;
const tri = canvas.tri;
const texCoord = canvas.texCoord;
const quad = canvas.quad;
const tint = paper.tint;
const f = @import("masonry.zig").number;
fn ring(c: V, radius: f32, angle: f32) V {
    return v(c.x + @cos(angle) * radius, c.y, c.z + @sin(angle) * radius);
}

pub const LampFace = struct {
    origin: V,
    direction: V,
    near: f32,
    far: f32,

    pub fn sees(face: LampFace, center: V, radius: f32) bool {
        const delta = rl.math.vector3Subtract(center, face.origin);
        const depth = rl.math.vector3DotProduct(delta, face.direction);
        if (depth + radius < face.near or depth - radius > face.far) return false;
        const side = rl.math.vector3Subtract(delta, rl.math.vector3Scale(face.direction, depth));
        return @max(@abs(side.x), @abs(side.y), @abs(side.z)) <= depth + std.math.sqrt2 * radius;
    }
};

pub fn variationSample(seed: u64) [2]u8 {
    return .{ @truncate(seed >> 8), @truncate(seed >> 16) };
}

// Negative U tags stone. Keep its fog sample one cell inside the masonry face.
// The fraction carries the fog point; whole steps carry the ruin's variation sample. The surface shader unpacks it.
pub const stone_uv_step: f32 = 2;
const fog = @import("vision.zig");

pub fn stoneFogInset(box: arena.Block) rl.Vector2 {
    return .init(@max(0, box.w - fog.cell_size), @max(0, box.d - fog.cell_size));
}

// A stone UV moves the fog texture's origin by twice `fog.uv_origin` to keep U negative.
pub fn stoneUV(x: f32, z: f32, box: arena.Block, sample: [2]u8) rl.Vector2 {
    const inset = stoneFogInset(box);
    const l = box.local(x, z);
    const at = box.world(std.math.clamp(l.x, -inset.x, inset.x), std.math.clamp(l.y, -inset.y, inset.y));
    const steps_u: f32 = @floatFromInt(@as(u16, sample[0]) + 1);
    const steps_v: f32 = @floatFromInt(sample[1]);
    return rl.Vector2.init(at.x / fog.span - fog.uv_origin - stone_uv_step * steps_u, at.y / fog.span + fog.uv_origin + stone_uv_step * steps_v);
}

// `stone_uv_glsl` is the shader's copy of this decoder.
fn unpackStone(uv: rl.Vector2) struct { fog: rl.Vector2, variant: [2]f32 } {
    const variant = [2]f32{ @floor((-uv.x - stone_uv_step + 0.5) / stone_uv_step), @floor((uv.y + 0.5) / stone_uv_step) };
    return .{ .fog = .init(uv.x + stone_uv_step * (variant[0] + 1), uv.y - stone_uv_step * variant[1]), .variant = variant };
}

pub const stone_uv_glsl = std.fmt.comptimePrint(
    \\const float stoneStep = {d}, visionOrigin = {d};
    \\bool stoneTagged(vec2 uv) {{ return uv.x < 0.0; }}
    \\vec2 stoneVariant(vec2 uv) {{ return floor((vec2(-uv.x - stoneStep, uv.y) + 0.5) / stoneStep); }}
    \\vec2 stoneFog(vec2 uv, vec2 variant) {{ return vec2(uv.x + stoneStep * (variant.x + 1.0), uv.y - stoneStep * variant.y); }}
    \\vec2 stoneMapUV(vec2 fog) {{ return vec2(fog.x + 2.0 * visionOrigin, fog.y); }}
    \\vec2 stoneSampleOf(vec2 variant) {{ return variant / {d:.1}; }}
    \\
, .{ stone_uv_step, fog.uv_origin, @as(f32, std.math.maxInt(u8)) });

test "a stone's fog point and variation sample pack into one UV and unpack as the shader does" {
    for ([_]f32{ -35, -31, 31, 35 }) |x| {
        const box = arena.Block{ .x = x, .z = -x, .w = 0.5, .d = 0.5, .top = 2 };
        for ([_][2]u8{ .{ 0, 0 }, .{ 255, 255 }, .{ 17, 200 } }) |sample| {
            const uv = stoneUV(x, -x, box, sample);
            try std.testing.expect(uv.x < 0);
            const unpacked = unpackStone(uv);
            try std.testing.expectEqual([2]f32{ @floatFromInt(sample[0]), @floatFromInt(sample[1]) }, unpacked.variant);
            try std.testing.expectEqual(wardrobe.unit(sample[0]), unpacked.variant[0] / std.math.maxInt(u8));
            try std.testing.expectApproxEqAbs(x / fog.span - fog.uv_origin, unpacked.fog.x, 0.0002);
            try std.testing.expectApproxEqAbs(-x / fog.span + fog.uv_origin, unpacked.fog.y, 0.0002);
        }
    }
}

const gate_stone = 0x979d95;
const box_corners = [_][3]f32{ .{ -1, -1, -1 }, .{ 1, -1, -1 }, .{ 1, 1, -1 }, .{ -1, 1, -1 }, .{ -1, -1, 1 }, .{ 1, -1, 1 }, .{ 1, 1, 1 }, .{ -1, 1, 1 } };
const box_faces = [_][4]usize{ .{ 0, 3, 2, 1 }, .{ 4, 5, 6, 7 }, .{ 0, 4, 7, 3 }, .{ 1, 2, 6, 5 }, .{ 3, 7, 6, 2 }, .{ 0, 1, 5, 4 } };
// Each face as the two triangles rlgl splits a quad into.
const face_triangles = [_]usize{ 0, 1, 2, 0, 2, 3 };
const block_vertices = box_faces.len * face_triangles.len;

fn gateBlockVertices(box: arena.Block, sample: [2]u8, fitting: wardrobe.Fitting) [block_vertices]StoneVertex {
    const half_y = (box.top - box.bottom) * 0.5;
    const mid_y = box.bottom + half_y;
    var out: [block_vertices]StoneVertex = undefined;
    var n: usize = 0;
    for (box_faces) |indices| for (face_triangles) |k| {
        const sign = box_corners[indices[k]];
        const corner = box.world(sign[0] * box.w, sign[2] * box.d);
        out[n] = solidVertex(v(corner.x, mid_y + sign[1] * half_y, corner.y), rgb(gate_stone), box, sample, fitting, .stone);
        n += 1;
    };
    return out;
}

fn gateBlock(face: ?LampFace, box: arena.Block, sample: [2]u8, fitting: wardrobe.Fitting) void {
    const half_y = (box.top - box.bottom) * 0.5;
    if (face) |view| if (!view.sees(height(v(box.x, 0, box.z), box.bottom + half_y), rl.math.vector3Length(v(box.w, half_y, box.d)))) return;
    rl.gl.rlBegin(rl.gl.rl_triangles);
    for (gateBlockVertices(box, sample, fitting)) |vertex| {
        rl.gl.rlColor4ub(vertex.c.r, vertex.c.g, vertex.c.b, vertex.c.a);
        rl.gl.rlTexCoord2f(vertex.uv.x, vertex.uv.y);
        rl.gl.rlVertex3f(vertex.p.x, vertex.p.y, vertex.p.z);
    }
    rl.gl.rlTexCoord2f(0, 0);
    rl.gl.rlEnd();
}

fn gate(face: ?LampFace, at: arena.Gate) void {
    if (at.iron) return;
    for (at.frame().constSlice()) |box| gateBlock(face, box, variationSample(at.seed), at.fitting);
}

fn brazierIn(face: ?LampFace, bowl: arena.Brazier, sample: [2]u8) void {
    if (bowl.kind != .brazier) {
        torchIn(face, bowl, sample);
        return;
    }
    const lip = arena.brazier_lip_y;
    if (face) |view| {
        const half = (lip - arena.floor_y) * 0.5;
        const radius = @max(arena.brazier_base_radius, arena.brazier_radius);
        if (!view.sees(bowl.world(v(0, arena.floor_y + half, 0)), bowl.scale * @sqrt(radius * radius + half * half))) return;
    }
    const uv = bowl.fitting.sampledUV(.bowl, sample);
    texCoord(uv.x, uv.y);
    const iron = Part.bowl.color();
    for (0..3) |i| {
        const a = tau * f(i) / 3.0 + 0.3;
        const foot = posedRing(5, bowl, ring(v(0, arena.floor_y, 0), arena.brazier_base_radius - 0.04, a), 0.04);
        const knee = posedRing(5, bowl, ring(v(0, 0.09, 0), arena.brazier_base_radius - 0.057, a), 0.030);
        const shoulder = posedRing(5, bowl, ring(v(0, lip - 0.16, 0), 0.19, a), 0.042);
        paper.strip(pen, &foot, &knee, null, tint(iron, 0.78));
        paper.strip(pen, &knee, &shoulder, null, tint(iron, 0.86));
    }
    const profile = [_][3]f32{
        .{ -0.24, 0.14, 0.65 },                  .{ -0.19, 0.24, 0.76 },             .{ -0.07, 0.39, 0.8 },
        .{ -0.055, arena.brazier_radius, 0.96 }, .{ 0, arena.brazier_radius, 1.05 }, .{ -0.008, 0.41, 0.88 },
        .{ -0.13, 0.26, 0.46 },
    };
    var low = posedRing(arena.brazier_sides, bowl, v(0, lip + profile[0][0], 0), profile[0][1]);
    for (profile[1..], 1..) |band, i| {
        const high = posedRing(arena.brazier_sides, bowl, v(0, lip + band[0], 0), band[1]);
        const cap = if (i == profile.len - 1) bowl.world(v(0, lip - 0.14, 0)) else null;
        paper.strip(pen, &low, &high, cap, tint(iron, band[2]));
        low = high;
    }
    texCoord(0, 0);
}

fn posedRing(comptime sides: usize, bowl: arena.Brazier, center: V, radius: f32) [sides]V {
    var points = paper.ring(sides, center, radius, radius);
    for (&points) |*p| p.* = bowl.world(p.*);
    return points;
}

fn torchIn(face: ?LampFace, torch: arena.Brazier, sample: [2]u8) void {
    const head = torch.torchHead();
    const wall = torch.kind == .wall_torch;
    const foot = torch.torchFoot();
    if (face) |view| if (!view.sees(torch.world(rl.math.vector3Lerp(foot, head, 0.5)), 0.8 * torch.scale)) return;
    const lower = posedRing(6, torch, foot, 0.038);
    const neck = posedRing(6, torch, height(head, head.y - 0.16), 0.055);
    texCoord(0, 0);
    paper.strip(pen, &lower, &neck, null, rgb(0x604231));
    const uv = torch.fitting.sampledUV(.bowl, sample);
    texCoord(uv.x, uv.y);
    const cup = posedRing(6, torch, head, 0.105);
    paper.strip(pen, &neck, &cup, null, Part.bowl.color());
    if (wall) {
        const mount = arena.Brazier.wall_plate_height;
        const back = torch.world(v(0, mount, 0.015));
        const plate = paper.section(8, back, torch.axis_x, torch.axis_y, 0.105 * torch.scale, 0.14 * torch.scale);
        paper.fan(pen, torch.world(v(0, mount, 0.05)), &plate, Part.bowl.color());
        const axis = torch.axis_z;
        const arm = paper.section(5, back, torch.axis_x, torch.axis_y, 0.032 * torch.scale, 0.032 * torch.scale);
        var end = arm;
        for (&end) |*p| p.* = paper.along(p.*, axis, 0.245 * torch.scale);
        paper.strip(pen, &arm, &end, null, Part.bowl.color());
    }
    texCoord(0, 0);
    const wick = posedRing(6, torch, height(head, head.y + 0.027), 0.081);
    paper.strip(pen, &cup, &wick, torch.world(height(head, head.y + 0.035)), rgb(0x503026));
}

fn gateway(face: ?LampFace, scene: Props) void {
    for (scene.gates) |at| gate(face, at);
    for (scene.braziers) |b| brazierIn(face, b, variationSample(b.seed));
}

// Gates and fires as one batch with an item per fixture, rebaked whenever the props they come from differ.
const GatewayMesh = struct {
    gates: []arena.Gate = &.{},
    braziers: []arena.Brazier = &.{},
    batch: grove_mesh.Batch = .{},
    baked: bool = false,

    fn holds(m: *const GatewayMesh, scene: Props) bool {
        return m.baked and sameFixtures(arena.Gate, m.gates, scene.gates) and sameFixtures(arena.Brazier, m.braziers, scene.braziers);
    }

    fn release(m: *GatewayMesh) void {
        const gpa = std.heap.page_allocator;
        m.batch.deinit();
        gpa.free(m.gates);
        gpa.free(m.braziers);
        m.* = .{};
    }

    fn bake(scene: Props) !GatewayMesh {
        const gpa = std.heap.page_allocator;
        var list = std.ArrayListUnmanaged(StoneVertex){};
        defer list.deinit(gpa);
        var items = std.ArrayListUnmanaged(grove_mesh.Item){};
        defer items.deinit(gpa);
        try canvas.record(&list, emitFixtures, .{ scene.gates, scene.braziers, &list, &items });
        var next = GatewayMesh{ .baked = true };
        errdefer next.release();
        next.gates = try gpa.dupe(arena.Gate, scene.gates);
        next.braziers = try gpa.dupe(arena.Brazier, scene.braziers);
        next.batch = try grove_mesh.Batch.take(&list, &items);
        try next.batch.upload();
        return next;
    }
};

fn emitFixtures(gates: []const arena.Gate, braziers: []const arena.Brazier, list: *std.ArrayListUnmanaged(StoneVertex), items: *std.ArrayListUnmanaged(grove_mesh.Item)) !void {
    const gpa = std.heap.page_allocator;
    for (gates) |at| {
        if (at.iron) continue;
        const first = list.items.len;
        for (at.frame().constSlice()) |box| try list.appendSlice(gpa, &gateBlockVertices(box, variationSample(at.seed), at.fitting));
        try items.append(gpa, grove_mesh.itemFrom(list.items, first).?);
    }
    for (braziers) |b| {
        const first = list.items.len;
        brazierIn(null, b, variationSample(b.seed));
        if (grove_mesh.itemFrom(list.items, first)) |item| try items.append(gpa, item);
    }
}

fn sameFixtures(comptime T: type, held: []const T, now: []const T) bool {
    if (held.len != now.len) return false;
    for (held, now) |a, b| if (!std.meta.eql(a, b)) return false;
    return true;
}

var gateway_mesh: GatewayMesh = .{};

pub fn releaseGateway() void {
    gateway_mesh.release();
}

fn bakedGateway(scene: Props) ?*const grove_mesh.Batch {
    var gateways: std.BoundedArray(arena.Gate, arena.max_drawn_gates) = .{};
    for (scene.gates) |at| if (!at.iron) gateways.appendAssumeCapacity(at);
    var stone_scene = scene;
    stone_scene.gates = gateways.constSlice();
    if (!gateway_mesh.holds(stone_scene)) {
        const next = GatewayMesh.bake(stone_scene) catch return null;
        gateway_mesh.release();
        gateway_mesh = next;
    }
    return &gateway_mesh.batch;
}

fn drawGateway(view: grove_mesh.View, shader: rl.Shader, scene: Props) void {
    if (bakedGateway(scene)) |batch| return grove_mesh.drawBatches(shader, view, &.{batch}, {});
    gateway(switch (view) {
        .lamp => |face| face,
        .all, .ortho => null,
    }, scene);
}

test "a baked gateway holds exactly the vertices each fixture draws, one item per fixture" {
    const gates = [_]arena.Gate{.{ .x = 2, .z = -4, .y = 0.5, .seed = 991 }};
    const braziers = [_]arena.Brazier{
        arena.brazierOf(.{ .kind = .brazier, .x = 3, .z = -1, .scale = 1.4, .yaw = 30, .lean = 12, .lean_dir = 70, .seed = 5 }),
        arena.brazierOf(.{ .kind = .wall_torch, .x = -2, .z = 1, .yaw = 90, .seed = 6 }),
    };
    const gpa = std.heap.page_allocator;
    var drawn = std.ArrayListUnmanaged(StoneVertex){};
    defer drawn.deinit(gpa);
    for (gates) |at| for (at.frame().constSlice()) |box| try drawn.appendSlice(gpa, &gateBlockVertices(box, variationSample(at.seed), at.fitting));
    for (braziers) |b| try canvas.record(&drawn, brazierIn, .{ null, b, variationSample(b.seed) });
    var list = std.ArrayListUnmanaged(StoneVertex){};
    defer list.deinit(gpa);
    var items = std.ArrayListUnmanaged(grove_mesh.Item){};
    defer items.deinit(gpa);
    try canvas.record(&list, emitFixtures, .{ &gates, &braziers, &list, &items });
    try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(drawn.items), std.mem.sliceAsBytes(list.items));
    try std.testing.expectEqual(gates.len + braziers.len, items.items.len);
    for (items.items) |item| for (list.items[item.first..][0..item.count]) |vertex| try std.testing.expect(rl.math.vector3Distance(vertex.p, item.center) <= item.radius + 1e-4);
    for (gates) |at| for (at.frame().constSlice()) |box| for (gateBlockVertices(box, variationSample(at.seed), at.fitting)) |vertex| {
        try std.testing.expectEqual(stoneUV(vertex.p.x, vertex.p.z, box, variationSample(at.seed)), vertex.uv);
        try std.testing.expectEqual(at.fitting.solidAlpha(.stone), vertex.c.a);
    };
}

const StoneVertex = @import("grove.zig").Vertex;

pub fn solidVertex(p: V, c: Color, box: arena.Block, sample: [2]u8, fitting: wardrobe.Fitting, part: Part) StoneVertex {
    return .{ .p = p, .c = .{ .r = c.r, .g = c.g, .b = c.b, .a = fitting.solidAlpha(part) }, .uv = stoneUV(p.x, p.z, box, sample) };
}

const Ashlar = struct {
    buffer: *std.ArrayListUnmanaged(StoneVertex),
    foot: ?arena.Block,
    sample: [2]u8,
    fitting: wardrobe.Fitting,

    fn vertex(s: Ashlar, a: V, c: Color) void {
        s.buffer.appendAssumeCapacity(if (s.foot) |foot| solidVertex(a, c, foot, s.sample, s.fitting, .stone) else .{ .p = a, .c = c, .uv = s.fitting.sampledUV(.stone, s.sample) });
    }

    fn triangle(s: Ashlar, a: V, b: V, c: V, pigment: Color) void {
        s.vertex(a, pigment);
        s.vertex(b, pigment);
        s.vertex(c, pigment);
    }

    // Split a face around a hairline fracture so it stays flush with the stone at any distance.
    fn fissure(s: Ashlar, tip: V, left: V, right: V, pigment: Color) void {
        const mix = rl.math.vector3Lerp;
        const mouth = mix(left, right, 0.37);
        const shoulder = mix(left, right, 0.405);
        const bend = mix(tip, mix(left, right, 0.62), 0.48);
        const lip = mix(bend, right, 0.022);
        const dark = tint(pigment, 0.60);
        s.triangle(tip, left, bend, pigment);
        s.triangle(left, mouth, bend, pigment);
        s.triangle(tip, bend, lip, dark);
        s.triangle(bend, mouth, shoulder, dark);
        s.triangle(bend, shoulder, lip, dark);
        s.triangle(tip, lip, right, pigment);
        s.triangle(lip, shoulder, right, pigment);
    }

    fn face(s: Ashlar, corners: [4]V, pigment: Color, seed: usize) void {
        const mix = rl.math.vector3Lerp;
        const center = mix(mix(corners[0], corners[2], 0.5), mix(corners[1], corners[3], 0.5), 0.5);
        var rim: [8]V = undefined;
        for (corners, 0..) |a, i| {
            const next = corners[(i + 1) % 4];
            const chip = if ((seed + i) % 5 == 0) @as(f32, 0.18) else 0.052;
            rim[2 * i] = mix(mix(a, next, chip), center, 0.030);
            rim[2 * i + 1] = mix(mix(next, a, 0.06), center, 0.030);
        }
        for (corners, 0..) |a, i| {
            const next = corners[(i + 1) % 4];
            const left = rim[2 * i];
            const right = rim[2 * i + 1];
            const after = rim[(2 * i + 2) % 8];
            const lip = tint(pigment, if (a.y + next.y > 2 * center.y) 1.10 else 0.67);
            s.triangle(a, next, right, lip);
            s.triangle(a, right, left, lip);
            s.triangle(next, after, right, tint(pigment, 0.79));
            if (i == seed % 4 and seed % 3 == 1)
                s.fissure(center, left, right, pigment)
            else
                s.triangle(center, left, right, pigment);
            s.triangle(center, right, after, pigment);
        }
    }
};

// Six faces, four corners with five triangles each, plus a six-triangle fracture per face.
const max_face_vertices = (4 * 5 + 6) * 3;
pub const max_stone_vertices = 6 * max_face_vertices;

test "a stone face emits at most max_face_vertices, and a fractured one exactly that" {
    var buffer = std.ArrayListUnmanaged(StoneVertex){};
    defer buffer.deinit(std.testing.allocator);
    const s = Ashlar{ .buffer = &buffer, .foot = .{ .x = 0, .z = 0, .w = 1, .d = 1, .top = 1 }, .sample = wardrobe.neutral_sample, .fitting = .{} };
    var most: usize = 0;
    for (0..12) |seed| {
        buffer.clearRetainingCapacity();
        try buffer.ensureTotalCapacity(std.testing.allocator, max_face_vertices);
        s.face(.{ v(0, 0, 0), v(1, 0, 0), v(1, 1, 0), v(0, 1, 0) }, .gray, seed);
        most = @max(most, buffer.items.len);
    }
    try std.testing.expectEqual(max_face_vertices, most);
}

pub fn ruin(fabric: *const arena.masonry.Fabric, buffer: *std.ArrayListUnmanaged(StoneVertex), sample: [2]u8, fitting: wardrobe.Fitting, space: enum { world, preview }) !void {
    try buffer.ensureUnusedCapacity(std.heap.page_allocator, fabric.count * max_stone_vertices);
    for (fabric.stones[0..fabric.count], 0..) |stone, index| {
        const s = Ashlar{ .buffer = buffer, .foot = if (space == .world) stone.footprint(std.math.inf(f32)).? else null, .sample = sample, .fitting = fitting };
        const pigment = rgb(arena.masonry.tones[stone.tone]);
        var front: [4]V = undefined;
        var back: [4]V = undefined;
        for (stone.profile, 0..) |q, i| {
            front[i] = stone.vertex(q, 1);
            back[3 - i] = stone.vertex(q, -1);
        }
        s.face(front, pigment, index);
        s.face(back, pigment, index + 1);
        for (0..4) |i| {
            const j = (i + 1) % 4;
            s.face(.{ front[j], front[i], back[3 - i], back[3 - j] }, pigment, index + i);
        }
    }
}

pub const preview_ruins = [_]arena.Site{
    .{ .x = -0.81, .z = 0, .w = 1.68, .d = 0.46, .top = 3.03, .kind = .arch, .missing = 4 },
    .{ .x = 1.83, .z = 0, .w = 0.64, .d = 0.61, .top = 1.77, .kind = .pier, .mirror = true },
};

fn previewRuinVertices(list: *std.ArrayListUnmanaged(StoneVertex)) !void {
    for (preview_ruins) |site| {
        const fabric = arena.masonry.Fabric.build(site);
        try ruin(&fabric, list, wardrobe.neutral_sample, .{}, .preview);
    }
}

pub fn previewRuin() !paper.VertexArray {
    var list = std.ArrayListUnmanaged(StoneVertex){};
    defer list.deinit(std.heap.page_allocator);
    try previewRuinVertices(&list);
    return paper.loadVertexArray(list.items.ptr, list.items.len, false);
}

test "every isolated ruin triangle carries the preview stone material" {
    var list = std.ArrayListUnmanaged(StoneVertex){};
    defer list.deinit(std.heap.page_allocator);
    try previewRuinVertices(&list);
    try std.testing.expect(list.items.len > 0);
    try std.testing.expectEqual(@as(usize, 0), list.items.len % 3);
    const uv = (wardrobe.Fitting{}).sampledUV(.stone, wardrobe.neutral_sample);
    for (list.items) |vertex| try std.testing.expectEqual(uv, vertex.uv);
}

pub fn brazier(p: V) void {
    brazierIn(null, arena.brazierOf(.{ .kind = .brazier, .x = p.x, .z = p.z, .lift = p.y - arena.brazier_y }), wardrobe.neutral_sample);
}

test "a posed brazier draws its rim around the placed fire" {
    const bowl = arena.brazierOf(.{ .kind = .brazier, .x = 3, .z = -1, .scale = 2, .yaw = 90, .lean = 15, .lean_dir = 45, .lift = 0.5 });
    var list = std.ArrayListUnmanaged(StoneVertex){};
    defer list.deinit(std.heap.page_allocator);
    try canvas.record(&list, brazierIn, .{ null, bowl, wardrobe.neutral_sample });
    const cap = bowl.world(v(0, arena.brazier_lip_y, 0));
    var radius: f32 = 0;
    var feet: usize = 0;
    for (list.items) |vertex| {
        const from_lip = rl.math.vector3Subtract(vertex.p, cap);
        const rise = rl.math.vector3DotProduct(from_lip, bowl.axis_y);
        try std.testing.expect(rise < 0.00001);
        if (@abs(rise) < 0.00001) radius = @max(radius, rl.math.vector3Length(from_lip));
        if (@abs(rise + (arena.brazier_lip_y - arena.floor_y) * bowl.scale) < 0.00001) feet += 1;
    }
    try std.testing.expect(feet >= 15);
    try std.testing.expectApproxEqAbs(arena.brazier_radius * bowl.scale, radius, 0.00001);
}

pub const Props = struct {
    gates: []const arena.Gate,
    braziers: []const arena.Brazier,
    ground: *const terrain.Ground,
    cull: bool = true,

    pub fn loaded(area: *arena.Arena) Props {
        return .{ .gates = area.gates(), .braziers = area.braziers(), .ground = area.groundMap() };
    }
};

const terrain = arena.terrain;
const grove_mesh = @import("grove.zig");
const ground_art = @import("ground_art.zig");

pub const Pass = enum { view, sun };

pub fn passView(scene: Props) grove_mesh.View {
    return if (scene.cull and rl.gl.rlGetMatrixProjection().m15 == 1) .{ .ortho = .init(render_target.activeViewProjection()) } else .all;
}

pub fn world(grove: *const grove_mesh.Mesh, view: grove_mesh.View, pass: Pass, shader: rl.Shader, scene: Props) void {
    // Raylib's untextured triangles inherit the last UV, including during shadow passes.
    rl.gl.rlTexCoord2f(0, 0);
    drawWorldCasters(grove, view, pass == .sun, shader, scene);
}

fn drawWorldCasters(grove: *const grove_mesh.Mesh, view: grove_mesh.View, casting: bool, shader: rl.Shader, scene: Props) void {
    ground_art.ground(scene.ground, view, shader);
    drawGateway(view, shader, scene);
    grove.draw(shader, view, if (casting) .static_shadows else .scene);
}

const Body = struct {
    pos: V,
    face: V,
    tilt: f32 = 0,
    bob: f32 = 0,

    fn pt(b: Body, local: V) V {
        return melee.bodyPoint(b.pos, b.face, b.tilt, b.bob, local);
    }
};

fn rollLanding(t: f32) f32 {
    return calc.ease(t, game.roll_turn_start, game.roll_exit_end);
}

fn heroBody(g: *const game.Game, t: f32, stroke: Stroke) Body {
    var b: Body = .{ .pos = g.pos, .face = g.face };
    if (g.state == .dead) {
        b.tilt = 0.384 * g.slump() + 0.349 * calc.ease(g.fallProgress(), 0.5, 0.85);
        b.bob = -0.51 * g.slump();
    } else if (g.action == .roll) {
        const landing = rollLanding(t);
        const shoulder_contact = calc.window(t, 0.10, 0.20, 0.24, 0.34);
        b.tilt = hero_model.rollPitch(t) + landing * g.motion.runLean();
        b.bob = 0.28 * calc.arch(t) * (1 - landing) + 0.034 * shoulder_contact + landing * g.motion.bob();
    } else if (g.action == .stagger) {
        const recoil = g.staggerArc();
        b.tilt = -0.21 * recoil;
        b.bob = -0.09 * recoil;
    } else if (g.action == .idle) {
        b.tilt = g.motion.runLean() + 0.10 * g.motion.guard - 0.19 * g.startled;
        b.bob = g.motion.bob() - 0.055 * g.startled;
    } else if (g.action.shot() == null) {
        b.tilt = stroke.tilt;
        b.bob = -stroke.dip;
    }
    const seat = g.seated();
    if (seat > 0) {
        b.tilt *= 1 - seat;
        b.bob = std.math.lerp(b.bob, -hero_model.Rig.Seat.drop, seat);
    }
    return b;
}

fn seen(b: paper.Bounds, face: LampFace) bool {
    return face.sees(b.center, b.radius);
}

const Pose = struct {
    body: Body,
    stroke: Stroke,
    weapon_reach: f32,

    pub fn bounds(p: Pose) paper.Bounds {
        // Center beside the pitch pivot; the radius covers the hand, hilt and blade under any pitch or roll.
        const b = p.body;
        return .{ .center = height(b.pos, b.pos.y + b.bob + 0.80), .radius = 1.02 + p.weapon_reach };
    }

    fn inView(p: Pose, face: LampFace) bool {
        return seen(p.bounds(), face);
    }
};

inline fn prepareHero(g: *const game.Game, area: *arena.Arena) struct { pose: Pose, rig: hero_model.Rig } {
    const t = g.actionProgress();
    const stroke = heroStroke(g, t);
    const body = heroBody(g, t, stroke);
    const rig = hero_model.Rig.init(g, body.tilt, body.bob, stroke, area);
    const reach = @max(stroke.reach, melee.swipeReach(rig.weapon orelse .empty, stroke.reach));
    return .{ .pose = .{ .body = body, .stroke = stroke, .weapon_reach = reach }, .rig = rig };
}

pub fn heroRig(g: *const game.Game, area: *arena.Arena) hero_model.Rig {
    return prepareHero(g, area).rig;
}

fn heroStroke(g: *const game.Game, t: f32) Stroke {
    const swing = g.motion.armSwing();
    const run = g.motion.run();
    var carry = melee.carry;
    carry.hand = rl.math.vector3Add(carry.grip(), v(0, 0.055 * run, (0.048 + 0.085 * run) * swing));
    carry.pitch += (0.085 + 0.16 * run) * swing + (0.36 + 0.45 * run) * g.motion.moving;
    if (g.state == .dead) return melee.blend(carry, melee.heroPose(v(0.45, 0.82, 0.16), 1.65, -0.08, 0.28), g.slump());
    if (g.action == .stagger) return melee.blend(carry, melee.heroPose(v(0.57, 0.91, 0.24), 1.07, 0.32, 0.19), g.staggerArc());
    if (g.action == .roll) {
        const sweep = calc.ease(t, 0, 0.11) * (1 - rollLanding(t));
        return melee.blend(carry, melee.heroPose(v(0.46, 0.96, 0.16), 1.92, -0.13, 0.30), sweep);
    }
    const ready = melee.blend(carry, melee.heroPose(v(0.41, 0.75, -0.10), 1.76, -0.34, 0.18), g.motion.guard);
    if (g.seated() > 0) return melee.blend(ready, hero_model.Rig.Seat.stroke, g.seated());
    const attack = switch (g.action) {
        .heavy, .swing => melee.attackStroke(g.attack_weapon, t, g.action == .heavy, g.cut),
        .cast => return melee.blend(ready, melee.heroPose(v(0.34, 1.10, 0.42), 0.13, 0.26, 0), calc.arch(t)),
        else => return ready,
    };
    var posed = attack;
    const entry = 1 - calc.ease(t, 0, 0.12);
    posed.hand = paper.along(attack.grip(), rl.math.vector3Subtract(ready.grip(), melee.carry.grip()), entry);
    posed.pitch += (ready.pitch - melee.carry.pitch) * entry;
    posed.yaw += (ready.yaw - melee.carry.yaw) * entry;
    posed.roll += (ready.roll - melee.carry.roll) * entry;
    const swing_weight = calc.arch(t);
    switch (g.attack_weapon) {
        .mace => {
            posed.hand = posed.grip().add(v(-0.08 * swing_weight, 0.14 * swing_weight, 0));
            posed.pitch += 0.32 * swing_weight;
        },
        .poleaxe => {
            posed.hand = posed.grip().add(v(-0.11 * swing_weight, 0.04 * swing_weight, 0));
            posed.yaw *= 1 + 0.22 * swing_weight;
            posed.pitch -= 0.16 * swing_weight;
        },
        else => {},
    }
    return posed;
}

fn slimePose(foe: game.Foe, time: f32) slime.Pose {
    var pose = slime.Pose{
        .pos = foe.pos, .face = foe.face, .size = foe.tune().size, .clock = time, .fitting = foe.fitting,
        .regal = foe.kind == .regal_slime, .crown_glow = foe.heal_glow,
        .heal_motes = foe.heal_motes / slime.heal_mote_time,
        .heal_phase = foe.home.x * 1.63 + foe.home.z * 2.29,
    };
    const t = foe.attackProgress();
    switch (foe.state) {
        .chase, .returning => {
            const pacing = if (pose.regal) foe.pace else 1;
            pose.hop = foe.hop() * pacing;
            pose.stretch = 1 + 0.2 * @sin(foe.stride) * pacing;
            pose.lean = 0.14 * pose.hop;
        },
        .idle => pose.stretch = 1 + 0.045 * @sin(time * 2.6 + foe.pos.x),
        .windup => {
            const swell = calc.ease(t, 0, 0.8);
            const throw = calc.ease(t, 0.85, 1);
            pose.stretch = 1 + 0.3 * swell - 0.62 * throw;
            pose.lean = -0.2 * swell + 0.55 * throw;
            pose.reach = 1 - 0.1 * swell + 0.75 * throw;
        },
        .recover => {
            const k = 1 - foe.recoverProgress();
            const settle = k * k;
            pose.stretch = 1 - 0.32 * settle;
            pose.lean = 0.35 * settle;
            pose.reach = 1 + 0.65 * settle;
            pose.jiggle = 0.4 * k;
        },
        .stagger => {
            pose.stretch = 0.88;
            pose.jiggle = 1;
        },
        .stunned => {
            const sway = foe.stunSway();
            pose.stretch = 0.74 + 0.06 * sway * sway;
            pose.lean = 0.24 * sway;
            pose.reach = 1.2;
            pose.jiggle = 0.35;
        },
        .crouch, .dash, .fallen => {},
    }
    if (pose.regal and (foe.state == .idle or foe.state == .chase)) {
        const release = if (pose.heal_motes > 0) 1 - pose.heal_motes else 0;
        const spread = calc.ease(release, 0, 0.16);
        const recoil = calc.arch(calc.ramp(release, 0.08, 0.43));
        pose.stretch *= 1 - 0.28 * pose.crown_glow * (1 - spread) + 0.15 * recoil;
        pose.jiggle = @max(pose.jiggle, 0.46 * recoil);
    }
    pose.jiggle = @max(pose.jiggle, foe.flashLevel());
    pose.shut = foe.wince();
    if (foe.slain) |seconds| {
        pose.crown_glow *= 1 - calc.ease(seconds, 0, slime.shudder_time);
        pose.slay(seconds, foe.fate);
    }
    if (pose.jiggle == 0) pose.clock = 0;
    return pose;
}

test "a slain slime shudders before it sinks during the fade" {
    var foe = game.Foe.spawn(.slime, v(0, 0, 0));
    foe.hp = 0;
    foe.slain = slime.shudder_time * 0.5;
    const active = slimePose(foe, 0);
    try std.testing.expect(active.jiggle > 0 and active.clock > 0);
    try std.testing.expectEqual(@as(f32, 1), foe.corpseShown());
    foe.slain = slime.shudder_time;
    const settled = slimePose(foe, 0);
    try std.testing.expectEqual(active.height_scale, settled.height_scale);
    foe.slain = slime.shudder_time + slime.sink_time / 2;
    const sinking = slimePose(foe, 1);
    try std.testing.expect(sinking.height_scale < settled.height_scale);
    try std.testing.expectEqual(@as(f32, 0), sinking.jiggle);
    try std.testing.expect(foe.corpseShown() > 0 and foe.corpseShown() < 1);
    foe.slain = slime.shudder_time + slime.sink_time;
    try std.testing.expect(slimePose(foe, 2).height_scale < sinking.height_scale);
    try std.testing.expectEqual(@as(f32, 0), foe.corpseShown());
}

test "a regal slime scrunches through its cast and springs back after the pulse" {
    var foe = game.Foe.spawn(.regal_slime, v(0, 0, 0));
    const rest = slimePose(foe, 0);
    foe.heal_glow = 0.5;
    const charge = slimePose(foe, 0);
    foe.heal_glow = 1;
    foe.heal_motes = slime.heal_mote_time;
    const pulse = slimePose(foe, 0);
    foe.heal_motes *= 0.75;
    const spring = slimePose(foe, 0);
    try std.testing.expect(rest.stretch > charge.stretch and charge.stretch > pulse.stretch);
    try std.testing.expect(spring.stretch > rest.stretch and spring.jiggle > 0);
    try std.testing.expect(pulse.crownGlowCenter().y < charge.crownGlowCenter().y);
}

test "the regal slime's meshes stay within bounds through movement, a lunge, healing and death" {
    var foe = game.Foe.spawn(.regal_slime, v(2, 1, 3));
    var body = paper.Mesh{};
    defer body.deinit();
    var membrane = paper.Mesh{};
    defer membrane.deinit();
    for ([_]game.FoeState{ .idle, .chase, .windup, .recover, .stagger, .stunned, .fallen }) |state| {
        foe.state = state;
        for (0..24) |frame| {
            const progress = f(frame) / 23;
            foe.stride = tau * progress;
            foe.pace = 1;
            foe.heal_glow = if (state == .idle) calc.arch(progress) else 0;
            foe.slain = if (state == .fallen) (slime.shudder_time + slime.sink_time) * progress else null;
            if (state == .windup) foe.setWindupProgress(progress);
            if (state == .recover) foe.setRecoverProgress(progress);
            const pose = slimePose(foe, progress);
            slime.dress(pose, false, false, &body, &membrane);
            try std.testing.expect(!body.out_of_memory and !membrane.out_of_memory);
            for ([_][]const paper.Vertex{ body.vertices.items, membrane.vertices.items }) |mesh| {
                for (mesh) |vertex| {
                    try std.testing.expect(pose.bounds().contains(vertex.p));
                    try std.testing.expect(vertex.p.y >= foe.pos.y);
                }
            }
        }
    }
}

const pib_cock_start: f32 = 0.55;
const pib_slam_start: f32 = 0.84;
const pib_shiver_roll: f32 = 0.02;
const pib_shiver_pitch: f32 = 0.01;
const pib_shiver_rate: f32 = 30;

fn pibShiver(pose: *pib.Pose, timer: f32, weight: f32) void {
    pose.shiver = weight * pib_shiver_roll * @sin(timer * pib_shiver_rate);
    pose.tilt += weight * pib_shiver_pitch * @cos(timer * pib_shiver_rate * 1.3);
}

fn pibPose(foe: game.Foe, area: *arena.Arena) pib.Pose {
    var pose = pib.Pose{ .pos = foe.pos, .face = foe.face, .stride = foe.stride, .climb = arena.Climb.pose(foe.climb, area), .fitting = foe.fitting };
    const t = foe.attackProgress();
    switch (foe.state) {
        .windup => {
            const heave = calc.ease(t, 0, pib_cock_start);
            const cock = calc.ease(t, pib_cock_start, pib_slam_start);
            const slam = calc.plunge(t, pib_slam_start);
            pose.raise = (heave + 0.12 * cock) * (1 - slam);
            pose.chop = slam;
            pose.tilt = -0.2 * heave - 0.06 * cock + 0.32 * slam;
            pose.drop = 0.03 * heave * (1 - slam) + 0.08 * slam;
        },
        .recover => {
            const lift = calc.ease(foe.recoverProgress(), 0.35, 1);
            pose.chop = 1 - lift;
            pose.tilt = 0.06 * (1 - lift);
            pose.drop = 0.08 * (1 - lift);
        },
        .crouch => {
            const set = calc.ease(t, 0, 0.6);
            pose.lunge = set;
            pose.tilt = 0.3 * set;
            pose.drop = 0.08 * set;
            pibShiver(&pose, foe.timer, set);
        },
        .dash => {
            pose.lunge = 1;
            pose.tilt = 0.38;
            pose.drop = 0.05;
            pibShiver(&pose, foe.timer, 1);
        },
        .fallen => {
            pose.lunge = 1;
            pose.fall = foe.fallProgress();
        },
        .stagger => {
            pose.tilt = -0.32;
            pose.raise = 0.35;
        },
        .stunned => {
            const sway = foe.stunSway();
            pose.tilt = 0.26 + 0.05 * sway * sway;
            pose.shiver = 0.16 * sway;
            pose.drop = 0.07;
        },
        .idle, .chase, .returning => {},
    }
    if (foe.slain) |seconds| pose.slay(seconds, foe.fate);
    return pose;
}

test "a pib shivers through its lunge and stands still when idle" {
    const area = try arena.testArena();
    defer area.destroy();
    var foe = game.Foe.spawn(.pib, v(0, 0, 0));
    foe.state = .dash;
    var low: f32 = 0;
    var high: f32 = 0;
    for (0..40) |i| {
        foe.timer = @as(f32, @floatFromInt(i)) * game.tick;
        const pose = pibPose(foe, area);
        low = @min(low, pose.shiver);
        high = @max(high, pose.shiver);
        try std.testing.expect(@abs(pose.tilt - 0.38) <= pib_shiver_pitch + 1e-6);
    }
    try std.testing.expect(high - low > 1.5 * pib_shiver_roll);
    foe.state = .idle;
    try std.testing.expectEqual(@as(f32, 0), pibPose(foe, area).shiver);
}

const FoeLook = struct { flash: bool = false, tell: bool = false };

pub const FoePose = union(game.FoeFamily) {
    pib: pib.Pose,
    slime: slime.Pose,
    bloat: bloat_model.Pose,
    golem: golem.Pose,
    spine_spitter: spitter.Pose,
    twinned_centipede: centipede.Pose,

    pub fn bounds(p: FoePose) paper.Bounds {
        return switch (p) {
            inline else => |q| q.bounds(),
        };
    }

    fn meshLook(p: FoePose, look: FoeLook) FoeLook {
        return switch (p) {
            .bloat => .{},
            .spine_spitter => .{ .flash = look.flash },
            .pib, .golem, .slime, .twinned_centipede => look,
        };
    }

    // Touches only the two meshes, so separate slots can be dressed on separate threads.
    pub fn dress(p: FoePose, flash: bool, tell: bool, body: *paper.Mesh, membrane: *paper.Mesh) void {
        _ = membrane.start();
        switch (p) {
            .bloat => |pose| bloat_model.dress(pose, body, membrane),
            .pib => |pose| pib.dress(pose, flash, tell, body),
            .golem => |pose| golem.dress(pose, flash, tell, body),
            .spine_spitter => |pose| spitter.dress(pose, flash, body),
            .twinned_centipede => |pose| centipede.dress(pose, flash, tell, body),
            .slime => |pose| slime.dress(pose, flash, tell, body, membrane),
        }
    }

    fn upload(body: *paper.Mesh, membrane: *paper.Mesh) !void {
        try body.upload();
        try membrane.upload();
    }

    pub fn build(p: FoePose, flash: bool, tell: bool, body: *paper.Mesh, membrane: *paper.Mesh) !void {
        p.dress(flash, tell, body, membrane);
        try upload(body, membrane);
    }
};

test "a solid foe clears the membrane from a previous occupant of its mesh slot" {
    var body = paper.Mesh{};
    defer body.deinit();
    var membrane = paper.Mesh{};
    defer membrane.deinit();
    const from = FoePose{ .slime = .{ .pos = v(0, 0, 0), .face = v(0, 0, 1) } };
    from.dress(false, false, &body, &membrane);
    try std.testing.expect(membrane.vertices.items.len > 0);
    membrane.uploaded = membrane.vertices.items.len;
    const replacement = FoePose{ .pib = .{ .pos = v(0, 0, 0), .face = v(0, 0, 1) } };
    replacement.dress(false, false, &body, &membrane);
    try std.testing.expectEqual(@as(usize, 0), membrane.vertices.items.len);
    try membrane.upload();
    try std.testing.expectEqual(@as(usize, 0), membrane.uploaded);
}

pub const ShadowUniform = enum { opacity, vertexOpacity, debrisTime };
pub const ShadowUniforms = render_target.Locations(ShadowUniform);

// Every membrane casts this share of a solid shadow, whatever its own gel alpha.
const membrane_shadow: f32 = 0.5;

pub fn solidShadows(shader: rl.Shader, uniforms: ShadowUniforms) void {
    uniforms.put(shader, .opacity, @as(f32, 1));
}

const bird = @import("bird.zig");
const BirdPose = bird.Pose;
const RatPose = @import("rat.zig").Pose;
const ChestPose = @import("chest.zig").Pose;
const BridgePose = arena.bridge.Pose;
const bridge_capacity = arena.PlacementCap.bridges.drawn();
const cave = game.cave_model;
const crystal_model = @import("crystal.zig");
const weather = @import("weather.zig");

pub const IronGate = struct {
    at: arena.Gate,
    opacity: f32,

    pub fn append(gate_pose: IronGate, mesh: *paper.Mesh) void {
        const at = gate_pose.at;
        const box = at.panel().?;
        const iron = 0x727c81;
        const rails = 0x556068;
        var figure = (paper.Figure(paper.Fixture){
            .map = .{ .foot = v(at.x, arena.floor_y + at.y, at.z), .turn = at.turn },
            .mesh = mesh,
            .alpha = calc.toByte(gate_pose.opacity),
            .shadow_opacity = gate_pose.opacity,
        }).banded(wardrobe.steel_band);
        for (at.pillars()) |post| {
            const x = at.turn.undo(post.x - at.x, post.z - at.z).x;
            const top = post.top - post.bottom;
            const neck = top - 0.16;
            figure.rod(v(x, 0, 0), v(x, neck, 0), post.w, post.w, rails);
            figure.rod(v(x, neck, 0), v(x, top, 0), post.w, 0.02, iron);
        }
        figure.map.foot.y = box.bottom;
        const h = box.top - box.bottom;
        for (0..9) |i| {
            const x = box.w * (@as(f32, @floatFromInt(i)) / 4 - 1);
            figure.rod(v(x, 0, 0), v(x, h, 0), 0.038, 0.038, iron);
        }
        for ([_]f32{ 0.18, h * 0.54, h - 0.12 }) |y| {
            figure.rod(v(-box.w, y, 0), v(box.w, y, 0), box.d, box.d, rails);
        }
        const latch_y = h * 0.54;
        figure.rod(v(-0.17, latch_y, -box.d), v(0.17, latch_y + 0.13, -box.d), 0.034, 0.034, 0x9b896a);
    }
};

fn distantGolemEye(g: *const game.Game, foe: *const game.Foe, body_opacity: f32, area: *arena.Arena) ?golem.IrisGlow {
    const reach = @import("vision.zig").day_radius;
    if (foe.hp == 0 or foe.family() != .golem or body_opacity >= 1 or calc.distSquaredXZ(g.pos, foe.pos) >= reach * reach) return null;
    const darkness = 1 - calc.ease(g.vision.reach, reach - 3, reach);
    const distance = 1 - calc.ease(calc.distXZ(g.pos, foe.pos), reach * 0.7, reach);
    const opacity = darkness * distance * (1 - body_opacity);
    if (opacity <= 0) return null;
    const eye = v(g.pos.x, g.pos.y + arena.terrain.eye_lift, g.pos.z);
    const glow = golem.distantIris(golem.of(foe.*, g.time), eye, opacity) orelse return null;
    return if (area.clearStrike(eye, glow.center)) glow else null;
}

pub const Actors = struct {
    birds: [game.flock_capacity]?BirdPose = @splat(null),
    rats: [game.pack_capacity]?RatPose = @splat(null),
    chests: [game.chest_capacity]?ChestPose = @splat(null),
    chest_shadows: bool = false,
    bridges: [bridge_capacity]?BridgePose = @splat(null),
    iron_gates: [arena.max_drawn_gates]?IronGate = @splat(null),
    boulders: [arena.max_props]grove_mesh.Mesh.BoulderPose = @splat(.{}),
    boulder_count: usize = 0,
    mouths: [game.cave_capacity]?cave.Pose = @splat(null),
    vines: [game.cave_capacity]?cave.Pose = @splat(null),
    hero: Pose,
    rig: hero_model.Rig,
    foes: [game.foe_slots]?Foe,
    visibility: [game.foe_slots]f32,
    fade: ?*const @import("vision.zig").TerrainFade = null,

    pub const Foe = struct {
        pose: FoePose,
        bounds: paper.Bounds,

        pub fn at(pose: FoePose) Foe {
            return .{ .pose = pose, .bounds = pose.bounds() };
        }
    };

    pub fn init(g: *const game.Game, area: *arena.Arena) Actors {
        var result: Actors = undefined;
        result.prepare(g, null, null, area);
        return result;
    }

    pub const Preview = struct { bridges: []const arena.bridge.Span, gates: []const arena.Gate };

    pub fn prepare(result: *Actors, g: *const game.Game, fade: ?*const @import("vision.zig").TerrainFade, preview: ?Preview, area: *arena.Arena) void {
        const hero = prepareHero(g, area);
        result.* = .{ .hero = hero.pose, .rig = hero.rig, .foes = undefined, .visibility = undefined, .fade = fade };
        for (&result.foes, &result.visibility, &g.foes) |*actor, *opacity, *foe| {
            opacity.* = visibleOpacity(g, foe.pos, foe.bodyShown(), fade, area);
            actor.* = null;
            if (opacity.* == 0) continue;
            const pose: FoePose = switch (foe.family()) {
                .slime => .{ .slime = slimePose(foe.*, g.time) },
                .pib => .{ .pib = pibPose(foe.*, area) },
                .bloat => .{ .bloat = .{ .pos = foe.pos, .face = foe.face, .phase = 2.6 * g.time + 0.4 * foe.stride, .swell = foe.attackProgress(), .fitting = foe.fitting } },
                .golem => .{ .golem = golem.of(foe.*, g.time) },
                .spine_spitter => .{ .spine_spitter = foe.spitterPose(g.time) },
                .twinned_centipede => .{ .twinned_centipede = foe.centipedePose() },
            };
            actor.* = .at(pose);
        }
        for (g.birds.constSlice(), 0..) |perched, i| {
            var pose = perched.pose(g.time) orelse continue;
            pose.shadow_opacity = g.vision.renderOpacity(g.pos, pose.pos, fade, area);
            if (pose.shadow_opacity > 0) result.birds[i] = pose;
        }
        for (g.rats.constSlice(), 0..) |rat, i| {
            var pose = rat.pose(g.time);
            pose.shadow_opacity = g.vision.renderOpacity(g.pos, pose.pos, fade, area);
            if (pose.shadow_opacity > 0) result.rats[i] = pose;
        }
        for (g.chests.constSlice(), 0..) |c, i| {
            const foot = v(c.at.x, c.at.y, c.at.z);
            const shadow_opacity = if (preview != null) 1 else g.vision.renderOpacity(g.pos, foot, fade, area);
            result.chest_shadows = result.chest_shadows or shadow_opacity > 0;
            result.chests[i] = .{
                .pos = foot.add(v(0, arena.floor_y, 0)),
                .turn = c.at.turn,
                .open = c.lid(g.time),
                .shadow_opacity = shadow_opacity,
            };
        }
        for (if (preview) |edit| edit.gates else area.gates(), 0..) |at, i| {
            if (!at.iron) continue;
            const opacity = if (preview != null) 1 else g.vision.renderOpacity(g.pos, v(at.x, at.y, at.z), fade, area);
            if (opacity > 0) result.iron_gates[i] = .{ .at = at, .opacity = opacity };
        }
        for (if (preview) |edit| edit.bridges else area.bridges(), 0..) |span, i| {
            var pose = BridgePose.of(span, if (preview == null) span.fall orelse 0 else 1);
            if (preview != null) {
                result.bridges[i] = pose;
                continue;
            }
            var visible = span.landed();
            for (&pose.opacity, 0..) |*opacity, j| {
                opacity.* = calc.toByte(g.vision.renderOpacity(g.pos, pose.sightPoint(j), fade, area));
                visible = visible or opacity.* != 0;
            }
            if (visible) result.bridges[i] = pose;
        }
        const boulders = area.dropBoulders();
        result.boulder_count = boulders.len;
        for (boulders, result.boulders[0..boulders.len]) |*b, *pose| {
            const motion = b.pose(area.groundMap());
            var sight = b.impactPoint();
            if (b.roll != null) {
                const box = b.prop.box;
                const toward = box.turn.undo(g.pos.x - motion.foot.x, g.pos.z - motion.foot.z);
                const pad = 2 * @import("vision.zig").cell_size;
                const factor = @max(1, @abs(toward.x) / (box.w + pad), @abs(toward.y) / (box.d + pad));
                const edge = box.turn.apply(toward.x / factor, toward.y / factor);
                sight = motion.foot.add(v(edge.x, 0, edge.y));
            }
            pose.* = .{
                .id = b.id,
                .transform = motion.transform,
                .rolling = b.roll != null,
                .opacity = if (preview == null) g.vision.renderOpacity(g.pos, sight.subtract(v(0, arena.floor_y, 0)), fade, area) else 1,
            };
        }
        for (g.caves.constSlice(), 0..) |c, i| {
            const sight = g.vision.renderOpacity(g.pos, c.at.target(), fade, area);
            const mouth: u8 = @intFromFloat(@ceil(255 * sight));
            if (mouth > 0 and c.at.hasMouth()) result.mouths[i] = .{ .at = c.at, .opacity = mouth };
            const vine: u8 = @intFromFloat(@ceil(255 * sight * c.vinesShown(g.time)));
            if (vine == 0) continue;
            const drop = if (c.hp == 0) 0.42 * calc.ease(c.age(g.time), 0, cave.vine_fade) else 0;
            result.vines[i] = .{ .at = c.at, .opacity = vine, .drop = drop, .flash = c.age(g.time) < 0.13 };
        }
    }

    pub fn lantern(a: *const Actors) V {
        return a.rig.lampCenter();
    }

    pub fn boulderPoses(a: *const Actors) []const grove_mesh.Mesh.BoulderPose {
        return a.boulders[0..a.boulder_count];
    }

    pub fn castShadows(a: *const Actors, figures: *const Figures, face: ?LampFace, shader: rl.Shader, uniforms: ShadowUniforms) void {
        solidShadows(shader, uniforms);
        _ = paper.beginVertexArrays(shader, rl.gl.rlGetTextureIdDefault());
        const hero_visible = face == null or a.hero.inView(face.?);
        const faded = [_]*const paper.Mesh{ &figures.birds.mesh, &figures.rats.mesh, &figures.bridges.mesh, &figures.iron_gates.mesh, &figures.mouths.mesh, &figures.vines.mesh };
        const has_faded = for (faded) |mesh| {
            if (mesh.uploaded != 0) break true;
        } else false;
        if (hero_visible or has_faded or a.chest_shadows) {
            uniforms.put(shader, .vertexOpacity, true);
            for (faded) |mesh| mesh.drawBound();
            if (a.chest_shadows) figures.chests.mesh.drawBound();
            if (hero_visible) figures.hero.drawBound();
            uniforms.put(shader, .vertexOpacity, false);
        }
        for (&a.foes, 0..) |*optional, i| {
            const actor = if (optional.*) |*foe| foe else continue;
            if (face) |view| if (!seen(actor.bounds, view)) continue;
            uniforms.put(shader, .opacity, a.visibility[i]);
            figures.foes[i].drawBound();
            if (figures.membranes[i].uploaded != 0) {
                uniforms.put(shader, .opacity, membrane_shadow * a.visibility[i]);
                figures.membranes[i].drawBound();
            }
        }
        paper.endVertexArrays();
        solidShadows(shader, uniforms);
    }

    fn look(g: *const game.Game, i: usize) FoeLook {
        const foe = g.foes[i];
        return .{ .flash = foe.flashing(), .tell = foe.hp > 0 and (foe.state == .crouch or (foe.state == .windup and foe.attackProgress() > 0.26)) };
    }

    pub fn drawFoe(a: *const Actors, i: usize, figures: *const Figures, shader: rl.Shader, texture: u32) void {
        std.debug.assert(a.foes[i] != null);
        figures.foes[i].draw(shader, texture);
    }

    // Translucent gel goes after every opaque surface, without writing depth.
    pub fn drawMembrane(a: *const Actors, i: usize, figures: *const Figures, shader: rl.Shader, texture: u32) void {
        if (a.foes[i] != null) figures.membranes[i].draw(shader, texture);
    }

    pub fn castLamp(a: *const Actors, grove: *const grove_mesh.Mesh, figures: *const Figures, face: LampFace, shader: rl.Shader, uniforms: ShadowUniforms, scene: Props) void {
        const view: grove_mesh.View = .{ .lamp = face };
        drawWorldCasters(grove, view, true, shader, scene);
        grove.drawMovingShadows(shader, view, a.boulderPoses(), uniforms);
        a.castShadows(figures, face, shader, uniforms);
    }
};

fn Cached(comptime Figure: type, comptime slots: usize, comptime append: fn (*const [slots]?Figure, ?*const [slots]?Figure, *paper.Mesh) void) type {
    return struct {
        mesh: paper.Mesh = .{},
        poses: ?[slots]?Figure = null,

        fn build(crowd: *@This(), poses: *const [slots]?Figure) !void {
            if (crowd.poses) |prior| if (std.meta.eql(prior, poses.*)) return;
            errdefer crowd.poses = null;
            const mesh = crowd.mesh.start();
            append(poses, if (crowd.poses) |*prior| prior else null, mesh);
            try mesh.upload();
            crowd.poses = poses.*;
        }
    };
}

fn Crowd(comptime Figure: type, comptime slots: usize) type {
    return Cached(Figure, slots, struct {
        fn append(poses: *const [slots]?Figure, prior: ?*const [slots]?Figure, mesh: *paper.Mesh) void {
            paper.appendCrowd(Figure, poses, if (prior) |p| p else null, mesh);
        }
    }.append);
}

fn Fixtures(comptime Figure: type, comptime slots: usize, comptime emit: fn (Figure, *paper.Mesh) void) type {
    return Cached(Figure, slots, struct {
        fn append(poses: *const [slots]?Figure, _: ?*const [slots]?Figure, mesh: *paper.Mesh) void {
            for (poses) |pose| emit(pose orelse continue, mesh);
        }
    }.append);
}

pub const Figures = struct {
    birds: Crowd(BirdPose, game.flock_capacity) = .{},
    flyers: Crowd(BirdPose, weather.flyover_slots) = .{},
    rats: Crowd(RatPose, game.pack_capacity) = .{},
    fish: paper.Mesh = .{},
    chests: Fixtures(ChestPose, game.chest_capacity, ChestPose.append) = .{},
    bridges: Fixtures(BridgePose, bridge_capacity, BridgePose.append) = .{},
    iron_gates: Fixtures(IronGate, arena.max_drawn_gates, IronGate.append) = .{},
    golem_eyes: paper.Mesh = .{},
    mouths: Fixtures(cave.Pose, game.cave_capacity, cave.mouth) = .{},
    vines: Fixtures(cave.Pose, game.cave_capacity, cave.vines) = .{},
    hero: paper.Mesh = .{},
    hero_bounds: ?rl.BoundingBox = null,
    foes: [game.foe_slots]paper.Mesh = @splat(.{}),
    membranes: [game.foe_slots]paper.Mesh = @splat(.{}),
    built: Built = .{},

    const Hero = struct { rig: hero_model.Rig, flash: bool };
    const Foe = struct { pose: FoePose, flash: bool, tell: bool };
    const Built = struct {
        hero: ?Hero = null,
        foes: [game.foe_slots]?Foe = @splat(null),

        fn update(cache: *Built, models: anytype, a: *const Actors, g: *const game.Game) !void {
            const hero = Hero{ .rig = a.rig, .flash = g.flashing() };
            if (cache.hero == null or !std.meta.eql(cache.hero.?, hero)) {
                cache.hero = null;
                try models.buildHero(&hero);
                cache.hero = hero;
            }
            var changed: Changed = .{};
            for (&a.foes, &cache.foes, 0..) |*optional, *last, i| {
                const pose = if (optional.*) |*actor| actor.pose else continue;
                const look = pose.meshLook(Actors.look(g, i));
                const foe = Foe{ .pose = pose, .flash = look.flash, .tell = look.tell };
                if (last.*) |previous| if (std.meta.eql(previous, foe)) continue;
                last.* = null;
                changed.foes[i] = foe;
                changed.slots.appendAssumeCapacity(@intCast(i));
            }
            models.dressFoes(&changed);
            frame_watch.count(.foe_meshes, changed.slots.len);
            for (changed.slots.constSlice()) |i| {
                try models.uploadFoe(i);
                cache.foes[i] = changed.foes[i];
            }
        }
    };

    const Changed = struct {
        slots: std.BoundedArray(std.math.IntFittingRange(0, game.foe_slots - 1), game.foe_slots) = .{},
        foes: [game.foe_slots]Foe = undefined,
    };

    fn dressFoes(figures: *Figures, changed: *const Changed) void {
        const Dress = struct {
            figures: *Figures,
            changed: *const Changed,

            fn run(d: *const @This(), index: usize) void {
                const i = d.changed.slots.constSlice()[index];
                const foe = d.changed.foes[i];
                foe.pose.dress(foe.flash, foe.tell, &d.figures.foes[i], &d.figures.membranes[i]);
            }
        };
        workers.each(changed.slots.len, &Dress{ .figures = figures, .changed = changed }, Dress.run);
    }

    pub fn build(figures: *Figures, a: *const Actors, g: *const game.Game) !void {
        try figures.birds.build(&a.birds);
        try figures.rats.build(&a.rats);
        try figures.flyers.build(&weather.flyover(g.weather));
        try figures.chests.build(&a.chests);
        try figures.bridges.build(&a.bridges);
        try figures.iron_gates.build(&a.iron_gates);
        try figures.mouths.build(&a.mouths);
        try figures.vines.build(&a.vines);
        try figures.built.update(figures, a, g);
    }

    pub fn buildFish(figures: *Figures, g: *const game.Game, fade: ?*const @import("vision.zig").TerrainFade, region: ?*const Region) !void {
        const mesh = figures.fish.start();
        @import("fish.zig").appendAll(g.schools.constSlice(), g.time, &g.vision, fade, region, mesh);
        try mesh.upload();
    }

    fn buildHero(figures: *Figures, hero: *const Hero) !void {
        try hero_model.build(&hero.rig, hero.flash, &figures.hero);
        const vertices = figures.hero.vertices.items;
        if (vertices.len == 0) {
            figures.hero_bounds = null;
            return;
        }
        var lo = vertices[0].p;
        var hi = lo;
        for (vertices[1..]) |*vertex| {
            const p = vertex.p;
            lo = v(@min(lo.x, p.x), @min(lo.y, p.y), @min(lo.z, p.z));
            hi = v(@max(hi.x, p.x), @max(hi.y, p.y), @max(hi.z, p.z));
        }
        figures.hero_bounds = .{ .min = lo, .max = hi };
    }

    pub fn buildGolemEyes(figures: *Figures, g: *const game.Game, actors: *const Actors, area: *arena.Arena) !void {
        const mesh = figures.golem_eyes.start();
        for (&g.foes, &actors.visibility) |*foe, opacity| {
            if (distantGolemEye(g, foe, opacity, area)) |glow| glow.append(mesh);
        }
        try mesh.upload();
    }

    fn uploadFoe(figures: *Figures, i: usize) !void {
        try FoePose.upload(&figures.foes[i], &figures.membranes[i]);
    }

    pub fn deinit(figures: *Figures) void {
        figures.birds.mesh.deinit();
        figures.rats.mesh.deinit();
        figures.flyers.mesh.deinit();
        figures.fish.deinit();
        figures.chests.mesh.deinit();
        figures.bridges.mesh.deinit();
        figures.iron_gates.mesh.deinit();
        figures.golem_eyes.deinit();
        figures.mouths.mesh.deinit();
        figures.vines.mesh.deinit();
        figures.hero.deinit();
        for (&figures.foes) |*mesh| mesh.deinit();
        for (&figures.membranes) |*mesh| mesh.deinit();
    }
};

test "a golem eye glows beyond the lantern when the observer can see its face" {
    var map = @import("world.zig").World{};
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.load(&map);
    var g = game.Game.fresh(area);
    g.vision.setPhase(@import("vision.zig").midnight, null);
    const foe = game.Foe.spawn(.golem, v(0, 0, -8));
    try std.testing.expectEqual(@as(f32, 0), g.vision.renderOpacity(g.pos, foe.pos, null, area));
    const glow = distantGolemEye(&g, &foe, 0, area).?;
    try std.testing.expect(glow.opacity > 0.5);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    glow.append(mesh.start());
    for (mesh.vertices.items) |vertex| {
        try std.testing.expectEqual(@as(i32, wardrobe.eye_glow_band), wardrobe.bandAt(vertex.uv.x));
    }
    const beyond = game.Foe.spawn(.golem, v(0, 0, -12));
    const faint = distantGolemEye(&g, &beyond, 0, area).?;
    try std.testing.expect(faint.opacity > 0 and faint.opacity < glow.opacity);

    _ = try map.add(.{ .kind = .wall, .x = 0, .z = -4, .shape = .{ .w = 3, .d = 0.5, .top = 4 } });
    try area.load(&map);
    try std.testing.expect(distantGolemEye(&g, &foe, 0, area) == null);
}

test "chest vertices fade their shadow with sight and keep their surface color" {
    const map_file = @import("world.zig");
    var map = try map_file.parse("version: 6\nfloor: 32 32\nstart: 0 2\nat: chest 0 0\n");
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.load(&map);
    var g = game.Game.fresh(area);
    defer g.deinit();
    const vision = @import("vision.zig");
    g.vision.setPhase(vision.midnight, null);
    const nearby = g.pos;
    const distant = v(0, 0, 13);
    g.pos = distant;
    g.vision.reveal(g.pos, area);
    var fade = vision.TerrainFade{};
    defer fade.deinit();
    _ = fade.update(&g.vision, 0, area.version());
    var actors: Actors = undefined;
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    var time: f32 = 0;
    for ([_]V{ nearby, distant }, [_]f32{ 1, 0 }) |pos, expected| {
        actors.prepare(&g, &fade, null, area);
        const before = actors.chests[0].?.shadow_opacity;
        g.pos = pos;
        g.vision.reveal(g.pos, area);
        time += vision.TerrainFade.seconds / 2;
        _ = fade.update(&g.vision, time, area.version());
        actors.prepare(&g, &fade, null, area);
        const step = actors.chests[0].?;
        try std.testing.expect(step.shadow_opacity > 0 and step.shadow_opacity < 1);
        try std.testing.expect(actors.chest_shadows);
        try std.testing.expect(@abs(step.shadow_opacity - expected) < @abs(before - expected));
        step.append(mesh.start());
        for (mesh.vertices.items) |vertex| {
            try std.testing.expectEqual(@as(u8, 255), vertex.c.a);
            try std.testing.expectEqual(paper.shadow_anchor_offset + step.shadow_opacity, vertex.anchor[2]);
        }
        time += vision.TerrainFade.seconds;
        _ = fade.update(&g.vision, time, area.version());
        actors.prepare(&g, &fade, null, area);
        try std.testing.expectEqual(expected, actors.chests[0].?.shadow_opacity);
        try std.testing.expectEqual(expected > 0, actors.chest_shadows);
    }
}

test "a felled bridge keeps its terrain coverage beyond the lantern" {
    const map_file = @import("world.zig");
    var map = try map_file.loadBundled(map_file.bridge_fixture);
    defer map.deinit();
    const area = try arena.Arena.create();
    defer area.destroy();
    try area.load(&map);
    const span = area.bridges()[0];
    const center = span.deck(0, 0.5);
    var g = game.Game.with(.{ .pos = center }, area);
    defer g.deinit();
    area.restoreBridgeFalls(&.{ 1, null });
    const vision = @import("vision.zig");
    g.vision.setPhase(vision.midnight, null);
    g.vision.reveal(g.pos, area);
    var fade = vision.TerrainFade{};
    defer fade.deinit();
    _ = fade.update(&g.vision, 0, area.version());
    const lit = fade.opacity(center);
    try std.testing.expect(lit > 0);

    g.pos = v(10, 0, -8);
    g.vision.reveal(g.pos, area);
    var actors: Actors = undefined;
    for ([_]f32{ vision.TerrainFade.seconds / 2, vision.TerrainFade.seconds * 2 }) |time| {
        _ = fade.update(&g.vision, time, area.version());
        actors.prepare(&g, &fade, null, area);
        const landed = actors.bridges[0] orelse return error.TestUnexpectedResult;
        try std.testing.expect(landed.span.landed());
        try std.testing.expect(actors.bridges[1] == null);
    }
    try std.testing.expectEqual(@as(f32, 0), fade.opacity(center));
    const texel = arena.terrain.CenteredGrid(vision.side, vision.cell_size).cellAt(center.x, center.z).?;
    try std.testing.expect(fade.pixels[fade.bounds.index(texel % vision.side, texel / vision.side)].r > 0);
    var mesh = paper.Mesh{};
    defer mesh.deinit();
    actors.bridges[0].?.append(&mesh);
    try std.testing.expect(mesh.vertices.items.len > 0);
    for (mesh.vertices.items) |vertex| {
        try std.testing.expectEqual(@as(u8, 255), vertex.c.a);
        try std.testing.expectEqual(paper.material_anchor_offset, vertex.anchor[2]);
    }

    g.pos = center;
    g.vision.reveal(g.pos, area);
    _ = fade.update(&g.vision, vision.TerrainFade.seconds * 2.5, area.version());
    try std.testing.expect(fade.opacity(center) > 0 and fade.opacity(center) < lit);
}

test "a passing flock leaves the shadow casters untouched" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game.with(.{}, area);
    defer g.deinit();
    g.vision.revealAll();
    const clear = Actors.init(&g, area);
    g.weather = .{ .phase = .birds, .age = 5, .duration = 10, .anchor = g.pos };
    try std.testing.expect(weather.flyover(g.weather)[0] != null);
    try std.testing.expect(std.meta.eql(clear, Actors.init(&g, area)));
}

test "figure uploads follow individual poses and retry only unfinished meshes" {
    const area = try arena.testArena();
    defer area.destroy();
    const Uploads = struct {
        hero: usize = 0,
        foes: [2]usize = .{ 0, 0 },
        fail: bool = false,

        fn buildHero(u: *@This(), _: *const Figures.Hero) !void {
            u.hero += 1;
        }

        fn dressFoes(_: *@This(), _: *const Figures.Changed) void {}

        fn uploadFoe(u: *@This(), i: usize) !void {
            u.foes[i] += 1;
            if (u.fail and i == 1) return error.UploadFailed;
        }
    };
    var g = game.Game.with(.{}, area);
    defer g.deinit();
    g.clearFoes();
    g.vision.revealAll();
    for (g.foes[0..2], 0..) |*foe, i| foe.* = .spawn(.pib, v(@floatFromInt(i), 0, 2));
    var actors = Actors.init(&g, area);
    var uploads = Uploads{};
    var cache = Figures.Built{};
    try cache.update(&uploads, &actors, &g);
    actors.rig.breath += 1;
    actors.visibility[0] = 0.5;
    try cache.update(&uploads, &actors, &g);
    try std.testing.expectEqual(@as(usize, 2), uploads.hero);
    try std.testing.expectEqual([2]usize{ 1, 1 }, uploads.foes);

    g.foes[0].flash = 1;
    var moved = actors.foes[1].?.pose;
    moved.pib.pos.z += 1;
    actors.foes[1] = .at(moved);
    uploads.fail = true;
    try std.testing.expectError(error.UploadFailed, cache.update(&uploads, &actors, &g));
    try std.testing.expect(cache.foes[1] == null);
    uploads.fail = false;
    try cache.update(&uploads, &actors, &g);
    try std.testing.expectEqual([2]usize{ 2, 3 }, uploads.foes);

    actors.foes[0] = null;
    try cache.update(&uploads, &actors, &g);
    g.foes[0] = .spawn(.slime, v(0, 0, 2));
    actors = Actors.init(&g, area);
    try cache.update(&uploads, &actors, &g);
    try std.testing.expectEqual([2]usize{ 3, 4 }, uploads.foes);
}

test "lamp face culling keeps straddling geometry, rolled swords and fallen figures" {
    const area = try arena.testArena();
    defer area.destroy();
    const view = LampFace{ .origin = v(0, 0, 0), .direction = v(0, 0, 1), .near = 0.24, .far = 8 };
    try std.testing.expect(view.sees(v(4.6, 0, 4), 0.5));
    try std.testing.expect(!view.sees(v(4.8, 0, 4), 0.5));
    try std.testing.expect(view.sees(v(0, 0, 8.3), 0.31));
    try std.testing.expect(!view.sees(v(0, 0, -1), 0.30));
    var g = game.Game.fresh(area);
    for ([_]game.Action{ .swing, .heavy, .roll, .stagger }) |action| {
        g.action = action;
        g.duration = 1;
        for (0..25) |i| {
            g.timer = 1 - f(i) / 24;
            g.pos = v(0, 0, 0);
            var hero = Actors.init(&g, area).hero;
            const tip = hero.body.pt(hero.stroke.localEdge(1));
            g.pos = v(4 - tip.x, 0, 4 - tip.z);
            hero = Actors.init(&g, area).hero;
            try std.testing.expect(hero.inView(view));
        }
    }
    g.state = .dead;
    const fallen = Actors.init(&g, area).hero;
    const hand = fallen.body.pt(fallen.stroke.grip());
    const from_hand = LampFace{ .origin = height(hand, hand.y + 0.4), .direction = v(0, -1, 0), .near = 0.24, .far = 8 };
    try std.testing.expect(fallen.inView(from_hand));
}

fn fireClock(time: f32, bowl: arena.Brazier) f32 {
    return time + f(bowl.seed % 8191) * 0.007 + @mod(bowl.foot.x * 0.73 + bowl.foot.z * 0.47, tau);
}

const coal_count = 10;
const coal_bed_drop: f32 = 0.09;
const coal_spread: f32 = 0.09;
// Reaches every coal's rim and peak from the middle of the bed.
const coal_reach: f32 = coal_spread * @sqrt(@as(f32, coal_count - 1)) + 0.1;

fn coalBounds(bowl: arena.Brazier) paper.Bounds {
    return .{ .center = bowl.world(v(0, arena.brazier_lip_y - coal_bed_drop, 0)), .radius = coal_reach * bowl.scale };
}

pub fn drawCoals(time: f32, braziers: []const arena.Brazier, region: ?*const Region) void {
    for (braziers) |bowl| {
        if (bowl.kind != .brazier or !reachesRegion(region, coalBounds(bowl))) continue;
        const clock = fireClock(time, bowl);
        for (0..coal_count) |i| {
            const angle = f(i) * calc.golden_angle;
            const center = ring(v(0, arena.brazier_lip_y - coal_bed_drop, 0), coal_spread * @sqrt(f(i)), angle);
            const radius = 0.078 + 0.018 * @sin(angle);
            const coal = posedRing(5, bowl, center, radius);
            const peak = bowl.world(v(center.x + 0.024 * @cos(angle), center.y + 0.037, center.z));
            for (coal, 0..) |p, j| {
                const ember = 0.5 + 0.5 * @sin(clock * 2.3 + angle + f(j) * 0.7);
                tri(p, peak, coal[(j + 1) % coal.len], if (j == i % coal.len) tint(rgb(0xef6324), 0.7 + 0.3 * ember) else tint(rgb(0x573328), 0.65 + 0.45 * ember));
            }
        }
    }
}

fn solid(comptime rings: usize, comptime sides: usize, points: *const [rings][sides]V, colors: [rings]Color, forward: V) void {
    var inside = v(0, 0, 0);
    for (points) |row| for (row) |p| {
        inside = rl.math.vector3Add(inside, p);
    };
    inside = rl.math.vector3Scale(inside, 1 / f(rings * sides));
    for (0..rings - 1) |i| for (0..sides) |j| {
        const k = (j + 1) % sides;
        facet(.{ points[i][j], points[i][k], points[i + 1][k] }, .{ colors[i], colors[i], colors[i + 1] }, inside, forward);
        facet(.{ points[i][j], points[i + 1][k], points[i + 1][j] }, .{ colors[i], colors[i + 1], colors[i + 1] }, inside, forward);
    };
}

fn facesEye(corners: [3]V, inside: V, forward: V) bool {
    const a, const b, const c = corners;
    const n = paper.triNormal(a, b, c);
    const centroid = rl.math.vector3Scale(rl.math.vector3Add(a, rl.math.vector3Add(b, c)), 1.0 / 3.0);
    const outward = rl.math.vector3DotProduct(n, rl.math.vector3Subtract(centroid, inside));
    return outward * rl.math.vector3DotProduct(n, forward) < 0;
}

fn facet(corners: [3]V, colors: [3]Color, inside: V, forward: V) void {
    if (!facesEye(corners, inside, forward)) return;
    for (corners, colors) |p, color| paper.colorVertex(p, color);
}

test "a puff shows only the facets that face the eye, whatever their winding" {
    const points = blob(3, 7, v(1, 2, 3), v(0.3, 0.2, 0.25), 0.4);
    const forward = rl.math.vector3Normalize(v(0.2, -0.8, -0.6));
    const center = v(1, 2, 3);
    var shown: usize = 0;
    for (0..3) |i| for (0..7) |j| {
        const k = (j + 1) % 7;
        const corners = [3]V{ points[i][j], points[i][k], points[i + 1][k] };
        const reversed = [3]V{ corners[0], corners[2], corners[1] };
        try std.testing.expectEqual(facesEye(corners, center, forward), facesEye(reversed, center, forward));
        if (!facesEye(corners, center, forward)) continue;
        shown += 1;
        const centroid = rl.math.vector3Scale(rl.math.vector3Add(corners[0], rl.math.vector3Add(corners[1], corners[2])), 1.0 / 3.0);
        try std.testing.expect(rl.math.vector3DotProduct(rl.math.vector3Subtract(centroid, center), forward) < 0.05);
    };
    try std.testing.expect(shown > 0 and shown < 21);
}

fn blob(comptime bands: usize, comptime sides: usize, center: V, radii: V, turn: f32) [bands + 1][sides]V {
    var points: [bands + 1][sides]V = undefined;
    for (&points, 0..) |*row, i| {
        const theta = std.math.pi * f(i) / bands;
        const stagger: f32 = if (i % 2 == 1) 0.5 else 0;
        for (row, 0..) |*p, j| {
            const a = turn + tau * (f(j) + stagger) / sides;
            p.* = v(center.x + @sin(theta) * @cos(a) * radii.x, center.y + @cos(theta) * radii.y, center.z + @sin(theta) * @sin(a) * radii.z);
        }
    }
    return points;
}

const FireMote = struct {
    const count = 5;
    const curl_width: f32 = 0.08;
    const drift_x: f32 = 0.25;
    const drift_z: f32 = 0.13;
    const base_height: f32 = 0.13;
    const rise: f32 = 0.58;
    const rise_variation: f32 = 0.18;
    const width: f32 = 0.009;
    const tall_base: f32 = 1.35;
    const tall_gain: f32 = 1.1;
    const highest = rise + rise_variation;
    const half_x = drift_x / 2 + curl_width;
    const half_z = drift_z / 2 + curl_width;
    const radius = @sqrt(half_x * half_x + highest * highest / 4 + half_z * half_z) + width * @sqrt(2 + (tall_base + tall_gain) * (tall_base + tall_gain));
    const midpoint = v(drift_x / 2, base_height + highest / 2, -drift_z / 2);

    point: V,
    size: V,
    progress: f32,

    fn at(bowl: arena.Brazier, clock: f32, j: usize) FireMote {
        const a = f(j) * calc.golden_angle;
        const t = @mod(clock * (0.53 + 0.12 * @cos(a)) + f(j) / count, 1);
        const curl = a + t * 5;
        const offset = v(drift_x * t * t + curl_width * @sin(curl), base_height + (rise + rise_variation * @cos(a)) * t, -drift_z * t + curl_width * @cos(curl));
        const size = bowl.scale * (width + width * (1 - t));
        return .{ .point = paper.along(bowl.pos, offset, bowl.scale), .size = v(size, size * (tall_base + tall_gain * t), size), .progress = t };
    }

    fn bounds(bowl: arena.Brazier) paper.Bounds {
        return .{ .center = paper.along(bowl.pos, midpoint, bowl.scale), .radius = radius * bowl.scale };
    }
};

const FireMotes = struct {
    bounds: paper.Bounds,
    cubes: [FireMote.count]struct { bounds: paper.Bounds, size: V, color: Color },

    fn prepare(bowl: arena.Brazier, time: f32, sight: f32, region: ?*const Region) ?FireMotes {
        const bounds = FireMote.bounds(bowl);
        if (!reachesRegion(region, bounds)) return null;
        var motes = FireMotes{ .bounds = bounds, .cubes = undefined };
        const clock = fireClock(time, bowl);
        for (&motes.cubes, 0..) |*cube, j| {
            const mote = FireMote.at(bowl, clock, j);
            var color = particleColor(rgb(if (j % 3 == 0) 0xffce62 else 0xff8939), calc.arch(mote.progress));
            color.a = calc.toByte(calc.fromByte(color.a) * sight);
            cube.* = .{
                .bounds = cubeBounds(mote.point, mote.size),
                .size = mote.size,
                .color = color,
            };
        }
        return motes;
    }

    fn draw(motes: *const FireMotes, region: ?*const Region) void {
        if (!reachesRegion(region, motes.bounds)) return;
        for (&motes.cubes) |*cube| {
            if (reachesRegion(region, cube.bounds)) rl.drawCubeV(cube.bounds.center, cube.size, cube.color);
        }
    }
};

test "the fire emitter bound contains each moving mote and its cube" {
    const bowl = arena.brazierOf(.{ .kind = .brazier, .x = 2, .z = -3, .scale = 2 });
    const bounds = FireMote.bounds(bowl);
    for (0..100) |i| for (0..FireMote.count) |j| {
        const mote = FireMote.at(bowl, f(i) / 10, j);
        const box = cubeBounds(mote.point, mote.size);
        try std.testing.expect(rl.math.vector3Distance(bounds.center, box.center) + box.radius <= bounds.radius);
    };
}

fn cubeBounds(center: V, size: V) paper.Bounds {
    return .{ .center = center, .radius = 0.5 * rl.math.vector3Length(size) };
}

const Region = render_target.OrthoProjection;

pub fn reachesRegion(region: ?*const Region, b: paper.Bounds) bool {
    return Region.seesSphere(region, b.center, b.radius);
}

const Puff = struct { center: V, radii: V, turn: f32 };

const Layer = struct {
    shape: Shape,
    color: Color,
    depth: f32,

    const Shape = union(enum) { quad: [4]V, vapor: [4]V, puff: Puff, bubble: Puff };

    fn init(shape: Shape, color: Color, forward: V) Layer {
        const depth = switch (shape) {
            .quad, .vapor => |points| sum: {
                var depth: f32 = 0;
                for (points) |p| depth += rl.math.vector3DotProduct(p, forward);
                break :sum depth * 0.25;
            },
            .puff, .bubble => |puff| rl.math.vector3DotProduct(puff.center, forward),
        };
        return .{ .shape = shape, .color = color, .depth = depth };
    }

    fn vapor(center: V, right: V, up: V, color: Color, forward: V) Layer {
        return init(.{ .vapor = .{ center.add(up), center.add(right), center.subtract(up), center.subtract(right) } }, color, forward);
    }

    fn backFirst(_: void, a: Layer, b: Layer) bool {
        return a.depth > b.depth;
    }

    fn bounds(layer: Layer) paper.Bounds {
        return switch (layer.shape) {
            .quad, .vapor => |points| cornerBounds(&points),
            .puff, .bubble => |puff| .{ .center = puff.center, .radius = @max(puff.radii.x, puff.radii.y, puff.radii.z) },
        };
    }
};

const trail_segments = 8;
// The swept band runs from this share of the striking edge out to its end, narrowing toward the tail.
const trail_inner: f32 = 0.82;
const trail_narrow: f32 = 0.98;
const trail_glint = 0xf5e9ca;
const trail_alpha: f32 = 145;

// A swing's edge at each trail sample, newest first: inner then outer world point.
const TrailEdges = [trail_segments + 1][2]V;
const pincer_trails = @typeInfo(@typeInfo(@TypeOf(centipede.Pose.pincers)).@"fn".return_type.?).array.len;

fn appendTrail(edges: *const TrailEdges, opacity: f32, forward: V, layers: *std.ArrayListUnmanaged(Layer)) void {
    if (opacity <= 0) return;
    const taper = (trail_narrow - trail_inner) / (1 - trail_inner);
    for (0..trail_segments) |i| {
        const tail = f(i) / trail_segments;
        const age = f(i + 1) / trail_segments;
        var glint = rgb(trail_glint);
        glint.a = @intFromFloat(trail_alpha * (1 - tail) * opacity);
        layers.appendAssumeCapacity(Layer.init(.{ .quad = .{
            rl.math.vector3Lerp(edges[i][0], edges[i][1], taper * tail), edges[i][1],
            edges[i + 1][1],                                             rl.math.vector3Lerp(edges[i + 1][0], edges[i + 1][1], taper * age),
        } }, glint, forward));
    }
}

fn appendSwoosh(g: *const game.Game, forward: V, layers: *std.ArrayListUnmanaged(Layer), space: enum { world, preview }) void {
    if (g.action.strike() == null) return;
    const t = g.actionProgress();
    const start = if (g.action == .heavy) melee.heavy_start else melee.light_start;
    const end = if (g.action == .heavy) melee.heavy_end else melee.light_end;
    if (t <= start or t >= end) return;
    const breath = g.motion.breathLift();
    var edges: TrailEdges = undefined;
    for (&edges, 0..) |*edge, i| {
        const earlier = @max(start, t - f(i) / trail_segments * game.trail_fraction);
        var stroke = heroStroke(g, earlier);
        stroke.reach = melee.swipeReach(g.attack_weapon, stroke.reach);
        var body = heroBody(g, earlier, stroke);
        if (space == .world and i > 0) body.pos = g.attackRootAt(earlier);
        const blade = stroke.fittedBlade(g.attack_left, breath);
        for (edge, [_]f32{ trail_inner, 1 }) |*out, fraction| {
            out.* = body.pt(blade.point(fraction));
        }
    }
    appendTrail(&edges, calc.window(t, start, start + 0.025, end - 0.038, end), forward, layers);
}

// How long a foe's fast swing has been under way, and since it landed, in seconds.
const FoeSwing = struct { family: game.SwipeFamily, into: f32, after: f32, trail: f32 };

fn foeSwing(foe: game.Foe) ?FoeSwing {
    const swipe = foe.swipe() orelse return null;
    const family = swipe.family;
    const blow = foe.attack();
    const fast_from: f32 = switch (family) {
        .pib => pib_slam_start,
        .golem => game.golemCommit(foe.golemBlow().?),
        .twinned_centipede => centipede.snapStart(blow.lunge > 0),
    };
    const trail = game.trail_fraction * blow.tell;
    const swing = blow.tell * (1 - fast_from);
    return switch (swipe.phase) {
        .windup => if (foe.attackProgress() <= fast_from) null else .{ .family = family, .into = blow.tell * (foe.attackProgress() - fast_from), .after = 0, .trail = trail },
        .recover => recovering: {
            const after = blow.recover * foe.recoverProgress();
            break :recovering if (after >= trail) null else .{ .family = family, .into = swing + after, .after = after, .trail = trail };
        },
    };
}

// The foe as it stood `seconds` earlier in its blow, stepping back from recovery into the windup.
fn rewound(foe: game.Foe, seconds: f32) game.Foe {
    var past = foe;
    const blow = foe.attack();
    if (past.state == .recover) {
        const after = blow.recover * foe.recoverProgress();
        if (seconds <= after) {
            past.timer += seconds;
            return past;
        }
        past.state = .windup;
        past.setWindupProgress(1 - (seconds - after) / blow.tell);
        return past;
    }
    past.timer += seconds;
    return past;
}

fn foeEdges(family: game.SwipeFamily, foe: game.Foe, anchor: ?centipede.Head, time: f32, area: *arena.Arena) std.BoundedArray([2]V, pincer_trails) {
    const fractions = [2]f32{ trail_inner, 1 };
    var edges = std.BoundedArray([2]V, pincer_trails){};
    var past = foe;
    if (anchor) |at| {
        past.pos = at.pos;
        past.face = at.face;
    }
    switch (family) {
        .pib => edges.appendAssumeCapacity(pibPose(past, area).bladePoints(fractions)),
        .golem => edges.appendAssumeCapacity(golem.swingPoints(golem.of(past, time), past.golemBlow().?, fractions)),
        .twinned_centipede => {
            const pose = foe.centipedePose();
            for (pose.pincers(anchor orelse foe.centipedeHead(), pose.lead)) |jaw| {
                edges.appendAssumeCapacity(.{ rl.math.vector3Lerp(jaw[1], jaw[2], 0.52), jaw[2] });
            }
        },
    }
    return edges;
}

fn appendFoeSwooshes(g: *const game.Game, visibility: *const [game.foe_slots]f32, forward: V, layers: *std.ArrayListUnmanaged(Layer), area: *arena.Arena) void {
    for (&g.foes, visibility, &g.foe_trails) |*foe, shown, *motion| {
        if (shown == 0) continue;
        const swing = foeSwing(foe.*) orelse continue;
        var edges: [pincer_trails]TrailEdges = undefined;
        var count: usize = pincer_trails;
        for (0..trail_segments + 1) |i| {
            const back = @min(swing.into, f(i) / trail_segments * swing.trail);
            const at = foeEdges(swing.family, rewound(foe.*, back), motion.previous(foe, back), g.time - back, area);
            count = @min(count, at.len);
            for (at.constSlice(), 0..) |edge, j| edges[j][i] = edge;
        }
        const opacity = calc.ramp(swing.into, 0, swing.trail) * (1 - calc.ramp(swing.after, 0, swing.trail));
        for (edges[0..count]) |*edge| appendTrail(edge, shown * opacity, forward, layers);
    }
}

test "twinned centipede pincer trails follow both tips and fade with the foe" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.clearFoes();
    const foe = &g.foes[0];
    foe.* = .spawn(.twinned_centipede, g.pos);
    foe.state = .windup;
    var visibility: [game.foe_slots]f32 = @splat(0);
    var buffer: [2 * trail_segments]Layer = undefined;
    var layers = std.ArrayListUnmanaged(Layer).initBuffer(&buffer);
    const forward = v(0, 0, 1);
    foe.setWindupProgress(centipede.snapStart(false));
    visibility[0] = 1;
    appendFoeSwooshes(&g, &visibility, forward, &layers, area);
    try std.testing.expectEqual(@as(usize, 0), layers.items.len);
    foe.setWindupProgress(0.96);
    appendFoeSwooshes(&g, &visibility, forward, &layers, area);
    try std.testing.expectEqual(2 * trail_segments, layers.items.len);
    const alpha = layers.items[0].color.a;
    try std.testing.expect(alpha > 0);
    const tips = foeEdges(.twinned_centipede, foe.*, null, g.time, area);
    for (tips.constSlice(), 0..) |edge, side| {
        try std.testing.expectEqual(edge[1], layers.items[side * trail_segments].shape.quad[1]);
    }
    layers.clearRetainingCapacity();
    visibility[0] = 0.5;
    appendFoeSwooshes(&g, &visibility, forward, &layers, area);
    try std.testing.expectApproxEqAbs(@as(f32, @floatFromInt(alpha)) / 2, @as(f32, @floatFromInt(layers.items[0].color.a)), 1);
    layers.clearRetainingCapacity();
    foe.state = .recover;
    foe.setRecoverProgress(1);
    appendFoeSwooshes(&g, &visibility, forward, &layers, area);
    try std.testing.expectEqual(@as(usize, 0), layers.items.len);
    const vision = @import("vision.zig");
    var fade = vision.TerrainFade{};
    defer fade.deinit();
    var actors: Actors = undefined;
    g.vision.fillRows(0, vision.side, .blank);
    _ = fade.update(&g.vision, 0, 1);
    actors.prepare(&g, &fade, null, area);
    try std.testing.expect(actors.foes[0] == null);
    g.vision.fillRows(0, vision.side, .white);
    const duration = vision.TerrainFade.seconds;
    _ = fade.update(&g.vision, duration * 0.5, 1);
    actors.prepare(&g, &fade, null, area);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), actors.visibility[0], 0.005);
    _ = fade.update(&g.vision, duration, 1);
    g.vision.fillRows(0, vision.side, .blank);
    _ = fade.update(&g.vision, duration * 1.5, 1);
    actors.prepare(&g, &fade, null, area);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), actors.visibility[0], 0.005);
    g.vision.revealAll();
    foe.hp = 0;
    foe.slain = centipede.corpse_hold + centipede.fade_time / 2;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), Actors.init(&g, area).visibility[0], 0.001);
    foe.slain = centipede.corpse_hold + centipede.fade_time;
    try std.testing.expect(Actors.init(&g, area).foes[0] == null);
}

pub fn previewSwoosh(g: *const game.Game, camera: rl.Camera3D) void {
    var buffer: [trail_segments]Layer = undefined;
    var layers = std.ArrayListUnmanaged(Layer).initBuffer(&buffer);
    const forward = render_target.cameraForward(camera);
    appendSwoosh(g, forward, &layers, .preview);
    std.sort.block(Layer, layers.items, {}, Layer.backFirst);
    paintLayers(layers.items, forward, null);
}

fn paintLayers(layers: []const Layer, forward: V, region: ?*const Region) void {
    const vapor_rim = comptime rim: {
        var directions: [9]rl.Vector2 = undefined;
        for (&directions, 0..) |*d, k| {
            const a = tau * f(k) / (directions.len - 1);
            d.* = .{ .x = @cos(a), .y = @sin(a) };
        }
        break :rim directions;
    };
    for (layers) |layer| if (region == null or reachesRegion(region, layer.bounds())) switch (layer.shape) {
        .quad => |p| quad(p[0], p[1], p[2], p[3], layer.color),
        .puff => |puff| {
            const points = blob(2, 5, puff.center, puff.radii, puff.turn);
            rl.gl.rlBegin(rl.gl.rl_triangles);
            solid(points.len, points[0].len, &points, @splat(layer.color), forward);
            rl.gl.rlEnd();
        },
        .bubble => |bubble| @call(.never_inline, paintWaterBubble, .{ bubble, calc.fromByte(layer.color.a), forward }),
        .vapor => |p| {
            const gl = rl.gl;
            const center = rl.math.vector3Scale(rl.math.vector3Add(p[0], p[2]), 0.5);
            const up = rl.math.vector3Subtract(p[0], center);
            const right = rl.math.vector3Subtract(p[1], center);
            const c = layer.color;
            const center_color = tint(c, 0.82);
            var rim: [vapor_rim.len]paper.FeatherEdge = undefined;
            for (&rim, vapor_rim) |*vertex, d| {
                const edge = rl.math.vector3Add(rl.math.vector3Scale(right, d.x), rl.math.vector3Scale(up, d.y));
                const sun = 0.55 * d.y - 0.35 * d.x;
                vertex.* = .{
                    .inner = paper.along(center, edge, 0.57 + 0.11 * d.x * d.y),
                    .outer = rl.math.vector3Add(center, edge),
                    .color = tint(c, 1.0 + 0.38 * sun),
                };
                vertex.color.a = @intFromFloat(f(c.a) * (0.76 + 0.21 * sun));
            }
            gl.rlBegin(gl.rl_triangles);
            for (rim[0 .. rim.len - 1], rim[1..]) |a, b| {
                paper.featheredSector(center, center_color, c, a, b);
            }
            gl.rlEnd();
        },
    };
}

fn paintWaterBubble(bubble: Puff, opacity: f32, forward: V) void {
    const sides = 12;
    const rows = 4;
    const points = blob(2 * (rows - 1), sides, bubble.center, bubble.radii, bubble.turn);
    const toward_eye = forward.scale(-1);
    const shine = rl.math.vector3Normalize(toward_eye.add(v(-0.56, 0.92, 0.25)));
    var shades: [rows][sides]Color = undefined;
    for (&shades, points[0..rows]) |*strip, positions| for (strip, positions) |*color, point| {
        const d = point.subtract(bubble.center);
        const r = bubble.radii;
        const normal = rl.math.vector3Normalize(v(d.x / (r.x * r.x), d.y / (r.y * r.y), d.z / (r.z * r.z)));
        const rim = calc.ease(1 - rl.math.vector3DotProduct(normal, toward_eye), 0.30, 1);
        const highlight = calc.ease(rl.math.vector3DotProduct(normal, shine), 0.80, 1);
        const light = @max(0.55 * rim, highlight);
        color.* = Color.init(
            calc.toByte(std.math.lerp(0.30, 0.92, light)),
            calc.toByte(std.math.lerp(0.44, 0.94, light)),
            calc.toByte(std.math.lerp(0.27, 0.74, light)),
            calc.toByte(opacity * (0.16 + 0.33 * rim + 0.52 * highlight)),
        );
    };
    rl.gl.rlBegin(rl.gl.rl_triangles);
    defer rl.gl.rlEnd();
    for (0..rows - 1) |i| {
        const top = &points[i];
        const bottom = &points[i + 1];
        const upper = &shades[i];
        const lower = &shades[i + 1];
        for (0..sides) |j| {
            const k = (j + 1) % sides;
            facet(.{ top[j], top[k], bottom[k] }, .{ upper[j], upper[k], lower[k] }, bubble.center, forward);
            facet(.{ top[j], bottom[k], bottom[j] }, .{ upper[j], lower[k], lower[j] }, bubble.center, forward);
        }
    }
}

const VisibleProjectile = struct {
    index: usize,
    bounds: paper.Bounds,
    opacity: f32,

    fn List(comptime field: []const u8) type {
        return std.BoundedArray(VisibleProjectile, @typeInfo(@FieldType(@FieldType(game.Game, field), "buffer")).array.len);
    }

    fn prepare(out: anytype, shots: anytype, comptime shape: enum { spine, arrow, firebolt }, g: *const game.Game, area: *arena.Arena, region: ?*const Region, fade: ?*const @import("vision.zig").TerrainFade) void {
        out.len = 0;
        for (shots, 0..) |*shot, i| {
            const tip = shot.flight.tip;
            const bounds = switch (shape) {
                .spine => paper.Bounds{ .center = tip, .radius = spine_streak_length },
                .arrow => paper.Bounds{ .center = tip, .radius = bow.arrow_length },
                .firebolt => cylinderBounds(tip, fireboltTail(shot), 0.105),
            };
            if (!reachesRegion(region, bounds)) continue;
            const opacity = visibleOpacity(g, tip, shot.opacity(), fade, area);
            if (opacity > 0) out.appendAssumeCapacity(.{ .index = i, .bounds = bounds, .opacity = opacity });
        }
    }
};

const Vapor = struct {
    peak: f32,
    rise: f32,
    fade_fraction: f32 = 0.78,
    shades: [3]u24,

    fn of(kind: @import("fx.zig").Kind) ?Vapor {
        return switch (kind) {
            .cave_smoke => .{ .peak = 0.42, .rise = 0.14, .shades = .{ 0xa89a89, 0x786f65, 0x978271 } },
            .murk_gas => .{ .peak = 0.34, .rise = 0.09, .fade_fraction = 0.37, .shades = .{ 0xc6cc87, 0x9da765, 0xb1bd73 } },
            else => null,
        };
    }
};

pub const EffectLayers = struct {
    const Effects = @import("fx.zig").Effects;
    const puffs_per_fire = 6;
    const wisps = 45;
    const wisp_inner: f32 = 0.10;
    const wisp_outer: f32 = 0.74;
    const wisp_reach_pulse: f32 = 0.06;
    const wisp_size: f32 = 0.19;
    const wisp_size_range: f32 = 0.14;
    const wisp_size_pulse: f32 = 0.045;
    const wisp_height: f32 = 0.20;
    const wisp_height_range: f32 = 0.48;
    const wisp_height_pulse: f32 = 0.17;
    const wisp_width: f32 = 1.18;
    const wisp_width_pulse: f32 = 0.12;
    buffer: [arena.max_drawn_braziers * puffs_per_fire + (1 + pincer_trails * game.foe_slots) * trail_segments + game.gas_slots * wisps + Effects.particle_capacity + Effects.belch_capacity]Layer = undefined,
    fire_motes: std.BoundedArray(FireMotes, arena.max_drawn_braziers),
    particles: std.BoundedArray(VisibleParticle, Effects.particle_capacity),
    stains: std.BoundedArray(usize, @typeInfo(@FieldType(Effects, "stains")).array.len),
    spines: VisibleProjectile.List("spines"),
    arrows: VisibleProjectile.List("shots"),
    firebolts: VisibleProjectile.List("firebolts"),
    count: usize = 0,
    forward: V = v(0, 0, 1),

    fn gasBounds(pos: V, spread: f32) paper.Bounds {
        const low = @min(wisp_height, bloat_model.burst_height);
        const high = @max(wisp_height + wisp_height_range + 2 * wisp_height_pulse, bloat_model.burst_height);
        const half = (high - low) * 0.5;
        const reach = (wisp_inner + wisp_outer + wisp_reach_pulse) * spread;
        const width = (wisp_size + wisp_size_range + wisp_size_pulse) * (wisp_width + wisp_width_pulse) * spread;
        return .{ .center = pos.add(v(0, low + half, 0)), .radius = @sqrt(reach * reach + half * half) + width };
    }

    pub fn prepare(effects: *EffectLayers, g: *const game.Game, camera: rl.Camera3D, braziers: []const arena.Brazier, foe_visibility: *const [game.foe_slots]f32, area: *arena.Arena, region: ?*const Region, fade: ?*const @import("vision.zig").TerrainFade) void {
        var layers = std.ArrayListUnmanaged(Layer).initBuffer(&effects.buffer);
        effects.fire_motes.len = 0;
        effects.particles.len = 0;
        effects.stains.len = 0;
        VisibleProjectile.prepare(&effects.spines, g.spines.constSlice(), .spine, g, area, region, fade);
        VisibleProjectile.prepare(&effects.arrows, g.shots.constSlice(), .arrow, g, area, region, fade);
        VisibleProjectile.prepare(&effects.firebolts, g.firebolts.constSlice(), .firebolt, g, area, region, fade);
        for (&g.fx.stains, 0..) |*stain, i| {
            if (stain.life <= 0) continue;
            effects.stains.appendAssumeCapacity(i);
        }
        const view = render_target.cameraBasis(camera);
        const forward = view.forward;
        const right = view.right;
        const up = view.up;
        for (&g.fx.belches) |*b| {
            if (b.life <= 0) continue;
            const progress = b.progress();
            const size = b.size * std.math.lerp(0.18, 1, calc.ease(progress, 0, 1));
            if (!reachesRegion(region, .{ .center = b.pos, .radius = size })) continue;
            const visible = visibleOpacity(g, b.pos, calc.ease(progress, 0, 0.22), fade, area);
            const color = Color.init(255, 255, 255, calc.toByte(visible));
            if (color.a != 0) layers.appendAssumeCapacity(Layer.init(.{ .bubble = .{ .center = b.pos, .radii = v(size, size * 0.73, size * 0.92), .turn = b.pos.x + b.pos.z } }, color, forward));
        }
        for (&g.gas) |*cloud| {
            if (cloud.remaining == 0) continue;
            const age = cloud.age();
            const spread = cloud.radius();
            if (region != null and !reachesRegion(region, gasBounds(cloud.pos, spread))) continue;
            const settle = 1 / (1 + age * age * 3);
            const remaining = cloud.timeLeft();
            var prng = std.Random.DefaultPrng.init(cloud.seed);
            const rng = prng.random();
            var density_prng = std.Random.DefaultPrng.init(~cloud.seed);
            const densities = density_prng.random();
            for (0..wisps) |i| {
                const axis = tau * rng.float(f32);
                const roll = tau * rng.float(f32) + age * (0.35 + 0.65 * rng.float(f32));
                const bearing = axis + 0.35 * @sin(roll);
                const reach = wisp_inner + wisp_outer * @sqrt((f(i) + rng.float(f32)) / wisps) + wisp_reach_pulse * @sin(roll);
                const r = spread * reach;
                const size = spread * (wisp_size + wisp_size_range * rng.float(f32) + wisp_size_pulse * @cos(roll));
                const base = wisp_height + wisp_height_range * rng.float(f32) + wisp_height_pulse * (1 + @sin(roll));
                const dissipate = std.math.clamp((remaining - 1.2 * rng.float(f32)) / (1.6 + 2.4 * rng.float(f32)), 0, 1);
                const p = v(cloud.pos.x + r * @cos(bearing), cloud.pos.y + std.math.lerp(base, bloat_model.burst_height, settle), cloud.pos.z + r * @sin(bearing));
                const dx = rl.math.vector3Scale(right, size * (wisp_width + wisp_width_pulse * @sin(roll)));
                const dy = rl.math.vector3Scale(up, size * (0.62 + 0.27 * settle + 0.10 * @cos(roll)));
                var color = rgb(switch (i % 5) {
                    0, 2 => 0x75465f,
                    1, 3 => 0xb77caa,
                    else => 0xcfa7ba,
                });
                const density = calc.between(densities, 0.16, 0.90);
                const opacity = density * (0.84 + 0.16 * @cos(roll)) * (1 - 0.23 * reach);
                const sight = g.vision.renderOpacity(g.pos, p, fade, area);
                color.a = calc.toByte(opacity * dissipate * sight);
                if (color.a == 0) continue;
                layers.appendAssumeCapacity(Layer.vapor(p, dx, dy, color, forward));
            }
        }
        for (&g.fx.particles, 0..) |*p, i| {
            if (p.life <= 0) continue;
            const vapor = Vapor.of(p.kind) orelse {
                const fade_in = if (p.kind == .landing_dust or p.kind == .stone_chip)
                    calc.ease(p.max_life - p.life, 0, 0.045)
                else
                    1;
                const opacity = fade_in * g.vision.renderOpacity(g.pos, p.pos, fade, area);
                if (opacity > 0) {
                    if (VisibleParticle.prepare(i, p, opacity, area, region)) |visible| effects.particles.appendAssumeCapacity(visible);
                }
                continue;
            };
            const age = p.max_life - p.life;
            const progress = age / p.max_life;
            const size = p.size * (0.52 + 1.26 * progress);
            const bounds = paper.Bounds{ .center = p.pos, .radius = size };
            if (!reachesRegion(region, bounds)) continue;
            const sight = g.vision.renderOpacity(g.pos, p.pos, fade, area);
            const opacity = vapor.peak * calc.ease(age, 0, vapor.rise) * calc.ease(1 - progress, 0, vapor.fade_fraction) * sight;
            var color = rgb(vapor.shades[if (p.seed < 2.2) 0 else if (p.seed < 4.4) 1 else 2]);
            color.a = calc.toByte(opacity);
            if (color.a == 0) continue;
            const dx = right.scale(size);
            const dy = up.scale(size * (0.66 + 0.12 * @sin(p.seed)));
            layers.appendAssumeCapacity(Layer.vapor(p.pos, dx, dy, color, forward));
        }
        for (braziers) |bowl| {
            const sight = g.vision.renderOpacity(g.pos, bowl.pos, fade, area);
            if (sight == 0) continue;
            if (region == null or reachesRegion(region, smokeBounds(bowl))) appendSmoke(bowl, g.time, sight, forward, &layers);
            if (FireMotes.prepare(bowl, g.time, sight, region)) |motes| effects.fire_motes.appendAssumeCapacity(motes);
        }
        appendSwoosh(g, forward, &layers, .world);
        appendFoeSwooshes(g, foe_visibility, forward, &layers, area);
        std.sort.block(Layer, layers.items, {}, Layer.backFirst);
        effects.count = layers.items.len;
        effects.forward = forward;
    }

    pub fn draw(effects: *const EffectLayers, g: *const game.Game, area: *arena.Arena, region: ?*const Region, actors: *const Actors) void {
        const fade = actors.fade;
        drawStains(g, effects.stains.constSlice(), region, fade);
        drawSpines(g, effects.spines.constSlice(), region, effects.forward);
        drawArrows(g, effects.arrows.constSlice(), region);
        drawFirebolts(g, effects.firebolts.constSlice(), region);
        const glint = g.bowGlint();
        if (glint > 0) drawBowGlint(glint, actors.rig.bowGlintPoint(), effects.forward, region);
        drawParticles(g, effects.particles.constSlice(), effects.forward, region);
        drawRegalHealing(g, actors, area, effects.forward, region);
        drawCentipedeEyes(actors, effects.forward, region);
        for (effects.fire_motes.constSlice()) |*motes| motes.draw(region);
        paintLayers(effects.buffer[0..effects.count], effects.forward, region);
    }

    const smoke_source: f32 = 0.24;
    const smoke_scale: f32 = 1.5;
    const smoke_rate: f32 = 0.2;
    const smoke_source_extent = v(0.1, 0.06, 0.1);
    const smoke_drift = v(1.45, 2.4, 0.55);
    const smoke_sway: f32 = 0.34;
    const smoke_sway_depth: f32 = 0.4;
    const smoke_billow: f32 = 0.4;
    const smoke_expansion: f32 = 1.4;
    const max_puff_radius: f32 = 0.235;
    const puff_stretch: f32 = 1.2;
    const smoke_opacity: f32 = 0.095;
    const smoke_hot = rgb(0x6b5d50);
    const smoke_warm = rgb(0x625f5c);
    const smoke_cold = rgb(0x5a5b61);

    fn smokePoint(bowl: arena.Brazier, local: V) V {
        return paper.along(height(bowl.pos, bowl.pos.y - 0.05 * bowl.scale), local, smoke_scale * bowl.scale);
    }

    fn smokeBounds(bowl: arena.Brazier) paper.Bounds {
        const max_billow = smoke_billow + smoke_expansion;
        const half_drift = smoke_drift.scale(0.5);
        const extent = half_drift.add(smoke_source_extent.scale(max_billow)).add(v(smoke_sway, 0, smoke_sway * smoke_sway_depth));
        const puff = max_puff_radius * puff_stretch * max_billow * bowl.fire().smoke;
        return .{
            .center = smokePoint(bowl, half_drift.add(v(0, smoke_source, 0))),
            .radius = (rl.math.vector3Length(extent) + puff) * smoke_scale * bowl.scale,
        };
    }

    fn appendSmoke(bowl: arena.Brazier, time: f32, sight: f32, forward: V, layers: *std.ArrayListUnmanaged(Layer)) void {
        var prng = std.Random.DefaultPrng.init(bowl.seed +% 1);
        const rng = prng.random();
        const clock = fireClock(time, bowl);
        for (0..puffs_per_fire) |j| {
            const seed = (f(j) + 0.55 * rng.float(f32)) / puffs_per_fire;
            const r = calc.between(rng, 0.135, max_puff_radius);
            const shape = v(r, r * calc.between(rng, 0.72, 0.98), r * calc.between(rng, 0.85, puff_stretch));
            const source = v(smoke_source_extent.x * (rng.float(f32) * 2 - 1), smoke_source_extent.y * (rng.float(f32) * 2 - 1), smoke_source_extent.z * (rng.float(f32) * 2 - 1));
            const turn = rng.float(f32) * tau;
            const life = @mod(clock * smoke_rate + seed, 1);
            const billow = smoke_billow + smoke_expansion * life;
            const sway = @sin(clock * 0.63 + seed * 23) * smoke_sway * life;
            const local = v(
                source.x * billow + life * life * smoke_drift.x + sway,
                smoke_source + source.y * billow + life * smoke_drift.y,
                source.z * billow + life * life * smoke_drift.z - sway * smoke_sway_depth,
            );
            var color = if (seed < 0.3) smoke_hot else if (seed < 0.65) smoke_warm else smoke_cold;
            color.a = calc.toByte(sight * smoke_opacity * calc.ease(life, 0, 0.1) * (1 - calc.ease(life, 0.22, 0.9)));
            if (color.a == 0) continue;
            const radii = rl.math.vector3Scale(shape, billow * smoke_scale * bowl.scale * bowl.fire().smoke);
            layers.appendAssumeCapacity(Layer.init(.{ .puff = .{ .center = smokePoint(bowl, local), .radii = radii, .turn = turn } }, color, forward));
        }
    }
};

test "every effect layer's bounds hold the points it paints" {
    var g = game.Game{};
    g.gas[0] = .{ .remaining = game.GasCloud.lifetime };
    const camera = game.playCamera(g.pos, 10);
    const area = try arena.testArena();
    defer area.destroy();
    var effects: EffectLayers = undefined;
    effects.prepare(&g, camera, area.braziers(), &@splat(1), area, null, null);
    var puffs: usize = 0;
    for (effects.buffer[0..effects.count]) |layer| {
        const b = layer.bounds();
        switch (layer.shape) {
            .puff, .bubble => |puff| {
                puffs += 1;
                for (blob(2, 5, puff.center, puff.radii, puff.turn)) |row| for (row) |p| try std.testing.expect(rl.math.vector3Distance(p, b.center) <= b.radius + 1e-5);
            },
            .vapor, .quad => |points| {
                const up = rl.math.vector3Subtract(points[0], b.center);
                const right = rl.math.vector3Subtract(points[1], b.center);
                for (0..16) |k| {
                    const a = tau * f(k) / 16;
                    const rim = rl.math.vector3Add(b.center, rl.math.vector3Add(rl.math.vector3Scale(right, @cos(a)), rl.math.vector3Scale(up, @sin(a))));
                    if (layer.shape == .vapor) try std.testing.expect(rl.math.vector3Distance(rim, b.center) <= b.radius + 1e-5);
                }
                for (points) |p| try std.testing.expect(rl.math.vector3Distance(p, b.center) <= b.radius + 1e-5);
            },
        }
    }
    try std.testing.expect(puffs > 0 and effects.count > puffs);
}

test "a fire's smoke bounds enclose every puff throughout its cycle" {
    for ([_]@import("world.zig").Kind{ .brazier, .standing_torch, .wall_torch }) |kind| {
        var buffer: [EffectLayers.puffs_per_fire]Layer = undefined;
        var layers = std.ArrayListUnmanaged(Layer).initBuffer(&buffer);
        var puff_count: usize = 0;
        for (0..12) |seed| {
            const bowl = arena.brazierOf(.{ .kind = kind, .x = 1, .z = 2, .scale = 1.8, .lean = 15, .seed = seed });
            const bounds = EffectLayers.smokeBounds(bowl);
            for (0..60) |sample| {
                layers.clearRetainingCapacity();
                EffectLayers.appendSmoke(bowl, f(sample) / 12, 1, v(0, 0, 1), &layers);
                for (layers.items) |layer| {
                    const puff = layer.bounds();
                    try std.testing.expect(rl.math.vector3Distance(puff.center, bounds.center) + puff.radius <= bounds.radius);
                    puff_count += 1;
                }
            }
        }
        try std.testing.expect(puff_count > 0);
    }
}

test "a foe's fast blow leaves the hero's swipe trail behind its striking edge, fading in and out" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game{};
    const camera = game.playCamera(g.pos, 10);
    var effects: EffectLayers = undefined;
    for ([_]struct { kind: game.FoeKind, blow: u8, fast_from: f32 }{
        .{ .kind = .pib, .blow = 0, .fast_from = pib_slam_start },
        .{ .kind = .golem, .blow = game.GolemBlow.whack.index(), .fast_from = game.golemCommit(.whack) },
        .{ .kind = .golem, .blow = game.GolemBlow.sweep.index(), .fast_from = game.golemCommit(.sweep) },
        .{ .kind = .golem, .blow = game.GolemBlow.slam.index(), .fast_from = game.golemCommit(.slam) },
        .{ .kind = .golem, .blow = game.GolemBlow.punch.index(), .fast_from = game.golemCommit(.punch) },
    }) |case| {
        var foe = game.Foe.spawn(case.kind, v(2, 0, 3));
        foe.state = .windup;
        foe.blow = case.blow;
        const trail = game.trail_fraction * foe.attack().tell;
        var alphas: [5]u8 = undefined;
        for ([_]f32{ case.fast_from - 0.01, case.fast_from + 0.25 * trail / foe.attack().tell, 1, 0.5 * trail, 1.01 * trail }, &alphas, 0..) |at, *alpha, i| {
            if (i < 3) foe.setWindupProgress(at) else {
                foe.state = .recover;
                foe.setRecoverProgress(at / foe.attack().recover);
            }
            g.foes[0] = foe;
            effects.prepare(&g, camera, &.{}, &@splat(1), area, null, null);
            alpha.* = 0;
            for (effects.buffer[0..effects.count]) |layer| alpha.* = @max(alpha.*, layer.color.a);
            if (i == 2) {
                const edges = foeEdges(foe.swipe().?.family, foe, null, g.time, area);
                const outer = edges.constSlice()[0][1];
                var touches = false;
                for (effects.buffer[0..effects.count]) |layer| touches = touches or rl.math.vector3Distance(layer.shape.quad[1], outer) < 1e-4;
                try std.testing.expect(touches);
            }
            effects.prepare(&g, camera, &.{}, &@splat(0), area, null, null);
            try std.testing.expectEqual(@as(usize, 0), effects.count);
        }
        try std.testing.expect(alphas[0] == 0 and alphas[4] == 0);
        try std.testing.expect(alphas[1] > 0 and alphas[1] < alphas[2] and alphas[3] > 0 and alphas[3] < alphas[2]);
    }
}

test "a recovering pib charge does not leave a chop trail" {
    var foe = game.Foe.spawn(.pib, v(2, 0, 3));
    foe.state = .recover;
    foe.timer = foe.attack().recover;
    try std.testing.expect(foeSwing(foe) != null);
    foe.dash_recovery = true;
    try std.testing.expect(foeSwing(foe) == null);
}

test "fading gas submits only wisps with visible opacity" {
    var g = game.Game{};
    defer g.deinit();
    g.vision.revealAll();
    g.gas[0] = .{ .remaining = game.GasCloud.lifetime };
    const camera = game.playCamera(g.pos, 10);
    const area = try arena.testArena();
    defer area.destroy();
    var effects: EffectLayers = undefined;
    effects.prepare(&g, camera, &.{}, &@splat(1), area, null, null);
    try std.testing.expectEqual(EffectLayers.wisps, effects.count);
    g.gas[0].remaining = 1;
    effects.prepare(&g, camera, &.{}, &@splat(1), area, null, null);
    try std.testing.expect(effects.count < EffectLayers.wisps);
    for (effects.buffer[0..effects.count]) |layer| try std.testing.expect(layer.color.a > 0);
}

test "offscreen gas skips preparation and the cull bounds contain every wisp" {
    const area = try arena.testArena();
    defer area.destroy();
    const camera = game.playCamera(v(0, 0, 0), 10);
    const region = Region.init(rl.math.matrixIdentity());
    var g = game.Game{};
    defer g.deinit();
    g.vision.revealAll();
    var effects: EffectLayers = undefined;
    const ticks = game.GasCloud.lifetime;
    for ([_]u16{ ticks, ticks * 7 / 8, ticks / 2, ticks / 4 }, 0..) |remaining, seed| {
        g.gas[0] = .{ .remaining = remaining, .seed = @intCast(seed), .pos = v(20, 0, 0) };
        const bounds = EffectLayers.gasBounds(g.gas[0].pos, g.gas[0].radius());
        effects.prepare(&g, camera, &.{}, &@splat(1), area, null, null);
        try std.testing.expect(effects.count > 0);
        for (effects.buffer[0..effects.count]) |layer| {
            const wisp = layer.bounds();
            try std.testing.expect(rl.math.vector3Distance(wisp.center, bounds.center) + wisp.radius <= bounds.radius);
        }
        effects.prepare(&g, camera, &.{}, &@splat(1), area, &region, null);
        try std.testing.expectEqual(@as(usize, 0), effects.count);
    }
}

test "gas wisps track intermediate sight opacity in both directions" {
    const Fade = @import("vision.zig").TerrainFade;
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game{};
    g.gas[0] = .{ .remaining = game.GasCloud.lifetime };
    const camera = game.playCamera(g.pos, 10);
    var effects: EffectLayers = undefined;
    var mask: Fade = .{};
    defer mask.deinit();
    _ = mask.update(&g.vision, 0, 0);
    var full: [EffectLayers.wisps]u8 = undefined;
    for ([_]u8{ 255, 128, 0, 128, 255 }) |sight| {
        @memset(mask.pixels, .{ .r = 0, .g = 0, .b = 0, .a = sight });
        effects.prepare(&g, camera, &.{}, &@splat(1), area, null, &mask);
        if (sight == 0) {
            try std.testing.expectEqual(@as(usize, 0), effects.count);
            continue;
        }
        try std.testing.expectEqual(full.len, effects.count);
        for (effects.buffer[0..effects.count], &full) |layer, *a| {
            if (sight == 255) a.* = layer.color.a else {
                try std.testing.expect(layer.color.a > 0 and layer.color.a < a.*);
            }
        }
    }
}

const stain_rim = rim: {
    var points: [6]V = undefined;
    for (&points, 0..) |*point, i| {
        const angle = tau * f(i) / points.len;
        point.* = v(@cos(angle), 0, @sin(angle));
    }
    break :rim points;
};

const slam_rim = rim: {
    const along_edge = [_]f32{ 0.28, 0.69, 0.42, 0.73, 0.35, 0.55 };
    const radial = [_]f32{ 1.10, 0.88, 1.04, 0.87, 1.13, 0.98 };
    var points: [2 * stain_rim.len]V = undefined;
    for (stain_rim, along_edge, radial, 0..) |a, along, radius, i| {
        const b = stain_rim[(i + 1) % stain_rim.len];
        points[2 * i] = a;
        points[2 * i + 1] = v(std.math.lerp(a.x, b.x, along) * radius, 0, std.math.lerp(a.z, b.z, along) * radius);
    }
    break :rim points;
};

const splash_rims = rims: {
    const radii = [_][12]f32{
        .{ 1.00, 0.98, 0.83, 0.75, 0.94, 1.00, 0.90, 0.78, 0.83, 0.98, 0.94, 0.83 },
        .{ 0.95, 0.82, 0.87, 0.99, 1.00, 0.89, 0.73, 0.85, 0.98, 0.96, 0.80, 0.86 },
        .{ 0.83, 0.98, 0.97, 0.86, 0.72, 0.84, 0.96, 1.00, 0.88, 0.78, 0.91, 1.00 },
        .{ 0.99, 0.94, 0.77, 0.83, 0.97, 0.91, 0.80, 0.95, 1.00, 0.89, 0.75, 0.88 },
    };
    var out: [radii.len][radii[0].len]V = undefined;
    for (&out, radii) |*rim, profile| {
        for (rim, profile, 0..) |*point, radius, i| point.* = ring(v(0, 0, 0), radius, tau * f(i) / f(rim.len));
    }
    break :rims out;
};

test "splash blobs are concave within the supported stain footprint" {
    for (splash_rims) |rim| {
        var area: f32 = 0;
        var concave = false;
        for (rim, 0..) |a, i| {
            const b = rim[(i + 1) % rim.len];
            const c = rim[(i + 2) % rim.len];
            const wedge = calc.crossXZ(a, b);
            try std.testing.expect(wedge > 0 and calc.lengthXZ(a) <= 1.000001);
            area += wedge * 0.5;
            concave = concave or calc.crossXZ(b.subtract(a), c.subtract(b)) < 0;
        }
        try std.testing.expect(concave and area > 2.3);
    }
}

test "the slam's mud imprint has an irregular rim inside the original support with the same area" {
    var original_area: f32 = 0;
    for (stain_rim, 0..) |a, i| original_area += calc.crossXZ(a, stain_rim[(i + 1) % stain_rim.len]);
    var area: f32 = 0;
    var concave: usize = 0;
    for (slam_rim, 0..) |a, i| {
        const b = slam_rim[(i + 1) % slam_rim.len];
        const c = slam_rim[(i + 2) % slam_rim.len];
        const wedge = calc.crossXZ(a, b);
        try std.testing.expect(wedge > 0 and calc.lengthXZ(a) <= 1.000001);
        area += wedge;
        concave += @intFromBool(calc.crossXZ(b.subtract(a), c.subtract(b)) < 0);
    }
    try std.testing.expect(concave > 1);
    try std.testing.expectApproxEqAbs(original_area, area, 0.00001);
}

fn stainPigment(fluid: @import("fx.zig").Stain.Fluid) u24 {
    return switch (fluid) {
        .goo => 0x4f8f7a,
        .ichor => 0x865784,
        .blood => 0x73332f,
        .mud => 0x4a3a2b,
        .hemolymph => 0x86a873,
    };
}

fn drawMucus(g: *const game.Game, stain: *const @import("fx.zig").Stain, fade: ?*const @import("vision.zig").TerrainFade) void {
    const streak = stain.streak orelse return;
    const from = streak.from;
    const to = streak.to;
    const pigment = rgb(if (stain.fluid == .goo) 0x9bd2b3 else stainPigment(stain.fluid));
    const start = pigment.fade(g.vision.groundRenderOpacity(from.pos, fade) * stain.opacityAt(stain.life - (to.time - from.time)));
    const end = pigment.fade(g.vision.groundRenderOpacity(to.pos, fade) * stain.opacity());
    if (start.a == 0 and end.a == 0) return;
    const clear = pigment.fade(0);
    rl.gl.rlBegin(rl.gl.rl_quads);
    paper.colorVertex(from.pos.add(from.side), clear);
    paper.colorVertex(to.pos.add(to.side), clear);
    paper.colorVertex(to.pos, end);
    paper.colorVertex(from.pos, start);
    paper.colorVertex(from.pos, start);
    paper.colorVertex(to.pos, end);
    paper.colorVertex(to.pos.subtract(to.side), clear);
    paper.colorVertex(from.pos.subtract(from.side), clear);
    rl.gl.rlEnd();
}

fn drawStains(g: *const game.Game, active: []const usize, region: ?*const Region, fade: ?*const @import("vision.zig").TerrainFade) void {
    for (active) |i| {
        const s = &g.fx.stains[i];
        if (!reachesRegion(region, .{ .center = s.pos, .radius = s.size * @max(1, s.stretch) })) continue;
        if (s.mark == .mucus) {
            drawMucus(g, s, fade);
            continue;
        }
        const p = s.pos;
        var color = tint(rgb(stainPigment(s.fluid)), 0.77 + 0.23 * s.shade);
        color.a = calc.toByte(s.opacity() * g.vision.groundRenderOpacity(p, fade));
        if (color.a == 0) continue;
        const variant = @min(splash_rims.len - 1, @as(usize, @intFromFloat(s.shade * splash_rims.len)));
        const rim: []const V = if (s.mark == .slam) &slam_rim else &splash_rims[variant];
        const c = @cos(s.angle);
        const k = @sin(s.angle);
        const x = v(k, 0, c).scale(s.size * s.stretch);
        const z = v(-c, 0, k).scale(s.size);
        const last = rim[rim.len - 1];
        var previous = p.add(x.scale(last.x)).add(z.scale(last.z));
        for (rim) |point| {
            const at = p.add(x.scale(point.x)).add(z.scale(point.z));
            tri(p, at, previous, color);
            previous = at;
        }
    }
}


const TranslucentInk = struct {
    alpha: u8,

    pub fn tri(ink: TranslucentInk, a: V, b: V, c: V, pigment: u24) void {
        canvas.tri(a, b, c, wardrobe.hexColor(pigment, ink.alpha));
    }
};

fn drawArrows(g: *const game.Game, visible: []const VisibleProjectile, region: ?*const Region) void {
    for (visible) |shot| {
        if (!reachesRegion(region, shot.bounds)) continue;
        const flight = g.shots.constSlice()[shot.index].flight;
        bow.arrow(TranslucentInk{ .alpha = calc.toByte(shot.opacity) }, flight.tip, flight.dir, @min(bow.arrow_length, flight.distance));
    }
}

fn fireboltTail(bolt: *const game.Firebolt) V {
    const flight = bolt.flight;
    return flight.tip.subtract(flight.dir.scale(@min(0.48, flight.distance)));
}

fn drawFirebolts(g: *const game.Game, visible: []const VisibleProjectile, region: ?*const Region) void {
    for (visible) |shot| {
        if (!reachesRegion(region, shot.bounds)) continue;
        const bolt = &g.firebolts.constSlice()[shot.index];
        rl.drawCylinderEx(bolt.flight.tip, fireboltTail(bolt), 0.094, 0, 5, rgb(0xef7b35).fade(0.72 * shot.opacity));
        rl.drawSphereEx(bolt.flight.tip, 0.075, 3, 5, rgb(0xffd99a).fade(shot.opacity));
    }
}

fn drawBowGlint(alpha: f32, at: V, forward: V, region: ?*const Region) void {
    const radius: f32 = 0.27;
    if (!reachesRegion(region, .{ .center = at, .radius = radius })) return;
    const plane = paper.basis(forward, v(0, 1, 0), 0.95);
    const spin = 0.18 + 0.45 * alpha;
    const wide = plane.x.scale(@cos(spin)).add(plane.y.scale(@sin(spin)));
    const tall = plane.y.scale(@cos(spin)).subtract(plane.x.scale(@sin(spin)));
    const gold = wardrobe.hexColor(0xffe09a, calc.toByte(alpha * 0.90));
    const pale = wardrobe.hexColor(0xfff9d2, calc.toByte(alpha));
    const size = radius * (0.4 + 0.6 * alpha);
    canvas.quad(at.subtract(tall.scale(size)), at.add(wide.scale(size * 0.13)), at.add(tall.scale(size)), at.subtract(wide.scale(size * 0.13)), gold);
    canvas.quad(at.subtract(wide.scale(size * 0.75)), at.add(tall.scale(size * 0.095)), at.add(wide.scale(size * 0.75)), at.subtract(tall.scale(size * 0.095)), pale);
}

const spine_streak_length: f32 = 1.55;

fn drawSpines(g: *const game.Game, visible: []const VisibleProjectile, region: ?*const Region, forward: V) void {
    const radius: f32 = 0.13;
    for (visible) |shot| {
        if (!reachesRegion(region, shot.bounds)) continue;
        const spine = g.spines.constSlice()[shot.index];
        const flight = spine.flight;
        const alpha = shot.opacity;
        const a8 = calc.toByte(alpha);
        if (a8 == 0) continue;
        const tail = flight.tip.subtract(flight.dir.scale(spine.span()));
        const base = rl.math.vector3Lerp(tail, flight.tip, 0.19);
        const frame = paper.basis(flight.dir, v(0, 1, 0), 0.9);
        const width = radius * calc.ramp(spine.span(), 0, game.Spine.length * 0.60);
        const rim = paper.section(5, base, frame.x, frame.y, width, width);
        for (rim, 0..) |a, i| {
            const b = rim[(i + 1) % rim.len];
            const pigment: u24 = if (a.y + b.y > base.y * 2) 0xffe494 else 0xffca66;
            tri(a, b, flight.tip, wardrobe.hexColor(pigment, a8));
            tri(b, a, tail, wardrobe.hexColor(0xe9a950, a8));
        }
        const streak = flight.tip.subtract(flight.dir.scale(@min(spine_streak_length, flight.distance)));
        const wing = rl.math.vector3Normalize(rl.math.vector3CrossProduct(flight.dir, forward)).scale(0.085 * alpha);
        const faint = wardrobe.hexColor(0xffcd6b, calc.toByte(0.62 * alpha));
        const gl = rl.gl;
        gl.rlBegin(gl.rl_triangles);
        paper.colorVertex(base.subtract(wing), faint);
        paper.colorVertex(base.add(wing), faint);
        paper.colorVertex(streak, wardrobe.hexColor(0xffcd6b, 0));
        gl.rlEnd();
    }
}

pub const ShownCrystal = struct { pose: crystal_model.Pose, glow: f32, opacity: f32 };
pub const ShownCrystals = std.BoundedArray(ShownCrystal, game.crystal_capacity);

pub fn shownCrystals(g: *const game.Game, fade: ?*const @import("vision.zig").TerrainFade, area: *arena.Arena) ShownCrystals {
    var shown = ShownCrystals{};
    for (g.crystals.constSlice()) |c| {
        const site = c.at.site();
        const opacity = g.vision.renderOpacity(g.pos, site.foot, fade, area);
        if (opacity > 0) shown.appendAssumeCapacity(.{ .pose = site.pose(g.time), .glow = c.glow, .opacity = opacity });
    }
    return shown;
}

pub fn drawCrystalGems(shown: []ShownCrystal, camera: rl.Camera3D) void {
    const Depth = struct {
        fn farther(forward: V, a: ShownCrystal, b: ShownCrystal) bool {
            return a.pose.center.dotProduct(forward) > b.pose.center.dotProduct(forward);
        }
    };
    std.mem.sort(ShownCrystal, shown, render_target.cameraForward(camera), Depth.farther);
    for (shown) |*c| crystal_model.drawGem(&c.pose, c.glow, c.opacity, camera.position);
}

pub fn drawCrystalMotes(shown: []const ShownCrystal, time: f32) void {
    for (shown) |*c| crystal_model.drawMotes(&c.pose, time, c.glow, c.opacity);
}

pub fn crackedSoulCenter(foot: V) V {
    return v(foot.x, foot.y + 0.32, foot.z);
}

pub fn drawPickupGlows(lights: []const rl.Vector4, time: f32) void {
    for (lights) |light| drawCrackedSoul(v(light.x, light.y, light.z), time, light.w);
}

pub fn visibleOpacity(g: *const game.Game, at: V, opacity: f32, fade: ?*const @import("vision.zig").TerrainFade, area: *arena.Arena) f32 {
    return if (opacity == 0) 0 else opacity * g.vision.renderOpacity(g.pos, at, fade, area);
}

pub fn drawCrackedSoul(center: V, time: f32, opacity: f32) void {
    const phase = time + center.x * 0.37 + center.z * 0.61;
    const core = v(center.x, center.y + 0.035 * @sin(phase * 3), center.z);
    paper.glowShells(core, &.{ 0.105, 0.16, 0.22 }, &.{ 1, 0.20, 0.07 }, 1, rl.Color.white, opacity);
    soul_motes.draw(core, core.y, phase * 0.62, phase * 1.2, opacity);
}

const soul_motes = paper.Motes{ .count = 7, .base_radius = 0.05, .spread = 0.14, .rise = 1.1, .drop = 0.3, .curl = 3.2, .floored = true, .width = 0.026, .shrink = 0.5, .tip = 0.004, .fade_in = 0.15, .color = rl.Color.init(0xe8, 0xf1, 0xff, 0xff) };

const flame_uvs = [_][2]f32{ .{ -0.12, -0.18 }, .{ 1.12, -0.18 }, .{ 1.12, 1.18 }, .{ -0.12, 1.18 } };

fn flameCorners(right: V, up: V, bowl: arena.Brazier) [flame_uvs.len]V {
    const origin = if (bowl.kind == .brazier) bowl.world(v(0, arena.brazier_lip_y - 0.048, 0)) else bowl.pos;
    const width = bowl.fire().flame_width;
    const rise = bowl.fire().flame_rise;
    var corners: [flame_uvs.len]V = undefined;
    for (flame_uvs, &corners) |uv, *at| {
        const side = paper.along(origin, right, (uv[0] - 0.5) * width * bowl.scale);
        at.* = paper.along(side, up, (uv[1] - 0.13) * rise * bowl.scale);
    }
    return corners;
}

test "doubling a leaning brazier scales its upright flame about the foot" {
    const small = arena.brazierOf(.{ .kind = .brazier, .x = 2, .z = -3, .lean = 20, .lean_dir = 60, .seed = 87 });
    const large = arena.brazierOf(.{ .kind = .brazier, .x = 2, .z = -3, .lean = 20, .lean_dir = 60, .seed = 87, .scale = 2 });
    const right = v(1, 0, 0);
    const up = v(0, 1, 0);
    for (flameCorners(right, up, small), flameCorners(right, up, large)) |a, b| {
        const expected = paper.along(small.foot, a.subtract(small.foot), 2);
        try std.testing.expect(rl.math.vector3Distance(expected, b) < 0.00001);
    }
}

fn cornerBounds(corners: []const V) paper.Bounds {
    var center = v(0, 0, 0);
    for (corners) |p| center = rl.math.vector3Add(center, p);
    center = rl.math.vector3Scale(center, 1 / f(corners.len));
    var radius_sq: f32 = 0;
    for (corners) |p| radius_sq = @max(radius_sq, rl.math.vector3DistanceSqr(p, center));
    return .{ .center = center, .radius = @sqrt(radius_sq) };
}

pub fn drawFlames(camera: rl.Camera3D, braziers: []const arena.Brazier, region: ?*const Region) void {
    const view = render_target.cameraBasis(camera);
    rl.gl.rlBegin(rl.gl.rl_quads);
    for (braziers) |bowl| {
        const corners = flameCorners(view.right, view.up, bowl);
        if (region != null and !reachesRegion(region, cornerBounds(&corners))) continue;
        rl.gl.rlColor4ub(@truncate(bowl.seed), 255, 255, 255);
        for (flame_uvs, corners) |uv, at| {
            rl.gl.rlTexCoord2f(uv[0], uv[1]);
            rl.gl.rlVertex3f(at.x, at.y, at.z);
        }
    }
    rl.gl.rlEnd();
    texCoord(0, 0);
}

test "a brazier's coal bounds hold every coal it paints" {
    const bowl = arena.brazierOf(.{ .kind = .brazier, .x = 3, .z = -1, .scale = 1.7, .yaw = 40, .lean = 15, .lean_dir = 45, .lift = 0.5 });
    var list = std.ArrayListUnmanaged(StoneVertex){};
    defer list.deinit(std.heap.page_allocator);
    try canvas.record(&list, drawCoals, .{ 2.5, &.{bowl}, null });
    try std.testing.expect(list.items.len > 0);
    const b = coalBounds(bowl);
    for (list.items) |vertex| try std.testing.expect(rl.math.vector3Distance(vertex.p, b.center) <= b.radius);
}

const droplet_bands = 4;
const droplet_sides = 7;
const droplet_lump: f32 = 0.12;
const droplet_skew: f32 = 0.18;
const droplet_stretch: f32 = 0.12;
const droplet_max_stretch: f32 = 1.7;
// Shade from the lit crown to the underside, so a bead reads round.
const droplet_crown: f32 = 1.15;
const droplet_underside: f32 = 0.7;

// A lumpy low-poly bead of fluid, stretched along its flight; `seed` keeps its lumps steady.
fn droplet(center: V, radius: f32, velocity: V, seed: f32) [droplet_bands + 1][droplet_sides]V {
    const radii = v(
        radius * (1 + droplet_skew * @sin(seed * 3.1)),
        radius * (1 + droplet_skew * @sin(seed * 5.3 + 1.2)),
        radius * (1 + droplet_skew * @sin(seed * 7.7 + 2.4)),
    );
    var points = blob(droplet_bands, droplet_sides, v(0, 0, 0), radii, seed);
    const speed = rl.math.vector3Length(velocity);
    const along_flight = if (speed > 0) rl.math.vector3Scale(velocity, 1 / speed) else v(0, 1, 0);
    const stretch = @min(droplet_max_stretch, 1 + droplet_stretch * speed) - 1;
    for (&points, 0..) |*row, i| for (row, 0..) |*q, j| {
        const pole = i == 0 or i == droplet_bands;
        const bump = 1 + droplet_lump * @sin(seed * 11.0 + f(i) * 2.3 + (if (pole) 0 else f(j) * 1.9));
        const lumped = rl.math.vector3Scale(q.*, bump);
        const reach = rl.math.vector3DotProduct(lumped, along_flight) * stretch;
        q.* = rl.math.vector3Add(center, paper.along(lumped, along_flight, reach));
    };
    return points;
}

fn dropletReach(radius: f32, velocity: V) f32 {
    const stretch = @min(droplet_max_stretch, 1 + droplet_stretch * rl.math.vector3Length(velocity));
    return radius * (1 + droplet_skew) * (1 + droplet_lump) * stretch;
}

test "a droplet is a round, lumpy bead inside its reach, unlike its neighbors and stretched by flight" {
    const center = v(1, 2, 3);
    var spans: [2]f32 = undefined;
    for ([_]V{ v(0, 0, 0), v(0, -6, 0) }, &spans) |velocity, *span| {
        const a = droplet(center, 0.1, velocity, 0.7);
        const b = droplet(center, 0.1, velocity, 2.9);
        var low: f32 = 10;
        var high: f32 = -10;
        var differ = false;
        var wide: f32 = 0;
        for (a, b) |row_a, row_b| for (row_a, row_b) |p, q| {
            try std.testing.expect(rl.math.vector3Distance(p, center) <= dropletReach(0.1, velocity));
            differ = differ or rl.math.vector3Distance(p, q) > 0.005;
            low = @min(low, p.y);
            high = @max(high, p.y);
            wide = @max(wide, calc.distXZ(p, center));
        };
        try std.testing.expect(differ and wide > 0.05);
        span.* = high - low;
    }
    try std.testing.expect(spans[1] > 1.3 * spans[0]);
}

fn drawCentipedeEyes(actors: *const Actors, forward: V, region: ?*const Region) void {
    const frame = paper.basis(forward, v(0, 1, 0), 0.95);
    const spread = 0.15;
    for (&actors.foes, &actors.visibility) |*maybe, shown| {
        const foe = if (maybe.*) |*actor| actor.pose else continue;
        if (foe != .twinned_centipede) continue;
        const glow = shown * foe.twinned_centipede.eyeGlow();
        if (glow == 0) continue;
        for (centipede.eyes(foe.twinned_centipede)) |eye| {
            if (!reachesRegion(region, .{ .center = eye, .radius = spread })) continue;
            const right = frame.x.scale(spread);
            const up = frame.y.scale(spread);
            const halo = Layer.vapor(eye, right, up, rgb(0xffb84a).fade(0.45 * glow), forward);
            paintLayers(&.{halo}, forward, region);
        }
    }
}

fn drawRegalHealing(g: *const game.Game, actors: *const Actors, area: *arena.Arena, forward: V, region: ?*const Region) void {
    const frame = paper.basis(forward, v(0, 1, 0), 0.95);
    for (&actors.foes, &actors.visibility) |*maybe, shown| {
        const foe = if (maybe.*) |*actor| actor.pose else continue;
        if (foe != .slime) continue;
        const pose = foe.slime;
        if (pose.regal and pose.crown_glow > 0) {
            const glow = pose.crown_glow;
            const center = pose.crownGlowCenter();
            const spread = (0.33 + 0.16 * glow) * pose.size;
            const right = frame.x.scale(spread);
            const up = frame.y.scale(spread * 1.12);
            const halo = Layer.vapor(center, right, up, rgb(0x61d2ff).fade(0.42 * glow * shown), forward);
            paintLayers(&.{halo}, forward, region);
        }
        if (pose.heal_motes == 0) continue;
        for (0..slime.heal_mote_count) |i| {
            const mote = pose.healMote(i);
            const fringe = mote.opacity * pose.healMoteFringe(mote, frame.x);
            if (fringe == 0 or !reachesRegion(region, .{ .center = mote.pos, .radius = 2.2 * mote.span })) continue;
            const sight = @min(shown, g.vision.renderOpacity(g.pos, mote.pos, actors.fade, area));
            const opacity = fringe * sight;
            if (opacity == 0) continue;
            const up = frame.y.scale(mote.span);
            const side = frame.x.scale(mote.span * 0.67);
            quad(mote.pos.add(up.scale(2.05)), mote.pos.add(side.scale(1.5)), mote.pos.subtract(up.scale(1.7)), mote.pos.subtract(side.scale(1.5)), rgb(0x48c2ff).fade(0.38 * opacity));
            quad(mote.pos.add(up.scale(1.28)), mote.pos.add(side), mote.pos.subtract(up), mote.pos.subtract(side), rgb(0xd1f6ff).fade(opacity));
        }
    }
}

const VisibleParticle = struct {
    index: usize,
    radius: f32,
    end: ?V,
    bounds: paper.Bounds,
    color: Color,

    fn prepare(index: usize, p: *const @import("fx.zig").Particle, opacity: f32, area: *arena.Arena, region: ?*const Region) ?VisibleParticle {
        const age = p.life / p.max_life;
        const size = p.size * (0.60 + 0.40 * age);
        const radius = switch (p.kind) {
            .ichor, .membrane => size,
            .blood => size * 0.42,
            .bleed => size * 0.6,
            .goo, .mud, .hemolymph, .splash, .murk_splash => size * 0.6,
            .bubble => 0.5 * p.size * (1.4 - age),
            .dust, .landing_dust, .ember, .heal, .spore, .spark => 0.55 * size,
            .stone_chip => size,
            .cave_smoke, .murk_gas => unreachable,
        };
        const end: ?V = switch (p.kind) {
            .ichor => rl.math.vector3Subtract(p.pos, rl.math.vector3Scale(p.velocity, 0.035)),
            .spark => rl.math.vector3Subtract(p.pos, rl.math.vector3Scale(p.velocity, 0.025)),
            .bleed => rl.math.vector3Subtract(p.pos, rl.math.vector3Scale(p.velocity, 0.03)),
            else => null,
        };
        const bounds = if (end) |tail| cylinderBounds(p.pos, tail, radius) else paper.Bounds{
            .center = p.pos,
            .radius = if (p.kind == .membrane) radius else dropletReach(radius, p.velocity),
        };
        if (!reachesRegion(region, bounds)) return null;
        const base = switch (p.kind) {
            .blood => rgb(0xab3533),
            .bleed => rgb(0xc41e2c),
            .spark => rgb(0xffc563),
            .dust, .landing_dust => rgb(0xb3a18c),
            .ember => rgb(0xff8f3b),
            .heal => rgb(0xb7e2a8),
            .goo => rgb(0x7fcdb1),
            .ichor => rgb(0xd397c4),
            .hemolymph => rgb(0xc4e6a6),
            .membrane => rgb(0xb87da2),
            .mud => rgb(0x6b5641),
            .spore => if (@mod(p.life * 9 + p.pos.x * 3, 2) < 1) rgb(0xd6a4c6) else rgb(wardrobe.Part.veins.pigment()),
            .bubble => rgb(0x9fe07a),
            .splash => rgb(0xc8e8eb),
            .murk_splash => rgb(0xa3b972),
            .stone_chip => rgb(0x776958),
            .cave_smoke, .murk_gas => unreachable,
        };
        var color = particleColor(base, p.visualLife(area));
        const fade_in = switch (p.kind) {
            .splash, .murk_splash => calc.ease(1 - age, 0, 0.16),
            else => 1,
        };
        color.a = calc.toByte(calc.fromByte(color.a) * opacity * fade_in);
        return if (color.a == 0) null else .{ .index = index, .radius = radius, .end = end, .bounds = bounds, .color = color };
    }
};

test "only visible swelling water bubbles submit a translucent dome" {
    const vision = @import("vision.zig");
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.vision.setPhase(vision.midnight, null);
    g.vision.reveal(g.pos, area);
    const near = g.pos.add(v(g.vision.reach * 0.8, 0, 0));
    g.fx.belch(near);
    g.fx.belch(g.pos.add(v(g.vision.reach + 1, 0, 0)));
    const camera = game.playCamera(g.pos, game.view_height);
    var effects: EffectLayers = undefined;
    effects.prepare(&g, camera, &.{}, &@splat(1), area, null, null);
    try std.testing.expectEqual(@as(usize, 0), effects.count);

    g.fx.update(0.25, area);
    effects.prepare(&g, camera, &.{}, &@splat(1), area, null, null);
    const layers = effects.buffer[0..effects.count];
    try std.testing.expectEqual(@as(usize, 1), layers.len);
    try std.testing.expectEqual(near, layers[0].shape.bubble.center);
    try std.testing.expect(layers[0].color.a > 0 and layers[0].color.a < 255);
}

test "combat particles fade at their own position and disappear beyond sight" {
    const area = try arena.Arena.create();
    defer area.destroy();
    const map = @import("world.zig").World{};
    try area.load(&map);
    var g = game.Game.fresh(area);
    defer g.deinit();
    g.vision.setPhase(@import("vision.zig").midnight, null);
    const near = g.pos.add(v(0, 0.4, -0.8 * g.vision.reach));
    const far = g.pos.add(v(0, 0.4, -g.vision.reach - 1));
    g.vision.reveal(g.pos, area);
    g.fx.particles[0] = .{ .kind = .blood, .pos = near, .life = 0.5, .size = 0.1 };
    g.fx.particles[1] = .{ .kind = .spark, .pos = far, .life = 0.5 };
    var effects: EffectLayers = undefined;
    effects.prepare(&g, game.playCamera(g.pos, 13), &.{}, &@as([game.foe_slots]f32, @splat(0)), area, null, null);
    const visible = effects.particles.constSlice();
    try std.testing.expectEqual(@as(usize, 1), visible.len);
    try std.testing.expectEqual(@as(usize, 0), visible[0].index);
    const full = particleColor(rgb(0xab3533), g.fx.particles[0].visualLife(area)).a;
    try std.testing.expect(visible[0].color.a > 0 and visible[0].color.a < full);
    try std.testing.expectEqual(near, visible[0].bounds.center);
    try std.testing.expect(visible[0].bounds.radius >= visible[0].radius and visible[0].radius > 0);
}

fn drawParticles(g: *const game.Game, active: []const VisibleParticle, forward: V, region: ?*const Region) void {
    for (active) |*entry| {
        if (!reachesRegion(region, entry.bounds)) continue;
        const p = &g.fx.particles[entry.index];
        const radius = entry.radius;
        const color = entry.color;
        if (entry.end) |tail| {
            rl.drawCylinderEx(p.pos, tail, radius, 0, if (p.kind == .ichor) 6 else 3, color);
        } else if (p.kind == .membrane) {
            const spin = (p.max_life - p.life) * 12 + p.velocity.x;
            const radial = rl.math.vector3Normalize(v(p.velocity.x, 0, p.velocity.z));
            const wing = rl.math.vector3Scale(calc.leftXZ(radial), radius);
            const fold = paper.along(p.pos, radial, 0.46 * radius);
            const tip = v(radial.x * @cos(spin) * radius, @sin(spin) * radius, radial.z * @cos(spin) * radius);
            const top = rl.math.vector3Add(p.pos, tip);
            const bottom = rl.math.vector3Subtract(p.pos, tip);
            const left = rl.math.vector3Subtract(p.pos, wing);
            const right = rl.math.vector3Add(p.pos, wing);
            for ([_][3]V{ .{ left, top, fold }, .{ fold, top, right }, .{ left, fold, bottom } }, 0..) |face, j| {
                const ink = if (j == 1) tint(color, 0.74) else color;
                const normal = paper.triNormal(face[0], face[1], face[2]);
                if (rl.math.vector3DotProduct(normal, forward) > 0) {
                    tri(face[2], face[1], face[0], ink);
                } else tri(face[0], face[1], face[2], ink);
            }
        } else {
            drawDroplet(p.*, radius, color, forward);
        }
    }
}

fn drawDroplet(p: @import("fx.zig").Particle, radius: f32, color: Color, forward: V) void {
    const points = droplet(p.pos, radius, p.velocity, p.seed);
    var colors: [droplet_bands + 1]Color = undefined;
    for (&colors, 0..) |*c, i| c.* = tint(color, std.math.lerp(droplet_crown, droplet_underside, f(i) / droplet_bands));
    rl.gl.rlBegin(rl.gl.rl_triangles);
    solid(points.len, points[0].len, &points, colors, forward);
    rl.gl.rlEnd();
}

fn cylinderBounds(a: V, b: V, radius: f32) paper.Bounds {
    return .{ .center = rl.math.vector3Lerp(a, b, 0.5), .radius = 0.5 * rl.math.vector3Distance(a, b) + radius };
}

test "particle highlights cool and fade through the tail of a brief burst" {
    const base = rgb(0xab3533);
    const start = particleColor(base, 1);
    const mid = particleColor(base, 0.5);
    const tail = particleColor(base, 0.02 / 0.14);
    try std.testing.expect(start.r > mid.r and mid.r > tail.r);
    try std.testing.expect(f(tail.b) / f(tail.r) > f(base.b) / f(base.r));
    try std.testing.expect(start.a == 255 and tail.a > 0 and tail.a < mid.a);
    try std.testing.expectEqual(@as(u8, 0), particleColor(base, 0).a);
}

test "the swing trail follows actual travel including a lunge stopped by the rim" {
    const area = try arena.testArena();
    defer area.destroy();
    for ([_]bool{ false, true }) |blocked| {
        const edge = area.halfX() - arena.actor_radius;
        var g = game.Game.with(.{ .pos = v(if (blocked) edge - 0.30 else 0, 0, 0), .face = v(1, 0, 0) }, area);
        g.clearFoes();
        var samples: [64]V = undefined;
        samples[0] = g.pos;
        var i: usize = 0;
        while (i == 0 or g.actionProgress() < 0.57) {
            g.update(.{ .heavy = i == 0, .aim = g.face }, area);
            i += 1;
            samples[i] = g.pos;
        }
        if (blocked) try std.testing.expectApproxEqAbs(edge, g.pos.x, 1e-4);
        const t = g.actionProgress() - game.trail_fraction;
        const tick_sample = @as(f32, @floatFromInt(i)) - game.trail_fraction * g.duration / game.tick;
        const index: usize = @intFromFloat(tick_sample);
        const expected = rl.math.vector3Lerp(samples[index], samples[index + 1], tick_sample - @floor(tick_sample));
        try std.testing.expect(calc.distXZ(g.pos, expected) > 0.10);
        const blade = heroStroke(&g, t);
        var body = heroBody(&g, t, blade);
        var buffer: [trail_segments]Layer = undefined;
        var layers = std.ArrayListUnmanaged(Layer).initBuffer(&buffer);
        appendSwoosh(&g, g.face, &layers, .preview);
        try std.testing.expect(rl.math.vector3Distance(body.pt(blade.localEdge(1)), layers.items[trail_segments - 1].shape.quad[2]) < 1e-4);
        layers.clearRetainingCapacity();
        appendSwoosh(&g, g.face, &layers, .world);
        body.pos = expected;
        try std.testing.expect(rl.math.vector3Distance(body.pt(blade.localEdge(1)), layers.items[trail_segments - 1].shape.quad[2]) < 1e-4);
    }
}

test "the textured heavy blade agrees with gameplay contact geometry through impact" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game.with(.{ .face = v(0.6, 0, 0.8) }, area);
    g.clearFoes();
    for ([_]game.progression.Loadout{ .{}, .{ .right = .{ .buckler, .bow }, .left = .{ .sword, .wand } } }, [_]bool{ false, true }) |loadout, left| {
        g.restoreCharacter(.{ .loadout = loadout });
        g.action = .idle;
        g.update(.{ .heavy = true }, area);
        try std.testing.expect(g.action == .heavy and g.attack_left == left);
        for ([_]f32{ 0.47, 0.58, 0.72 }) |t| {
            g.timer = g.duration * (1 - t);
            const rig = Actors.init(&g, area).rig;
            const contact = melee.CuttingEdge.forAttack(g.pos, g.face, g.attack_weapon, t, true, left, g.motion.breathLift()).?;
            try std.testing.expect(rl.math.vector3Distance(rig.point(rig.bladePoint(0)), contact.from) < 0.0001);
            try std.testing.expect(rl.math.vector3Distance(rig.point(rig.bladePoint(1)), contact.to) < 0.0001);
        }
    }
}

test "spear thrusts keep the model, trail and hit segment together at contact" {
    const area = try arena.testArena();
    defer area.destroy();
    var g = game.Game.with(.{
        .face = v(0.6, 0, 0.8),
        .loadout = game.progression.Loadout{ .right = .{ .spear, .sword } },
    }, area);
    g.clearFoes();
    for ([_]bool{ false, true }) |strong| {
        g.start(if (strong) .heavy else .swing);
        g.motion.breath = 0.85;
        const t = melee.thrustContact(strong);
        g.timer = g.duration * (1 - t);
        const rig = Actors.init(&g, area).rig;
        const impact = melee.CuttingEdge.forAttack(g.pos, g.face, g.attack_weapon, g.actionProgress(), strong, g.attack_left, g.motion.breathLift()).?;
        const tip = rig.point(rig.bladePoint(1));
        try std.testing.expect(rl.math.vector3Distance(rig.point(rig.bladePoint(0)), impact.from) < 0.0001);
        try std.testing.expect(rl.math.vector3Distance(tip, impact.to) < 0.0001);

        var buffer: [trail_segments]Layer = undefined;
        var layers = std.ArrayListUnmanaged(Layer).initBuffer(&buffer);
        appendSwoosh(&g, g.face, &layers, .preview);
        try std.testing.expectEqual(trail_segments, layers.items.len);
        try std.testing.expect(rl.math.vector3Distance(tip, layers.items[0].shape.quad[1]) < 0.0001);
    }
}
