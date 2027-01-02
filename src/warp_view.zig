const std = @import("std");
const text_format = @import("text_format.zig");
const map_names = @import("map_names.zig");
const terrain_grid = @import("terrain_grid.zig");
const world_store = @import("world_store.zig");
const rl = @import("raylib");
const world = @import("world.zig");
const terrain = @import("terrain.zig");
const hud = @import("hud.zig");
const controls = @import("controls.zig");
const calc = @import("calc.zig");
const arena = @import("arena.zig");
const map_files = @import("map_files.zig");
const crystal_model = @import("crystal.zig");
const paper = @import("paper.zig");
const Icon = @import("prompt_text.zig").Icon;
const bindings = controls.bindings;

const allocator = std.heap.page_allocator;
const v2 = rl.Vector2.init;
pub const Site = [2]f32;

const max_zoom: f32 = 12;
const wheel_zoom: f32 = 1.25;
const stick_zoom = controls.stick_zoom;
const stick_pan: f32 = 0.8;
const pick_radius: f32 = 16;
const reticle_radius: f32 = 36;
const top: f32 = 78;
const bottom: f32 = 54;
const side: f32 = 34;

const backdrop = rl.Color.init(12, 14, 16, 255);
const outline = rl.Color.init(150, 132, 96, 255);
const cave_color = rl.Color.init(30, 24, 20, 255);
const crystal_color = rl.Color.init(118, 186, 255, 255);

fn cellColor(level: i8, water: ?terrain.WaterKind) rl.Color {
    if (water) |kind| return switch (kind) {
        .clear => rl.Color.init(52, 98, 124, 255),
        .lava => rl.Color.init(160, 69, 40, 255),
        .murkwater => rl.Color.init(84, 96, 50, 255),
        .fungal_soup => rl.Color.init(214, 172, 116, 255),
    };
    const light = std.math.clamp(1 + 0.16 * @as(f32, @floatFromInt(level)), 0.4, 1.8);
    return paper.tint(rl.Color.init(84, 98, 68, 255), light);
}

pub const Map = struct {
    name: map_names.Name,
    label: map_names.Name,
    floor: terrain_grid.Floor,
    window: terrain.Window,
    crystals: std.BoundedArray(Site, arena.PlacementCap.crystals.drawn()) = .{},
    caves: std.BoundedArray(Site, arena.PlacementCap.caves.drawn()) = .{},
    texture: ?rl.Texture2D = null,

    pub fn of(name: []const u8, w: *const world.World) Map {
        const floor = w.floor();
        var m = Map{ .name = map_names.boundedName(name), .label = map_names.boundedName(name), .floor = floor, .window = terrain.Window.floor(floor.hx, floor.hz) };
        for (w.placements.items) |p| {
            const at = Site{ p.x, p.z };
            if (p.kind == .crystal) m.crystals.append(at) catch {} else if (p.kind.has(.door_name)) m.caves.append(at) catch {};
        }
        return m;
    }

    fn columns(m: *const Map) usize {
        return m.window.columns();
    }

    fn rows(m: *const Map) usize {
        return m.window.rows();
    }

    fn bake(m: *Map, w: *const world.World, cells: *const terrain.Cells(terrain.Cell, .{})) !void {
        const pixels = try allocator.alloc(rl.Color, m.columns() * m.rows());
        defer allocator.free(pixels);
        for (m.window.j0..m.window.j1 + 1) |j| for (m.window.i0..m.window.i1 + 1) |i| {
            const c = terrain.index(i, j);
            pixels[(j - m.window.j0) * m.columns() + i - m.window.i0] = overviewColor(w, cells, c);
        };
        const image = rl.Image{ .data = @ptrCast(pixels.ptr), .width = @intCast(m.columns()), .height = @intCast(m.rows()), .mipmaps = 1, .format = .uncompressed_r8g8b8a8 };
        m.texture = try rl.loadTextureFromImage(image);
    }

    fn cellBounds(m: *const Map) [2]Site {
        const x0, const z0 = terrain.center(terrain.index(m.window.i0, m.window.j0));
        const half = terrain.cell / 2;
        return .{ .{ x0 - half, z0 - half }, .{ x0 - half + @as(f32, @floatFromInt(m.columns())) * terrain.cell, z0 - half + @as(f32, @floatFromInt(m.rows())) * terrain.cell } };
    }

    fn deinit(m: *Map) void {
        if (m.texture) |t| rl.unloadTexture(t);
    }
};

