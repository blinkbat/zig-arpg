const std = @import("std");
const calc = @import("calc.zig");
const rl = @import("raylib");
const paper = @import("paper.zig");
const rules = @import("progression.zig");
const retro = @import("retro.zig");
const render_target = @import("render_target.zig");
const wardrobe = @import("wardrobe.zig");

const V = rl.Vector3;
const Pixel = rl.Vector2;
const v = V.init;
const board_light = V.init(-110, 166, -118);
const crown_tip = 5.7;
pub const width: f32 = 548;
pub const height: f32 = 462;
pub const middle = Pixel.init(width / 2, height / 2);
const edge_inset: f32 = 10;
pub const visible_area = rl.Rectangle.init(edge_inset, edge_inset, width - 2 * edge_inset, height - 2 * edge_inset);
const spacing: f32 = 1.46;
const safe_half = Pixel.init(0.83 * middle.x - 17, 0.83 * middle.y - 17);

fn nodePosition(id: rules.NodeId) Pixel {
    const point = rules.nodes.get(id).point;
    return .init(spacing * point[0], spacing * point[1]);
}

const extents = bounds: {
    @setEvalBranchQuota(5000);
    var low = Pixel.init(0, 0);
    var high = low;
    for (rules.node_ids) |id| {
        const point = nodePosition(id);
        low = .init(@min(low.x, point.x), @min(low.y, point.y));
        high = .init(@max(high.x, point.x), @max(high.y, point.y));
    }
    break :bounds .{
        .low = low,
        .high = high,
        .center = Pixel.init((low.x + high.x) / 2, (low.y + high.y) / 2),
        .fit_zoom = @min(2 * safe_half.x / (high.x - low.x), 2 * safe_half.y / (high.y - low.y)),
    };
};

pub const Viewport = struct {
    center: Pixel = .init(0, 0),
    zoom: f32 = 1,

    pub fn fit() Viewport {
        return .{ .center = extents.center, .zoom = extents.fit_zoom };
    }

    pub fn pixel(lens: Viewport, id: rules.NodeId) Pixel {
        return middle.add(nodePosition(id).subtract(lens.center).scale(lens.zoom));
    }

    fn light(lens: Viewport) V {
        return v(lens.center.x, 0, lens.center.y).add(board_light.scale(1 / lens.zoom));
    }

    fn clampCenter(lens: *Viewport) void {
        lens.center.x = std.math.clamp(lens.center.x, extents.low.x, extents.high.x);
        lens.center.y = std.math.clamp(lens.center.y, extents.low.y, extents.high.y);
    }

    pub fn pan(lens: *Viewport, delta: Pixel) void {
        lens.center = lens.center.add(delta.scale(1 / lens.zoom));
        lens.clampCenter();
    }

    pub fn magnify(lens: *Viewport, factor: f32, anchor: Pixel) void {
        const before = lens.zoom;
        lens.zoom = std.math.clamp(before * factor, extents.fit_zoom, 4.5);
        lens.center = lens.center.add(anchor.subtract(middle).scale(1 / before - 1 / lens.zoom));
        lens.clampCenter();
    }

    pub fn centerOn(lens: *Viewport, id: rules.NodeId) void {
        lens.center = nodePosition(id);
    }
};

pub fn filmSettings(settings: *const retro.Settings) retro.Settings {
    var film = settings.*;
    film.set(.pixelate, 0.35 * settings.value(.pixelate));
    return film;
}

pub fn branchPigment(branch: rules.Branch) u24 {
    return switch (branch) {
        .root => 0xeec17c,
        .strength => 0xca4d39,
        .dexterity => 0x68a94e,
        .intelligence => 0x3f99d5,
    };
}

fn atNode(id: rules.NodeId) V {
    const point = nodePosition(id);
    return v(point.x, 0, point.y);
}

fn gemRadius(id: rules.NodeId) f32 {
    if (id == .root) return 9.2;
    return if (rules.nodes.get(id).major) 7.1 else 5.3;
}

fn gemTurn(id: rules.NodeId) f32 {
    return 0.10 * @as(f32, @floatFromInt(@intFromEnum(id) % 7));
}

const gem_facets = 10;

fn gemRing(at: V, radius: f32, turn: f32) [gem_facets]V {
    return paper.ringFrom(gem_facets, at, radius, radius, turn);
}

