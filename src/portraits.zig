const std = @import("std");
const enum_fields = @import("enum_fields.zig");
const expression = @import("expression.zig");
const looks_store = @import("looks_store.zig");
const map_names = @import("map_names.zig");
const map_script = @import("map_script.zig");
const retro = @import("retro.zig");
const text_format = @import("text_format.zig");
const wardrobe = @import("wardrobe.zig");
const world_store = @import("world_store.zig");
const gpa = std.heap.page_allocator;

pub const Id = map_script.Id;
pub const Figure = map_script.Portrait;
const Name = map_names.Name;

pub fn modelOf(figure: Figure) ?wardrobe.Model {
    return switch (figure) {
        .none => null,
        inline else => |kind| @field(wardrobe.Model, @tagName(kind)),
    };
}

pub fn features(figure: Figure) expression.Features {
    return switch (figure) {
        .pib, .luido, .wunda => .{ .brows = true, .eyes = true, .mouth = true },
        .hero => .{ .mouth = true },
        else => .{},
    };
}

// Depth blur needs a focus distance, which a flat portrait does not have.
pub const Filter = filter: {
    var fields: []const std.builtin.Type.StructField = &.{};
    const none: u8 = 0;
    for (std.enums.values(retro.Effect)) |effect| {
        if (effect == .depth_blur) continue;
        fields = fields ++ [_]std.builtin.Type.StructField{.{ .name = @tagName(effect), .type = u8, .default_value_ptr = &none, .is_comptime = false, .alignment = @alignOf(u8) }};
    }
    break :filter @Type(.{ .@"struct" = .{ .layout = .auto, .fields = fields, .decls = &.{}, .is_tuple = false } });
};
pub const Effect = std.meta.FieldEnum(Filter);

pub fn effectName(effect: Effect) [:0]const u8 {
    return switch (effect) {
        inline else => |tag| @field(retro.Effect, @tagName(tag)).displayName(),
    };
}

pub fn presetFilter(preset: retro.Filter) Filter {
    const settings = retro.Settings.fromPreset(preset);
    var filter = Filter{};
    inline for (comptime std.meta.fieldNames(Filter)) |name| {
        @field(filter, name) = @intFromFloat(@round(100 * settings.value(@field(retro.Effect, name))));
    }
    return filter;
}

pub fn filmOf(filter: Filter) retro.Settings {
    var settings = retro.Settings{};
    inline for (comptime std.meta.fieldNames(Filter)) |name| {
        settings.set(@field(retro.Effect, name), 0.01 * @as(f32, @floatFromInt(@field(filter, name))));
    }
    return settings;
}

pub const Range = struct { low: i16, high: i16 };

pub const Setting = enum {
    turn,
    tilt,
    zoom,
    across,
    up,
    key_angle,
    key_height,
    key,
    fill,
    rim,
    brow_angle,
    brow_height,
    eyes,
    mouth,
    mouth_open,

    pub fn range(setting: Setting) Range {
        return switch (setting) {
            .turn, .key_angle => .{ .low = -180, .high = 180 },
            .tilt => .{ .low = -60, .high = 80 },
            .zoom => .{ .low = 40, .high = 400 },
            .key_height => .{ .low = -80, .high = 90 },
            .key, .fill, .rim => .{ .low = 0, .high = 150 },
            .across, .up, .brow_angle, .brow_height, .eyes, .mouth => .{ .low = -100, .high = 100 },
            .mouth_open => .{ .low = 0, .high = 100 },
        };
    }
};