fn overviewColor(w: *const world.World, cells: *const terrain.Cells(terrain.Cell, .{}), cell: usize) rl.Color {
    const sample = cells.ref(cell);
    return cellColor(w.terrain.levels.at(cell), if (sample.wet) sample.water_kind else null);
}

pub const Lens = struct {
    area: rl.Rectangle,
    center: Site,
    scale: f32,

    pub fn screen(l: Lens, p: Site) rl.Vector2 {
        return v2(l.area.x + l.area.width / 2 + (p[0] - l.center[0]) * l.scale, l.area.y + l.area.height / 2 + (p[1] - l.center[1]) * l.scale);
    }

    pub fn ground(l: Lens, s: rl.Vector2) Site {
        return .{ l.center[0] + (s.x - l.area.x - l.area.width / 2) / l.scale, l.center[1] + (s.y - l.area.y - l.area.height / 2) / l.scale };
    }

    fn middle(l: Lens) rl.Vector2 {
        return v2(l.area.x + l.area.width / 2, l.area.y + l.area.height / 2);
    }
};

fn mapArea(view: hud.View) rl.Rectangle {
    return .{ .x = side, .y = top, .width = view.w - 2 * side, .height = view.h - top - bottom };
}

pub fn fitScale(area: rl.Rectangle, floor: terrain_grid.Floor) f32 {
    return @min(area.width / (2 * floor.hx), area.height / (2 * floor.hz));
}

pub const Target = struct { map: []const u8, crystal: rl.Vector3 };
pub const Action = union(enum) { back, warp: Target };

