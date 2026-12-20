const std = @import("std");
const rl = @import("raylib");
const art = @import("art.zig");
const foe_kind = @import("foe_kind.zig");
const paper = @import("paper.zig");
const render_target = @import("render_target.zig");
const effects_art = @import("effects_art.zig");

const OrthoProjection = render_target.OrthoProjection;
const V = rl.Vector3;
const v = V.init;

// Each fading foe takes two texture units in a compositing pass.
pub const max_layers = @min(foe_kind.slots, 6);

// Bottom-left OpenGL pixel coordinates.
pub const PixelRect = struct {
    x: i32,
    y: i32,
    width: i32,
    height: i32,

    fn init(x: i32, y: i32, width: i32, height: i32) PixelRect {
        return .{ .x = x, .y = y, .width = width, .height = height };
    }

    fn right(rect: PixelRect) i32 {
        return rect.x + rect.width;
    }

    fn top(rect: PixelRect) i32 {
        return rect.y + rect.height;
    }

    fn contains(rect: PixelRect, x: i32, y: i32) bool {
        return x >= rect.x and x < rect.right() and y >= rect.y and y < rect.top();
    }

    pub fn enclosing(a: PixelRect, b: PixelRect) PixelRect {
        const x = @min(a.x, b.x);
        const y = @min(a.y, b.y);
        return init(x, y, @max(a.right(), b.right()) - x, @max(a.top(), b.top()) - y);
    }

    fn area(rect: PixelRect) u64 {
        return @as(u64, @intCast(rect.width)) * @as(u64, @intCast(rect.height));
    }

    pub fn uniform(rect: PixelRect) [4]i32 {
        return .{ rect.x, rect.y, rect.right(), rect.top() };
    }

    fn edge(ndc: f32, size: i32, upper: bool) i32 {
        const extent: f32 = @floatFromInt(size);
        const pixel = (ndc + 1) * (extent * 0.5);
        const padded = if (upper) @ceil(pixel) + 1 else @floor(pixel) - 1;
        return @intFromFloat(std.math.clamp(padded, 0, extent));
    }

    fn forSphere(projection: OrthoProjection, center: V, radius: f32, width: i32, height: i32) ?PixelRect {
        return forExtents(projection.sphere(center, radius), width, height);
    }

    pub fn forExtents(b: OrthoProjection.Ellipse, width: i32, height: i32) ?PixelRect {
        return fromClipBounds(.init(b.x - b.rx, b.y - b.ry), .init(b.x + b.rx, b.y + b.ry), width, height);
    }

    pub fn fromClipBounds(low: rl.Vector2, high: rl.Vector2, width: i32, height: i32) ?PixelRect {
        const x = edge(low.x, width, false);
        const y = edge(low.y, height, false);
        const x1 = edge(high.x, width, true);
        const y1 = edge(high.y, height, true);
        if (x >= x1 or y >= y1) return null;
        return init(x, y, x1 - x, y1 - y);
    }

    fn overlaps(a: PixelRect, b: PixelRect) bool {
        return a.x < b.right() and b.x < a.right() and a.y < b.top() and b.y < a.top();
    }

    pub fn region(rect: PixelRect, projection: OrthoProjection, width: i32, height: i32) OrthoProjection {
        const w: f32 = @floatFromInt(width);
        const h: f32 = @floatFromInt(height);
        var clipped = projection;
        clipped.low = .init(2 * @as(f32, @floatFromInt(rect.x)) / w - 1, 2 * @as(f32, @floatFromInt(rect.y)) / h - 1);
        clipped.high = .init(2 * @as(f32, @floatFromInt(rect.right())) / w - 1, 2 * @as(f32, @floatFromInt(rect.top())) / h - 1);
        return clipped;
    }
};
pub const FadedFoes = struct {
    pub const Entry = struct {
        foe: usize,
        rect: PixelRect,
        region: effects_art.Region,
        depth: f32,
    };
    entries: std.BoundedArray(Entry, foe_kind.slots) = .{},
    batch_ends: std.BoundedArray(usize, foe_kind.slots) = .{},
    layers: usize = 0,

    pub fn project(actors: *const art.Actors, camera: rl.Camera3D, screen: *const effects_art.Region, w: i32, h: i32) FadedFoes {
        var faded = FadedFoes{};
        const forward = render_target.cameraForward(camera);
        for (actors.visibility, 0..) |opacity, i| {
            if (opacity <= 0 or opacity >= 1) continue;
            const bounds = actors.foes[i].?.bounds;
            const rect = if (screen.* == .ortho)
                PixelRect.forSphere(screen.ortho, bounds.center, bounds.radius, w, h) orelse continue
            else if (effects_art.reachesRegion(screen, bounds))
                PixelRect.init(0, 0, w, h)
            else
                continue;
            const region: effects_art.Region = if (screen.* == .ortho) .{ .ortho = rect.region(screen.ortho, w, h) } else screen.*;
            faded.entries.appendAssumeCapacity(.{ .foe = i, .rect = rect, .region = region, .depth = rl.math.vector3DotProduct(bounds.center, forward) });
        }
        faded.arrangeBatches();
        return faded;
    }

    fn finishBatch(faded: *FadedFoes, end: usize) void {
        const start = if (faded.batch_ends.len == 0) 0 else faded.batch_ends.constSlice()[faded.batch_ends.len - 1];
        if (start == end) return;
        faded.batch_ends.appendAssumeCapacity(end);
        faded.layers = @max(faded.layers, end - start);
    }

    fn arrangeBatches(faded: *FadedFoes) void {
        const entries = faded.entries.slice();
        if (entries.len <= max_layers) return faded.finishBatch(entries.len);
        var batch_size: usize = 0;
        var first: usize = 0;
        while (first < entries.len) {
            var end = first + 1;
            var member = first;
            while (member < end) : (member += 1) {
                var next = end;
                while (next < entries.len) : (next += 1) {
                    if (!entries[member].rect.overlaps(entries[next].rect)) continue;
                    std.mem.swap(Entry, &entries[next], &entries[end]);
                    end += 1;
                }
            }
            var group_start = first;
            if (batch_size + end - first > max_layers) {
                faded.finishBatch(first);
                batch_size = 0;
            }
            if (end - first > max_layers) {
                std.mem.sort(Entry, entries[first..end], {}, effects_art.deeperFirst(Entry));
                while (end - group_start > max_layers) {
                    group_start += max_layers;
                    faded.finishBatch(group_start);
                }
            }
            batch_size += end - group_start;
            first = end;
        }
        faded.finishBatch(entries.len);
    }
};

