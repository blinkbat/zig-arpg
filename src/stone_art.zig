const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");
const canvas = @import("canvas.zig");
const calc = @import("calc.zig");
const fog = @import("vision.zig");
const grove_mesh = @import("grove.zig");
const placement = @import("placement.zig");
const Kind = placement.Kind;

const Part = wardrobe.Part;
const V = rl.Vector3;
const v = V.init;
const Color = rl.Color;
const rgb = canvas.rgb;
const height = canvas.height;
const pen = canvas.pen;
const texCoord = canvas.texCoord;
const tint = paper.tint;
const f = calc.number;
const terrain = arena.terrain;

const tau: f32 = std.math.tau;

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

// Negative U tags stone. Fractions encode fog one cell inside, whole steps encode variation.
pub const stone_uv_step: f32 = 2;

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
        out[n] = solidVertex(v(corner.x, mid_y + sign[1] * half_y, corner.y), rgb(gate_stone), box, sample, fitting, .gate_stone);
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

fn stoneGate(at: arena.Gate) bool {
    return !at.iron and at.fog == null;
}

fn gate(face: ?LampFace, at: arena.Gate) void {
    if (!stoneGate(at)) return;
    for (at.frame().constSlice()) |box| gateBlock(face, box, variationSample(at.seed), at.fitting);
}

fn ironOf(kind: arena.FireKind) Part {
    return wardrobe.Model.mainPart(placement.sameTag(Kind, kind).?);
}

