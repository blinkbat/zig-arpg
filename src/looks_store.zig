const std = @import("std");
const world_store = @import("world_store.zig");
const wardrobe = @import("wardrobe.zig");
const Looks = wardrobe.Looks;
const Pattern = wardrobe.Pattern;
const material = wardrobe.material;
const normalizeRanges = wardrobe.normalizeRanges;
const splitLooks = @import("retired_brawler.zig").splitLooks;

const file_name = "looks.json";
const max_looks_bytes = 256 * 1024;
const allocator = std.heap.page_allocator;

fn saveTo(looks: Looks, dir: std.fs.Dir) !void {
    try world_store.writeJsonAtomic(dir, file_name, looks, max_looks_bytes, .replace);
}

fn readFrom(dir: std.fs.Dir) !Looks {
    const data = dir.readFileAlloc(allocator, file_name, max_looks_bytes) catch |err| switch (err) {
        // Only an unreadable looks.json blocks saving. Ignore bad legacy outfits.
        error.FileNotFound => return readOutfit(dir) catch error.FileNotFound,
        else => return err,
    };
    defer allocator.free(data);
    return parseLooks(data);
}

fn bundledLooks() !Looks {
    var looks = Looks{};
    try applyLooks(&looks, bundled_json, .bundled);
    return looks;
}

fn adoptTransparency(looks: *Looks, saved: std.json.Value) !void {
    if (saved.object.contains("liquids")) return;
    const water = saved.object.get("water") orelse return;
    const percent = water.object.get("transparency") orelse return;
    looks.liquids.adoptTransparency(try std.json.parseFromValueLeaky(f32, allocator, percent, .{}));
}

fn parseLooks(data: []const u8) !Looks {
    var looks = try bundledLooks();
    try applyLooks(&looks, data, .disk);
    return looks;
}

fn applyLooks(looks: *Looks, data: []const u8, source: enum { bundled, disk }) !void {
    var parsed = try std.json.parseFromSlice(std.json.Value, allocator, data, .{});
    defer parsed.deinit();
    try splitLooks(&parsed.value);
    try applySavedFields(looks, parsed.value);
    try adoptTransparency(looks, parsed.value);
    if (source == .disk) inheritMissing(looks, parsed.value.object);
    normalizeRanges(looks);
}

fn inheritMissing(looks: *Looks, fields: std.json.ObjectMap) void {
    for (std.enums.values(wardrobe.Part)) |part| {
        const old = part.savedPart();
        if (old == part or fields.contains(@tagName(part))) continue;
        if (fields.contains(@tagName(old))) material(looks, part).* = material(looks, old).*;
    }
    if (fields.get("generators")) |saved| if (saved == .object) {
        if (saved.object.contains("tree") and !saved.object.contains("bush")) looks.generators.bush = looks.generators.tree;
    };
}

// Older saves inherit newly introduced settings from the authored models.
fn applySavedFields(target: anytype, value: std.json.Value) !void {
    const T = @TypeOf(target.*);
    if (@typeInfo(T) != .@"struct") {
        target.* = try std.json.parseFromValueLeaky(T, allocator, value, .{});
        return;
    }
    if (value != .object) return error.UnexpectedToken;
    inline for (std.meta.fields(T)) |field| {
        if (value.object.get(field.name)) |saved| {
            try applySavedFields(&@field(target.*, field.name), saved);
        } else if (field.default_value_ptr == null) return error.MissingField;
    }
}

const legacy_outfit = "hero.json";