pub fn compositeRanks(rectangles: []const PixelRect) usize {
    if (rectangles.len < 2) return rectangles.len;
    var ranks: usize = 0;
    for (rectangles) |a| for (rectangles) |b| {
        const x = a.x;
        const y = b.y;
        if (!a.contains(x, y) or !b.contains(x, y)) continue;
        var sharing: usize = 0;
        for (rectangles) |rect| {
            sharing += @intFromBool(rect.contains(x, y));
        }
        if (sharing == rectangles.len) return sharing;
        ranks = @max(ranks, sharing);
    };
    return ranks;
}

pub fn overlapBounds(rectangles: []const PixelRect) ?PixelRect {
    var bounds: ?PixelRect = null;
    for (rectangles, 0..) |a, i| for (rectangles[0..i]) |b| {
        if (!a.overlaps(b)) continue;
        const x = @max(a.x, b.x);
        const y = @max(a.y, b.y);
        const overlap = PixelRect.init(x, y, @min(a.right(), b.right()) - x, @min(a.top(), b.top()) - y);
        bounds = if (bounds) |old| old.enclosing(overlap) else overlap;
    };
    return bounds;
}

test "upper fade ranks only cover pixels shared by two or more rectangles" {
    const a = PixelRect.init(0, 0, 160, 220);
    const b = PixelRect.init(100, 0, 160, 220);
    const far = PixelRect.init(1760, 0, 160, 220);
    try std.testing.expect(overlapBounds(&.{ a, far }) == null);
    try std.testing.expectEqual(PixelRect.init(100, 0, 60, 220), overlapBounds(&.{ a, b, far }).?);
    const c = PixelRect.init(1750, 200, 30, 80);
    try std.testing.expectEqual(PixelRect.init(100, 0, 1680, 220), overlapBounds(&.{ a, b, c, far }).?);
}

