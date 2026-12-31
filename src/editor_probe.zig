const std = @import("std");
const rl = @import("raylib");
const arena = @import("arena.zig");
const editor = @import("editor.zig");
const editor_box = @import("editor_box.zig");
const editor_input = @import("editor_input.zig");
const editor_tool = @import("editor_tool.zig");
const editor_view = @import("editor_view.zig");
const grove = @import("grove.zig");
const large_worlds = @import("large_worlds.zig");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const World = @import("world.zig").World;

const terrain = arena.terrain;
const Editor = editor.Editor;
const V = rl.Vector3;
const gpa = std.heap.page_allocator;
const repeats = 7;

const Desk = struct {
    e: Editor,
    tool: editor_tool.Tool = .{},
    view: editor_view.View = .{},
    renderer: @import("lighting.zig").Renderer,
    area: *arena.Arena,

    fn frame(d: *Desk, at: V) !void {
        const ray = rl.Ray{ .position = at.add(.init(0, 8, 0)), .direction = .init(0, -1, 0) };
        const hit = d.tool.picker.hitGround(ray, d.e.groundNow(), .surface);
        d.tool.hover = d.tool.picker.pickAt(&d.e, ray, hit);
        d.view.live.clearRetainingCapacity();
        try d.view.frame(&d.e, &d.renderer, .{}, 0, d.area);
        try d.view.outlines.track(&d.e, d.tool.hover, d.view.bridges.constSlice());
    }
};

const Row = struct {
    name: []const u8,
    times: [repeats]f64 = undefined,
    count: usize = 0,

    fn add(r: *Row, timer: *std.time.Timer) void {
        r.times[r.count] = @as(f64, @floatFromInt(timer.lap())) / std.time.ns_per_ms;
        r.count += 1;
    }

    fn print(r: *Row) void {
        std.mem.sort(f64, r.times[0..r.count], {}, std.sort.asc(f64));
        std.debug.print("  {s:<34}{d:>9.2}{d:>9.2}\n", .{ r.name, r.times[r.count / 2], r.times[r.count - 1] });
    }
};

pub fn probe(source: *const World, side: f32) !void {
    var timer = try std.time.Timer.start();
    var map = if (side == source.floor_w) try source.clone() else try large_worlds.surround(source, side, .filled);
    defer map.deinit();
    var label: [24]u8 = undefined;
    std.debug.print("editor on {s} m, {d} placements of {d} bytes\n  {s:<34}{s:>9}{s:>9}\n", .{ try large_worlds.floorLabel(&label, source, side), map.placements.items.len, @sizeOf(@import("placement.zig").Placement), "", "ms", "worst" });
    const area = try arena.Arena.create();
    defer area.destroy();
    var opening = Row{ .name = "open without meshes" };
    var d = Desk{ .e = .init(null), .renderer = editor_view.testRenderer(try @import("grove_chunks.zig").Chunks.generate(&map, .{}, area.cuts())), .area = area };
    defer d.e.deinit();
    defer d.tool.deinit();
    defer d.view.deinit();
    defer d.renderer.grove.deinit();
    _ = timer.lap();
    var text = std.ArrayList(u8).init(gpa);
    defer text.deinit();
    var writing = Row{ .name = "write the map" };
    for (0..3) |_| {
        text.clearRetainingCapacity();
        try map_format.write(&map, text.writer());
        writing.add(&timer);
    }
    writing.print();
    var reading = Row{ .name = "read the map" };
    for (0..3) |_| {
        _ = timer.lap();
        var read = try map_format.parse(text.items);
        reading.add(&timer);
        read.deinit();
    }
    reading.print();
    _ = timer.lap();
    d.e.reset(try map.clone(), "probe");
    try d.view.adopt(&d.e, &d.renderer, area);
    try d.frame(.init(0, 0, 0));
    opening.add(&timer);
    opening.print();
    const corner = V.init(d.e.map.halfX() - 24, 0, d.e.map.halfZ() - 24);
    for ([_]V{ .init(9.3, 0, 9.3), corner }) |at| {
        std.debug.print(" at {d:.0}, {d:.0}\n", .{ at.x, at.z });
        try idle(&d, at);
        try strokes(&d, at);
        try placing(&d, at);
        try boxes(&d, at);
        try bakes(&d, at);
    }
    try files(&d);
}