fn readOutfit(dir: std.fs.Dir) !Looks {
    const Finish = struct { smoothness: ?u8 = null, variance: ?u8 = null, size: ?u8 = null, red: u8, green: u8, blue: u8 };
    const Outfit = struct {
        finishes: struct { hat: ?Finish = null, coat: ?Finish = null, cape: ?Finish = null } = .{},
        hat: ?Pattern = null,
        coat: ?Pattern = null,
        cape: ?Pattern = null,
    };
    const data = try dir.readFileAlloc(allocator, legacy_outfit, 64 * 1024);
    defer allocator.free(data);
    const value = try std.json.parseFromSlice(Outfit, allocator, data, .{ .ignore_unknown_fields = true });
    defer value.deinit();
    var looks = try bundledLooks();
    inline for (comptime std.meta.fieldNames(@FieldType(Outfit, "finishes"))) |garment| {
        const m = &@field(looks, garment);
        if (@field(value.value, garment)) |pattern| m.pattern = pattern;
        if (@field(value.value.finishes, garment)) |f| {
            inline for (std.meta.fields(Finish)) |field| {
                if (@typeInfo(field.type) == .optional) {
                    if (@field(f, field.name)) |saved| @field(m, field.name) = saved;
                } else @field(m, field.name) = @field(f, field.name);
            }
        }
    }
    return looks;
}

// Paths from the checkout root; `@embedFile` resolves from this file's folder.
const source_dir = "src";
const asset_folder = "assets";
pub const asset_dir = source_dir ++ "/" ++ asset_folder;
const asset_file = asset_dir ++ "/" ++ file_name;
const bundled_json = bundledAsset(file_name);

pub fn bundledAsset(comptime name: []const u8) []const u8 {
    return @embedFile(asset_folder ++ "/" ++ name);
}
const marker_source = "wardrobe.zig";
const project_markers = [_][]const u8{ "build.zig.zon", source_dir ++ "/" ++ marker_source };

comptime {
    _ = @embedFile(marker_source);
}

pub fn readAsset(gpa: std.mem.Allocator, root: ?std.fs.Dir, name: []const u8, max_bytes: usize) ![]u8 {
    var dir = try world_store.storeDir(root, asset_dir, false);
    defer dir.close();
    return dir.readFileAlloc(gpa, name, max_bytes);
}

fn isProject(dir: std.fs.Dir) bool {
    for (project_markers) |marker| dir.access(marker, .{}) catch return false;
    return true;
}

fn findProject(start: []const u8) ?std.fs.Dir {
    var path = start;
    while (true) {
        var dir = std.fs.openDirAbsolute(path, .{}) catch return null;
        if (isProject(dir)) return dir;
        dir.close();
        path = std.fs.path.dirname(path) orelse return null;
    }
}

pub const Store = struct {
    root: ?std.fs.Dir,
    unreadable: bool = false,

    pub fn init() !Store {
        const cwd = try std.fs.cwd().realpathAlloc(allocator, ".");
        defer allocator.free(cwd);
        if (findProject(cwd)) |root| return .{ .root = root };
        const exe_dir = try std.fs.selfExeDirPathAlloc(allocator);
        defer allocator.free(exe_dir);
        return .{ .root = findProject(exe_dir) };
    }

    pub fn deinit(s: *Store) void {
        if (s.root) |*root| root.close();
    }

    pub fn load(s: *Store) !Looks {
        return s.read() catch |err| {
            s.unreadable = world_store.unreadableOnDisk(file_name, err);
            return bundledLooks();
        };
    }

    fn dir(s: *const Store, create: bool) !std.fs.Dir {
        return world_store.storeDir(s.root, asset_dir, create);
    }

    fn read(s: *const Store) !Looks {
        var looks_dir = try s.dir(false);
        defer looks_dir.close();
        return readFrom(looks_dir);
    }

    pub fn save(s: *const Store, looks: Looks) !void {
        if (s.unreadable) return error.UnreadableLooksOnDisk;
        var looks_dir = try s.dir(true);
        defer looks_dir.close();
        try saveTo(looks, looks_dir);
    }
};