fn brazierIn(face: ?LampFace, bowl: arena.Brazier, sample: [2]u8) void {
    if (bowl.carried()) return;
    if (!bowl.bowled()) {
        torchIn(face, bowl, sample);
        return;
    }
    const lip = arena.brazier_lip_y;
    if (face) |view| {
        const half = (lip - arena.floor_y) * 0.5;
        const radius = @max(arena.brazier_base_radius, arena.brazier_radius);
        if (!view.sees(bowl.world(v(0, arena.floor_y + half, 0)), bowl.scale * @sqrt(radius * radius + half * half))) return;
    }
    const part = ironOf(bowl.kind);
    const uv = bowl.fitting.sampledUV(part, sample);
    texCoord(uv.x, uv.y);
    const iron = part.color();
    for (0..3) |i| {
        const a = tau * f(i) / 3.0 + 0.3;
        const foot = posedRing(5, bowl, paper.circlePoint(v(0, arena.floor_y, 0), arena.brazier_base_radius - 0.04, a), 0.04);
        const knee = posedRing(5, bowl, paper.circlePoint(v(0, 0.09, 0), arena.brazier_base_radius - 0.057, a), 0.030);
        const shoulder = posedRing(5, bowl, paper.circlePoint(v(0, lip - 0.16, 0), 0.19, a), 0.042);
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
    if (bowl.kind == .frost_bowl) iceIn(bowl);
}

const ice_tones = [_]u24{ 0xbfe2f1, 0x93c3dc, 0xd9f0f8, 0xa9d3e7, 0x7fb2cf };
const ice_shards = 9;

fn iceIn(bowl: arena.Brazier) void {
    const bed = arena.brazier_lip_y - 0.15;
    for (0..ice_shards) |i| {
        const turn = f(i) * calc.golden_angle + f(bowl.seed % 97);
        const out = 0.08 * @sqrt(f(i));
        const grain = calc.scatter(@as(usize, @truncate(bowl.seed % 8191)) + i);
        const tall = std.math.lerp(0.36, 0.2, out / 0.3) * std.math.lerp(0.8, 1.15, grain);
        const base = paper.circlePoint(v(0, bed, 0), out, turn);
        const waist = paper.circlePoint(v(0, bed + 0.6 * tall, 0), out * 1.35, turn);
        const tip = paper.circlePoint(v(0, bed + tall, 0), out * 1.7 + 0.02, turn);
        const low = posedRing(5, bowl, base, 0.085);
        const high = posedRing(5, bowl, waist, 0.062);
        paper.strip(pen, &low, &high, bowl.world(tip), rgb(ice_tones[i % ice_tones.len]));
    }
}

pub fn posedRing(comptime sides: usize, bowl: arena.Brazier, center: V, radius: f32) [sides]V {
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
    const part = ironOf(torch.kind);
    const iron = part.color();
    const uv = torch.fitting.sampledUV(part, sample);
    texCoord(uv.x, uv.y);
    const cup = posedRing(6, torch, head, 0.105);
    paper.strip(pen, &neck, &cup, null, iron);
    if (wall) {
        const mount = arena.Brazier.wall_plate_height;
        const back = torch.world(v(0, mount, 0.015));
        const plate = paper.section(8, back, torch.axis_x, torch.axis_y, 0.105 * torch.scale, 0.14 * torch.scale);
        paper.fan(pen, torch.world(v(0, mount, 0.05)), &plate, iron);
        const axis = torch.axis_z;
        const arm = paper.section(5, back, torch.axis_x, torch.axis_y, 0.032 * torch.scale, 0.032 * torch.scale);
        var end = arm;
        for (&end) |*p| p.* = paper.along(p.*, axis, 0.245 * torch.scale);
        paper.strip(pen, &arm, &end, null, iron);
    }
    texCoord(0, 0);
    const wick = posedRing(6, torch, height(head, head.y + 0.027), 0.081);
    paper.strip(pen, &cup, &wick, torch.world(height(head, head.y + 0.035)), rgb(0x503026));
}

fn gateway(face: ?LampFace, scene: Props) void {
    for (scene.gates) |at| gate(face, at);
    for (scene.braziers) |b| brazierIn(face, b, variationSample(b.seed));
}

const GatewayMesh = struct {
    gates: []arena.Gate = &.{},
    braziers: []arena.Brazier = &.{},
    batch: grove_mesh.Batch = .{},
    baked: bool = false,

    fn holds(m: *const GatewayMesh, scene: Props) bool {
        return m.baked and calc.sameItems(arena.Gate, m.gates, scene.gates) and sameBraziers(m.braziers, scene.braziers);
    }

    fn sameBraziers(a: []const arena.Brazier, b: []const arena.Brazier) bool {
        if (a.len != b.len) return false;
        for (a, b) |*x, *y| if (!x.sameFixture(y)) return false;
        return true;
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
        if (!stoneGate(at)) continue;
        const first = list.items.len;
        for (at.frame().constSlice()) |box| try list.appendSlice(gpa, &gateBlockVertices(box, variationSample(at.seed), at.fitting));
        try items.append(gpa, grove_mesh.itemFrom(list.items, first).?);
    }
    for (braziers) |b| {
        const first = list.items.len;
        brazierIn(null, b, variationSample(b.seed));
        try grove_mesh.appendItem(items, list.items, first);
    }
}

var gateway_mesh: GatewayMesh = .{};

pub fn releaseGateway() void {
    gateway_mesh.release();
}

fn bakedGateway(scene: Props) ?*const grove_mesh.Batch {
    var gateways: std.BoundedArray(arena.Gate, arena.max_drawn_gates) = .{};
    for (scene.gates) |at| {
        if (!stoneGate(at)) continue;
        gateways.appendAssumeCapacity(at);
    }
    var stone_scene = scene;
    stone_scene.gates = gateways.constSlice();
    if (!gateway_mesh.holds(stone_scene)) {
        const next = GatewayMesh.bake(stone_scene) catch return null;
        gateway_mesh.release();
        gateway_mesh = next;
    }
    return &gateway_mesh.batch;
}

pub fn drawGateway(view: grove_mesh.View, shader: rl.Shader, scene: Props) void {
    if (scene.gateway_batch) |batch| return grove_mesh.drawBatches(shader, view, &.{batch}, {});
    gateway(switch (view) {
        .lamp => |face| face,
        .all, .ortho, .perspective => null,
    }, scene);
}

test "preparing a frame keeps moving gates separate from the static batch" {
    const area = try arena.testArena();
    defer area.destroy();
    defer releaseGateway();
    const gates = [_]arena.Gate{.{ .x = 2, .z = -4, .iron = true }};
    const scene = Props{ .ground = area.groundMap(), .gates = &gates, .braziers = &.{} };
    const frame = scene.forFrame();
    try std.testing.expect(scene.gateway_batch == null);
    try std.testing.expectEqualSlices(arena.Gate, &gates, frame.gates);
    try std.testing.expectEqual(0, frame.gateway_batch.?.items.len);
    try std.testing.expectEqual(frame.gateway_batch, scene.forFrame().gateway_batch);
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
        try std.testing.expectEqual(at.fitting.solidAlpha(.gate_stone), vertex.c.a);
    };
}

pub const StoneVertex = @import("grove.zig").Vertex;

pub fn solidVertex(p: V, c: Color, box: arena.Block, sample: [2]u8, fitting: wardrobe.Fitting, part: Part) StoneVertex {
    return .{ .p = p, .c = .{ .r = c.r, .g = c.g, .b = c.b, .a = fitting.solidAlpha(part) }, .uv = stoneUV(p.x, p.z, box, sample) };
}

// Split the face itself to keep the fracture flush.
pub fn fissure(s: anytype, tip: V, left: V, right: V, pigment: Color) [2]V {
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
    return .{ mouth, shoulder };
}