pub const Warp = struct {
    maps: std.ArrayListUnmanaged(Map) = .{},
    shown: usize = 0,
    center: Site = .{ 0, 0 },
    zoom: f32 = 1,
    hero: Site,
    pointing: bool = true,
    drag: ?rl.Vector2 = null,
    dragged: bool = false,

    pub fn open(current: []const u8, label: []const u8, here: *const world.World, ground: *const terrain.Ground, hero: Site, store: world_store.Store, pad: bool) !Warp {
        var w = Warp{ .hero = hero, .center = hero, .pointing = !pad };
        errdefer w.deinit();
        var shown = Map.of(current, here);
        shown.label = map_names.boundedName(label);
        try w.add(shown, here, &ground.cells);
        const names = try store.listDestinations(allocator, false);
        defer map_files.freeNames(allocator, names);
        var scratch_ground: ?*terrain.Ground = null;
        defer if (scratch_ground) |scratch| scratch.destroy();
        for (names) |name| {
            if (map_files.sameName(name, current)) continue;
            var loaded = store.load(name) catch |err| {
                std.log.warn("warp map {s} could not load ({s})", .{ name, @errorName(err) });
                continue;
            };
            defer loaded.deinit();
            const overview = Map.of(name, &loaded);
            if (overview.crystals.len == 0) continue;
            if (scratch_ground == null) scratch_ground = try terrain.Ground.create();
            const scratch = scratch_ground.?;
            try w.add(overview, &loaded, scratch.overviewCells(&loaded));
        }
        return w;
    }

    fn add(w: *Warp, overview: Map, source: *const world.World, cells: *const terrain.Cells(terrain.Cell, .{})) !void {
        var m = overview;
        try m.bake(source, cells);
        errdefer m.deinit();
        try w.maps.append(allocator, m);
    }

    pub fn deinit(w: *Warp) void {
        for (w.maps.items) |*m| m.deinit();
        w.maps.deinit(allocator);
    }

    fn map(w: *const Warp) *const Map {
        return &w.maps.items[w.shown];
    }

    pub fn lens(w: *const Warp, view: hud.View) Lens {
        const area = mapArea(view);
        return .{ .area = area, .center = w.center, .scale = fitScale(area, w.map().floor) * w.zoom };
    }

    fn clampCenter(w: *Warp) void {
        const floor = w.map().floor;
        w.center = .{ std.math.clamp(w.center[0], -floor.hx, floor.hx), std.math.clamp(w.center[1], -floor.hz, floor.hz) };
    }

    pub fn picked(w: *const Warp, view: hud.View, mouse: rl.Vector2) ?usize {
        const l = w.lens(view);
        const aim = if (w.pointing) mouse else l.middle();
        if (!rl.checkCollisionPointRec(aim, l.area)) return null;
        const reach = if (w.pointing) pick_radius else reticle_radius;
        var best: ?usize = null;
        var nearest = reach * reach;
        for (w.map().crystals.constSlice(), 0..) |c, i| {
            const at = l.screen(c);
            if (!rl.checkCollisionPointRec(at, l.area)) continue;
            const d = rl.math.vector2DistanceSqr(at, aim);
            if (d > nearest) continue;
            nearest = d;
            best = i;
        }
        return best;
    }

    fn target(w: *const Warp, crystal: usize) Action {
        const c = w.map().crystals.constSlice()[crystal];
        return .{ .warp = .{ .map = w.map().name.constSlice(), .crystal = rl.Vector3.init(c[0], 0, c[1]) } };
    }

    pub fn cancelInteraction(w: *Warp) void {
        w.drag = null;
    }

    pub fn update(w: *Warp, frame: controls.Frame, size: rl.Vector2, dt: f32) ?Action {
        const input = frame.menu;
        if (input.backRequested()) return .back;
        const view = hud.View.fromPixels(size);
        const mouse = view.toView(frame.pointer);
        if (input.next_map and w.maps.items.len > 1) {
            w.shown = calc.wrapStep(w.shown, w.maps.items.len, true);
            @import("sound_bank.zig").emit(.menu_tab);
            w.center = if (w.shown == 0) w.hero else .{ 0, 0 };
            w.zoom = 1;
            w.cancelInteraction();
        }
        const move = frame.input.move;
        const stick = frame.right_stick_y;
        if (input.mouse_moved or frame.wheel != 0) w.pointing = true;
        if (calc.lengthXZ(move) != 0 or stick != 0) w.pointing = false;
        if (input.mouse_pressed or w.drag != null) w.pointing = true;

        const factor = std.math.pow(f32, wheel_zoom, frame.wheel) * @exp(-stick * stick_zoom * dt);
        if (factor != 1) {
            const anchor = if (w.pointing) mouse else w.lens(view).middle();
            const before = w.lens(view).ground(anchor);
            w.zoom = std.math.clamp(w.zoom * factor, 1, max_zoom);
            const after = w.lens(view).ground(anchor);
            w.center = .{ w.center[0] + before[0] - after[0], w.center[1] + before[1] - after[1] };
        }
        const l = w.lens(view);
        const span = l.area.width / l.scale;
        w.center[0] += move.x * stick_pan * span * dt;
        w.center[1] += move.z * stick_pan * span * dt;

        if (input.clicked(mouse, l.area)) {
            w.drag = mouse;
            w.dragged = false;
        }
        if (w.drag) |start| {
            if (controls.draggedFrom(start, mouse)) w.dragged = true;
            if (w.dragged) {
                w.center[0] -= frame.mouse_delta.x / view.scale / l.scale;
                w.center[1] -= frame.mouse_delta.y / view.scale / l.scale;
            }
        }
        w.clampCenter();
        const pick = w.picked(view, mouse);
        if (input.mouse_released) {
            const click = w.drag != null and !w.dragged;
            w.cancelInteraction();
            if (click) if (pick) |i| return w.target(i);
        }
        if (input.confirm) if (pick) |i| return w.target(i);
        return null;
    }

    pub fn draw(w: *const Warp, font: rl.Font, pad: bool) void {
        const view = hud.View.begin();
        defer rl.endMode2D();
        hud.rect(0, 0, view.w, view.h, backdrop);
        const l = w.lens(view);
        const m = w.map();
        const heading_text = text_format.Format("{s}   {d}/{d}", .{ map_names.name_capacity, usize, usize });
        var buffer: heading_text.Buffer = undefined;
        const heading = if (w.maps.items.len > 1)
            heading_text.print(&buffer, .{ m.label.constSlice(), w.shown + 1, w.maps.items.len })
        else
            hud.copyText(&buffer, m.label.constSlice());
        hud.label(font, @import("menu.zig").warp_title, side, 18, 36, 0, hud.ivory);
        hud.right(font, heading, view.w - side, 26, 26, 0, hud.gild);
        hud.rule(side, top - 10, view.w - side, hud.bronze);

        view.beginScissor(l.area);
        const bounds = m.cellBounds();
        const corner = l.screen(bounds[0]);
        const far = l.screen(bounds[1]);
        if (m.texture) |t| {
            const source = rl.Rectangle.init(0, 0, @floatFromInt(t.width), @floatFromInt(t.height));
            rl.drawTexturePro(t, source, .{ .x = corner.x, .y = corner.y, .width = far.x - corner.x, .height = far.y - corner.y }, v2(0, 0), 0, .white);
        }
        const floor_min = l.screen(.{ -m.floor.hx, -m.floor.hz });
        const floor_max = l.screen(.{ m.floor.hx, m.floor.hz });
        rl.drawRectangleLinesEx(.{ .x = floor_min.x, .y = floor_min.y, .width = floor_max.x - floor_min.x, .height = floor_max.y - floor_min.y }, 2, outline);
        const marker = std.math.clamp(l.scale * crystal_model.cluster_half, 4, 14);
        for (m.caves.constSlice()) |c| {
            const at = l.screen(c);
            rl.drawRectangleV(v2(at.x - marker / 2, at.y - marker / 2), v2(marker, marker), cave_color);
        }
        if (w.shown == 0) {
            const at = l.screen(w.hero);
            rl.drawCircleV(at, marker * 0.7 + 1.5, hud.ink);
            rl.drawCircleV(at, marker * 0.7, hud.ivory);
        }
        const pick = w.picked(view, view.toView(rl.getMousePosition()));
        for (m.crystals.constSlice(), 0..) |c, i| {
            const at = l.screen(c);
            const lit = pick == i;
            const size = if (lit) marker * 1.5 else marker;
            if (lit) rl.drawCircleLinesV(at, size + 6, hud.gild);
            rl.drawPoly(at, 4, size + 1.5, 0, hud.ink);
            rl.drawPoly(at, 4, size, 0, if (lit) hud.ivory else crystal_color);
        }
        if (!w.pointing) {
            const mid = l.middle();
            rl.drawCircleLinesV(mid, reticle_radius, hud.gild.fade(0.6));
            rl.drawLineEx(v2(mid.x - 8, mid.y), v2(mid.x + 8, mid.y), 2, hud.gild);
            rl.drawLineEx(v2(mid.x, mid.y - 8), v2(mid.x, mid.y + 8), 2, hud.gild);
        }
        rl.endScissorMode();
        hud.rule(side, view.h - bottom + 10, view.w - side, hud.bronze);
        var commands = hud.CommandRow{ .pad = pad };
        commands.action(if (pad) Icon.ls.text() else comptime bindings.move.keys ++ " / " ++ controls.drag_glyph, "Pan");
        commands.action(if (pad) Icon.rs.text() else Icon.wheel.text(), "Zoom");
        if (w.maps.items.len > 1) commands.bind(bindings.next_map, bindings.next_map.name);
        if (pick != null) commands.action(if (pad) bindings.confirm.hint(true) else bindings.confirm.orClick(.left_click), "Warp");
        commands.bind(bindings.back, bindings.back.name);
        commands.draw(.init(side, view.h - bottom + 10, view.w - 2 * side, bottom - 10), hud.dim);
    }
};

