const std = @import("std");
const rl = @import("raylib");
const calc = @import("calc.zig");
const capture = @import("capture.zig");
const paper = @import("paper.zig");
const camera = @import("play_camera.zig");
const V = rl.Vector3;

const columns = 6;
const cells = columns * 5;
pub const pixels_per_unit = @import("hud.zig").View.reference_h / camera.height;

pub fn Study(comptime folder: []const u8, comptime width: usize) type {
    return SizedStudy(folder, width, 360);
}

pub fn SizedStudy(comptime folder: []const u8, comptime width: usize, comptime height: usize) type {
    const View = Sheet(width, height);
    return struct {
        const Self = @This();

        play: View,
        side: View,

        pub fn open(comptime flag: []const u8, center: V) !?Self {
            if (!std.process.hasEnvVarConstant(flag)) return null;
            try capture.prepareFolder(folder);
            return .{
                .play = View.init(.init(-camera.offset.z, camera.offset.y, 0), center, pixels_per_unit),
                .side = View.init(.init(-1, 0, 0), center, 54),
            };
        }

        pub fn deinit(s: *Self) void {
            s.play.deinit();
            s.side.deinit();
        }

        pub fn frame(s: *Self, center: V) void {
            s.play.center = center;
            s.side.center = center;
        }

        pub fn add(s: *Self, meshes: []const *const paper.Mesh, last: bool) !void {
            try s.play.add(meshes, folder ++ "/play", last);
            try s.side.add(meshes, folder ++ "/side", last);
        }
    };
}

fn Sheet(comptime width: usize, comptime height: usize) type {
    return struct {
        const Self = @This();

        sheet: capture.Sheet,
        depth: [width * height]f32 = undefined,
        view: paper.Frame,
        center: V,
        count: usize = 0,

        fn init(eye: V, center: V, zoom: f32) Self {
            const z = eye.normalize();
            const x = V.init(0, 1, 0).crossProduct(z).normalize();
            const axes = paper.Frame{ .origin = calc.zero, .x = x, .y = x.crossProduct(z), .z = z };
            return .{
                .sheet = capture.Sheet.init(cells, columns, width, height),
                .view = axes.scaled(zoom),
                .center = center,
            };
        }

        fn deinit(s: *Self) void {
            s.sheet.deinit();
        }

        fn add(s: *Self, meshes: []const *const paper.Mesh, prefix: []const u8, last: bool) !void {
            const slot = s.count % cells;
            const x: i32 = @intCast(slot % columns * width);
            const y: i32 = @intCast(slot / columns * height);
            if (slot == 0) rl.imageClearBackground(&s.sheet.image, .blank);
            rl.imageDrawRectangle(&s.sheet.image, x, y, width - 1, height - 1, .init(54, 50, 68, 255));
            @memset(&s.depth, -std.math.inf(f32));
            for (meshes) |mesh| {
                if (mesh.out_of_memory) return error.OutOfMemory;
                if (mesh.vertices.items.len == 0) continue;
                var triangles = std.mem.window(paper.Vertex, mesh.vertices.items, 3, 3);
                while (triangles.next()) |tri| s.triangle(x, y, tri[0..3]);
            }
            s.count += 1;
            if (last or slot + 1 == cells) {
                var buf: [128]u8 = undefined;
                const name = try std.fmt.bufPrint(&buf, "{s}-{d:0>4}-{d:0>4}.png", .{ prefix, s.count - 1 - slot, s.count - 1 });
                rl.setTraceLogLevel(.none);
                defer rl.setTraceLogLevel(.info);
                try s.sheet.save(name);
            }
        }

        fn project(s: *const Self, point: V) V {
            const p = point.subtract(s.center);
            return .init(width / 2 + p.dotProduct(s.view.x), height / 2 + p.dotProduct(s.view.y), p.dotProduct(s.view.z));
        }

        fn triangle(s: *Self, left: i32, top: i32, tri: *const [3]paper.Vertex) void {
            const a = s.project(tri[0].p);
            const b = s.project(tri[1].p);
            const c = s.project(tri[2].p);
            const normal = paper.triNormal(a, b, c);
            if (@abs(normal.z) < 0.001) return;
            const color = paper.tint(tri[0].c, 0.65 + 0.7 * @abs(normal.normalize().dotProduct(.init(-0.4, -0.8, 0.42))));
            const ab = b.subtract(a);
            const ac = c.subtract(a);
            const x0: usize = @intFromFloat(@max(0, @min(a.x, b.x, c.x)));
            const y0: usize = @intFromFloat(@max(0, @min(a.y, b.y, c.y)));
            var y = y0;
            while (y < height - 1 and calc.number(y) <= @max(a.y, b.y, c.y)) : (y += 1) {
                var x = x0;
                while (x < width - 1 and calc.number(x) <= @max(a.x, b.x, c.x)) : (x += 1) {
                    const dx = calc.number(x) - a.x;
                    const dy = calc.number(y) - a.y;
                    const u = (dx * ac.y - dy * ac.x) / normal.z;
                    const w = (dy * ab.x - dx * ab.y) / normal.z;
                    if (u < 0 or w < 0 or u + w > 1) continue;
                    const z = a.z + u * ab.z + w * ac.z;
                    const depth = &s.depth[y * width + x];
                    if (z <= depth.*) continue;
                    depth.* = z;
                    rl.imageDrawPixel(&s.sheet.image, left + @as(i32, @intCast(x)), top + @as(i32, @intCast(y)), color);
                }
            }
        }
    };
}
