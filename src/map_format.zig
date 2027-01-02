const std = @import("std");
const gen = @import("generation.zig");
const wardrobe = @import("wardrobe.zig");
const scripting = @import("map_script.zig");
const area_map = @import("areas.zig");
const terrain = @import("terrain_grid.zig");
const gpa = std.heap.page_allocator;
const map_settings = @import("map_settings.zig");
const world = @import("world.zig");
const Skybox = map_settings.Skybox;
const Options = map_settings.Options;
const World = world.World;
const placement = @import("placement.zig");
const FoeAI = placement.FoeAI;
const Kind = placement.Kind;
const Placement = placement.Placement;
const SpawnTime = placement.SpawnTime;
const Field = placement.Field;
const styleKey = placement.styleKey;
const field_names = placement.field_names;
const fieldsOf = placement.fieldsOf;
const scalarOf = placement.scalarOf;
const validPlacementName = placement.validPlacementName;
const max_missing = placement.max_missing;
const within = placement.within;
const limits = placement.limits;
const accepted = placement.accepted;
const retired_brawler = @import("retired_brawler.zig");
const map_items = @import("map_items.zig");
const lootTag = map_items.lootTag;
const Loot = map_items.Loot;
const map_names = @import("map_names.zig");
const name_capacity = map_names.name_capacity;
const validTitle = map_names.validTitle;
const boundedName = map_names.boundedName;
const max_floor = terrain.max_floor;
const min_floor = terrain.min_floor;
const largest_floor = terrain.largest_floor;
const map_records = @import("map_records.zig");
const keyed = map_records.keyed;

pub const version = 10;
const wide_grid_version = 4;
const ruin_missing_version = 4;
const area_border_version = 8;
const location_style_version = 9;
const centered_row_version = 10;

pub const max_bytes = 64 * 1024 * 1024;

const retired_parts = [_]struct { kind: Kind, part: []const u8 }{
    .{ .kind = .trunk_bridge, .part = "leaves" },
    .{ .kind = .puffballs, .part = "fungusGills" },
    .{ .kind = .puffballs, .part = "fungusStalk" },
    .{ .kind = .mother_lantern, .part = "lanternSlabs" },
};

fn retiredPart(kind: Kind, part: []const u8) bool {
    for (retired_parts) |r| if (r.kind == kind and std.mem.eql(u8, r.part, part)) return true;
    return false;
}

fn sinceVersion(field: Field) u32 {
    return switch (field) {
        .light, .light_tint, .light_fade, .light_round, .light_night, .light_sight, .weather, .night_weather, .weather_strength, .night_strength, .weather_cycle, .path => location_style_version,
        .lean, .lean_dir, .lift, .seed, .w, .d, .top, .missing, .mirror, .item, .note, .destination, .door_name, .target_door, .location_name, .crystal_name, .roll_to, .fell_from_far, .ricketiness, .brittle, .round, .raised, .unlit, .spawn_time, .ai, .boss => 1,
    };
}

fn scalar(field: Field) bool {
    var probe = Placement{ .kind = .tree, .x = 0, .z = 0 };
    return scalarOf(&probe, field) != null;
}

fn handledAsScalar(comptime field: Field) noreturn {
    if (comptime !scalar(field)) @compileError("map field " ++ @tagName(field) ++ " has no reader or writer");
    unreachable;
}