fn testWarp(maps: []const Map, hero: Site) !Warp {
    var w = Warp{ .hero = hero, .center = hero };
    try w.maps.appendSlice(allocator, maps);
    return w;
}

const test_size = v2(1280, 720);

test "a map overview keeps its crystals and cave doors" {
    var w = world.World{ .floor_w = 20, .floor_d = 12 };
    defer w.deinit();
    _ = try w.add(.{ .kind = .crystal, .x = 3, .z = -2 });
    _ = try w.add(.{ .kind = .cave_exit, .x = -4, .z = 5 });
    _ = try w.add(.{ .kind = .boulder, .x = 1, .z = 1 });
    const m = Map.of("isle", &w);
    try std.testing.expectEqualSlices(Site, &.{.{ 3, -2 }}, m.crystals.constSlice());
    try std.testing.expectEqualSlices(Site, &.{.{ -4, 5 }}, m.caves.constSlice());
    const bounds = m.cellBounds();
    try std.testing.expect(bounds[0][0] <= -10 and bounds[0][1] <= -6 and bounds[1][0] >= 10 and bounds[1][1] >= 6);
}

test "higher ground reads lighter and each water kind has its own color" {
    try std.testing.expect(cellColor(1, null).g > cellColor(0, null).g);
    try std.testing.expect(cellColor(0, null).g > cellColor(-1, null).g);
    const clear = cellColor(0, .clear);
    const murk = cellColor(0, .murkwater);
    try std.testing.expect(clear.b > clear.g and murk.g > murk.b);
}

