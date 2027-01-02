const std = @import("std");
const map_bundle = @import("map_bundle.zig");
const map_format = @import("map_format.zig");
const map_items = @import("map_items.zig");
const map_names = @import("map_names.zig");
const map_placement = @import("placement.zig");
const world_store = @import("world_store.zig");
const builtin = @import("builtin");
const terrain = @import("terrain.zig");
const terrain_grid = @import("terrain_grid.zig");
const gen = @import("generation.zig");
const wardrobe = @import("wardrobe.zig");
const map_files = @import("map_files.zig");
const area_map = @import("areas.zig");
const map_settings = @import("map_settings.zig");
const world = @import("world.zig");

const parse = map_format.parse;
const name_capacity = map_names.name_capacity;
const parsePlacementText = map_format.parsePlacementText;
const Store = world_store.Store;
const isTestMap = world_store.isTestMap;
const World = world.World;
const FileUpdate = world_store.FileUpdate;
const loadBundled = map_bundle.loadBundled;
const field_names = map_placement.field_names;
const Kind = map_placement.Kind;
const Skybox = map_settings.Skybox;
const boundedName = map_names.boundedName;
const gpa = std.heap.page_allocator;
const version = map_format.version;
const fixtureName = map_bundle.fixtureName;
const writeFile = world_store.writeFile;
const default_cave = map_bundle.default_cave;
const Placement = map_placement.Placement;
const placementText = map_format.placementText;
const bridge_fixture = map_bundle.bridge_fixture;
const max_scale = map_placement.max_scale;
const styleKey = map_placement.styleKey;
const LocalWeather = map_placement.LocalWeather;
const max_bytes = map_format.max_bytes;
const publishFile = world_store.publishFile;
const limits = map_placement.limits;
const accepted = map_placement.accepted;
const bundled = map_bundle.bundled;
const readFile = world_store.readFile;
const no_name = map_names.no_name;
const clampFields = map_placement.clampFields;
const fixture_map = map_bundle.fixture_map;

test "placement lookup handles consecutive IDs, gaps and deleted slots" {
    var map = world.World{};
    defer map.deinit();
    const first = try map.add(.{ .kind = .rock, .x = 0, .z = 0 });
    const second = try map.add(.{ .kind = .rock, .x = 1, .z = 0 });
    const third = try map.add(.{ .kind = .rock, .x = 2, .z = 0 });
    try std.testing.expectEqual(1, map.indexOf(second).?);
    _ = map.placements.orderedRemove(0);
    try std.testing.expect(map.indexOf(first) == null);
    try std.testing.expectEqual(0, map.indexOf(second).?);
    try std.testing.expectEqual(1, map.indexOf(third).?);
    try std.testing.expect(map.indexOf(map_placement.unplaced_id) == null);
    try std.testing.expect(map.indexOf(std.math.maxInt(u32)) == null);
}

test "map titles reject embedded nulls" {
    try std.testing.expectError(error.InvalidCharacter, parse("version: 9\nname: Coast\x00old\n"));
}

test "a long name is cut at a character boundary" {
    const long = "a" ** (name_capacity - 1) ++ "é";
    try std.testing.expectEqualStrings("a" ** (name_capacity - 1), boundedName(long).constSlice());
    try std.testing.expectEqualStrings(long[0 .. name_capacity - 1], boundedName(long[0 .. name_capacity - 1]).constSlice());
}

test "fog door links require one eligible boss for each key" {
    try std.testing.expectError(error.UnknownBoss, parse("version: 8\nat: fog_door 0 0 w=1.7 top=2.4 boss=8\n"));
    try std.testing.expectError(error.DuplicateBoss, parse("version: 8\nat: mother_lantern 2 3 boss=8\nat: mother_lantern 5 8 boss=8\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 8\nat: pib 2 3 boss=8\n"));
}

test "location polygons and weather survive saving, translation and scaling" {
    var map = try parse("version: 9\nat: location 0 0 w=8 d=8 weather=fog nightWeather=moonbeams path=-1,-1:-1,1:0,1:0,0:1,0:1,-1\n");
    defer map.deinit();
    const data = try map_format.encode(&map);
    defer gpa.free(data);
    var back = try parse(data);
    defer back.deinit();
    var p = back.placements.items[0];
    try std.testing.expect(p.same(map.placements.items[0]));
    try std.testing.expectEqual(LocalWeather.fog, p.weather);
    try std.testing.expectEqual(LocalWeather.moonbeams, p.night_weather);
    try std.testing.expectError(error.UnknownOption, parse("version: 9\nat: location 0 0 w=8 d=8 weather=moonbeams\n"));
    var day = p;
    day.weather = .moonbeams;
    try std.testing.expect(!accepted(day));
    p.x = 6;
    p.shape.w = 4;
    const r = p.region();
    try std.testing.expect(r.contains(5, 1) and r.contains(6, 1) and !r.contains(7, 1));
    try std.testing.expectEqual(area_map.Direction.east, r.crossedEdge(.{ 7, 1 }, .{ 5, 1 }));
    try std.testing.expect(accepted(p));
    p.path.slice()[0][0] = -2;
    try std.testing.expect(!accepted(p));
    for ([_][]const u8{ "0,0:1,1", "-1,-1:1,1:1,-1:-1,1", "-1,0:0,0:1,0", "1,1:1,1:0,-1", "0,0:2,0:1,1" }) |bad| {
        var buf: [100]u8 = undefined;
        const text = try std.fmt.bufPrint(&buf, "location 0 0 w=2 d=2 path={s}", .{bad});
        try std.testing.expectError(error.ValueOutOfRange, parsePlacementText(text, version));
    }
    try std.testing.expectError(error.UnknownOption, parsePlacementText("location 0 0 w=2 d=2 weather=snow", version));
}