fn writeField(p: Placement, field: Field, out: anytype) !void {
    const default = Placement{ .kind = p.kind, .x = 0, .z = 0 };
    const name = field_names.get(field);
    var copy = p;
    if (scalarOf(&copy, field)) |value| {
        var base = default;
        switch (value) {
            inline .float, .count => |ptr, tag| {
                if (ptr.* != @field(scalarOf(&base, field).?, @tagName(tag)).*) try out.print(" {s}={d}", .{ name, ptr.* });
            },
            .flag => |ptr| if (ptr.*) try out.print(" {s}=1", .{name}),
        }
        return;
    }
    switch (field) {
        inline .weather, .night_weather, .weather_strength, .night_strength, .weather_cycle => |f| try writeWeather(p, default, f, out),
        .path => if (p.path.len != 0) {
            try out.print(" {s}=", .{name});
            for (p.path.constSlice(), 0..) |at, i| {
                if (i != 0) try out.writeByte(':');
                try writePair(out, at);
            }
        },
        .boss => if (p.boss != 0) try out.print(" {s}={d}", .{ name, p.boss }),
        .seed => if (p.seed != default.seed) try out.print(" {s}={d}", .{ name, p.seed }),
        .spawn_time => if (p.spawn_time) |time| try out.print(" {s}={s}", .{ name, @tagName(time) }),
        .ai => if (p.ai) |ai| try out.print(" {s}={s}", .{ name, @tagName(ai) }),
        .roll_to => if (p.roll_to) |at| {
            try out.print(" {s}=", .{name});
            try writePair(out, at);
        },
        .crystal_name => if (p.crystal_name.len != 0) {
            try out.print(" {s}={%}", .{ name, std.Uri.Component{ .raw = p.crystal_name.constSlice() } });
        },
        .item => if (!std.meta.eql(p.loot.counts, default.loot.counts)) {
            try out.print(" {s}=", .{name});
            try p.loot.write(out);
        },
        .note => if (p.loot.note) |note| {
            try out.print(" {s}=", .{name});
            try note.write(out);
        },
        inline .destination, .door_name, .target_door, .location_name => |f| {
            const value = &@field(p, @tagName(f));
            if (value.len != 0) try out.print(" {s}={s}", .{ name, value.constSlice() });
        },
        inline else => |f| handledAsScalar(f),
    }
}

// Locations and map options share these keys.
fn writeWeather(source: anytype, default: @TypeOf(source), comptime field: Field, out: anytype) !void {
    const value = @field(source, @tagName(field));
    if (std.meta.eql(value, @field(default, @tagName(field)))) return;
    try out.print(" {s}=", .{comptime styleKey(@tagName(field))});
    if (field == .weather_cycle) try value.write(out) else try out.writeAll(@tagName(value));
}

fn readWeather(target: anytype, comptime field: Field, text: []const u8) !void {
    const value = &@field(target, @tagName(field));
    value.* = if (field == .weather_cycle) try .read(text) else try parseName(@TypeOf(value.*))(text);
    if (field == .weather) if (!value.allowedByDay()) return error.UnknownOption;
}

fn writePair(out: anytype, at: [2]f32) !void {
    try out.print("{d},{d}", .{ at[0], at[1] });
}

fn parsePair(text: []const u8) ![2]f32 {
    const comma = std.mem.indexOfScalar(u8, text, ',') orelse return error.ValueOutOfRange;
    return .{ try std.fmt.parseFloat(f32, text[0..comma]), try std.fmt.parseFloat(f32, text[comma + 1 ..]) };
}