fn bakes(d: *Desk, at: V) !void {
    const e = &d.e;
    var timer = try std.time.Timer.start();
    var start = Row{ .name = "start a bake" };
    var work = Row{ .name = "bake, off the main thread" };
    var install = Row{ .name = "install a bake" };
    e.orbit.target = at;
    d.renderer.followView(e.orbit.camera(), e.groundNow());
    try d.renderer.grove.update(d.renderer.stream.?, e.groundNow(), &d.renderer.upload_budget);
    for (0..repeats) |i| {
        _ = try e.place(.{ .kind = .crate, .x = at.x + @as(f32, @floatFromInt(i)), .z = at.z });
        try d.frame(at);
        _ = timer.lap();
        try d.view.frame(e, &d.renderer, .{}, editor_view.bake_delay, d.area);
        start.add(&timer);
        const bake = d.view.bake orelse return error.NoBake;
        while (!bake.done.load(.acquire)) std.time.sleep(std.time.ns_per_ms);
        work.add(&timer);
        try d.view.frame(e, &d.renderer, .{}, 0, d.area);
        install.add(&timer);
    }
    for ([_]*Row{ &start, &work, &install }) |row| row.print();
}

fn files(d: *Desk) !void {
    const e = &d.e;
    var timer = try std.time.Timer.start();
    const side = e.map.floor_w;
    var grow = Row{ .name = "resize 1 m wider" };
    var back = Row{ .name = "undo a resize" };
    for (0..3) |_| {
        const to = if (side == @import("terrain_grid.zig").max_floor) side - 1 else side + 1;
        if (!e.fitsFloor(to, side)) break;
        _ = timer.lap();
        try e.beginGesture();
        e.setFloor(to, side);
        try e.endGesture();
        try d.frame(.init(0, 0, 0));
        grow.add(&timer);
        _ = try e.undo();
        try d.frame(.init(0, 0, 0));
        back.add(&timer);
    }
    if (grow.count != 0) for ([_]*Row{ &grow, &back }) |row| row.print();
}

fn idle(d: *Desk, at: V) !void {
    try d.frame(at);
    var row = Row{ .name = "pointer moves" };
    var timer = try std.time.Timer.start();
    for (0..repeats) |i| {
        _ = timer.lap();
        try d.frame(at.add(.init(@as(f32, @floatFromInt(i)) * 0.1, 0, 0)));
        row.add(&timer);
    }
    row.print();
}

fn strokes(d: *Desk, at: V) !void {
    const e = &d.e;
    var timer = try std.time.Timer.start();
    const brushes = [_]struct { name: []const u8, armed: editor.Armed }{
        .{ .name = "cover", .armed = .{ .cover = .sand } },
        .{ .name = "relief", .armed = .{ .relief = .rolling } },
        .{ .name = "height", .armed = .ground },
        .{ .name = "shallows", .armed = .{ .shallows = .clear } },
        .{ .name = "eraser", .armed = .eraser },
    };
    for (brushes) |brush| {
        e.arm(brush.armed);
        var buffers: [4][48]u8 = undefined;
        var begin = Row{ .name = try std.fmt.bufPrint(&buffers[0], "{s}: press", .{brush.name}) };
        var drag = Row{ .name = try std.fmt.bufPrint(&buffers[1], "{s}: painted frame", .{brush.name}) };
        var end = Row{ .name = try std.fmt.bufPrint(&buffers[2], "{s}: release", .{brush.name}) };
        var back = Row{ .name = try std.fmt.bufPrint(&buffers[3], "{s}: undo", .{brush.name}) };
        for (0..repeats) |i| {
            _ = timer.lap();
            try e.beginStroke();
            begin.add(&timer);
            const x = at.x + @as(f32, @floatFromInt(i)) * 0.5;
            e.paint(x, at.z, false);
            try d.frame(.init(x, 0, at.z));
            drag.add(&timer);
            e.paint(x + 0.5, at.z, false);
            try e.endStroke();
            end.add(&timer);
            try d.frame(at);
            _ = timer.lap();
            _ = try e.undo();
            try d.frame(at);
            back.add(&timer);
        }
        for ([_]*Row{ &begin, &drag, &end, &back }) |row| row.print();
    }
    e.arm(.none);
}