test "look parsing checks the entire JSON document" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const padded = "{\"leaves\":{\"pattern\":\"brick\",\"red\":1,\"green\":2,\"blue\":3}" ++ (" " ** 4096) ++ "}";
    try tmp.dir.writeFile(.{ .sub_path = file_name, .data = padded });
    const parsed = try readFrom(tmp.dir);
    try std.testing.expectEqual(Pattern.brick, parsed.leaves.pattern);
    const bundled = try bundledLooks();
    try std.testing.expectEqual(bundled.cape, parsed.cape);
    try std.testing.expectEqual(bundled.trousers, parsed.trousers);
    try std.testing.expectEqual(bundled.leaves.smoothness, parsed.leaves.smoothness);
    try std.testing.expectEqual(bundled.generators, parsed.generators);
    try tmp.dir.writeFile(.{ .sub_path = file_name, .data = "{\"cape\":{\"red\":1,\"green\":2,\"blue\":3}}" ++ (" " ** 4096) ++ "!" });
    try std.testing.expectError(error.SyntaxError, readFrom(tmp.dir));
}

test "a checkout loads and edits the model asset from a nested launch directory" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.makePath(asset_dir);
    try tmp.dir.makePath("zig-out/bin");
    for (project_markers) |marker| try tmp.dir.writeFile(.{ .sub_path = marker, .data = "" });
    try tmp.dir.writeFile(.{ .sub_path = asset_file, .data = bundled_json });
    const bin = try tmp.dir.realpathAlloc(std.testing.allocator, "zig-out/bin");
    defer std.testing.allocator.free(bin);
    var store = Store{ .root = findProject(bin).? };
    defer store.deinit();
    var looks = try store.load();
    try std.testing.expectEqual(try parseLooks(bundled_json), looks);
    looks.generators.tree.seed_variation +%= 1;
    try store.save(looks);
    const written = try tmp.dir.readFileAlloc(std.testing.allocator, asset_file, max_looks_bytes);
    defer std.testing.allocator.free(written);
    try std.testing.expectEqual(looks, try parseLooks(written));
}

test "old mushroom materials carry over until a species has its own saved look" {
    const looks = try parseLooks(
        \\{"fungus_cap":{"red":91,"green":120,"blue":44},"bellcap_cap":{"red":21,"green":61,"blue":183},"generators":{"bellcap":{"cap_shape":"pointed"}}}
    );
    try std.testing.expectEqual(looks.fungus_cap, looks.tablecap_cap);
    try std.testing.expectEqual(looks.fungus_cap, looks.puffball_cap);
    try std.testing.expectEqual(@as(u8, 21), looks.bellcap_cap.red);
    try std.testing.expect(looks.generators.bellcap.cap_shape == .pointed);
    try std.testing.expect(looks.generators.tablecap.cap_shape == .natural);
}

test "the old shared brawler settings carry over to the Oaf and the Ravager until each has its own" {
    const looks = try parseLooks(
        \\{"brawler_oyster":{"red":1,"green":2,"blue":3},"brawler_chanterelle":{"red":4,"green":5,"blue":6},"brawler_flesh":{"red":7,"green":8,"blue":9},"ravager_flesh":{"red":10,"green":11,"blue":12},
        \\"generators":{"fungal_brawler":{"head":"chanterelle","build":"heavy","seed_variation":4},"fungal_oaf":{"build":"lean"}}}
    );
    try std.testing.expectEqual(1, looks.oaf_cap.red);
    try std.testing.expectEqual(4, looks.ravager_cap.red);
    try std.testing.expectEqual(7, looks.oaf_flesh.red);
    try std.testing.expectEqual(10, looks.ravager_flesh.red);
    try std.testing.expect(looks.generators.fungal_oaf.build == .lean and looks.generators.fungal_ravager.build == .heavy);
    try std.testing.expectEqual(4, looks.generators.fungal_ravager.seed_variation);
}

test "an unreadable looks file loads the bundled models and is never overwritten" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.makePath(asset_dir);
    try tmp.dir.writeFile(.{ .sub_path = asset_file, .data = "{\"cape\":" });
    var store = Store{ .root = try tmp.dir.openDir(".", .{}) };
    defer store.deinit();
    try std.testing.expectEqual(try bundledLooks(), try store.load());
    try std.testing.expectError(error.UnreadableLooksOnDisk, store.save(try bundledLooks()));
    const kept = try tmp.dir.readFileAlloc(std.testing.allocator, asset_file, max_looks_bytes);
    defer std.testing.allocator.free(kept);
    try std.testing.expectEqualStrings("{\"cape\":", kept);
}