test "the warp overview shows water only where the resolved ground holds it" {
    var map = world.World{};
    defer map.deinit();
    const draining = terrain.cellAt(2.25, 2.25).?;
    const shallow = terrain.cellAt(-2.25, -2.25).?;
    map.terrain.water.put(draining, terrain.WaterKind.clear.store(0));
    map.terrain.water.put(shallow, terrain.WaterKind.murkwater.storeShallow());
    const ramp = terrain.cellAt(4.25, 0.25).?;
    map.terrain.water.put(ramp, terrain.WaterKind.clear.storeShallow());
    _ = try map.add(.{ .kind = .ramp, .x = 4, .z = 0, .shape = .{ .w = 1.5, .d = 1 } });
    const ground = try terrain.Ground.create();
    defer ground.destroy();
    const cells = ground.overviewCells(&map);
    try std.testing.expectEqual(cellColor(0, null), overviewColor(&map, cells, draining));
    try std.testing.expectEqual(cellColor(0, .murkwater), overviewColor(&map, cells, shallow));
    const ramp_color = overviewColor(&map, cells, ramp);
    ground.buildEditorSurface(&map);
    try std.testing.expectEqual(overviewColor(&map, &ground.cells, ramp), ramp_color);
}

test "the zoomed-out map fits the floor and the lens round-trips ground points" {
    var map = world.World{ .floor_w = 40, .floor_d = 30 };
    defer map.deinit();
    var w = try testWarp(&.{Map.of("wide", &map)}, .{ 0, 0 });
    defer w.maps.deinit(allocator);
    const view = hud.View.fromPixels(test_size);
    const l = w.lens(view);
    const low = l.screen(.{ -20, -15 });
    const high = l.screen(.{ 20, 15 });
    try std.testing.expect(low.x >= l.area.x - 0.01 and low.y >= l.area.y - 0.01);
    try std.testing.expect(high.x <= l.area.x + l.area.width + 0.01 and high.y <= l.area.y + l.area.height + 0.01);
    const back = l.ground(l.screen(.{ 7, -3 }));
    try std.testing.expectApproxEqAbs(@as(f32, 7), back[0], 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, -3), back[1], 0.001);
}

test "wheel zoom keeps the ground under the pointer and stays within limits" {
    var map = world.World{ .floor_w = 40, .floor_d = 30 };
    defer map.deinit();
    var w = try testWarp(&.{Map.of("wide", &map)}, .{ 0, 0 });
    defer w.maps.deinit(allocator);
    const view = hud.View.fromPixels(test_size);
    const pointer = v2(900, 300);
    const before = w.lens(view).ground(view.toView(pointer));
    try std.testing.expect(w.update(.{ .pointer = pointer, .wheel = 3 }, test_size, 0.016) == null);
    const after = w.lens(view).ground(view.toView(pointer));
    try std.testing.expect(w.zoom > 1.9);
    try std.testing.expectApproxEqAbs(before[0], after[0], 0.01);
    try std.testing.expectApproxEqAbs(before[1], after[1], 0.01);
    for (0..40) |_| _ = w.update(.{ .pointer = pointer, .wheel = 3 }, test_size, 0.016);
    try std.testing.expectEqual(max_zoom, w.zoom);
    for (0..40) |_| _ = w.update(.{ .pointer = pointer, .wheel = -3 }, test_size, 0.016);
    try std.testing.expectEqual(@as(f32, 1), w.zoom);
}