pub const Style = struct {
    turn: i16 = 0,
    tilt: i16 = 0,
    zoom: i16 = 100,
    across: i16 = 0,
    up: i16 = 0,
    key_angle: i16 = -40,
    key_height: i16 = 34,
    key: i16 = 105,
    fill: i16 = 42,
    rim: i16 = 95,
    brow_angle: i16 = 0,
    brow_height: i16 = 0,
    eyes: i16 = 0,
    mouth: i16 = 0,
    mouth_open: i16 = 0,
    background_top: u24 = 0x647971,
    background_bottom: u24 = 0x131822,
    filter: Filter = .{},

    pub fn value(s: *const Style, setting: Setting) i16 {
        return enum_fields.at(s, setting).*;
    }

    pub fn put(s: *Style, setting: Setting, amount: i16) void {
        const range = setting.range();
        enum_fields.at(s, setting).* = std.math.clamp(amount, range.low, range.high);
    }

    pub fn putMood(s: *Style, mood: expression.Mood) void {
        const percents = mood.percents();
        inline for (comptime std.meta.fieldNames(@TypeOf(percents))) |name| @field(s, name) = @field(percents, name);
    }

    pub fn face(s: *const Style) expression.Expression {
        var out = expression.Expression{};
        inline for (comptime std.meta.fieldNames(expression.Expression)) |name| {
            @field(out, name) = 0.01 * @as(f32, @floatFromInt(@field(s, name)));
        }
        return out;
    }

    fn normalized(style: Style) Style {
        var s = style;
        for (std.enums.values(Setting)) |setting| s.put(setting, s.value(setting));
        inline for (comptime std.meta.fieldNames(Filter)) |name| @field(s.filter, name) = @min(100, @field(s.filter, name));
        return s;
    }
};

pub const Ref = struct {
    figure: Figure,
    version: Id = 0,

    pub fn of(line: *const map_script.Line) Ref {
        return .{ .figure = line.portrait, .version = line.portrait_version orelse 0 };
    }

    pub fn store(ref: Ref, line: *map_script.Line) void {
        line.portrait = ref.figure;
        line.portrait_version = if (ref.version == 0) null else ref.version;
    }
};

pub const Version = struct { id: Id, figure: Figure, name: Name, style: Style };
pub const Speaker = struct { id: Id, name: Name, portrait: Ref };
pub const Cast = struct { name: []const u8, portrait: Ref };

pub const longest_figure = text_format.longest(Figure, figureName);

pub fn figureName(figure: Figure) [:0]const u8 {
    return if (modelOf(figure)) |model| model.name() else "No portrait";
}

const name_text = text_format.Format("{s} ({s})", .{ longest_figure, map_names.name_capacity });
pub const NameBuffer = name_text.Buffer;