test "weather strength and cycles survive saving on maps and locations and stay out of untouched ones" {
    const tuned = "weather=fog nightWeather=custom weatherStrength=heavy nightStrength=light weatherCycle=length:150,fair:30,heavy_fog:60";
    var map = try parse("version: 9\nclimate: light_fog\noptions: " ++ tuned ++ "\nat: location 0 0 w=8 d=8 " ++ tuned ++ "\nat: location 4 0 w=2 d=2 weather=fog\n");
    defer map.deinit();
    const local = map.placements.items[0];
    inline for (.{ local, map.options }) |source| {
        try std.testing.expect(source.weather_strength == .heavy and source.night_strength == .light);
        try std.testing.expect(source.night_weather == .custom and source.weather_cycle.shares.heavy_fog == 60 and source.weather_cycle.length == 150);
    }
    const data = try map_format.encode(&map);
    defer gpa.free(data);
    try std.testing.expectEqual(2, std.mem.count(u8, data, "weatherStrength=heavy"));
    try std.testing.expectEqual(2, std.mem.count(u8, data, "weatherCycle=length:150,fair:30,heavy_fog:60"));
    var back = try parse(data);
    defer back.deinit();
    try std.testing.expectEqual(map.options, back.options);
    try std.testing.expectEqual(map.climate, back.climate);
    for (map.placements.items, back.placements.items) |a, b| try std.testing.expect(a.same(b));
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 9\nat: location 0 0 w=8 d=8 weatherCycle=fog:200\n"));
    var tree = Placement{ .kind = .tree, .x = 0, .z = 0 };
    try std.testing.expect(accepted(tree));
    tree.weather_strength = .heavy;
    try std.testing.expect(!accepted(tree));
}

test "location lights round trip without changing the script rectangle or old maps" {
    const record = "location 1 2 0 w=8 d=4 locationName=Ring";
    const unlit = try parsePlacementText(record, version);
    const original = try placementText(std.testing.allocator, unlit);
    defer std.testing.allocator.free(original);
    try std.testing.expectEqualStrings(record, original);
    const lit = try parsePlacementText(record ++ " light=73 lightTint=5 lightFade=0 lightRound=100 lightNight=1 lightSight=1", version);
    const encoded = try placementText(std.testing.allocator, lit);
    defer std.testing.allocator.free(encoded);
    try std.testing.expectEqualDeep(lit, try parsePlacementText(encoded, version));
    try std.testing.expectEqual(unlit.region(), lit.region());
    for ([_][]const u8{ record ++ " light=101", record ++ " lightTint=8", record ++ " lightNight=2", record ++ " lightSight=2", record ++ " lightRound=101" }) |bad| {
        try std.testing.expectError(error.ValueOutOfRange, parsePlacementText(bad, version));
    }
    try std.testing.expectError(error.UnknownField, parsePlacementText("tree 0 0 light=50", version));
}

test "only Murkwater Basin on the Coast carries the mist and acid rain through a save" {
    var map = try loadBundled(map_bundle.intro_map);
    defer map.deinit();
    const data = try map_format.encode(&map);
    defer gpa.free(data);
    var reopened = try parse(data);
    defer reopened.deinit();
    const basin = reopened.areas.named("Murkwater Basin") orelse return error.MissingBasin;
    var cells = reopened.cells();
    const found = while (cells.next()) |c| {
        const i, const j = terrain.coords(c);
        if (reopened.areas.containing(.{ terrain_grid.lattice.center(i), terrain_grid.lattice.center(j) }) == basin) break true;
    } else false;
    try std.testing.expect(found);
    for (0..reopened.areas.faces.items.len) |index| {
        try std.testing.expectEqual(index == basin, reopened.areas.atmosphere(index) == .murkwater);
    }
}

test "area borders round trip and reject duplicate and incomplete locations" {
    const source =
        \\version: 8
        \\floor: 20 20
        \\area_title: Coast
        \\area_border: {"title":"Murkwater Quarry","path":[[-10,0],[0,-2],[10,0]],"side":"second"}
    ;
    var map = try parse(source);
    defer map.deinit();
    const data = try map_format.encode(&map);
    defer gpa.free(data);
    var reopened = try parse(data);
    defer reopened.deinit();
    try std.testing.expect(reopened.hasLocation("murkwater quarry"));
    try std.testing.expectEqualStrings("Coast", reopened.areas.titleAt(.{ 4, 4 }).?.constSlice());
    try std.testing.expectEqualStrings("Murkwater Quarry", reopened.areas.titleAt(.{ 4, -4 }).?.constSlice());
    try std.testing.expectError(error.DuplicateLocationName, parse(source ++ "\nat: location 0 0 w=4 d=4 locationName=Coast\n"));
    try std.testing.expectError(error.InvalidArea, parse("version: 8\narea_title: Coast\narea_border: {\"title\":\"Quarry\",\"path\":[[0,0],[0,1]],\"side\":\"first\"}\n"));
}

test "crystal names reject control characters, invalid UTF-8 and oversized titles" {
    for ([_][]const u8{ "%0A", "%C2%85", "%FF", "x" ** (name_capacity + 1), "%25" ** (name_capacity + 1) }) |bad| {
        var buf: [256]u8 = undefined;
        const record = try std.fmt.bufPrint(&buf, "crystal 1 1 crystalName={s}", .{bad});
        try std.testing.expectError(error.ValueOutOfRange, parsePlacementText(record, version));
    }
}

test "placement reservation fits saved rows and accepts additional indented rows" {
    const rows = "version: 5\n" ++ "at: tree 0 0\n" ** 8;
    var saved = try parse(rows);
    defer saved.deinit();
    try std.testing.expectEqual(@as(usize, 8), saved.placements.capacity);
    var edited = try parse(rows ++ "# at: comment\n  at: rock 1 2\n");
    defer edited.deinit();
    try std.testing.expectEqual(@as(usize, 9), edited.placements.items.len);
    try std.testing.expectEqual(Kind.rock, edited.placements.items[8].kind);
}

test "a repeated placement field cannot hide an invalid value" {
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 5\nat: tree 0 0 lean=99 lean=1\n"));
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 5\nat: tree 0 0 leanDir=nan leanDir=0\n"));
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 5\nat: arch 0 0 missing=255 missing=0\n"));
    var map = try parse("version: 5\nat: tree 0 0 lean=1 lean=2\n");
    defer map.deinit();
    try std.testing.expectEqual(@as(f32, 2), map.placements.items[0].lean);
}