const Ashlar = struct {
    buffer: *std.ArrayListUnmanaged(StoneVertex),
    foot: ?arena.Block,
    part: Part,
    sample: [2]u8,
    fitting: wardrobe.Fitting,

    fn vertex(s: Ashlar, a: V, c: Color) void {
        s.buffer.appendAssumeCapacity(if (s.foot) |foot| solidVertex(a, c, foot, s.sample, s.fitting, s.part) else .{ .p = a, .c = c, .uv = s.fitting.sampledUV(s.part, s.sample) });
    }

    pub fn triangle(s: Ashlar, a: V, b: V, c: V, pigment: Color) void {
        s.vertex(a, pigment);
        s.vertex(b, pigment);
        s.vertex(c, pigment);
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
                _ = fissure(s, center, left, right, pigment)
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
    const s = Ashlar{ .buffer = &buffer, .foot = .{ .x = 0, .z = 0, .w = 1, .d = 1, .top = 1 }, .part = .stone, .sample = wardrobe.neutral_sample, .fitting = .{} };
    var most: usize = 0;
    for (0..12) |seed| {
        buffer.clearRetainingCapacity();
        try buffer.ensureTotalCapacity(std.testing.allocator, max_face_vertices);
        s.face(.{ v(0, 0, 0), v(1, 0, 0), v(1, 1, 0), v(0, 1, 0) }, .gray, seed);
        most = @max(most, buffer.items.len);
    }
    try std.testing.expectEqual(max_face_vertices, most);
}

pub fn ruin(fabric: *const arena.masonry.Fabric, part: Part, buffer: *std.ArrayListUnmanaged(StoneVertex), sample: [2]u8, fitting: wardrobe.Fitting, space: enum { world, preview }) !void {
    try buffer.ensureUnusedCapacity(std.heap.page_allocator, fabric.count * max_stone_vertices);
    for (fabric.stones[0..fabric.count], 0..) |stone, index| {
        const s = Ashlar{ .buffer = buffer, .foot = if (space == .world) stone.footprint(std.math.inf(f32)).? else null, .part = part, .sample = sample, .fitting = fitting };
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

fn previewRuinVertices(kind: Kind, list: *std.ArrayListUnmanaged(StoneVertex)) !void {
    const at = placement.Placement{ .kind = kind, .x = 0, .z = 0, .shape = @import("jitter.zig").defaultShape(kind) };
    const part = wardrobe.Model.mainPart(kind);
    if (kind != .gate) return ruin(&.build(arena.siteOf(at)), part, list, wardrobe.neutral_sample, .{}, .preview);
    const uv = (wardrobe.Fitting{}).sampledUV(part, wardrobe.neutral_sample);
    for (arena.gateOf(at).frame().constSlice()) |box| for (gateBlockVertices(box, wardrobe.neutral_sample, .{})) |vertex| {
        try list.append(std.heap.page_allocator, .{ .p = vertex.p, .c = rgb(gate_stone), .uv = uv });
    };
}

pub fn previewRuin(kind: Kind) !paper.VertexArray {
    var list = std.ArrayListUnmanaged(StoneVertex){};
    defer list.deinit(std.heap.page_allocator);
    try previewRuinVertices(kind, &list);
    return paper.loadVertexArray(list.items.ptr, list.items.len, false);
}

test "every isolated ruin triangle carries its own stone material" {
    for ([_]Kind{ .arch, .pier, .wall, .gate }) |kind| {
        var list = std.ArrayListUnmanaged(StoneVertex){};
        defer list.deinit(std.heap.page_allocator);
        try previewRuinVertices(kind, &list);
        try std.testing.expect(list.items.len > 0);
        try std.testing.expectEqual(@as(usize, 0), list.items.len % 3);
        const uv = (wardrobe.Fitting{}).sampledUV(wardrobe.Model.mainPart(kind), wardrobe.neutral_sample);
        for (list.items) |vertex| try std.testing.expectEqual(uv, vertex.uv);
    }
}

pub fn previewFire(kind: Kind) void {
    brazierIn(null, arena.brazierOf(.{ .kind = kind, .x = 0, .z = 0 }), wardrobe.neutral_sample);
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
    gateway_batch: ?*const grove_mesh.Batch = null,

    pub fn forFrame(scene: Props) Props {
        var ready = scene;
        ready.gateway_batch = bakedGateway(scene);
        return ready;
    }

    pub fn loaded(area: *arena.Arena) Props {
        return .{ .gates = area.gates(), .braziers = area.braziers(), .ground = area.groundMap() };
    }
};
