const std = @import("std");
const rl = @import("raylib");
const paper = @import("paper.zig");
const wardrobe = @import("wardrobe.zig");
const foliage = @import("foliage.zig");
const V = rl.Vector3;
const v = V.init;
const Color = rl.Color;

pub fn rgb(hex: u24) Color {
    return wardrobe.hexColor(hex, 255);
}
pub fn height(p: V, y: f32) V {
    return v(p.x, y, p.z);
}
const Recording = struct {
    vertices: *std.ArrayListUnmanaged(paper.Vertex),
    uv: rl.Vector2 = .init(0, 0),
    anchor: [3]f32 = .{ 0, 0, 0 },
    root: ?V = null,
    failed: bool = false,
};
threadlocal var recording: ?*Recording = null;

pub fn record(vertices: *std.ArrayListUnmanaged(paper.Vertex), comptime draw: anytype, args: anytype) !void {
    var capture = Recording{ .vertices = vertices };
    const previous = recording;
    recording = &capture;
    defer recording = previous;
    const result = @call(.auto, draw, args);
    if (@TypeOf(result) != void) try result;
    if (capture.failed) return error.OutOfMemory;
}

pub const Pen = struct {
    projection: enum { none, xy, zy } = .none,

    pub fn tri(self: Pen, a: V, b: V, c: V, color: Color) void {
        if (recording) |capture| {
            paper.appendTri(capture.vertices, a, b, c, color, capture.uv) catch {
                capture.failed = true;
                return;
            };
            const list = capture.vertices.items;
            for (list[list.len - 3 ..]) |*vertex| {
                vertex.anchor = switch (self.projection) {
                    .none => capture.anchor,
                    .xy => .{ vertex.p.x, vertex.p.y, paper.material_anchor_offset + 1 },
                    .zy => .{ vertex.p.z, vertex.p.y, paper.material_anchor_offset + 1 },
                };
                const root = capture.root orelse continue;
                vertex.arm = vertex.p.distance(root);
                vertex.stem = foliage.stemFrom(root, vertex.p);
            }
        } else rl.drawTriangle3D(a, b, c, color);
    }
};
pub const pen = Pen{};

pub fn tri(a: V, b: V, c: V, color: Color) void {
    pen.tri(a, b, c, color);
}

pub fn texCoord(u: f32, w: f32) void {
    if (recording) |capture| capture.uv = rl.Vector2.init(u, w) else rl.gl.rlTexCoord2f(u, w);
}

// Immediate drawing has no anchor attribute.
pub fn setAnchor(at: [3]f32) void {
    if (recording) |capture| capture.anchor = at;
}

// Triangles recorded until the root clears sway from it with the wind and footsteps.
pub fn setRoot(root: ?V) void {
    if (recording) |capture| capture.root = root;
}

pub fn quad(a: V, b: V, c: V, d: V, color: Color) void {
    paper.quad(pen, a, b, c, d, color);
}

pub fn faced(a: V, b: V, c: V, d: V, toward: V) [4]V {
    const first = paper.triNormal(a, b, c).dotProduct(toward);
    const facing_amount = if (first != 0) first else paper.triNormal(a, c, d).dotProduct(toward);
    return if (facing_amount >= 0) .{ a, b, c, d } else .{ d, c, b, a };
}

pub fn facing(a: V, b: V, c: V, d: V, toward: V, color: Color) void {
    const face = faced(a, b, c, d, toward);
    quad(face[0], face[1], face[2], face[3], color);
}

test "a failed canvas recording releases its destination and UV" {
    var vertices = std.ArrayListUnmanaged(paper.Vertex){};
    defer vertices.deinit(std.heap.page_allocator);
    const Draw = struct {
        fn fail() error{Stopped}!void {
            texCoord(0.3, 0.7);
            return error.Stopped;
        }
    };
    try std.testing.expectError(error.Stopped, record(&vertices, Draw.fail, .{}));
    try std.testing.expect(recording == null);
    try record(&vertices, tri, .{ v(0, 0, 0), v(1, 0, 0), v(0, 1, 0), Color.white });
    try std.testing.expectEqual(@as(usize, 3), vertices.items.len);
    for (vertices.items) |vertex| try std.testing.expectEqual(rl.Vector2.init(0, 0), vertex.uv);
}