pub const Library = struct {
    pub const max_versions = 64;
    pub const max_speakers = 64;

    next_id: Id = 1,
    base: std.EnumArray(Figure, Style) = .initFill(.{}),
    versions: std.BoundedArray(Version, max_versions) = .{},
    speakers: std.BoundedArray(Speaker, max_speakers) = .{},

    fn indexOf(l: *const Library, id: Id) ?usize {
        return indexIn(l.versions.constSlice(), id);
    }

    fn indexIn(items: anytype, id: Id) ?usize {
        for (items, 0..) |*item, i| if (item.id == id) return i;
        return null;
    }

    pub fn speaker(l: *const Library, id: Id) ?*const Speaker {
        return &l.speakers.constSlice()[indexIn(l.speakers.constSlice(), id) orelse return null];
    }

    pub fn speakerOf(l: *const Library, line: *const map_script.Line) ?*const Speaker {
        return l.speaker((line.saved_speaker orelse return null).id);
    }

    pub fn usesSpeakerPortrait(l: *const Library, line: *const map_script.Line) bool {
        return l.speakerOf(line) != null and line.saved_speaker.?.portrait == .speaker;
    }

    pub fn cast(l: *const Library, line: *const map_script.Line) Cast {
        const saved = l.speakerOf(line);
        return .{
            .name = if (saved) |who| who.name.constSlice() else line.speaker.items(),
            .portrait = if (l.usesSpeakerPortrait(line)) saved.?.portrait else .of(line),
        };
    }

    pub fn versionOf(l: *const Library, ref: Ref) ?*const Version {
        const i = l.indexOf(ref.version) orelse return null;
        const version = &l.versions.constSlice()[i];
        return if (version.figure == ref.figure) version else null;
    }

    pub fn resolve(l: *const Library, ref: Ref) Ref {
        return .{ .figure = ref.figure, .version = if (l.versionOf(ref) == null) 0 else ref.version };
    }

    pub fn style(l: *const Library, ref: Ref) Style {
        return if (l.versionOf(ref)) |version| version.style else l.base.get(ref.figure);
    }

    pub fn name(l: *const Library, ref: Ref, buffer: *NameBuffer) [:0]const u8 {
        const version = l.versionOf(ref) orelse return figureName(ref.figure);
        return name_text.print(buffer, .{ figureName(ref.figure), version.name.constSlice() });
    }

    pub const max_refs = std.enums.values(Figure).len + max_versions;
    pub const Refs = std.BoundedArray(Ref, max_refs);

    pub fn refs(l: *const Library) Refs {
        var list = Refs{};
        for (std.enums.values(Figure)) |figure| {
            if (figure == .none) continue;
            list.appendAssumeCapacity(.{ .figure = figure });
            for (l.versions.constSlice()) |*version| if (version.figure == figure) list.appendAssumeCapacity(.{ .figure = figure, .version = version.id });
        }
        return list;
    }

    const version_code: u32 = 1 << 31;
    const max_next_id = version_code - 1;

    pub fn code(ref: Ref) u32 {
        return if (ref.version == 0) @intFromEnum(ref.figure) else version_code | ref.version;
    }

    pub fn decode(l: *const Library, value: u32) Ref {
        if (value & version_code == 0) return .{ .figure = @enumFromInt(value) };
        const version = &l.versions.constSlice()[l.indexOf(value & ~version_code).?];
        return .{ .figure = version.figure, .version = version.id };
    }

    fn title(text: []const u8) !Name {
        const trimmed = map_names.titleName(text);
        return if (map_names.validTitle(trimmed.constSlice())) trimmed else error.Unnamed;
    }

    fn freeName(l: *const Library, figure: Figure, text: []const u8, own: Id) !Name {
        const wanted = try title(text);
        for (l.versions.constSlice()) |*other| {
            if (other.id != own and other.figure == figure and map_names.sameLabel(other.name.constSlice(), wanted.constSlice())) return error.NameInUse;
        }
        return wanted;
    }

    fn freeSpeakerName(l: *const Library, text: []const u8, own: Id) !Name {
        const wanted = try title(text);
        for (l.speakers.constSlice()) |*other| {
            if (other.id != own and map_names.sameLabel(other.name.constSlice(), wanted.constSlice())) return error.NameInUse;
        }
        return wanted;
    }

    pub fn addSpeaker(l: *Library, text: []const u8, portrait: Ref) !Id {
        if (l.next_id >= max_next_id) return error.SpeakerLimit;
        const wanted = try l.freeSpeakerName(text, 0);
        l.speakers.append(.{ .id = l.next_id, .name = wanted, .portrait = portrait }) catch return error.SpeakerLimit;
        defer l.next_id += 1;
        return l.next_id;
    }

    pub fn addUntitledSpeaker(l: *Library) !Id {
        const numbered = text_format.Format("Speaker {d}", .{usize});
        var buffer: numbered.Buffer = undefined;
        for (1..max_speakers + 2) |n| {
            return l.addSpeaker(numbered.print(&buffer, .{n}), .{ .figure = .none }) catch |err| if (err == error.NameInUse) continue else return err;
        }
        unreachable;
    }

    pub fn renameSpeaker(l: *Library, id: Id, text: []const u8) !void {
        const wanted = try l.freeSpeakerName(text, id);
        l.speakers.slice()[indexIn(l.speakers.constSlice(), id).?].name = wanted;
    }

    pub fn castSpeaker(l: *Library, id: Id, portrait: Ref) void {
        l.speakers.slice()[indexIn(l.speakers.constSlice(), id).?].portrait = portrait;
    }

    pub fn removeSpeaker(l: *Library, id: Id) void {
        _ = l.speakers.orderedRemove(indexIn(l.speakers.constSlice(), id).?);
    }

    pub fn add(l: *Library, figure: Figure, text: []const u8, look: Style) !Ref {
        if (l.next_id >= max_next_id) return error.PortraitLimit;
        const wanted = try l.freeName(figure, text, 0);
        l.versions.append(.{ .id = l.next_id, .figure = figure, .name = wanted, .style = look }) catch return error.PortraitLimit;
        defer l.next_id += 1;
        return .{ .figure = figure, .version = l.next_id };
    }

    pub fn rename(l: *Library, id: Id, text: []const u8) !void {
        const version = &l.versions.slice()[l.indexOf(id).?];
        version.name = try l.freeName(version.figure, text, id);
    }

    pub fn put(l: *Library, ref: Ref, look: Style) void {
        if (l.versionOf(ref) != null) l.versions.slice()[l.indexOf(ref.version).?].style = look else l.base.set(ref.figure, look);
    }

    pub fn remove(l: *Library, id: Id) void {
        _ = l.versions.orderedRemove(l.indexOf(id).?);
    }

    const Record = struct { figure: Figure, id: Id = 0, name: []const u8 = "", style: Style = .{} };
    const SpeakerRecord = struct { id: Id, name: []const u8, figure: Figure = .none, version: Id = 0 };
    const Saved = struct { next_id: Id = 1, portraits: []const Record = &.{}, speakers: []const SpeakerRecord = &.{} };

    fn parse(data: []const u8) !Library {
        const parsed = try std.json.parseFromSlice(Saved, gpa, data, .{});
        defer parsed.deinit();
        var l = Library{ .next_id = parsed.value.next_id };
        if (l.next_id == 0 or l.next_id > max_next_id) return error.InvalidPortrait;
        for (parsed.value.portraits) |*record| {
            if (record.figure == .none) return error.InvalidPortrait;
            const look = record.style.normalized();
            if (record.id == 0) {
                l.base.set(record.figure, look);
                continue;
            }
            if (record.id >= l.next_id or l.indexOf(record.id) != null) return error.InvalidPortrait;
            const wanted = try l.freeName(record.figure, record.name, 0);
            l.versions.append(.{ .id = record.id, .figure = record.figure, .name = wanted, .style = look }) catch return error.InvalidPortrait;
        }
        for (parsed.value.speakers) |*record| {
            if (record.id == 0 or (record.id >= l.next_id and record.id != map_script.nikol) or l.speaker(record.id) != null or l.indexOf(record.id) != null) return error.InvalidPortrait;
            const wanted = try l.freeSpeakerName(record.name, 0);
            l.speakers.append(.{ .id = record.id, .name = wanted, .portrait = .{ .figure = record.figure, .version = record.version } }) catch return error.InvalidPortrait;
        }
        return l;
    }

    fn write(l: *const Library, dir: std.fs.Dir) !void {
        var records = std.BoundedArray(Record, max_refs){};
        for (l.refs().constSlice()) |ref| {
            const look = l.style(ref);
            if (ref.version == 0 and std.meta.eql(look, Style{})) continue;
            records.appendAssumeCapacity(.{ .figure = ref.figure, .id = ref.version, .name = if (l.versionOf(ref)) |version| version.name.constSlice() else "", .style = look });
        }
        var speakers = std.BoundedArray(SpeakerRecord, max_speakers){};
        for (l.speakers.constSlice()) |*who| speakers.appendAssumeCapacity(.{ .id = who.id, .name = who.name.constSlice(), .figure = who.portrait.figure, .version = who.portrait.version });
        try world_store.writeJsonAtomic(dir, file_name, Saved{ .next_id = l.next_id, .portraits = records.constSlice(), .speakers = speakers.constSlice() }, max_bytes, .replace);
    }
};

