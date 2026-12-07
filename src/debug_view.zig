const std = @import("std");
const rl = @import("raylib");
const hud = @import("hud.zig");
const editor_ui = @import("editor_ui.zig");
const terrain = @import("terrain.zig");
const Settings = @import("retro.zig").Settings;

pub const Mode = enum { play, playtest, editor };

fn coords(buf: []u8, label: []const u8, p: rl.Vector3) [:0]const u8 {
    return std.fmt.bufPrintZ(buf, "{s}   X {d:.2}   Y {d:.2}   Z {d:.2}", .{ label, p.x, p.y, p.z }) catch unreachable;
}

pub fn groundPoint(camera: rl.Camera3D, settings: *const Settings, ground: *const terrain.Ground, pointer: rl.Vector2) ?rl.Vector3 {
    const size = @import("render_target.zig").windowPixels();
    const ray = rl.getScreenToWorldRay(settings.curvePointer(pointer, size.x, size.y), camera);
    const hit = @import("editor_tool.zig").groundHit(ray, ground) orelse return null;
    return if (ground.surfaceCell(hit.x, hit.z) != null) hit else null;
}

const world = @import("world.zig");
const Editor = @import("editor.zig").Editor;
const pick = @import("editor_tool.zig");
const V = rl.Vector3;
const v2 = rl.Vector2.init;

