const std = @import("std");
const world = @import("world.zig");
const looks_store = @import("looks_store.zig");
const Placement = world.Placement;
const gpa = world.gpa;

const file_name = "favorites.json";
const max_bytes = 4 * 1024 * 1024;

pub const Favorite = struct { name: world.Name, placement: Placement };

const Saved = struct {
    version: u32,
    favorites: []const Record,

    const Record = struct { name: []const u8, record: []const u8 };
};

fn detached(p: Placement) !Placement {
    if (p.kind == .location) return error.InvalidFavorite;
    var kept = p;
    kept.round = p.isRound();
    kept.id = world.unplaced_id;
    kept.x = 0;
    kept.z = 0;
    kept.roll_to = null;
    kept.boss = 0;
    inline for (std.meta.fields(Placement)) |field| if (field.type == world.Name) {
        @field(kept, field.name) = world.no_name;
    };
    return kept;
}

pub const Library = struct {
    list: std.ArrayListUnmanaged(Favorite) = .{},
    home: Home = .memory,

    const Home = union(enum) { memory, disk: ?std.fs.Dir, unreadable };

    pub fn open(root: ?std.fs.Dir) Library {
        var library = Library{ .home = .{ .disk = root } };
        library.read(root) catch |err| if (world.unreadableOnDisk(file_name, err)) {
            library.deinit();
            library = .{ .home = .unreadable };
        };
        return library;
    }

    pub fn deinit(l: *Library) void {
        l.list.deinit(gpa);
    }

    pub fn items(l: *const Library) []const Favorite {
        return l.list.items;
    }

    pub fn add(l: *Library, name: []const u8, p: Placement) !void {
        const title = try l.freeName(name, null);
        try l.list.append(gpa, .{ .name = title, .placement = try detached(p) });
        errdefer _ = l.list.pop();
        try l.save();
    }

    pub fn rename(l: *Library, index: usize, name: []const u8) !void {
        const title = try l.freeName(name, index);
        const favorite = &l.list.items[index];
        const before = favorite.name;
        favorite.name = title;
        errdefer favorite.name = before;
        try l.save();
    }

    pub fn remove(l: *Library, index: usize) !void {
        const removed = l.list.orderedRemove(index);
        errdefer l.list.insertAssumeCapacity(index, removed);
        try l.save();
    }

    fn freeName(l: *const Library, name: []const u8, own: ?usize) !world.Name {
        const title = world.titleName(name);
        if (title.len == 0) return error.UnnamedFavorite;
        for (l.items(), 0..) |*other, i| {
            if (i != own and world.sameLabel(other.name.constSlice(), title.constSlice())) return error.FavoriteNameInUse;
        }
        return title;
    }

    fn save(l: *const Library) !void {
        const root = switch (l.home) {
            .memory => return,
            .disk => |root| root,
            .unreadable => return error.UnreadableFavoritesOnDisk,
        };
        var scratch = std.heap.ArenaAllocator.init(gpa);
        defer scratch.deinit();
        const records = try scratch.allocator().alloc(Saved.Record, l.list.items.len);
        for (l.list.items, records) |*favorite, *saved| saved.* = .{
            .name = favorite.name.constSlice(),
            .record = try world.placementText(scratch.allocator(), favorite.placement),
        };
        var dir = try world.storeDir(root, looks_store.asset_dir, true);
        defer dir.close();
        try world.writeJsonAtomic(dir, file_name, Saved{ .version = world.version, .favorites = records }, max_bytes, .replace);
    }

    fn read(l: *Library, root: ?std.fs.Dir) !void {
        var dir = try world.storeDir(root, looks_store.asset_dir, false);
        defer dir.close();
        const data = try dir.readFileAlloc(gpa, file_name, max_bytes);
        defer gpa.free(data);
        const parsed = try std.json.parseFromSlice(Saved, gpa, data, .{});
        defer parsed.deinit();
        try world.checkVersion(parsed.value.version);
        for (parsed.value.favorites) |saved| {
            const name = try l.freeName(saved.name, null);
            const placement = try world.parsePlacementText(saved.record, parsed.value.version);
            try l.list.append(gpa, .{ .name = name, .placement = try detached(placement) });
        }
    }
};

const testing = std.testing;