// Null for an error the name field cannot fix.
pub fn nameProblem(err: anyerror) ?[:0]const u8 {
    return switch (err) {
        error.Unnamed => "Enter a name",
        error.NameInUse => "Name already in use",
        else => null,
    };
}

pub fn saveProblem(err: anyerror) [:0]const u8 {
    return switch (err) {
        error.UnreadablePortraitsOnDisk => "The portraits file could not be read, so nothing was saved.",
        error.PortraitLimit => "The portrait library is full. Delete a saved portrait first.",
        error.SpeakerLimit => "The speaker list is full. Delete a speaker first.",
        else => nameProblem(err) orelse "The portraits file could not be saved.",
    };
}

pub const plain = Library{};
const file_name = "portraits.json";
const max_bytes = 256 * 1024;
const bundled_json = @embedFile("assets/" ++ file_name);

pub const Shelf = struct {
    library: Library = .{},
    home: Home = .memory,

    const Home = union(enum) { memory, disk: ?std.fs.Dir, unreadable };

    pub fn open(root: ?std.fs.Dir) Shelf {
        return .{ .home = .{ .disk = root }, .library = read(root) catch |err| {
            const damaged = world_store.unreadableOnDisk(file_name, err);
            return .{ .home = if (damaged) .unreadable else .{ .disk = root }, .library = bundled() };
        } };
    }

    pub fn bundled() Library {
        return Library.parse(bundled_json) catch |err| std.debug.panic("The bundled portraits did not load: {s}", .{@errorName(err)});
    }

    fn read(root: ?std.fs.Dir) !Library {
        const data = try looks_store.readAsset(gpa, root, file_name, max_bytes);
        defer gpa.free(data);
        return Library.parse(data);
    }

    pub fn replace(s: *Shelf, next: *const Library) !void {
        switch (s.home) {
            .memory => {},
            .unreadable => return error.UnreadablePortraitsOnDisk,
            .disk => |root| {
                var dir = try world_store.storeDir(root, looks_store.asset_dir, true);
                defer dir.close();
                try next.write(dir);
            },
        }
        s.library = next.*;
    }
};