fn readField(p: *Placement, field: Field, text: []const u8) !void {
    if (scalarOf(p, field)) |value| {
        switch (value) {
            .float => |ptr| {
                const parsed = try std.fmt.parseFloat(f32, text);
                if (!std.math.isFinite(parsed)) return error.ValueOutOfRange;
                if (limits(p.kind, field)) |range| if (!within(range, parsed)) return error.ValueOutOfRange;
                ptr.* = parsed;
            },
            .count => |ptr| {
                const parsed = try std.fmt.parseInt(u8, text, 10);
                if (!within(limits(p.kind, field).?, @floatFromInt(parsed))) return error.ValueOutOfRange;
                ptr.* = parsed;
            },
            .flag => |ptr| ptr.* = (try std.fmt.parseInt(u1, text, 10)) == 1,
        }
        return;
    }
    switch (field) {
        inline .weather, .night_weather, .weather_strength, .night_strength, .weather_cycle => |f| try readWeather(p, f, text),
        .path => {
            if (p.path.len != 0) return error.ValueOutOfRange;
            var pairs = std.mem.splitScalar(u8, text, ':');
            while (pairs.next()) |pair| p.path.append(try parsePair(pair)) catch return error.ValueOutOfRange;
        },
        .boss => p.boss = try std.fmt.parseInt(u32, text, 10),
        .seed => p.seed = try std.fmt.parseInt(u64, text, 10),
        .spawn_time => p.spawn_time = try parseName(SpawnTime)(text),
        .ai => p.ai = try parseName(FoeAI)(text),
        .roll_to => {
            const at = try parsePair(text);
            if (!largest_floor.contains(at[0], at[1])) return error.ValueOutOfRange;
            p.roll_to = at;
        },
        .crystal_name => {
            var buf: [3 * name_capacity]u8 = undefined;
            if (text.len > buf.len) return error.ValueOutOfRange;
            const title = std.Uri.percentDecodeBackwards(&buf, text);
            if (!validPlacementName(field, title)) return error.ValueOutOfRange;
            p.crystal_name = boundedName(title);
        },
        .item => p.loot.counts = (try Loot.read(text)).counts,
        .note => p.loot.note = try .read(text),
        inline .destination, .door_name, .target_door, .location_name => |f| {
            if (!validPlacementName(field, text)) return error.ValueOutOfRange;
            @field(p, @tagName(f)) = boundedName(text);
        },
        inline else => |f| handledAsScalar(f),
    }
}

fn writeStyle(style: ?gen.Style, out: anytype) !void {
    switch (style orelse return) {
        inline else => |own| inline for (std.meta.fields(@TypeOf(own))) |f| {
            if (@field(own, f.name)) |choice| try out.print(" {s}={s}", .{ comptime styleKey(f.name), @tagName(choice) });
        },
    }
}

fn writeTailoring(p: Placement, out: anytype) !void {
    for (wardrobe.tailoredParts(p.kind)) |part| {
        const t = p.tailoring.of(part);
        inline for (comptime std.meta.fieldNames(wardrobe.Material)) |name| {
            if (t.set.contains(@field(wardrobe.Trait, name))) {
                try out.print(" {s}.{s}=", .{ partKey(part), comptime styleKey(name) });
                const value = @field(t.values, name);
                if (@TypeOf(value) == u8) try out.print("{d}", .{value}) else try out.writeAll(@tagName(value));
            }
        }
    }
}

fn partKey(part: wardrobe.Part) []const u8 {
    return switch (part.savedPart()) {
        inline else => |tag| comptime styleKey(@tagName(tag)),
    };
}

fn readTailoring(p: *Placement, key: []const u8, text: []const u8) !void {
    const dot = std.mem.indexOfScalar(u8, key, '.').?;
    var retired: wardrobe.Tailor = .{};
    const t = if (retiredPart(p.kind, key[0..dot]))
        &retired
    else for (wardrobe.tailoredParts(p.kind)) |part| {
        if (std.mem.eql(u8, partKey(part), key[0..dot])) break p.tailoring.at(part);
    } else switch (retired_brawler.partOf(key[0..dot], wardrobe.tailoredParts(p.kind))) {
        .part => |part| p.tailoring.at(part),
        .dropped => &retired,
        .unknown => return error.UnknownField,
    };
    inline for (comptime std.meta.fieldNames(wardrobe.Material)) |name| if (std.mem.eql(u8, key[dot + 1 ..], comptime styleKey(name))) {
        const field = &@field(t.values, name);
        field.* = switch (@TypeOf(field.*)) {
            u8 => try std.fmt.parseInt(u8, text, 10),
            else => |E| std.meta.stringToEnum(E, text) orelse return error.UnknownOption,
        };
        t.set.insert(@field(wardrobe.Trait, name));
        return;
    };
    return error.UnknownField;
}

