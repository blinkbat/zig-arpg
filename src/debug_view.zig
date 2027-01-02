const std = @import("std");
const text_format = @import("text_format.zig");
const map_names = @import("map_names.zig");
const placement = @import("placement.zig");
const rl = @import("raylib");
const Occupied = std.BoundedArray(rl.Rectangle, 128);
const hud = @import("hud.zig");
const art = @import("hud_art.zig");
const editor_ui = @import("editor_ui.zig");
const terrain = @import("terrain.zig");
const retro = @import("retro.zig");
const Settings = retro.Settings;

pub const Mode = enum { play, playtest, editor };

const PointLabel = enum { Ground, Focus, Hero };
const point_text = text_format.Format("{s}   X {d:.2}   Y {d:.2}   Z {d:.2}", .{ text_format.longestTag(PointLabel), f32, f32, f32 });
const kind_max = text_format.longestTag(placement.Kind);

fn coords(buf: *point_text.Buffer, label: PointLabel, p: rl.Vector3) [:0]const u8 {
    return point_text.print(buf, .{ @tagName(label), p.x, p.y, p.z });
}

const pick = @import("pick.zig");
const Bounds = @import("paper.zig").Bounds;
const V = rl.Vector3;
const v2 = rl.Vector2.init;
const Editor = @import("editor.zig").Editor;

const Geometry = struct {
    ground: *const terrain.Ground,
    editor: ?*const Editor = null,

    fn bound(g: Geometry, p: placement.Placement) Bounds {
        if (g.editor) |e| return e.bound(p);
        return pick.groundedBound(p, g.ground);
    }
};

const Scene = struct {
    camera: rl.Camera3D,
    projector: retro.Projector,
    geometry: Geometry,
    view: hud.View,
    viewport: rl.Rectangle,
    xmin: f32,
    xmax: f32,
    zmin: f32,
    zmax: f32,

    fn init(camera: rl.Camera3D, settings: *const Settings, geometry: Geometry, view: hud.View, size: rl.Vector2, mode: Mode) Scene {
        const ground = geometry.ground;
        const viewport = if (mode == .editor) editor_ui.viewport(view, editor_ui.zoom) else rl.Rectangle.init(0, 0, view.w, view.h);
        var scene = Scene{ .camera = camera, .projector = retro.Projector.init(camera, size, settings), .geometry = geometry, .view = view, .viewport = viewport, .xmin = ground.hx, .xmax = -ground.hx, .zmin = ground.hz, .zmax = -ground.hz };
        for ([_]f32{ viewport.x, viewport.x + viewport.width }) |x| for ([_]f32{ viewport.y, view.h }) |y| {
            const ray = settings.rayAt(camera, v2(x * view.scale, y * view.scale), size);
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
        return s.view.toView(s.projector.project(p));
    }

    fn point(s: Scene, x: f32, z: f32) rl.Vector2 {
        return s.project(V.init(x, s.geometry.ground.surfaceY(x, z), z));
    }

    fn line(s: Scene, fixed: f32, lo: f32, hi: f32, along_x: bool, ink: rl.Color) void {
        if (hi <= lo) return;
        var t = lo;
        var prev = if (along_x) s.point(t, fixed) else s.point(fixed, t);
        if (s.geometry.ground.flat and s.projector.settings.value(.curve) == 0 and s.camera.projection == .orthographic) {
            const end = if (along_x) s.point(hi, fixed) else s.point(fixed, hi);
            rl.drawLineEx(prev, end, 1, ink);
            return;
        }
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
                const line_text = text_format.Format("X{d:.0} Z{d:.0}", .{ f32, f32 });
                var buf: line_text.Buffer = undefined;
                const label = line_text.print(&buf, .{ x, z });
                hud.label(font, label, at.x + 3, at.y + 1, 14, 0, hud.dim.fade(alpha));
            }
        }
    }

    fn labelable(s: Scene, p: placement.Placement) bool {
        const landmark = p.kind.ruin() or switch (p.kind) {
            .tree, .snag, .fungal_snag, .gate, .iron_gate, .fog_door, .boulder => true,
            else => false,
        };
        return landmark and p.x >= s.xmin - 4 and p.x <= s.xmax + 4 and p.z >= s.zmin - 4 and p.z <= s.zmax + 4;
    }

    fn hovered(s: Scene, placements: []const placement.Placement, ray: rl.Ray) ?usize {
        var near = pick.Nearest{};
        for (placements, 0..) |p, i| if (s.labelable(p)) near.offer(ray, s.geometry.bound(p), i);
        return near.index;
    }

    fn tag(s: Scene, font: rl.Font, p: placement.Placement, i: usize, highlight: bool, occupied: *Occupied, alpha: f32) void {
        if (!s.labelable(p)) return;
        const at = s.project(s.geometry.bound(p).center);
        if (!rl.checkCollisionPointRec(at, s.viewport)) return;
        const tag_text = text_format.Format("{s} #{d}", .{ kind_max, usize });
        var buf: tag_text.Buffer = undefined;
        const text = tag_text.print(&buf, .{ @tagName(p.kind), i + 1 });
        const size = 16;
        const pad = 5;
        const width = hud.width(font, text, size, 0) + 2 * pad;
        const x = std.math.clamp(at.x + 10, s.viewport.x, s.viewport.x + s.viewport.width - width);
        const box = rl.Rectangle.init(x, @max(0, at.y - 25), width, 20);
        if (!highlight) {
            for (occupied.constSlice()) |used| if (rl.checkCollisionRecs(used, box)) return;
            occupied.append(box) catch return;
        }
        const ink = if (highlight) hud.gild else hud.ivory;
        rl.drawLineEx(at, v2(box.x, box.y + box.height), 1.5, ink.fade(alpha));
        rl.drawCircleV(at, 2, ink.fade(alpha));
        hud.panel(box, art.faded(hud.ink, alpha));
        if (highlight) rl.drawRectangleLinesEx(box, 1, ink.fade(alpha));
        hud.label(font, text, box.x + pad, box.y + 1, size, 0, ink.fade(alpha));
    }
};