pub fn splitFoeScissors(rectangles: []const PixelRect, bounds: PixelRect) bool {
    if (rectangles.len < 2) return false;
    const minimum_saved_per_draw = 8192;
    const total = bounds.area();
    var covered: u64 = 0;
    for (rectangles) |rect| covered += rect.area();
    return covered <= total / 2 and total - covered >= minimum_saved_per_draw * (rectangles.len - 1);
}

test "faded foe passes equal the largest number of rectangles sharing a pixel" {
    const rect = PixelRect.init(0, 0, 10, 10);
    const touching = PixelRect.init(10, 2, 10, 10);
    const away = PixelRect.init(0, 10, 10, 10);
    const small = PixelRect.init(8, 3, 2, 6);
    try std.testing.expectEqual(@as(usize, 1), compositeRanks(&.{ rect, touching, away }));
    try std.testing.expectEqual(@as(usize, 2), compositeRanks(&.{ rect, touching, small }));
    try std.testing.expectEqual(@as(usize, 3), compositeRanks(&.{ rect, PixelRect.init(9, 4, 3, 7), small }));
    try std.testing.expectEqual(@as(usize, 2), compositeRanks(&.{ rect, PixelRect.init(0, 0, 4, 4), PixelRect.init(6, 6, 4, 4) }));
    try std.testing.expectEqual(@as(usize, 3), compositeRanks(&.{ PixelRect.init(0, 3, 10, 4), PixelRect.init(3, 0, 4, 10), PixelRect.init(2, 2, 6, 6) }));
}

test "a disjoint faded foe pass splits only when it skips substantial empty area" {
    const first = PixelRect.init(0, 0, 160, 220);
    try std.testing.expect(splitFoeScissors(&.{ first, PixelRect.init(1760, 0, 160, 220) }, PixelRect.init(0, 0, 1920, 220)));
    try std.testing.expect(!splitFoeScissors(&.{ first, PixelRect.init(160, 0, 160, 220) }, PixelRect.init(0, 0, 320, 220)));
    try std.testing.expect(!splitFoeScissors(&.{ PixelRect.init(0, 0, 10, 10), PixelRect.init(160, 0, 10, 10) }, PixelRect.init(0, 0, 170, 10)));
}

test "offscreen fades do not split visible foes across batches" {
    var actors: art.Actors = undefined;
    actors.visibility = @splat(0);
    const count = max_layers + 1;
    for (0..count) |i| {
        actors.visibility[i] = 0.5;
        const x: f32 = if (i == 0 or i == max_layers) 0 else 100;
        actors.foes[i] = .at(.{ .pib = .{ .pos = v(x, 0, @floatFromInt(i)), .face = v(0, 0, 1) } });
    }
    var camera = rl.Camera3D{ .position = v(0, 0, 15), .target = v(0, 0, 0), .up = v(0, 1, 0), .fovy = 10, .projection = .orthographic };
    const view = rl.math.matrixLookAt(camera.position, camera.target, camera.up);
    const matrix = rl.math.matrixMultiply(view, rl.math.matrixOrtho(-5, 5, -5, 5, 0.1, 50));
    const screen = effects_art.Region{ .ortho = .init(matrix) };
    const faded = FadedFoes.project(&actors, camera, &screen, 256, 256);
    try std.testing.expectEqual(@as(usize, 2), faded.entries.len);
    try std.testing.expectEqual(@as(usize, 2), faded.layers);
    try std.testing.expectEqual(@as(usize, 0), faded.entries.constSlice()[0].foe);
    try std.testing.expectEqual(max_layers, faded.entries.constSlice()[1].foe);
    try std.testing.expectEqual(faded.entries.constSlice()[0].rect, faded.entries.constSlice()[1].rect);
    actors.visibility[0] = 0;
    actors.visibility[max_layers] = 0;
    try std.testing.expectEqual(@as(usize, 0), FadedFoes.project(&actors, camera, &screen, 256, 256).layers);
    camera.projection = .perspective;
    const portrait = effects_art.Region{ .perspective = .init(rl.math.matrixMultiply(view, rl.math.matrixPerspective(std.math.pi / 2.0, 1, 0.1, 50))) };
    try std.testing.expectEqual(@as(usize, 0), FadedFoes.project(&actors, camera, &portrait, 256, 256).layers);
    actors.visibility[0] = 0.5;
    const visible = FadedFoes.project(&actors, camera, &portrait, 256, 256);
    try std.testing.expectEqual(@as(usize, 1), visible.layers);
    try std.testing.expectEqual(PixelRect.init(0, 0, 256, 256), visible.entries.constSlice()[0].rect);
}