fn readStyle(p: *Placement, key: []const u8, text: []const u8) !void {
    switch (p.kind.styled() orelse return error.UnknownField) {
        inline else => |m| {
            const O = @FieldType(gen.Style, @tagName(m));
            var own: O = if (p.style) |s| @field(s, @tagName(m)) else .{};
            inline for (std.meta.fields(O)) |f| if (std.mem.eql(u8, key, comptime styleKey(f.name))) {
                @field(own, f.name) = std.meta.stringToEnum(@typeInfo(f.type).optional.child, text) orelse return error.UnknownOption;
                p.style = @unionInit(gen.Style, @tagName(m), own);
                return;
            };
            return error.UnknownField;
        },
    }
}

fn writeOptions(o: Options, out: anytype) !void {
    if (std.meta.eql(o, Options{})) return;
    try out.print(keyed(.options, "cycle={s}"), .{@tagName(o.cycle)});
    if (o.hour) |hour| try out.print(" hour={d}", .{hour});
    if (o.day_minutes != Options.default_minutes) try out.print(" dayMinutes={d}", .{o.day_minutes});
    inline for (placement.weather_fields) |f| try writeWeather(o, .{}, f, out);
    try out.writeByte('\n');
}

fn readOptions(tokens: *std.mem.TokenIterator(u8, .any)) ParseError!Options {
    const Key = std.meta.FieldEnum(Options);
    var seen = std.EnumSet(Key).initEmpty();
    var o = Options{};
    while (tokens.next()) |pair| {
        const eq = std.mem.indexOfScalar(u8, pair, '=') orelse return error.MissingValue;
        const key = inline for (comptime std.enums.values(Key)) |tag| {
            if (std.mem.eql(u8, pair[0..eq], comptime styleKey(@tagName(tag)))) break tag;
        } else return error.UnknownField;
        if (seen.contains(key)) return error.ExtraValue;
        seen.insert(key);
        const value = pair[eq + 1 ..];
        if (value.len == 0) return error.MissingValue;
        switch (key) {
            .cycle => o.cycle = try parseName(Options.Cycle)(value),
            .hour => {
                const hour = try std.fmt.parseInt(u8, value, 10);
                if (hour > 23) return error.ValueOutOfRange;
                o.hour = hour;
            },
            .day_minutes => {
                o.day_minutes = try std.fmt.parseFloat(f32, value);
                if (!within(Options.minutes_range, o.day_minutes)) return error.ValueOutOfRange;
            },
            inline else => |tag| try readWeather(&o, @field(Field, @tagName(tag)), value),
        }
    }
    if (seen.count() == 0) return error.MissingValue;
    return o;
}

fn writeSkybox(s: Skybox, out: anytype) !void {
    const defaults = Skybox{};
    if (std.meta.eql(s, defaults)) return;
    try out.print(keyed(.skybox, "{s}"), .{@tagName(s.mode)});
    for (std.enums.values(Skybox.Channel)) |c| {
        const val = c.value(&s).*;
        if (val != c.value(&defaults).*) try out.print(" {s}={d}", .{ @tagName(c), val });
    }
    try out.writeByte('\n');
}

fn readSkybox(tokens: *std.mem.TokenIterator(u8, .any)) ParseError!Skybox {
    var s = Skybox{ .mode = std.meta.stringToEnum(Skybox.Mode, try nextNumber(tokens)) orelse return error.UnknownOption };
    while (tokens.next()) |pair| {
        const eq = std.mem.indexOfScalar(u8, pair, '=') orelse return error.MissingValue;
        const c = std.meta.stringToEnum(Skybox.Channel, pair[0..eq]) orelse return error.UnknownField;
        const val = try std.fmt.parseFloat(f32, pair[eq + 1 ..]);
        if (!within(c.limits(), val)) return error.ValueOutOfRange;
        c.value(&s).* = val;
    }
    return s;
}