test "favorites keep an object's look and shape across a reload and drop its ties to the map" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var tree = Placement{ .id = 7, .kind = .tree, .x = 4, .z = -3, .yaw = 37.5, .lean = 2.25, .lean_dir = 140, .scale = 1.1, .seed = 88213, .style = .{ .tree = .{ .crown = .weeping } } };
    tree.tailoring.at(.leaves).set.insert(.red);
    tree.tailoring.at(.leaves).values.red = 120;
    const door = Placement{ .kind = .cave, .x = 1, .z = 2, .seed = 5, .door_name = world.boundedName("Entry"), .destination = world.boundedName("other"), .target_door = world.boundedName("Exit") };
    const boulder = Placement{ .kind = .boulder, .x = 1, .z = 2, .location_name = world.boundedName("Pit"), .roll_to = .{ 3, 4 } };
    {
        var library = Library.open(tmp.dir);
        defer library.deinit();
        try library.add("  Weeping é  ", tree);
        try library.add("Door", door);
        try library.add("Boulder", boulder);
        try library.add("Crystal", .{ .kind = .crystal, .x = 1, .z = 2, .crystal_name = world.boundedName("High Tide") });
    }
    var reopened = Library.open(tmp.dir);
    defer reopened.deinit();
    try testing.expectEqual(@as(usize, 4), reopened.items().len);
    try testing.expectEqualStrings("Weeping é", reopened.items()[0].name.constSlice());
    var want = tree;
    want.id = world.unplaced_id;
    want.x = 0;
    want.z = 0;
    try testing.expectEqual(want, reopened.items()[0].placement);
    try testing.expectEqual(Placement{ .kind = .cave, .x = 0, .z = 0, .seed = 5 }, reopened.items()[1].placement);
    try testing.expectEqual(Placement{ .kind = .boulder, .x = 0, .z = 0, .round = true }, reopened.items()[2].placement);
    try testing.expectEqual(Placement{ .kind = .crystal, .x = 0, .z = 0 }, reopened.items()[3].placement);
}

test "favorite names stay unique and removing one keeps the others in order" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var library = Library.open(tmp.dir);
    defer library.deinit();
    for ([_][]const u8{ "One", "Two", "Three" }) |name| try library.add(name, .{ .kind = .rock, .x = 0, .z = 0 });
    try testing.expectError(error.FavoriteNameInUse, library.add("two", .{ .kind = .rock, .x = 0, .z = 0 }));
    try testing.expectError(error.FavoriteNameInUse, library.rename(0, "THREE"));
    try testing.expectError(error.UnnamedFavorite, library.add("  ", .{ .kind = .rock, .x = 0, .z = 0 }));
    try library.rename(1, "TWO");
    try library.remove(0);
    var reopened = Library.open(tmp.dir);
    defer reopened.deinit();
    for ([_]*const Library{ &library, &reopened }) |l| {
        try testing.expectEqual(@as(usize, 2), l.items().len);
        for ([_][]const u8{ "TWO", "Three" }, l.items()) |name, favorite| try testing.expectEqualStrings(name, favorite.name.constSlice());
    }
}

test "an unreadable favorites file refuses edits and is never overwritten" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.makePath(looks_store.asset_dir);
    const path = looks_store.asset_dir ++ "/" ++ file_name;
    for ([_][]const u8{
        "{\"version\":",
        "{\"version\":8,\"favorites\":[{\"name\":\"A\",\"record\":\"rock 0 0\"},{\"name\":\"B\",\"record\":\"nonsense 0 0\"}]}",
        "{\"version\":999,\"favorites\":[{\"name\":\"A\",\"record\":\"rock 0 0\"}]}",
        "{\"version\":999,\"favorites\":[]}",
        "{\"version\":8,\"favorites\":[{\"name\":\"A\",\"record\":\"location 0 0 w=2 d=2\"}]}",
    }) |damaged| {
        try tmp.dir.writeFile(.{ .sub_path = path, .data = damaged });
        var library = Library.open(tmp.dir);
        defer library.deinit();
        try testing.expectError(error.UnreadableFavoritesOnDisk, library.add("C", .{ .kind = .rock, .x = 0, .z = 0 }));
        try testing.expectEqual(@as(usize, 0), library.items().len);
        const kept = try tmp.dir.readFileAlloc(testing.allocator, path, max_bytes);
        defer testing.allocator.free(kept);
        try testing.expectEqualStrings(damaged, kept);
    }
}