test "a click on a crystal warps there and a drag pans instead" {
    var map = world.World{ .floor_w = 40, .floor_d = 30 };
    defer map.deinit();
    _ = try map.add(.{ .kind = .crystal, .x = 6, .z = 4 });
    var w = try testWarp(&.{Map.of("isle", &map)}, .{ 0, 0 });
    defer w.maps.deinit(allocator);
    w.zoom = 3;
    const view = hud.View.fromPixels(test_size);
    const on = w.lens(view).screen(.{ 6, 4 });
    const pixels = v2(on.x * view.scale, on.y * view.scale);
    _ = w.update(.{ .pointer = pixels, .menu = .{ .mouse_pressed = true, .mouse_down = true, .mouse_moved = true } }, test_size, 0.016);
    const drop = v2(pixels.x - 120, pixels.y - 60);
    _ = w.update(.{ .pointer = drop, .mouse_delta = v2(-120, -60), .menu = .{ .mouse_down = true, .mouse_moved = true } }, test_size, 0.016);
    try std.testing.expect(w.update(.{ .pointer = drop, .menu = .{ .mouse_released = true } }, test_size, 0.016) == null);
    const moved = w.lens(view).screen(.{ 6, 4 });
    try std.testing.expectApproxEqAbs(on.x - 120 / view.scale, moved.x, 0.01);
    try std.testing.expectApproxEqAbs(on.y - 60 / view.scale, moved.y, 0.01);
    _ = w.update(.{ .pointer = drop, .input = .{ .aim = rl.Vector3.init(0, 0, -1) }, .menu = .{ .mouse_pressed = true, .mouse_down = true } }, test_size, 0.016);
    const action = w.update(.{ .pointer = drop, .menu = .{ .mouse_released = true } }, test_size, 0.016) orelse return error.NoWarp;
    try std.testing.expectEqualStrings("isle", action.warp.map);
    try std.testing.expectEqual(rl.Vector3.init(6, 0, 4), action.warp.crystal);
    try std.testing.expectEqual(@as(f32, 3), w.zoom);
}

test "a warp click during a pan picks the pointer crystal instead of the reticle" {
    var map = world.World{ .floor_w = 40, .floor_d = 30 };
    defer map.deinit();
    _ = try map.add(.{ .kind = .crystal, .x = 0, .z = 0 });
    _ = try map.add(.{ .kind = .crystal, .x = 6, .z = 4 });
    var w = try testWarp(&.{Map.of("isle", &map)}, .{ 0, 0 });
    defer w.deinit();
    const view = hud.View.fromPixels(test_size);
    const pointer = w.lens(view).screen(.{ 6, 4 }).scale(view.scale);
    var frame = controls.Frame{ .pointer = pointer, .input = .{ .move = .init(1, 0, 0) }, .menu = .{ .mouse_pressed = true, .mouse_down = true } };
    _ = w.update(frame, test_size, 0.005);
    frame.menu = .{ .mouse_released = true };
    const action = w.update(frame, test_size, 0.005) orelse return error.NoWarp;
    try std.testing.expectEqual(rl.Vector3.init(6, 0, 4), action.warp.crystal);
}

test "stick panning picks the crystal inside the reticle and cycling maps resets the view" {
    var home = world.World{ .floor_w = 30, .floor_d = 30 };
    defer home.deinit();
    var cave = world.World{ .floor_w = 16, .floor_d = 16 };
    defer cave.deinit();
    _ = try cave.add(.{ .kind = .crystal, .x = 2, .z = 0 });
    var w = try testWarp(&.{ Map.of("home", &home), Map.of("cave", &cave) }, .{ 5, 5 });
    defer w.maps.deinit(allocator);
    try std.testing.expect(w.update(.{ .menu = .{ .confirm = true } }, test_size, 0.016) == null);
    _ = w.update(.{ .menu = .{ .next_map = true } }, test_size, 0.016);
    try std.testing.expectEqual(@as(usize, 1), w.shown);
    try std.testing.expectEqual(Site{ 0, 0 }, w.center);
    const dt: f32 = 0.05;
    for (0..40) |_| {
        _ = w.update(.{ .input = .{ .move = rl.Vector3.init(1, 0, 0) } }, test_size, dt);
        const view = hud.View.fromPixels(test_size);
        if (w.picked(view, v2(0, 0)) != null) break;
    }
    try std.testing.expect(!w.pointing);
    const action = w.update(.{ .menu = .{ .confirm = true } }, test_size, dt) orelse return error.NoWarp;
    try std.testing.expectEqualStrings("cave", action.warp.map);
    try std.testing.expectEqual(rl.Vector3.init(2, 0, 0), action.warp.crystal);
    _ = w.update(.{ .menu = .{ .next_map = true } }, test_size, dt);
    try std.testing.expect(w.shown == 0 and w.zoom == 1);
    try std.testing.expectEqual(Site{ 5, 5 }, w.center);
    try std.testing.expect(w.update(.{ .menu = .{ .back = true } }, test_size, dt).? == .back);
}