test "linked saves ignore damaged maps without an incoming destination" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .root = tmp.dir };
    const source = comptime fixtureName("linked_source");
    const damaged = fixtureName("linked_damaged");
    const renamed = fixtureName("linked_renamed");
    var map = World{};
    defer map.deinit();
    try store.saveNew(&map, source);

    var path_buffer: Store.Path = undefined;
    const path = try Store.relative(&path_buffer, damaged);
    const door = Store.DoorRename{ .before = boundedName("entry"), .after = boundedName("return") };
    try tmp.dir.writeFile(.{ .sub_path = path, .data = "version: 6\nname: " ++ source ++ "\nat: cave 0 0 destination=" ++ source ++ " destination=" ++ source ++ "_other targetDoor=entry\nat: cave 2 2 destination=" ++ source ++ " targetDoor=other\ninvalid\n" });
    try store.saveLinked(&map, source, null, &.{door});

    try tmp.dir.writeFile(.{ .sub_path = path, .data = "version: 6\n\tat:\tcave 0 0 destination=" ++ source ++ "\r\ninvalid\n" });
    try std.testing.expectError(error.UnknownKey, store.saveLinked(&map, source, renamed, &.{}));
    try std.testing.expect(try store.contains(source));
    try std.testing.expect(!try store.contains(renamed));
}

test "incoming link updates preserve the rest of the map file exactly" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .root = tmp.dir };
    const source = comptime fixtureName("preserved_source");
    const incoming = fixtureName("preserved_incoming");
    const renamed = comptime fixtureName("preserved_renamed");
    var map = World{};
    defer map.deinit();
    try store.saveNew(&map, source);

    var path_buffer: Store.Path = undefined;
    const standard_path = try Store.relative(&path_buffer, incoming);
    if (builtin.os.tag == .windows) _ = std.ascii.upperString(path_buffer[standard_path.len - map_files.extension.len .. standard_path.len], map_files.extension);
    const path = path_buffer[0..standard_path.len];
    const header = "\xEF\xBB\xBFversion: 5\r\n# Keep the old road clear\r\n\r\n";
    const placement = "\tat:\tcave 0.00 2 90  ";
    const tail = "  seed=42\t\r\n# end";
    try tmp.dir.writeFile(.{ .sub_path = path, .data = header ++ placement ++ "destination=" ++ source ++ "\ttargetDoor=entry" ++ tail });
    const door = Store.DoorRename{ .before = boundedName("entry"), .after = boundedName("return") };
    try store.saveLinked(&map, source, renamed, &.{door});

    const changed = try tmp.dir.readFileAlloc(std.testing.allocator, path, max_bytes);
    defer std.testing.allocator.free(changed);
    try std.testing.expectEqualStrings(header ++ placement ++ "destination=" ++ renamed ++ "\ttargetDoor=return" ++ tail, changed);

    try tmp.dir.writeFile(.{ .sub_path = path, .data = header ++ placement ++ "destination=legacy destination=" ++ renamed ++ " targetDoor=old targetDoor=return" ++ tail });
    const removed = Store.DoorRename{ .before = boundedName("return"), .after = no_name };
    try store.saveLinked(&map, renamed, null, &.{removed});
    var reopened = try store.load(incoming);
    defer reopened.deinit();
    try std.testing.expectEqual(@as(usize, 0), reopened.placements.items[0].destination.len);
    try std.testing.expectEqual(@as(usize, 0), reopened.placements.items[0].target_door.len);
}

const dir_name = map_files.dir_name;

test "fixture aliases follow map identity while test writes require the literal prefix" {
    try std.testing.expect(map_files.isFixture("test_bridge"));
    try std.testing.expect(!map_files.isFixture("test"));
    try std.testing.expectEqual(builtin.os.tag == .windows, map_files.isFixture("TEST_bridge"));
    try std.testing.expect(map_files.isFixtureFor(.windows, "TEST_bridge"));
    try std.testing.expect(!map_files.isFixtureFor(.linux, "TEST_bridge"));
    try std.testing.expect(!map_files.isFixtureFor(.macos, "TEST_bridge"));
    try std.testing.expect(map_files.storedNameLess(.windows, "a", "B"));
    try std.testing.expect(!map_files.storedNameLess(.linux, "a", "B"));
    try std.testing.expect(isTestMap("worlds/test/test_bridge.world"));
    try std.testing.expect(!isTestMap("worlds/test/TEST_bridge.world"));
}

test "an oversized save preserves the readable map and an exact fit succeeds" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = std.fmt.comptimePrint(map_files.file_format, .{map_files.fixture_prefix ++ "size"});
    var w = World{};
    w.setName("Original");
    try writeFile(&w, tmp.dir, path);
    const limit = (try tmp.dir.statFile(path)).size;
    w.setName("Original!");
    try std.testing.expectError(error.FileTooBig, publishFile(tmp.dir, path, &w, map_format.write, limit, .replace));
    try std.testing.expectError(error.PathAlreadyExists, publishFile(tmp.dir, path, &w, map_format.write, max_bytes, .create));
    var kept = try readFile(tmp.dir, path);
    defer kept.deinit();
    try std.testing.expectEqualStrings("Original", kept.name.constSlice());
    w.setName("Modified");
    try publishFile(tmp.dir, path, &w, map_format.write, limit, .replace);
    var saved = try readFile(tmp.dir, path);
    defer saved.deinit();
    try std.testing.expectEqualStrings("Modified", saved.name.constSlice());
}

test "a failed rename rollback retains the original beside the blocked destination" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = "test_rollback.json";
    const original = "original";
    try tmp.dir.writeFile(.{ .sub_path = path, .data = original });
    var update = try FileUpdate.json(tmp.dir, path, original, .{ .new = true }, 256);
    const backup = update.before.?.file.tmp_path_buf;
    {
        defer update.deinit();
        try update.publish();
        try tmp.dir.deleteFile(path);
        try tmp.dir.makeDir(path);
        if (update.restore()) return error.ExpectedRestoreFailure else |_| {}
    }
    var bytes: [32]u8 = undefined;
    try std.testing.expectEqualStrings(original, try tmp.dir.readFile(&backup, &bytes));
}

test "Windows loads bundled cave names regardless of ASCII case" {
    if (builtin.os.tag != .windows) return error.SkipZigTest;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .root = tmp.dir };
    var upper: [default_cave.len]u8 = undefined;
    const name = std.ascii.upperString(&upper, default_cave);
    var loaded = try store.load(name);
    defer loaded.deinit();
    try std.testing.expectEqual(.cave, loaded.climate);
    try std.testing.expect(try store.contains(name));
}

test "listing maps reports an unusable worlds directory" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(.{ .sub_path = dir_name, .data = "" });
    const store = Store{ .root = tmp.dir };
    if (store.list(std.testing.allocator)) |names| {
        map_files.freeNames(std.testing.allocator, names);
        return error.ExpectedDirectoryError;
    } else |err| try std.testing.expect(err != error.FileNotFound);
}