pub fn pickRadius(id: rules.NodeId) f32 {
    return if (rules.nodes.get(id).capstone != null) gemRadius(id) + crown_tip else 11.5;
}

const camera = rl.Camera3D{
    .position = v(0, 40, 0),
    .target = v(0, 0, 0),
    .up = v(0, 0, -1),
    .fovy = height,
    .projection = .orthographic,
};

const vertex = render_target.glsl(
    \\in vec3 vertexPosition;
    \\in vec4 vertexColor;
    \\in vec3 vertexTexCoord2;
    \\in vec2 vertexTexCoord;
    \\uniform mat4 mvp;
    \\out vec3 position;
    \\out vec3 normal;
    \\out vec3 pigment;
    \\out float polish;
    \\out float emission;
    \\void main(){
    \\    position = vertexPosition;
    \\    normal = vertexTexCoord2;
    \\    pigment = vertexColor.rgb;
    \\    polish = vertexTexCoord.x;
    \\    emission = vertexTexCoord.y;
    \\    gl_Position = mvp * vec4(position, 1.0);
    \\}
);
const fragment = render_target.glsl(
    \\in vec3 position;
    \\in vec3 normal;
    \\in vec3 pigment;
    \\in float polish;
    \\in float emission;
    \\uniform vec3 keyLight;
    \\out vec4 finalColor;
    \\void main(){
    \\    if (polish < 0.0) {
    \\        if (emission <= 0.0) discard;
    \\        finalColor = vec4(pigment, emission);
    \\        return;
    \\    }
    \\    vec3 n = normalize(normal);
    \\    vec3 view = vec3(0, 1, 0);
    \\    vec3 ray = keyLight - position;
    \\    vec3 key = normalize(ray);
    \\    float lambert = max(0.0, dot(n, key));
    \\    float falloff = 1.0 / (1.0 + dot(ray, ray) * 0.000012);
    \\    vec3 reflected = reflect(-view, n);
    \\    float reflection = max(0.0, dot(reflected, key));
    \\    float glint = pow(reflection, 70.0);
    \\    float softbox = pow(reflection, 12.0);
    \\    float card = pow(max(0.0, dot(reflected, normalize(vec3(-0.30, 0.89, -0.32)))), 25.0);
    \\    float bounce = pow(max(0.0, dot(reflected, normalize(vec3(0.65, 0.44, 0.25)))), 19.0);
    \\    float fresnel = pow(1.0 - clamp(n.y, 0.0, 1.0), 2.4);
    \\    vec3 color = pigment * (mix(0.31, 0.46, polish) + (0.70 + 0.48 * falloff) * lambert);
    \\    color += polish * (vec3(1.0, 0.82, 0.60) * (0.98 * glint + 0.25 * softbox + 0.24 * card)
    \\                  + vec3(0.30, 0.53, 0.74) * (0.39 * bounce + 0.17 * fresnel));
    \\    if (polish == 0.0) {
    \\        vec2 tile = floor(position.xz * 1.15);
    \\        float speck = fract(sin(dot(tile, vec2(12.9898, 78.233))) * 43758.5453);
    \\        color *= (0.74 + 0.26 * falloff) * (0.88 + 0.22 * speck);
    \\    }
    \\    color += emission * mix(pigment, vec3(1.0, 0.81, 0.50), 0.38);
    \\    finalColor = vec4(color, 1.0);
    \\}
);