const testing = std.testing;

test "saved versions of a figure survive a reload with their own style and never reuse an id" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.makePath(looks_store.asset_dir);
    var shelf = Shelf.open(tmp.dir);
    var next = Library{};
    var angry = Style{ .turn = -35, .zoom = 160, .background_top = 0x7a2f22 };
    angry.putMood(.angry);
    angry.filter = presetFilter(.crt);
    const mad = try next.add(.pib, "mad", angry);
    const happy = try next.add(.pib, " happy ", .{});
    try testing.expectError(error.NameInUse, next.add(.pib, "MAD", .{}));
    try testing.expectError(error.Unnamed, next.add(.pib, "  ", .{}));
    _ = try next.add(.luido, "mad", .{});
    next.put(.{ .figure = .golem }, .{ .key = 60 });
    try shelf.replace(&next);

    var reopened = Shelf.open(tmp.dir);
    var buffer: NameBuffer = undefined;
    try testing.expectEqualStrings("Pib (mad)", reopened.library.name(mad, &buffer));
    try testing.expectEqualStrings("Pib (happy)", reopened.library.name(happy, &buffer));
    try testing.expectEqual(angry, reopened.library.style(mad));
    try testing.expectEqual(@as(i16, 60), reopened.library.style(.{ .figure = .golem }).key);
    for (reopened.library.refs().constSlice()) |ref| try testing.expectEqual(ref, reopened.library.decode(Library.code(ref)));

    next.remove(mad.version);
    try testing.expectEqual(Ref{ .figure = .pib }, next.resolve(mad));
    try testing.expectEqual(next.base.get(.pib), next.style(mad));
    try testing.expectEqualStrings("Pib", next.name(mad, &buffer));
    const again = try next.add(.pib, "mad", .{});
    try testing.expect(again.version != mad.version);
}

test "a saved speaker names every line that uses it, and a line can swap the portrait" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.makePath(looks_store.asset_dir);
    var shelf = Shelf.open(tmp.dir);
    var next = Library{};
    const mad = try next.add(.pib, "mad", .{});
    const gate = try next.addSpeaker("Gatekeeper", .{ .figure = .pib });
    try testing.expectError(error.NameInUse, next.addSpeaker("gatekeeper", .{ .figure = .none }));
    try shelf.replace(&next);
    next = Shelf.open(tmp.dir).library;

    var line = map_script.Line{ .speaker = map_script.label("Stranger"), .portrait = .rat, .saved_speaker = .{ .id = gate } };
    try testing.expectEqualStrings("Gatekeeper", next.cast(&line).name);
    try testing.expectEqual(Ref{ .figure = .pib }, next.cast(&line).portrait);
    next.castSpeaker(gate, mad);
    try next.renameSpeaker(gate, "Captain");
    try testing.expectEqualStrings("Captain", next.cast(&line).name);
    try testing.expectEqual(mad, next.cast(&line).portrait);
    line.saved_speaker.?.portrait = .line;
    try testing.expectEqualStrings("Captain", next.cast(&line).name);
    try testing.expectEqual(Ref{ .figure = .rat }, next.cast(&line).portrait);
    next.removeSpeaker(gate);
    try testing.expectEqualStrings("Stranger", next.cast(&line).name);
    try testing.expectEqual(Ref{ .figure = .rat }, next.cast(&line).portrait);
}