test "a world round-trips every field through its text form" {
    var w = World{};
    defer w.deinit();
    w.setName(" Round Trip\t");
    try std.testing.expectEqualStrings("Round Trip", w.name.constSlice());
    w.floor_w = 40;
    w.floor_d = 32;
    w.start = .{ .x = 1.25, .z = -3.5, .yaw = 90 };
    _ = try w.add(.{ .kind = .tree, .x = -11.2, .z = 6.4, .yaw = 212, .scale = 1.04, .lean = 2.5, .lean_dir = 140, .seed = 88213, .lift = -0.05 });
    _ = try w.add(.{ .kind = .arch, .x = 9.8, .z = -2.8, .yaw = 37.5, .shape = .{ .w = 1.68, .d = 0.46, .top = 3.03, .missing = 4, .mirror = true }, .seed = 7 });
    _ = try w.add(.{ .kind = .pib, .x = -11.5, .z = 2, .yaw = 90 });
    _ = try w.add(.{ .kind = .gate, .x = 0, .z = -7.6, .seed = 3 });
    _ = try w.add(.{ .kind = .grass, .x = 0.1, .z = 0.2, .scale = 0.8 });
    _ = try w.add(.{ .kind = .cracked_fragment, .x = -2, .z = 1 });
    _ = try w.add(.{ .kind = .bush, .x = 2, .z = 3, .seed = 5, .style = .{ .bush = .{ .trunk_height = .short, .bough_height = .low } } });
    _ = try w.add(.{ .kind = .tree, .x = 3, .z = 4, .seed = 9, .style = .{ .tree = .{ .crown = .weeping, .leaf_shape = .lance } } });
    _ = try w.add(.{ .kind = .snag, .x = -3, .z = 4, .seed = 9, .style = .{ .snag = .{ .roots = .buttressed } } });
    _ = try w.add(.{ .kind = .flowers, .x = 2, .z = 1, .style = .{ .flowers = .{ .petal_shape = .notched, .bloom_size = .large } } });
    w.climate = .showers;
    w.options = .{ .weather = .acid_rain, .night_weather = .moonbeams, .cycle = .fixed, .hour = 0, .day_minutes = 13.5 };
    w.skybox = .{ .mode = .cavern, .height = 9.25, .red = 125, .green = 67, .blue = 42, .stalactites = 0, .stars = 190, .clouds = 12 };
    const written = try map_format.encode(&w);
    defer gpa.free(written);
    try std.testing.expect(std.mem.indexOf(u8, written, "seed=9 crown=weeping leafShape=lance\n") != null);
    var back = try parse(written);
    defer back.deinit();
    try std.testing.expectEqualStrings(w.name.constSlice(), back.name.constSlice());
    try std.testing.expectEqual(w.climate, back.climate);
    try std.testing.expectEqual(w.options, back.options);
    try std.testing.expectEqual(w.skybox, back.skybox);
    try std.testing.expectEqual(w.floor_w, back.floor_w);
    try std.testing.expectEqual(w.floor_d, back.floor_d);
    try std.testing.expectEqual(w.start, back.start);
    try std.testing.expectEqual(w.placements.items.len, back.placements.items.len);
    for (w.placements.items, back.placements.items) |a, b| try std.testing.expect(a.same(b));
}

test "map options preserve legacy defaults and reject invalid weather and clocks" {
    var w = try parse("version: 9\nclimate: showers\n");
    defer w.deinit();
    const written = try map_format.encode(&w);
    defer gpa.free(written);
    try std.testing.expect(std.mem.indexOf(u8, written, "options:") == null);
    const prefix = "version: 9\noptions: ";
    try std.testing.expectError(error.UnknownOption, parse(prefix ++ "weather=moonbeams"));
    try std.testing.expectError(error.UnknownOption, parse(prefix ++ "cycle=fast"));
    try std.testing.expectError(error.ExtraValue, parse(prefix ++ "hour=0 hour=1"));
    inline for (.{ "hour=24", "dayMinutes=nan", "dayMinutes=0", "dayMinutes=61" }) |bad|
        try std.testing.expectError(error.ValueOutOfRange, parse(prefix ++ bad));
}

test "an object's own look round-trips as part.trait keys and foreign parts or traits are load errors" {
    var w = World{};
    defer w.deinit();
    var tree = Placement{ .kind = .tree, .x = 1, .z = 2, .seed = 4 };
    tree.tailoring.at(.leaves).adopt(.{ .red = 0, .green = 0, .blue = 0 }, .{ .red = 120, .green = 0, .blue = 0, .pattern = .moss, .hue_low = 40, .metalness = 38, .shininess = 175 });
    var bloat = Placement{ .kind = .bloat, .x = -1, .z = 0 };
    bloat.tailoring.at(.bloat_eye).adopt(.{ .red = 0, .green = 0, .blue = 0 }, .{ .red = 0, .green = 9, .blue = 0 });
    _ = try w.add(tree);
    _ = try w.add(bloat);
    _ = try w.add(.{ .kind = .gate, .x = 0, .z = -7, .seed = 3 });
    const written = try map_format.encode(&w);
    defer gpa.free(written);
    try std.testing.expect(std.mem.indexOf(u8, written, " seed=4 leaves.pattern=moss leaves.red=120 leaves.hueLow=40 leaves.metalness=38 leaves.shininess=175\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, written, "at: bloat -1 0 0 bloatEye.green=9\n") != null);
    var back = try parse(written);
    defer back.deinit();
    for (w.placements.items, back.placements.items) |a, b| try std.testing.expect(a.same(b));
    try std.testing.expectError(error.UnknownField, parse("version: 3\nat: tree 0 0 0 1 stone.red=3\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 3\nat: tree 0 0 0 1 bark.shine=3\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 3\nat: ramp 0 0 0 w=2 d=1 moss.red=3\n"));
    try std.testing.expectError(error.UnknownOption, parse("version: 3\nat: tree 0 0 0 1 bark.pattern=plaid\n"));
    try std.testing.expectError(error.Overflow, parse("version: 3\nat: tree 0 0 0 1 bark.red=256\n"));
}

test "a chest saves its default item silently and an unknown item is a load error" {
    var w = World{};
    defer w.deinit();
    _ = try w.add(.{ .kind = .chest, .x = 1, .z = 2, .yaw = 30 });
    const written = try map_format.encode(&w);
    defer gpa.free(written);
    try std.testing.expect(std.mem.indexOf(u8, written, "at: chest 1 2 30\n") != null);
    var back = try parse(written);
    defer back.deinit();
    for (w.placements.items, back.placements.items) |a, b| try std.testing.expect(a.same(b));
    var stocked = try parse("version: 4\nat: chest 0 0 0 item=sword\n");
    defer stocked.deinit();
    try std.testing.expect(stocked.placements.items[0].loot.eql(.one(.sword)));
    try std.testing.expectError(error.UnknownOption, parse("version: 4\nat: chest 0 0 0 item=flask\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 4\nat: tree 0 0 0 1 item=cracked_fragment\n"));
    try std.testing.expectError(error.ExtraValue, parse("version: 4\nat: chest 0 0 0 1\n"));
}

test "legacy map and favorite loot records write the new Fragment tags" {
    const p = try parsePlacementText("cracked_soul 0 0 item=cracked_soul*2,bow", 9);
    try std.testing.expectEqual(Kind.cracked_fragment, p.kind);
    try std.testing.expectEqual(@as(u8, 2), p.loot.count(.cracked_fragment));
    const text = try placementText(gpa, p);
    defer gpa.free(text);
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, text, "cracked_fragment"));
    try std.testing.expect(p.same(try parsePlacementText(text, version)));
}