pub fn write(w: *const World, out: anytype) !void {
    try out.print(keyed(.version, "{d}\n"), .{version});
    if (w.name.len > 0) try out.print(keyed(.name, "{s}\n"), .{w.name.constSlice()});
    try out.print(keyed(.floor, "{d} {d}\n"), .{ w.floor_w, w.floor_d });
    if (w.climate != .clear) try out.print(keyed(.climate, "{s}\n"), .{@tagName(w.climate)});
    try writeOptions(w.options, out);
    try writeSkybox(w.skybox, out);
    try out.print(keyed(.start, "{d} {d} {d}\n"), .{ w.start.x, w.start.z, w.start.yaw });
    inline for (comptime std.enums.values(terrain.Grid.Layer)) |layer| {
        const cells = &@field(w.terrain, @tagName(layer));
        for (cells.extent.j0..cells.extent.j0 + cells.extent.rows) |j| try writeRow(out, layer, cells.row(j), cells.extent.i0, j);
    }
    for (w.placements.items) |p| {
        try out.writeAll(keyed(.at, ""));
        try writePlacement(p, out);
        try out.writeByte('\n');
    }
    try w.areas.write(w.floor(), out);
    try w.script.write(out);
}

pub fn encode(w: *const World) ![]u8 {
    var list = std.ArrayList(u8).init(gpa);
    errdefer list.deinit();
    try write(w, list.writer());
    return list.toOwnedSlice();
}

fn writePlacement(p: Placement, out: anytype) !void {
    try out.print("{s} {d} {d} {d}", .{ @tagName(p.kind), p.x, p.z, p.yaw });
    if (p.kind.scaled()) try out.print(" {d}", .{p.scale});
    for (fieldsOf(p.kind)) |field| try writeField(p, field, out);
    try writeStyle(p.style, out);
    try writeTailoring(p, out);
}

pub fn placementText(allocator: std.mem.Allocator, p: Placement) ![]u8 {
    var list = std.ArrayList(u8).init(allocator);
    errdefer list.deinit();
    try writePlacement(p, list.writer());
    return list.toOwnedSlice();
}

pub fn checkVersion(file_version: u32) ParseError!void {
    if (file_version == 0 or file_version > version) return error.UnsupportedVersion;
}

pub fn parsePlacementText(record: []const u8, file_version: u32) ParseError!Placement {
    try checkVersion(file_version);
    var tokens = std.mem.tokenizeAny(u8, record, spacing);
    return parsePlacement(&tokens, file_version);
}

pub const ParseError = error{
    DuplicateBoss,
    UnknownBoss,
    DuplicateDoorName,
    DuplicateLocationName,
    MissingVersion,
    UnsupportedVersion,
    UnknownKey,
    UnknownKind,
    UnknownField,
    UnknownOption,
    MissingValue,
    ExtraValue,
    FloorOutOfRange,
    ValueOutOfRange,
    OutOfMemory,
    InvalidCharacter,
    InvalidScript,
    InvalidArea,
    ScriptLimit,
    Overflow,
};

pub const Header = enum { version, name, floor, climate, options, skybox, start, at };
pub const spacing = " \t";
const dry_water_token = "_";
const water_tokens = std.EnumArray(terrain.WaterKind, struct { prefix: []const u8, shallow: []const u8 }).init(.{
    .clear = .{ .prefix = "", .shallow = "shallow" },
    .murkwater = .{ .prefix = "murk/", .shallow = "murk-shallow" },
    .lava = .{ .prefix = "lava/", .shallow = "lava-shallow" },
    .fungal_soup = .{ .prefix = "soup/", .shallow = "soup-shallow" },
});

pub fn recordFields(raw: []const u8) ParseError!?struct { key: []const u8, value: []const u8 } {
    const line = std.mem.trim(u8, raw, spacing ++ "\r");
    if (line.len == 0 or line[0] == '#') return null;
    const colon = std.mem.indexOfScalar(u8, line, ':') orelse return error.UnknownKey;
    return .{ .key = line[0..colon], .value = std.mem.trim(u8, line[colon + 1 ..], spacing) };
}

fn nextNumber(tokens: *std.mem.TokenIterator(u8, .any)) ![]const u8 {
    return tokens.next() orelse error.MissingValue;
}