const Scene = struct {
    camera: rl.Camera3D,
    settings: *const Settings,
    ground: *const terrain.Ground,
    view: hud.View,
    size: rl.Vector2,
    viewport: rl.Rectangle,
    xmin: f32,
    xmax: f32,
    zmin: f32,
    zmax: f32,

    fn init(camera: rl.Camera3D, settings: *const Settings, ground: *const terrain.Ground, view: hud.View, size: rl.Vector2, mode: Mode) Scene {
        const left = if (mode == .editor) editor_ui.rail * editor_ui.zoom else 0;
        const right = view.w - (if (mode == .editor) editor_ui.inspector * editor_ui.zoom else 0);
        var scene = Scene{ .camera = camera, .settings = settings, .ground = ground, .view = view, .size = size, .viewport = rl.Rectangle.init(left, 0, right - left, view.h), .xmin = ground.hx, .xmax = -ground.hx, .zmin = ground.hz, .zmax = -ground.hz };
        for ([_]f32{ left, right }) |x| for ([_]f32{ 0, view.h }) |y| {
            const px = settings.curvePointer(v2(x * view.scale, y * view.scale), size.x, size.y);
            const ray = rl.getScreenToWorldRay(px, camera);
            for ([_]i8{ terrain.min_level, terrain.max_level }) |level| {
                const h = @import("arena.zig").floor_y + terrain.levelRise(level);
                const p = @import("calc.zig").heightHit(ray.position, ray.direction, h) orelse continue;
                scene.xmin = @min(scene.xmin, p.x);
                scene.xmax = @max(scene.xmax, p.x);
                scene.zmin = @min(scene.zmin, p.z);
                scene.zmax = @max(scene.zmax, p.z);
            }
        };
        scene.xmin = @max(-ground.hx, scene.xmin - 2);
        scene.xmax = @min(ground.hx, scene.xmax + 2);
        scene.zmin = @max(-ground.hz, scene.zmin - 2);
        scene.zmax = @min(ground.hz, scene.zmax + 2);
        return scene;
    }

    fn project(s: Scene, p: V) rl.Vector2 {
        return s.view.toView(s.settings.projectWorld(p, s.camera, s.size));
    }

    fn point(s: Scene, x: f32, z: f32) rl.Vector2 {
        return s.project(V.init(x, s.ground.surfaceY(x, z), z));
    }

    fn line(s: Scene, fixed: f32, lo: f32, hi: f32, along_x: bool, ink: rl.Color) void {
        var t = lo;
        var prev = if (along_x) s.point(t, fixed) else s.point(fixed, t);
        while (t < hi) {
            t = @min(hi, t + terrain.cell);
            const next = if (along_x) s.point(t, fixed) else s.point(fixed, t);
            rl.drawLineEx(prev, next, 1, ink);
            prev = next;
        }
    }

    fn grid(s: Scene, font: rl.Font, alpha: f32) void {
        const spacing = @exp2(@ceil(@log2(@max(1, s.camera.fovy / 4))));
        const ink = hud.ivory.fade(0.28 * alpha);
        const x0 = @ceil(s.xmin / spacing) * spacing;
        const z0 = @ceil(s.zmin / spacing) * spacing;
        var z = z0;
        while (z <= s.zmax) : (z += spacing) s.line(z, s.xmin, s.xmax, true, ink);
        var x = x0;
        while (x <= s.xmax) : (x += spacing) {
            s.line(x, s.zmin, s.zmax, false, ink);
            z = z0;
            while (z <= s.zmax) : (z += spacing) {
                const at = s.point(x, z);
                if (!rl.checkCollisionPointRec(at, s.viewport)) continue;
                var buf: [48]u8 = undefined;
                const label = std.fmt.bufPrintZ(&buf, "X{d:.0} Z{d:.0}", .{ x, z }) catch unreachable;
                hud.label(font, label, at.x + 3, at.y + 1, 14, 0, hud.dim.fade(alpha));
            }
        }
    }

    fn labelable(s: Scene, p: world.Placement) bool {
        const landmark = p.kind.ruin() or switch (p.kind) {
            .tree, .snag, .gate, .boulder => true,
            else => false,
        };
        return landmark and p.x >= s.xmin - 4 and p.x <= s.xmax + 4 and p.z >= s.zmin - 4 and p.z <= s.zmax + 4;
    }

    fn hovered(s: Scene, placements: []const world.Placement, pointer: rl.Vector2) ?usize {
        const ray = rl.getScreenToWorldRay(s.settings.curvePointer(pointer, s.size.x, s.size.y), s.camera);
        var best: ?usize = null;
        var score = std.math.inf(f32);
        for (placements, 0..) |p, i| {
            if (!s.labelable(p)) continue;
            const bound = Editor.placementBound(s.ground.seat(p));
            const distance = pick.rayHitsSphere(ray, bound.center, bound.radius) orelse continue;
            if (distance >= score) continue;
            score = distance;
            best = i;
        }
        return best;
    }

    fn tag(s: Scene, font: rl.Font, p: world.Placement, i: usize, highlight: bool, occupied: *std.BoundedArray(rl.Rectangle, 128), alpha: f32) void {
        if (!s.labelable(p)) return;
        const at = s.project(Editor.placementBound(s.ground.seat(p)).center);
        if (!rl.checkCollisionPointRec(at, s.viewport)) return;
        var buf: [96]u8 = undefined;
        const text = std.fmt.bufPrintZ(&buf, "{s} #{d}", .{ @tagName(p.kind), i + 1 }) catch unreachable;
        const width = hud.width(font, text, 16, 0) + 10;
        const x = std.math.clamp(at.x + 10, s.viewport.x, s.viewport.x + s.viewport.width - width);
        const box = rl.Rectangle.init(x, @max(0, at.y - 25), width, 20);
        if (!highlight) {
            for (occupied.constSlice()) |used| if (rl.checkCollisionRecs(used, box)) return;
            occupied.append(box) catch return;
        }
        const ink = if (highlight) hud.gild else hud.ivory;
        rl.drawLineEx(at, v2(box.x, box.y + box.height), 1.5, ink.fade(alpha));
        rl.drawCircleV(at, 2, ink.fade(alpha));
        rl.drawRectangleRec(box, hud.ink.fade(alpha));
        if (highlight) rl.drawRectangleLinesEx(box, 1, ink.fade(alpha));
        hud.label(font, text, box.x + 5, box.y + 1, 16, 0, ink.fade(alpha));
    }
};