test "both loot placements round trip mixed items and arrow quantities" {
    var map = try parse("version: 6\nat: cracked_fragment 0 0 item=arrows*12,bow,cracked_fragment*2,empty_flask,murkberry*3,brineberry*2,firebomb*4,poison_vial*5,rancid_meat*6,glowcap_morsel*7,smokebomb*8,firefly_wax*9,duskroot*10,crystal_echo*11,chipped_fragment*12,balanced_fragment*13,prismatic_fragment*14\nat: chest 1 0 item=sword,arrows,empty_flask*2\n");
    defer map.deinit();
    const ground = map.placements.items[0].loot;
    try std.testing.expectEqual(@as(u8, 12), ground.count(.arrows));
    try std.testing.expectEqual(@as(u8, 1), ground.count(.bow));
    try std.testing.expectEqual(@as(u8, 2), ground.count(.cracked_fragment));
    try std.testing.expectEqual(@as(u8, 1), ground.count(.empty_flask));
    try std.testing.expectEqual(@as(u8, 3), ground.count(.murkberry));
    try std.testing.expectEqual(@as(u8, 2), ground.count(.brineberry));
    try std.testing.expectEqual(@as(u8, 4), ground.count(.firebomb));
    try std.testing.expectEqual(@as(u8, 5), ground.count(.poison_vial));
    for ([_]map_items.Item{ .rancid_meat, .glowcap_morsel, .smokebomb, .firefly_wax, .duskroot, .crystal_echo, .chipped_fragment, .balanced_fragment, .prismatic_fragment }, 6..) |item, count| try std.testing.expectEqual(count, ground.count(item));
    try std.testing.expectEqual(@as(u8, 2), map.placements.items[1].loot.count(.empty_flask));
    try std.testing.expectEqual(@as(u16, 4), map.placements.items[1].loot.total());
    const written = try map_format.encode(&map);
    defer gpa.free(written);
    var reopened = try parse(written);
    defer reopened.deinit();
    for (reopened.placements.items, map.placements.items) |a, b| try std.testing.expect(a.same(b));
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 6\nat: chest 0 0 item=arrows*0\n"));
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 6\nat: chest 0 0 item=arrows,arrows\n"));
    try std.testing.expectError(error.Overflow, parse("version: 6\nat: chest 0 0 item=arrows*256\n"));
    try std.testing.expectError(error.MissingValue, parse("version: 6\nat: chest 0 0 item=arrows,\n"));
}

test "a note travels with its pickup or chest, alone or beside items" {
    const Note = @import("notes.zig").Note;
    var map = World{};
    defer map.deinit();
    const diary = try Note.of("Prisoner's Diary", "Day 1: rain.\n\nDay 2: \"more\" = 100% rain.");
    _ = try map.add(.{ .kind = .cracked_fragment, .x = 0, .z = 0, .loot = .{ .note = diary } });
    _ = try map.add(.{ .kind = .chest, .x = 1, .z = 0, .loot = .{ .counts = .{ .sword = 1 }, .note = try .of("Frayed Note", "") } });
    _ = try map.add(.{ .kind = .chest, .x = 2, .z = 0, .loot = .{ .counts = map_items.Loot.default.counts, .note = diary } });
    const written = try map_format.encode(&map);
    defer gpa.free(written);
    var back = try parse(written);
    defer back.deinit();
    for (map.placements.items, back.placements.items) |a, b| try std.testing.expect(a.same(b));
    try std.testing.expectEqualStrings(diary.body(), back.placements.items[0].loot.note.?.body());
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 10\nat: chest 0 0 0 item=none\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 10\nat: tree 0 0 0 1 note=A:B\n"));
}

test "placed interactables round trip their Look overrides" {
    var map = try parse(
        "version: 8\n" ++
            "at: chest 0 0 chestWood.red=200 chestTrim.blue=180\n" ++
            "at: cracked_fragment 2 0 pickupGlow.red=192\n" ++
            "at: crystal 4 0 restCrystal.green=190 restGlow.blue=196\n" ++
            "at: iron_gate 6 0 gateIron.red=156\n" ++
            "at: vine_cave 8 0 caveStone.red=154 doorVines.green=162\n" ++
            "at: ladder 10 0 ladderWood.red=148\n",
    );
    defer map.deinit();
    const written = try map_format.encode(&map);
    defer gpa.free(written);
    var reopened = try parse(written);
    defer reopened.deinit();
    for (reopened.placements.items, map.placements.items) |after, before| {
        try std.testing.expect(!after.tailoring.empty());
        try std.testing.expect(after.same(before));
    }
}