pub fn parse(source: []const u8) ParseError!World {
    var w = World{};
    errdefer w.deinit();
    var area_borders: std.BoundedArray([]const u8, area_map.max_areas - 1) = .{};
    var file_version: u32 = 0;
    const bom = "\xEF\xBB\xBF";
    var lines = std.mem.splitScalar(u8, if (std.mem.startsWith(u8, source, bom)) source[bom.len..] else source, '\n');
    while (lines.next()) |raw| {
        const record = (try recordFields(raw)) orelse continue;
        const key = record.key;
        const rest = record.value;
        const header = std.meta.stringToEnum(Header, key);
        if (file_version == 0) {
            if (header != .version) return error.MissingVersion;
            const v = try std.fmt.parseInt(u32, rest, 10);
            try checkVersion(v);
            file_version = v;
            continue;
        }
        var tokens = std.mem.tokenizeAny(u8, rest, spacing);
        if (header) |h| switch (h) {
            .version => return error.UnknownKey,
            .name => {
                if (std.mem.indexOfScalar(u8, rest, 0) != null) return error.InvalidCharacter;
                w.setName(rest);
            },
            .climate => w.climate = std.meta.stringToEnum(@TypeOf(w.climate), rest) orelse return error.UnknownOption,
            .options => w.options = try readOptions(&tokens),
            .skybox => w.skybox = try readSkybox(&tokens),
            .floor => {
                w.floor_w = try std.fmt.parseFloat(f32, try nextNumber(&tokens));
                w.floor_d = try std.fmt.parseFloat(f32, try nextNumber(&tokens));
                if (tokens.next() != null) return error.ExtraValue;
                for ([_]f32{ w.floor_w, w.floor_d }) |extent| if (!within(.{ min_floor, max_floor }, extent)) return error.FloorOutOfRange;
            },
            .start => {
                w.start.x = try std.fmt.parseFloat(f32, try nextNumber(&tokens));
                w.start.z = try std.fmt.parseFloat(f32, try nextNumber(&tokens));
                if (tokens.next()) |yaw| w.start.yaw = try std.fmt.parseFloat(f32, yaw);
                if (tokens.next() != null) return error.ExtraValue;
                if (!std.math.isFinite(w.start.yaw) or !largest_floor.contains(w.start.x, w.start.z)) return error.ValueOutOfRange;
            },
            .at => {
                const p = try parsePlacement(&tokens, file_version);
                if (w.placements.items.len == 0) {
                    const records = std.mem.count(u8, source, "\n" ++ @tagName(Header.at) ++ ":");
                    try w.placements.ensureTotalCapacityPrecise(gpa, @min(records, max_bytes / @sizeOf(Placement)));
                }
                if (w.namedDoor(p.door_name.constSlice()) != null) return error.DuplicateDoorName;
                if (p.kind.foe() and w.bossPlacement(p.boss) != null) return error.DuplicateBoss;
                if (p.kind == .location and w.namedLocation(p.location_name.constSlice()) != null) return error.DuplicateLocationName;
                _ = try w.add(p);
            },
        } else if (std.meta.stringToEnum(area_map.Record, key)) |area_record| {
            if (file_version < area_border_version) return error.InvalidArea;
            switch (area_record) {
                .area_title => {
                    if (w.areas.base.len != 0 or !validTitle(rest)) return error.InvalidArea;
                    w.areas.base = boundedName(rest);
                },
                .area_border => area_borders.append(rest) catch return error.InvalidArea,
            }
        } else if (layerOf(key)) |layer| switch (layer) {
            inline else => |l| try parseRow(&@field(w.terrain, @tagName(l)), &tokens, file_version, cellParser(l)),
        } else if (std.meta.stringToEnum(scripting.Record, key)) |script_record| {
            try w.script.parse(script_record, rest);
        } else return error.UnknownKey;
    }
    if (file_version == 0) return error.MissingVersion;
    for (area_borders.constSlice()) |border| w.areas.readBorder(border, w.floor()) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.DuplicateLocationName => return error.DuplicateLocationName,
        else => return error.InvalidArea,
    };
    w.areas.rebuild(w.floor()) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return error.InvalidArea,
    };
    for (w.areas.faces.items) |*face| {
        if (w.namedLocation(face.title.constSlice()) != null) return error.DuplicateLocationName;
    }
    for (w.placements.items) |*p| {
        if (p.kind == .fog_door and p.boss != 0 and w.bossPlacement(p.boss) == null) return error.UnknownBoss;
    }
    try w.script.validate();
    return w;
}