fn placing(d: *Desk, at: V) !void {
    const e = &d.e;
    var timer = try std.time.Timer.start();
    for ([_]@import("placement.zig").Kind{ .crate, .ramp, .pib }) |kind| {
        const names = .{ "ghost moves", "place", "drag press", "drag frame", "drag release", "undo a drag", "delete", "undo a delete" };
        var buffers: [names.len][48]u8 = undefined;
        var rows: [names.len]Row = undefined;
        inline for (names, &rows, &buffers) |name, *row, *buffer| row.* = .{ .name = try std.fmt.bufPrint(buffer, "{s}: {s}", .{ @tagName(kind), name }) };
        for (0..repeats) |i| {
            const x = at.x + @as(f32, @floatFromInt(i)) * 0.7;
            e.arm(.{ .kind = kind });
            e.rollGhost(x, at.z);
            try d.frame(at);
            _ = timer.lap();
            e.rollGhost(x + 0.3, at.z);
            try d.frame(at);
            rows[0].add(&timer);
            const id = (try e.placeGhost()) orelse try e.place(@import("jitter.zig").roll(kind, e.prng.random(), x, at.z));
            _ = timer.lap();
            try d.frame(at);
            rows[1].add(&timer);
            e.arm(.none);
            e.select(id, false);
            try d.frame(at);
            _ = timer.lap();
            _ = try e.beginPlacementDrag();
            rows[2].add(&timer);
            e.dragSelection(1, 0.5);
            try d.frame(at);
            _ = timer.lap();
            e.dragSelection(1.5, 0.5);
            try d.frame(at);
            rows[3].add(&timer);
            try e.finishPlacementGesture();
            try d.frame(at);
            rows[4].add(&timer);
            _ = try e.undo();
            try d.frame(at);
            rows[5].add(&timer);
            e.select(id, false);
            try d.frame(at);
            _ = timer.lap();
            try e.deleteSelection();
            try d.frame(at);
            rows[6].add(&timer);
            _ = try e.undo();
            try d.frame(at);
            rows[7].add(&timer);
            _ = try e.redo();
            try d.frame(at);
        }
        for (&rows) |*row| row.print();
    }
}

fn boxes(d: *Desk, at: V) !void {
    const e = &d.e;
    var timer = try std.time.Timer.start();
    var select = Row{ .name = "box select" };
    var copy = Row{ .name = "copy" };
    var paste = Row{ .name = "paste" };
    var undo = Row{ .name = "undo a paste" };
    e.orbit = .{ .target = at };
    const in = editor_input.Input{ .camera = e.orbit.camera(), .ray = .{ .position = at.add(.init(0, 8, 0)), .direction = .init(0, -1, 0) } };
    for (0..repeats) |i| {
        _ = timer.lap();
        try editor_box.selectBox(e, .{ .from = .init(340, 240), .to = .init(460, 360), .add = false }, in, .init(800, 600));
        try d.frame(at);
        select.add(&timer);
        try e.copySelection();
        copy.add(&timer);
        _ = timer.lap();
        try e.pasteAt(at.add(.init(-12 - @as(f32, @floatFromInt(i)), 0, -9)));
        try d.frame(at);
        paste.add(&timer);
        _ = try e.undo();
        try d.frame(at);
        undo.add(&timer);
        e.deselect();
    }
    for ([_]*Row{ &select, &copy, &paste, &undo }) |row| row.print();
}