test "legacy terrain stays at its world coordinates inside the expanded floor" {
    var w = try parse("version: 3\nground: 0 2 0*127\nwater: 64 _*64 1 _*63\ncover: 127 moss*127 dirt\n");
    defer w.deinit();
    const t = &w.terrain;
    try std.testing.expectEqual(@as(i8, 2), t.levels.at(terrain.cellAt(-31.75, -31.75).?));
    try std.testing.expectEqual(@as(i8, 1), t.water.at(terrain.cellAt(0.25, 0.25).?));
    try std.testing.expectEqual(terrain.Cover.dirt, t.cover.at(terrain.cellAt(31.75, 31.75).?));
    for ([_]f32{ -127.75, 127.75 }) |x| for ([_]f32{ -127.75, 127.75 }) |z| {
        const c = terrain.cellAt(x, z).?;
        try std.testing.expectEqual(@as(i8, 0), w.terrain.levels.at(c));
        try std.testing.expectEqual(terrain.dry, w.terrain.water.at(c));
        try std.testing.expectEqual(terrain.Cover.base, w.terrain.cover.at(c));
    };
}

test "ground, water and cover rows round-trip as runs and malformed rows are load errors" {
    var w = World{};
    defer w.deinit();
    const row = terrain.side / 2 + 1;
    const from = terrain.side / 2 - 8;
    for (10..20) |i| w.terrain.levels.put(terrain.index(from + i, row + 5), 1);
    w.terrain.levels.put(terrain.index(0, terrain.side - 1), terrain.min_level);
    for (30..40) |i| w.terrain.water.put(terrain.index(from + i, row + 6), 0);
    for (40..44) |i| w.terrain.water.put(terrain.index(from + i, row + 6), terrain.WaterKind.murkwater.store(-2));
    w.terrain.water.put(terrain.index(from + 44, row + 6), terrain.WaterKind.lava.store(-4));
    w.terrain.water.put(terrain.index(from + 6, row + 7), terrain.WaterKind.lava.storeShallow());
    w.terrain.water.put(terrain.index(from + 4, row + 7), terrain.WaterKind.clear.storeShallow());
    w.terrain.water.put(terrain.index(from + 5, row + 7), terrain.WaterKind.murkwater.storeShallow());
    for (2..6) |i| w.terrain.cover.put(terrain.index(from + i, row + 7), .dark_dirt);
    w.terrain.cover.put(terrain.index(from + 6, row + 7), .light_grass);
    for (std.enums.values(terrain.Cover), 0..) |cover, i| w.terrain.cover.put(terrain.index(from + i, row + 9), cover);
    for (std.enums.values(terrain.Border), 0..) |border, i| w.terrain.border.put(terrain.index(from + i, row + 9), border);
    _ = try w.add(.{ .kind = .ramp, .x = 2, .z = -3, .yaw = 90, .shape = .{ .w = 2.5, .d = 1 } });
    _ = try w.add(.{ .kind = .ladder, .x = 4.25, .z = 1.75, .yaw = 180 });
    const written = try map_format.encode(&w);
    defer gpa.free(written);
    try std.testing.expect(std.mem.indexOf(u8, written, "ground: 6 2 1*10\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, written, "water: 7 22 0*10 murk/-2*4 lava/-4\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, written, "water: 8 -4 shallow murk-shallow lava-shallow\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, written, "cover: 8 -6 dark_dirt*4 light_grass\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, written, "cover: 9") == null);
    var back = try parse(written);
    defer back.deinit();
    try std.testing.expect(w.terrain.eql(&back.terrain));
    for (w.placements.items, back.placements.items) |a, b| try std.testing.expect(a.same(b));
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 6\nwater: 0 murk/5 _*511\n"));
    for ([_][]const u8{ "ground: 128 0*128", "ground: 0 9*128", "ground: 0 0*129", "water: 0 _*127 5" }) |line| {
        var text: [64]u8 = undefined;
        try std.testing.expectError(error.ValueOutOfRange, parse(try std.fmt.bufPrint(&text, "version: 2\n{s}\n", .{line})));
    }
    for ([_][]const u8{ "ground: 2048 0 1", "ground: 0 -2049 1", "ground: 0 2047 1*2", "ground: 0 0 9" }) |line| {
        var text: [64]u8 = undefined;
        try std.testing.expectError(error.ValueOutOfRange, parse(try std.fmt.bufPrint(&text, "version: 10\n{s}\n", .{line})));
    }
    try std.testing.expectError(error.MissingValue, parse("version: 10\nground: 0 0\n"));
    try std.testing.expectError(error.MissingValue, parse("version: 2\nground: 0 0*100\n"));
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 2\nat: ramp 0 0 0 w=0.5 d=1\n"));
    try std.testing.expectError(error.UnknownOption, parse("version: 3\ncover: 0 moss*127 unknown_cover\n"));
    try std.testing.expectError(error.MissingValue, parse("version: 3\ncover: 0 dirt*127\n"));
}

test "plank bridge wear and size round trip without a felling end" {
    var map = try parse(
        \\version: 9
        \\at: rope_bridge -2 0 17 w=48 d=0.85 ricketiness=100 seed=123 bridgeRope.red=154
        \\at: wood_bridge 3 2 90 w=2 d=6 ricketiness=38
    );
    defer map.deinit();
    const saved = try map_format.encode(&map);
    defer gpa.free(saved);
    var back = try parse(saved);
    defer back.deinit();
    try std.testing.expectEqualSlices(Placement, map.placements.items, back.placements.items);
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 9\nat: wood_bridge 0 0 w=5 d=2 ricketiness=101\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 9\nat: rope_bridge 0 0 w=5 d=2 fellFromFar=1\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 9\nat: snag_bridge 0 0 w=5 d=2 ricketiness=5\n"));
}

test "bridge span dimensions and felling end round-trip through a map" {
    var w = try loadBundled(bridge_fixture);
    defer w.deinit();
    var out = std.ArrayList(u8).init(std.testing.allocator);
    defer out.deinit();
    try map_format.write(&w, out.writer());
    var back = try parse(out.items);
    defer back.deinit();
    try std.testing.expectEqualSlices(Placement, w.placements.items, back.placements.items);
    try std.testing.expect(back.placements.items[1].fell_from_far);
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 5\nat: trunk_bridge 0 0 w=0 d=1\n"));
}

test "old Mother Lantern placements retain their burrow color without the rubble" {
    var map = try parse("version: 5\nat: mother_lantern 0 0 lanternSlabs.red=152 lanternHole.red=98\n");
    defer map.deinit();
    const saved = try map_format.encode(&map);
    defer gpa.free(saved);
    try std.testing.expect(std.mem.indexOf(u8, saved, "lanternSlabs") == null);
    try std.testing.expect(std.mem.indexOf(u8, saved, "lanternHole.red=98") != null);
}