const middle = terrain.side / 2;

fn fromMiddle(cell: usize) isize {
    return @as(isize, @intCast(cell)) - middle;
}

// Rows and first columns count cells from the middle of the world, so they hold when a floor grows.
fn writeRow(out: anytype, comptime layer: terrain.Grid.Layer, stored: anytype, first: usize, j: usize) !void {
    const T = terrain.Grid.Value(layer);
    const blank = comptime (@FieldType(terrain.Grid, @tagName(layer)){}).at(0);
    const left = std.mem.indexOfNone(T, stored, &.{blank}) orelse return;
    const row = stored[left .. std.mem.lastIndexOfNone(T, stored, &.{blank}).? + 1];
    try out.print("{s}: {d} {d}", .{ rowKey(layer), fromMiddle(j), fromMiddle(first + left) });
    var i: usize = 0;
    while (i < row.len) {
        var n: usize = 1;
        while (i + n < row.len and row[i + n] == row[i]) n += 1;
        if (@typeInfo(T) == .@"enum") {
            try out.print(" {s}", .{@tagName(row[i])});
        } else if (layer == .water) {
            switch (terrain.WaterKind.decode(row[i])) {
                .dry => try out.writeAll(" " ++ dry_water_token),
                .shallow => |kind| try out.print(" {s}", .{water_tokens.get(kind).shallow}),
                .pond => |pond| try out.print(" {s}{d}", .{ water_tokens.get(pond.kind).prefix, pond.level }),
            }
        } else try out.print(" {d}", .{row[i]});
        if (n > 1) try out.print("*{d}", .{n});
        i += n;
    }
    try out.writeByte('\n');
}

fn rowKey(comptime layer: terrain.Grid.Layer) []const u8 {
    return if (layer == .levels) "ground" else @tagName(layer);
}

fn layerOf(key: []const u8) ?terrain.Grid.Layer {
    inline for (comptime std.enums.values(terrain.Grid.Layer)) |layer| if (std.mem.eql(u8, key, rowKey(layer))) return layer;
    return null;
}

fn cellParser(comptime layer: terrain.Grid.Layer) fn ([]const u8) ParseError!terrain.Grid.Value(layer) {
    return switch (layer) {
        .levels => parseLevel,
        .water => parseWater,
        .cover => parseName(terrain.Cover),
        .border => parseName(terrain.Border),
        .relief => parseName(terrain.Relief),
    };
}

fn parseLevel(text: []const u8) ParseError!i8 {
    const level = try std.fmt.parseInt(i8, text, 10);
    if (level < terrain.min_level or level > terrain.max_level) return error.ValueOutOfRange;
    return level;
}

fn parseWater(text: []const u8) ParseError!i8 {
    if (std.mem.eql(u8, text, dry_water_token)) return terrain.dry;
    inline for (comptime std.enums.values(terrain.WaterKind)) |kind| {
        const tokens = comptime water_tokens.get(kind);
        if (std.mem.eql(u8, text, tokens.shallow)) return kind.storeShallow();
        if (tokens.prefix.len != 0 and std.mem.startsWith(u8, text, tokens.prefix)) return kind.store(try parseLevel(text[tokens.prefix.len..]));
    }
    return terrain.WaterKind.clear.store(try parseLevel(text));
}

fn parseName(comptime E: type) fn ([]const u8) ParseError!E {
    return struct {
        fn parse(text: []const u8) ParseError!E {
            return std.meta.stringToEnum(E, text) orelse error.UnknownOption;
        }
    }.parse;
}

