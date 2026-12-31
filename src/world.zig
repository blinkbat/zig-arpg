const std = @import("std");
const terrain = @import("terrain_grid.zig");
const scripting = @import("map_script.zig");
const area_map = @import("areas.zig");
const gpa = std.heap.page_allocator;
const map_names = @import("map_names.zig");
const map_settings = @import("map_settings.zig");
const Name = map_names.Name;
const no_name = map_names.no_name;
const sameLabel = map_names.sameLabel;
const titleName = map_names.titleName;
const map_placement = @import("placement.zig");
const Kind = map_placement.Kind;
const unplaced_id = map_placement.unplaced_id;
const Placement = map_placement.Placement;
const default_floor = terrain.default_floor;
const Floor = terrain.Floor;

pub const Location = union(enum) {
    placement: Placed,
    area: usize,
    pub const Placed = struct { id: u32, region: map_placement.Region };

    pub fn contains(l: Location, point: area_map.Point, area: ?usize) bool {
        return switch (l) {
            .placement => |rect| rect.region.contains(point[0], point[1]),
            .area => |index| area == index,
        };
    }

    pub fn crossing(l: Location, w: *const World, outside: area_map.Point, inside: area_map.Point) area_map.Direction {
        return switch (l) {
            .placement => |rect| rect.region.crossedEdge(outside, inside),
            .area => |index| w.areas.crossedEdge(index, outside, inside),
        };
    }
};

pub const World = struct {
    climate: map_settings.Climate = .clear,
    options: map_settings.Options = .{},
    skybox: map_settings.Skybox = .{},
    name: Name = no_name,
    floor_w: f32 = default_floor,
    floor_d: f32 = default_floor,
    start: map_settings.Start = .{},
    placements: std.ArrayListUnmanaged(Placement) = .{},
    script: scripting.Script = .{},
    areas: area_map.Set = .{},
    next_id: u32 = unplaced_id + 1,
    terrain: terrain.Grid = .{},

    pub fn deinit(w: *World) void {
        w.placements.deinit(gpa);
        w.script.deinit();
        w.areas.deinit();
        w.terrain.deinit();
        w.* = .{};
    }

    pub fn clone(w: *const World) !World {
        var copy = try w.cloneGeometry();
        errdefer copy.deinit();
        copy.script = try w.script.clone();
        copy.areas = try w.areas.clone();
        return copy;
    }

    pub fn cloneGeometry(w: *const World) !World {
        var copy = w.*;
        copy.placements = try w.placements.clone(gpa);
        copy.terrain = w.terrain.clone();
        copy.script = .{};
        copy.areas = .{};
        return copy;
    }

    pub fn halfX(w: *const World) f32 {
        return w.floor().hx;
    }

    pub fn halfZ(w: *const World) f32 {
        return w.floor().hz;
    }

    pub fn floor(w: *const World) Floor {
        return .of(w.floor_w, w.floor_d);
    }

    pub fn cells(w: *const World) terrain.Window.Each {
        return terrain.Extent.enclosing(.floor(w.halfX(), w.halfZ())).window().cells();
    }

    pub fn fill(w: *World, comptime layer: terrain.Grid.Layer, value: terrain.Grid.Value(layer)) void {
        const stored = &@field(w.terrain, @tagName(layer));
        stored.fill(stored.extent.including(.floor(w.halfX(), w.halfZ())).window(), value);
    }

    pub fn setName(w: *World, name: []const u8) void {
        w.name = titleName(name);
    }

    pub fn add(w: *World, placement: Placement) !u32 {
        var p = placement;
        p.id = w.next_id;
        w.next_id += 1;
        try w.placements.append(gpa, p);
        return p.id;
    }

    // Editor history and insertion preserve increasing ID order.
    pub fn indexOf(w: *const World, id: u32) ?usize {
        const items = w.placements.items;
        if (id == unplaced_id) return null;
        const slot = id - (unplaced_id + 1);
        if (slot < items.len and items[slot].id == id) return slot;
        var lo: usize = 0;
        var hi: usize = items.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            if (items[mid].id == id) return mid;
            if (items[mid].id < id) lo = mid + 1 else hi = mid;
        }
        return null;
    }

    pub fn get(w: *World, id: u32) ?*Placement {
        return &w.placements.items[w.indexOf(id) orelse return null];
    }

    pub fn at(w: *const World, id: u32) ?Placement {
        return w.placements.items[w.indexOf(id) orelse return null];
    }

    pub fn count(w: *const World, kind: Kind) usize {
        var n: usize = 0;
        for (w.placements.items) |p| n += @intFromBool(p.kind == kind);
        return n;
    }

    pub fn bossTarget(w: *const World, key: u32) ?struct { placement: *const Placement, slot: usize } {
        if (key == 0) return null;
        var slot: usize = 0;
        for (w.placements.items) |*p| {
            if (!p.kind.foe()) continue;
            if (p.boss == key) return .{ .placement = p, .slot = slot };
            slot += 1;
        }
        return null;
    }

    pub fn bossPlacement(w: *const World, key: u32) ?*const Placement {
        return (w.bossTarget(key) orelse return null).placement;
    }

    pub fn namedDoor(w: *const World, name: []const u8) ?u32 {
        if (name.len == 0) return null;
        for (w.placements.items) |*p| {
            if (sameLabel(p.door_name.constSlice(), name)) return p.id;
        }
        return null;
    }

    pub fn eventLocation(w: *const World, rule: *const scripting.Trigger) ?Location {
        const name = rule.location.items();
        switch (rule.event.locationKind()) {
            .none => return null,
            .placement => {},
            .named => if (w.areas.named(name)) |index| return .{ .area = index },
        }
        const placement = w.namedLocation(name) orelse return null;
        return .{ .placement = .{ .id = placement.id, .region = placement.region() } };
    }

    pub fn eventLocationId(w: *const World, rule: *const scripting.Trigger) ?u32 {
        return switch (w.eventLocation(rule) orelse return null) {
            .area => |index| area_map.id(index),
            .placement => |rect| rect.id,
        };
    }

    pub fn namedLocation(w: *const World, name: []const u8) ?*const Placement {
        if (name.len == 0) return null;
        for (w.placements.items) |*p| {
            if (p.kind == .location and sameLabel(p.location_name.constSlice(), name)) return p;
        }
        return null;
    }

    pub fn hasLocation(w: *const World, name: []const u8) bool {
        return w.areas.named(name) != null or w.namedLocation(name) != null;
    }
};