pub fn draw(font: rl.Font, mode: Mode, map: []const u8, placements: []const placement.Placement, anchor: rl.Vector3, camera: rl.Camera3D, settings: *const Settings, area: *const @import("arena.zig").Arena, pointer: rl.Vector2, alpha: f32) ?usize {
    return drawCoordinates(font, mode, map, placements, anchor, camera, settings, .{ .ground = area.groundMap() }, pointer, alpha);
}

pub fn drawEditor(font: rl.Font, e: *const Editor, settings: *const Settings, pointer: rl.Vector2, alpha: f32) void {
    _ = drawCoordinates(font, .editor, e.name.constSlice(), e.map.placements.items, e.orbit.target, e.orbit.camera(), settings, .{ .ground = e.builtGround(), .editor = e }, pointer, alpha);
}

fn drawCoordinates(font: rl.Font, mode: Mode, map: []const u8, placements: []const placement.Placement, anchor: rl.Vector3, camera: rl.Camera3D, settings: *const Settings, geometry: Geometry, pointer: rl.Vector2, alpha: f32) ?usize {
    if (alpha <= 0) return null;
    const size = @import("render_target.zig").windowPixels();
    const editor_view = editor_ui.view(size);
    const in_view = rl.checkCollisionPointRec(pointer, rl.Rectangle.init(0, 0, size.x, size.y)) and
        (mode != .editor or editor_ui.inViewport(editor_view, editor_view.toView(pointer)));
    const ray = if (in_view) settings.rayAt(camera, pointer, size) else null;
    var target_buf: point_text.Buffer = undefined;
    const target: [:0]const u8 = if (ray) |r|
        if (pick.mapGroundHit(r, geometry.ground)) |p| coords(&target_buf, .Ground, p) else "Pointer   Outside map"
    else
        "Pointer   Outside view";
    const view = hud.View.begin();
    defer rl.endMode2D();
    const scene = Scene.init(camera, settings, geometry, view, size, mode);
    const selected = if (ray) |r| scene.hovered(placements, r) else null;
    {
        const clip = scene.viewport;
        rl.beginScissorMode(@intFromFloat(clip.x * view.scale), @intFromFloat(clip.y * view.scale), @intFromFloat(clip.width * view.scale), @intFromFloat(clip.height * view.scale));
        defer rl.endScissorMode();
        scene.grid(font, alpha);
        var occupied: Occupied = .{};
        for (placements, 0..) |p, i| if (selected != i) scene.tag(font, p, i, false, &occupied, alpha);
        if (selected) |i| scene.tag(font, placements[i], i, true, &occupied, alpha);
    }
    const header_text = text_format.Format("{s}  /  {s}", .{ text_format.longestTag(Mode), map_names.name_capacity });
    var header_buf: header_text.Buffer = undefined;
    const name = map_names.boundedName(map);
    const header = header_text.print(&header_buf, .{ @tagName(mode), if (name.len == 0) "Untitled" else name.constSlice() });
    var anchor_buf: point_text.Buffer = undefined;
    const location = coords(&anchor_buf, if (mode == .editor) .Focus else .Hero, anchor);
    const object_text = text_format.Format("{s} #{d}   X {d:.3}   Z {d:.3}", .{ kind_max, usize, f32, f32 });
    const seed_text = text_format.Format("Seed {d}", .{u64});
    var obj_buf: object_text.Buffer = undefined;
    var seed_buf: seed_text.Buffer = undefined;
    const obj: [:0]const u8 = if (selected) |i| line: {
        const p = placements[i];
        break :line object_text.print(&obj_buf, .{ @tagName(p.kind), i + 1, p.x, p.z });
    } else "";
    const seed: [:0]const u8 = if (selected) |i| seed_text.print(&seed_buf, .{placements[i].seed}) else "";
    const Line = struct { text: [:0]const u8, ink: rl.Color };
    const all = [_]Line{ .{ .text = header, .ink = hud.gild }, .{ .text = location, .ink = hud.ivory }, .{ .text = target, .ink = hud.ivory }, .{ .text = obj, .ink = hud.gild }, .{ .text = seed, .ink = hud.ivory } };
    const lines = all[0..if (selected != null) all.len else all.len - 2];
    const text_size = 18;
    const line_pitch = 23;
    var widest: f32 = 0;
    for (lines) |l| widest = @max(widest, hud.width(font, l.text, text_size, 0));
    const width = 20 + widest;
    const x = if (mode == .editor) (view.w - width) / 2 else view.w - width - 28;
    const y: f32 = if (mode == .editor) 10 else 42;
    hud.borderedPanel(rl.Rectangle.init(x, y, width, @floatFromInt(lines.len * line_pitch + 6)), art.faded(hud.ink, alpha));
    for (lines, 0..) |l, i| hud.label(font, l.text, x + 10, y + 4 + @as(f32, @floatFromInt(i * line_pitch)), text_size, 0, l.ink.fade(alpha));
    if (in_view) {
        const p = view.toView(pointer);
        rl.drawCircleLinesV(p, 6, rl.Color.black.fade(alpha));
        rl.drawCircleLinesV(p, 5, hud.gild.fade(alpha));
        rl.drawCircleV(p, 1, hud.ivory.fade(alpha));
    }
    return selected;
}