test "visible foes that can overlap stay in the same compositing batch" {
    var faded = FadedFoes{};
    for (0..max_layers + 1) |i| {
        const x = if (i == max_layers) 2 else @as(i32, @intCast(i)) * 8;
        faded.entries.appendAssumeCapacity(.{
            .foe = i,
            .rect = .{ .x = x, .y = 0, .width = 4, .height = 4 },
            .region = .all,
            .depth = @floatFromInt(max_layers - i),
        });
    }
    faded.arrangeBatches();
    try std.testing.expectEqualSlices(usize, &.{ max_layers, max_layers + 1 }, faded.batch_ends.constSlice());
    try std.testing.expectEqual(@as(usize, 0), faded.entries.constSlice()[0].foe);
    try std.testing.expectEqual(max_layers, faded.entries.constSlice()[1].foe);
}

test "fade layer clips orthographic silhouettes in framebuffer pixels" {
    const view = rl.math.matrixLookAt(v(1, 2, 3), v(1, 2, 0), v(0, 1, 0));
    const projection = rl.math.matrixOrtho(-4, 4, -2, 2, 0.1, 20);
    const m = OrthoProjection.init(rl.math.matrixMultiply(view, projection));
    inline for (.{ .{ 800, 400 }, .{ 320, 144 } }) |size| {
        const w, const h = size;
        const rect = PixelRect.forSphere(m, v(3, 1, 0), 0.5, w, h).?;
        try std.testing.expectEqual(PixelRect{
            .x = w * 11 / 16 - 1,
            .y = h / 8 - 1,
            .width = w / 8 + 2,
            .height = h / 4 + 2,
        }, rect);
        const corner = PixelRect.forSphere(m, v(-3, 4, 0), 0.5, w, h).?;
        try std.testing.expectEqual(@as(i32, 0), corner.x);
        try std.testing.expectEqual(@as(i32, h), corner.y + corner.height);
        try std.testing.expect(PixelRect.forSphere(m, v(7, 2, 0), 0.5, w, h) == null);
    }
}

test "a fade layer's region keeps exactly the effects whose pixels can reach its rectangle" {
    const view = rl.math.matrixLookAt(v(1, 2, 3), v(1, 2, 0), v(0, 1, 0));
    const m = OrthoProjection.init(rl.math.matrixMultiply(view, rl.math.matrixOrtho(-4, 4, -2, 2, 0.1, 20)));
    const w = 800;
    const h = 400;
    const rect = PixelRect.forSphere(m, v(3, 1, 0), 0.5, w, h).?;
    const region = effects_art.Region{ .ortho = rect.region(m, w, h) };
    var kept: usize = 0;
    var culled: usize = 0;
    for (0..41) |i| for (0..21) |j| {
        const at = v(-3 + 0.2 * @as(f32, @floatFromInt(i)), 0.2 * @as(f32, @floatFromInt(j)), 0);
        const effect = paper.Bounds{ .center = at, .radius = 0.3 };
        const center = PixelRect.forSphere(m, at, 0, w, h).?;
        if (std.meta.eql(rect.enclosing(center), rect)) {
            try std.testing.expect(effects_art.reachesRegion(&region, effect));
            kept += 1;
        }
        const pixels = PixelRect.forSphere(m, at, effect.radius, w, h).?;
        if (!pixels.overlaps(rect)) {
            try std.testing.expect(!effects_art.reachesRegion(&region, effect));
            culled += 1;
        }
    };
    try std.testing.expect(kept > 0 and culled > 0);
}