test "bridge wood and rings round-trip while old trunk leaves stay compatible" {
    var map = try parse(
        \\version: 5
        \\at: trunk_bridge 0 0 w=5 d=1 bark.pattern=wood_grain heartwood.red=172 leaves.blue=81
        \\at: snag_bridge 0 4 w=5 d=1 wood.smoothness=73 heartwood.pattern=peat
    );
    defer map.deinit();
    const props = map.placements.items;
    try std.testing.expectEqual(wardrobe.Pattern.wood_grain, props[0].tailoring.of(.trunk_bridge_bark).values.pattern);
    try std.testing.expectEqual(@as(u8, 172), props[0].tailoring.of(.trunk_bridge_rings).values.red);
    try std.testing.expectEqual(@as(u8, 73), props[1].tailoring.of(.snag_bridge_wood).values.smoothness);
    try std.testing.expectEqual(wardrobe.Pattern.peat, props[1].tailoring.of(.snag_bridge_rings).values.pattern);
    const saved = try map_format.encode(&map);
    defer gpa.free(saved);
    var back = try parse(saved);
    defer back.deinit();
    try std.testing.expectEqualDeep(props, back.placements.items);
}

test "rocks save a round shape, and one that drops is round without it" {
    var map = try parse("version: 5\nat: boulder 1 0 round=1\nat: rock 3 0\nat: small_rocks 4 0 round=1\nat: boulder 6 0 locationName=Fall\n");
    defer map.deinit();
    const saved = try map_format.encode(&map);
    defer gpa.free(saved);
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, saved, "round="));
    var back = try parse(saved);
    defer back.deinit();
    for (back.placements.items, [_]bool{ true, false, true, true }) |*p, round| try std.testing.expectEqual(round, p.isRound());
    try std.testing.expectError(error.UnknownField, parse("version: 5\nat: stump 1 0 round=1\n"));
}

test "a raised ladder saves its flag and only ladders accept it" {
    var map = try parse("version: 8\nat: ladder 1.25 0.25 90 raised=1\nat: ladder 4.25 0.25 90\n");
    defer map.deinit();
    const saved = try map_format.encode(&map);
    defer gpa.free(saved);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, saved, "raised="));
    var back = try parse(saved);
    defer back.deinit();
    for (back.placements.items, [_]bool{ true, false }) |p, raised| try std.testing.expectEqual(raised, p.raised);
    try std.testing.expectError(error.UnknownField, parse("version: 8\nat: ramp 1 0 w=2 d=1 raised=1\n"));
}

test "brittle saves on boulders only, within its limit" {
    var map = try parse("version: 5\nat: boulder 1 0 brittle=2\nat: boulder 3 0\n");
    defer map.deinit();
    const saved = try map_format.encode(&map);
    defer gpa.free(saved);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, saved, "brittle="));
    var back = try parse(saved);
    defer back.deinit();
    try std.testing.expectEqual(@as(u8, 2), back.placements.items[0].brittle);
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 5\nat: boulder 1 0 brittle=3\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 5\nat: rock 1 0 brittle=1\n"));
}

test "legacy walls and piers load their unused missing count and save without it" {
    var map = try parse("version: 3\nat: wall 0 0 w=1 d=0.4 top=2 missing=2\nat: pier 1 0 w=1 d=0.4 top=2 missing=1\n");
    defer map.deinit();
    const saved = try map_format.encode(&map);
    defer gpa.free(saved);
    try std.testing.expect(std.mem.indexOf(u8, saved, "missing=") == null);
    var back = try parse(saved);
    defer back.deinit();
    try std.testing.expectEqualDeep(map.placements.items, back.placements.items);
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 3\nat: pier 0 0 w=1 d=0.4 top=2 missing=10\n"));
    try std.testing.expectError(error.InvalidCharacter, parse("version: 3\nat: wall 0 0 w=1 d=0.4 top=2 missing=x\n"));
}

test "unknown keys, kinds and fields are load errors and old versions are refused only when newer" {
    try std.testing.expectError(error.MissingVersion, parse("floor: 10 10\n"));
    try std.testing.expectError(error.UnsupportedVersion, parse("version: 99\n"));
    try std.testing.expectError(error.UnknownKey, parse("version: 1\nweather: rain\n"));
    try std.testing.expectError(error.UnknownKind, parse("version: 1\nat: dragon 0 0\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 1\nat: pib 0 0 0 missing=2\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 4\nat: wall 0 0 0 1 w=1 d=0.4 top=2 missing=2\n"));
    try std.testing.expectError(error.ExtraValue, parse("version: 1\nat: pib 0 0 0 1\n"));
    try std.testing.expectError(error.UnknownOption, parse("version: 2\nat: tree 0 0 0 1 crown=bushy\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 2\nat: snag 0 0 0 1 leafShape=oval\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 2\nat: grass 0 0 0 1 blade=broad\n"));
    try std.testing.expectError(error.FloorOutOfRange, parse(comptime std.fmt.comptimePrint("version: 1\nfloor: {d} 10\n", .{terrain_grid.max_floor + 1})));
    const start_beyond_floor = comptime std.fmt.comptimePrint("start: {d} 0", .{terrain_grid.max_floor / 2 + 1});
    const oversized_tree = std.fmt.comptimePrint("at: tree 0 0 0 {d}", .{max_scale + 1});
    const oversized_arch = comptime std.fmt.comptimePrint("at: arch 0 0 0 1 w={d} d=0.5 top=3", .{limits(.arch, .w).?[1] + 1});
    for ([_][]const u8{ "start: nan 0", start_beyond_floor, "at: pib 300000000 0", "at: tree 0 0 0 1 lean=31", oversized_tree, "at: brazier 0 0 0 1 lift=2", oversized_arch, "at: wall 0 0 inf 1 w=1 d=0.4 top=2", "at: tree 0 0 0 0", "at: arch 1 2", "at: wall 0 0 0 1 w=1.6 d=-0.4 top=2", "at: arch 0 0 0 1 w=1.7 d=0.5 top=3 missing=10" }) |line| {
        var text: [96]u8 = undefined;
        try std.testing.expectError(error.ValueOutOfRange, parse(try std.fmt.bufPrint(&text, "version: 1\n{s}\n", .{line})));
    }
    var w = try parse("version: 1\nat: arch 1 2 w=1.7 d=0.5 top=3\n");
    defer w.deinit();
    try std.testing.expectEqual(@as(f32, 0), w.placements.items[0].yaw);
    try std.testing.expectEqual(@as(f32, 1), w.placements.items[0].scale);
}