pub const Board = struct {
    screen: retro.Screen = .{},
    backing: paper.Mesh = .{},
    mesh: paper.Mesh = .{},
    selection: paper.Mesh = .{},
    shader: ?rl.Shader = null,
    key_light: i32 = -1,
    focus: ?rules.NodeId = null,
    lights: Lights = .{},
    glow_vertices: usize = 0,
    raster: ?Raster = null,

    const Raster = struct { lens: Viewport, texture: rl.Texture2D };

    const Lights = struct {
        levels: std.EnumArray(rules.NodeId, f32) = .initFill(0),

        fn update(lights: *Lights, tree: rules.Tree, step: f32) bool {
            var changed = false;
            for (rules.node_ids) |id| {
                const level = lights.levels.getPtr(id);
                const next = calc.fadeToward(level.*, tree.has(id), step);
                changed = changed or next != level.*;
                level.* = next;
            }
            return changed;
        }

        fn link(lights: *const Lights, a: rules.NodeId, b: rules.NodeId) f32 {
            return @min(lights.levels.get(a), lights.levels.get(b));
        }
    };

    pub fn prepare(b: *Board, tree: rules.Tree, focus: rules.NodeId, lens: Viewport, settings: *const retro.Settings, pixels: rl.Rectangle) !void {
        if (b.shader == null) {
            const shader = try render_target.loadShader(vertex, fragment, error.PassiveBoardShaderFailed);
            errdefer rl.unloadShader(shader);
            b.key_light = try render_target.requireLocation(shader, "keyLight");
            b.shader = shader;
        }
        if (b.backing.uploaded == 0) {
            (Paint{ .mesh = b.backing.start() }).board();
            try b.backing.upload();
        }
        const lights_changed = b.lights.update(tree, if (b.focus == null) 1 else rl.getFrameTime() / 0.18);
        const tree_dirty = lights_changed or b.mesh.uploaded == 0;
        if (tree_dirty) {
            const paint = Paint{ .mesh = b.mesh.start() };
            for (rules.node_ids) |id| {
                for (rules.nodes.get(id).links) |link| {
                    const strength = b.lights.link(id, link);
                    if (strength > 0) paint.glowLink(id, link, strength);
                }
                const strength = b.lights.levels.get(id);
                if (strength > 0) paint.glowGem(id, strength);
            }
            const glow_vertices = b.mesh.vertices.items.len;
            for (rules.node_ids) |id| {
                const node = rules.nodes.get(id);
                for (node.links) |link| paint.link(id, link, b.lights.link(id, link), node.planned() or rules.nodes.get(link).planned());
            }
            for (rules.node_ids) |id| paint.gem(id, tree, b.lights.levels.get(id));
            try b.mesh.upload();
            b.glow_vertices = glow_vertices;
        }
        const focus_dirty = b.focus != focus or b.selection.uploaded == 0;
        if (focus_dirty) {
            (Paint{ .mesh = b.selection.start() }).focusRing(focus);
            try b.selection.upload();
            b.focus = focus;
        }

        try b.screen.prepareGraphic(settings, pixels);
        const texture = b.screen.target.?.texture;
        const raster = Raster{ .lens = lens, .texture = texture };
        if (!tree_dirty and !focus_dirty and b.raster != null and std.meta.eql(b.raster.?, raster)) return;
        b.screen.setFocus(camera, camera.target);
        b.screen.begin(.black);
        defer rl.endTextureMode();
        rl.setShaderValue(b.shader.?, b.key_light, &board_light, .vec3);
        drawMesh(&b.backing, b.shader.?, camera, texture, 0, null);

        var looking = camera;
        const offset = v(lens.center.x, 0, lens.center.y);
        looking.target = looking.target.add(offset);
        looking.position = looking.position.add(offset);
        looking.fovy /= lens.zoom;
        const pad_x: i32 = @intFromFloat(edge_inset * @as(f32, @floatFromInt(texture.width)) / width);
        const pad_y: i32 = @intFromFloat(edge_inset * @as(f32, @floatFromInt(texture.height)) / height);
        rl.gl.rlEnableScissorTest();
        defer rl.gl.rlDisableScissorTest();
        rl.gl.rlScissor(pad_x, pad_y, texture.width - 2 * pad_x, texture.height - 2 * pad_y);
        const light = lens.light();
        rl.setShaderValue(b.shader.?, b.key_light, &light, .vec3);
        drawMesh(&b.mesh, b.shader.?, looking, texture, b.glow_vertices, &b.selection);
        b.raster = raster;
    }

    fn drawMesh(mesh: *const paper.Mesh, shader: rl.Shader, looking: rl.Camera3D, texture: rl.Texture2D, glow_vertices: usize, selection: ?*const paper.Mesh) void {
        const array = mesh.array orelse return;
        rl.beginMode3D(looking);
        defer rl.endMode3D();
        var projection = rl.gl.rlGetMatrixProjection();
        projection.m0 *= @as(f32, @floatFromInt(texture.width)) * height / (@as(f32, @floatFromInt(texture.height)) * width);
        rl.gl.rlSetMatrixProjection(projection);
        const white = rl.gl.rlGetTextureIdDefault();
        if (glow_vertices > 0) {
            rl.gl.rlDisableDepthMask();
            array.drawRange(shader, white, 0, glow_vertices);
            rl.gl.rlEnableDepthMask();
        }
        array.drawRange(shader, white, glow_vertices, mesh.uploaded - glow_vertices);
        if (selection) |ring| ring.draw(shader, white);
    }

    pub fn deinit(b: *Board) void {
        if (b.shader) |s| rl.unloadShader(s);
        b.backing.deinit();
        b.mesh.deinit();
        b.selection.deinit();
        b.screen.deinit();
    }
};