test "a full portrait ID space refuses additions and still reloads" {
    var library = Library{ .next_id = Library.version_code - 2 };
    const last = try library.add(.hero, "Last", .{});
    try testing.expectError(error.PortraitLimit, library.add(.hero, "Extra", .{}));
    try testing.expectError(error.SpeakerLimit, library.addSpeaker("Extra", last));
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try library.write(tmp.dir);
    const data = try tmp.dir.readFileAlloc(testing.allocator, file_name, max_bytes);
    defer testing.allocator.free(data);
    const loaded = try Library.parse(data);
    try testing.expectEqual(Library.version_code - 1, loaded.next_id);
    try testing.expect(loaded.versionOf(last) != null);
    try testing.expectEqual(@as(usize, 0), loaded.speakers.len);
}

test "Nikol's line cannot borrow the first custom speaker in an older library" {
    var legacy = try Library.parse("{\"next_id\":5}");
    const guest = try legacy.addSpeaker("Guest", .{ .figure = .rat });
    try testing.expectEqual(@as(Id, 5), guest);
    const line = &map_script.robbery_line;
    try testing.expectEqualStrings("Nikol", legacy.cast(line).name);
    try testing.expectEqual(Ref{ .figure = .bandit_lord }, legacy.cast(line).portrait);
    var library = Shelf.bundled();
    library.castSpeaker(map_script.nikol, .{ .figure = .hero });
    try testing.expectEqual(Ref{ .figure = .hero }, library.cast(line).portrait);
}

test "the hero's own thoughts follow the Wanderer speaker" {
    var library = Library{};
    try testing.expectEqualStrings("Wanderer", library.cast(&map_script.gate_thought).name);
    try testing.expectEqual(Ref{ .figure = .hero }, library.cast(&map_script.gate_thought).portrait);
    library.next_id = map_script.wanderer;
    _ = try library.addSpeaker("Drifter", .{ .figure = .hero });
    const weary = try library.add(.hero, "weary", .{});
    library.castSpeaker(map_script.wanderer, weary);
    try testing.expectEqualStrings("Drifter", library.cast(&map_script.gate_thought).name);
    try testing.expectEqual(weary, library.cast(&map_script.gate_thought).portrait);
}

test "an unreadable portraits file loads the bundled ones and is never overwritten" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.makePath(looks_store.asset_dir);
    const path = looks_store.asset_dir ++ "/" ++ file_name;
    for ([_][]const u8{
        "{\"next_id\":",
        "{\"next_id\":0}",
        "{\"next_id\":2147483648}",
        "{\"next_id\":1,\"portraits\":[{\"figure\":\"pib\",\"id\":4,\"name\":\"mad\"}]}",
        "{\"next_id\":9,\"portraits\":[{\"figure\":\"pib\",\"id\":4,\"name\":\"\"}]}",
        "{\"next_id\":9,\"portraits\":[{\"figure\":\"none\"}]}",
    }) |damaged| {
        try tmp.dir.writeFile(.{ .sub_path = path, .data = damaged });
        var shelf = Shelf.open(tmp.dir);
        try testing.expectEqual(Shelf.bundled(), shelf.library);
        try testing.expectError(error.UnreadablePortraitsOnDisk, shelf.replace(&plain));
        const kept = try tmp.dir.readFileAlloc(testing.allocator, path, max_bytes);
        defer testing.allocator.free(kept);
        try testing.expectEqualStrings(damaged, kept);
    }
}

test "filter presets keep every strength within a percent and settings out of range are clamped" {
    for (std.enums.values(retro.Filter)) |preset| {
        const film = filmOf(presetFilter(preset));
        for (std.enums.values(retro.Effect)) |effect| {
            const wanted = if (effect == .depth_blur) 0 else retro.Settings.fromPreset(preset).value(effect);
            try testing.expectApproxEqAbs(wanted, film.value(effect), 0.0051);
        }
    }
    const wild = try Library.parse("{\"portraits\":[{\"figure\":\"rat\",\"style\":{\"zoom\":-3,\"rim\":9000,\"filter\":{\"sepia\":240}}}]}");
    const style = wild.style(.{ .figure = .rat });
    try testing.expectEqual(Setting.zoom.range().low, style.zoom);
    try testing.expectEqual(Setting.rim.range().high, style.rim);
    try testing.expectEqual(@as(u8, 100), style.filter.sepia);
}