test "style keys never shadow a field's key" {
    inline for (std.meta.fields(gen.Style)) |model| inline for (std.meta.fields(model.type)) |row| {
        for (field_names.values) |name| try std.testing.expect(!std.mem.eql(u8, name, comptime styleKey(row.name)));
    };
}

test "a clamped placement is one a load accepts" {
    for (std.enums.values(Kind)) |kind| for ([_]f32{ -1e6, 1e6 }) |extreme| {
        var p = Placement{ .kind = kind, .x = 0, .z = 0, .yaw = extreme, .lean = extreme, .lean_dir = extreme, .scale = extreme, .lift = extreme, .shape = .{ .w = extreme, .d = extreme, .top = extreme, .missing = std.math.maxInt(u8) } };
        try std.testing.expect(!accepted(p));
        clampFields(&p);
        try std.testing.expect(accepted(p));
    };
}

test "automatic sky follows climate and invalid ceiling data is refused" {
    const auto = Skybox{};
    try std.testing.expect(auto.covered(true) and !auto.covered(false));
    try std.testing.expect(!(Skybox{ .mode = .open_sky }).covered(true));
    try std.testing.expect((Skybox{ .mode = .cavern }).covered(false));
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 9\nskybox: cavern height=1"));
    try std.testing.expectError(error.ValueOutOfRange, parse("version: 9\nskybox: auto stars=nan"));
    try std.testing.expectError(error.UnknownField, parse("version: 9\nskybox: auto sun=10"));
}

test "every bundled map parses" {
    for (map_bundle.shipping ++ map_bundle.fixtures) |map| {
        errdefer std.debug.print("Bundled map {s}\n", .{map.name});
        var w = try loadBundled(map.name);
        defer w.deinit();
        const text = try map_format.encode(&w);
        defer gpa.free(text);
        var restored = try parse(text);
        defer restored.deinit();
        const saved = try map_format.encode(&restored);
        defer gpa.free(saved);
        try std.testing.expectEqualStrings(text, saved);
    }
    try std.testing.expect(bundled(fixture_map) != null);
}

test "tests refuse to write a shipping map" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var w = World{};
    try std.testing.expectError(error.TestsWriteOnlyTestMaps, writeFile(&w, tmp.dir, std.fmt.comptimePrint(map_files.path_format, .{ dir_name, "meadow" })));
    const empty = std.fmt.comptimePrint(map_files.path_format, .{ map_files.fixture_dir, map_files.fixture_prefix ++ "empty" });
    try writeFile(&w, tmp.dir, empty);
    var back = try readFile(tmp.dir, empty);
    back.deinit();
}

test "every liquid keeps its kind, level and shallows through a save" {
    var w = World{};
    defer w.deinit();
    var slot: usize = 0;
    for (std.enums.values(terrain.WaterKind)) |kind| {
        w.terrain.water.put(terrain.index(slot, 3), kind.storeShallow());
        slot += 1;
        for (0..terrain.level_count) |i| {
            w.terrain.water.put(terrain.index(slot, 3), kind.store(terrain.levelOfIndex(i)));
            slot += 1;
        }
    }
    const written = try map_format.encode(&w);
    defer gpa.free(written);
    var back = try parse(written);
    defer back.deinit();
    try std.testing.expect(w.terrain.water.eql(&back.terrain.water));
}

test "old Fungal Brawlers load as the Oaf or the Ravager with their own shape and Looks" {
    var map = try parse(
        \\version: 9
        \\at: fungal_brawler 0 0 42 seed=7 brawlerFlesh.red=11 brawlerOyster.red=12 brawlerChanterelle.red=13
        \\at: fungal_brawler 6 0 36 seed=9 pose=guard head=chanterelle arms=massive brawlerFlesh.red=21 brawlerOyster.red=22 brawlerChanterelle.red=23
        \\at: fungal_brawler 12 0 0 head=oyster
    );
    defer map.deinit();
    const placed = map.placements.items;
    for (placed, [_]map_placement.Kind{ .fungal_oaf, .fungal_ravager, .fungal_oaf }) |p, kind| try std.testing.expectEqual(kind, p.kind);
    try std.testing.expectEqual(7, placed[0].seed);
    try std.testing.expect(placed[0].style == null);
    try std.testing.expectEqual(11, placed[0].tailoring.of(.oaf_flesh).values.red);
    try std.testing.expectEqual(12, placed[0].tailoring.of(.oaf_cap).values.red);
    try std.testing.expect(placed[1].style.?.fungal_ravager.arms == .massive and placed[1].style.?.fungal_ravager.pose == .guard);
    try std.testing.expectEqual(21, placed[1].tailoring.of(.ravager_flesh).values.red);
    try std.testing.expectEqual(23, placed[1].tailoring.of(.ravager_cap).values.red);
    const saved = try map_format.encode(&map);
    defer gpa.free(saved);
    try std.testing.expect(std.ascii.indexOfIgnoreCase(saved, "brawler") == null and std.mem.indexOf(u8, saved, "head=") == null);
    var back = try parse(saved);
    defer back.deinit();
    try std.testing.expectEqualDeep(placed, back.placements.items);
    try std.testing.expectError(error.UnknownOption, parse("version: 9\nat: fungal_brawler 0 0 head=morel\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 9\nat: fungal_oaf 0 0 head=oyster\n"));
    try std.testing.expectError(error.UnknownField, parse("version: 9\nat: golem 0 0 brawlerFlesh.red=1\n"));
}

test "old brain mushroom placements keep their Looks when saved as Creeping Puffballs" {
    var map = try parse("version: 9\nat: brain_mushroom 1 2 45 brainFolds.red=77 brainEyes.green=93\n");
    defer map.deinit();
    const saved = try map_format.encode(&map);
    defer gpa.free(saved);
    try std.testing.expect(std.mem.indexOf(u8, saved, "split_morel") != null and std.mem.indexOf(u8, saved, "brain") == null);
    var back = try parse(saved);
    defer back.deinit();
    const p = &back.placements.items[0];
    try std.testing.expect(p.kind == .split_morel and p.tailoring.of(.morel_folds).values.red == 77 and p.tailoring.of(.morel_eyes).values.green == 93);
}