pub fn draw(font: rl.Font, mode: Mode, map: []const u8, placements: []const world.Placement, anchor: rl.Vector3, camera: rl.Camera3D, settings: *const Settings, ground: *const terrain.Ground, pointer: rl.Vector2, alpha: f32) ?usize {
    if (alpha <= 0) return null;
    const size = @import("render_target.zig").windowPixels();
    const editor_view = editor_ui.view(size);
    const in_view = rl.checkCollisionPointRec(pointer, rl.Rectangle.init(0, 0, size.x, size.y)) and
        (mode != .editor or editor_ui.inViewport(editor_view, editor_view.toView(pointer).x));
    var target_buf: [160]u8 = undefined;
    const target: [:0]const u8 = if (!in_view) "Pointer   Outside view" else if (groundPoint(camera, settings, ground, pointer)) |p| coords(&target_buf, "Ground", p) else "Pointer   Outside map";
    const view = hud.View.begin();
    defer rl.endMode2D();
    const scene = Scene.init(camera, settings, ground, view, size, mode);
    const selected = if (in_view) scene.hovered(placements, pointer) else null;
    {
        rl.beginScissorMode(@intFromFloat(scene.viewport.x * view.scale), 0, @intFromFloat(scene.viewport.width * view.scale), @intFromFloat(size.y));
        defer rl.endScissorMode();
        scene.grid(font, alpha);
        var occupied: std.BoundedArray(rl.Rectangle, 128) = .{};
        for (placements, 0..) |p, i| if (selected != i) scene.tag(font, p, i, false, &occupied, alpha);
        if (selected) |i| scene.tag(font, placements[i], i, true, &occupied, alpha);
    }
    var header_buf: [160]u8 = undefined;
    const name = @import("world.zig").boundedName(map);
    const header = std.fmt.bufPrintZ(&header_buf, "{s}  /  {s}", .{ @tagName(mode), if (name.len == 0) "Untitled" else name.constSlice() }) catch unreachable;
    var anchor_buf: [160]u8 = undefined;
    const location = coords(&anchor_buf, if (mode == .editor) "Focus" else "Hero", anchor);
    var obj_buf: [180]u8 = undefined;
    var seed_buf: [48]u8 = undefined;
    const obj: [:0]const u8 = if (selected) |i| line: {
        const p = placements[i];
        break :line std.fmt.bufPrintZ(&obj_buf, "{s} #{d}   X {d:.3}   Z {d:.3}", .{ @tagName(p.kind), i + 1, p.x, p.z }) catch unreachable;
    } else "";
    const seed: [:0]const u8 = if (selected) |i| std.fmt.bufPrintZ(&seed_buf, "Seed {d}", .{placements[i].seed}) catch unreachable else "";
    const width = 20 + @max(hud.width(font, location, 18, 0), hud.width(font, target, 18, 0), hud.width(font, header, 18, 0), hud.width(font, obj, 18, 0), hud.width(font, seed, 18, 0));
    const x = if (mode == .editor) (view.w - width) / 2 else view.w - width - 28;
    const y: f32 = if (mode == .editor) 10 else 42;
    hud.rect(x, y, width, if (selected != null) 121 else 75, hud.ink.fade(alpha));
    hud.label(font, header, x + 10, y + 4, 18, 0, hud.gild.fade(alpha));
    hud.label(font, location, x + 10, y + 27, 18, 0, hud.ivory.fade(alpha));
    hud.label(font, target, x + 10, y + 50, 18, 0, hud.ivory.fade(alpha));
    if (selected != null) {
        hud.label(font, obj, x + 10, y + 73, 18, 0, hud.gild.fade(alpha));
        hud.label(font, seed, x + 10, y + 96, 18, 0, hud.ivory.fade(alpha));
    }
    if (in_view) {
        const p = view.toView(pointer);
        rl.drawCircleLinesV(p, 6, rl.Color.black.fade(alpha));
        rl.drawCircleLinesV(p, 5, hud.gild.fade(alpha));
        rl.drawCircleV(p, 1, hud.ivory.fade(alpha));
    }
    return selected;
}