test "partial generator and material saves inherit only missing settings" {
    var expected = try bundledLooks();
    expected.generators.tree.trunk = .straight;
    expected.generators.bush = expected.generators.tree;
    expected.leaves.red = 7;
    expected.leaves.green = 8;
    expected.leaves.blue = 9;
    expected.leaves.hue_low = 68;
    expected.leaves.hue_high = 163;
    expected.bush_leaves = expected.leaves;
    const saved = try parseLooks(
        \\{"generators":{"tree":{"trunk":"straight"}},"leaves":{"red":7,"green":8,"blue":9,"hue_low":163,"hue_high":68}}
    );
    try std.testing.expectEqual(expected, saved);
    try std.testing.expectError(error.MissingField, parseLooks("{\"hat\":{\"red\":1}}"));
}

test "saves replace the previous looks and a legacy hero outfit migrates" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(.{ .sub_path = legacy_outfit, .data = "{\"finishes\":{\"coat\":{\"smoothness\":127,\"variance\":202,\"size\":11,\"red\":58,\"green\":64,\"blue\":201}},\"coat\":\"brick\"}" });
    const migrated = try readFrom(tmp.dir);
    var expected = try bundledLooks();
    expected.coat.pattern = .brick;
    expected.coat.smoothness = 127;
    expected.coat.variance = 202;
    expected.coat.size = 11;
    expected.coat.red = 58;
    expected.coat.green = 64;
    expected.coat.blue = 201;
    try std.testing.expectEqual(expected, migrated);
    var next = migrated;
    material(&next, .stone).red = 9;
    next.leaves.pattern = .peat;
    next.liquids.murkwater.shallows = .{ .opacity = 64, .hue = -120, .red = 35 };
    next.water.fade_height = 2.5;
    try saveTo(next, tmp.dir);
    try std.testing.expectEqual(next, try readFrom(tmp.dir));
}

test "a legacy hero outfit without finish settings keeps the bundled ones" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(.{ .sub_path = legacy_outfit, .data = "{\"finishes\":{\"coat\":{\"red\":58,\"green\":64,\"blue\":201}}}" });
    var expected = try bundledLooks();
    expected.coat.red = 58;
    expected.coat.green = 64;
    expected.coat.blue = 201;
    try std.testing.expectEqual(expected, try readFrom(tmp.dir));
}

test "old looks inherit bundled strata, water and material finishes" {
    const bundled = try bundledLooks();
    const old = try parseLooks("{}");
    try std.testing.expectEqual(bundled.strata, old.strata);
    try std.testing.expectEqual(bundled.water, old.water);
    try std.testing.expectEqual(bundled.liquids, old.liquids);
    const customized = try parseLooks("{\"water\":{\"reflection\":0,\"transparency\":200},\"snail_shell\":{\"red\":144,\"green\":115,\"blue\":87},\"cape\":{\"red\":145,\"green\":162,\"blue\":115,\"metalness\":23,\"shininess\":171}}");
    try std.testing.expectEqual(@as(f32, 0), customized.water.reflection);
    try std.testing.expectEqual(@as(f32, 0), customized.liquids.clear.deep.opacity);
    try std.testing.expectEqual(bundled.liquids.murkwater, customized.liquids.murkwater);
    try std.testing.expectEqual(bundled.water.fade_height, customized.water.fade_height);
    try std.testing.expectEqual(wardrobe.neutral, customized.snail_shell.shininess);
    try std.testing.expectEqual(@as(u8, 23), customized.cape.metalness);
    try std.testing.expectEqual(@as(u8, 171), customized.cape.shininess);
}

test "Creeping Puffball inherits old shared Looks unless the new part is present" {
    const looks = try parseLooks(
        \\{"brain_folds":{"red":15,"green":35,"blue":82},"brain_skull":{"red":55,"green":35,"blue":82},"morel_skull":{"red":17,"green":35,"blue":82}}
    );
    try std.testing.expect(looks.morel_folds.red == 15 and looks.morel_skull.red == 17);
}