test "passive paths meet only at shared gems and clear unrelated gems" {
    for (rules.node_ids, 0..) |id, i| for (rules.nodes.get(id).links) |link| {
        const a = atNode(id);
        const b = atNode(link);
        const ab = b.subtract(a);
        for (rules.node_ids) |other| {
            if (other == id or other == link) continue;
            try std.testing.expect(!calc.segmentReachesXZ(a, b, atNode(other), pickRadius(other) + 3.5));
        }
        for (rules.node_ids[0..i]) |other| for (rules.nodes.get(other).links) |end| {
            if (other == link or end == id or end == link) continue;
            const c = atNode(other);
            const d = atNode(end);
            const cd = d.subtract(c);
            const split_ab = calc.crossXZ(ab, c.subtract(a)) * calc.crossXZ(ab, d.subtract(a)) < 0;
            const split_cd = calc.crossXZ(cd, a.subtract(c)) * calc.crossXZ(cd, b.subtract(c)) < 0;
            try std.testing.expect(!split_ab or !split_cd);
        };
    };
}

test "passive light stays put on screen when the tree pans and zooms" {
    var lens = Viewport{};
    const before = lens.pixel(.evergreen);
    lens.pan(.init(35, -28));
    lens.magnify(1.5, middle);
    const screen_light = lens.light().subtract(v(lens.center.x, 0, lens.center.y)).scale(lens.zoom);
    try std.testing.expectApproxEqAbs(board_light.x, screen_light.x, 0.001);
    try std.testing.expectApproxEqAbs(board_light.z, screen_light.z, 0.001);
    try std.testing.expect(!std.meta.eql(before, lens.pixel(.evergreen)));
}

test "passive glow fades together with its owned link" {
    var tree = rules.Tree{ .unspent = 1 };
    var lights = Board.Lights{};
    _ = lights.update(tree, 1);
    try std.testing.expectEqual(@as(f32, 0), lights.link(.root, .strength));
    try std.testing.expect(tree.allocate(.strength));
    try std.testing.expect(lights.update(tree, 0.4));
    try std.testing.expectApproxEqAbs(@as(f32, 0.4), lights.link(.root, .strength), 0.001);
    _ = lights.update(tree, 1);
    try std.testing.expectEqual(@as(f32, 1), lights.link(.root, .strength));
    try std.testing.expect(tree.refund(.strength));
    try std.testing.expect(lights.update(tree, 0.4));
    try std.testing.expectApproxEqAbs(@as(f32, 0.6), lights.link(.root, .strength), 0.001);
    _ = lights.update(tree, 1);
    try std.testing.expectEqual(@as(f32, 0), lights.link(.root, .strength));
}

const Finish = struct {
    color: u24,
    polish: f32,
    emission: f32 = 0,

    fn blend(a: Finish, b: Finish, strength: f32) Finish {
        return .{
            .color = wardrobe.blendHex(a.color, b.color, strength),
            .polish = std.math.lerp(a.polish, b.polish, strength),
            .emission = std.math.lerp(a.emission, b.emission, strength),
        };
    }
};
const gold = Finish{ .color = 0xbd914f, .polish = 0.49 };
const bevel = Finish{ .color = 0x5a452f, .polish = 0.17 };
const rim = Finish{ .color = 0xc79b5d, .polish = 0.40, .emission = 0.30 };
const live_rail = Finish{ .color = 0xe5a755, .polish = 0.38, .emission = 0.60 };
const dark_rail = Finish{ .color = 0x3a322d, .polish = 0.08 };

