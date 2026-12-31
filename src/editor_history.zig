const std = @import("std");
const area_map = @import("areas.zig");
const map_names = @import("map_names.zig");
const map_placement = @import("placement.zig");
const scripting = @import("map_script.zig");
const map_settings = @import("map_settings.zig");
const arena = @import("arena.zig");
const wardrobe = @import("wardrobe.zig");

const terrain = arena.terrain;
const Placement = map_placement.Placement;
const gpa = std.heap.page_allocator;

pub const Record = struct { id: u32, placement: ?Placement };
pub const Header = struct {
    floor_w: f32,
    floor_d: f32,
    start: map_settings.Start,
    climate: map_settings.Climate,
    options: map_settings.Options,
    skybox: map_settings.Skybox,
};
pub const PlacementRevision = struct { placements: u64, ground: u64 };
pub const SceneRevision = struct { geometry: PlacementRevision, cuts: u64, actors: u64, start: map_settings.Start };
pub const LookChange = struct { before: wardrobe.Looks, after: wardrobe.Looks };
pub const CellEdit = struct { index: terrain.CellId, layer: terrain.Grid.Layer, before: i8, after: i8 };

pub const Stroke = struct {
    before: *terrain.Grid,
    erasing: bool = false,
    erase_failed: bool = false,
    rows: std.EnumArray(terrain.Grid.Layer, std.StaticBitSet(terrain.side)) = .initFill(.initEmpty()),

    pub fn remember(s: *Stroke, grid: *const terrain.Grid, layer: terrain.Grid.Layer, j: usize) void {
        const rows = s.rows.getPtr(layer);
        if (rows.isSet(j)) return;
        copyRow(s.before, grid, layer, j);
        rows.set(j);
    }
};

pub fn copyRow(to: *terrain.Grid, from: *const terrain.Grid, layer: terrain.Grid.Layer, j: usize) void {
    switch (layer) {
        inline else => |l| {
            var line: [terrain.side]terrain.Grid.Value(l) = undefined;
            @field(from, @tagName(l)).read(j, 0, &line);
            @field(to, @tagName(l)).write(j, 0, &line);
        },
    }
}

pub const Entry = struct {
    before: []Record = &.{},
    after: []Record = &.{},
    header_before: ?Header = null,
    header_after: ?Header = null,
    title: ?struct { before: map_names.Name, after: map_names.Name } = null,
    looks: ?*LookChange = null,
    terrain: ?[]CellEdit = null,
    script: ?scripting.Script = null,
    areas: ?area_map.Set = null,
    before_revision: u64 = 0,
    after_revision: u64 = 0,

    pub fn touchesMap(e: Entry) bool {
        return e.header_before != null or e.touchesGeometry() or e.title != null or e.script != null or e.areas != null;
    }

    pub fn touchesGeometry(e: Entry) bool {
        if (e.before.len > 0 or e.after.len > 0 or e.terrain != null) return true;
        const before = e.header_before orelse return false;
        const after = e.header_after.?;
        return before.floor_w != after.floor_w or before.floor_d != after.floor_d or !std.meta.eql(before.start, after.start);
    }

    pub fn deinit(e: Entry) void {
        gpa.free(e.before);
        gpa.free(e.after);
        if (e.looks) |change| gpa.destroy(change);
        if (e.terrain) |t| gpa.free(t);
        if (e.script) |s| {
            var stored = s;
            stored.deinit();
        }
        if (e.areas) |s| {
            var stored = s;
            stored.deinit();
        }
    }
};

pub const History = struct {
    entries: std.ArrayListUnmanaged(Entry) = .{},
    oldest: usize = 0,
    cursor: usize = 0,
    map_revision: u64 = 0,
    latest_revision: u64 = 0,
    saved_revision: ?u64 = 0,
    pub const limit = 512;

    pub fn at(h: *History, index: usize) *Entry {
        std.debug.assert(index < h.entries.items.len);
        return &h.entries.items[(h.oldest + index) % limit];
    }

    pub fn deinit(h: *History) void {
        for (h.entries.items) |e| e.deinit();
        h.entries.deinit(gpa);
        h.* = .{};
    }

    pub fn push(h: *History, e: Entry) !void {
        try h.reserve();
        h.pushAssumeCapacity(e);
    }

    pub fn pushLooks(h: *History, change: *const LookChange) !void {
        try h.reserve();
        const stored = try gpa.create(LookChange);
        stored.* = change.*;
        h.pushAssumeCapacity(.{ .looks = stored });
    }

    pub fn reserve(h: *History) !void {
        try h.entries.ensureTotalCapacity(gpa, @min(h.cursor + 1, limit));
    }

    pub fn pushAssumeCapacity(h: *History, e: Entry) void {
        if (h.cursor < h.entries.items.len) {
            if (h.oldest != 0) std.mem.rotate(u8, std.mem.sliceAsBytes(h.entries.items), h.oldest * @sizeOf(Entry));
            h.oldest = 0;
            for (h.entries.items[h.cursor..]) |old| old.deinit();
            h.entries.shrinkRetainingCapacity(h.cursor);
        }
        var entry = e;
        if (e.touchesMap()) {
            entry.before_revision = h.map_revision;
            entry.after_revision = h.latest_revision + 1;
        }
        if (h.cursor == limit) {
            const slot = h.at(0);
            slot.deinit();
            slot.* = entry;
            h.oldest = (h.oldest + 1) % limit;
        } else h.entries.appendAssumeCapacity(entry);
        if (e.touchesMap()) {
            h.latest_revision = entry.after_revision;
            h.map_revision = entry.after_revision;
        }
        h.cursor = h.entries.items.len;
    }
};