fn parseRow(grid: anytype, tokens: *std.mem.TokenIterator(u8, .any), file_version: u32, comptime cell: anytype) ParseError!void {
    const centered = file_version >= centered_row_version;
    const width: usize = if (file_version < wide_grid_version) terrain.legacy_side else terrain.wide_side;
    const j, const first = if (centered)
        .{ try readFromMiddle(tokens), try readFromMiddle(tokens) }
    else
        .{ try std.fmt.parseInt(usize, try nextNumber(tokens), 10), 0 };
    if (!centered and j >= width) return error.ValueOutOfRange;
    const pad = if (centered) 0 else terrain.padFor(width);
    var line: [terrain.side]std.meta.Elem(@TypeOf(grid.items)) = undefined;
    const row = line[0..if (centered) terrain.side - first else width];
    var i: usize = 0;
    while (tokens.next()) |token| {
        const star = std.mem.indexOfScalar(u8, token, '*');
        const value = try cell(token[0 .. star orelse token.len]);
        const n = if (star) |s| try std.fmt.parseInt(usize, token[s + 1 ..], 10) else 1;
        if (n == 0 or n > row.len - i) return error.ValueOutOfRange;
        @memset(row[i .. i + n], value);
        i += n;
    }
    if (if (centered) i == 0 else i != row.len) return error.MissingValue;
    grid.write(j + pad, first + pad, row[0..i]);
}

fn readFromMiddle(tokens: *std.mem.TokenIterator(u8, .any)) ParseError!usize {
    const at = try std.fmt.parseInt(isize, try nextNumber(tokens), 10);
    if (at < -middle or at >= middle) return error.ValueOutOfRange;
    return @intCast(at + middle);
}

fn parsePlacement(tokens: *std.mem.TokenIterator(u8, .any), file_version: u32) ParseError!Placement {
    const tag = tokens.next() orelse return error.MissingValue;
    const old_brawler = std.mem.eql(u8, tag, retired_brawler.tag);
    const kind: Kind = if (old_brawler)
        try retired_brawler.kindOf(tokens.*)
    else if (std.mem.eql(u8, tag, retired_brawler.morel_tag))
        .split_morel
    else
        lootTag(Kind, tag) orelse return error.UnknownKind;
    var p = Placement{
        .kind = kind,
        .x = try std.fmt.parseFloat(f32, try nextNumber(tokens)),
        .z = try std.fmt.parseFloat(f32, try nextNumber(tokens)),
    };
    var positional: usize = 0;
    while (tokens.next()) |token| {
        if (std.mem.indexOfScalar(u8, token, '=')) |eq| {
            const key = token[0..eq];
            const field = for (fieldsOf(kind)) |f| {
                if (std.mem.eql(u8, field_names.get(f), key)) break f;
            } else null;
            if (field) |f| {
                if (file_version < sinceVersion(f)) return error.UnknownField;
                try readField(&p, f, token[eq + 1 ..]);
            } else if (file_version < ruin_missing_version and (kind == .wall or kind == .pier) and std.mem.eql(u8, key, field_names.get(.missing))) {
                if (try std.fmt.parseInt(u8, token[eq + 1 ..], 10) > max_missing) return error.ValueOutOfRange;
            } else if (std.mem.indexOfScalar(u8, key, '.') != null)
                try readTailoring(&p, key, token[eq + 1 ..])
            else if (!old_brawler or !std.mem.eql(u8, key, retired_brawler.head_key))
                try readStyle(&p, key, token[eq + 1 ..]);
            positional = 2;
            continue;
        }
        switch (positional) {
            0 => p.yaw = try std.fmt.parseFloat(f32, token),
            1 => if (kind.scaled()) {
                p.scale = try std.fmt.parseFloat(f32, token);
            } else return error.ExtraValue,
            else => return error.ExtraValue,
        }
        positional += 1;
    }
    if (!accepted(p)) return error.ValueOutOfRange;
    return p;
}