const Paint = struct {
    mesh: *paper.Mesh,

    pub fn tri(p: Paint, a: V, b: V, c: V, finish: Finish) void {
        p.face(.{ a, b, c }, finish, @splat(finish.emission));
    }

    fn face(p: Paint, points: [3]V, finish: Finish, light: [3]f32) void {
        const a, const b, const c = points;
        const n = paper.triNormal(a, b, c);
        const color = wardrobe.hexColor(finish.color, 255);
        var vertices: [3]paper.Vertex = undefined;
        for (&vertices, points, light) |*vertex_out, point, strength| {
            vertex_out.* = .{ .p = point, .uv = .init(finish.polish, strength), .c = color, .anchor = .{ n.x, n.y, n.z } };
        }
        p.mesh.appendVertices(&vertices);
    }

    fn board(p: Paint) void {
        const x = width / 2;
        const z = height / 2;
        paper.quad(p, v(-x - 1, -1.4, -z - 1), v(-x - 1, -1.4, z + 1), v(x + 1, -1.4, z + 1), v(x + 1, -1.4, -z - 1), Finish{ .color = 0x27282c, .polish = 0 });
        for ([_]f32{ -1, 1 }) |ix| for ([_]f32{ -1, 1 }) |iz| {
            const a = v(ix * (x - 8), -0.8, iz * (z - 18));
            const b = v(ix * (x - 18), -0.8, iz * (z - 8));
            p.rail(a, b, 1.45, 0.65, gold);
            p.rail(a, v(a.x, a.y, 0), 1.05, 0.45, bevel);
            p.rail(b, v(0, b.y, b.z), 1.05, 0.45, bevel);
            const pin = v(ix * (x - 19), -0.8, iz * (z - 19));
            const foot = paper.ringFrom(4, pin, 3.1, 3.1, 0);
            const neck = paper.ringFrom(4, pin.add(v(0, 1.1, 0)), 2.2, 2.2, 0);
            paper.strip(p, &foot, &neck, pin.add(v(0, 2.1, 0)), gold);
        };
    }

    fn rail(p: Paint, a: V, b: V, half_width: f32, rise: f32, finish: Finish) void {
        const direction = b.subtract(a).normalize();
        const side = calc.leftXZ(direction).scale(half_width);
        const ridge = v(0, rise, 0);
        paper.quad(p, a.subtract(side), a.add(ridge), b.add(ridge), b.subtract(side), finish);
        paper.quad(p, a.add(ridge), a.add(side), b.add(side), b.add(ridge), finish);
    }

    fn glowLink(p: Paint, id: rules.NodeId, other: rules.NodeId, strength: f32) void {
        const offset = v(0, -1.33, 0);
        const a = atNode(id).add(offset);
        const b = atNode(other).add(offset);
        const dir = b.subtract(a).normalize();
        const finish = Finish{ .color = 0xe7a452, .polish = -1 };
        const glow = 0.48 * strength;
        for ([_]f32{ -1, 1 }) |side| {
            const edge = calc.leftXZ(dir).scale(side * 5.5);
            const near = a.add(edge);
            const far = b.add(edge);
            if (side < 0) {
                p.face(.{ a, b, far }, finish, .{ glow, glow, 0 });
                p.face(.{ a, far, near }, finish, .{ glow, 0, 0 });
            } else {
                p.face(.{ a, far, b }, finish, .{ glow, 0, glow });
                p.face(.{ a, near, far }, finish, .{ glow, 0, 0 });
            }
        }
    }

    fn glowGem(p: Paint, id: rules.NodeId, strength: f32) void {
        const at = atNode(id).add(v(0, -1.28, 0));
        const radius = gemRadius(id);
        const outside = paper.ringFrom(16, at, radius + 10, radius + 10, 0);
        const inside = paper.ringFrom(16, at, radius * 0.65, radius * 0.65, 0);
        const finish = Finish{ .color = branchPigment(rules.nodes.get(id).branch), .polish = -1 };
        const glow = 0.67 * strength;
        for (0..outside.len) |i| {
            const j = (i + 1) % outside.len;
            p.face(.{ outside[i], inside[i], inside[j] }, finish, .{ 0, glow, glow });
            p.face(.{ outside[i], inside[j], outside[j] }, finish, .{ 0, glow, 0 });
        }
    }

    fn link(p: Paint, id: rules.NodeId, other: rules.NodeId, strength: f32, planned: bool) void {
        const a = atNode(id);
        const b = atNode(other);
        const offset = v(0, -0.75, 0);
        const finish = (if (planned) dark_rail else bevel).blend(live_rail, strength);
        p.rail(a.add(offset), b.add(offset), std.math.lerp(1.4, 1.8, strength), 0.8, finish);
        if (rules.nodes.get(id).major and rules.nodes.get(other).major) {
            const dir = b.subtract(a).normalize();
            const shoulder = calc.leftXZ(dir).scale(2.8);
            const from = a.add(dir.scale(5));
            const to = b.subtract(dir.scale(5));
            p.rail(from.add(shoulder), to.add(shoulder), 0.62, 0.35, finish);
            p.rail(from.subtract(shoulder), to.subtract(shoulder), 0.62, 0.35, finish);
        }
    }

    fn coronet(p: Paint, at: V, radius: f32, strength: f32) void {
        const setting = (Finish{ .color = 0x88643b, .polish = 0.28 }).blend(rim, strength);
        const feet = paper.ringFrom(12, at.add(v(0, -0.55, 0)), radius + 4.0, radius + 4.0, 0);
        const collar = paper.ringFrom(12, at.add(v(0, 0.78, 0)), radius + 2.35, radius + 2.35, 0);
        paper.strip(p, &feet, &collar, null, setting);
        for ([_]V{ v(0, 0, -1), v(1, 0, 0), v(0, 0, 1), v(-1, 0, 0) }) |dir| {
            const side = calc.leftXZ(dir).scale(1.55);
            const base = at.add(dir.scale(radius + 2.2)).add(v(0, 0.60, 0));
            const point = at.add(dir.scale(radius + crown_tip)).add(v(0, -0.30, 0));
            const peak = at.add(dir.scale(radius + 3.10)).add(v(0, 1.80, 0));
            p.tri(base.subtract(side), peak, point, setting);
            p.tri(point, peak, base.add(side), setting);
        }
    }

    fn gem(p: Paint, id: rules.NodeId, tree: rules.Tree, strength: f32) void {
        const node = rules.nodes.get(id);
        const at = atNode(id);
        const radius = gemRadius(id);
        const reachable = tree.reachable(id) and !node.planned();
        const pigment = branchPigment(node.branch);
        const turn = gemTurn(id);
        const base = gemRing(at.add(v(0, -1.2, 0)), radius + 2.45, turn);
        const lip = gemRing(at.add(v(0, 0.75, 0)), radius + 1.4, turn);
        const seat = gemRing(at, radius - 0.35, turn);
        if (node.capstone != null) p.coronet(at, radius, strength);
        paper.strip(p, &base, &lip, null, .{ .color = paper.tintHex(pigment, std.math.lerp(0.38, 0.83, strength)), .polish = 0.20 });
        paper.strip(p, &lip, &seat, null, bevel.blend(rim, strength));

        const round = gemRing(at.add(v(0, radius * 0.57, 0)), radius * 0.72, turn);
        const crown = gemRing(at.add(v(0, radius * 0.83, 0)), radius * 0.38, turn);
        const glass = (Finish{
            .color = paper.tintHex(pigment, if (reachable) 0.62 else if (node.planned()) 0.34 else 0.45),
            .polish = if (reachable) 0.32 else 0.20,
        }).blend(.{ .color = pigment, .polish = 0.84, .emission = 0.65 }, strength);
        paper.strip(p, &seat, &round, null, glass);
        paper.strip(p, &round, &crown, at.add(v(0, radius * 0.91, 0)), glass);
    }

    fn focusRing(p: Paint, id: rules.NodeId) void {
        const at = atNode(id);
        const turn = gemTurn(id);
        const radius = gemRadius(id) + (if (rules.nodes.get(id).capstone != null) @as(f32, 7.35) else 4.85);
        const outside = gemRing(at.add(v(0, -0.35, 0)), radius, turn);
        const inside = gemRing(at.add(v(0, 0.05, 0)), radius - 1.2, turn);
        paper.strip(p, &outside, &inside, null, Finish{ .color = 0xffdd94, .polish = 0.49 });
    }
};
